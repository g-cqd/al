/// 100% `al` Zero-Text `libLLVM.dylib` C-API Table, Runtime Helpers & Test Runner.
///
/// Loads all 64 `LLVM*` C-API symbols once via `dlsym` into `api: Span<u64>`, builds the
/// module types (`%al_span`, `%al_obj`, `%LlvmTy`, `%LlvmOp`, `%LlvmVal`), defines internal
/// `UnsafeRawBuffer__*` / `HeapBuf__*` helpers, and builds the synthetic `@main` test runner directly
/// via `LLVMBuild*` — ZERO `.ll` text, ZERO C headers, ZERO Swift.
mod compiler.driver.al_capi_rt_core

use compiler.driver.al_capi_core
use compiler.driver.al_capi_simd
use compiler.driver.al_capi_simd2
use compiler.driver.al_fs

extern "C" fun dlsym(_ handle: Str, _ symbol: Str) -> Str

/// `al` LLVM C-API symbol loader, module type/runtime initializer, and test-main emitter.
pub struct DriverCapiRtCore {
    pub static fun sym(_ lib: Str, _ name: Str) -> u64 {
        (dlsym(lib, name)) as u64
    }

    pub static fun loadPart1(_ lib: Str, api: inout Span<u64>) {
        api[0] = DriverCapiRtCore.sym(lib, "LLVMModuleCreateWithNameInContext")
        api[1] = DriverCapiRtCore.sym(lib, "LLVMCreateBuilderInContext")
        api[2] = DriverCapiRtCore.sym(lib, "LLVMDisposeBuilder")
        api[3] = DriverCapiRtCore.sym(lib, "LLVMPositionBuilderAtEnd")
        api[4] = DriverCapiRtCore.sym(lib, "LLVMAppendBasicBlockInContext")
        api[5] = DriverCapiRtCore.sym(lib, "LLVMGetParam")
        api[6] = DriverCapiRtCore.sym(lib, "LLVMSetLinkage")
        api[7] = DriverCapiRtCore.sym(lib, "LLVMGetEnumAttributeKindForName")
        api[8] = DriverCapiRtCore.sym(lib, "LLVMCreateEnumAttribute")
        api[9] = DriverCapiRtCore.sym(lib, "LLVMAddAttributeAtIndex")
        api[10] = DriverCapiRtCore.sym(lib, "LLVMAddFunction")
        api[11] = DriverCapiRtCore.sym(lib, "LLVMGetNamedFunction")
        api[12] = DriverCapiRtCore.sym(lib, "LLVMGlobalGetValueType")
        api[13] = DriverCapiRtCore.sym(lib, "LLVMFunctionType")
        api[14] = DriverCapiRtCore.sym(lib, "LLVMVoidTypeInContext")
        api[15] = DriverCapiRtCore.sym(lib, "LLVMInt1TypeInContext")
        api[16] = DriverCapiRtCore.sym(lib, "LLVMInt8TypeInContext")
        api[17] = DriverCapiRtCore.sym(lib, "LLVMInt16TypeInContext")
        api[18] = DriverCapiRtCore.sym(lib, "LLVMInt32TypeInContext")
        api[19] = DriverCapiRtCore.sym(lib, "LLVMInt64TypeInContext")
        api[20] = DriverCapiRtCore.sym(lib, "LLVMPointerTypeInContext")
        api[21] = DriverCapiRtCore.sym(lib, "LLVMStructCreateNamed")
        api[22] = DriverCapiRtCore.sym(lib, "LLVMStructSetBody")
        api[23] = DriverCapiRtCore.sym(lib, "LLVMArrayType2")
        api[24] = DriverCapiRtCore.sym(lib, "LLVMConstInt")
        api[25] = DriverCapiRtCore.sym(lib, "LLVMConstNull")
        api[26] = DriverCapiRtCore.sym(lib, "LLVMGetUndef")
        api[27] = DriverCapiRtCore.sym(lib, "LLVMAddGlobal")
        api[28] = DriverCapiRtCore.sym(lib, "LLVMSetInitializer")
        api[29] = DriverCapiRtCore.sym(lib, "LLVMSetGlobalConstant")
        api[30] = DriverCapiRtCore.sym(lib, "LLVMConstStringInContext2")
        if api[30] == 0 {
            api[30] = DriverCapiRtCore.sym(lib, "LLVMConstStringInContext")
        }
        api[31] = DriverCapiRtCore.sym(lib, "LLVMBuildAlloca")
    }

