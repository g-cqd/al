// Bespoke C11 reference benchmark (clang -O3 -mcpu=native) matching std/ml/* bit-for-bit.
#include <math.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

static inline uint64_t now_ns(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (uint64_t)ts.tv_sec * 1000000000ULL + (uint64_t)ts.tv_nsec;
}

static inline float f16_to_f32(uint16_t h) {
    __fp16 v;
    memcpy(&v, &h, sizeof(v));
    return (float)v;
}

static inline float dot_f32(const float *restrict a, const float *restrict b, size_t n) {
    float acc = 0.0f;
    for (size_t i = 0; i < n; ++i) acc = fmaf(a[i], b[i], acc);
    return acc;
}

static float dot_q4_0(const uint8_t *restrict w, const float *restrict x, size_t blocks) {
    float acc = 0.0f;
    for (size_t b = 0; b < blocks; ++b) {
        const uint8_t *blk = w + b * 18;
        uint16_t h = (uint16_t)blk[0] | ((uint16_t)blk[1] << 8);
        float scale = f16_to_f32(h);
        const float *xb = x + b * 32;
        float s = 0.0f;
        for (size_t j = 0; j < 16; ++j) {
            uint8_t p = blk[2 + j];
            float lo = (float)((int)(p & 0x0F) - 8);
            float hi = (float)((int)((p >> 4) & 0x0F) - 8);
            s = fmaf(lo, xb[j], s);
            s = fmaf(hi, xb[16 + j], s);
        }
        acc = fmaf(scale, s, acc);
    }
    return acc;
}

static float dot_q8_0(const uint8_t *restrict w, const float *restrict x, size_t blocks) {
    float acc = 0.0f;
    for (size_t b = 0; b < blocks; ++b) {
        const uint8_t *blk = w + b * 34;
        uint16_t h = (uint16_t)blk[0] | ((uint16_t)blk[1] << 8);
        float scale = f16_to_f32(h);
        const float *xb = x + b * 32;
        float s = 0.0f;
        for (size_t j = 0; j < 32; ++j) {
            int8_t q = (int8_t)blk[2 + j];
            s = fmaf((float)q, xb[j], s);
        }
        acc = fmaf(scale, s, acc);
    }
    return acc;
}

static void rms_norm(const float *restrict x, const float *restrict w, size_t n, float eps, float *restrict out) {
    float ss = dot_f32(x, x, n);
    float inv = 1.0f / sqrtf(ss / (float)n + eps);
    for (size_t i = 0; i < n; ++i) out[i] = x[i] * inv * w[i];
}

static void rope_neox(float *restrict vec, size_t n_heads, size_t hd, size_t pos, const float *restrict inv_freq) {
    if (pos == 0) return;
    size_t half = hd / 2;
    float pf = (float)pos;
    for (size_t i = 0; i < half; ++i) {
        float ang = pf * inv_freq[i];
        float c = cosf(ang), s = sinf(ang);
        for (size_t h = 0; h < n_heads; ++h) {
            float *v = vec + h * hd;
            float x0 = v[i], x1 = v[half + i];
            v[i] = x0 * c - x1 * s;
            v[half + i] = x0 * s + x1 * c;
        }
    }
}

static void swiglu(const float *restrict g, const float *restrict u, size_t n, float *restrict out) {
    for (size_t i = 0; i < n; ++i) {
        float x = g[i];
        out[i] = (x / (1.0f + expf(-x))) * u[i];
    }
}

static void matvec_f32(const float *restrict w, const float *restrict x, size_t rows, size_t cols, float *restrict out) {
    for (size_t r = 0; r < rows; ++r) out[r] = dot_f32(w + r * cols, x, cols);
}

static void softmax_inplace(float *v, size_t n) {
    float mx = v[0];
    for (size_t i = 1; i < n; ++i) if (v[i] > mx) mx = v[i];
    float sum = 0.0f;
    for (size_t i = 0; i < n; ++i) { v[i] = expf(v[i] - mx); sum += v[i]; }
    float inv = 1.0f / sum;
    for (size_t i = 0; i < n; ++i) v[i] *= inv;
}

static void bench_q4_dot(void) {
    const size_t blocks = 2048, elems = blocks * 32;
    uint8_t *w = (uint8_t *)malloc(blocks * 18);
    float *x = (float *)malloc(elems * sizeof(float));
    for (size_t b = 0; b < blocks; ++b) {
        w[b * 18] = 0x00;
        w[b * 18 + 1] = (b & 1) == 0 ? 0x34 : 0x38;
        for (size_t j = 0; j < 16; ++j) w[b * 18 + 2 + j] = (uint8_t)((b * 13 + j * 7) & 0xFF);
    }
    for (size_t i = 0; i < elems; ++i) x[i] = (float)((int)(i % 17) - 8) * 0.125f;
    volatile float sink = dot_q4_0(w, x, blocks);
    (void)sink;
    const size_t iters = 1000;
    uint64_t t0 = now_ns();
    float acc = 0.0f;
    for (size_t it = 0; it < iters; ++it) {
        x[it & 1023] += 0.0001f;
        acc += dot_q4_0(w, x, blocks);
    }
    uint64_t dt = now_ns() - t0;
    printf("q4_0_dot %llu %zu %lld\n", (unsigned long long)dt, iters, (long long)(acc * 10.0f));
    free(w); free(x);
}

