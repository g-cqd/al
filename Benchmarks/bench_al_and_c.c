#include <arm_neon.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

// Symbols emitted directly by `al` into Mach-O arm64 `.o` (Lane 1: ZERO C/LLVM!)
extern int32_t clamp(int32_t v, int32_t lo, int32_t hi);
extern size_t midpoint(size_t lo, size_t hi);
extern size_t find_byte(const uint8_t *ptr, size_t len, uint8_t needle);
extern uint32_t ct_eq(const uint8_t *a, size_t alen, const uint8_t *b, size_t blen);

// Self-hosted `al` lexer (`compiler/lexer/lexer.al`) compiled via Lane-2 LLVM -O3
typedef struct { const uint8_t *ptr; size_t len; } al_span_u8_t;
typedef struct { uint64_t *ptr; size_t len; } al_span_u64_t;
extern size_t lexTokenize(al_span_u8_t src, al_span_u64_t *out, al_span_u8_t *scratch);

// Reference C implementations (`clang -O3 -mcpu=native`)
__attribute__((noinline))
static int32_t c_clamp(int32_t v, int32_t lo, int32_t hi) {
    return v < lo ? lo : (v > hi ? hi : v);
}

__attribute__((noinline))
static size_t c_midpoint(size_t lo, size_t hi) {
    return lo + ((hi - lo) >> 1);
}

__attribute__((noinline))
static size_t c_find_byte_scalar(const uint8_t *buf, size_t len, uint8_t needle) {
    for (size_t i = 0; i < len; ++i) {
        if (buf[i] == needle) return i;
    }
    return len;
}

__attribute__((noinline))
static size_t c_find_byte_memchr(const uint8_t *buf, size_t len, uint8_t needle) {
    const void *p = memchr(buf, needle, len);
    return p ? (size_t)((const uint8_t *)p - buf) : len;
}

__attribute__((noinline))
static uint32_t c_ct_eq_scalar(const uint8_t *a, size_t len, const uint8_t *b) {
    uint8_t diff = 0;
    for (size_t i = 0; i < len; ++i) {
        uint8_t x = a[i] ^ b[i];
        __asm__ volatile("" : "+r"(x) : : "memory");
        diff |= x;
    }
    __asm__ volatile("" : "+r"(diff) : : "memory");
    return diff == 0 ? 1u : 0u;
}

__attribute__((noinline))
static uint32_t c_ct_eq_neon(const uint8_t *a, size_t len, const uint8_t *b) {
    uint8x16_t acc = vdupq_n_u8(0);
    size_t i = 0;
    for (; i + 16 <= len; i += 16) {
        acc = vorrq_u8(acc, veorq_u8(vld1q_u8(a + i), vld1q_u8(b + i)));
    }
    uint8_t diff = vmaxvq_u8(acc);
    for (; i < len; ++i) diff |= (a[i] ^ b[i]);
    __asm__ volatile("csdb" : "+r"(diff) : : "memory");
    return diff == 0 ? 1u : 0u;
}

static double now_cpu_sec(void) {
    struct timespec ts;
    clock_gettime(CLOCK_THREAD_CPUTIME_ID, &ts);
    return (double)ts.tv_sec + (double)ts.tv_nsec * 1e-9;
}

static int cmp_double(const void *a, const void *b) {
    double da = *(const double *)a, db = *(const double *)b;
    return (da > db) - (da < db);
}

static double median7(double v[7]) {
    qsort(v, 7, sizeof(double), cmp_double);
    return v[3];
}