    private static fun loadPart2Tail(_ lib: Str, api: inout Span<u64>) {
        api[104] = DriverCapiRtCore.sym(lib, "LLVMDeleteFunction")
        api[105] = DriverCapiRtCore.sym(lib, "LLVMGetLinkage")
        api[106] = DriverCapiRtCore.sym(lib, "LLVMIsDeclaration")
        api[107] = DriverCapiRtCore.sym(lib, "LLVMIsAConstantInt")
        api[108] = DriverCapiRtCore.sym(lib, "LLVMConstIntGetSExtValue")
        api[109] = DriverCapiRtCore.sym(lib, "LLVMSetMetadata")
        api[110] = DriverCapiRtCore.sym(lib, "LLVMGetMDKindIDInContext")
        api[111] = DriverCapiRtCore.sym(lib, "LLVMMDStringInContext2")
        api[112] = DriverCapiRtCore.sym(lib, "LLVMMDNodeInContext2")
        api[113] = DriverCapiRtCore.sym(lib, "LLVMValueAsMetadata")
        api[114] = DriverCapiRtCore.sym(lib, "LLVMMetadataAsValue")
        api[115] = DriverCapiRtCore.sym(lib, "LLVMBuildNUWAdd")
        api[116] = DriverCapiRtCore.sym(lib, "LLVMCreateStringAttribute")
        api[117] = DriverCapiRtCore.sym(lib, "LLVMSetFunctionCallConv")
        api[118] = DriverCapiRtCore.sym(lib, "LLVMSetInstructionCallConv")
        api[119] = DriverCapiRtCore.sym(lib, "LLVMBuildNSWAdd")
        if api.count >= 121 { api[120] = DriverCapiRtCore.sym(lib, "LLVMHalfTypeInContext") }
        if api.count >= 122 { api[121] = DriverCapiRtCore.sym(lib, "LLVMGetNamedGlobal") }
        if api.count >= 123 { api[122] = DriverCapiRtCore.sym(lib, "LLVMGetInlineAsm") }
        if api.count >= 124 { api[123] = DriverCapiRtCore.sym(lib, "LLVMBuildFreeze") }
    }

    private static fun symFromHost(_ name: Str) -> u64 {
        let raw: u64 = Target.os == .macOS ? (0 -% 2) : 0
        DriverCapiRtCore.sym(raw as Str, name)
    }

    /// Emits `LLVMBuildFreeze` on `val` (`AL-SEC-11` / `t683`) so raw-pointer/FFI/uninit `undef`/`poison` cannot trigger UB.
    pub static fun freezeValue(_ api: Span<u64>, _ ct: Span<u64>, val: u64) -> u64 {
        if val == 0 { return 0 }
        let fnAddr: u64 = (api.count >= 124 && api[123] != 0) ? api[123] : DriverCapiRtCore.symFromHost("LLVMBuildFreeze")
        fnAddr != 0 ? DriverCapiRtCore.c3(fnAddr, ct[19], val, "" as u64) : val
    }

    /// Freezes ONLY genuine unsafe `inttoptr` raw-pointer loads (`AL-SEC-11`) so safe `al`-managed `alloca`/`inout`/`Span<T>`/struct
    /// loads keep full LLVM Bounds-Check Elimination (BCE), LoadCombine, GVN, and SLP vectorization.
    pub static fun freezeIfRawLoad(_ api: Span<u64>, _ ct: Span<u64>, pV: u64, loadV: u64) -> u64 {
        if loadV == 0 { return 0 }
        let isI2P: u64 = DriverCapiRtCore.symFromHost("LLVMIsAIntToPtrInst")
        (isI2P != 0 && DriverCapiRtCore.c1(isI2P, pV) != 0) ? DriverCapiRtCore.freezeValue(api, ct, val: loadV) : loadV
    }

    private static fun isSeenLbl(_ seen: Span<u64>, lbl: u32) -> bool {
        lbl < 8192 && ((lbl >> 6) as usize) < seen.count && (seen[(lbl >> 6) as usize] & ((1 as u64) << ((lbl & 63) as u64))) != 0
    }

    /// Returns `true` iff `bin[0..instCnt)` has any `br` (`op == 28`) or `condBr` (`op == 29`) targeting a previously-emitted label (`op == 30`).
    pub static fun bodyHasBackEdge(_ bin: Span<u64>, instCnt: usize) -> bool {
        var seen = Span<u64>(stack: 128)
        for k in 0..instCnt {
            let idx: usize = k *% 2
            if idx >= bin.count { break }
            let w0: u64 = bin[idx]
            let op = (w0 & 0xFF) as u32
            let dst = ((w0 >> 16) & 0xFFFF) as u32
            if op == 30 && dst < 8192 {
                seen[(dst >> 6) as usize] = seen[(dst >> 6) as usize] | ((1 as u64) << ((dst & 63) as u64))
            } else if op == 28 && DriverCapiRtCore.isSeenLbl(seen, lbl: dst) {
                return true
            } else if op == 29 && (DriverCapiRtCore.isSeenLbl(seen, lbl: dst) || DriverCapiRtCore.isSeenLbl(seen, lbl: ((w0 >> 48) & 0xFFFF) as u32)) {
                return true
            }
        }
        false
    }

    /// Strips `willreturn` from `fnVal` when `bin[0..instCnt)` contains any backward branch / unbounded loop (`AL-BUG-17` / `t685`).
    pub static fun guardWillReturn(_ api: Span<u64>, fnVal: u64, _ bin: Span<u64>, instCnt: usize) {
        if !DriverCapiRtCore.bodyHasBackEdge(bin, instCnt: instCnt) { return }
        let rmFn: u64 = DriverCapiRtCore.symFromHost("LLVMRemoveEnumAttributeAtIndex")
        let wrK: u64 = DriverCapiRtCore.c2(api[7], "willreturn" as u64, 10) & 0xFFFF_FFFF
        if rmFn != 0 && wrK != 0 { let _r: u64 = DriverCapiRtCore.c3(rmFn, fnVal, 0xFFFF_FFFF, wrK) }
    }