static void bench_q8_matvec(void) {
    const size_t rows = 256, bpr = 32, cols = bpr * 32, total_blocks = rows * bpr;
    uint8_t *w = (uint8_t *)malloc(total_blocks * 34);
    float *x = (float *)malloc(cols * sizeof(float));
    float *out = (float *)malloc(rows * sizeof(float));
    for (size_t b = 0; b < total_blocks; ++b) {
        w[b * 34] = 0x00; w[b * 34 + 1] = 0x30;
        for (size_t j = 0; j < 32; ++j) w[b * 34 + 2 + j] = (uint8_t)((b * 31 + j * 11) & 0xFF);
    }
    for (size_t i = 0; i < cols; ++i) x[i] = (float)((int)(i % 13) - 6) * 0.125f;
    for (size_t r = 0; r < rows; ++r) out[r] = dot_q8_0(w + r * bpr * 34, x, bpr);
    const size_t iters = 200;
    uint64_t t0 = now_ns();
    float acc = 0.0f;
    for (size_t it = 0; it < iters; ++it) {
        for (size_t r = 0; r < rows; ++r) out[r] = dot_q8_0(w + r * bpr * 34, x, bpr);
        acc += out[0] + out[rows - 1];
    }
    uint64_t dt = now_ns() - t0;
    printf("q8_0_matvec %llu %zu %lld\n", (unsigned long long)dt, iters, (long long)(acc * 10.0f));
    free(w); free(x); free(out);
}

static void bench_smollm2_block(void) {
    const size_t hidden = 576, inter = 1536;
    float *x = (float *)malloc(hidden * sizeof(float));
    float *w = (float *)malloc(hidden * sizeof(float));
    float *norm_out = (float *)malloc(hidden * sizeof(float));
    float *gate = (float *)malloc(inter * sizeof(float));
    float *up = (float *)malloc(inter * sizeof(float));
    float *act = (float *)malloc(inter * sizeof(float));
    float inv_freq[32];
    for (size_t i = 0; i < hidden; ++i) { x[i] = (float)((int)(i % 19) - 9) * 0.1f; w[i] = 1.0f; }
    for (size_t i = 0; i < inter; ++i) {
        gate[i] = (float)((int)(i % 11) - 5) * 0.2f;
        up[i] = (float)((int)(i % 7) - 3) * 0.25f;
    }
    for (size_t p = 0; p < 32; ++p) inv_freq[p] = 1.0f / powf(10000.0f, (float)(2 * p) / 64.0f);
    rms_norm(x, w, hidden, 1e-5f, norm_out);
    rope_neox(norm_out, 9, 64, 1, inv_freq);
    swiglu(gate, up, inter, act);
    const size_t iters = 2000;
    uint64_t t0 = now_ns();
    float acc = 0.0f;
    for (size_t it = 0; it < iters; ++it) {
        rms_norm(x, w, hidden, 1e-5f, norm_out);
        rope_neox(norm_out, 9, 64, it & 31, inv_freq);
        swiglu(gate, up, inter, act);
        acc += norm_out[0] + act[0] + act[inter - 1];
    }
    uint64_t dt = now_ns() - t0;
    printf("smollm2_norm_rope_swiglu %llu %zu %lld\n", (unsigned long long)dt, iters, (long long)(acc * 100.0f));
    free(x); free(w); free(norm_out); free(gate); free(up); free(act);
}

