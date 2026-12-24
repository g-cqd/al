/// Pure-`al` Direct LLVM C-API `Simd4<u32>` Runtime Helpers (NEON / ARMv8.2-A Crypto / ChaCha20).
///
/// Emits `<4 x i32>` hardware SIMD runtime helpers (`make`, `load`, `load_u32`, `store`, `store_u32`,
/// `add`, `xor`, `rotl`, `bswap`, `rotate_lanes`, `sha256h`, `sha256h2`, `sha256su0`, `sha256su1`)
/// directly through `libLLVM.dylib` C-API calls (ZERO text IR, ZERO C shims).
proven mod compiler.driver.al_capi_simd

/// Pure-`al` `Simd4<u32>` LLVM C-API module initializers.
pub struct DriverCapiSimd {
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
    private static fun c6(_ fnAddr: u64, _ a: u64, _ b: u64, _ c: u64, _ d: u64, _ e: u64, _ f: u64) -> u64 {
        unsafe { UnsafeRawBuffer.call6(fnAddr as Str, a, b, c, d, e, f) }
    }

    private static fun addTargetFeatures(_ api: Span<u64>, _ ct: Span<u64>, fnVal: u64, _ feats: Str, featLen: u64) {
        if api[116] == 0 {
            return
        }
        let kPtr: u64 = "target-features"
        let vPtr: u64 = feats
        let attr: u64 = DriverCapiSimd.c5(api[116], ct[17], kPtr, 15, vPtr, featLen)
        let _add: u64 = DriverCapiSimd.c3(api[9], fnVal, 0xFFFF_FFFF, attr)
    }

    private static fun defFn(_ api: Span<u64>, _ ct: Span<u64>, _ name: Str, fty: u64) -> u64 {
        let fnVal: u64 = DriverCapiSimd.c3(api[10], ct[18], name as u64, fty)
        let _lk: u64 = DriverCapiSimd.c2(api[6], fnVal, 8)
        let _sa: u64 = DriverCapiSimd.c3(api[9], fnVal, 0xFFFF_FFFF, ct[16])
        let bb: u64 = DriverCapiSimd.c3(api[4], ct[17], fnVal, "entry" as u64)
        let _p: u64 = DriverCapiSimd.c2(api[3], ct[19], bb)
        fnVal
    }

    private static fun emitBoundsTrap(_ api: Span<u64>, _ ct: Span<u64>, fnVal: u64, spArg: u64, idxArg: u64, minElems: u64) {
        let em: u64 = ""
        let trapTy: u64 = DriverCapiSimd.c4(api[13], ct[0], 0, 0, 0)
        let trapFn: u64 = DriverCapiSimd.c2(api[11], ct[18], "llvm.trap" as u64)
        let cntVal: u64 = DriverCapiSimd.c4(api[51], ct[19], spArg, 1, em)
        let inRng: u64 = DriverCapiSimd.c5(api[45], ct[19], 37, idxArg, cntVal, em)
        let rem: u64 = DriverCapiSimd.c4(api[36], ct[19], cntVal, idxArg, em)
        let hasN: u64 = DriverCapiSimd.c5(api[45], ct[19], 35, rem, DriverCapiSimd.c3(api[24], ct[5], minElems, 0), em)
        let ok: u64 = DriverCapiSimd.c4(api[40], ct[19], inRng, hasN, em)
        let okBb: u64 = DriverCapiSimd.c3(api[4], ct[17], fnVal, "ok" as u64)
        let badBb: u64 = DriverCapiSimd.c3(api[4], ct[17], fnVal, "trap" as u64)
        let _br: u64 = DriverCapiSimd.c4(api[54], ct[19], ok, okBb, badBb)
        let _p0: u64 = DriverCapiSimd.c2(api[3], ct[19], badBb)
        let _tc: u64 = DriverCapiSimd.c6(api[57], ct[19], trapTy, trapFn, 0, 0, em)
        let _ur: u64 = DriverCapiSimd.c1(api[72], ct[19])
        let _p1: u64 = DriverCapiSimd.c2(api[3], ct[19], okBb)
    }

