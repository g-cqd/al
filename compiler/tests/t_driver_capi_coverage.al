/// Direct Unit & In-Memory LLVM C-API Verification Suite for Core, Naming, Decl, Ops, NEON & ObjC (`BSOTA-47 W62-E`, `t933`).
///
/// Directly covers:
/// - `compiler.driver.al_capi_core` (`DriverCapiCore`)
/// - `compiler.driver.al_capi_decl` (`DriverCapiDecl`)
/// - `compiler.driver.al_capi_names` (`DriverCapiNames`)
/// - `compiler.driver.al_capi_neon` (`DriverCapiNeon`)
/// - `compiler.driver.al_capi_objc` (`DriverCapiObjC`)
/// - `compiler.driver.al_capi_ops` (`DriverCapiOps`)
mod compiler.tests.t_driver_capi_coverage

use compiler.driver.al_capi_core
use compiler.driver.al_capi_decl
use compiler.driver.al_capi_names
use compiler.driver.al_capi_neon
use compiler.driver.al_capi_objc
use compiler.driver.al_capi_ops
use compiler.driver.al_capi_rt
use compiler.driver.al_capi_rt_core
use compiler.driver.al_fs
use compiler.driver.al_llvm
use compiler.emit.llvm_builder
use compiler.emit.llvm_ir_ty
use compiler.lexer.lexer

extern "C" {
    fun dlsym(_ handle: Str, _ sym: Str) -> Str
}

private fun verifyAndDispose(_ lib: Str, _ api: Span<u64>, ctx: u64, modVal: u64, bld: u64) -> bool {
    var vMsg = Span<u64>(stack: 2)
    let ok: bool = (DriverCapiCore.c3(api[62], modVal, 2, vMsg.rawPtr as u64) & 0xFFFF_FFFF) == 0
    if vMsg[0] != 0 { let _dm: u64 = DriverCapiCore.c1(api[63], vMsg[0]) }
    if bld != 0 { let _db: u64 = DriverCapiCore.c1(api[2], bld) }
    let _dmd: u64 = unsafe { UnsafeRawBuffer.call1(dlsym(lib, "LLVMDisposeModule"), modVal) }
    let _dctx: u64 = unsafe { UnsafeRawBuffer.call1(dlsym(lib, "LLVMContextDispose"), ctx) }
    ok
}

private fun makeTestModule(_ lib: Str, _ api: Span<u64>, _ name: Str, shardMode: u32, ct: inout Span<u64>, outCtxMod: inout Span<u64>) -> bool {
    let ctxFn: Str = dlsym(lib, "LLVMContextCreate")
    let ctx: u64 = unsafe { UnsafeRawBuffer.call0(ctxFn) }
    if ctx == 0 { return false }
    let modVal: u64 = DriverCapiCore.c2(api[0], name as u64, ctx)
    if modVal == 0 {
        let _dc: u64 = unsafe { UnsafeRawBuffer.call1(dlsym(lib, "LLVMContextDispose"), ctx) }
        return false
    }
    DriverCapiRt.initModule(api, ctx: ctx, modVal: modVal, shardMode: shardMode, &ct)
    outCtxMod[0] = ctx
    outCtxMod[1] = modVal
    true
}