    /// Resolves `_LLVMGetInlineAsm` directly from `lib` (BSOTA-11 `IDX-C1` / `t612`, fixing deprecated `LLVMConstInlineAsm`).
    pub static fun loadGetInlineAsm(_ lib: Str) -> u64 {
        DriverCapiRtCore.sym(lib, "LLVMGetInlineAsm")
    }

    pub static fun loadPart2(_ lib: Str, api: inout Span<u64>) {
        api[32] = DriverCapiRtCore.sym(lib, "LLVMBuildArrayAlloca")
        api[33] = DriverCapiRtCore.sym(lib, "LLVMBuildLoad2")
        api[34] = DriverCapiRtCore.sym(lib, "LLVMBuildStore")
        api[35] = DriverCapiRtCore.sym(lib, "LLVMBuildAdd")
        api[36] = DriverCapiRtCore.sym(lib, "LLVMBuildSub")
        api[37] = DriverCapiRtCore.sym(lib, "LLVMBuildMul")
        api[38] = DriverCapiRtCore.sym(lib, "LLVMBuildUDiv")
        api[39] = DriverCapiRtCore.sym(lib, "LLVMBuildURem")
        api[40] = DriverCapiRtCore.sym(lib, "LLVMBuildAnd")
        api[41] = DriverCapiRtCore.sym(lib, "LLVMBuildOr")
        api[42] = DriverCapiRtCore.sym(lib, "LLVMBuildXor")
        api[43] = DriverCapiRtCore.sym(lib, "LLVMBuildShl")
        api[44] = DriverCapiRtCore.sym(lib, "LLVMBuildLShr")
        api[45] = DriverCapiRtCore.sym(lib, "LLVMBuildICmp")
        api[46] = DriverCapiRtCore.sym(lib, "LLVMBuildZExt")
        api[47] = DriverCapiRtCore.sym(lib, "LLVMBuildTrunc")
        api[48] = DriverCapiRtCore.sym(lib, "LLVMBuildPtrToInt")
        api[49] = DriverCapiRtCore.sym(lib, "LLVMBuildIntToPtr")
        api[50] = DriverCapiRtCore.sym(lib, "LLVMBuildInBoundsGEP2")
        api[51] = DriverCapiRtCore.sym(lib, "LLVMBuildExtractValue")
        api[52] = DriverCapiRtCore.sym(lib, "LLVMBuildInsertValue")
        api[53] = DriverCapiRtCore.sym(lib, "LLVMBuildBr")
        api[54] = DriverCapiRtCore.sym(lib, "LLVMBuildCondBr")
        api[55] = DriverCapiRtCore.sym(lib, "LLVMBuildRet")
        api[56] = DriverCapiRtCore.sym(lib, "LLVMBuildRetVoid")
        api[57] = DriverCapiRtCore.sym(lib, "LLVMBuildCall2")
        api[58] = DriverCapiRtCore.sym(lib, "LLVMBuildPhi")
        api[59] = DriverCapiRtCore.sym(lib, "LLVMAddIncoming")
        api[60] = DriverCapiRtCore.sym(lib, "LLVMBuildMemSet")
        api[61] = DriverCapiRtCore.sym(lib, "LLVMBuildSelect")
        api[62] = DriverCapiRtCore.sym(lib, "LLVMVerifyModule")
        api[63] = DriverCapiRtCore.sym(lib, "LLVMDisposeMessage")
        api[64] = DriverCapiRtCore.sym(lib, "LLVMBuildSDiv")
        api[65] = DriverCapiRtCore.sym(lib, "LLVMBuildSRem")
        api[66] = DriverCapiRtCore.sym(lib, "LLVMBuildAShr")
        api[67] = DriverCapiRtCore.sym(lib, "LLVMBuildSExt")
        api[68] = DriverCapiRtCore.sym(lib, "LLVMSetAlignment")
        api[69] = DriverCapiRtCore.sym(lib, "LLVMInt128TypeInContext")
        api[70] = DriverCapiRtCore.sym(lib, "LLVMFloatTypeInContext")
        api[71] = DriverCapiRtCore.sym(lib, "LLVMDoubleTypeInContext")
        api[72] = DriverCapiRtCore.sym(lib, "LLVMBuildUnreachable")
        api[73] = DriverCapiRtCore.sym(lib, "LLVMVectorType")
        api[74] = DriverCapiRtCore.sym(lib, "LLVMBuildInsertElement")
        api[75] = DriverCapiRtCore.sym(lib, "LLVMBuildExtractElement")
        api[76] = DriverCapiRtCore.sym(lib, "LLVMBuildBitCast")
        api[77] = DriverCapiRtCore.sym(lib, "LLVMConstRealOfStringAndSize")
        api[78] = DriverCapiRtCore.sym(lib, "LLVMBuildFAdd")
        api[79] = DriverCapiRtCore.sym(lib, "LLVMBuildFSub")
        api[80] = DriverCapiRtCore.sym(lib, "LLVMBuildFMul")
        api[81] = DriverCapiRtCore.sym(lib, "LLVMBuildFDiv")
        api[82] = DriverCapiRtCore.sym(lib, "LLVMBuildFRem")
        api[83] = DriverCapiRtCore.sym(lib, "LLVMBuildFCmp")
        api[84] = DriverCapiRtCore.sym(lib, "LLVMBuildFPExt")
        api[85] = DriverCapiRtCore.sym(lib, "LLVMBuildFPTrunc")
        api[86] = DriverCapiRtCore.sym(lib, "LLVMBuildFPToSI")
        api[87] = DriverCapiRtCore.sym(lib, "LLVMBuildFPToUI")
        api[88] = DriverCapiRtCore.sym(lib, "LLVMBuildSIToFP")
        api[89] = DriverCapiRtCore.sym(lib, "LLVMBuildUIToFP")
        api[90] = DriverCapiRtCore.sym(lib, "LLVMConstInlineAsm")
        api[91] = DriverCapiRtCore.sym(lib, "LLVMBuildAtomicRMW")
        api[92] = DriverCapiRtCore.sym(lib, "LLVMSetOrdering")
        api[93] = DriverCapiRtCore.sym(lib, "LLVMBuildAtomicCmpXchg")
        api[94] = DriverCapiRtCore.sym(lib, "LLVMCountBasicBlocks")
        api[95] = DriverCapiRtCore.sym(lib, "LLVMSetVolatile")
        api[96] = DriverCapiRtCore.sym(lib, "LLVMGetFirstInstruction")
        api[97] = DriverCapiRtCore.sym(lib, "LLVMPositionBuilderBefore")
        api[98] = DriverCapiRtCore.sym(lib, "LLVMGetInsertBlock")
        api[99] = DriverCapiRtCore.sym(lib, "LLVMGetFirstBasicBlock")
        api[100] = DriverCapiRtCore.sym(lib, "LLVMStructTypeInContext")
        api[101] = DriverCapiRtCore.sym(lib, "LLVMGetFirstFunction")
        api[102] = DriverCapiRtCore.sym(lib, "LLVMGetNextFunction")
        api[103] = DriverCapiRtCore.sym(lib, "LLVMGetFirstUse")
        DriverCapiRtCore.loadPart2Tail(lib, &api)
    }

