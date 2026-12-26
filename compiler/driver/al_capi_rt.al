/// 100% `al` Zero-Text `libLLVM.dylib` C-API Table, Runtime Helpers & Test Runner.
mod compiler.driver.al_capi_rt

use compiler.driver.al_capi_rt_buf
use compiler.driver.al_capi_rt_core
use compiler.driver.al_capi_simd
use compiler.driver.al_capi_simd2
use compiler.driver.al_fs

/// `al` LLVM C-API symbol loader, module type/runtime initializer, and test-main emitter.
pub struct DriverCapiRt {
    pub static fun loadApi(_ lib: Str, api: inout Span<u64>) -> bool { DriverCapiRtCore.loadApi(lib, &api) }
    pub static fun attachFnAttrs(_ api: Span<u64>, _ ct: Span<u64>, fnVal: u64, flags: u32, retId: u32, pLim: usize, w3: u64, w4: u64, w5: u64) { DriverCapiRtCore.attachFnAttrs(api, ct, fnVal: fnVal, flags: flags, retId: retId, pLim: pLim, w3: w3, w4: w4, w5: w5) }

    private static fun initCallTrampolines(_ api: Span<u64>, _ ct: Span<u64>) {
        let empty: u64 = ""
        var wps = Span<u64>(stack: 10)
        var tps = Span<u64>(stack: 10)
        var cargs = Span<u64>(stack: 10)
        var nm = Span<u8>(stack: 24)
        let _cp: usize = DriverFS.copyStr("UnsafeRawBuffer__call0", &nm, at: 0)
        for ar in 0..8 {
            nm[21] = (48 +% ar) as u8
            wps[0] = ct[6]
            for j in 0..ar {
                wps[j +% 1] = ct[5]
                tps[j] = ct[5]
            }
            let wty: u64 = DriverCapiRtCore.c4(api[13], ct[5], wps.rawPtr as u64, (ar +% 1) as u64, 0)
            let tty: u64 = DriverCapiRtCore.c4(api[13], ct[5], ar > 0 ? tps.rawPtr as u64 : 0, ar as u64, 0)
            let wf: u64 = DriverCapiRtCore.defineInternalFn(api, ct, nm.ptr, fty: wty)
            for j in 0..ar { cargs[j] = DriverCapiRtCore.c2(api[5], wf, (j +% 1) as u64) }
            let rv: u64 = DriverCapiRtCore.c6(api[57], ct[19], tty, DriverCapiRtCore.c2(api[5], wf, 0), ar > 0 ? cargs.rawPtr as u64 : 0, ar as u64, empty)
            let _ret: u64 = DriverCapiRtCore.c2(api[55], ct[19], rv)
        }
    }

    private static fun emitPortableCtSelect(_ api: Span<u64>, _ ct: Span<u64>, sf: u64, wty: u64, isByte: bool) {
        let em: u64 = ""
        let c0: u64 = DriverCapiRtCore.c3(api[24], wty, 0, 0)
        let aW: u64 = isByte ? DriverCapiRtCore.c4(api[46], ct[19], DriverCapiRtCore.c2(api[5], sf, 1), wty, em) : DriverCapiRtCore.c2(api[5], sf, 1)
        let bW: u64 = isByte ? DriverCapiRtCore.c4(api[46], ct[19], DriverCapiRtCore.c2(api[5], sf, 2), wty, em) : DriverCapiRtCore.c2(api[5], sf, 2)
        let msk: u64 = DriverCapiRtCore.c4(api[36], ct[19], c0, DriverCapiRtCore.c4(api[46], ct[19], DriverCapiRtCore.c2(api[5], sf, 0), wty, em), em)
        let resW: u64 = DriverCapiRtCore.c4(api[42], ct[19], bW, DriverCapiRtCore.c4(api[40], ct[19], DriverCapiRtCore.c4(api[42], ct[19], aW, bW, em), msk, em), em)
        let _rw: u64 = DriverCapiRtCore.c2(api[55], ct[19], isByte ? DriverCapiRtCore.c4(api[47], ct[19], resW, ct[2], em) : resW)
    }

    private static fun initConstantTimeSelects(_ api: Span<u64>, _ ct: Span<u64>, targetCode: u32) {
        let em: u64 = ""
        var ps = Span<u64>(stack: 4)
        var ca = Span<u64>(stack: 4)
        for k in 0..3 {
            let ty: u64 = k == 0 ? ct[2] : (k == 1 ? ct[4] : ct[5])
            let wty: u64 = k == 2 ? ct[5] : ct[4]
            let nm: Str = k == 0 ? "ConstantTime__select_u8" : (k == 1 ? "ConstantTime__select_u32" : "ConstantTime__select_u64")
            ps[0] = ct[1]
            ps[1] = ty
            ps[2] = ty
            let sf: u64 = DriverCapiRtCore.defineInternalFn(api, ct, nm, fty: DriverCapiRtCore.c4(api[13], ty, ps.rawPtr as u64, 3, 0))
            if targetCode >= 2 { DriverCapiRt.emitPortableCtSelect(api, ct, sf: sf, wty: wty, isByte: k == 0)
                continue }
            ca[0] = DriverCapiRtCore.c4(api[46], ct[19], DriverCapiRtCore.c2(api[5], sf, 0), wty, em)
            ca[1] = k == 0 ? DriverCapiRtCore.c4(api[46], ct[19], DriverCapiRtCore.c2(api[5], sf, 1), wty, em) : DriverCapiRtCore.c2(api[5], sf, 1)
            ca[2] = k == 0 ? DriverCapiRtCore.c4(api[46], ct[19], DriverCapiRtCore.c2(api[5], sf, 2), wty, em) : DriverCapiRtCore.c2(api[5], sf, 2)
            ps[0] = wty
            ps[1] = wty
            ps[2] = wty
            let aTy: u64 = DriverCapiRtCore.c4(api[13], wty, ps.rawPtr as u64, 3, 0)
            let asmS: Str = targetCode == 1 ? "test $1, $1\nmov $3, $0\ncmovne $2, $0" : "cmp $1, #0\ncsel $0, $2, $3, ne"
            let selW: u64 = DriverCapiRtCore.c6(api[57], ct[19], aTy, DriverCapiRtCore.c5(api[90], aTy, asmS as u64, "=&r,r,r,r,~{cc}" as u64, 1, 0), ca.rawPtr as u64, 3, em)
            let _rs: u64 = DriverCapiRtCore.c2(api[55], ct[19], k == 0 ? DriverCapiRtCore.c4(api[47], ct[19], selW, ct[2], em) : selW)
        }
    }

