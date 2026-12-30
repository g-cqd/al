/// `al` Direct LLVM C-API `Simd2<u64>` & ARMv8.2-A AES-GCM/PMULL Runtime Helpers.
///
/// Emits `<2 x i64>` (`zero`, `splat`, `make`, `load`, `load_u64`, `store`, `store_u64`, `lane`,
/// `add`, `xor`, `bswap`, ARMv8 `pmull`/`pmull_hi`) and `<16 x i8>` AES (`aese`, `aesmc`, `xor`)
/// directly via `libLLVM.dylib` C-API calls with overflow-safe bounds traps on every load/store.
proven mod compiler.driver.al_capi_simd2

use compiler.driver.al_capi_core
use compiler.driver.al_capi_neon
use compiler.driver.al_capi_simd3

/// `al` `Simd2<u64>` + AES-128-GCM LLVM C-API module initializers.
pub struct DriverCapiSimd2 {
    private static fun c1(_ fnAddr: u64, _ a: u64) -> u64 { DriverCapiCore.c1(fnAddr, a) }
    private static fun c2(_ fnAddr: u64, _ a: u64, _ b: u64) -> u64 { DriverCapiCore.c2(fnAddr, a, b) }
    private static fun c3(_ fnAddr: u64, _ a: u64, _ b: u64, _ c: u64) -> u64 { DriverCapiCore.c3(fnAddr, a, b, c) }
    private static fun c4(_ fnAddr: u64, _ a: u64, _ b: u64, _ c: u64, _ d: u64) -> u64 { DriverCapiCore.c4(fnAddr, a, b, c, d) }
    private static fun c5(_ fnAddr: u64, _ a: u64, _ b: u64, _ c: u64, _ d: u64, _ e: u64) -> u64 { DriverCapiCore.c5(fnAddr, a, b, c, d, e) }
    private static fun c6(_ fnAddr: u64, _ a: u64, _ b: u64, _ c: u64, _ d: u64, _ e: u64, _ f: u64) -> u64 { DriverCapiCore.c6(fnAddr, a, b, c, d, e, f) }

    private static fun addTargetFeatures(_ api: Span<u64>, _ ct: Span<u64>, fnVal: u64, _ feats: Str, featLen: u64) { DriverCapiCore.addTargetFeatures(api, ct, fnVal: fnVal, feats, featLen: featLen) }
    private static fun defFn(_ api: Span<u64>, _ ct: Span<u64>, _ name: Str, fty: u64) -> u64 { DriverCapiCore.defFn(api, ct, name, fty: fty, alwaysInline: true) }
    private static fun emitBoundsTrap(_ api: Span<u64>, _ ct: Span<u64>, fnVal: u64, spArg: u64, idxArg: u64, minElems: u64) { DriverCapiCore.emitBoundsTrap(api, ct, fnVal: fnVal, spArg: spArg, idxArg: idxArg, minElems: minElems) }

    private static fun fnTy2(_ api: Span<u64>, ret: u64, p0: u64, p1: u64) -> u64 {
        var ps = Span<u64>(stack: 2)
        ps[0] = p0
        ps[1] = p1
        DriverCapiSimd2.c4(api[13], ret, ps.rawPtr as u64, 2, 0)
    }
    private static fun callIntr2(_ api: Span<u64>, _ ct: Span<u64>, _ iNm: Str, fty: u64, a0: u64, a1: u64) -> u64 {
        let prev: u64 = DriverCapiSimd2.c2(api[11], ct[18], iNm as u64)
        let intr: u64 = prev != 0 ? prev : DriverCapiSimd2.c3(api[10], ct[18], iNm as u64, fty)
        var ca = Span<u64>(stack: 2)
        ca[0] = a0
        ca[1] = a1
        DriverCapiSimd2.c6(api[57], ct[19], fty, intr, ca.rawPtr as u64, 2, "" as u64)
    }
    private static fun initSimd2Constructors(_ api: Span<u64>, _ ct: Span<u64>) {
        let em = "" as u64
        let v2: u64 = ct[28]
        var ps = Span<u64>(stack: 1)
        let _zf: u64 = DriverCapiSimd2.defFn(api, ct, "Simd2__zero", fty: DriverCapiSimd2.c4(api[13], v2, 0, 0, 0))
        let _rz: u64 = DriverCapiSimd2.c2(api[55], ct[19], DriverCapiSimd2.c1(api[25], v2))
        ps[0] = ct[5]
        let spF: u64 = DriverCapiSimd2.defFn(api, ct, "Simd2__splat", fty: DriverCapiSimd2.c4(api[13], v2, ps.rawPtr as u64, 1, 0))
        let sv: u64 = DriverCapiSimd2.c2(api[5], spF, 0)
        let _rsp: u64 = DriverCapiSimd2.c2(api[55], ct[19], DriverCapiSimd2.c5(api[74], ct[19], DriverCapiSimd2.c5(api[74], ct[19], DriverCapiSimd2.c1(api[26], v2), sv, DriverCapiSimd2.c3(api[24], ct[4], 0, 0), em), sv, DriverCapiSimd2.c3(api[24], ct[4], 1, 0), em))
        let mkF: u64 = DriverCapiSimd2.defFn(api, ct, "Simd2__make", fty: DriverCapiSimd2.fnTy2(api, ret: v2, p0: ct[5], p1: ct[5]))
        let _rmk: u64 = DriverCapiSimd2.c2(api[55], ct[19], DriverCapiSimd2.c5(api[74], ct[19], DriverCapiSimd2.c5(api[74], ct[19], DriverCapiSimd2.c1(api[26], v2), DriverCapiSimd2.c2(api[5], mkF, 0), DriverCapiSimd2.c3(api[24], ct[4], 0, 0), em), DriverCapiSimd2.c2(api[5], mkF, 1), DriverCapiSimd2.c3(api[24], ct[4], 1, 0), em))
    }
    private static fun emitSimd2LdSt(_ api: Span<u64>, _ ct: Span<u64>, isStore: bool, k: usize, fnTy: u64) {
        let em = "" as u64
        var ca = Span<u64>(stack: 1)
        let fnV: u64 = DriverCapiCore.defFn(api, ct, isStore ? (k == 0 ? "Simd2__store" : "Simd2__store_u64") : (k == 0 ? "Simd2__load" : "Simd2__load_u64"), fty: fnTy, alwaysInline: false)
        let spArg: u64 = DriverCapiSimd2.c2(api[5], fnV, isStore ? 1 : 0)
        let idxArg: u64 = DriverCapiSimd2.c2(api[5], fnV, isStore ? 2 : 1)
        DriverCapiSimd2.emitBoundsTrap(api, ct, fnVal: fnV, spArg: spArg, idxArg: idxArg, minElems: k == 0 ? 16 : 2)
        ca[0] = idxArg
        let gp: u64 = DriverCapiSimd2.c6(api[50], ct[19], k == 0 ? ct[2] : ct[5], DriverCapiSimd2.c4(api[51], ct[19], spArg, 0, em), ca.rawPtr as u64, 1, em)
        if isStore { let _al: u64 = DriverCapiSimd2.c2(api[68], DriverCapiSimd2.c3(api[34], ct[19], DriverCapiSimd2.c2(api[5], fnV, 0), gp), 1)
            let _rs: u64 = DriverCapiSimd2.c1(api[56], ct[19]) }
        else { let lv: u64 = DriverCapiSimd2.c4(api[33], ct[19], ct[28], gp, em)
            let _al: u64 = DriverCapiSimd2.c2(api[68], lv, 1)
            let _rl: u64 = DriverCapiSimd2.c2(api[55], ct[19], lv) }
    }
    private static fun initSimd2Mem(_ api: Span<u64>, _ ct: Span<u64>) {
        var ps = Span<u64>(stack: 3)
        ps[0] = ct[7]
        ps[1] = ct[5]
        let ldTy: u64 = DriverCapiSimd2.c4(api[13], ct[28], ps.rawPtr as u64, 2, 0)
        ps[0] = ct[28]
        ps[1] = ct[7]
        ps[2] = ct[5]
        let stTy: u64 = DriverCapiSimd2.c4(api[13], ct[0], ps.rawPtr as u64, 3, 0)
        for k in 0..2 { DriverCapiSimd2.emitSimd2LdSt(api, ct, isStore: false, k: k, fnTy: ldTy)
            DriverCapiSimd2.emitSimd2LdSt(api, ct, isStore: true, k: k, fnTy: stTy) }
    }
    private static fun emitX64PclmulVec(_ api: Span<u64>, _ ct: Span<u64>, v2: u64, va: u64, vb: u64, imm: u64) -> u64 {
        var ps = Span<u64>(stack: 3)
        var ca = Span<u64>(stack: 3)
        ps[0] = v2
        ps[1] = v2
        ps[2] = ct[2]
        let pTy: u64 = DriverCapiSimd2.c4(api[13], v2, ps.rawPtr as u64, 3, 0)
        let prev: u64 = DriverCapiSimd2.c2(api[11], ct[18], "llvm.x86.pclmulqdq" as u64)
        let pIntr: u64 = prev != 0 ? prev : DriverCapiSimd2.c3(api[10], ct[18], "llvm.x86.pclmulqdq" as u64, pTy)
        ca[0] = va
        ca[1] = vb
        ca[2] = DriverCapiSimd2.c3(api[24], ct[2], imm, 0)
        DriverCapiSimd2.c6(api[57], ct[19], pTy, pIntr, ca.rawPtr as u64, 3, "" as u64)
    }

