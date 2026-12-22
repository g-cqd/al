/// Pure-`al` Direct LLVM C-API `Simd4<u32>` Runtime Helpers (NEON / ARMv8.2-A Crypto / ChaCha20).
///
/// Emits `<4 x i32>` hardware SIMD runtime helpers (`make`, `load`, `load_u32`, `store`, `store_u32`,
/// `add`, `xor`, `rotl`, `bswap`, `rotate_lanes`, `sha256h`, `sha256h2`, `sha256su0`, `sha256su1`)
/// directly through `libLLVM.dylib` C-API calls (ZERO text IR, ZERO C shims).
mod compiler.driver.al_pure_capi_simd

/// Pure-`al` `Simd4<u32>` LLVM C-API module initializers.
pub struct PureCapiSimd {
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
    private static fun c6(_ fnAddr: u64, _ a: u64, _ b: u64, _ c: u64, _ d: u64, _ e: u64, _ f: u64) -> u64 {
        unsafe { UnsafeRawBuffer.call6(UnsafeRawBuffer.u64ToPointer(fnAddr), a, b, c, d, e, f) }
    }

    private static fun addTargetFeatures(_ api: Span<u64>, _ ct: Span<u64>, fnVal: u64, _ feats: Str, featLen: u64) {
        if api[116] == 0 {
            return
        }
        let kPtr: u64 = unsafe { UnsafeRawBuffer.pointerToU64("target-features") }
        let vPtr: u64 = unsafe { UnsafeRawBuffer.pointerToU64(feats) }
        let attr: u64 = PureCapiSimd.c5(api[116], ct[17], kPtr, 15, vPtr, featLen)
        let _add: u64 = PureCapiSimd.c3(api[9], fnVal, 0xFFFF_FFFF, attr)
    }

    private static fun defFn(_ api: Span<u64>, _ ct: Span<u64>, _ name: Str, fty: u64) -> u64 {
        let fnVal: u64 = PureCapiSimd.c3(api[10], ct[18], unsafe { UnsafeRawBuffer.pointerToU64(name) }, fty)
        let _lk: u64 = PureCapiSimd.c2(api[6], fnVal, 8)
        let _sa: u64 = PureCapiSimd.c3(api[9], fnVal, 0xFFFF_FFFF, ct[16])
        let bb: u64 = PureCapiSimd.c3(api[4], ct[17], fnVal, unsafe { UnsafeRawBuffer.pointerToU64("entry") })
        let _p: u64 = PureCapiSimd.c2(api[3], ct[19], bb)
        fnVal
    }

    private static fun emitBoundsTrap(_ api: Span<u64>, _ ct: Span<u64>, fnVal: u64, spArg: u64, idxArg: u64, minElems: u64) {
        let em: u64 = unsafe { UnsafeRawBuffer.pointerToU64("") }
        let trapTy: u64 = PureCapiSimd.c4(api[13], ct[0], 0, 0, 0)
        let trapFn: u64 = PureCapiSimd.c2(api[11], ct[18], unsafe { UnsafeRawBuffer.pointerToU64("llvm.trap") })
        let cntVal: u64 = PureCapiSimd.c4(api[51], ct[19], spArg, 1, em)
        let inRng: u64 = PureCapiSimd.c5(api[45], ct[19], 37, idxArg, cntVal, em)
        let rem: u64 = PureCapiSimd.c4(api[36], ct[19], cntVal, idxArg, em)
        let hasN: u64 = PureCapiSimd.c5(api[45], ct[19], 35, rem, PureCapiSimd.c3(api[24], ct[5], minElems, 0), em)
        let ok: u64 = PureCapiSimd.c4(api[40], ct[19], inRng, hasN, em)
        let okBb: u64 = PureCapiSimd.c3(api[4], ct[17], fnVal, unsafe { UnsafeRawBuffer.pointerToU64("ok") })
        let badBb: u64 = PureCapiSimd.c3(api[4], ct[17], fnVal, unsafe { UnsafeRawBuffer.pointerToU64("trap") })
        let _br: u64 = PureCapiSimd.c4(api[54], ct[19], ok, okBb, badBb)
        let _p0: u64 = PureCapiSimd.c2(api[3], ct[19], badBb)
        let _tc: u64 = PureCapiSimd.c6(api[57], ct[19], trapTy, trapFn, 0, 0, em)
        let _ur: u64 = PureCapiSimd.c1(api[72], ct[19])
        let _p1: u64 = PureCapiSimd.c2(api[3], ct[19], okBb)
    }