    private static fun initConstantTimeBarrier(_ api: Span<u64>, _ ct: Span<u64>, targetCode: u32) {
        let em: u64 = ""
        var ps = Span<u64>(stack: 2)
        var ca = Span<u64>(stack: 2)
        ps[0] = ct[4]
        let bTy: u64 = DriverCapiRtCore.c4(api[13], ct[4], ps.rawPtr as u64, 1, 0)
        let bf: u64 = DriverCapiRtCore.defineInternalFn(api, ct, "ConstantTime__barrier", fty: bTy)
        if targetCode == 2 { let _rbw: u64 = DriverCapiRtCore.c2(api[55], ct[19], DriverCapiRtCore.c2(api[5], bf, 0)) } else {
            ca[0] = DriverCapiRtCore.c2(api[5], bf, 0)
            let _rb: u64 = DriverCapiRtCore.c2(api[55], ct[19], DriverCapiRtCore.c6(api[57], ct[19], bTy, DriverCapiRtCore.c5(api[90], bTy, em, "=r,0,~{memory}" as u64, 1, 0), ca.rawPtr as u64, 1, em))
        }
        let vTy: u64 = DriverCapiRtCore.c4(api[13], ct[0], 0, 0, 0)
        let _sbf: u64 = DriverCapiRtCore.defineInternalFn(api, ct, "ConstantTime__specBarrier", fty: vTy)
        if targetCode != 2 { let _sbc: u64 = DriverCapiRtCore.c6(api[57], ct[19], vTy, DriverCapiRtCore.c5(api[90], vTy, (targetCode == 1 ? "lfence" : (targetCode == 3 ? "fence iorw, iorw" : ".inst 0xd50330ff")) as u64, "~{memory}" as u64, 1, 0), 0, 0, em) }
        let _sbr: u64 = DriverCapiRtCore.c1(api[56], ct[19])
    }

    private static fun emitDitHelperPair(_ api: Span<u64>, _ ct: Span<u64>, targetCode: u32, _ beginNm: Str, _ endNm: Str) {
        let em: u64 = ""
        var ps = Span<u64>(stack: 2)
        var ca = Span<u64>(stack: 2)
        let tsEnTy: u64 = DriverCapiRtCore.c4(api[13], ct[5], 0, 0, 0)
        ps[0] = ct[5]
        let tsRsTy: u64 = DriverCapiRtCore.c4(api[13], ct[0], ps.rawPtr as u64, 1, 0)
        let vTy: u64 = DriverCapiRtCore.c4(api[13], ct[0], 0, 0, 0)
        let useInlineDit: bool = targetCode == 0 && Target.os != .linux
        let _bt: u64 = DriverCapiRtCore.defineInternalFn(api, ct, beginNm, fty: tsEnTy)
        if useInlineDit {
            let ditEnAsm: u64 = DriverCapiRtCore.c5(api[90], tsEnTy, "mrs $0, s3_3_c4_c2_5\n.inst 0xd503415f" as u64, "=r,~{memory}" as u64, 1, 0)
            let _r0: u64 = DriverCapiRtCore.c2(api[55], ct[19], DriverCapiRtCore.c6(api[57], ct[19], tsEnTy, ditEnAsm, 0, 0, em))
            let etf: u64 = DriverCapiRtCore.defineInternalFn(api, ct, endNm, fty: tsRsTy)
            let ditRsAsm: u64 = DriverCapiRtCore.c5(api[90], tsRsTy, "csdb\nmsr s3_3_c4_c2_5, $0" as u64, "r,~{memory}" as u64, 1, 0)
            ca[0] = DriverCapiRtCore.c2(api[5], etf, 0)
            let _rs: u64 = DriverCapiRtCore.c6(api[57], ct[19], tsRsTy, ditRsAsm, ca.rawPtr as u64, 1, em)
            let _r1: u64 = DriverCapiRtCore.c1(api[56], ct[19])
            return
        }
        let _r0: u64 = DriverCapiRtCore.c2(api[55], ct[19], DriverCapiRtCore.c3(api[24], ct[5], 0, 0))
        let _etf: u64 = DriverCapiRtCore.defineInternalFn(api, ct, endNm, fty: tsRsTy)
        if targetCode <= 1 {
            let bAsm: Str = targetCode == 0 ? "csdb" : "lfence"
            let _b: u64 = DriverCapiRtCore.c6(api[57], ct[19], vTy, DriverCapiRtCore.c5(api[90], vTy, bAsm as u64, "~{memory}" as u64, 1, 0), 0, 0, em)
        }
        let _r1: u64 = DriverCapiRtCore.c1(api[56], ct[19])
    }

