// style:disable:file lint file_length -- one statement per line (no ';' separators); split into focused files is tracked
/// 100% Pure-`al` Zero-Text `libLLVM.dylib` C-API Table, Runtime Helpers & Test Runner (SH24).
///
/// Loads all 64 `LLVM*` C-API symbols once via `dlsym` into `api: Span<u64>`, builds the
/// module types (`%al_span`, `%al_obj`, `%LlvmTy`, `%LlvmOp`, `%LlvmVal`), defines internal
/// `UnsafeRawBuffer__*` / `HeapBuf__*` helpers, and builds the synthetic `@main` test runner directly
/// via `LLVMBuild*` — ZERO `.ll` text, ZERO C headers, ZERO Swift!
mod bootstrap.driver.al_pure_capi_rt

use bootstrap.driver.al_pure_capi_simd
use bootstrap.driver.al_pure_capi_simd2
use bootstrap.driver.al_pure_fs

native fun dlsym(_ handle: Str, _ symbol: Str) -> Str

/// Pure-`al` LLVM C-API symbol loader, module type/runtime initializer, and test-main emitter.
pub struct PureCapiRt {
    private static fun sym(_ lib: Str, _ name: Str) -> u64 {
        unsafe { UnsafeRawBuffer.pointerToU64(dlsym(lib, name)) }
    }

    private static fun loadPart1(_ lib: Str, api: inout Span<u64>) {
        api[0] = PureCapiRt.sym(lib, "LLVMModuleCreateWithNameInContext")
        api[1] = PureCapiRt.sym(lib, "LLVMCreateBuilderInContext")
        api[2] = PureCapiRt.sym(lib, "LLVMDisposeBuilder")
        api[3] = PureCapiRt.sym(lib, "LLVMPositionBuilderAtEnd")
        api[4] = PureCapiRt.sym(lib, "LLVMAppendBasicBlockInContext")
        api[5] = PureCapiRt.sym(lib, "LLVMGetParam")
        api[6] = PureCapiRt.sym(lib, "LLVMSetLinkage")
        api[7] = PureCapiRt.sym(lib, "LLVMGetEnumAttributeKindForName")
        api[8] = PureCapiRt.sym(lib, "LLVMCreateEnumAttribute")
        api[9] = PureCapiRt.sym(lib, "LLVMAddAttributeAtIndex")
        api[10] = PureCapiRt.sym(lib, "LLVMAddFunction")
        api[11] = PureCapiRt.sym(lib, "LLVMGetNamedFunction")
        api[12] = PureCapiRt.sym(lib, "LLVMGlobalGetValueType")
        api[13] = PureCapiRt.sym(lib, "LLVMFunctionType")
        api[14] = PureCapiRt.sym(lib, "LLVMVoidTypeInContext")
        api[15] = PureCapiRt.sym(lib, "LLVMInt1TypeInContext")
        api[16] = PureCapiRt.sym(lib, "LLVMInt8TypeInContext")
        api[17] = PureCapiRt.sym(lib, "LLVMInt16TypeInContext")
        api[18] = PureCapiRt.sym(lib, "LLVMInt32TypeInContext")
        api[19] = PureCapiRt.sym(lib, "LLVMInt64TypeInContext")
        api[20] = PureCapiRt.sym(lib, "LLVMPointerTypeInContext")
        api[21] = PureCapiRt.sym(lib, "LLVMStructCreateNamed")
        api[22] = PureCapiRt.sym(lib, "LLVMStructSetBody")
        api[23] = PureCapiRt.sym(lib, "LLVMArrayType2")
        api[24] = PureCapiRt.sym(lib, "LLVMConstInt")
        api[25] = PureCapiRt.sym(lib, "LLVMConstNull")
        api[26] = PureCapiRt.sym(lib, "LLVMGetUndef")
        api[27] = PureCapiRt.sym(lib, "LLVMAddGlobal")
        api[28] = PureCapiRt.sym(lib, "LLVMSetInitializer")
        api[29] = PureCapiRt.sym(lib, "LLVMSetGlobalConstant")
        api[30] = PureCapiRt.sym(lib, "LLVMConstStringInContext2")
        api[31] = PureCapiRt.sym(lib, "LLVMBuildAlloca")
    }

    private static fun loadPart2(_ lib: Str, api: inout Span<u64>) {
        api[32] = PureCapiRt.sym(lib, "LLVMBuildArrayAlloca")
        api[33] = PureCapiRt.sym(lib, "LLVMBuildLoad2")
        api[34] = PureCapiRt.sym(lib, "LLVMBuildStore")
        api[35] = PureCapiRt.sym(lib, "LLVMBuildAdd")
        api[36] = PureCapiRt.sym(lib, "LLVMBuildSub")
        api[37] = PureCapiRt.sym(lib, "LLVMBuildMul")
        api[38] = PureCapiRt.sym(lib, "LLVMBuildUDiv")
        api[39] = PureCapiRt.sym(lib, "LLVMBuildURem")
        api[40] = PureCapiRt.sym(lib, "LLVMBuildAnd")
        api[41] = PureCapiRt.sym(lib, "LLVMBuildOr")
        api[42] = PureCapiRt.sym(lib, "LLVMBuildXor")
        api[43] = PureCapiRt.sym(lib, "LLVMBuildShl")
        api[44] = PureCapiRt.sym(lib, "LLVMBuildLShr")
        api[45] = PureCapiRt.sym(lib, "LLVMBuildICmp")
        api[46] = PureCapiRt.sym(lib, "LLVMBuildZExt")
        api[47] = PureCapiRt.sym(lib, "LLVMBuildTrunc")
        api[48] = PureCapiRt.sym(lib, "LLVMBuildPtrToInt")
        api[49] = PureCapiRt.sym(lib, "LLVMBuildIntToPtr")
        api[50] = PureCapiRt.sym(lib, "LLVMBuildInBoundsGEP2")
        api[51] = PureCapiRt.sym(lib, "LLVMBuildExtractValue")
        api[52] = PureCapiRt.sym(lib, "LLVMBuildInsertValue")
        api[53] = PureCapiRt.sym(lib, "LLVMBuildBr")
        api[54] = PureCapiRt.sym(lib, "LLVMBuildCondBr")
        api[55] = PureCapiRt.sym(lib, "LLVMBuildRet")
        api[56] = PureCapiRt.sym(lib, "LLVMBuildRetVoid")
        api[57] = PureCapiRt.sym(lib, "LLVMBuildCall2")
        api[58] = PureCapiRt.sym(lib, "LLVMBuildPhi")
        api[59] = PureCapiRt.sym(lib, "LLVMAddIncoming")
        api[60] = PureCapiRt.sym(lib, "LLVMBuildMemSet")
        api[61] = PureCapiRt.sym(lib, "LLVMBuildSelect")
        api[62] = PureCapiRt.sym(lib, "LLVMVerifyModule")
        api[63] = PureCapiRt.sym(lib, "LLVMDisposeMessage")
        api[64] = PureCapiRt.sym(lib, "LLVMBuildSDiv")
        api[65] = PureCapiRt.sym(lib, "LLVMBuildSRem")
        api[66] = PureCapiRt.sym(lib, "LLVMBuildAShr")
        api[67] = PureCapiRt.sym(lib, "LLVMBuildSExt")
        api[68] = PureCapiRt.sym(lib, "LLVMSetAlignment")
        api[69] = PureCapiRt.sym(lib, "LLVMInt128TypeInContext")
        api[70] = PureCapiRt.sym(lib, "LLVMFloatTypeInContext")
        api[71] = PureCapiRt.sym(lib, "LLVMDoubleTypeInContext")
        api[72] = PureCapiRt.sym(lib, "LLVMBuildUnreachable")
        api[73] = PureCapiRt.sym(lib, "LLVMVectorType")
        api[74] = PureCapiRt.sym(lib, "LLVMBuildInsertElement")
        api[75] = PureCapiRt.sym(lib, "LLVMBuildExtractElement")
        api[76] = PureCapiRt.sym(lib, "LLVMBuildBitCast")
        api[77] = PureCapiRt.sym(lib, "LLVMConstRealOfStringAndSize")
        api[78] = PureCapiRt.sym(lib, "LLVMBuildFAdd")
        api[79] = PureCapiRt.sym(lib, "LLVMBuildFSub")
        api[80] = PureCapiRt.sym(lib, "LLVMBuildFMul")
        api[81] = PureCapiRt.sym(lib, "LLVMBuildFDiv")
        api[82] = PureCapiRt.sym(lib, "LLVMBuildFRem")
        api[83] = PureCapiRt.sym(lib, "LLVMBuildFCmp")
        api[84] = PureCapiRt.sym(lib, "LLVMBuildFPExt")
        api[85] = PureCapiRt.sym(lib, "LLVMBuildFPTrunc")
        api[86] = PureCapiRt.sym(lib, "LLVMBuildFPToSI")
        api[87] = PureCapiRt.sym(lib, "LLVMBuildFPToUI")
        api[88] = PureCapiRt.sym(lib, "LLVMBuildSIToFP")
        api[89] = PureCapiRt.sym(lib, "LLVMBuildUIToFP")
        api[90] = PureCapiRt.sym(lib, "LLVMConstInlineAsm")
        api[91] = PureCapiRt.sym(lib, "LLVMBuildAtomicRMW")
        api[92] = PureCapiRt.sym(lib, "LLVMSetOrdering")
        api[93] = PureCapiRt.sym(lib, "LLVMBuildAtomicCmpXchg")
        api[94] = PureCapiRt.sym(lib, "LLVMCountBasicBlocks")
        api[95] = PureCapiRt.sym(lib, "LLVMSetVolatile")
        api[96] = PureCapiRt.sym(lib, "LLVMGetFirstInstruction")
        api[97] = PureCapiRt.sym(lib, "LLVMPositionBuilderBefore")
        api[98] = PureCapiRt.sym(lib, "LLVMGetInsertBlock")
        api[99] = PureCapiRt.sym(lib, "LLVMGetFirstBasicBlock")
    }

    /// Loads all 100 LLVM C-API symbols from `lib` into `api[0..100]`. Returns `false` if any is missing.
    pub static fun loadApi(_ lib: Str, api: inout Span<u64>) -> bool {
        PureCapiRt.loadPart1(lib, &api)
        PureCapiRt.loadPart2(lib, &api)
        for i in 0..100 {
            if api[i] == 0 {
                return false
            }
        }
        true
    }

    private static fun c1(_ fnAddr: u64, _ a: u64) -> u64 {
        unsafe { UnsafeRawBuffer.call1(UnsafeRawBuffer.u64ToPointer(fnAddr), a) }
    }
    private static fun c2(_ fnAddr: u64, _ a: u64, _ b: u64) -> u64 {
        unsafe { UnsafeRawBuffer.call2(UnsafeRawBuffer.u64ToPointer(fnAddr), a, b) }
    }
    private static fun c3(_ fnAddr: u64, _ a: u64, _ b: u64, _ c: u64) -> u64 {
        unsafe { UnsafeRawBuffer.call3(UnsafeRawBuffer.u64ToPointer(fnAddr), a, b, c) }
    }
    private static fun c4(_ fnAddr: u64, _ a: u64, _ b: u64, _ c: u64, _ d: u64) -> u64 {
        unsafe { UnsafeRawBuffer.call4(UnsafeRawBuffer.u64ToPointer(fnAddr), a, b, c, d) }
    }
    private static fun c5(_ fnAddr: u64, _ a: u64, _ b: u64, _ c: u64, _ d: u64, _ e: u64) -> u64 {
        unsafe { UnsafeRawBuffer.call5(UnsafeRawBuffer.u64ToPointer(fnAddr), a, b, c, d, e) }
    }
    private static fun c6(_ fnAddr: u64, _ a: u64, _ b: u64, _ c: u64, _ d: u64, _ e: u64, _ g: u64) -> u64 {
        unsafe { UnsafeRawBuffer.call6(UnsafeRawBuffer.u64ToPointer(fnAddr), a, b, c, d, e, g) }
    }
    private static fun c7(_ fnAddr: u64, _ a: u64, _ b: u64, _ c: u64, _ d: u64, _ e: u64, _ g: u64, _ h: u64) -> u64 {
        unsafe { UnsafeRawBuffer.call7(UnsafeRawBuffer.u64ToPointer(fnAddr), a, b, c, d, e, g, h) }
    }

