/* Lazy `dlopen("libLLVM.dylib")` In-Process LLVM 23 Backend & ORC LLJIT (SH15).
 * Zero startup penalty when unused (`emit-llvm`, `emit-c`, `bench`); zero compile-time LLVM
 * header or link dependency; strict `-std=c11 -Wall -Wextra -Werror` clean.
 */
#ifndef AL1_LLVM_DL_H
#define AL1_LLVM_DL_H

#include <dlfcn.h>
#include <stdint.h>
#include <stddef.h>
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

typedef void *al_llvm_ctx_t;
typedef void *al_llvm_mod_t;
typedef void *al_llvm_buf_t;
typedef void *al_llvm_tgt_t;
typedef void *al_llvm_tm_t;
typedef void *al_llvm_td_t;
typedef void *al_llvm_pbo_t;
typedef void *al_llvm_err_t;
typedef void *al_llvm_jit_t;
typedef void *al_llvm_tsc_t;
typedef void *al_llvm_tsm_t;
typedef void *al_llvm_jd_t;
typedef void *al_llvm_gen_t;

typedef struct {
    void *handle;
    void (*init_tgt_info)(void);
    void (*init_tgt)(void);
    void (*init_tgt_mc)(void);
    void (*init_asm_printer)(void);
    void (*init_asm_parser)(void);
    al_llvm_ctx_t (*ctx_create)(void);
    void (*ctx_dispose)(al_llvm_ctx_t);
    al_llvm_buf_t (*buf_copy)(const char *, size_t, const char *);
    int (*parse_ir2)(al_llvm_ctx_t, al_llvm_buf_t, al_llvm_mod_t *, char **);
    void (*dispose_mod)(al_llvm_mod_t);
    void (*dispose_msg)(char *);
    char *(*get_triple)(void);
    int (*get_target)(const char *, al_llvm_tgt_t *, char **);
    al_llvm_tm_t (*create_tm)(al_llvm_tgt_t, const char *, const char *, const char *, int, int, int);
    void (*dispose_tm)(al_llvm_tm_t);
    al_llvm_td_t (*create_td)(al_llvm_tm_t);
    char *(*copy_td_str)(al_llvm_td_t);
    void (*set_dl)(al_llvm_mod_t, const char *);
    void (*set_target)(al_llvm_mod_t, const char *);
    al_llvm_pbo_t (*create_pbo)(void);
    void (*dispose_pbo)(al_llvm_pbo_t);
    al_llvm_err_t (*run_passes)(al_llvm_mod_t, const char *, al_llvm_tm_t, al_llvm_pbo_t);
    int (*emit_file)(al_llvm_tm_t, al_llvm_mod_t, const char *, int, char **);
    char *(*get_err_msg)(al_llvm_err_t);
    al_llvm_err_t (*orc_create_lljit)(al_llvm_jit_t *, void *);
    al_llvm_err_t (*orc_dispose_lljit)(al_llvm_jit_t);
    al_llvm_tsc_t (*orc_tsc_from_ctx)(al_llvm_ctx_t);
    al_llvm_tsm_t (*orc_create_tsm)(al_llvm_mod_t, al_llvm_tsc_t);
    al_llvm_jd_t (*orc_main_jd)(al_llvm_jit_t);
    char (*orc_global_prefix)(al_llvm_jit_t);
    al_llvm_err_t (*orc_proc_gen)(al_llvm_gen_t *, char, void *, void *);
    void (*orc_add_gen)(al_llvm_jd_t, al_llvm_gen_t);
    al_llvm_err_t (*orc_add_mod)(al_llvm_jit_t, al_llvm_jd_t, al_llvm_tsm_t);
    al_llvm_err_t (*orc_lookup)(al_llvm_jit_t, uint64_t *, const char *);
} al1_llvm_api;

static bool al1_llvm_load_sym(void *h, const char *name, void **slot) {
    void *p = dlsym(h, name);
    if (!p) { fprintf(stderr, "al1-llvm: missing symbol '%s'\n", name); return false; }
    *slot = p;
    return true;
}

#define AL1_LOAD(api, field, sym) \
    do { void *_p = NULL; if (!al1_llvm_load_sym((api)->handle, (sym), &_p)) return false; memcpy(&(api)->field, &_p, sizeof(_p)); } while (0)

