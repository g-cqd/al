/// `al` Direct LLVM C-API `Simd2<u64>` & ARMv8.2-A AES-GCM/PMULL Runtime Helpers.
///
/// Emits `<2 x i64>` (`zero`, `splat`, `make`, `load`, `load_u64`, `store`, `store_u64`, `lane`,
/// `add`, `xor`, `bswap`, ARMv8 `pmull`/`pmull_hi`) and `<16 x i8>` AES (`aese`, `aesmc`, `xor`)
/// directly via `libLLVM.dylib` C-API calls with overflow-safe bounds traps on every load/store.
proven mod compiler.driver.al_capi_simd2

use compiler.driver.al_capi_core
use compiler.driver.al_capi_neon

/// `al` `Simd2<u64>` + AES-128-GCM LLVM C-API module initializers.
pub struct DriverCapiSimd2 {
    private static fun c1(_ fnAddr: u64, _ a: u64) -> u64 { DriverCapiCore.c1(fnAddr, a) }
    private static fun c2(_ fnAddr: u64, _ a: u64, _ b: u64) -> u64 { DriverCapiCore.c2(fnAddr, a, b) }
    private static fun c3(_ fnAddr: u64, _ a: u64, _ b: u64, _ c: u64) -> u64 { DriverCapiCore.c3(fnAddr, a, b, c) }
    private static fun c4(_ fnAddr: u64, _ a: u64, _ b: u64, _ c: u64, _ d: u64) -> u64 { DriverCapiCore.c4(fnAddr, a, b, c, d) }
    private static fun c5(_ fnAddr: u64, _ a: u64, _ b: u64, _ c: u64, _ d: u64, _ e: u64) -> u64 { DriverCapiCore.c5(fnAddr, a, b, c, d, e) }
    private static fun c6(_ fnAddr: u64, _ a: u64, _ b: u64, _ c: u64, _ d: u64, _ e: u64, _ f: u64) -> u64 { DriverCapiCore.c6(fnAddr, a, b, c, d, e, f) }

    private static fun addTargetFeatures(_ api: Span<u64>, _ ct: Span<u64>, fnVal: u64, _ feats: Str, featLen: u64) {
        DriverCapiCore.addTargetFeatures(api, ct, fnVal: fnVal, feats, featLen: featLen)
    }

    private static fun defFn(_ api: Span<u64>, _ ct: Span<u64>, _ name: Str, fty: u64) -> u64 {
        DriverCapiCore.defFn(api, ct, name, fty: fty, alwaysInline: false)
    }

    private static fun emitBoundsTrap(_ api: Span<u64>, _ ct: Span<u64>, fnVal: u64, spArg: u64, idxArg: u64, minElems: u64) {
        DriverCapiCore.emitBoundsTrap(api, ct, fnVal: fnVal, spArg: spArg, idxArg: idxArg, minElems: minElems)
    }

    private static fun initSimd2Constructors(_ api: Span<u64>, _ ct: Span<u64>) {
        let em: u64 = ""
        let v2: u64 = ct[28]
        var ps = Span<u64>(stack: 2)
        let _zf: u64 = DriverCapiSimd2.defFn(api, ct, "Simd2__zero", fty: DriverCapiSimd2.c4(api[13], v2, 0, 0, 0))
        let _rz: u64 = DriverCapiSimd2.c2(api[55], ct[19], DriverCapiSimd2.c1(api[25], v2))
        ps[0] = ct[5]
        let spF: u64 = DriverCapiSimd2.defFn(api, ct, "Simd2__splat", fty: DriverCapiSimd2.c4(api[13], v2, ps.rawPtr as u64, 1, 0))
        let sv: u64 = DriverCapiSimd2.c2(api[5], spF, 0)
        var svec: u64 = DriverCapiSimd2.c5(api[74], ct[19], DriverCapiSimd2.c1(api[26], v2), sv, DriverCapiSimd2.c3(api[24], ct[4], 0, 0), em)
        svec = DriverCapiSimd2.c5(api[74], ct[19], svec, sv, DriverCapiSimd2.c3(api[24], ct[4], 1, 0), em)
        let _rsp: u64 = DriverCapiSimd2.c2(api[55], ct[19], svec)
        ps[1] = ct[5]
        let mkF: u64 = DriverCapiSimd2.defFn(api, ct, "Simd2__make", fty: DriverCapiSimd2.c4(api[13], v2, ps.rawPtr as u64, 2, 0))
        var mvec: u64 = DriverCapiSimd2.c5(api[74], ct[19], DriverCapiSimd2.c1(api[26], v2), DriverCapiSimd2.c2(api[5], mkF, 0), DriverCapiSimd2.c3(api[24], ct[4], 0, 0), em)
        mvec = DriverCapiSimd2.c5(api[74], ct[19], mvec, DriverCapiSimd2.c2(api[5], mkF, 1), DriverCapiSimd2.c3(api[24], ct[4], 1, 0), em)
        let _rmk: u64 = DriverCapiSimd2.c2(api[55], ct[19], mvec)
    }