    private static fun defineInternalFn(_ api: Span<u64>, _ ct: Span<u64>, _ name: Str, fty: u64) -> u64 {
        let fnVal: u64 = PureCapiRt.c3(api[10], ct[18], unsafe { UnsafeRawBuffer.pointerToU64(name) }, fty)
        let _l: u64 = PureCapiRt.c2(api[6], fnVal, 8)
        let _a: u64 = PureCapiRt.c3(api[9], fnVal, 0xFFFF_FFFF, ct[16])
        let aiK: u64 = PureCapiRt.c2(api[7], unsafe { UnsafeRawBuffer.pointerToU64("alwaysinline") }, 12)
        if aiK != 0 {
            let aiA: u64 = PureCapiRt.c3(api[8], ct[17], aiK, 0)
            let _sai: u64 = PureCapiRt.c3(api[9], fnVal, 0xFFFF_FFFF, aiA)
        }
        let bb: u64 = PureCapiRt.c3(api[4], ct[17], fnVal, unsafe { UnsafeRawBuffer.pointerToU64("entry") })
        let _p: u64 = PureCapiRt.c2(api[3], ct[19], bb)
        fnVal
    }

    private static fun isScalarNoundef(_ id: u32) -> bool {
        (id >= 1 && id <= 5) || id == 14 || id == 15 || id == 16 || id == 17
    }

    /// Attaches `nounwind`, conditional `willreturn` (suppressed when `flags & 8` = `effects div`), and scalar `noundef`.
    pub static fun attachFnAttrs(_ api: Span<u64>, _ ct: Span<u64>, fnVal: u64, flags: u32, retId: u32, pLim: usize, w3: u64, w4: u64) {
        let _sa: u64 = PureCapiRt.c3(api[9], fnVal, 0xFFFF_FFFF, ct[16])
        if (flags & 8) == 0 {
            let _sw: u64 = PureCapiRt.c3(api[9], fnVal, 0xFFFF_FFFF, ct[20])
        }
        if PureCapiRt.isScalarNoundef(retId) {
            let _sr: u64 = PureCapiRt.c3(api[9], fnVal, 0, ct[21])
        }
        for pi in 0..pLim {
            let tid: u32 = pi < 8 ? (((w3 >> ((pi *% 8) as u64)) & 0xFF) as u32) : (((w4 >> (((pi -% 8) *% 8) as u64)) & 0xFF) as u32)
            if PureCapiRt.isScalarNoundef(tid) {
                let _sp: u64 = PureCapiRt.c3(api[9], fnVal, (pi +% 1) as u64, ct[21])
            }
        }
    }

    private static fun initBaseTypes(_ api: Span<u64>, ctx: u64, modVal: u64, shardMode: u32, ct: inout Span<u64>) {
        ct[0] = PureCapiRt.c1(api[14], ctx)
        ct[1] = PureCapiRt.c1(api[15], ctx)
        ct[2] = PureCapiRt.c1(api[16], ctx)
        ct[3] = PureCapiRt.c1(api[17], ctx)
        ct[4] = PureCapiRt.c1(api[18], ctx)
        ct[5] = PureCapiRt.c1(api[19], ctx)
        ct[6] = PureCapiRt.c2(api[20], ctx, 0)
        var f2: Span<u64> = Span<u64>(stack: 2)
        let sp: u64 = PureCapiRt.c2(api[21], ctx, unsafe { UnsafeRawBuffer.pointerToU64("al_span") })
        f2[0] = ct[6]
        f2[1] = ct[5]
        let _s0: u64 = PureCapiRt.c4(api[22], sp, unsafe { UnsafeRawBuffer.pointerToU64(f2.ptr) }, 2, 0)
        ct[7] = sp
        ct[8] = sp
        ct[9] = sp
        let lt: u64 = PureCapiRt.c2(api[21], ctx, unsafe { UnsafeRawBuffer.pointerToU64("LlvmTy") })
        f2[0] = ct[4]
        let _s1: u64 = PureCapiRt.c4(api[22], lt, unsafe { UnsafeRawBuffer.pointerToU64(f2.ptr) }, 1, 0)
        ct[10] = lt
        let lo: u64 = PureCapiRt.c2(api[21], ctx, unsafe { UnsafeRawBuffer.pointerToU64("LlvmOp") })
        let _s2: u64 = PureCapiRt.c4(api[22], lo, unsafe { UnsafeRawBuffer.pointerToU64(f2.ptr) }, 1, 0)
        ct[11] = lo
        let lv: u64 = PureCapiRt.c2(api[21], ctx, unsafe { UnsafeRawBuffer.pointerToU64("LlvmVal") })
        f2[0] = ct[4]
        f2[1] = lt
        let _s3: u64 = PureCapiRt.c4(api[22], lv, unsafe { UnsafeRawBuffer.pointerToU64(f2.ptr) }, 2, 0)
        ct[12] = lv
        ct[13] = PureCapiRt.c2(api[23], ct[5], 32)
        ct[14] = PureCapiRt.c3(api[27], modVal, ct[1], unsafe { UnsafeRawBuffer.pointerToU64("__al_err_flag") })
        ct[15] = PureCapiRt.c3(api[27], modVal, ct[5], unsafe { UnsafeRawBuffer.pointerToU64("__al_err_val") })
        if shardMode == 0 {
            let _g0: u64 = PureCapiRt.c2(api[6], ct[14], 8)
            let _g2: u64 = PureCapiRt.c2(api[6], ct[15], 8)
        }
        if shardMode != 2 {
            let _g1: u64 = PureCapiRt.c2(api[28], ct[14], PureCapiRt.c3(api[24], ct[1], 0, 0))
            let _g3: u64 = PureCapiRt.c2(api[28], ct[15], PureCapiRt.c3(api[24], ct[5], 0, 0))
        }
        let nwk: u64 = PureCapiRt.c2(api[7], unsafe { UnsafeRawBuffer.pointerToU64("nounwind") }, 8)
        let wrk: u64 = PureCapiRt.c2(api[7], unsafe { UnsafeRawBuffer.pointerToU64("willreturn") }, 10)
        let nuk: u64 = PureCapiRt.c2(api[7], unsafe { UnsafeRawBuffer.pointerToU64("noundef") }, 7)
        ct[16] = PureCapiRt.c3(api[8], ctx, nwk, 0)
        ct[20] = PureCapiRt.c3(api[8], ctx, wrk, 0)
        ct[21] = PureCapiRt.c3(api[8], ctx, nuk, 0)
        ct[17] = ctx
        ct[18] = modVal
        ct[19] = PureCapiRt.c1(api[1], ctx)
        ct[22] = 0
        ct[23] = PureCapiRt.c1(api[69], ctx)
        ct[24] = PureCapiRt.c1(api[70], ctx)
        ct[25] = PureCapiRt.c1(api[71], ctx)
        ct[26] = PureCapiRt.c2(api[73], ct[2], 16)
        ct[27] = PureCapiRt.c2(api[73], ct[4], 4)
        ct[28] = PureCapiRt.c2(api[73], ct[5], 2)
    }

    private static fun emitSplitDmpRawU64(_ api: Span<u64>, _ ct: Span<u64>, _ ps: Span<u64>) {
        let em: u64 = unsafe { UnsafeRawBuffer.pointerToU64("") }
        let b: u64 = ct[19]
        var idxA: Span<u64> = Span<u64>(stack: 2)
        // UnsafeRawBuffer__load_u64: split 32+32-bit DMP-safe load & register reassembly
        let lf: u64 = PureCapiRt.defineInternalFn(api, ct, "UnsafeRawBuffer__load_u64", fty: PureCapiRt.c4(api[13], ct[5], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 2, 0))
        idxA[0] = PureCapiRt.c2(api[5], lf, 1)
        let baseP: u64 = PureCapiRt.c6(api[50], b, ct[5], PureCapiRt.c2(api[5], lf, 0), unsafe { UnsafeRawBuffer.pointerToU64(idxA.ptr) }, 1, em)
        let lo32: u64 = PureCapiRt.c4(api[33], b, ct[4], baseP, em)
        idxA[0] = PureCapiRt.c3(api[24], ct[5], 1, 0)
        let hiP: u64 = PureCapiRt.c6(api[50], b, ct[4], baseP, unsafe { UnsafeRawBuffer.pointerToU64(idxA.ptr) }, 1, em)
        let hi32: u64 = PureCapiRt.c4(api[33], b, ct[4], hiP, em)
        let lo64: u64 = PureCapiRt.c4(api[46], b, lo32, ct[5], em)
        let hi64: u64 = PureCapiRt.c4(api[46], b, hi32, ct[5], em)
        let hiSh: u64 = PureCapiRt.c4(api[43], b, hi64, PureCapiRt.c3(api[24], ct[5], 32, 0), em)
        let _rl: u64 = PureCapiRt.c2(api[55], b, PureCapiRt.c4(api[41], b, lo64, hiSh, em))
        // UnsafeRawBuffer__store_u64: split 32+32-bit volatile DMP-safe half-stores
        var ps3: Span<u64> = Span<u64>(stack: 4)
        ps3[0] = ct[6]
        ps3[1] = ct[5]
        ps3[2] = ct[5]
        let sf: u64 = PureCapiRt.defineInternalFn(api, ct, "UnsafeRawBuffer__store_u64", fty: PureCapiRt.c4(api[13], ct[0], unsafe { UnsafeRawBuffer.pointerToU64(ps3.ptr) }, 3, 0))
        idxA[0] = PureCapiRt.c2(api[5], sf, 1)
        let sBase: u64 = PureCapiRt.c6(api[50], b, ct[5], PureCapiRt.c2(api[5], sf, 0), unsafe { UnsafeRawBuffer.pointerToU64(idxA.ptr) }, 1, em)
        let val64: u64 = PureCapiRt.c2(api[5], sf, 2)
        let slo: u64 = PureCapiRt.c4(api[47], b, val64, ct[4], em)
        let shi: u64 = PureCapiRt.c4(api[47], b, PureCapiRt.c4(api[44], b, val64, PureCapiRt.c3(api[24], ct[5], 32, 0), em), ct[4], em)
        let stLo: u64 = PureCapiRt.c3(api[34], b, slo, sBase)
        let _vl0: u64 = PureCapiRt.c2(api[95], stLo, 1)
        idxA[0] = PureCapiRt.c3(api[24], ct[5], 1, 0)
        let sHiP: u64 = PureCapiRt.c6(api[50], b, ct[4], sBase, unsafe { UnsafeRawBuffer.pointerToU64(idxA.ptr) }, 1, em)
        let stHi: u64 = PureCapiRt.c3(api[34], b, shi, sHiP)
        let _vl1: u64 = PureCapiRt.c2(api[95], stHi, 1)
        let _rs: u64 = PureCapiRt.c1(api[56], b)
    }

