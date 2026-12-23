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

static void bench_embed_topk(void) {
    const size_t docCount = 512, dim = 128, topK = 8;
    float *corpus = (float *)malloc(docCount * dim * sizeof(float));
    for (size_t d = 0; d < docCount; ++d)
        for (size_t j = 0; j < dim; ++j)
            corpus[d * dim + j] = ((float)((d * 11 + j * 7) % 19) - 9.0f) * 0.1f;
    float query[128], outSc[8];
    uint32_t outId[8];
    for (size_t j = 0; j < dim; ++j) query[j] = ((float)((j * 5 + 3) % 13) - 6.0f) * 0.15f;
    const size_t iters = 400;
    uint64_t t0 = now_ns();
    float acc = 0.0f;
    int64_t idSum = 0;
    for (size_t it = 0; it < iters; ++it) {
        query[it & 127] += 0.001f;
        size_t filled = 0;
        float thresh = -INFINITY;
        for (size_t d = 0; d < docCount; ++d) {
            float sc = dot_f32(query, corpus + d * dim, dim);
            if (filled < topK || sc > thresh) {
                size_t pos = filled;
                while (pos > 0 && outSc[pos - 1] < sc) {
                    if (pos < topK) { outId[pos] = outId[pos - 1]; outSc[pos] = outSc[pos - 1]; }
                    --pos;
                }
                if (pos < topK) { outId[pos] = (uint32_t)d; outSc[pos] = sc; }
                if (filled < topK) ++filled;
                if (filled == topK) thresh = outSc[topK - 1];
            }
        }
        acc += outSc[0] + outSc[7];
        idSum += (int64_t)outId[0];
    }
    uint64_t dt = now_ns() - t0;
    printf("embed_topk_512x128 %llu %zu %lld\n", (unsigned long long)dt, iters, (long long)(idSum + (int64_t)(acc * 10.0f)));
    free(corpus);
}

static void bench_sparse24_gemv(void) {
    const size_t rows = 256, cols = 1024, gpr = cols / 4, mStride = (gpr + 1) / 2, vStride = gpr * 2;
    float *dense = (float *)malloc(rows * cols * sizeof(float));
    float *vals = (float *)malloc(rows * vStride * sizeof(float));
    uint8_t *meta = (uint8_t *)calloc(rows * mStride, 1);
    for (size_t i = 0; i < rows * cols; ++i) dense[i] = ((float)((i * 13) % 17) - 8.0f) * 0.125f;
    for (size_t r = 0; r < rows; ++r) {
        for (size_t g = 0; g < gpr; ++g) {
            const float *gb = dense + r * cols + g * 4;
            size_t b0 = 0, b1 = 1;
            float m0 = fabsf(gb[0]), m1 = fabsf(gb[1]);
            if (m1 > m0) { size_t ti = b0; b0 = b1; b1 = ti; float tm = m0; m0 = m1; m1 = tm; }
            for (size_t j = 2; j < 4; ++j) {
                float m = fabsf(gb[j]);
                if (m > m0) { b1 = b0; m1 = m0; b0 = j; m0 = m; }
                else if (m > m1) { b1 = j; m1 = m; }
            }
            size_t lo = b0 < b1 ? b0 : b1, hi = b0 < b1 ? b1 : b0;
            vals[r * vStride + g * 2] = gb[lo];
            vals[r * vStride + g * 2 + 1] = gb[hi];
            uint8_t nib = (uint8_t)((lo & 3) | ((hi & 3) << 2));
            meta[r * mStride + (g >> 1)] |= (g & 1) == 0 ? nib : (uint8_t)(nib << 4);
        }
    }
    float x[1024], out[256];
    for (size_t j = 0; j < cols; ++j) x[j] = ((float)((j * 7) % 11) - 5.0f) * 0.1f;
    const size_t iters = 300;
    uint64_t t0 = now_ns();
    float acc = 0.0f;
    for (size_t it = 0; it < iters; ++it) {
        x[it & 255] += 0.001f;
        for (size_t r = 0; r < rows; ++r) {
            const float *vr = vals + r * vStride;
            const uint8_t *mr = meta + r * mStride;
            float sum = 0.0f;
            for (size_t g = 0; g < gpr; ++g) {
                uint8_t nib = (mr[g >> 1] >> ((g & 1) * 4)) & 0x0F;
                sum = fmaf(vr[g * 2], x[g * 4 + (nib & 3)], sum);
                sum = fmaf(vr[g * 2 + 1], x[g * 4 + ((nib >> 2) & 3)], sum);
            }
            out[r] = sum;
        }
        acc += out[0] + out[rows - 1];
    }
    uint64_t dt = now_ns() - t0;
    printf("sparse24_gemv_256x1024 %llu %zu %lld\n", (unsigned long long)dt, iters, (long long)(acc * 10.0f));
    free(dense); free(vals); free(meta);
}