    private static fun initSimd2Mem(_ api: Span<u64>, _ ct: Span<u64>) {
        let em: u64 = ""
        let v2: u64 = ct[28]
        var ps = Span<u64>(stack: 4)
        var ca = Span<u64>(stack: 2)
        // Simd2__load(%al_span, i64) [16 bytes] & Simd2__load_u64(%al_span, i64) [2 u64 elems]
        ps[0] = ct[7]
        ps[1] = ct[5]
        let ldTy: u64 = DriverCapiSimd2.c4(api[13], v2, ps.rawPtr as u64, 2, 0)
        for k in 0..2 {
            let fnV: u64 = DriverCapiSimd2.defFn(api, ct, k == 0 ? "Simd2__load" : "Simd2__load_u64", fty: ldTy)
            let spArg: u64 = DriverCapiSimd2.c2(api[5], fnV, 0)
            let idxArg: u64 = DriverCapiSimd2.c2(api[5], fnV, 1)
            DriverCapiSimd2.emitBoundsTrap(api, ct, fnVal: fnV, spArg: spArg, idxArg: idxArg, minElems: k == 0 ? 16 : 2)
            let bp: u64 = DriverCapiSimd2.c4(api[51], ct[19], spArg, 0, em)
            ca[0] = idxArg
            let gp: u64 = DriverCapiSimd2.c6(api[50], ct[19], k == 0 ? ct[2] : ct[5], bp, ca.rawPtr as u64, 1, em)
            let lv: u64 = DriverCapiSimd2.c4(api[33], ct[19], v2, gp, em)
            let _al: u64 = DriverCapiSimd2.c2(api[68], lv, 1)
            let _rl: u64 = DriverCapiSimd2.c2(api[55], ct[19], lv)
        }
        // Simd2__store(<2 x i64>, %al_span, i64) & Simd2__store_u64(<2 x i64>, %al_span, i64)
        ps[0] = v2
        ps[1] = ct[7]
        ps[2] = ct[5]
        let stTy: u64 = DriverCapiSimd2.c4(api[13], ct[0], ps.rawPtr as u64, 3, 0)
        for k in 0..2 {
            let fnV: u64 = DriverCapiSimd2.defFn(api, ct, k == 0 ? "Simd2__store" : "Simd2__store_u64", fty: stTy)
            let spArg: u64 = DriverCapiSimd2.c2(api[5], fnV, 1)
            let idxArg: u64 = DriverCapiSimd2.c2(api[5], fnV, 2)
            DriverCapiSimd2.emitBoundsTrap(api, ct, fnVal: fnV, spArg: spArg, idxArg: idxArg, minElems: k == 0 ? 16 : 2)
            let bp: u64 = DriverCapiSimd2.c4(api[51], ct[19], spArg, 0, em)
            ca[0] = idxArg
            let gp: u64 = DriverCapiSimd2.c6(api[50], ct[19], k == 0 ? ct[2] : ct[5], bp, ca.rawPtr as u64, 1, em)
            let sv: u64 = DriverCapiSimd2.c3(api[34], ct[19], DriverCapiSimd2.c2(api[5], fnV, 0), gp)
            let _al: u64 = DriverCapiSimd2.c2(api[68], sv, 1)
            let _rs: u64 = DriverCapiSimd2.c1(api[56], ct[19])
        }
    }

    private static fun emitX64PclmulVec(_ api: Span<u64>, _ ct: Span<u64>, v2: u64, va: u64, vb: u64, imm: u64) -> u64 {
        let em: u64 = ""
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
        DriverCapiSimd2.c6(api[57], ct[19], pTy, pIntr, ca.rawPtr as u64, 3, em)
    }