    private static fun emitRawLoadStoreOne(_ api: Span<u64>, _ ct: Span<u64>, ps: inout Span<u64>, k: usize) {
        let empty: u64 = unsafe { UnsafeRawBuffer.pointerToU64("") }
        var idxA: Span<u64> = Span<u64>(stack: 2)
        let elemTy: u64 = k == 0 ? ct[2] : (k == 1 ? ct[4] : ct[5])
        let lNm: Str = k == 0 ? "UnsafeRawBuffer__load_u8" : (k == 1 ? "UnsafeRawBuffer__load_u32" : "UnsafeRawBuffer__load_u64")
        let sNm: Str = k == 0 ? "UnsafeRawBuffer__store_u8" : (k == 1 ? "UnsafeRawBuffer__store_u32" : "UnsafeRawBuffer__store_u64")
        let lf: u64 = PureCapiRt.defineInternalFn(api, ct, lNm, fty: PureCapiRt.c4(api[13], elemTy, unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 2, 0))
        idxA[0] = PureCapiRt.c2(api[5], lf, 1)
        let lep: u64 = PureCapiRt.c6(api[50], ct[19], elemTy, PureCapiRt.c2(api[5], lf, 0), unsafe { UnsafeRawBuffer.pointerToU64(idxA.ptr) }, 1, empty)
        let _r0: u64 = PureCapiRt.c2(api[55], ct[19], PureCapiRt.c4(api[33], ct[19], elemTy, lep, empty))

        ps[2] = elemTy
        let sf: u64 = PureCapiRt.defineInternalFn(api, ct, sNm, fty: PureCapiRt.c4(api[13], ct[0], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 3, 0))
        idxA[0] = PureCapiRt.c2(api[5], sf, 1)
        let sep: u64 = PureCapiRt.c6(api[50], ct[19], elemTy, PureCapiRt.c2(api[5], sf, 0), unsafe { UnsafeRawBuffer.pointerToU64(idxA.ptr) }, 1, empty)
        let _st: u64 = PureCapiRt.c3(api[34], ct[19], PureCapiRt.c2(api[5], sf, 2), sep)
        let _rv: u64 = PureCapiRt.c1(api[56], ct[19])
    }

    private static fun initRawBufExt(_ api: Span<u64>, _ ct: Span<u64>, splitDmp: bool) {
        let empty: u64 = unsafe { UnsafeRawBuffer.pointerToU64("") }
        var ps: Span<u64> = Span<u64>(stack: 4)
        ps[0] = ct[6]
        ps[1] = ct[5]
        let lim: usize = splitDmp ? 2 : 3
        for k in 0..lim {
            PureCapiRt.emitRawLoadStoreOne(api, ct, &ps, k: k)
        }
        if splitDmp {
            PureCapiRt.emitSplitDmpRawU64(api, ct, ps)
        }

        let msTy: u64 = PureCapiRt.c4(api[13], ct[7], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 2, 0)
        for k in 0..3 {
            let nm: Str = k == 0 ? "UnsafeRawBuffer__makeSpan" : (k == 1 ? "UnsafeRawBuffer__makeSpanU32" : "UnsafeRawBuffer__makeSpanU64")
            let mf: u64 = PureCapiRt.defineInternalFn(api, ct, nm, fty: msTy)
            let s0: u64 = PureCapiRt.c5(api[52], ct[19], PureCapiRt.c1(api[26], ct[7]), PureCapiRt.c2(api[5], mf, 0), 0, empty)
            let _rm: u64 = PureCapiRt.c2(api[55], ct[19], PureCapiRt.c5(api[52], ct[19], s0, PureCapiRt.c2(api[5], mf, 1), 1, empty))
        }
    }

    private static fun initRawBufCore(_ api: Span<u64>, _ ct: Span<u64>) {
        let empty: u64 = unsafe { UnsafeRawBuffer.pointerToU64("") }
        var ps: Span<u64> = Span<u64>(stack: 4)
        var idxA: Span<u64> = Span<u64>(stack: 2)
        ps[0] = ct[6]
        ps[1] = ct[5]
        for k in 0..2 {
            let sbFn: u64 = PureCapiRt.defineInternalFn(api, ct, k == 0 ? "UnsafeRawBuffer__str_byte" : "UnsafeRawBuffer__stringByte", fty: PureCapiRt.c4(api[13], ct[2], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 2, 0))
            idxA[0] = PureCapiRt.c2(api[5], sbFn, 1)
            let ep: u64 = PureCapiRt.c6(api[50], ct[19], ct[2], PureCapiRt.c2(api[5], sbFn, 0), unsafe { UnsafeRawBuffer.pointerToU64(idxA.ptr) }, 1, empty)
            let _r0: u64 = PureCapiRt.c2(api[55], ct[19], PureCapiRt.c4(api[33], ct[19], ct[2], ep, empty))
        }

        let avFn: u64 = PureCapiRt.defineInternalFn(api, ct, "UnsafeRawBuffer__argvAt", fty: PureCapiRt.c4(api[13], ct[6], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 2, 0))
        idxA[0] = PureCapiRt.c2(api[5], avFn, 1)
        let aep: u64 = PureCapiRt.c6(api[50], ct[19], ct[6], PureCapiRt.c2(api[5], avFn, 0), unsafe { UnsafeRawBuffer.pointerToU64(idxA.ptr) }, 1, empty)
        let _r1: u64 = PureCapiRt.c2(api[55], ct[19], PureCapiRt.c4(api[33], ct[19], ct[6], aep, empty))

        ps[0] = ct[6]
        let p2i: u64 = PureCapiRt.defineInternalFn(api, ct, "UnsafeRawBuffer__pointerToU64", fty: PureCapiRt.c4(api[13], ct[5], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 1, 0))
        let _r2: u64 = PureCapiRt.c2(api[55], ct[19], PureCapiRt.c4(api[48], ct[19], PureCapiRt.c2(api[5], p2i, 0), ct[5], empty))

        ps[0] = ct[5]
        let i2p: u64 = PureCapiRt.defineInternalFn(api, ct, "UnsafeRawBuffer__u64ToPointer", fty: PureCapiRt.c4(api[13], ct[6], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 1, 0))
        let _r3: u64 = PureCapiRt.c2(api[55], ct[19], PureCapiRt.c4(api[49], ct[19], PureCapiRt.c2(api[5], i2p, 0), ct[6], empty))
    }

    private static fun emitTrapGuard(_ api: Span<u64>, _ ct: Span<u64>, fnVal: u64, condVal: u64, trapTy: u64, trapFn: u64) {
        let okBb: u64 = PureCapiRt.c3(api[4], ct[17], fnVal, unsafe { UnsafeRawBuffer.pointerToU64("ok") })
        let badBb: u64 = PureCapiRt.c3(api[4], ct[17], fnVal, unsafe { UnsafeRawBuffer.pointerToU64("trap") })
        let _br: u64 = PureCapiRt.c4(api[54], ct[19], condVal, okBb, badBb)
        let _p0: u64 = PureCapiRt.c2(api[3], ct[19], badBb)
        let _tc: u64 = PureCapiRt.c6(api[57], ct[19], trapTy, trapFn, 0, 0, unsafe { UnsafeRawBuffer.pointerToU64("") })
        let _ur: u64 = PureCapiRt.c1(api[72], ct[19])
        let _p1: u64 = PureCapiRt.c2(api[3], ct[19], okBb)
    }

    private static fun initHeapMmap(_ api: Span<u64>, _ ct: Span<u64>, haTy: u64, trapTy: u64, trapFn: u64) {
        let empty: u64 = unsafe { UnsafeRawBuffer.pointerToU64("") }
        var ps: Span<u64> = Span<u64>(stack: 8)
        var ca: Span<u64> = Span<u64>(stack: 8)
        ps[0] = ct[6]
        ps[1] = ct[5]
        ps[2] = ct[4]
        ps[3] = ct[4]
        ps[4] = ct[4]
        ps[5] = ct[5]
        let mmTy: u64 = PureCapiRt.c4(api[13], ct[6], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 6, 0)
        let mmFn: u64 = PureCapiRt.c3(api[10], ct[18], unsafe { UnsafeRawBuffer.pointerToU64("mmap") }, mmTy)
        ps[0] = ct[6]
        ps[1] = ct[5]
        let muTy: u64 = PureCapiRt.c4(api[13], ct[4], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 2, 0)
        let muFn: u64 = PureCapiRt.c3(api[10], ct[18], unsafe { UnsafeRawBuffer.pointerToU64("munmap") }, muTy)
        let mapFail: u64 = PureCapiRt.c4(api[49], ct[19], PureCapiRt.c3(api[24], ct[5], 0xFFFF_FFFF_FFFF_FFFF, 0), ct[6], empty)
        for k in 0..2 {
            let mf: u64 = PureCapiRt.defineInternalFn(api, ct, k == 0 ? "HeapBuf__mmap" : "HeapBuf__mmap_u64", fty: haTy)
            let n: u64 = PureCapiRt.c2(api[5], mf, 0)
            let nz: u64 = PureCapiRt.c5(api[45], ct[19], 33, n, PureCapiRt.c3(api[24], ct[5], 0, 0), empty)
            let szOk: u64 = k == 0 ? nz : PureCapiRt.c4(api[40], ct[19], nz, PureCapiRt.c5(api[45], ct[19], 37, n, PureCapiRt.c3(api[24], ct[5], 0x1FFF_FFFF_FFFF_FFFF, 0), empty), empty)
            PureCapiRt.emitTrapGuard(api, ct, fnVal: mf, condVal: szOk, trapTy: trapTy, trapFn: trapFn)
            let nBytes: u64 = k == 0 ? n : PureCapiRt.c4(api[37], ct[19], n, PureCapiRt.c3(api[24], ct[5], 8, 0), empty)
            ca[0] = PureCapiRt.c1(api[25], ct[6])
            ca[1] = nBytes
            ca[2] = PureCapiRt.c3(api[24], ct[4], 3, 0)
            ca[3] = PureCapiRt.c3(api[24], ct[4], 4098, 0)
            ca[4] = PureCapiRt.c3(api[24], ct[4], 0xFFFF_FFFF, 0)
            ca[5] = PureCapiRt.c3(api[24], ct[5], 0, 0)
            let ptrV: u64 = PureCapiRt.c6(api[57], ct[19], mmTy, mmFn, unsafe { UnsafeRawBuffer.pointerToU64(ca.ptr) }, 6, empty)
            let notFail: u64 = PureCapiRt.c5(api[45], ct[19], 33, ptrV, mapFail, empty)
            let notNull: u64 = PureCapiRt.c5(api[45], ct[19], 33, ptrV, PureCapiRt.c1(api[25], ct[6]), empty)
            PureCapiRt.emitTrapGuard(api, ct, fnVal: mf, condVal: PureCapiRt.c4(api[40], ct[19], notFail, notNull, empty), trapTy: trapTy, trapFn: trapFn)
            let s0: u64 = PureCapiRt.c5(api[52], ct[19], PureCapiRt.c1(api[26], ct[7]), ptrV, 0, empty)
            let _rk: u64 = PureCapiRt.c2(api[55], ct[19], PureCapiRt.c5(api[52], ct[19], s0, n, 1, empty))
        }
        ps[0] = ct[7]
        let uTy: u64 = PureCapiRt.c4(api[13], ct[0], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 1, 0)
        for k in 0..2 {
            let uf: u64 = PureCapiRt.defineInternalFn(api, ct, k == 0 ? "HeapBuf__munmap" : "HeapBuf__munmap_u64", fty: uTy)
            let sp: u64 = PureCapiRt.c2(api[5], uf, 0)
            let rawN: u64 = PureCapiRt.c4(api[51], ct[19], sp, 1, empty)
            ca[0] = PureCapiRt.c4(api[51], ct[19], sp, 0, empty)
            ca[1] = k == 0 ? rawN : PureCapiRt.c4(api[37], ct[19], rawN, PureCapiRt.c3(api[24], ct[5], 8, 0), empty)
            let _cu: u64 = PureCapiRt.c6(api[57], ct[19], muTy, muFn, unsafe { UnsafeRawBuffer.pointerToU64(ca.ptr) }, 2, empty)
            let _rv: u64 = PureCapiRt.c1(api[56], ct[19])
        }
    }