static void bench_vit_patch_attn(void) {
    const size_t seqLen = 16, hd = 64;
    float img[16 * 16 * 3], patches[16 * 48];
    float q[16 * 64], k[16 * 64], v[16 * 64], out[16 * 64], scores[16];
    for (size_t i = 0; i < 16 * 16 * 3; ++i) img[i] = ((float)((i * 5) % 13) - 6.0f) * 0.1f;
    for (size_t i = 0; i < seqLen * hd; ++i) {
        q[i] = ((float)((i * 7) % 11) - 5.0f) * 0.15f;
        k[i] = ((float)((i * 5 + 1) % 11) - 5.0f) * 0.15f;
        v[i] = ((float)((i * 3 + 2) % 9) - 4.0f) * 0.15f;
    }
    const float invS = 1.0f / sqrtf((float)hd);
    const size_t iters = 500;
    uint64_t t0 = now_ns();
    float acc = 0.0f;
    for (size_t it = 0; it < iters; ++it) {
        q[it & 255] += 0.001f;
        size_t pi = 0;
        for (size_t gy = 0; gy < 4; ++gy)
            for (size_t gx = 0; gx < 4; ++gx) {
                float *dst = patches + pi * 48;
                size_t kk = 0;
                for (size_t py = 0; py < 4; ++py)
                    for (size_t px = 0; px < 4; ++px) {
                        size_t so = ((gy * 4 + py) * 16 + (gx * 4 + px)) * 3;
                        dst[kk] = img[so]; dst[kk + 1] = img[so + 1]; dst[kk + 2] = img[so + 2]; kk += 3;
                    }
                ++pi;
            }
        for (size_t qi = 0; qi < seqLen; ++qi) {
            float mx = -INFINITY;
            for (size_t ki = 0; ki < seqLen; ++ki) {
                scores[ki] = dot_f32(q + qi * hd, k + ki * hd, hd) * invS;
                if (scores[ki] > mx) mx = scores[ki];
            }
            float sum = 0.0f;
            for (size_t ki = 0; ki < seqLen; ++ki) { scores[ki] = expf(scores[ki] - mx); sum += scores[ki]; }
            float inv = 1.0f / sum;
            for (size_t ki = 0; ki < seqLen; ++ki) scores[ki] *= inv;
            float *ao = out + qi * hd;
            memset(ao, 0, hd * sizeof(float));
            for (size_t ki = 0; ki < seqLen; ++ki) {
                float w = scores[ki];
                const float *vs = v + ki * hd;
                for (size_t d = 0; d < hd; ++d) ao[d] = fmaf(w, vs[d], ao[d]);
            }
        }
        acc += patches[0] + out[0] + out[seqLen * hd - 1];
    }
    uint64_t dt = now_ns() - t0;
    printf("vit_patch_bidir_attn %llu %zu %lld\n", (unsigned long long)dt, iters, (long long)(acc * 100.0f));
}