    /// Loads all 116 LLVM C-API symbols from `lib` into `api[0..116]`. Returns `false` if any is missing.
    pub static fun loadApi(_ lib: Str, api: inout Span<u64>) -> bool {
        DriverCapiRtCore.loadPart1(lib, &api)
        DriverCapiRtCore.loadPart2(lib, &api)
        for i in 0..116 {
            if api[i] == 0 {
                DriverFS.printStr("al llvm: missing LLVM C-API slot #")
                DriverFS.printU32(i as u32)
                DriverFS.printStr("\n")
                return false
            }
        }
        true
    }

    pub static fun c1(_ fnAddr: u64, _ a: u64) -> u64 { DriverCapiCore.c1(fnAddr, a) }
    pub static fun c2(_ fnAddr: u64, _ a: u64, _ b: u64) -> u64 { DriverCapiCore.c2(fnAddr, a, b) }
    pub static fun c3(_ fnAddr: u64, _ a: u64, _ b: u64, _ c: u64) -> u64 { DriverCapiCore.c3(fnAddr, a, b, c) }
    pub static fun c4(_ fnAddr: u64, _ a: u64, _ b: u64, _ c: u64, _ d: u64) -> u64 { DriverCapiCore.c4(fnAddr, a, b, c, d) }
    pub static fun c5(_ fnAddr: u64, _ a: u64, _ b: u64, _ c: u64, _ d: u64, _ e: u64) -> u64 { DriverCapiCore.c5(fnAddr, a, b, c, d, e) }
    pub static fun c6(_ fnAddr: u64, _ a: u64, _ b: u64, _ c: u64, _ d: u64, _ e: u64, _ g: u64) -> u64 { DriverCapiCore.c6(fnAddr, a, b, c, d, e, g) }
    pub static fun c7(_ fnAddr: u64, _ a: u64, _ b: u64, _ c: u64, _ d: u64, _ e: u64, _ g: u64, _ h: u64) -> u64 {
        unsafe { UnsafeRawBuffer.call7(fnAddr as Str, a, b, c, d, e, g, h) }
    }

    pub static fun defineInternalFn(_ api: Span<u64>, _ ct: Span<u64>, _ name: Str, fty: u64) -> u64 {
        let fnVal: u64 = DriverCapiRtCore.c3(api[10], ct[18], name as u64, fty)
        let _l: u64 = DriverCapiRtCore.c2(api[6], fnVal, 8)
        let _a: u64 = DriverCapiRtCore.c3(api[9], fnVal, 0xFFFF_FFFF, ct[16])
        let aiK: u64 = DriverCapiRtCore.c2(api[7], "alwaysinline" as u64, 12)
        if aiK != 0 {
            let aiA: u64 = DriverCapiRtCore.c3(api[8], ct[17], aiK, 0)
            let _sai: u64 = DriverCapiRtCore.c3(api[9], fnVal, 0xFFFF_FFFF, aiA)
        }
        let bb: u64 = DriverCapiRtCore.c3(api[4], ct[17], fnVal, "entry" as u64)
        let _p: u64 = DriverCapiRtCore.c2(api[3], ct[19], bb)
        fnVal
    }