    private static fun initSimd2OpsAndCrypto(_ api: Span<u64>, _ ct: Span<u64>, targetCode: u32) {
        let em: u64 = ""
        let v2: u64 = ct[28]
        let v16: u64 = ct[26]
        var ps = Span<u64>(stack: 4)
        var ca = Span<u64>(stack: 4)
        // Simd2__lane(<2 x i64>, i32) -> i64 (masked `& 1` to prevent LLVM poison on out-of-range lane index, RT-29)
        ps[0] = v2
        ps[1] = ct[4]
        let lnF: u64 = DriverCapiSimd2.defFn(api, ct, "Simd2__lane", fty: DriverCapiSimd2.c4(api[13], ct[5], ps.rawPtr as u64, 2, 0))
        let lnIdx: u64 = DriverCapiSimd2.c4(api[40], ct[19], DriverCapiSimd2.c2(api[5], lnF, 1), DriverCapiSimd2.c3(api[24], ct[4], 1, 0), em)
        let _rln: u64 = DriverCapiSimd2.c2(api[55], ct[19], DriverCapiSimd2.c4(api[75], ct[19], DriverCapiSimd2.c2(api[5], lnF, 0), lnIdx, em))
        // Simd2__add & Simd2__xor (<2 x i64>, <2 x i64>) -> <2 x i64>
        ps[0] = v2
        ps[1] = v2
        let b2Ty: u64 = DriverCapiSimd2.c4(api[13], v2, ps.rawPtr as u64, 2, 0)
        for k in 0..2 {
            let fnV: u64 = DriverCapiSimd2.defFn(api, ct, k == 0 ? "Simd2__add" : "Simd2__xor", fty: b2Ty)
            let _rb: u64 = DriverCapiSimd2.c2(api[55], ct[19], DriverCapiSimd2.c4(api[k == 0 ? 35 : 42], ct[19], DriverCapiSimd2.c2(api[5], fnV, 0), DriverCapiSimd2.c2(api[5], fnV, 1), em))
        }
        // Simd2__bswap(<2 x i64>) -> <2 x i64> via @llvm.bswap.v2i64
        ps[0] = v2
        let u2Ty: u64 = DriverCapiSimd2.c4(api[13], v2, ps.rawPtr as u64, 1, 0)
        let bsI: u64 = DriverCapiSimd2.c3(api[10], ct[18], "llvm.bswap.v2i64" as u64, u2Ty)
        let bsF: u64 = DriverCapiSimd2.defFn(api, ct, "Simd2__bswap", fty: u2Ty)
        ca[0] = DriverCapiSimd2.c2(api[5], bsF, 0)
        let _rbs: u64 = DriverCapiSimd2.c2(api[55], ct[19], DriverCapiSimd2.c6(api[57], ct[19], u2Ty, bsI, ca.rawPtr as u64, 1, em))
        // Simd2__pmull & Simd2__pmull_hi: ARM64 pmull64, x86_64 vpclmulqdq
        if targetCode == 0 {
            ps[0] = ct[5]
            ps[1] = ct[5]
            let pmTy: u64 = DriverCapiSimd2.c4(api[13], v16, ps.rawPtr as u64, 2, 0)
            let pmI: u64 = DriverCapiSimd2.c3(api[10], ct[18], "llvm.aarch64.neon.pmull64" as u64, pmTy)
            for k in 0..2 {
                let fnV: u64 = DriverCapiSimd2.defFn(api, ct, k == 0 ? "Simd2__pmull" : "Simd2__pmull_hi", fty: b2Ty)
                DriverCapiSimd2.addTargetFeatures(api, ct, fnVal: fnV, "+aes", featLen: 4)
                let laneC: u64 = DriverCapiSimd2.c3(api[24], ct[4], k as u64, 0)
                ca[0] = DriverCapiSimd2.c4(api[75], ct[19], DriverCapiSimd2.c2(api[5], fnV, 0), laneC, em)
                ca[1] = DriverCapiSimd2.c4(api[75], ct[19], DriverCapiSimd2.c2(api[5], fnV, 1), laneC, em)
                let raw: u64 = DriverCapiSimd2.c6(api[57], ct[19], pmTy, pmI, ca.rawPtr as u64, 2, em)
                let _rpm: u64 = DriverCapiSimd2.c2(api[55], ct[19], DriverCapiSimd2.c4(api[76], ct[19], raw, v2, em))
            }
        } else if targetCode == 1 {
            for k in 0..2 {
                let fnV: u64 = DriverCapiSimd2.defFn(api, ct, k == 0 ? "Simd2__pmull" : "Simd2__pmull_hi", fty: b2Ty)
                DriverCapiSimd2.addTargetFeatures(api, ct, fnVal: fnV, "+pclmul", featLen: 7)
                let prod: u64 = DriverCapiSimd2.emitX64PclmulVec(api, ct, v2: v2, va: DriverCapiSimd2.c2(api[5], fnV, 0), vb: DriverCapiSimd2.c2(api[5], fnV, 1), imm: k == 0 ? 0 : 17)
                let _rpm: u64 = DriverCapiSimd2.c2(api[55], ct[19], prod)
            }
        }
    }

