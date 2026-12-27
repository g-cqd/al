/// Direct Unit & In-Memory LLVM C-API Verification Suite for Runtime, Bench, Buf, Core, Interp & SIMD (`BSOTA-47 W62-E`, `t933`).
///
/// Directly covers:
/// - `compiler.driver.al_capi_rt` (`DriverCapiRt`)
/// - `compiler.driver.al_capi_rt_bench` (`DriverCapiRtBench`)
/// - `compiler.driver.al_capi_rt_buf` (`DriverCapiRtBuf`)
/// - `compiler.driver.al_capi_rt_core` (`DriverCapiRtCore`)
/// - `compiler.driver.al_capi_rt_interp` (`DriverCapiRtInterp`)
/// - `compiler.driver.al_capi_simd` (`DriverCapiSimd`)
/// - `compiler.driver.al_capi_simd2` (`DriverCapiSimd2`)
mod compiler.tests.t_driver_capi_rt_coverage

use compiler.driver.al_capi_core
use compiler.driver.al_capi_rt
use compiler.driver.al_capi_rt_bench
use compiler.driver.al_capi_rt_buf
use compiler.driver.al_capi_rt_core
use compiler.driver.al_capi_rt_interp
use compiler.driver.al_capi_simd
use compiler.driver.al_capi_simd2
use compiler.driver.al_fs
use compiler.driver.al_llvm

extern "C" {
    fun dlsym(_ handle: Str, _ sym: Str) -> Str
}

private fun verifyAndDisposeRt(_ lib: Str, _ api: Span<u64>, ctx: u64, modVal: u64, bld: u64) -> bool {
    var vMsg = Span<u64>(stack: 2)
    let ok: bool = (DriverCapiCore.c3(api[62], modVal, 2, vMsg.rawPtr as u64) & 0xFFFF_FFFF) == 0
    if vMsg[0] != 0 { let _dm: u64 = DriverCapiCore.c1(api[63], vMsg[0]) }
    if bld != 0 { let _db: u64 = DriverCapiCore.c1(api[2], bld) }
    let _dmd: u64 = unsafe { UnsafeRawBuffer.call1(dlsym(lib, "LLVMDisposeModule"), modVal) }
    let _dctx: u64 = unsafe { UnsafeRawBuffer.call1(dlsym(lib, "LLVMContextDispose"), ctx) }
    ok
}

test "t933: DriverCapiRt & DriverCapiRtCore pure helpers (formatTestSym, isScalarNoundef, bodyHasBackEdge)" {
    var symBuf = Span<u8>(stack: 48)
    DriverCapiRt.formatTestName(testId: 0, &symBuf)
    expect(DriverFS.strEquals(symBuf.ptr, "__al_test_0"))
    DriverCapiRt.formatTestName(testId: 19, &symBuf)
    expect(DriverFS.strEquals(symBuf.ptr, "__al_test_19"))
    DriverCapiRt.formatTestSym(testId: 7, isTitle: true, &symBuf)
    expect(DriverFS.strEquals(symBuf.ptr, "__al_test_title_7"))

    expect(DriverCapiRtCore.isScalarNoundef(1) && DriverCapiRtCore.isScalarNoundef(5))
    expect(DriverCapiRtCore.isScalarNoundef(14) && DriverCapiRtCore.isScalarNoundef(17))
    expect(!DriverCapiRtCore.isScalarNoundef(0) && !DriverCapiRtCore.isScalarNoundef(6) && !DriverCapiRtCore.isScalarNoundef(13))

    // Straight-line IR: label 1 then forward br to label 2 -> no back-edge
    var fwdBin = Span<u64>(stack: 8)
    fwdBin[0] = 30 | ((1 as u64) << 16)
    fwdBin[2] = 28 | ((2 as u64) << 16)
    fwdBin[4] = 30 | ((2 as u64) << 16)
    expect(!DriverCapiRtCore.bodyHasBackEdge(fwdBin, instCnt: 3))

    // Loop IR: label 1 followed by br back to label 1 -> back-edge detected
    var loopBin = Span<u64>(stack: 6)
    loopBin[0] = 30 | ((1 as u64) << 16)
    loopBin[2] = 28 | ((1 as u64) << 16)
    expect(DriverCapiRtCore.bodyHasBackEdge(loopBin, instCnt: 2))
}

