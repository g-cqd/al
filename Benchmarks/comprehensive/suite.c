#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

#define LOG_BYTES    33554432UL
#define JSON_BYTES   16777216UL
#define TS_COUNT     262144UL
#define QUERY_COUNT  2000000UL
#define PROTO_COUNT  500000UL
#define SORT_COUNT   500000UL
#define MAT_N        160UL
#define MAT_REPS     8UL
#define CHACHA_BYTES 16777216UL

static inline uint64_t now_ns(void) {
    struct timespec ts;
#if defined(__APPLE__)
    clock_gettime(CLOCK_UPTIME_RAW, &ts);
#else
    clock_gettime(CLOCK_MONOTONIC, &ts);
#endif
    return (uint64_t)ts.tv_sec * 1000000000ULL + (uint64_t)ts.tv_nsec;
}

static inline uint64_t splitmix64(uint64_t *state) {
    *state += 0x9E3779B97F4A7C15ULL;
    uint64_t z = *state;
    z = (z ^ (z >> 30)) * 0xBF58476D1CE4E5B9ULL;
    z = (z ^ (z >> 27)) * 0x94D049BB133111EBULL;
    return z ^ (z >> 31);
}

static inline uint32_t rotl32(uint32_t x, uint32_t n) { return (x << n) | (x >> (32U - n)); }

static __attribute__((noinline)) uint64_t scan_logs(const uint8_t *buf, size_t n, uint64_t salt) {
    uint64_t lines = 0, err5xx = 0, acc = salt;
    for (size_t i = 0; i < n; ++i) {
        uint8_t b = buf[i];
        if (b == 10) {
            lines++;
            acc += (uint64_t)i;
        } else if (b == 53 && i > 0 && i + 2 < n && buf[i - 1] == 32) {
            uint8_t d1 = buf[i + 1], d2 = buf[i + 2];
            if (d1 >= 48 && d1 <= 57 && d2 >= 48 && d2 <= 57) {
                err5xx++;
                acc ^= (uint64_t)i;
            }
        }
    }
    return (lines << 32) ^ (err5xx << 16) ^ (acc & 0xFFFFFFFFULL);
}

static __attribute__((noinline)) uint64_t scan_json(const uint8_t *buf, size_t n, uint64_t salt) {
    int in_str = 0, esc = 0;
    uint64_t structural = 0, strings = 0, pos_hash = salt;
    for (size_t i = 0; i < n; ++i) {
        uint8_t b = buf[i];
        if (in_str) {
            if (esc) esc = 0;
            else if (b == 92) esc = 1;
            else if (b == 34) { in_str = 0; strings++; }
        } else if (b == 34) {
            in_str = 1;
        } else if (b == 123 || b == 125 || b == 91 || b == 93 || b == 58 || b == 44) {
            structural++;
            pos_hash = (pos_hash * 31ULL) + (uint64_t)i + (uint64_t)b;
        }
    }
    return (structural << 32) ^ (strings << 16) ^ (pos_hash & 0xFFFFFFFFULL);
}

static __attribute__((noinline)) uint64_t fnv1a64(const uint8_t *buf, size_t n, uint64_t salt) {
    uint64_t h = 0xCBF29CE484222325ULL ^ salt;
    for (size_t i = 0; i < n; ++i) h = (h ^ (uint64_t)buf[i]) * 0x00000100000001B3ULL;
    return h;
}

static __attribute__((noinline)) uint64_t query_timestamps(const uint64_t *ts, size_t n, const uint64_t *queries, size_t qn, uint64_t salt) {
    uint64_t acc = salt;
    for (size_t qi = 0; qi < qn; ++qi) {
        uint64_t target = queries[qi];
        size_t lo = 0, hi = n;
        while (lo < hi) {
            size_t mid = lo + ((hi - lo) >> 1);
            if (ts[mid] < target) lo = mid + 1;
            else hi = mid;
        }
        acc = (acc * 131ULL) + (uint64_t)lo + (lo < n ? ts[lo] : 0ULL);
    }
    return acc;
}

static inline size_t put_varint(uint8_t *buf, size_t cap, size_t pos, uint64_t v) {
    for (int i = 0; i < 10; ++i) {
        if (v < 0x80ULL) {
            if (pos < cap) buf[pos++] = (uint8_t)v;
            break;
        }
        if (pos < cap) buf[pos++] = (uint8_t)((v & 0x7FULL) | 0x80ULL);
        v >>= 7;
    }
    return pos;
}

