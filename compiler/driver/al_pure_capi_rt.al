/// 100% Pure-`al` Zero-Text `libLLVM.dylib` C-API Table, Runtime Helpers & Test Runner (SH24).
///
/// Loads all 64 `LLVM*` C-API symbols once via `dlsym` into `api: Span<u64>`, builds the
/// module types (`%al_span`, `%al_obj`, `%LlvmTy`, `%LlvmOp`, `%LlvmVal`), defines internal
/// `UnsafeRawBuffer__*` / `HeapBuf__*` helpers, and builds the synthetic `@main` test runner directly
/// via `LLVMBuild*` — ZERO `.ll` text, ZERO C headers, ZERO Swift.
mod compiler.driver.al_pure_capi_rt

use compiler.driver.al_pure_capi_rt_buf
use compiler.driver.al_pure_capi_rt_core

use compiler.driver.al_pure_capi_simd
use compiler.driver.al_pure_capi_simd2
use compiler.driver.al_pure_fs

native fun dlsym(_ handle: Str, _ symbol: Str) -> Str

/// Pure-`al` LLVM C-API symbol loader, module type/runtime initializer, and test-main emitter.
pub struct PureCapiRt {
    pub static fun loadApi(_ lib: Str, api: inout Span<u64>) -> bool { PureCapiRtCore.loadApi(lib, &api) }
    pub static fun attachFnAttrs(_ api: Span<u64>, _ ct: Span<u64>, fnVal: u64, flags: u32, retId: u32, pLim: usize, w3: u64, w4: u64) { PureCapiRtCore.attachFnAttrs(api, ct, fnVal: fnVal, flags: flags, retId: retId, pLim: pLim, w3: w3, w4: w4) }

    private static fun initCallTrampolines(_ api: Span<u64>, _ ct: Span<u64>) {
        let empty: u64 = unsafe { UnsafeRawBuffer.pointerToU64("") }
        var wps = Span<u64>(stack: 10)
        var tps = Span<u64>(stack: 10)
        var cargs = Span<u64>(stack: 10)
        var nm = Span<u8>(stack: 24)
        let _cp: usize = PureFS.copyStr("UnsafeRawBuffer__call0", &nm, at: 0)
        for ar in 0..8 {
            nm[21] = (48 +% ar) as u8
            wps[0] = ct[6]
            for j in 0..ar {
                wps[j +% 1] = ct[5]
                tps[j] = ct[5]
            }
            let wty: u64 = PureCapiRtCore.c4(api[13], ct[5], unsafe { UnsafeRawBuffer.pointerToU64(wps.ptr) }, (ar +% 1) as u64, 0)
            let tty: u64 = PureCapiRtCore.c4(api[13], ct[5], ar > 0 ? unsafe { UnsafeRawBuffer.pointerToU64(tps.ptr) } : 0, ar as u64, 0)
            let wf: u64 = PureCapiRtCore.defineInternalFn(api, ct, nm.ptr, fty: wty)
            for j in 0..ar {
                cargs[j] = PureCapiRtCore.c2(api[5], wf, (j +% 1) as u64)
            }
            let rv: u64 = PureCapiRtCore.c6(api[57], ct[19], tty, PureCapiRtCore.c2(api[5], wf, 0), ar > 0 ? unsafe { UnsafeRawBuffer.pointerToU64(cargs.ptr) } : 0, ar as u64, empty)
            let _ret: u64 = PureCapiRtCore.c2(api[55], ct[19], rv)
        }
    }

    private static fun initConstantTimeSelects(_ api: Span<u64>, _ ct: Span<u64>, targetCode: u32) {
        let em: u64 = unsafe { UnsafeRawBuffer.pointerToU64("") }
        var ps = Span<u64>(stack: 4)
        var ca = Span<u64>(stack: 4)
        for k in 0..3 {
            let ty: u64 = k == 0 ? ct[2] : (k == 1 ? ct[4] : ct[5])
            let wty: u64 = k == 2 ? ct[5] : ct[4]
            let nm: Str = k == 0 ? "ConstantTime__select_u8" : (k == 1 ? "ConstantTime__select_u32" : "ConstantTime__select_u64")
            ps[0] = ct[1]
            ps[1] = ty
            ps[2] = ty
            let sf: u64 = PureCapiRtCore.defineInternalFn(api, ct, nm, fty: PureCapiRtCore.c4(api[13], ty, unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 3, 0))
            if targetCode == 2 {
                // WASM: branchless `select` instruction (no inline asm in WebAssembly MVP)
                let _rw: u64 = PureCapiRtCore.c2(api[55], ct[19], PureCapiRtCore.c5(api[61], ct[19], PureCapiRtCore.c2(api[5], sf, 0), PureCapiRtCore.c2(api[5], sf, 1), PureCapiRtCore.c2(api[5], sf, 2), em))
                continue
            }
            let cw: u64 = PureCapiRtCore.c4(api[46], ct[19], PureCapiRtCore.c2(api[5], sf, 0), wty, em)
            let av: u64 = k == 0 ? PureCapiRtCore.c4(api[46], ct[19], PureCapiRtCore.c2(api[5], sf, 1), wty, em) : PureCapiRtCore.c2(api[5], sf, 1)
            let bv: u64 = k == 0 ? PureCapiRtCore.c4(api[46], ct[19], PureCapiRtCore.c2(api[5], sf, 2), wty, em) : PureCapiRtCore.c2(api[5], sf, 2)
            ps[0] = wty
            ps[1] = wty
            ps[2] = wty
            let aTy: u64 = PureCapiRtCore.c4(api[13], wty, unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 3, 0)
            let asmS: Str = targetCode == 1 ? "test $1, $1\nmov $3, $0\ncmovne $2, $0" : "cmp $1, #0\ncsel $0, $2, $3, ne"
            let cselAsm: u64 = PureCapiRtCore.c5(api[90], aTy, unsafe { UnsafeRawBuffer.pointerToU64(asmS) }, unsafe { UnsafeRawBuffer.pointerToU64("=&r,r,r,r,~{cc}") }, 1, 0)
            ca[0] = cw
            ca[1] = av
            ca[2] = bv
            let selW: u64 = PureCapiRtCore.c6(api[57], ct[19], aTy, cselAsm, unsafe { UnsafeRawBuffer.pointerToU64(ca.ptr) }, 3, em)
            let _rs: u64 = PureCapiRtCore.c2(api[55], ct[19], k == 0 ? PureCapiRtCore.c4(api[47], ct[19], selW, ct[2], em) : selW)
        }
    }

