/// 100% Pure-`al` Zero-Text `libLLVM.dylib` C-API Table, Runtime Helpers & Test Runner (SH24).
///
/// Loads all 64 `LLVM*` C-API symbols once via `dlsym` into `api: Span<u64>`, builds the
/// module types (`%al_span`, `%al_obj`, `%LlvmTy`, `%LlvmOp`, `%LlvmVal`), defines internal
/// `UnsafeRawBuffer__*` / `HeapBuf__*` helpers, and builds the synthetic `@main` test runner directly
/// via `LLVMBuild*` — ZERO `.ll` text, ZERO C headers, ZERO Swift.
mod compiler.driver.al_pure_capi_rt_core

use compiler.driver.al_pure_capi_simd
use compiler.driver.al_pure_capi_simd2
use compiler.driver.al_pure_fs

native fun dlsym(_ handle: Str, _ symbol: Str) -> Str

/// Pure-`al` LLVM C-API symbol loader, module type/runtime initializer, and test-main emitter.
pub struct PureCapiRtCore {
    pub static fun sym(_ lib: Str, _ name: Str) -> u64 {
        (dlsym(lib, name)) as u64
    }

    pub static fun loadPart1(_ lib: Str, api: inout Span<u64>) {
        api[0] = PureCapiRtCore.sym(lib, "LLVMModuleCreateWithNameInContext")
        api[1] = PureCapiRtCore.sym(lib, "LLVMCreateBuilderInContext")
        api[2] = PureCapiRtCore.sym(lib, "LLVMDisposeBuilder")
        api[3] = PureCapiRtCore.sym(lib, "LLVMPositionBuilderAtEnd")
        api[4] = PureCapiRtCore.sym(lib, "LLVMAppendBasicBlockInContext")
        api[5] = PureCapiRtCore.sym(lib, "LLVMGetParam")
        api[6] = PureCapiRtCore.sym(lib, "LLVMSetLinkage")
        api[7] = PureCapiRtCore.sym(lib, "LLVMGetEnumAttributeKindForName")
        api[8] = PureCapiRtCore.sym(lib, "LLVMCreateEnumAttribute")
        api[9] = PureCapiRtCore.sym(lib, "LLVMAddAttributeAtIndex")
        api[10] = PureCapiRtCore.sym(lib, "LLVMAddFunction")
        api[11] = PureCapiRtCore.sym(lib, "LLVMGetNamedFunction")
        api[12] = PureCapiRtCore.sym(lib, "LLVMGlobalGetValueType")
        api[13] = PureCapiRtCore.sym(lib, "LLVMFunctionType")
        api[14] = PureCapiRtCore.sym(lib, "LLVMVoidTypeInContext")
        api[15] = PureCapiRtCore.sym(lib, "LLVMInt1TypeInContext")
        api[16] = PureCapiRtCore.sym(lib, "LLVMInt8TypeInContext")
        api[17] = PureCapiRtCore.sym(lib, "LLVMInt16TypeInContext")
        api[18] = PureCapiRtCore.sym(lib, "LLVMInt32TypeInContext")
        api[19] = PureCapiRtCore.sym(lib, "LLVMInt64TypeInContext")
        api[20] = PureCapiRtCore.sym(lib, "LLVMPointerTypeInContext")
        api[21] = PureCapiRtCore.sym(lib, "LLVMStructCreateNamed")
        api[22] = PureCapiRtCore.sym(lib, "LLVMStructSetBody")
        api[23] = PureCapiRtCore.sym(lib, "LLVMArrayType2")
        api[24] = PureCapiRtCore.sym(lib, "LLVMConstInt")
        api[25] = PureCapiRtCore.sym(lib, "LLVMConstNull")
        api[26] = PureCapiRtCore.sym(lib, "LLVMGetUndef")
        api[27] = PureCapiRtCore.sym(lib, "LLVMAddGlobal")
        api[28] = PureCapiRtCore.sym(lib, "LLVMSetInitializer")
        api[29] = PureCapiRtCore.sym(lib, "LLVMSetGlobalConstant")
        api[30] = PureCapiRtCore.sym(lib, "LLVMConstStringInContext2")
        if api[30] == 0 {
            api[30] = PureCapiRtCore.sym(lib, "LLVMConstStringInContext")
        }
        api[31] = PureCapiRtCore.sym(lib, "LLVMBuildAlloca")
    }

