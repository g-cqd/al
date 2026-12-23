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

int main(void) {
    bench_q4_dot();
    bench_q8_matvec();
    bench_smollm2_block();
    bench_hf_transformer_decode();
    return 0;
}