    private static fun initConstantTimeBarrier(_ api: Span<u64>, _ ct: Span<u64>, targetCode: u32) {
        let em: u64 = unsafe { UnsafeRawBuffer.pointerToU64("") }
        var ps = Span<u64>(stack: 2)
        var ca = Span<u64>(stack: 2)
        ps[0] = ct[4]
        let bTy: u64 = PureCapiRtCore.c4(api[13], ct[4], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 1, 0)
        let bf: u64 = PureCapiRtCore.defineInternalFn(api, ct, "ConstantTime__barrier", fty: bTy)
        if targetCode == 2 {
            let _rbw: u64 = PureCapiRtCore.c2(api[55], ct[19], PureCapiRtCore.c2(api[5], bf, 0))
        } else {
            let barAsm: u64 = PureCapiRtCore.c5(api[90], bTy, em, unsafe { UnsafeRawBuffer.pointerToU64("=r,0") }, 1, 0)
            ca[0] = PureCapiRtCore.c2(api[5], bf, 0)
            let _rb: u64 = PureCapiRtCore.c2(api[55], ct[19], PureCapiRtCore.c6(api[57], ct[19], bTy, barAsm, unsafe { UnsafeRawBuffer.pointerToU64(ca.ptr) }, 1, em))
        }
        let vTy: u64 = PureCapiRtCore.c4(api[13], ct[0], 0, 0, 0)
        let sbAsm: u64 = PureCapiRtCore.c5(api[90], vTy, unsafe { UnsafeRawBuffer.pointerToU64(targetCode == 1 ? "lfence" : ".inst 0xd50330ff") }, unsafe { UnsafeRawBuffer.pointerToU64("~{memory}") }, 1, 0)
        let _sbf: u64 = PureCapiRtCore.defineInternalFn(api, ct, "ConstantTime__specBarrier", fty: vTy)
        if targetCode != 2 {
            let _sbc: u64 = PureCapiRtCore.c6(api[57], ct[19], vTy, sbAsm, 0, 0, em)
        }
        let _sbr: u64 = PureCapiRtCore.c1(api[56], ct[19])
    }