    pub static fun isScalarNoundef(_ id: u32) -> bool {
        (id >= 1 && id <= 5) || id == 14 || id == 15 || id == 16 || id == 17
    }

    private static fun attachMemAttrs(_ api: Span<u64>, _ ct: Span<u64>, fnVal: u64, memCls: u32) {
        if memCls == 0 || ct.count < 43 { return }
        if ct[38] != 0 { let _ns: u64 = DriverCapiRtCore.c3(api[9], fnVal, 0xFFFF_FFFF, ct[38]) }
        let memAttr: u64 = memCls == 1 ? ct[39] : ct[40]
        if memAttr != 0 { let _ma: u64 = DriverCapiRtCore.c3(api[9], fnVal, 0xFFFF_FFFF, memAttr) }
    }

    private static fun attachFnCoreAttrs(_ api: Span<u64>, _ ct: Span<u64>, fnVal: u64, flags: u32, pLim: usize, p0Ty: u32) {
        let _sa: u64 = DriverCapiRtCore.c3(api[9], fnVal, 0xFFFF_FFFF, ct[16])
        if (flags & 8) == 0 { let _sw: u64 = DriverCapiRtCore.c3(api[9], fnVal, 0xFFFF_FFFF, ct[20]) }
        let inlineAttr: u64 = (flags & 64) != 0 ? (ct.count >= 37 ? ct[36] : 0) : ((flags & 32) != 0 && ct.count >= 34 ? ct[33] : 0)
        if inlineAttr != 0 { let _si: u64 = DriverCapiRtCore.c3(api[9], fnVal, 0xFFFF_FFFF, inlineAttr) }
        if (flags & 512) != 0 && pLim > 0 && p0Ty == 6 && ct.count >= 38 && ct[37] != 0 { let _sro: u64 = DriverCapiRtCore.c3(api[9], fnVal, 1, ct[37]) }
        DriverCapiRtCore.attachMemAttrs(api, ct, fnVal: fnVal, memCls: (flags >> 10) & 3)
    }

    private static fun attachExclInoutAttrs(_ api: Span<u64>, _ ct: Span<u64>, fnVal: u64, pIdx: u64) {
        if ct.count < 52 { return }
        if ct[50] != 0 { let _pna: u64 = DriverCapiRtCore.c3(api[9], fnVal, pIdx, ct[50]) }
        if ct[51] != 0 { let _pnn: u64 = DriverCapiRtCore.c3(api[9], fnVal, pIdx, ct[51]) }
    }

    private static fun attachOneParamAttr(_ api: Span<u64>, _ ct: Span<u64>, fnVal: u64, pIdx: u64, rawTid: u32, memCls: u32, retMayCapture: bool) {
        let tid: u32 = rawTid & 0x7F
        if (rawTid & 0x80) != 0 && tid == 6 { DriverCapiRtCore.attachExclInoutAttrs(api, ct, fnVal: fnVal, pIdx: pIdx) }
        if DriverCapiRtCore.isScalarNoundef(tid) {
            let _sp: u64 = DriverCapiRtCore.c3(api[9], fnVal, pIdx, ct[21])
            return
        }
        if tid != 6 || memCls == 0 || ct.count < 42 { return }
        if ct[37] != 0 { let _pro: u64 = DriverCapiRtCore.c3(api[9], fnVal, pIdx, ct[37]) }
        if !retMayCapture && ct[41] != 0 { let _pnc: u64 = DriverCapiRtCore.c3(api[9], fnVal, pIdx, ct[41]) }
    }

    private static fun packedParamByte(w3: u64, w4: u64, w5: u64, pi: usize) -> u32 {
        if pi < 8 { return ((w3 >> ((pi *% 8) as u64)) & 0xFF) as u32 }
        pi < 16 ? (((w4 >> (((pi -% 8) *% 8) as u64)) & 0xFF) as u32) : (((w5 >> (((pi -% 16) *% 8) as u64)) & 0xFF) as u32)
    }

    /// Attaches `nounwind`, conditional `willreturn`, `alwaysinline`/`inlinehint`, `noalias`/`nonnull` (exclusive `inout` ptrs), `readonly`/`captures`, `memory(...)`, and scalar `noundef`.
    pub static fun attachFnAttrs(_ api: Span<u64>, _ ct: Span<u64>, fnVal: u64, flags: u32, retId: u32, pLim: usize, w3: u64, w4: u64, w5: u64) {
        DriverCapiRtCore.attachFnCoreAttrs(api, ct, fnVal: fnVal, flags: flags, pLim: pLim, p0Ty: (w3 & 0x7F) as u32)
        if DriverCapiRtCore.isScalarNoundef(retId) { let _sr: u64 = DriverCapiRtCore.c3(api[9], fnVal, 0, ct[21]) }
        let memCls: u32 = (flags >> 10) & 3
        let retMayCapture: bool = retId == 6 || retId == 5 || retId == 15 || retId == 7 || retId == 8 || retId == 9 || retId == 13 || (retId >= 23 && retId <= 48)
        for pi in 0..pLim {
            DriverCapiRtCore.attachOneParamAttr(api, ct, fnVal: fnVal, pIdx: (pi +% 1) as u64, rawTid: DriverCapiRtCore.packedParamByte(w3: w3, w4: w4, w5: w5, pi: pi), memCls: memCls, retMayCapture: retMayCapture)
        }
    }

