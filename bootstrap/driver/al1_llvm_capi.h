/* Zero-Text Binary `LlvmBuilder` -> Direct `libLLVM.dylib` C-API (`LLVMBuild*`) Materializer (SH16).
 * Walks packed binary `Span<u64>` function records emitted by pure-`al` `LlvmBinEmit` and builds
 * an `LLVMModuleRef` directly via LLVM 23 C-API calls — ZERO `.ll` text formatting, ZERO
 * `LLVMParseIRInContext2` text parsing! Feeds `LLVMRunPasses` + `LLVMTargetMachineEmitToFile`
 * (`build-obj-bin`) and `LLVMOrcLLJIT` (`jit-bin`) directly in-process.
 */
#ifndef AL1_LLVM_CAPI_H
#define AL1_LLVM_CAPI_H

#include "al1_llvm_dl.h"

typedef void *al_llvm_ty_t;
typedef void *al_llvm_val_t;
typedef void *al_llvm_bb_t;
typedef void *al_llvm_bld_t;
typedef void *al_llvm_attr_t;

typedef struct {
    al1_llvm_api base;
    al_llvm_mod_t (*mod_create)(const char *, al_llvm_ctx_t);
    al_llvm_bld_t (*bld_create)(al_llvm_ctx_t);
    void (*bld_dispose)(al_llvm_bld_t);
    void (*pos_end)(al_llvm_bld_t, al_llvm_bb_t);
    al_llvm_bb_t (*append_bb)(al_llvm_ctx_t, al_llvm_val_t, const char *);
    al_llvm_val_t (*get_param)(al_llvm_val_t, unsigned);
    void (*set_linkage)(al_llvm_val_t, int);
    unsigned (*attr_kind)(const char *, size_t);
    al_llvm_attr_t (*create_attr)(al_llvm_ctx_t, unsigned, uint64_t);
    void (*add_attr)(al_llvm_val_t, unsigned, al_llvm_attr_t);
    al_llvm_val_t (*add_fn)(al_llvm_mod_t, const char *, al_llvm_ty_t);
    al_llvm_val_t (*get_fn)(al_llvm_mod_t, const char *);
    al_llvm_ty_t (*global_val_ty)(al_llvm_val_t);
    al_llvm_ty_t (*fn_ty)(al_llvm_ty_t, al_llvm_ty_t *, unsigned, int);
    al_llvm_ty_t (*void_ty)(al_llvm_ctx_t);
    al_llvm_ty_t (*i1_ty)(al_llvm_ctx_t);
    al_llvm_ty_t (*i8_ty)(al_llvm_ctx_t);
    al_llvm_ty_t (*i16_ty)(al_llvm_ctx_t);
    al_llvm_ty_t (*i32_ty)(al_llvm_ctx_t);
    al_llvm_ty_t (*i64_ty)(al_llvm_ctx_t);
    al_llvm_ty_t (*ptr_ty)(al_llvm_ctx_t, unsigned);
    al_llvm_ty_t (*struct_named)(al_llvm_ctx_t, const char *);
    void (*struct_set_body)(al_llvm_ty_t, al_llvm_ty_t *, unsigned, int);
    al_llvm_ty_t (*arr_ty2)(al_llvm_ty_t, uint64_t);
    al_llvm_val_t (*const_int)(al_llvm_ty_t, unsigned long long, int);
    al_llvm_val_t (*const_null)(al_llvm_ty_t);
    al_llvm_val_t (*get_undef)(al_llvm_ty_t);
    al_llvm_val_t (*add_global)(al_llvm_mod_t, al_llvm_ty_t, const char *);
    void (*set_init)(al_llvm_val_t, al_llvm_val_t);
    void (*set_const)(al_llvm_val_t, int);
    al_llvm_val_t (*const_str2)(al_llvm_ctx_t, const char *, size_t, int);
    al_llvm_val_t (*b_alloca)(al_llvm_bld_t, al_llvm_ty_t, const char *);
    al_llvm_val_t (*b_arr_alloca)(al_llvm_bld_t, al_llvm_ty_t, al_llvm_val_t, const char *);
    al_llvm_val_t (*b_load2)(al_llvm_bld_t, al_llvm_ty_t, al_llvm_val_t, const char *);
    al_llvm_val_t (*b_store)(al_llvm_bld_t, al_llvm_val_t, al_llvm_val_t);
    al_llvm_val_t (*b_add)(al_llvm_bld_t, al_llvm_val_t, al_llvm_val_t, const char *);
    al_llvm_val_t (*b_sub)(al_llvm_bld_t, al_llvm_val_t, al_llvm_val_t, const char *);
    al_llvm_val_t (*b_mul)(al_llvm_bld_t, al_llvm_val_t, al_llvm_val_t, const char *);
    al_llvm_val_t (*b_udiv)(al_llvm_bld_t, al_llvm_val_t, al_llvm_val_t, const char *);
    al_llvm_val_t (*b_urem)(al_llvm_bld_t, al_llvm_val_t, al_llvm_val_t, const char *);
    al_llvm_val_t (*b_and)(al_llvm_bld_t, al_llvm_val_t, al_llvm_val_t, const char *);
    al_llvm_val_t (*b_or)(al_llvm_bld_t, al_llvm_val_t, al_llvm_val_t, const char *);
    al_llvm_val_t (*b_xor)(al_llvm_bld_t, al_llvm_val_t, al_llvm_val_t, const char *);
    al_llvm_val_t (*b_shl)(al_llvm_bld_t, al_llvm_val_t, al_llvm_val_t, const char *);
    al_llvm_val_t (*b_lshr)(al_llvm_bld_t, al_llvm_val_t, al_llvm_val_t, const char *);
    al_llvm_val_t (*b_icmp)(al_llvm_bld_t, int, al_llvm_val_t, al_llvm_val_t, const char *);
    al_llvm_val_t (*b_zext)(al_llvm_bld_t, al_llvm_val_t, al_llvm_ty_t, const char *);
    al_llvm_val_t (*b_trunc)(al_llvm_bld_t, al_llvm_val_t, al_llvm_ty_t, const char *);
    al_llvm_val_t (*b_ptr2int)(al_llvm_bld_t, al_llvm_val_t, al_llvm_ty_t, const char *);
    al_llvm_val_t (*b_int2ptr)(al_llvm_bld_t, al_llvm_val_t, al_llvm_ty_t, const char *);
    al_llvm_val_t (*b_gep2)(al_llvm_bld_t, al_llvm_ty_t, al_llvm_val_t, al_llvm_val_t *, unsigned, const char *);
    al_llvm_val_t (*b_extract)(al_llvm_bld_t, al_llvm_val_t, unsigned, const char *);
    al_llvm_val_t (*b_insert)(al_llvm_bld_t, al_llvm_val_t, al_llvm_val_t, unsigned, const char *);
    al_llvm_val_t (*b_br)(al_llvm_bld_t, al_llvm_bb_t);
    al_llvm_val_t (*b_cond_br)(al_llvm_bld_t, al_llvm_val_t, al_llvm_bb_t, al_llvm_bb_t);
    al_llvm_val_t (*b_ret)(al_llvm_bld_t, al_llvm_val_t);
    al_llvm_val_t (*b_ret_void)(al_llvm_bld_t);
    al_llvm_val_t (*b_call2)(al_llvm_bld_t, al_llvm_ty_t, al_llvm_val_t, al_llvm_val_t *, unsigned, const char *);
    al_llvm_val_t (*b_phi)(al_llvm_bld_t, al_llvm_ty_t, const char *);
    void (*add_incoming)(al_llvm_val_t, al_llvm_val_t *, al_llvm_bb_t *, unsigned);
    al_llvm_val_t (*b_memset)(al_llvm_bld_t, al_llvm_val_t, al_llvm_val_t, al_llvm_val_t, unsigned);
    al_llvm_val_t (*b_select)(al_llvm_bld_t, al_llvm_val_t, al_llvm_val_t, al_llvm_val_t, const char *);
    int (*verify_mod)(al_llvm_mod_t, int, char **);
} al1_llvm_capi;

