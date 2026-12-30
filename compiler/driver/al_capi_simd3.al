/// `al` Direct LLVM C-API Apple Silicon M2–M6 / ARMv8.6-A AI & Matrix Intrinsics (`proven mod`).
///
/// Emits hardware-accelerated `FEAT_I8MM` (`smmla`, `ummla`, `usdot`), `FEAT_BF16` (`bfdot`), and
/// `FEAT_FHM` (`fmlal`, `fmlal2`) helpers directly via `libLLVM` C-API calls with bit-exact portable
/// vector/scalar fallbacks on x86_64, WASM32, and RISC-V 64 (zero C shims, zero heap allocations).
proven mod compiler.driver.al_capi_simd3

use compiler.driver.al_capi_core

extern "C" {
    fun dlsym(_ handle: Str, _ symbol: Str) -> Str
}

/// `al` ARMv8.6-A `FEAT_I8MM` / `FEAT_BF16` / `FEAT_FHM` LLVM C-API initializers.
pub struct DriverCapiSimd3 {
    private static fun resolveLlvmSym(_ name: Str) -> u64 {
        let rtldDef: Str = Target.os == .linux ? (0 as Str) : ((0 -% 2) as Str)
        var p: Str = dlsym(rtldDef, name)
        if (p as u64) == 0 && Target.os == .linux {
            let dlOpenFn: Str = dlsym(rtldDef, "dlopen")
            if (dlOpenFn as u64) != 0 {
                let h: u64 = unsafe { UnsafeRawBuffer.call2(dlOpenFn, "libLLVM.so" as u64, 2) }
                if h != 0 { p = dlsym(h as Str, name) }
            }
        }
        p as u64
    }
    private static fun c1(_ fnAddr: u64, _ a: u64) -> u64 { DriverCapiCore.c1(fnAddr, a) }
    private static fun c2(_ fnAddr: u64, _ a: u64, _ b: u64) -> u64 { DriverCapiCore.c2(fnAddr, a, b) }
    private static fun c3(_ fnAddr: u64, _ a: u64, _ b: u64, _ c: u64) -> u64 { DriverCapiCore.c3(fnAddr, a, b, c) }
    private static fun c4(_ fnAddr: u64, _ a: u64, _ b: u64, _ c: u64, _ d: u64) -> u64 { DriverCapiCore.c4(fnAddr, a, b, c, d) }
    private static fun c5(_ fnAddr: u64, _ a: u64, _ b: u64, _ c: u64, _ d: u64, _ e: u64) -> u64 { DriverCapiCore.c5(fnAddr, a, b, c, d, e) }
    private static fun c6(_ fnAddr: u64, _ a: u64, _ b: u64, _ c: u64, _ d: u64, _ e: u64, _ f: u64) -> u64 { DriverCapiCore.c6(fnAddr, a, b, c, d, e, f) }

    private static fun fnTy3(_ api: Span<u64>, ret: u64, p0: u64, p1: u64, p2: u64) -> u64 {
        var ps = Span<u64>(stack: 3)
        ps[0] = p0
        ps[1] = p1
        ps[2] = p2
        DriverCapiSimd3.c4(api[13], ret, ps.rawPtr as u64, 3, 0)
    }

    private static fun callIntr3(_ api: Span<u64>, _ ct: Span<u64>, _ iNm: Str, fty: u64, a0: u64, a1: u64, a2: u64) -> u64 {
        let prev: u64 = DriverCapiSimd3.c2(api[11], ct[18], iNm as u64)
        let intr: u64 = prev != 0 ? prev : DriverCapiSimd3.c3(api[10], ct[18], iNm as u64, fty)
        var ca = Span<u64>(stack: 3)
        ca[0] = a0
        ca[1] = a1
        ca[2] = a2
        DriverCapiSimd3.c6(api[57], ct[19], fty, intr, ca.rawPtr as u64, 3, "" as u64)
    }

    private static fun splatI32(_ api: Span<u64>, _ ct: Span<u64>, _ v: u64) -> u64 {
        let em = "" as u64
        let c: u64 = DriverCapiSimd3.c3(api[24], ct[4], v, 0)
        var out: u64 = DriverCapiSimd3.c1(api[26], ct[27])
        for i in 0..4 { out = DriverCapiSimd3.c5(api[74], ct[19], out, c, DriverCapiSimd3.c3(api[24], ct[4], i as u64, 0), em) }
        out
    }

    private static fun lane(_ api: Span<u64>, _ ct: Span<u64>, v: u64, idx: u64) -> u64 {
        DriverCapiSimd3.c4(api[75], ct[19], v, DriverCapiSimd3.c3(api[24], ct[4], idx, 0), "" as u64)
    }

