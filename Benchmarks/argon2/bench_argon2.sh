#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

AL="${AL_BIN:-$HOME/.local/bin/al}"
CAEMI="$HOME/Developer/family/Aemi/Sources/CAemiArgon2"
CAEMICPU="$HOME/Developer/family/Aemi/Sources/CAemiCPU"

echo "=== Compiling Pure-al Argon2id (Lane 2 LLVM -O3 -mcpu=native) ==="
"$AL" build stdlib/crypto/argon2.al --target llvm -o "$TMP/argon2_al.ll" >/dev/null

echo "=== Compiling Rust Argon2id (rustc -O -C target-cpu=native) ==="
rustc --edition 2021 -O -C target-cpu=native Benchmarks/argon2/argon2_ref.rs -o "$TMP/argon2_rust"

cat > "$TMP/bench_c_and_al.c" <<'EOF'
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include "CAemiArgon2.h"

extern int32_t Argon2__hash(
    const uint8_t *pwd, size_t pwd_len,
    const uint8_t *salt, size_t salt_len,
    const uint8_t *sec, size_t sec_len,
    const uint8_t *ad, size_t ad_len,
    uint32_t memory_kib, uint32_t passes, uint32_t lanes,
    uint32_t variant, uint32_t threads,
    uint8_t *tag, size_t tag_len
);

static double now_ms(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC_RAW, &ts);
    return (double)ts.tv_sec * 1000.0 + (double)ts.tv_nsec * 1e-6;
}

static void blake2b_one(const uint8_t *data, size_t len, uint8_t *out, size_t out_len, int backend) {
    static const uint64_t iv[8] = {
        0x6a09e667f3bcc908ULL, 0xbb67ae8584caa73bULL, 0x3c6ef372fe94f82bULL, 0xa54ff53a5f1d36f1ULL,
        0x510e527fade682d1ULL, 0x9b05688c2b3e6c1fULL, 0x1f83d9abfb41bd6bULL, 0x5be0cd19137e2179ULL
    };
    uint64_t st[8];
    memcpy(st, iv, sizeof(st));
    st[0] ^= 0x01010000ULL | (uint64_t)out_len;
    uint64_t m[16];
    size_t off = 0;
    uint64_t total = 0;
    for (;;) {
        size_t rem = len - off;
        int last = rem <= 128;
        size_t take = last ? rem : 128;
        memset(m, 0, sizeof(m));
        memcpy(m, data + off, take);
        total += take;
        aemi_blake2b_compress(st, m, total, 0, last, backend);
        if (last) break;
        off += 128;
    }
    memcpy(out, st, out_len);
}

static void h_prime_c(const uint8_t *in, size_t in_len, uint8_t *out, size_t out_len, int backend) {
    uint8_t *pref = (uint8_t *)malloc(in_len + 4);
    uint32_t le = (uint32_t)out_len;
    memcpy(pref, &le, 4);
    memcpy(pref + 4, in, in_len);
    if (out_len <= 64) {
        blake2b_one(pref, in_len + 4, out, out_len, backend);
        free(pref);
        return;
    }
    uint8_t cur[64], nxt[64];
    blake2b_one(pref, in_len + 4, cur, 64, backend);
    free(pref);
    memcpy(out, cur, 32);
    size_t pos = 32;
    while (out_len - pos > 64) {
        blake2b_one(cur, 64, nxt, 64, backend);
        memcpy(out + pos, nxt, 32);
        memcpy(cur, nxt, 64);
        pos += 32;
    }
    blake2b_one(cur, 64, out + pos, out_len - pos, backend);
}

static void run_caemi(uint32_t mem_kib, uint32_t passes, uint32_t lanes, uint32_t threads, int backend, uint8_t tag[32]) {
    uint8_t pwd[32], salt[16];
    memset(pwd, 1, 32);
    memset(salt, 2, 16);
    uint32_t lane_len = (mem_kib / (4 * lanes)) * 4;
    size_t blocks = (size_t)lanes * (size_t)lane_len;
    uint64_t *mem = aemi_argon2_allocate(blocks);
    uint8_t h0_in[40 + 32 + 16];
    uint32_t hdr[7] = { lanes, 32, mem_kib, passes, 0x13, 2, 32 };
    memcpy(h0_in, hdr, 28);
    memcpy(h0_in + 28, pwd, 32);
    uint32_t slen = 16, z = 0;
    memcpy(h0_in + 60, &slen, 4);
    memcpy(h0_in + 64, salt, 16);
    memcpy(h0_in + 80, &z, 4);
    memcpy(h0_in + 84, &z, 4);
    uint8_t seed[64];
    blake2b_one(h0_in, sizeof(h0_in), seed, 64, backend);
    uint8_t inp[72];
    memcpy(inp, seed, 64);
    for (uint32_t ln = 0; ln < lanes; ++ln) {
        for (uint32_t col = 0; col < 2; ++col) {
            memcpy(inp + 64, &col, 4);
            memcpy(inp + 68, &ln, 4);
            h_prime_c(inp, 72, (uint8_t *)(mem + ((size_t)ln * lane_len + col) * 128), 1024, backend);
        }
    }
    aemi_argon2_fill_t fill = { mem, lanes, lane_len, passes, 2, threads, backend };
    aemi_argon2_fill(&fill);
    uint64_t last[128] = {0};
    for (uint32_t ln = 0; ln < lanes; ++ln) {
        const uint64_t *src = mem + ((size_t)ln * lane_len + lane_len - 1) * 128;
        for (int i = 0; i < 128; ++i) last[i] ^= src[i];
    }
    h_prime_c((const uint8_t *)last, 1024, tag, 32, backend);
    aemi_argon2_release(mem, blocks);
}