    private static fun initConstantTime(_ api: Span<u64>, _ ct: Span<u64>, targetCode: u32) {
        let em: u64 = ""
        var ps = Span<u64>(stack: 4)
        var ca = Span<u64>(stack: 4)
        DriverCapiRt.initConstantTimeBarrier(api, ct, targetCode: targetCode)
        DriverCapiRt.initConstantTimeSelects(api, ct, targetCode: targetCode)
        let tsEnTy: u64 = DriverCapiRtCore.c4(api[13], ct[5], 0, 0, 0)
        let ditAsm: u64 = DriverCapiRtCore.c5(api[90], tsEnTy, "mrs $0, s3_3_c4_c2_5" as u64, "=r" as u64, 1, 0)
        DriverCapiRt.emitDitHelperPair(api, ct, targetCode: targetCode, "ConstantTime__beginTimingSafe", "ConstantTime__endTimingSafe")
        let _dt: u64 = DriverCapiRtCore.defineInternalFn(api, ct, "ConstantTime__isDITEnabled", fty: DriverCapiRtCore.c4(api[13], ct[1], 0, 0, 0))
        if targetCode == 0 {
            let dr: u64 = DriverCapiRtCore.c6(api[57], ct[19], tsEnTy, ditAsm, 0, 0, em)
            let dm: u64 = DriverCapiRtCore.c4(api[40], ct[19], dr, DriverCapiRtCore.c3(api[24], ct[5], 16_777_216, 0), em)
            let _r2: u64 = DriverCapiRtCore.c2(api[55], ct[19], DriverCapiRtCore.c5(api[45], ct[19], 33, dm, DriverCapiRtCore.c3(api[24], ct[5], 0, 0), em))
        } else { let _r2f: u64 = DriverCapiRtCore.c2(api[55], ct[19], DriverCapiRtCore.c3(api[24], ct[1], 0, 0)) }
        ps[0] = ct[7]
        ps[1] = ct[5]
        let wf: u64 = DriverCapiRtCore.defineInternalFn(api, ct, "ConstantTime__wipe_bytes", fty: DriverCapiRtCore.c4(api[13], ct[0], ps.rawPtr as u64, 2, 0))
        let sp: u64 = DriverCapiRtCore.c2(api[5], wf, 0)
        let wp: u64 = DriverCapiRtCore.c4(api[51], ct[19], sp, 0, em)
        let wc: u64 = DriverCapiRtCore.c4(api[51], ct[19], sp, 1, em)
        let wBytes: u64 = DriverCapiRtCore.c4(api[37], ct[19], wc, DriverCapiRtCore.c2(api[5], wf, 1), em)
        // Use explicit volatile byte-store loop + compiler memory barrier (never eliminated by LLVM -O3 DSE)
        let msCall: u64 = DriverCapiRtCore.c5(api[60], ct[19], wp, DriverCapiRtCore.c3(api[24], ct[2], 0, 0), wBytes, 1)
        let _msVol: u64 = DriverCapiRtCore.c2(api[95], msCall, 1)
        if targetCode != 2 {
            ps[0] = ct[6]
            let wBarTy: u64 = DriverCapiRtCore.c4(api[13], ct[0], ps.rawPtr as u64, 1, 0)
            ca[0] = wp
            let _wb: u64 = DriverCapiRtCore.c6(api[57], ct[19], wBarTy, DriverCapiRtCore.c5(api[90], wBarTy, em, "r,~{memory}" as u64, 1, 0), ca.rawPtr as u64, 1, em)
        }
        let _r3: u64 = DriverCapiRtCore.c1(api[56], ct[19])
        ps[0] = ct[7]
        ps[1] = ct[5]
        let w1f: u64 = DriverCapiRtCore.defineInternalFn(api, ct, "ConstantTime__wipe", fty: DriverCapiRtCore.c4(api[13], ct[0], ps.rawPtr as u64, 1, 0))
        ca[0] = DriverCapiRtCore.c2(api[5], w1f, 0)
        ca[1] = DriverCapiRtCore.c3(api[24], ct[5], 1, 0)
        let _w1c: u64 = DriverCapiRtCore.c6(api[57], ct[19], DriverCapiRtCore.c4(api[13], ct[0], ps.rawPtr as u64, 2, 0), wf, ca.rawPtr as u64, 2, em)
        let _r4: u64 = DriverCapiRtCore.c1(api[56], ct[19])
        let _nf: u64 = DriverCapiRtCore.defineInternalFn(api, ct, "__al_noop_fn", fty: DriverCapiRtCore.c4(api[13], ct[0], 0, 0, 0))
        let _r5: u64 = DriverCapiRtCore.c1(api[56], ct[19])
    }

    private static fun initSimd16ScanOps(_ api: Span<u64>, _ ct: Span<u64>, targetCode: u32) {
        let em: u64 = ""
        var ps = Span<u64>(stack: 4)
        var ca = Span<u64>(stack: 4)
        let v16: u64 = ct[26]
        // UnsafeRawBuffer__loadSIMD16(i64, i64) -> <16 x i8> (unaligned 16-byte SIMD load at byte offset)
        ps[0] = ct[5]
        ps[1] = ct[5]
        let rbLdFn: u64 = DriverCapiRtCore.defineInternalFn(api, ct, "UnsafeRawBuffer__loadSIMD16", fty: DriverCapiRtCore.c4(api[13], v16, ps.rawPtr as u64, 2, 0))
        let rbPtr: u64 = DriverCapiRtCore.c4(api[49], ct[19], DriverCapiRtCore.c2(api[5], rbLdFn, 0), ct[6], em)
        ca[0] = DriverCapiRtCore.c2(api[5], rbLdFn, 1)
        let rbGep: u64 = DriverCapiRtCore.c6(api[50], ct[19], ct[2], rbPtr, ca.rawPtr as u64, 1, em)
        let rbLdV: u64 = DriverCapiRtCore.c4(api[33], ct[19], v16, rbGep, em)
        let _rbal: u64 = DriverCapiRtCore.c2(api[68], rbLdV, 1)
        let _rbret: u64 = DriverCapiRtCore.c2(api[55], ct[19], rbLdV)
        // Simd16__movemask(<16 x i8>) -> i32 (`vpmovmskb` on x86_64, `i8x16.bitmask` on wasm32, portable on arm64/riscv64)
        ps[0] = v16
        let mmTy: u64 = DriverCapiRtCore.c4(api[13], ct[4], ps.rawPtr as u64, 1, 0)
        let mmFn: u64 = DriverCapiRtCore.defineInternalFn(api, ct, "Simd16__movemask", fty: mmTy)
        if targetCode == 1 || targetCode == 2 {
            ca[0] = DriverCapiRtCore.c2(api[5], mmFn, 0)
            let iNm: Str = targetCode == 1 ? "llvm.x86.sse2.pmovmskb.128" : "llvm.wasm.bitmask.v16i8"
            let _rmw: u64 = DriverCapiRtCore.c2(api[55], ct[19], DriverCapiRtCore.c6(api[57], ct[19], mmTy, DriverCapiRt.getOrDeclareFn(api, ct, iNm, fty: mmTy), ca.rawPtr as u64, 1, em))
        } else {
            let mmBits: u64 = DriverCapiRtCore.c4(api[76], ct[19], DriverCapiRtCore.c5(api[45], ct[19], 40, DriverCapiRtCore.c2(api[5], mmFn, 0), DriverCapiRtCore.c1(api[25], v16), em), ct[3], em)
            let _rmm: u64 = DriverCapiRtCore.c2(api[55], ct[19], DriverCapiRtCore.c4(api[46], ct[19], mmBits, ct[4], em))
        }
        // Simd16__min(<16 x i8>, <16 x i8>) -> <16 x i8> (unsigned lane-wise min)
        ps[0] = v16
        ps[1] = v16
        let mnFn: u64 = DriverCapiRtCore.defineInternalFn(api, ct, "Simd16__min", fty: DriverCapiRtCore.c4(api[13], v16, ps.rawPtr as u64, 2, 0))
        let mnA: u64 = DriverCapiRtCore.c2(api[5], mnFn, 0)
        let mnB: u64 = DriverCapiRtCore.c2(api[5], mnFn, 1)
        let _rmn: u64 = DriverCapiRtCore.c2(api[55], ct[19], DriverCapiRtCore.c5(api[61], ct[19], DriverCapiRtCore.c5(api[45], ct[19], 36, mnA, mnB, em), mnA, mnB, em))
    }

