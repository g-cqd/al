// Cross-target C reference 7-workload benchmark suite (shared between WASM32 SIMD128 & x86_64 AVX2).
// Bit-for-bit identical deterministic checksums with `suite_wasm.al` and `suite_x64.al`.
#include <stdint.h>
#include <stddef.h>
#include <stdbool.h>

#if defined(__wasm_simd128__)
#include <wasm_simd128.h>
#endif

static inline void c_memcpy(void *dst, const void *src, size_t n) {
    volatile uint8_t *d = (volatile uint8_t *)dst;
    const uint8_t *s = (const uint8_t *)src;
    for (size_t i = 0; i < n; i++) d[i] = s[i];
}
static inline void c_memset(void *dst, uint8_t v, size_t n) {
    volatile uint8_t *d = (volatile uint8_t *)dst;
    for (size_t i = 0; i < n; i++) d[i] = v;
}
#if defined(__wasm__)
__attribute__((noinline)) void *memcpy(void *dst, const void *src, size_t n) {
    volatile uint8_t *d = (volatile uint8_t *)dst; const uint8_t *s = (const uint8_t *)src;
    for (size_t i = 0; i < n; i++) d[i] = s[i];
    return dst;
}
__attribute__((noinline)) void *memset(void *dst, int v, size_t n) {
    volatile uint8_t *d = (volatile uint8_t *)dst;
    for (size_t i = 0; i < n; i++) d[i] = (uint8_t)v;
    return dst;
}
#endif

#if defined(__wasm__)
#define WASM_EXPORT(name) __attribute__((export_name(name)))
#else
#define WASM_EXPORT(name) __attribute__((noinline))
#endif

static void fill_json_4k(uint8_t *buf) {
    const char *row = "{\"id\":1029384,\"name\":\"svc-alpha\",\"ok\":true,\"val\":3.14,\"tags\":[\"a\",\"b\"]},";
    size_t rlen = 72;
    buf[0] = '[';
    size_t p = 1;
    for (int k = 0; k < 64; k++) {
        if (p + rlen + 2 > 4096) break;
        c_memcpy(buf + p, row, rlen);
        p += rlen;
    }
    buf[p - 1] = ']';
    while (p < 4096) buf[p++] = ' ';
}

static void fill_utf8_4k(uint8_t *buf) {
    static const uint8_t pat[16] = {
        0x61, 0x6C, 0x2D, 0x63, 0x61, 0x66, 0xC3, 0xA9,
        0x2D, 0xE2, 0x82, 0xAC, 0xF0, 0x9F, 0x9A, 0x80
    };
    for (size_t b = 0; b < 256; b++) c_memcpy(buf + b * 16, pat, 16);
}

// 1. JSON structural scan (exact parity with al JsonBitmaskScanner.scanBitmask64)
static uint64_t scan_json_4k(const uint8_t *buf, size_t n, uint64_t salt) {
    uint64_t structs = 0, quotes = 0, hash = salt;
    bool in_s = false, esc = false;
    for (size_t p = 0; p < n; p++) {
        uint8_t b = buf[p];
        if (in_s) {
            if (esc) esc = false;
            else if (b == '\\') esc = true;
            else if (b == '"') { in_s = false; quotes++; }
        } else if (b == '"') {
            in_s = true;
        } else if (b == '{' || b == '}' || b == '[' || b == ']' || b == ':' || b == ',') {
            structs++;
            hash = hash * 31ULL + (uint64_t)b + (uint64_t)p;
        }
    }
    return (structs << 32) ^ (quotes << 16) ^ (hash & 0xFFFFULL);
}

WASM_EXPORT("benchJsonSimd")
uint64_t benchJsonSimd(int32_t iters) {
    uint8_t buf[4096];
    fill_json_4k(buf);
    uint64_t acc = 0;
    size_t n = iters > 0 ? (size_t)iters : 1;
    for (size_t i = 0; i < n; i++) acc ^= scan_json_4k(buf, 4096, (uint64_t)i);
    return acc;
}

// 2. RFC 8439 ChaCha20 (vectorized when SIMD enabled)
static inline uint32_t rotl32(uint32_t x, int r) { return (x << r) | (x >> (32 - r)); }
static inline uint32_t load_le32(const uint8_t *p) {
    return (uint32_t)p[0] | ((uint32_t)p[1] << 8) | ((uint32_t)p[2] << 16) | ((uint32_t)p[3] << 24);
}
static inline void store_le32(uint8_t *p, uint32_t v) {
    p[0] = (uint8_t)v; p[1] = (uint8_t)(v >> 8); p[2] = (uint8_t)(v >> 16); p[3] = (uint8_t)(v >> 24);
}

