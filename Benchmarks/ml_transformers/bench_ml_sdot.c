// Bespoke C99 (-O3 -mcpu=native) Phase 31 bSOTA benchmark for Q4_0 x Q8_0 and IQ4_XS x Q8_0 MatVec.
#include <math.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

static uint64_t now_ns(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (uint64_t)ts.tv_sec * 1000000000ULL + (uint64_t)ts.tv_nsec;
}

static inline float f16_to_f32_sdot(uint16_t bits) {
    _Float16 h;
    memcpy(&h, &bits, sizeof(h));
    return (float)h;
}

static const int8_t IQ4_NL[16] = {
    -127, -104, -83, -65, -49, -35, -22, -10, 1, 13, 25, 38, 53, 69, 89, 113
};

static void matvec_q4_q8(const uint8_t *restrict w, const uint8_t *restrict xQ8,
                         size_t rows, size_t bpr, float *restrict out) {
    float xScales[256];
    for (size_t b = 0; b < bpr; ++b) {
        const uint8_t *px = xQ8 + b * 34;
        xScales[b] = f16_to_f32_sdot((uint16_t)px[0] | ((uint16_t)px[1] << 8));
    }
    const size_t rowBytes = bpr * 18;
    for (size_t r = 0; r < rows; ++r) {
        const uint8_t *row = w + r * rowBytes;
        float acc = 0.0f;
        for (size_t b = 0; b < bpr; ++b) {
            const uint8_t *pw = row + b * 18;
            const uint8_t *px = xQ8 + b * 34;
            float dw = f16_to_f32_sdot((uint16_t)pw[0] | ((uint16_t)pw[1] << 8));
            int32_t s = 0;
            for (size_t j = 0; j < 16; ++j) {
                uint8_t p = pw[2 + j];
                int32_t q0 = (int32_t)(p & 0x0F) - 8;
                int32_t q1 = (int32_t)(p >> 4) - 8;
                s += q0 * (int32_t)(int8_t)px[2 + j] + q1 * (int32_t)(int8_t)px[18 + j];
            }
            acc = fmaf(dw * xScales[b], (float)s, acc);
        }
        out[r] = acc;
    }
}

static void matvec_iq4_xs_q8(const uint8_t *restrict w, const uint8_t *restrict xQ8,
                             size_t rows, size_t bpr, float *restrict out) {
    const size_t q8Blocks = bpr * 8;
    float xScales[256];
    for (size_t b = 0; b < q8Blocks; ++b) {
        const uint8_t *px = xQ8 + b * 34;
        xScales[b] = f16_to_f32_sdot((uint16_t)px[0] | ((uint16_t)px[1] << 8));
    }
    const size_t rowBytes = bpr * 136;
    for (size_t r = 0; r < rows; ++r) {
        const uint8_t *row = w + r * rowBytes;
        float acc = 0.0f;
        for (size_t blk = 0; blk < bpr; ++blk) {
            const uint8_t *pb = row + blk * 136;
            float d = f16_to_f32_sdot((uint16_t)pb[0] | ((uint16_t)pb[1] << 8));
            uint32_t hiScales = (uint32_t)pb[2] | ((uint32_t)pb[3] << 8);
            for (size_t g = 0; g < 8; ++g) {
                uint8_t packed = pb[4 + (g >> 1)];
                uint32_t lo = (packed >> ((g & 1) * 4)) & 0x0F;
                int32_t level = (int32_t)(lo | (((hiScales >> (g * 2)) & 3U) << 4)) - 32;
                size_t gb = blk * 8 + g;
                const uint8_t *px = xQ8 + gb * 34;
                const uint8_t *pq = pb + 8 + g * 16;
                int32_t s = 0;
                for (size_t j = 0; j < 16; ++j) {
                    uint8_t p = pq[j];
                    s += (int32_t)IQ4_NL[p & 0x0F] * (int32_t)(int8_t)px[2 + j]
                       + (int32_t)IQ4_NL[p >> 4] * (int32_t)(int8_t)px[18 + j];
                }
                acc = fmaf(d * (float)level * xScales[gb], (float)s, acc);
            }
        }
        out[r] = acc;
    }
}