    private static fun emitOneBitCount(_ api: Span<u64>, _ ct: Span<u64>, ity: u64, _ inNm: Str, _ fnNm: Str, withBool: bool) {
        var ps = Span<u64>(stack: 2)
        var ca = Span<u64>(stack: 2)
        ps[0] = ity
        ps[1] = ct[1]
        let inTy: u64 = DriverCapiRtCore.c4(api[13], ity, ps.rawPtr as u64, withBool ? 2 : 1, 0)
        let iFn: u64 = DriverCapiRtCore.c3(api[10], ct[18], inNm as u64, inTy)
        let wFn: u64 = DriverCapiRtCore.defineInternalFn(api, ct, fnNm, fty: DriverCapiRtCore.c4(api[13], ity, ps.rawPtr as u64, 1, 0))
        ca[0] = DriverCapiRtCore.c2(api[5], wFn, 0)
        ca[1] = DriverCapiRtCore.c3(api[24], ct[1], 0, 0)
        let _r: u64 = DriverCapiRtCore.c2(api[55], ct[19], DriverCapiRtCore.c6(api[57], ct[19], inTy, iFn, ca.rawPtr as u64, withBool ? 2 : 1, "" as u64))
    }

    private static fun initBitsIntrinsics(_ api: Span<u64>, _ ct: Span<u64>) {
        DriverCapiRt.emitOnePair(api, ct, "llvm.cttz.i32", "Bits__trailingZeros32", "llvm.cttz.i64", "Bits__trailingZeros64", isInt: true, withBool: true)
        DriverCapiRt.emitOnePair(api, ct, "llvm.ctlz.i32", "Bits__leadingZeros32", "llvm.ctlz.i64", "Bits__leadingZeros64", isInt: true, withBool: true)
        DriverCapiRt.emitOnePair(api, ct, "llvm.ctpop.i32", "Bits__popcount32", "llvm.ctpop.i64", "Bits__popcount64", isInt: true, withBool: false)
        DriverCapiRt.emitOnePair(api, ct, "llvm.bswap.i32", "Bits__byteSwap32", "llvm.bswap.i64", "Bits__byteSwap64", isInt: true, withBool: false)
        DriverCapiRt.emitOneTernary(api, ct, ty: ct[4], "llvm.fshl.i32", "Bits__rotateLeft32", dupFirst: true)
        DriverCapiRt.emitOneTernary(api, ct, ty: ct[5], "llvm.fshl.i64", "Bits__rotateLeft64", dupFirst: true)
        DriverCapiRt.emitOneTernary(api, ct, ty: ct[4], "llvm.fshr.i32", "Bits__rotateRight32", dupFirst: true)
        DriverCapiRt.emitOneTernary(api, ct, ty: ct[5], "llvm.fshr.i64", "Bits__rotateRight64", dupFirst: true)
    }

    private static fun emitOneTernary(_ api: Span<u64>, _ ct: Span<u64>, ty: u64, _ intrName: Str, _ fnName: Str, dupFirst: bool) {
        var ps = Span<u64>(stack: 3)
        var ca = Span<u64>(stack: 3)
        ps[0] = ty
        ps[1] = ty
        ps[2] = ty
        let fnTy: u64 = DriverCapiRtCore.c4(api[13], ty, ps.rawPtr as u64, 3, 0)
        let intrFn: u64 = DriverCapiRtCore.c3(api[10], ct[18], intrName as u64, fnTy)
        let wrapFn: u64 = DriverCapiRtCore.defineInternalFn(api, ct, fnName, fty: dupFirst ? DriverCapiRtCore.c4(api[13], ty, ps.rawPtr as u64, 2, 0) : fnTy)
        ca[0] = DriverCapiRtCore.c2(api[5], wrapFn, 0)
        ca[1] = dupFirst ? ca[0] : DriverCapiRtCore.c2(api[5], wrapFn, 1)
        ca[2] = DriverCapiRtCore.c2(api[5], wrapFn, dupFirst ? 1 : 2)
        let _r: u64 = DriverCapiRtCore.c2(api[55], ct[19], DriverCapiRtCore.c6(api[57], ct[19], fnTy, intrFn, ca.rawPtr as u64, 3, "" as u64))
    }

    private static fun emitOnePair(_ api: Span<u64>, _ ct: Span<u64>, _ loIn: Str, _ loFn: Str, _ hiIn: Str, _ hiFn: Str, isInt: bool, withBool: bool) {
        DriverCapiRt.emitOneBitCount(api, ct, ity: isInt ? ct[4] : ct[24], loIn, loFn, withBool: withBool)
        DriverCapiRt.emitOneBitCount(api, ct, ity: isInt ? ct[5] : ct[25], hiIn, hiFn, withBool: withBool)
    }

    private static fun initMathIntrinsics(_ api: Span<u64>, _ ct: Span<u64>) {
        DriverCapiRt.emitOnePair(api, ct, "llvm.sqrt.f32", "Math__sqrt32", "llvm.sqrt.f64", "Math__sqrt64", isInt: false, withBool: false)
        DriverCapiRt.emitOnePair(api, ct, "llvm.floor.f32", "Math__floor32", "llvm.floor.f64", "Math__floor64", isInt: false, withBool: false)
        DriverCapiRt.emitOnePair(api, ct, "llvm.ceil.f32", "Math__ceil32", "llvm.ceil.f64", "Math__ceil64", isInt: false, withBool: false)
        DriverCapiRt.emitOnePair(api, ct, "llvm.trunc.f32", "Math__trunc32", "llvm.trunc.f64", "Math__trunc64", isInt: false, withBool: false)
        DriverCapiRt.emitOnePair(api, ct, "llvm.roundeven.f32", "Math__round32", "llvm.roundeven.f64", "Math__round64", isInt: false, withBool: false)
        DriverCapiRt.emitOnePair(api, ct, "llvm.fabs.f32", "Math__abs32", "llvm.fabs.f64", "Math__abs64", isInt: false, withBool: false)
        DriverCapiRt.emitOneTernary(api, ct, ty: ct[24], "llvm.fma.f32", "Math__fma32", dupFirst: false)
        DriverCapiRt.emitOneTernary(api, ct, ty: ct[25], "llvm.fma.f64", "Math__fma64", dupFirst: false)
    }