    private static fun makeInternalZeroGlobal(_ api: Span<u64>, _ ct: Span<u64>, _ ty: u64, _ name: Str, align: u64) -> u64 {
        let g: u64 = PureCapiRt.c3(api[27], ct[18], ty, unsafe { UnsafeRawBuffer.pointerToU64(name) })
        let _gi: u64 = PureCapiRt.c2(api[28], g, PureCapiRt.c3(api[24], ty, 0, 0))
        let _gl: u64 = PureCapiRt.c2(api[6], g, 8)
        let _ga: u64 = PureCapiRt.c2(api[68], g, align)
        g
    }

    private static fun initTlsEnsureKey(_ api: Span<u64>, _ ct: Span<u64>, gKey: u64, gLock: u64, gReady: u64) -> u64 {
        let empty: u64 = unsafe { UnsafeRawBuffer.pointerToU64("") }
        let b: u64 = ct[19]
        var ps: Span<u64> = Span<u64>(stack: 4)
        var ca: Span<u64> = Span<u64>(stack: 4)
        ps[0] = ct[6]
        ps[1] = ct[6]
        let pkcTy: u64 = PureCapiRt.c4(api[13], ct[4], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 2, 0)
        let pkcFn: u64 = PureCapiRt.c3(api[10], ct[18], unsafe { UnsafeRawBuffer.pointerToU64("pthread_key_create") }, pkcTy)
        let ekTy: u64 = PureCapiRt.c4(api[13], ct[5], 0, 0, 0)
        let ekF: u64 = PureCapiRt.defineInternalFn(api, ct, "__al_tls_ensure_key", fty: ekTy)
        let bbInit: u64 = PureCapiRt.c3(api[4], ct[17], ekF, unsafe { UnsafeRawBuffer.pointerToU64("init") })
        let bbCreate: u64 = PureCapiRt.c3(api[4], ct[17], ekF, unsafe { UnsafeRawBuffer.pointerToU64("create") })
        let bbSpin: u64 = PureCapiRt.c3(api[4], ct[17], ekF, unsafe { UnsafeRawBuffer.pointerToU64("spin") })
        let bbDone: u64 = PureCapiRt.c3(api[4], ct[17], ekF, unsafe { UnsafeRawBuffer.pointerToU64("done") })
        let c0: u64 = PureCapiRt.c3(api[24], ct[4], 0, 0)
        let c1: u64 = PureCapiRt.c3(api[24], ct[4], 1, 0)
        let ld0: u64 = PureCapiRt.c4(api[33], b, ct[4], gReady, empty)
        let _a0: u64 = PureCapiRt.c2(api[68], ld0, 4)
        let _o0: u64 = PureCapiRt.c2(api[92], ld0, 4)
        let _br0: u64 = PureCapiRt.c4(api[54], b, PureCapiRt.c5(api[45], b, 33, ld0, c0, empty), bbDone, bbInit)
        let _pi: u64 = PureCapiRt.c2(api[3], b, bbInit)
        let prev: u64 = PureCapiRt.c6(api[91], b, 0, gLock, c1, 6, 0)
        let _bri: u64 = PureCapiRt.c4(api[54], b, PureCapiRt.c5(api[45], b, 32, prev, c0, empty), bbCreate, bbSpin)
        let _pc: u64 = PureCapiRt.c2(api[3], b, bbCreate)
        ca[0] = gKey
        ca[1] = PureCapiRt.c1(api[25], ct[6])
        let _kc: u64 = PureCapiRt.c6(api[57], b, pkcTy, pkcFn, unsafe { UnsafeRawBuffer.pointerToU64(ca.ptr) }, 2, empty)
        let st1: u64 = PureCapiRt.c3(api[34], b, c1, gReady)
        let _as: u64 = PureCapiRt.c2(api[68], st1, 4)
        let _os: u64 = PureCapiRt.c2(api[92], st1, 5)
        let _brc: u64 = PureCapiRt.c2(api[53], b, bbDone)
        let _ps: u64 = PureCapiRt.c2(api[3], b, bbSpin)
        let ld1: u64 = PureCapiRt.c4(api[33], b, ct[4], gReady, empty)
        let _a1: u64 = PureCapiRt.c2(api[68], ld1, 4)
        let _o1: u64 = PureCapiRt.c2(api[92], ld1, 4)
        let _brs: u64 = PureCapiRt.c4(api[54], b, PureCapiRt.c5(api[45], b, 33, ld1, c0, empty), bbDone, bbSpin)
        let _pd: u64 = PureCapiRt.c2(api[3], b, bbDone)
        let _rk: u64 = PureCapiRt.c2(api[55], b, PureCapiRt.c4(api[33], b, ct[5], gKey, empty))
        ekF
    }

    /// Emits `Atomic__load/store/fetchAdd/fetchSubtract/compareExchange` as either hardware `seq_cst`
    /// atomics (`demote == false`) or single-thread scalar loads/stores/add/sub/select (`demote == true`,
    /// `--whole-program` atomic demotion).
    private static fun initAtomicOps32(_ api: Span<u64>, _ ct: Span<u64>, demote: bool) {
        let empty: u64 = unsafe { UnsafeRawBuffer.pointerToU64("") }
        let b: u64 = ct[19]
        var ps: Span<u64> = Span<u64>(stack: 4)
        ps[0] = ct[6]
        let ldF: u64 = PureCapiRt.defineInternalFn(api, ct, "Atomic32__load", fty: PureCapiRt.c4(api[13], ct[4], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 1, 0))
        let ldV: u64 = PureCapiRt.c4(api[33], b, ct[4], PureCapiRt.c2(api[5], ldF, 0), empty)
        let _la: u64 = PureCapiRt.c2(api[68], ldV, 4)
        if !demote {
            let _lo: u64 = PureCapiRt.c2(api[92], ldV, 7)
        }
        let _rl: u64 = PureCapiRt.c2(api[55], b, ldV)
        ps[1] = ct[4]
        let stF: u64 = PureCapiRt.defineInternalFn(api, ct, "Atomic32__store", fty: PureCapiRt.c4(api[13], ct[0], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 2, 0))
        let stV: u64 = PureCapiRt.c3(api[34], b, PureCapiRt.c2(api[5], stF, 1), PureCapiRt.c2(api[5], stF, 0))
        let _sa: u64 = PureCapiRt.c2(api[68], stV, 4)
        if !demote {
            let _so: u64 = PureCapiRt.c2(api[92], stV, 7)
        }
        let _rs: u64 = PureCapiRt.c1(api[56], b)
        let rmwTy: u64 = PureCapiRt.c4(api[13], ct[4], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 2, 0)
        for k in 0..2 {
            let fnV: u64 = PureCapiRt.defineInternalFn(api, ct, k == 0 ? "Atomic32__fetchAdd" : "Atomic32__fetchSubtract", fty: rmwTy)
            if demote {
                let pArg: u64 = PureCapiRt.c2(api[5], fnV, 0)
                let oldV: u64 = PureCapiRt.c4(api[33], b, ct[4], pArg, empty)
                let nxtV: u64 = PureCapiRt.c4(k == 0 ? api[35] : api[36], b, oldV, PureCapiRt.c2(api[5], fnV, 1), empty)
                let _sw: u64 = PureCapiRt.c3(api[34], b, nxtV, pArg)
                let _rr: u64 = PureCapiRt.c2(api[55], b, oldV)
            } else {
                let oldV: u64 = PureCapiRt.c6(api[91], b, k == 0 ? 1 : 2, PureCapiRt.c2(api[5], fnV, 0), PureCapiRt.c2(api[5], fnV, 1), 7, 0)
                let _rr: u64 = PureCapiRt.c2(api[55], b, oldV)
            }
        }
        ps[2] = ct[4]
        let casF: u64 = PureCapiRt.defineInternalFn(api, ct, "Atomic32__compareExchange", fty: PureCapiRt.c4(api[13], ct[1], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 3, 0))
        if demote {
            let pArg: u64 = PureCapiRt.c2(api[5], casF, 0)
            let curV: u64 = PureCapiRt.c4(api[33], b, ct[4], pArg, empty)
            let eqV: u64 = PureCapiRt.c5(api[45], b, 32, curV, PureCapiRt.c2(api[5], casF, 1), empty)
            let selV: u64 = PureCapiRt.c5(api[61], b, eqV, PureCapiRt.c2(api[5], casF, 2), curV, empty)
            let _sw: u64 = PureCapiRt.c3(api[34], b, selV, pArg)
            let _rc: u64 = PureCapiRt.c2(api[55], b, eqV)
        } else {
            let pair: u64 = PureCapiRt.c7(api[93], b, PureCapiRt.c2(api[5], casF, 0), PureCapiRt.c2(api[5], casF, 1), PureCapiRt.c2(api[5], casF, 2), 7, 7, 0)
            let _rc: u64 = PureCapiRt.c2(api[55], b, PureCapiRt.c4(api[51], b, pair, 1, empty))
        }
    }