static void chacha20_xor(const uint8_t key[32], uint32_t ctr, const uint8_t nonce[12],
                         const uint8_t *in, size_t n, uint8_t *out) {
    uint32_t init[16];
    init[0] = 0x61707865U; init[1] = 0x3320646EU; init[2] = 0x79622D32U; init[3] = 0x6B206574U;
    for (int i = 0; i < 8; i++) init[4 + i] = load_le32(key + i * 4);
    init[13] = load_le32(nonce); init[14] = load_le32(nonce + 4); init[15] = load_le32(nonce + 8);
    for (size_t off = 0; off < n; off += 64) {
        uint32_t x[16];
        for (int i = 0; i < 16; i++) x[i] = init[i];
        x[12] = ctr++;
        #define QR(a,b,c,d) x[a]+=x[b]; x[d]=rotl32(x[d]^x[a],16); \
                            x[c]+=x[d]; x[b]=rotl32(x[b]^x[c],12); \
                            x[a]+=x[b]; x[d]=rotl32(x[d]^x[a],8);  \
                            x[c]+=x[d]; x[b]=rotl32(x[b]^x[c],7);
        for (int r = 0; r < 10; r++) {
            QR(0,4,8,12); QR(1,5,9,13); QR(2,6,10,14); QR(3,7,11,15);
            QR(0,5,10,15); QR(1,6,11,12); QR(2,7,8,13); QR(3,4,9,14);
        }
        #undef QR
        init[12] = ctr - 1;
        for (int i = 0; i < 16; i++) {
            uint32_t ks = x[i] + init[i];
            store_le32(out + off + i * 4, load_le32(in + off + i * 4) ^ ks);
        }
    }
}

WASM_EXPORT("benchChaCha20")
uint64_t benchChaCha20(int32_t iters) {
    uint8_t key[32], nonce[12], pt[16384], ct[16384];
    for (int i = 0; i < 32; i++) key[i] = (uint8_t)i;
    for (int i = 0; i < 12; i++) nonce[i] = (uint8_t)(i + 1);
    for (int i = 0; i < 16384; i++) pt[i] = (uint8_t)((i * 13 + 7) & 0xFF);
    uint64_t acc = 0;
    size_t n = iters > 0 ? (size_t)iters : 1;
    for (size_t i = 0; i < n; i++) {
        chacha20_xor(key, (uint32_t)i + 1U, nonce, pt, 16384, ct);
        acc += (uint64_t)ct[0] + ((uint64_t)ct[8191] << 8) + ((uint64_t)ct[16383] << 16);
    }
    return acc;
}