    private static fun initMakeAndMem(_ api: Span<u64>, _ ct: Span<u64>) {
        let em: u64 = unsafe { UnsafeRawBuffer.pointerToU64("") }
        let v4: u64 = ct[27]
        var ps = Span<u64>(stack: 4)
        var ca = Span<u64>(stack: 2)
        // Simd4__make(i32, i32, i32, i32) -> <4 x i32>
        for i in 0..4 {
            ps[i] = ct[4]
        }
        let mkFn: u64 = PureCapiSimd.defFn(api, ct, "Simd4__make", fty: PureCapiSimd.c4(api[13], v4, unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 4, 0))
        var vec: u64 = PureCapiSimd.c1(api[26], v4)
        for i in 0..4 {
            vec = PureCapiSimd.c5(api[74], ct[19], vec, PureCapiSimd.c2(api[5], mkFn, i as u64), PureCapiSimd.c3(api[24], ct[4], i as u64, 0), em)
        }
        let _rmk: u64 = PureCapiSimd.c2(api[55], ct[19], vec)
        // Simd4__load(%al_span, i64) [16 bytes] & Simd4__load_u32(%al_span, i64) [4 u32 elems] with bounds traps.
        ps[0] = ct[7]
        ps[1] = ct[5]
        let ldTy: u64 = PureCapiSimd.c4(api[13], v4, unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 2, 0)
        for k in 0..2 {
            let fnV: u64 = PureCapiSimd.defFn(api, ct, k == 0 ? "Simd4__load" : "Simd4__load_u32", fty: ldTy)
            let spArg: u64 = PureCapiSimd.c2(api[5], fnV, 0)
            let idxArg: u64 = PureCapiSimd.c2(api[5], fnV, 1)
            PureCapiSimd.emitBoundsTrap(api, ct, fnVal: fnV, spArg: spArg, idxArg: idxArg, minElems: k == 0 ? 16 : 4)
            let bp: u64 = PureCapiSimd.c4(api[51], ct[19], spArg, 0, em)
            ca[0] = idxArg
            let gp: u64 = PureCapiSimd.c6(api[50], ct[19], k == 0 ? ct[2] : ct[4], bp, unsafe { UnsafeRawBuffer.pointerToU64(ca.ptr) }, 1, em)
            let lv: u64 = PureCapiSimd.c4(api[33], ct[19], v4, gp, em)
            let _al: u64 = PureCapiSimd.c2(api[68], lv, 1)
            let _rl: u64 = PureCapiSimd.c2(api[55], ct[19], lv)
        }
        // Simd4__store(<4 x i32>, %al_span, i64) & Simd4__store_u32(<4 x i32>, %al_span, i64) with bounds traps.
        ps[0] = v4
        ps[1] = ct[7]
        ps[2] = ct[5]
        let stTy: u64 = PureCapiSimd.c4(api[13], ct[0], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 3, 0)
        for k in 0..2 {
            let fnV: u64 = PureCapiSimd.defFn(api, ct, k == 0 ? "Simd4__store" : "Simd4__store_u32", fty: stTy)
            let spArg: u64 = PureCapiSimd.c2(api[5], fnV, 1)
            let idxArg: u64 = PureCapiSimd.c2(api[5], fnV, 2)
            PureCapiSimd.emitBoundsTrap(api, ct, fnVal: fnV, spArg: spArg, idxArg: idxArg, minElems: k == 0 ? 16 : 4)
            let bp: u64 = PureCapiSimd.c4(api[51], ct[19], spArg, 0, em)
            ca[0] = idxArg
            let gp: u64 = PureCapiSimd.c6(api[50], ct[19], k == 0 ? ct[2] : ct[4], bp, unsafe { UnsafeRawBuffer.pointerToU64(ca.ptr) }, 1, em)
            let sv: u64 = PureCapiSimd.c3(api[34], ct[19], PureCapiSimd.c2(api[5], fnV, 0), gp)
            let _al: u64 = PureCapiSimd.c2(api[68], sv, 1)
            let _rs: u64 = PureCapiSimd.c1(api[56], ct[19])
        }
    }