    private static fun initMakeAndMem(_ api: Span<u64>, _ ct: Span<u64>) {
        let em: u64 = ""
        let v4: u64 = ct[27]
        var ps = Span<u64>(stack: 4)
        var ca = Span<u64>(stack: 2)
        // Simd4__make(i32, i32, i32, i32) -> <4 x i32>
        for i in 0..4 {
            ps[i] = ct[4]
        }
        let mkFn: u64 = DriverCapiSimd.defFn(api, ct, "Simd4__make", fty: DriverCapiSimd.c4(api[13], v4, ps.rawPtr as u64, 4, 0))
        var vec: u64 = DriverCapiSimd.c1(api[26], v4)
        for i in 0..4 {
            vec = DriverCapiSimd.c5(api[74], ct[19], vec, DriverCapiSimd.c2(api[5], mkFn, i as u64), DriverCapiSimd.c3(api[24], ct[4], i as u64, 0), em)
        }
        let _rmk: u64 = DriverCapiSimd.c2(api[55], ct[19], vec)
        // Simd4__load(%al_span, i64) [16 bytes] & Simd4__load_u32(%al_span, i64) [4 u32 elems] with bounds traps.
        ps[0] = ct[7]
        ps[1] = ct[5]
        let ldTy: u64 = DriverCapiSimd.c4(api[13], v4, ps.rawPtr as u64, 2, 0)
        for k in 0..2 {
            let fnV: u64 = DriverCapiSimd.defFn(api, ct, k == 0 ? "Simd4__load" : "Simd4__load_u32", fty: ldTy)
            let spArg: u64 = DriverCapiSimd.c2(api[5], fnV, 0)
            let idxArg: u64 = DriverCapiSimd.c2(api[5], fnV, 1)
            DriverCapiSimd.emitBoundsTrap(api, ct, fnVal: fnV, spArg: spArg, idxArg: idxArg, minElems: k == 0 ? 16 : 4)
            let bp: u64 = DriverCapiSimd.c4(api[51], ct[19], spArg, 0, em)
            ca[0] = idxArg
            let gp: u64 = DriverCapiSimd.c6(api[50], ct[19], k == 0 ? ct[2] : ct[4], bp, ca.rawPtr as u64, 1, em)
            let lv: u64 = DriverCapiSimd.c4(api[33], ct[19], v4, gp, em)
            let _al: u64 = DriverCapiSimd.c2(api[68], lv, 1)
            let _rl: u64 = DriverCapiSimd.c2(api[55], ct[19], lv)
        }
        // Simd4__store(<4 x i32>, %al_span, i64) & Simd4__store_u32(<4 x i32>, %al_span, i64) with bounds traps.
        ps[0] = v4
        ps[1] = ct[7]
        ps[2] = ct[5]
        let stTy: u64 = DriverCapiSimd.c4(api[13], ct[0], ps.rawPtr as u64, 3, 0)
        for k in 0..2 {
            let fnV: u64 = DriverCapiSimd.defFn(api, ct, k == 0 ? "Simd4__store" : "Simd4__store_u32", fty: stTy)
            let spArg: u64 = DriverCapiSimd.c2(api[5], fnV, 1)
            let idxArg: u64 = DriverCapiSimd.c2(api[5], fnV, 2)
            DriverCapiSimd.emitBoundsTrap(api, ct, fnVal: fnV, spArg: spArg, idxArg: idxArg, minElems: k == 0 ? 16 : 4)
            let bp: u64 = DriverCapiSimd.c4(api[51], ct[19], spArg, 0, em)
            ca[0] = idxArg
            let gp: u64 = DriverCapiSimd.c6(api[50], ct[19], k == 0 ? ct[2] : ct[4], bp, ca.rawPtr as u64, 1, em)
            let sv: u64 = DriverCapiSimd.c3(api[34], ct[19], DriverCapiSimd.c2(api[5], fnV, 0), gp)
            let _al: u64 = DriverCapiSimd.c2(api[68], sv, 1)
            let _rs: u64 = DriverCapiSimd.c1(api[56], ct[19])
        }
    }

