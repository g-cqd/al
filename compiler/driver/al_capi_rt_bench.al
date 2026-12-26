/// Zero-overhead runtime allocation telemetry hooks (`@__al_bench_alloc_stat`) emitted into every
/// `al` binary so `std/bench/alloc_tracker.al` captures exact `allocs`, `frees`, `smallAllocs`
/// (`<= 16 KiB`), and `bytesAllocated` with ~1 ns overhead and zero external `jemalloc` dependency.
mod compiler.driver.al_capi_rt_bench

use compiler.driver.al_capi_rt_core

/// Emits internal `i64` allocation counters and `__al_bench_alloc_stat(idx: u32) -> u64`.
pub struct DriverCapiRtBench {
    private static fun makeZeroI64(_ api: Span<u64>, _ ct: Span<u64>, _ name: Str) -> u64 {
        let g: u64 = DriverCapiRtCore.c3(api[27], ct[18], ct[5], name as u64)
        let _gi: u64 = DriverCapiRtCore.c2(api[28], g, DriverCapiRtCore.c3(api[24], ct[5], 0, 0))
        let _gl: u64 = DriverCapiRtCore.c2(api[6], g, 8)
        let _ga: u64 = DriverCapiRtCore.c2(api[68], g, 8)
        g
    }

    private static fun loadAtomicI64(_ api: Span<u64>, _ ct: Span<u64>, ptr: u64) -> u64 {
        let ld: u64 = DriverCapiRtCore.c4(api[33], ct[19], ct[5], ptr, "" as u64)
        let _al: u64 = DriverCapiRtCore.c2(api[68], ld, 8)
        let _or: u64 = DriverCapiRtCore.c2(api[92], ld, 2)
        ld
    }

    /// Initializes the 4 global `i64` counters into `gs[0..4)` and defines `__al_bench_alloc_stat(i32) -> i64`.
    pub static fun initCounters(_ api: Span<u64>, _ ct: Span<u64>, gs: inout Span<u64>) {
        let empty: u64 = ""
        let b: u64 = ct[19]
        gs[0] = DriverCapiRtBench.makeZeroI64(api, ct, "__al_bench_g_allocs")
        gs[1] = DriverCapiRtBench.makeZeroI64(api, ct, "__al_bench_g_frees")
        gs[2] = DriverCapiRtBench.makeZeroI64(api, ct, "__al_bench_g_bytes")
        gs[3] = DriverCapiRtBench.makeZeroI64(api, ct, "__al_bench_g_small")

        var ps = Span<u64>(stack: 2)
        ps[0] = ct[4]
        let fty: u64 = DriverCapiRtCore.c4(api[13], ct[5], ps.rawPtr as u64, 1, 0)
        let fnV: u64 = DriverCapiRtCore.c3(api[10], ct[18], "__al_bench_alloc_stat" as u64, fty)
        let _lnk: u64 = DriverCapiRtCore.c2(api[6], fnV, 5)
        let _eb: u64 = DriverCapiRtCore.c2(api[3], b, DriverCapiRtCore.c3(api[4], ct[17], fnV, "entry" as u64))
        let idx: u64 = DriverCapiRtCore.c2(api[5], fnV, 0)
        let v0: u64 = DriverCapiRtBench.loadAtomicI64(api, ct, ptr: gs[0])
        let v1: u64 = DriverCapiRtBench.loadAtomicI64(api, ct, ptr: gs[1])
        let v2: u64 = DriverCapiRtBench.loadAtomicI64(api, ct, ptr: gs[2])
        let v3: u64 = DriverCapiRtBench.loadAtomicI64(api, ct, ptr: gs[3])
        let eq0: u64 = DriverCapiRtCore.c5(api[45], b, 32, idx, DriverCapiRtCore.c3(api[24], ct[4], 0, 0), empty)
        let eq1: u64 = DriverCapiRtCore.c5(api[45], b, 32, idx, DriverCapiRtCore.c3(api[24], ct[4], 1, 0), empty)
        let eq2: u64 = DriverCapiRtCore.c5(api[45], b, 32, idx, DriverCapiRtCore.c3(api[24], ct[4], 2, 0), empty)
        let eq3: u64 = DriverCapiRtCore.c5(api[45], b, 32, idx, DriverCapiRtCore.c3(api[24], ct[4], 3, 0), empty)
        let s3: u64 = DriverCapiRtCore.c5(api[61], b, eq3, v3, DriverCapiRtCore.c3(api[24], ct[5], 0, 0), empty)
        let s2: u64 = DriverCapiRtCore.c5(api[61], b, eq2, v2, s3, empty)
        let s1: u64 = DriverCapiRtCore.c5(api[61], b, eq1, v1, s2, empty)
        let s0: u64 = DriverCapiRtCore.c5(api[61], b, eq0, v0, s1, empty)
        let _ret: u64 = DriverCapiRtCore.c2(api[55], b, s0)
    }