test "t933: DriverCapiNames mangling, type mapping, async/main formatting & synthetic names" {
    var ct = Span<u64>(stack: 60)
    for i in 0..50 { ct[i] = (1000 +% i) as u64 }
    expect(DriverCapiNames.tyOf(ct, 0) == 1000 && DriverCapiNames.tyOf(ct, 5) == 1005)
    expect(DriverCapiNames.tyOf(ct, 14) == 1004 && DriverCapiNames.tyOf(ct, 15) == 1005)
    expect(DriverCapiNames.tyOf(ct, 16) == 1023 && DriverCapiNames.tyOf(ct, 18) == 1024)
    expect(DriverCapiNames.tyOf(ct, 19) == 1025 && DriverCapiNames.tyOf(ct, 20) == 1026)
    expect(DriverCapiNames.tyOf(ct, 21) == 1027 && DriverCapiNames.tyOf(ct, 22) == 1028)
    expect(DriverCapiNames.tyOf(ct, 28) == 1002 && DriverCapiNames.tyOf(ct, 29) == 1003)
    expect(DriverCapiNames.tyOf(ct, 35) == 1006 && DriverCapiNames.tyOf(ct, 40) == 1032)
    expect(DriverCapiNames.tyOf(ct, 44) == 1045 && DriverCapiNames.tyOf(ct, 48) == 1049)

    var asyncBuf = Span<u8>(stack: 32)
    DriverCapiNames.formatAsyncName(asyncId: 0, &asyncBuf)
    expect(DriverFS.strEquals(asyncBuf.ptr, "__al_async_0"))
    DriverCapiNames.formatAsyncName(asyncId: 42, &asyncBuf)
    expect(DriverFS.strEquals(asyncBuf.ptr, "__al_async_42"))

    let mainBytes: Span<u8> = b"main"
    let notMain: Span<u8> = b"mine"
    expect(DriverCapiNames.isMainName(mainBytes, len: 4) && !DriverCapiNames.isMainName(notMain, len: 4))
    expect(DriverFS.strLength(DriverCapiNames.synthHeapName(0xFFFF_FF48)) > 0)

    var tagBuf = Span<u8>(stack: 48)
    expect(DriverCapiNames.copyInitTag("init", d: 3, p: 0, &tagBuf))
    expect(DriverFS.strEquals(tagBuf.ptr, "init3"))
    expect(DriverCapiNames.copyInitHash(0x2AB, p: 0, &tagBuf))
    expect(DriverFS.strEquals(tagBuf.ptr, "init_h2ab"))

    let src: Span<u8> = b"pub fun main() -> i32 { 0 }"
    var toks = Span<u64>(stack: 32)
    var scr = Span<u8>(stack: 64)
    let nTok: usize = AlLexer.tokenize(src, &toks, &scr)
    expect(nTok >= 4)
    var outTok = Span<u8>(stack: 32)
    let endP: usize = DriverCapiNames.copyTok(src, toks, ti: 2, &outTok, at: 0)
    outTok[endP] = 0
    expect(DriverFS.strEquals(outTok.ptr, "main"))
    var fnName = Span<u8>(stack: 64)
    DriverCapiNames.buildFnName(src, toks, flags: 0, testId: 0, ownerTok: 0xFFFF_FFFF, nameTok: 2, renameMain: true, &fnName)
    expect(DriverFS.strEquals(fnName.ptr, "__al_jit_user_main"))
}

test "t933: DriverCapiDecl pure helpers (maskIntConst, formatStrGlobalName, decodeEscape, icmp/fcmp, align, divRem)" {
    expect(DriverCapiDecl.maskIntConst(1, 0xFF) == 1)
    expect(DriverCapiDecl.maskIntConst(2, 0x1234) == 0x34)
    expect(DriverCapiDecl.maskIntConst(3, 0x123456) == 0x3456)
    expect(DriverCapiDecl.maskIntConst(29, 0x123456) == 0x3456)
    expect(DriverCapiDecl.maskIntConst(4, 0x1_0000_0005) == 5)
    expect(DriverCapiDecl.maskIntConst(14, 0x1_0000_0007) == 7)
    expect(DriverCapiDecl.maskIntConst(5, 0xDEAD_BEEF_1234_5678) == 0xDEAD_BEEF_1234_5678)

    var sname = Span<u8>(stack: 32)
    DriverCapiDecl.formatStrGlobalName(sid: 0, &sname)
    expect(DriverFS.strEquals(sname.ptr, ".str.0"))
    DriverCapiDecl.formatStrGlobalName(sid: 127, &sname)
    expect(DriverFS.strEquals(sname.ptr, ".str.127"))

    expect(DriverCapiDecl.decodeEscape(110) == 10 && DriverCapiDecl.decodeEscape(114) == 13)
    expect(DriverCapiDecl.decodeEscape(116) == 9 && DriverCapiDecl.decodeEscape(48) == 0 && DriverCapiDecl.decodeEscape(65) == 65)
    expect(DriverCapiDecl.icmpPred(15) == 32 && DriverCapiDecl.icmpPred(16) == 33 && DriverCapiDecl.icmpPred(50) == 40)
    expect(DriverCapiDecl.fcmpPred(61) == 1 && DriverCapiDecl.fcmpPred(62) == 14 && DriverCapiDecl.fcmpPred(63) == 4)
    expect(DriverCapiDecl.scalarAlign(2) == 1 && DriverCapiDecl.scalarAlign(3) == 2 && DriverCapiDecl.scalarAlign(4) == 4 && DriverCapiDecl.scalarAlign(5) == 8)
    expect(DriverCapiDecl.isDivRemOp(8) && DriverCapiDecl.isDivRemOp(9) && DriverCapiDecl.isDivRemOp(47) && DriverCapiDecl.isDivRemOp(48))
    expect(!DriverCapiDecl.isDivRemOp(5) && !DriverCapiDecl.isDivRemOp(15))
}