    private static fun initSimd2OpsAndCrypto(_ api: Span<u64>, _ ct: Span<u64>, targetCode: u32) {
        let em = "" as u64
        let v2: u64 = ct[28]
        var ps = Span<u64>(stack: 1)
        var ca = Span<u64>(stack: 1)
        let lnF: u64 = DriverCapiSimd2.defFn(api, ct, "Simd2__lane", fty: DriverCapiSimd2.fnTy2(api, ret: ct[5], p0: v2, p1: ct[4]))
        let lnIdx: u64 = DriverCapiSimd2.c4(api[40], ct[19], DriverCapiSimd2.c2(api[5], lnF, 1), DriverCapiSimd2.c3(api[24], ct[4], 1, 0), em)
        let _rln: u64 = DriverCapiSimd2.c2(api[55], ct[19], DriverCapiSimd2.c4(api[75], ct[19], DriverCapiSimd2.c2(api[5], lnF, 0), lnIdx, em))
        let b2Ty: u64 = DriverCapiSimd2.fnTy2(api, ret: v2, p0: v2, p1: v2)
        for k in 0..2 {
            let fnV: u64 = DriverCapiSimd2.defFn(api, ct, k == 0 ? "Simd2__add" : "Simd2__xor", fty: b2Ty)
            let _rb: u64 = DriverCapiSimd2.c2(api[55], ct[19], DriverCapiSimd2.c4(api[k == 0 ? 35 : 42], ct[19], DriverCapiSimd2.c2(api[5], fnV, 0), DriverCapiSimd2.c2(api[5], fnV, 1), em))
        }
        ps[0] = v2
        let u2Ty: u64 = DriverCapiSimd2.c4(api[13], v2, ps.rawPtr as u64, 1, 0)
        let bsF: u64 = DriverCapiSimd2.defFn(api, ct, "Simd2__bswap", fty: u2Ty)
        ca[0] = DriverCapiSimd2.c2(api[5], bsF, 0)
        let _rbs: u64 = DriverCapiSimd2.c2(api[55], ct[19], DriverCapiSimd2.c6(api[57], ct[19], u2Ty, DriverCapiSimd2.c3(api[10], ct[18], "llvm.bswap.v2i64" as u64, u2Ty), ca.rawPtr as u64, 1, em))
        if targetCode > 1 { DriverCapiNeon.initPortablePmull(api, ct)
            return }
        let pmTy: u64 = DriverCapiSimd2.fnTy2(api, ret: ct[26], p0: ct[5], p1: ct[5])
        for k in 0..2 {
            let fnV: u64 = DriverCapiSimd2.defFn(api, ct, k == 0 ? "Simd2__pmull" : "Simd2__pmull_hi", fty: b2Ty)
            DriverCapiSimd2.addTargetFeatures(api, ct, fnVal: fnV, targetCode == 0 ? "+aes" : "+pclmul", featLen: targetCode == 0 ? 4 : 7)
            let a0: u64 = DriverCapiSimd2.c2(api[5], fnV, 0)
            let a1: u64 = DriverCapiSimd2.c2(api[5], fnV, 1)
            if targetCode == 0 {
                let lc: u64 = DriverCapiSimd2.c3(api[24], ct[4], k as u64, 0)
                let raw: u64 = DriverCapiSimd2.callIntr2(api, ct, "llvm.aarch64.neon.pmull64", fty: pmTy, a0: DriverCapiSimd2.c4(api[75], ct[19], a0, lc, em), a1: DriverCapiSimd2.c4(api[75], ct[19], a1, lc, em))
                let _rpm: u64 = DriverCapiSimd2.c2(api[55], ct[19], DriverCapiSimd2.c4(api[76], ct[19], raw, v2, em))
            } else {
                let _rpm: u64 = DriverCapiSimd2.c2(api[55], ct[19], DriverCapiSimd2.emitX64PclmulVec(api, ct, v2: v2, va: a0, vb: a1, imm: k == 0 ? 0 : 17))
            }
        }
    }