    private static fun initPcoEnumAttrs(_ api: Span<u64>, ctx: u64, ct: inout Span<u64>) {
        if ct.count < 43 {
            return
        }
        let nsk: u64 = DriverCapiRtCore.c2(api[7], "nosync" as u64, 6)
        ct[38] = nsk != 0 ? DriverCapiRtCore.c3(api[8], ctx, nsk, 0) : 0
        let mk: u64 = DriverCapiRtCore.c2(api[7], "memory" as u64, 6)
        ct[39] = mk != 0 ? DriverCapiRtCore.c3(api[8], ctx, mk, 0) : 0
        ct[40] = mk != 0 ? DriverCapiRtCore.c3(api[8], ctx, mk, 0x555) : 0
        let capK: u64 = DriverCapiRtCore.c2(api[7], "captures" as u64, 8)
        let ncK: u64 = capK != 0 ? capK : DriverCapiRtCore.c2(api[7], "nocapture" as u64, 9)
        ct[41] = ncK != 0 ? DriverCapiRtCore.c3(api[8], ctx, ncK, 0) : 0
        ct[42] = mk != 0 ? DriverCapiRtCore.c3(api[8], ctx, mk, 13) : 0
        if ct.count >= 52 {
            let nak: u64 = DriverCapiRtCore.c2(api[7], "noalias" as u64, 7)
            ct[50] = nak != 0 ? DriverCapiRtCore.c3(api[8], ctx, nak, 0) : 0
            let nnk: u64 = DriverCapiRtCore.c2(api[7], "nonnull" as u64, 7)
            ct[51] = nnk != 0 ? DriverCapiRtCore.c3(api[8], ctx, nnk, 0) : 0
        }
        if ct.count >= 50 {
            let rt: u64 = DriverCapiRtCore.c2(api[21], ctx, "al_throw" as u64)
            var f3 = Span<u64>(stack: 4)
            f3[0] = ct[5]
            f3[1] = ct[5]
            f3[2] = ct[1]
            let _sr: u64 = DriverCapiRtCore.c4(api[22], rt, f3.rawPtr as u64, 3, 0)
            ct[45] = rt
            ct[46] = DriverCapiRtCore.c2(api[23], ct[5], 1)
            ct[47] = DriverCapiRtCore.c2(api[23], ct[5], 2)
            ct[48] = DriverCapiRtCore.c2(api[23], ct[5], 3)
            ct[49] = DriverCapiRtCore.c2(api[23], ct[5], 4)
        }
    }

    private static fun initProfAndInlineMeta(_ api: Span<u64>, ctx: u64, ct: inout Span<u64>) {
        DriverCapiRtCore.initPcoEnumAttrs(api, ctx: ctx, &ct)
        if ct.count >= 34 {
            let ihk: u64 = DriverCapiRtCore.c2(api[7], "inlinehint" as u64, 10)
            ct[33] = ihk != 0 ? DriverCapiRtCore.c3(api[8], ctx, ihk, 0) : 0
        }
        if ct.count >= 37 {
            let aik: u64 = DriverCapiRtCore.c2(api[7], "alwaysinline" as u64, 12)
            ct[36] = aik != 0 ? DriverCapiRtCore.c3(api[8], ctx, aik, 0) : 0
        }
        if ct.count >= 38 {
            let rok: u64 = DriverCapiRtCore.c2(api[7], "readonly" as u64, 8)
            ct[37] = rok != 0 ? DriverCapiRtCore.c3(api[8], ctx, rok, 0) : 0
        }
        if ct.count >= 36 && api.count >= 115 && api[114] != 0 {
            ct[34] = DriverCapiRtCore.c3(api[110], ctx, "prof" as u64, 4)
            var ops = Span<u64>(stack: 3)
            ops[0] = DriverCapiRtCore.c3(api[111], ctx, "branch_weights" as u64, 14)
            ops[1] = DriverCapiRtCore.c1(api[113], DriverCapiRtCore.c3(api[24], ct[4], 2000, 0))
            ops[2] = DriverCapiRtCore.c1(api[113], DriverCapiRtCore.c3(api[24], ct[4], 1, 0))
            let mdNode: u64 = DriverCapiRtCore.c3(api[112], ctx, ops.rawPtr as u64, 3)
            ct[35] = DriverCapiRtCore.c2(api[114], ctx, mdNode)
        }
    }