#define AL1_CLOAD(api, field, sym) \
    do { void *_p = NULL; if (!al1_llvm_load_sym((api)->base.handle, (sym), &_p)) return false; memcpy(&(api)->field, &_p, sizeof(_p)); } while (0)

static bool al1_llvm_capi_load(al1_llvm_capi *c) {
    memset(c, 0, sizeof(*c));
    if (!al1_llvm_load(&c->base)) return false;
    AL1_CLOAD(c, mod_create,      "LLVMModuleCreateWithNameInContext");
    AL1_CLOAD(c, bld_create,      "LLVMCreateBuilderInContext");
    AL1_CLOAD(c, bld_dispose,     "LLVMDisposeBuilder");
    AL1_CLOAD(c, pos_end,         "LLVMPositionBuilderAtEnd");
    AL1_CLOAD(c, append_bb,       "LLVMAppendBasicBlockInContext");
    AL1_CLOAD(c, get_param,       "LLVMGetParam");
    AL1_CLOAD(c, set_linkage,     "LLVMSetLinkage");
    AL1_CLOAD(c, attr_kind,       "LLVMGetEnumAttributeKindForName");
    AL1_CLOAD(c, create_attr,     "LLVMCreateEnumAttribute");
    AL1_CLOAD(c, add_attr,        "LLVMAddAttributeAtIndex");
    AL1_CLOAD(c, add_fn,          "LLVMAddFunction");
    AL1_CLOAD(c, get_fn,          "LLVMGetNamedFunction");
    AL1_CLOAD(c, global_val_ty,   "LLVMGlobalGetValueType");
    AL1_CLOAD(c, fn_ty,           "LLVMFunctionType");
    AL1_CLOAD(c, void_ty,         "LLVMVoidTypeInContext");
    AL1_CLOAD(c, i1_ty,           "LLVMInt1TypeInContext");
    AL1_CLOAD(c, i8_ty,           "LLVMInt8TypeInContext");
    AL1_CLOAD(c, i16_ty,          "LLVMInt16TypeInContext");
    AL1_CLOAD(c, i32_ty,          "LLVMInt32TypeInContext");
    AL1_CLOAD(c, i64_ty,          "LLVMInt64TypeInContext");
    AL1_CLOAD(c, ptr_ty,          "LLVMPointerTypeInContext");
    AL1_CLOAD(c, struct_named,    "LLVMStructCreateNamed");
    AL1_CLOAD(c, struct_set_body, "LLVMStructSetBody");
    AL1_CLOAD(c, arr_ty2,         "LLVMArrayType2");
    AL1_CLOAD(c, const_int,       "LLVMConstInt");
    AL1_CLOAD(c, const_null,      "LLVMConstNull");
    AL1_CLOAD(c, get_undef,       "LLVMGetUndef");
    AL1_CLOAD(c, add_global,      "LLVMAddGlobal");
    AL1_CLOAD(c, set_init,        "LLVMSetInitializer");
    AL1_CLOAD(c, set_const,       "LLVMSetGlobalConstant");
    AL1_CLOAD(c, const_str2,      "LLVMConstStringInContext2");
    AL1_CLOAD(c, b_alloca,        "LLVMBuildAlloca");
    AL1_CLOAD(c, b_arr_alloca,    "LLVMBuildArrayAlloca");
    AL1_CLOAD(c, b_load2,         "LLVMBuildLoad2");
    AL1_CLOAD(c, b_store,         "LLVMBuildStore");
    AL1_CLOAD(c, b_add,           "LLVMBuildAdd");
    AL1_CLOAD(c, b_sub,           "LLVMBuildSub");
    AL1_CLOAD(c, b_mul,           "LLVMBuildMul");
    AL1_CLOAD(c, b_udiv,          "LLVMBuildUDiv");
    AL1_CLOAD(c, b_urem,          "LLVMBuildURem");
    AL1_CLOAD(c, b_and,           "LLVMBuildAnd");
    AL1_CLOAD(c, b_or,            "LLVMBuildOr");
    AL1_CLOAD(c, b_xor,           "LLVMBuildXor");
    AL1_CLOAD(c, b_shl,           "LLVMBuildShl");
    AL1_CLOAD(c, b_lshr,          "LLVMBuildLShr");
    AL1_CLOAD(c, b_icmp,          "LLVMBuildICmp");
    AL1_CLOAD(c, b_zext,          "LLVMBuildZExt");
    AL1_CLOAD(c, b_trunc,         "LLVMBuildTrunc");
    AL1_CLOAD(c, b_ptr2int,       "LLVMBuildPtrToInt");
    AL1_CLOAD(c, b_int2ptr,       "LLVMBuildIntToPtr");
    AL1_CLOAD(c, b_gep2,          "LLVMBuildInBoundsGEP2");
    AL1_CLOAD(c, b_extract,       "LLVMBuildExtractValue");
    AL1_CLOAD(c, b_insert,        "LLVMBuildInsertValue");
    AL1_CLOAD(c, b_br,            "LLVMBuildBr");
    AL1_CLOAD(c, b_cond_br,       "LLVMBuildCondBr");
    AL1_CLOAD(c, b_ret,           "LLVMBuildRet");
    AL1_CLOAD(c, b_ret_void,      "LLVMBuildRetVoid");
    AL1_CLOAD(c, b_call2,         "LLVMBuildCall2");
    AL1_CLOAD(c, b_phi,           "LLVMBuildPhi");
    AL1_CLOAD(c, add_incoming,    "LLVMAddIncoming");
    AL1_CLOAD(c, b_memset,        "LLVMBuildMemSet");
    AL1_CLOAD(c, b_select,        "LLVMBuildSelect");
    AL1_CLOAD(c, verify_mod,      "LLVMVerifyModule");
    return true;
}

typedef struct {
    al_llvm_ty_t tys[16]; /* indexed by LlvmTy.id 0..13 */
    al_llvm_val_t fn_str_byte;
    al_llvm_val_t g_err_flag;
    al_llvm_val_t g_err_val;
    al_llvm_attr_t attr_nounwind;
} al1_capi_types;

typedef struct {
    const uint8_t *src;
    size_t src_len;
    const uint64_t *toks;
    size_t toks_len;
    const uint64_t *bin;
    size_t bin_words;
} al1_bin_file;

