/// Zero-overhead runtime allocation telemetry hooks (`@__al_bench_alloc_stat`) emitted into every
/// pure-`al` binary so `std/bench/alloc_tracker.al` captures exact `allocs`, `frees`, `smallAllocs`
/// (`<= 16 KiB`), and `bytesAllocated` with ~1 ns overhead and zero external `jemalloc` dependency.
mod compiler.driver.al_pure_capi_rt_bench

use compiler.driver.al_pure_capi_rt_core

/// Emits internal `i64` allocation counters and `__al_bench_alloc_stat(idx: u32) -> u64`.
pub struct PureCapiRtBench {
    private static fun makeZeroI64(_ api: Span<u64>, _ ct: Span<u64>, _ name: Str) -> u64 {
        let g: u64 = PureCapiRtCore.c3(api[27], ct[18], ct[5], unsafe { UnsafeRawBuffer.pointerToU64(name) })
        let _gi: u64 = PureCapiRtCore.c2(api[28], g, PureCapiRtCore.c3(api[24], ct[5], 0, 0))
        let _gl: u64 = PureCapiRtCore.c2(api[6], g, 8)
        let _ga: u64 = PureCapiRtCore.c2(api[68], g, 8)
        g
    }

    /// Initializes the 4 global `i64` counters into `gs[0..4)` and defines `__al_bench_alloc_stat(i32) -> i64`.
    pub static fun initCounters(_ api: Span<u64>, _ ct: Span<u64>, gs: inout Span<u64>) {
        let empty: u64 = unsafe { UnsafeRawBuffer.pointerToU64("") }
        let b: u64 = ct[19]
        gs[0] = PureCapiRtBench.makeZeroI64(api, ct, "__al_bench_g_allocs")
        gs[1] = PureCapiRtBench.makeZeroI64(api, ct, "__al_bench_g_frees")
        gs[2] = PureCapiRtBench.makeZeroI64(api, ct, "__al_bench_g_bytes")
        gs[3] = PureCapiRtBench.makeZeroI64(api, ct, "__al_bench_g_small")

        var ps: Span<u64> = Span<u64>(stack: 2)
        ps[0] = ct[4]
        let fty: u64 = PureCapiRtCore.c4(api[13], ct[5], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 1, 0)
        let fnV: u64 = PureCapiRtCore.defineInternalFn(api, ct, "__al_bench_alloc_stat", fty: fty)
        let idx: u64 = PureCapiRtCore.c2(api[5], fnV, 0)
        let v0: u64 = PureCapiRtCore.c4(api[33], b, ct[5], gs[0], empty)
        let v1: u64 = PureCapiRtCore.c4(api[33], b, ct[5], gs[1], empty)
        let v2: u64 = PureCapiRtCore.c4(api[33], b, ct[5], gs[2], empty)
        let v3: u64 = PureCapiRtCore.c4(api[33], b, ct[5], gs[3], empty)
        let eq0: u64 = PureCapiRtCore.c5(api[45], b, 32, idx, PureCapiRtCore.c3(api[24], ct[4], 0, 0), empty)
        let eq1: u64 = PureCapiRtCore.c5(api[45], b, 32, idx, PureCapiRtCore.c3(api[24], ct[4], 1, 0), empty)
        let eq2: u64 = PureCapiRtCore.c5(api[45], b, 32, idx, PureCapiRtCore.c3(api[24], ct[4], 2, 0), empty)
        let eq3: u64 = PureCapiRtCore.c5(api[45], b, 32, idx, PureCapiRtCore.c3(api[24], ct[4], 3, 0), empty)
        let s3: u64 = PureCapiRtCore.c5(api[61], b, eq3, v3, PureCapiRtCore.c3(api[24], ct[5], 0, 0), empty)
        let s2: u64 = PureCapiRtCore.c5(api[61], b, eq2, v2, s3, empty)
        let s1: u64 = PureCapiRtCore.c5(api[61], b, eq1, v1, s2, empty)
        let s0: u64 = PureCapiRtCore.c5(api[61], b, eq0, v0, s1, empty)
        let _ret: u64 = PureCapiRtCore.c2(api[55], b, s0)
    }