    private static fun initConstantTime(_ api: Span<u64>, _ ct: Span<u64>, targetCode: u32) {
        let em: u64 = unsafe { UnsafeRawBuffer.pointerToU64("") }
        var ps = Span<u64>(stack: 4)
        var ca = Span<u64>(stack: 4)
        PureCapiRt.initConstantTimeBarrier(api, ct, targetCode: targetCode)
        PureCapiRt.initConstantTimeSelects(api, ct, targetCode: targetCode)
        // Target-aware timing-safe / DIT / CSDB helpers
        let tsEnTy: u64 = PureCapiRtCore.c4(api[13], ct[5], 0, 0, 0)
        let tsEnFn: u64 = PureCapiRtCore.c3(api[10], ct[18], unsafe { UnsafeRawBuffer.pointerToU64("timingsafe_enable_if_supported") }, tsEnTy)
        ps[0] = ct[5]
        let tsRsTy: u64 = PureCapiRtCore.c4(api[13], ct[0], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 1, 0)
        let tsRsFn: u64 = PureCapiRtCore.c3(api[10], ct[18], unsafe { UnsafeRawBuffer.pointerToU64("timingsafe_restore_if_supported") }, tsRsTy)
        let vTy: u64 = PureCapiRtCore.c4(api[13], ct[0], 0, 0, 0)
        let csdbAsm: u64 = PureCapiRtCore.c5(api[90], vTy, unsafe { UnsafeRawBuffer.pointerToU64(targetCode == 1 ? "lfence" : "csdb") }, unsafe { UnsafeRawBuffer.pointerToU64("~{memory}") }, 1, 0)
        let ditAsm: u64 = PureCapiRtCore.c5(api[90], tsEnTy, unsafe { UnsafeRawBuffer.pointerToU64("mrs $0, s3_3_c4_c2_5") }, unsafe { UnsafeRawBuffer.pointerToU64("=r") }, 1, 0)
        for k in 0..2 {
            let _bt: u64 = PureCapiRtCore.defineInternalFn(api, ct, k == 0 ? "ConstantTime__begin_timing_safe" : "ConstantTime__beginTimingSafe", fty: tsEnTy)
            let _r0: u64 = PureCapiRtCore.c2(api[55], ct[19], targetCode == 0 ? PureCapiRtCore.c6(api[57], ct[19], tsEnTy, tsEnFn, 0, 0, em) : PureCapiRtCore.c3(api[24], ct[5], 0, 0))
            let etf: u64 = PureCapiRtCore.defineInternalFn(api, ct, k == 0 ? "ConstantTime__end_timing_safe" : "ConstantTime__endTimingSafe", fty: tsRsTy)
            if targetCode != 2 {
                let _cs: u64 = PureCapiRtCore.c6(api[57], ct[19], vTy, csdbAsm, 0, 0, em)
            }
            if targetCode == 0 {
                ca[0] = PureCapiRtCore.c2(api[5], etf, 0)
                let _rs: u64 = PureCapiRtCore.c6(api[57], ct[19], tsRsTy, tsRsFn, unsafe { UnsafeRawBuffer.pointerToU64(ca.ptr) }, 1, em)
            }
            let _r1: u64 = PureCapiRtCore.c1(api[56], ct[19])
            let _dt: u64 = PureCapiRtCore.defineInternalFn(api, ct, k == 0 ? "ConstantTime__is_dit_enabled" : "ConstantTime__isDITEnabled", fty: PureCapiRtCore.c4(api[13], ct[1], 0, 0, 0))
            if targetCode == 0 {
                let dr: u64 = PureCapiRtCore.c6(api[57], ct[19], tsEnTy, ditAsm, 0, 0, em)
                let dm: u64 = PureCapiRtCore.c4(api[40], ct[19], dr, PureCapiRtCore.c3(api[24], ct[5], 16_777_216, 0), em)
                let _r2: u64 = PureCapiRtCore.c2(api[55], ct[19], PureCapiRtCore.c5(api[45], ct[19], 33, dm, PureCapiRtCore.c3(api[24], ct[5], 0, 0), em))
            } else {
                let _r2f: u64 = PureCapiRtCore.c2(api[55], ct[19], PureCapiRtCore.c3(api[24], ct[1], 0, 0))
            }
        }
        ps[0] = ct[7]
        ps[1] = ct[5]
        let wf: u64 = PureCapiRtCore.defineInternalFn(api, ct, "ConstantTime__wipe_bytes", fty: PureCapiRtCore.c4(api[13], ct[0], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 2, 0))
        let sp: u64 = PureCapiRtCore.c2(api[5], wf, 0)
        let wp: u64 = PureCapiRtCore.c4(api[51], ct[19], sp, 0, em)
        let wc: u64 = PureCapiRtCore.c4(api[51], ct[19], sp, 1, em)
        let wBytes: u64 = PureCapiRtCore.c4(api[37], ct[19], wc, PureCapiRtCore.c2(api[5], wf, 1), em)
        // Use explicit volatile byte-store loop + compiler memory barrier (never eliminated by LLVM -O3 DSE)
        let msCall: u64 = PureCapiRtCore.c5(api[60], ct[19], wp, PureCapiRtCore.c3(api[24], ct[2], 0, 0), wBytes, 1)
        let _msVol: u64 = PureCapiRtCore.c2(api[95], msCall, 1)
        if targetCode != 2 {
            ps[0] = ct[6]
            let wBarTy: u64 = PureCapiRtCore.c4(api[13], ct[0], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 1, 0)
            let wBarAsm: u64 = PureCapiRtCore.c5(api[90], wBarTy, em, unsafe { UnsafeRawBuffer.pointerToU64("r,~{memory}") }, 1, 0)
            ca[0] = wp
            let _wb: u64 = PureCapiRtCore.c6(api[57], ct[19], wBarTy, wBarAsm, unsafe { UnsafeRawBuffer.pointerToU64(ca.ptr) }, 1, em)
        }
        let _r3: u64 = PureCapiRtCore.c1(api[56], ct[19])
        // Legacy 1-arg wrapper for Span<u8> direct callers (restore ps[0] = ct[7] %al_span, RT-33 HIGH-2)
        ps[0] = ct[7]
        ps[1] = ct[5]
        let w1f: u64 = PureCapiRtCore.defineInternalFn(api, ct, "ConstantTime__wipe", fty: PureCapiRtCore.c4(api[13], ct[0], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 1, 0))
        ca[0] = PureCapiRtCore.c2(api[5], w1f, 0)
        ca[1] = PureCapiRtCore.c3(api[24], ct[5], 1, 0)
        let _w1c: u64 = PureCapiRtCore.c6(api[57], ct[19], PureCapiRtCore.c4(api[13], ct[0], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 2, 0), wf, unsafe { UnsafeRawBuffer.pointerToU64(ca.ptr) }, 2, em)
        let _r4: u64 = PureCapiRtCore.c1(api[56], ct[19])
        // No-op callback helper for trailing empty `{}` closures passed to `() -> void` parameters.
        let _nf: u64 = PureCapiRtCore.defineInternalFn(api, ct, "__al_noop_fn", fty: PureCapiRtCore.c4(api[13], ct[0], 0, 0, 0))
        let _r5: u64 = PureCapiRtCore.c1(api[56], ct[19])
    }