    private static fun initAluAndRot(_ api: Span<u64>, _ ct: Span<u64>) {
        let em: u64 = unsafe { UnsafeRawBuffer.pointerToU64("") }
        let v4: u64 = ct[27]
        var ps = Span<u64>(stack: 4)
        var ca = Span<u64>(stack: 4)
        // Simd4__add & Simd4__xor
        ps[0] = v4
        ps[1] = v4
        let binTy: u64 = PureCapiSimd.c4(api[13], v4, unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 2, 0)
        for k in 0..2 {
            let fnV: u64 = PureCapiSimd.defFn(api, ct, k == 0 ? "Simd4__add" : "Simd4__xor", fty: binTy)
            let _r: u64 = PureCapiSimd.c2(api[55], ct[19], PureCapiSimd.c4(api[k == 0 ? 35 : 42], ct[19], PureCapiSimd.c2(api[5], fnV, 0), PureCapiSimd.c2(api[5], fnV, 1), em))
        }
        // Simd4__bswap(<4 x i32>) -> <4 x i32> via @llvm.bswap.v4i32
        ps[0] = v4
        let unTy: u64 = PureCapiSimd.c4(api[13], v4, unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 1, 0)
        let bsIntr: u64 = PureCapiSimd.c3(api[10], ct[18], unsafe { UnsafeRawBuffer.pointerToU64("llvm.bswap.v4i32") }, unTy)
        let bsFn: u64 = PureCapiSimd.defFn(api, ct, "Simd4__bswap", fty: unTy)
        ca[0] = PureCapiSimd.c2(api[5], bsFn, 0)
        let _rbs: u64 = PureCapiSimd.c2(api[55], ct[19], PureCapiSimd.c6(api[57], ct[19], unTy, bsIntr, unsafe { UnsafeRawBuffer.pointerToU64(ca.ptr) }, 1, em))
        // Simd4__rotl(<4 x i32>, i32) -> <4 x i32> via @llvm.fshl.v4i32 (zero shift-by-32 poison when n == 0)
        ps[0] = v4
        ps[1] = v4
        ps[2] = v4
        let fshlTy: u64 = PureCapiSimd.c4(api[13], v4, unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 3, 0)
        let fshlIntr: u64 = PureCapiSimd.c3(api[10], ct[18], unsafe { UnsafeRawBuffer.pointerToU64("llvm.fshl.v4i32") }, fshlTy)
        ps[0] = v4
        ps[1] = ct[4]
        let rotTy: u64 = PureCapiSimd.c4(api[13], v4, unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 2, 0)
        let rotFn: u64 = PureCapiSimd.defFn(api, ct, "Simd4__rotl", fty: rotTy)
        let xv: u64 = PureCapiSimd.c2(api[5], rotFn, 0)
        let n32: u64 = PureCapiSimd.c2(api[5], rotFn, 1)
        var vn: u64 = PureCapiSimd.c1(api[26], v4)
        for i in 0..4 {
            vn = PureCapiSimd.c5(api[74], ct[19], vn, n32, PureCapiSimd.c3(api[24], ct[4], i as u64, 0), em)
        }
        ca[0] = xv
        ca[1] = xv
        ca[2] = vn
        let _rr: u64 = PureCapiSimd.c2(api[55], ct[19], PureCapiSimd.c6(api[57], ct[19], fshlTy, fshlIntr, unsafe { UnsafeRawBuffer.pointerToU64(ca.ptr) }, 3, em))
        // Simd4__rotate_lanes(<4 x i32>, i32) -> <4 x i32>
        let rlFn: u64 = PureCapiSimd.defFn(api, ct, "Simd4__rotate_lanes", fty: rotTy)
        let rv: u64 = PureCapiSimd.c2(api[5], rlFn, 0)
        let sh: u64 = PureCapiSimd.c2(api[5], rlFn, 1)
        var outV: u64 = PureCapiSimd.c1(api[26], v4)
        let m3: u64 = PureCapiSimd.c3(api[24], ct[4], 3, 0)
        for i in 0..4 {
            let ic: u64 = PureCapiSimd.c3(api[24], ct[4], i as u64, 0)
            let srcIdx: u64 = PureCapiSimd.c4(api[40], ct[19], PureCapiSimd.c4(api[35], ct[19], ic, sh, em), m3, em)
            let el: u64 = PureCapiSimd.c4(api[75], ct[19], rv, srcIdx, em)
            outV = PureCapiSimd.c5(api[74], ct[19], outV, el, ic, em)
        }
        let _rrl: u64 = PureCapiSimd.c2(api[55], ct[19], outV)
    }

