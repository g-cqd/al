/* Tiny POSIX C11 CLI harness for the pure-al Stage-1 self-hosting compiler (`al1` / `al2` / `al3`).
 * All lexing, AST parsing, symbol indexing, and C11 code generation execute in 100% pure `al`!
 * Single-parse per file: emits prototypes into `proto_out` and bodies into `body_out` in 1 pass.
 */
#include <stdint.h>
#include <stddef.h>
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>
#include <sys/wait.h>
#include <spawn.h>
extern char **environ;
#include "al1_llvm_dl.h"
#include "al1_llvm_capi.h"

typedef struct { uint8_t *ptr; size_t count; } al_span_u8;
typedef struct { uint32_t *ptr; size_t count; } al_span_u32;
typedef struct { uint64_t *ptr; size_t count; } al_span_u64;
typedef struct { int64_t *ptr; size_t count; } al_span_i64;

#ifdef AL1_STAGE0_LLVM
extern void al_emit_c11_prelude(uint8_t *out_p, size_t out_n, uint32_t *cur_p, size_t cur_n);
extern uint32_t al1_parse_and_index(
    uint8_t *src_p, size_t src_n, uint32_t file_id,
    uint64_t *toks_p, size_t toks_n, uint8_t *scr_p, size_t scr_n,
    uint32_t *ast_p, size_t ast_n, uint32_t *ext_p, size_t ext_n, uint32_t *st_p, size_t st_n,
    uint64_t *syms_p, size_t syms_n, uint32_t *sst_p, size_t sst_n
);
extern void al1_emit_both(
    uint8_t *src_p, size_t src_n, uint64_t *toks_p, size_t toks_n,
    uint32_t *ast_p, size_t ast_n, uint32_t *ext_p, size_t ext_n, uint32_t mod_root,
    uint8_t *pout_p, size_t pout_n, uint32_t *pcur_p, size_t pcur_n,
    uint8_t *bout_p, size_t bout_n, uint32_t *bcur_p, size_t bcur_n
);
extern size_t al1_emit_llvm(
    uint8_t *src_p, size_t src_n, uint64_t *toks_p, size_t toks_n,
    uint32_t *ast_p, size_t ast_n, uint32_t *ext_p, size_t ext_n,
    uint64_t *syms_p, size_t syms_n, uint32_t sym_cnt, uint32_t mod_root,
    uint8_t *out_p, size_t out_n, uint32_t *cur_p, size_t cur_n
);
extern size_t al1_emit_llvm_bin(
    uint8_t *src_p, size_t src_n, uint64_t *toks_p, size_t toks_n,
    uint32_t *ast_p, size_t ast_n, uint32_t *ext_p, size_t ext_n,
    uint64_t *syms_p, size_t syms_n, uint32_t sym_cnt, uint32_t mod_root,
    uint64_t *bin_p, size_t bin_n, uint32_t *cur_p, size_t cur_n
);
extern uint32_t al1_extract_imports(
    uint8_t *src_p, size_t src_n, uint64_t *toks_p, size_t toks_n,
    uint8_t *scr_p, size_t scr_n, uint8_t *out_p, size_t out_n, uint32_t *cur_p, size_t cur_n
);
extern size_t al1_topo_sort(
    size_t node_count, uint32_t *rp_p, size_t rp_n, uint32_t *ci_p, size_t ci_n,
    uint32_t *ind_p, size_t ind_n, uint8_t *vis_p, size_t vis_n, uint32_t *ord_p, size_t ord_n
);
extern uint32_t al1_check_module(
    uint8_t *src_p, size_t src_n, uint64_t *toks_p, size_t toks_n,
    uint32_t *ast_p, size_t ast_n, uint32_t *ext_p, size_t ext_n,
    uint64_t *syms_p, size_t syms_n, uint32_t sym_cnt, uint32_t mod_root,
    uint32_t *rep_p, size_t rep_n
);
extern uint32_t al1_verify_module(
    uint8_t *src_p, size_t src_n, uint64_t *toks_p, size_t toks_n,
    uint32_t *ast_p, size_t ast_n, uint32_t *ext_p, size_t ext_n,
    uint64_t *syms_p, size_t syms_n, uint32_t sym_cnt, uint32_t mod_root,
    uint32_t *rep_p, size_t rep_n
);
#define CALL_PRELUDE(out, cur) al_emit_c11_prelude((out).ptr, (out).count, (cur).ptr, (cur).count)
#define CALL_PARSE(src, fid, toks, scr, ast, ext, st, syms, sst) \
    al1_parse_and_index((src).ptr, (src).count, (fid), (toks).ptr, (toks).count, (scr).ptr, (scr).count, \
        (ast).ptr, (ast).count, (ext).ptr, (ext).count, (st).ptr, (st).count, (syms).ptr, (syms).count, (sst).ptr, (sst).count)
#define CALL_EMIT(src, toks, ast, ext, root, pout, pcur, bout, bcur) \
    al1_emit_both((src).ptr, (src).count, (toks).ptr, (toks).count, (ast).ptr, (ast).count, (ext).ptr, (ext).count, (root), \
        (pout).ptr, (pout).count, (pcur).ptr, (pcur).count, (bout).ptr, (bout).count, (bcur).ptr, (bcur).count)
#define CALL_EMIT_LLVM(src, toks, ast, ext, syms, scnt, root, out, cur) \
    al1_emit_llvm((src).ptr, (src).count, (toks).ptr, (toks).count, (ast).ptr, (ast).count, (ext).ptr, (ext).count, \
        (syms).ptr, (syms).count, (scnt), (root), (out).ptr, (out).count, (cur).ptr, (cur).count)