    private static fun initAluAndRot(_ api: Span<u64>, _ ct: Span<u64>) {
        let em: u64 = ""
        let v4: u64 = ct[27]
        var ps = Span<u64>(stack: 4)
        var ca = Span<u64>(stack: 4)
        // Simd4__add & Simd4__xor
        ps[0] = v4
        ps[1] = v4
        let binTy: u64 = DriverCapiSimd.c4(api[13], v4, ps.rawPtr as u64, 2, 0)
        for k in 0..2 {
            let fnV: u64 = DriverCapiSimd.defFn(api, ct, k == 0 ? "Simd4__add" : "Simd4__xor", fty: binTy)
            let _r: u64 = DriverCapiSimd.c2(api[55], ct[19], DriverCapiSimd.c4(api[k == 0 ? 35 : 42], ct[19], DriverCapiSimd.c2(api[5], fnV, 0), DriverCapiSimd.c2(api[5], fnV, 1), em))
        }
        // Simd4__bswap(<4 x i32>) -> <4 x i32> via @llvm.bswap.v4i32
        ps[0] = v4
        let unTy: u64 = DriverCapiSimd.c4(api[13], v4, ps.rawPtr as u64, 1, 0)
        let bsIntr: u64 = DriverCapiSimd.c3(api[10], ct[18], "llvm.bswap.v4i32" as u64, unTy)
        let bsFn: u64 = DriverCapiSimd.defFn(api, ct, "Simd4__bswap", fty: unTy)
        ca[0] = DriverCapiSimd.c2(api[5], bsFn, 0)
        let _rbs: u64 = DriverCapiSimd.c2(api[55], ct[19], DriverCapiSimd.c6(api[57], ct[19], unTy, bsIntr, ca.rawPtr as u64, 1, em))
        // Simd4__rotl(<4 x i32>, i32) -> <4 x i32> via @llvm.fshl.v4i32 (zero shift-by-32 poison when n == 0)
        ps[0] = v4
        ps[1] = v4
        ps[2] = v4
        let fshlTy: u64 = DriverCapiSimd.c4(api[13], v4, ps.rawPtr as u64, 3, 0)
        let fshlIntr: u64 = DriverCapiSimd.c3(api[10], ct[18], "llvm.fshl.v4i32" as u64, fshlTy)
        ps[0] = v4
        ps[1] = ct[4]
        let rotTy: u64 = DriverCapiSimd.c4(api[13], v4, ps.rawPtr as u64, 2, 0)
        let rotFn: u64 = DriverCapiSimd.defFn(api, ct, "Simd4__rotl", fty: rotTy)
        let xv: u64 = DriverCapiSimd.c2(api[5], rotFn, 0)
        let n32: u64 = DriverCapiSimd.c2(api[5], rotFn, 1)
        var vn: u64 = DriverCapiSimd.c1(api[26], v4)
        for i in 0..4 {
            vn = DriverCapiSimd.c5(api[74], ct[19], vn, n32, DriverCapiSimd.c3(api[24], ct[4], i as u64, 0), em)
        }
        ca[0] = xv
        ca[1] = xv
        ca[2] = vn
        let _rr: u64 = DriverCapiSimd.c2(api[55], ct[19], DriverCapiSimd.c6(api[57], ct[19], fshlTy, fshlIntr, ca.rawPtr as u64, 3, em))
        // Simd4__rotate_lanes(<4 x i32>, i32) -> <4 x i32>
        let rlFn: u64 = DriverCapiSimd.defFn(api, ct, "Simd4__rotate_lanes", fty: rotTy)
        let rv: u64 = DriverCapiSimd.c2(api[5], rlFn, 0)
        let sh: u64 = DriverCapiSimd.c2(api[5], rlFn, 1)
        var outV: u64 = DriverCapiSimd.c1(api[26], v4)
        let m3: u64 = DriverCapiSimd.c3(api[24], ct[4], 3, 0)
        for i in 0..4 {
            let ic: u64 = DriverCapiSimd.c3(api[24], ct[4], i as u64, 0)
            let srcIdx: u64 = DriverCapiSimd.c4(api[40], ct[19], DriverCapiSimd.c4(api[35], ct[19], ic, sh, em), m3, em)
            let el: u64 = DriverCapiSimd.c4(api[75], ct[19], rv, srcIdx, em)
            outV = DriverCapiSimd.c5(api[74], ct[19], outV, el, ic, em)
        }
        let _rrl: u64 = DriverCapiSimd.c2(api[55], ct[19], outV)
    }

    private static fun initSha256Crypto(_ api: Span<u64>, _ ct: Span<u64>, isArm64: bool) {
        if !isArm64 {
            return
        }
        let em: u64 = ""
        let v4: u64 = ct[27]
        var ps = Span<u64>(stack: 4)
        var ca = Span<u64>(stack: 4)
        // ARMv8.2-A SHA-256 hardware crypto intrinsics (`sha256su0`, `sha256su1`, `sha256h`, `sha256h2`).
        ps[0] = v4
        ps[1] = v4
        let ty2: u64 = DriverCapiSimd.c4(api[13], v4, ps.rawPtr as u64, 2, 0)
        let su0I: u64 = DriverCapiSimd.c3(api[10], ct[18], "llvm.aarch64.crypto.sha256su0" as u64, ty2)
        let su0F: u64 = DriverCapiSimd.defFn(api, ct, "Simd4__sha256su0", fty: ty2)
        DriverCapiSimd.addTargetFeatures(api, ct, fnVal: su0F, "+sha2", featLen: 5)
        ca[0] = DriverCapiSimd.c2(api[5], su0F, 0)
        ca[1] = DriverCapiSimd.c2(api[5], su0F, 1)
        let _r0: u64 = DriverCapiSimd.c2(api[55], ct[19], DriverCapiSimd.c6(api[57], ct[19], ty2, su0I, ca.rawPtr as u64, 2, em))
        ps[2] = v4
        let ty3: u64 = DriverCapiSimd.c4(api[13], v4, ps.rawPtr as u64, 3, 0)
        for k in 0..3 {
            let iName: Str = k == 0 ? "llvm.aarch64.crypto.sha256su1" : (k == 1 ? "llvm.aarch64.crypto.sha256h" : "llvm.aarch64.crypto.sha256h2")
            let fName: Str = k == 0 ? "Simd4__sha256su1" : (k == 1 ? "Simd4__sha256h" : "Simd4__sha256h2")
            let intr: u64 = DriverCapiSimd.c3(api[10], ct[18], iName as u64, ty3)
            let fnV: u64 = DriverCapiSimd.defFn(api, ct, fName, fty: ty3)
            DriverCapiSimd.addTargetFeatures(api, ct, fnVal: fnV, "+sha2", featLen: 5)
            ca[0] = DriverCapiSimd.c2(api[5], fnV, 0)
            ca[1] = DriverCapiSimd.c2(api[5], fnV, 1)
            ca[2] = DriverCapiSimd.c2(api[5], fnV, 2)
            let _rk: u64 = DriverCapiSimd.c2(api[55], ct[19], DriverCapiSimd.c6(api[57], ct[19], ty3, intr, ca.rawPtr as u64, 3, em))
        }
    }