static void bench_q4_q8_tbl_sdot_matvec(void) {
    const size_t rows = 256, bpr = 32, total = rows * bpr;
    uint8_t *w = (uint8_t *)malloc(total * 18);
    uint8_t *xQ8 = (uint8_t *)malloc(bpr * 34);
    float *out = (float *)malloc(rows * sizeof(float));
    for (size_t b = 0; b < total; ++b) {
        w[b * 18] = 0x00; w[b * 18 + 1] = 0x34;
        for (size_t j = 0; j < 16; ++j) w[b * 18 + 2 + j] = (uint8_t)((b * 29 + j * 13) & 0xFF);
    }
    for (size_t b = 0; b < bpr; ++b) {
        xQ8[b * 34] = 0x00; xQ8[b * 34 + 1] = 0x34;
        for (size_t j = 0; j < 32; ++j) xQ8[b * 34 + 2 + j] = (uint8_t)(int8_t)(((int)(b * 7 + j * 3) % 15) - 7);
    }
    matvec_q4_q8(w, xQ8, rows, bpr, out);
    const size_t iters = 400;
    uint64_t t0 = now_ns();
    float acc = 0.0f;
    for (size_t it = 0; it < iters; ++it) {
        xQ8[2 + (it & 31)] = (uint8_t)(int8_t)((int)(it & 15) - 7);
        matvec_q4_q8(w, xQ8, rows, bpr, out);
        acc += out[0] + out[rows - 1];
    }
    uint64_t dt = now_ns() - t0;
    printf("q4_q8_tbl_sdot_matvec %llu %zu %lld\n", (unsigned long long)dt, iters, (long long)(acc * 10.0f));
    free(w); free(xQ8); free(out);
}

static void bench_iq4_xs_tbl_sdot_matvec(void) {
    const size_t rows = 256, bpr = 4, q8Blocks = bpr * 8, total = rows * bpr;
    uint8_t *w = (uint8_t *)malloc(total * 136);
    uint8_t *xQ8 = (uint8_t *)malloc(q8Blocks * 34);
    float *out = (float *)malloc(rows * sizeof(float));
    for (size_t b = 0; b < total; ++b) {
        w[b * 136] = 0x00; w[b * 136 + 1] = 0x34;
        w[b * 136 + 2] = 0xAA; w[b * 136 + 3] = 0xAA;
        for (size_t s = 0; s < 4; ++s) w[b * 136 + 4 + s] = (uint8_t)((b + s * 3) & 0xFF);
        for (size_t j = 0; j < 128; ++j) w[b * 136 + 8 + j] = (uint8_t)((b * 19 + j * 7) & 0xFF);
    }
    for (size_t b = 0; b < q8Blocks; ++b) {
        xQ8[b * 34] = 0x00; xQ8[b * 34 + 1] = 0x34;
        for (size_t j = 0; j < 32; ++j) xQ8[b * 34 + 2 + j] = (uint8_t)(int8_t)(((int)(b * 7 + j * 3) % 15) - 7);
    }
    matvec_iq4_xs_q8(w, xQ8, rows, bpr, out);
    const size_t iters = 400;
    uint64_t t0 = now_ns();
    float acc = 0.0f;
    for (size_t it = 0; it < iters; ++it) {
        xQ8[2 + (it & 31)] = (uint8_t)(int8_t)((int)(it & 15) - 7);
        matvec_iq4_xs_q8(w, xQ8, rows, bpr, out);
        acc += out[0] + out[rows - 1];
    }
    uint64_t dt = now_ns() - t0;
    printf("iq4_xs_tbl_sdot_matvec %llu %zu %lld\n", (unsigned long long)dt, iters, (long long)(acc * 10.0f));
    free(w); free(xQ8); free(out);
}

int main(void) {
    bench_q4_q8_tbl_sdot_matvec();
    bench_iq4_xs_tbl_sdot_matvec();
    return 0;
}