    private static fun loadPart2Tail(_ lib: Str, api: inout Span<u64>) {
        api[104] = PureCapiRtCore.sym(lib, "LLVMDeleteFunction")
        api[105] = PureCapiRtCore.sym(lib, "LLVMGetLinkage")
        api[106] = PureCapiRtCore.sym(lib, "LLVMIsDeclaration")
        api[107] = PureCapiRtCore.sym(lib, "LLVMIsAConstantInt")
        api[108] = PureCapiRtCore.sym(lib, "LLVMConstIntGetSExtValue")
        api[109] = PureCapiRtCore.sym(lib, "LLVMSetMetadata")
        api[110] = PureCapiRtCore.sym(lib, "LLVMGetMDKindIDInContext")
        api[111] = PureCapiRtCore.sym(lib, "LLVMMDStringInContext2")
        api[112] = PureCapiRtCore.sym(lib, "LLVMMDNodeInContext2")
        api[113] = PureCapiRtCore.sym(lib, "LLVMValueAsMetadata")
        api[114] = PureCapiRtCore.sym(lib, "LLVMMetadataAsValue")
        api[115] = PureCapiRtCore.sym(lib, "LLVMBuildNUWAdd")
        api[116] = PureCapiRtCore.sym(lib, "LLVMCreateStringAttribute")
        api[117] = PureCapiRtCore.sym(lib, "LLVMSetFunctionCallConv")
        api[118] = PureCapiRtCore.sym(lib, "LLVMSetInstructionCallConv")
        api[119] = PureCapiRtCore.sym(lib, "LLVMBuildNSWAdd")
        if api.count >= 121 {
            api[120] = PureCapiRtCore.sym(lib, "LLVMHalfTypeInContext")
        }
    }