    private static fun initSimd16ScanOps(_ api: Span<u64>, _ ct: Span<u64>) {
        let em: u64 = unsafe { UnsafeRawBuffer.pointerToU64("") }
        var ps = Span<u64>(stack: 4)
        var ca = Span<u64>(stack: 4)
        let v16: u64 = ct[26]
        // UnsafeRawBuffer__loadSIMD16(i64, i64) -> <16 x i8> (unaligned 16-byte SIMD load at byte offset)
        ps[0] = ct[5]
        ps[1] = ct[5]
        let rbLdFn: u64 = PureCapiRtCore.defineInternalFn(api, ct, "UnsafeRawBuffer__loadSIMD16", fty: PureCapiRtCore.c4(api[13], v16, unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 2, 0))
        let rbPtr: u64 = PureCapiRtCore.c4(api[49], ct[19], PureCapiRtCore.c2(api[5], rbLdFn, 0), ct[6], em)
        ca[0] = PureCapiRtCore.c2(api[5], rbLdFn, 1)
        let rbGep: u64 = PureCapiRtCore.c6(api[50], ct[19], ct[2], rbPtr, unsafe { UnsafeRawBuffer.pointerToU64(ca.ptr) }, 1, em)
        let rbLdV: u64 = PureCapiRtCore.c4(api[33], ct[19], v16, rbGep, em)
        let _rbal: u64 = PureCapiRtCore.c2(api[68], rbLdV, 1)
        let _rbret: u64 = PureCapiRtCore.c2(api[55], ct[19], rbLdV)
        // Simd16__movemask(<16 x i8>) -> i32 (bitmask of lane MSBs)
        ps[0] = v16
        let mmFn: u64 = PureCapiRtCore.defineInternalFn(api, ct, "Simd16__movemask", fty: PureCapiRtCore.c4(api[13], ct[4], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 1, 0))
        let mmMsb: u64 = PureCapiRtCore.c5(api[45], ct[19], 40, PureCapiRtCore.c2(api[5], mmFn, 0), PureCapiRtCore.c1(api[25], v16), em)
        let mmBits: u64 = PureCapiRtCore.c4(api[76], ct[19], mmMsb, ct[3], em)
        let _rmm: u64 = PureCapiRtCore.c2(api[55], ct[19], PureCapiRtCore.c4(api[46], ct[19], mmBits, ct[4], em))
        // Simd16__min(<16 x i8>, <16 x i8>) -> <16 x i8> (unsigned lane-wise min)
        ps[0] = v16
        ps[1] = v16
        let mnFn: u64 = PureCapiRtCore.defineInternalFn(api, ct, "Simd16__min", fty: PureCapiRtCore.c4(api[13], v16, unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 2, 0))
        let mnA: u64 = PureCapiRtCore.c2(api[5], mnFn, 0)
        let mnB: u64 = PureCapiRtCore.c2(api[5], mnFn, 1)
        let mnCmp: u64 = PureCapiRtCore.c5(api[45], ct[19], 36, mnA, mnB, em)
        let _rmn: u64 = PureCapiRtCore.c2(api[55], ct[19], PureCapiRtCore.c5(api[61], ct[19], mnCmp, mnA, mnB, em))
    }

    private static fun emitOneBitCount(_ api: Span<u64>, _ ct: Span<u64>, ity: u64, _ inNm: Str, _ fnNm: Str, withBool: bool) {
        let em: u64 = unsafe { UnsafeRawBuffer.pointerToU64("") }
        var ps = Span<u64>(stack: 2)
        var ca = Span<u64>(stack: 2)
        ps[0] = ity
        ps[1] = ct[1]
        let inTy: u64 = PureCapiRtCore.c4(api[13], ity, unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, withBool ? 2 : 1, 0)
        let iFn: u64 = PureCapiRtCore.c3(api[10], ct[18], unsafe { UnsafeRawBuffer.pointerToU64(inNm) }, inTy)
        let wFn: u64 = PureCapiRtCore.defineInternalFn(api, ct, fnNm, fty: PureCapiRtCore.c4(api[13], ity, unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 1, 0))
        ca[0] = PureCapiRtCore.c2(api[5], wFn, 0)
        ca[1] = PureCapiRtCore.c3(api[24], ct[1], 0, 0)
        let _r: u64 = PureCapiRtCore.c2(api[55], ct[19], PureCapiRtCore.c6(api[57], ct[19], inTy, iFn, unsafe { UnsafeRawBuffer.pointerToU64(ca.ptr) }, withBool ? 2 : 1, em))
    }

