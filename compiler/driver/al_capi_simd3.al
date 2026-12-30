/// `al` Direct LLVM C-API Apple Silicon M2–M6 / ARMv8.6-A AI & Matrix Intrinsics (`proven mod`).
///
/// Emits hardware-accelerated `FEAT_I8MM` (`smmla`, `ummla`, `usdot`), `FEAT_BF16` (`bfdot`), and
/// `FEAT_FHM` (`fmlal`, `fmlal2`) helpers directly via `libLLVM` C-API calls with bit-exact portable
/// vector/scalar fallbacks on x86_64, WASM32, and RISC-V 64 (zero C shims, zero heap allocations).
proven mod compiler.driver.al_capi_simd3

use compiler.abi.wire
use compiler.ast.arena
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

    private static fun fnTy2(_ api: Span<u64>, ret: u64, p0: u64, p1: u64) -> u64 {
        var ps = Span<u64>(stack: 2)
        ps[0] = p0
        ps[1] = p1
        DriverCapiSimd3.c4(api[13], ret, ps.rawPtr as u64, 2, 0)
    }

    private static fun callIntr2(_ api: Span<u64>, _ ct: Span<u64>, _ iNm: Str, fty: u64, a0: u64, a1: u64) -> u64 {
        let prev: u64 = DriverCapiSimd3.c2(api[11], ct[18], iNm as u64)
        let intr: u64 = prev != 0 ? prev : DriverCapiSimd3.c3(api[10], ct[18], iNm as u64, fty)
        var ca = Span<u64>(stack: 2)
        ca[0] = a0
        ca[1] = a1
        DriverCapiSimd3.c6(api[57], ct[19], fty, intr, ca.rawPtr as u64, 2, "" as u64)
    }

    private static fun splatVec(_ api: Span<u64>, _ ct: Span<u64>, vecTy: u64, elemTy: u64, lanes: usize, _ v: u64) -> u64 {
        let em = "" as u64
        let c: u64 = DriverCapiSimd3.c3(api[24], elemTy, v, 0)
        var out: u64 = DriverCapiSimd3.c1(api[26], vecTy)
        for i in 0..lanes { out = DriverCapiSimd3.c5(api[74], ct[19], out, c, DriverCapiSimd3.c3(api[24], ct[4], i as u64, 0), em) }
        out
    }

    private static fun splatI32(_ api: Span<u64>, _ ct: Span<u64>, _ v: u64) -> u64 {
        DriverCapiSimd3.splatVec(api, ct, vecTy: ct[27], elemTy: ct[4], lanes: 4, v)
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
            let fnV: u64 = DriverCapiCore.defFn(api, ct, fNm, fty: mTy, alwaysInline: true)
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
        let fnV: u64 = DriverCapiCore.defFn(api, ct, "Simd4F32__bfdot", fty: fTy, alwaysInline: true)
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
            let fnV: u64 = DriverCapiCore.defFn(api, ct, k == 0 ? "Simd4F32__fmlal" : "Simd4F32__fmlal2", fty: fTy, alwaysInline: true)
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

    private static fun bf16ElemAsF32(_ api: Span<u64>, _ ct: Span<u64>, vec4: u64, idx: usize) -> u64 {
        let em = "" as u64
        let w: u64 = DriverCapiSimd3.lane(api, ct, v: vec4, idx: (idx >> 1) as u64)
        let bits: u64 = (idx & 1) == 0
            ? DriverCapiSimd3.c4(api[43], ct[19], w, DriverCapiSimd3.c3(api[24], ct[4], 16, 0), em)
            : DriverCapiSimd3.c4(api[40], ct[19], w, DriverCapiSimd3.c3(api[24], ct[4], 0xFFFF_0000, 0), em)
        DriverCapiSimd3.c4(api[76], ct[19], bits, ct[24], em)
    }

    /// Emits `Simd4F32__bfmmla` (`FEAT_BF16` 2x2x4 matrix multiply-accumulate on ARM64, portable elsewhere).
    private static fun initBf16Mmla(_ api: Span<u64>, _ ct: Span<u64>, targetCode: u32) {
        if ct.count < 33 || ct[32] == 0 { return }
        let em = "" as u64
        let vf: u64 = ct[32]
        let fTy: u64 = DriverCapiSimd3.fnTy3(api, ret: vf, p0: vf, p1: ct[27], p2: ct[27])
        let fnV: u64 = DriverCapiCore.defFn(api, ct, "Simd4F32__bfmmla", fty: fTy, alwaysInline: true)
        let accV: u64 = DriverCapiSimd3.c2(api[5], fnV, 0)
        let aV: u64 = DriverCapiSimd3.c2(api[5], fnV, 1)
        let bV: u64 = DriverCapiSimd3.c2(api[5], fnV, 2)
        if targetCode == 0 {
            let bfFn: u64 = DriverCapiSimd3.resolveLlvmSym("LLVMBFloatTypeInContext")
            if bfFn != 0 {
                DriverCapiCore.addTargetFeatures(api, ct, fnVal: fnV, "+bf16", featLen: 5)
                let v8bf: u64 = DriverCapiSimd3.c2(api[73], DriverCapiSimd3.c1(bfFn, ct[17]), 8)
                let iTy: u64 = DriverCapiSimd3.fnTy3(api, ret: vf, p0: vf, p1: v8bf, p2: v8bf)
                let _r: u64 = DriverCapiSimd3.c2(api[55], ct[19], DriverCapiSimd3.callIntr3(api, ct, "llvm.aarch64.neon.bfmmla", fty: iTy, a0: accV, a1: DriverCapiSimd3.c4(api[76], ct[19], aV, v8bf, em), a2: DriverCapiSimd3.c4(api[76], ct[19], bV, v8bf, em)))
                return
            }
        }
        var outV: u64 = DriverCapiSimd3.c1(api[26], vf)
        for r in 0..2 {
            for c in 0..2 {
                let outLane = (r *% 2 +% c) as u64
                var sum: u64 = DriverCapiSimd3.lane(api, ct, v: accV, idx: outLane)
                for k in 0..4 {
                    let av: u64 = DriverCapiSimd3.bf16ElemAsF32(api, ct, vec4: aV, idx: r *% 4 +% k)
                    let bv: u64 = DriverCapiSimd3.bf16ElemAsF32(api, ct, vec4: bV, idx: c *% 4 +% k)
                    sum = DriverCapiSimd3.c4(api[78], ct[19], sum, DriverCapiSimd3.c4(api[80], ct[19], av, bv, em), em)
                }
                outV = DriverCapiSimd3.ins(api, ct, v: outV, el: sum, idx: outLane)
            }
        }
        let _rp: u64 = DriverCapiSimd3.c2(api[55], ct[19], outV)
    }

    /// Emits `Simd2__bcax` (`a ^ (b & ~c)`) & `Simd2__rax1` (`a ^ rotl64(b, 1)`) (`FEAT_SHA3` on ARM64).
    private static fun initSha3Crypto(_ api: Span<u64>, _ ct: Span<u64>, targetCode: u32) {
        let em = "" as u64
        let v2: u64 = ct[28]
        let t3: u64 = DriverCapiSimd3.fnTy3(api, ret: v2, p0: v2, p1: v2, p2: v2)
        let fBc: u64 = DriverCapiCore.defFn(api, ct, "Simd2__bcax", fty: t3, alwaysInline: true)
        let ba: u64 = DriverCapiSimd3.c2(api[5], fBc, 0)
        let bb: u64 = DriverCapiSimd3.c2(api[5], fBc, 1)
        let bc: u64 = DriverCapiSimd3.c2(api[5], fBc, 2)
        if targetCode == 0 {
            DriverCapiCore.addTargetFeatures(api, ct, fnVal: fBc, "+sha3", featLen: 5)
            let _rb: u64 = DriverCapiSimd3.c2(api[55], ct[19], DriverCapiSimd3.callIntr3(api, ct, "llvm.aarch64.crypto.bcaxu.v2i64", fty: t3, a0: ba, a1: bb, a2: bc))
        } else {
            let notC: u64 = DriverCapiSimd3.c4(api[42], ct[19], bc, DriverCapiSimd3.splatVec(api, ct, vecTy: v2, elemTy: ct[5], lanes: 2, 0xFFFF_FFFF_FFFF_FFFF), em)
            let _rbp: u64 = DriverCapiSimd3.c2(api[55], ct[19], DriverCapiSimd3.c4(api[42], ct[19], ba, DriverCapiSimd3.c4(api[40], ct[19], bb, notC, em), em))
        }
        let t2: u64 = DriverCapiSimd3.fnTy2(api, ret: v2, p0: v2, p1: v2)
        let fRx: u64 = DriverCapiCore.defFn(api, ct, "Simd2__rax1", fty: t2, alwaysInline: true)
        let ra: u64 = DriverCapiSimd3.c2(api[5], fRx, 0)
        let rb: u64 = DriverCapiSimd3.c2(api[5], fRx, 1)
        if targetCode == 0 {
            DriverCapiCore.addTargetFeatures(api, ct, fnVal: fRx, "+sha3", featLen: 5)
            let _rr: u64 = DriverCapiSimd3.c2(api[55], ct[19], DriverCapiSimd3.callIntr2(api, ct, "llvm.aarch64.crypto.rax1", fty: t2, a0: ra, a1: rb))
        } else {
            let sh1: u64 = DriverCapiSimd3.c4(api[43], ct[19], rb, DriverCapiSimd3.splatVec(api, ct, vecTy: v2, elemTy: ct[5], lanes: 2, 1), em)
            let sh63: u64 = DriverCapiSimd3.c4(api[44], ct[19], rb, DriverCapiSimd3.splatVec(api, ct, vecTy: v2, elemTy: ct[5], lanes: 2, 63), em)
            let _rrp: u64 = DriverCapiSimd3.c2(api[55], ct[19], DriverCapiSimd3.c4(api[42], ct[19], ra, DriverCapiSimd3.c4(api[41], ct[19], sh1, sh63, em), em))
        }
    }

    /// Emits `Simd4__sqrdmlah` (`FEAT_RDM` Q31 saturating rounding doubling multiply-accumulate on ARM64).
    private static fun initRdmSqrdmlah(_ api: Span<u64>, _ ct: Span<u64>, targetCode: u32) {
        let em = "" as u64
        let v4: u64 = ct[27]
        let t3: u64 = DriverCapiSimd3.fnTy3(api, ret: v4, p0: v4, p1: v4, p2: v4)
        let fnV: u64 = DriverCapiCore.defFn(api, ct, "Simd4__sqrdmlah", fty: t3, alwaysInline: true)
        let accV: u64 = DriverCapiSimd3.c2(api[5], fnV, 0)
        let aV: u64 = DriverCapiSimd3.c2(api[5], fnV, 1)
        let bV: u64 = DriverCapiSimd3.c2(api[5], fnV, 2)
        if targetCode == 0 {
            DriverCapiCore.addTargetFeatures(api, ct, fnVal: fnV, "+rdm", featLen: 4)
            let _r: u64 = DriverCapiSimd3.c2(api[55], ct[19], DriverCapiSimd3.callIntr3(api, ct, "llvm.aarch64.neon.sqrdmlah.v4i32", fty: t3, a0: accV, a1: aV, a2: bV))
            return
        }
        // Exact overflow-free Q31 vector path in <4 x i64>: ((acc << 31) + a*b + 2^30) >> 31, clamped to [INT32_MIN, INT32_MAX].
        let v4i64: u64 = DriverCapiSimd3.c2(api[73], ct[5], 4)
        let sh31: u64 = DriverCapiSimd3.splatVec(api, ct, vecTy: v4i64, elemTy: ct[5], lanes: 4, 31)
        let rnd: u64 = DriverCapiSimd3.splatVec(api, ct, vecTy: v4i64, elemTy: ct[5], lanes: 4, 0x4000_0000)
        let acc64: u64 = DriverCapiSimd3.c4(api[67], ct[19], accV, v4i64, em)
        let prod: u64 = DriverCapiSimd3.c4(api[37], ct[19], DriverCapiSimd3.c4(api[67], ct[19], aV, v4i64, em), DriverCapiSimd3.c4(api[67], ct[19], bV, v4i64, em), em)
        let sum64: u64 = DriverCapiSimd3.c4(api[35], ct[19], DriverCapiSimd3.c4(api[35], ct[19], DriverCapiSimd3.c4(api[43], ct[19], acc64, sh31, em), prod, em), rnd, em)
        let q: u64 = DriverCapiSimd3.c4(api[66], ct[19], sum64, sh31, em)
        let i32Max: u64 = DriverCapiSimd3.splatVec(api, ct, vecTy: v4i64, elemTy: ct[5], lanes: 4, 0x7FFF_FFFF)
        let i32Min: u64 = DriverCapiSimd3.splatVec(api, ct, vecTy: v4i64, elemTy: ct[5], lanes: 4, 0xFFFF_FFFF_8000_0000)
        let cHi: u64 = DriverCapiSimd3.c5(api[61], ct[19], DriverCapiSimd3.c5(api[45], ct[19], 38, q, i32Max, em), i32Max, q, em)
        let clamped: u64 = DriverCapiSimd3.c5(api[61], ct[19], DriverCapiSimd3.c5(api[45], ct[19], 40, cHi, i32Min, em), i32Min, cHi, em)
        let _rp: u64 = DriverCapiSimd3.c2(api[55], ct[19], DriverCapiSimd3.c4(api[47], ct[19], clamped, v4, em))
    }

    /// Maps ANY hardware SIMD/crypto synthetic token to its 11-bit ISA feature mask (`0` if none):
    /// `0:+i8mm, 1:+bf16, 2:+fp16fml, 3:+sha3, 4:+rdm, 5:+crc, 6:+dotprod, 7:+aes, 8:+sha2, 9:+fullfp16, 10:+sme2`.
    pub static fun arm64FeatureBitForSynth(_ nt: u32) -> u32
    spec { effects no_alloc, no_recursion; ensures result <= 1024 } {
        switch nt {
            case 0xFFFF_FE7A, 0xFFFF_FE7B, 0xFFFF_FE7C { 1 }
            case 0xFFFF_FE7D, 0xFFFF_FE77 { 2 }
            case 0xFFFF_FE7E, 0xFFFF_FE7F { 4 }
            case 0xFFFF_FE78, 0xFFFF_FE79, 0xFFFF_FFA1, 0xFFFF_FFA2, 0xFFFF_FFBA, 0xFFFF_FFBB, 0xFFFF_FFBC, 0xFFFF_FFBD { 8 }
            case 0xFFFF_FE6F { 16 }
            case 0xFFFF_FF16, 0xFFFF_FF17 { 64 }
            case 0xFFFF_FFC0, 0xFFFF_FFC1, 0xFFFF_FFB4, 0xFFFF_FFB5 { 128 }
            case 0xFFFF_FE6E, 0xFFFF_FFD5, 0xFFFF_FFD6, 0xFFFF_FFD7, 0xFFFF_FFD8 { 256 }
            case 0xFFFF_FF2F { 512 }
            default { 0 }
        }
    }

    /// Maps `@target(...)` ISA flag bits encoded in `0xA1F0` header `fnFlags` (`bit 8, bits 10..15`) to the 11-bit feature mask.
    pub static fun arm64FeatureMaskFromFnFlags(_ fnFlags: u32) -> u32
    spec { effects no_alloc, no_recursion; ensures result <= 2047 } {
        var m: u32 = 0
        if (fnFlags & 0x0400) != 0 { m |= 1 }
        if (fnFlags & 0x0800) != 0 { m |= 2 }
        if (fnFlags & 0x1000) != 0 { m |= 4 }
        if (fnFlags & 0x2000) != 0 { m |= 32 }
        if (fnFlags & 0x4000) != 0 { m |= 64 }
        if (fnFlags & 0x8000) != 0 { m |= 1024 }
        if (fnFlags & 0x0100) != 0 { m |= (8 | 128 | 256) }
        m
    }

    private static fun builtinIsaBit(_ src: Span<u8>, _ otTok: u64, _ ntTok: u64) -> u32
    spec { effects no_alloc, no_recursion } {
        if AstArena.tokenMatches(src, otTok, b"Bits") {
            if AstArena.tokenMatches(src, ntTok, b"crc32cU8") || AstArena.tokenMatches(src, ntTok, b"crc32cU32") || AstArena.tokenMatches(src, ntTok, b"crc32cU64") { return 32 }
            return AstArena.tokenMatches(src, ntTok, b"clmul64") ? 128 : 0
        }
        if AstArena.tokenMatches(src, otTok, b"Math") {
            return (AstArena.tokenMatches(src, ntTok, b"f16BitsToF32") || AstArena.tokenMatches(src, ntTok, b"f32ToF16Bits")) ? 512 : 0
        }
        (AstArena.tokenMatches(src, otTok, b"Simd4F32") && AstArena.tokenMatches(src, ntTok, b"loadF16")) ? 512 : 0
    }

    /// Returns the ISA feature bit for any `op == 34` direct call (synthetic `0xFFFF_FFDF` or `Bits`/`Math`/`Simd4F32` builtin).
    pub static fun arm64FeatureBitForCall(_ src: Span<u8>, _ toks: Span<u64>, _ cpool: Span<u32>, cpCnt: usize, op: u32, iw: u64) -> u32
    spec { effects no_alloc, no_recursion } {
        let off = ((iw >> 32) & 0xFFFF) as usize
        if op != 34 || off +% 1 >= cpCnt || off +% 1 >= cpool.count { return 0 }
        let ot: u32 = cpool[off]
        let nt: u32 = cpool[off +% 1]
        if ot == 0xFFFF_FFDF { return DriverCapiSimd3.arm64FeatureBitForSynth(nt) }
        if (ot & Wire.calleeTagMask) == Wire.calleeTag || (ot as usize) >= toks.count || (nt as usize) >= toks.count { return 0 }
        DriverCapiSimd3.builtinIsaBit(src, toks[ot as usize], toks[nt as usize])
    }

    private static fun appendFeatTok(_ tok: Span<u8>, out: inout Span<u8>, pos: inout Span<usize>)
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        var p: usize = pos[0]
        if p > 0 && p < out.count { out[p] = 44
            p +%= 1 }
        for i in 0..tok.count {
            if p < out.count { out[p] = tok[i]
                p +%= 1 }
        }
        pos[0] = p
    }

    private static fun appendArm64HiFeats(featMask: u32, out: inout Span<u8>, pos: inout Span<usize>)
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        if (featMask & 32) != 0 { DriverCapiSimd3.appendFeatTok(b"+crc", &out, &pos) }
        if (featMask & 64) != 0 { DriverCapiSimd3.appendFeatTok(b"+dotprod", &out, &pos) }
        if (featMask & 128) != 0 { DriverCapiSimd3.appendFeatTok(b"+aes", &out, &pos) }
        if (featMask & 256) != 0 { DriverCapiSimd3.appendFeatTok(b"+sha2", &out, &pos) }
        if (featMask & 512) != 0 { DriverCapiSimd3.appendFeatTok(b"+fullfp16", &out, &pos) }
        if (featMask & 1024) != 0 { DriverCapiSimd3.appendFeatTok(b"+sme2", &out, &pos) }
    }

    /// Formats a merged comma-separated ARM64 LLVM `"target-features"` string from 11-bit `featMask` into `out`.
    pub static fun formatArm64Features(featMask: u32, out: inout Span<u8>) -> usize
    spec { effects no_alloc, no_recursion } {
        var pos = Span<usize>(stack: 1)
        if (featMask & 1) != 0 { DriverCapiSimd3.appendFeatTok(b"+i8mm", &out, &pos) }
        if (featMask & 2) != 0 { DriverCapiSimd3.appendFeatTok(b"+bf16", &out, &pos) }
        if (featMask & 4) != 0 { DriverCapiSimd3.appendFeatTok(b"+fp16fml", &out, &pos) }
        if (featMask & 8) != 0 { DriverCapiSimd3.appendFeatTok(b"+sha3", &out, &pos) }
        if (featMask & 16) != 0 { DriverCapiSimd3.appendFeatTok(b"+rdm", &out, &pos) }
        DriverCapiSimd3.appendArm64HiFeats(featMask: featMask, &out, &pos)
        if pos[0] < out.count { out[pos[0]] = 0 }
        pos[0]
    }

    /// Formats a merged comma-separated x86_64 LLVM `"target-features"` string (`+sse4.2,+aes,+pclmul,+sha`) from `featMask`.
    pub static fun formatX64Features(featMask: u32, out: inout Span<u8>) -> usize
    spec { effects no_alloc, no_recursion } {
        var pos = Span<usize>(stack: 1)
        if (featMask & 32) != 0 { DriverCapiSimd3.appendFeatTok(b"+sse4.2", &out, &pos) }
        if (featMask & 128) != 0 { DriverCapiSimd3.appendFeatTok(b"+aes,+pclmul", &out, &pos) }
        if (featMask & 256) != 0 { DriverCapiSimd3.appendFeatTok(b"+sha", &out, &pos) }
        if pos[0] < out.count { out[pos[0]] = 0 }
        pos[0]
    }

    /// Stamps the union of called & `@target(...)`-declared hardware features onto caller `fnVal` for ARM64 or x86_64,
    /// enabling LLVM `AlwaysInliner` to inline hardware instructions directly inside hot loops with zero `bl` calls.
    pub static fun stampCallerFeatures(_ api: Span<u64>, _ ct: Span<u64>, fnVal: u64, featMask: u32) {
        if featMask == 0 || fnVal == 0 { return }
        var buf = Span<u8>(stack: 96)
        var len: usize = 0
        if DriverCapiSimd3.c2(api[11], ct[18], "llvm.aarch64.neon.smmla.v4i32.v16i8" as u64) != 0 {
            len = DriverCapiSimd3.formatArm64Features(featMask: featMask, &buf)
        } else if DriverCapiSimd3.c2(api[11], ct[18], "llvm.x86.sse2.pmovmskb.128" as u64) != 0 {
            len = DriverCapiSimd3.formatX64Features(featMask: featMask, &buf)
        }
        if len > 0 { DriverCapiCore.addTargetFeatures(api, ct, fnVal: fnVal, buf.ptr, featLen: len as u64) }
    }

    /// Initializes `FEAT_I8MM` (`smmla`/`ummla`/`usdot`), `FEAT_BF16` (`bfdot`/`bfmmla`), `FEAT_FHM` (`fmlal`/`fmlal2`), `FEAT_SHA3` (`bcax`/`rax1`), & `FEAT_RDM` (`sqrdmlah`).
    pub static fun initSimdAiMatrix(_ api: Span<u64>, _ ct: Span<u64>, targetCode: u32) {
        DriverCapiSimd3.initI8mm(api, ct, targetCode: targetCode)
        DriverCapiSimd3.initBf16Dot(api, ct, targetCode: targetCode)
        DriverCapiSimd3.initBf16Mmla(api, ct, targetCode: targetCode)
        DriverCapiSimd3.initFhm(api, ct, targetCode: targetCode)
        DriverCapiSimd3.initSha3Crypto(api, ct, targetCode: targetCode)
        DriverCapiSimd3.initRdmSqrdmlah(api, ct, targetCode: targetCode)
    }

    /// Returns total AI/matrix/crypto/DSP intrinsics emitted by `DriverCapiSimd3` (`10`).
    pub static fun intrinsicCount() -> u32 spec { effects no_alloc, no_recursion; ensures result == 10 } { 10 }
}

