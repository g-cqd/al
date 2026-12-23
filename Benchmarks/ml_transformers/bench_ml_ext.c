// Bespoke C11 reference benchmark part 2 (clang -O3 -mcpu=native) matching std/ml/{flash_attention,turboquant,speculative,constrained_decode}.al.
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

static inline float dot_f32(const float *restrict a, const float *restrict b, size_t n) {
    float acc = 0.0f;
    for (size_t i = 0; i < n; ++i) acc = fmaf(a[i], b[i], acc);
    return acc;
}

static void bench_flash_attn_online(void) {
    const size_t maxSeq = 256, nH = 4, nKv = 2, hd = 64, pos = 255;
    const size_t total = maxSeq * nKv * hd;
    float *kCache = (float *)malloc(total * sizeof(float));
    float *vCache = (float *)malloc(total * sizeof(float));
    for (size_t i = 0; i < total; ++i) {
        kCache[i] = ((float)((i * 7) % 13) - 6.0f) * 0.1f;
        vCache[i] = ((float)((i * 5 + 3) % 11) - 5.0f) * 0.1f;
    }
    float qVec[256], attnOut[256];
    for (size_t i = 0; i < 256; ++i) qVec[i] = ((float)((i * 11) % 9) - 4.0f) * 0.15f;
    const float scale = 1.0f / sqrtf((float)hd);
    const size_t iters = 300;
    uint64_t t0 = now_ns();
    float acc = 0.0f;
    for (size_t it = 0; it < iters; ++it) {
        qVec[it & 255] += 0.001f;
        for (size_t qh = 0; qh < nH; ++qh) {
            size_t kvh = qh / (nH / nKv);
            float *ao = attnOut + qh * hd;
            const float *qs = qVec + qh * hd;
            memset(ao, 0, hd * sizeof(float));
            float m = -INFINITY, l = 0.0f;
            for (size_t t = 0; t <= pos; ++t) {
                size_t kvOff = (t * nKv + kvh) * hd;
                float score = dot_f32(qs, kCache + kvOff, hd) * scale;
                const float *vs = vCache + kvOff;
                if (l == 0.0f) {
                    m = score; l = 1.0f;
                    memcpy(ao, vs, hd * sizeof(float));
                } else if (score > m) {
                    float alpha = expf(m - score);
                    l = l * alpha + 1.0f; m = score;
                    for (size_t d = 0; d < hd; ++d) ao[d] = fmaf(1.0f, vs[d], ao[d] * alpha);
                } else {
                    float beta = expf(score - m);
                    l += beta;
                    for (size_t d = 0; d < hd; ++d) ao[d] = fmaf(beta, vs[d], ao[d]);
                }
            }
            float invL = 1.0f / l;
            for (size_t d = 0; d < hd; ++d) ao[d] *= invL;
        }
        acc += attnOut[0] + attnOut[255];
    }
    uint64_t dt = now_ns() - t0;
    printf("flash_attn_online_256 %llu %zu %lld\n", (unsigned long long)dt, iters, (long long)(acc * 100.0f));
    free(kCache); free(vCache);
}

static const float kGauss16[16] = {
    -2.7326f, -2.0690f, -1.6180f, -1.2562f, -0.9424f, -0.6568f, -0.3881f, -0.1284f,
     0.1284f,  0.3881f,  0.6568f,  0.9424f,  1.2562f,  1.6180f,  2.0690f,  2.7326f
};

static void fwht_inplace(float *buf, size_t dim) {
    for (size_t h = 1; h < dim; h <<= 1) {
        size_t step = h << 1;
        for (size_t b = 0; b < dim; b += step) {
            for (size_t j = 0; j < h; ++j) {
                float u = buf[b + j], v = buf[b + j + h];
                buf[b + j] = u + v;
                buf[b + j + h] = u - v;
            }
        }
    }
    float inv = 1.0f / sqrtf((float)dim);
    for (size_t i = 0; i < dim; ++i) buf[i] *= inv;
}

static uint8_t nearest4(float v, const float *cents) {
    size_t lo = 0, hi = 15;
    for (int s = 0; s < 4; ++s) {
        size_t mid = (lo + hi) >> 1;
        if (v > 0.5f * (cents[mid] + cents[mid + 1])) lo = mid + 1; else hi = mid;
    }
    return (uint8_t)lo;
}