    pub static fun loadPart2(_ lib: Str, api: inout Span<u64>) {
        api[32] = PureCapiRtCore.sym(lib, "LLVMBuildArrayAlloca")
        api[33] = PureCapiRtCore.sym(lib, "LLVMBuildLoad2")
        api[34] = PureCapiRtCore.sym(lib, "LLVMBuildStore")
        api[35] = PureCapiRtCore.sym(lib, "LLVMBuildAdd")
        api[36] = PureCapiRtCore.sym(lib, "LLVMBuildSub")
        api[37] = PureCapiRtCore.sym(lib, "LLVMBuildMul")
        api[38] = PureCapiRtCore.sym(lib, "LLVMBuildUDiv")
        api[39] = PureCapiRtCore.sym(lib, "LLVMBuildURem")
        api[40] = PureCapiRtCore.sym(lib, "LLVMBuildAnd")
        api[41] = PureCapiRtCore.sym(lib, "LLVMBuildOr")
        api[42] = PureCapiRtCore.sym(lib, "LLVMBuildXor")
        api[43] = PureCapiRtCore.sym(lib, "LLVMBuildShl")
        api[44] = PureCapiRtCore.sym(lib, "LLVMBuildLShr")
        api[45] = PureCapiRtCore.sym(lib, "LLVMBuildICmp")
        api[46] = PureCapiRtCore.sym(lib, "LLVMBuildZExt")
        api[47] = PureCapiRtCore.sym(lib, "LLVMBuildTrunc")
        api[48] = PureCapiRtCore.sym(lib, "LLVMBuildPtrToInt")
        api[49] = PureCapiRtCore.sym(lib, "LLVMBuildIntToPtr")
        api[50] = PureCapiRtCore.sym(lib, "LLVMBuildInBoundsGEP2")
        api[51] = PureCapiRtCore.sym(lib, "LLVMBuildExtractValue")
        api[52] = PureCapiRtCore.sym(lib, "LLVMBuildInsertValue")
        api[53] = PureCapiRtCore.sym(lib, "LLVMBuildBr")
        api[54] = PureCapiRtCore.sym(lib, "LLVMBuildCondBr")
        api[55] = PureCapiRtCore.sym(lib, "LLVMBuildRet")
        api[56] = PureCapiRtCore.sym(lib, "LLVMBuildRetVoid")
        api[57] = PureCapiRtCore.sym(lib, "LLVMBuildCall2")
        api[58] = PureCapiRtCore.sym(lib, "LLVMBuildPhi")
        api[59] = PureCapiRtCore.sym(lib, "LLVMAddIncoming")
        api[60] = PureCapiRtCore.sym(lib, "LLVMBuildMemSet")
        api[61] = PureCapiRtCore.sym(lib, "LLVMBuildSelect")
        api[62] = PureCapiRtCore.sym(lib, "LLVMVerifyModule")
        api[63] = PureCapiRtCore.sym(lib, "LLVMDisposeMessage")
        api[64] = PureCapiRtCore.sym(lib, "LLVMBuildSDiv")
        api[65] = PureCapiRtCore.sym(lib, "LLVMBuildSRem")
        api[66] = PureCapiRtCore.sym(lib, "LLVMBuildAShr")
        api[67] = PureCapiRtCore.sym(lib, "LLVMBuildSExt")
        api[68] = PureCapiRtCore.sym(lib, "LLVMSetAlignment")
        api[69] = PureCapiRtCore.sym(lib, "LLVMInt128TypeInContext")
        api[70] = PureCapiRtCore.sym(lib, "LLVMFloatTypeInContext")
        api[71] = PureCapiRtCore.sym(lib, "LLVMDoubleTypeInContext")
        api[72] = PureCapiRtCore.sym(lib, "LLVMBuildUnreachable")
        api[73] = PureCapiRtCore.sym(lib, "LLVMVectorType")
        api[74] = PureCapiRtCore.sym(lib, "LLVMBuildInsertElement")
        api[75] = PureCapiRtCore.sym(lib, "LLVMBuildExtractElement")
        api[76] = PureCapiRtCore.sym(lib, "LLVMBuildBitCast")
        api[77] = PureCapiRtCore.sym(lib, "LLVMConstRealOfStringAndSize")
        api[78] = PureCapiRtCore.sym(lib, "LLVMBuildFAdd")
        api[79] = PureCapiRtCore.sym(lib, "LLVMBuildFSub")
        api[80] = PureCapiRtCore.sym(lib, "LLVMBuildFMul")
        api[81] = PureCapiRtCore.sym(lib, "LLVMBuildFDiv")
        api[82] = PureCapiRtCore.sym(lib, "LLVMBuildFRem")
        api[83] = PureCapiRtCore.sym(lib, "LLVMBuildFCmp")
        api[84] = PureCapiRtCore.sym(lib, "LLVMBuildFPExt")
        api[85] = PureCapiRtCore.sym(lib, "LLVMBuildFPTrunc")
        api[86] = PureCapiRtCore.sym(lib, "LLVMBuildFPToSI")
        api[87] = PureCapiRtCore.sym(lib, "LLVMBuildFPToUI")
        api[88] = PureCapiRtCore.sym(lib, "LLVMBuildSIToFP")
        api[89] = PureCapiRtCore.sym(lib, "LLVMBuildUIToFP")
        api[90] = PureCapiRtCore.sym(lib, "LLVMConstInlineAsm")
        api[91] = PureCapiRtCore.sym(lib, "LLVMBuildAtomicRMW")
        api[92] = PureCapiRtCore.sym(lib, "LLVMSetOrdering")
        api[93] = PureCapiRtCore.sym(lib, "LLVMBuildAtomicCmpXchg")
        api[94] = PureCapiRtCore.sym(lib, "LLVMCountBasicBlocks")
        api[95] = PureCapiRtCore.sym(lib, "LLVMSetVolatile")
        api[96] = PureCapiRtCore.sym(lib, "LLVMGetFirstInstruction")
        api[97] = PureCapiRtCore.sym(lib, "LLVMPositionBuilderBefore")
        api[98] = PureCapiRtCore.sym(lib, "LLVMGetInsertBlock")
        api[99] = PureCapiRtCore.sym(lib, "LLVMGetFirstBasicBlock")
        api[100] = PureCapiRtCore.sym(lib, "LLVMStructTypeInContext")
        api[101] = PureCapiRtCore.sym(lib, "LLVMGetFirstFunction")
        api[102] = PureCapiRtCore.sym(lib, "LLVMGetNextFunction")
        api[103] = PureCapiRtCore.sym(lib, "LLVMGetFirstUse")
        PureCapiRtCore.loadPart2Tail(lib, &api)
    }