    private static fun initSimd16AndBits(_ api: Span<u64>, _ ct: Span<u64>, targetCode: u32) {
        let em: u64 = ""
        var ps = Span<u64>(stack: 4)
        var ca = Span<u64>(stack: 4)
        let v16: u64 = ct[26]
        let trapTy: u64 = DriverCapiRtCore.c4(api[13], ct[0], 0, 0, 0)
        let trapFn: u64 = DriverCapiRtCore.c2(api[11], ct[18], "llvm.trap" as u64)
        DriverCapiRt.initBitsIntrinsics(api, ct)
        DriverCapiRt.initMathIntrinsics(api, ct)
        // Simd16__splat(i8) -> <16 x i8>
        ps[0] = ct[2]
        let spFn: u64 = DriverCapiRtCore.defineInternalFn(api, ct, "Simd16__splat", fty: DriverCapiRtCore.c4(api[13], v16, ps.rawPtr as u64, 1, 0))
        var vec: u64 = DriverCapiRtCore.c1(api[26], v16)
        let sv: u64 = DriverCapiRtCore.c2(api[5], spFn, 0)
        for i in 0..16 { vec = DriverCapiRtCore.c5(api[74], ct[19], vec, sv, DriverCapiRtCore.c3(api[24], ct[4], i as u64, 0), em) }
        let _rsp: u64 = DriverCapiRtCore.c2(api[55], ct[19], vec)
        // Simd16__load(%al_span, i64) -> <16 x i8> with overflow-safe bounds check (`idx <= count && count - idx >= 16`) (RT-27 HIGH-3)
        ps[0] = ct[7]
        ps[1] = ct[5]
        let ldFn: u64 = DriverCapiRtCore.defineInternalFn(api, ct, "Simd16__load", fty: DriverCapiRtCore.c4(api[13], v16, ps.rawPtr as u64, 2, 0))
        let spArg: u64 = DriverCapiRtCore.c2(api[5], ldFn, 0)
        let idxArg: u64 = DriverCapiRtCore.c2(api[5], ldFn, 1)
        let cntVal: u64 = DriverCapiRtCore.c4(api[51], ct[19], spArg, 1, em)
        let inRng: u64 = DriverCapiRtCore.c5(api[45], ct[19], 37, idxArg, cntVal, em)
        let rem: u64 = DriverCapiRtCore.c4(api[36], ct[19], cntVal, idxArg, em)
        let has16: u64 = DriverCapiRtCore.c5(api[45], ct[19], 35, rem, DriverCapiRtCore.c3(api[24], ct[5], 16, 0), em)
        DriverCapiRtBuf.emitTrapGuard(api, ct, fnVal: ldFn, condVal: DriverCapiRtCore.c4(api[40], ct[19], inRng, has16, em), trapTy: trapTy, trapFn: trapFn)
        let baseP: u64 = DriverCapiRtCore.c4(api[51], ct[19], spArg, 0, em)
        ca[0] = idxArg
        let gepP: u64 = DriverCapiRtCore.c6(api[50], ct[19], ct[2], baseP, ca.rawPtr as u64, 1, em)
        let ldV: u64 = DriverCapiRtCore.c4(api[33], ct[19], v16, gepP, em)
        let _al: u64 = DriverCapiRtCore.c2(api[68], ldV, 1)
        let _rld: u64 = DriverCapiRtCore.c2(api[55], ct[19], ldV)
        DriverCapiRt.initSimd16ScanOps(api, ct, targetCode: targetCode)
        // Simd16__eq_mask(<16 x i8>, <16 x i8>) -> <16 x i8>
        ps[0] = v16
        ps[1] = v16
        let eqFn: u64 = DriverCapiRtCore.defineInternalFn(api, ct, "Simd16__eq_mask", fty: DriverCapiRtCore.c4(api[13], v16, ps.rawPtr as u64, 2, 0))
        let _req: u64 = DriverCapiRtCore.c2(api[55], ct[19], DriverCapiRtCore.c4(api[67], ct[19], DriverCapiRtCore.c5(api[45], ct[19], 32, DriverCapiRtCore.c2(api[5], eqFn, 0), DriverCapiRtCore.c2(api[5], eqFn, 1), em), v16, em))
        for k in 0..2 {
            let fnV: u64 = DriverCapiRtCore.defineInternalFn(api, ct, k == 0 ? "Simd16__any_nonzero" : "Simd16__all_zero", fty: DriverCapiRtCore.c4(api[13], ct[1], ps.rawPtr as u64, 1, 0))
            let _ra: u64 = DriverCapiRtCore.c2(api[55], ct[19], DriverCapiRtCore.c5(api[45], ct[19], k == 0 ? 33 : 32, DriverCapiRtCore.c4(api[76], ct[19], DriverCapiRtCore.c2(api[5], fnV, 0), ct[23], em), DriverCapiRtCore.c3(api[24], ct[23], 0, 0), em))
        }
    }

    private static fun getOrDeclareFn(_ api: Span<u64>, _ ct: Span<u64>, _ name: Str, fty: u64) -> u64 {
        let ex: u64 = DriverCapiRtCore.c2(api[11], ct[18], name as u64)
        ex != 0 ? ex : DriverCapiRtCore.c3(api[10], ct[18], name as u64, fty)
    }