int main(int argc, char **argv) {
    const size_t BUF_SZ = 16u * 1024u * 1024u; // 16 MiB
    const int ITERS = 32;
    uint8_t *buf_a = (uint8_t *)malloc(BUF_SZ);
    uint8_t *buf_b = (uint8_t *)malloc(BUF_SZ);
    memset(buf_a, 'a', BUF_SZ);
    memset(buf_b, 'a', BUF_SZ);
    buf_a[BUF_SZ - 1] = '!';
    buf_b[BUF_SZ - 1] = '!';

    volatile size_t sink = 0;
    const double total_gb = (double)(BUF_SZ * (size_t)ITERS) / 1e9;

    // Warmup all kernels before timed ABAB rounds
    sink += find_byte(buf_a, BUF_SZ, '!');
    sink += c_find_byte_memchr(buf_a, BUF_SZ, '!');
    sink += c_find_byte_scalar(buf_a, BUF_SZ, '!');
    sink += ct_eq(buf_a, BUF_SZ, buf_b, BUF_SZ);
    sink += c_ct_eq_neon(buf_a, BUF_SZ, buf_b);
    sink += c_ct_eq_scalar(buf_a, BUF_SZ, buf_b);

    // 1. Interleaved ABAB find_byte (16 MiB x 32 = 512 MiB per sample, CLOCK_THREAD_CPUTIME_ID)
    double t_fb_al[7], t_fb_mc[7], t_fb_sc[7];
    for (int r = 0; r < 7; ++r) {
        double t0 = now_cpu_sec();
        for (int i = 0; i < ITERS; ++i) {
            __asm__ volatile("" : "+r"(buf_a) : : "memory");
            sink += find_byte(buf_a, BUF_SZ, '!');
        }
        t_fb_al[r] = now_cpu_sec() - t0;

        t0 = now_cpu_sec();
        for (int i = 0; i < ITERS; ++i) {
            __asm__ volatile("" : "+r"(buf_a) : : "memory");
            sink += c_find_byte_memchr(buf_a, BUF_SZ, '!');
        }
        t_fb_mc[r] = now_cpu_sec() - t0;

        t0 = now_cpu_sec();
        for (int i = 0; i < ITERS; ++i) {
            __asm__ volatile("" : "+r"(buf_a) : : "memory");
            sink += c_find_byte_scalar(buf_a, BUF_SZ, '!');
        }
        t_fb_sc[r] = now_cpu_sec() - t0;
    }
    printf("al_arm64_neon_find_byte_gbs=%.2f\n", total_gb / median7(t_fb_al));
    printf("c_memchr_find_byte_gbs=%.2f\n", total_gb / median7(t_fb_mc));
    printf("c_scalar_find_byte_gbs=%.2f\n", total_gb / median7(t_fb_sc));

    // 2. Interleaved ABAB constant-time ct_eq (16 MiB x 32 = 512 MiB per sample)
    double t_ct_al[7], t_ct_ne[7], t_ct_sc[7];
    for (int r = 0; r < 7; ++r) {
        double t0 = now_cpu_sec();
        for (int i = 0; i < ITERS; ++i) {
            __asm__ volatile("" : "+r"(buf_a), "+r"(buf_b) : : "memory");
            sink += ct_eq(buf_a, BUF_SZ, buf_b, BUF_SZ);
        }
        t_ct_al[r] = now_cpu_sec() - t0;

        t0 = now_cpu_sec();
        for (int i = 0; i < ITERS; ++i) {
            __asm__ volatile("" : "+r"(buf_a), "+r"(buf_b) : : "memory");
            sink += c_ct_eq_neon(buf_a, BUF_SZ, buf_b);
        }
        t_ct_ne[r] = now_cpu_sec() - t0;

        t0 = now_cpu_sec();
        for (int i = 0; i < ITERS; ++i) {
            __asm__ volatile("" : "+r"(buf_a), "+r"(buf_b) : : "memory");
            sink += c_ct_eq_scalar(buf_a, BUF_SZ, buf_b);
        }
        t_ct_sc[r] = now_cpu_sec() - t0;
    }
    printf("al_arm64_neon_ct_eq_gbs=%.2f\n", total_gb / median7(t_ct_al));
    printf("c_neon_ct_eq_gbs=%.2f\n", total_gb / median7(t_ct_ne));
    printf("c_scalar_ct_eq_gbs=%.2f\n", total_gb / median7(t_ct_sc));

    // 3. Interleaved ABAB branchless clamp + midpoint (20M calls per sample)
    const size_t NOPS = 20000000u;
    double t_cm_al[7], t_cm_c[7];
    for (int r = 0; r < 7; ++r) {
        double t0 = now_cpu_sec();
        size_t acc = 0;
        for (size_t i = 0; i < NOPS; ++i) {
            acc += (size_t)clamp((int32_t)(i & 255u), 10, 200);
            acc += midpoint(i, i + 1000u);
        }
        sink += acc;
        t_cm_al[r] = now_cpu_sec() - t0;

        t0 = now_cpu_sec();
        acc = 0;
        for (size_t i = 0; i < NOPS; ++i) {
            acc += (size_t)c_clamp((int32_t)(i & 255u), 10, 200);
            acc += c_midpoint(i, i + 1000u);
        }
        sink += acc;
        t_cm_c[r] = now_cpu_sec() - t0;
    }
    printf("al_arm64_clamp_mid_mops=%.1f\n", ((double)(NOPS * 2u) / 1e6) / median7(t_cm_al));
    printf("c_o3_clamp_mid_mops=%.1f\n", ((double)(NOPS * 2u) / 1e6) / median7(t_cm_c));

    // 4. Self-hosted `al` lexer throughput (MB/s) on 4 MiB corpus (warmup + CPU-time median of 7)
    if (argc >= 2) {
        FILE *f = fopen(argv[1], "rb");
        if (f) {
            fseek(f, 0, SEEK_END);
            long sz = ftell(f);
            fseek(f, 0, SEEK_SET);
            size_t target = 4u * 1024u * 1024u;
            uint8_t *corpus = (uint8_t *)malloc(target);
            size_t base_len = (size_t)sz;
            uint8_t *one = (uint8_t *)malloc(base_len);
            if (fread(one, 1, base_len, f) == base_len) {
                size_t filled = 0;
                while (filled + base_len <= target) {
                    memcpy(corpus + filled, one, base_len);
                    filled += base_len;
                }
                uint64_t *toks = (uint64_t *)malloc((filled + 16) * sizeof(uint64_t));
                uint8_t scratch[8] = {0};
                al_span_u8_t src_sp = { corpus, filled };
                al_span_u64_t out_sp = { toks, filled + 16 };
                al_span_u8_t scr_sp = { scratch, 8 };
                sink += lexTokenize(src_sp, &out_sp, &scr_sp);
                double t_lex[7];
                for (int r = 0; r < 7; ++r) {
                    double t0 = now_cpu_sec();
                    sink += lexTokenize(src_sp, &out_sp, &scr_sp);
                    t_lex[r] = now_cpu_sec() - t0;
                }
                printf("al_selfhosted_lex_mbs=%.1f\n", ((double)filled / 1e6) / median7(t_lex));
                free(toks);
            }
            free(one);
            free(corpus);
            fclose(f);
        }
    }

    free(buf_a);
    free(buf_b);
    return sink == 0 ? 1 : 0;
}