static const float kIq4Nl[16] = {
    -127.0f, -104.0f, -83.0f, -65.0f, -49.0f, -35.0f, -22.0f, -10.0f,
       1.0f,   13.0f,  25.0f,  38.0f,  53.0f,  69.0f,  89.0f, 113.0f
};

static inline float f16_to_f32_ext(uint16_t h) {
    __fp16 v;
    memcpy(&v, &h, 2);
    return (float)v;
}

static float dot_iq4_xs(const uint8_t *restrict src, const float *restrict x, size_t blocks) {
    float acc = 0.0f;
    for (size_t blk = 0; blk < blocks; ++blk) {
        const uint8_t *b = src + blk * 136;
        float d = f16_to_f32_ext((uint16_t)b[0] | ((uint16_t)b[1] << 8));
        uint32_t hiSc = (uint32_t)b[2] | ((uint32_t)b[3] << 8);
        for (size_t grp = 0; grp < 8; ++grp) {
            uint8_t ps = b[4 + (grp >> 1)];
            uint32_t lo = (ps >> ((grp & 1) * 4)) & 0x0F;
            int level = (int)(lo | (((hiSc >> (grp * 2)) & 3) << 4)) - 32;
            float scale = d * (float)level;
            const uint8_t *q = b + 8 + grp * 16;
            const float *xp = x + blk * 256 + grp * 32;
            float s = 0.0f;
            for (size_t j = 0; j < 16; ++j) {
                uint8_t p = q[j];
                s = fmaf(kIq4Nl[p & 0x0F], xp[j], s);
                s = fmaf(kIq4Nl[p >> 4], xp[16 + j], s);
            }
            acc = fmaf(scale, s, acc);
        }
    }
    return acc;
}

static void bench_iq4_xs_matvec(void) {
    const size_t rows = 256, bpr = 4, cols = bpr * 256, total = rows * bpr;
    uint8_t *w = (uint8_t *)malloc(total * 136);
    float *x = (float *)malloc(cols * sizeof(float));
    float *out = (float *)malloc(rows * sizeof(float));
    for (size_t b = 0; b < total; ++b) {
        w[b * 136] = 0x00; w[b * 136 + 1] = 0x34; w[b * 136 + 2] = 0xAA; w[b * 136 + 3] = 0xAA;
        for (size_t s = 0; s < 4; ++s) w[b * 136 + 4 + s] = (uint8_t)((b + s * 3) & 0xFF);
        for (size_t j = 0; j < 128; ++j) w[b * 136 + 8 + j] = (uint8_t)((b * 19 + j * 7) & 0xFF);
    }
    for (size_t i = 0; i < cols; ++i) x[i] = (float)((int)(i % 13) - 6) * 0.125f;
    for (size_t r = 0; r < rows; ++r) out[r] = dot_iq4_xs(w + r * bpr * 136, x, bpr);
    const size_t iters = 200;
    uint64_t t0 = now_ns();
    float acc = 0.0f;
    for (size_t it = 0; it < iters; ++it) {
        x[it & 255] += 0.0001f;
        for (size_t r = 0; r < rows; ++r) out[r] = dot_iq4_xs(w + r * bpr * 136, x, bpr);
        acc += out[0] + out[rows - 1];
    }
    uint64_t dt = now_ns() - t0;
    printf("iq4_xs_matvec %llu %zu %lld\n", (unsigned long long)dt, iters, (long long)(acc * 10.0f));
    free(w); free(x); free(out);
}

static float dot_q4_0_ext(const uint8_t *restrict w, const float *restrict x, size_t blocks) {
    float acc = 0.0f;
    for (size_t b = 0; b < blocks; ++b) {
        const uint8_t *blk = w + b * 18;
        float scale = f16_to_f32_ext((uint16_t)blk[0] | ((uint16_t)blk[1] << 8));
        const float *xb = x + b * 32;
        float s = 0.0f;
        for (size_t j = 0; j < 16; ++j) {
            uint8_t p = blk[2 + j];
            s = fmaf((float)((int)(p & 0x0F) - 8), xb[j], s);
            s = fmaf((float)((int)(p >> 4) - 8), xb[16 + j], s);
        }
        acc = fmaf(scale, s, acc);
    }
    return acc;
}