test "t933: DriverCapiCore + DriverCapiDecl + DriverCapiOps lower & LLVMVerifyModule real IR cleanly (0 leaks)" {
    let lib: Str = DriverLlvm.openLibLlvm()
    expect((lib as u64) != 0)
    var api = Span<u64>(stack: 128)
    expect(DriverCapiRt.loadApi(lib, &api))

    var ct = Span<u64>(stack: 60)
    var cm = Span<u64>(stack: 2)
    expect(makeTestModule(lib, api, "capi_core_ops_test", shardMode: 0, &ct, &cm))

    // Exercise DriverCapiCore.defFn + addTargetFeatures + emitBoundsTrap + DriverCapiDecl.makePackedStrGlobal & lowerFloatConst
    var ps = Span<u64>(stack: 2)
    ps[0] = ct[7]
    ps[1] = ct[5]
    let trapFty: u64 = DriverCapiCore.c4(api[13], ct[0], ps.rawPtr as u64, 2, 0)
    let trapFn: u64 = DriverCapiCore.defFn(api, ct, "__test_bounds_check", fty: trapFty, alwaysInline: true)
    expect(trapFn != 0)
    DriverCapiCore.addTargetFeatures(api, ct, fnVal: trapFn, "", featLen: 0)
    DriverCapiCore.emitBoundsTrap(api, ct, fnVal: trapFn, spArg: DriverCapiCore.c2(api[5], trapFn, 0), idxArg: DriverCapiCore.c2(api[5], trapFn, 1), minElems: 4)
    let _rv: u64 = DriverCapiCore.c1(api[56], ct[19])

    let gStr: u64 = DriverCapiDecl.makePackedStrGlobal(api, ct, packed: 0x006968, n: 2, sid: 7)
    expect(gStr != 0)
    let fSrc: Span<u8> = b"3.25"
    var fToks = Span<u64>(stack: 8)
    var fScr = Span<u8>(stack: 16)
    let _fn: usize = AlLexer.tokenize(fSrc, &fToks, &fScr)
    let fConst: u64 = DriverCapiDecl.lowerFloatConst(api, ct, fSrc, fToks, tyId: 19, tokIdx: 0)
    expect(fConst != 0)

    // Exercise DriverCapiOps.declareFileFns + emitFileBodies on a minimal binary IR function `add1(x) = x + 1`
    let src: Span<u8> = b"add1"
    var toks = Span<u64>(stack: 8)
    var scr = Span<u8>(stack: 16)
    let _tn: usize = AlLexer.tokenize(src, &toks, &scr)
    var fnMap = Span<u64>.allocate(count: 32_768)
    defer { fnMap.deallocate() }
    ct[31] = fnMap.rawPtr as u64
    var ir = Span<u64>(stack: 16)
    var bst = Span<u32>(stack: 32)
    LlvmBuilder.initialize(&bst)
    let p0Reg: u32 = LlvmBuilder.nextVirtualRegister(&bst)
    LlvmBuilder.push(&ir, &bst, LlvmOp.parameterBind, LlvmTy.i64, dst: p0Reg, lhs: 0, rhs: 0, aux: 0)
    let p0 = LlvmVal(reg: p0Reg, ty: LlvmTy.i64)
    let one: LlvmVal = LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64, 1)
    let sum: LlvmVal = LlvmBuilder.binop(&ir, &bst, LlvmOp.add, p0, one)
    LlvmBuilder.ret(&ir, &bst, sum, expected: LlvmTy.i64)
    let instCnt = bst[0] as usize
    var bin = Span<u64>(stack: 32)
    bin[0] = 0xA1F0 | ((5 as u64) << 32) | ((1 as u64) << 40)
    bin[1] = 0xFFFF_FFFF
    bin[2] = instCnt as u64
    bin[3] = 5
    bin[4] = 0
    for k in 0..(instCnt *% 2) { bin[5 +% k] = ir[k] }
    let binSlice: Span<u64> = bin[0..(5 +% instCnt *% 2)]
    DriverCapiOps.declareFileFns(api, ct, src, toks, binSlice, isShard: false, renameMain: false)
    var vregs = Span<u64>(stack: 32)
    var bbs = Span<u64>(stack: 16)
    var cpool = Span<u32>(stack: 16)
    var phis = Span<u64>(stack: 16)
    DriverCapiOps.emitFileBodies(api, &ct, src, toks, binSlice, renameMain: false, &vregs, &bbs, &cpool, &phis)
    expect(DriverCapiCore.c2(api[11], cm[1], "add1" as u64) != 0)
    expect(verifyAndDispose(lib, api, ctx: cm[0], modVal: cm[1], bld: ct[19]))
}