static void al1_tok_copy(const uint8_t *src, size_t slen, const uint64_t *toks, size_t tlen, uint32_t ti, char *dst, size_t cap, size_t *pos) {
    if (ti >= tlen) return;
    uint64_t tok = toks[ti];
    size_t off = (size_t)(tok & 0xFFFFFFFFULL);
    size_t len = (size_t)((tok >> 32) & 0xFFFFFULL);
    if (off + len > slen) return;
    size_t avail = (*pos < cap) ? (cap - 1 - *pos) : 0;
    if (len > avail) len = avail;
    memcpy(dst + *pos, src + off, len);
    *pos += len;
    dst[*pos] = '\0';
}

static void al1_build_fn_name(const al1_bin_file *bf, uint32_t flags, uint32_t test_id, uint32_t owner_tok, uint32_t name_tok, char *out, size_t cap) {
    if (flags & 2U) {
        snprintf(out, cap, "__al_test_%u", test_id);
        return;
    }
    size_t p = 0;
    out[0] = '\0';
    if (owner_tok != 0xFFFFFFFFU) {
        al1_tok_copy(bf->src, bf->src_len, bf->toks, bf->toks_len, owner_tok, out, cap, &p);
        if (p + 2 < cap) { out[p++] = '_'; out[p++] = '_'; out[p] = '\0'; }
    }
    al1_tok_copy(bf->src, bf->src_len, bf->toks, bf->toks_len, name_tok, out, cap, &p);
}

static al_llvm_ty_t al1_ty_of(const al1_capi_types *ct, uint32_t id) {
    return (id <= 13U) ? ct->tys[id] : ct->tys[5];
}

static al_llvm_val_t al1_resolve_operand(
    const al1_llvm_capi *c, const al1_capi_types *ct, al_llvm_val_t fn,
    al_llvm_val_t *vregs, uint32_t reg, uint32_t ty_id
) {
    if (reg >= 0xC000U) return c->const_int(al1_ty_of(ct, ty_id), (unsigned long long)(reg & 0x3FFFU), 0);
    if (reg >= 0x8000U) return c->get_param(fn, reg & 0x3FFFU);
    return (reg < 8192U) ? vregs[reg] : c->const_null(al1_ty_of(ct, ty_id));
}

static al_llvm_val_t al1_make_str_global(
    const al1_llvm_capi *c, al_llvm_ctx_t ctx, al_llvm_mod_t mod,
    const al1_bin_file *bf, uint32_t ti, uint32_t sid
) {
    if (ti >= bf->toks_len) return c->const_null(c->ptr_ty(ctx, 0));
    uint64_t tok = bf->toks[ti];
    size_t off = (size_t)(tok & 0xFFFFFFFFULL) + 1U;
    size_t raw_len = (size_t)((tok >> 32) & 0xFFFFFULL);
    raw_len = raw_len >= 2U ? (raw_len - 2U) : 0U;
    char unesc[1024];
    size_t n = 0;
    for (size_t j = 0; j < raw_len && n < sizeof(unesc) - 1U; ) {
        if (off + j >= bf->src_len) break;
        uint8_t b = bf->src[off + j];
        if (b == '\\' && j + 1U < raw_len && off + j + 1U < bf->src_len) {
            uint8_t nb = bf->src[off + j + 1U];
            if (nb == 'n') unesc[n++] = '\n';
            else if (nb == '"') unesc[n++] = '"';
            else if (nb == '\\') unesc[n++] = '\\';
            else unesc[n++] = (char)nb;
            j += 2U;
        } else {
            unesc[n++] = (char)b;
            j += 1U;
        }
    }
    char gname[32];
    snprintf(gname, sizeof(gname), ".str.%u", sid);
    al_llvm_ty_t aty = c->arr_ty2(c->i8_ty(ctx), (uint64_t)(n + 1U));
    al_llvm_val_t g = c->add_global(mod, aty, gname);
    c->set_linkage(g, 9); /* LLVMPrivateLinkage */
    c->set_const(g, 1);
    c->set_init(g, c->const_str2(ctx, unesc, n, 0));
    return g;
}

typedef struct {
    al_llvm_val_t phi;
    uint32_t ty_id, lhs, rhs, lbl_a, lbl_b;
} al1_pending_phi;