    private static fun initSimd16Tbl(_ api: Span<u64>, _ ct: Span<u64>, v16: u64, binTy: u64, isArm64: bool) {
        let em: u64 = ""
        var ca = Span<u64>(stack: 2)
        if isArm64 {
            let tblI: u64 = DriverCapiSimd.c3(api[10], ct[18], "llvm.aarch64.neon.tbl1.v16i8" as u64, binTy)
            let tblF: u64 = DriverCapiSimd.defFn(api, ct, "Simd16__tbl", fty: binTy)
            ca[0] = DriverCapiSimd.c2(api[5], tblF, 0)
            ca[1] = DriverCapiSimd.c2(api[5], tblF, 1)
            let _rtb: u64 = DriverCapiSimd.c2(api[55], ct[19], DriverCapiSimd.c6(api[57], ct[19], binTy, tblI, ca.rawPtr as u64, 2, em))
            return
        }
        // Portable 16-byte lookup table (`idx < 16 ? table[idx] : 0`) for x86_64 / wasm32.
        let tblF: u64 = DriverCapiSimd.defFn(api, ct, "Simd16__tbl", fty: binTy)
        let tblV: u64 = DriverCapiSimd.c2(api[5], tblF, 0)
        let idxV: u64 = DriverCapiSimd.c2(api[5], tblF, 1)
        let buf: u64 = DriverCapiSimd.c3(api[31], ct[19], v16, em)
        let _sb: u64 = DriverCapiSimd.c3(api[34], ct[19], tblV, buf)
        let c0: u64 = DriverCapiSimd.c3(api[24], ct[2], 0, 0)
        let c15: u64 = DriverCapiSimd.c3(api[24], ct[2], 15, 0)
        let c16: u64 = DriverCapiSimd.c3(api[24], ct[2], 16, 0)
        var resV: u64 = DriverCapiSimd.c1(api[26], v16)
        for i in 0..16 {
            let ic: u64 = DriverCapiSimd.c3(api[24], ct[4], i as u64, 0)
            let rawI: u64 = DriverCapiSimd.c4(api[75], ct[19], idxV, ic, em)
            let inRng: u64 = DriverCapiSimd.c5(api[45], ct[19], 36, rawI, c16, em)
            let safeI: u64 = DriverCapiSimd.c4(api[40], ct[19], rawI, c15, em)
            ca[0] = DriverCapiSimd.c4(api[46], ct[19], safeI, ct[5], em)
            let ep: u64 = DriverCapiSimd.c6(api[50], ct[19], ct[2], buf, ca.rawPtr as u64, 1, em)
            let lv: u64 = DriverCapiSimd.c4(api[33], ct[19], ct[2], ep, em)
            let bv: u64 = DriverCapiSimd.c5(api[61], ct[19], inRng, lv, c0, em)
            resV = DriverCapiSimd.c5(api[74], ct[19], resV, bv, ic, em)
        }
        let _rtb: u64 = DriverCapiSimd.c2(api[55], ct[19], resV)
    }