    /// Creates a private constant null-terminated byte-array global (`[length+1 x i8]`) in `ct[18]`.
    pub static fun makeConstStrGlobal(_ api: Span<u64>, _ ct: Span<u64>, _ name: Str, _ text: Str, length: u64) -> u64 {
        let g: u64 = DriverCapiRtCore.c3(api[27], ct[18], DriverCapiRtCore.c2(api[23], ct[2], length +% 1), name as u64)
        let _l: u64 = DriverCapiRtCore.c2(api[6], g, 9)
        let _c: u64 = DriverCapiRtCore.c2(api[29], g, 1)
        let _i: u64 = DriverCapiRtCore.c2(api[28], g, DriverCapiRtCore.c4(api[30], ct[17], text as u64, length, 0))
        g
    }

    /// Emits LLVM 23 `@llvm.lifetime.start.p0(ptr)` (`isEnd == false`) or `@llvm.lifetime.end.p0(ptr)` (`isEnd == true`).
    pub static fun emitLifetimeCall(_ api: Span<u64>, _ ct: Span<u64>, isEnd: bool, ptrVal: u64) {
        if ptrVal == 0 || ct.count < 56 || ct[53] == 0 {
            return
        }
        let intr: u64 = isEnd ? ct[55] : ct[54]
        if intr == 0 {
            return
        }
        var a = Span<u64>(stack: 1)
        a[0] = ptrVal
        let _lc: u64 = DriverCapiRtCore.c6(api[57], ct[19], ct[53], intr, a.rawPtr as u64, 1, "" as u64)
    }

    private static fun initLifetimeIntrinsics(_ api: Span<u64>, modVal: u64, ct: inout Span<u64>) {
        if ct.count < 56 { return }
        let verFn: u64 = DriverCapiRtCore.symFromHost("LLVMGetVersion")
        var maj = Span<u32>(stack: 1)
        if verFn != 0 { let _v: u64 = DriverCapiRtCore.c3(verFn, maj.rawPtr as u64, 0, 0) }
        if maj[0] < 22 { return }
        var p1 = Span<u64>(stack: 1)
        p1[0] = ct[6]
        let ltTy: u64 = DriverCapiRtCore.c4(api[13], ct[0], p1.rawPtr as u64, 1, 0)
        ct[53] = ltTy
        ct[54] = DriverCapiRtCore.c3(api[10], modVal, "llvm.lifetime.start.p0" as u64, ltTy)
        ct[55] = DriverCapiRtCore.c3(api[10], modVal, "llvm.lifetime.end.p0" as u64, ltTy)
    }

    /// Emits typed ARM64 / x86_64 inline-assembly runtime primitives (`__al_asm_nop`, `__al_asm_mrs_cntvct`, `__al_asm_add_u64`)
    /// directly via `LLVMConstInlineAsm` when targeting native code (`ct[43] == 0`, skipped on `wasm32` per `E0414` / `t612`).
    private static fun initInlineAsmPrimitives(_ api: Span<u64>, ct: Span<u64>) {
        if (ct.count >= 44 && ct[43] != 0) || api[90] == 0 { return }
        let em: u64 = ""
        let isArm: bool = Target.arch == .arm64
        let vTy: u64 = DriverCapiRtCore.c4(api[13], ct[0], 0, 0, 0)
        let nopFn: u64 = DriverCapiRtCore.defineInternalFn(api, ct, "__al_asm_nop", fty: vTy)
        let nopAsm: u64 = DriverCapiRtCore.c5(api[90], vTy, "nop" as u64, "~{memory}" as u64, 1, 0)
        let _cn: u64 = DriverCapiRtCore.c6(api[57], ct[19], vTy, nopAsm, 0, 0, em)
        let _rn: u64 = DriverCapiRtCore.c1(api[56], ct[19])
        let u0Ty: u64 = DriverCapiRtCore.c4(api[13], ct[5], 0, 0, 0)
        let mrsFn: u64 = DriverCapiRtCore.defineInternalFn(api, ct, "__al_asm_mrs_cntvct", fty: u0Ty)
        let mrsTpl: Str = isArm ? "mrs $0, cntvct_el0" : "rdtsc\nshlq $$32, %rdx\norq %rdx, $0"
        let mrsCstr: Str = isArm ? "=r,~{memory}" : "={rax},~{rdx},~{memory}"
        let mrsAsm: u64 = DriverCapiRtCore.c5(api[90], u0Ty, mrsTpl as u64, mrsCstr as u64, 1, 0)
        let _rm: u64 = DriverCapiRtCore.c2(api[55], ct[19], DriverCapiRtCore.c6(api[57], ct[19], u0Ty, mrsAsm, 0, 0, em))
        var ps = Span<u64>(stack: 2)
        ps[0] = ct[5]
        ps[1] = ct[5]
        let addTy: u64 = DriverCapiRtCore.c4(api[13], ct[5], ps.rawPtr as u64, 2, 0)
        let addFn: u64 = DriverCapiRtCore.defineInternalFn(api, ct, "__al_asm_add_u64", fty: addTy)
        var ca = Span<u64>(stack: 2)
        ca[0] = DriverCapiRtCore.c2(api[5], addFn, 0)
        ca[1] = DriverCapiRtCore.c2(api[5], addFn, 1)
        let addTpl: Str = isArm ? "add $0, $1, $2" : "leaq ($1,$2), $0"
        let addAsm: u64 = DriverCapiRtCore.c5(api[90], addTy, addTpl as u64, "=&r,r,r" as u64, 0, 0)
        let _ra: u64 = DriverCapiRtCore.c2(api[55], ct[19], DriverCapiRtCore.c6(api[57], ct[19], addTy, addAsm, ca.rawPtr as u64, 2, em))
        let _u0: u64 = nopFn
        let _u1: u64 = mrsFn
    }