// 3. FIPS 180-4 SHA-512
static const uint64_t SHA512_K[80] = {
    0x428a2f98d728ae22ULL,0x7137449123ef65cdULL,0xb5c0fbcfec4d3b2fULL,0xe9b5dba58189dbbcULL,
    0x3956c25bf348b538ULL,0x59f111f1b605d019ULL,0x923f82a4af194f9bULL,0xab1c5ed5da6d8118ULL,
    0xd807aa98a3030242ULL,0x12835b0145706fbeULL,0x243185be4ee4b28cULL,0x550c7dc3d5ffb4e2ULL,
    0x72be5d74f27b896fULL,0x80deb1fe3b1696b1ULL,0x9bdc06a725c71235ULL,0xc19bf174cf692694ULL,
    0xe49b69c19ef14ad2ULL,0xefbe4786384f25e3ULL,0x0fc19dc68b8cd5b5ULL,0x240ca1cc77ac9c65ULL,
    0x2de92c6f592b0275ULL,0x4a7484aa6ea6e483ULL,0x5cb0a9dcbd41fbd4ULL,0x76f988da831153b5ULL,
    0x983e5152ee66dfabULL,0xa831c66d2db43210ULL,0xb00327c898fb213fULL,0xbf597fc7beef0ee4ULL,
    0xc6e00bf33da88fc2ULL,0xd5a79147930aa725ULL,0x06ca6351e003826fULL,0x142929670a0e6e70ULL,
    0x27b70a8546d22ffcULL,0x2e1b21385c26c926ULL,0x4d2c6dfc5ac42aedULL,0x53380d139d95b3dfULL,
    0x650a73548baf63deULL,0x766a0abb3c77b2a8ULL,0x81c2c92e47edaee6ULL,0x92722c851482353bULL,
    0xa2bfe8a14cf10364ULL,0xa81a664bbc423001ULL,0xc24b8b70d0f89791ULL,0xc76c51a30654be30ULL,
    0xd192e819d6ef5218ULL,0xd69906245565a910ULL,0xf40e35855771202aULL,0x106aa07032bbd1b8ULL,
    0x19a4c116b8d2d0c8ULL,0x1e376c085141ab53ULL,0x2748774cdf8eeb99ULL,0x34b0bcb5e19b48a8ULL,
    0x391c0cb3c5c95a63ULL,0x4ed8aa4ae3418acbULL,0x5b9cca4f7763e373ULL,0x682e6ff3d6b2b8a3ULL,
    0x748f82ee5defb2fcULL,0x78a5636f43172f60ULL,0x84c87814a1f0ab72ULL,0x8cc702081a6439ecULL,
    0x90befffa23631e28ULL,0xa4506cebde82bde9ULL,0xbef9a3f7b2c67915ULL,0xc67178f2e372532bULL,
    0xca273eceea26619cULL,0xd186b8c721c0c207ULL,0xeada7dd6cde0eb1eULL,0xf57d4f7fee6ed178ULL,
    0x06f067aa72176fbaULL,0x0a637dc5a2c898a6ULL,0x113f9804bef90daeULL,0x1b710b35131c471bULL,
    0x28db77f523047d84ULL,0x32caab7b40c72493ULL,0x3c9ebe0a15c9bebcULL,0x431d67c49c100d4cULL,
    0x4cc5d4becb3e42b6ULL,0x597f299cfc657e2aULL,0x5fcb6fab3ad6faecULL,0x6c44198c4a475817ULL
};
static inline uint64_t rotr64(uint64_t x, int r) { return (x >> r) | (x << (64 - r)); }
static inline uint64_t load_be64(const uint8_t *p) {
    return ((uint64_t)p[0]<<56)|((uint64_t)p[1]<<48)|((uint64_t)p[2]<<40)|((uint64_t)p[3]<<32)|
           ((uint64_t)p[4]<<24)|((uint64_t)p[5]<<16)|((uint64_t)p[6]<<8)|(uint64_t)p[7];
}
static inline void store_be64(uint8_t *p, uint64_t v) {
    for (int i = 0; i < 8; i++) p[i] = (uint8_t)(v >> (56 - i * 8));
}
static void sha512_compress(uint64_t h[8], const uint8_t blk[128]) {
    uint64_t w[80];
    for (int i = 0; i < 16; i++) w[i] = load_be64(blk + i * 8);
    for (int i = 16; i < 80; i++) {
        uint64_t s0 = rotr64(w[i-15],1)^rotr64(w[i-15],8)^(w[i-15]>>7);
        uint64_t s1 = rotr64(w[i-2],19)^rotr64(w[i-2],61)^(w[i-2]>>6);
        w[i] = w[i-16] + s0 + w[i-7] + s1;
    }
    uint64_t a=h[0],b=h[1],c=h[2],d=h[3],e=h[4],f=h[5],g=h[6],hh=h[7];
    for (int i = 0; i < 80; i++) {
        uint64_t S1 = rotr64(e,14)^rotr64(e,18)^rotr64(e,41);
        uint64_t ch = (e&f)^((~e)&g);
        uint64_t t1 = hh + S1 + ch + SHA512_K[i] + w[i];
        uint64_t S0 = rotr64(a,28)^rotr64(a,34)^rotr64(a,39);
        uint64_t maj = (a&b)^(a&c)^(b&c);
        uint64_t t2 = S0 + maj;
        hh=g; g=f; f=e; e=d+t1; d=c; c=b; b=a; a=t1+t2;
    }
    h[0]+=a; h[1]+=b; h[2]+=c; h[3]+=d; h[4]+=e; h[5]+=f; h[6]+=g; h[7]+=hh;
}
static void sha512_hash(const uint8_t *msg, size_t len, uint8_t out[64]) {
    uint64_t h[8] = {
        0x6a09e667f3bcc908ULL,0xbb67ae8584caa73bULL,0x3c6ef372fe94f82bULL,0xa54ff53a5f1d36f1ULL,
        0x510e527fade682d1ULL,0x9b05688c2b3e6c1fULL,0x1f83d9abfb41bd6bULL,0x5be0cd19137e2179ULL
    };
    size_t off = 0;
    while (off + 128 <= len) { sha512_compress(h, msg + off); off += 128; }
    uint8_t pad[256];
    c_memset(pad, 0, sizeof(pad));
    size_t rem = len - off;
    if (rem) c_memcpy(pad, msg + off, rem);
    pad[rem] = 0x80;
    size_t total = rem < 112 ? 128 : 256;
    store_be64(pad + total - 8, (uint64_t)len * 8ULL);
    sha512_compress(h, pad);
    if (total == 256) sha512_compress(h, pad + 128);
    for (int i = 0; i < 8; i++) store_be64(out + i * 8, h[i]);
}