test "t933: DriverCapiNeon (x86_64/portable crypto + NEON kernels) & DriverCapiObjC verify cleanly under LLVMVerifyModule" {
    let lib: Str = DriverLlvm.openLibLlvm()
    expect((lib as u64) != 0)
    var api = Span<u64>(stack: 128)
    expect(DriverCapiRt.loadApi(lib, &api))

    // 1. Portable WASM/fallback kernels (initPortableAes, initPortablePmull, initPortableSha256, initPortableSha512, emitPortableDot/Tbl)
    var ctPort = Span<u64>(stack: 60)
    var cmPort = Span<u64>(stack: 2)
    expect(makeTestModule(lib, api, "capi_neon_port", shardMode: 32, &ctPort, &cmPort))
    expect(DriverCapiCore.c2(api[11], cmPort[1], "Simd16__aese" as u64) != 0)
    expect(DriverCapiCore.c2(api[11], cmPort[1], "Simd2__pmull" as u64) != 0)
    expect(DriverCapiCore.c2(api[11], cmPort[1], "Simd4__sha256h" as u64) != 0)
    expect(verifyAndDispose(lib, api, ctx: cmPort[0], modVal: cmPort[1], bld: ctPort[19]))

    // 2. x86_64 AES-NI + SHA-NI kernels + tryFuseX64AesEnc negative guard + DriverCapiObjC.defineHelper
    var ctX64 = Span<u64>(stack: 60)
    var cmX64 = Span<u64>(stack: 2)
    expect(makeTestModule(lib, api, "capi_neon_x64_objc", shardMode: 16, &ctX64, &cmX64))
    expect(DriverCapiCore.c2(api[11], cmX64[1], "Simd16__aesenc" as u64) != 0)
    var dummyBin = Span<u64>(stack: 8)
    var dummyVregs = Span<u64>(stack: 8)
    var dummyCp = Span<u32>(stack: 8)
    expect(DriverCapiNeon.tryFuseX64AesEnc(api, ctX64, dummyBin, k: 0, dummyVregs, dummyCp, cpCnt: 0, iw: 0) == 0)

    let clsFn: u64 = DriverCapiObjC.defineHelper(api, ctX64, "ObjC__cls")
    let msg0Fn: u64 = DriverCapiObjC.defineHelper(api, ctX64, "ObjC__msg0")
    let nsFn: u64 = DriverCapiObjC.defineHelper(api, ctX64, "ObjC__nsstring")
    let unkFn: u64 = DriverCapiObjC.defineHelper(api, ctX64, "ObjC__not_a_real_helper")
    expect(clsFn != 0 && msg0Fn != 0 && nsFn != 0 && unkFn == 0)
    expect(verifyAndDispose(lib, api, ctx: cmX64[0], modVal: cmX64[1], bld: ctX64[19]))
}