static void al1_capi_init_types(const al1_llvm_capi *c, al_llvm_ctx_t ctx, al_llvm_mod_t mod, al1_capi_types *ct) {
    ct->tys[0] = c->void_ty(ctx);
    ct->tys[1] = c->i1_ty(ctx);
    ct->tys[2] = c->i8_ty(ctx);
    ct->tys[3] = c->i16_ty(ctx);
    ct->tys[4] = c->i32_ty(ctx);
    ct->tys[5] = c->i64_ty(ctx);
    ct->tys[6] = c->ptr_ty(ctx, 0);

    al_llvm_ty_t span_st = c->struct_named(ctx, "al_span");
    al_llvm_ty_t span_f[2] = { ct->tys[6], ct->tys[5] };
    c->struct_set_body(span_st, span_f, 2, 0);
    ct->tys[7] = span_st; ct->tys[8] = span_st; ct->tys[9] = span_st;

    al_llvm_ty_t lt_st = c->struct_named(ctx, "LlvmTy");
    al_llvm_ty_t f_i32[1] = { ct->tys[4] };
    c->struct_set_body(lt_st, f_i32, 1, 0);
    ct->tys[10] = lt_st;

    al_llvm_ty_t lo_st = c->struct_named(ctx, "LlvmOp");
    c->struct_set_body(lo_st, f_i32, 1, 0);
    ct->tys[11] = lo_st;

    al_llvm_ty_t lv_st = c->struct_named(ctx, "LlvmVal");
    al_llvm_ty_t lv_f[2] = { ct->tys[4], lt_st };
    c->struct_set_body(lv_st, lv_f, 2, 0);
    ct->tys[12] = lv_st;
    ct->tys[13] = c->arr_ty2(ct->tys[5], 8); /* %al_obj = [8 x i64] */

    ct->g_err_flag = c->add_global(mod, ct->tys[1], "__al_err_flag");
    c->set_linkage(ct->g_err_flag, 8);
    c->set_init(ct->g_err_flag, c->const_int(ct->tys[1], 0, 0));
    ct->g_err_val = c->add_global(mod, ct->tys[5], "__al_err_val");
    c->set_linkage(ct->g_err_val, 8);
    c->set_init(ct->g_err_val, c->const_int(ct->tys[5], 0, 0));

    unsigned nw_k = c->attr_kind("nounwind", 8);
    ct->attr_nounwind = c->create_attr(ctx, nw_k, 0);

    /* Define internal i8 @RawBuf__str_byte(ptr %s, i64 %i) */
    al_llvm_ty_t sb_p[2] = { ct->tys[6], ct->tys[5] };
    al_llvm_ty_t sb_ty = c->fn_ty(ct->tys[2], sb_p, 2, 0);
    al_llvm_val_t sb_fn = c->add_fn(mod, "RawBuf__str_byte", sb_ty);
    c->set_linkage(sb_fn, 8);
    c->add_attr(sb_fn, ~0U, ct->attr_nounwind);
    al_llvm_bb_t bb = c->append_bb(ctx, sb_fn, "entry");
    al_llvm_bld_t b = c->bld_create(ctx);
    c->pos_end(b, bb);
    al_llvm_val_t idx = c->get_param(sb_fn, 1);
    al_llvm_val_t ep = c->b_gep2(b, ct->tys[2], c->get_param(sb_fn, 0), &idx, 1, "");
    c->b_ret(b, c->b_load2(b, ct->tys[2], ep, ""));

    /* Define internal ptr @RawBuf__argvAt(ptr %a, i64 %i) */
    al_llvm_ty_t av_ty = c->fn_ty(ct->tys[6], sb_p, 2, 0);
    al_llvm_val_t av_fn = c->add_fn(mod, "RawBuf__argvAt", av_ty);
    c->set_linkage(av_fn, 8); c->add_attr(av_fn, ~0U, ct->attr_nounwind);
    c->pos_end(b, c->append_bb(ctx, av_fn, "entry"));
    al_llvm_val_t aidx = c->get_param(av_fn, 1);
    al_llvm_val_t aep = c->b_gep2(b, ct->tys[6], c->get_param(av_fn, 0), &aidx, 1, "");
    c->b_ret(b, c->b_load2(b, ct->tys[6], aep, ""));

    /* Declare calloc/free & define internal HeapBuf__alloc / alloc_u32 / alloc_u64 / free */
    al_llvm_ty_t cal_p[2] = { ct->tys[5], ct->tys[5] };
    al_llvm_ty_t cal_ty = c->fn_ty(ct->tys[6], cal_p, 2, 0);
    al_llvm_val_t cal_fn = c->add_fn(mod, "calloc", cal_ty);
    al_llvm_ty_t fr_p[1] = { ct->tys[6] };
    al_llvm_ty_t fr_ty = c->fn_ty(ct->tys[0], fr_p, 1, 0);
    al_llvm_val_t fr_fn = c->add_fn(mod, "free", fr_ty);

    const char *hnames[3] = { "HeapBuf__alloc", "HeapBuf__alloc_u32", "HeapBuf__alloc_u64" };
    const uint64_t hsz[3] = { 1U, 4U, 8U };
    al_llvm_ty_t ha_p[1] = { ct->tys[5] };
    al_llvm_ty_t ha_ty = c->fn_ty(ct->tys[7], ha_p, 1, 0);
    for (int k = 0; k < 3; ++k) {
        al_llvm_val_t hf = c->add_fn(mod, hnames[k], ha_ty);
        c->set_linkage(hf, 8); c->add_attr(hf, ~0U, ct->attr_nounwind);
        c->pos_end(b, c->append_bb(ctx, hf, "entry"));
        al_llvm_val_t n = c->get_param(hf, 0);
        al_llvm_val_t ca[2] = { n, c->const_int(ct->tys[5], hsz[k], 0) };
        al_llvm_val_t ptr = c->b_call2(b, cal_ty, cal_fn, ca, 2, "");
        al_llvm_val_t s0 = c->b_insert(b, c->get_undef(ct->tys[7]), ptr, 0, "");
        al_llvm_val_t s1 = c->b_insert(b, s0, n, 1, "");
        c->b_ret(b, s1);
    }
    al_llvm_ty_t hfr_p[1] = { ct->tys[7] };
    al_llvm_ty_t hfr_ty = c->fn_ty(ct->tys[0], hfr_p, 1, 0);
    al_llvm_val_t hfr = c->add_fn(mod, "HeapBuf__free", hfr_ty);
    c->set_linkage(hfr, 8); c->add_attr(hfr, ~0U, ct->attr_nounwind);
    c->pos_end(b, c->append_bb(ctx, hfr, "entry"));
    al_llvm_val_t fp = c->b_extract(b, c->get_param(hfr, 0), 0, "");
    c->b_call2(b, fr_ty, fr_fn, &fp, 1, "");
    c->b_ret_void(b);

    /* Define RawBuf__pointerToU64, RawBuf__u64ToPointer & RawBuf__call0..call7 for pure-al dlopen/dlsym */
    al_llvm_ty_t p2i_ty = c->fn_ty(ct->tys[5], &ct->tys[6], 1, 0);
    al_llvm_val_t p2i_fn = c->add_fn(mod, "RawBuf__pointerToU64", p2i_ty);
    c->set_linkage(p2i_fn, 8); c->add_attr(p2i_fn, ~0U, ct->attr_nounwind);
    c->pos_end(b, c->append_bb(ctx, p2i_fn, "entry"));
    c->b_ret(b, c->b_ptr2int(b, c->get_param(p2i_fn, 0), ct->tys[5], ""));

    al_llvm_ty_t i2p_ty = c->fn_ty(ct->tys[6], &ct->tys[5], 1, 0);
    al_llvm_val_t i2p_fn = c->add_fn(mod, "RawBuf__u64ToPointer", i2p_ty);
    c->set_linkage(i2p_fn, 8); c->add_attr(i2p_fn, ~0U, ct->attr_nounwind);
    c->pos_end(b, c->append_bb(ctx, i2p_fn, "entry"));
    c->b_ret(b, c->b_int2ptr(b, c->get_param(i2p_fn, 0), ct->tys[6], ""));

    al_llvm_ty_t lu_p[2] = { ct->tys[6], ct->tys[5] };
    al_llvm_val_t lu_fn = c->add_fn(mod, "RawBuf__load_u64", c->fn_ty(ct->tys[5], lu_p, 2, 0));
    c->set_linkage(lu_fn, 8); c->add_attr(lu_fn, ~0U, ct->attr_nounwind);
    c->pos_end(b, c->append_bb(ctx, lu_fn, "entry"));
    al_llvm_val_t li = c->get_param(lu_fn, 1);
    al_llvm_val_t lep = c->b_gep2(b, ct->tys[5], c->get_param(lu_fn, 0), &li, 1, "");
    c->b_ret(b, c->b_load2(b, ct->tys[5], lep, ""));

    al_llvm_ty_t su_p[3] = { ct->tys[6], ct->tys[5], ct->tys[5] };
    al_llvm_val_t su_fn = c->add_fn(mod, "RawBuf__store_u64", c->fn_ty(ct->tys[0], su_p, 3, 0));
    c->set_linkage(su_fn, 8); c->add_attr(su_fn, ~0U, ct->attr_nounwind);
    c->pos_end(b, c->append_bb(ctx, su_fn, "entry"));
    al_llvm_val_t si = c->get_param(su_fn, 1);
    al_llvm_val_t sep = c->b_gep2(b, ct->tys[5], c->get_param(su_fn, 0), &si, 1, "");
    c->b_store(b, c->get_param(su_fn, 2), sep);
    c->b_ret_void(b);

    const char *mnames[3] = { "RawBuf__makeSpan", "RawBuf__makeSpanU32", "RawBuf__makeSpanU64" };
    for (int k = 0; k < 3; ++k) {
        al_llvm_val_t ms_fn = c->add_fn(mod, mnames[k], c->fn_ty(ct->tys[7], lu_p, 2, 0));
        c->set_linkage(ms_fn, 8); c->add_attr(ms_fn, ~0U, ct->attr_nounwind);
        c->pos_end(b, c->append_bb(ctx, ms_fn, "entry"));
        al_llvm_val_t ms0 = c->b_insert(b, c->get_undef(ct->tys[7]), c->get_param(ms_fn, 0), 0, "");
        c->b_ret(b, c->b_insert(b, ms0, c->get_param(ms_fn, 1), 1, ""));
    }

    const unsigned arities[8] = { 0, 1, 2, 3, 4, 5, 6, 7 };
    const char *cnames[8] = { "RawBuf__call0", "RawBuf__call1", "RawBuf__call2", "RawBuf__call3", "RawBuf__call4", "RawBuf__call5", "RawBuf__call6", "RawBuf__call7" };
    for (int k = 0; k < 8; ++k) {
        unsigned ar = arities[k];
        al_llvm_ty_t w_ps[8], t_ps[8];
        w_ps[0] = ct->tys[6];
        for (unsigned j = 0; j < ar; ++j) { w_ps[j + 1] = ct->tys[5]; t_ps[j] = ct->tys[5]; }
        al_llvm_ty_t wty = c->fn_ty(ct->tys[5], w_ps, ar + 1, 0);
        al_llvm_ty_t tty = c->fn_ty(ct->tys[5], ar ? t_ps : NULL, ar, 0);
        al_llvm_val_t wf = c->add_fn(mod, cnames[k], wty);
        c->set_linkage(wf, 8); c->add_attr(wf, ~0U, ct->attr_nounwind);
        c->pos_end(b, c->append_bb(ctx, wf, "entry"));
        al_llvm_val_t cargs[8];
        for (unsigned j = 0; j < ar; ++j) cargs[j] = c->get_param(wf, j + 1);
        c->b_ret(b, c->b_call2(b, tty, c->get_param(wf, 0), ar ? cargs : NULL, ar, ""));
    }

    c->bld_dispose(b);
    ct->fn_str_byte = sb_fn;
}