    /// Emits monotonic atomic RMW counter updates for an allocation of `bytesVal` (`i64`) (TSan-clean `BS13-C6`).
    pub static fun emitRecordAlloc(_ api: Span<u64>, _ ct: Span<u64>, _ gs: Span<u64>, bytesVal: u64) {
        let empty: u64 = ""
        let b: u64 = ct[19]
        let one: u64 = DriverCapiRtCore.c3(api[24], ct[5], 1, 0)
        let zero: u64 = DriverCapiRtCore.c3(api[24], ct[5], 0, 0)
        let _sa: u64 = DriverCapiRtCore.c6(api[91], b, 1, gs[0], one, 2, 0)
        let _sb: u64 = DriverCapiRtCore.c6(api[91], b, 1, gs[2], bytesVal, 2, 0)
        let isSmall: u64 = DriverCapiRtCore.c5(api[45], b, 37, bytesVal, DriverCapiRtCore.c3(api[24], ct[5], 16_384, 0), empty)
        let incS: u64 = DriverCapiRtCore.c5(api[61], b, isSmall, one, zero, empty)
        let _ss: u64 = DriverCapiRtCore.c6(api[91], b, 1, gs[3], incS, 2, 0)
    }

    /// Emits a monotonic atomic RMW free counter increment inside the current basic block (TSan-clean `BS13-C6`).
    pub static fun emitRecordFree(_ api: Span<u64>, _ ct: Span<u64>, _ gs: Span<u64>) {
        let one: u64 = DriverCapiRtCore.c3(api[24], ct[5], 1, 0)
        let _sf: u64 = DriverCapiRtCore.c6(api[91], ct[19], 1, gs[1], one, 2, 0)
    }

    /// Declares `calloc` with ABI-accurate `size_t` (`i32` on 32-bit `x86`/`wasm32` via internal i64 wrapper, `i64` on 64-bit).
    pub static fun declareCallocI64(_ api: Span<u64>, _ ct: Span<u64>, is32: bool, outTy: inout Span<u64>) -> u64 {
        let em: u64 = ""
        var ps = Span<u64>(stack: 2)
        ps[0] = ct[5]
        ps[1] = ct[5]
        let cal64Ty: u64 = DriverCapiRtCore.c4(api[13], ct[6], ps.rawPtr as u64, 2, 0)
        outTy[0] = cal64Ty
        let noAliasK: u64 = DriverCapiRtCore.c2(api[7], "noalias" as u64, 7)
        if !is32 {
            let fn64: u64 = DriverCapiRtCore.c3(api[10], ct[18], "calloc" as u64, cal64Ty)
            let _nw: u64 = DriverCapiRtCore.c3(api[9], fn64, 0xFFFF_FFFF, ct[16])
            if noAliasK != 0 { let _na: u64 = DriverCapiRtCore.c3(api[9], fn64, 0, DriverCapiRtCore.c3(api[8], ct[17], noAliasK, 0)) }
            return fn64
        }
        ps[0] = ct[4]
        ps[1] = ct[4]
        let cal32Ty: u64 = DriverCapiRtCore.c4(api[13], ct[6], ps.rawPtr as u64, 2, 0)
        let fn32: u64 = DriverCapiRtCore.c3(api[10], ct[18], "calloc" as u64, cal32Ty)
        let _nw32: u64 = DriverCapiRtCore.c3(api[9], fn32, 0xFFFF_FFFF, ct[16])
        let wrap: u64 = DriverCapiRtCore.defineInternalFn(api, ct, "__al_calloc_i64", fty: cal64Ty)
        var ca = Span<u64>(stack: 2)
        ca[0] = DriverCapiRtCore.c4(api[47], ct[19], DriverCapiRtCore.c2(api[5], wrap, 0), ct[4], em)
        ca[1] = DriverCapiRtCore.c4(api[47], ct[19], DriverCapiRtCore.c2(api[5], wrap, 1), ct[4], em)
        let _rw: u64 = DriverCapiRtCore.c2(api[55], ct[19], DriverCapiRtCore.c6(api[57], ct[19], cal32Ty, fn32, ca.rawPtr as u64, 2, em))
        wrap
    }