    private static fun initSimd2Sha512(_ api: Span<u64>, _ ct: Span<u64>, isArm64: bool) {
        if !isArm64 { return }
        let em: u64 = ""
        let v2: u64 = ct[28]
        var ps = Span<u64>(stack: 3)
        var ca = Span<u64>(stack: 3)
        ps[0] = v2
        ps[1] = v2
        let ty2: u64 = DriverCapiSimd2.c4(api[13], v2, ps.rawPtr as u64, 2, 0)
        let su0I: u64 = DriverCapiSimd2.c3(api[10], ct[18], "llvm.aarch64.crypto.sha512su0" as u64, ty2)
        let su0F: u64 = DriverCapiSimd2.defFn(api, ct, "Simd2__sha512su0", fty: ty2)
        DriverCapiSimd2.addTargetFeatures(api, ct, fnVal: su0F, "+sha3", featLen: 5)
        ca[0] = DriverCapiSimd2.c2(api[5], su0F, 0)
        ca[1] = DriverCapiSimd2.c2(api[5], su0F, 1)
        let _r0: u64 = DriverCapiSimd2.c2(api[55], ct[19], DriverCapiSimd2.c6(api[57], ct[19], ty2, su0I, ca.rawPtr as u64, 2, em))
        ps[2] = v2
        let ty3: u64 = DriverCapiSimd2.c4(api[13], v2, ps.rawPtr as u64, 3, 0)
        for k in 0..3 {
            let iName: Str = k == 0 ? "llvm.aarch64.crypto.sha512su1" : (k == 1 ? "llvm.aarch64.crypto.sha512h" : "llvm.aarch64.crypto.sha512h2")
            let fName: Str = k == 0 ? "Simd2__sha512su1" : (k == 1 ? "Simd2__sha512h" : "Simd2__sha512h2")
            let intr: u64 = DriverCapiSimd2.c3(api[10], ct[18], iName as u64, ty3)
            let fnV: u64 = DriverCapiSimd2.defFn(api, ct, fName, fty: ty3)
            DriverCapiSimd2.addTargetFeatures(api, ct, fnVal: fnV, "+sha3", featLen: 5)
            ca[0] = DriverCapiSimd2.c2(api[5], fnV, 0)
            ca[1] = DriverCapiSimd2.c2(api[5], fnV, 1)
            ca[2] = DriverCapiSimd2.c2(api[5], fnV, 2)
            let _rk: u64 = DriverCapiSimd2.c2(api[55], ct[19], DriverCapiSimd2.c6(api[57], ct[19], ty3, intr, ca.rawPtr as u64, 3, em))
        }
    }

    private static fun emitSimd16BitOps(_ api: Span<u64>, _ ct: Span<u64>, b16Ty: u64) {
        let em: u64 = ""
        let xrF: u64 = DriverCapiSimd2.defFn(api, ct, "Simd16__xor", fty: b16Ty)
        let _rx: u64 = DriverCapiSimd2.c2(api[55], ct[19], DriverCapiSimd2.c4(api[42], ct[19], DriverCapiSimd2.c2(api[5], xrF, 0), DriverCapiSimd2.c2(api[5], xrF, 1), em))
        let anF: u64 = DriverCapiSimd2.defFn(api, ct, "Simd16__and", fty: b16Ty)
        let _ra: u64 = DriverCapiSimd2.c2(api[55], ct[19], DriverCapiSimd2.c4(api[40], ct[19], DriverCapiSimd2.c2(api[5], anF, 0), DriverCapiSimd2.c2(api[5], anF, 1), em))
        let orF: u64 = DriverCapiSimd2.defFn(api, ct, "Simd16__or", fty: b16Ty)
        let _ro: u64 = DriverCapiSimd2.c2(api[55], ct[19], DriverCapiSimd2.c4(api[41], ct[19], DriverCapiSimd2.c2(api[5], orF, 0), DriverCapiSimd2.c2(api[5], orF, 1), em))
    }