#define CALL_EMIT_LLVM_BIN(src, toks, ast, ext, syms, scnt, root, bin, cur) \
    al1_emit_llvm_bin((src).ptr, (src).count, (toks).ptr, (toks).count, (ast).ptr, (ast).count, (ext).ptr, (ext).count, \
        (syms).ptr, (syms).count, (scnt), (root), (bin).ptr, (bin).count, (cur).ptr, (cur).count)
#define CALL_EXTRACT_IMPORTS(src, toks, scr, out, cur) \
    al1_extract_imports((src).ptr, (src).count, (toks).ptr, (toks).count, (scr).ptr, (scr).count, (out).ptr, (out).count, (cur).ptr, (cur).count)
#define CALL_TOPO_SORT(n, rp, ci, ind, vis, ord) \
    al1_topo_sort((n), (rp).ptr, (rp).count, (ci).ptr, (ci).count, (ind).ptr, (ind).count, (vis).ptr, (vis).count, (ord).ptr, (ord).count)
#define CALL_CHECK_MOD(src, toks, ast, ext, syms, scnt, root, rep) \
    al1_check_module((src).ptr, (src).count, (toks).ptr, (toks).count, (ast).ptr, (ast).count, (ext).ptr, (ext).count, \
        (syms).ptr, (syms).count, (scnt), (root), (rep).ptr, (rep).count)
#define CALL_VERIFY_MOD(src, toks, ast, ext, syms, scnt, root, rep) \
    al1_verify_module((src).ptr, (src).count, (toks).ptr, (toks).count, (ast).ptr, (ast).count, (ext).ptr, (ext).count, \
        (syms).ptr, (syms).count, (scnt), (root), (rep).ptr, (rep).count)
#else
extern void al_emit_c11_prelude(al_span_u8 out, al_span_u32 cur);
extern uint32_t al1_parse_and_index(
    al_span_u8 src, uint32_t file_id, al_span_u64 toks, al_span_u8 scratch,
    al_span_u32 ast, al_span_u32 extra, al_span_u32 st, al_span_u64 syms, al_span_u32 sym_st
);
extern void al1_emit_both(
    al_span_u8 src, al_span_u64 toks, al_span_u32 ast, al_span_u32 extra, uint32_t mod_root,
    al_span_u8 proto_out, al_span_u32 pcur, al_span_u8 body_out, al_span_u32 bcur
);
extern size_t al1_emit_llvm(
    al_span_u8 src, al_span_u64 toks, al_span_u32 ast, al_span_u32 extra,
    al_span_u64 syms, uint32_t sym_cnt, uint32_t mod_root,
    al_span_u8 out, al_span_u32 cur
);
extern size_t al1_emit_llvm_bin(
    al_span_u8 src, al_span_u64 toks, al_span_u32 ast, al_span_u32 extra,
    al_span_u64 syms, uint32_t sym_cnt, uint32_t mod_root,
    al_span_u64 bin_out, al_span_u32 cur
);
extern uint32_t al1_extract_imports(
    al_span_u8 src, al_span_u64 toks, al_span_u8 scratch, al_span_u8 out, al_span_u32 cur
);
extern size_t al1_topo_sort(
    size_t node_count, al_span_u32 row_ptr, al_span_u32 col_idx,
    al_span_u32 indeg, al_span_u8 visited, al_span_u32 out_order
);
extern uint32_t al1_check_module(
    al_span_u8 src, al_span_u64 toks, al_span_u32 ast, al_span_u32 extra,
    al_span_u64 syms, uint32_t sym_cnt, uint32_t mod_root, al_span_u32 rep
);
extern uint32_t al1_verify_module(
    al_span_u8 src, al_span_u64 toks, al_span_u32 ast, al_span_u32 extra,
    al_span_u64 syms, uint32_t sym_cnt, uint32_t mod_root, al_span_u32 rep
);
#define CALL_PRELUDE(out, cur) al_emit_c11_prelude((out), (cur))
#define CALL_PARSE(src, fid, toks, scr, ast, ext, st, syms, sst) \
    al1_parse_and_index((src), (fid), (toks), (scr), (ast), (ext), (st), (syms), (sst))
#define CALL_EMIT(src, toks, ast, ext, root, pout, pcur, bout, bcur) \
    al1_emit_both((src), (toks), (ast), (ext), (root), (pout), (pcur), (bout), (bcur))
#define CALL_EMIT_LLVM(src, toks, ast, ext, syms, scnt, root, out, cur) \
    al1_emit_llvm((src), (toks), (ast), (ext), (syms), (scnt), (root), (out), (cur))
#define CALL_EMIT_LLVM_BIN(src, toks, ast, ext, syms, scnt, root, bin, cur) \
    al1_emit_llvm_bin((src), (toks), (ast), (ext), (syms), (scnt), (root), (bin), (cur))
#define CALL_EXTRACT_IMPORTS(src, toks, scr, out, cur) \
    al1_extract_imports((src), (toks), (scr), (out), (cur))
#define CALL_TOPO_SORT(n, rp, ci, ind, vis, ord) \
    al1_topo_sort((n), (rp), (ci), (ind), (vis), (ord))
#define CALL_CHECK_MOD(src, toks, ast, ext, syms, scnt, root, rep) \
    al1_check_module((src), (toks), (ast), (ext), (syms), (scnt), (root), (rep))