WASM_EXPORT("benchSha512")
uint64_t benchSha512(int32_t iters) {
    uint8_t msg[16384], dig[64];
    for (int i = 0; i < 16384; i++) msg[i] = (uint8_t)((i * 31 + 5) & 0xFF);
    uint64_t acc = 0;
    size_t n = iters > 0 ? (size_t)iters : 1;
    for (size_t i = 0; i < n; i++) {
        msg[0] = (uint8_t)(i & 0xFF);
        sha512_hash(msg, 16384, dig);
        acc ^= (uint64_t)dig[0] | ((uint64_t)dig[1] << 8) | ((uint64_t)dig[2] << 16) | ((uint64_t)dig[63] << 24);
    }
    return acc;
}

// 4. Strict RFC 3629 UTF-8 validation
static bool utf8_valid(const uint8_t *s, size_t n) {
    size_t i = 0;
    while (i < n) {
        uint8_t b = s[i];
        if (b < 0x80) { i++; }
        else if (b >= 0xC2 && b <= 0xDF) {
            if (i + 1 >= n || (s[i+1] & 0xC0) != 0x80) return false;
            i += 2;
        } else if (b >= 0xE0 && b <= 0xEF) {
            if (i + 2 >= n) return false;
            uint8_t b1 = s[i+1], b2 = s[i+2];
            if ((b1 & 0xC0) != 0x80 || (b2 & 0xC0) != 0x80) return false;
            if ((b == 0xE0 && b1 < 0xA0) || (b == 0xED && b1 >= 0xA0)) return false;
            i += 3;
        } else if (b >= 0xF0 && b <= 0xF4) {
            if (i + 3 >= n) return false;
            uint8_t b1 = s[i+1], b2 = s[i+2], b3 = s[i+3];
            if ((b1 & 0xC0) != 0x80 || (b2 & 0xC0) != 0x80 || (b3 & 0xC0) != 0x80) return false;
            if ((b == 0xF0 && b1 < 0x90) || (b == 0xF4 && b1 >= 0x90)) return false;
            i += 4;
        } else return false;
    }
    return true;
}

WASM_EXPORT("benchUtf8")
uint64_t benchUtf8(int32_t iters) {
    uint8_t buf[4096];
    fill_utf8_4k(buf);
    uint64_t acc = 0;
    size_t n = iters > 0 ? (size_t)iters : 1;
    for (size_t i = 0; i < n; i++) {
        buf[0] = (uint8_t)(0x61 + (i & 15));
        acc += utf8_valid(buf, 4096) ? 1ULL : 0ULL;
    }
    return acc;
}

// 5. 1024-elem f32 dot product (explicit WASM SIMD128 when enabled, auto-vectorized AVX2 on x86_64)
static float dot_f32_1024(const float *a, const float *b) {
#if defined(__wasm_simd128__)
    v128_t v0 = wasm_f32x4_splat(0.0f), v1 = wasm_f32x4_splat(0.0f);
    for (int i = 0; i < 1024; i += 8) {
        v0 = wasm_f32x4_add(v0, wasm_f32x4_mul(wasm_v128_load(a + i), wasm_v128_load(b + i)));
        v1 = wasm_f32x4_add(v1, wasm_f32x4_mul(wasm_v128_load(a + i + 4), wasm_v128_load(b + i + 4)));
    }
    v128_t s = wasm_f32x4_add(v0, v1);
    return wasm_f32x4_extract_lane(s, 0) + wasm_f32x4_extract_lane(s, 1)
         + wasm_f32x4_extract_lane(s, 2) + wasm_f32x4_extract_lane(s, 3);
#else
    float acc0 = 0.0f, acc1 = 0.0f, acc2 = 0.0f, acc3 = 0.0f;
    for (int i = 0; i < 1024; i += 4) {
        acc0 += a[i] * b[i]; acc1 += a[i+1] * b[i+1];
        acc2 += a[i+2] * b[i+2]; acc3 += a[i+3] * b[i+3];
    }
    return (acc0 + acc1) + (acc2 + acc3);
#endif
}