    /// Emits `__al_str_eq(ptr a, ptr b) -> i1` (`strcmp(a, b) == 0`) & `__al_bytes_eq(ptr a, i64 n1, ptr b, i64 n2) -> i1` (`n1 == n2 && (n1 == 0 || memcmp(a, b, n1) == 0)`).
    pub static fun initStringEq(_ api: Span<u64>, _ ct: Span<u64>, is32: bool) {
        let empty: u64 = ""
        let b: u64 = ct[19]
        var ps = Span<u64>(stack: 4)
        var ca = Span<u64>(stack: 4)
        ps[0] = ct[6]
        ps[1] = ct[6]
        let scTy: u64 = DriverCapiRtCore.c4(api[13], ct[4], ps.rawPtr as u64, 2, 0)
        let scFn: u64 = DriverCapiRtCore.c3(api[10], ct[18], "strcmp" as u64, scTy)
        let seFn: u64 = DriverCapiRtCore.defineInternalFn(api, ct, "__al_str_eq", fty: DriverCapiRtCore.c4(api[13], ct[1], ps.rawPtr as u64, 2, 0))
        ca[0] = DriverCapiRtCore.c2(api[5], seFn, 0)
        ca[1] = DriverCapiRtCore.c2(api[5], seFn, 1)
        let cmp: u64 = DriverCapiRtCore.c6(api[57], b, scTy, scFn, ca.rawPtr as u64, 2, empty)
        let _r1: u64 = DriverCapiRtCore.c2(api[55], b, DriverCapiRtCore.c5(api[45], b, 32, cmp, DriverCapiRtCore.c3(api[24], ct[4], 0, 0), empty))

        let szTy: u64 = is32 ? ct[4] : ct[5]
        ps[0] = ct[6]
        ps[1] = ct[6]
        ps[2] = szTy
        let mcTy: u64 = DriverCapiRtCore.c4(api[13], ct[4], ps.rawPtr as u64, 3, 0)
        let mcFn: u64 = DriverCapiRtCore.c3(api[10], ct[18], "memcmp" as u64, mcTy)
        ps[0] = ct[6]
        ps[1] = ct[5]
        ps[2] = ct[6]
        ps[3] = ct[5]
        let beFn: u64 = DriverCapiRtCore.defineInternalFn(api, ct, "__al_bytes_eq", fty: DriverCapiRtCore.c4(api[13], ct[1], ps.rawPtr as u64, 4, 0))
        let aPtr: u64 = DriverCapiRtCore.c2(api[5], beFn, 0)
        let aLen: u64 = DriverCapiRtCore.c2(api[5], beFn, 1)
        let bPtr: u64 = DriverCapiRtCore.c2(api[5], beFn, 2)
        let bLen: u64 = DriverCapiRtCore.c2(api[5], beFn, 3)
        let bbLenOk: u64 = DriverCapiRtCore.c3(api[4], ct[17], beFn, "lenok" as u64)
        let bbCmp: u64 = DriverCapiRtCore.c3(api[4], ct[17], beFn, "docmp" as u64)
        let bbFalse: u64 = DriverCapiRtCore.c3(api[4], ct[17], beFn, "no" as u64)
        let bbTrue: u64 = DriverCapiRtCore.c3(api[4], ct[17], beFn, "yes" as u64)
        let sameLen: u64 = DriverCapiRtCore.c5(api[45], b, 32, aLen, bLen, empty)
        let _br1: u64 = DriverCapiRtCore.c4(api[54], b, sameLen, bbLenOk, bbFalse)
        let _p1: u64 = DriverCapiRtCore.c2(api[3], b, bbLenOk)
        let isZ: u64 = DriverCapiRtCore.c5(api[45], b, 32, aLen, DriverCapiRtCore.c3(api[24], ct[5], 0, 0), empty)
        let _br2: u64 = DriverCapiRtCore.c4(api[54], b, isZ, bbTrue, bbCmp)
        let _p2: u64 = DriverCapiRtCore.c2(api[3], b, bbCmp)
        ca[0] = aPtr
        ca[1] = bPtr
        ca[2] = is32 ? DriverCapiRtCore.c4(api[47], b, aLen, ct[4], empty) : aLen
        let mres: u64 = DriverCapiRtCore.c6(api[57], b, mcTy, mcFn, ca.rawPtr as u64, 3, empty)
        let _r2: u64 = DriverCapiRtCore.c2(api[55], b, DriverCapiRtCore.c5(api[45], b, 32, mres, DriverCapiRtCore.c3(api[24], ct[4], 0, 0), empty))
        let _p3: u64 = DriverCapiRtCore.c2(api[3], b, bbFalse)
        let _r3: u64 = DriverCapiRtCore.c2(api[55], b, DriverCapiRtCore.c3(api[24], ct[1], 0, 0))
        let _p4: u64 = DriverCapiRtCore.c2(api[3], b, bbTrue)
        let _r4: u64 = DriverCapiRtCore.c2(api[55], b, DriverCapiRtCore.c3(api[24], ct[1], 1, 0))
    }