    private static fun initSha256Crypto(_ api: Span<u64>, _ ct: Span<u64>) {
        if Target.arch != .arm64 {
            return
        }
        let em: u64 = unsafe { UnsafeRawBuffer.pointerToU64("") }
        let v4: u64 = ct[27]
        var ps = Span<u64>(stack: 4)
        var ca = Span<u64>(stack: 4)
        // ARMv8.2-A SHA-256 hardware crypto intrinsics (`sha256su0`, `sha256su1`, `sha256h`, `sha256h2`).
        ps[0] = v4
        ps[1] = v4
        let ty2: u64 = PureCapiSimd.c4(api[13], v4, unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 2, 0)
        let su0I: u64 = PureCapiSimd.c3(api[10], ct[18], unsafe { UnsafeRawBuffer.pointerToU64("llvm.aarch64.crypto.sha256su0") }, ty2)
        let su0F: u64 = PureCapiSimd.defFn(api, ct, "Simd4__sha256su0", fty: ty2)
        PureCapiSimd.addTargetFeatures(api, ct, fnVal: su0F, "+sha2", featLen: 5)
        ca[0] = PureCapiSimd.c2(api[5], su0F, 0)
        ca[1] = PureCapiSimd.c2(api[5], su0F, 1)
        let _r0: u64 = PureCapiSimd.c2(api[55], ct[19], PureCapiSimd.c6(api[57], ct[19], ty2, su0I, unsafe { UnsafeRawBuffer.pointerToU64(ca.ptr) }, 2, em))
        ps[2] = v4
        let ty3: u64 = PureCapiSimd.c4(api[13], v4, unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 3, 0)
        for k in 0..3 {
            let iName: Str = k == 0 ? "llvm.aarch64.crypto.sha256su1" : (k == 1 ? "llvm.aarch64.crypto.sha256h" : "llvm.aarch64.crypto.sha256h2")
            let fName: Str = k == 0 ? "Simd4__sha256su1" : (k == 1 ? "Simd4__sha256h" : "Simd4__sha256h2")
            let intr: u64 = PureCapiSimd.c3(api[10], ct[18], unsafe { UnsafeRawBuffer.pointerToU64(iName) }, ty3)
            let fnV: u64 = PureCapiSimd.defFn(api, ct, fName, fty: ty3)
            PureCapiSimd.addTargetFeatures(api, ct, fnVal: fnV, "+sha2", featLen: 5)
            ca[0] = PureCapiSimd.c2(api[5], fnV, 0)
            ca[1] = PureCapiSimd.c2(api[5], fnV, 1)
            ca[2] = PureCapiSimd.c2(api[5], fnV, 2)
            let _rk: u64 = PureCapiSimd.c2(api[55], ct[19], PureCapiSimd.c6(api[57], ct[19], ty3, intr, unsafe { UnsafeRawBuffer.pointerToU64(ca.ptr) }, 3, em))
        }
    }

    private static fun initSimd16Tbl(_ api: Span<u64>, _ ct: Span<u64>, v16: u64, binTy: u64) {
        let em: u64 = unsafe { UnsafeRawBuffer.pointerToU64("") }
        var ca = Span<u64>(stack: 2)
        if Target.arch == .arm64 {
            let tblI: u64 = PureCapiSimd.c3(api[10], ct[18], unsafe { UnsafeRawBuffer.pointerToU64("llvm.aarch64.neon.tbl1.v16i8") }, binTy)
            let tblF: u64 = PureCapiSimd.defFn(api, ct, "Simd16__tbl", fty: binTy)
            ca[0] = PureCapiSimd.c2(api[5], tblF, 0)
            ca[1] = PureCapiSimd.c2(api[5], tblF, 1)
            let _rtb: u64 = PureCapiSimd.c2(api[55], ct[19], PureCapiSimd.c6(api[57], ct[19], binTy, tblI, unsafe { UnsafeRawBuffer.pointerToU64(ca.ptr) }, 2, em))
            return
        }
        // Portable 16-byte lookup table (`idx < 16 ? table[idx] : 0`) for x86_64 / wasm32.
        let tblF: u64 = PureCapiSimd.defFn(api, ct, "Simd16__tbl", fty: binTy)
        let tblV: u64 = PureCapiSimd.c2(api[5], tblF, 0)
        let idxV: u64 = PureCapiSimd.c2(api[5], tblF, 1)
        let buf: u64 = PureCapiSimd.c3(api[31], ct[19], v16, em)
        let _sb: u64 = PureCapiSimd.c3(api[34], ct[19], tblV, buf)
        let c0: u64 = PureCapiSimd.c3(api[24], ct[2], 0, 0)
        let c15: u64 = PureCapiSimd.c3(api[24], ct[2], 15, 0)
        let c16: u64 = PureCapiSimd.c3(api[24], ct[2], 16, 0)
        var resV: u64 = PureCapiSimd.c1(api[26], v16)
        for i in 0..16 {
            let ic: u64 = PureCapiSimd.c3(api[24], ct[4], i as u64, 0)
            let rawI: u64 = PureCapiSimd.c4(api[75], ct[19], idxV, ic, em)
            let inRng: u64 = PureCapiSimd.c5(api[45], ct[19], 36, rawI, c16, em)
            let safeI: u64 = PureCapiSimd.c4(api[40], ct[19], rawI, c15, em)
            ca[0] = PureCapiSimd.c4(api[46], ct[19], safeI, ct[5], em)
            let ep: u64 = PureCapiSimd.c6(api[50], ct[19], ct[2], buf, unsafe { UnsafeRawBuffer.pointerToU64(ca.ptr) }, 1, em)
            let lv: u64 = PureCapiSimd.c4(api[33], ct[19], ct[2], ep, em)
            let bv: u64 = PureCapiSimd.c5(api[61], ct[19], inRng, lv, c0, em)
            resV = PureCapiSimd.c5(api[74], ct[19], resV, bv, ic, em)
        }
        let _rtb: u64 = PureCapiSimd.c2(api[55], ct[19], resV)
    }