static void matvec_q4_ext(const uint8_t *w, const float *x, size_t rows, size_t cols, float *out) {
    size_t bpr = cols / 32, rowB = bpr * 18;
    for (size_t r = 0; r < rows; ++r) out[r] = dot_q4_0_ext(w + r * rowB, x, bpr);
}

static void rms_norm_ext(const float *x, const float *w, size_t n, float *out) {
    float inv = 1.0f / sqrtf(dot_f32(x, x, n) / (float)n + 1e-5f);
    for (size_t i = 0; i < n; ++i) out[i] = x[i] * inv * w[i];
}

static void rope_neox_ext(float *vec, size_t nH, size_t hd, size_t pos, const float *invF) {
    if (pos == 0) return;
    size_t half = hd / 2;
    for (size_t i = 0; i < half; ++i) {
        float ang = (float)pos * invF[i], c = cosf(ang), s = sinf(ang);
        for (size_t h = 0; h < nH; ++h) {
            float *v = vec + h * hd;
            float x0 = v[i], x1 = v[half + i];
            v[i] = x0 * c - x1 * s;
            v[half + i] = x0 * s + x1 * c;
        }
    }
}

static void bench_quant_transformer_decode(void) {
    const size_t H = 64, L = 2, nH = 4, nKv = 2, hd = 16, M = 128, V = 64, maxSeq = 64;
    const size_t qDim = nH * hd, kvDim = nKv * hd;
    float *embed = (float *)malloc(V * H * sizeof(float));
    float *norms = (float *)malloc((2 * L + 1) * H * sizeof(float));
    for (size_t v = 0; v < V; ++v)
        for (size_t d = 0; d < H; ++d) embed[v * H + d] = (float)(v + 1) * 0.02f + (float)(d + 1) * 0.005f;
    for (size_t i = 0; i < (2 * L + 1) * H; ++i) norms[i] = 1.0f;
    size_t qB = qDim * (H / 32) * 18, kvB = kvDim * (H / 32) * 18, oB = H * (qDim / 32) * 18;
    size_t guB = M * (H / 32) * 18, dB = H * (M / 32) * 18;
    size_t layerB = qB + kvB + kvB + oB + guB + guB + dB;
    size_t totalB = L * layerB;
    uint8_t *qW = (uint8_t *)malloc(totalB);
    for (size_t b = 0; b < totalB / 18; ++b) {
        qW[b * 18] = 0x00; qW[b * 18 + 1] = 0x24;
        for (size_t j = 0; j < 16; ++j) qW[b * 18 + 2 + j] = (uint8_t)((b * 13 + j * 7) & 0xFF);
    }
    float *kCache = (float *)calloc(L * maxSeq * kvDim, sizeof(float));
    float *vCache = (float *)calloc(L * maxSeq * kvDim, sizeof(float));
    float invF[8];
    for (size_t p = 0; p < hd / 2; ++p) invF[p] = 1.0f / powf(10000.0f, (float)(2 * p) / (float)hd);
    float x[64], norm[64], q[64], k[32], v[32], attn[64], gate[128], up[128], logits[64];
    const float invSqrtD = 1.0f / sqrtf((float)hd);
    const size_t seqs = 20, steps = 32;
    uint64_t t0 = now_ns();
    float acc = 0.0f;
    int64_t tokSum = 0;
    for (size_t s = 0; s < seqs; ++s) {
        size_t curTok = 1;
        for (size_t pos = 0; pos < steps; ++pos) {
            memcpy(x, embed + curTok * H, H * sizeof(float));
            for (size_t l = 0; l < L; ++l) {
                const uint8_t *lw = qW + l * layerB;
                rms_norm_ext(x, norms + l * 2 * H, H, norm);
                matvec_q4_ext(lw, norm, qDim, H, q);
                matvec_q4_ext(lw + qB, norm, kvDim, H, k);
                matvec_q4_ext(lw + qB + kvB, norm, kvDim, H, v);
                rope_neox_ext(q, nH, hd, pos, invF);
                rope_neox_ext(k, nKv, hd, pos, invF);
                size_t ls = maxSeq * kvDim;
                memcpy(kCache + l * ls + pos * kvDim, k, kvDim * sizeof(float));
                memcpy(vCache + l * ls + pos * kvDim, v, kvDim * sizeof(float));
                for (size_t qh = 0; qh < nH; ++qh) {
                    size_t kvh = qh / (nH / nKv);
                    float *ao = attn + qh * hd;
                    const float *qs = q + qh * hd;
                    memset(ao, 0, hd * sizeof(float));
                    float m = -INFINITY, ll = 0.0f;
                    for (size_t t = 0; t <= pos; ++t) {
                        size_t off = l * ls + t * kvDim + kvh * hd;
                        float sc = dot_f32(qs, kCache + off, hd) * invSqrtD;
                        const float *vs = vCache + off;
                        if (ll == 0.0f) { m = sc; ll = 1.0f; memcpy(ao, vs, hd * sizeof(float)); }
                        else if (sc > m) { float al = expf(m - sc); ll = ll * al + 1.0f; m = sc; for (size_t d = 0; d < hd; ++d) ao[d] = ao[d] * al + vs[d]; }
                        else { float be = expf(sc - m); ll += be; for (size_t d = 0; d < hd; ++d) ao[d] = fmaf(be, vs[d], ao[d]); }
                    }
                    float invL = 1.0f / ll;
                    for (size_t d = 0; d < hd; ++d) ao[d] *= invL;
                }
                matvec_q4_ext(lw + qB + 2 * kvB, attn, H, qDim, norm);
                for (size_t d = 0; d < H; ++d) x[d] += norm[d];
                rms_norm_ext(x, norms + (l * 2 + 1) * H, H, norm);
                const uint8_t *mw = lw + qB + 2 * kvB + oB;
                matvec_q4_ext(mw, norm, M, H, gate);
                matvec_q4_ext(mw + guB, norm, M, H, up);
                for (size_t i = 0; i < M; ++i) gate[i] = (gate[i] / (1.0f + expf(-gate[i]))) * up[i];
                matvec_q4_ext(mw + 2 * guB, gate, H, M, norm);
                for (size_t d = 0; d < H; ++d) x[d] += norm[d];
            }
            rms_norm_ext(x, norms + 2 * L * H, H, norm);
            for (size_t r = 0; r < V; ++r) logits[r] = dot_f32(embed + r * H, norm, H);
            size_t best = 0;
            for (size_t i = 1; i < V; ++i) if (logits[i] > logits[best]) best = i;
            acc += logits[0]; curTok = best; tokSum += (int64_t)curTok;
        }
    }
    uint64_t dt = now_ns() - t0;
    printf("quant_q4_transformer_tok %llu %zu %lld\n", (unsigned long long)dt, seqs * steps, (long long)(tokSum + (int64_t)(acc * 100.0f)));
    free(embed); free(norms); free(qW); free(kCache); free(vCache);
}