    private static fun initSimd16Ext(_ api: Span<u64>, _ ct: Span<u64>, isArm64: bool) {
        let em: u64 = ""
        let v16: u64 = ct[26]
        var ps = Span<u64>(stack: 16)
        var ca = Span<u64>(stack: 4)
        // Simd16__zero() -> <16 x i8> zeroinitializer
        let zFn: u64 = DriverCapiSimd.defFn(api, ct, "Simd16__zero", fty: DriverCapiSimd.c4(api[13], v16, 0, 0, 0))
        let _rz: u64 = DriverCapiSimd.c2(api[55], ct[19], DriverCapiSimd.c1(api[25], v16))
        let _keepZ: u64 = zFn
        // Simd16__make(i8 x 16) -> <16 x i8>
        for i in 0..16 {
            ps[i] = ct[2]
        }
        let mkFn: u64 = DriverCapiSimd.defFn(api, ct, "Simd16__make", fty: DriverCapiSimd.c4(api[13], v16, ps.rawPtr as u64, 16, 0))
        var vec: u64 = DriverCapiSimd.c1(api[26], v16)
        for i in 0..16 {
            vec = DriverCapiSimd.c5(api[74], ct[19], vec, DriverCapiSimd.c2(api[5], mkFn, i as u64), DriverCapiSimd.c3(api[24], ct[4], i as u64, 0), em)
        }
        let _rmk: u64 = DriverCapiSimd.c2(api[55], ct[19], vec)
        ps[0] = v16
        ps[1] = v16
        let binTy: u64 = DriverCapiSimd.c4(api[13], v16, ps.rawPtr as u64, 2, 0)
        DriverCapiSimd.initSimd16Tbl(api, ct, v16: v16, binTy: binTy, isArm64: isArm64)
        // Simd16__sub(<16 x i8>, <16 x i8>) -> <16 x i8>
        let subF: u64 = DriverCapiSimd.defFn(api, ct, "Simd16__sub", fty: binTy)
        let _rsu: u64 = DriverCapiSimd.c2(api[55], ct[19], DriverCapiSimd.c4(api[36], ct[19], DriverCapiSimd.c2(api[5], subF, 0), DriverCapiSimd.c2(api[5], subF, 1), em))
        // Simd16__shl & Simd16__shr (<16 x i8>, i8) -> <16 x i8>
        ps[0] = v16
        ps[1] = ct[2]
        let shTy: u64 = DriverCapiSimd.c4(api[13], v16, ps.rawPtr as u64, 2, 0)
        for k in 0..2 {
            let fnV: u64 = DriverCapiSimd.defFn(api, ct, k == 0 ? "Simd16__shl" : "Simd16__shr", fty: shTy)
            let sv: u64 = DriverCapiSimd.c2(api[5], fnV, 1)
            var amt: u64 = DriverCapiSimd.c1(api[26], v16)
            for i in 0..16 {
                amt = DriverCapiSimd.c5(api[74], ct[19], amt, sv, DriverCapiSimd.c3(api[24], ct[4], i as u64, 0), em)
            }
            let _rsh: u64 = DriverCapiSimd.c2(api[55], ct[19], DriverCapiSimd.c4(api[k == 0 ? 43 : 44], ct[19], DriverCapiSimd.c2(api[5], fnV, 0), amt, em))
        }
        // Simd16__store(<16 x i8>, %al_span, i64) with overflow-safe 16-byte bounds trap.
        ps[0] = v16
        ps[1] = ct[7]
        ps[2] = ct[5]
        let stF: u64 = DriverCapiSimd.defFn(api, ct, "Simd16__store", fty: DriverCapiSimd.c4(api[13], ct[0], ps.rawPtr as u64, 3, 0))
        let spArg: u64 = DriverCapiSimd.c2(api[5], stF, 1)
        let idxArg: u64 = DriverCapiSimd.c2(api[5], stF, 2)
        DriverCapiSimd.emitBoundsTrap(api, ct, fnVal: stF, spArg: spArg, idxArg: idxArg, minElems: 16)
        let bp: u64 = DriverCapiSimd.c4(api[51], ct[19], spArg, 0, em)
        ca[0] = idxArg
        let gp: u64 = DriverCapiSimd.c6(api[50], ct[19], ct[2], bp, ca.rawPtr as u64, 1, em)
        let sv2: u64 = DriverCapiSimd.c3(api[34], ct[19], DriverCapiSimd.c2(api[5], stF, 0), gp)
        let _al: u64 = DriverCapiSimd.c2(api[68], sv2, 1)
        let _rst: u64 = DriverCapiSimd.c1(api[56], ct[19])
    }