    private static fun initSimd16Ext(_ api: Span<u64>, _ ct: Span<u64>) {
        let em: u64 = unsafe { UnsafeRawBuffer.pointerToU64("") }
        let v16: u64 = ct[26]
        var ps = Span<u64>(stack: 16)
        var ca = Span<u64>(stack: 4)
        // Simd16__zero() -> <16 x i8> zeroinitializer
        let zFn: u64 = PureCapiSimd.defFn(api, ct, "Simd16__zero", fty: PureCapiSimd.c4(api[13], v16, 0, 0, 0))
        let _rz: u64 = PureCapiSimd.c2(api[55], ct[19], PureCapiSimd.c1(api[25], v16))
        let _keepZ: u64 = zFn
        // Simd16__make(i8 x 16) -> <16 x i8>
        for i in 0..16 {
            ps[i] = ct[2]
        }
        let mkFn: u64 = PureCapiSimd.defFn(api, ct, "Simd16__make", fty: PureCapiSimd.c4(api[13], v16, unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 16, 0))
        var vec: u64 = PureCapiSimd.c1(api[26], v16)
        for i in 0..16 {
            vec = PureCapiSimd.c5(api[74], ct[19], vec, PureCapiSimd.c2(api[5], mkFn, i as u64), PureCapiSimd.c3(api[24], ct[4], i as u64, 0), em)
        }
        let _rmk: u64 = PureCapiSimd.c2(api[55], ct[19], vec)
        ps[0] = v16
        ps[1] = v16
        let binTy: u64 = PureCapiSimd.c4(api[13], v16, unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 2, 0)
        PureCapiSimd.initSimd16Tbl(api, ct, v16: v16, binTy: binTy)
        // Simd16__sub(<16 x i8>, <16 x i8>) -> <16 x i8>
        let subF: u64 = PureCapiSimd.defFn(api, ct, "Simd16__sub", fty: binTy)
        let _rsu: u64 = PureCapiSimd.c2(api[55], ct[19], PureCapiSimd.c4(api[36], ct[19], PureCapiSimd.c2(api[5], subF, 0), PureCapiSimd.c2(api[5], subF, 1), em))
        // Simd16__shl & Simd16__shr (<16 x i8>, i8) -> <16 x i8>
        ps[0] = v16
        ps[1] = ct[2]
        let shTy: u64 = PureCapiSimd.c4(api[13], v16, unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 2, 0)
        for k in 0..2 {
            let fnV: u64 = PureCapiSimd.defFn(api, ct, k == 0 ? "Simd16__shl" : "Simd16__shr", fty: shTy)
            let sv: u64 = PureCapiSimd.c2(api[5], fnV, 1)
            var amt: u64 = PureCapiSimd.c1(api[26], v16)
            for i in 0..16 {
                amt = PureCapiSimd.c5(api[74], ct[19], amt, sv, PureCapiSimd.c3(api[24], ct[4], i as u64, 0), em)
            }
            let _rsh: u64 = PureCapiSimd.c2(api[55], ct[19], PureCapiSimd.c4(api[k == 0 ? 43 : 44], ct[19], PureCapiSimd.c2(api[5], fnV, 0), amt, em))
        }
        // Simd16__store(<16 x i8>, %al_span, i64) with overflow-safe 16-byte bounds trap.
        ps[0] = v16
        ps[1] = ct[7]
        ps[2] = ct[5]
        let stF: u64 = PureCapiSimd.defFn(api, ct, "Simd16__store", fty: PureCapiSimd.c4(api[13], ct[0], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 3, 0))
        let spArg: u64 = PureCapiSimd.c2(api[5], stF, 1)
        let idxArg: u64 = PureCapiSimd.c2(api[5], stF, 2)
        PureCapiSimd.emitBoundsTrap(api, ct, fnVal: stF, spArg: spArg, idxArg: idxArg, minElems: 16)
        let bp: u64 = PureCapiSimd.c4(api[51], ct[19], spArg, 0, em)
        ca[0] = idxArg
        let gp: u64 = PureCapiSimd.c6(api[50], ct[19], ct[2], bp, unsafe { UnsafeRawBuffer.pointerToU64(ca.ptr) }, 1, em)
        let sv2: u64 = PureCapiSimd.c3(api[34], ct[19], PureCapiSimd.c2(api[5], stF, 0), gp)
        let _al: u64 = PureCapiSimd.c2(api[68], sv2, 1)
        let _rst: u64 = PureCapiSimd.c1(api[56], ct[19])
    }