    private static fun initSimd2Sha512(_ api: Span<u64>, _ ct: Span<u64>, isArm64: bool) {
        if !isArm64 { DriverCapiNeon.initPortableSha512(api, ct)
            return }
        let em = "" as u64
        let v2: u64 = ct[28]
        var ps = Span<u64>(stack: 3)
        var ca = Span<u64>(stack: 3)
        let ty2: u64 = DriverCapiSimd2.fnTy2(api, ret: v2, p0: v2, p1: v2)
        let su0F: u64 = DriverCapiSimd2.defFn(api, ct, "Simd2__sha512su0", fty: ty2)
        DriverCapiSimd2.addTargetFeatures(api, ct, fnVal: su0F, "+sha3", featLen: 5)
        let _r0: u64 = DriverCapiSimd2.c2(api[55], ct[19], DriverCapiSimd2.callIntr2(api, ct, "llvm.aarch64.crypto.sha512su0", fty: ty2, a0: DriverCapiSimd2.c2(api[5], su0F, 0), a1: DriverCapiSimd2.c2(api[5], su0F, 1)))
        for i in 0..3 { ps[i] = v2 }
        let ty3: u64 = DriverCapiSimd2.c4(api[13], v2, ps.rawPtr as u64, 3, 0)
        for k in 0..3 {
            let iName: Str = k == 0 ? "llvm.aarch64.crypto.sha512su1" : (k == 1 ? "llvm.aarch64.crypto.sha512h" : "llvm.aarch64.crypto.sha512h2")
            let fnV: u64 = DriverCapiSimd2.defFn(api, ct, k == 0 ? "Simd2__sha512su1" : (k == 1 ? "Simd2__sha512h" : "Simd2__sha512h2"), fty: ty3)
            DriverCapiSimd2.addTargetFeatures(api, ct, fnVal: fnV, "+sha3", featLen: 5)
            for i in 0..3 { ca[i] = DriverCapiSimd2.c2(api[5], fnV, i as u64) }
            let _rk: u64 = DriverCapiSimd2.c2(api[55], ct[19], DriverCapiSimd2.c6(api[57], ct[19], ty3, DriverCapiSimd2.c3(api[10], ct[18], iName as u64, ty3), ca.rawPtr as u64, 3, em))
        }
    }

    private static fun emitSimd16BitOps(_ api: Span<u64>, _ ct: Span<u64>, b16Ty: u64) {
        let em = "" as u64
        for k in 0..3 {
            let f: u64 = DriverCapiSimd2.defFn(api, ct, k == 0 ? "Simd16__xor" : (k == 1 ? "Simd16__and" : "Simd16__or"), fty: b16Ty)
            let _r: u64 = DriverCapiSimd2.c2(api[55], ct[19], DriverCapiSimd2.c4(api[k == 0 ? 42 : (k == 1 ? 40 : 41)], ct[19], DriverCapiSimd2.c2(api[5], f, 0), DriverCapiSimd2.c2(api[5], f, 1), em))
        }
    }

    private static fun initSimd16Aes(_ api: Span<u64>, _ ct: Span<u64>, targetCode: u32) {
        let em = "" as u64
        let v16: u64 = ct[26]
        var ps = Span<u64>(stack: 1)
        var ca = Span<u64>(stack: 1)
        let b16Ty: u64 = DriverCapiSimd2.fnTy2(api, ret: v16, p0: v16, p1: v16)
        DriverCapiSimd2.emitSimd16BitOps(api, ct, b16Ty: b16Ty)
        if targetCode == 1 { DriverCapiNeon.initX64Aes(api, ct)
            return }
        if targetCode != 0 { DriverCapiNeon.initPortableAes(api, ct)
            return }
        for k in 0..2 {
            let aeF: u64 = DriverCapiSimd2.defFn(api, ct, k == 0 ? "Simd16__aese" : "Simd16__aesd", fty: b16Ty)
            DriverCapiSimd2.addTargetFeatures(api, ct, fnVal: aeF, "+aes", featLen: 4)
            let _rae: u64 = DriverCapiSimd2.c2(api[55], ct[19], DriverCapiSimd2.callIntr2(api, ct, k == 0 ? "llvm.aarch64.crypto.aese" : "llvm.aarch64.crypto.aesd", fty: b16Ty, a0: DriverCapiSimd2.c2(api[5], aeF, 0), a1: DriverCapiSimd2.c2(api[5], aeF, 1)))
        }
        ps[0] = v16
        let u16Ty: u64 = DriverCapiSimd2.c4(api[13], v16, ps.rawPtr as u64, 1, 0)
        for k in 0..2 {
            let mcF: u64 = DriverCapiSimd2.defFn(api, ct, k == 0 ? "Simd16__aesmc" : "Simd16__aesimc", fty: u16Ty)
            DriverCapiSimd2.addTargetFeatures(api, ct, fnVal: mcF, "+aes", featLen: 4)
            ca[0] = DriverCapiSimd2.c2(api[5], mcF, 0)
            let _rmc: u64 = DriverCapiSimd2.c2(api[55], ct[19], DriverCapiSimd2.c6(api[57], ct[19], u16Ty, DriverCapiSimd2.c3(api[10], ct[18], (k == 0 ? "llvm.aarch64.crypto.aesmc" : "llvm.aarch64.crypto.aesimc") as u64, u16Ty), ca.rawPtr as u64, 1, em))
        }
    }