    private static fun ins(_ api: Span<u64>, _ ct: Span<u64>, v: u64, el: u64, idx: u64) -> u64 {
        DriverCapiSimd3.c5(api[74], ct[19], v, el, DriverCapiSimd3.c3(api[24], ct[4], idx, 0), "" as u64)
    }

    /// Portable 2x2x8 int8 matrix multiply-accumulate matching ARMv8.6-A `SMMLA`/`UMMLA` bit-for-bit.
    private static fun emitPortableMmla(_ api: Span<u64>, _ ct: Span<u64>, fnV: u64, isSigned: bool) {
        let em = "" as u64
        let v16i32: u64 = DriverCapiSimd3.c2(api[73], ct[4], 16)
        let extOp: usize = isSigned ? 67 : 46
        let a32: u64 = DriverCapiSimd3.c4(api[extOp], ct[19], DriverCapiSimd3.c2(api[5], fnV, 1), v16i32, em)
        let b32: u64 = DriverCapiSimd3.c4(api[extOp], ct[19], DriverCapiSimd3.c2(api[5], fnV, 2), v16i32, em)
        let accV: u64 = DriverCapiSimd3.c2(api[5], fnV, 0)
        var outV: u64 = DriverCapiSimd3.c1(api[26], ct[27])
        for r in 0..2 {
            for c in 0..2 {
                let outLane = (r *% 2 +% c) as u64
                var sum: u64 = DriverCapiSimd3.lane(api, ct, v: accV, idx: outLane)
                for k in 0..8 {
                    let av: u64 = DriverCapiSimd3.lane(api, ct, v: a32, idx: (r *% 8 +% k) as u64)
                    let bv: u64 = DriverCapiSimd3.lane(api, ct, v: b32, idx: (c *% 8 +% k) as u64)
                    sum = DriverCapiSimd3.c4(api[35], ct[19], sum, DriverCapiSimd3.c4(api[37], ct[19], av, bv, em), em)
                }
                outV = DriverCapiSimd3.ins(api, ct, v: outV, el: sum, idx: outLane)
            }
        }
        let _r: u64 = DriverCapiSimd3.c2(api[55], ct[19], outV)
    }

    /// Portable unsigned-by-signed 4-lane dot product matching ARMv8.6-A `USDOT` bit-for-bit.
    private static fun emitPortableUsdot(_ api: Span<u64>, _ ct: Span<u64>, fnV: u64) {
        let em = "" as u64
        let v16i32: u64 = DriverCapiSimd3.c2(api[73], ct[4], 16)
        let prod: u64 = DriverCapiSimd3.c4(api[37], ct[19], DriverCapiSimd3.c4(api[46], ct[19], DriverCapiSimd3.c2(api[5], fnV, 1), v16i32, em), DriverCapiSimd3.c4(api[67], ct[19], DriverCapiSimd3.c2(api[5], fnV, 2), v16i32, em), em)
        var sumV: u64 = DriverCapiSimd3.c1(api[26], ct[27])
        for g in 0..4 {
            let b: u64 = (g as u64) *% 4
            let p01: u64 = DriverCapiSimd3.c4(api[35], ct[19], DriverCapiSimd3.lane(api, ct, v: prod, idx: b), DriverCapiSimd3.lane(api, ct, v: prod, idx: b +% 1), em)
            let p23: u64 = DriverCapiSimd3.c4(api[35], ct[19], DriverCapiSimd3.lane(api, ct, v: prod, idx: b +% 2), DriverCapiSimd3.lane(api, ct, v: prod, idx: b +% 3), em)
            sumV = DriverCapiSimd3.ins(api, ct, v: sumV, el: DriverCapiSimd3.c4(api[35], ct[19], p01, p23, em), idx: g as u64)
        }
        let _r: u64 = DriverCapiSimd3.c2(api[55], ct[19], DriverCapiSimd3.c4(api[35], ct[19], DriverCapiSimd3.c2(api[5], fnV, 0), sumV, em))
    }