    private static fun initSimd4Extra(_ api: Span<u64>, _ ct: Span<u64>) {
        let em: u64 = unsafe { UnsafeRawBuffer.pointerToU64("") }
        let v4: u64 = ct[27]
        var ps = Span<u64>(stack: 4)
        // Simd4__splat(i32) -> <4 x i32>
        ps[0] = ct[4]
        let spF: u64 = PureCapiSimd.defFn(api, ct, "Simd4__splat", fty: PureCapiSimd.c4(api[13], v4, unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 1, 0))
        var sv: u64 = PureCapiSimd.c1(api[26], v4)
        let spArg: u64 = PureCapiSimd.c2(api[5], spF, 0)
        for i in 0..4 {
            sv = PureCapiSimd.c5(api[74], ct[19], sv, spArg, PureCapiSimd.c3(api[24], ct[4], i as u64, 0), em)
        }
        let _rsp: u64 = PureCapiSimd.c2(api[55], ct[19], sv)
        // Simd4__lane(<4 x i32>, i32) -> i32 (masked & 3 -> zero poison)
        ps[0] = v4
        ps[1] = ct[4]
        let lnF: u64 = PureCapiSimd.defFn(api, ct, "Simd4__lane", fty: PureCapiSimd.c4(api[13], ct[4], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 2, 0))
        let lnIdx: u64 = PureCapiSimd.c4(api[40], ct[19], PureCapiSimd.c2(api[5], lnF, 1), PureCapiSimd.c3(api[24], ct[4], 3, 0), em)
        let _rln: u64 = PureCapiSimd.c2(api[55], ct[19], PureCapiSimd.c4(api[75], ct[19], PureCapiSimd.c2(api[5], lnF, 0), lnIdx, em))
        // Simd4__min / Simd4__max / Simd4__sub / Simd4__mul
        ps[1] = v4
        let binTy: u64 = PureCapiSimd.c4(api[13], v4, unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 2, 0)
        for k in 0..2 {
            let mmF: u64 = PureCapiSimd.defFn(api, ct, k == 0 ? "Simd4__min" : "Simd4__max", fty: binTy)
            let a0: u64 = PureCapiSimd.c2(api[5], mmF, 0)
            let b0: u64 = PureCapiSimd.c2(api[5], mmF, 1)
            let cmp: u64 = PureCapiSimd.c5(api[45], ct[19], k == 0 ? 36 : 34, a0, b0, em)
            let _rmm: u64 = PureCapiSimd.c2(api[55], ct[19], PureCapiSimd.c5(api[61], ct[19], cmp, a0, b0, em))
        }
        for k in 0..2 {
            let arF: u64 = PureCapiSimd.defFn(api, ct, k == 0 ? "Simd4__sub" : "Simd4__mul", fty: binTy)
            let _rar: u64 = PureCapiSimd.c2(api[55], ct[19], PureCapiSimd.c4(api[k == 0 ? 36 : 37], ct[19], PureCapiSimd.c2(api[5], arF, 0), PureCapiSimd.c2(api[5], arF, 1), em))
        }
        // Simd4__reduce_add(<4 x i32>) -> i32
        let raF: u64 = PureCapiSimd.defFn(api, ct, "Simd4__reduce_add", fty: PureCapiSimd.c4(api[13], ct[4], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 1, 0))
        let raV: u64 = PureCapiSimd.c2(api[5], raF, 0)
        let s01: u64 = PureCapiSimd.c4(api[35], ct[19], PureCapiSimd.c4(api[75], ct[19], raV, PureCapiSimd.c3(api[24], ct[4], 0, 0), em), PureCapiSimd.c4(api[75], ct[19], raV, PureCapiSimd.c3(api[24], ct[4], 1, 0), em), em)
        let s23: u64 = PureCapiSimd.c4(api[35], ct[19], PureCapiSimd.c4(api[75], ct[19], raV, PureCapiSimd.c3(api[24], ct[4], 2, 0), em), PureCapiSimd.c4(api[75], ct[19], raV, PureCapiSimd.c3(api[24], ct[4], 3, 0), em), em)
        let _rra: u64 = PureCapiSimd.c2(api[55], ct[19], PureCapiSimd.c4(api[35], ct[19], s01, s23, em))
    }

