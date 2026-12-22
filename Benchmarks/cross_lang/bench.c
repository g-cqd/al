#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

#define LOG_BYTES   33554432UL
#define JSON_BYTES  16777216UL
#define TS_COUNT    262144UL
#define QUERY_COUNT 2000000UL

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
            if (esc) {
                esc = 0;
            } else if (b == 92) {
                esc = 1;
            } else if (b == 34) {
                in_str = 0;
                strings++;
            }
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
    for (size_t i = 0; i < n; ++i) {
        h = (h ^ (uint64_t)buf[i]) * 0x00000100000001B3ULL;
    }
    return h;
}

static __attribute__((noinline)) uint64_t query_timestamps(const uint64_t *ts, size_t n, const uint64_t *queries, size_t qn, uint64_t salt) {
    uint64_t acc = salt;
    for (size_t q = 0; q < qn; ++q) {
        uint64_t target = queries[q];
        size_t lo = 0, hi = n;
        while (lo < hi) {
            size_t mid = lo + ((hi - lo) >> 1);
            if (ts[mid] < target) {
                lo = mid + 1;
            } else {
                hi = mid;
            }
        }
        size_t idx = lo < n ? lo : n - 1;
        acc = (acc * 1315423911ULL) ^ (ts[idx] - target);
    }
    return acc;
}

static uint64_t median7(uint64_t s[7]) {
    for (int i = 1; i < 7; ++i) {
        uint64_t key = s[i];
        int j = i;
        while (j > 0 && s[j - 1] > key) {
            s[j] = s[j - 1];
            j--;
        }
        s[j] = key;
    }
    return s[3];
}

int main(void) {
    uint8_t *log_buf = (uint8_t *)malloc(LOG_BYTES);
    uint8_t *json_buf = (uint8_t *)malloc(JSON_BYTES);
    uint64_t *ts = (uint64_t *)malloc(TS_COUNT * sizeof(uint64_t));
    uint64_t *queries = (uint64_t *)malloc(QUERY_COUNT * sizeof(uint64_t));
    if (!log_buf || !json_buf || !ts || !queries) return 1;

    const char *log_tmpl = "GET /api/v1/items/000000000000 HTTP/1.1 200 0000000000000001420\n";
    for (size_t r = 0; r < (LOG_BYTES >> 6); ++r) {
        size_t base = r << 6;
        memcpy(log_buf + base, log_tmpl, 64);
        if ((r % 17) == 0) {
            log_buf[base + 40] = '5';
            log_buf[base + 41] = '0';
            log_buf[base + 42] = '3';
        }
        log_buf[base + 29] = (uint8_t)('0' + (r & 7));
    }

    const char *json_tmpl = "{\"id\":100001,\"ok\":true,\"msg\":\"hi \\\"ok\\\"!\",\"n\":[1,2,3,4,5,6,7]},\n";
    for (size_t r = 0; r < (JSON_BYTES >> 6); ++r) {
        size_t base = r << 6;
        memcpy(json_buf + base, json_tmpl, 64);
        json_buf[base + 11] = (uint8_t)('0' + (r & 7));
    }

    uint64_t st = 0x123456789ABCDEF0ULL;
    ts[0] = 1700000000000ULL;
    for (size_t i = 1; i < TS_COUNT; ++i) {
        ts[i] = ts[i - 1] + 10ULL + (splitmix64(&st) & 127ULL);
    }
    uint64_t min_t = ts[0], span = (ts[TS_COUNT - 1] - min_t) + 1ULL;
    for (size_t q = 0; q < QUERY_COUNT; ++q) {
        queries[q] = min_t + (splitmix64(&st) % span);
    }

    uint64_t s[7], chk;
    chk = scan_logs(log_buf, LOG_BYTES, 99);
    for (int r = 0; r < 7; ++r) {
        uint64_t t0 = now_ns();
        chk ^= scan_logs(log_buf, LOG_BYTES, (uint64_t)r);
        s[r] = now_ns() - t0;
    }
    printf("LOG_NS=%llu LOG_CHK=%llu\n", (unsigned long long)median7(s), (unsigned long long)chk);

    chk = scan_json(json_buf, JSON_BYTES, 99);
    for (int r = 0; r < 7; ++r) {
        uint64_t t0 = now_ns();
        chk ^= scan_json(json_buf, JSON_BYTES, (uint64_t)r);
        s[r] = now_ns() - t0;
    }
    printf("JSON_NS=%llu JSON_CHK=%llu\n", (unsigned long long)median7(s), (unsigned long long)chk);

    chk = fnv1a64(log_buf, LOG_BYTES, 99);
    for (int r = 0; r < 7; ++r) {
        uint64_t t0 = now_ns();
        chk ^= fnv1a64(log_buf, LOG_BYTES, (uint64_t)r);
        s[r] = now_ns() - t0;
    }
    printf("HASH_NS=%llu HASH_CHK=%llu\n", (unsigned long long)median7(s), (unsigned long long)chk);

    chk = query_timestamps(ts, TS_COUNT, queries, QUERY_COUNT, 99);
    for (int r = 0; r < 7; ++r) {
        uint64_t t0 = now_ns();
        chk ^= query_timestamps(ts, TS_COUNT, queries, QUERY_COUNT, (uint64_t)r);
        s[r] = now_ns() - t0;
    }
    printf("TS_NS=%llu TS_CHK=%llu\n", (unsigned long long)median7(s), (unsigned long long)chk);

    free(log_buf);
    free(json_buf);
    free(ts);
    free(queries);
    return 0;
}