static void bench_hf_transformer_decode(void) {
    const size_t H = 64, L = 2, nH = 4, nKv = 2, hd = 16, M = 128, V = 64, maxSeq = 64;
    const size_t qDim = nH * hd, kvDim = nKv * hd;
    const size_t embSz = V * H;
    const size_t layerSz = H + qDim * H + kvDim * H + kvDim * H + H * qDim + H + M * H + M * H + H * M;
    const size_t totalW = embSz + L * layerSz + H;
    float *weights = (float *)calloc(totalW, sizeof(float));
    for (size_t v = 0; v < V; ++v)
        for (size_t d = 0; d < H; ++d)
            weights[v * H + d] = (float)(v + 1) * 0.02f + (float)(d + 1) * 0.005f;
    for (size_t l = 0; l < L; ++l) {
        size_t b = embSz + l * layerSz;
        size_t oQ = b + H, oK = oQ + qDim * H, oV = oK + kvDim * H, oO = oV + kvDim * H;
        size_t oPN = oO + H * qDim, oGate = oPN + H, oUp = oGate + M * H, oDown = oUp + M * H;
        for (size_t d = 0; d < H; ++d) { weights[b + d] = 1.0f; weights[oPN + d] = 1.0f; }
        for (size_t i = 0; i < qDim * H; ++i) { float v = (float)((int)(i % 9) - 4) * 0.02f; weights[oQ + i] = v; weights[oO + i] = v; }
        for (size_t i = 0; i < kvDim * H; ++i) { float v = (float)((int)(i % 9) - 4) * 0.02f; weights[oK + i] = v; weights[oV + i] = v; }
        for (size_t i = 0; i < M * H; ++i) { float v = (float)((int)(i % 7) - 3) * 0.015f; weights[oGate + i] = v; weights[oUp + i] = v; weights[oDown + i] = v; }
    }
    size_t fnOff = embSz + L * layerSz;
    for (size_t d = 0; d < H; ++d) weights[fnOff + d] = 1.0f;

    float *kCache = (float *)calloc(L * maxSeq * nKv * hd, sizeof(float));
    float *vCache = (float *)calloc(L * maxSeq * nKv * hd, sizeof(float));
    float inv_freq[8];
    for (size_t p = 0; p < hd / 2; ++p) inv_freq[p] = 1.0f / powf(10000.0f, (float)(2 * p) / (float)hd);
    float x[64], norm[64], q[64], k[32], v[32], attn[64], gate[128], up[128], scores[64], logits[64];
    const float invSqrtD = 1.0f / sqrtf((float)hd);

    const size_t seqs = 20, steps = 32;
    uint64_t t0 = now_ns();
    float acc = 0.0f;
    int64_t tokSum = 0;
    for (size_t s = 0; s < seqs; ++s) {
        size_t curTok = 1;
        for (size_t pos = 0; pos < steps; ++pos) {
            memcpy(x, weights + curTok * H, H * sizeof(float));
            for (size_t l = 0; l < L; ++l) {
                size_t b = embSz + l * layerSz;
                size_t oQ = b + H, oK = oQ + qDim * H, oV = oK + kvDim * H, oO = oV + kvDim * H;
                size_t oPN = oO + H * qDim, oGate = oPN + H, oUp = oGate + M * H, oDown = oUp + M * H;
                rms_norm(x, weights + b, H, 1e-5f, norm);
                matvec_f32(weights + oQ, norm, qDim, H, q);
                matvec_f32(weights + oK, norm, kvDim, H, k);
                matvec_f32(weights + oV, norm, kvDim, H, v);
                rope_neox(q, nH, hd, pos, inv_freq);
                rope_neox(k, nKv, hd, pos, inv_freq);
                size_t lStride = maxSeq * kvDim;
                memcpy(kCache + l * lStride + pos * kvDim, k, kvDim * sizeof(float));
                memcpy(vCache + l * lStride + pos * kvDim, v, kvDim * sizeof(float));
                for (size_t qh = 0; qh < nH; ++qh) {
                    size_t kvh = qh / (nH / nKv);
                    const float *qs = q + qh * hd;
                    for (size_t t = 0; t <= pos; ++t)
                        scores[t] = dot_f32(qs, kCache + l * lStride + t * kvDim + kvh * hd, hd) * invSqrtD;
                    softmax_inplace(scores, pos + 1);
                    float *ao = attn + qh * hd;
                    memset(ao, 0, hd * sizeof(float));
                    for (size_t t = 0; t <= pos; ++t) {
                        float wv = scores[t];
                        const float *vs = vCache + l * lStride + t * kvDim + kvh * hd;
                        for (size_t d = 0; d < hd; ++d) ao[d] += wv * vs[d];
                    }
                }
                matvec_f32(weights + oO, attn, H, qDim, norm);
                for (size_t d = 0; d < H; ++d) x[d] += norm[d];
                rms_norm(x, weights + oPN, H, 1e-5f, norm);
                matvec_f32(weights + oGate, norm, M, H, gate);
                matvec_f32(weights + oUp, norm, M, H, up);
                swiglu(gate, up, M, gate);
                matvec_f32(weights + oDown, gate, H, M, norm);
                for (size_t d = 0; d < H; ++d) x[d] += norm[d];
            }
            rms_norm(x, weights + fnOff, H, 1e-5f, norm);
            matvec_f32(weights, norm, V, H, logits);
            size_t best = 0;
            for (size_t i = 1; i < V; ++i) if (logits[i] > logits[best]) best = i;
            acc += logits[0];
            curTok = best;
            tokSum += (int64_t)curTok;
        }
    }
    uint64_t dt = now_ns() - t0;
    printf("hf_transformer_decode %llu %zu %lld\n", (unsigned long long)dt, seqs * steps, (long long)(tokSum + (int64_t)(acc * 100.0f)));
    free(weights); free(kCache); free(vCache);
}