static bool al1_llvm_load(al1_llvm_api *api) {
    memset(api, 0, sizeof(*api));
    const char *env_lib = getenv("AL_LLVM_LIB");
    const char *cands[5] = {
        env_lib,
        "/opt/homebrew/opt/llvm/lib/libLLVM.dylib",
        "/usr/local/opt/llvm/lib/libLLVM.dylib",
        "libLLVM.dylib",
        "libLLVM.so"
    };
    for (int i = 0; i < 5; ++i) {
        if (!cands[i] || !cands[i][0]) continue;
        api->handle = dlopen(cands[i], RTLD_LAZY | RTLD_LOCAL);
        if (api->handle) break;
    }
    if (!api->handle) {
        fprintf(stderr, "al1-llvm: failed to dlopen libLLVM (set AL_LLVM_LIB)\n");
        return false;
    }
#if defined(__aarch64__) || defined(__arm64__)
    AL1_LOAD(api, init_tgt_info,    "LLVMInitializeAArch64TargetInfo");
    AL1_LOAD(api, init_tgt,         "LLVMInitializeAArch64Target");
    AL1_LOAD(api, init_tgt_mc,      "LLVMInitializeAArch64TargetMC");
    AL1_LOAD(api, init_asm_printer, "LLVMInitializeAArch64AsmPrinter");
    AL1_LOAD(api, init_asm_parser,  "LLVMInitializeAArch64AsmParser");
#else
    AL1_LOAD(api, init_tgt_info,    "LLVMInitializeX86TargetInfo");
    AL1_LOAD(api, init_tgt,         "LLVMInitializeX86Target");
    AL1_LOAD(api, init_tgt_mc,      "LLVMInitializeX86TargetMC");
    AL1_LOAD(api, init_asm_printer, "LLVMInitializeX86AsmPrinter");
    AL1_LOAD(api, init_asm_parser,  "LLVMInitializeX86AsmParser");
#endif
    AL1_LOAD(api, ctx_create,       "LLVMContextCreate");
    AL1_LOAD(api, ctx_dispose,      "LLVMContextDispose");
    AL1_LOAD(api, buf_copy,         "LLVMCreateMemoryBufferWithMemoryRangeCopy");
    AL1_LOAD(api, parse_ir2,        "LLVMParseIRInContext2");
    AL1_LOAD(api, dispose_mod,      "LLVMDisposeModule");
    AL1_LOAD(api, dispose_msg,      "LLVMDisposeMessage");
    AL1_LOAD(api, get_triple,       "LLVMGetDefaultTargetTriple");
    AL1_LOAD(api, get_target,       "LLVMGetTargetFromTriple");
    AL1_LOAD(api, create_tm,        "LLVMCreateTargetMachine");
    AL1_LOAD(api, dispose_tm,       "LLVMDisposeTargetMachine");
    AL1_LOAD(api, create_td,        "LLVMCreateTargetDataLayout");
    AL1_LOAD(api, copy_td_str,      "LLVMCopyStringRepOfTargetData");
    AL1_LOAD(api, set_dl,           "LLVMSetDataLayout");
    AL1_LOAD(api, set_target,       "LLVMSetTarget");
    AL1_LOAD(api, create_pbo,       "LLVMCreatePassBuilderOptions");
    AL1_LOAD(api, dispose_pbo,      "LLVMDisposePassBuilderOptions");
    AL1_LOAD(api, run_passes,       "LLVMRunPasses");
    AL1_LOAD(api, emit_file,        "LLVMTargetMachineEmitToFile");
    AL1_LOAD(api, get_err_msg,      "LLVMGetErrorMessage");
    AL1_LOAD(api, orc_create_lljit, "LLVMOrcCreateLLJIT");
    AL1_LOAD(api, orc_dispose_lljit,"LLVMOrcDisposeLLJIT");
    AL1_LOAD(api, orc_tsc_from_ctx, "LLVMOrcCreateNewThreadSafeContextFromLLVMContext");
    AL1_LOAD(api, orc_create_tsm,   "LLVMOrcCreateNewThreadSafeModule");
    AL1_LOAD(api, orc_main_jd,      "LLVMOrcLLJITGetMainJITDylib");
    AL1_LOAD(api, orc_global_prefix,"LLVMOrcLLJITGetGlobalPrefix");
    AL1_LOAD(api, orc_proc_gen,     "LLVMOrcCreateDynamicLibrarySearchGeneratorForProcess");
    AL1_LOAD(api, orc_add_gen,      "LLVMOrcJITDylibAddGenerator");
    AL1_LOAD(api, orc_add_mod,      "LLVMOrcLLJITAddLLVMIRModule");
    AL1_LOAD(api, orc_lookup,       "LLVMOrcLLJITLookup");

    api->init_tgt_info();
    api->init_tgt();
    api->init_tgt_mc();
    api->init_asm_printer();
    api->init_asm_parser();
    return true;
}

static bool al1_llvm_check_err(al1_llvm_api *api, al_llvm_err_t err, const char *what) {
    if (!err) return true;
    char *msg = api->get_err_msg(err);
    fprintf(stderr, "al1-llvm: %s failed: %s\n", what, msg ? msg : "(unknown)");
    if (msg) api->dispose_msg(msg);
    return false;
}

