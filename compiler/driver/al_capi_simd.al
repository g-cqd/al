/// `al` Direct LLVM C-API `Simd4<u32>` Runtime Helpers (NEON / ARMv8.2-A Crypto / ChaCha20).
///
/// Emits `<4 x i32>` hardware SIMD runtime helpers (`make`, `load`, `load_u32`, `store`, `store_u32`,
/// `add`, `xor`, `rotl`, `bswap`, `rotate_lanes`, `sha256h`, `sha256h2`, `sha256su0`, `sha256su1`)
/// directly through `libLLVM.dylib` C-API calls (ZERO text IR, ZERO C shims).
proven mod compiler.driver.al_capi_simd

use compiler.driver.al_capi_core
use compiler.driver.al_capi_neon

/// `al` `Simd4<u32>` LLVM C-API module initializers.
pub struct DriverCapiSimd {
    private static fun c1(_ fnAddr: u64, _ a: u64) -> u64 { DriverCapiCore.c1(fnAddr, a) }
    private static fun c2(_ fnAddr: u64, _ a: u64, _ b: u64) -> u64 { DriverCapiCore.c2(fnAddr, a, b) }
    private static fun c3(_ fnAddr: u64, _ a: u64, _ b: u64, _ c: u64) -> u64 { DriverCapiCore.c3(fnAddr, a, b, c) }
    private static fun c4(_ fnAddr: u64, _ a: u64, _ b: u64, _ c: u64, _ d: u64) -> u64 { DriverCapiCore.c4(fnAddr, a, b, c, d) }
    private static fun c5(_ fnAddr: u64, _ a: u64, _ b: u64, _ c: u64, _ d: u64, _ e: u64) -> u64 { DriverCapiCore.c5(fnAddr, a, b, c, d, e) }
    private static fun c6(_ fnAddr: u64, _ a: u64, _ b: u64, _ c: u64, _ d: u64, _ e: u64, _ f: u64) -> u64 { DriverCapiCore.c6(fnAddr, a, b, c, d, e, f) }

    private static fun addTargetFeatures(_ api: Span<u64>, _ ct: Span<u64>, fnVal: u64, _ feats: Str, featLen: u64) { DriverCapiCore.addTargetFeatures(api, ct, fnVal: fnVal, feats, featLen: featLen) }
    private static fun defFn(_ api: Span<u64>, _ ct: Span<u64>, _ name: Str, fty: u64) -> u64 { DriverCapiCore.defFn(api, ct, name, fty: fty, alwaysInline: false) }
    private static fun emitBoundsTrap(_ api: Span<u64>, _ ct: Span<u64>, fnVal: u64, spArg: u64, idxArg: u64, minElems: u64) { DriverCapiCore.emitBoundsTrap(api, ct, fnVal: fnVal, spArg: spArg, idxArg: idxArg, minElems: minElems) }

    private static fun initMakeAndMem(_ api: Span<u64>, _ ct: Span<u64>) {
        let em = "" as u64
        let v4: u64 = ct[27]
        var ps = Span<u64>(stack: 4)
        for i in 0..4 { ps[i] = ct[4] }
        let mkFn: u64 = DriverCapiSimd.defFn(api, ct, "Simd4__make", fty: DriverCapiSimd.c4(api[13], v4, ps.rawPtr as u64, 4, 0))
        var vec: u64 = DriverCapiSimd.c1(api[26], v4)
        for i in 0..4 { vec = DriverCapiSimd.c5(api[74], ct[19], vec, DriverCapiSimd.c2(api[5], mkFn, i as u64), DriverCapiSimd.c3(api[24], ct[4], i as u64, 0), em) }
        let _rmk: u64 = DriverCapiSimd.c2(api[55], ct[19], vec)
        DriverCapiSimd.emitSimdSpanMem(api, ct, vecTy: v4, elemTy: ct[2], minElems: 16, alignB: 1, "Simd4__load", "Simd4__store")
        DriverCapiSimd.emitSimdSpanMem(api, ct, vecTy: v4, elemTy: ct[4], minElems: 4, alignB: 1, "Simd4__load_u32", "Simd4__store_u32")
    }

    private static fun initAluAndRot(_ api: Span<u64>, _ ct: Span<u64>) {
        let em = "" as u64
        let v4: u64 = ct[27]
        var ps = Span<u64>(stack: 4)
        var ca = Span<u64>(stack: 4)
        ps[0] = v4
        ps[1] = v4
        let binTy: u64 = DriverCapiSimd.c4(api[13], v4, ps.rawPtr as u64, 2, 0)
        DriverCapiSimd.emitSimdBin(api, ct, bTy: binTy, opI: 35, "Simd4__add")
        DriverCapiSimd.emitSimdBin(api, ct, bTy: binTy, opI: 42, "Simd4__xor")
        let unTy: u64 = DriverCapiSimd.c4(api[13], v4, ps.rawPtr as u64, 1, 0)
        DriverCapiSimd.emitOneSimdIntrin(api, ct, fty: unTy, argc: 1, "llvm.bswap.v4i32", "Simd4__bswap")
        ps[2] = v4
        let fshlTy: u64 = DriverCapiSimd.c4(api[13], v4, ps.rawPtr as u64, 3, 0)
        let fshlIntr: u64 = DriverCapiSimd.c3(api[10], ct[18], "llvm.fshl.v4i32" as u64, fshlTy)
        ps[1] = ct[4]
        let rotTy: u64 = DriverCapiSimd.c4(api[13], v4, ps.rawPtr as u64, 2, 0)
        let rotFn: u64 = DriverCapiSimd.defFn(api, ct, "Simd4__rotl", fty: rotTy)
        let xv: u64 = DriverCapiSimd.c2(api[5], rotFn, 0)
        let n32: u64 = DriverCapiSimd.c2(api[5], rotFn, 1)
        var vn: u64 = DriverCapiSimd.c1(api[26], v4)
        for i in 0..4 { vn = DriverCapiSimd.c5(api[74], ct[19], vn, n32, DriverCapiSimd.c3(api[24], ct[4], i as u64, 0), em) }
        ca[0] = xv
        ca[1] = xv
        ca[2] = vn
        let _rr: u64 = DriverCapiSimd.c2(api[55], ct[19], DriverCapiSimd.c6(api[57], ct[19], fshlTy, fshlIntr, ca.rawPtr as u64, 3, em))
        let rlFn: u64 = DriverCapiSimd.defFn(api, ct, "Simd4__rotate_lanes", fty: rotTy)
        let rv: u64 = DriverCapiSimd.c2(api[5], rlFn, 0)
        let sh: u64 = DriverCapiSimd.c2(api[5], rlFn, 1)
        var outV: u64 = DriverCapiSimd.c1(api[26], v4)
        let m3: u64 = DriverCapiSimd.c3(api[24], ct[4], 3, 0)
        for i in 0..4 {
            let ic: u64 = DriverCapiSimd.c3(api[24], ct[4], i as u64, 0)
            let srcIdx: u64 = DriverCapiSimd.c4(api[40], ct[19], DriverCapiSimd.c4(api[35], ct[19], ic, sh, em), m3, em)
            outV = DriverCapiSimd.c5(api[74], ct[19], outV, DriverCapiSimd.c4(api[75], ct[19], rv, srcIdx, em), ic, em)
        }
        let _rrl: u64 = DriverCapiSimd.c2(api[55], ct[19], outV)
    }

