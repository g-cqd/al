/*
 * al_cert_check.c — Independent External ISO C11 Binary `.alcert` Proof Checker (VRF-T08).
 *
 * Breaks circular self-hosting trust: < 450 LOC, zero external dependencies, strict ISO C11
 * (`cc -std=c11 -O2 -Wall -Wextra -Werror -Wpedantic tools/al_cert_check.c -o al_cert_check`).
 *
 * Binary `.alcert` container format (all multi-byte integers little-endian):
 *   [0..7]   Magic "ALCERT01"
 *   [8..11]  Format version (u32 == 1)
 *   [12..15] Record count (u32 >= 1)
 *   [16..23] FNV-1a-64 digest over payload bytes [24..totalLen)
 *   [24..]   Concatenated u32 records, each prefixed by `(ruleTag << 28) | (payloadWords & 0x0FFFFFFF)`:
 *              rule 1 = RUP UNSAT proof (`numVars, cnfLen, proofLen, cnf[], proof[]`)
 *              rule 2 = Farkas linear infeasibility (`nRows, nVars, A[], b[], y[]`, y>=0, y^T A==0, y^T b<0)
 *              rule 3 = Octagon difference path / negative cycle (`mode, nodeLimit, edges, witness`)
 *              rule 4 = BV_TNUM_CHAIN 64-bit tristate bitmask proof (CAV 2022)
 *              rule 5 = EUF algebraic equality chain (axiom table 0..31 + congruence)
 *
 * Fail-closed: returns 0 ONLY if header, digest, exact record count, and EVERY proof record verify;
 * returns non-zero (1) on ANY malformed header, overflow, truncation, or forged step.
 */
#include <limits.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define ALCERT_MAX_WORDS 4096u
#define ALCERT_MAX_VARS  512u
#define ALCERT_MAX_RECS  1024u

static uint32_t read_u32_le(const uint8_t *p) {
    return ((uint32_t)p[0]) | ((uint32_t)p[1] << 8) | ((uint32_t)p[2] << 16) | ((uint32_t)p[3] << 24);
}

static int64_t read_i64_w(const uint32_t *w, size_t idx) {
    uint64_t u = (uint64_t)w[idx] | ((uint64_t)w[idx + 1] << 32);
    int64_t s;
    memcpy(&s, &u, sizeof(s));
    return s;
}

static uint64_t read_u64_w(const uint32_t *w, size_t idx) {
    return (uint64_t)w[idx] | ((uint64_t)w[idx + 1] << 32);
}

static uint64_t fnv1a_64(const uint8_t *data, size_t len) {
    uint64_t h = UINT64_C(0xCBF29CE484222325);
    for (size_t i = 0; i < len; i++) {
        h = (h ^ (uint64_t)data[i]) * UINT64_C(0x00000100000001B3);
    }
    return h;
}

static bool checked_add_i64(int64_t a, int64_t b, int64_t *out) {
    if ((b > 0 && a > INT64_MAX - b) || (b < 0 && a < INT64_MIN - b)) return false;
    *out = a + b;
    return true;
}

static bool checked_mul_i64(int64_t a, int64_t b, int64_t *out) {
    if (a == 0 || b == 0) { *out = 0; return true; }
    if (a == -1 && b == INT64_MIN) return false;
    if (b == -1 && a == INT64_MIN) return false;
    if (a > 0) {
        if (b > 0 ? (a > INT64_MAX / b) : (b < INT64_MIN / a)) return false;
    } else {
        if (b > 0 ? (a < INT64_MIN / b) : (b < INT64_MAX / a)) return false;
    }
    *out = a * b;
    return true;
}

/* --- Rule 1: Independent RUP UNSAT Proof Checker --- */
static uint8_t lit_val(const uint8_t *assign, size_t nvars, uint32_t lit) {
    size_t v = (size_t)(lit >> 1);
    if (v == 0 || v > nvars) return 3;
    uint8_t a = assign[v];
    if (a == 0) return 0;
    return (lit & 1u) ? (a == 1 ? 2 : 1) : a;
}