    /// Loads all 116 LLVM C-API symbols from `lib` into `api[0..116]`. Returns `false` if any is missing.
    pub static fun loadApi(_ lib: Str, api: inout Span<u64>) -> bool {
        PureCapiRtCore.loadPart1(lib, &api)
        PureCapiRtCore.loadPart2(lib, &api)
        for i in 0..116 {
            if api[i] == 0 {
                PureFS.printStr("al-pure-llvm: missing LLVM C-API slot #")
                PureFS.printU32(i as u32)
                PureFS.printStr("\n")
                return false
            }
        }
        true
    }

    pub static fun c1(_ fnAddr: u64, _ a: u64) -> u64 {
        unsafe { UnsafeRawBuffer.call1(fnAddr as Str, a) }
    }
    pub static fun c2(_ fnAddr: u64, _ a: u64, _ b: u64) -> u64 {
        unsafe { UnsafeRawBuffer.call2(fnAddr as Str, a, b) }
    }
    pub static fun c3(_ fnAddr: u64, _ a: u64, _ b: u64, _ c: u64) -> u64 {
        unsafe { UnsafeRawBuffer.call3(fnAddr as Str, a, b, c) }
    }
    pub static fun c4(_ fnAddr: u64, _ a: u64, _ b: u64, _ c: u64, _ d: u64) -> u64 {
        unsafe { UnsafeRawBuffer.call4(fnAddr as Str, a, b, c, d) }
    }
    pub static fun c5(_ fnAddr: u64, _ a: u64, _ b: u64, _ c: u64, _ d: u64, _ e: u64) -> u64 {
        unsafe { UnsafeRawBuffer.call5(fnAddr as Str, a, b, c, d, e) }
    }
    pub static fun c6(_ fnAddr: u64, _ a: u64, _ b: u64, _ c: u64, _ d: u64, _ e: u64, _ g: u64) -> u64 {
        unsafe { UnsafeRawBuffer.call6(fnAddr as Str, a, b, c, d, e, g) }
    }
    pub static fun c7(_ fnAddr: u64, _ a: u64, _ b: u64, _ c: u64, _ d: u64, _ e: u64, _ g: u64, _ h: u64) -> u64 {
        unsafe { UnsafeRawBuffer.call7(fnAddr as Str, a, b, c, d, e, g, h) }
    }

    pub static fun defineInternalFn(_ api: Span<u64>, _ ct: Span<u64>, _ name: Str, fty: u64) -> u64 {
        let fnVal: u64 = PureCapiRtCore.c3(api[10], ct[18], name as u64, fty)
        let _l: u64 = PureCapiRtCore.c2(api[6], fnVal, 8)
        let _a: u64 = PureCapiRtCore.c3(api[9], fnVal, 0xFFFF_FFFF, ct[16])
        let aiK: u64 = PureCapiRtCore.c2(api[7], "alwaysinline" as u64, 12)
        if aiK != 0 {
            let aiA: u64 = PureCapiRtCore.c3(api[8], ct[17], aiK, 0)
            let _sai: u64 = PureCapiRtCore.c3(api[9], fnVal, 0xFFFF_FFFF, aiA)
        }
        let bb: u64 = PureCapiRtCore.c3(api[4], ct[17], fnVal, "entry" as u64)
        let _p: u64 = PureCapiRtCore.c2(api[3], ct[19], bb)
        fnVal
    }

    pub static fun isScalarNoundef(_ id: u32) -> bool {
        (id >= 1 && id <= 5) || id == 14 || id == 15 || id == 16 || id == 17
    }

    private static fun attachMemAttrs(_ api: Span<u64>, _ ct: Span<u64>, fnVal: u64, memCls: u32) {
        if memCls == 0 || ct.count < 43 {
            return
        }
        if ct[38] != 0 {
            let _ns: u64 = PureCapiRtCore.c3(api[9], fnVal, 0xFFFF_FFFF, ct[38])
        }
        let memAttr: u64 = memCls == 1 ? ct[39] : ct[40]
        if memAttr != 0 {
            let _ma: u64 = PureCapiRtCore.c3(api[9], fnVal, 0xFFFF_FFFF, memAttr)
        }
    }