    private static fun initSimd4Extra(_ api: Span<u64>, _ ct: Span<u64>) {
        let em: u64 = ""
        let v4: u64 = ct[27]
        var ps = Span<u64>(stack: 4)
        // Simd4__zero() -> <4 x i32> zeroinitializer
        let _zF: u64 = DriverCapiSimd.defFn(api, ct, "Simd4__zero", fty: DriverCapiSimd.c4(api[13], v4, 0, 0, 0))
        let _rz: u64 = DriverCapiSimd.c2(api[55], ct[19], DriverCapiSimd.c1(api[25], v4))
        // Simd4__splat(i32) -> <4 x i32>
        ps[0] = ct[4]
        let spF: u64 = DriverCapiSimd.defFn(api, ct, "Simd4__splat", fty: DriverCapiSimd.c4(api[13], v4, ps.rawPtr as u64, 1, 0))
        var sv: u64 = DriverCapiSimd.c1(api[26], v4)
        let spArg: u64 = DriverCapiSimd.c2(api[5], spF, 0)
        for i in 0..4 {
            sv = DriverCapiSimd.c5(api[74], ct[19], sv, spArg, DriverCapiSimd.c3(api[24], ct[4], i as u64, 0), em)
        }
        let _rsp: u64 = DriverCapiSimd.c2(api[55], ct[19], sv)
        // Simd4__lane(<4 x i32>, i32) -> i32 (masked & 3 -> zero poison)
        ps[0] = v4
        ps[1] = ct[4]
        let lnF: u64 = DriverCapiSimd.defFn(api, ct, "Simd4__lane", fty: DriverCapiSimd.c4(api[13], ct[4], ps.rawPtr as u64, 2, 0))
        let lnIdx: u64 = DriverCapiSimd.c4(api[40], ct[19], DriverCapiSimd.c2(api[5], lnF, 1), DriverCapiSimd.c3(api[24], ct[4], 3, 0), em)
        let _rln: u64 = DriverCapiSimd.c2(api[55], ct[19], DriverCapiSimd.c4(api[75], ct[19], DriverCapiSimd.c2(api[5], lnF, 0), lnIdx, em))
        // Simd4__min / Simd4__max / Simd4__sub / Simd4__mul
        ps[1] = v4
        let binTy: u64 = DriverCapiSimd.c4(api[13], v4, ps.rawPtr as u64, 2, 0)
        for k in 0..2 {
            let mmF: u64 = DriverCapiSimd.defFn(api, ct, k == 0 ? "Simd4__min" : "Simd4__max", fty: binTy)
            let a0: u64 = DriverCapiSimd.c2(api[5], mmF, 0)
            let b0: u64 = DriverCapiSimd.c2(api[5], mmF, 1)
            let cmp: u64 = DriverCapiSimd.c5(api[45], ct[19], k == 0 ? 36 : 34, a0, b0, em)
            let _rmm: u64 = DriverCapiSimd.c2(api[55], ct[19], DriverCapiSimd.c5(api[61], ct[19], cmp, a0, b0, em))
        }
        for k in 0..2 {
            let arF: u64 = DriverCapiSimd.defFn(api, ct, k == 0 ? "Simd4__sub" : "Simd4__mul", fty: binTy)
            let _rar: u64 = DriverCapiSimd.c2(api[55], ct[19], DriverCapiSimd.c4(api[k == 0 ? 36 : 37], ct[19], DriverCapiSimd.c2(api[5], arF, 0), DriverCapiSimd.c2(api[5], arF, 1), em))
        }
        // Simd4__reduce_add(<4 x i32>) -> i32
        let raF: u64 = DriverCapiSimd.defFn(api, ct, "Simd4__reduce_add", fty: DriverCapiSimd.c4(api[13], ct[4], ps.rawPtr as u64, 1, 0))
        let raV: u64 = DriverCapiSimd.c2(api[5], raF, 0)
        let s01: u64 = DriverCapiSimd.c4(api[35], ct[19], DriverCapiSimd.c4(api[75], ct[19], raV, DriverCapiSimd.c3(api[24], ct[4], 0, 0), em), DriverCapiSimd.c4(api[75], ct[19], raV, DriverCapiSimd.c3(api[24], ct[4], 1, 0), em), em)
        let s23: u64 = DriverCapiSimd.c4(api[35], ct[19], DriverCapiSimd.c4(api[75], ct[19], raV, DriverCapiSimd.c3(api[24], ct[4], 2, 0), em), DriverCapiSimd.c4(api[75], ct[19], raV, DriverCapiSimd.c3(api[24], ct[4], 3, 0), em), em)
        let _rra: u64 = DriverCapiSimd.c2(api[55], ct[19], DriverCapiSimd.c4(api[35], ct[19], s01, s23, em))
    }