static void bench_lora_adamw_step(void) {
    const size_t dIn = 256, rank = 16, dOut = 256, nA = rank * dIn;
    float *x = (float *)malloc(dIn * sizeof(float));
    float *A = (float *)malloc(nA * sizeof(float));
    float *B = (float *)malloc(dOut * rank * sizeof(float));
    float *dA = (float *)calloc(nA, sizeof(float));
    float *dB = (float *)calloc(dOut * rank, sizeof(float));
    float *mA = (float *)calloc(nA, sizeof(float));
    float *vA = (float *)calloc(nA, sizeof(float));
    float h[16], dH[16], y[256], dY[256];
    for (size_t i = 0; i < dIn; ++i) x[i] = (float)((int)(i % 13) - 6) * 0.1f;
    for (size_t i = 0; i < nA; ++i) A[i] = (float)((int)(i % 7) - 3) * 0.02f;
    for (size_t i = 0; i < dOut * rank; ++i) B[i] = (float)((int)(i % 9) - 4) * 0.02f;
    const size_t iters = 300;
    // 1 warmup step (matching al)
    for (size_t pass = 0; pass <= iters; ++pass) {
        if (pass == 1) break;
        memset(y, 0, sizeof(y)); memset(dA, 0, nA * sizeof(float)); memset(dB, 0, dOut * rank * sizeof(float));
        for (size_t r = 0; r < rank; ++r) h[r] = dot_f32(A + r * dIn, x, dIn);
        for (size_t o = 0; o < dOut; ++o) y[o] = dot_f32(B + o * rank, h, rank);
        float mx = y[0]; for (size_t i = 1; i < dOut; ++i) if (y[i] > mx) mx = y[i];
        float sm = 0.0f; for (size_t i = 0; i < dOut; ++i) { dY[i] = expf(y[i] - mx); sm += dY[i]; }
        float inv = 1.0f / sm; for (size_t i = 0; i < dOut; ++i) dY[i] *= inv;
        dY[7] -= 1.0f;
        memset(dH, 0, sizeof(dH));
        for (size_t o = 0; o < dOut; ++o)
            for (size_t r = 0; r < rank; ++r) { dB[o * rank + r] += dY[o] * h[r]; dH[r] += dY[o] * B[o * rank + r]; }
        for (size_t r = 0; r < rank; ++r)
            for (size_t i = 0; i < dIn; ++i) dA[r * dIn + i] += dH[r] * x[i];
        for (size_t i = 0; i < nA; ++i) {
            float g = dA[i];
            mA[i] = 0.9f * mA[i] + 0.1f * g;
            vA[i] = 0.999f * vA[i] + 0.001f * g * g;
            A[i] = A[i] * (1.0f - 1e-5f) - 0.001f * ((mA[i] * 10.0f) / (sqrtf(vA[i] * 1000.0f) + 1e-8f));
        }
    }
    uint64_t t0 = now_ns();
    float lossSum = 0.0f;
    for (size_t it = 0; it < iters; ++it) {
        memset(y, 0, sizeof(y)); memset(dA, 0, nA * sizeof(float)); memset(dB, 0, dOut * rank * sizeof(float));
        for (size_t r = 0; r < rank; ++r) h[r] = dot_f32(A + r * dIn, x, dIn);
        for (size_t o = 0; o < dOut; ++o) y[o] = dot_f32(B + o * rank, h, rank);
        float mx = y[0]; for (size_t i = 1; i < dOut; ++i) if (y[i] > mx) mx = y[i];
        float sm = 0.0f; for (size_t i = 0; i < dOut; ++i) { dY[i] = expf(y[i] - mx); sm += dY[i]; }
        float inv = 1.0f / sm; for (size_t i = 0; i < dOut; ++i) dY[i] *= inv;
        size_t tgt = it & 63;
        lossSum += -logf(dY[tgt] > 1e-7f ? dY[tgt] : 1e-7f);
        dY[tgt] -= 1.0f;
        memset(dH, 0, sizeof(dH));
        for (size_t o = 0; o < dOut; ++o)
            for (size_t r = 0; r < rank; ++r) { dB[o * rank + r] += dY[o] * h[r]; dH[r] += dY[o] * B[o * rank + r]; }
        for (size_t r = 0; r < rank; ++r)
            for (size_t i = 0; i < dIn; ++i) dA[r * dIn + i] += dH[r] * x[i];
        for (size_t i = 0; i < nA; ++i) {
            float g = dA[i];
            mA[i] = 0.9f * mA[i] + 0.1f * g;
            vA[i] = 0.999f * vA[i] + 0.001f * g * g;
            A[i] = A[i] * (1.0f - 1e-5f) - 0.001f * ((mA[i] * 10.0f) / (sqrtf(vA[i] * 1000.0f) + 1e-8f));
        }
    }
    uint64_t dt = now_ns() - t0;
    printf("lora_r16_adamw_step %llu %zu %lld\n", (unsigned long long)dt, iters, (long long)(lossSum * 10.0f));
    free(x); free(A); free(B); free(dA); free(dB); free(mA); free(vA);
}