    private static fun attachFnCoreAttrs(_ api: Span<u64>, _ ct: Span<u64>, fnVal: u64, flags: u32, pLim: usize, p0Ty: u32) {
        let _sa: u64 = PureCapiRtCore.c3(api[9], fnVal, 0xFFFF_FFFF, ct[16])
        if (flags & 8) == 0 {
            let _sw: u64 = PureCapiRtCore.c3(api[9], fnVal, 0xFFFF_FFFF, ct[20])
        }
        let inlineAttr: u64 = (flags & 64) != 0 ? (ct.count >= 37 ? ct[36] : 0) : ((flags & 32) != 0 && ct.count >= 34 ? ct[33] : 0)
        if inlineAttr != 0 {
            let _si: u64 = PureCapiRtCore.c3(api[9], fnVal, 0xFFFF_FFFF, inlineAttr)
        }
        if (flags & 512) != 0 && pLim > 0 && p0Ty == 6 && ct.count >= 38 && ct[37] != 0 {
            let _sro: u64 = PureCapiRtCore.c3(api[9], fnVal, 1, ct[37])
        }
        PureCapiRtCore.attachMemAttrs(api, ct, fnVal: fnVal, memCls: (flags >> 10) & 3)
    }

    private static fun attachExclInoutAttrs(_ api: Span<u64>, _ ct: Span<u64>, fnVal: u64, pIdx: u64) {
        if ct.count < 52 {
            return
        }
        if ct[50] != 0 {
            let _pna: u64 = PureCapiRtCore.c3(api[9], fnVal, pIdx, ct[50])
        }
        if ct[51] != 0 {
            let _pnn: u64 = PureCapiRtCore.c3(api[9], fnVal, pIdx, ct[51])
        }
    }

    private static fun attachOneParamAttr(_ api: Span<u64>, _ ct: Span<u64>, fnVal: u64, pIdx: u64, rawTid: u32, memCls: u32, retMayCapture: bool) {
        let tid: u32 = rawTid & 0x7F
        if (rawTid & 0x80) != 0 && tid == 6 {
            PureCapiRtCore.attachExclInoutAttrs(api, ct, fnVal: fnVal, pIdx: pIdx)
        }
        if PureCapiRtCore.isScalarNoundef(tid) {
            let _sp: u64 = PureCapiRtCore.c3(api[9], fnVal, pIdx, ct[21])
            return
        }
        if tid != 6 || memCls == 0 || ct.count < 42 {
            return
        }
        if ct[37] != 0 {
            let _pro: u64 = PureCapiRtCore.c3(api[9], fnVal, pIdx, ct[37])
        }
        if !retMayCapture && ct[41] != 0 {
            let _pnc: u64 = PureCapiRtCore.c3(api[9], fnVal, pIdx, ct[41])
        }
    }

    /// Attaches `nounwind`, conditional `willreturn`, `alwaysinline`/`inlinehint`, `noalias`/`nonnull` (exclusive `inout` ptrs), `readonly`/`captures`, `memory(...)`, and scalar `noundef`.
    pub static fun attachFnAttrs(_ api: Span<u64>, _ ct: Span<u64>, fnVal: u64, flags: u32, retId: u32, pLim: usize, w3: u64, w4: u64) {
        PureCapiRtCore.attachFnCoreAttrs(api, ct, fnVal: fnVal, flags: flags, pLim: pLim, p0Ty: (w3 & 0x7F) as u32)
        if PureCapiRtCore.isScalarNoundef(retId) {
            let _sr: u64 = PureCapiRtCore.c3(api[9], fnVal, 0, ct[21])
        }
        let memCls: u32 = (flags >> 10) & 3
        let retMayCapture: bool = retId == 6 || retId == 5 || retId == 15 || retId == 7 || retId == 8 || retId == 9 || retId == 13 || (retId >= 23 && retId <= 48)
        for pi in 0..pLim {
            let rawTid: u32 = pi < 8 ? (((w3 >> ((pi *% 8) as u64)) & 0xFF) as u32) : (((w4 >> (((pi -% 8) *% 8) as u64)) & 0xFF) as u32)
            PureCapiRtCore.attachOneParamAttr(api, ct, fnVal: fnVal, pIdx: (pi +% 1) as u64, rawTid: rawTid, memCls: memCls, retMayCapture: retMayCapture)
        }
    }