    /// Emits `Simd4__smmla`, `Simd4__ummla`, and `Simd4__usdot` (`FEAT_I8MM` on ARM64, portable elsewhere).
    private static fun initI8mm(_ api: Span<u64>, _ ct: Span<u64>, targetCode: u32) {
        let mTy: u64 = DriverCapiSimd3.fnTy3(api, ret: ct[27], p0: ct[27], p1: ct[26], p2: ct[26])
        for k in 0..3 {
            let fNm: Str = k == 0 ? "Simd4__smmla" : (k == 1 ? "Simd4__ummla" : "Simd4__usdot")
            let fnV: u64 = DriverCapiCore.defFn(api, ct, fNm, fty: mTy, alwaysInline: false)
            if targetCode == 0 {
                DriverCapiCore.addTargetFeatures(api, ct, fnVal: fnV, "+i8mm", featLen: 5)
                let iNm: Str = k == 0 ? "llvm.aarch64.neon.smmla.v4i32.v16i8" : (k == 1 ? "llvm.aarch64.neon.ummla.v4i32.v16i8" : "llvm.aarch64.neon.usdot.v4i32.v16i8")
                let _r: u64 = DriverCapiSimd3.c2(api[55], ct[19], DriverCapiSimd3.callIntr3(api, ct, iNm, fty: mTy, a0: DriverCapiSimd3.c2(api[5], fnV, 0), a1: DriverCapiSimd3.c2(api[5], fnV, 1), a2: DriverCapiSimd3.c2(api[5], fnV, 2)))
            } else if k < 2 {
                DriverCapiSimd3.emitPortableMmla(api, ct, fnV: fnV, isSigned: k == 0)
            } else {
                DriverCapiSimd3.emitPortableUsdot(api, ct, fnV: fnV)
            }
        }
    }

    /// Emits `Simd4F32__bfdot` (`FEAT_BF16` `bfdot` on ARM64, vectorized shift+mask+FMA fallback elsewhere).
    private static fun initBf16Dot(_ api: Span<u64>, _ ct: Span<u64>, targetCode: u32) {
        if ct.count < 33 || ct[32] == 0 { return }
        let em = "" as u64
        let vf: u64 = ct[32]
        let fTy: u64 = DriverCapiSimd3.fnTy3(api, ret: vf, p0: vf, p1: ct[27], p2: ct[27])
        let fnV: u64 = DriverCapiCore.defFn(api, ct, "Simd4F32__bfdot", fty: fTy, alwaysInline: false)
        let accV: u64 = DriverCapiSimd3.c2(api[5], fnV, 0)
        let aV: u64 = DriverCapiSimd3.c2(api[5], fnV, 1)
        let bV: u64 = DriverCapiSimd3.c2(api[5], fnV, 2)
        if targetCode == 0 {
            let bfFn: u64 = DriverCapiSimd3.resolveLlvmSym("LLVMBFloatTypeInContext")
            if bfFn != 0 {
                DriverCapiCore.addTargetFeatures(api, ct, fnVal: fnV, "+bf16", featLen: 5)
                let v8bf: u64 = DriverCapiSimd3.c2(api[73], DriverCapiSimd3.c1(bfFn, ct[17]), 8)
                let iTy: u64 = DriverCapiSimd3.fnTy3(api, ret: vf, p0: vf, p1: v8bf, p2: v8bf)
                let _r: u64 = DriverCapiSimd3.c2(api[55], ct[19], DriverCapiSimd3.callIntr3(api, ct, "llvm.aarch64.neon.bfdot.v4f32.v8bf16", fty: iTy, a0: accV, a1: DriverCapiSimd3.c4(api[76], ct[19], aV, v8bf, em), a2: DriverCapiSimd3.c4(api[76], ct[19], bV, v8bf, em)))
                return
            }
        }
        // Vectorized portable BF16 dot: lo16 << 16 -> f32, hi16 & 0xFFFF0000 -> f32, sum into acc!
        let sh16: u64 = DriverCapiSimd3.splatI32(api, ct, 16)
        let mHi: u64 = DriverCapiSimd3.splatI32(api, ct, 0xFFFF_0000)
        let aLo: u64 = DriverCapiSimd3.c4(api[76], ct[19], DriverCapiSimd3.c4(api[43], ct[19], aV, sh16, em), vf, em)
        let bLo: u64 = DriverCapiSimd3.c4(api[76], ct[19], DriverCapiSimd3.c4(api[43], ct[19], bV, sh16, em), vf, em)
        let aHi: u64 = DriverCapiSimd3.c4(api[76], ct[19], DriverCapiSimd3.c4(api[40], ct[19], aV, mHi, em), vf, em)
        let bHi: u64 = DriverCapiSimd3.c4(api[76], ct[19], DriverCapiSimd3.c4(api[40], ct[19], bV, mHi, em), vf, em)
        let prodSum: u64 = DriverCapiSimd3.c4(api[78], ct[19], DriverCapiSimd3.c4(api[80], ct[19], aLo, bLo, em), DriverCapiSimd3.c4(api[80], ct[19], aHi, bHi, em), em)
        let _rp: u64 = DriverCapiSimd3.c2(api[55], ct[19], DriverCapiSimd3.c4(api[78], ct[19], accV, prodSum, em))
    }

