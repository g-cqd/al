/// Pure-`al` Direct LLVM C-API NEON Widening, Transpose, Bitcast & Shift Kernel Intrinsics (`proven`).
///
/// Emits portable LLVM vector IR lowering directly to single-instruction Apple Silicon ARM64 NEON:
///   - `Simd4<u32>.zip_lo` / `zip_hi`       -> `zip1.4s` / `zip2.4s` (4-way SOA ChaCha20 transpose)
///   - `Simd4<u32>.umull_lo` / `umull_hi`   -> `umull.2d` / `umull2.2d` (widening 32x32->64 multiply)
///   - `Simd2<u64>.umlal_lo` / `umlal_hi`   -> `umlal.2d` / `umlal2.2d` (4-way NEON Poly1305 FMA)
///   - `Simd4<u32>.as_simd2` / `Simd2<u64>.as_simd4` -> zero-cost register `bitcast`
///   - `Simd4<u32>.{and,shl,shr}` & `Simd2<u64>.{and,or,shl,shr}` (poison-free masked lane shifts).
proven mod compiler.driver.al_capi_neon

/// Direct LLVM C-API emitter for Phase 50 NEON kernel intrinsics.
pub struct DriverCapiNeon {
    private static fun c1(_ fnAddr: u64, _ a: u64) -> u64 {
        unsafe { UnsafeRawBuffer.call1(fnAddr as Str, a) }
    }
    private static fun c2(_ fnAddr: u64, _ a: u64, _ b: u64) -> u64 {
        unsafe { UnsafeRawBuffer.call2(fnAddr as Str, a, b) }
    }
    private static fun c3(_ fnAddr: u64, _ a: u64, _ b: u64, _ c: u64) -> u64 {
        unsafe { UnsafeRawBuffer.call3(fnAddr as Str, a, b, c) }
    }
    private static fun c4(_ fnAddr: u64, _ a: u64, _ b: u64, _ c: u64, _ d: u64) -> u64 {
        unsafe { UnsafeRawBuffer.call4(fnAddr as Str, a, b, c, d) }
    }
    private static fun c5(_ fnAddr: u64, _ a: u64, _ b: u64, _ c: u64, _ d: u64, _ e: u64) -> u64 {
        unsafe { UnsafeRawBuffer.call5(fnAddr as Str, a, b, c, d, e) }
    }

    private static fun defFn(_ api: Span<u64>, _ ct: Span<u64>, _ name: Str, fty: u64) -> u64 {
        let fnVal: u64 = DriverCapiNeon.c3(api[10], ct[18], name as u64, fty)
        let _lk: u64 = DriverCapiNeon.c2(api[6], fnVal, 8)
        let _sa: u64 = DriverCapiNeon.c3(api[9], fnVal, 0xFFFF_FFFF, ct[16])
        if ct.count >= 37 && ct[36] != 0 {
            let _ai: u64 = DriverCapiNeon.c3(api[9], fnVal, 0xFFFF_FFFF, ct[36])
        }
        let bb: u64 = DriverCapiNeon.c3(api[4], ct[17], fnVal, "entry" as u64)
        let _p: u64 = DriverCapiNeon.c2(api[3], ct[19], bb)
        fnVal
    }