static inline void scale_min_k4(const uint8_t *s, size_t idx, uint32_t *sc, uint32_t *mn) {
    if (idx < 4) {
        *sc = s[idx] & 63;
        *mn = s[idx + 4] & 63;
    } else {
        uint32_t lo = s[idx + 4];
        *sc = (lo & 0x0F) | (((uint32_t)(s[idx - 4] >> 6) & 3) << 4);
        *mn = (lo >> 4) | (((uint32_t)(s[idx] >> 6) & 3) << 4);
    }
}

static float dot_q4_k(const uint8_t *restrict src, const float *restrict x, size_t blocks) {
    float acc = 0.0f;
    for (size_t blk = 0; blk < blocks; ++blk) {
        const uint8_t *b = src + blk * 144;
        float d = f16_to_f32((uint16_t)b[0] | ((uint16_t)b[1] << 8));
        float dmin = f16_to_f32((uint16_t)b[2] | ((uint16_t)b[3] << 8));
        const uint8_t *sb = b + 4, *qb = b + 16;
        for (size_t pair = 0; pair < 4; ++pair) {
            uint32_t sc0, mn0, sc1, mn1;
            scale_min_k4(sb, pair * 2, &sc0, &mn0);
            scale_min_k4(sb, pair * 2 + 1, &sc1, &mn1);
            float d1 = d * (float)sc0, m1 = dmin * (float)mn0;
            float d2 = d * (float)sc1, m2 = dmin * (float)mn1;
            const uint8_t *q = qb + pair * 32;
            const float *xp = x + blk * 256 + pair * 64;
            float s1 = 0.0f, s2 = 0.0f, sx1 = 0.0f, sx2 = 0.0f;
            for (size_t j = 0; j < 32; ++j) {
                uint8_t p = q[j];
                s1 = fmaf((float)(p & 0x0F), xp[j], s1);
                s2 = fmaf((float)(p >> 4), xp[32 + j], s2);
                sx1 += xp[j];
                sx2 += xp[32 + j];
            }
            acc = fmaf(d1, s1, acc) - m1 * sx1;
            acc = fmaf(d2, s2, acc) - m2 * sx2;
        }
    }
    return acc;
}

static float dot_mlx4_g64(const uint8_t *restrict p, const uint8_t *restrict sc, const uint8_t *restrict bi, const float *restrict x, size_t groups) {
    float acc = 0.0f;
    for (size_t g = 0; g < groups; ++g) {
        float scale = f16_to_f32((uint16_t)sc[g * 2] | ((uint16_t)sc[g * 2 + 1] << 8));
        float bias = f16_to_f32((uint16_t)bi[g * 2] | ((uint16_t)bi[g * 2 + 1] << 8));
        const uint8_t *pg = p + g * 32;
        const float *xg = x + g * 64;
        float s = 0.0f, sx = 0.0f;
        for (size_t j = 0; j < 32; ++j) {
            uint8_t b = pg[j];
            s = fmaf((float)(b & 0x0F), xg[j * 2], s);
            s = fmaf((float)(b >> 4), xg[j * 2 + 1], s);
            sx += xg[j * 2] + xg[j * 2 + 1];
        }
        acc = fmaf(scale, s, acc) + bias * sx;
    }
    return acc;
}

static float dot_kivi4(const uint8_t *restrict kv, const float *restrict q, size_t blocks) {
    float acc = 0.0f;
    for (size_t blk = 0; blk < blocks; ++blk) {
        const uint8_t *b = kv + blk * 20;
        float scale = f16_to_f32((uint16_t)b[0] | ((uint16_t)b[1] << 8));
        float offset = f16_to_f32((uint16_t)b[2] | ((uint16_t)b[3] << 8));
        const float *qb = q + blk * 32;
        float s = 0.0f, sq = 0.0f;
        for (size_t j = 0; j < 16; ++j) {
            uint8_t p = b[4 + j];
            s = fmaf((float)(p & 0x0F), qb[j * 2], s);
            s = fmaf((float)(p >> 4), qb[j * 2 + 1], s);
            sq += qb[j * 2] + qb[j * 2 + 1];
        }
        acc = fmaf(scale, s, acc) + offset * sq;
    }
    return acc;
}