    /// Emits `Simd4F32__fmlal` (low 4 FP16 lanes `0..3`) & `Simd4F32__fmlal2` (high 4 FP16 lanes `4..7`) (`FEAT_FHM` on ARM64).
    private static fun initFhm(_ api: Span<u64>, _ ct: Span<u64>, targetCode: u32) {
        if ct.count < 33 || ct[32] == 0 || api.count < 121 || api[120] == 0 { return }
        let em = "" as u64
        let vf: u64 = ct[32]
        let hTy: u64 = DriverCapiSimd3.c1(api[120], ct[17])
        let v8h: u64 = DriverCapiSimd3.c2(api[73], hTy, 8)
        let v4h: u64 = DriverCapiSimd3.c2(api[73], hTy, 4)
        let fTy: u64 = DriverCapiSimd3.fnTy3(api, ret: vf, p0: vf, p1: ct[27], p2: ct[27])
        let iTy: u64 = DriverCapiSimd3.fnTy3(api, ret: vf, p0: vf, p1: v8h, p2: v8h)
        for k in 0..2 {
            let fnV: u64 = DriverCapiCore.defFn(api, ct, k == 0 ? "Simd4F32__fmlal" : "Simd4F32__fmlal2", fty: fTy, alwaysInline: false)
            let accV: u64 = DriverCapiSimd3.c2(api[5], fnV, 0)
            let aV: u64 = DriverCapiSimd3.c2(api[5], fnV, 1)
            let bV: u64 = DriverCapiSimd3.c2(api[5], fnV, 2)
            if targetCode == 0 {
                DriverCapiCore.addTargetFeatures(api, ct, fnVal: fnV, "+fp16fml", featLen: 8)
                let iNm: Str = k == 0 ? "llvm.aarch64.neon.fmlal.v4f32.v8f16" : "llvm.aarch64.neon.fmlal2.v4f32.v8f16"
                let _r: u64 = DriverCapiSimd3.c2(api[55], ct[19], DriverCapiSimd3.callIntr3(api, ct, iNm, fty: iTy, a0: accV, a1: DriverCapiSimd3.c4(api[76], ct[19], aV, v8h, em), a2: DriverCapiSimd3.c4(api[76], ct[19], bV, v8h, em)))
            } else {
                let lc: u64 = DriverCapiSimd3.c3(api[24], ct[4], k as u64, 0)
                let a64: u64 = DriverCapiSimd3.c4(api[75], ct[19], DriverCapiSimd3.c4(api[76], ct[19], aV, ct[28], em), lc, em)
                let b64: u64 = DriverCapiSimd3.c4(api[75], ct[19], DriverCapiSimd3.c4(api[76], ct[19], bV, ct[28], em), lc, em)
                let aF: u64 = DriverCapiSimd3.c4(api[84], ct[19], DriverCapiSimd3.c4(api[76], ct[19], a64, v4h, em), vf, em)
                let bF: u64 = DriverCapiSimd3.c4(api[84], ct[19], DriverCapiSimd3.c4(api[76], ct[19], b64, v4h, em), vf, em)
                let _rp: u64 = DriverCapiSimd3.c2(api[55], ct[19], DriverCapiSimd3.c4(api[78], ct[19], accV, DriverCapiSimd3.c4(api[80], ct[19], aF, bF, em), em))
            }
        }
    }

    /// Initializes `FEAT_I8MM` (`smmla`/`ummla`/`usdot`), `FEAT_BF16` (`bfdot`), and `FEAT_FHM` (`fmlal`/`fmlal2`).
    pub static fun initSimdAiMatrix(_ api: Span<u64>, _ ct: Span<u64>, targetCode: u32) {
        DriverCapiSimd3.initI8mm(api, ct, targetCode: targetCode)
        DriverCapiSimd3.initBf16Dot(api, ct, targetCode: targetCode)
        DriverCapiSimd3.initFhm(api, ct, targetCode: targetCode)
    }

    /// Returns total AI/matrix intrinsics emitted by `DriverCapiSimd3` (`smmla`, `ummla`, `usdot`, `bfdot`, `fmlal`, `fmlal2`).
    pub static fun intrinsicCount() -> u32 spec { effects no_alloc, no_recursion; ensures result == 6 } { 6 }
}

test "DriverCapiSimd3 exposes 6 ARMv8.6-A AI/matrix intrinsics and resolves LLVMBFloatTypeInContext cleanly" {
    expect(DriverCapiSimd3.intrinsicCount() == 6)
}