static inline size_t read_varint(const uint8_t *buf, size_t pos, size_t end, uint64_t *out_val) {
    uint64_t v = 0, sh = 0;
    for (int i = 0; i < 10 && pos < end; ++i) {
        uint8_t b = buf[pos++];
        v |= (uint64_t)(b & 0x7FU) << sh;
        if ((b & 0x80U) == 0) break;
        sh += 7;
    }
    *out_val = v;
    return pos;
}

static __attribute__((noinline)) uint64_t bench_proto_wire(uint8_t *wire, size_t cap, size_t count) {
    size_t p = 0;
    uint64_t seed = 0x517CC1B727220A95ULL;
    for (size_t i = 0; i < count; ++i) {
        uint64_t id = splitmix64(&seed) & 0x0FFFFFFFULL;
        int64_t delta = (int64_t)(splitmix64(&seed) & 0xFFFFFFFFULL) - 0x7FFFFFFFLL;
        uint64_t ts = splitmix64(&seed);
        uint64_t zz = ((uint64_t)delta << 1) ^ (uint64_t)(delta >> 63);
        if (p < cap) wire[p++] = 0x08;
        p = put_varint(wire, cap, p, id);
        if (p < cap) wire[p++] = 0x10;
        p = put_varint(wire, cap, p, zz);
        if (p + 9 <= cap) {
            wire[p++] = 0x19;
            for (int k = 0; k < 8; ++k) wire[p + (size_t)k] = (uint8_t)((ts >> (k * 8)) & 0xFFU);
            p += 8;
        }
    }
    size_t r = 0;
    uint64_t acc = (uint64_t)p;
    uint64_t val = 0;
    while (r < p) {
        uint8_t tag = wire[r++];
        if (tag == 0x08) {
            r = read_varint(wire, r, p, &val);
            acc = (acc * 131ULL) + val;
        } else if (tag == 0x10) {
            r = read_varint(wire, r, p, &val);
            uint64_t d = (val >> 1) ^ (0ULL - (val & 1ULL));
            acc ^= d;
        } else if (tag == 0x19 && r + 8 <= p) {
            uint64_t v64 = 0;
            for (int k = 0; k < 8; ++k) v64 |= (uint64_t)wire[r + (size_t)k] << (k * 8);
            r += 8;
            acc += v64;
        } else {
            break;
        }
    }
    return acc;
}

static void radix_pass(const uint64_t *src, uint64_t *dst, size_t n, uint64_t shift, uint32_t counts[256]) {
    memset(counts, 0, 256 * sizeof(uint32_t));
    for (size_t i = 0; i < n; ++i) counts[(src[i] >> shift) & 0xFFU]++;
    uint32_t sum = 0;
    for (int b = 0; b < 256; ++b) { uint32_t c = counts[b]; counts[b] = sum; sum += c; }
    for (size_t i = 0; i < n; ++i) {
        uint64_t v = src[i];
        dst[counts[(v >> shift) & 0xFFU]++] = v;
    }
}

static __attribute__((noinline)) uint64_t bench_radix_sort(uint64_t *a, uint64_t *b, size_t n) {
    uint32_t counts[256];
    for (int pass = 0; pass < 4; ++pass) {
        uint64_t sh0 = (uint64_t)(pass * 16);
        radix_pass(a, b, n, sh0, counts);
        radix_pass(b, a, n, sh0 + 8, counts);
    }
    uint64_t acc = 0, sorted_ok = 1;
    for (size_t i = 0; i < n; ++i) {
        if (i > 0 && a[i - 1] > a[i]) sorted_ok = 0;
        acc = (acc * 31ULL) ^ a[i];
    }
    return acc ^ sorted_ok;
}

static __attribute__((noinline)) uint64_t bench_matmul(const double *a, const double *b, double *c, size_t n, size_t reps) {
    uint64_t acc = 0;
    for (size_t rep = 0; rep < reps; ++rep) {
        memset(c, 0, n * n * sizeof(double));
        for (size_t i = 0; i < n; ++i) {
            size_t row = i * n;
            for (size_t k = 0; k < n; ++k) {
                double aik = a[row + k];
                size_t boff = k * n;
                for (size_t j = 0; j < n; ++j) c[row + j] += aik * b[boff + j];
            }
        }
        uint64_t sum = 0;
        for (size_t idx = 0; idx < n * n; ++idx) sum += (uint64_t)c[idx];
        acc = (acc * 131ULL) + sum + (uint64_t)rep;
    }
    return acc;
}