test "t933: DriverCapiRtCore + RtBench + RtBuf + RtInterp emit verified runtime helpers (64-bit, DMP split & UBSan)" {
    let lib: Str = DriverLlvm.openLibLlvm()
    expect((lib as u64) != 0)
    var api = Span<u64>(stack: 128)
    expect(DriverCapiRtCore.loadApi(lib, &api))

    let ctx: u64 = unsafe { UnsafeRawBuffer.call0(dlsym(lib, "LLVMContextCreate")) }
    expect(ctx != 0)
    let modVal: u64 = DriverCapiRtCore.c2(api[0], "capi_rt_full" as u64, ctx)
    expect(modVal != 0)

    var ct = Span<u64>(stack: 60)
    // shardMode bits: 128 (splitDmp) | 256 (UBSan trap)
    DriverCapiRt.initModule(api, ctx: ctx, modVal: modVal, shardMode: 384, &ct)

    // Verify DriverCapiRtBench, DriverCapiRtBuf, DriverCapiRtInterp, DriverCapiSimd, DriverCapiSimd2 all defined their symbols
    expect(DriverCapiRtCore.c2(api[11], modVal, "__al_bench_alloc_stat" as u64) != 0)
    expect(DriverCapiRtCore.c2(api[11], modVal, "UnsafeRawBuffer__load_u64" as u64) != 0)
    expect(DriverCapiRtCore.c2(api[11], modVal, "HeapBuf__alloc" as u64) != 0)
    expect(DriverCapiRtCore.c2(api[11], modVal, "HeapBuf__free" as u64) != 0)
    expect(DriverCapiRtCore.c2(api[11], modVal, "__al_interp_new" as u64) != 0)
    expect(DriverCapiRtCore.c2(api[11], modVal, "__al_interp_f64_fixed" as u64) != 0)
    expect(DriverCapiRtCore.c2(api[11], modVal, "__al_smul_sat_i128" as u64) != 0)
    expect(DriverCapiRtCore.c2(api[11], modVal, "Simd4__make" as u64) != 0)
    expect(DriverCapiRtCore.c2(api[11], modVal, "Simd2__make" as u64) != 0)
    expect(DriverCapiRtCore.c2(api[11], modVal, "Simd16__xor" as u64) != 0)

    // Exercise DriverCapiRtCore.attachFnAttrs + freezeValue + emitLifetimeCall + DriverCapiRt.emitTestMain
    var ps = Span<u64>(stack: 2)
    ps[0] = ct[5]
    let fty: u64 = DriverCapiRtCore.c4(api[13], ct[5], ps.rawPtr as u64, 1, 0)
    let fnVal: u64 = DriverCapiRtCore.defineInternalFn(api, ct, "__test_attr_freeze", fty: fty)
    DriverCapiRtCore.attachFnAttrs(api, ct, fnVal: fnVal, flags: 64, retId: 5, pLim: 1, w3: 5, w4: 0, w5: 0)
    let frozen: u64 = DriverCapiRtCore.freezeValue(api, ct, val: DriverCapiRtCore.c2(api[5], fnVal, 0))
    let _rf: u64 = DriverCapiRtCore.c2(api[55], ct[19], frozen)

    // Emit a zero-test synthetic runner via DriverCapiRt.emitTestMain (uses DriverCapiRtBuf.emitTestSummaryAndRet)
    DriverCapiRt.emitTestMain(api, ct, totalTests: 0, "__al_test_runner_smoke")
    expect(DriverCapiRtCore.c2(api[11], modVal, "__al_test_runner_smoke" as u64) != 0)
    expect(verifyAndDisposeRt(lib, api, ctx: ctx, modVal: modVal, bld: ct[19]))
}

test "t933: standalone DriverCapiRtBench, DriverCapiRtBuf, DriverCapiRtInterp, DriverCapiSimd & DriverCapiSimd2 verify in isolation" {
    let lib: Str = DriverLlvm.openLibLlvm()
    expect((lib as u64) != 0)
    var api = Span<u64>(stack: 128)
    expect(DriverCapiRtCore.loadApi(lib, &api))

    let ctx: u64 = unsafe { UnsafeRawBuffer.call0(dlsym(lib, "LLVMContextCreate")) }
    expect(ctx != 0)
    let modVal: u64 = DriverCapiRtCore.c2(api[0], "capi_rt_isolated" as u64, ctx)
    expect(modVal != 0)

    var ct = Span<u64>(stack: 60)
    DriverCapiRtCore.initBaseTypes(api, ctx: ctx, modVal: modVal, shardMode: 0, &ct)

    // Standalone Bench counters + StringEq + Calloc decl
    var gs = Span<u64>(stack: 4)
    DriverCapiRtBench.initCounters(api, ct, &gs)
    expect(gs[0] != 0 && gs[1] != 0 && gs[2] != 0 && gs[3] != 0)
    DriverCapiRtBench.initStringEq(api, ct, is32: false)
    var calTyOut = Span<u64>(stack: 1)
    let calFn: u64 = DriverCapiRtBench.declareCallocI64(api, ct, is32: false, &calTyOut)
    expect(calFn != 0 && calTyOut[0] != 0)

    // Standalone free decl + DriverCapiRtInterp.initInterp
    var fp = Span<u64>(stack: 1)
    fp[0] = ct[6]
    let frTy: u64 = DriverCapiRtCore.c4(api[13], ct[0], fp.rawPtr as u64, 1, 0)
    let frFn: u64 = DriverCapiRtCore.c3(api[10], modVal, "free" as u64, frTy)
    DriverCapiRtInterp.initInterp(api, ct, calTy: calTyOut[0], calFn: calFn, frTy: frTy, frFn: frFn, is32: false)

    // Standalone DriverCapiRtBuf (declare llvm.trap first for bounds checks, then demoted atomics + float/u16 + internal zero global)
    let trapTy: u64 = DriverCapiRtCore.c4(api[13], ct[0], 0, 0, 0)
    let _trapFn: u64 = DriverCapiRtCore.c3(api[10], modVal, "llvm.trap" as u64, trapTy)
    DriverCapiRtBuf.initAtomicOps(api, ct, demote: true)
    DriverCapiRtBuf.initRawBufFloatAndU16(api, ct)
    let zg: u64 = DriverCapiRtBuf.makeInternalZeroGlobal(api, ct, ct[5], "__test_zero_g", align: 8)
    expect(zg != 0)

    // Standalone DriverCapiSimd & DriverCapiSimd2 (portable targetCode = 2)
    DriverCapiSimd.initSimd4(api, ct, targetCode: 2)
    DriverCapiSimd2.initSimd2AndAes(api, ct, targetCode: 2)
    expect(DriverCapiRtCore.c2(api[11], modVal, "Simd4__rotl" as u64) != 0)
    expect(DriverCapiRtCore.c2(api[11], modVal, "Simd2__bswap" as u64) != 0)
    expect(verifyAndDisposeRt(lib, api, ctx: ctx, modVal: modVal, bld: ct[19]))
}