static al_llvm_mod_t al1_capi_build_module(
    const al1_llvm_capi *c, al_llvm_ctx_t ctx,
    int nfiles, const al1_bin_file *files, bool with_test_main, uint32_t total_tests
) {
    al_llvm_mod_t mod = c->mod_create("al_bin_mod", ctx);
    al1_capi_types ct;
    al1_capi_init_types(c, ctx, mod, &ct);

    /* Pass A: declare every function across all files */
    for (int f = 0; f < nfiles; ++f) {
        const al1_bin_file *bf = &files[f];
        size_t pos = 0;
        while (pos + 4U <= bf->bin_words) {
            uint64_t w0 = bf->bin[pos], w1 = bf->bin[pos + 1U], w2 = bf->bin[pos + 2U], w3 = bf->bin[pos + 3U];
            if ((w0 & 0xFFFFULL) != 0xA1F0ULL) break;
            uint32_t flags = (uint32_t)((w0 >> 16) & 0xFFFFULL);
            uint32_t ret_id = (uint32_t)((w0 >> 32) & 0xFFULL);
            uint32_t p_cnt = (uint32_t)((w0 >> 40) & 0xFFULL);
            uint32_t test_id = (uint32_t)((w0 >> 48) & 0xFFFFULL);
            uint32_t owner_tok = (uint32_t)(w1 & 0xFFFFFFFFULL);
            uint32_t name_tok = (uint32_t)(w1 >> 32);
            size_t inst_cnt = (size_t)(w2 & 0xFFFFFFFFULL);
            size_t cp_cnt = (size_t)(w2 >> 32);

            char fname[192];
            al1_build_fn_name(bf, flags, test_id, owner_tok, name_tok, fname, sizeof(fname));
            al_llvm_ty_t ptys[16];
            for (uint32_t i = 0; i < p_cnt && i < 16U; ++i) {
                ptys[i] = al1_ty_of(&ct, (uint32_t)((w3 >> (i * 4U)) & 0xFULL));
            }
            al_llvm_ty_t fty = c->fn_ty(al1_ty_of(&ct, ret_id), ptys, p_cnt < 16U ? p_cnt : 16U, 0);
            al_llvm_val_t fn = c->get_fn(mod, fname);
            if (!fn) {
                fn = c->add_fn(mod, fname, fty);
                if (flags & 1U) c->set_linkage(fn, 8); /* LLVMInternalLinkage */
                if (!(flags & 4U)) c->add_attr(fn, ~0U, ct.attr_nounwind);
            }

            pos += 4U + inst_cnt * 2U + ((cp_cnt + 1U) / 2U);
        }
    }

    /* Pass B: emit every function body directly via LLVMBuild* C-API! */
    al_llvm_bld_t b = c->bld_create(ctx);
    al_llvm_val_t *vregs = (al_llvm_val_t *)calloc(8192, sizeof(al_llvm_val_t));
    al_llvm_bb_t *bbs = (al_llvm_bb_t *)calloc(2048, sizeof(al_llvm_bb_t));
    al1_pending_phi *phis = (al1_pending_phi *)calloc(512, sizeof(al1_pending_phi));
    uint32_t *cpool = (uint32_t *)malloc(2048U * sizeof(uint32_t));

    for (int f = 0; f < nfiles; ++f) {
        const al1_bin_file *bf = &files[f];
        size_t pos = 0;
        while (pos + 4U <= bf->bin_words) {
            uint64_t w0 = bf->bin[pos], w1 = bf->bin[pos + 1U], w2 = bf->bin[pos + 2U];
            if ((w0 & 0xFFFFULL) != 0xA1F0ULL) break;
            uint32_t flags = (uint32_t)((w0 >> 16) & 0xFFFFULL);
            uint32_t test_id = (uint32_t)((w0 >> 48) & 0xFFFFULL);
            uint32_t owner_tok = (uint32_t)(w1 & 0xFFFFFFFFULL);
            uint32_t name_tok = (uint32_t)(w1 >> 32);
            size_t inst_cnt = (size_t)(w2 & 0xFFFFFFFFULL);
            size_t cp_cnt = (size_t)(w2 >> 32);
            const uint64_t *ir = bf->bin + pos + 4U;
            const uint64_t *cp_w = ir + inst_cnt * 2U;
            size_t cp_words = (cp_cnt + 1U) / 2U;
            if (flags & 4U) { pos += 4U + inst_cnt * 2U + cp_words; continue; }
            for (size_t i = 0; i < cp_words && i * 2U + 1U < 2048U; ++i) {
                cpool[i * 2U] = (uint32_t)(cp_w[i] & 0xFFFFFFFFULL);
                cpool[i * 2U + 1U] = (uint32_t)(cp_w[i] >> 32);
            }

            char fname[192];
            al1_build_fn_name(bf, flags, test_id, owner_tok, name_tok, fname, sizeof(fname));
            al_llvm_val_t fn = c->get_fn(mod, fname);

            /* Pre-create entry + ONLY basic blocks actually emitted (`op == 30`) and clear vregs up to maxDst */
            al_llvm_bb_t entry_bb = c->append_bb(ctx, fn, "entry");
            uint32_t max_dst = 0;
            for (size_t k = 0; k < inst_cnt; ++k) {
                uint64_t iw = ir[k * 2U];
                uint32_t d = (uint32_t)((iw >> 16) & 0xFFFFULL);
                if ((uint32_t)(iw & 0xFFULL) == 30U) {
                    if (d < 2048U) bbs[d] = c->append_bb(ctx, fn, "L");
                } else if (d > max_dst && d < 8192U) {
                    max_dst = d;
                }
            }
            memset(vregs, 0, ((size_t)max_dst + 1U) * sizeof(al_llvm_val_t));
            c->pos_end(b, entry_bb);

            size_t phi_cnt = 0;
            for (size_t k = 0; k < inst_cnt; ++k) {
                uint64_t iw = ir[k * 2U], aux = ir[k * 2U + 1U];
                uint32_t op = (uint32_t)(iw & 0xFFULL);
                uint32_t ty_id = (uint32_t)((iw >> 8) & 0xFFULL);
                uint32_t dst = (uint32_t)((iw >> 16) & 0xFFFFULL);
                uint32_t lhs = (uint32_t)((iw >> 32) & 0xFFFFULL);
                uint32_t rhs = (uint32_t)((iw >> 48) & 0xFFFFULL);
                al_llvm_ty_t ty = al1_ty_of(&ct, ty_id);
                al_llvm_val_t res = NULL;

                switch (op) {
                    case 0: break;
                    case 1: res = c->const_int(ty, (unsigned long long)aux, 0); break;
                    case 2: res = c->b_alloca(b, ty, ""); break;
                    case 3: res = c->b_load2(b, ty, al1_resolve_operand(c, &ct, fn, vregs, lhs, 6), ""); break;
                    case 4: c->b_store(b, al1_resolve_operand(c, &ct, fn, vregs, lhs, ty_id), al1_resolve_operand(c, &ct, fn, vregs, rhs, 6)); break;
                    case 5: res = c->b_add(b, al1_resolve_operand(c, &ct, fn, vregs, lhs, ty_id), al1_resolve_operand(c, &ct, fn, vregs, rhs, ty_id), ""); break;
                    case 6: res = c->b_sub(b, al1_resolve_operand(c, &ct, fn, vregs, lhs, ty_id), al1_resolve_operand(c, &ct, fn, vregs, rhs, ty_id), ""); break;
                    case 7: res = c->b_mul(b, al1_resolve_operand(c, &ct, fn, vregs, lhs, ty_id), al1_resolve_operand(c, &ct, fn, vregs, rhs, ty_id), ""); break;
                    case 8: res = c->b_udiv(b, al1_resolve_operand(c, &ct, fn, vregs, lhs, ty_id), al1_resolve_operand(c, &ct, fn, vregs, rhs, ty_id), ""); break;
                    case 9: res = c->b_urem(b, al1_resolve_operand(c, &ct, fn, vregs, lhs, ty_id), al1_resolve_operand(c, &ct, fn, vregs, rhs, ty_id), ""); break;
                    case 10: res = c->b_and(b, al1_resolve_operand(c, &ct, fn, vregs, lhs, ty_id), al1_resolve_operand(c, &ct, fn, vregs, rhs, ty_id), ""); break;
                    case 11: res = c->b_or(b, al1_resolve_operand(c, &ct, fn, vregs, lhs, ty_id), al1_resolve_operand(c, &ct, fn, vregs, rhs, ty_id), ""); break;
                    case 12: res = c->b_xor(b, al1_resolve_operand(c, &ct, fn, vregs, lhs, ty_id), al1_resolve_operand(c, &ct, fn, vregs, rhs, ty_id), ""); break;
                    case 13: res = c->b_shl(b, al1_resolve_operand(c, &ct, fn, vregs, lhs, ty_id), al1_resolve_operand(c, &ct, fn, vregs, rhs, ty_id), ""); break;
                    case 14: res = c->b_lshr(b, al1_resolve_operand(c, &ct, fn, vregs, lhs, ty_id), al1_resolve_operand(c, &ct, fn, vregs, rhs, ty_id), ""); break;
                    case 15: res = c->b_icmp(b, 32, al1_resolve_operand(c, &ct, fn, vregs, lhs, ty_id), al1_resolve_operand(c, &ct, fn, vregs, rhs, ty_id), ""); break;
                    case 16: res = c->b_icmp(b, 33, al1_resolve_operand(c, &ct, fn, vregs, lhs, ty_id), al1_resolve_operand(c, &ct, fn, vregs, rhs, ty_id), ""); break;
                    case 17: res = c->b_icmp(b, 36, al1_resolve_operand(c, &ct, fn, vregs, lhs, ty_id), al1_resolve_operand(c, &ct, fn, vregs, rhs, ty_id), ""); break;
                    case 18: res = c->b_icmp(b, 37, al1_resolve_operand(c, &ct, fn, vregs, lhs, ty_id), al1_resolve_operand(c, &ct, fn, vregs, rhs, ty_id), ""); break;
                    case 19: res = c->b_icmp(b, 34, al1_resolve_operand(c, &ct, fn, vregs, lhs, ty_id), al1_resolve_operand(c, &ct, fn, vregs, rhs, ty_id), ""); break;
                    case 20: res = c->b_icmp(b, 35, al1_resolve_operand(c, &ct, fn, vregs, lhs, ty_id), al1_resolve_operand(c, &ct, fn, vregs, rhs, ty_id), ""); break;
                    case 21: res = c->b_zext(b, al1_resolve_operand(c, &ct, fn, vregs, lhs, (uint32_t)aux), ty, ""); break;
                    case 22: res = c->b_trunc(b, al1_resolve_operand(c, &ct, fn, vregs, lhs, (uint32_t)aux), ty, ""); break;
                    case 23: res = c->b_select(b, al1_resolve_operand(c, &ct, fn, vregs, (uint32_t)aux, 1), al1_resolve_operand(c, &ct, fn, vregs, lhs, ty_id), al1_resolve_operand(c, &ct, fn, vregs, rhs, ty_id), ""); break;
                    case 24: {
                        al_llvm_val_t iv = al1_resolve_operand(c, &ct, fn, vregs, rhs, 5);
                        res = c->b_gep2(b, ty, al1_resolve_operand(c, &ct, fn, vregs, lhs, 6), &iv, 1, "");
                        break;
                    }
                    case 25: res = c->b_extract(b, al1_resolve_operand(c, &ct, fn, vregs, lhs, ty_id), (unsigned)aux, ""); break;
                    case 27: {
                        uint32_t elem_id = (ty_id == 9U) ? 5U : ((ty_id == 8U) ? 4U : 2U);
                        uint64_t eb = (ty_id == 9U) ? 8ULL : ((ty_id == 8U) ? 4ULL : 1ULL);
                        al_llvm_ty_t ety = al1_ty_of(&ct, elem_id);
                        al_llvm_val_t arr = c->b_arr_alloca(b, ety, c->const_int(ct.tys[5], (unsigned long long)aux, 0), "");
                        (void)c->b_memset(b, arr, c->const_int(ct.tys[2], 0, 0), c->const_int(ct.tys[5], (unsigned long long)(aux * eb), 0), (unsigned)eb);
                        al_llvm_val_t s0 = c->b_insert(b, c->get_undef(ct.tys[7]), arr, 0, "");
                        res = c->b_insert(b, s0, c->const_int(ct.tys[5], (unsigned long long)aux, 0), 1, "");
                        break;
                    }
                    case 28: c->b_br(b, bbs[dst]); break;
                    case 29: c->b_cond_br(b, al1_resolve_operand(c, &ct, fn, vregs, lhs, 1), bbs[dst], bbs[rhs]); break;
                    case 30: c->pos_end(b, bbs[dst]); break;
                    case 31: c->b_ret(b, al1_resolve_operand(c, &ct, fn, vregs, lhs, ty_id)); break;
                    case 32: c->b_ret_void(b); break;
                    case 34: {
                        size_t off = (size_t)lhs;
                        if (off + 2U < cp_cnt) {
                            uint32_t ot = cpool[off], nt = cpool[off + 1U], argc = cpool[off + 2U];
                            char cname[192];
                            al1_build_fn_name(bf, 0, 0, ot, nt, cname, sizeof(cname));
                            al_llvm_val_t callee = c->get_fn(mod, cname);
                            if (callee) {
                                al_llvm_val_t args[16];
                                for (uint32_t ai = 0; ai < argc && ai < 16U; ++ai) {
                                    uint32_t ar = cpool[off + 3U + ai * 2U];
                                    uint32_t at = cpool[off + 4U + ai * 2U];
                                    args[ai] = al1_resolve_operand(c, &ct, fn, vregs, ar, at);
                                }
                                res = c->b_call2(b, c->global_val_ty(callee), callee, args, argc < 16U ? argc : 16U, "");
                            }
                        }
                        break;
                    }
                    case 35: res = al1_make_str_global(c, ctx, mod, bf, lhs, rhs); break;
                    case 36: res = c->b_insert(b, c->get_undef(ty), al1_resolve_operand(c, &ct, fn, vregs, lhs, 4), 0, ""); break;
                    case 37: {
                        al_llvm_val_t s0 = c->b_insert(b, c->get_undef(ct.tys[12]), al1_resolve_operand(c, &ct, fn, vregs, lhs, 4), 0, "");
                        res = c->b_insert(b, s0, al1_resolve_operand(c, &ct, fn, vregs, rhs, 10), 1, "");
                        break;
                    }
                    case 38: res = c->b_extract(b, al1_resolve_operand(c, &ct, fn, vregs, lhs, ty_id), rhs, ""); break;
                    case 39: c->b_ret(b, c->const_null(ty)); break;
                    case 40: {
                        res = c->b_phi(b, ty, "");
                        if (phi_cnt < 512U) {
                            phis[phi_cnt++] = (al1_pending_phi){
                                res, ty_id, lhs, rhs, (uint32_t)(aux & 0xFFFFFFFFULL), (uint32_t)(aux >> 32)
                            };
                        }
                        break;
                    }
                    case 41: res = c->const_null(ct.tys[13]); break;
                    case 42: res = c->b_insert(b, al1_resolve_operand(c, &ct, fn, vregs, lhs, 13), al1_resolve_operand(c, &ct, fn, vregs, rhs, 5), (unsigned)aux, ""); break;
                    case 43: res = c->b_extract(b, al1_resolve_operand(c, &ct, fn, vregs, lhs, 13), rhs, ""); break;
                    case 44: {
                        if (aux == 0ULL) {
                            c->b_store(b, al1_resolve_operand(c, &ct, fn, vregs, lhs, 5), ct.g_err_val);
                            c->b_store(b, c->const_int(ct.tys[1], 1, 0), ct.g_err_flag);
                        } else if (aux == 1ULL) {
                            res = c->b_load2(b, ct.tys[1], ct.g_err_flag, "");
                        } else if (aux == 2ULL) {
                            c->b_store(b, c->const_int(ct.tys[1], 0, 0), ct.g_err_flag);
                        } else {
                            res = c->b_load2(b, ct.tys[5], ct.g_err_val, "");
                        }
                        break;
                    }
                    case 45: {
                        al_llvm_val_t g = al1_make_str_global(c, ctx, mod, bf, lhs, rhs);
                        al_llvm_val_t s0 = c->b_insert(b, c->get_undef(ct.tys[7]), g, 0, "");
                        res = c->b_insert(b, s0, c->const_int(ct.tys[5], (unsigned long long)aux, 0), 1, "");
                        break;
                    }
                    case 46: {
                        al_llvm_val_t sp = al1_resolve_operand(c, &ct, fn, vregs, lhs, 7);
                        al_llvm_val_t base_p = c->b_extract(b, sp, 0, "");
                        al_llvm_val_t lo_v = al1_resolve_operand(c, &ct, fn, vregs, rhs, 5);
                        al_llvm_val_t len_v = al1_resolve_operand(c, &ct, fn, vregs, (uint32_t)aux, 5);
                        al_llvm_ty_t ety = al1_ty_of(&ct, (ty_id == 9U) ? 5U : ((ty_id == 8U) ? 4U : 2U));
                        al_llvm_val_t np = c->b_gep2(b, ety, base_p, &lo_v, 1, "");
                        al_llvm_val_t s0 = c->b_insert(b, c->get_undef(ct.tys[7]), np, 0, "");
                        res = c->b_insert(b, s0, len_v, 1, "");
                        break;
                    }
                    default: break;
                }
                if (res && dst > 0 && dst < 8192U) vregs[dst] = res;
            }
            for (size_t pi = 0; pi < phi_cnt; ++pi) {
                al1_pending_phi *pp = &phis[pi];
                al_llvm_val_t vals[2] = {
                    al1_resolve_operand(c, &ct, fn, vregs, pp->lhs, pp->ty_id),
                    al1_resolve_operand(c, &ct, fn, vregs, pp->rhs, pp->ty_id)
                };
                al_llvm_bb_t inc_bbs[2] = {
                    (pp->lbl_a == 0xFFFFFFFFU) ? entry_bb : bbs[pp->lbl_a],
                    (pp->lbl_b == 0xFFFFFFFFU) ? entry_bb : bbs[pp->lbl_b]
                };
                c->add_incoming(pp->phi, vals, inc_bbs, 2);
            }
            pos += 4U + inst_cnt * 2U + cp_words;
        }
    }

    if (with_test_main && !c->get_fn(mod, "main")) {
        al_llvm_ty_t pf_p[1] = { ct.tys[6] };
        al_llvm_ty_t pf_ty = c->fn_ty(ct.tys[4], pf_p, 1, 1);
        al_llvm_val_t pf_fn = c->add_fn(mod, "printf", pf_ty);
        al_llvm_ty_t m_ty = c->fn_ty(ct.tys[4], NULL, 0, 0);
        al_llvm_val_t m_fn = c->add_fn(mod, "main", m_ty);
        al_llvm_bb_t mbb = c->append_bb(ctx, m_fn, "entry");
        c->pos_end(b, mbb);

        al_llvm_val_t gp = c->add_global(mod, c->arr_ty2(ct.tys[2], 17), ".al_tp");
        c->set_linkage(gp, 9); c->set_const(gp, 1); c->set_init(gp, c->const_str2(ctx, "[PASS] test #%d\n", 16, 0));
        al_llvm_val_t gf = c->add_global(mod, c->arr_ty2(ct.tys[2], 17), ".al_tf");
        c->set_linkage(gf, 9); c->set_const(gf, 1); c->set_init(gf, c->const_str2(ctx, "[FAIL] test #%d\n", 16, 0));
        al_llvm_val_t gs = c->add_global(mod, c->arr_ty2(ct.tys[2], 27), ".al_ts");
        c->set_linkage(gs, 9); c->set_const(gs, 1); c->set_init(gs, c->const_str2(ctx, "al2-llvm-bin-tests: %d/%d\n", 26, 0));

        al_llvm_val_t pass = c->const_int(ct.tys[4], 0, 0);
        for (uint32_t t = 0; t < total_tests; ++t) {
            char tname[32];
            snprintf(tname, sizeof(tname), "__al_test_%u", t);
            al_llvm_val_t tfn = c->get_fn(mod, tname);
            al_llvm_val_t ok = c->b_call2(b, c->global_val_ty(tfn), tfn, NULL, 0, "");
            pass = c->b_add(b, pass, c->b_zext(b, ok, ct.tys[4], ""), "");
            al_llvm_val_t fmt = c->b_select(b, ok, gp, gf, "");
            al_llvm_val_t pa[2] = { fmt, c->const_int(ct.tys[4], t, 0) };
            (void)c->b_call2(b, pf_ty, pf_fn, pa, 2, "");
        }
        al_llvm_val_t sa[3] = { gs, pass, c->const_int(ct.tys[4], total_tests, 0) };
        (void)c->b_call2(b, pf_ty, pf_fn, sa, 3, "");
        al_llvm_val_t all_ok = c->b_icmp(b, 32, pass, c->const_int(ct.tys[4], total_tests, 0), "");
        c->b_ret(b, c->b_select(b, all_ok, c->const_int(ct.tys[4], 0, 0), c->const_int(ct.tys[4], 1, 0), ""));
    }

    free(cpool); free(phis); free(bbs); free(vregs);
    c->bld_dispose(b);
    return mod;
}