    private static fun initSimd2ArgonAndShuffles(_ api: Span<u64>, _ ct: Span<u64>, isArm64: bool) {
        let em = "" as u64
        let v2: u64 = ct[28]
        var ps = Span<u64>(stack: 4)
        var ca = Span<u64>(stack: 4)
        let c0: u64 = DriverCapiSimd2.c3(api[24], ct[4], 0, 0)
        let c1: u64 = DriverCapiSimd2.c3(api[24], ct[4], 1, 0)
        ps[0] = v2
        ps[1] = v2
        let b2Ty: u64 = DriverCapiSimd2.c4(api[13], v2, ps.rawPtr as u64, 2, 0)
        let bmF: u64 = DriverCapiSimd2.defFn(api, ct, "Simd2__blamka", fty: b2Ty)
        let ba: u64 = DriverCapiSimd2.c2(api[5], bmF, 0)
        let bb: u64 = DriverCapiSimd2.c2(api[5], bmF, 1)
        let m32: u64 = DriverCapiSimd2.c3(api[24], ct[5], 0xFFFF_FFFF, 0)
        var vm32: u64 = DriverCapiSimd2.c5(api[74], ct[19], DriverCapiSimd2.c1(api[26], v2), m32, c0, em)
        vm32 = DriverCapiSimd2.c5(api[74], ct[19], vm32, m32, c1, em)
        let prod: u64 = DriverCapiSimd2.c4(api[37], ct[19], DriverCapiSimd2.c4(api[40], ct[19], ba, vm32, em), DriverCapiSimd2.c4(api[40], ct[19], bb, vm32, em), em)
        let dbl: u64 = DriverCapiSimd2.c4(api[35], ct[19], prod, prod, em)
        let _rbm: u64 = DriverCapiSimd2.c2(api[55], ct[19], DriverCapiSimd2.c4(api[35], ct[19], DriverCapiSimd2.c4(api[35], ct[19], ba, bb, em), dbl, em))
        ps[2] = v2
        let fshrTy: u64 = DriverCapiSimd2.c4(api[13], v2, ps.rawPtr as u64, 3, 0)
        let fshrI: u64 = DriverCapiSimd2.c3(api[10], ct[18], "llvm.fshr.v2i64" as u64, fshrTy)
        ps[2] = ct[5]
        let xarF: u64 = DriverCapiSimd2.defFn(api, ct, "Simd2__xar", fty: DriverCapiSimd2.c4(api[13], v2, ps.rawPtr as u64, 3, 0))
        let xv: u64 = DriverCapiSimd2.c4(api[42], ct[19], DriverCapiSimd2.c2(api[5], xarF, 0), DriverCapiSimd2.c2(api[5], xarF, 1), em)
        let rv: u64 = DriverCapiSimd2.c2(api[5], xarF, 2)
        var vrot: u64 = DriverCapiSimd2.c5(api[74], ct[19], DriverCapiSimd2.c1(api[26], v2), rv, c0, em)
        vrot = DriverCapiSimd2.c5(api[74], ct[19], vrot, rv, c1, em)
        ca[0] = xv
        ca[1] = xv
        ca[2] = vrot
        let _rxr: u64 = DriverCapiSimd2.c2(api[55], ct[19], DriverCapiSimd2.c6(api[57], ct[19], fshrTy, fshrI, ca.rawPtr as u64, 3, em))
        let eorF: u64 = DriverCapiSimd2.defFn(api, ct, "Simd2__eor3", fty: fshrTy)
        let _re3: u64 = DriverCapiSimd2.c2(api[55], ct[19], DriverCapiSimd2.c4(api[42], ct[19], DriverCapiSimd2.c4(api[42], ct[19], DriverCapiSimd2.c2(api[5], eorF, 0), DriverCapiSimd2.c2(api[5], eorF, 1), em), DriverCapiSimd2.c2(api[5], eorF, 2), em))
        if isArm64 { DriverCapiSimd2.addTargetFeatures(api, ct, fnVal: xarF, "+sha3", featLen: 5)
            DriverCapiSimd2.addTargetFeatures(api, ct, fnVal: eorF, "+sha3", featLen: 5) }
        let r2Ty: u64 = DriverCapiSimd2.c4(api[13], ct[5], ps.rawPtr as u64, 1, 0)
        for k in 0..3 {
            let rF: u64 = DriverCapiSimd2.defFn(api, ct, k == 0 ? "Simd2__reduce_xor" : (k == 1 ? "Simd2__reduce_add" : "Simd2__reduce_or"), fty: r2Ty)
            let e0: u64 = DriverCapiSimd2.c4(api[75], ct[19], DriverCapiSimd2.c2(api[5], rF, 0), c0, em)
            let e1: u64 = DriverCapiSimd2.c4(api[75], ct[19], DriverCapiSimd2.c2(api[5], rF, 0), c1, em)
            let _rr: u64 = DriverCapiSimd2.c2(api[55], ct[19], DriverCapiSimd2.c4(api[k == 0 ? 42 : (k == 1 ? 35 : 41)], ct[19], e0, e1, em))
        }
        let swF: u64 = DriverCapiSimd2.defFn(api, ct, "Simd2__swap", fty: DriverCapiSimd2.c4(api[13], v2, ps.rawPtr as u64, 1, 0))
        let sw0: u64 = DriverCapiSimd2.c5(api[74], ct[19], DriverCapiSimd2.c1(api[26], v2), DriverCapiSimd2.c4(api[75], ct[19], DriverCapiSimd2.c2(api[5], swF, 0), c1, em), c0, em)
        let _rsw: u64 = DriverCapiSimd2.c2(api[55], ct[19], DriverCapiSimd2.c5(api[74], ct[19], sw0, DriverCapiSimd2.c4(api[75], ct[19], DriverCapiSimd2.c2(api[5], swF, 0), c0, em), c1, em))
        for k in 0..3 {
            let shF: u64 = DriverCapiSimd2.defFn(api, ct, k == 0 ? "Simd2__blend_hl" : (k == 1 ? "Simd2__zip_lo" : "Simd2__zip_hi"), fty: b2Ty)
            let l0: u64 = DriverCapiSimd2.c4(api[75], ct[19], DriverCapiSimd2.c2(api[5], shF, 0), k == 1 ? c0 : c1, em)
            let l1: u64 = DriverCapiSimd2.c4(api[75], ct[19], DriverCapiSimd2.c2(api[5], shF, 1), k == 2 ? c1 : c0, em)
            let v0: u64 = DriverCapiSimd2.c5(api[74], ct[19], DriverCapiSimd2.c1(api[26], v2), l0, c0, em)
            let _rsh: u64 = DriverCapiSimd2.c2(api[55], ct[19], DriverCapiSimd2.c5(api[74], ct[19], v0, l1, c1, em))
        }
    }