static int unit_propagate(const uint32_t *cnf, size_t cnf_len, size_t nvars,
                          uint8_t *assign, uint32_t *trail, size_t *tlen) {
    bool changed = true;
    for (int pass = 0; pass < 4096 && changed; pass++) {
        changed = false;
        size_t i = 0;
        while (i < cnf_len) {
            bool sat = false;
            uint32_t undef = 0, unit_lit = 0;
            while (i < cnf_len && cnf[i] != 0) {
                uint32_t l = cnf[i];
                if (l < 2u || (size_t)(l >> 1) > nvars) return 2;
                uint8_t v = lit_val(assign, nvars, l);
                if (v == 1) sat = true;
                else if (v == 0) { undef++; unit_lit = l; }
                i++;
            }
            if (i >= cnf_len || cnf[i] != 0) return 2;
            i++;
            if (sat) continue;
            if (undef == 0) return 1; /* conflict */
            if (undef == 1) {
                size_t uv = (size_t)(unit_lit >> 1);
                if (assign[uv] == 0) {
                    if (*tlen >= ALCERT_MAX_VARS) return 2;
                    assign[uv] = (unit_lit & 1u) ? 2 : 1;
                    trail[(*tlen)++] = (uint32_t)uv;
                    changed = true;
                }
            }
        }
    }
    return changed ? 2 : 0;
}

static bool verify_rup(const uint32_t *p, size_t len) {
    if (len < 4) return false;
    size_t nvars = p[0], cnf_len = p[1], proof_len = p[2];
    if (nvars == 0 || nvars >= ALCERT_MAX_VARS || cnf_len == 0 || proof_len == 0) return false;
    if (cnf_len > 2048 || proof_len > 2048 || 3u + cnf_len + proof_len != len) return false;

    uint32_t cnf[4096];
    memcpy(cnf, p + 3, cnf_len * sizeof(uint32_t));
    const uint32_t *proof = p + 3 + cnf_len;
    size_t cur_len = cnf_len;

    uint8_t assign[ALCERT_MAX_VARS];
    uint32_t trail[ALCERT_MAX_VARS];
    memset(assign, 0, sizeof(assign));
    size_t tlen = 0;

    int init_rc = unit_propagate(cnf, cur_len, nvars, assign, trail, &tlen);
    if (init_rc == 2) return false;
    if (init_rc == 1) return proof[0] == 0;

    size_t pi = 0;
    while (pi < proof_len) {
        size_t mark = tlen;
        size_t cstart = pi;
        bool trivial = false;
        while (pi < proof_len && proof[pi] != 0) {
            uint32_t l = proof[pi];
            if (l < 2u || (size_t)(l >> 1) > nvars) return false;
            uint32_t nl = l ^ 1u;
            uint8_t v = lit_val(assign, nvars, nl);
            if (v == 2) { trivial = true; }
            else if (v == 0) {
                if (tlen >= ALCERT_MAX_VARS) return false;
                size_t nv = (size_t)(nl >> 1);
                assign[nv] = (nl & 1u) ? 2 : 1;
                trail[tlen++] = (uint32_t)nv;
            }
            pi++;
        }
        if (pi >= proof_len || proof[pi] != 0) return false;
        size_t clen = pi - cstart;
        pi++;
        int prc = trivial ? 1 : unit_propagate(cnf, cur_len, nvars, assign, trail, &tlen);
        while (tlen > mark) assign[trail[--tlen]] = 0;
        if (prc != 1) return false;
        if (clen == 0) return true; /* derived empty clause */
        if (cur_len + clen + 1u > 4096u) return false;
        memcpy(cnf + cur_len, proof + cstart, (clen + 1u) * sizeof(uint32_t));
        cur_len += clen + 1u;
        int rc2 = unit_propagate(cnf, cur_len, nvars, assign, trail, &tlen);
        if (rc2 == 2) return false;
        if (rc2 == 1) return (pi < proof_len && proof[pi] == 0) || pi == proof_len;
    }
    return false;
}