    private static fun initBitsIntrinsics(_ api: Span<u64>, _ ct: Span<u64>) {
        PureCapiRt.emitOneBitCount(api, ct, ity: ct[4], "llvm.cttz.i32", "Bits__trailingZeros32", withBool: true)
        PureCapiRt.emitOneBitCount(api, ct, ity: ct[5], "llvm.cttz.i64", "Bits__trailingZeros64", withBool: true)
        PureCapiRt.emitOneBitCount(api, ct, ity: ct[4], "llvm.ctlz.i32", "Bits__leadingZeros32", withBool: true)
        PureCapiRt.emitOneBitCount(api, ct, ity: ct[5], "llvm.ctlz.i64", "Bits__leadingZeros64", withBool: true)
        PureCapiRt.emitOneBitCount(api, ct, ity: ct[4], "llvm.ctpop.i32", "Bits__popcount32", withBool: false)
        PureCapiRt.emitOneBitCount(api, ct, ity: ct[5], "llvm.ctpop.i64", "Bits__popcount64", withBool: false)
    }

    private static fun emitOneFmaIntrinsic(_ api: Span<u64>, _ ct: Span<u64>, fty: u64, _ intrName: Str, _ fnName: Str) {
        let em: u64 = unsafe { UnsafeRawBuffer.pointerToU64("") }
        var ps = Span<u64>(stack: 4)
        var ca = Span<u64>(stack: 4)
        ps[0] = fty
        ps[1] = fty
        ps[2] = fty
        let fnTy: u64 = PureCapiRtCore.c4(api[13], fty, unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 3, 0)
        let intrFn: u64 = PureCapiRtCore.c3(api[10], ct[18], unsafe { UnsafeRawBuffer.pointerToU64(intrName) }, fnTy)
        let wrapFn: u64 = PureCapiRtCore.defineInternalFn(api, ct, fnName, fty: fnTy)
        ca[0] = PureCapiRtCore.c2(api[5], wrapFn, 0)
        ca[1] = PureCapiRtCore.c2(api[5], wrapFn, 1)
        ca[2] = PureCapiRtCore.c2(api[5], wrapFn, 2)
        let _r: u64 = PureCapiRtCore.c2(api[55], ct[19], PureCapiRtCore.c6(api[57], ct[19], fnTy, intrFn, unsafe { UnsafeRawBuffer.pointerToU64(ca.ptr) }, 3, em))
    }