    private static fun initSimd4F32Mem(_ api: Span<u64>, _ ct: Span<u64>) {
        if ct.count < 33 || ct[32] == 0 {
            return
        }
        let em: u64 = ""
        let vf: u64 = ct[32]
        var ps = Span<u64>(stack: 4)
        var ca = Span<u64>(stack: 2)
        // Simd4F32__make(f32 x 4) -> <4 x float>
        for i in 0..4 {
            ps[i] = ct[24]
        }
        let mkF: u64 = DriverCapiSimd.defFn(api, ct, "Simd4F32__make", fty: DriverCapiSimd.c4(api[13], vf, ps.rawPtr as u64, 4, 0))
        var mv: u64 = DriverCapiSimd.c1(api[26], vf)
        for i in 0..4 {
            mv = DriverCapiSimd.c5(api[74], ct[19], mv, DriverCapiSimd.c2(api[5], mkF, i as u64), DriverCapiSimd.c3(api[24], ct[4], i as u64, 0), em)
        }
        let _rmk: u64 = DriverCapiSimd.c2(api[55], ct[19], mv)
        // Simd4F32__splat(f32) -> <4 x float>
        let spF: u64 = DriverCapiSimd.defFn(api, ct, "Simd4F32__splat", fty: DriverCapiSimd.c4(api[13], vf, ps.rawPtr as u64, 1, 0))
        var sv: u64 = DriverCapiSimd.c1(api[26], vf)
        let spA: u64 = DriverCapiSimd.c2(api[5], spF, 0)
        for i in 0..4 {
            sv = DriverCapiSimd.c5(api[74], ct[19], sv, spA, DriverCapiSimd.c3(api[24], ct[4], i as u64, 0), em)
        }
        let _rsp: u64 = DriverCapiSimd.c2(api[55], ct[19], sv)
        // Simd4F32__load(%al_span, i64) -> <4 x float> (bounds-checked 4 f32 elems)
        ps[0] = ct[7]
        ps[1] = ct[5]
        let ldF: u64 = DriverCapiSimd.defFn(api, ct, "Simd4F32__load", fty: DriverCapiSimd.c4(api[13], vf, ps.rawPtr as u64, 2, 0))
        let ldSp: u64 = DriverCapiSimd.c2(api[5], ldF, 0)
        let ldIdx: u64 = DriverCapiSimd.c2(api[5], ldF, 1)
        DriverCapiSimd.emitBoundsTrap(api, ct, fnVal: ldF, spArg: ldSp, idxArg: ldIdx, minElems: 4)
        ca[0] = ldIdx
        let ldGp: u64 = DriverCapiSimd.c6(api[50], ct[19], ct[24], DriverCapiSimd.c4(api[51], ct[19], ldSp, 0, em), ca.rawPtr as u64, 1, em)
        let ldV: u64 = DriverCapiSimd.c4(api[33], ct[19], vf, ldGp, em)
        let _al0: u64 = DriverCapiSimd.c2(api[68], ldV, 4)
        let _rld: u64 = DriverCapiSimd.c2(api[55], ct[19], ldV)
        // Simd4F32__store(<4 x float>, %al_span, i64) (bounds-checked 4 f32 elems)
        ps[0] = vf
        ps[1] = ct[7]
        ps[2] = ct[5]
        let stF: u64 = DriverCapiSimd.defFn(api, ct, "Simd4F32__store", fty: DriverCapiSimd.c4(api[13], ct[0], ps.rawPtr as u64, 3, 0))
        let stSp: u64 = DriverCapiSimd.c2(api[5], stF, 1)
        let stIdx: u64 = DriverCapiSimd.c2(api[5], stF, 2)
        DriverCapiSimd.emitBoundsTrap(api, ct, fnVal: stF, spArg: stSp, idxArg: stIdx, minElems: 4)
        ca[0] = stIdx
        let stGp: u64 = DriverCapiSimd.c6(api[50], ct[19], ct[24], DriverCapiSimd.c4(api[51], ct[19], stSp, 0, em), ca.rawPtr as u64, 1, em)
        let stV: u64 = DriverCapiSimd.c3(api[34], ct[19], DriverCapiSimd.c2(api[5], stF, 0), stGp)
        let _al1: u64 = DriverCapiSimd.c2(api[68], stV, 4)
        let _rst: u64 = DriverCapiSimd.c1(api[56], ct[19])
    }