    /// Emits inline counter updates for an allocation of `bytesVal` (`i64`) inside the current basic block.
    pub static fun emitRecordAlloc(_ api: Span<u64>, _ ct: Span<u64>, _ gs: Span<u64>, bytesVal: u64) {
        let empty: u64 = unsafe { UnsafeRawBuffer.pointerToU64("") }
        let b: u64 = ct[19]
        let one: u64 = PureCapiRtCore.c3(api[24], ct[5], 1, 0)
        let zero: u64 = PureCapiRtCore.c3(api[24], ct[5], 0, 0)
        let aOld: u64 = PureCapiRtCore.c4(api[33], b, ct[5], gs[0], empty)
        let _sa: u64 = PureCapiRtCore.c3(api[34], b, PureCapiRtCore.c4(api[35], b, aOld, one, empty), gs[0])
        let bOld: u64 = PureCapiRtCore.c4(api[33], b, ct[5], gs[2], empty)
        let _sb: u64 = PureCapiRtCore.c3(api[34], b, PureCapiRtCore.c4(api[35], b, bOld, bytesVal, empty), gs[2])
        let isSmall: u64 = PureCapiRtCore.c5(api[45], b, 37, bytesVal, PureCapiRtCore.c3(api[24], ct[5], 16_384, 0), empty)
        let incS: u64 = PureCapiRtCore.c5(api[61], b, isSmall, one, zero, empty)
        let sOld: u64 = PureCapiRtCore.c4(api[33], b, ct[5], gs[3], empty)
        let _ss: u64 = PureCapiRtCore.c3(api[34], b, PureCapiRtCore.c4(api[35], b, sOld, incS, empty), gs[3])
    }

    /// Emits an inline free counter increment inside the current basic block.
    pub static fun emitRecordFree(_ api: Span<u64>, _ ct: Span<u64>, _ gs: Span<u64>) {
        let empty: u64 = unsafe { UnsafeRawBuffer.pointerToU64("") }
        let b: u64 = ct[19]
        let one: u64 = PureCapiRtCore.c3(api[24], ct[5], 1, 0)
        let fOld: u64 = PureCapiRtCore.c4(api[33], b, ct[5], gs[1], empty)
        let _sf: u64 = PureCapiRtCore.c3(api[34], b, PureCapiRtCore.c4(api[35], b, fOld, one, empty), gs[1])
    }

    /// Emits `UnsafeRawBuffer__alloc`, `realloc`, and `free` instrumented with live bench allocation counters.
    pub static fun initRawBufAllocAndStride(
        _ api: Span<u64>, _ ct: Span<u64>, _ bgs: Span<u64>, calTy: u64, calFn: u64, frTy: u64, frFn: u64
    ) {
        let empty: u64 = unsafe { UnsafeRawBuffer.pointerToU64("") }
        var ps: Span<u64> = Span<u64>(stack: 4)
        var ca: Span<u64> = Span<u64>(stack: 4)
        ps[0] = ct[5]
        let af: u64 = PureCapiRtCore.defineInternalFn(api, ct, "UnsafeRawBuffer__alloc", fty: PureCapiRtCore.c4(api[13], ct[5], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 1, 0))
        ca[0] = PureCapiRtCore.c2(api[5], af, 0)
        ca[1] = PureCapiRtCore.c3(api[24], ct[5], 1, 0)
        PureCapiRtBench.emitRecordAlloc(api, ct, bgs, bytesVal: ca[0])
        let ap: u64 = PureCapiRtCore.c6(api[57], ct[19], calTy, calFn, unsafe { UnsafeRawBuffer.pointerToU64(ca.ptr) }, 2, empty)
        let _ra: u64 = PureCapiRtCore.c2(api[55], ct[19], PureCapiRtCore.c4(api[48], ct[19], ap, ct[5], empty))
        ps[0] = ct[6]
        ps[1] = ct[5]
        let reaCTy: u64 = PureCapiRtCore.c4(api[13], ct[6], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 2, 0)
        let reaCFn: u64 = PureCapiRtCore.c3(api[10], ct[18], unsafe { UnsafeRawBuffer.pointerToU64("realloc") }, reaCTy)
        ps[0] = ct[5]
        let rf: u64 = PureCapiRtCore.defineInternalFn(api, ct, "UnsafeRawBuffer__realloc", fty: PureCapiRtCore.c4(api[13], ct[5], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 2, 0))
        ca[0] = PureCapiRtCore.c4(api[49], ct[19], PureCapiRtCore.c2(api[5], rf, 0), ct[6], empty)
        ca[1] = PureCapiRtCore.c2(api[5], rf, 1)
        let rp: u64 = PureCapiRtCore.c6(api[57], ct[19], reaCTy, reaCFn, unsafe { UnsafeRawBuffer.pointerToU64(ca.ptr) }, 2, empty)
        let _rr: u64 = PureCapiRtCore.c2(api[55], ct[19], PureCapiRtCore.c4(api[48], ct[19], rp, ct[5], empty))
        let ff: u64 = PureCapiRtCore.defineInternalFn(api, ct, "UnsafeRawBuffer__free", fty: PureCapiRtCore.c4(api[13], ct[0], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 1, 0))
        PureCapiRtBench.emitRecordFree(api, ct, bgs)
        ca[0] = PureCapiRtCore.c4(api[49], ct[19], PureCapiRtCore.c2(api[5], ff, 0), ct[6], empty)
        let _cf: u64 = PureCapiRtCore.c6(api[57], ct[19], frTy, frFn, unsafe { UnsafeRawBuffer.pointerToU64(ca.ptr) }, 1, empty)
        let _rv: u64 = PureCapiRtCore.c1(api[56], ct[19])
    }
}