    private static fun initTrapHelpers(_ api: Span<u64>, _ ct: Span<u64>) {
        let em: u64 = ""
        var ps = Span<u64>(stack: 4)
        var ca = Span<u64>(stack: 4)
        let fTy: u64 = DriverCapiRtCore.c4(api[13], ct[4], 0, 0, 0)
        let _tf: u64 = DriverCapiRtCore.defineInternalFn(api, ct, "__al_trap_fork", fty: fTy)
        let _rf: u64 = DriverCapiRtCore.c2(api[55], ct[19], DriverCapiRtCore.c6(api[57], ct[19], fTy, DriverCapiRt.getOrDeclareFn(api, ct, "fork", fty: fTy), 0, 0, em))
        ps[0] = ct[4]
        let eTy: u64 = DriverCapiRtCore.c4(api[13], ct[0], ps.rawPtr as u64, 1, 0)
        let _te: u64 = DriverCapiRtCore.defineInternalFn(api, ct, "__al_trap_exit", fty: DriverCapiRtCore.c4(api[13], ct[0], 0, 0, 0))
        ca[0] = DriverCapiRtCore.c3(api[24], ct[4], 0, 0)
        let _ce: u64 = DriverCapiRtCore.c6(api[57], ct[19], eTy, DriverCapiRt.getOrDeclareFn(api, ct, "_exit", fty: eTy), ca.rawPtr as u64, 1, em)
        let _re: u64 = DriverCapiRtCore.c1(api[56], ct[19])
        ps[1] = ct[6]
        ps[2] = ct[4]
        let wTy: u64 = DriverCapiRtCore.c4(api[13], ct[4], ps.rawPtr as u64, 3, 0)
        let wf: u64 = DriverCapiRtCore.defineInternalFn(api, ct, "__al_trap_wait", fty: DriverCapiRtCore.c4(api[13], ct[1], ps.rawPtr as u64, 1, 0))
        let slot: u64 = DriverCapiRtCore.c3(api[31], ct[19], ct[4], em)
        DriverCapiRtCore.emitLifetimeCall(api, ct, isEnd: false, ptrVal: slot)
        let _st0: u64 = DriverCapiRtCore.c3(api[34], ct[19], DriverCapiRtCore.c3(api[24], ct[4], 0, 0), slot)
        ca[0] = DriverCapiRtCore.c2(api[5], wf, 0)
        ca[1] = slot
        ca[2] = DriverCapiRtCore.c3(api[24], ct[4], 0, 0)
        let _cw: u64 = DriverCapiRtCore.c6(api[57], ct[19], wTy, DriverCapiRt.getOrDeclareFn(api, ct, "waitpid", fty: wTy), ca.rawPtr as u64, 3, em)
        let stVal: u64 = DriverCapiRtCore.c4(api[33], ct[19], ct[4], slot, em)
        DriverCapiRtCore.emitLifetimeCall(api, ct, isEnd: true, ptrVal: slot)
        let sigBits: u64 = DriverCapiRtCore.c4(api[40], ct[19], stVal, DriverCapiRtCore.c3(api[24], ct[4], 127, 0), em)
        let _rw: u64 = DriverCapiRtCore.c2(api[55], ct[19], DriverCapiRtCore.c5(api[45], ct[19], 33, sigBits, DriverCapiRtCore.c3(api[24], ct[4], 0, 0), em))
        let flG: u64 = DriverCapiRtCore.c3(api[27], ct[18], ct[4], "__al_fail_line" as u64)
        let _fll: u64 = DriverCapiRtCore.c2(api[6], flG, 8)
        let _fli: u64 = DriverCapiRtCore.c2(api[28], flG, DriverCapiRtCore.c3(api[24], ct[4], 0, 0))
        ps[0] = ct[6]
        let pfTy: u64 = DriverCapiRtCore.c4(api[13], ct[4], ps.rawPtr as u64, 1, 1)
        ps[0] = ct[4]
        let efFn: u64 = DriverCapiRtCore.defineInternalFn(api, ct, "__al_expect_fail", fty: DriverCapiRtCore.c4(api[13], ct[0], ps.rawPtr as u64, 1, 0))
        let lnArg: u64 = DriverCapiRtCore.c2(api[5], efFn, 0)
        let _sfl: u64 = DriverCapiRtCore.c3(api[34], ct[19], lnArg, flG)
        ca[0] = DriverCapiRtCore.makeConstStrGlobal(api, ct, ".al_ef", "  [expect failed at line %d]\n", length: 29)
        ca[1] = lnArg
        let _ep: u64 = DriverCapiRtCore.c6(api[57], ct[19], pfTy, DriverCapiRt.getOrDeclareFn(api, ct, "printf", fty: pfTy), ca.rawPtr as u64, 2, em)
        let _er: u64 = DriverCapiRtCore.c1(api[56], ct[19])
        // __al_skip_reason + alTestSkip(_ reason: Str) -> void: honest [SKIP] runtime marker (`t747`, zero overhead when unused)
        let skG: u64 = DriverCapiRtCore.c3(api[27], ct[18], ct[6], "__al_skip_reason" as u64)
        let _skl: u64 = DriverCapiRtCore.c2(api[6], skG, 8)
        let _ski: u64 = DriverCapiRtCore.c2(api[28], skG, DriverCapiRtCore.c1(api[25], ct[6]))
        ps[0] = ct[6]
        let skFn: u64 = DriverCapiRtCore.defineInternalFn(api, ct, "alTestSkip", fty: DriverCapiRtCore.c4(api[13], ct[0], ps.rawPtr as u64, 1, 0))
        let _ssk: u64 = DriverCapiRtCore.c3(api[34], ct[19], DriverCapiRtCore.c2(api[5], skFn, 0), skG)
        let _sr2: u64 = DriverCapiRtCore.c1(api[56], ct[19])
    }
    private static fun initUbsanTrap(_ api: Span<u64>, ct: inout Span<u64>, isWasm: bool) {
        let em: u64 = ""
        var ps = Span<u64>(stack: 3)
        ps[0] = ct[4]
        ct[58] = DriverCapiRtCore.c4(api[13], ct[0], ps.rawPtr as u64, 1, 0)
        ct[57] = DriverCapiRtCore.defineInternalFn(api, ct, "__al_ubsan_trap", fty: ct[58])
        if !isWasm {
            var ca = Span<u64>(stack: 3)
            ps[0] = ct[4]
            ps[1] = ct[6]
            ps[2] = ct[5]
            let wTy: u64 = DriverCapiRtCore.c4(api[13], ct[5], ps.rawPtr as u64, 3, 0)
            let kArg: u64 = DriverCapiRtCore.c2(api[5], ct[57], 0)
            let m1: u64 = DriverCapiRtCore.makeConstStrGlobal(api, ct, ".al_u1", "ubsan: shift-out-of-bounds\n", length: 27)
            let m2: u64 = DriverCapiRtCore.makeConstStrGlobal(api, ct, ".al_u2", "ubsan: signed-div-overflow\n", length: 27)
            let m3: u64 = DriverCapiRtCore.makeConstStrGlobal(api, ct, ".al_u3", "ubsan: null-pointer-access\n", length: 27)
            let is1: u64 = DriverCapiRtCore.c5(api[45], ct[19], 32, kArg, DriverCapiRtCore.c3(api[24], ct[4], 1, 0), em)
            let is2: u64 = DriverCapiRtCore.c5(api[45], ct[19], 32, kArg, DriverCapiRtCore.c3(api[24], ct[4], 2, 0), em)
            ca[0] = DriverCapiRtCore.c3(api[24], ct[4], 2, 0)
            ca[1] = DriverCapiRtCore.c5(api[61], ct[19], is1, m1, DriverCapiRtCore.c5(api[61], ct[19], is2, m2, m3, em), em)
            ca[2] = DriverCapiRtCore.c3(api[24], ct[5], 27, 0)
            let _uw: u64 = DriverCapiRtCore.c6(api[57], ct[19], wTy, DriverCapiRt.getOrDeclareFn(api, ct, "write", fty: wTy), ca.rawPtr as u64, 3, em)
        }
        let tTy: u64 = DriverCapiRtCore.c4(api[13], ct[0], 0, 0, 0)
        let _tc: u64 = DriverCapiRtCore.c6(api[57], ct[19], tTy, DriverCapiRt.getOrDeclareFn(api, ct, "llvm.trap", fty: tTy), 0, 0, em)
        let _ur: u64 = DriverCapiRtCore.c1(api[72], ct[19])
    }
    private static fun isI686Mode(_ shardMode: u32) -> bool { ((shardMode >> 4) & 3) == 3 && (shardMode & 512) == 0 }
    private static fun ctTargetCode(_ shardMode: u32) -> u32 { DriverCapiRt.isI686Mode(shardMode) ? 1 : ((((shardMode >> 4) & 3) == 0 && Target.arch == .x86_64) ? 1 : ((shardMode >> 4) & 3)) }
    /// Initializes all LLVM types, globals, and internal runtime helper functions in `modVal`.
    pub static fun initModule(_ api: Span<u64>, ctx: u64, modVal: u64, shardMode: u32, ct: inout Span<u64>) {
        let rawTgt: u32 = (shardMode >> 4) & 3
        if ct.count >= 44 { ct[43] = rawTgt == 2 ? 1 : 0 }
        if ct.count >= 60 { ct[59] = (shardMode & 512) != 0 ? 1 : 0 }
        DriverCapiRtCore.initBaseTypes(api, ctx: ctx, modVal: modVal, shardMode: shardMode & 3, &ct)
        DriverCapiRtBuf.initRawBufCore(api, ct)
        DriverCapiRtBuf.initRawBufExt(api, ct, splitDmp: (shardMode & 128) != 0)
        DriverCapiRtBuf.initHeapBuf(api, ct, demoteAtomics: (shardMode & 64) != 0, is32: rawTgt == 2 || DriverCapiRt.isI686Mode(shardMode))
        DriverCapiRt.initCallTrampolines(api, ct)
        let ctTgt: u32 = DriverCapiRt.ctTargetCode(shardMode)
        DriverCapiRt.initConstantTime(api, ct, targetCode: ctTgt)
        DriverCapiRt.initSimd16AndBits(api, ct, targetCode: ctTgt)
        DriverCapiSimd.initSimd4(api, ct, targetCode: ctTgt)
        DriverCapiSimd2.initSimd2AndAes(api, ct, targetCode: ctTgt)
        if rawTgt != 2 { DriverCapiRt.initTrapHelpers(api, ct) }
        if ct.count >= 59 {
            ct[56] = (shardMode & 256) != 0 ? 1 : 0
            if ct[56] != 0 { DriverCapiRt.initUbsanTrap(api, &ct, isWasm: rawTgt == 2) }
        }
    }
    /// Writes `__al_test_<id>\0` (`isTitle == false`) or `__al_test_title_<id>\0` (`isTitle == true`) into `out[0...]`.
    pub static fun formatTestSym(testId: u32, isTitle: bool, out: inout Span<u8>) {
        let pfx: usize = DriverFS.copyStr(isTitle ? "__al_test_title_" : "__al_test_", &out, at: 0) -% 1
        var rev = Span<u8>(stack: 16)
        var v: u32 = testId
        var n: usize = 0
        if v == 0 {
            rev[0] = 48
            n = 1
        }
        for v > 0 && n < 12 limit 12 {
            let q: u32 = v / 10
            rev[n] = (48 +% (v -% q *% 10)) as u8
            v = q
            n +%= 1
        }
        for i in 0..n { out[pfx +% i] = rev[n -% 1 -% i] }
        out[pfx +% n] = 0
    }
    /// Writes `__al_test_<id>\0` into `out[0...]`.
    pub static fun formatTestName(testId: u32, out: inout Span<u8>) { DriverCapiRt.formatTestSym(testId: testId, isTitle: false, &out) }