    private static fun buildUmullHalf(_ api: Span<u64>, _ ct: Span<u64>, aVal: u64, bVal: u64, hiHalf: bool) -> u64 {
        let em: u64 = ""
        let v2i32: u64 = DriverCapiNeon.c2(api[73], ct[4], 2)
        let v2i64: u64 = ct[28]
        let c0: u64 = DriverCapiNeon.c3(api[24], ct[4], 0, 0)
        let c1: u64 = DriverCapiNeon.c3(api[24], ct[4], 1, 0)
        let l0: u64 = DriverCapiNeon.c3(api[24], ct[4], hiHalf ? 2 : 0, 0)
        let l1: u64 = DriverCapiNeon.c3(api[24], ct[4], hiHalf ? 3 : 1, 0)
        var ha: u64 = DriverCapiNeon.c5(api[74], ct[19], DriverCapiNeon.c1(api[26], v2i32), DriverCapiNeon.c4(api[75], ct[19], aVal, l0, em), c0, em)
        ha = DriverCapiNeon.c5(api[74], ct[19], ha, DriverCapiNeon.c4(api[75], ct[19], aVal, l1, em), c1, em)
        var hb: u64 = DriverCapiNeon.c5(api[74], ct[19], DriverCapiNeon.c1(api[26], v2i32), DriverCapiNeon.c4(api[75], ct[19], bVal, l0, em), c0, em)
        hb = DriverCapiNeon.c5(api[74], ct[19], hb, DriverCapiNeon.c4(api[75], ct[19], bVal, l1, em), c1, em)
        let za: u64 = DriverCapiNeon.c4(api[46], ct[19], ha, v2i64, em)
        let zb: u64 = DriverCapiNeon.c4(api[46], ct[19], hb, v2i64, em)
        DriverCapiNeon.c4(api[37], ct[19], za, zb, em)
    }

    private static fun initSimd4ZipAndWide(_ api: Span<u64>, _ ct: Span<u64>) {
        let em: u64 = ""
        let v4: u64 = ct[27]
        let v2: u64 = ct[28]
        var ps = Span<u64>(stack: 4)
        ps[0] = v4
        ps[1] = v4
        let bin4Ty: u64 = DriverCapiNeon.c4(api[13], v4, ps.rawPtr as u64, 2, 0)
        // Simd4__zip_lo (a0,b0,a1,b1) & Simd4__zip_hi (a2,b2,a3,b3) -> NEON zip1.4s / zip2.4s
        for k in 0..2 {
            let fnV: u64 = DriverCapiNeon.defFn(api, ct, k == 0 ? "Simd4__zip_lo" : "Simd4__zip_hi", fty: bin4Ty)
            let aV: u64 = DriverCapiNeon.c2(api[5], fnV, 0)
            let bV: u64 = DriverCapiNeon.c2(api[5], fnV, 1)
            let base: u64 = k == 0 ? 0 : 2
            var out: u64 = DriverCapiNeon.c1(api[26], v4)
            out = DriverCapiNeon.c5(api[74], ct[19], out, DriverCapiNeon.c4(api[75], ct[19], aV, DriverCapiNeon.c3(api[24], ct[4], base, 0), em), DriverCapiNeon.c3(api[24], ct[4], 0, 0), em)
            out = DriverCapiNeon.c5(api[74], ct[19], out, DriverCapiNeon.c4(api[75], ct[19], bV, DriverCapiNeon.c3(api[24], ct[4], base, 0), em), DriverCapiNeon.c3(api[24], ct[4], 1, 0), em)
            out = DriverCapiNeon.c5(api[74], ct[19], out, DriverCapiNeon.c4(api[75], ct[19], aV, DriverCapiNeon.c3(api[24], ct[4], base +% 1, 0), em), DriverCapiNeon.c3(api[24], ct[4], 2, 0), em)
            out = DriverCapiNeon.c5(api[74], ct[19], out, DriverCapiNeon.c4(api[75], ct[19], bV, DriverCapiNeon.c3(api[24], ct[4], base +% 1, 0), em), DriverCapiNeon.c3(api[24], ct[4], 3, 0), em)
            let _rz: u64 = DriverCapiNeon.c2(api[55], ct[19], out)
        }
        // Simd4__umull_lo / Simd4__umull_hi (<4 x i32>, <4 x i32>) -> <2 x i64> (NEON umull.2d / umull2.2d)
        let umTy: u64 = DriverCapiNeon.c4(api[13], v2, ps.rawPtr as u64, 2, 0)
        for k in 0..2 {
            let fnV: u64 = DriverCapiNeon.defFn(api, ct, k == 0 ? "Simd4__umull_lo" : "Simd4__umull_hi", fty: umTy)
            let prod: u64 = DriverCapiNeon.buildUmullHalf(api, ct, aVal: DriverCapiNeon.c2(api[5], fnV, 0), bVal: DriverCapiNeon.c2(api[5], fnV, 1), hiHalf: k == 1)
            let _ru: u64 = DriverCapiNeon.c2(api[55], ct[19], prod)
        }
        // Simd2__umlal_lo / Simd2__umlal_hi (<2 x i64>, <4 x i32>, <4 x i32>) -> <2 x i64> (NEON umlal.2d / umlal2.2d)
        ps[0] = v2
        ps[1] = v4
        ps[2] = v4
        let ulTy: u64 = DriverCapiNeon.c4(api[13], v2, ps.rawPtr as u64, 3, 0)
        for k in 0..2 {
            let fnV: u64 = DriverCapiNeon.defFn(api, ct, k == 0 ? "Simd2__umlal_lo" : "Simd2__umlal_hi", fty: ulTy)
            let prod: u64 = DriverCapiNeon.buildUmullHalf(api, ct, aVal: DriverCapiNeon.c2(api[5], fnV, 1), bVal: DriverCapiNeon.c2(api[5], fnV, 2), hiHalf: k == 1)
            let _ra: u64 = DriverCapiNeon.c2(api[55], ct[19], DriverCapiNeon.c4(api[35], ct[19], DriverCapiNeon.c2(api[5], fnV, 0), prod, em))
        }
    }