    private static fun emitSha256Pair(_ api: Span<u64>, _ ct: Span<u64>, targetCode: u32) {
        let em = "" as u64
        let v4: u64 = ct[27]
        var ps = Span<u64>(stack: 4)
        var ca = Span<u64>(stack: 4)
        for i in 0..3 { ps[i] = v4 }
        ps[3] = ct[7]
        let pf: u64 = DriverCapiCore.defFn(api, ct, "Simd4__sha256h_pair", fty: DriverCapiSimd.c4(api[13], v4, ps.rawPtr as u64, 4, 0), alwaysInline: true)
        if targetCode == 0 { DriverCapiSimd.addTargetFeatures(api, ct, fnVal: pf, "+sha2", featLen: 5) }
        let ab: u64 = DriverCapiSimd.c2(api[5], pf, 0)
        let ef: u64 = DriverCapiSimd.c2(api[5], pf, 1)
        let wk: u64 = DriverCapiSimd.c2(api[5], pf, 2)
        let outSp: u64 = DriverCapiSimd.c2(api[5], pf, 3)
        DriverCapiSimd.emitBoundsTrap(api, ct, fnVal: pf, spArg: outSp, idxArg: DriverCapiSimd.c3(api[24], ct[5], 0, 0), minElems: 4)
        let outPtr: u64 = DriverCapiSimd.c4(api[51], ct[19], outSp, 0, em)
        if targetCode == 0 && api.count > 100 && api[90] != 0 && api[100] != 0 {
            let asmTy: u64 = DriverCapiSimd.c4(api[13], DriverCapiSimd.c4(api[100], ct[17], ps.rawPtr as u64, 3, 0), ps.rawPtr as u64, 3, 0)
            let asmV: u64 = DriverCapiSimd.c5(api[90], asmTy, "mov $2.16b, $0.16b\n\tsha256h ${0:q}, ${1:q}, $3.4s\n\tsha256h2 ${1:q}, ${2:q}, $3.4s" as u64, "=w,=w,=&w,w,0,1" as u64, 0, 0)
            ca[0] = wk
            ca[1] = ab
            ca[2] = ef
            let tup: u64 = DriverCapiSimd.c6(api[57], ct[19], asmTy, asmV, ca.rawPtr as u64, 3, em)
            let _al: u64 = DriverCapiSimd.c2(api[68], DriverCapiSimd.c3(api[34], ct[19], DriverCapiSimd.c4(api[51], ct[19], tup, 1, em), outPtr), 1)
            let _ra: u64 = DriverCapiSimd.c2(api[55], ct[19], DriverCapiSimd.c4(api[51], ct[19], tup, 0, em))
            return
        }
        let ty3: u64 = DriverCapiSimd.c4(api[13], v4, ps.rawPtr as u64, 3, 0)
        ca[0] = ab
        ca[1] = ef
        ca[2] = wk
        let abNew: u64 = DriverCapiSimd.c6(api[57], ct[19], ty3, DriverCapiSimd.c2(api[11], ct[18], "Simd4__sha256h" as u64), ca.rawPtr as u64, 3, em)
        ca[0] = ef
        ca[1] = ab
        let efNew: u64 = DriverCapiSimd.c6(api[57], ct[19], ty3, DriverCapiSimd.c2(api[11], ct[18], "Simd4__sha256h2" as u64), ca.rawPtr as u64, 3, em)
        let _al: u64 = DriverCapiSimd.c2(api[68], DriverCapiSimd.c3(api[34], ct[19], efNew, outPtr), 1)
        let _rp: u64 = DriverCapiSimd.c2(api[55], ct[19], abNew)
    }