static void print_hex(const uint8_t tag[32]) {
    for (int i = 0; i < 32; ++i) printf("%02x", tag[i]);
}

int main(int argc, char **argv) {
    uint32_t mem_kib = (uint32_t)atoi(argv[1]);
    uint32_t passes  = (uint32_t)atoi(argv[2]);
    uint32_t lanes   = (uint32_t)atoi(argv[3]);
    uint32_t threads = (uint32_t)atoi(argv[4]);
    int iters        = atoi(argv[5]);
    const char *mode = argv[6];

    uint8_t pwd[32], salt[16], tag[32];
    memset(pwd, 1, 32);
    memset(salt, 2, 16);

    double best = 1e18;
    for (int i = -1; i < iters; ++i) {
        double t0 = now_ms();
        if (strcmp(mode, "al") == 0) {
            Argon2__hash(pwd, 32, salt, 16, NULL, 0, NULL, 0, mem_kib, passes, lanes, 2, threads, tag, 32);
        } else if (strcmp(mode, "caemi_scalar") == 0) {
            run_caemi(mem_kib, passes, lanes, threads, AEMI_CRYPTO_SCALAR, tag);
        } else {
            run_caemi(mem_kib, passes, lanes, threads, AEMI_CRYPTO_NEON_SHA3, tag);
        }
        double dt = now_ms() - t0;
        if (i >= 0 && dt < best) best = dt;
    }
    printf("%.3f ", best);
    print_hex(tag);
    printf("\n");
    return 0;
}
EOF

CC_BIN="clang"
if [ -x "/opt/homebrew/opt/llvm/bin/clang" ]; then
    CC_BIN="/opt/homebrew/opt/llvm/bin/clang"
fi
SDK_FLAGS=""
if [ "$CC_BIN" != "clang" ]; then
    SDK_FLAGS="-isysroot $(xcrun --show-sdk-path)"
fi

"$CC_BIN" $SDK_FLAGS -O3 -mcpu=native -I"$CAEMI/include" -I"$CAEMICPU/include" \
    "$TMP/bench_c_and_al.c" \
    "$TMP/argon2_al.ll" \
    "$CAEMI/aemi_argon2_fill.c" \
    "$CAEMI/aemi_argon2_scalar.c" \
    "$CAEMI/aemi_argon2_neon.c" \
    "$CAEMI/aemi_crypto_cpu.c" \
    "$CAEMI/aemi_crypto_secure.c" \
    "$CAEMICPU/aemi_cpu_features.c" \
    "$CAEMICPU/aemi_cpu_timing.c" \
    -pthread -o "$TMP/bench_bin"

echo ""
echo "=== RFC 9106 Argon2id Benchmark on Apple Silicon (best of 5 runs, bit-for-bit tag verified) ==="
printf "%-26s | %-12s | %-12s | %-12s | %-14s\n" "Workload" "al (pure)" "Rust (-O)" "CAemi scalar" "CAemi NEON+SHA3"
printf -- "---------------------------+--------------+--------------+--------------+---------------\n"

for cfg in "16384 3 4 1 5" "16384 3 4 4 5" "65536 3 4 4 5"; do
    set -- $cfg
    MEM=$1; PASS=$2; LANES=$3; TH=$4; IT=$5
    LABEL="$((MEM/1024)) MiB, t=${PASS}, p=${LANES} (${TH}T)"

    read -r AL_MS AL_TAG < <("$TMP/bench_bin" "$MEM" "$PASS" "$LANES" "$TH" "$IT" al)
    read -r RS_MS RS_TAG < <("$TMP/argon2_rust" "$MEM" "$PASS" "$LANES" "$TH" "$IT")
    read -r CS_MS CS_TAG < <("$TMP/bench_bin" "$MEM" "$PASS" "$LANES" "$TH" "$IT" caemi_scalar)
    read -r CN_MS CN_TAG < <("$TMP/bench_bin" "$MEM" "$PASS" "$LANES" "$TH" "$IT" caemi_neon)

    if [ "$AL_TAG" != "$RS_TAG" ] || [ "$AL_TAG" != "$CS_TAG" ] || [ "$AL_TAG" != "$CN_TAG" ]; then
        echo "TAG MISMATCH on $LABEL!"
        echo "  al:    $AL_TAG"
        echo "  rust:  $RS_TAG"
        echo "  caemi: $CS_TAG / $CN_TAG"
        exit 1
    fi
    printf "%-26s | %9s ms | %9s ms | %9s ms | %11s ms\n" "$LABEL" "$AL_MS" "$RS_MS" "$CS_MS" "$CN_MS"
done
echo ""
echo "All 32-byte RFC 9106 Argon2id tags matched BIT-FOR-BIT across al, Rust, CAemi scalar, and CAemi NEON+SHA3!"