static int al1_capi_emit_obj_ex(
    int nfiles, const al1_bin_file *files, bool with_test_main, uint32_t total_tests,
    const char *passes, const char *out_obj
) {
    al1_llvm_capi c;
    if (!al1_llvm_capi_load(&c)) return 30;
    al_llvm_ctx_t ctx = c.base.ctx_create();
    al_llvm_mod_t mod = al1_capi_build_module(&c, ctx, nfiles, files, with_test_main, total_tests);

    char *err_msg = NULL;
    if (c.verify_mod(mod, 2, &err_msg) != 0) {
        fprintf(stderr, "al1-capi: LLVMVerifyModule failed:\n%s\n", err_msg ? err_msg : "");
        if (err_msg) c.base.dispose_msg(err_msg);
        c.base.dispose_mod(mod); c.base.ctx_dispose(ctx);
        return 34;
    }
    char *triple = c.base.get_triple();
    al_llvm_tgt_t tgt = NULL;
    if (c.base.get_target(triple, &tgt, &err_msg) != 0) {
        fprintf(stderr, "al1-capi: target lookup failed: %s\n", err_msg ? err_msg : "");
        if (err_msg) c.base.dispose_msg(err_msg);
        c.base.dispose_msg(triple); c.base.dispose_mod(mod); c.base.ctx_dispose(ctx);
        return 31;
    }
    al_llvm_tm_t tm = c.base.create_tm(tgt, triple, "generic", "", 3, 2, 0);
    al_llvm_td_t td = c.base.create_td(tm);
    char *dl = c.base.copy_td_str(td);
    c.base.set_target(mod, triple);
    c.base.set_dl(mod, dl);
    c.base.dispose_msg(dl);
    c.base.dispose_msg(triple);

    if (passes && passes[0]) {
        al_llvm_pbo_t pbo = c.base.create_pbo();
        al_llvm_err_t pe = c.base.run_passes(mod, passes, tm, pbo);
        c.base.dispose_pbo(pbo);
        if (!al1_llvm_check_err(&c.base, pe, "CAPI LLVMRunPasses")) {
            c.base.dispose_tm(tm); c.base.dispose_mod(mod); c.base.ctx_dispose(ctx);
            return 32;
        }
    }
    int rc = 0;
    if (c.base.emit_file(tm, mod, out_obj, 1, &err_msg) != 0) {
        fprintf(stderr, "al1-capi: emit obj failed: %s\n", err_msg ? err_msg : "");
        if (err_msg) c.base.dispose_msg(err_msg);
        rc = 33;
    }
    c.base.dispose_tm(tm);
    c.base.dispose_mod(mod);
    c.base.ctx_dispose(ctx);
    return rc;
}