    private static fun initSha256Crypto(_ api: Span<u64>, _ ct: Span<u64>, targetCode: u32) {
        if targetCode == 1 { DriverCapiNeon.initX64Sha256(api, ct)
            DriverCapiSimd.emitSha256Pair(api, ct, targetCode: targetCode)
            return }
        if targetCode != 0 { DriverCapiNeon.initPortableSha256(api, ct)
            DriverCapiSimd.emitSha256Pair(api, ct, targetCode: targetCode)
            return }
        let em = "" as u64
        let v4: u64 = ct[27]
        var ps = Span<u64>(stack: 4)
        var ca = Span<u64>(stack: 4)
        ps[0] = v4
        ps[1] = v4
        let ty2: u64 = DriverCapiSimd.c4(api[13], v4, ps.rawPtr as u64, 2, 0)
        let su0I: u64 = DriverCapiSimd.c3(api[10], ct[18], "llvm.aarch64.crypto.sha256su0" as u64, ty2)
        let su0F: u64 = DriverCapiCore.defFn(api, ct, "Simd4__sha256su0", fty: ty2, alwaysInline: true)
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
            let fnV: u64 = DriverCapiCore.defFn(api, ct, fName, fty: ty3, alwaysInline: true)
            DriverCapiSimd.addTargetFeatures(api, ct, fnVal: fnV, "+sha2", featLen: 5)
            ca[0] = DriverCapiSimd.c2(api[5], fnV, 0)
            ca[1] = DriverCapiSimd.c2(api[5], fnV, 1)
            ca[2] = DriverCapiSimd.c2(api[5], fnV, 2)
            let _rk: u64 = DriverCapiSimd.c2(api[55], ct[19], DriverCapiSimd.c6(api[57], ct[19], ty3, intr, ca.rawPtr as u64, 3, em))
        }
        DriverCapiSimd.emitSha256Pair(api, ct, targetCode: targetCode)
    }

    private static fun splatI8(_ api: Span<u64>, _ ct: Span<u64>, _ v: u64) -> u64 {
        let em = "" as u64
        let c: u64 = DriverCapiSimd.c3(api[24], ct[2], v, 0)
        var out: u64 = DriverCapiSimd.c1(api[26], ct[26])
        for i in 0..16 { out = DriverCapiSimd.c5(api[74], ct[19], out, c, DriverCapiSimd.c3(api[24], ct[4], i as u64, 0), em) }
        out
    }

    private static fun initSimd16Tbl4(_ api: Span<u64>, _ ct: Span<u64>, v16: u64, binTy: u64, targetCode: u32) {
        let em = "" as u64
        var ps = Span<u64>(stack: 5)
        var ca = Span<u64>(stack: 5)
        for i in 0..5 { ps[i] = v16 }
        let t4Ty: u64 = DriverCapiSimd.c4(api[13], v16, ps.rawPtr as u64, 5, 0)
        let t4F: u64 = DriverCapiCore.defFn(api, ct, "Simd16__tbl4", fty: t4Ty, alwaysInline: true)
        if targetCode == 0 {
            let t4I: u64 = DriverCapiSimd.c3(api[10], ct[18], "llvm.aarch64.neon.tbl4.v16i8" as u64, t4Ty)
            for i in 0..5 { ca[i] = DriverCapiSimd.c2(api[5], t4F, i as u64) }
            let _rt: u64 = DriverCapiSimd.c2(api[55], ct[19], DriverCapiSimd.c6(api[57], ct[19], t4Ty, t4I, ca.rawPtr as u64, 5, em))
            return
        }
        let tblF: u64 = DriverCapiSimd.c2(api[11], ct[18], "Simd16__tbl" as u64)
        let idxV: u64 = DriverCapiSimd.c2(api[5], t4F, 4)
        var acc: u64 = 0
        for k in 0..4 {
            ca[0] = DriverCapiSimd.c2(api[5], t4F, k as u64)
            ca[1] = k == 0 ? idxV : DriverCapiSimd.c4(api[36], ct[19], idxV, DriverCapiSimd.splatI8(api, ct, (k *% 16) as u64), em)
            let part: u64 = DriverCapiSimd.c6(api[57], ct[19], binTy, tblF, ca.rawPtr as u64, 2, em)
            acc = k == 0 ? part : DriverCapiSimd.c4(api[41], ct[19], acc, part, em)
        }
        let _r: u64 = DriverCapiSimd.c2(api[55], ct[19], acc)
    }

    private static fun initSimd16Tbl(_ api: Span<u64>, _ ct: Span<u64>, v16: u64, binTy: u64, targetCode: u32) {
        let em = "" as u64
        var ca = Span<u64>(stack: 2)
        let tblF: u64 = DriverCapiCore.defFn(api, ct, "Simd16__tbl", fty: binTy, alwaysInline: true)
        if targetCode == 0 || targetCode == 2 {
            let intrNm: Str = targetCode == 0 ? "llvm.aarch64.neon.tbl1.v16i8" : "llvm.wasm.swizzle"
            let tblI: u64 = DriverCapiSimd.c3(api[10], ct[18], intrNm as u64, binTy)
            ca[0] = DriverCapiSimd.c2(api[5], tblF, 0)
            ca[1] = DriverCapiSimd.c2(api[5], tblF, 1)
            let _rtb: u64 = DriverCapiSimd.c2(api[55], ct[19], DriverCapiSimd.c6(api[57], ct[19], binTy, tblI, ca.rawPtr as u64, 2, em))
        } else if targetCode != 1 {
            DriverCapiNeon.emitPortableTbl(api, ct, tblF: tblF)
        } else {
            let tblV: u64 = DriverCapiSimd.c2(api[5], tblF, 0)
            let idxV: u64 = DriverCapiSimd.c2(api[5], tblF, 1)
            let oob: u64 = DriverCapiSimd.c5(api[45], ct[19], 34, idxV, DriverCapiSimd.splatI8(api, ct, 15), em)
            let safeIdx: u64 = DriverCapiSimd.c4(api[41], ct[19], idxV, DriverCapiSimd.c4(api[67], ct[19], oob, v16, em), em)
            let pshufI: u64 = DriverCapiSimd.c3(api[10], ct[18], "llvm.x86.ssse3.pshuf.b.128" as u64, binTy)
            ca[0] = tblV
            ca[1] = safeIdx
            let _rx: u64 = DriverCapiSimd.c2(api[55], ct[19], DriverCapiSimd.c6(api[57], ct[19], binTy, pshufI, ca.rawPtr as u64, 2, em))
        }
        DriverCapiSimd.initSimd16Tbl4(api, ct, v16: v16, binTy: binTy, targetCode: targetCode)
    }

    private static fun initSimd16Ext(_ api: Span<u64>, _ ct: Span<u64>, targetCode: u32) {
        let em = "" as u64
        let v16: u64 = ct[26]
        var ps = Span<u64>(stack: 16)
        var ca = Span<u64>(stack: 4)
        // Simd16__zero() -> <16 x i8> zeroinitializer & Simd16__make(i8 x 16) -> <16 x i8>
        let _zFn: u64 = DriverCapiSimd.defFn(api, ct, "Simd16__zero", fty: DriverCapiSimd.c4(api[13], v16, 0, 0, 0))
        let _rz: u64 = DriverCapiSimd.c2(api[55], ct[19], DriverCapiSimd.c1(api[25], v16))
        for i in 0..16 { ps[i] = ct[2] }
        let mkFn: u64 = DriverCapiSimd.defFn(api, ct, "Simd16__make", fty: DriverCapiSimd.c4(api[13], v16, ps.rawPtr as u64, 16, 0))
        var vec: u64 = DriverCapiSimd.c1(api[26], v16)
        for i in 0..16 { vec = DriverCapiSimd.c5(api[74], ct[19], vec, DriverCapiSimd.c2(api[5], mkFn, i as u64), DriverCapiSimd.c3(api[24], ct[4], i as u64, 0), em) }
        let _rmk: u64 = DriverCapiSimd.c2(api[55], ct[19], vec)
        ps[0] = v16
        ps[1] = v16
        let binTy: u64 = DriverCapiSimd.c4(api[13], v16, ps.rawPtr as u64, 2, 0)
        DriverCapiSimd.initSimd16Tbl(api, ct, v16: v16, binTy: binTy, targetCode: targetCode)
        DriverCapiSimd.emitSimdBin(api, ct, bTy: binTy, opI: 36, "Simd16__sub")
        // Simd16__shl & Simd16__shr (<16 x i8>, i8) -> <16 x i8>
        ps[1] = ct[2]
        let shTy: u64 = DriverCapiSimd.c4(api[13], v16, ps.rawPtr as u64, 2, 0)
        for k in 0..2 {
            let fnV: u64 = DriverCapiSimd.defFn(api, ct, k == 0 ? "Simd16__shl" : "Simd16__shr", fty: shTy)
            let sv: u64 = DriverCapiSimd.c2(api[5], fnV, 1)
            var amt: u64 = DriverCapiSimd.c1(api[26], v16)
            for i in 0..16 { amt = DriverCapiSimd.c5(api[74], ct[19], amt, sv, DriverCapiSimd.c3(api[24], ct[4], i as u64, 0), em) }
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
        ca[0] = idxArg
        let gp: u64 = DriverCapiSimd.c6(api[50], ct[19], ct[2], DriverCapiSimd.c4(api[51], ct[19], spArg, 0, em), ca.rawPtr as u64, 1, em)
        let _al: u64 = DriverCapiSimd.c2(api[68], DriverCapiSimd.c3(api[34], ct[19], DriverCapiSimd.c2(api[5], stF, 0), gp), 1)
        let _rst: u64 = DriverCapiSimd.c1(api[56], ct[19])
    }

    private static fun initSimd4Extra(_ api: Span<u64>, _ ct: Span<u64>) {
        let em = "" as u64
        let v4: u64 = ct[27]
        var ps = Span<u64>(stack: 4)
        let _zF: u64 = DriverCapiSimd.defFn(api, ct, "Simd4__zero", fty: DriverCapiSimd.c4(api[13], v4, 0, 0, 0))
        let _rz: u64 = DriverCapiSimd.c2(api[55], ct[19], DriverCapiSimd.c1(api[25], v4))
        ps[0] = ct[4]
        let spF: u64 = DriverCapiSimd.defFn(api, ct, "Simd4__splat", fty: DriverCapiSimd.c4(api[13], v4, ps.rawPtr as u64, 1, 0))
        var sv: u64 = DriverCapiSimd.c1(api[26], v4)
        let spArg: u64 = DriverCapiSimd.c2(api[5], spF, 0)
        for i in 0..4 { sv = DriverCapiSimd.c5(api[74], ct[19], sv, spArg, DriverCapiSimd.c3(api[24], ct[4], i as u64, 0), em) }
        let _rsp: u64 = DriverCapiSimd.c2(api[55], ct[19], sv)
        ps[0] = v4
        ps[1] = ct[4]
        let lnF: u64 = DriverCapiSimd.defFn(api, ct, "Simd4__lane", fty: DriverCapiSimd.c4(api[13], ct[4], ps.rawPtr as u64, 2, 0))
        let lnIdx: u64 = DriverCapiSimd.c4(api[40], ct[19], DriverCapiSimd.c2(api[5], lnF, 1), DriverCapiSimd.c3(api[24], ct[4], 3, 0), em)
        let _rln: u64 = DriverCapiSimd.c2(api[55], ct[19], DriverCapiSimd.c4(api[75], ct[19], DriverCapiSimd.c2(api[5], lnF, 0), lnIdx, em))
        ps[1] = v4
        let binTy: u64 = DriverCapiSimd.c4(api[13], v4, ps.rawPtr as u64, 2, 0)
        for k in 0..2 {
            let mmF: u64 = DriverCapiSimd.defFn(api, ct, k == 0 ? "Simd4__min" : "Simd4__max", fty: binTy)
            let a0: u64 = DriverCapiSimd.c2(api[5], mmF, 0)
            let b0: u64 = DriverCapiSimd.c2(api[5], mmF, 1)
            let cmp: u64 = DriverCapiSimd.c5(api[45], ct[19], k == 0 ? 36 : 34, a0, b0, em)
            let _rmm: u64 = DriverCapiSimd.c2(api[55], ct[19], DriverCapiSimd.c5(api[61], ct[19], cmp, a0, b0, em))
        }
        DriverCapiSimd.emitSimdBin(api, ct, bTy: binTy, opI: 36, "Simd4__sub")
        DriverCapiSimd.emitSimdBin(api, ct, bTy: binTy, opI: 37, "Simd4__mul")
        let raF: u64 = DriverCapiSimd.defFn(api, ct, "Simd4__reduce_add", fty: DriverCapiSimd.c4(api[13], ct[4], ps.rawPtr as u64, 1, 0))
        let raV: u64 = DriverCapiSimd.c2(api[5], raF, 0)
        let s01: u64 = DriverCapiSimd.c4(api[35], ct[19], DriverCapiSimd.c4(api[75], ct[19], raV, DriverCapiSimd.c3(api[24], ct[4], 0, 0), em), DriverCapiSimd.c4(api[75], ct[19], raV, DriverCapiSimd.c3(api[24], ct[4], 1, 0), em), em)
        let s23: u64 = DriverCapiSimd.c4(api[35], ct[19], DriverCapiSimd.c4(api[75], ct[19], raV, DriverCapiSimd.c3(api[24], ct[4], 2, 0), em), DriverCapiSimd.c4(api[75], ct[19], raV, DriverCapiSimd.c3(api[24], ct[4], 3, 0), em), em)
        let _rra: u64 = DriverCapiSimd.c2(api[55], ct[19], DriverCapiSimd.c4(api[35], ct[19], s01, s23, em))
    }

    private static fun emitSimdSpanMem(
        _ api: Span<u64>, _ ct: Span<u64>, vecTy: u64, elemTy: u64, minElems: u64, alignB: u64, _ ldNm: Str, _ stNm: Str
    ) {
        let em = "" as u64
        var ps = Span<u64>(stack: 3)
        var ca = Span<u64>(stack: 1)
        ps[0] = ct[7]
        ps[1] = ct[5]
        let ldF: u64 = DriverCapiSimd.defFn(api, ct, ldNm, fty: DriverCapiSimd.c4(api[13], vecTy, ps.rawPtr as u64, 2, 0))
        let ldSp: u64 = DriverCapiSimd.c2(api[5], ldF, 0)
        let ldIdx: u64 = DriverCapiSimd.c2(api[5], ldF, 1)
        DriverCapiSimd.emitBoundsTrap(api, ct, fnVal: ldF, spArg: ldSp, idxArg: ldIdx, minElems: minElems)
        ca[0] = ldIdx
        let ldV: u64 = DriverCapiSimd.c4(api[33], ct[19], vecTy, DriverCapiSimd.c6(api[50], ct[19], elemTy, DriverCapiSimd.c4(api[51], ct[19], ldSp, 0, em), ca.rawPtr as u64, 1, em), em)
        let _al0: u64 = DriverCapiSimd.c2(api[68], ldV, alignB)
        let _rld: u64 = DriverCapiSimd.c2(api[55], ct[19], ldV)
        ps[0] = vecTy
        ps[1] = ct[7]
        ps[2] = ct[5]
        let stF: u64 = DriverCapiSimd.defFn(api, ct, stNm, fty: DriverCapiSimd.c4(api[13], ct[0], ps.rawPtr as u64, 3, 0))
        let stSp: u64 = DriverCapiSimd.c2(api[5], stF, 1)
        let stIdx: u64 = DriverCapiSimd.c2(api[5], stF, 2)
        DriverCapiSimd.emitBoundsTrap(api, ct, fnVal: stF, spArg: stSp, idxArg: stIdx, minElems: minElems)
        ca[0] = stIdx
        let stV: u64 = DriverCapiSimd.c3(api[34], ct[19], DriverCapiSimd.c2(api[5], stF, 0), DriverCapiSimd.c6(api[50], ct[19], elemTy, DriverCapiSimd.c4(api[51], ct[19], stSp, 0, em), ca.rawPtr as u64, 1, em))
        let _al1: u64 = DriverCapiSimd.c2(api[68], stV, alignB)
        let _rst: u64 = DriverCapiSimd.c1(api[56], ct[19])
    }

    private static fun emitOneSimdIntrin(_ api: Span<u64>, _ ct: Span<u64>, fty: u64, argc: usize, _ irNm: Str, _ fnNm: Str) {
        let em = "" as u64
        var ca = Span<u64>(stack: 3)
        let intr: u64 = DriverCapiSimd.c3(api[10], ct[18], irNm as u64, fty)
        let fnV: u64 = DriverCapiSimd.defFn(api, ct, fnNm, fty: fty)
        for i in 0..argc { ca[i] = DriverCapiSimd.c2(api[5], fnV, i as u64) }
        let _r: u64 = DriverCapiSimd.c2(api[55], ct[19], DriverCapiSimd.c6(api[57], ct[19], fty, intr, ca.rawPtr as u64, argc as u64, em))
    }

    private static fun simdFloatName(kind: u32, _ s4: Str, _ s8: Str, _ d2: Str) -> Str { kind == 2 ? d2 : (kind == 1 ? s8 : s4) }

    private static fun emitSimdFloatIntrins(_ api: Span<u64>, _ ct: Span<u64>, vf: u64, binTy: u64, kind: u32) {
        let em = "" as u64
        var ps = Span<u64>(stack: 3)
        ps[0] = vf
        ps[1] = vf
        ps[2] = vf
        DriverCapiSimd.emitOneSimdIntrin(api, ct, fty: DriverCapiSimd.c4(api[13], vf, ps.rawPtr as u64, 3, 0), argc: 3, DriverCapiSimd.simdFloatName(kind, "llvm.fma.v4f32", "llvm.fma.v8f32", "llvm.fma.v2f64"), DriverCapiSimd.simdFloatName(kind, "Simd4F32__fma", "Simd8F32__fma", "Simd2__fma_f64"))
        DriverCapiSimd.emitOneSimdIntrin(api, ct, fty: DriverCapiSimd.c4(api[13], vf, ps.rawPtr as u64, 1, 0), argc: 1, DriverCapiSimd.simdFloatName(kind, "llvm.sqrt.v4f32", "llvm.sqrt.v8f32", "llvm.sqrt.v2f64"), DriverCapiSimd.simdFloatName(kind, "Simd4F32__sqrt", "Simd8F32__sqrt", "Simd2__sqrt_f64"))
        for isMax in 0..2 {
            let fnV: u64 = DriverCapiSimd.defFn(api, ct, isMax == 0 ? DriverCapiSimd.simdFloatName(kind, "Simd4F32__min", "Simd8F32__min", "Simd2__min_f64") : DriverCapiSimd.simdFloatName(kind, "Simd4F32__max", "Simd8F32__max", "Simd2__max_f64"), fty: binTy)
            let a0: u64 = DriverCapiSimd.c2(api[5], fnV, 0)
            let b0: u64 = DriverCapiSimd.c2(api[5], fnV, 1)
            let ordV: u64 = DriverCapiSimd.c5(api[61], ct[19], DriverCapiSimd.c5(api[83], ct[19], isMax == 0 ? 4 : 2, a0, b0, em), a0, b0, em)
            let _r: u64 = DriverCapiSimd.c2(api[55], ct[19], DriverCapiSimd.c5(api[61], ct[19], DriverCapiSimd.c5(api[83], ct[19], 8, b0, b0, em), a0, ordV, em))
        }
    }

    private static fun emitSimdFloatFamily(_ api: Span<u64>, _ ct: Span<u64>, vf: u64, elemTy: u64, lanes: usize, kind: u32) {
        let em = "" as u64
        var ps = Span<u64>(stack: 2)
        ps[0] = vf
        ps[1] = vf
        let binTy: u64 = DriverCapiSimd.c4(api[13], vf, ps.rawPtr as u64, 2, 0)
        DriverCapiSimd.emitSimdBin(api, ct, bTy: binTy, opI: 78, kind == 2 ? "Simd2__add_f64" : (kind == 1 ? "Simd8F32__add" : "Simd4F32__add"))
        DriverCapiSimd.emitSimdBin(api, ct, bTy: binTy, opI: 79, kind == 2 ? "Simd2__sub_f64" : (kind == 1 ? "Simd8F32__sub" : "Simd4F32__sub"))
        DriverCapiSimd.emitSimdBin(api, ct, bTy: binTy, opI: 80, kind == 2 ? "Simd2__mul_f64" : (kind == 1 ? "Simd8F32__mul" : "Simd4F32__mul"))
        DriverCapiSimd.emitSimdBin(api, ct, bTy: binTy, opI: 81, kind == 2 ? "Simd2__div_f64" : (kind == 1 ? "Simd8F32__div" : "Simd4F32__div"))
        DriverCapiSimd.emitSimdFloatIntrins(api, ct, vf: vf, binTy: binTy, kind: kind)
        let raNm: Str = kind == 2 ? "Simd2__reduce_add_f64" : (kind == 1 ? "Simd8F32__reduce_add" : "Simd4F32__reduce_add")
        let raF: u64 = DriverCapiSimd.defFn(api, ct, raNm, fty: DriverCapiSimd.c4(api[13], elemTy, ps.rawPtr as u64, 1, 0))
        let raV: u64 = DriverCapiSimd.c2(api[5], raF, 0)
        var acc: u64 = DriverCapiSimd.c4(api[75], ct[19], raV, DriverCapiSimd.c3(api[24], ct[4], 0, 0), em)
        for i in 1..lanes { acc = DriverCapiSimd.c4(api[78], ct[19], acc, DriverCapiSimd.c4(api[75], ct[19], raV, DriverCapiSimd.c3(api[24], ct[4], i as u64, 0), em), em) }
        let _rra: u64 = DriverCapiSimd.c2(api[55], ct[19], acc)
    }

    private static fun initSimd4F32(_ api: Span<u64>, _ ct: Span<u64>) {
        if ct.count < 33 || ct[32] == 0 { return }
        DriverCapiSimd.emitSimdVecMakeSplatLane(api, ct, vecTy: ct[32], elemTy: ct[24], lanes: 4, "Simd4F32__make", "Simd4F32__splat", "Simd4F32__lane")
        DriverCapiSimd.emitSimdSpanMem(api, ct, vecTy: ct[32], elemTy: ct[24], minElems: 4, alignB: 4, "Simd4F32__load", "Simd4F32__store")
        DriverCapiSimd.emitSimdFloatFamily(api, ct, vf: ct[32], elemTy: ct[24], lanes: 4, kind: 0)
    }

    /// Emits `Atomic__fence`, `Simd16__lane`, `Simd4__{all_zero,any_nonzero}`, `Simd2__{sub,all_zero,any_nonzero}`.
    private static fun initSimdZeroAndFence(_ api: Span<u64>, _ ct: Span<u64>, targetCode: u32) {
        let em = "" as u64
        let v16: u64 = ct[26]
        let v4: u64 = ct[27]
        let v2: u64 = ct[28]
        var ps = Span<u64>(stack: 2)
        // Atomic__fence() -> void (hardware DMB ISH / MFENCE / compiler memory barrier)
        let vTy: u64 = DriverCapiSimd.c4(api[13], ct[0], 0, 0, 0)
        let _af: u64 = DriverCapiSimd.defFn(api, ct, "Atomic__fence", fty: vTy)
        let fStr: Str = targetCode == 1 ? "mfence" : (targetCode == 2 ? "" : (targetCode == 3 ? "fence rw, rw" : "dmb ish"))
        let fAsm: u64 = DriverCapiSimd.c5(api[90], vTy, fStr as u64, "~{memory}" as u64, 1, 0)
        let _fc: u64 = DriverCapiSimd.c6(api[57], ct[19], vTy, fAsm, 0, 0, em)
        let _rf: u64 = DriverCapiSimd.c1(api[56], ct[19])
        // Simd16__lane(<16 x i8>, i32) -> i8 (masked & 15 -> zero poison)
        ps[0] = v16
        ps[1] = ct[4]
        let l16F: u64 = DriverCapiSimd.defFn(api, ct, "Simd16__lane", fty: DriverCapiSimd.c4(api[13], ct[2], ps.rawPtr as u64, 2, 0))
        let l16I: u64 = DriverCapiSimd.c4(api[40], ct[19], DriverCapiSimd.c2(api[5], l16F, 1), DriverCapiSimd.c3(api[24], ct[4], 15, 0), em)
        let _rl16: u64 = DriverCapiSimd.c2(api[55], ct[19], DriverCapiSimd.c4(api[75], ct[19], DriverCapiSimd.c2(api[5], l16F, 0), l16I, em))
        // Simd2__sub(<2 x i64>, <2 x i64>) -> <2 x i64>
        ps[0] = v2
        ps[1] = v2
        let s2F: u64 = DriverCapiSimd.defFn(api, ct, "Simd2__sub", fty: DriverCapiSimd.c4(api[13], v2, ps.rawPtr as u64, 2, 0))
        let _rs2: u64 = DriverCapiSimd.c2(api[55], ct[19], DriverCapiSimd.c4(api[36], ct[19], DriverCapiSimd.c2(api[5], s2F, 0), DriverCapiSimd.c2(api[5], s2F, 1), em))
        // Simd2__{all_zero,any_nonzero} & Simd4__{all_zero,any_nonzero}
        let c0: u64 = DriverCapiSimd.c3(api[24], ct[4], 0, 0)
        let c1: u64 = DriverCapiSimd.c3(api[24], ct[4], 1, 0)
        let z64: u64 = DriverCapiSimd.c3(api[24], ct[5], 0, 0)
        for k in 0..4 {
            let isV4: bool = k >= 2
            ps[0] = isV4 ? v4 : v2
            let nm: Str = k == 0 ? "Simd2__all_zero" : (k == 1 ? "Simd2__any_nonzero" : (k == 2 ? "Simd4__all_zero" : "Simd4__any_nonzero"))
            let zf: u64 = DriverCapiSimd.defFn(api, ct, nm, fty: DriverCapiSimd.c4(api[13], ct[1], ps.rawPtr as u64, 1, 0))
            let a0: u64 = DriverCapiSimd.c2(api[5], zf, 0)
            let as2: u64 = isV4 ? DriverCapiSimd.c4(api[76], ct[19], a0, v2, em) : a0
            let orV: u64 = DriverCapiSimd.c4(api[41], ct[19], DriverCapiSimd.c4(api[75], ct[19], as2, c0, em), DriverCapiSimd.c4(api[75], ct[19], as2, c1, em), em)
            let _rz: u64 = DriverCapiSimd.c2(api[55], ct[19], DriverCapiSimd.c5(api[45], ct[19], (k & 1) == 0 ? 32 : 33, orV, z64, em))
        }
    }

    private static fun emitSimdVecMakeSplatLane(
        _ api: Span<u64>, _ ct: Span<u64>, vecTy: u64, elemTy: u64, lanes: usize,
        _ mkNm: Str, _ spNm: Str, _ lnNm: Str
    ) {
        let em = "" as u64
        var ps = Span<u64>(stack: 8)
        for i in 0..lanes { ps[i] = elemTy }
        let mkF: u64 = DriverCapiSimd.defFn(api, ct, mkNm, fty: DriverCapiSimd.c4(api[13], vecTy, ps.rawPtr as u64, lanes as u64, 0))
        var mv: u64 = DriverCapiSimd.c1(api[26], vecTy)
        for i in 0..lanes { mv = DriverCapiSimd.c5(api[74], ct[19], mv, DriverCapiSimd.c2(api[5], mkF, i as u64), DriverCapiSimd.c3(api[24], ct[4], i as u64, 0), em) }
        let _rm: u64 = DriverCapiSimd.c2(api[55], ct[19], mv)
        let spF: u64 = DriverCapiSimd.defFn(api, ct, spNm, fty: DriverCapiSimd.c4(api[13], vecTy, ps.rawPtr as u64, 1, 0))
        let spA: u64 = DriverCapiSimd.c2(api[5], spF, 0)
        var sv: u64 = DriverCapiSimd.c1(api[26], vecTy)
        for i in 0..lanes { sv = DriverCapiSimd.c5(api[74], ct[19], sv, spA, DriverCapiSimd.c3(api[24], ct[4], i as u64, 0), em) }
        let _rs: u64 = DriverCapiSimd.c2(api[55], ct[19], sv)
        ps[0] = vecTy
        ps[1] = ct[4]
        let lnF: u64 = DriverCapiSimd.defFn(api, ct, lnNm, fty: DriverCapiSimd.c4(api[13], elemTy, ps.rawPtr as u64, 2, 0))
        let lnI: u64 = DriverCapiSimd.c4(api[40], ct[19], DriverCapiSimd.c2(api[5], lnF, 1), DriverCapiSimd.c3(api[24], ct[4], (lanes -% 1) as u64, 0), em)
        let _rl: u64 = DriverCapiSimd.c2(api[55], ct[19], DriverCapiSimd.c4(api[75], ct[19], DriverCapiSimd.c2(api[5], lnF, 0), lnI, em))
    }

    private static fun emitSimdBin(_ api: Span<u64>, _ ct: Span<u64>, bTy: u64, opI: usize, _ nm: Str) {
        let em = "" as u64
        let bf: u64 = DriverCapiCore.defFn(api, ct, nm, fty: bTy, alwaysInline: true)
        let _rb: u64 = DriverCapiSimd.c2(api[55], ct[19], DriverCapiSimd.c4(api[opI], ct[19], DriverCapiSimd.c2(api[5], bf, 0), DriverCapiSimd.c2(api[5], bf, 1), em))
    }

    private static fun emitSimdIntBin6(_ api: Span<u64>, _ ct: Span<u64>, vecTy: u64, _ a: Str, _ s: Str, _ m: Str, _ an: Str, _ o: Str, _ x: Str) {
        var ps = Span<u64>(stack: 2)
        ps[0] = vecTy
        ps[1] = vecTy
        let bt: u64 = DriverCapiSimd.c4(api[13], vecTy, ps.rawPtr as u64, 2, 0)
        DriverCapiSimd.emitSimdBin(api, ct, bTy: bt, opI: 35, a)
        DriverCapiSimd.emitSimdBin(api, ct, bTy: bt, opI: 36, s)
        DriverCapiSimd.emitSimdBin(api, ct, bTy: bt, opI: 37, m)
        DriverCapiSimd.emitSimdBin(api, ct, bTy: bt, opI: 40, an)
        DriverCapiSimd.emitSimdBin(api, ct, bTy: bt, opI: 41, o)
        DriverCapiSimd.emitSimdBin(api, ct, bTy: bt, opI: 42, x)
    }

    /// Emits `Simd2__*_f64` (`<2 x double>`, full NUM-0 family) & `Simd8__*` (`<8 x i16>`, `IDX-C4` / `t611`).
    private static fun initSimd2F64AndSimd8(_ api: Span<u64>, _ ct: Span<u64>) {
        let v2d: u64 = DriverCapiSimd.c2(api[73], ct[25], 2)
        let v8h: u64 = DriverCapiSimd.c2(api[73], ct[3], 8)
        DriverCapiSimd.emitSimdVecMakeSplatLane(api, ct, vecTy: v2d, elemTy: ct[25], lanes: 2, "Simd2F64__make", "Simd2F64__splat", "Simd2F64__lane")
        DriverCapiSimd.emitSimdSpanMem(api, ct, vecTy: v2d, elemTy: ct[25], minElems: 2, alignB: 8, "Simd2__load_f64", "Simd2__store_f64")
        DriverCapiSimd.emitSimdFloatFamily(api, ct, vf: v2d, elemTy: ct[25], lanes: 2, kind: 2)
        DriverCapiSimd.emitSimdVecMakeSplatLane(api, ct, vecTy: v8h, elemTy: ct[3], lanes: 8, "Simd8__make", "Simd8__splat", "Simd8__lane")
        DriverCapiSimd.emitSimdIntBin6(api, ct, vecTy: v8h, "Simd8__add", "Simd8__sub", "Simd8__mul", "Simd8__and", "Simd8__or", "Simd8__xor")
    }

    /// Emits 256-bit `Simd8F32__*` (`<8 x float>`) & `Simd8U32__*` (`<8 x i32>`) for native AVX2 YMM / RVV / 2x128-bit NEON.
    private static fun initSimd8Wide(_ api: Span<u64>, _ ct: Span<u64>) {
        let em = "" as u64
        let v8f: u64 = DriverCapiSimd.c2(api[73], ct[24], 8)
        let v8u: u64 = DriverCapiSimd.c2(api[73], ct[4], 8)
        DriverCapiSimd.emitSimdVecMakeSplatLane(api, ct, vecTy: v8f, elemTy: ct[24], lanes: 8, "Simd8F32__make", "Simd8F32__splat", "Simd8F32__lane")
        DriverCapiSimd.emitSimdSpanMem(api, ct, vecTy: v8f, elemTy: ct[24], minElems: 8, alignB: 4, "Simd8F32__load", "Simd8F32__store")
        DriverCapiSimd.emitSimdFloatFamily(api, ct, vf: v8f, elemTy: ct[24], lanes: 8, kind: 1)
        DriverCapiSimd.emitSimdVecMakeSplatLane(api, ct, vecTy: v8u, elemTy: ct[4], lanes: 8, "Simd8U32__make", "Simd8U32__splat", "Simd8U32__lane")
        DriverCapiSimd.emitSimdSpanMem(api, ct, vecTy: v8u, elemTy: ct[4], minElems: 8, alignB: 4, "Simd8U32__load", "Simd8U32__store")
        DriverCapiSimd.emitSimdSpanMem(api, ct, vecTy: v8u, elemTy: ct[2], minElems: 32, alignB: 1, "Simd8U32__load_u8", "Simd8U32__store_u8")
        DriverCapiSimd.emitSimdIntBin6(api, ct, vecTy: v8u, "Simd8U32__add", "Simd8U32__sub", "Simd8U32__mul", "Simd8U32__and", "Simd8U32__or", "Simd8U32__xor")
        var ps = Span<u64>(stack: 2)
        ps[0] = v8u
        ps[1] = ct[4]
        let s8Ty: u64 = DriverCapiSimd.c4(api[13], v8u, ps.rawPtr as u64, 2, 0)
        for k in 0..2 {
            let sf: u64 = DriverCapiSimd.defFn(api, ct, k == 0 ? "Simd8U32__shl" : "Simd8U32__shr", fty: s8Ty)
            let sh: u64 = DriverCapiSimd.c4(api[40], ct[19], DriverCapiSimd.c2(api[5], sf, 1), DriverCapiSimd.c3(api[24], ct[4], 31, 0), em)
            var vn: u64 = DriverCapiSimd.c1(api[26], v8u)
            for i in 0..8 { vn = DriverCapiSimd.c5(api[74], ct[19], vn, sh, DriverCapiSimd.c3(api[24], ct[4], i as u64, 0), em) }
            let _rs: u64 = DriverCapiSimd.c2(api[55], ct[19], DriverCapiSimd.c4(api[k == 0 ? 43 : 44], ct[19], DriverCapiSimd.c2(api[5], sf, 0), vn, em))
        }
    }

    /// Initializes all `Simd4`, `Simd2<f64>`, `Simd8<u16/f32/u32>`, and extended `Simd16` helpers into `ct[18]`.
    pub static fun initSimd4(_ api: Span<u64>, _ ct: Span<u64>, targetCode: u32) {
        DriverCapiSimd.initMakeAndMem(api, ct)
        DriverCapiSimd.initAluAndRot(api, ct)
        DriverCapiSimd.initSha256Crypto(api, ct, targetCode: targetCode)
        DriverCapiSimd.initSimd4Extra(api, ct)
        DriverCapiSimd.initSimd4F32(api, ct)
        DriverCapiSimd.initSimd16Ext(api, ct, targetCode: targetCode)
        DriverCapiSimd.initSimdZeroAndFence(api, ct, targetCode: targetCode)
        DriverCapiSimd.initSimd2F64AndSimd8(api, ct)
        DriverCapiSimd.initSimd8Wide(api, ct)
    }
}