#define CALL_VERIFY_MOD(src, toks, ast, ext, syms, scnt, root, rep) \
    al1_verify_module((src), (toks), (ast), (ext), (syms), (scnt), (root), (rep))
#endif

static uint64_t al1_now_ns(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC_RAW, &ts);
    return (uint64_t)ts.tv_sec * 1000000000ULL + (uint64_t)ts.tv_nsec;
}

static uint8_t *al1_read_file(const char *path, size_t *out_len) {
    FILE *f = fopen(path, "rb");
    if (!f) return NULL;
    fseek(f, 0, SEEK_END);
    long sz = ftell(f);
    fseek(f, 0, SEEK_SET);
    if (sz < 0) { fclose(f); return NULL; }
    uint8_t *buf = (uint8_t *)malloc((size_t)sz + 1);
    if (!buf) { fclose(f); return NULL; }
    *out_len = fread(buf, 1, (size_t)sz, f);
    buf[*out_len] = 0;
    fclose(f);
    return buf;
}

typedef struct {
    al_span_u64 toks;
    al_span_u32 ast;
    al_span_u32 extra;
    uint32_t root;
    size_t bin_off;
    size_t bin_words;
} al1_parsed_file;

static uint32_t al1_run_bundle_bin(
    int nfiles, uint8_t **bufs, size_t *lens, bool emit_tests,
    al_span_u8 scratch, al_span_u32 st, al_span_u64 syms, al_span_u32 sym_st,
    al_span_u64 bin_out, al_span_u32 bcur, al1_parsed_file *pf_cache
) {
    memset(bcur.ptr, 0, bcur.count * sizeof(uint32_t));
    bcur.ptr[4] = 0xFFFFFFFFU;
    bcur.ptr[7] = emit_tests ? 1U : 0U;
    sym_st.ptr[0] = 0; sym_st.ptr[1] = 0;
    memset(syms.ptr, 0, 8192U * sizeof(uint64_t));
    for (int i = 0; i < nfiles; ++i) {
        al_span_u8 src = { bufs[i], lens[i] };
        pf_cache[i].root = CALL_PARSE(src, (uint32_t)i, pf_cache[i].toks, scratch, pf_cache[i].ast, pf_cache[i].extra, st, syms, sym_st);
        if (st.ptr[3] != 0) return (uint32_t)((i + 1) * 100000U + st.ptr[3]);
    }
    uint32_t total_syms = sym_st.ptr[0];
    for (int i = 0; i < nfiles; ++i) {
        al_span_u8 src = { bufs[i], lens[i] };
        size_t before = bcur.ptr[0];
        (void)CALL_EMIT_LLVM_BIN(src, pf_cache[i].toks, pf_cache[i].ast, pf_cache[i].extra, syms, total_syms, pf_cache[i].root, bin_out, bcur);
        pf_cache[i].bin_off = before;
        pf_cache[i].bin_words = (size_t)bcur.ptr[0] - before;
    }
    return 0;
}

static uint32_t al1_run_bundle(
    int nfiles, uint8_t **bufs, size_t *lens, bool emit_tests, bool emit_llvm,
    al_span_u64 toks, al_span_u8 scratch, al_span_u32 ast, al_span_u32 extra, al_span_u32 st,
    al_span_u64 syms, al_span_u32 sym_st,
    al_span_u8 pout, al_span_u32 pcur, al_span_u8 bout, al_span_u32 bcur,
    al1_parsed_file *pf_cache
) {
    memset(pcur.ptr, 0, pcur.count * sizeof(uint32_t));
    memset(bcur.ptr, 0, bcur.count * sizeof(uint32_t));
    pcur.ptr[4] = 0xFFFFFFFFU; bcur.ptr[4] = 0xFFFFFFFFU;
    pcur.ptr[7] = emit_tests ? 1U : 0U; bcur.ptr[7] = emit_tests ? 1U : 0U;
    sym_st.ptr[0] = 0; sym_st.ptr[1] = 0;
    memset(syms.ptr, 0, 8192U * sizeof(uint64_t));
    if (!emit_llvm) {
        CALL_PRELUDE(pout, pcur);
        for (int i = 0; i < nfiles; ++i) {
            al_span_u8 src = { bufs[i], lens[i] };
            uint32_t root = CALL_PARSE(src, (uint32_t)i, toks, scratch, ast, extra, st, syms, sym_st);
            if (st.ptr[3] != 0) return (uint32_t)((i + 1) * 100000U + st.ptr[3]);
            CALL_EMIT(src, toks, ast, extra, root, pout, pcur, bout, bcur);
        }
    } else {
        // Single-parse multi-file pipeline: Pass 1 parses ONCE & indexes O(1) SemaTable, Pass 2 emits LLVM IR directly!
        for (int i = 0; i < nfiles; ++i) {
            al_span_u8 src = { bufs[i], lens[i] };
            pf_cache[i].root = CALL_PARSE(src, (uint32_t)i, pf_cache[i].toks, scratch, pf_cache[i].ast, pf_cache[i].extra, st, syms, sym_st);
            if (st.ptr[3] != 0) return (uint32_t)((i + 1) * 100000U + st.ptr[3]);
        }
        uint32_t total_syms = sym_st.ptr[0];
        for (int i = 0; i < nfiles; ++i) {
            al_span_u8 src = { bufs[i], lens[i] };
            (void)CALL_EMIT_LLVM(src, pf_cache[i].toks, pf_cache[i].ast, pf_cache[i].extra, syms, total_syms, pf_cache[i].root, bout, bcur);
        }
    }
    return 0;
}