    private static fun initSimd16Aes(_ api: Span<u64>, _ ct: Span<u64>, isArm64: bool) {
        let em: u64 = ""
        let v16: u64 = ct[26]
        var ps = Span<u64>(stack: 2)
        var ca = Span<u64>(stack: 2)
        ps[0] = v16
        ps[1] = v16
        let b16Ty: u64 = DriverCapiSimd2.c4(api[13], v16, ps.rawPtr as u64, 2, 0)
        DriverCapiSimd2.emitSimd16BitOps(api, ct, b16Ty: b16Ty)
        if !isArm64 { return }
        for k in 0..2 {
            let aeI: u64 = DriverCapiSimd2.c3(api[10], ct[18], (k == 0 ? "llvm.aarch64.crypto.aese" : "llvm.aarch64.crypto.aesd") as u64, b16Ty)
            let aeF: u64 = DriverCapiSimd2.defFn(api, ct, k == 0 ? "Simd16__aese" : "Simd16__aesd", fty: b16Ty)
            DriverCapiSimd2.addTargetFeatures(api, ct, fnVal: aeF, "+aes", featLen: 4)
            ca[0] = DriverCapiSimd2.c2(api[5], aeF, 0)
            ca[1] = DriverCapiSimd2.c2(api[5], aeF, 1)
            let _rae: u64 = DriverCapiSimd2.c2(api[55], ct[19], DriverCapiSimd2.c6(api[57], ct[19], b16Ty, aeI, ca.rawPtr as u64, 2, em))
        }
        let u16Ty: u64 = DriverCapiSimd2.c4(api[13], v16, ps.rawPtr as u64, 1, 0)
        for k in 0..2 {
            let mcI: u64 = DriverCapiSimd2.c3(api[10], ct[18], (k == 0 ? "llvm.aarch64.crypto.aesmc" : "llvm.aarch64.crypto.aesimc") as u64, u16Ty)
            let mcF: u64 = DriverCapiSimd2.defFn(api, ct, k == 0 ? "Simd16__aesmc" : "Simd16__aesimc", fty: u16Ty)
            DriverCapiSimd2.addTargetFeatures(api, ct, fnVal: mcF, "+aes", featLen: 4)
            ca[0] = DriverCapiSimd2.c2(api[5], mcF, 0)
            let _rmc: u64 = DriverCapiSimd2.c2(api[55], ct[19], DriverCapiSimd2.c6(api[57], ct[19], u16Ty, mcI, ca.rawPtr as u64, 1, em))
        }
    }