    pub static fun initBaseTypes(_ api: Span<u64>, ctx: u64, modVal: u64, shardMode: u32, ct: inout Span<u64>) {
        ct[0] = DriverCapiRtCore.c1(api[14], ctx)
        ct[1] = DriverCapiRtCore.c1(api[15], ctx)
        ct[2] = DriverCapiRtCore.c1(api[16], ctx)
        ct[3] = DriverCapiRtCore.c1(api[17], ctx)
        ct[4] = DriverCapiRtCore.c1(api[18], ctx)
        ct[5] = DriverCapiRtCore.c1(api[19], ctx)
        ct[6] = DriverCapiRtCore.c2(api[20], ctx, 0)
        var f2 = Span<u64>(stack: 2)
        let sp: u64 = DriverCapiRtCore.c2(api[21], ctx, "al_span" as u64)
        f2[0] = ct[6]
        f2[1] = ct[5]
        let _s0: u64 = DriverCapiRtCore.c4(api[22], sp, f2.rawPtr as u64, 2, 0)
        ct[7] = sp
        ct[8] = sp
        ct[9] = sp
        let lt: u64 = DriverCapiRtCore.c2(api[21], ctx, "LlvmTy" as u64)
        f2[0] = ct[4]
        let _s1: u64 = DriverCapiRtCore.c4(api[22], lt, f2.rawPtr as u64, 1, 0)
        ct[10] = lt
        let lo: u64 = DriverCapiRtCore.c2(api[21], ctx, "LlvmOp" as u64)
        let _s2: u64 = DriverCapiRtCore.c4(api[22], lo, f2.rawPtr as u64, 1, 0)
        ct[11] = lo
        let lv: u64 = DriverCapiRtCore.c2(api[21], ctx, "LlvmVal" as u64)
        f2[0] = ct[4]
        f2[1] = lt
        let _s3: u64 = DriverCapiRtCore.c4(api[22], lv, f2.rawPtr as u64, 2, 0)
        ct[12] = lv
        ct[13] = DriverCapiRtCore.c2(api[23], ct[5], 64)
        ct[14] = DriverCapiRtCore.c3(api[27], modVal, ct[1], "__al_err_flag" as u64)
        ct[15] = DriverCapiRtCore.c3(api[27], modVal, ct[13], "__al_err_val" as u64)
        if shardMode == 0 {
            let _g0: u64 = DriverCapiRtCore.c2(api[6], ct[14], 8)
            let _g2: u64 = DriverCapiRtCore.c2(api[6], ct[15], 8)
        }
        if shardMode != 2 {
            let _g1: u64 = DriverCapiRtCore.c2(api[28], ct[14], DriverCapiRtCore.c3(api[24], ct[1], 0, 0))
            let _g3: u64 = DriverCapiRtCore.c2(api[28], ct[15], DriverCapiRtCore.c1(api[25], ct[13]))
        }
        let nwk: u64 = DriverCapiRtCore.c2(api[7], "nounwind" as u64, 8)
        let wrk: u64 = DriverCapiRtCore.c2(api[7], "willreturn" as u64, 10)
        let nuk: u64 = DriverCapiRtCore.c2(api[7], "noundef" as u64, 7)
        ct[16] = DriverCapiRtCore.c3(api[8], ctx, nwk, 0)
        ct[20] = DriverCapiRtCore.c3(api[8], ctx, wrk, 0)
        ct[21] = DriverCapiRtCore.c3(api[8], ctx, nuk, 0)
        ct[17] = ctx
        ct[18] = modVal
        ct[19] = DriverCapiRtCore.c1(api[1], ctx)
        ct[22] = 0
        ct[23] = DriverCapiRtCore.c1(api[69], ctx)
        ct[24] = DriverCapiRtCore.c1(api[70], ctx)
        ct[25] = DriverCapiRtCore.c1(api[71], ctx)
        ct[26] = DriverCapiRtCore.c2(api[73], ct[2], 16)
        ct[27] = DriverCapiRtCore.c2(api[73], ct[4], 4)
        ct[28] = DriverCapiRtCore.c2(api[73], ct[5], 2)
        if ct.count >= 33 {
            ct[32] = DriverCapiRtCore.c2(api[73], ct[24], 4)
        }
        DriverCapiRtCore.initProfAndInlineMeta(api, ctx: ctx, &ct)
        DriverCapiRtCore.initLifetimeIntrinsics(api, modVal: modVal, &ct)
        DriverCapiRtCore.initInlineAsmPrimitives(api, ct: ct)
    }
}