    /// Emits optional `AL_PCT_SEED` pre-test schedule perturbation (`t620`, zero overhead when unset).
    private static fun emitPctHook(_ api: Span<u64>, _ ct: Span<u64>, mFn: u64, syTy: u64, _ empty: u64) {
        var ps = Span<u64>(stack: 1)
        ps[0] = ct[6]
        let geTy: u64 = DriverCapiRtCore.c4(api[13], ct[6], ps.rawPtr as u64, 1, 0)
        ps[0] = DriverCapiRtCore.makeConstStrGlobal(api, ct, ".al_pct", "AL_PCT_SEED", length: 11)
        let envP: u64 = DriverCapiRtCore.c6(api[57], ct[19], geTy, DriverCapiRt.getOrDeclareFn(api, ct, "getenv", fty: geTy), ps.rawPtr as u64, 1, empty)
        let bbY: u64 = DriverCapiRtCore.c3(api[4], ct[17], mFn, "pct_y" as u64)
        let bbR: u64 = DriverCapiRtCore.c3(api[4], ct[17], mFn, "run_t" as u64)
        let _br: u64 = DriverCapiRtCore.c4(api[54], ct[19], DriverCapiRtCore.c5(api[45], ct[19], 33, envP, DriverCapiRtCore.c1(api[25], ct[6]), empty), bbY, bbR)
        let _p1: u64 = DriverCapiRtCore.c2(api[3], ct[19], bbY)
        let _y: u64 = DriverCapiRtCore.c6(api[57], ct[19], syTy, DriverCapiRt.getOrDeclareFn(api, ct, "sched_yield", fty: syTy), 0, 0, empty)
        let _jb: u64 = DriverCapiRtCore.c2(api[53], ct[19], bbR)
        let _p2: u64 = DriverCapiRtCore.c2(api[3], ct[19], bbR)
    }