    private static fun initSimd16AndBits(_ api: Span<u64>, _ ct: Span<u64>) {
        let em: u64 = unsafe { UnsafeRawBuffer.pointerToU64("") }
        var ps = Span<u64>(stack: 4)
        var ca = Span<u64>(stack: 4)
        let v16: u64 = ct[26]
        let trapTy: u64 = PureCapiRtCore.c4(api[13], ct[0], 0, 0, 0)
        let trapFn: u64 = PureCapiRtCore.c2(api[11], ct[18], unsafe { UnsafeRawBuffer.pointerToU64("llvm.trap") })
        // Bits__trailingZeros32/64, Bits__leadingZeros32/64, Bits__popcount32/64 -> hardware LLVM intrinsics
        PureCapiRt.initBitsIntrinsics(api, ct)
        // Math__sqrt32(float) -> float & Math__sqrt64(double) -> double
        ps[0] = ct[24]
        let f32Ty: u64 = PureCapiRtCore.c4(api[13], ct[24], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 1, 0)
        let sqI: u64 = PureCapiRtCore.c3(api[10], ct[18], unsafe { UnsafeRawBuffer.pointerToU64("llvm.sqrt.f32") }, f32Ty)
        let sqF: u64 = PureCapiRtCore.defineInternalFn(api, ct, "Math__sqrt32", fty: f32Ty)
        ca[0] = PureCapiRtCore.c2(api[5], sqF, 0)
        let _rsq: u64 = PureCapiRtCore.c2(api[55], ct[19], PureCapiRtCore.c6(api[57], ct[19], f32Ty, sqI, unsafe { UnsafeRawBuffer.pointerToU64(ca.ptr) }, 1, em))
        ps[0] = ct[25]
        let f64Ty: u64 = PureCapiRtCore.c4(api[13], ct[25], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 1, 0)
        let sq64I: u64 = PureCapiRtCore.c3(api[10], ct[18], unsafe { UnsafeRawBuffer.pointerToU64("llvm.sqrt.f64") }, f64Ty)
        let sq64F: u64 = PureCapiRtCore.defineInternalFn(api, ct, "Math__sqrt64", fty: f64Ty)
        ca[0] = PureCapiRtCore.c2(api[5], sq64F, 0)
        let _rsq64: u64 = PureCapiRtCore.c2(api[55], ct[19], PureCapiRtCore.c6(api[57], ct[19], f64Ty, sq64I, unsafe { UnsafeRawBuffer.pointerToU64(ca.ptr) }, 1, em))
        PureCapiRt.emitOneFmaIntrinsic(api, ct, fty: ct[24], "llvm.fma.f32", "Math__fma32")
        PureCapiRt.emitOneFmaIntrinsic(api, ct, fty: ct[25], "llvm.fma.f64", "Math__fma64")
        // Simd16__splat(i8) -> <16 x i8>
        ps[0] = ct[2]
        let spFn: u64 = PureCapiRtCore.defineInternalFn(api, ct, "Simd16__splat", fty: PureCapiRtCore.c4(api[13], v16, unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 1, 0))
        var vec: u64 = PureCapiRtCore.c1(api[26], v16)
        let sv: u64 = PureCapiRtCore.c2(api[5], spFn, 0)
        for i in 0..16 {
            vec = PureCapiRtCore.c5(api[74], ct[19], vec, sv, PureCapiRtCore.c3(api[24], ct[4], i as u64, 0), em)
        }
        let _rsp: u64 = PureCapiRtCore.c2(api[55], ct[19], vec)
        // Simd16__load(%al_span, i64) -> <16 x i8> with overflow-safe bounds check (`idx <= count && count - idx >= 16`) (RT-27 HIGH-3)
        ps[0] = ct[7]
        ps[1] = ct[5]
        let ldFn: u64 = PureCapiRtCore.defineInternalFn(api, ct, "Simd16__load", fty: PureCapiRtCore.c4(api[13], v16, unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 2, 0))
        let spArg: u64 = PureCapiRtCore.c2(api[5], ldFn, 0)
        let idxArg: u64 = PureCapiRtCore.c2(api[5], ldFn, 1)
        let cntVal: u64 = PureCapiRtCore.c4(api[51], ct[19], spArg, 1, em)
        let inRng: u64 = PureCapiRtCore.c5(api[45], ct[19], 37, idxArg, cntVal, em)
        let rem: u64 = PureCapiRtCore.c4(api[36], ct[19], cntVal, idxArg, em)
        let has16: u64 = PureCapiRtCore.c5(api[45], ct[19], 35, rem, PureCapiRtCore.c3(api[24], ct[5], 16, 0), em)
        PureCapiRtBuf.emitTrapGuard(api, ct, fnVal: ldFn, condVal: PureCapiRtCore.c4(api[40], ct[19], inRng, has16, em), trapTy: trapTy, trapFn: trapFn)
        let baseP: u64 = PureCapiRtCore.c4(api[51], ct[19], spArg, 0, em)
        ca[0] = idxArg
        let gepP: u64 = PureCapiRtCore.c6(api[50], ct[19], ct[2], baseP, unsafe { UnsafeRawBuffer.pointerToU64(ca.ptr) }, 1, em)
        let ldV: u64 = PureCapiRtCore.c4(api[33], ct[19], v16, gepP, em)
        let _al: u64 = PureCapiRtCore.c2(api[68], ldV, 1)
        let _rld: u64 = PureCapiRtCore.c2(api[55], ct[19], ldV)
        PureCapiRt.initSimd16ScanOps(api, ct)
        // Simd16__eq_mask(<16 x i8>, <16 x i8>) -> <16 x i8>
        ps[0] = v16
        ps[1] = v16
        let eqFn: u64 = PureCapiRtCore.defineInternalFn(api, ct, "Simd16__eq_mask", fty: PureCapiRtCore.c4(api[13], v16, unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 2, 0))
        let cmpV: u64 = PureCapiRtCore.c5(api[45], ct[19], 32, PureCapiRtCore.c2(api[5], eqFn, 0), PureCapiRtCore.c2(api[5], eqFn, 1), em)
        let _req: u64 = PureCapiRtCore.c2(api[55], ct[19], PureCapiRtCore.c4(api[67], ct[19], cmpV, v16, em))
        // Simd16__any_nonzero(<16 x i8>) -> i1 & Simd16__all_zero(<16 x i8>) -> i1
        ps[0] = v16
        for k in 0..2 {
            let fnV: u64 = PureCapiRtCore.defineInternalFn(api, ct, k == 0 ? "Simd16__any_nonzero" : "Simd16__all_zero", fty: PureCapiRtCore.c4(api[13], ct[1], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 1, 0))
            let bc: u64 = PureCapiRtCore.c4(api[76], ct[19], PureCapiRtCore.c2(api[5], fnV, 0), ct[23], em)
            let _ra: u64 = PureCapiRtCore.c2(api[55], ct[19], PureCapiRtCore.c5(api[45], ct[19], k == 0 ? 33 : 32, bc, PureCapiRtCore.c3(api[24], ct[23], 0, 0), em))
        }
    }

    private static fun getOrDeclareFn(_ api: Span<u64>, _ ct: Span<u64>, _ name: Str, fty: u64) -> u64 {
        let nameU64: u64 = unsafe { UnsafeRawBuffer.pointerToU64(name) }
        let existing: u64 = PureCapiRtCore.c2(api[11], ct[18], nameU64)
        existing != 0 ? existing : PureCapiRtCore.c3(api[10], ct[18], nameU64, fty)
    }