static int al1_discover_graph(
    int seed_cnt, char **seed_paths, al_span_u64 toks, al_span_u8 scratch,
    char ***out_paths, uint8_t ***out_bufs, size_t **out_lens, size_t *out_total
) {
    enum { MAX_MODS = 256, MAX_EDGES = 2048 };
    char *paths[MAX_MODS];
    uint8_t *bufs[MAX_MODS];
    size_t lens[MAX_MODS];
    uint32_t edge_from[MAX_EDGES], edge_to[MAX_EDGES];
    int n = 0, m = 0;

    for (int i = 0; i < seed_cnt && n < MAX_MODS; ++i) {
        size_t len = 0;
        uint8_t *b = al1_read_file(seed_paths[i], &len);
        if (!b) { fprintf(stderr, "al1: cannot read '%s'\n", seed_paths[i]); return -1; }
        paths[n] = (char *)malloc(strlen(seed_paths[i]) + 1);
        strcpy(paths[n], seed_paths[i]);
        bufs[n] = b; lens[n] = len; n++;
    }

    al_span_u8 imp_buf = { (uint8_t *)malloc(16384), 16384 };
    al_span_u32 imp_cur = { (uint32_t *)calloc(4, sizeof(uint32_t)), 4 };

    for (int u = 0; u < n; ++u) {
        al_span_u8 src = { bufs[u], lens[u] };
        (void)CALL_EXTRACT_IMPORTS(src, toks, scratch, imp_buf, imp_cur);
        size_t pos = 0, end = imp_cur.ptr[0];
        while (pos < end) {
            size_t nl = pos;
            while (nl < end && imp_buf.ptr[nl] != '\n') nl++;
            size_t plen = nl - pos;
            if (plen > 0 && plen < 255) {
                char cand[256];
                memcpy(cand, imp_buf.ptr + pos, plen);
                cand[plen] = '\0';
                int v = -1;
                for (int k = 0; k < n; ++k) { if (strcmp(paths[k], cand) == 0) { v = k; break; } }
                if (v < 0 && n < MAX_MODS) {
                    size_t clen = 0;
                    uint8_t *cb = al1_read_file(cand, &clen);
                    if (cb) {
                        v = n;
                        paths[n] = (char *)malloc(plen + 1);
                        memcpy(paths[n], cand, plen + 1);
                        bufs[n] = cb; lens[n] = clen; n++;
                    }
                }
                if (v >= 0 && v != u && m < MAX_EDGES) {
                    bool dup = false;
                    for (int e = 0; e < m; ++e) {
                        if (edge_from[e] == (uint32_t)v && edge_to[e] == (uint32_t)u) { dup = true; break; }
                    }
                    if (!dup) { edge_from[m] = (uint32_t)v; edge_to[m] = (uint32_t)u; m++; }
                }
            }
            pos = nl + 1;
        }
    }
    free(imp_buf.ptr); free(imp_cur.ptr);

    uint32_t rp_arr[MAX_MODS + 1], ci_arr[MAX_EDGES], ind_arr[MAX_MODS], ord_arr[MAX_MODS];
    uint8_t vis_arr[MAX_MODS];
    memset(rp_arr, 0, (size_t)(n + 1) * sizeof(uint32_t));
    for (int e = 0; e < m; ++e) rp_arr[edge_from[e] + 1]++;
    for (int i = 0; i < n; ++i) rp_arr[i + 1] += rp_arr[i];
    uint32_t cur_off[MAX_MODS];
    memcpy(cur_off, rp_arr, (size_t)n * sizeof(uint32_t));
    for (int e = 0; e < m; ++e) ci_arr[cur_off[edge_from[e]]++] = edge_to[e];

    al_span_u32 rp  = { rp_arr,  (size_t)(n + 1) };
    al_span_u32 ci  = { ci_arr,  (size_t)m };
    al_span_u32 ind = { ind_arr, (size_t)n };
    al_span_u8  vis = { vis_arr, (size_t)n };
    al_span_u32 ord = { ord_arr, (size_t)n };
    size_t written = CALL_TOPO_SORT((size_t)n, rp, ci, ind, vis, ord);
    if ((int)written < n) {
        fprintf(stderr, "al1: import cycle detected (%zu/%d modules sorted)\n", written, n);
        return -1;
    }

    *out_paths = (char **)calloc((size_t)n, sizeof(char *));
    *out_bufs  = (uint8_t **)calloc((size_t)n, sizeof(uint8_t *));
    *out_lens  = (size_t *)calloc((size_t)n, sizeof(size_t));
    *out_total = 0;
    for (int i = 0; i < n; ++i) {
        uint32_t id = ord_arr[i];
        (*out_paths)[i] = paths[id];
        (*out_bufs)[i]  = bufs[id];
        (*out_lens)[i]  = lens[id];
        *out_total += lens[id];
    }
    return n;
}