    private static fun emitX64OrWasmDot(_ api: Span<u64>, _ ct: Span<u64>, fnVal: u64, targetCode: u32, isSigned: bool) {
        let em = "" as u64
        let v4: u64 = ct[27]
        let v2: u64 = ct[28]
        let v8i8: u64 = DriverCapiSimd2.c2(api[73], ct[2], 8)
        let v8i16: u64 = DriverCapiSimd2.c2(api[73], ct[3], 8)
        let extOp: usize = isSigned ? 67 : 46
        let a2: u64 = DriverCapiSimd2.c4(api[76], ct[19], DriverCapiSimd2.c2(api[5], fnVal, 1), v2, em)
        let b2: u64 = DriverCapiSimd2.c4(api[76], ct[19], DriverCapiSimd2.c2(api[5], fnVal, 2), v2, em)
        let c0: u64 = DriverCapiSimd2.c3(api[24], ct[4], 0, 0)
        let c1: u64 = DriverCapiSimd2.c3(api[24], ct[4], 1, 0)
        let ea0: u64 = DriverCapiSimd2.c4(api[extOp], ct[19], DriverCapiSimd2.c4(api[76], ct[19], DriverCapiSimd2.c4(api[75], ct[19], a2, c0, em), v8i8, em), v8i16, em)
        let eb0: u64 = DriverCapiSimd2.c4(api[extOp], ct[19], DriverCapiSimd2.c4(api[76], ct[19], DriverCapiSimd2.c4(api[75], ct[19], b2, c0, em), v8i8, em), v8i16, em)
        let ea1: u64 = DriverCapiSimd2.c4(api[extOp], ct[19], DriverCapiSimd2.c4(api[76], ct[19], DriverCapiSimd2.c4(api[75], ct[19], a2, c1, em), v8i8, em), v8i16, em)
        let eb1: u64 = DriverCapiSimd2.c4(api[extOp], ct[19], DriverCapiSimd2.c4(api[76], ct[19], DriverCapiSimd2.c4(api[75], ct[19], b2, c1, em), v8i8, em), v8i16, em)
        let pmTy: u64 = DriverCapiSimd2.fnTy2(api, ret: v4, p0: v8i16, p1: v8i16)
        let intrNm: Str = targetCode == 1 ? "llvm.x86.sse2.pmadd.wd" : "llvm.wasm.dot"
        let plo: u64 = DriverCapiSimd2.callIntr2(api, ct, intrNm, fty: pmTy, a0: ea0, a1: eb0)
        let phi: u64 = DriverCapiSimd2.callIntr2(api, ct, intrNm, fty: pmTy, a0: ea1, a1: eb1)
        var sum: u64 = DriverCapiSimd2.c1(api[26], v4)
        if targetCode == 1 {
            sum = DriverCapiSimd2.callIntr2(api, ct, "llvm.x86.ssse3.phadd.d.128", fty: DriverCapiSimd2.fnTy2(api, ret: v4, p0: v4, p1: v4), a0: plo, a1: phi)
        } else {
            for g in 0..4 {
                let srcV: u64 = g < 2 ? plo : phi
                let l0: u64 = DriverCapiSimd2.c3(api[24], ct[4], ((g & 1) *% 2) as u64, 0)
                let l1: u64 = DriverCapiSimd2.c3(api[24], ct[4], ((g & 1) *% 2 +% 1) as u64, 0)
                let s: u64 = DriverCapiSimd2.c4(api[35], ct[19], DriverCapiSimd2.c4(api[75], ct[19], srcV, l0, em), DriverCapiSimd2.c4(api[75], ct[19], srcV, l1, em), em)
                sum = DriverCapiSimd2.c5(api[74], ct[19], sum, s, DriverCapiSimd2.c3(api[24], ct[4], g as u64, 0), em)
            }
        }
        let _ret: u64 = DriverCapiSimd2.c2(api[55], ct[19], DriverCapiSimd2.c4(api[35], ct[19], DriverCapiSimd2.c2(api[5], fnVal, 0), sum, em))
    }

    private static fun initSimd4Dot(_ api: Span<u64>, _ ct: Span<u64>, targetCode: u32) {
        let em = "" as u64
        let v4: u64 = ct[27]
        var ps = Span<u64>(stack: 3)
        var ca = Span<u64>(stack: 3)
        ps[0] = v4
        ps[1] = ct[26]
        ps[2] = ct[26]
        let dotTy: u64 = DriverCapiSimd2.c4(api[13], v4, ps.rawPtr as u64, 3, 0)
        for k in 0..2 {
            let fnV: u64 = DriverCapiSimd2.defFn(api, ct, k == 0 ? "Simd4__sdot" : "Simd4__udot", fty: dotTy)
            if targetCode == 0 {
                DriverCapiSimd2.addTargetFeatures(api, ct, fnVal: fnV, "+dotprod", featLen: 8)
                let intr: u64 = DriverCapiSimd2.c3(api[10], ct[18], (k == 0 ? "llvm.aarch64.neon.sdot.v4i32.v16i8" : "llvm.aarch64.neon.udot.v4i32.v16i8") as u64, dotTy)
                for i in 0..3 { ca[i] = DriverCapiSimd2.c2(api[5], fnV, i as u64) }
                let _rd: u64 = DriverCapiSimd2.c2(api[55], ct[19], DriverCapiSimd2.c6(api[57], ct[19], dotTy, intr, ca.rawPtr as u64, 3, em))
            } else if targetCode == 1 || targetCode == 2 {
                DriverCapiSimd2.emitX64OrWasmDot(api, ct, fnVal: fnV, targetCode: targetCode, isSigned: k == 0)
            } else {
                DriverCapiNeon.emitPortableDot(api, ct, fnVal: fnV, isSigned: k == 0)
            }
        }
    }