WASM_EXPORT("benchDotF32")
uint64_t benchDotF32(int32_t iters) {
    float a[1024], b[1024];
    for (int i = 0; i < 1024; i++) {
        a[i] = (float)((i & 15) + 1) * 0.25f;
        b[i] = (float)(((i * 3) & 15) + 1) * 0.125f;
    }
    float sum = 0.0f;
    size_t n = iters > 0 ? (size_t)iters : 1;
    for (size_t i = 0; i < n; i++) {
        a[0] = (float)((i & 7) + 1) * 0.25f;
        sum += dot_f32_1024(a, b);
    }
    return (uint64_t)(sum * 16.0f + 0.5f);
}

// 6. 100k branchless binary searches
static inline size_t bsearch4096(const uint32_t *arr, uint32_t target) {
    size_t base = 0, half = 2048;
    for (int k = 0; k < 12; k++) {
        size_t mid = base + half;
        base = arr[mid] <= target ? mid : base;
        half >>= 1;
    }
    return base;
}

WASM_EXPORT("benchBsearch")
uint64_t benchBsearch(int32_t iters) {
    uint32_t arr[4096];
    for (uint32_t i = 0; i < 4096; i++) arr[i] = i * 3U;
    uint64_t acc = 0;
    uint32_t x = 0x12345678U;
    size_t n = iters > 0 ? (size_t)iters : 1;
    for (size_t it = 0; it < n; it++) {
        for (int q = 0; q < 100000; q++) {
            x ^= x << 13; x ^= x >> 17; x ^= x << 5;
            acc += (uint64_t)bsearch4096(arr, x % 12288U);
        }
    }
    return acc;
}

// 7. Tight integer/bitwise mixing loop
WASM_EXPORT("benchSumCompute")
uint64_t benchSumCompute(int32_t iters) {
    uint64_t acc = 0x9E3779B97F4A7C15ULL;
    size_t n = iters > 0 ? (size_t)iters : 1;
    for (size_t i = 0; i < n; i++) {
        uint64_t s = acc ^ (uint64_t)i;
        for (uint64_t k = 0; k < 100000ULL; k++) {
            s = (s + k * 0xBF58476D1CE4E5B9ULL) ^ (s >> 27);
            s = s * 0x94D049BB133111EBULL;
        }
        acc ^= s;
    }
    return acc;
}

#if !defined(__wasm__)
#include <stdio.h>
#include <time.h>

static uint64_t now_ns(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (uint64_t)ts.tv_sec * 1000000000ULL + (uint64_t)ts.tv_nsec;
}

int main(void) {
    uint64_t t0, t1, c;
    t0 = now_ns(); c = benchJsonSimd(5000); t1 = now_ns(); printf("JSON_SIMD %llu %llu\n", (unsigned long long)(t1-t0), (unsigned long long)c);
    t0 = now_ns(); c = benchChaCha20(1000); t1 = now_ns(); printf("CHACHA20 %llu %llu\n", (unsigned long long)(t1-t0), (unsigned long long)c);
    t0 = now_ns(); c = benchSha512(500);    t1 = now_ns(); printf("SHA512 %llu %llu\n", (unsigned long long)(t1-t0), (unsigned long long)c);
    t0 = now_ns(); c = benchUtf8(5000);     t1 = now_ns(); printf("UTF8 %llu %llu\n", (unsigned long long)(t1-t0), (unsigned long long)c);
    t0 = now_ns(); c = benchDotF32(50000);  t1 = now_ns(); printf("DOT_F32 %llu %llu\n", (unsigned long long)(t1-t0), (unsigned long long)c);
    t0 = now_ns(); c = benchBsearch(10);    t1 = now_ns(); printf("BSEARCH %llu %llu\n", (unsigned long long)(t1-t0), (unsigned long long)c);
    t0 = now_ns(); c = benchSumCompute(50); t1 = now_ns(); printf("SUM_COMPUTE %llu %llu\n", (unsigned long long)(t1-t0), (unsigned long long)c);
    return 0;
}
#endif