    private static fun initAtomicOps(_ api: Span<u64>, _ ct: Span<u64>, demote: bool) {
        let empty: u64 = unsafe { UnsafeRawBuffer.pointerToU64("") }
        let b: u64 = ct[19]
        var ps: Span<u64> = Span<u64>(stack: 4)
        ps[0] = ct[6]
        let ldF: u64 = PureCapiRt.defineInternalFn(api, ct, "Atomic__load", fty: PureCapiRt.c4(api[13], ct[5], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 1, 0))
        let ldV: u64 = PureCapiRt.c4(api[33], b, ct[5], PureCapiRt.c2(api[5], ldF, 0), empty)
        let _la: u64 = PureCapiRt.c2(api[68], ldV, 8)
        if !demote {
            let _lo: u64 = PureCapiRt.c2(api[92], ldV, 7)
        }
        let _rl: u64 = PureCapiRt.c2(api[55], b, ldV)
        ps[1] = ct[5]
        let stF: u64 = PureCapiRt.defineInternalFn(api, ct, "Atomic__store", fty: PureCapiRt.c4(api[13], ct[0], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 2, 0))
        let stV: u64 = PureCapiRt.c3(api[34], b, PureCapiRt.c2(api[5], stF, 1), PureCapiRt.c2(api[5], stF, 0))
        let _sa: u64 = PureCapiRt.c2(api[68], stV, 8)
        if !demote {
            let _so: u64 = PureCapiRt.c2(api[92], stV, 7)
        }
        let _rs: u64 = PureCapiRt.c1(api[56], b)
        let rmwTy: u64 = PureCapiRt.c4(api[13], ct[5], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 2, 0)
        for k in 0..2 {
            let fnV: u64 = PureCapiRt.defineInternalFn(api, ct, k == 0 ? "Atomic__fetchAdd" : "Atomic__fetchSubtract", fty: rmwTy)
            if demote {
                let pArg: u64 = PureCapiRt.c2(api[5], fnV, 0)
                let oldV: u64 = PureCapiRt.c4(api[33], b, ct[5], pArg, empty)
                let nxtV: u64 = PureCapiRt.c4(k == 0 ? api[35] : api[36], b, oldV, PureCapiRt.c2(api[5], fnV, 1), empty)
                let _sw: u64 = PureCapiRt.c3(api[34], b, nxtV, pArg)
                let _rr: u64 = PureCapiRt.c2(api[55], b, oldV)
            } else {
                let oldV: u64 = PureCapiRt.c6(api[91], b, k == 0 ? 1 : 2, PureCapiRt.c2(api[5], fnV, 0), PureCapiRt.c2(api[5], fnV, 1), 7, 0)
                let _rr: u64 = PureCapiRt.c2(api[55], b, oldV)
            }
        }
        ps[2] = ct[5]
        let casF: u64 = PureCapiRt.defineInternalFn(api, ct, "Atomic__compareExchange", fty: PureCapiRt.c4(api[13], ct[1], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 3, 0))
        if demote {
            let pArg: u64 = PureCapiRt.c2(api[5], casF, 0)
            let curV: u64 = PureCapiRt.c4(api[33], b, ct[5], pArg, empty)
            let eqV: u64 = PureCapiRt.c5(api[45], b, 32, curV, PureCapiRt.c2(api[5], casF, 1), empty)
            let selV: u64 = PureCapiRt.c5(api[61], b, eqV, PureCapiRt.c2(api[5], casF, 2), curV, empty)
            let _sw: u64 = PureCapiRt.c3(api[34], b, selV, pArg)
            let _rc: u64 = PureCapiRt.c2(api[55], b, eqV)
        } else {
            let pair: u64 = PureCapiRt.c7(api[93], b, PureCapiRt.c2(api[5], casF, 0), PureCapiRt.c2(api[5], casF, 1), PureCapiRt.c2(api[5], casF, 2), 7, 7, 0)
            let _rc: u64 = PureCapiRt.c2(api[55], b, PureCapiRt.c4(api[51], b, pair, 1, empty))
        }
        ps[0] = ct[6]
        ps[1] = ct[5]
        let alF: u64 = PureCapiRt.defineInternalFn(api, ct, "UnsafeRawBuffer__atomicLoad", fty: PureCapiRt.c4(api[13], ct[5], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 2, 0))
        var ca: Span<u64> = Span<u64>(stack: 2)
        ca[0] = PureCapiRt.c2(api[5], alF, 1)
        let alG: u64 = PureCapiRt.c6(api[50], b, ct[5], PureCapiRt.c2(api[5], alF, 0), unsafe { UnsafeRawBuffer.pointerToU64(ca.ptr) }, 1, empty)
        let alV: u64 = PureCapiRt.c4(api[33], b, ct[5], alG, empty)
        let _ala: u64 = PureCapiRt.c2(api[68], alV, 8)
        if !demote {
            let _alo: u64 = PureCapiRt.c2(api[92], alV, 2)
        }
        let _alr: u64 = PureCapiRt.c2(api[55], b, alV)
        ps[2] = ct[5]
        let asF: u64 = PureCapiRt.defineInternalFn(api, ct, "UnsafeRawBuffer__atomicStore", fty: PureCapiRt.c4(api[13], ct[0], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 3, 0))
        ca[0] = PureCapiRt.c2(api[5], asF, 1)
        let asG: u64 = PureCapiRt.c6(api[50], b, ct[5], PureCapiRt.c2(api[5], asF, 0), unsafe { UnsafeRawBuffer.pointerToU64(ca.ptr) }, 1, empty)
        let asV: u64 = PureCapiRt.c3(api[34], b, PureCapiRt.c2(api[5], asF, 2), asG)
        let _asa: u64 = PureCapiRt.c2(api[68], asV, 8)
        if !demote {
            let _aso: u64 = PureCapiRt.c2(api[92], asV, 2)
        }
        let _asr: u64 = PureCapiRt.c1(api[56], b)
    }

    private static fun initRawBufTls(_ api: Span<u64>, _ ct: Span<u64>) {
        let empty: u64 = unsafe { UnsafeRawBuffer.pointerToU64("") }
        let b: u64 = ct[19]
        var ps: Span<u64> = Span<u64>(stack: 4)
        var ca: Span<u64> = Span<u64>(stack: 4)
        // Lock-free atomic-once pthread_key TLS (works in BOTH multi-threaded AOT AND macOS ORC LLJIT, RT-40!).
        let gKey: u64 = PureCapiRt.makeInternalZeroGlobal(api, ct, ct[5], "__al_tls_key", align: 8)
        let gLock: u64 = PureCapiRt.makeInternalZeroGlobal(api, ct, ct[4], "__al_tls_lock", align: 4)
        let gReady: u64 = PureCapiRt.makeInternalZeroGlobal(api, ct, ct[4], "__al_tls_ready", align: 4)
        let ekF: u64 = PureCapiRt.initTlsEnsureKey(api, ct, gKey: gKey, gLock: gLock, gReady: gReady)
        let ekTy: u64 = PureCapiRt.c4(api[13], ct[5], 0, 0, 0)
        ps[0] = ct[5]
        let pgsTy: u64 = PureCapiRt.c4(api[13], ct[6], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 1, 0)
        let pgsFn: u64 = PureCapiRt.c3(api[10], ct[18], unsafe { UnsafeRawBuffer.pointerToU64("pthread_getspecific") }, pgsTy)
        ps[1] = ct[6]
        let pssTy: u64 = PureCapiRt.c4(api[13], ct[4], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 2, 0)
        let pssFn: u64 = PureCapiRt.c3(api[10], ct[18], unsafe { UnsafeRawBuffer.pointerToU64("pthread_setspecific") }, pssTy)
        let tgF: u64 = PureCapiRt.defineInternalFn(api, ct, "UnsafeRawBuffer__tlsGet", fty: ekTy)
        ca[0] = PureCapiRt.c6(api[57], b, ekTy, ekF, 0, 0, empty)
        let pv: u64 = PureCapiRt.c6(api[57], b, pgsTy, pgsFn, unsafe { UnsafeRawBuffer.pointerToU64(ca.ptr) }, 1, empty)
        let _rg: u64 = PureCapiRt.c2(api[55], b, PureCapiRt.c4(api[48], b, pv, ct[5], empty))
        let tsF: u64 = PureCapiRt.defineInternalFn(api, ct, "UnsafeRawBuffer__tlsSet", fty: PureCapiRt.c4(api[13], ct[0], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 1, 0))
        ca[0] = PureCapiRt.c6(api[57], b, ekTy, ekF, 0, 0, empty)
        ca[1] = PureCapiRt.c4(api[49], b, PureCapiRt.c2(api[5], tsF, 0), ct[6], empty)
        let _ss: u64 = PureCapiRt.c6(api[57], b, pssTy, pssFn, unsafe { UnsafeRawBuffer.pointerToU64(ca.ptr) }, 2, empty)
        let _rs: u64 = PureCapiRt.c1(api[56], b)
        let _keep: u64 = tgF
    }

    private static fun initRawBufAllocAndStride(_ api: Span<u64>, _ ct: Span<u64>, calTy: u64, calFn: u64, frTy: u64, frFn: u64) {
        let empty: u64 = unsafe { UnsafeRawBuffer.pointerToU64("") }
        var ps: Span<u64> = Span<u64>(stack: 4)
        var ca: Span<u64> = Span<u64>(stack: 4)
        // UnsafeRawBuffer__alloc(i64 bytes) -> i64 (calloc(bytes, 1) -> ptrtoint)
        ps[0] = ct[5]
        let af: u64 = PureCapiRt.defineInternalFn(api, ct, "UnsafeRawBuffer__alloc", fty: PureCapiRt.c4(api[13], ct[5], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 1, 0))
        ca[0] = PureCapiRt.c2(api[5], af, 0)
        ca[1] = PureCapiRt.c3(api[24], ct[5], 1, 0)
        let ap: u64 = PureCapiRt.c6(api[57], ct[19], calTy, calFn, unsafe { UnsafeRawBuffer.pointerToU64(ca.ptr) }, 2, empty)
        let _ra: u64 = PureCapiRt.c2(api[55], ct[19], PureCapiRt.c4(api[48], ct[19], ap, ct[5], empty))
        // UnsafeRawBuffer__realloc(i64 ptr, i64 bytes) -> i64
        ps[0] = ct[6]
        ps[1] = ct[5]
        let reaCTy: u64 = PureCapiRt.c4(api[13], ct[6], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 2, 0)
        let reaCFn: u64 = PureCapiRt.c3(api[10], ct[18], unsafe { UnsafeRawBuffer.pointerToU64("realloc") }, reaCTy)
        ps[0] = ct[5]
        let rf: u64 = PureCapiRt.defineInternalFn(api, ct, "UnsafeRawBuffer__realloc", fty: PureCapiRt.c4(api[13], ct[5], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 2, 0))
        ca[0] = PureCapiRt.c4(api[49], ct[19], PureCapiRt.c2(api[5], rf, 0), ct[6], empty)
        ca[1] = PureCapiRt.c2(api[5], rf, 1)
        let rp: u64 = PureCapiRt.c6(api[57], ct[19], reaCTy, reaCFn, unsafe { UnsafeRawBuffer.pointerToU64(ca.ptr) }, 2, empty)
        let _rr: u64 = PureCapiRt.c2(api[55], ct[19], PureCapiRt.c4(api[48], ct[19], rp, ct[5], empty))
        // UnsafeRawBuffer__free(i64 ptr) -> void
        let ff: u64 = PureCapiRt.defineInternalFn(api, ct, "UnsafeRawBuffer__free", fty: PureCapiRt.c4(api[13], ct[0], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 1, 0))
        ca[0] = PureCapiRt.c4(api[49], ct[19], PureCapiRt.c2(api[5], ff, 0), ct[6], empty)
        let _cf: u64 = PureCapiRt.c6(api[57], ct[19], frTy, frFn, unsafe { UnsafeRawBuffer.pointerToU64(ca.ptr) }, 1, empty)
        let _rv: u64 = PureCapiRt.c1(api[56], ct[19])
    }

    private static fun initRawBufFloatAndU16(_ api: Span<u64>, _ ct: Span<u64>) {
        let empty: u64 = unsafe { UnsafeRawBuffer.pointerToU64("") }
        var ps: Span<u64> = Span<u64>(stack: 4)
        var idxA: Span<u64> = Span<u64>(stack: 2)
        ps[0] = ct[6]
        ps[1] = ct[5]
        for k in 0..3 {
            let elemTy: u64 = k == 0 ? ct[3] : (k == 1 ? ct[24] : ct[25])
            let lNm: Str = k == 0 ? "UnsafeRawBuffer__load_u16" : (k == 1 ? "UnsafeRawBuffer__load_f32" : "UnsafeRawBuffer__load_f64")
            let sNm: Str = k == 0 ? "UnsafeRawBuffer__store_u16" : (k == 1 ? "UnsafeRawBuffer__store_f32" : "UnsafeRawBuffer__store_f64")
            let lf: u64 = PureCapiRt.defineInternalFn(api, ct, lNm, fty: PureCapiRt.c4(api[13], elemTy, unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 2, 0))
            idxA[0] = PureCapiRt.c2(api[5], lf, 1)
            let lep: u64 = PureCapiRt.c6(api[50], ct[19], elemTy, PureCapiRt.c2(api[5], lf, 0), unsafe { UnsafeRawBuffer.pointerToU64(idxA.ptr) }, 1, empty)
            let _r0: u64 = PureCapiRt.c2(api[55], ct[19], PureCapiRt.c4(api[33], ct[19], elemTy, lep, empty))

            ps[2] = elemTy
            let sf: u64 = PureCapiRt.defineInternalFn(api, ct, sNm, fty: PureCapiRt.c4(api[13], ct[0], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 3, 0))
            idxA[0] = PureCapiRt.c2(api[5], sf, 1)
            let sep: u64 = PureCapiRt.c6(api[50], ct[19], elemTy, PureCapiRt.c2(api[5], sf, 0), unsafe { UnsafeRawBuffer.pointerToU64(idxA.ptr) }, 1, empty)
            let _st: u64 = PureCapiRt.c3(api[34], ct[19], PureCapiRt.c2(api[5], sf, 2), sep)
            let _rv: u64 = PureCapiRt.c1(api[56], ct[19])
        }
    }