    private static fun lookupTestTitle(_ api: Span<u64>, _ ct: Span<u64>, testId: u32, _ fallback: Span<u8>) -> u64 {
        if api.count >= 122 && api[121] != 0 {
            var gname = Span<u8>(stack: 32)
            DriverCapiRt.formatTestSym(testId: testId, isTitle: true, &gname)
            let tg: u64 = DriverCapiRtCore.c2(api[121], ct[18], gname.rawPtr as u64)
            if tg != 0 { return tg }
        }
        DriverCapiRtCore.makeConstStrGlobal(api, ct, ".al_tn", fallback.ptr, length: DriverFS.strLength(fallback.ptr) as u64)
    }

    /// Emits a synthetic test runner (`entryName` = `"main"` or `"__al_jit_entry"`) with `AL_TEST_FILTER` title matching (`t732`)
    /// and honest `[PASS] / [SKIP] / [FAIL]` + `AL_TEST_STRICT_TARGETS` accounting (`t747`).
    pub static fun emitTestMain(_ api: Span<u64>, _ ct: Span<u64>, totalTests: u32, _ entryName: Str) {
        if DriverCapiRtCore.c2(api[11], ct[18], entryName as u64) != 0 { return }
        let em: u64 = ""
        var ps = Span<u64>(stack: 4)
        var refs = Span<u64>(stack: 8)
        var fmts = Span<u64>(stack: 6)
        var slots = Span<u64>(stack: 3)
        ps[0] = ct[6]
        refs[0] = DriverCapiRtCore.c4(api[13], ct[4], ps.rawPtr as u64, 1, 1)
        refs[1] = DriverCapiRt.getOrDeclareFn(api, ct, "printf", fty: refs[0])
        ps[1] = ct[6]
        refs[2] = DriverCapiRtCore.c4(api[13], ct[6], ps.rawPtr as u64, 2, 0)
        refs[3] = DriverCapiRt.getOrDeclareFn(api, ct, "strstr", fty: refs[2])
        let geTy: u64 = DriverCapiRtCore.c4(api[13], ct[6], ps.rawPtr as u64, 1, 0)
        let geFn: u64 = DriverCapiRt.getOrDeclareFn(api, ct, "getenv", fty: geTy)
        let syTy: u64 = DriverCapiRtCore.c4(api[13], ct[4], 0, 0, 0)
        let mFn: u64 = DriverCapiRtCore.c3(api[10], ct[18], entryName as u64, syTy)
        let _p: u64 = DriverCapiRtCore.c2(api[3], ct[19], DriverCapiRtCore.c3(api[4], ct[17], mFn, "entry" as u64))
        let z0: u64 = DriverCapiRtCore.c3(api[24], ct[4], 0, 0)
        for s in 0..3 {
            slots[s] = DriverCapiRtCore.c3(api[31], ct[19], ct[4], em)
            let _zs: u64 = DriverCapiRtCore.c3(api[34], ct[19], z0, slots[s])
        }
        DriverCapiRt.emitPctHook(api, ct, mFn: mFn, syTy: syTy, em)
        ps[0] = DriverCapiRtCore.makeConstStrGlobal(api, ct, ".al_flt", "AL_TEST_FILTER", length: 14)
        refs[4] = DriverCapiRtCore.c6(api[57], ct[19], geTy, geFn, ps.rawPtr as u64, 1, em)
        refs[5] = DriverCapiRtCore.c5(api[45], ct[19], 33, refs[4], DriverCapiRtCore.c1(api[25], ct[6]), em)
        let hasG: bool = api.count >= 122 && api[121] != 0
        refs[6] = hasG ? DriverCapiRtCore.c2(api[121], ct[18], "__al_fail_line" as u64) : 0
        refs[7] = hasG ? DriverCapiRtCore.c2(api[121], ct[18], "__al_skip_reason" as u64) : 0
        fmts[0] = DriverCapiRtCore.makeConstStrGlobal(api, ct, ".al_tp", "[PASS] test #%d \"%s\"\n", length: 21)
        fmts[1] = DriverCapiRtCore.makeConstStrGlobal(api, ct, ".al_tf", "[FAIL] test #%d \"%s\"\n", length: 21)
        fmts[2] = DriverCapiRtCore.makeConstStrGlobal(api, ct, ".al_tfl", "[FAIL] test #%d \"%s\" (line %d)\n", length: 31)
        fmts[3] = DriverCapiRtCore.makeConstStrGlobal(api, ct, ".al_ts", "al test: %d/%d\n", length: 15)
        fmts[4] = DriverCapiRtCore.makeConstStrGlobal(api, ct, ".al_tk", "[SKIP] test #%d \"%s\" (target: %s)\n", length: 34)
        fmts[5] = DriverCapiRtCore.makeConstStrGlobal(api, ct, ".al_tsk", "al test: %d/%d (%d skipped)\n", length: 28)
        var tname = Span<u8>(stack: 32)
        for t in 0..(totalTests as usize) {
            DriverCapiRt.formatTestName(testId: t as u32, &tname)
            let tfn: u64 = DriverCapiRtCore.c2(api[11], ct[18], tname.rawPtr as u64)
            if tfn != 0 { DriverCapiRtBuf.emitOneTestRun(api, ct, mFn: mFn, t: t, tfn: tfn, titlePtr: DriverCapiRt.lookupTestTitle(api, ct, testId: t as u32, tname), refs, fmts, slots) }
        }
        DriverCapiRtBuf.emitTestSummaryAndRet(api, ct, geTy: geTy, geFn: geFn, refs, fmts, slots)
    }
}