    private static fun initSimd4F32Ops(_ api: Span<u64>, _ ct: Span<u64>) {
        if ct.count < 33 || ct[32] == 0 {
            return
        }
        let em: u64 = ""
        let vf: u64 = ct[32]
        var ps = Span<u64>(stack: 4)
        var ca = Span<u64>(stack: 3)
        // Simd4F32__fma(a, b, c) -> @llvm.fma.v4f32(a, b, c) (hardware NEON fmla.4s)
        ps[0] = vf
        ps[1] = vf
        ps[2] = vf
        let fmaTy: u64 = DriverCapiSimd.c4(api[13], vf, ps.rawPtr as u64, 3, 0)
        let fmaI: u64 = DriverCapiSimd.c3(api[10], ct[18], "llvm.fma.v4f32" as u64, fmaTy)
        let fmaF: u64 = DriverCapiSimd.defFn(api, ct, "Simd4F32__fma", fty: fmaTy)
        for i in 0..3 {
            ca[i] = DriverCapiSimd.c2(api[5], fmaF, i as u64)
        }
        let _rfm: u64 = DriverCapiSimd.c2(api[55], ct[19], DriverCapiSimd.c6(api[57], ct[19], fmaTy, fmaI, ca.rawPtr as u64, 3, em))
        // Simd4F32__add / sub / mul
        let binTy: u64 = DriverCapiSimd.c4(api[13], vf, ps.rawPtr as u64, 2, 0)
        for k in 0..3 {
            let nm: Str = k == 0 ? "Simd4F32__add" : (k == 1 ? "Simd4F32__sub" : "Simd4F32__mul")
            let opI: usize = k == 0 ? 78 : (k == 1 ? 79 : 80)
            let bF: u64 = DriverCapiSimd.defFn(api, ct, nm, fty: binTy)
            let _rb: u64 = DriverCapiSimd.c2(api[55], ct[19], DriverCapiSimd.c4(api[opI], ct[19], DriverCapiSimd.c2(api[5], bF, 0), DriverCapiSimd.c2(api[5], bF, 1), em))
        }
        // Simd4F32__min / max via @llvm.minnum.v4f32 / @llvm.maxnum.v4f32 (NEON fminnm.4s / fmaxnm.4s)
        for k in 0..2 {
            let iNm: Str = k == 0 ? "llvm.minnum.v4f32" : "llvm.maxnum.v4f32"
            let wNm: Str = k == 0 ? "Simd4F32__min" : "Simd4F32__max"
            let intrF: u64 = DriverCapiSimd.c3(api[10], ct[18], iNm as u64, binTy)
            let mmF: u64 = DriverCapiSimd.defFn(api, ct, wNm, fty: binTy)
            ca[0] = DriverCapiSimd.c2(api[5], mmF, 0)
            ca[1] = DriverCapiSimd.c2(api[5], mmF, 1)
            let _rm: u64 = DriverCapiSimd.c2(api[55], ct[19], DriverCapiSimd.c6(api[57], ct[19], binTy, intrF, ca.rawPtr as u64, 2, em))
        }
        // Simd4F32__lane(<4 x float>, i32) -> float (masked & 3 -> zero poison)
        ps[1] = ct[4]
        let lnF: u64 = DriverCapiSimd.defFn(api, ct, "Simd4F32__lane", fty: DriverCapiSimd.c4(api[13], ct[24], ps.rawPtr as u64, 2, 0))
        let lnI: u64 = DriverCapiSimd.c4(api[40], ct[19], DriverCapiSimd.c2(api[5], lnF, 1), DriverCapiSimd.c3(api[24], ct[4], 3, 0), em)
        let _rln: u64 = DriverCapiSimd.c2(api[55], ct[19], DriverCapiSimd.c4(api[75], ct[19], DriverCapiSimd.c2(api[5], lnF, 0), lnI, em))
        // Simd4F32__reduce_add(<4 x float>) -> float
        let raF: u64 = DriverCapiSimd.defFn(api, ct, "Simd4F32__reduce_add", fty: DriverCapiSimd.c4(api[13], ct[24], ps.rawPtr as u64, 1, 0))
        let raV: u64 = DriverCapiSimd.c2(api[5], raF, 0)
        let s01: u64 = DriverCapiSimd.c4(api[78], ct[19], DriverCapiSimd.c4(api[75], ct[19], raV, DriverCapiSimd.c3(api[24], ct[4], 0, 0), em), DriverCapiSimd.c4(api[75], ct[19], raV, DriverCapiSimd.c3(api[24], ct[4], 1, 0), em), em)
        let s23: u64 = DriverCapiSimd.c4(api[78], ct[19], DriverCapiSimd.c4(api[75], ct[19], raV, DriverCapiSimd.c3(api[24], ct[4], 2, 0), em), DriverCapiSimd.c4(api[75], ct[19], raV, DriverCapiSimd.c3(api[24], ct[4], 3, 0), em), em)
        let _rra: u64 = DriverCapiSimd.c2(api[55], ct[19], DriverCapiSimd.c4(api[78], ct[19], s01, s23, em))
    }

    /// Initializes all `Simd4<u32>`, `Simd4<f32>`, and extended `Simd16<u8>` runtime helpers into `ct[18]` (`modVal`).
    pub static fun initSimd4(_ api: Span<u64>, _ ct: Span<u64>, isArm64: bool) {
        DriverCapiSimd.initMakeAndMem(api, ct)
        DriverCapiSimd.initAluAndRot(api, ct)
        DriverCapiSimd.initSha256Crypto(api, ct, isArm64: isArm64)
        DriverCapiSimd.initSimd4Extra(api, ct)
        DriverCapiSimd.initSimd4F32Mem(api, ct)
        DriverCapiSimd.initSimd4F32Ops(api, ct)
        DriverCapiSimd.initSimd16Ext(api, ct, isArm64: isArm64)
    }
}