    private static fun initHeapBuf(_ api: Span<u64>, _ ct: Span<u64>, demoteAtomics: bool) {
        let empty: u64 = unsafe { UnsafeRawBuffer.pointerToU64("") }
        var ps: Span<u64> = Span<u64>(stack: 4)
        var ca: Span<u64> = Span<u64>(stack: 4)
        let trapTy: u64 = PureCapiRt.c4(api[13], ct[0], 0, 0, 0)
        let trapFn: u64 = PureCapiRt.c3(api[10], ct[18], unsafe { UnsafeRawBuffer.pointerToU64("llvm.trap") }, trapTy)
        let coldK: u64 = PureCapiRt.c2(api[7], unsafe { UnsafeRawBuffer.pointerToU64("cold") }, 4)
        let nrK: u64 = PureCapiRt.c2(api[7], unsafe { UnsafeRawBuffer.pointerToU64("noreturn") }, 8)
        let _tnw: u64 = PureCapiRt.c3(api[9], trapFn, 0xFFFF_FFFF, ct[16])
        if coldK != 0 {
            let _tcold: u64 = PureCapiRt.c3(api[9], trapFn, 0xFFFF_FFFF, PureCapiRt.c3(api[8], ct[17], coldK, 0))
        }
        if nrK != 0 {
            let _tnr: u64 = PureCapiRt.c3(api[9], trapFn, 0xFFFF_FFFF, PureCapiRt.c3(api[8], ct[17], nrK, 0))
        }
        let rbTrap: u64 = PureCapiRt.defineInternalFn(api, ct, "UnsafeRawBuffer__trap", fty: trapTy)
        let _tc0: u64 = PureCapiRt.c6(api[57], ct[19], trapTy, trapFn, 0, 0, empty)
        let _ur0: u64 = PureCapiRt.c1(api[72], ct[19])
        ps[0] = ct[5]
        ps[1] = ct[5]
        let calTy: u64 = PureCapiRt.c4(api[13], ct[6], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 2, 0)
        let calFn: u64 = PureCapiRt.c3(api[10], ct[18], unsafe { UnsafeRawBuffer.pointerToU64("calloc") }, calTy)
        let noAliasK: u64 = PureCapiRt.c2(api[7], unsafe { UnsafeRawBuffer.pointerToU64("noalias") }, 7)
        let _cnw: u64 = PureCapiRt.c3(api[9], calFn, 0xFFFF_FFFF, ct[16])
        if noAliasK != 0 {
            let _cna: u64 = PureCapiRt.c3(api[9], calFn, 0, PureCapiRt.c3(api[8], ct[17], noAliasK, 0))
        }
        ps[0] = ct[6]
        let frTy: u64 = PureCapiRt.c4(api[13], ct[0], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 1, 0)
        let frFn: u64 = PureCapiRt.c3(api[10], ct[18], unsafe { UnsafeRawBuffer.pointerToU64("free") }, frTy)
        let _fnw: u64 = PureCapiRt.c3(api[9], frFn, 0xFFFF_FFFF, ct[16])
        ps[0] = ct[5]
        let haTy: u64 = PureCapiRt.c4(api[13], ct[7], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 1, 0)
        for k in 0..3 {
            let nm: Str = k == 0 ? "HeapBuf__alloc" : (k == 1 ? "HeapBuf__alloc_u32" : "HeapBuf__alloc_u64")
            let sz: u64 = k == 0 ? 1 : (k == 1 ? 4 : 8)
            let hf: u64 = PureCapiRt.defineInternalFn(api, ct, nm, fty: haTy)
            let n: u64 = PureCapiRt.c2(api[5], hf, 0)
            ca[0] = n
            ca[1] = PureCapiRt.c3(api[24], ct[5], sz, 0)
            let ptrV: u64 = PureCapiRt.c6(api[57], ct[19], calTy, calFn, unsafe { UnsafeRawBuffer.pointerToU64(ca.ptr) }, 2, empty)
            let isZero: u64 = PureCapiRt.c5(api[45], ct[19], 32, n, PureCapiRt.c3(api[24], ct[5], 0, 0), empty)
            let isNN: u64 = PureCapiRt.c5(api[45], ct[19], 33, ptrV, PureCapiRt.c1(api[25], ct[6]), empty)
            PureCapiRt.emitTrapGuard(api, ct, fnVal: hf, condVal: PureCapiRt.c4(api[41], ct[19], isZero, isNN, empty), trapTy: trapTy, trapFn: trapFn)
            let s0: u64 = PureCapiRt.c5(api[52], ct[19], PureCapiRt.c1(api[26], ct[7]), ptrV, 0, empty)
            let _rk: u64 = PureCapiRt.c2(api[55], ct[19], PureCapiRt.c5(api[52], ct[19], s0, n, 1, empty))
        }
        PureCapiRt.initHeapMmap(api, ct, haTy: haTy, trapTy: trapTy, trapFn: trapFn)
        ps[0] = ct[7]
        let hfr: u64 = PureCapiRt.defineInternalFn(api, ct, "HeapBuf__free", fty: PureCapiRt.c4(api[13], ct[0], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 1, 0))
        ca[0] = PureCapiRt.c4(api[51], ct[19], PureCapiRt.c2(api[5], hfr, 0), 0, empty)
        let _cf: u64 = PureCapiRt.c6(api[57], ct[19], frTy, frFn, unsafe { UnsafeRawBuffer.pointerToU64(ca.ptr) }, 1, empty)
        let _rv: u64 = PureCapiRt.c1(api[56], ct[19])
        PureCapiRt.initRawBufAllocAndStride(api, ct, calTy: calTy, calFn: calFn, frTy: frTy, frFn: frFn)
        PureCapiRt.initRawBufFloatAndU16(api, ct)
        PureCapiRt.initRawBufTls(api, ct)
        PureCapiRt.initAtomicOps(api, ct, demote: demoteAtomics)
        PureCapiRt.initAtomicOps32(api, ct, demote: demoteAtomics)
        let _keep: u64 = rbTrap
    }

    private static fun initCallTrampolines(_ api: Span<u64>, _ ct: Span<u64>) {
        let empty: u64 = unsafe { UnsafeRawBuffer.pointerToU64("") }
        var wps: Span<u64> = Span<u64>(stack: 10)
        var tps: Span<u64> = Span<u64>(stack: 10)
        var cargs: Span<u64> = Span<u64>(stack: 10)
        var nm: Span<u8> = Span<u8>(stack: 24)
        let _cp: usize = PureFS.copyStr("UnsafeRawBuffer__call0", &nm, at: 0)
        for ar in 0..8 {
            nm[21] = (48 +% ar) as u8
            wps[0] = ct[6]
            for j in 0..ar {
                wps[j +% 1] = ct[5]
                tps[j] = ct[5]
            }
            let wty: u64 = PureCapiRt.c4(api[13], ct[5], unsafe { UnsafeRawBuffer.pointerToU64(wps.ptr) }, (ar +% 1) as u64, 0)
            let tty: u64 = PureCapiRt.c4(api[13], ct[5], ar > 0 ? unsafe { UnsafeRawBuffer.pointerToU64(tps.ptr) } : 0, ar as u64, 0)
            let wf: u64 = PureCapiRt.defineInternalFn(api, ct, nm.ptr, fty: wty)
            for j in 0..ar {
                cargs[j] = PureCapiRt.c2(api[5], wf, (j +% 1) as u64)
            }
            let rv: u64 = PureCapiRt.c6(api[57], ct[19], tty, PureCapiRt.c2(api[5], wf, 0), ar > 0 ? unsafe { UnsafeRawBuffer.pointerToU64(cargs.ptr) } : 0, ar as u64, empty)
            let _ret: u64 = PureCapiRt.c2(api[55], ct[19], rv)
        }
    }

    private static fun initConstantTimeSelects(_ api: Span<u64>, _ ct: Span<u64>, targetCode: u32) {
        let em: u64 = unsafe { UnsafeRawBuffer.pointerToU64("") }
        var ps: Span<u64> = Span<u64>(stack: 4)
        var ca: Span<u64> = Span<u64>(stack: 4)
        for k in 0..3 {
            let ty: u64 = k == 0 ? ct[2] : (k == 1 ? ct[4] : ct[5])
            let wty: u64 = k == 2 ? ct[5] : ct[4]
            let nm: Str = k == 0 ? "ConstantTime__select_u8" : (k == 1 ? "ConstantTime__select_u32" : "ConstantTime__select_u64")
            ps[0] = ct[1]
            ps[1] = ty
            ps[2] = ty
            let sf: u64 = PureCapiRt.defineInternalFn(api, ct, nm, fty: PureCapiRt.c4(api[13], ty, unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 3, 0))
            if targetCode == 2 {
                // WASM: branchless `select` instruction (no inline asm in WebAssembly MVP)
                let _rw: u64 = PureCapiRt.c2(api[55], ct[19], PureCapiRt.c5(api[61], ct[19], PureCapiRt.c2(api[5], sf, 0), PureCapiRt.c2(api[5], sf, 1), PureCapiRt.c2(api[5], sf, 2), em))
                continue
            }
            let cw: u64 = PureCapiRt.c4(api[46], ct[19], PureCapiRt.c2(api[5], sf, 0), wty, em)
            let av: u64 = k == 0 ? PureCapiRt.c4(api[46], ct[19], PureCapiRt.c2(api[5], sf, 1), wty, em) : PureCapiRt.c2(api[5], sf, 1)
            let bv: u64 = k == 0 ? PureCapiRt.c4(api[46], ct[19], PureCapiRt.c2(api[5], sf, 2), wty, em) : PureCapiRt.c2(api[5], sf, 2)
            ps[0] = wty
            ps[1] = wty
            ps[2] = wty
            let aTy: u64 = PureCapiRt.c4(api[13], wty, unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 3, 0)
            let asmS: Str = targetCode == 1 ? "test $1, $1\nmov $3, $0\ncmovne $2, $0" : "cmp $1, #0\ncsel $0, $2, $3, ne"
            let cselAsm: u64 = PureCapiRt.c5(api[90], aTy, unsafe { UnsafeRawBuffer.pointerToU64(asmS) }, unsafe { UnsafeRawBuffer.pointerToU64("=&r,r,r,r,~{cc}") }, 1, 0)
            ca[0] = cw
            ca[1] = av
            ca[2] = bv
            let selW: u64 = PureCapiRt.c6(api[57], ct[19], aTy, cselAsm, unsafe { UnsafeRawBuffer.pointerToU64(ca.ptr) }, 3, em)
            let _rs: u64 = PureCapiRt.c2(api[55], ct[19], k == 0 ? PureCapiRt.c4(api[47], ct[19], selW, ct[2], em) : selW)
        }
    }