    /// Emits `UnsafeRawBuffer__alloc`, `realloc`, and `free` instrumented with live bench allocation counters.
    pub static fun initRawBufAllocAndStride(
        _ api: Span<u64>, _ ct: Span<u64>, _ bgs: Span<u64>, calTy: u64, calFn: u64, frTy: u64, frFn: u64, is32: bool
    ) {
        let empty: u64 = ""
        let szTy: u64 = is32 ? ct[4] : ct[5]
        var ps = Span<u64>(stack: 4)
        var ca = Span<u64>(stack: 4)
        ps[0] = ct[5]
        let af: u64 = DriverCapiRtCore.defineInternalFn(api, ct, "UnsafeRawBuffer__alloc", fty: DriverCapiRtCore.c4(api[13], ct[5], ps.rawPtr as u64, 1, 0))
        ca[0] = DriverCapiRtCore.c2(api[5], af, 0)
        ca[1] = DriverCapiRtCore.c3(api[24], ct[5], 1, 0)
        DriverCapiRtBench.emitRecordAlloc(api, ct, bgs, bytesVal: ca[0])
        let ap: u64 = DriverCapiRtCore.c6(api[57], ct[19], calTy, calFn, ca.rawPtr as u64, 2, empty)
        let _ra: u64 = DriverCapiRtCore.c2(api[55], ct[19], DriverCapiRtCore.c4(api[48], ct[19], ap, ct[5], empty))
        ps[0] = ct[6]
        ps[1] = szTy
        let reaCTy: u64 = DriverCapiRtCore.c4(api[13], ct[6], ps.rawPtr as u64, 2, 0)
        let reaCFn: u64 = DriverCapiRtCore.c3(api[10], ct[18], "realloc" as u64, reaCTy)
        ps[0] = ct[5]
        ps[1] = ct[5]
        let rf: u64 = DriverCapiRtCore.defineInternalFn(api, ct, "UnsafeRawBuffer__realloc", fty: DriverCapiRtCore.c4(api[13], ct[5], ps.rawPtr as u64, 2, 0))
        ca[0] = DriverCapiRtCore.c4(api[49], ct[19], DriverCapiRtCore.c2(api[5], rf, 0), ct[6], empty)
        let rSz: u64 = DriverCapiRtCore.c2(api[5], rf, 1)
        ca[1] = is32 ? DriverCapiRtCore.c4(api[47], ct[19], rSz, ct[4], empty) : rSz
        let rp: u64 = DriverCapiRtCore.c6(api[57], ct[19], reaCTy, reaCFn, ca.rawPtr as u64, 2, empty)
        let _rr: u64 = DriverCapiRtCore.c2(api[55], ct[19], DriverCapiRtCore.c4(api[48], ct[19], rp, ct[5], empty))
        let ff: u64 = DriverCapiRtCore.defineInternalFn(api, ct, "UnsafeRawBuffer__free", fty: DriverCapiRtCore.c4(api[13], ct[0], ps.rawPtr as u64, 1, 0))
        DriverCapiRtBench.emitRecordFree(api, ct, bgs)
        ca[0] = DriverCapiRtCore.c4(api[49], ct[19], DriverCapiRtCore.c2(api[5], ff, 0), ct[6], empty)
        let _cf: u64 = DriverCapiRtCore.c6(api[57], ct[19], frTy, frFn, ca.rawPtr as u64, 1, empty)
        let _rv: u64 = DriverCapiRtCore.c1(api[56], ct[19])
    }
}