    private static fun initPcoEnumAttrs(_ api: Span<u64>, ctx: u64, ct: inout Span<u64>) {
        if ct.count < 43 {
            return
        }
        let nsk: u64 = PureCapiRtCore.c2(api[7], "nosync" as u64, 6)
        ct[38] = nsk != 0 ? PureCapiRtCore.c3(api[8], ctx, nsk, 0) : 0
        let mk: u64 = PureCapiRtCore.c2(api[7], "memory" as u64, 6)
        ct[39] = mk != 0 ? PureCapiRtCore.c3(api[8], ctx, mk, 0) : 0
        ct[40] = mk != 0 ? PureCapiRtCore.c3(api[8], ctx, mk, 0x555) : 0
        let capK: u64 = PureCapiRtCore.c2(api[7], "captures" as u64, 8)
        let ncK: u64 = capK != 0 ? capK : PureCapiRtCore.c2(api[7], "nocapture" as u64, 9)
        ct[41] = ncK != 0 ? PureCapiRtCore.c3(api[8], ctx, ncK, 0) : 0
        ct[42] = mk != 0 ? PureCapiRtCore.c3(api[8], ctx, mk, 13) : 0
        if ct.count >= 52 {
            let nak: u64 = PureCapiRtCore.c2(api[7], "noalias" as u64, 7)
            ct[50] = nak != 0 ? PureCapiRtCore.c3(api[8], ctx, nak, 0) : 0
            let nnk: u64 = PureCapiRtCore.c2(api[7], "nonnull" as u64, 7)
            ct[51] = nnk != 0 ? PureCapiRtCore.c3(api[8], ctx, nnk, 0) : 0
        }
        if ct.count >= 50 {
            let rt: u64 = PureCapiRtCore.c2(api[21], ctx, "al_throw" as u64)
            var f3 = Span<u64>(stack: 4)
            f3[0] = ct[5]
            f3[1] = ct[5]
            f3[2] = ct[1]
            let _sr: u64 = PureCapiRtCore.c4(api[22], rt, f3.rawPtr as u64, 3, 0)
            ct[45] = rt
            ct[46] = PureCapiRtCore.c2(api[23], ct[5], 1)
            ct[47] = PureCapiRtCore.c2(api[23], ct[5], 2)
            ct[48] = PureCapiRtCore.c2(api[23], ct[5], 3)
            ct[49] = PureCapiRtCore.c2(api[23], ct[5], 4)
        }
    }

    private static fun initProfAndInlineMeta(_ api: Span<u64>, ctx: u64, ct: inout Span<u64>) {
        PureCapiRtCore.initPcoEnumAttrs(api, ctx: ctx, &ct)
        if ct.count >= 34 {
            let ihk: u64 = PureCapiRtCore.c2(api[7], "inlinehint" as u64, 10)
            ct[33] = ihk != 0 ? PureCapiRtCore.c3(api[8], ctx, ihk, 0) : 0
        }
        if ct.count >= 37 {
            let aik: u64 = PureCapiRtCore.c2(api[7], "alwaysinline" as u64, 12)
            ct[36] = aik != 0 ? PureCapiRtCore.c3(api[8], ctx, aik, 0) : 0
        }
        if ct.count >= 38 {
            let rok: u64 = PureCapiRtCore.c2(api[7], "readonly" as u64, 8)
            ct[37] = rok != 0 ? PureCapiRtCore.c3(api[8], ctx, rok, 0) : 0
        }
        if ct.count >= 36 && api.count >= 115 && api[114] != 0 {
            ct[34] = PureCapiRtCore.c3(api[110], ctx, "prof" as u64, 4)
            var ops = Span<u64>(stack: 3)
            ops[0] = PureCapiRtCore.c3(api[111], ctx, "branch_weights" as u64, 14)
            ops[1] = PureCapiRtCore.c1(api[113], PureCapiRtCore.c3(api[24], ct[4], 2000, 0))
            ops[2] = PureCapiRtCore.c1(api[113], PureCapiRtCore.c3(api[24], ct[4], 1, 0))
            let mdNode: u64 = PureCapiRtCore.c3(api[112], ctx, ops.rawPtr as u64, 3)
            ct[35] = PureCapiRtCore.c2(api[114], ctx, mdNode)
        }
    }