    private static fun initSimd4F32Mem(_ api: Span<u64>, _ ct: Span<u64>) {
        if ct.count < 33 || ct[32] == 0 {
            return
        }
        let em: u64 = unsafe { UnsafeRawBuffer.pointerToU64("") }
        let vf: u64 = ct[32]
        var ps = Span<u64>(stack: 4)
        var ca = Span<u64>(stack: 2)
        // Simd4F32__make(f32 x 4) -> <4 x float>
        for i in 0..4 {
            ps[i] = ct[24]
        }
        let mkF: u64 = PureCapiSimd.defFn(api, ct, "Simd4F32__make", fty: PureCapiSimd.c4(api[13], vf, unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 4, 0))
        var mv: u64 = PureCapiSimd.c1(api[26], vf)
        for i in 0..4 {
            mv = PureCapiSimd.c5(api[74], ct[19], mv, PureCapiSimd.c2(api[5], mkF, i as u64), PureCapiSimd.c3(api[24], ct[4], i as u64, 0), em)
        }
        let _rmk: u64 = PureCapiSimd.c2(api[55], ct[19], mv)
        // Simd4F32__splat(f32) -> <4 x float>
        let spF: u64 = PureCapiSimd.defFn(api, ct, "Simd4F32__splat", fty: PureCapiSimd.c4(api[13], vf, unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 1, 0))
        var sv: u64 = PureCapiSimd.c1(api[26], vf)
        let spA: u64 = PureCapiSimd.c2(api[5], spF, 0)
        for i in 0..4 {
            sv = PureCapiSimd.c5(api[74], ct[19], sv, spA, PureCapiSimd.c3(api[24], ct[4], i as u64, 0), em)
        }
        let _rsp: u64 = PureCapiSimd.c2(api[55], ct[19], sv)
        // Simd4F32__load(%al_span, i64) -> <4 x float> (bounds-checked 4 f32 elems)
        ps[0] = ct[7]
        ps[1] = ct[5]
        let ldF: u64 = PureCapiSimd.defFn(api, ct, "Simd4F32__load", fty: PureCapiSimd.c4(api[13], vf, unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 2, 0))
        let ldSp: u64 = PureCapiSimd.c2(api[5], ldF, 0)
        let ldIdx: u64 = PureCapiSimd.c2(api[5], ldF, 1)
        PureCapiSimd.emitBoundsTrap(api, ct, fnVal: ldF, spArg: ldSp, idxArg: ldIdx, minElems: 4)
        ca[0] = ldIdx
        let ldGp: u64 = PureCapiSimd.c6(api[50], ct[19], ct[24], PureCapiSimd.c4(api[51], ct[19], ldSp, 0, em), unsafe { UnsafeRawBuffer.pointerToU64(ca.ptr) }, 1, em)
        let ldV: u64 = PureCapiSimd.c4(api[33], ct[19], vf, ldGp, em)
        let _al0: u64 = PureCapiSimd.c2(api[68], ldV, 4)
        let _rld: u64 = PureCapiSimd.c2(api[55], ct[19], ldV)
        // Simd4F32__store(<4 x float>, %al_span, i64) (bounds-checked 4 f32 elems)
        ps[0] = vf
        ps[1] = ct[7]
        ps[2] = ct[5]
        let stF: u64 = PureCapiSimd.defFn(api, ct, "Simd4F32__store", fty: PureCapiSimd.c4(api[13], ct[0], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 3, 0))
        let stSp: u64 = PureCapiSimd.c2(api[5], stF, 1)
        let stIdx: u64 = PureCapiSimd.c2(api[5], stF, 2)
        PureCapiSimd.emitBoundsTrap(api, ct, fnVal: stF, spArg: stSp, idxArg: stIdx, minElems: 4)
        ca[0] = stIdx
        let stGp: u64 = PureCapiSimd.c6(api[50], ct[19], ct[24], PureCapiSimd.c4(api[51], ct[19], stSp, 0, em), unsafe { UnsafeRawBuffer.pointerToU64(ca.ptr) }, 1, em)
        let stV: u64 = PureCapiSimd.c3(api[34], ct[19], PureCapiSimd.c2(api[5], stF, 0), stGp)
        let _al1: u64 = PureCapiSimd.c2(api[68], stV, 4)
        let _rst: u64 = PureCapiSimd.c1(api[56], ct[19])
    }