    private static fun emitClmul64Body(_ api: Span<u64>, _ ct: Span<u64>, clFn: u64, targetCode: u32) {
        let em = "" as u64
        let aV: u64 = DriverCapiSimd2.c2(api[5], clFn, 0)
        let bV: u64 = DriverCapiSimd2.c2(api[5], clFn, 1)
        if targetCode == 0 {
            DriverCapiSimd2.addTargetFeatures(api, ct, fnVal: clFn, "+aes", featLen: 4)
            let raw: u64 = DriverCapiSimd2.callIntr2(api, ct, "llvm.aarch64.neon.pmull64", fty: DriverCapiSimd2.fnTy2(api, ret: ct[26], p0: ct[5], p1: ct[5]), a0: aV, a1: bV)
            let _rcl: u64 = DriverCapiSimd2.c2(api[55], ct[19], DriverCapiSimd2.c4(api[75], ct[19], DriverCapiSimd2.c4(api[76], ct[19], raw, ct[28], em), DriverCapiSimd2.c3(api[24], ct[4], 0, 0), em))
            return
        }
        if targetCode == 1 {
            DriverCapiSimd2.addTargetFeatures(api, ct, fnVal: clFn, "+pclmul", featLen: 7)
            let z2: u64 = DriverCapiSimd2.c1(api[25], ct[28])
            let c0: u64 = DriverCapiSimd2.c3(api[24], ct[4], 0, 0)
            let prod: u64 = DriverCapiSimd2.emitX64PclmulVec(api, ct, v2: ct[28], va: DriverCapiSimd2.c5(api[74], ct[19], z2, aV, c0, em), vb: DriverCapiSimd2.c5(api[74], ct[19], z2, bV, c0, em), imm: 0)
            let _rclx: u64 = DriverCapiSimd2.c2(api[55], ct[19], DriverCapiSimd2.c4(api[75], ct[19], prod, c0, em))
            return
        }
        if targetCode == 3 && ct.count >= 60 && ct[59] != 0 {
            DriverCapiSimd2.addTargetFeatures(api, ct, fnVal: clFn, "+zbc", featLen: 4)
            let _rclr: u64 = DriverCapiSimd2.c2(api[55], ct[19], DriverCapiSimd2.callIntr2(api, ct, ct[53] != 0 ? "llvm.clmul.i64" : "llvm.riscv.clmul.i64", fty: DriverCapiSimd2.fnTy2(api, ret: ct[5], p0: ct[5], p1: ct[5]), a0: aV, a1: bV))
            return
        }
        let isPrefix: u64 = DriverCapiSimd2.c5(api[45], ct[19], 32, bV, DriverCapiSimd2.c3(api[24], ct[5], 0xFFFF_FFFF_FFFF_FFFF, 0), em)
        let bbPx: u64 = DriverCapiSimd2.c3(api[4], ct[17], clFn, "px" as u64)
        let bbGn: u64 = DriverCapiSimd2.c3(api[4], ct[17], clFn, "gn" as u64)
        let _br: u64 = DriverCapiSimd2.c4(api[54], ct[19], isPrefix, bbPx, bbGn)
        let _p1: u64 = DriverCapiSimd2.c2(api[3], ct[19], bbPx)
        var x: u64 = aV
        for shI in 0..6 { x = DriverCapiSimd2.c4(api[42], ct[19], x, DriverCapiSimd2.c4(api[43], ct[19], x, DriverCapiSimd2.c3(api[24], ct[5], (1 as u64) << (shI as u64), 0), em), em) }
        let _rpx: u64 = DriverCapiSimd2.c2(api[55], ct[19], x)
        let _p2: u64 = DriverCapiSimd2.c2(api[3], ct[19], bbGn)
        var acc: u64 = DriverCapiSimd2.c3(api[24], ct[5], 0, 0)
        let c1: u64 = DriverCapiSimd2.c3(api[24], ct[5], 1, 0)
        let c0: u64 = DriverCapiSimd2.c3(api[24], ct[5], 0, 0)
        for bit in 0..64 {
            let sh: u64 = DriverCapiSimd2.c3(api[24], ct[5], bit as u64, 0)
            let mask: u64 = DriverCapiSimd2.c4(api[36], ct[19], c0, DriverCapiSimd2.c4(api[40], ct[19], DriverCapiSimd2.c4(api[44], ct[19], bV, sh, em), c1, em), em)
            acc = DriverCapiSimd2.c4(api[42], ct[19], acc, DriverCapiSimd2.c4(api[40], ct[19], DriverCapiSimd2.c4(api[43], ct[19], aV, sh, em), mask, em), em)
        }
        let _rcl2: u64 = DriverCapiSimd2.c2(api[55], ct[19], acc)
    }

    private static fun emitBitcastFn(_ api: Span<u64>, _ ct: Span<u64>, _ name: Str, fromTy: u64, toTy: u64) {
        var ps = Span<u64>(stack: 1)
        ps[0] = fromTy
        let f: u64 = DriverCapiSimd2.defFn(api, ct, name, fty: DriverCapiSimd2.c4(api[13], toTy, ps.rawPtr as u64, 1, 0))
        let _r: u64 = DriverCapiSimd2.c2(api[55], ct[19], DriverCapiSimd2.c4(api[76], ct[19], DriverCapiSimd2.c2(api[5], f, 0), toTy, "" as u64))
    }

    private static fun emitFp16AndClmul(_ api: Span<u64>, _ ct: Span<u64>, targetCode: u32) {
        let em = "" as u64
        var ps = Span<u64>(stack: 1)
        var ca = Span<u64>(stack: 1)
        let clFn: u64 = DriverCapiCore.defFn(api, ct, "Bits__clmul64", fty: DriverCapiSimd2.fnTy2(api, ret: ct[5], p0: ct[5], p1: ct[5]), alwaysInline: targetCode <= 1)
        DriverCapiSimd2.emitClmul64Body(api, ct, clFn: clFn, targetCode: targetCode)
        DriverCapiSimd2.emitBitcastFn(api, ct, "Math__f32ToBits", fromTy: ct[24], toTy: ct[4])
        DriverCapiSimd2.emitBitcastFn(api, ct, "Math__bitsToF32", fromTy: ct[4], toTy: ct[24])
        DriverCapiSimd2.emitBitcastFn(api, ct, "Math__f64ToBits", fromTy: ct[25], toTy: ct[5])
        DriverCapiSimd2.emitBitcastFn(api, ct, "Math__bitsToF64", fromTy: ct[5], toTy: ct[25])
        if api.count < 121 || api[120] == 0 { return }
        let hTy: u64 = DriverCapiSimd2.c1(api[120], ct[17])
        ps[0] = ct[3]
        let f16To32: u64 = DriverCapiSimd2.defFn(api, ct, "Math__f16BitsToF32", fty: DriverCapiSimd2.c4(api[13], ct[24], ps.rawPtr as u64, 1, 0))
        let _r16: u64 = DriverCapiSimd2.c2(api[55], ct[19], DriverCapiSimd2.c4(api[84], ct[19], DriverCapiSimd2.c4(api[76], ct[19], DriverCapiSimd2.c2(api[5], f16To32, 0), hTy, em), ct[24], em))
        ps[0] = ct[24]
        let f32To16: u64 = DriverCapiSimd2.defFn(api, ct, "Math__f32ToF16Bits", fty: DriverCapiSimd2.c4(api[13], ct[3], ps.rawPtr as u64, 1, 0))
        let _r32: u64 = DriverCapiSimd2.c2(api[55], ct[19], DriverCapiSimd2.c4(api[76], ct[19], DriverCapiSimd2.c4(api[85], ct[19], DriverCapiSimd2.c2(api[5], f32To16, 0), hTy, em), ct[3], em))
        if ct.count < 33 || ct[32] == 0 { return }
        let ldF: u64 = DriverCapiSimd2.defFn(api, ct, "Simd4F32__loadF16", fty: DriverCapiSimd2.fnTy2(api, ret: ct[32], p0: ct[7], p1: ct[5]))
        ca[0] = DriverCapiSimd2.c2(api[5], ldF, 1)
        let ldH: u64 = DriverCapiSimd2.c4(api[33], ct[19], DriverCapiSimd2.c2(api[73], hTy, 4), DriverCapiSimd2.c6(api[50], ct[19], ct[2], DriverCapiSimd2.c4(api[51], ct[19], DriverCapiSimd2.c2(api[5], ldF, 0), 0, em), ca.rawPtr as u64, 1, em), em)
        let _al: u64 = DriverCapiSimd2.c2(api[68], ldH, 2)
        let _rl: u64 = DriverCapiSimd2.c2(api[55], ct[19], DriverCapiSimd2.c4(api[84], ct[19], ldH, ct[32], em))
    }