    private static fun initBitcastsAndShifts(_ api: Span<u64>, _ ct: Span<u64>) {
        let em: u64 = ""
        let v16: u64 = ct[26]
        let v4: u64 = ct[27]
        let v2: u64 = ct[28]
        var ps = Span<u64>(stack: 4)
        // Simd4__as_simd2, Simd2__as_simd4, Simd4__as_simd16, Simd16__as_simd4 (zero-cost register bitcast)
        ps[0] = v4
        let c42: u64 = DriverCapiNeon.defFn(api, ct, "Simd4__as_simd2", fty: DriverCapiNeon.c4(api[13], v2, ps.rawPtr as u64, 1, 0))
        let _r42: u64 = DriverCapiNeon.c2(api[55], ct[19], DriverCapiNeon.c4(api[76], ct[19], DriverCapiNeon.c2(api[5], c42, 0), v2, em))
        let c416: u64 = DriverCapiNeon.defFn(api, ct, "Simd4__as_simd16", fty: DriverCapiNeon.c4(api[13], v16, ps.rawPtr as u64, 1, 0))
        let _r416: u64 = DriverCapiNeon.c2(api[55], ct[19], DriverCapiNeon.c4(api[76], ct[19], DriverCapiNeon.c2(api[5], c416, 0), v16, em))
        ps[0] = v16
        let c164: u64 = DriverCapiNeon.defFn(api, ct, "Simd16__as_simd4", fty: DriverCapiNeon.c4(api[13], v4, ps.rawPtr as u64, 1, 0))
        let _r164: u64 = DriverCapiNeon.c2(api[55], ct[19], DriverCapiNeon.c4(api[76], ct[19], DriverCapiNeon.c2(api[5], c164, 0), v4, em))
        ps[0] = v2
        let c24: u64 = DriverCapiNeon.defFn(api, ct, "Simd2__as_simd4", fty: DriverCapiNeon.c4(api[13], v4, ps.rawPtr as u64, 1, 0))
        let _r24: u64 = DriverCapiNeon.c2(api[55], ct[19], DriverCapiNeon.c4(api[76], ct[19], DriverCapiNeon.c2(api[5], c24, 0), v4, em))
        // Simd4__and
        ps[0] = v4
        ps[1] = v4
        let a4F: u64 = DriverCapiNeon.defFn(api, ct, "Simd4__and", fty: DriverCapiNeon.c4(api[13], v4, ps.rawPtr as u64, 2, 0))
        let _ra4: u64 = DriverCapiNeon.c2(api[55], ct[19], DriverCapiNeon.c4(api[40], ct[19], DriverCapiNeon.c2(api[5], a4F, 0), DriverCapiNeon.c2(api[5], a4F, 1), em))
        // Simd4__shl & Simd4__shr (<4 x i32>, i32) -> <4 x i32> (masked & 31)
        ps[1] = ct[4]
        let s4Ty: u64 = DriverCapiNeon.c4(api[13], v4, ps.rawPtr as u64, 2, 0)
        for k in 0..2 {
            let fnV: u64 = DriverCapiNeon.defFn(api, ct, k == 0 ? "Simd4__shl" : "Simd4__shr", fty: s4Ty)
            let sh: u64 = DriverCapiNeon.c4(api[40], ct[19], DriverCapiNeon.c2(api[5], fnV, 1), DriverCapiNeon.c3(api[24], ct[4], 31, 0), em)
            var vn: u64 = DriverCapiNeon.c1(api[26], v4)
            for i in 0..4 {
                vn = DriverCapiNeon.c5(api[74], ct[19], vn, sh, DriverCapiNeon.c3(api[24], ct[4], i as u64, 0), em)
            }
            let _rs4: u64 = DriverCapiNeon.c2(api[55], ct[19], DriverCapiNeon.c4(api[k == 0 ? 43 : 44], ct[19], DriverCapiNeon.c2(api[5], fnV, 0), vn, em))
        }
        // Simd2__and & Simd2__or
        ps[0] = v2
        ps[1] = v2
        let b2Ty: u64 = DriverCapiNeon.c4(api[13], v2, ps.rawPtr as u64, 2, 0)
        for k in 0..2 {
            let fnV: u64 = DriverCapiNeon.defFn(api, ct, k == 0 ? "Simd2__and" : "Simd2__or", fty: b2Ty)
            let _rb2: u64 = DriverCapiNeon.c2(api[55], ct[19], DriverCapiNeon.c4(api[k == 0 ? 40 : 41], ct[19], DriverCapiNeon.c2(api[5], fnV, 0), DriverCapiNeon.c2(api[5], fnV, 1), em))
        }
        // Simd2__shl & Simd2__shr (<2 x i64>, i64) -> <2 x i64> (masked & 63)
        ps[1] = ct[5]
        let s2Ty: u64 = DriverCapiNeon.c4(api[13], v2, ps.rawPtr as u64, 2, 0)
        for k in 0..2 {
            let fnV: u64 = DriverCapiNeon.defFn(api, ct, k == 0 ? "Simd2__shl" : "Simd2__shr", fty: s2Ty)
            let sh: u64 = DriverCapiNeon.c4(api[40], ct[19], DriverCapiNeon.c2(api[5], fnV, 1), DriverCapiNeon.c3(api[24], ct[5], 63, 0), em)
            var vn: u64 = DriverCapiNeon.c5(api[74], ct[19], DriverCapiNeon.c1(api[26], v2), sh, DriverCapiNeon.c3(api[24], ct[4], 0, 0), em)
            vn = DriverCapiNeon.c5(api[74], ct[19], vn, sh, DriverCapiNeon.c3(api[24], ct[4], 1, 0), em)
            let _rs2: u64 = DriverCapiNeon.c2(api[55], ct[19], DriverCapiNeon.c4(api[k == 0 ? 43 : 44], ct[19], DriverCapiNeon.c2(api[5], fnV, 0), vn, em))
        }
    }

    /// Initializes all Phase 50 NEON widening, transpose, bitcast, and lane-shift helpers into `ct[18]`.
    pub static fun initNeonKernels(_ api: Span<u64>, _ ct: Span<u64>) {
        DriverCapiNeon.initSimd4ZipAndWide(api, ct)
        DriverCapiNeon.initBitcastsAndShifts(api, ct)
    }
}