    private static fun initTrapHelpers(_ api: Span<u64>, _ ct: Span<u64>) {
        let em: u64 = unsafe { UnsafeRawBuffer.pointerToU64("") }
        var ps = Span<u64>(stack: 4)
        var ca = Span<u64>(stack: 4)
        let fTy: u64 = PureCapiRtCore.c4(api[13], ct[4], 0, 0, 0)
        let fDecl: u64 = PureCapiRt.getOrDeclareFn(api, ct, "fork", fty: fTy)
        let _tf: u64 = PureCapiRtCore.defineInternalFn(api, ct, "__al_trap_fork", fty: fTy)
        let _rf: u64 = PureCapiRtCore.c2(api[55], ct[19], PureCapiRtCore.c6(api[57], ct[19], fTy, fDecl, 0, 0, em))
        ps[0] = ct[4]
        let eTy: u64 = PureCapiRtCore.c4(api[13], ct[0], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 1, 0)
        let eDecl: u64 = PureCapiRt.getOrDeclareFn(api, ct, "_exit", fty: eTy)
        let _te: u64 = PureCapiRtCore.defineInternalFn(api, ct, "__al_trap_exit", fty: PureCapiRtCore.c4(api[13], ct[0], 0, 0, 0))
        ca[0] = PureCapiRtCore.c3(api[24], ct[4], 0, 0)
        let _ce: u64 = PureCapiRtCore.c6(api[57], ct[19], eTy, eDecl, unsafe { UnsafeRawBuffer.pointerToU64(ca.ptr) }, 1, em)
        let _re: u64 = PureCapiRtCore.c1(api[56], ct[19])
        ps[0] = ct[4]
        ps[1] = ct[6]
        ps[2] = ct[4]
        let wTy: u64 = PureCapiRtCore.c4(api[13], ct[4], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 3, 0)
        let wDecl: u64 = PureCapiRt.getOrDeclareFn(api, ct, "waitpid", fty: wTy)
        let wf: u64 = PureCapiRtCore.defineInternalFn(api, ct, "__al_trap_wait", fty: PureCapiRtCore.c4(api[13], ct[1], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 1, 0))
        let slot: u64 = PureCapiRtCore.c3(api[31], ct[19], ct[4], em)
        let _st0: u64 = PureCapiRtCore.c3(api[34], ct[19], PureCapiRtCore.c3(api[24], ct[4], 0, 0), slot)
        ca[0] = PureCapiRtCore.c2(api[5], wf, 0)
        ca[1] = slot
        ca[2] = PureCapiRtCore.c3(api[24], ct[4], 0, 0)
        let _cw: u64 = PureCapiRtCore.c6(api[57], ct[19], wTy, wDecl, unsafe { UnsafeRawBuffer.pointerToU64(ca.ptr) }, 3, em)
        let stVal: u64 = PureCapiRtCore.c4(api[33], ct[19], ct[4], slot, em)
        let sigBits: u64 = PureCapiRtCore.c4(api[40], ct[19], stVal, PureCapiRtCore.c3(api[24], ct[4], 127, 0), em)
        let trapped: u64 = PureCapiRtCore.c5(api[45], ct[19], 33, sigBits, PureCapiRtCore.c3(api[24], ct[4], 0, 0), em)
        let _rw: u64 = PureCapiRtCore.c2(api[55], ct[19], trapped)
    }

    /// Initializes all LLVM types, globals, and internal runtime helper functions in `modVal`.
    /// `shardMode`: bits 0..1 = shard kind (`0` monolithic, `1` shard 0, `2` shard >0),
    /// bits 4..5 = targetCode (`0` arm64, `1` x86_64, `2` wasm32), bit 6 = `--whole-program` atomic demotion,
    /// bit 7 = `--split-secrets-dmp` 32+32-bit volatile half-load/store lowering.
    pub static fun initModule(_ api: Span<u64>, ctx: u64, modVal: u64, shardMode: u32, ct: inout Span<u64>) {
        let rawTgt: u32 = (shardMode >> 4) & 3
        if ct.count >= 44 {
            ct[43] = rawTgt == 2 ? 1 : 0
        }
        PureCapiRtCore.initBaseTypes(api, ctx: ctx, modVal: modVal, shardMode: shardMode & 3, &ct)
        PureCapiRtBuf.initRawBufCore(api, ct)
        PureCapiRtBuf.initRawBufExt(api, ct, splitDmp: (shardMode & 128) != 0)
        PureCapiRtBuf.initHeapBuf(api, ct, demoteAtomics: (shardMode & 64) != 0)
        PureCapiRt.initCallTrampolines(api, ct)
        let ctTgt: u32 = (rawTgt == 0 && Target.arch == .x86_64) ? 1 : rawTgt
        PureCapiRt.initConstantTime(api, ct, targetCode: ctTgt)
        PureCapiRt.initSimd16AndBits(api, ct)
        PureCapiSimd.initSimd4(api, ct)
        PureCapiSimd2.initSimd2AndAes(api, ct)
        if rawTgt != 2 {
            PureCapiRt.initTrapHelpers(api, ct)
        }
    }