static void bench_q4_k_matvec(void) {
    const size_t rows = 256, bpr = 4, cols = bpr * 256, total = rows * bpr;
    uint8_t *w = (uint8_t *)malloc(total * 144);
    float *x = (float *)malloc(cols * sizeof(float));
    float *out = (float *)malloc(rows * sizeof(float));
    for (size_t b = 0; b < total; ++b) {
        w[b * 144] = 0x00; w[b * 144 + 1] = 0x34; w[b * 144 + 2] = 0x00; w[b * 144 + 3] = 0x30;
        for (size_t s = 0; s < 12; ++s) w[b * 144 + 4 + s] = (uint8_t)((b + s * 5) & 0x3F);
        for (size_t j = 0; j < 128; ++j) w[b * 144 + 16 + j] = (uint8_t)((b * 17 + j * 9) & 0xFF);
    }
    for (size_t i = 0; i < cols; ++i) x[i] = (float)((int)(i % 13) - 6) * 0.125f;
    for (size_t r = 0; r < rows; ++r) out[r] = dot_q4_k(w + r * bpr * 144, x, bpr);
    const size_t iters = 200;
    uint64_t t0 = now_ns();
    float acc = 0.0f;
    for (size_t it = 0; it < iters; ++it) {
        x[it & 255] += 0.0001f;
        for (size_t r = 0; r < rows; ++r) out[r] = dot_q4_k(w + r * bpr * 144, x, bpr);
        acc += out[0] + out[rows - 1];
    }
    uint64_t dt = now_ns() - t0;
    printf("q4_k_matvec %llu %zu %lld\n", (unsigned long long)dt, iters, (long long)(acc * 10.0f));
    free(w); free(x); free(out);
}

static void bench_mlx4_matvec(void) {
    const size_t rows = 256, gpr = 16, cols = gpr * 64, total = rows * gpr;
    uint8_t *p = (uint8_t *)malloc(total * 32);
    uint8_t *sc = (uint8_t *)malloc(total * 2);
    uint8_t *bi = (uint8_t *)malloc(total * 2);
    float *x = (float *)malloc(cols * sizeof(float));
    float *out = (float *)malloc(rows * sizeof(float));
    for (size_t g = 0; g < total; ++g) {
        sc[g * 2] = 0x00; sc[g * 2 + 1] = 0x34; bi[g * 2] = 0x00; bi[g * 2 + 1] = 0xB8;
        for (size_t j = 0; j < 32; ++j) p[g * 32 + j] = (uint8_t)((g * 19 + j * 7) & 0xFF);
    }
    for (size_t i = 0; i < cols; ++i) x[i] = (float)((int)(i % 11) - 5) * 0.125f;
    for (size_t r = 0; r < rows; ++r) out[r] = dot_mlx4_g64(p + r * gpr * 32, sc + r * gpr * 2, bi + r * gpr * 2, x, gpr);
    const size_t iters = 200;
    uint64_t t0 = now_ns();
    float acc = 0.0f;
    for (size_t it = 0; it < iters; ++it) {
        x[it & 255] += 0.0001f;
        for (size_t r = 0; r < rows; ++r) out[r] = dot_mlx4_g64(p + r * gpr * 32, sc + r * gpr * 2, bi + r * gpr * 2, x, gpr);
        acc += out[0] + out[rows - 1];
    }
    uint64_t dt = now_ns() - t0;
    printf("mlx4_g64_matvec %llu %zu %lld\n", (unsigned long long)dt, iters, (long long)(acc * 10.0f));
    free(p); free(sc); free(bi); free(x); free(out);
}