static int al1_capi_emit_obj(int nfiles, const al1_bin_file *files, const char *passes, const char *out_obj) {
    return al1_capi_emit_obj_ex(nfiles, files, false, 0, passes, out_obj);
}

static int al1_capi_run_jit(int nfiles, const al1_bin_file *files, uint32_t total_tests) {
    al1_llvm_capi c;
    if (!al1_llvm_capi_load(&c)) return 40;
    al_llvm_ctx_t ctx = c.base.ctx_create();
    al_llvm_mod_t mod = al1_capi_build_module(&c, ctx, nfiles, files, true, total_tests);
    char *ver_err = NULL;
    if (c.verify_mod(mod, 2, &ver_err) != 0) {
        fprintf(stderr, "al1-capi-jit: LLVMVerifyModule failed:\n%s\n", ver_err ? ver_err : "");
        if (ver_err) c.base.dispose_msg(ver_err);
        c.base.dispose_mod(mod); c.base.ctx_dispose(ctx);
        return 44;
    }

    al_llvm_jit_t jit = NULL;
    if (!al1_llvm_check_err(&c.base, c.base.orc_create_lljit(&jit, NULL), "CAPI LLVMOrcCreateLLJIT")) {
        c.base.dispose_mod(mod); c.base.ctx_dispose(ctx); return 41;
    }
    al_llvm_jd_t jd = c.base.orc_main_jd(jit);
    al_llvm_gen_t gen = NULL;
    if (al1_llvm_check_err(&c.base, c.base.orc_proc_gen(&gen, c.base.orc_global_prefix(jit), NULL, NULL), "CAPI ProcGen")) {
        c.base.orc_add_gen(jd, gen);
    }
    al_llvm_tsc_t tsc = c.base.orc_tsc_from_ctx(ctx);
    al_llvm_tsm_t tsm = c.base.orc_create_tsm(mod, tsc);
    if (!al1_llvm_check_err(&c.base, c.base.orc_add_mod(jit, jd, tsm), "CAPI AddModule")) {
        (void)c.base.orc_dispose_lljit(jit); return 42;
    }
    uint64_t addr = 0;
    if (!al1_llvm_check_err(&c.base, c.base.orc_lookup(jit, &addr, "main"), "CAPI Lookup(main)")) {
        (void)c.base.orc_dispose_lljit(jit); return 43;
    }
    int (*entry_fn)(void) = NULL;
    memcpy(&entry_fn, &addr, sizeof(entry_fn));
    int ret = entry_fn();
    (void)c.base.orc_dispose_lljit(jit);
    return ret;
}

#endif