    private static fun makeConstStrGlobal(_ api: Span<u64>, _ ct: Span<u64>, _ name: Str, _ text: Str, length: u64) -> u64 {
        let g: u64 = PureCapiRtCore.c3(api[27], ct[18], PureCapiRtCore.c2(api[23], ct[2], length +% 1), unsafe { UnsafeRawBuffer.pointerToU64(name) })
        let _l: u64 = PureCapiRtCore.c2(api[6], g, 9)
        let _c: u64 = PureCapiRtCore.c2(api[29], g, 1)
        let _i: u64 = PureCapiRtCore.c2(api[28], g, PureCapiRtCore.c4(api[30], ct[17], unsafe { UnsafeRawBuffer.pointerToU64(text) }, length, 0))
        g
    }

    /// Writes `__al_test_<id>\0` into `out[0...]`.
    pub static fun formatTestName(testId: u32, out: inout Span<u8>) {
        out[0] = 95
        out[1] = 95
        out[2] = 97
        out[3] = 108
        out[4] = 95
        out[5] = 116
        out[6] = 101
        out[7] = 115
        out[8] = 116
        out[9] = 95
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
        for i in 0..n {
            out[10 +% i] = rev[n -% 1 -% i]
        }
        out[10 +% n] = 0
    }

    /// Emits a synthetic test runner (`entryName` = `"main"` or `"__al_jit_entry"`) calling `@__al_test_0..totalTests-1`.
    pub static fun emitTestMain(_ api: Span<u64>, _ ct: Span<u64>, totalTests: u32, _ entryName: Str) {
        if PureCapiRtCore.c2(api[11], ct[18], unsafe { UnsafeRawBuffer.pointerToU64(entryName) }) != 0 {
            return
        }
        let empty: u64 = unsafe { UnsafeRawBuffer.pointerToU64("") }
        var ps = Span<u64>(stack: 4)
        ps[0] = ct[6]
        let pfTy: u64 = PureCapiRtCore.c4(api[13], ct[4], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 1, 1)
        let pfFn: u64 = PureCapiRtCore.c3(api[10], ct[18], unsafe { UnsafeRawBuffer.pointerToU64("printf") }, pfTy)
        let mFn: u64 = PureCapiRtCore.c3(api[10], ct[18], unsafe { UnsafeRawBuffer.pointerToU64(entryName) }, PureCapiRtCore.c4(api[13], ct[4], 0, 0, 0))
        let _p: u64 = PureCapiRtCore.c2(api[3], ct[19], PureCapiRtCore.c3(api[4], ct[17], mFn, unsafe { UnsafeRawBuffer.pointerToU64("entry") }))
        let gp: u64 = PureCapiRt.makeConstStrGlobal(api, ct, ".al_tp", "[PASS] test #%d\n", length: 16)
        let gf: u64 = PureCapiRt.makeConstStrGlobal(api, ct, ".al_tf", "[FAIL] test #%d\n", length: 16)
        let gs: u64 = PureCapiRt.makeConstStrGlobal(api, ct, ".al_ts", "al-pure-tests: %d/%d\n", length: 21)
        var pass: u64 = PureCapiRtCore.c3(api[24], ct[4], 0, 0)
        var tname = Span<u8>(stack: 32)
        for t in 0..(totalTests as usize) {
            PureCapiRt.formatTestName(testId: t as u32, &tname)
            let tfn: u64 = PureCapiRtCore.c2(api[11], ct[18], unsafe { UnsafeRawBuffer.pointerToU64(tname.ptr) })
            if tfn == 0 {
                continue
            }
            let ok: u64 = PureCapiRtCore.c6(api[57], ct[19], PureCapiRtCore.c1(api[12], tfn), tfn, 0, 0, empty)
            pass = PureCapiRtCore.c4(api[35], ct[19], pass, PureCapiRtCore.c4(api[46], ct[19], ok, ct[4], empty), empty)
            ps[0] = PureCapiRtCore.c5(api[61], ct[19], ok, gp, gf, empty)
            ps[1] = PureCapiRtCore.c3(api[24], ct[4], t as u64, 0)
            let _pr: u64 = PureCapiRtCore.c6(api[57], ct[19], pfTy, pfFn, unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 2, empty)
        }
        ps[0] = gs
        ps[1] = pass
        ps[2] = PureCapiRtCore.c3(api[24], ct[4], totalTests as u64, 0)
        let _ps: u64 = PureCapiRtCore.c6(api[57], ct[19], pfTy, pfFn, unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 3, empty)
        let allOk: u64 = PureCapiRtCore.c5(api[45], ct[19], 32, pass, PureCapiRtCore.c3(api[24], ct[4], totalTests as u64, 0), empty)
        let _ret: u64 = PureCapiRtCore.c2(api[55], ct[19], PureCapiRtCore.c5(api[61], ct[19], allOk, PureCapiRtCore.c3(api[24], ct[4], 0, 0), PureCapiRtCore.c3(api[24], ct[4], 1, 0), empty))
    }
}