static inline void qr(uint32_t s[16], int a, int b, int c, int d) {
    s[a] += s[b]; s[d] = rotl32(s[d] ^ s[a], 16);
    s[c] += s[d]; s[b] = rotl32(s[b] ^ s[c], 12);
    s[a] += s[b]; s[d] = rotl32(s[d] ^ s[a], 8);
    s[c] += s[d]; s[b] = rotl32(s[b] ^ s[c], 7);
}

static __attribute__((noinline)) uint64_t bench_chacha20(uint8_t *buf, size_t n) {
    uint32_t init_st[16] = {
        0x61707865U, 0x3320646EU, 0x79622D32U, 0x6B206574U,
        0, 0, 0, 0, 0, 0, 0, 0,
        1U, 0x09000000U, 0x4A000000U, 0U
    };
    for (uint32_t i = 0; i < 8; ++i) init_st[4 + i] = 0x03020100U + i * 0x04040404U;
    uint32_t st[16];
    size_t blocks = n / 64;
    for (size_t blk = 0; blk < blocks; ++blk) {
        memcpy(st, init_st, sizeof(st));
        st[12] = (uint32_t)(blk + 1);
        for (int r = 0; r < 10; ++r) {
            qr(st, 0, 4, 8, 12); qr(st, 1, 5, 9, 13); qr(st, 2, 6, 10, 14); qr(st, 3, 7, 11, 15);
            qr(st, 0, 5, 10, 15); qr(st, 1, 6, 11, 12); qr(st, 2, 7, 8, 13); qr(st, 3, 4, 9, 14);
        }
        size_t base = blk * 64;
        for (size_t w = 0; w < 16; ++w) {
            uint32_t ks = st[w] + (w == 12 ? (uint32_t)(blk + 1) : init_st[w]);
            size_t off = base + w * 4;
            uint32_t v = (uint32_t)buf[off] | ((uint32_t)buf[off + 1] << 8) | ((uint32_t)buf[off + 2] << 16) | ((uint32_t)buf[off + 3] << 24);
            v ^= ks;
            buf[off] = (uint8_t)(v & 0xFFU);
            buf[off + 1] = (uint8_t)((v >> 8) & 0xFFU);
            buf[off + 2] = (uint8_t)((v >> 16) & 0xFFU);
            buf[off + 3] = (uint8_t)((v >> 24) & 0xFFU);
        }
    }
    uint64_t h = 0xCBF29CE484222325ULL;
    for (size_t i = 0; i < n; i += 64) h = (h ^ (uint64_t)buf[i]) * 0x00000100000001B3ULL;
    return h;
}

static void fill_log(uint8_t *buf, size_t n) {
    const char *ok = "2026-04-12T10:15:30Z GET /api/v1/orders/98412 200 1421\n";
    const char *err = "2026-04-12T10:15:31Z POST /api/v1/checkout 503 88420\n";
    size_t ok_l = strlen(ok), err_l = strlen(err), pos = 0;
    uint64_t row = 0;
    while (pos < n) {
        const char *line = ((row & 7ULL) == 5ULL) ? err : ok;
        size_t ln = ((row & 7ULL) == 5ULL) ? err_l : ok_l;
        size_t take = (n - pos < ln) ? (n - pos) : ln;
        memcpy(buf + pos, line, take);
        pos += take;
        row++;
    }
}

static void fill_json(uint8_t *buf, size_t n) {
    const char *rec = "{\"id\":48219,\"service\":\"edge-gw\",\"msg\":\"ok \\\"quoted\\\" path\",\"lat_us\":312,\"tags\":[\"prod\",\"eu\"]},";
    size_t rl = strlen(rec), pos = 0;
    while (pos < n) {
        size_t take = (n - pos < rl) ? (n - pos) : rl;
        memcpy(buf + pos, rec, take);
        pos += take;
    }
}