    private static fun initConstantTime(_ api: Span<u64>, _ ct: Span<u64>, targetCode: u32) {
        let em: u64 = unsafe { UnsafeRawBuffer.pointerToU64("") }
        var ps: Span<u64> = Span<u64>(stack: 4)
        var ca: Span<u64> = Span<u64>(stack: 4)
        // ConstantTime__barrier(i32) -> i32 via opaque inline asm ("", "=r,0") on native targets
        ps[0] = ct[4]
        let bTy: u64 = PureCapiRt.c4(api[13], ct[4], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 1, 0)
        let bf: u64 = PureCapiRt.defineInternalFn(api, ct, "ConstantTime__barrier", fty: bTy)
        if targetCode == 2 {
            let _rbw: u64 = PureCapiRt.c2(api[55], ct[19], PureCapiRt.c2(api[5], bf, 0))
        } else {
            let barAsm: u64 = PureCapiRt.c5(api[90], bTy, em, unsafe { UnsafeRawBuffer.pointerToU64("=r,0") }, 1, 0)
            ca[0] = PureCapiRt.c2(api[5], bf, 0)
            let _rb: u64 = PureCapiRt.c2(api[55], ct[19], PureCapiRt.c6(api[57], ct[19], bTy, barAsm, unsafe { UnsafeRawBuffer.pointerToU64(ca.ptr) }, 1, em))
        }
        PureCapiRt.initConstantTimeSelects(api, ct, targetCode: targetCode)
        // Target-aware timing-safe / DIT / CSDB helpers
        let tsEnTy: u64 = PureCapiRt.c4(api[13], ct[5], 0, 0, 0)
        let tsEnFn: u64 = PureCapiRt.c3(api[10], ct[18], unsafe { UnsafeRawBuffer.pointerToU64("timingsafe_enable_if_supported") }, tsEnTy)
        ps[0] = ct[5]
        let tsRsTy: u64 = PureCapiRt.c4(api[13], ct[0], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 1, 0)
        let tsRsFn: u64 = PureCapiRt.c3(api[10], ct[18], unsafe { UnsafeRawBuffer.pointerToU64("timingsafe_restore_if_supported") }, tsRsTy)
        let vTy: u64 = PureCapiRt.c4(api[13], ct[0], 0, 0, 0)
        let csdbAsm: u64 = PureCapiRt.c5(api[90], vTy, unsafe { UnsafeRawBuffer.pointerToU64(targetCode == 1 ? "lfence" : "csdb") }, unsafe { UnsafeRawBuffer.pointerToU64("~{memory}") }, 1, 0)
        let ditAsm: u64 = PureCapiRt.c5(api[90], tsEnTy, unsafe { UnsafeRawBuffer.pointerToU64("mrs $0, s3_3_c4_c2_5") }, unsafe { UnsafeRawBuffer.pointerToU64("=r") }, 1, 0)
        for k in 0..2 {
            let _bt: u64 = PureCapiRt.defineInternalFn(api, ct, k == 0 ? "ConstantTime__begin_timing_safe" : "ConstantTime__beginTimingSafe", fty: tsEnTy)
            let _r0: u64 = PureCapiRt.c2(api[55], ct[19], targetCode == 0 ? PureCapiRt.c6(api[57], ct[19], tsEnTy, tsEnFn, 0, 0, em) : PureCapiRt.c3(api[24], ct[5], 0, 0))
            let etf: u64 = PureCapiRt.defineInternalFn(api, ct, k == 0 ? "ConstantTime__end_timing_safe" : "ConstantTime__endTimingSafe", fty: tsRsTy)
            if targetCode != 2 {
                let _cs: u64 = PureCapiRt.c6(api[57], ct[19], vTy, csdbAsm, 0, 0, em)
            }
            if targetCode == 0 {
                ca[0] = PureCapiRt.c2(api[5], etf, 0)
                let _rs: u64 = PureCapiRt.c6(api[57], ct[19], tsRsTy, tsRsFn, unsafe { UnsafeRawBuffer.pointerToU64(ca.ptr) }, 1, em)
            }
            let _r1: u64 = PureCapiRt.c1(api[56], ct[19])
            let _dt: u64 = PureCapiRt.defineInternalFn(api, ct, k == 0 ? "ConstantTime__is_dit_enabled" : "ConstantTime__isDITEnabled", fty: PureCapiRt.c4(api[13], ct[1], 0, 0, 0))
            if targetCode == 0 {
                let dr: u64 = PureCapiRt.c6(api[57], ct[19], tsEnTy, ditAsm, 0, 0, em)
                let dm: u64 = PureCapiRt.c4(api[40], ct[19], dr, PureCapiRt.c3(api[24], ct[5], 16_777_216, 0), em)
                let _r2: u64 = PureCapiRt.c2(api[55], ct[19], PureCapiRt.c5(api[45], ct[19], 33, dm, PureCapiRt.c3(api[24], ct[5], 0, 0), em))
            } else {
                let _r2f: u64 = PureCapiRt.c2(api[55], ct[19], PureCapiRt.c3(api[24], ct[1], 0, 0))
            }
        }
        ps[0] = ct[7]
        ps[1] = ct[5]
        let wf: u64 = PureCapiRt.defineInternalFn(api, ct, "ConstantTime__wipe_bytes", fty: PureCapiRt.c4(api[13], ct[0], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 2, 0))
        let sp: u64 = PureCapiRt.c2(api[5], wf, 0)
        let wp: u64 = PureCapiRt.c4(api[51], ct[19], sp, 0, em)
        let wc: u64 = PureCapiRt.c4(api[51], ct[19], sp, 1, em)
        let wBytes: u64 = PureCapiRt.c4(api[37], ct[19], wc, PureCapiRt.c2(api[5], wf, 1), em)
        // Use explicit volatile byte-store loop + compiler memory barrier (never eliminated by LLVM -O3 DSE!)
        let msCall: u64 = PureCapiRt.c5(api[60], ct[19], wp, PureCapiRt.c3(api[24], ct[2], 0, 0), wBytes, 1)
        let _msVol: u64 = PureCapiRt.c2(api[95], msCall, 1)
        if targetCode != 2 {
            ps[0] = ct[6]
            let wBarTy: u64 = PureCapiRt.c4(api[13], ct[0], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 1, 0)
            let wBarAsm: u64 = PureCapiRt.c5(api[90], wBarTy, em, unsafe { UnsafeRawBuffer.pointerToU64("r,~{memory}") }, 1, 0)
            ca[0] = wp
            let _wb: u64 = PureCapiRt.c6(api[57], ct[19], wBarTy, wBarAsm, unsafe { UnsafeRawBuffer.pointerToU64(ca.ptr) }, 1, em)
        }
        let _r3: u64 = PureCapiRt.c1(api[56], ct[19])
        // Legacy 1-arg wrapper for Span<u8> direct callers (restore ps[0] = ct[7] %al_span, RT-33 HIGH-2!)
        ps[0] = ct[7]
        ps[1] = ct[5]
        let w1f: u64 = PureCapiRt.defineInternalFn(api, ct, "ConstantTime__wipe", fty: PureCapiRt.c4(api[13], ct[0], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 1, 0))
        ca[0] = PureCapiRt.c2(api[5], w1f, 0)
        ca[1] = PureCapiRt.c3(api[24], ct[5], 1, 0)
        let _w1c: u64 = PureCapiRt.c6(api[57], ct[19], PureCapiRt.c4(api[13], ct[0], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 2, 0), wf, unsafe { UnsafeRawBuffer.pointerToU64(ca.ptr) }, 2, em)
        let _r4: u64 = PureCapiRt.c1(api[56], ct[19])
        // No-op callback helper for trailing empty `{}` closures passed to `() -> void` parameters.
        let _nf: u64 = PureCapiRt.defineInternalFn(api, ct, "__al_noop_fn", fty: PureCapiRt.c4(api[13], ct[0], 0, 0, 0))
        let _r5: u64 = PureCapiRt.c1(api[56], ct[19])
    }

    private static fun initSimd16ScanOps(_ api: Span<u64>, _ ct: Span<u64>) {
        let em: u64 = unsafe { UnsafeRawBuffer.pointerToU64("") }
        var ps: Span<u64> = Span<u64>(stack: 4)
        var ca: Span<u64> = Span<u64>(stack: 4)
        let v16: u64 = ct[26]
        // UnsafeRawBuffer__loadSIMD16(i64, i64) -> <16 x i8> (unaligned 16-byte SIMD load at byte offset)
        ps[0] = ct[5]
        ps[1] = ct[5]
        let rbLdFn: u64 = PureCapiRt.defineInternalFn(api, ct, "UnsafeRawBuffer__loadSIMD16", fty: PureCapiRt.c4(api[13], v16, unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 2, 0))
        let rbPtr: u64 = PureCapiRt.c4(api[49], ct[19], PureCapiRt.c2(api[5], rbLdFn, 0), ct[6], em)
        ca[0] = PureCapiRt.c2(api[5], rbLdFn, 1)
        let rbGep: u64 = PureCapiRt.c6(api[50], ct[19], ct[2], rbPtr, unsafe { UnsafeRawBuffer.pointerToU64(ca.ptr) }, 1, em)
        let rbLdV: u64 = PureCapiRt.c4(api[33], ct[19], v16, rbGep, em)
        let _rbal: u64 = PureCapiRt.c2(api[68], rbLdV, 1)
        let _rbret: u64 = PureCapiRt.c2(api[55], ct[19], rbLdV)
        // Simd16__movemask(<16 x i8>) -> i32 (bitmask of lane MSBs)
        ps[0] = v16
        let mmFn: u64 = PureCapiRt.defineInternalFn(api, ct, "Simd16__movemask", fty: PureCapiRt.c4(api[13], ct[4], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 1, 0))
        let mmMsb: u64 = PureCapiRt.c5(api[45], ct[19], 40, PureCapiRt.c2(api[5], mmFn, 0), PureCapiRt.c1(api[25], v16), em)
        let mmBits: u64 = PureCapiRt.c4(api[76], ct[19], mmMsb, ct[3], em)
        let _rmm: u64 = PureCapiRt.c2(api[55], ct[19], PureCapiRt.c4(api[46], ct[19], mmBits, ct[4], em))
        // Simd16__min(<16 x i8>, <16 x i8>) -> <16 x i8> (unsigned lane-wise min)
        ps[0] = v16
        ps[1] = v16
        let mnFn: u64 = PureCapiRt.defineInternalFn(api, ct, "Simd16__min", fty: PureCapiRt.c4(api[13], v16, unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 2, 0))
        let mnA: u64 = PureCapiRt.c2(api[5], mnFn, 0)
        let mnB: u64 = PureCapiRt.c2(api[5], mnFn, 1)
        let mnCmp: u64 = PureCapiRt.c5(api[45], ct[19], 36, mnA, mnB, em)
        let _rmn: u64 = PureCapiRt.c2(api[55], ct[19], PureCapiRt.c5(api[61], ct[19], mnCmp, mnA, mnB, em))
    }