    private static fun initSimd4F32Ops(_ api: Span<u64>, _ ct: Span<u64>) {
        if ct.count < 33 || ct[32] == 0 {
            return
        }
        let em: u64 = unsafe { UnsafeRawBuffer.pointerToU64("") }
        let vf: u64 = ct[32]
        var ps = Span<u64>(stack: 4)
        var ca = Span<u64>(stack: 3)
        // Simd4F32__fma(a, b, c) -> @llvm.fma.v4f32(a, b, c) (hardware NEON fmla.4s)
        ps[0] = vf
        ps[1] = vf
        ps[2] = vf
        let fmaTy: u64 = PureCapiSimd.c4(api[13], vf, unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 3, 0)
        let fmaI: u64 = PureCapiSimd.c3(api[10], ct[18], unsafe { UnsafeRawBuffer.pointerToU64("llvm.fma.v4f32") }, fmaTy)
        let fmaF: u64 = PureCapiSimd.defFn(api, ct, "Simd4F32__fma", fty: fmaTy)
        for i in 0..3 {
            ca[i] = PureCapiSimd.c2(api[5], fmaF, i as u64)
        }
        let _rfm: u64 = PureCapiSimd.c2(api[55], ct[19], PureCapiSimd.c6(api[57], ct[19], fmaTy, fmaI, unsafe { UnsafeRawBuffer.pointerToU64(ca.ptr) }, 3, em))
        // Simd4F32__add / sub / mul
        let binTy: u64 = PureCapiSimd.c4(api[13], vf, unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 2, 0)
        for k in 0..3 {
            let nm: Str = k == 0 ? "Simd4F32__add" : (k == 1 ? "Simd4F32__sub" : "Simd4F32__mul")
            let opI: usize = k == 0 ? 78 : (k == 1 ? 79 : 80)
            let bF: u64 = PureCapiSimd.defFn(api, ct, nm, fty: binTy)
            let _rb: u64 = PureCapiSimd.c2(api[55], ct[19], PureCapiSimd.c4(api[opI], ct[19], PureCapiSimd.c2(api[5], bF, 0), PureCapiSimd.c2(api[5], bF, 1), em))
        }
        // Simd4F32__lane(<4 x float>, i32) -> float (masked & 3 -> zero poison)
        ps[1] = ct[4]
        let lnF: u64 = PureCapiSimd.defFn(api, ct, "Simd4F32__lane", fty: PureCapiSimd.c4(api[13], ct[24], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 2, 0))
        let lnI: u64 = PureCapiSimd.c4(api[40], ct[19], PureCapiSimd.c2(api[5], lnF, 1), PureCapiSimd.c3(api[24], ct[4], 3, 0), em)
        let _rln: u64 = PureCapiSimd.c2(api[55], ct[19], PureCapiSimd.c4(api[75], ct[19], PureCapiSimd.c2(api[5], lnF, 0), lnI, em))
        // Simd4F32__reduce_add(<4 x float>) -> float
        let raF: u64 = PureCapiSimd.defFn(api, ct, "Simd4F32__reduce_add", fty: PureCapiSimd.c4(api[13], ct[24], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 1, 0))
        let raV: u64 = PureCapiSimd.c2(api[5], raF, 0)
        let s01: u64 = PureCapiSimd.c4(api[78], ct[19], PureCapiSimd.c4(api[75], ct[19], raV, PureCapiSimd.c3(api[24], ct[4], 0, 0), em), PureCapiSimd.c4(api[75], ct[19], raV, PureCapiSimd.c3(api[24], ct[4], 1, 0), em), em)
        let s23: u64 = PureCapiSimd.c4(api[78], ct[19], PureCapiSimd.c4(api[75], ct[19], raV, PureCapiSimd.c3(api[24], ct[4], 2, 0), em), PureCapiSimd.c4(api[75], ct[19], raV, PureCapiSimd.c3(api[24], ct[4], 3, 0), em), em)
        let _rra: u64 = PureCapiSimd.c2(api[55], ct[19], PureCapiSimd.c4(api[78], ct[19], s01, s23, em))
    }

    /// Initializes all `Simd4<u32>`, `Simd4<f32>`, and extended `Simd16<u8>` runtime helpers into `ct[18]` (`modVal`).
    pub static fun initSimd4(_ api: Span<u64>, _ ct: Span<u64>) {
        PureCapiSimd.initMakeAndMem(api, ct)
        PureCapiSimd.initAluAndRot(api, ct)
        PureCapiSimd.initSha256Crypto(api, ct)
        PureCapiSimd.initSimd4Extra(api, ct)
        PureCapiSimd.initSimd4F32Mem(api, ct)
        PureCapiSimd.initSimd4F32Ops(api, ct)
        PureCapiSimd.initSimd16Ext(api, ct)
    }
}
