#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

AL=".build/release/al"
if [ ! -x "$AL" ]; then
    swift build -c release >/dev/null
fi

echo "=== Compiling stdlib/concurrency/parallel.al (Lane 2 LLVM) + Benchmarks/kernels.al (Lane 1 Mach-O ARM64+NEON+CSDB) ==="
"$AL" build stdlib/concurrency/parallel.al --target llvm -o "$TMP/parallel.ll"
"$AL" build Benchmarks/kernels.al --target macho -o "$TMP/kernels.o"

cat > "$TMP/harness.c" <<'EOF'
#include <pthread.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

// Compiled directly from stdlib/concurrency/parallel.al (FormalSAT-proven 128B cache-line math!)
extern size_t Parallel__chunk_stride(size_t total_len, size_t workers);
extern size_t Parallel__chunk_start(size_t worker_id, size_t stride, size_t total_len);
extern size_t Parallel__chunk_end(size_t start, size_t stride, size_t total_len);

// Compiled directly from Benchmarks/kernels.al by al's Lane 1 ARM64+NEON+CSDB Mach-O emitter!
extern size_t find_byte(const uint8_t *ptr, size_t len, uint8_t needle);
extern uint32_t ct_eq(const uint8_t *a, size_t a_len, const uint8_t *b, size_t b_len);

static double now_s(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC_RAW, &ts);
    return (double)ts.tv_sec + (double)ts.tv_nsec * 1e-9;
}

typedef struct {
    const uint8_t *a;
    const uint8_t *b;
    size_t start;
    size_t end;
    int mode;
    uint64_t out;
} job_t;

static void *worker(void *arg) {
    job_t *j = (job_t *)arg;
    size_t len = j->end - j->start;
    if (len == 0) { j->out = 0; return NULL; }
    if (j->mode == 0) {
        j->out = find_byte(j->a + j->start, len, 0xFF);
    } else {
        j->out = ct_eq(j->a + j->start, len, j->b + j->start, len);
    }
    return NULL;
}

static double bench(const uint8_t *a, const uint8_t *b, size_t total, size_t workers, int mode, int iters) {
    size_t stride = Parallel__chunk_stride(total, workers);
    pthread_t th[16];
    job_t jobs[16];
    double best = 0.0;
    for (int r = 0; r < 5; ++r) {
        double t0 = now_s();
        uint64_t sink = 0;
        for (int it = 0; it < iters; ++it) {
            for (size_t w = 0; w < workers; ++w) {
                jobs[w].a = a;
                jobs[w].b = b;
                jobs[w].start = Parallel__chunk_start(w, stride, total);
                jobs[w].end = Parallel__chunk_end(jobs[w].start, stride, total);
                jobs[w].mode = mode;
                jobs[w].out = 0;
                pthread_create(&th[w], NULL, worker, &jobs[w]);
            }
            for (size_t w = 0; w < workers; ++w) {
                pthread_join(th[w], NULL);
                sink += jobs[w].out;
            }
        }
        double dt = now_s() - t0;
        double bytes = (double)total * (double)iters * (mode == 1 ? 2.0 : 1.0);
        double gbps = (bytes / 1e9) / dt;
        if (sink == 0xDEAD) printf("never\n");
        if (gbps > best) best = gbps;
    }
    return best;
}

int main(void) {
    const size_t total = 64u * 1024u * 1024u; // 64 MiB
    uint8_t *a = NULL, *b = NULL;
    posix_memalign((void **)&a, 16384, total);
    posix_memalign((void **)&b, 16384, total);
    memset(a, 0x41, total);
    memset(b, 0x41, total);
    a[total - 1] = 0xFF;
    b[total - 1] = 0xFF;

    printf("Apple Silicon Parallel Scaling (64 MiB buffer, 100%% real al Lane-1 NEON+CSDB + Lane-2 parallel.al)\n");
    printf("%-10s | %-18s | %-22s\n", "Threads", "al NEON find_byte", "al NEON+CSDB ct_eq");
    printf("-----------+--------------------+-----------------------\n");
    size_t counts[3] = {1, 4, 8};
    for (int i = 0; i < 3; ++i) {
        size_t w = counts[i];
        double fb = bench(a, b, total, w, 0, 8);
        double ct = bench(a, b, total, w, 1, 8);
        printf("%-10zu | %12.2f GB/s  | %15.2f GB/s\n", w, fb, ct);
    }
    free(a);
    free(b);
    return 0;
}
EOF

clang -O3 "$TMP/harness.c" "$TMP/parallel.ll" "$TMP/kernels.o" -pthread -o "$TMP/bench_parallel"
"$TMP/bench_parallel"