static void bench_kivi4_dot(void) {
    const size_t blocks = 256, elems = blocks * 32;
    float *src = (float *)malloc(elems * sizeof(float));
    float *q = (float *)malloc(elems * sizeof(float));
    uint8_t *kv = (uint8_t *)malloc(blocks * 20);
    for (size_t i = 0; i < elems; ++i) {
        src[i] = 40.0f + ((float)(i % 16) - 7.5f) * 0.1f;
        q[i] = (float)((int)(i % 7) - 3) * 0.25f;
    }
    for (size_t blk = 0; blk < blocks; ++blk) {
        float sum = 0.0f;
        for (size_t i = 0; i < 32; ++i) sum += src[blk * 32 + i];
        float mu = sum * 0.03125f, lo = src[blk * 32] - mu, hi = lo;
        for (size_t i = 1; i < 32; ++i) {
            float c = src[blk * 32 + i] - mu;
            if (c < lo) lo = c;
            if (c > hi) hi = c;
        }
        __fp16 off16 = (__fp16)(mu + lo), sc16 = (__fp16)((hi - lo) / 15.0f);
        uint16_t scb, ofb;
        memcpy(&scb, &sc16, 2); memcpy(&ofb, &off16, 2);
        kv[blk * 20] = (uint8_t)(scb & 0xFF); kv[blk * 20 + 1] = (uint8_t)(scb >> 8);
        kv[blk * 20 + 2] = (uint8_t)(ofb & 0xFF); kv[blk * 20 + 3] = (uint8_t)(ofb >> 8);
        float offF = (float)off16, invSc = (float)sc16 > 0.0f ? (1.0f / (float)sc16) : 0.0f;
        for (size_t j = 0; j < 16; ++j) {
            int q0 = (int)lrintf((src[blk * 32 + j * 2] - offF) * invSc);
            int q1 = (int)lrintf((src[blk * 32 + j * 2 + 1] - offF) * invSc);
            if (q0 < 0) q0 = 0; else if (q0 > 15) q0 = 15;
            if (q1 < 0) q1 = 0; else if (q1 > 15) q1 = 15;
            kv[blk * 20 + 4 + j] = (uint8_t)(q0 | (q1 << 4));
        }
    }
    volatile float w = dot_kivi4(kv, q, blocks); (void)w;
    const size_t iters = 500;
    uint64_t t0 = now_ns();
    float acc = 0.0f;
    for (size_t it = 0; it < iters; ++it) {
        q[it & 255] += 0.0001f;
        acc += dot_kivi4(kv, q, blocks);
    }
    uint64_t dt = now_ns() - t0;
    printf("kivi4_kv_dot %llu %zu %lld\n", (unsigned long long)dt, iters, (long long)(acc * 10.0f));
    free(src); free(q); free(kv);
}

static void bench_dry_penalty(void) {
    const size_t vocab = 4096, histLen = 512;
    float *logits = (float *)malloc(vocab * sizeof(float));
    uint32_t *hist = (uint32_t *)malloc(histLen * sizeof(uint32_t));
    uint32_t *zBuf = (uint32_t *)malloc(histLen * sizeof(uint32_t));
    for (size_t i = 0; i < vocab; ++i) logits[i] = 2.0f;
    for (size_t i = 0; i < histLen; ++i) hist[i] = (uint32_t)((i % 24) + 20);
    const size_t iters = 2000;
    uint64_t t0 = now_ns();
    float acc = 0.0f;
    for (size_t it = 0; it < iters; ++it) {
        logits[20] = 2.0f + (float)(it & 3) * 0.01f;
        size_t last = histLen - 1, left = 0, right = 0;
        zBuf[0] = 0;
        for (size_t k = 1; k < histLen; ++k) {
            size_t z = 0;
            if (k <= right) {
                size_t m = zBuf[k - left], rem = right - k + 1;
                z = m < rem ? m : rem;
            }
            while (k + z < histLen && hist[last - z] == hist[last - k - z]) ++z;
            zBuf[k] = (uint32_t)z;
            if (k + z > right + 1) { left = k; right = k + z - 1; }
        }
        for (size_t k = 1; k < histLen; ++k) {
            if (zBuf[k] >= 2) {
                uint32_t tid = hist[histLen - k];
                if (tid < vocab && tid != 10 && tid != 13)
                    logits[tid] -= 0.8f * powf(1.75f, (float)(zBuf[k] - 2));
            }
        }
        acc += logits[20] + logits[24];
    }
    uint64_t dt = now_ns() - t0;
    printf("dry_z_penalty %llu %zu %lld\n", (unsigned long long)dt, iters, (long long)(acc * 10.0f));
    free(logits); free(hist); free(zBuf);
}

static void bench_moe_router(void) {
    const size_t experts = 128, topK = 8;
    float logits[128], exps[128], outW[8];
    uint32_t outE[8];
    for (size_t i = 0; i < experts; ++i) logits[i] = ((float)((i * 17) % 31) - 15.0f) * 0.25f;
    const size_t iters = 4000;
    uint64_t t0 = now_ns();
    float acc = 0.0f;
    int64_t idSum = 0;
    for (size_t it = 0; it < iters; ++it) {
        logits[it & 127] += 0.001f;
        float mx = logits[0];
        for (size_t i = 1; i < experts; ++i) if (logits[i] > mx) mx = logits[i];
        float tot = 0.0f;
        for (size_t i = 0; i < experts; ++i) { exps[i] = expf(logits[i] - mx); tot += exps[i]; }
        float inv = 1.0f / tot;
        size_t filled = 0;
        for (size_t i = 0; i < experts; ++i) {
            float p = exps[i] * inv;
            if (filled == topK && p <= outW[topK - 1]) continue;
            size_t pos = filled;
            while (pos > 0 && outW[pos - 1] < p) {
                if (pos < topK) { outE[pos] = outE[pos - 1]; outW[pos] = outW[pos - 1]; }
                --pos;
            }
            if (pos < topK) { outE[pos] = (uint32_t)i; outW[pos] = p; }
            if (filled < topK) ++filled;
        }
        float ts = 0.0f;
        for (size_t k = 0; k < topK; ++k) ts += outW[k];
        for (size_t k = 0; k < topK; ++k) outW[k] /= ts;
        acc += outW[0] + outW[7];
        idSum += (int64_t)outE[0];
    }
    uint64_t dt = now_ns() - t0;
    printf("moe_route_128_top8 %llu %zu %lld\n", (unsigned long long)dt, iters, (long long)(idSum + (int64_t)(acc * 100.0f)));
}