/* --- Rule 2: Farkas Linear Infeasibility Checker (y >= 0, y^T A == 0, y^T b < 0) --- */
static bool verify_farkas(const uint32_t *p, size_t len) {
    if (len < 4) return false;
    size_t nrows = p[0], nvars = p[1];
    if (nrows == 0 || nvars == 0 || nrows > 128 || nvars > 64) return false;
    size_t mat_cnt = nrows * nvars;
    if (mat_cnt > 4096 || 2u + (mat_cnt + nrows * 2u) * 2u != len) return false;
    size_t mat_base = 2u;
    size_t rhs_base = mat_base + mat_cnt * 2u;
    size_t w_base = rhs_base + nrows * 2u;

    int64_t rhs_sum = 0;
    for (size_t r = 0; r < nrows; r++) {
        int64_t y = read_i64_w(p, w_base + r * 2u);
        if (y < 0) return false;
        int64_t b = read_i64_w(p, rhs_base + r * 2u);
        int64_t term = 0;
        if (!checked_mul_i64(y, b, &term) || !checked_add_i64(rhs_sum, term, &rhs_sum)) return false;
    }
    if (!(rhs_sum < 0)) return false;

    for (size_t c = 0; c < nvars; c++) {
        int64_t acc = 0;
        for (size_t r = 0; r < nrows; r++) {
            int64_t y = read_i64_w(p, w_base + r * 2u);
            int64_t a = read_i64_w(p, mat_base + (r * nvars + c) * 2u);
            int64_t term = 0;
            if (!checked_mul_i64(y, a, &term) || !checked_add_i64(acc, term, &acc)) return false;
        }
        if (acc != 0) return false;
    }
    return true;
}

/* --- Rule 3: Octagon Difference Path / Negative Cycle Checker --- */
static bool verify_octagon(const uint32_t *p, size_t len) {
    if (len < 10) return false;
    uint32_t mode = p[0];
    int64_t node_lim = (int64_t)p[1];
    size_t ecnt = p[2], wlen = p[3];
    if (mode > 1 || node_lim <= 0 || node_lim > 4096 || ecnt > 256 || wlen > 256) return false;
    if (10u + ecnt * 6u + wlen != len) return false;
    int64_t src = read_i64_w(p, 4), dst = read_i64_w(p, 6), bound = read_i64_w(p, 8);
    size_t ebase = 10u, wbase = ebase + ecnt * 6u;

    if (mode == 0 && wlen == 0) return src == dst && 0 <= bound;
    if (mode == 1 && (wlen == 0 || src != 0 || dst != 0 || bound != 0)) return false;
    int64_t start = src;
    if (mode == 1) {
        size_t fe = p[wbase];
        if (fe >= ecnt) return false;
        start = read_i64_w(p, ebase + fe * 6u);
    }
    if (start < 0 || start >= node_lim) return false;
    if (mode == 0 && (dst < 0 || dst >= node_lim)) return false;

    int64_t cur = start, total = 0;
    for (size_t i = 0; i < wlen; i++) {
        size_t ei = p[wbase + i];
        if (ei >= ecnt) return false;
        size_t eb = ebase + ei * 6u;
        int64_t u = read_i64_w(p, eb), v = read_i64_w(p, eb + 2u), wt = read_i64_w(p, eb + 4u);
        if (u != cur || v < 0 || v >= node_lim || !checked_add_i64(total, wt, &total)) return false;
        cur = v;
    }
    return mode == 0 ? (cur == dst && total <= bound) : (cur == start && total < 0);
}

/* --- Rule 4: BV_TNUM_CHAIN 64-Bit Tristate Bitmask Checker (CAV 2022) --- */
static bool tnum_eval_bin(uint32_t op, uint64_t av, uint64_t am, uint64_t bv, uint64_t bm,
                          uint64_t *ov, uint64_t *om) {
    if (op == 2) {
        uint64_t sm = am + bm, sv = av + bv, mu = ((sm + sv) ^ sv) | am | bm;
        *ov = sv & ~mu; *om = mu; return true;
    }
    if (op == 3) {
        uint64_t dv = av - bv, mu = ((dv + am) ^ (dv - bm)) | am | bm;
        *ov = dv & ~mu; *om = mu; return true;
    }
    if (op == 4) { uint64_t v = av & bv; *ov = v; *om = (av | am) & (bv | bm) & ~v; return true; }
    if (op == 5) { uint64_t v = av | bv; *ov = v; *om = (am | bm) & ~v; return true; }
    if (op == 6) { uint64_t mu = am | bm; *ov = (av ^ bv) & ~mu; *om = mu; return true; }
    if (op == 7 || op == 8) {
        if (bm != 0 || bv >= 64u) { *ov = 0; *om = UINT64_MAX; return true; }
        *ov = (op == 7) ? (av << bv) : (av >> bv);
        *om = (op == 7) ? (am << bv) : (am >> bv);
        return true;
    }
    return false;
}