static void bench_turboquant_rabitq(void) {
    const size_t dim = 128, nVecs = 512;
    float signs[128], cents[16], tmpX[128], rot[128], q[128], rotQ[128];
    uint64_t z = 0x545552424F515541ULL;
    for (size_t i = 0; i < dim; ++i) {
        z += 0x9E3779B97F4A7C15ULL;
        uint64_t x = z;
        x = (x ^ (x >> 30)) * 0xBF58476D1CE4E5B9ULL;
        x = (x ^ (x >> 27)) * 0x94D049BB133111EBULL;
        x = x ^ (x >> 31);
        signs[i] = (x & 1) == 0 ? 1.0f : -1.0f;
    }
    float invS = 1.0f / sqrtf((float)dim);
    for (size_t i = 0; i < 16; ++i) cents[i] = kGauss16[i] * invS;

    uint8_t *allCodes = (uint8_t *)malloc(nVecs * 64);
    float *scales = (float *)malloc(nVecs * sizeof(float));
    for (size_t v = 0; v < nVecs; ++v) {
        for (size_t d = 0; d < dim; ++d) tmpX[d] = ((float)((v * 13 + d * 7) % 17) - 8.0f) * 0.125f;
        float norm = sqrtf(dot_f32(tmpX, tmpX, dim));
        float invN = 1.0f / norm;
        for (size_t d = 0; d < dim; ++d) rot[d] = tmpX[d] * invN * signs[d];
        fwht_inplace(rot, dim);
        float dotUX = 0.0f;
        uint8_t *cs = allCodes + v * 64;
        for (size_t j = 0; j < 64; ++j) {
            uint8_t c0 = nearest4(rot[j * 2], cents);
            uint8_t c1 = nearest4(rot[j * 2 + 1], cents);
            cs[j] = (uint8_t)(c0 | (c1 << 4));
            dotUX = fmaf(rot[j * 2], cents[c0], dotUX);
            dotUX = fmaf(rot[j * 2 + 1], cents[c1], dotUX);
        }
        scales[v] = norm / (dotUX > 1e-6f ? dotUX : 1e-6f);
    }
    for (size_t d = 0; d < dim; ++d) q[d] = ((float)((d * 5 + 1) % 11) - 5.0f) * 0.2f;
    const size_t iters = 400;
    uint64_t t0 = now_ns();
    float acc = 0.0f;
    for (size_t it = 0; it < iters; ++it) {
        q[it & 127] += 0.001f;
        for (size_t d = 0; d < dim; ++d) rotQ[d] = q[d] * signs[d];
        fwht_inplace(rotQ, dim);
        for (size_t v = 0; v < nVecs; ++v) {
            const uint8_t *cs = allCodes + v * 64;
            float a0 = 0.0f, a1 = 0.0f;
            for (size_t j = 0; j < 64; ++j) {
                uint8_t b = cs[j];
                a0 = fmaf(rotQ[j * 2], cents[b & 0x0F], a0);
                a1 = fmaf(rotQ[j * 2 + 1], cents[b >> 4], a1);
            }
            acc += (a0 + a1) * scales[v];
        }
    }
    uint64_t dt = now_ns() - t0;
    printf("turboquant_fwht_rabitq %llu %zu %lld\n", (unsigned long long)dt, iters, (long long)(acc * 10.0f));
    free(allCodes); free(scales);
}