static void bench_gated_deltanet(void) {
    const size_t khC = 4, kd = 32, vhC = 8, vd = 32, cw = 4;
    const size_t kw = khC * kd, vw = vhC * vd, ch = 2 * kw + vw;
    float *proj = (float *)malloc(ch * sizeof(float));
    float *taps = (float *)malloc(cw * ch * sizeof(float));
    float *hist = (float *)calloc((cw - 1) * ch, sizeof(float));
    float *mixed = (float *)malloc(ch * sizeof(float));
    float *state = (float *)calloc(vhC * vd * kd, sizeof(float));
    float *rawOut = (float *)malloc(vw * sizeof(float));
    float *gate = (float *)malloc(vw * sizeof(float));
    float gain[32], beta[8], alpha[8], bias[8], decay[8];
    float *out = (float *)malloc(vw * sizeof(float));
    for (size_t i = 0; i < ch; ++i) proj[i] = (float)((int)(i % 11) - 5) * 0.15f;
    for (size_t i = 0; i < cw * ch; ++i) taps[i] = 0.25f;
    for (size_t i = 0; i < vw; ++i) gate[i] = 0.75f;
    for (size_t i = 0; i < 32; ++i) gain[i] = 1.0f;
    for (size_t h = 0; h < 8; ++h) { beta[h] = 0.4f; alpha[h] = -0.3f; bias[h] = 0.1f; decay[h] = -0.5f; }
    const float qScale = 1.0f / sqrtf((float)kd);
    const size_t iters = 500;
    float acc = 0.0f;
    for (size_t pass = 0; pass <= iters; ++pass) {
        if (pass == 1) { acc = 0.0f; }
        uint64_t tStart = (pass == 1) ? now_ns() : 0;
        (void)tStart;
        break;
    }
    // Warmup 1 step (same as al)
    for (size_t c = 0; c < ch; ++c) {
        float s = taps[(cw - 1) * ch + c] * proj[c];
        for (size_t t = 0; t < cw - 1; ++t) s = fmaf(taps[t * ch + c], hist[t * ch + c], s);
        mixed[c] = s / (1.0f + expf(-s));
    }
    memmove(hist, hist + ch, (cw - 2) * ch * sizeof(float));
    memcpy(hist + (cw - 2) * ch, proj, ch * sizeof(float));
    for (size_t part = 0; part < 2; ++part)
        for (size_t h = 0; h < khC; ++h) {
            float *sl = mixed + part * kw + h * kd;
            float inv = (part == 0 ? qScale : 1.0f) / sqrtf(dot_f32(sl, sl, kd) + 1e-5f);
            for (size_t d = 0; d < kd; ++d) sl[d] *= inv;
        }
    for (size_t h = 0; h < vhC; ++h) {
        size_t kh = h / (vhC / khC);
        float *qs = mixed + kh * kd, *ks = mixed + kw + kh * kd, *vs = mixed + 2 * kw + h * vd;
        float str = 1.0f / (1.0f + expf(-beta[h]));
        float bi = alpha[h] + bias[h];
        float ret = expf((bi > 20.0f ? bi : logf(1.0f + expf(bi))) * decay[h]);
        for (size_t r = 0; r < vd; ++r) {
            float *row = state + (h * vd + r) * kd;
            float pr = 0.0f;
            for (size_t c = 0; c < kd; ++c) { row[c] *= ret; pr = fmaf(row[c], ks[c], pr); }
            float corr = (vs[r] - pr) * str, rd = 0.0f;
            for (size_t c = 0; c < kd; ++c) { row[c] = fmaf(ks[c], corr, row[c]); rd = fmaf(row[c], qs[c], rd); }
            rawOut[h * vd + r] = rd;
        }
    }
    uint64_t t0 = now_ns();
    for (size_t it = 0; it < iters; ++it) {
        proj[it & 255] += 0.001f;
        for (size_t c = 0; c < ch; ++c) {
            float s = taps[(cw - 1) * ch + c] * proj[c];
            for (size_t t = 0; t < cw - 1; ++t) s = fmaf(taps[t * ch + c], hist[t * ch + c], s);
            mixed[c] = s / (1.0f + expf(-s));
        }
        memmove(hist, hist + ch, (cw - 2) * ch * sizeof(float));
        memcpy(hist + (cw - 2) * ch, proj, ch * sizeof(float));
        for (size_t part = 0; part < 2; ++part)
            for (size_t h = 0; h < khC; ++h) {
                float *sl = mixed + part * kw + h * kd;
                float inv = (part == 0 ? qScale : 1.0f) / sqrtf(dot_f32(sl, sl, kd) + 1e-5f);
                for (size_t d = 0; d < kd; ++d) sl[d] *= inv;
            }
        for (size_t h = 0; h < vhC; ++h) {
            size_t kh = h / (vhC / khC);
            float *qs = mixed + kh * kd, *ks = mixed + kw + kh * kd, *vs = mixed + 2 * kw + h * vd;
            float str = 1.0f / (1.0f + expf(-beta[h]));
            float bi = alpha[h] + bias[h];
            float ret = expf((bi > 20.0f ? bi : logf(1.0f + expf(bi))) * decay[h]);
            for (size_t r = 0; r < vd; ++r) {
                float *row = state + (h * vd + r) * kd;
                float pr = 0.0f;
                for (size_t c = 0; c < kd; ++c) { row[c] *= ret; pr = fmaf(row[c], ks[c], pr); }
                float corr = (vs[r] - pr) * str, rd = 0.0f;
                for (size_t c = 0; c < kd; ++c) { row[c] = fmaf(ks[c], corr, row[c]); rd = fmaf(row[c], qs[c], rd); }
                rawOut[h * vd + r] = rd;
            }
        }
        for (size_t h = 0; h < vhC; ++h) {
            float *rs = rawOut + h * vd, *gs = gate + h * vd, *os = out + h * vd;
            float inv = 1.0f / sqrtf(dot_f32(rs, rs, vd) / (float)vd + 1e-5f);
            for (size_t d = 0; d < vd; ++d) os[d] = rs[d] * inv * gain[d] * (gs[d] / (1.0f + expf(-gs[d])));
        }
        acc += out[0] + out[vw - 1];
    }
    uint64_t dt = now_ns() - t0;
    printf("gated_deltanet_step %llu %zu %lld\n", (unsigned long long)dt, iters, (long long)(acc * 100.0f));
    free(proj); free(taps); free(hist); free(mixed); free(state); free(rawOut); free(gate); free(out);
}