    private static fun initSimd2ArgonAndShuffles(_ api: Span<u64>, _ ct: Span<u64>) {
        let em: u64 = ""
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
        let em: u64 = ""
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
        var ps = Span<u64>(stack: 2)
        var ca = Span<u64>(stack: 2)
        ps[0] = v8i16
        ps[1] = v8i16
        let pmTy: u64 = DriverCapiSimd2.c4(api[13], v4, ps.rawPtr as u64, 2, 0)
        let intrNm: Str = targetCode == 1 ? "llvm.x86.sse2.pmadd.wd" : "llvm.wasm.dot"
        let prevI: u64 = DriverCapiSimd2.c2(api[11], ct[18], intrNm as u64)
        let dotI: u64 = prevI != 0 ? prevI : DriverCapiSimd2.c3(api[10], ct[18], intrNm as u64, pmTy)
        ca[0] = ea0
        ca[1] = eb0
        let plo: u64 = DriverCapiSimd2.c6(api[57], ct[19], pmTy, dotI, ca.rawPtr as u64, 2, em)
        ca[0] = ea1
        ca[1] = eb1
        let phi: u64 = DriverCapiSimd2.c6(api[57], ct[19], pmTy, dotI, ca.rawPtr as u64, 2, em)
        var sum: u64 = DriverCapiSimd2.c1(api[26], v4)
        if targetCode == 1 {
            ps[0] = v4
            ps[1] = v4
            let phTy: u64 = DriverCapiSimd2.c4(api[13], v4, ps.rawPtr as u64, 2, 0)
            let prevPh: u64 = DriverCapiSimd2.c2(api[11], ct[18], "llvm.x86.ssse3.phadd.d.128" as u64)
            let phI: u64 = prevPh != 0 ? prevPh : DriverCapiSimd2.c3(api[10], ct[18], "llvm.x86.ssse3.phadd.d.128" as u64, phTy)
            ca[0] = plo
            ca[1] = phi
            sum = DriverCapiSimd2.c6(api[57], ct[19], phTy, phI, ca.rawPtr as u64, 2, em)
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
        let em: u64 = ""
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
            } else {
                DriverCapiSimd2.emitX64OrWasmDot(api, ct, fnVal: fnV, targetCode: targetCode, isSigned: k == 0)
            }
        }
    }

    private static fun emitClmul64Body(_ api: Span<u64>, _ ct: Span<u64>, clFn: u64, targetCode: u32) {
        let em: u64 = ""
        let aV: u64 = DriverCapiSimd2.c2(api[5], clFn, 0)
        let bV: u64 = DriverCapiSimd2.c2(api[5], clFn, 1)
        if targetCode == 0 {
            var ps = Span<u64>(stack: 2)
            var ca = Span<u64>(stack: 2)
            DriverCapiSimd2.addTargetFeatures(api, ct, fnVal: clFn, "+aes", featLen: 4)
            ps[0] = ct[5]
            ps[1] = ct[5]
            let pmTy: u64 = DriverCapiSimd2.c4(api[13], ct[26], ps.rawPtr as u64, 2, 0)
            let pmExisting: u64 = DriverCapiSimd2.c2(api[11], ct[18], "llvm.aarch64.neon.pmull64" as u64)
            let pmI: u64 = pmExisting != 0 ? pmExisting : DriverCapiSimd2.c3(api[10], ct[18], "llvm.aarch64.neon.pmull64" as u64, pmTy)
            ca[0] = aV
            ca[1] = bV
            let raw: u64 = DriverCapiSimd2.c6(api[57], ct[19], pmTy, pmI, ca.rawPtr as u64, 2, em)
            let v2r: u64 = DriverCapiSimd2.c4(api[76], ct[19], raw, ct[28], em)
            let _rcl: u64 = DriverCapiSimd2.c2(api[55], ct[19], DriverCapiSimd2.c4(api[75], ct[19], v2r, DriverCapiSimd2.c3(api[24], ct[4], 0, 0), em))
            return
        }
        if targetCode == 1 {
            // x86_64 hardware `vpclmulqdq $0, %xmm1, %xmm0, %xmm0` (1-cycle carry-less multiply!).
            DriverCapiSimd2.addTargetFeatures(api, ct, fnVal: clFn, "+pclmul", featLen: 7)
            let v2: u64 = ct[28]
            let z2: u64 = DriverCapiSimd2.c1(api[25], v2)
            let c0: u64 = DriverCapiSimd2.c3(api[24], ct[4], 0, 0)
            let va: u64 = DriverCapiSimd2.c5(api[74], ct[19], z2, aV, c0, em)
            let vb: u64 = DriverCapiSimd2.c5(api[74], ct[19], z2, bV, c0, em)
            let prod: u64 = DriverCapiSimd2.emitX64PclmulVec(api, ct, v2: v2, va: va, vb: vb, imm: 0)
            let _rclx: u64 = DriverCapiSimd2.c2(api[55], ct[19], DriverCapiSimd2.c4(api[75], ct[19], prod, c0, em))
            return
        }
        // WASM32 / portable: O(log 64) 6-step Kogge-Stone prefix-XOR fast path when `b == ~0` (12 ops vs 256 for simdjson!).
        let allOnes: u64 = DriverCapiSimd2.c3(api[24], ct[5], 0xFFFF_FFFF_FFFF_FFFF, 0)
        let isPrefix: u64 = DriverCapiSimd2.c5(api[45], ct[19], 32, bV, allOnes, em)
        let bbPx: u64 = DriverCapiSimd2.c3(api[4], ct[17], clFn, "px" as u64)
        let bbGn: u64 = DriverCapiSimd2.c3(api[4], ct[17], clFn, "gn" as u64)
        let _br: u64 = DriverCapiSimd2.c4(api[54], ct[19], isPrefix, bbPx, bbGn)
        let _p1: u64 = DriverCapiSimd2.c2(api[3], ct[19], bbPx)
        var x: u64 = aV
        x = DriverCapiSimd2.c4(api[42], ct[19], x, DriverCapiSimd2.c4(api[43], ct[19], x, DriverCapiSimd2.c3(api[24], ct[5], 1, 0), em), em)
        x = DriverCapiSimd2.c4(api[42], ct[19], x, DriverCapiSimd2.c4(api[43], ct[19], x, DriverCapiSimd2.c3(api[24], ct[5], 2, 0), em), em)
        x = DriverCapiSimd2.c4(api[42], ct[19], x, DriverCapiSimd2.c4(api[43], ct[19], x, DriverCapiSimd2.c3(api[24], ct[5], 4, 0), em), em)
        x = DriverCapiSimd2.c4(api[42], ct[19], x, DriverCapiSimd2.c4(api[43], ct[19], x, DriverCapiSimd2.c3(api[24], ct[5], 8, 0), em), em)
        x = DriverCapiSimd2.c4(api[42], ct[19], x, DriverCapiSimd2.c4(api[43], ct[19], x, DriverCapiSimd2.c3(api[24], ct[5], 16, 0), em), em)
        x = DriverCapiSimd2.c4(api[42], ct[19], x, DriverCapiSimd2.c4(api[43], ct[19], x, DriverCapiSimd2.c3(api[24], ct[5], 32, 0), em), em)
        let _rpx: u64 = DriverCapiSimd2.c2(api[55], ct[19], x)
        let _p2: u64 = DriverCapiSimd2.c2(api[3], ct[19], bbGn)
        var acc: u64 = DriverCapiSimd2.c3(api[24], ct[5], 0, 0)
        let c1: u64 = DriverCapiSimd2.c3(api[24], ct[5], 1, 0)
        let c0: u64 = DriverCapiSimd2.c3(api[24], ct[5], 0, 0)
        for bit in 0..64 {
            let sh: u64 = DriverCapiSimd2.c3(api[24], ct[5], bit as u64, 0)
            let bBit: u64 = DriverCapiSimd2.c4(api[40], ct[19], DriverCapiSimd2.c4(api[44], ct[19], bV, sh, em), c1, em)
            let mask: u64 = DriverCapiSimd2.c4(api[36], ct[19], c0, bBit, em)
            acc = DriverCapiSimd2.c4(api[42], ct[19], acc, DriverCapiSimd2.c4(api[40], ct[19], DriverCapiSimd2.c4(api[43], ct[19], aV, sh, em), mask, em), em)
        }
        let _rcl2: u64 = DriverCapiSimd2.c2(api[55], ct[19], acc)
    }

    private static fun emitFp16AndClmul(_ api: Span<u64>, _ ct: Span<u64>, targetCode: u32) {
        let em: u64 = ""
        var ps = Span<u64>(stack: 4)
        var ca = Span<u64>(stack: 4)
        ps[0] = ct[5]
        ps[1] = ct[5]
        let clTy: u64 = DriverCapiSimd2.c4(api[13], ct[5], ps.rawPtr as u64, 2, 0)
        let clFn: u64 = DriverCapiSimd2.defFn(api, ct, "Bits__clmul64", fty: clTy)
        DriverCapiSimd2.emitClmul64Body(api, ct, clFn: clFn, targetCode: targetCode)
        // Math__f32ToBits(float) -> i32, Math__bitsToF32(i32) -> float, Math__f64ToBits(double) -> i64, Math__bitsToF64(i64) -> double
        ps[0] = ct[24]
        let f32B: u64 = DriverCapiSimd2.defFn(api, ct, "Math__f32ToBits", fty: DriverCapiSimd2.c4(api[13], ct[4], ps.rawPtr as u64, 1, 0))
        let _r32b: u64 = DriverCapiSimd2.c2(api[55], ct[19], DriverCapiSimd2.c4(api[76], ct[19], DriverCapiSimd2.c2(api[5], f32B, 0), ct[4], em))
        ps[0] = ct[4]
        let bF32: u64 = DriverCapiSimd2.defFn(api, ct, "Math__bitsToF32", fty: DriverCapiSimd2.c4(api[13], ct[24], ps.rawPtr as u64, 1, 0))
        let _rbf32: u64 = DriverCapiSimd2.c2(api[55], ct[19], DriverCapiSimd2.c4(api[76], ct[19], DriverCapiSimd2.c2(api[5], bF32, 0), ct[24], em))
        ps[0] = ct[25]
        let f64B: u64 = DriverCapiSimd2.defFn(api, ct, "Math__f64ToBits", fty: DriverCapiSimd2.c4(api[13], ct[5], ps.rawPtr as u64, 1, 0))
        let _r64b: u64 = DriverCapiSimd2.c2(api[55], ct[19], DriverCapiSimd2.c4(api[76], ct[19], DriverCapiSimd2.c2(api[5], f64B, 0), ct[5], em))
        ps[0] = ct[5]
        let bF64: u64 = DriverCapiSimd2.defFn(api, ct, "Math__bitsToF64", fty: DriverCapiSimd2.c4(api[13], ct[25], ps.rawPtr as u64, 1, 0))
        let _rbf64: u64 = DriverCapiSimd2.c2(api[55], ct[19], DriverCapiSimd2.c4(api[76], ct[19], DriverCapiSimd2.c2(api[5], bF64, 0), ct[25], em))
        if api.count < 121 || api[120] == 0 { return }
        let hTy: u64 = DriverCapiSimd2.c1(api[120], ct[17])
        ps[0] = ct[3]
        let f16To32: u64 = DriverCapiSimd2.defFn(api, ct, "Math__f16BitsToF32", fty: DriverCapiSimd2.c4(api[13], ct[24], ps.rawPtr as u64, 1, 0))
        let hVal: u64 = DriverCapiSimd2.c4(api[76], ct[19], DriverCapiSimd2.c2(api[5], f16To32, 0), hTy, em)
        let _r16: u64 = DriverCapiSimd2.c2(api[55], ct[19], DriverCapiSimd2.c4(api[84], ct[19], hVal, ct[24], em))
        ps[0] = ct[24]
        let f32To16: u64 = DriverCapiSimd2.defFn(api, ct, "Math__f32ToF16Bits", fty: DriverCapiSimd2.c4(api[13], ct[3], ps.rawPtr as u64, 1, 0))
        let trVal: u64 = DriverCapiSimd2.c4(api[85], ct[19], DriverCapiSimd2.c2(api[5], f32To16, 0), hTy, em)
        let _r32: u64 = DriverCapiSimd2.c2(api[55], ct[19], DriverCapiSimd2.c4(api[76], ct[19], trVal, ct[3], em))
        if ct.count < 33 || ct[32] == 0 { return }
        let v4h: u64 = DriverCapiSimd2.c2(api[73], hTy, 4)
        ps[0] = ct[7]
        ps[1] = ct[5]
        let ldF: u64 = DriverCapiSimd2.defFn(api, ct, "Simd4F32__loadF16", fty: DriverCapiSimd2.c4(api[13], ct[32], ps.rawPtr as u64, 2, 0))
        let baseP: u64 = DriverCapiSimd2.c4(api[51], ct[19], DriverCapiSimd2.c2(api[5], ldF, 0), 0, em)
        ca[0] = DriverCapiSimd2.c2(api[5], ldF, 1)
        let gp: u64 = DriverCapiSimd2.c6(api[50], ct[19], ct[2], baseP, ca.rawPtr as u64, 1, em)
        let ldH: u64 = DriverCapiSimd2.c4(api[33], ct[19], v4h, gp, em)
        let _al: u64 = DriverCapiSimd2.c2(api[68], ldH, 2)
        let _rl: u64 = DriverCapiSimd2.c2(api[55], ct[19], DriverCapiSimd2.c4(api[84], ct[19], ldH, ct[32], em))
    }

    private static fun emitSimd16Movemask64(_ api: Span<u64>, _ ct: Span<u64>, targetCode: u32) {
        let em: u64 = ""
        let v16: u64 = ct[26]
        var ps = Span<u64>(stack: 4)
        var ca = Span<u64>(stack: 1)
        for i in 0..4 { ps[i] = v16 }
        let mm64F: u64 = DriverCapiSimd2.defFn(api, ct, "Simd16__movemask64", fty: DriverCapiSimd2.c4(api[13], ct[5], ps.rawPtr as u64, 4, 0))
        let z16: u64 = DriverCapiSimd2.c1(api[25], v16)
        let bmTy: u64 = targetCode == 2 ? DriverCapiSimd2.c4(api[13], ct[4], ps.rawPtr as u64, 1, 0) : 0
        var bmIntr: u64 = 0
        if targetCode == 2 {
            let prevBm: u64 = DriverCapiSimd2.c2(api[11], ct[18], "llvm.wasm.bitmask.v16i8" as u64)
            bmIntr = prevBm != 0 ? prevBm : DriverCapiSimd2.c3(api[10], ct[18], "llvm.wasm.bitmask.v16i8" as u64, bmTy)
        }
        var acc: u64 = DriverCapiSimd2.c3(api[24], ct[5], 0, 0)
        for k in 0..4 {
            let vk: u64 = DriverCapiSimd2.c2(api[5], mm64F, k as u64)
            ca[0] = vk
            let b64: u64 = targetCode == 2
                ? DriverCapiSimd2.c4(api[46], ct[19], DriverCapiSimd2.c6(api[57], ct[19], bmTy, bmIntr, ca.rawPtr as u64, 1, em), ct[5], em)
                : DriverCapiSimd2.c4(api[46], ct[19], DriverCapiSimd2.c4(api[76], ct[19], DriverCapiSimd2.c5(api[45], ct[19], 40, vk, z16, em), ct[3], em), ct[5], em)
            let sh: u64 = k == 0 ? b64 : DriverCapiSimd2.c4(api[43], ct[19], b64, DriverCapiSimd2.c3(api[24], ct[5], (k *% 16) as u64, 0), em)
            acc = k == 0 ? sh : DriverCapiSimd2.c4(api[41], ct[19], acc, sh, em)
        }
        let _r: u64 = DriverCapiSimd2.c2(api[55], ct[19], acc)
    }

    /// Initializes all `Simd2<u64>`, AES-128-GCM (`aese`/`aesmc`/`pmull`), `Simd4` `sdot`/`udot`, FP16, `clmul64` & `movemask64` helpers into `ct[18]`.
    pub static fun initSimd2AndAes(_ api: Span<u64>, _ ct: Span<u64>, targetCode: u32) {
        let isArm64: bool = targetCode == 0
        DriverCapiSimd2.initSimd2Constructors(api, ct)
        DriverCapiSimd2.initSimd2Mem(api, ct)
        DriverCapiSimd2.initSimd2OpsAndCrypto(api, ct, targetCode: targetCode)
        DriverCapiSimd2.initSimd2ArgonAndShuffles(api, ct)
        DriverCapiSimd2.initSimd2Sha512(api, ct, isArm64: isArm64)
        DriverCapiSimd2.initSimd16Aes(api, ct, isArm64: isArm64)
        DriverCapiSimd2.initSimd4Dot(api, ct, targetCode: targetCode)
        DriverCapiSimd2.emitFp16AndClmul(api, ct, targetCode: targetCode)
        DriverCapiSimd2.emitSimd16Movemask64(api, ct, targetCode: targetCode)
        DriverCapiNeon.initNeonKernels(api, ct)
    }
}