    pub static fun initBaseTypes(_ api: Span<u64>, ctx: u64, modVal: u64, shardMode: u32, ct: inout Span<u64>) {
        ct[0] = PureCapiRtCore.c1(api[14], ctx)
        ct[1] = PureCapiRtCore.c1(api[15], ctx)
        ct[2] = PureCapiRtCore.c1(api[16], ctx)
        ct[3] = PureCapiRtCore.c1(api[17], ctx)
        ct[4] = PureCapiRtCore.c1(api[18], ctx)
        ct[5] = PureCapiRtCore.c1(api[19], ctx)
        ct[6] = PureCapiRtCore.c2(api[20], ctx, 0)
        var f2 = Span<u64>(stack: 2)
        let sp: u64 = PureCapiRtCore.c2(api[21], ctx, "al_span" as u64)
        f2[0] = ct[6]
        f2[1] = ct[5]
        let _s0: u64 = PureCapiRtCore.c4(api[22], sp, f2.rawPtr as u64, 2, 0)
        ct[7] = sp
        ct[8] = sp
        ct[9] = sp
        let lt: u64 = PureCapiRtCore.c2(api[21], ctx, "LlvmTy" as u64)
        f2[0] = ct[4]
        let _s1: u64 = PureCapiRtCore.c4(api[22], lt, f2.rawPtr as u64, 1, 0)
        ct[10] = lt
        let lo: u64 = PureCapiRtCore.c2(api[21], ctx, "LlvmOp" as u64)
        let _s2: u64 = PureCapiRtCore.c4(api[22], lo, f2.rawPtr as u64, 1, 0)
        ct[11] = lo
        let lv: u64 = PureCapiRtCore.c2(api[21], ctx, "LlvmVal" as u64)
        f2[0] = ct[4]
        f2[1] = lt
        let _s3: u64 = PureCapiRtCore.c4(api[22], lv, f2.rawPtr as u64, 2, 0)
        ct[12] = lv
        ct[13] = PureCapiRtCore.c2(api[23], ct[5], 64)
        ct[14] = PureCapiRtCore.c3(api[27], modVal, ct[1], "__al_err_flag" as u64)
        ct[15] = PureCapiRtCore.c3(api[27], modVal, ct[13], "__al_err_val" as u64)
        if shardMode == 0 {
            let _g0: u64 = PureCapiRtCore.c2(api[6], ct[14], 8)
            let _g2: u64 = PureCapiRtCore.c2(api[6], ct[15], 8)
        }
        if shardMode != 2 {
            let _g1: u64 = PureCapiRtCore.c2(api[28], ct[14], PureCapiRtCore.c3(api[24], ct[1], 0, 0))
            let _g3: u64 = PureCapiRtCore.c2(api[28], ct[15], PureCapiRtCore.c1(api[25], ct[13]))
        }
        let nwk: u64 = PureCapiRtCore.c2(api[7], "nounwind" as u64, 8)
        let wrk: u64 = PureCapiRtCore.c2(api[7], "willreturn" as u64, 10)
        let nuk: u64 = PureCapiRtCore.c2(api[7], "noundef" as u64, 7)
        ct[16] = PureCapiRtCore.c3(api[8], ctx, nwk, 0)
        ct[20] = PureCapiRtCore.c3(api[8], ctx, wrk, 0)
        ct[21] = PureCapiRtCore.c3(api[8], ctx, nuk, 0)
        ct[17] = ctx
        ct[18] = modVal
        ct[19] = PureCapiRtCore.c1(api[1], ctx)
        ct[22] = 0
        ct[23] = PureCapiRtCore.c1(api[69], ctx)
        ct[24] = PureCapiRtCore.c1(api[70], ctx)
        ct[25] = PureCapiRtCore.c1(api[71], ctx)
        ct[26] = PureCapiRtCore.c2(api[73], ct[2], 16)
        ct[27] = PureCapiRtCore.c2(api[73], ct[4], 4)
        ct[28] = PureCapiRtCore.c2(api[73], ct[5], 2)
        if ct.count >= 33 {
            ct[32] = PureCapiRtCore.c2(api[73], ct[24], 4)
        }
        PureCapiRtCore.initProfAndInlineMeta(api, ctx: ctx, &ct)
    }
}