    private static fun emitSimd16Movemask64Arm64(_ api: Span<u64>, _ ct: Span<u64>, mm64F: u64) {
        let em = "" as u64
        let v16: u64 = ct[26]
        let v2: u64 = ct[28]
        let z16: u64 = DriverCapiSimd2.c1(api[25], v16)
        let c0: u64 = DriverCapiSimd2.c3(api[24], ct[4], 0, 0)
        let wMask: u64 = DriverCapiSimd2.c3(api[24], ct[5], 0x8040_2010_0804_0201, 0)
        let bMask: u64 = DriverCapiSimd2.c4(api[76], ct[19], DriverCapiSimd2.c5(api[74], ct[19], DriverCapiSimd2.c5(api[74], ct[19], DriverCapiSimd2.c1(api[26], v2), wMask, c0, em), wMask, DriverCapiSimd2.c3(api[24], ct[4], 1, 0), em), v16, em)
        var t = Span<u64>(stack: 4)
        for k in 0..4 { t[k] = DriverCapiSimd2.c4(api[40], ct[19], DriverCapiSimd2.c4(api[67], ct[19], DriverCapiSimd2.c5(api[45], ct[19], 40, DriverCapiSimd2.c2(api[5], mm64F, k as u64), z16, em), v16, em), bMask, em) }
        let addpTy: u64 = DriverCapiSimd2.fnTy2(api, ret: v16, p0: v16, p1: v16)
        let p0: u64 = DriverCapiSimd2.callIntr2(api, ct, "llvm.aarch64.neon.addp.v16i8", fty: addpTy, a0: t[0], a1: t[1])
        let p1: u64 = DriverCapiSimd2.callIntr2(api, ct, "llvm.aarch64.neon.addp.v16i8", fty: addpTy, a0: t[2], a1: t[3])
        let p2: u64 = DriverCapiSimd2.callIntr2(api, ct, "llvm.aarch64.neon.addp.v16i8", fty: addpTy, a0: p0, a1: p1)
        let p3: u64 = DriverCapiSimd2.callIntr2(api, ct, "llvm.aarch64.neon.addp.v16i8", fty: addpTy, a0: p2, a1: p2)
        let _r: u64 = DriverCapiSimd2.c2(api[55], ct[19], DriverCapiSimd2.c4(api[75], ct[19], DriverCapiSimd2.c4(api[76], ct[19], p3, v2, em), c0, em))
    }

    private static fun emitSimd16Movemask64(_ api: Span<u64>, _ ct: Span<u64>, targetCode: u32) {
        let em = "" as u64
        let v16: u64 = ct[26]
        var ps = Span<u64>(stack: 4)
        var ca = Span<u64>(stack: 1)
        for i in 0..4 { ps[i] = v16 }
        let mm64F: u64 = DriverCapiSimd2.defFn(api, ct, "Simd16__movemask64", fty: DriverCapiSimd2.c4(api[13], ct[5], ps.rawPtr as u64, 4, 0))
        if targetCode == 0 { DriverCapiSimd2.emitSimd16Movemask64Arm64(api, ct, mm64F: mm64F)
            return }
        let z16: u64 = DriverCapiSimd2.c1(api[25], v16)
        let useIntr: bool = targetCode == 1 || targetCode == 2
        let bmTy: u64 = useIntr ? DriverCapiSimd2.c4(api[13], ct[4], ps.rawPtr as u64, 1, 0) : 0
        var bmIntr: u64 = 0
        if useIntr {
            let iNm: Str = targetCode == 1 ? "llvm.x86.sse2.pmovmskb.128" : "llvm.wasm.bitmask.v16i8"
            let prevBm: u64 = DriverCapiSimd2.c2(api[11], ct[18], iNm as u64)
            bmIntr = prevBm != 0 ? prevBm : DriverCapiSimd2.c3(api[10], ct[18], iNm as u64, bmTy)
        }
        var acc: u64 = DriverCapiSimd2.c3(api[24], ct[5], 0, 0)
        for k in 0..4 {
            ca[0] = DriverCapiSimd2.c2(api[5], mm64F, k as u64)
            let b64: u64 = useIntr ? DriverCapiSimd2.c4(api[46], ct[19], DriverCapiSimd2.c6(api[57], ct[19], bmTy, bmIntr, ca.rawPtr as u64, 1, em), ct[5], em) : DriverCapiSimd2.c4(api[46], ct[19], DriverCapiSimd2.c4(api[76], ct[19], DriverCapiSimd2.c5(api[45], ct[19], 40, ca[0], z16, em), ct[3], em), ct[5], em)
            let sh: u64 = k == 0 ? b64 : DriverCapiSimd2.c4(api[43], ct[19], b64, DriverCapiSimd2.c3(api[24], ct[5], (k *% 16) as u64, 0), em)
            acc = k == 0 ? sh : DriverCapiSimd2.c4(api[41], ct[19], acc, sh, em)
        }
        let _r: u64 = DriverCapiSimd2.c2(api[55], ct[19], acc)
    }