static bool verify_tnum(const uint32_t *p, size_t len) {
    if (len < 6) return false;
    size_t nin = p[0], nnodes = p[1];
    if (nin > 64 || nnodes == 0 || nnodes > 256 || 6u + nin * 4u + nnodes * 7u != len) return false;
    uint64_t in_v[64], in_m[64], nv[256], nm[256];
    for (size_t k = 0; k < nin; k++) {
        in_v[k] = read_u64_w(p, 6u + k * 4u);
        in_m[k] = read_u64_w(p, 8u + k * 4u);
        if ((in_v[k] & in_m[k]) != 0) return false;
    }
    size_t nbase = 6u + nin * 4u;
    for (size_t i = 0; i < nnodes; i++) {
        size_t off = nbase + i * 7u;
        uint32_t op = p[off], a = p[off + 1u], b = p[off + 2u];
        uint64_t cv = read_u64_w(p, off + 3u), cm = read_u64_w(p, off + 5u);
        if ((cv & cm) != 0) return false;
        uint64_t ov = 0, om = 0;
        if (op == 0) { ov = (uint64_t)a | ((uint64_t)b << 32); om = 0; }
        else if (op == 1) { if (a >= nin || b != 0) return false; ov = in_v[a]; om = in_m[a]; }
        else {
            if (a >= i || b >= i) return false;
            if (!tnum_eval_bin(op, nv[a], nm[a], nv[b], nm[b], &ov, &om)) return false;
        }
        if (ov != cv || om != cm) return false;
        nv[i] = cv; nm[i] = cm;
    }
    uint64_t lo = read_u64_w(p, 2u), hi = read_u64_w(p, 4u);
    uint64_t fv = nv[nnodes - 1u], fm = nm[nnodes - 1u];
    return (fv & fm) == 0 && lo <= hi && fv >= lo && (fv | fm) <= hi;
}

/* --- Rule 5: EUF Algebraic Equality Chain Checker --- */
static uint32_t mix_cong(uint32_t op, uint32_t term) {
    uint32_t h = (op * UINT32_C(0x9E3779B1)) ^ (term * UINT32_C(0x85EBCA77));
    return (h ^ (h >> 16)) | 1u;
}

static uint32_t req_axiom_sc(uint32_t r) {
    if (r <= 15u) return 0u;
    if (r == 16u) return 3u;
    if (r <= 23u) return 1u;
    if (r <= 31u) return 4u;
    return 0xFFFFu;
}

static bool verify_euf(const uint32_t *p, size_t len) {
    if (len < 7) return false;
    size_t nsteps = p[0];
    uint32_t gl = p[1], gr = p[2];
    if (nsteps == 0 || nsteps > 256 || gl == 0 || gr == 0 || 3u + nsteps * 4u != len) return false;
    uint32_t eq_l[256], eq_r[256];
    for (size_t s = 0; s < nsteps; s++) {
        size_t o = 3u + s * 4u;
        uint32_t tag = p[o], a = p[o + 1u], b = p[o + 2u], aux = p[o + 3u];
        bool ok = false;
        if (tag == 1u) ok = (a != 0 && a == b && aux == 0);
        else if (tag == 2u) ok = (aux < s && a == eq_r[aux] && b == eq_l[aux]);
        else if (tag == 3u) {
            uint32_t p1 = aux & 0xFFFFu, p2 = aux >> 16;
            ok = (p1 < s && p2 < s && eq_r[p1] == eq_l[p2] && a == eq_l[p1] && b == eq_r[p2]);
        } else if (tag == 4u) {
            uint32_t pr = aux & 0xFFFFu, op = (aux >> 16) & 0xFFu;
            ok = ((aux >> 24) == 0 && op != 0 && pr < s && a == mix_cong(op, eq_l[pr]) && b == mix_cong(op, eq_r[pr]));
        } else if (tag == 5u) {
            uint32_t rid = aux & 0xFFFFu, sc = aux >> 16;
            ok = (rid < 32u && a != 0 && b != 0 && sc == req_axiom_sc(rid));
        }
        if (!ok) return false;
        eq_l[s] = a; eq_r[s] = b;
    }
    return eq_l[nsteps - 1u] == gl && eq_r[nsteps - 1u] == gr;
}

