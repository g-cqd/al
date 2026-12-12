#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

extern size_t count_newlines_al(const uint8_t *buf, size_t len);

static uint64_t now_ns(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC_RAW, &ts);
    return (uint64_t)ts.tv_sec * 1000000000ULL + (uint64_t)ts.tv_nsec;
}

static int cmp_u64(const void *a, const void *b) {
    uint64_t x = *(const uint64_t *)a, y = *(const uint64_t *)b;
    return (x > y) - (x < y);
}

int main(void) {
    const size_t n = 64ULL * 1024ULL * 1024ULL;
    uint8_t *buf = (uint8_t *)malloc(n);
    for (size_t i = 0; i < n; ++i) {
        buf[i] = (i % 64 == 63) ? '\n' : (uint8_t)('a' + (i % 26));
    }
    size_t lines = count_newlines_al(buf, n);
    uint64_t samples[7];
    for (int r = 0; r < 7; ++r) {
        uint64_t t0 = now_ns();
        lines = count_newlines_al(buf, n);
        samples[r] = now_ns() - t0;
    }
    qsort(samples, 7, sizeof(uint64_t), cmp_u64);
    double ms = (double)samples[3] / 1e6;
    double gbps = ((double)n / 1e9) / ((double)samples[3] / 1e9);
    printf("al    : lines=%zu  median=%.3f ms  throughput=%.2f GB/s\n", lines, ms, gbps);
    free(buf);
    return 0;
}
