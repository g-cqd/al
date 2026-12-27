/// `al` Direct LLVM C-API SIMD, Crypto & Cross-Target Kernel Intrinsics (`proven`).
proven mod compiler.driver.al_capi_neon

use compiler.driver.al_capi_core

/// Direct LLVM C-API emitter for SIMD widening, crypto, and cross-target kernel intrinsics.
pub struct DriverCapiNeon {
    private static fun c1(_ fnAddr: u64, _ a: u64) -> u64 { DriverCapiCore.c1(fnAddr, a) }
    private static fun c2(_ fnAddr: u64, _ a: u64, _ b: u64) -> u64 { DriverCapiCore.c2(fnAddr, a, b) }
    private static fun c3(_ fnAddr: u64, _ a: u64, _ b: u64, _ c: u64) -> u64 { DriverCapiCore.c3(fnAddr, a, b, c) }
    private static fun c4(_ fnAddr: u64, _ a: u64, _ b: u64, _ c: u64, _ d: u64) -> u64 { DriverCapiCore.c4(fnAddr, a, b, c, d) }
    private static fun c5(_ fnAddr: u64, _ a: u64, _ b: u64, _ c: u64, _ d: u64, _ e: u64) -> u64 { DriverCapiCore.c5(fnAddr, a, b, c, d, e) }
    private static fun c6(_ fnAddr: u64, _ a: u64, _ b: u64, _ c: u64, _ d: u64, _ e: u64, _ f: u64) -> u64 { DriverCapiCore.c6(fnAddr, a, b, c, d, e, f) }
    private static fun defFn(_ api: Span<u64>, _ ct: Span<u64>, _ name: Str, fty: u64) -> u64 { DriverCapiCore.defFn(api, ct, name, fty: fty, alwaysInline: true) }
    private static fun getOrDecl(_ api: Span<u64>, _ ct: Span<u64>, _ name: Str, fty: u64) -> u64 {
        let ex: u64 = DriverCapiNeon.c2(api[11], ct[18], name as u64)
        ex != 0 ? ex : DriverCapiNeon.c3(api[10], ct[18], name as u64, fty)
    }
    private static fun lane(_ api: Span<u64>, _ ct: Span<u64>, vec: u64, idx: u64) -> u64 { DriverCapiNeon.c4(api[75], ct[19], vec, DriverCapiNeon.c3(api[24], ct[4], idx, 0), "" as u64) }
    private static fun ins(_ api: Span<u64>, _ ct: Span<u64>, vec: u64, val: u64, idx: u64) -> u64 { DriverCapiNeon.c5(api[74], ct[19], vec, val, DriverCapiNeon.c3(api[24], ct[4], idx, 0), "" as u64) }
    private static fun rotrI(_ api: Span<u64>, _ ct: Span<u64>, fshrFn: u64, fshrTy: u64, ity: u64, x: u64, n: u64) -> u64 {
        var ca = Span<u64>(stack: 3)
        ca[0] = x
        ca[1] = x
        ca[2] = DriverCapiNeon.c3(api[24], ity, n, 0)
        DriverCapiNeon.c6(api[57], ct[19], fshrTy, fshrFn, ca.rawPtr as u64, 3, "" as u64)
    }
    private static fun buildUmullHalf(_ api: Span<u64>, _ ct: Span<u64>, aVal: u64, bVal: u64, hiHalf: bool) -> u64 {
        let em = "" as u64
        let v2i32: u64 = DriverCapiNeon.c2(api[73], ct[4], 2)
        let base: u64 = hiHalf ? 2 : 0
        let ha: u64 = DriverCapiNeon.ins(api, ct, DriverCapiNeon.ins(api, ct, DriverCapiNeon.c1(api[26], v2i32), DriverCapiNeon.lane(api, ct, aVal, base), 0), DriverCapiNeon.lane(api, ct, aVal, base +% 1), 1)
        let hb: u64 = DriverCapiNeon.ins(api, ct, DriverCapiNeon.ins(api, ct, DriverCapiNeon.c1(api[26], v2i32), DriverCapiNeon.lane(api, ct, bVal, base), 0), DriverCapiNeon.lane(api, ct, bVal, base +% 1), 1)
        DriverCapiNeon.c4(api[37], ct[19], DriverCapiNeon.c4(api[46], ct[19], ha, ct[28], em), DriverCapiNeon.c4(api[46], ct[19], hb, ct[28], em), em)
    }
    private static fun initSimd4ZipAndWide(_ api: Span<u64>, _ ct: Span<u64>) {
        let em = "" as u64
        let v4: u64 = ct[27]
        let v2: u64 = ct[28]
        var ps = Span<u64>(stack: 3)
        ps[0] = v4
        ps[1] = v4
        let bin4Ty: u64 = DriverCapiNeon.c4(api[13], v4, ps.rawPtr as u64, 2, 0)
        for k in 0..2 {
            let fnV: u64 = DriverCapiNeon.defFn(api, ct, k == 0 ? "Simd4__zip_lo" : "Simd4__zip_hi", fty: bin4Ty)
            let aV: u64 = DriverCapiNeon.c2(api[5], fnV, 0)
            let bV: u64 = DriverCapiNeon.c2(api[5], fnV, 1)
            let base: u64 = k == 0 ? 0 : 2
            let _rz: u64 = DriverCapiNeon.c2(api[55], ct[19], DriverCapiNeon.packV4(api, ct, DriverCapiNeon.lane(api, ct, aV, base), DriverCapiNeon.lane(api, ct, bV, base), DriverCapiNeon.lane(api, ct, aV, base +% 1), DriverCapiNeon.lane(api, ct, bV, base +% 1)))
        }
        let umTy: u64 = DriverCapiNeon.c4(api[13], v2, ps.rawPtr as u64, 2, 0)
        for k in 0..2 {
            let fnV: u64 = DriverCapiNeon.defFn(api, ct, k == 0 ? "Simd4__umull_lo" : "Simd4__umull_hi", fty: umTy)
            let _ru: u64 = DriverCapiNeon.c2(api[55], ct[19], DriverCapiNeon.buildUmullHalf(api, ct, aVal: DriverCapiNeon.c2(api[5], fnV, 0), bVal: DriverCapiNeon.c2(api[5], fnV, 1), hiHalf: k == 1))
        }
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
    private static fun emitC(_ api: Span<u64>, _ ct: Span<u64>, _ name: Str, fromTy: u64, toTy: u64) {
        var ps = Span<u64>(stack: 1)
        ps[0] = fromTy
        let f: u64 = DriverCapiNeon.defFn(api, ct, name, fty: DriverCapiNeon.c4(api[13], toTy, ps.rawPtr as u64, 1, 0))
        let _r: u64 = DriverCapiNeon.c2(api[55], ct[19], DriverCapiNeon.c4(api[76], ct[19], DriverCapiNeon.c2(api[5], f, 0), toTy, "" as u64))
    }
    private static fun initBitcastsAndShifts(_ api: Span<u64>, _ ct: Span<u64>) {
        let em = "" as u64
        let v4: u64 = ct[27]
        let v2: u64 = ct[28]
        DriverCapiNeon.emitC(api, ct, "Simd4__as_simd2", fromTy: v4, toTy: v2)
        DriverCapiNeon.emitC(api, ct, "Simd4__as_simd16", fromTy: v4, toTy: ct[26])
        DriverCapiNeon.emitC(api, ct, "Simd16__as_simd4", fromTy: ct[26], toTy: v4)
        DriverCapiNeon.emitC(api, ct, "Simd2__as_simd4", fromTy: v2, toTy: v4)
        var ps = Span<u64>(stack: 2)
        ps[0] = v4
        ps[1] = v4
        let a4F: u64 = DriverCapiNeon.defFn(api, ct, "Simd4__and", fty: DriverCapiNeon.c4(api[13], v4, ps.rawPtr as u64, 2, 0))
        let _ra4: u64 = DriverCapiNeon.c2(api[55], ct[19], DriverCapiNeon.c4(api[40], ct[19], DriverCapiNeon.c2(api[5], a4F, 0), DriverCapiNeon.c2(api[5], a4F, 1), em))
        ps[1] = ct[4]
        let s4Ty: u64 = DriverCapiNeon.c4(api[13], v4, ps.rawPtr as u64, 2, 0)
        for k in 0..2 {
            let fnV: u64 = DriverCapiNeon.defFn(api, ct, k == 0 ? "Simd4__shl" : "Simd4__shr", fty: s4Ty)
            let sh: u64 = DriverCapiNeon.c4(api[40], ct[19], DriverCapiNeon.c2(api[5], fnV, 1), DriverCapiNeon.c3(api[24], ct[4], 31, 0), em)
            var vn: u64 = DriverCapiNeon.c1(api[26], v4)
            for i in 0..4 { vn = DriverCapiNeon.ins(api, ct, vn, sh, i as u64) }
            let _rs4: u64 = DriverCapiNeon.c2(api[55], ct[19], DriverCapiNeon.c4(api[k == 0 ? 43 : 44], ct[19], DriverCapiNeon.c2(api[5], fnV, 0), vn, em))
        }
        ps[0] = v2
        ps[1] = v2
        let b2Ty: u64 = DriverCapiNeon.c4(api[13], v2, ps.rawPtr as u64, 2, 0)
        for k in 0..2 {
            let fnV: u64 = DriverCapiNeon.defFn(api, ct, k == 0 ? "Simd2__and" : "Simd2__or", fty: b2Ty)
            let _rb2: u64 = DriverCapiNeon.c2(api[55], ct[19], DriverCapiNeon.c4(api[k == 0 ? 40 : 41], ct[19], DriverCapiNeon.c2(api[5], fnV, 0), DriverCapiNeon.c2(api[5], fnV, 1), em))
        }
        ps[1] = ct[5]
        let s2Ty: u64 = DriverCapiNeon.c4(api[13], v2, ps.rawPtr as u64, 2, 0)
        for k in 0..2 {
            let fnV: u64 = DriverCapiNeon.defFn(api, ct, k == 0 ? "Simd2__shl" : "Simd2__shr", fty: s2Ty)
            let sh: u64 = DriverCapiNeon.c4(api[40], ct[19], DriverCapiNeon.c2(api[5], fnV, 1), DriverCapiNeon.c3(api[24], ct[5], 63, 0), em)
            let vn: u64 = DriverCapiNeon.ins(api, ct, DriverCapiNeon.ins(api, ct, DriverCapiNeon.c1(api[26], v2), sh, 0), sh, 1)
            let _rs2: u64 = DriverCapiNeon.c2(api[55], ct[19], DriverCapiNeon.c4(api[k == 0 ? 43 : 44], ct[19], DriverCapiNeon.c2(api[5], fnV, 0), vn, em))
        }
    }

    private static fun emitX64Aes1(_ api: Span<u64>, _ ct: Span<u64>, _ name: Str, u16Ty: u64, a1Ty: u64, intr: u64) {
        var ca = Span<u64>(stack: 1)
        let f: u64 = DriverCapiCore.defFn(api, ct, name, fty: u16Ty, alwaysInline: false)
        DriverCapiCore.addTargetFeatures(api, ct, fnVal: f, "+aes", featLen: 4)
        ca[0] = DriverCapiNeon.c4(api[76], ct[19], DriverCapiNeon.c2(api[5], f, 0), ct[28], "" as u64)
        let _r: u64 = DriverCapiNeon.c2(api[55], ct[19], DriverCapiNeon.c4(api[76], ct[19], DriverCapiNeon.c6(api[57], ct[19], a1Ty, intr, ca.rawPtr as u64, 1, "" as u64), ct[26], "" as u64))
    }
    /// Emits native x86_64 AES-NI (`+aes`) bit-exact equivalents of ARMv8 `aese`/`aesd`/`aesmc`/`aesimc` + fused `aesenc`.
    pub static fun initX64Aes(_ api: Span<u64>, _ ct: Span<u64>) {
        let em = "" as u64
        let v16: u64 = ct[26]
        let v2: u64 = ct[28]
        var ps = Span<u64>(stack: 2)
        var ca = Span<u64>(stack: 2)
        ps[0] = v2
        ps[1] = v2
        let a2Ty: u64 = DriverCapiNeon.c4(api[13], v2, ps.rawPtr as u64, 2, 0)
        let a1Ty: u64 = DriverCapiNeon.c4(api[13], v2, ps.rawPtr as u64, 1, 0)
        let encI: u64 = DriverCapiNeon.getOrDecl(api, ct, "llvm.x86.aesni.aesenc", fty: a2Ty)
        let encLastI: u64 = DriverCapiNeon.getOrDecl(api, ct, "llvm.x86.aesni.aesenclast", fty: a2Ty)
        let decLastI: u64 = DriverCapiNeon.getOrDecl(api, ct, "llvm.x86.aesni.aesdeclast", fty: a2Ty)
        let z2: u64 = DriverCapiNeon.c1(api[25], v2)
        ps[0] = v16
        ps[1] = v16
        let b16Ty: u64 = DriverCapiNeon.c4(api[13], v16, ps.rawPtr as u64, 2, 0)
        let u16Ty: u64 = DriverCapiNeon.c4(api[13], v16, ps.rawPtr as u64, 1, 0)
        for k in 0..3 {
            let fnV: u64 = DriverCapiCore.defFn(api, ct, k == 0 ? "Simd16__aese" : (k == 1 ? "Simd16__aesd" : "Simd16__aesenc"), fty: b16Ty, alwaysInline: false)
            DriverCapiCore.addTargetFeatures(api, ct, fnVal: fnV, "+aes", featLen: 4)
            ca[0] = DriverCapiNeon.c4(api[76], ct[19], DriverCapiNeon.c4(api[42], ct[19], DriverCapiNeon.c2(api[5], fnV, 0), DriverCapiNeon.c2(api[5], fnV, 1), em), v2, em)
            ca[1] = z2
            let _ret: u64 = DriverCapiNeon.c2(api[55], ct[19], DriverCapiNeon.c4(api[76], ct[19], DriverCapiNeon.c6(api[57], ct[19], a2Ty, k == 0 ? encLastI : (k == 1 ? decLastI : encI), ca.rawPtr as u64, 2, em), v16, em))
        }
        let mcF: u64 = DriverCapiCore.defFn(api, ct, "Simd16__aesmc", fty: u16Ty, alwaysInline: false)
        DriverCapiCore.addTargetFeatures(api, ct, fnVal: mcF, "+aes", featLen: 4)
        ca[0] = DriverCapiNeon.c4(api[76], ct[19], DriverCapiNeon.c2(api[5], mcF, 0), v2, em)
        ca[1] = z2
        ca[0] = DriverCapiNeon.c6(api[57], ct[19], a2Ty, decLastI, ca.rawPtr as u64, 2, em)
        let _rmc: u64 = DriverCapiNeon.c2(api[55], ct[19], DriverCapiNeon.c4(api[76], ct[19], DriverCapiNeon.c6(api[57], ct[19], a2Ty, encI, ca.rawPtr as u64, 2, em), v16, em))
        DriverCapiNeon.emitX64Aes1(api, ct, "Simd16__aesimc", u16Ty: u16Ty, a1Ty: a1Ty, intr: DriverCapiNeon.getOrDecl(api, ct, "llvm.x86.aesni.aesimc", fty: a1Ty))
    }

    private static fun findFusableX64Aes(_ api: Span<u64>, _ ct: Span<u64>, _ bin: Span<u64>, k: usize, _ cpool: Span<u32>, cpCnt: usize, iw: u64) -> u64 {
        if k == 0 || (iw & 0xFF) != 34 { return 0 }
        let off = ((iw >> 32) & 0xFFFF) as usize
        if off +% 4 >= cpCnt || cpool[off] != 0xFFFF_FFDF || cpool[off +% 1] != 0xFFFF_FFC1 { return 0 }
        let piw: u64 = bin[(k -% 1) *% 2]
        let poff = ((piw >> 32) & 0xFFFF) as usize
        if (piw & 0xFF) != 34 || ((piw >> 16) & 0xFFFF) as u32 != cpool[off +% 3] { return 0 }
        if poff +% 6 >= cpCnt || cpool[poff] != 0xFFFF_FFDF || cpool[poff +% 1] != 0xFFFF_FFC0 { return 0 }
        DriverCapiNeon.c2(api[11], ct[18], "Simd16__aesenc" as u64)
    }
    /// Fuses adjacent x86_64 `Simd16__aese(a, k)` + `Simd16__aesmc(r)` into a single `Simd16__aesenc(a, k)` (`vaesenc`).
    pub static fun tryFuseX64AesEnc(_ api: Span<u64>, _ ct: Span<u64>, _ bin: Span<u64>, k: usize, _ vregs: Span<u64>, _ cpool: Span<u32>, cpCnt: usize, iw: u64) -> u64 {
        let encFn: u64 = DriverCapiNeon.findFusableX64Aes(api, ct, bin, k: k, cpool, cpCnt: cpCnt, iw: iw)
        if encFn == 0 { return 0 }
        let poff = ((bin[(k -% 1) *% 2] >> 32) & 0xFFFF) as usize
        let r0 = cpool[poff +% 3] as usize
        let r1 = cpool[poff +% 5] as usize
        if r0 == 0 || r1 == 0 || r0 >= vregs.count || r1 >= vregs.count || vregs[r0] == 0 || vregs[r1] == 0 { return 0 }
        var args = Span<u64>(stack: 2)
        args[0] = vregs[r0]
        args[1] = vregs[r1]
        DriverCapiNeon.c6(api[57], ct[19], DriverCapiNeon.c1(api[12], encFn), encFn, args.rawPtr as u64, 2, "" as u64)
    }

    private static fun makeAesSboxGlobal(_ api: Span<u64>, _ ct: Span<u64>, isInv: bool) -> u64 {
        var sb = Span<u8>(stack: 256)
        var iv = Span<u8>(stack: 256)
        sb[0] = 0x63
        iv[0x63] = 0
        var p: u32 = 1
        var q: u32 = 1
        for _ in 0..255 {
            p = (p ^ (p << 1) ^ ((p & 0x80) != 0 ? 0x1B : 0)) & 0xFF
            q = (q ^ (q << 1)) & 0xFF
            q = (q ^ (q << 2)) & 0xFF
            q = (q ^ (q << 4)) & 0xFF
            if (q & 0x80) != 0 { q = (q ^ 0x09) & 0xFF }
            let s: u32 = (q ^ ((q << 1) | (q >> 7)) ^ ((q << 2) | (q >> 6)) ^ ((q << 3) | (q >> 5)) ^ ((q << 4) | (q >> 4)) ^ 0x63) & 0xFF
            sb[p as usize] = s as u8
            iv[s as usize] = p as u8
        }
        let g: u64 = DriverCapiNeon.c3(api[27], ct[18], DriverCapiNeon.c2(api[23], ct[2], 256), (isInv ? ".al_aes_isb" : ".al_aes_sb") as u64)
        let _lk: u64 = DriverCapiNeon.c2(api[6], g, 8)
        let _gc: u64 = DriverCapiNeon.c2(api[29], g, 1)
        let _si: u64 = DriverCapiNeon.c2(api[28], g, DriverCapiNeon.c4(api[30], ct[17], (isInv ? iv.rawPtr : sb.rawPtr) as u64, 256, 1))
        g
    }

    private static fun emitGfXtimeVec(_ api: Span<u64>, _ ct: Span<u64>, v16: u64, x: u64) -> u64 {
        let em = "" as u64
        var v1: u64 = DriverCapiNeon.c1(api[26], v16)
        var v1b: u64 = DriverCapiNeon.c1(api[26], v16)
        for i in 0..16 {
            v1 = DriverCapiNeon.ins(api, ct, v1, DriverCapiNeon.c3(api[24], ct[2], 1, 0), i as u64)
            v1b = DriverCapiNeon.ins(api, ct, v1b, DriverCapiNeon.c3(api[24], ct[2], 0x1B, 0), i as u64)
        }
        let hiMask: u64 = DriverCapiNeon.c4(api[67], ct[19], DriverCapiNeon.c5(api[45], ct[19], 40, x, DriverCapiNeon.c1(api[25], v16), em), v16, em)
        DriverCapiNeon.c4(api[42], ct[19], DriverCapiNeon.c4(api[43], ct[19], x, v1, em), DriverCapiNeon.c4(api[40], ct[19], hiMask, v1b, em), em)
    }
    private static fun emitSimd16Aes(_ api: Span<u64>, _ ct: Span<u64>, tblG: u64, isInv: bool, b16Ty: u64) {
        let em = "" as u64
        var ca = Span<u64>(stack: 1)
        let fnV: u64 = DriverCapiCore.defFn(api, ct, isInv ? "Simd16__aesd" : "Simd16__aese", fty: b16Ty, alwaysInline: false)
        let xk: u64 = DriverCapiNeon.c4(api[42], ct[19], DriverCapiNeon.c2(api[5], fnV, 0), DriverCapiNeon.c2(api[5], fnV, 1), em)
        var out: u64 = DriverCapiNeon.c1(api[26], ct[26])
        for i in 0..16 {
            let row: u64 = (i as u64) & 3
            let srcCol: u64 = isInv ? (((i as u64) >> 2) +% 4 -% row) & 3 : (((i as u64) >> 2) +% row) & 3
            ca[0] = DriverCapiNeon.c4(api[46], ct[19], DriverCapiNeon.lane(api, ct, xk, srcCol *% 4 +% row), ct[5], em)
            out = DriverCapiNeon.ins(api, ct, out, DriverCapiNeon.c4(api[33], ct[19], ct[2], DriverCapiNeon.c6(api[50], ct[19], ct[2], tblG, ca.rawPtr as u64, 1, em), em), i as u64)
        }
        let _r: u64 = DriverCapiNeon.c2(api[55], ct[19], out)
    }
    /// Emits bit-exact portable FIPS 197 `Simd16__aese`/`aesd`/`aesmc`/`aesimc` for WASM32 & RISC-V.
    pub static fun initPortableAes(_ api: Span<u64>, _ ct: Span<u64>) {
        let em = "" as u64
        let v16: u64 = ct[26]
        var ps = Span<u64>(stack: 2)
        var ca = Span<u64>(stack: 1)
        ps[0] = v16
        ps[1] = v16
        let b16Ty: u64 = DriverCapiNeon.c4(api[13], v16, ps.rawPtr as u64, 2, 0)
        let u16Ty: u64 = DriverCapiNeon.c4(api[13], v16, ps.rawPtr as u64, 1, 0)
        DriverCapiNeon.emitSimd16Aes(api, ct, tblG: DriverCapiNeon.makeAesSboxGlobal(api, ct, isInv: false), isInv: false, b16Ty: b16Ty)
        DriverCapiNeon.emitSimd16Aes(api, ct, tblG: DriverCapiNeon.makeAesSboxGlobal(api, ct, isInv: true), isInv: true, b16Ty: b16Ty)
        let mcF: u64 = DriverCapiCore.defFn(api, ct, "Simd16__aesmc", fty: u16Ty, alwaysInline: false)
        let s: u64 = DriverCapiNeon.c2(api[5], mcF, 0)
        var r1: u64 = DriverCapiNeon.c1(api[26], v16)
        var r2: u64 = DriverCapiNeon.c1(api[26], v16)
        var r3: u64 = DriverCapiNeon.c1(api[26], v16)
        for i in 0..16 {
            let b: u64 = (i as u64) & 12
            let rw: u64 = (i as u64) & 3
            r1 = DriverCapiNeon.ins(api, ct, r1, DriverCapiNeon.lane(api, ct, s, b | ((rw +% 1) & 3)), i as u64)
            r2 = DriverCapiNeon.ins(api, ct, r2, DriverCapiNeon.lane(api, ct, s, b | ((rw +% 2) & 3)), i as u64)
            r3 = DriverCapiNeon.ins(api, ct, r3, DriverCapiNeon.lane(api, ct, s, b | ((rw +% 3) & 3)), i as u64)
        }
        let xt: u64 = DriverCapiNeon.emitGfXtimeVec(api, ct, v16: v16, x: DriverCapiNeon.c4(api[42], ct[19], s, r1, em))
        let _rmc: u64 = DriverCapiNeon.c2(api[55], ct[19], DriverCapiNeon.c4(api[42], ct[19], DriverCapiNeon.c4(api[42], ct[19], xt, r1, em), DriverCapiNeon.c4(api[42], ct[19], r2, r3, em), em))
        let imcF: u64 = DriverCapiCore.defFn(api, ct, "Simd16__aesimc", fty: u16Ty, alwaysInline: false)
        var cur: u64 = DriverCapiNeon.c2(api[5], imcF, 0)
        for _ in 0..3 { ca[0] = cur
            cur = DriverCapiNeon.c6(api[57], ct[19], u16Ty, mcF, ca.rawPtr as u64, 1, em) }
        let _rim: u64 = DriverCapiNeon.c2(api[55], ct[19], cur)
    }
    private static fun emitRiscvZbcPmull(_ api: Span<u64>, _ ct: Span<u64>, b2Ty: u64) {
        var ps = Span<u64>(stack: 2)
        ps[0] = ct[5]
        ps[1] = ct[5]
        let clTy: u64 = DriverCapiNeon.c4(api[13], ct[5], ps.rawPtr as u64, 2, 0)
        let loI: u64 = DriverCapiNeon.getOrDecl(api, ct, ct[53] != 0 ? "llvm.clmul.i64" : "llvm.riscv.clmul.i64", fty: clTy)
        let hiI: u64 = DriverCapiNeon.getOrDecl(api, ct, "llvm.riscv.clmulh.i64", fty: clTy)
        var ca = Span<u64>(stack: 2)
        for k in 0..2 {
            let fnV: u64 = DriverCapiCore.defFn(api, ct, k == 0 ? "Simd2__pmull" : "Simd2__pmull_hi", fty: b2Ty, alwaysInline: false)
            DriverCapiCore.addTargetFeatures(api, ct, fnVal: fnV, "+zbc", featLen: 4)
            ca[0] = DriverCapiNeon.lane(api, ct, DriverCapiNeon.c2(api[5], fnV, 0), k as u64)
            ca[1] = DriverCapiNeon.lane(api, ct, DriverCapiNeon.c2(api[5], fnV, 1), k as u64)
            let lo: u64 = DriverCapiNeon.c6(api[57], ct[19], clTy, loI, ca.rawPtr as u64, 2, "" as u64)
            let hi: u64 = DriverCapiNeon.c6(api[57], ct[19], clTy, hiI, ca.rawPtr as u64, 2, "" as u64)
            let _rp: u64 = DriverCapiNeon.c2(api[55], ct[19], DriverCapiNeon.ins(api, ct, DriverCapiNeon.ins(api, ct, DriverCapiNeon.c1(api[26], ct[28]), lo, 0), hi, 1))
        }
    }
    /// Emits portable (or native RISC-V `Zbc` `clmul`/`clmulh` when `ct[59] != 0`) `Simd2__pmull` / `Simd2__pmull_hi`.
    pub static fun initPortablePmull(_ api: Span<u64>, _ ct: Span<u64>) {
        let em = "" as u64
        let v2: u64 = ct[28]
        var ps = Span<u64>(stack: 2)
        ps[0] = v2
        ps[1] = v2
        let b2Ty: u64 = DriverCapiNeon.c4(api[13], v2, ps.rawPtr as u64, 2, 0)
        if ct.count >= 60 && ct[59] != 0 { DriverCapiNeon.emitRiscvZbcPmull(api, ct, b2Ty: b2Ty)
            return }
        let c0: u64 = DriverCapiNeon.c3(api[24], ct[5], 0, 0)
        let c1: u64 = DriverCapiNeon.c3(api[24], ct[5], 1, 0)
        for k in 0..2 {
            let fnV: u64 = DriverCapiCore.defFn(api, ct, k == 0 ? "Simd2__pmull" : "Simd2__pmull_hi", fty: b2Ty, alwaysInline: false)
            let aV: u64 = DriverCapiNeon.lane(api, ct, DriverCapiNeon.c2(api[5], fnV, 0), k as u64)
            let bV: u64 = DriverCapiNeon.lane(api, ct, DriverCapiNeon.c2(api[5], fnV, 1), k as u64)
            var lo: u64 = c0
            var hi: u64 = c0
            for bit in 0..64 {
                let sh: u64 = DriverCapiNeon.c3(api[24], ct[5], bit as u64, 0)
                let msk: u64 = DriverCapiNeon.c4(api[36], ct[19], c0, DriverCapiNeon.c4(api[40], ct[19], DriverCapiNeon.c4(api[44], ct[19], bV, sh, em), c1, em), em)
                lo = DriverCapiNeon.c4(api[42], ct[19], lo, DriverCapiNeon.c4(api[40], ct[19], DriverCapiNeon.c4(api[43], ct[19], aV, sh, em), msk, em), em)
                if bit > 0 { hi = DriverCapiNeon.c4(api[42], ct[19], hi, DriverCapiNeon.c4(api[40], ct[19], DriverCapiNeon.c4(api[44], ct[19], aV, DriverCapiNeon.c3(api[24], ct[5], (64 -% bit) as u64, 0), em), msk, em), em) }
            }
            let _rp: u64 = DriverCapiNeon.c2(api[55], ct[19], DriverCapiNeon.ins(api, ct, DriverCapiNeon.ins(api, ct, DriverCapiNeon.c1(api[26], v2), lo, 0), hi, 1))
        }
    }

    private static fun packV4(_ api: Span<u64>, _ ct: Span<u64>, l0: u64, l1: u64, l2: u64, l3: u64) -> u64 { DriverCapiNeon.ins(api, ct, DriverCapiNeon.ins(api, ct, DriverCapiNeon.ins(api, ct, DriverCapiNeon.ins(api, ct, DriverCapiNeon.c1(api[26], ct[27]), l0, 0), l1, 1), l2, 2), l3, 3) }

    /// Emits native x86_64 Intel/AMD SHA-NI (`+sha`: `sha256msg1`/`sha256msg2`/`sha256rnds2`) bit-exact SHA-256 helpers.
    pub static fun initX64Sha256(_ api: Span<u64>, _ ct: Span<u64>) {
        let em = "" as u64
        let v4: u64 = ct[27]
        var ps = Span<u64>(stack: 3)
        var ca = Span<u64>(stack: 3)
        for i in 0..3 { ps[i] = v4 }
        let ty2: u64 = DriverCapiNeon.c4(api[13], v4, ps.rawPtr as u64, 2, 0)
        let ty3: u64 = DriverCapiNeon.c4(api[13], v4, ps.rawPtr as u64, 3, 0)
        let msg1I: u64 = DriverCapiNeon.getOrDecl(api, ct, "llvm.x86.sha256msg1", fty: ty2)
        let msg2I: u64 = DriverCapiNeon.getOrDecl(api, ct, "llvm.x86.sha256msg2", fty: ty2)
        let rndsI: u64 = DriverCapiNeon.getOrDecl(api, ct, "llvm.x86.sha256rnds2", fty: ty3)
        let su0F: u64 = DriverCapiCore.defFn(api, ct, "Simd4__sha256su0", fty: ty2, alwaysInline: false)
        DriverCapiCore.addTargetFeatures(api, ct, fnVal: su0F, "+sha", featLen: 4)
        ca[0] = DriverCapiNeon.c2(api[5], su0F, 0)
        ca[1] = DriverCapiNeon.c2(api[5], su0F, 1)
        let _r0: u64 = DriverCapiNeon.c2(api[55], ct[19], DriverCapiNeon.c6(api[57], ct[19], ty2, msg1I, ca.rawPtr as u64, 2, em))
        let su1F: u64 = DriverCapiCore.defFn(api, ct, "Simd4__sha256su1", fty: ty3, alwaysInline: false)
        DriverCapiCore.addTargetFeatures(api, ct, fnVal: su1F, "+sha", featLen: 4)
        let w2: u64 = DriverCapiNeon.c2(api[5], su1F, 1)
        let w3: u64 = DriverCapiNeon.c2(api[5], su1F, 2)
        ca[0] = DriverCapiNeon.c4(api[35], ct[19], DriverCapiNeon.c2(api[5], su1F, 0), DriverCapiNeon.packV4(api, ct, DriverCapiNeon.lane(api, ct, w2, 1), DriverCapiNeon.lane(api, ct, w2, 2), DriverCapiNeon.lane(api, ct, w2, 3), DriverCapiNeon.lane(api, ct, w3, 0)), em)
        ca[1] = w3
        let _r1: u64 = DriverCapiNeon.c2(api[55], ct[19], DriverCapiNeon.c6(api[57], ct[19], ty2, msg2I, ca.rawPtr as u64, 2, em))
        for k in 0..2 {
            let hF: u64 = DriverCapiCore.defFn(api, ct, k == 0 ? "Simd4__sha256h" : "Simd4__sha256h2", fty: ty3, alwaysInline: false)
            DriverCapiCore.addTargetFeatures(api, ct, fnVal: hF, "+sha", featLen: 4)
            let ab: u64 = DriverCapiNeon.c2(api[5], hF, k == 0 ? 0 : 1)
            let ef: u64 = DriverCapiNeon.c2(api[5], hF, k == 0 ? 1 : 0)
            let wk: u64 = DriverCapiNeon.c2(api[5], hF, 2)
            let s0: u64 = DriverCapiNeon.packV4(api, ct, DriverCapiNeon.lane(api, ct, ef, 1), DriverCapiNeon.lane(api, ct, ef, 0), DriverCapiNeon.lane(api, ct, ab, 1), DriverCapiNeon.lane(api, ct, ab, 0))
            let s1: u64 = DriverCapiNeon.packV4(api, ct, DriverCapiNeon.lane(api, ct, ef, 3), DriverCapiNeon.lane(api, ct, ef, 2), DriverCapiNeon.lane(api, ct, ab, 3), DriverCapiNeon.lane(api, ct, ab, 2))
            ca[0] = s1
            ca[1] = s0
            ca[2] = wk
            let s1n: u64 = DriverCapiNeon.c6(api[57], ct[19], ty3, rndsI, ca.rawPtr as u64, 3, em)
            ca[0] = s0
            ca[1] = s1n
            ca[2] = DriverCapiNeon.packV4(api, ct, DriverCapiNeon.lane(api, ct, wk, 2), DriverCapiNeon.lane(api, ct, wk, 3), DriverCapiNeon.lane(api, ct, wk, 0), DriverCapiNeon.lane(api, ct, wk, 1))
            let s0n: u64 = DriverCapiNeon.c6(api[57], ct[19], ty3, rndsI, ca.rawPtr as u64, 3, em)
            let _rh: u64 = DriverCapiNeon.c2(api[55], ct[19], DriverCapiNeon.packV4(api, ct, DriverCapiNeon.lane(api, ct, s0n, k == 0 ? 3 : 1), DriverCapiNeon.lane(api, ct, s0n, k == 0 ? 2 : 0), DriverCapiNeon.lane(api, ct, s1n, k == 0 ? 3 : 1), DriverCapiNeon.lane(api, ct, s1n, k == 0 ? 2 : 0)))
        }
    }

    private static fun emitCh(_ api: Span<u64>, _ ct: Span<u64>, x: u64, y: u64, z: u64, mAll: u64) -> u64 { DriverCapiNeon.c4(api[42], ct[19], DriverCapiNeon.c4(api[40], ct[19], x, y, "" as u64), DriverCapiNeon.c4(api[40], ct[19], DriverCapiNeon.c4(api[42], ct[19], x, mAll, "" as u64), z, "" as u64), "" as u64) }
    private static fun emitMaj(_ api: Span<u64>, _ ct: Span<u64>, x: u64, y: u64, z: u64) -> u64 { DriverCapiNeon.c4(api[42], ct[19], DriverCapiNeon.c4(api[42], ct[19], DriverCapiNeon.c4(api[40], ct[19], x, y, "" as u64), DriverCapiNeon.c4(api[40], ct[19], x, z, "" as u64), "" as u64), DriverCapiNeon.c4(api[40], ct[19], y, z, "" as u64), "" as u64) }
    private static fun emitShaSig(_ api: Span<u64>, _ ct: Span<u64>, fshrFn: u64, fshrTy: u64, ity: u64, x: u64, r0: u64, r1: u64, r2: u64, isShr: bool) -> u64 {
        let t0: u64 = DriverCapiNeon.rotrI(api, ct, fshrFn: fshrFn, fshrTy: fshrTy, ity: ity, x: x, n: r0)
        let t1: u64 = DriverCapiNeon.rotrI(api, ct, fshrFn: fshrFn, fshrTy: fshrTy, ity: ity, x: x, n: r1)
        let t2: u64 = isShr ? DriverCapiNeon.c4(api[44], ct[19], x, DriverCapiNeon.c3(api[24], ity, r2, 0), "" as u64) : DriverCapiNeon.rotrI(api, ct, fshrFn: fshrFn, fshrTy: fshrTy, ity: ity, x: x, n: r2)
        DriverCapiNeon.c4(api[42], ct[19], DriverCapiNeon.c4(api[42], ct[19], t0, t1, "" as u64), t2, "" as u64)
    }

    private static fun emitPortableSha256H(_ api: Span<u64>, _ ct: Span<u64>, fshrFn: u64, fshrTy: u64, ty3: u64, isH2: bool) {
        let em = "" as u64
        let mAll: u64 = DriverCapiNeon.c3(api[24], ct[4], 0xFFFF_FFFF, 0)
        let hF: u64 = DriverCapiCore.defFn(api, ct, isH2 ? "Simd4__sha256h2" : "Simd4__sha256h", fty: ty3, alwaysInline: false)
        let ab: u64 = DriverCapiNeon.c2(api[5], hF, isH2 ? 1 : 0)
        let ef: u64 = DriverCapiNeon.c2(api[5], hF, isH2 ? 0 : 1)
        let wk: u64 = DriverCapiNeon.c2(api[5], hF, 2)
        var st = Span<u64>(stack: 8)
        for i in 0..4 {
            st[i] = DriverCapiNeon.lane(api, ct, ab, i as u64)
            st[4 +% i] = DriverCapiNeon.lane(api, ct, ef, i as u64)
        }
        for j in 0..4 {
            let s1v: u64 = DriverCapiNeon.emitShaSig(api, ct, fshrFn: fshrFn, fshrTy: fshrTy, ity: ct[4], x: st[4], r0: 6, r1: 11, r2: 25, isShr: false)
            let t1: u64 = DriverCapiNeon.c4(api[35], ct[19], DriverCapiNeon.c4(api[35], ct[19], st[7], s1v, em), DriverCapiNeon.c4(api[35], ct[19], DriverCapiNeon.emitCh(api, ct, x: st[4], y: st[5], z: st[6], mAll: mAll), DriverCapiNeon.lane(api, ct, wk, j as u64), em), em)
            let t2: u64 = DriverCapiNeon.c4(api[35], ct[19], DriverCapiNeon.emitShaSig(api, ct, fshrFn: fshrFn, fshrTy: fshrTy, ity: ct[4], x: st[0], r0: 2, r1: 13, r2: 22, isShr: false), DriverCapiNeon.emitMaj(api, ct, x: st[0], y: st[1], z: st[2]), em)
            for s in 0..3 { st[7 -% s] = st[6 -% s] }
            st[4] = DriverCapiNeon.c4(api[35], ct[19], st[3], t1, em)
            for s in 0..3 { st[3 -% s] = st[2 -% s] }
            st[0] = DriverCapiNeon.c4(api[35], ct[19], t1, t2, em)
        }
        let _rh: u64 = DriverCapiNeon.c2(api[55], ct[19], isH2 ? DriverCapiNeon.packV4(api, ct, st[4], st[5], st[6], st[7]) : DriverCapiNeon.packV4(api, ct, st[0], st[1], st[2], st[3]))
    }

    private static fun emitSha256Su(_ api: Span<u64>, _ ct: Span<u64>, fshrFn: u64, fshrTy: u64, ty2: u64, ty3: u64) {
        let em = "" as u64
        let v4: u64 = ct[27]
        let su0F: u64 = DriverCapiCore.defFn(api, ct, "Simd4__sha256su0", fty: ty2, alwaysInline: false)
        let w0: u64 = DriverCapiNeon.c2(api[5], su0F, 0)
        let w1: u64 = DriverCapiNeon.c2(api[5], su0F, 1)
        var o0: u64 = DriverCapiNeon.c1(api[26], v4)
        for i in 0..4 {
            let nxt: u64 = i < 3 ? DriverCapiNeon.lane(api, ct, w0, (i +% 1) as u64) : DriverCapiNeon.lane(api, ct, w1, 0)
            o0 = DriverCapiNeon.ins(api, ct, o0, DriverCapiNeon.c4(api[35], ct[19], DriverCapiNeon.lane(api, ct, w0, i as u64), DriverCapiNeon.emitShaSig(api, ct, fshrFn: fshrFn, fshrTy: fshrTy, ity: ct[4], x: nxt, r0: 7, r1: 18, r2: 3, isShr: true), em), i as u64)
        }
        let _r0: u64 = DriverCapiNeon.c2(api[55], ct[19], o0)
        let su1F: u64 = DriverCapiCore.defFn(api, ct, "Simd4__sha256su1", fty: ty3, alwaysInline: false)
        let t0: u64 = DriverCapiNeon.c2(api[5], su1F, 0)
        let a2: u64 = DriverCapiNeon.c2(api[5], su1F, 1)
        let a3: u64 = DriverCapiNeon.c2(api[5], su1F, 2)
        var rArr = Span<u64>(stack: 4)
        for i in 0..4 {
            let w9: u64 = i < 3 ? DriverCapiNeon.lane(api, ct, a2, (i +% 1) as u64) : DriverCapiNeon.lane(api, ct, a3, 0)
            let w14: u64 = i < 2 ? DriverCapiNeon.lane(api, ct, a3, (i +% 2) as u64) : rArr[i -% 2]
            rArr[i] = DriverCapiNeon.c4(api[35], ct[19], DriverCapiNeon.c4(api[35], ct[19], DriverCapiNeon.lane(api, ct, t0, i as u64), w9, em), DriverCapiNeon.emitShaSig(api, ct, fshrFn: fshrFn, fshrTy: fshrTy, ity: ct[4], x: w14, r0: 17, r1: 19, r2: 10, isShr: true), em)
        }
        let _r1: u64 = DriverCapiNeon.c2(api[55], ct[19], DriverCapiNeon.packV4(api, ct, rArr[0], rArr[1], rArr[2], rArr[3]))
    }

    /// Emits portable bit-exact FIPS 180-4 `Simd4__sha256{su0,su1,h,h2}` for WASM32 & RISC-V.
    pub static fun initPortableSha256(_ api: Span<u64>, _ ct: Span<u64>) {
        var ps = Span<u64>(stack: 3)
        for i in 0..3 { ps[i] = ct[4] }
        let fshrTy: u64 = DriverCapiNeon.c4(api[13], ct[4], ps.rawPtr as u64, 3, 0)
        let fshrFn: u64 = DriverCapiNeon.getOrDecl(api, ct, "llvm.fshr.i32", fty: fshrTy)
        for i in 0..3 { ps[i] = ct[27] }
        let ty3: u64 = DriverCapiNeon.c4(api[13], ct[27], ps.rawPtr as u64, 3, 0)
        DriverCapiNeon.emitSha256Su(api, ct, fshrFn: fshrFn, fshrTy: fshrTy, ty2: DriverCapiNeon.c4(api[13], ct[27], ps.rawPtr as u64, 2, 0), ty3: ty3)
        DriverCapiNeon.emitPortableSha256H(api, ct, fshrFn: fshrFn, fshrTy: fshrTy, ty3: ty3, isH2: false)
        DriverCapiNeon.emitPortableSha256H(api, ct, fshrFn: fshrFn, fshrTy: fshrTy, ty3: ty3, isH2: true)
    }

    /// Emits portable bit-exact FIPS 180-4 `Simd2__sha512{su0,su1,h,h2}` for x86_64, WASM32 & RISC-V (`rorq`/`ror`/`i64.rotr`).
    pub static fun initPortableSha512(_ api: Span<u64>, _ ct: Span<u64>) {
        let em = "" as u64
        let v2: u64 = ct[28]
        var ps = Span<u64>(stack: 3)
        for i in 0..3 { ps[i] = ct[5] }
        let fshrTy: u64 = DriverCapiNeon.c4(api[13], ct[5], ps.rawPtr as u64, 3, 0)
        let fshrFn: u64 = DriverCapiNeon.getOrDecl(api, ct, "llvm.fshr.i64", fty: fshrTy)
        for i in 0..3 { ps[i] = v2 }
        let ty2: u64 = DriverCapiNeon.c4(api[13], v2, ps.rawPtr as u64, 2, 0)
        let ty3: u64 = DriverCapiNeon.c4(api[13], v2, ps.rawPtr as u64, 3, 0)
        let su0F: u64 = DriverCapiCore.defFn(api, ct, "Simd2__sha512su0", fty: ty2, alwaysInline: false)
        let w0: u64 = DriverCapiNeon.c2(api[5], su0F, 0)
        let w01: u64 = DriverCapiNeon.lane(api, ct, w0, 1)
        let r00: u64 = DriverCapiNeon.c4(api[35], ct[19], DriverCapiNeon.lane(api, ct, w0, 0), DriverCapiNeon.emitShaSig(api, ct, fshrFn: fshrFn, fshrTy: fshrTy, ity: ct[5], x: w01, r0: 1, r1: 8, r2: 7, isShr: true), em)
        let r01: u64 = DriverCapiNeon.c4(api[35], ct[19], w01, DriverCapiNeon.emitShaSig(api, ct, fshrFn: fshrFn, fshrTy: fshrTy, ity: ct[5], x: DriverCapiNeon.lane(api, ct, DriverCapiNeon.c2(api[5], su0F, 1), 0), r0: 1, r1: 8, r2: 7, isShr: true), em)
        let _rs0: u64 = DriverCapiNeon.c2(api[55], ct[19], DriverCapiNeon.ins(api, ct, DriverCapiNeon.ins(api, ct, DriverCapiNeon.c1(api[26], v2), r00, 0), r01, 1))
        let su1F: u64 = DriverCapiCore.defFn(api, ct, "Simd2__sha512su1", fty: ty3, alwaysInline: false)
        var o1: u64 = DriverCapiNeon.c1(api[26], v2)
        for i in 0..2 {
            let s1: u64 = DriverCapiNeon.emitShaSig(api, ct, fshrFn: fshrFn, fshrTy: fshrTy, ity: ct[5], x: DriverCapiNeon.lane(api, ct, DriverCapiNeon.c2(api[5], su1F, 1), i as u64), r0: 19, r1: 61, r2: 6, isShr: true)
            o1 = DriverCapiNeon.ins(api, ct, o1, DriverCapiNeon.c4(api[35], ct[19], DriverCapiNeon.c4(api[35], ct[19], DriverCapiNeon.lane(api, ct, DriverCapiNeon.c2(api[5], su1F, 0), i as u64), s1, em), DriverCapiNeon.lane(api, ct, DriverCapiNeon.c2(api[5], su1F, 2), i as u64), em), i as u64)
        }
        let _rs1: u64 = DriverCapiNeon.c2(api[55], ct[19], o1)
        let mAll: u64 = DriverCapiNeon.c3(api[24], ct[5], 0xFFFF_FFFF_FFFF_FFFF, 0)
        let hF: u64 = DriverCapiCore.defFn(api, ct, "Simd2__sha512h", fty: ty3, alwaysInline: false)
        let qv: u64 = DriverCapiNeon.c2(api[5], hF, 0)
        let nv: u64 = DriverCapiNeon.c2(api[5], hF, 1)
        let mv: u64 = DriverCapiNeon.c2(api[5], hF, 2)
        let n0: u64 = DriverCapiNeon.lane(api, ct, nv, 0)
        let m1: u64 = DriverCapiNeon.lane(api, ct, mv, 1)
        let v1: u64 = DriverCapiNeon.c4(api[35], ct[19], DriverCapiNeon.c4(api[35], ct[19], DriverCapiNeon.lane(api, ct, qv, 1), DriverCapiNeon.emitShaSig(api, ct, fshrFn: fshrFn, fshrTy: fshrTy, ity: ct[5], x: m1, r0: 14, r1: 18, r2: 41, isShr: false), em), DriverCapiNeon.emitCh(api, ct, x: m1, y: n0, z: DriverCapiNeon.lane(api, ct, nv, 1), mAll: mAll), em)
        let e2: u64 = DriverCapiNeon.c4(api[35], ct[19], v1, DriverCapiNeon.lane(api, ct, mv, 0), em)
        let v0: u64 = DriverCapiNeon.c4(api[35], ct[19], DriverCapiNeon.c4(api[35], ct[19], DriverCapiNeon.lane(api, ct, qv, 0), DriverCapiNeon.emitShaSig(api, ct, fshrFn: fshrFn, fshrTy: fshrTy, ity: ct[5], x: e2, r0: 14, r1: 18, r2: 41, isShr: false), em), DriverCapiNeon.emitCh(api, ct, x: e2, y: m1, z: n0, mAll: mAll), em)
        let _rh: u64 = DriverCapiNeon.c2(api[55], ct[19], DriverCapiNeon.ins(api, ct, DriverCapiNeon.ins(api, ct, DriverCapiNeon.c1(api[26], v2), v0, 0), v1, 1))
        let h2F: u64 = DriverCapiCore.defFn(api, ct, "Simd2__sha512h2", fty: ty3, alwaysInline: false)
        let q2: u64 = DriverCapiNeon.c2(api[5], h2F, 0)
        let m20: u64 = DriverCapiNeon.lane(api, ct, DriverCapiNeon.c2(api[5], h2F, 2), 0)
        let m21: u64 = DriverCapiNeon.lane(api, ct, DriverCapiNeon.c2(api[5], h2F, 2), 1)
        let w1v: u64 = DriverCapiNeon.c4(api[35], ct[19], DriverCapiNeon.c4(api[35], ct[19], DriverCapiNeon.lane(api, ct, q2, 1), DriverCapiNeon.emitShaSig(api, ct, fshrFn: fshrFn, fshrTy: fshrTy, ity: ct[5], x: m20, r0: 28, r1: 34, r2: 39, isShr: false), em), DriverCapiNeon.emitMaj(api, ct, x: m20, y: m21, z: DriverCapiNeon.lane(api, ct, DriverCapiNeon.c2(api[5], h2F, 1), 0)), em)
        let w0v: u64 = DriverCapiNeon.c4(api[35], ct[19], DriverCapiNeon.c4(api[35], ct[19], DriverCapiNeon.lane(api, ct, q2, 0), DriverCapiNeon.emitShaSig(api, ct, fshrFn: fshrFn, fshrTy: fshrTy, ity: ct[5], x: w1v, r0: 28, r1: 34, r2: 39, isShr: false), em), DriverCapiNeon.emitMaj(api, ct, x: w1v, y: m20, z: m21), em)
        let _rh2: u64 = DriverCapiNeon.c2(api[55], ct[19], DriverCapiNeon.ins(api, ct, DriverCapiNeon.ins(api, ct, DriverCapiNeon.c1(api[26], v2), w0v, 0), w1v, 1))
    }
    /// Emits portable RISC-V/generic `Simd4__sdot`/`udot` (`<16 x i8>` -> widening `<16 x i32>` -> `<4 x i32>`).
    pub static fun emitPortableDot(_ api: Span<u64>, _ ct: Span<u64>, fnVal: u64, isSigned: bool) {
        let em = "" as u64
        let v16i32: u64 = DriverCapiNeon.c2(api[73], ct[4], 16)
        let extOp: usize = isSigned ? 67 : 46
        let prod: u64 = DriverCapiNeon.c4(api[37], ct[19], DriverCapiNeon.c4(api[extOp], ct[19], DriverCapiNeon.c2(api[5], fnVal, 1), v16i32, em), DriverCapiNeon.c4(api[extOp], ct[19], DriverCapiNeon.c2(api[5], fnVal, 2), v16i32, em), em)
        var sum: u64 = DriverCapiNeon.c1(api[26], ct[27])
        for g in 0..4 {
            let b: u64 = (g as u64) *% 4
            sum = DriverCapiNeon.ins(api, ct, sum, DriverCapiNeon.c4(api[35], ct[19], DriverCapiNeon.c4(api[35], ct[19], DriverCapiNeon.lane(api, ct, prod, b), DriverCapiNeon.lane(api, ct, prod, b +% 1), em), DriverCapiNeon.c4(api[35], ct[19], DriverCapiNeon.lane(api, ct, prod, b +% 2), DriverCapiNeon.lane(api, ct, prod, b +% 3), em), em), g as u64)
        }
        let _r: u64 = DriverCapiNeon.c2(api[55], ct[19], DriverCapiNeon.c4(api[35], ct[19], DriverCapiNeon.c2(api[5], fnVal, 0), sum, em))
    }
    /// Emits portable RISC-V/generic `Simd16__tbl` (`idx < 16 ? table[idx] : 0`, zero x86/ARM64/WASM intrinsics).
    pub static fun emitPortableTbl(_ api: Span<u64>, _ ct: Span<u64>, tblF: u64) {
        let em = "" as u64
        let tblV: u64 = DriverCapiNeon.c2(api[5], tblF, 0)
        let idxV: u64 = DriverCapiNeon.c2(api[5], tblF, 1)
        let z8: u64 = DriverCapiNeon.c3(api[24], ct[2], 0, 0)
        let c16: u64 = DriverCapiNeon.c3(api[24], ct[2], 16, 0)
        let m15: u64 = DriverCapiNeon.c3(api[24], ct[2], 15, 0)
        var out: u64 = DriverCapiNeon.c1(api[26], ct[26])
        for i in 0..16 {
            let ix: u64 = DriverCapiNeon.lane(api, ct, idxV, i as u64)
            let el: u64 = DriverCapiNeon.c4(api[75], ct[19], tblV, DriverCapiNeon.c4(api[46], ct[19], DriverCapiNeon.c4(api[40], ct[19], ix, m15, em), ct[4], em), em)
            out = DriverCapiNeon.ins(api, ct, out, DriverCapiNeon.c5(api[61], ct[19], DriverCapiNeon.c5(api[45], ct[19], 36, ix, c16, em), el, z8, em), i as u64)
        }
        let _r: u64 = DriverCapiNeon.c2(api[55], ct[19], out)
    }
    /// Initializes all NEON widening, transpose, bitcast, and lane-shift helpers into `ct[18]`.
    pub static fun initNeonKernels(_ api: Span<u64>, _ ct: Span<u64>) {
        DriverCapiNeon.initSimd4ZipAndWide(api, ct)
        DriverCapiNeon.initBitcastsAndShifts(api, ct)
    }
}