static void bench_radix_prefix(void) {
    const size_t cap = 1024, pLen = 256;
    uint32_t *nTok = (uint32_t *)calloc(cap, sizeof(uint32_t));
    uint32_t *nSlot = (uint32_t *)calloc(cap, sizeof(uint32_t));
    uint32_t *nFc = (uint32_t *)calloc(cap, sizeof(uint32_t));
    uint32_t *nNs = (uint32_t *)calloc(cap, sizeof(uint32_t));
    uint64_t *nTick = (uint64_t *)calloc(cap, sizeof(uint64_t));
    uint8_t *nAct = (uint8_t *)calloc(cap, sizeof(uint8_t));
    uint32_t prompt[256], outSlots[256];
    nAct[0] = 1;
    uint32_t used = 1, cur = 0;
    for (size_t i = 0; i < pLen; ++i) {
        prompt[i] = (uint32_t)(1000 + i);
        uint32_t id = used++;
        nTok[id] = prompt[i]; nSlot[id] = (uint32_t)i; nNs[id] = nFc[cur]; nFc[cur] = id; nAct[id] = 1; cur = id;
    }
    const size_t iters = 4000;
    uint64_t t0 = now_ns(), tick = 1;
    int64_t sumM = 0;
    for (size_t it = 0; it < iters; ++it) {
        ++tick;
        uint32_t c = 0;
        size_t matched = 0;
        for (size_t i = 0; i < pLen; ++i) {
            uint32_t ch = nFc[c];
            while (ch != 0 && !(nAct[ch] && nTok[ch] == prompt[i])) ch = nNs[ch];
            if (ch == 0) break;
            nTick[ch] = tick;
            outSlots[matched++] = nSlot[ch];
            c = ch;
        }
        sumM += (int64_t)matched + (int64_t)outSlots[pLen - 1];
    }
    uint64_t dt = now_ns() - t0;
    printf("radix_prefix_256 %llu %zu %lld\n", (unsigned long long)dt, iters, (long long)sumM);
    free(nTok); free(nSlot); free(nFc); free(nNs); free(nTick); free(nAct);
}

int main(void) {
    bench_q4_dot();
    bench_q8_matvec();
    bench_smollm2_block();
    bench_hf_transformer_decode();
    bench_q4_k_matvec();
    bench_mlx4_matvec();
    bench_kivi4_dot();
    bench_dry_penalty();
    bench_moe_router();
    bench_gated_deltanet();
    bench_radix_prefix();
    return 0;
}