static size_t al1_append_llvm_test_runner(uint8_t *buf, size_t pos, size_t cap, uint32_t ntests) {
    char *p = (char *)buf + pos;
    size_t rem = cap > pos ? cap - pos : 0;
    int n = snprintf(p, rem,
        "declare i32 @printf(ptr, ...)\n"
        "@.al_tp = private unnamed_addr constant [17 x i8] c\"[PASS] test #%%d\\0A\\00\"\n"
        "@.al_tf = private unnamed_addr constant [17 x i8] c\"[FAIL] test #%%d\\0A\\00\"\n"
        "@.al_ts = private unnamed_addr constant [23 x i8] c\"al2-llvm-tests: %%d/%%d\\0A\\00\"\n"
        "define i32 @main() {\nentry:\n  %%pass = alloca i32\n  store i32 0, ptr %%pass\n");
    if (n > 0 && (size_t)n < rem) { pos += (size_t)n; p += n; rem -= (size_t)n; }
    for (uint32_t t = 0; t < ntests; ++t) {
        n = snprintf(p, rem,
            "  %%ok_%u = call zeroext i1 @__al_test_%u()\n"
            "  %%p_%u = load i32, ptr %%pass\n  %%inc_%u = zext i1 %%ok_%u to i32\n"
            "  %%np_%u = add i32 %%p_%u, %%inc_%u\n  store i32 %%np_%u, ptr %%pass\n"
            "  %%fmt_%u = select i1 %%ok_%u, ptr @.al_tp, ptr @.al_tf\n"
            "  %%_pr_%u = call i32 (ptr, ...) @printf(ptr %%fmt_%u, i32 %u)\n",
            t, t, t, t, t, t, t, t, t, t, t, t, t, t);
        if (n > 0 && (size_t)n < rem) { pos += (size_t)n; p += n; rem -= (size_t)n; }
    }
    n = snprintf(p, rem,
        "  %%final = load i32, ptr %%pass\n"
        "  %%_ps = call i32 (ptr, ...) @printf(ptr @.al_ts, i32 %%final, i32 %u)\n"
        "  %%all_ok = icmp eq i32 %%final, %u\n  %%rc = select i1 %%all_ok, i32 0, i32 1\n  ret i32 %%rc\n}\n",
        ntests, ntests);
    if (n > 0 && (size_t)n < rem) pos += (size_t)n;
    return pos;
}

static int al1_link_native_ld(const char *obj_path, const char *exe_path) {
#if defined(__APPLE__)
    const char *sdk = getenv("SDKROOT");
    if (!sdk || !sdk[0]) {
        const char *cands[3] = {
            "/Applications/Xcode.app/Contents/Developer/Platforms/MacOSX.platform/Developer/SDKs/MacOSX.sdk",
            "/Library/Developer/CommandLineTools/SDKs/MacOSX.sdk",
            "/"
        };
        for (int i = 0; i < 3; ++i) {
            if (access(cands[i], F_OK) == 0) { sdk = cands[i]; break; }
        }
    }
    char *ld_argv[16];
    int n = 0;
    ld_argv[n++] = (char *)"/usr/bin/ld";
    ld_argv[n++] = (char *)"-arch";
#if defined(__aarch64__) || defined(__arm64__)
    ld_argv[n++] = (char *)"arm64";
#else
    ld_argv[n++] = (char *)"x86_64";
#endif
    ld_argv[n++] = (char *)"-platform_version";
    ld_argv[n++] = (char *)"macos";
    ld_argv[n++] = (char *)"27.2.0";
    ld_argv[n++] = (char *)"27.2.0";
    ld_argv[n++] = (char *)"-syslibroot";
    ld_argv[n++] = (char *)sdk;
    ld_argv[n++] = (char *)"-lSystem";
    ld_argv[n++] = (char *)"-o";
    ld_argv[n++] = (char *)exe_path;
    ld_argv[n++] = (char *)obj_path;
    ld_argv[n] = NULL;
    pid_t pid = 0;
    int sp = posix_spawn(&pid, "/usr/bin/ld", NULL, NULL, ld_argv, environ);
    if (sp != 0) { fprintf(stderr, "al1-ld: posix_spawn failed (%d)\n", sp); return 50; }
    int status = 0;
    if (waitpid(pid, &status, 0) < 0 || !WIFEXITED(status) || WEXITSTATUS(status) != 0) {
        fprintf(stderr, "al1-ld: /usr/bin/ld failed\n");
        return 51;
    }
    return 0;
#else
    (void)obj_path; (void)exe_path;
    fprintf(stderr, "al1-ld: direct ld_prime linking is macOS-specific\n");
    return 52;
#endif
}