    private static fun emitCrc32cPortableByte(_ api: Span<u64>, _ ct: Span<u64>, crc: u64, b8: u64) -> u64 {
        let em = "" as u64
        var c: u64 = DriverCapiSimd2.c4(api[42], ct[19], crc, DriverCapiSimd2.c4(api[46], ct[19], b8, ct[4], em), em)
        let c0: u64 = DriverCapiSimd2.c3(api[24], ct[4], 0, 0)
        let c1: u64 = DriverCapiSimd2.c3(api[24], ct[4], 1, 0)
        let poly: u64 = DriverCapiSimd2.c3(api[24], ct[4], 0x82F6_3B78, 0)
        for _ in 0..8 {
            let mask: u64 = DriverCapiSimd2.c4(api[36], ct[19], c0, DriverCapiSimd2.c4(api[40], ct[19], c, c1, em), em)
            c = DriverCapiSimd2.c4(api[42], ct[19], DriverCapiSimd2.c4(api[44], ct[19], c, c1, em), DriverCapiSimd2.c4(api[40], ct[19], poly, mask, em), em)
        }
        c
    }
    private static fun emitCrc32cU8(_ api: Span<u64>, _ ct: Span<u64>, t32: u64, targetCode: u32) {
        let t8: u64 = DriverCapiSimd2.fnTy2(api, ret: ct[4], p0: ct[4], p1: ct[2])
        let f8: u64 = DriverCapiCore.defFn(api, ct, "Bits__crc32cU8", fty: t8, alwaysInline: targetCode <= 1)
        let a0: u64 = DriverCapiSimd2.c2(api[5], f8, 0)
        let a1: u64 = DriverCapiSimd2.c2(api[5], f8, 1)
        if targetCode <= 1 {
            DriverCapiSimd2.addTargetFeatures(api, ct, fnVal: f8, targetCode == 0 ? "+crc" : "+sse4.2", featLen: targetCode == 0 ? 4 : 7)
            let _r: u64 = DriverCapiSimd2.c2(api[55], ct[19], DriverCapiSimd2.callIntr2(api, ct, targetCode == 0 ? "llvm.aarch64.crc32cb" : "llvm.x86.sse42.crc32.32.8", fty: targetCode == 0 ? t32 : t8, a0: a0, a1: targetCode == 0 ? DriverCapiSimd2.c4(api[46], ct[19], a1, ct[4], "" as u64) : a1))
            return
        }
        let _rp: u64 = DriverCapiSimd2.c2(api[55], ct[19], DriverCapiSimd2.emitCrc32cPortableByte(api, ct, crc: a0, b8: a1))
    }
    private static fun emitCrc32cU32(_ api: Span<u64>, _ ct: Span<u64>, t32: u64, targetCode: u32) -> u64 {
        let em = "" as u64
        let f32: u64 = DriverCapiCore.defFn(api, ct, "Bits__crc32cU32", fty: t32, alwaysInline: targetCode <= 1)
        if targetCode <= 1 {
            DriverCapiSimd2.addTargetFeatures(api, ct, fnVal: f32, targetCode == 0 ? "+crc" : "+sse4.2", featLen: targetCode == 0 ? 4 : 7)
            let _r: u64 = DriverCapiSimd2.c2(api[55], ct[19], DriverCapiSimd2.callIntr2(api, ct, targetCode == 0 ? "llvm.aarch64.crc32cw" : "llvm.x86.sse42.crc32.32.32", fty: t32, a0: DriverCapiSimd2.c2(api[5], f32, 0), a1: DriverCapiSimd2.c2(api[5], f32, 1)))
            return f32
        }
        var acc: u64 = DriverCapiSimd2.c2(api[5], f32, 0)
        let v32: u64 = DriverCapiSimd2.c2(api[5], f32, 1)
        for b in 0..4 {
            let sh: u64 = b == 0 ? v32 : DriverCapiSimd2.c4(api[44], ct[19], v32, DriverCapiSimd2.c3(api[24], ct[4], (b *% 8) as u64, 0), em)
            acc = DriverCapiSimd2.emitCrc32cPortableByte(api, ct, crc: acc, b8: DriverCapiSimd2.c4(api[47], ct[19], sh, ct[2], em))
        }
        let _rp: u64 = DriverCapiSimd2.c2(api[55], ct[19], acc)
        f32
    }
    private static fun emitCrc32c(_ api: Span<u64>, _ ct: Span<u64>, targetCode: u32) {
        let em = "" as u64
        let t32: u64 = DriverCapiSimd2.fnTy2(api, ret: ct[4], p0: ct[4], p1: ct[4])
        DriverCapiSimd2.emitCrc32cU8(api, ct, t32: t32, targetCode: targetCode)
        let f32: u64 = DriverCapiSimd2.emitCrc32cU32(api, ct, t32: t32, targetCode: targetCode)
        let t64: u64 = DriverCapiSimd2.fnTy2(api, ret: ct[4], p0: ct[4], p1: ct[5])
        let f64: u64 = DriverCapiCore.defFn(api, ct, "Bits__crc32cU64", fty: t64, alwaysInline: targetCode <= 1)
        let c64: u64 = DriverCapiSimd2.c2(api[5], f64, 0)
        let v64: u64 = DriverCapiSimd2.c2(api[5], f64, 1)
        if targetCode == 0 { DriverCapiSimd2.addTargetFeatures(api, ct, fnVal: f64, "+crc", featLen: 4)
            let _r: u64 = DriverCapiSimd2.c2(api[55], ct[19], DriverCapiSimd2.callIntr2(api, ct, "llvm.aarch64.crc32cx", fty: t64, a0: c64, a1: v64)) }
        else if targetCode == 1 { DriverCapiSimd2.addTargetFeatures(api, ct, fnVal: f64, "+sse4.2", featLen: 7)
            let r64: u64 = DriverCapiSimd2.callIntr2(api, ct, "llvm.x86.sse42.crc32.64.64", fty: DriverCapiSimd2.fnTy2(api, ret: ct[5], p0: ct[5], p1: ct[5]), a0: DriverCapiSimd2.c4(api[46], ct[19], c64, ct[5], em), a1: v64)
            let _r: u64 = DriverCapiSimd2.c2(api[55], ct[19], DriverCapiSimd2.c4(api[47], ct[19], r64, ct[4], em)) }
        else { var ca = Span<u64>(stack: 2)
            ca[0] = c64
            ca[1] = DriverCapiSimd2.c4(api[47], ct[19], v64, ct[4], em)
            ca[0] = DriverCapiSimd2.c6(api[57], ct[19], t32, f32, ca.rawPtr as u64, 2, em)
            ca[1] = DriverCapiSimd2.c4(api[47], ct[19], DriverCapiSimd2.c4(api[44], ct[19], v64, DriverCapiSimd2.c3(api[24], ct[5], 32, 0), em), ct[4], em)
            let _r: u64 = DriverCapiSimd2.c2(api[55], ct[19], DriverCapiSimd2.c6(api[57], ct[19], t32, f32, ca.rawPtr as u64, 2, em)) }
    }

    /// Initializes all `Simd2<u64>`, AES-128-GCM (`aese`/`aesmc`/`pmull`), `Simd4` `sdot`/`udot`, FP16, `clmul64`, `crc32c*`, & `movemask64` helpers into `ct[18]`.
    pub static fun initSimd2AndAes(_ api: Span<u64>, _ ct: Span<u64>, targetCode: u32) {
        DriverCapiSimd2.initSimd2Constructors(api, ct)
        DriverCapiSimd2.initSimd2Mem(api, ct)
        DriverCapiSimd2.initSimd2OpsAndCrypto(api, ct, targetCode: targetCode)
        DriverCapiSimd2.initSimd2ArgonAndShuffles(api, ct, isArm64: targetCode == 0)
        DriverCapiSimd2.initSimd2Sha512(api, ct, isArm64: targetCode == 0)
        DriverCapiSimd2.initSimd16Aes(api, ct, targetCode: targetCode)
        DriverCapiSimd2.initSimd4Dot(api, ct, targetCode: targetCode)
        DriverCapiSimd2.emitFp16AndClmul(api, ct, targetCode: targetCode)
        DriverCapiSimd2.emitCrc32c(api, ct, targetCode: targetCode)
        DriverCapiSimd2.emitSimd16Movemask64(api, ct, targetCode: targetCode)
        DriverCapiSimd3.initSimdAiMatrix(api, ct, targetCode: targetCode)
        DriverCapiNeon.initNeonKernels(api, ct)
    }
}