/* Compiles LLVM IR in memory directly to a native object file (`out_obj`) via LLVM 23 in-process! */
static int al1_llvm_emit_obj(const char *ir, size_t ir_len, const char *passes, const char *out_obj) {
    al1_llvm_api api;
    if (!al1_llvm_load(&api)) return 10;

    al_llvm_ctx_t ctx = api.ctx_create();
    al_llvm_buf_t buf = api.buf_copy(ir, ir_len, "al_module.ll");
    al_llvm_mod_t mod = NULL;
    char *err_msg = NULL;
    if (api.parse_ir2(ctx, buf, &mod, &err_msg) != 0) {
        fprintf(stderr, "al1-llvm: parse IR failed: %s\n", err_msg ? err_msg : "");
        if (err_msg) api.dispose_msg(err_msg);
        api.ctx_dispose(ctx);
        return 11;
    }

    char *triple = api.get_triple();
    al_llvm_tgt_t tgt = NULL;
    if (api.get_target(triple, &tgt, &err_msg) != 0) {
        fprintf(stderr, "al1-llvm: target lookup failed: %s\n", err_msg ? err_msg : "");
        if (err_msg) api.dispose_msg(err_msg);
        api.dispose_msg(triple);
        api.dispose_mod(mod);
        api.ctx_dispose(ctx);
        return 12;
    }

    /* CodeGenOptLevel=3 (Aggressive), RelocMode=2 (PIC), CodeModel=0 (Default) */
    al_llvm_tm_t tm = api.create_tm(tgt, triple, "generic", "", 3, 2, 0);
    al_llvm_td_t td = api.create_td(tm);
    char *dl = api.copy_td_str(td);
    api.set_target(mod, triple);
    api.set_dl(mod, dl);
    api.dispose_msg(dl);
    api.dispose_msg(triple);

    if (passes && passes[0]) {
        al_llvm_pbo_t pbo = api.create_pbo();
        al_llvm_err_t pe = api.run_passes(mod, passes, tm, pbo);
        api.dispose_pbo(pbo);
        if (!al1_llvm_check_err(&api, pe, "LLVMRunPasses")) {
            api.dispose_tm(tm); api.dispose_mod(mod); api.ctx_dispose(ctx);
            return 13;
        }
    }

    /* LLVMObjectFile = 1 */
    int rc = 0;
    if (api.emit_file(tm, mod, out_obj, 1, &err_msg) != 0) {
        fprintf(stderr, "al1-llvm: emit object failed: %s\n", err_msg ? err_msg : "");
        if (err_msg) api.dispose_msg(err_msg);
        rc = 14;
    }
    api.dispose_tm(tm);
    api.dispose_mod(mod);
    api.ctx_dispose(ctx);
    return rc;
}

/* Executes LLVM IR `@main()` directly in-process via LLVM 23 ORC LLJIT (ZERO subprocesses!). */
static int al1_llvm_run_jit(const char *ir, size_t ir_len, const char *passes) {
    al1_llvm_api api;
    if (!al1_llvm_load(&api)) return 20;

    al_llvm_ctx_t ctx = api.ctx_create();
    al_llvm_buf_t buf = api.buf_copy(ir, ir_len, "al_jit.ll");
    al_llvm_mod_t mod = NULL;
    char *err_msg = NULL;
    if (api.parse_ir2(ctx, buf, &mod, &err_msg) != 0) {
        fprintf(stderr, "al1-llvm-jit: parse IR failed: %s\n", err_msg ? err_msg : "");
        if (err_msg) api.dispose_msg(err_msg);
        api.ctx_dispose(ctx);
        return 21;
    }

    if (passes && passes[0]) {
        char *triple = api.get_triple();
        al_llvm_tgt_t tgt = NULL;
        if (api.get_target(triple, &tgt, &err_msg) == 0) {
            al_llvm_tm_t tm = api.create_tm(tgt, triple, "generic", "", 2, 2, 0);
            al_llvm_pbo_t pbo = api.create_pbo();
            (void)al1_llvm_check_err(&api, api.run_passes(mod, passes, tm, pbo), "JIT LLVMRunPasses");
            api.dispose_pbo(pbo);
            api.dispose_tm(tm);
        } else if (err_msg) {
            api.dispose_msg(err_msg);
        }
        api.dispose_msg(triple);
    }

    al_llvm_jit_t jit = NULL;
    if (!al1_llvm_check_err(&api, api.orc_create_lljit(&jit, NULL), "LLVMOrcCreateLLJIT")) {
        api.dispose_mod(mod); api.ctx_dispose(ctx); return 22;
    }
    al_llvm_jd_t jd = api.orc_main_jd(jit);
    al_llvm_gen_t gen = NULL;
    char gp = api.orc_global_prefix(jit);
    if (al1_llvm_check_err(&api, api.orc_proc_gen(&gen, gp, NULL, NULL), "DynamicLibrarySearchGenerator")) {
        api.orc_add_gen(jd, gen);
    }

    al_llvm_tsc_t tsc = api.orc_tsc_from_ctx(ctx);
    al_llvm_tsm_t tsm = api.orc_create_tsm(mod, tsc);
    if (!al1_llvm_check_err(&api, api.orc_add_mod(jit, jd, tsm), "AddLLVMIRModule")) {
        (void)api.orc_dispose_lljit(jit); return 23;
    }

    uint64_t addr = 0;
    if (!al1_llvm_check_err(&api, api.orc_lookup(jit, &addr, "main"), "Lookup(main)")) {
        (void)api.orc_dispose_lljit(jit); return 24;
    }

    int (*entry_fn)(void) = NULL;
    memcpy(&entry_fn, &addr, sizeof(entry_fn));
    int ret = entry_fn();
    (void)api.orc_dispose_lljit(jit);
    return ret;
}

#endif