static float dot_q8_q8_ext(const uint8_t *restrict a, const uint8_t *restrict b, size_t blocks) {
    float acc = 0.0f;
    for (size_t blk = 0; blk < blocks; ++blk) {
        const uint8_t *pa = a + blk * 34, *pb = b + blk * 34;
        float da = f16_to_f32_ext((uint16_t)pa[0] | ((uint16_t)pa[1] << 8));
        float db = f16_to_f32_ext((uint16_t)pb[0] | ((uint16_t)pb[1] << 8));
        int32_t s = 0;
        for (size_t j = 0; j < 32; ++j) s += (int32_t)(int8_t)pa[2 + j] * (int32_t)(int8_t)pb[2 + j];
        acc = fmaf(da * db, (float)s, acc);
    }
    return acc;
}

static void bench_q8_q8_sdot_matvec(void) {
    const size_t rows = 256, bpr = 32, total = rows * bpr;
    uint8_t *w = (uint8_t *)malloc(total * 34);
    uint8_t *xQ8 = (uint8_t *)malloc(bpr * 34);
    float *out = (float *)malloc(rows * sizeof(float));
    for (size_t b = 0; b < total; ++b) {
        w[b * 34] = 0x00; w[b * 34 + 1] = 0x30;
        for (size_t j = 0; j < 32; ++j) w[b * 34 + 2 + j] = (uint8_t)((b * 31 + j * 11) & 0xFF);
    }
    for (size_t b = 0; b < bpr; ++b) {
        xQ8[b * 34] = 0x00; xQ8[b * 34 + 1] = 0x34;
        for (size_t j = 0; j < 32; ++j) xQ8[b * 34 + 2 + j] = (uint8_t)(int8_t)(((int)(b * 7 + j * 3) % 15) - 7);
    }
    for (size_t r = 0; r < rows; ++r) out[r] = dot_q8_q8_ext(w + r * bpr * 34, xQ8, bpr);
    const size_t iters = 400;
    uint64_t t0 = now_ns();
    float acc = 0.0f;
    for (size_t it = 0; it < iters; ++it) {
        xQ8[2 + (it & 31)] = (uint8_t)(int8_t)((int)(it & 15) - 7);
        for (size_t r = 0; r < rows; ++r) out[r] = dot_q8_q8_ext(w + r * bpr * 34, xQ8, bpr);
        acc += out[0] + out[rows - 1];
    }
    uint64_t dt = now_ns() - t0;
    printf("q8_q8_sdot_matvec %llu %zu %lld\n", (unsigned long long)dt, iters, (long long)(acc * 10.0f));
    free(w); free(xQ8); free(out);
}

int main(void) {
    bench_flash_attn_online();
    bench_turboquant_rabitq();
    bench_speculative_verify();
    bench_json_grammar_mask();
    bench_embed_topk();
    bench_sparse24_gemv();
    bench_vit_patch_attn();
    bench_iq4_xs_matvec();
    bench_quant_transformer_decode();
    bench_lora_adamw_step();
    bench_q8_q8_sdot_matvec();
    return 0;
}