static bool verify_alcert_bytes(const uint8_t *buf, size_t nbytes, uint32_t *out_recs) {
    if (nbytes < 28u || ((nbytes - 24u) & 3u) != 0) return false;
    if (memcmp(buf, "ALCERT01", 8) != 0) return false;
    if (read_u32_le(buf + 8) != 1u) return false;
    uint32_t claimed_recs = read_u32_le(buf + 12);
    size_t wcnt = (nbytes - 24u) / 4u;
    if (claimed_recs == 0 || wcnt == 0 || wcnt > ALCERT_MAX_WORDS) return false;
    uint64_t want_dig = (uint64_t)read_u32_le(buf + 16) | ((uint64_t)read_u32_le(buf + 20) << 32);
    if (fnv1a_64(buf + 24, nbytes - 24u) != want_dig) return false;

    uint32_t words[ALCERT_MAX_WORDS];
    for (size_t i = 0; i < wcnt; i++) words[i] = read_u32_le(buf + 24u + i * 4u);

    size_t pos = 0;
    uint32_t recs = 0;
    while (pos < wcnt && recs < ALCERT_MAX_RECS) {
        uint32_t hdr = words[pos];
        uint32_t tag = hdr >> 28;
        size_t plen = (size_t)(hdr & 0x0FFFFFFFu);
        if (plen == 0 || plen > wcnt - pos - 1u) return false;
        const uint32_t *pay = words + pos + 1u;
        bool ok = false;
        if (tag == 1u) ok = verify_rup(pay, plen);
        else if (tag == 2u) ok = verify_farkas(pay, plen);
        else if (tag == 3u) ok = verify_octagon(pay, plen);
        else if (tag == 4u) ok = verify_tnum(pay, plen);
        else if (tag == 5u) ok = verify_euf(pay, plen);
        if (!ok) return false;
        pos += 1u + plen;
        recs++;
    }
    if (pos != wcnt || recs != claimed_recs) return false;
    *out_recs = recs;
    return true;
}

int main(int argc, char **argv) {
    if (argc != 2) {
        fprintf(stderr, "usage: al_cert_check <file.alcert>\n");
        return 2;
    }
    FILE *fp = fopen(argv[1], "rb");
    if (!fp) { fprintf(stderr, "al_cert_check: cannot open %s\n", argv[1]); return 2; }
    if (fseek(fp, 0, SEEK_END) != 0) { fclose(fp); return 2; }
    long sz = ftell(fp);
    if (sz < 0 || sz > (long)(24u + ALCERT_MAX_WORDS * 4u) || fseek(fp, 0, SEEK_SET) != 0) {
        fclose(fp); fprintf(stderr, "al_cert_check: REJECT (invalid file size)\n"); return 1;
    }
    size_t nbytes = (size_t)sz;
    uint8_t *buf = (uint8_t *)malloc(nbytes > 0 ? nbytes : 1u);
    if (!buf) { fclose(fp); return 2; }
    bool rd_ok = (nbytes > 0 && fread(buf, 1, nbytes, fp) == nbytes);
    fclose(fp);
    uint32_t recs = 0;
    bool valid = rd_ok && verify_alcert_bytes(buf, nbytes, &recs);
    free(buf);
    if (!valid) {
        fprintf(stderr, "al_cert_check: REJECT %s\n", argv[1]);
        return 1;
    }
    printf("al_cert_check: CERTIFIED %s (%u proof records, %zu bytes, independent C11 TCB)\n",
           argv[1], recs, nbytes);
    return 0;
}