test "DriverCapiSimd3 generalizes 11-bit ARM64 & x86_64 caller target-features propagation" {
    expect(DriverCapiSimd3.intrinsicCount() == 10)
    expect(DriverCapiSimd3.arm64FeatureBitForSynth(0xFFFF_FE7A) == 1 && DriverCapiSimd3.arm64FeatureBitForSynth(0xFFFF_FE77) == 2)
    expect(DriverCapiSimd3.arm64FeatureBitForSynth(0xFFFF_FE7E) == 4 && DriverCapiSimd3.arm64FeatureBitForSynth(0xFFFF_FFA2) == 8)
    expect(DriverCapiSimd3.arm64FeatureBitForSynth(0xFFFF_FE6F) == 16 && DriverCapiSimd3.arm64FeatureBitForSynth(0xFFFF_FF16) == 64)
    expect(DriverCapiSimd3.arm64FeatureBitForSynth(0xFFFF_FFC0) == 128 && DriverCapiSimd3.arm64FeatureBitForSynth(0xFFFF_FFD5) == 256)
    expect(DriverCapiSimd3.arm64FeatureMaskFromFnFlags(0xFC00) == (1 | 2 | 4 | 32 | 64 | 1024))
    var buf = Span<u8>(stack: 96)
    expect(DriverCapiSimd3.formatArm64Features(featMask: 3, &buf) == 11 && buf[0] == '+' && buf[5] == ',' && buf[6] == '+')
    expect(DriverCapiSimd3.formatArm64Features(featMask: 2047, &buf) == 72 && buf[71] == '2')
    expect(DriverCapiSimd3.formatX64Features(featMask: 32 | 128 | 256, &buf) == 25)
}