    private static fun initSimd16AndBits(_ api: Span<u64>, _ ct: Span<u64>) {
        let em: u64 = unsafe { UnsafeRawBuffer.pointerToU64("") }
        var ps: Span<u64> = Span<u64>(stack: 4)
        var ca: Span<u64> = Span<u64>(stack: 4)
        let v16: u64 = ct[26]
        let trapTy: u64 = PureCapiRt.c4(api[13], ct[0], 0, 0, 0)
        let trapFn: u64 = PureCapiRt.c2(api[11], ct[18], unsafe { UnsafeRawBuffer.pointerToU64("llvm.trap") })
        // Bits__trailingZeros32(i32) -> i32 via @llvm.cttz.i32(x, i1 false)
        ps[0] = ct[4]
        ps[1] = ct[1]
        let cttzTy: u64 = PureCapiRt.c4(api[13], ct[4], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 2, 0)
        let cttzFn: u64 = PureCapiRt.c3(api[10], ct[18], unsafe { UnsafeRawBuffer.pointerToU64("llvm.cttz.i32") }, cttzTy)
        let tzFn: u64 = PureCapiRt.defineInternalFn(api, ct, "Bits__trailingZeros32", fty: PureCapiRt.c4(api[13], ct[4], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 1, 0))
        ca[0] = PureCapiRt.c2(api[5], tzFn, 0)
        ca[1] = PureCapiRt.c3(api[24], ct[1], 0, 0)
        let _rtz: u64 = PureCapiRt.c2(api[55], ct[19], PureCapiRt.c6(api[57], ct[19], cttzTy, cttzFn, unsafe { UnsafeRawBuffer.pointerToU64(ca.ptr) }, 2, em))
        // Math__sqrt32(float) -> float via @llvm.sqrt.f32
        ps[0] = ct[24]
        let f32Ty: u64 = PureCapiRt.c4(api[13], ct[24], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 1, 0)
        let sqI: u64 = PureCapiRt.c3(api[10], ct[18], unsafe { UnsafeRawBuffer.pointerToU64("llvm.sqrt.f32") }, f32Ty)
        let sqF: u64 = PureCapiRt.defineInternalFn(api, ct, "Math__sqrt32", fty: f32Ty)
        ca[0] = PureCapiRt.c2(api[5], sqF, 0)
        let _rsq: u64 = PureCapiRt.c2(api[55], ct[19], PureCapiRt.c6(api[57], ct[19], f32Ty, sqI, unsafe { UnsafeRawBuffer.pointerToU64(ca.ptr) }, 1, em))
        // Simd16__splat(i8) -> <16 x i8>
        ps[0] = ct[2]
        let spFn: u64 = PureCapiRt.defineInternalFn(api, ct, "Simd16__splat", fty: PureCapiRt.c4(api[13], v16, unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 1, 0))
        var vec: u64 = PureCapiRt.c1(api[26], v16)
        let sv: u64 = PureCapiRt.c2(api[5], spFn, 0)
        for i in 0..16 {
            vec = PureCapiRt.c5(api[74], ct[19], vec, sv, PureCapiRt.c3(api[24], ct[4], i as u64, 0), em)
        }
        let _rsp: u64 = PureCapiRt.c2(api[55], ct[19], vec)
        // Simd16__load(%al_span, i64) -> <16 x i8> with overflow-safe bounds check (`idx <= count && count - idx >= 16`) (RT-27 HIGH-3)
        ps[0] = ct[7]
        ps[1] = ct[5]
        let ldFn: u64 = PureCapiRt.defineInternalFn(api, ct, "Simd16__load", fty: PureCapiRt.c4(api[13], v16, unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 2, 0))
        let spArg: u64 = PureCapiRt.c2(api[5], ldFn, 0)
        let idxArg: u64 = PureCapiRt.c2(api[5], ldFn, 1)
        let cntVal: u64 = PureCapiRt.c4(api[51], ct[19], spArg, 1, em)
        let inRng: u64 = PureCapiRt.c5(api[45], ct[19], 37, idxArg, cntVal, em)
        let rem: u64 = PureCapiRt.c4(api[36], ct[19], cntVal, idxArg, em)
        let has16: u64 = PureCapiRt.c5(api[45], ct[19], 35, rem, PureCapiRt.c3(api[24], ct[5], 16, 0), em)
        PureCapiRt.emitTrapGuard(api, ct, fnVal: ldFn, condVal: PureCapiRt.c4(api[40], ct[19], inRng, has16, em), trapTy: trapTy, trapFn: trapFn)
        let baseP: u64 = PureCapiRt.c4(api[51], ct[19], spArg, 0, em)
        ca[0] = idxArg
        let gepP: u64 = PureCapiRt.c6(api[50], ct[19], ct[2], baseP, unsafe { UnsafeRawBuffer.pointerToU64(ca.ptr) }, 1, em)
        let ldV: u64 = PureCapiRt.c4(api[33], ct[19], v16, gepP, em)
        let _al: u64 = PureCapiRt.c2(api[68], ldV, 1)
        let _rld: u64 = PureCapiRt.c2(api[55], ct[19], ldV)
        PureCapiRt.initSimd16ScanOps(api, ct)
        // Simd16__eq_mask(<16 x i8>, <16 x i8>) -> <16 x i8>
        ps[0] = v16
        ps[1] = v16
        let eqFn: u64 = PureCapiRt.defineInternalFn(api, ct, "Simd16__eq_mask", fty: PureCapiRt.c4(api[13], v16, unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 2, 0))
        let cmpV: u64 = PureCapiRt.c5(api[45], ct[19], 32, PureCapiRt.c2(api[5], eqFn, 0), PureCapiRt.c2(api[5], eqFn, 1), em)
        let _req: u64 = PureCapiRt.c2(api[55], ct[19], PureCapiRt.c4(api[67], ct[19], cmpV, v16, em))
        // Simd16__any_nonzero(<16 x i8>) -> i1 & Simd16__all_zero(<16 x i8>) -> i1
        ps[0] = v16
        for k in 0..2 {
            let fnV: u64 = PureCapiRt.defineInternalFn(api, ct, k == 0 ? "Simd16__any_nonzero" : "Simd16__all_zero", fty: PureCapiRt.c4(api[13], ct[1], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 1, 0))
            let bc: u64 = PureCapiRt.c4(api[76], ct[19], PureCapiRt.c2(api[5], fnV, 0), ct[23], em)
            let _ra: u64 = PureCapiRt.c2(api[55], ct[19], PureCapiRt.c5(api[45], ct[19], k == 0 ? 33 : 32, bc, PureCapiRt.c3(api[24], ct[23], 0, 0), em))
        }
    }

    /// Initializes all LLVM types, globals, and internal runtime helper functions in `modVal`.
    /// `shardMode`: bits 0..1 = shard kind (`0` monolithic, `1` shard 0, `2` shard >0),
    /// bits 4..5 = targetCode (`0` arm64, `1` x86_64, `2` wasm32), bit 6 = `--whole-program` atomic demotion,
    /// bit 7 = `--split-secrets-dmp` 32+32-bit volatile half-load/store lowering.
    pub static fun initModule(_ api: Span<u64>, ctx: u64, modVal: u64, shardMode: u32, ct: inout Span<u64>) {
        PureCapiRt.initBaseTypes(api, ctx: ctx, modVal: modVal, shardMode: shardMode & 3, &ct)
        PureCapiRt.initRawBufCore(api, ct)
        PureCapiRt.initRawBufExt(api, ct, splitDmp: (shardMode & 128) != 0)
        PureCapiRt.initHeapBuf(api, ct, demoteAtomics: (shardMode & 64) != 0)
        PureCapiRt.initCallTrampolines(api, ct)
        PureCapiRt.initConstantTime(api, ct, targetCode: (shardMode >> 4) & 3)
        PureCapiRt.initSimd16AndBits(api, ct)
        PureCapiSimd.initSimd4(api, ct)
        PureCapiSimd2.initSimd2AndAes(api, ct)
    }

    private static fun makeConstStrGlobal(_ api: Span<u64>, _ ct: Span<u64>, _ name: Str, _ text: Str, length: u64) -> u64 {
        let g: u64 = PureCapiRt.c3(api[27], ct[18], PureCapiRt.c2(api[23], ct[2], length +% 1), unsafe { UnsafeRawBuffer.pointerToU64(name) })
        let _l: u64 = PureCapiRt.c2(api[6], g, 9)
        let _c: u64 = PureCapiRt.c2(api[29], g, 1)
        let _i: u64 = PureCapiRt.c2(api[28], g, PureCapiRt.c4(api[30], ct[17], unsafe { UnsafeRawBuffer.pointerToU64(text) }, length, 0))
        g
    }

    /// Writes `__al_test_<id>\0` into `out[0...]`.
    pub static fun formatTestName(testId: u32, out: inout Span<u8>) {
        out[0] = 95
        out[1] = 95
        out[2] = 97
        out[3] = 108
        out[4] = 95
        out[5] = 116
        out[6] = 101
        out[7] = 115
        out[8] = 116
        out[9] = 95
        var rev: Span<u8> = Span<u8>(stack: 16)
        var v: u32 = testId
        var n: usize = 0
        if v == 0 {
            rev[0] = 48
            n = 1
        }
        for v > 0 && n < 12 limit 12 {
            let q: u32 = v / 10
            rev[n] = (48 +% (v -% q *% 10)) as u8
            v = q
            n = n +% 1
        }
        for i in 0..n {
            out[10 +% i] = rev[n -% 1 -% i]
        }
        out[10 +% n] = 0
    }

    /// Emits a synthetic test runner (`entryName` = `"main"` or `"__al_jit_entry"`) calling `@__al_test_0..totalTests-1`.
    pub static fun emitTestMain(_ api: Span<u64>, _ ct: Span<u64>, totalTests: u32, _ entryName: Str) {
        if PureCapiRt.c2(api[11], ct[18], unsafe { UnsafeRawBuffer.pointerToU64(entryName) }) != 0 {
            return
        }
        let empty: u64 = unsafe { UnsafeRawBuffer.pointerToU64("") }
        var ps: Span<u64> = Span<u64>(stack: 4)
        ps[0] = ct[6]
        let pfTy: u64 = PureCapiRt.c4(api[13], ct[4], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 1, 1)
        let pfFn: u64 = PureCapiRt.c3(api[10], ct[18], unsafe { UnsafeRawBuffer.pointerToU64("printf") }, pfTy)
        let mFn: u64 = PureCapiRt.c3(api[10], ct[18], unsafe { UnsafeRawBuffer.pointerToU64(entryName) }, PureCapiRt.c4(api[13], ct[4], 0, 0, 0))
        let _p: u64 = PureCapiRt.c2(api[3], ct[19], PureCapiRt.c3(api[4], ct[17], mFn, unsafe { UnsafeRawBuffer.pointerToU64("entry") }))
        let gp: u64 = PureCapiRt.makeConstStrGlobal(api, ct, ".al_tp", "[PASS] test #%d\n", length: 16)
        let gf: u64 = PureCapiRt.makeConstStrGlobal(api, ct, ".al_tf", "[FAIL] test #%d\n", length: 16)
        let gs: u64 = PureCapiRt.makeConstStrGlobal(api, ct, ".al_ts", "al-pure-tests: %d/%d\n", length: 21)
        var pass: u64 = PureCapiRt.c3(api[24], ct[4], 0, 0)
        var tname: Span<u8> = Span<u8>(stack: 32)
        for t in 0..(totalTests as usize) {
            PureCapiRt.formatTestName(testId: t as u32, &tname)
            let tfn: u64 = PureCapiRt.c2(api[11], ct[18], unsafe { UnsafeRawBuffer.pointerToU64(tname.ptr) })
            if tfn == 0 {
                continue
            }
            let ok: u64 = PureCapiRt.c6(api[57], ct[19], PureCapiRt.c1(api[12], tfn), tfn, 0, 0, empty)
            pass = PureCapiRt.c4(api[35], ct[19], pass, PureCapiRt.c4(api[46], ct[19], ok, ct[4], empty), empty)
            ps[0] = PureCapiRt.c5(api[61], ct[19], ok, gp, gf, empty)
            ps[1] = PureCapiRt.c3(api[24], ct[4], t as u64, 0)
            let _pr: u64 = PureCapiRt.c6(api[57], ct[19], pfTy, pfFn, unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 2, empty)
        }
        ps[0] = gs
        ps[1] = pass
        ps[2] = PureCapiRt.c3(api[24], ct[4], totalTests as u64, 0)
        let _ps: u64 = PureCapiRt.c6(api[57], ct[19], pfTy, pfFn, unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 3, empty)
        let allOk: u64 = PureCapiRt.c5(api[45], ct[19], 32, pass, PureCapiRt.c3(api[24], ct[4], totalTests as u64, 0), empty)
        let _ret: u64 = PureCapiRt.c2(api[55], ct[19], PureCapiRt.c5(api[61], ct[19], allOk, PureCapiRt.c3(api[24], ct[4], 0, 0), PureCapiRt.c3(api[24], ct[4], 1, 0), empty))
    }
}