int main(void) {
    uint8_t *log_buf = (uint8_t *)malloc(LOG_BYTES);
    uint8_t *json_buf = (uint8_t *)malloc(JSON_BYTES);
    uint64_t *ts = (uint64_t *)malloc(TS_COUNT * sizeof(uint64_t));
    uint64_t *queries = (uint64_t *)malloc(QUERY_COUNT * sizeof(uint64_t));
    uint8_t *wire = (uint8_t *)malloc(16777216UL);
    uint64_t *sort_a = (uint64_t *)malloc(SORT_COUNT * sizeof(uint64_t));
    uint64_t *sort_b = (uint64_t *)malloc(SORT_COUNT * sizeof(uint64_t));
    double *mat_a = (double *)malloc(MAT_N * MAT_N * sizeof(double));
    double *mat_b = (double *)malloc(MAT_N * MAT_N * sizeof(double));
    double *mat_c = (double *)malloc(MAT_N * MAT_N * sizeof(double));
    uint8_t *cc_buf = (uint8_t *)malloc(CHACHA_BYTES);

    fill_log(log_buf, LOG_BYTES);
    fill_json(json_buf, JSON_BYTES);
    uint64_t seed = 0x243F6A8885A308D3ULL, cur = 1700000000ULL;
    for (size_t i = 0; i < TS_COUNT; ++i) { cur += (splitmix64(&seed) & 255ULL) + 1ULL; ts[i] = cur; }
    uint64_t span_ts = cur - 1700000000ULL + 64ULL;
    for (size_t i = 0; i < QUERY_COUNT; ++i) queries[i] = 1700000000ULL + (splitmix64(&seed) % span_ts);
    for (size_t i = 0; i < SORT_COUNT; ++i) sort_a[i] = splitmix64(&seed);
    for (size_t i = 0; i < MAT_N; ++i) {
        for (size_t j = 0; j < MAT_N; ++j) {
            mat_a[i * MAT_N + j] = (double)((i * 7 + j * 13) & 7UL);
            mat_b[i * MAT_N + j] = (double)((i * 11 + j * 5 + 3) & 7UL);
        }
    }
    for (size_t i = 0; i < CHACHA_BYTES; ++i) cc_buf[i] = (uint8_t)((i * 37 + 11) & 0xFFU);

    uint64_t total = 0, t0, dt, chk;
    t0 = now_ns(); chk = scan_logs(log_buf, LOG_BYTES, 0); dt = now_ns() - t0; total += dt;
    printf("WORKLOAD=LOG NS=%llu CHK=%llu\n", (unsigned long long)dt, (unsigned long long)chk);
    t0 = now_ns(); chk = scan_json(json_buf, JSON_BYTES, 0); dt = now_ns() - t0; total += dt;
    printf("WORKLOAD=JSON NS=%llu CHK=%llu\n", (unsigned long long)dt, (unsigned long long)chk);
    t0 = now_ns(); chk = fnv1a64(log_buf, LOG_BYTES, 0); dt = now_ns() - t0; total += dt;
    printf("WORKLOAD=HASH NS=%llu CHK=%llu\n", (unsigned long long)dt, (unsigned long long)chk);
    t0 = now_ns(); chk = query_timestamps(ts, TS_COUNT, queries, QUERY_COUNT, 0); dt = now_ns() - t0; total += dt;
    printf("WORKLOAD=BSEARCH NS=%llu CHK=%llu\n", (unsigned long long)dt, (unsigned long long)chk);
    t0 = now_ns(); chk = bench_proto_wire(wire, 16777216UL, PROTO_COUNT); dt = now_ns() - t0; total += dt;
    printf("WORKLOAD=PROTO NS=%llu CHK=%llu\n", (unsigned long long)dt, (unsigned long long)chk);
    t0 = now_ns(); chk = bench_radix_sort(sort_a, sort_b, SORT_COUNT); dt = now_ns() - t0; total += dt;
    printf("WORKLOAD=SORT NS=%llu CHK=%llu\n", (unsigned long long)dt, (unsigned long long)chk);
    t0 = now_ns(); chk = bench_matmul(mat_a, mat_b, mat_c, MAT_N, MAT_REPS); dt = now_ns() - t0; total += dt;
    printf("WORKLOAD=MATMUL NS=%llu CHK=%llu\n", (unsigned long long)dt, (unsigned long long)chk);
    t0 = now_ns(); chk = bench_chacha20(cc_buf, CHACHA_BYTES); dt = now_ns() - t0; total += dt;
    printf("WORKLOAD=CHACHA NS=%llu CHK=%llu\n", (unsigned long long)dt, (unsigned long long)chk);
    printf("TOTAL_NS=%llu\n", (unsigned long long)total);

    free(log_buf); free(json_buf); free(ts); free(queries); free(wire);
    free(sort_a); free(sort_b); free(mat_a); free(mat_b); free(mat_c); free(cc_buf);
    return 0;
}