static void bench_speculative_verify(void) {
    const size_t vocab = 256;
    float draft[256], target[256], res[256];
    float invV = 1.0f / (float)vocab;
    for (size_t i = 0; i < vocab; ++i) {
        draft[i] = i == 0 ? 0.5f : (0.5f / (float)(vocab - 1));
        target[i] = i == 1 ? 0.5f : (0.5f / (float)(vocab - 1));
    }
    const size_t iters = 4000;
    uint64_t t0 = now_ns();
    int64_t tokSum = 0;
    for (size_t it = 0; it < iters; ++it) {
        float coin = (float)(it & 7) * 0.12f;
        float ap = target[0] / draft[0];
        if (coin < ap) {
            tokSum += 0;
        } else {
            float tot = 0.0f;
            for (size_t i = 0; i < vocab; ++i) {
                float e = target[i] - draft[i];
                res[i] = e > 0.0f ? e : 0.0f;
                tot += res[i];
            }
            float invT = 1.0f / tot, cdf = 0.0f, u = 0.35f + invV;
            size_t pick = 0;
            for (size_t i = 0; i < vocab; ++i) {
                float p = res[i] * invT;
                if (p > 0.0f) { pick = i; cdf += p; if (cdf >= u) break; }
            }
            tokSum += (int64_t)pick;
        }
    }
    uint64_t dt = now_ns() - t0;
    printf("speculative_verify_256 %llu %zu %lld\n", (unsigned long long)dt, iters, (long long)tokSum);
}

static int json_step(int st, int *depth, uint32_t *mask, uint8_t b) {
    if (st == 7) return 7;
    if (st == 1) {
        if (b == 92) return 2;
        if (b == 34) {
            int inObj = (*depth > 0) && (((*mask >> (*depth - 1)) & 1) == 1);
            return *depth == 0 ? 6 : (inObj ? 5 : 3);
        }
        return b >= 32 ? 1 : 7;
    }
    if (st == 2) return 1;
    if (b == 32 || b == 9 || b == 10 || b == 13) return st;
    if (st == 4) {
        if (b == 34) return 1;
        if (b == 125) { (*depth)--; return *depth == 0 ? 6 : 3; }
        return 7;
    }
    if (st == 5) return b == 58 ? 0 : 7;
    if (st == 0) {
        if (b == 123 && *depth < 31) { *mask |= (1u << (*depth)++); return 4; }
        if (b == 91 && *depth < 31) { *mask &= ~(1u << (*depth)++); return 0; }
        if (b == 34) return 1;
        if ((b >= 48 && b <= 57) || b == 45 || b == 116 || b == 102 || b == 110) return *depth == 0 ? 6 : 3;
        return 7;
    }
    if (st == 3) {
        if ((b >= 48 && b <= 57) || b == 45 || b == 46 || (b >= 97 && b <= 122)) return 3;
        int inObj = (*depth > 0) && (((*mask >> (*depth - 1)) & 1) == 1);
        if (b == 44) return inObj ? 4 : 0;
        if ((inObj && b == 125) || (!inObj && b == 93)) { (*depth)--; return *depth == 0 ? 6 : 3; }
        return 7;
    }
    return 7;
}

static void bench_json_grammar_mask(void) {
    const size_t vocab = 1024;
    const uint8_t pat[] = "{\"k\":42}BAD";
    uint32_t offs[1024], lens[1024];
    float logits[1024];
    for (size_t i = 0; i < vocab; ++i) {
        size_t m = i & 3;
        offs[i] = m == 0 ? 0 : (m == 1 ? 1 : (m == 2 ? 5 : 8));
        lens[i] = m == 0 ? 1 : (m == 1 ? 4 : 3);
        logits[i] = 1.0f;
    }
    const size_t iters = 1000;
    uint64_t t0 = now_ns();
    int64_t sumAllowed = 0;
    for (size_t it = 0; it < iters; ++it) {
        size_t allowed = 0;
        for (size_t tid = 0; tid < vocab; ++tid) {
            int st = 4, dep = 1; uint32_t msk = 1;
            int ok = 1;
            for (uint32_t k = 0; k < lens[tid]; ++k) {
                st = json_step(st, &dep, &msk, pat[offs[tid] + k]);
                if (st == 7) { ok = 0; break; }
            }
            if (ok) ++allowed; else logits[tid] = -INFINITY;
        }
        sumAllowed += (int64_t)allowed;
    }
    uint64_t dt = now_ns() - t0;
    printf("json_grammar_mask_1024 %llu %zu %lld\n", (unsigned long long)dt, iters, (long long)sumAllowed);
}

int main(void) {
    bench_flash_attn_online();
    bench_turboquant_rabitq();
    bench_speculative_verify();
    bench_json_grammar_mask();
    return 0;
}