int main(int argc, char **argv) {
    if (argc < 3) {
        fprintf(stderr, "usage:\n  %s resolve <entry.al>\n  %s check|verify|jit|jit-bin [--auto] <file1.al> ...\n  %s build|build-obj|build-obj-bin [--auto] [-O0|-O2|-O3] -o <out> <file1.al> ...\n  %s emit-c|test-c|emit-llvm|test-llvm [--auto] -o <out> <file1.al> ...\n  %s bench|bench-llvm|bench-bin [--auto] <iters> <file1.al> ...\n", argv[0], argv[0], argv[0], argv[0], argv[0]);
        return 1;
    }
    bool is_resolve = (strcmp(argv[1], "resolve") == 0);
    bool is_check = (strcmp(argv[1], "check") == 0);
    bool is_verify = (strcmp(argv[1], "verify") == 0);
    bool is_jit = (strcmp(argv[1], "jit") == 0);
    bool is_jit_bin = (strcmp(argv[1], "jit-bin") == 0);
    bool is_build = (strcmp(argv[1], "build") == 0);
    bool is_build_obj = (strcmp(argv[1], "build-obj") == 0);
    bool is_build_obj_bin = (strcmp(argv[1], "build-obj-bin") == 0);
    bool is_bench_bin = (strcmp(argv[1], "bench-bin") == 0);
    bool is_bin = (is_jit_bin || is_build_obj_bin || is_bench_bin || is_build);
    bool is_bench = (strcmp(argv[1], "bench") == 0 || strcmp(argv[1], "bench-llvm") == 0 || is_bench_bin);
    bool is_test_llvm = (strcmp(argv[1], "test-llvm") == 0);
    bool is_llvm = (strcmp(argv[1], "emit-llvm") == 0 || strcmp(argv[1], "bench-llvm") == 0 || is_test_llvm || is_jit || is_build_obj || is_bin || is_check || is_verify);
    bool is_test_c = (strcmp(argv[1], "test-c") == 0);
    bool auto_discover = is_resolve;
    const char *opt_passes = "default<O3>";
    int iters = 1;
    const char *out_path = NULL;
    int argi = 2;
    while (!is_resolve && argi < argc) {
        if (strcmp(argv[argi], "--auto") == 0) { auto_discover = true; argi++; }
        else if (strcmp(argv[argi], "-O0") == 0) { opt_passes = ""; argi++; }
        else if (strcmp(argv[argi], "-O1") == 0) { opt_passes = "default<O1>"; argi++; }
        else if (strcmp(argv[argi], "-O2") == 0) { opt_passes = "default<O2>"; argi++; }
        else if (strcmp(argv[argi], "-O3") == 0) { opt_passes = "default<O3>"; argi++; }
        else break;
    }
    int first_file = argi;
    if (is_resolve) {
        first_file = 2;
    } else if ((is_jit || is_jit_bin || is_check || is_verify) && argi < argc) {
        first_file = argi;
    } else if (is_bench && argi + 1 < argc) {
        iters = atoi(argv[argi]);
        if (iters < 1) iters = 1;
        first_file = argi + 1;
    } else if ((strcmp(argv[1], "emit-c") == 0 || is_test_c || is_llvm) && argi + 2 < argc && strcmp(argv[argi], "-o") == 0) {
        out_path = argv[argi + 1];
        first_file = argi + 2;
    } else {
        fprintf(stderr, "invalid arguments\n");
        return 1;
    }

    al_span_u64 toks    = { (uint64_t *)calloc(32768, sizeof(uint64_t)), 32768 };
    al_span_u8  scratch = { (uint8_t *)calloc(32, 1), 32 };

    int nfiles = argc - first_file;
    char **file_paths = NULL;
    uint8_t **bufs = NULL;
    size_t *lens = NULL;
    size_t total_in = 0;
    if (auto_discover) {
        nfiles = al1_discover_graph(nfiles, argv + first_file, toks, scratch, &file_paths, &bufs, &lens, &total_in);
        if (nfiles <= 0) return 5;
        if (is_resolve) {
            for (int i = 0; i < nfiles; ++i) printf("%s\n", file_paths[i]);
            return 0;
        }
    } else {
        bufs = (uint8_t **)calloc((size_t)nfiles, sizeof(uint8_t *));
        lens = (size_t *)calloc((size_t)nfiles, sizeof(size_t));
        for (int i = 0; i < nfiles; ++i) {
            bufs[i] = al1_read_file(argv[first_file + i], &lens[i]);
            if (!bufs[i]) { fprintf(stderr, "al1: cannot read '%s'\n", argv[first_file + i]); return 2; }
            total_in += lens[i];
        }
    }
    al_span_u32 ast     = { (uint32_t *)calloc(131072, sizeof(uint32_t)), 131072 };
    al_span_u32 extra   = { (uint32_t *)calloc(65536, sizeof(uint32_t)), 65536 };
    al_span_u32 st      = { (uint32_t *)calloc(8, sizeof(uint32_t)), 8 };
    al_span_u64 syms    = { (uint64_t *)calloc(16384, sizeof(uint64_t)), 16384 };
    al_span_u32 sym_st  = { (uint32_t *)calloc(4, sizeof(uint32_t)), 4 };
    al_span_u8  pout    = { (uint8_t *)malloc(512U * 1024U), 512U * 1024U };
    al_span_u32 pcur    = { (uint32_t *)calloc(32, sizeof(uint32_t)), 32 };
    al_span_u8  bout    = { (uint8_t *)malloc(4U * 1024U * 1024U), 4U * 1024U * 1024U };
    al_span_u32 bcur    = { (uint32_t *)calloc(32, sizeof(uint32_t)), 32 };

    al1_parsed_file *pf_cache = (al1_parsed_file *)calloc((size_t)nfiles, sizeof(al1_parsed_file));
    if (is_llvm) {
        for (int i = 0; i < nfiles; ++i) {
            size_t tcap = (lens[i] / 2U) + 1024U;
            size_t acap = tcap * 4U;
            size_t ecap = tcap * 2U;
            pf_cache[i].toks  = (al_span_u64){ (uint64_t *)malloc(tcap * sizeof(uint64_t)), tcap };
            pf_cache[i].ast   = (al_span_u32){ (uint32_t *)malloc(acap * sizeof(uint32_t)), acap };
            pf_cache[i].extra = (al_span_u32){ (uint32_t *)malloc(ecap * sizeof(uint32_t)), ecap };
        }
    }

    if (is_check || is_verify) {
        uint64_t t0 = al1_now_ns();
        sym_st.ptr[0] = 0; sym_st.ptr[1] = 0;
        memset(syms.ptr, 0, 8192U * sizeof(uint64_t));
        for (int i = 0; i < nfiles; ++i) {
            al_span_u8 src = { bufs[i], lens[i] };
            pf_cache[i].root = CALL_PARSE(src, (uint32_t)i, pf_cache[i].toks, scratch, pf_cache[i].ast, pf_cache[i].extra, st, syms, sym_st);
            if (st.ptr[3] != 0) { fprintf(stderr, "al1: parse failed in file #%d (tok=%u)\n", i, st.ptr[3]); return 3; }
        }
        uint32_t rep_arr[8] = { 0, 0, 0, 0, 0, 0, 0, 0 };
        al_span_u32 rep = { rep_arr, 8 };
        for (int i = 0; i < nfiles; ++i) {
            al_span_u8 src = { bufs[i], lens[i] };
            if (is_verify) {
                (void)CALL_VERIFY_MOD(src, pf_cache[i].toks, pf_cache[i].ast, pf_cache[i].extra, syms, sym_st.ptr[0], pf_cache[i].root, rep);
            } else {
                (void)CALL_CHECK_MOD(src, pf_cache[i].toks, pf_cache[i].ast, pf_cache[i].extra, syms, sym_st.ptr[0], pf_cache[i].root, rep);
            }
        }
        double ms = (double)(al1_now_ns() - t0) / 1e6;
        if (is_verify) {
            printf("al3-verify: %d files (%zu B) | %u funs, %u calls, %u range-checks, %u RUP-certified proofs, %u errors (%.2f ms)\n",
                nfiles, total_in, rep_arr[0], rep_arr[1], rep_arr[4], rep_arr[3], rep_arr[2], ms);
        } else {
            printf("al3-check: %d files (%zu B) | %u funs, %u calls, %u range-checks, %u errors (%.2f ms)\n",
                nfiles, total_in, rep_arr[0], rep_arr[1], rep_arr[4], rep_arr[2], ms);
        }
        return rep_arr[2] == 0 ? 0 : 4;
    }

    if (is_bin) {
        al_span_u64 bin_out = { (uint64_t *)malloc(262144U * sizeof(uint64_t)), 262144U };
        uint32_t brc = al1_run_bundle_bin(nfiles, bufs, lens, is_jit_bin || is_build, scratch, st, syms, sym_st, bin_out, bcur, pf_cache);
        if (brc != 0) { fprintf(stderr, "al1-bin: compile failed (code=%u)\n", brc); return 3; }
        if (is_bench_bin) {
            uint64_t t0 = al1_now_ns();
            uint64_t sink = 0;
            for (int it = 0; it < iters; ++it) {
                (void)al1_run_bundle_bin(nfiles, bufs, lens, false, scratch, st, syms, sym_st, bin_out, bcur, pf_cache);
                sink += bcur.ptr[0];
            }
            uint64_t dt_ns = al1_now_ns() - t0;
            double ms = (double)dt_ns / 1e6 / (double)iters;
            double mb_s = ((double)total_in * (double)iters / (1024.0 * 1024.0)) / ((double)dt_ns / 1e9);
            printf("PURE-AL Stage-2 (Zero-Text Binary LlvmBuilder, 1-pass): %d files, %zu B -> %u words (%u B, %u syms) | %.3f ms/pass (%.1f MB/s) [sink=%llu]\n",
                nfiles, total_in, bcur.ptr[0], bcur.ptr[0] * 8U, sym_st.ptr[0], ms, mb_s, (unsigned long long)sink);
            return 0;
        }
        al1_bin_file *bfiles = (al1_bin_file *)calloc((size_t)nfiles, sizeof(al1_bin_file));
        for (int i = 0; i < nfiles; ++i) {
            bfiles[i] = (al1_bin_file){ bufs[i], lens[i], pf_cache[i].toks.ptr, pf_cache[i].toks.count, bin_out.ptr + pf_cache[i].bin_off, pf_cache[i].bin_words };
        }
        if (is_jit_bin) return al1_capi_run_jit(nfiles, bfiles, bcur.ptr[3]);
        if (is_build && out_path) {
            uint64_t t0 = al1_now_ns();
            char tmp_obj[512];
            snprintf(tmp_obj, sizeof(tmp_obj), "%s.o", out_path);
            int orc = al1_capi_emit_obj_ex(nfiles, bfiles, bcur.ptr[3] > 0, bcur.ptr[3], opt_passes, tmp_obj);
            if (orc != 0) return orc;
            int lrc = al1_link_native_ld(tmp_obj, out_path);
            unlink(tmp_obj);
            if (lrc != 0) return lrc;
            double ms = (double)(al1_now_ns() - t0) / 1e6;
            printf("al3-build (ZERO Swift, ZERO clang, direct LLVMBuild* + ld_prime): %d files (%zu B) -> %s (%s, %.1f ms)\n",
                nfiles, total_in, out_path, opt_passes[0] ? opt_passes : "O0", ms);
            return 0;
        }
        if (is_build_obj_bin && out_path) {
            uint64_t t0 = al1_now_ns();
            int orc = al1_capi_emit_obj(nfiles, bfiles, opt_passes, out_path);
            double ms = (double)(al1_now_ns() - t0) / 1e6;
            if (orc != 0) return orc;
            printf("al1-zero-text-capi: %d files (%zu B) -> %u B bin-IR -> %s (%s, %.1f ms direct LLVMBuild*)\n",
                nfiles, total_in, bcur.ptr[0] * 8U, out_path, opt_passes[0] ? opt_passes : "O0", ms);
            return 0;
        }
    }

    uint32_t rc = al1_run_bundle(nfiles, bufs, lens, is_test_c || is_test_llvm || is_jit, is_llvm, toks, scratch, ast, extra, st, syms, sym_st, pout, pcur, bout, bcur, pf_cache);
    if (rc != 0) { fprintf(stderr, "al1: compile failed (code=%u)\n", rc); return 3; }

    uint32_t total_out = pcur.ptr[0] + bcur.ptr[0];
    if (is_jit) {
        size_t ir_len = al1_append_llvm_test_runner(bout.ptr, bcur.ptr[0], bout.count, bcur.ptr[3]);
        return al1_llvm_run_jit((const char *)bout.ptr, ir_len, "");
    }
    if (is_build_obj && out_path) {
        uint64_t t0 = al1_now_ns();
        int orc = al1_llvm_emit_obj((const char *)bout.ptr, bcur.ptr[0], opt_passes, out_path);
        double ms = (double)(al1_now_ns() - t0) / 1e6;
        if (orc != 0) return orc;
        printf("al1-inproc-llvm: %d files (%zu B) -> %u B IR -> %s (%s, %.1f ms in-process)\n",
            nfiles, total_in, bcur.ptr[0], out_path, opt_passes[0] ? opt_passes : "O0", ms);
        return 0;
    }
    if (is_bench) {
        uint64_t t0 = al1_now_ns();
        uint64_t sink = 0;
        for (int it = 0; it < iters; ++it) {
            (void)al1_run_bundle(nfiles, bufs, lens, false, is_llvm, toks, scratch, ast, extra, st, syms, sym_st, pout, pcur, bout, bcur, pf_cache);
            sink += pcur.ptr[0] + bcur.ptr[0];
        }
        uint64_t dt_ns = al1_now_ns() - t0;
        double ms = (double)dt_ns / 1e6 / (double)iters;
        double mb_s = ((double)total_in * (double)iters / (1024.0 * 1024.0)) / ((double)dt_ns / 1e9);
        printf("PURE-AL Stage-2 (%s, 1-pass): %d files, %zu B -> %u B (%u syms) | %.3f ms/pass (%.1f MB/s) [sink=%llu]\n",
            is_llvm ? "Lex+Parse+Sema+EmitLLVM" : "Lex+Parse+Sema+EmitC11",
            nfiles, total_in, total_out, sym_st.ptr[0], ms, mb_s, (unsigned long long)sink);
    } else if (out_path) {
        FILE *of = fopen(out_path, "wb");
        if (!of) { fprintf(stderr, "al1: cannot open '%s'\n", out_path); return 4; }
        if (!is_llvm) fwrite(pout.ptr, 1, pcur.ptr[0], of);
        fwrite(bout.ptr, 1, bcur.ptr[0], of);
        if (is_test_c) {
            uint32_t ntests = bcur.ptr[3];
            fprintf(of, "\n#include <stdio.h>\nint main(void) {\n  int pass = 0;\n");
            for (uint32_t t = 0; t < ntests; ++t) {
                fprintf(of, "  if (__al_test_%u()) { pass++; printf(\"[PASS] test #%u\\n\"); } else { printf(\"[FAIL] test #%u\\n\"); }\n", t, t, t);
            }
            fprintf(of, "  printf(\"al2-tests: %%d/%u passed\\n\", pass);\n  return pass == %u ? 0 : 1;\n}\n", ntests, ntests);
        } else if (is_test_llvm) {
            uint32_t ntests = bcur.ptr[3];
            fprintf(of, "declare i32 @printf(ptr, ...)\n");
            fprintf(of, "@.al_tp = private unnamed_addr constant [17 x i8] c\"[PASS] test #%%d\\0A\\00\"\n");
            fprintf(of, "@.al_tf = private unnamed_addr constant [17 x i8] c\"[FAIL] test #%%d\\0A\\00\"\n");
            fprintf(of, "@.al_ts = private unnamed_addr constant [23 x i8] c\"al2-llvm-tests: %%d/%%d\\0A\\00\"\n");
            fprintf(of, "define i32 @main() {\nentry:\n  %%pass = alloca i32\n  store i32 0, ptr %%pass\n");
            for (uint32_t t = 0; t < ntests; ++t) {
                fprintf(of, "  %%ok_%u = call zeroext i1 @__al_test_%u()\n", t, t);
                fprintf(of, "  %%p_%u = load i32, ptr %%pass\n  %%inc_%u = zext i1 %%ok_%u to i32\n", t, t, t);
                fprintf(of, "  %%np_%u = add i32 %%p_%u, %%inc_%u\n  store i32 %%np_%u, ptr %%pass\n", t, t, t, t);
                fprintf(of, "  %%fmt_%u = select i1 %%ok_%u, ptr @.al_tp, ptr @.al_tf\n", t, t);
                fprintf(of, "  %%_pr_%u = call i32 (ptr, ...) @printf(ptr %%fmt_%u, i32 %u)\n", t, t, t);
            }
            fprintf(of, "  %%final = load i32, ptr %%pass\n");
            fprintf(of, "  %%_ps = call i32 (ptr, ...) @printf(ptr @.al_ts, i32 %%final, i32 %u)\n", ntests);
            fprintf(of, "  %%all_ok = icmp eq i32 %%final, %u\n  %%rc = select i1 %%all_ok, i32 0, i32 1\n  ret i32 %%rc\n}\n", ntests);
        }
        fclose(of);
        printf("al1: compiled %d files (%zu B) -> %s (%u B %s, %u symbols%s)\n",
            nfiles, total_in, out_path, total_out, is_llvm ? "LLVM-IR" : "C11", sym_st.ptr[0], (is_test_c || is_test_llvm) ? ", +test-runner" : "");
    }
    return 0;
}
