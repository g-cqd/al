/// Pure-`al` string interpolation runtime helpers (`compiler/driver/al_pure_capi_rt_interp.al`).
///
/// Emits self-contained internal LLVM functions for `"\(expr)"` and `"""...\(expr)..."""`:
/// - `@__al_interp_new() -> %al_span` (`{ ptr, i64 }` buffer with `ptr = calloc(4096, 1)`, `len = 0`)
/// - `@__al_interp_bytes(%al_span s, ptr p, i64 n) -> %al_span` (appends `n` bytes via `memcpy`, clamping safely to `4095` + NUL!)
/// - `@__al_interp_cstr(%al_span s, ptr p) -> %al_span` (`strlen(p)` + `__al_interp_bytes`)
/// - `@__al_interp_i64(%al_span s, i64 v) -> %al_span` (`snprintf("%lld")` + `__al_interp_bytes`)
/// - `@__al_interp_u64(%al_span s, i64 v) -> %al_span` (`snprintf("%llu")` + `__al_interp_bytes`)
/// - `@__al_interp_f64(%al_span s, double v) -> %al_span` (`snprintf("%.6g")` + `__al_interp_bytes`)
/// - `@__al_interp_bool(%al_span s, i1 v) -> %al_span` (appends `"true"` / `"false"`)
///
/// Zero external `std/` imports required — works in EVERY `.al` module and auto-frees at scope exit via `llvm_raii`!
mod compiler.driver.al_pure_capi_rt_interp

use compiler.driver.al_pure_capi_rt_core

pub struct PureCapiRtInterp {
    private static fun makeFmtGlobal(_ api: Span<u64>, _ ct: Span<u64>, _ name: Str, _ text: Str, len: u64) -> u64 {
        let g: u64 = PureCapiRtCore.c3(api[27], ct[18], PureCapiRtCore.c2(api[23], ct[2], len +% 1), unsafe { UnsafeRawBuffer.pointerToU64(name) })
        let _l: u64 = PureCapiRtCore.c2(api[6], g, 9)
        let _c: u64 = PureCapiRtCore.c2(api[29], g, 1)
        let _i: u64 = PureCapiRtCore.c2(api[28], g, PureCapiRtCore.c4(api[30], ct[17], unsafe { UnsafeRawBuffer.pointerToU64(text) }, len, 0))
        g
    }

    private static fun emitNewAndBytes(_ api: Span<u64>, _ ct: Span<u64>, calTy: u64, calFn: u64, outFns: inout Span<u64>) {
        let empty: u64 = unsafe { UnsafeRawBuffer.pointerToU64("") }
        let b: u64 = ct[19]
        var ps = Span<u64>(stack: 4)
        var ca = Span<u64>(stack: 4)
        // __al_interp_new() -> %al_span { calloc(4096, 1), 0 }
        let newTy: u64 = PureCapiRtCore.c4(api[13], ct[7], 0, 0, 0)
        let _nf: u64 = PureCapiRtCore.defineInternalFn(api, ct, "__al_interp_new", fty: newTy)
        ca[0] = PureCapiRtCore.c3(api[24], ct[5], 4096, 0)
        ca[1] = PureCapiRtCore.c3(api[24], ct[5], 1, 0)
        let p: u64 = PureCapiRtCore.c6(api[57], b, calTy, calFn, unsafe { UnsafeRawBuffer.pointerToU64(ca.ptr) }, 2, empty)
        let s0: u64 = PureCapiRtCore.c5(api[52], b, PureCapiRtCore.c1(api[26], ct[7]), p, 0, empty)
        let s1: u64 = PureCapiRtCore.c5(api[52], b, s0, PureCapiRtCore.c3(api[24], ct[5], 0, 0), 1, empty)
        let _r0: u64 = PureCapiRtCore.c2(api[55], b, s1)

        // declare ptr @memcpy(ptr, ptr, i64)
        ps[0] = ct[6]
        ps[1] = ct[6]
        ps[2] = ct[5]
        let mcTy: u64 = PureCapiRtCore.c4(api[13], ct[6], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 3, 0)
        let mcFn: u64 = PureCapiRtCore.c3(api[10], ct[18], unsafe { UnsafeRawBuffer.pointerToU64("memcpy") }, mcTy)

        // __al_interp_bytes(%al_span s, ptr src, i64 n) -> %al_span
        ps[0] = ct[7]
        ps[1] = ct[6]
        ps[2] = ct[5]
        let byTy: u64 = PureCapiRtCore.c4(api[13], ct[7], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 3, 0)
        let byFn: u64 = PureCapiRtCore.defineInternalFn(api, ct, "__al_interp_bytes", fty: byTy)
        let sp: u64 = PureCapiRtCore.c2(api[5], byFn, 0)
        let srcP: u64 = PureCapiRtCore.c2(api[5], byFn, 1)
        let nIn: u64 = PureCapiRtCore.c2(api[5], byFn, 2)
        let dstBase: u64 = PureCapiRtCore.c4(api[51], b, sp, 0, empty)
        let curLen: u64 = PureCapiRtCore.c4(api[51], b, sp, 1, empty)
        let capMax: u64 = PureCapiRtCore.c3(api[24], ct[5], 4095, 0)
        let rem: u64 = PureCapiRtCore.c4(api[36], b, capMax, curLen, empty)
        let fits: u64 = PureCapiRtCore.c5(api[45], b, 37, nIn, rem, empty)
        let take: u64 = PureCapiRtCore.c5(api[61], b, fits, nIn, rem, empty)
        let isZ: u64 = PureCapiRtCore.c5(api[45], b, 32, take, PureCapiRtCore.c3(api[24], ct[5], 0, 0), empty)
        let bbCopy: u64 = PureCapiRtCore.c3(api[4], ct[17], byFn, unsafe { UnsafeRawBuffer.pointerToU64("cp") })
        let bbDone: u64 = PureCapiRtCore.c3(api[4], ct[17], byFn, unsafe { UnsafeRawBuffer.pointerToU64("dn") })
        let _br: u64 = PureCapiRtCore.c4(api[54], b, isZ, bbDone, bbCopy)
        let _pc: u64 = PureCapiRtCore.c2(api[3], b, bbCopy)
        ca[0] = curLen
        let dstAt: u64 = PureCapiRtCore.c6(api[50], b, ct[2], dstBase, unsafe { UnsafeRawBuffer.pointerToU64(ca.ptr) }, 1, empty)
        ca[0] = dstAt
        ca[1] = srcP
        ca[2] = take
        let _mc: u64 = PureCapiRtCore.c6(api[57], b, mcTy, mcFn, unsafe { UnsafeRawBuffer.pointerToU64(ca.ptr) }, 3, empty)
        let newLen: u64 = PureCapiRtCore.c4(api[35], b, curLen, take, empty)
        ca[0] = newLen
        let nulP: u64 = PureCapiRtCore.c6(api[50], b, ct[2], dstBase, unsafe { UnsafeRawBuffer.pointerToU64(ca.ptr) }, 1, empty)
        let _sn: u64 = PureCapiRtCore.c3(api[34], b, PureCapiRtCore.c3(api[24], ct[2], 0, 0), nulP)
        let _r1: u64 = PureCapiRtCore.c2(api[55], b, PureCapiRtCore.c5(api[52], b, sp, newLen, 1, empty))
        let _pd: u64 = PureCapiRtCore.c2(api[3], b, bbDone)
        let _r2: u64 = PureCapiRtCore.c2(api[55], b, sp)
        outFns[0] = byTy
        outFns[1] = byFn
    }

    private static fun emitScalarFormatters(_ api: Span<u64>, _ ct: Span<u64>, byTy: u64, byFn: u64) {
        let empty: u64 = unsafe { UnsafeRawBuffer.pointerToU64("") }
        let b: u64 = ct[19]
        var ps = Span<u64>(stack: 4)
        var ca = Span<u64>(stack: 4)
        // declare i64 @strlen(ptr) & i32 @snprintf(ptr, i64, ptr, ...)
        ps[0] = ct[6]
        let slTy: u64 = PureCapiRtCore.c4(api[13], ct[5], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 1, 0)
        let slFn: u64 = PureCapiRtCore.c3(api[10], ct[18], unsafe { UnsafeRawBuffer.pointerToU64("strlen") }, slTy)
        ps[0] = ct[6]
        ps[1] = ct[5]
        ps[2] = ct[6]
        let snTy: u64 = PureCapiRtCore.c4(api[13], ct[4], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 3, 1)
        let snFn: u64 = PureCapiRtCore.c3(api[10], ct[18], unsafe { UnsafeRawBuffer.pointerToU64("snprintf") }, snTy)

        // __al_interp_cstr(%al_span s, ptr p) -> %al_span
        ps[0] = ct[7]
        ps[1] = ct[6]
        let csFn: u64 = PureCapiRtCore.defineInternalFn(api, ct, "__al_interp_cstr", fty: PureCapiRtCore.c4(api[13], ct[7], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 2, 0))
        ca[0] = PureCapiRtCore.c2(api[5], csFn, 1)
        let cLen: u64 = PureCapiRtCore.c6(api[57], b, slTy, slFn, unsafe { UnsafeRawBuffer.pointerToU64(ca.ptr) }, 1, empty)
        ca[0] = PureCapiRtCore.c2(api[5], csFn, 0)
        ca[1] = PureCapiRtCore.c2(api[5], csFn, 1)
        ca[2] = cLen
        let _rcs: u64 = PureCapiRtCore.c2(api[55], b, PureCapiRtCore.c6(api[57], b, byTy, byFn, unsafe { UnsafeRawBuffer.pointerToU64(ca.ptr) }, 3, empty))

        let fmtI: u64 = PureCapiRtInterp.makeFmtGlobal(api, ct, ".al_ifmt_i", "%lld", len: 4)
        let fmtU: u64 = PureCapiRtInterp.makeFmtGlobal(api, ct, ".al_ifmt_u", "%llu", len: 4)
        let fmtF: u64 = PureCapiRtInterp.makeFmtGlobal(api, ct, ".al_ifmt_f", "%.6g", len: 4)
        let fmtFx: u64 = PureCapiRtInterp.makeFmtGlobal(api, ct, ".al_ifmt_fx", "%.*f", len: 4)
        let sTrue: u64 = PureCapiRtInterp.makeFmtGlobal(api, ct, ".al_ifmt_t", "true", len: 4)
        let sFalse: u64 = PureCapiRtInterp.makeFmtGlobal(api, ct, ".al_ifmt_fa", "false", len: 5)
        PureCapiRtInterp.emitOneSnprintf(api, ct, name: "__al_interp_i64", valTy: ct[5], fmtG: fmtI, snTy: snTy, snFn: snFn, byTy: byTy, byFn: byFn)
        PureCapiRtInterp.emitOneSnprintf(api, ct, name: "__al_interp_u64", valTy: ct[5], fmtG: fmtU, snTy: snTy, snFn: snFn, byTy: byTy, byFn: byFn)
        PureCapiRtInterp.emitOneSnprintf(api, ct, name: "__al_interp_f64", valTy: ct[25], fmtG: fmtF, snTy: snTy, snFn: snFn, byTy: byTy, byFn: byFn)
        PureCapiRtInterp.emitFixedSnprintf(api, ct, fmtG: fmtFx, snTy: snTy, snFn: snFn, byTy: byTy, byFn: byFn)

        // __al_interp_bool(%al_span s, i1 v) -> %al_span
        ps[0] = ct[7]
        ps[1] = ct[1]
        let bf: u64 = PureCapiRtCore.defineInternalFn(api, ct, "__al_interp_bool", fty: PureCapiRtCore.c4(api[13], ct[7], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 2, 0))
        let bv: u64 = PureCapiRtCore.c2(api[5], bf, 1)
        ca[0] = PureCapiRtCore.c2(api[5], bf, 0)
        ca[1] = PureCapiRtCore.c5(api[61], b, bv, sTrue, sFalse, empty)
        ca[2] = PureCapiRtCore.c5(api[61], b, bv, PureCapiRtCore.c3(api[24], ct[5], 4, 0), PureCapiRtCore.c3(api[24], ct[5], 5, 0), empty)
        let _rb: u64 = PureCapiRtCore.c2(api[55], b, PureCapiRtCore.c6(api[57], b, byTy, byFn, unsafe { UnsafeRawBuffer.pointerToU64(ca.ptr) }, 3, empty))
    }

    private static fun emitOneSnprintf(
        _ api: Span<u64>, _ ct: Span<u64>, name: Str, valTy: u64, fmtG: u64,
        snTy: u64, snFn: u64, byTy: u64, byFn: u64
    ) {
        let empty: u64 = unsafe { UnsafeRawBuffer.pointerToU64("") }
        let b: u64 = ct[19]
        var ps = Span<u64>(stack: 2)
        var ca = Span<u64>(stack: 4)
        ps[0] = ct[7]
        ps[1] = valTy
        let f: u64 = PureCapiRtCore.defineInternalFn(api, ct, name, fty: PureCapiRtCore.c4(api[13], ct[7], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 2, 0))
        let buf: u64 = PureCapiRtCore.c4(api[32], b, ct[2], PureCapiRtCore.c3(api[24], ct[5], 64, 0), empty)
        ca[0] = buf
        ca[1] = PureCapiRtCore.c3(api[24], ct[5], 64, 0)
        ca[2] = fmtG
        ca[3] = PureCapiRtCore.c2(api[5], f, 1)
        let n32: u64 = PureCapiRtCore.c6(api[57], b, snTy, snFn, unsafe { UnsafeRawBuffer.pointerToU64(ca.ptr) }, 4, empty)
        let pos: u64 = PureCapiRtCore.c5(api[45], b, 38, n32, PureCapiRtCore.c3(api[24], ct[4], 0, 0), empty)
        let safeN: u64 = PureCapiRtCore.c5(api[61], b, pos, PureCapiRtCore.c4(api[46], b, n32, ct[5], empty), PureCapiRtCore.c3(api[24], ct[5], 0, 0), empty)
        ca[0] = PureCapiRtCore.c2(api[5], f, 0)
        ca[1] = buf
        ca[2] = safeN
        let _r: u64 = PureCapiRtCore.c2(api[55], b, PureCapiRtCore.c6(api[57], b, byTy, byFn, unsafe { UnsafeRawBuffer.pointerToU64(ca.ptr) }, 3, empty))
    }

    private static fun emitFixedSnprintf(
        _ api: Span<u64>, _ ct: Span<u64>, fmtG: u64,
        snTy: u64, snFn: u64, byTy: u64, byFn: u64
    ) {
        let empty: u64 = unsafe { UnsafeRawBuffer.pointerToU64("") }
        let b: u64 = ct[19]
        var ps = Span<u64>(stack: 3)
        var ca = Span<u64>(stack: 5)
        ps[0] = ct[7]
        ps[1] = ct[25]
        ps[2] = ct[4]
        let f: u64 = PureCapiRtCore.defineInternalFn(api, ct, "__al_interp_f64_fixed", fty: PureCapiRtCore.c4(api[13], ct[7], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 3, 0))
        let buf: u64 = PureCapiRtCore.c4(api[32], b, ct[2], PureCapiRtCore.c3(api[24], ct[5], 64, 0), empty)
        ca[0] = buf
        ca[1] = PureCapiRtCore.c3(api[24], ct[5], 64, 0)
        ca[2] = fmtG
        ca[3] = PureCapiRtCore.c2(api[5], f, 2)
        ca[4] = PureCapiRtCore.c2(api[5], f, 1)
        let n32: u64 = PureCapiRtCore.c6(api[57], b, snTy, snFn, unsafe { UnsafeRawBuffer.pointerToU64(ca.ptr) }, 5, empty)
        let pos: u64 = PureCapiRtCore.c5(api[45], b, 38, n32, PureCapiRtCore.c3(api[24], ct[4], 0, 0), empty)
        let safeN: u64 = PureCapiRtCore.c5(api[61], b, pos, PureCapiRtCore.c4(api[46], b, n32, ct[5], empty), PureCapiRtCore.c3(api[24], ct[5], 0, 0), empty)
        ca[0] = PureCapiRtCore.c2(api[5], f, 0)
        ca[1] = buf
        ca[2] = safeN
        let _r: u64 = PureCapiRtCore.c2(api[55], b, PureCapiRtCore.c6(api[57], b, byTy, byFn, unsafe { UnsafeRawBuffer.pointerToU64(ca.ptr) }, 3, empty))
    }

    private static fun emitAsyncJoinAndDrop(_ api: Span<u64>, _ ct: Span<u64>, pjTy: u64, pjFn: u64, frTy: u64, frFn: u64) {
        let empty: u64 = unsafe { UnsafeRawBuffer.pointerToU64("") }
        let b: u64 = ct[19]
        var ps = Span<u64>(stack: 2)
        var ca = Span<u64>(stack: 2)
        // __al_async_join(ptr %ctx) -> i64 (`if ctx[0] != 0 { pthread_join(ctx[0], null); ctx[0] = 0 }; ret ctx[1]`)
        // Idempotent! Repeated `await x` / reads return cached `ctx[1]` safely without double-join or UAF.
        ps[0] = ct[6]
        let jf: u64 = PureCapiRtCore.defineInternalFn(api, ct, "__al_async_join", fty: PureCapiRtCore.c4(api[13], ct[5], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 1, 0))
        let ctxP: u64 = PureCapiRtCore.c2(api[5], jf, 0)
        let tid: u64 = PureCapiRtCore.c4(api[33], b, ct[5], ctxP, empty)
        let bbJoin: u64 = PureCapiRtCore.c3(api[4], ct[17], jf, unsafe { UnsafeRawBuffer.pointerToU64("join") })
        let bbDone: u64 = PureCapiRtCore.c3(api[4], ct[17], jf, unsafe { UnsafeRawBuffer.pointerToU64("done") })
        let needJoin: u64 = PureCapiRtCore.c5(api[45], b, 33, tid, PureCapiRtCore.c3(api[24], ct[5], 0, 0), empty)
        let _br0: u64 = PureCapiRtCore.c4(api[54], b, needJoin, bbJoin, bbDone)
        let _p1: u64 = PureCapiRtCore.c2(api[3], b, bbJoin)
        ca[0] = tid
        ca[1] = PureCapiRtCore.c1(api[25], ct[6])
        let _jc: u64 = PureCapiRtCore.c6(api[57], b, pjTy, pjFn, unsafe { UnsafeRawBuffer.pointerToU64(ca.ptr) }, 2, empty)
        let _z0: u64 = PureCapiRtCore.c3(api[34], b, PureCapiRtCore.c3(api[24], ct[5], 0, 0), ctxP)
        let _br1: u64 = PureCapiRtCore.c2(api[53], b, bbDone)
        let _p2: u64 = PureCapiRtCore.c2(api[3], b, bbDone)
        ca[0] = PureCapiRtCore.c3(api[24], ct[5], 1, 0)
        let resP: u64 = PureCapiRtCore.c6(api[50], b, ct[5], ctxP, unsafe { UnsafeRawBuffer.pointerToU64(ca.ptr) }, 1, empty)
        let _rj: u64 = PureCapiRtCore.c2(api[55], b, PureCapiRtCore.c4(api[33], b, ct[5], resP, empty))

        // __al_async_drop(ptr %ctx) -> void (`__al_async_join(ctx); free(ctx)`) — RAII scope-exit structured-concurrency cleanup!
        let jTy: u64 = PureCapiRtCore.c4(api[13], ct[5], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 1, 0)
        let df: u64 = PureCapiRtCore.defineInternalFn(api, ct, "__al_async_drop", fty: PureCapiRtCore.c4(api[13], ct[0], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 1, 0))
        ca[0] = PureCapiRtCore.c2(api[5], df, 0)
        let _dj: u64 = PureCapiRtCore.c6(api[57], b, jTy, jf, unsafe { UnsafeRawBuffer.pointerToU64(ca.ptr) }, 1, empty)
        let _df: u64 = PureCapiRtCore.c6(api[57], b, frTy, frFn, unsafe { UnsafeRawBuffer.pointerToU64(ca.ptr) }, 1, empty)
        let _rd: u64 = PureCapiRtCore.c1(api[56], b)
    }

    private static fun emitTgJoinAndFree(
        _ api: Span<u64>, _ ct: Span<u64>, tgF: u64, nArg: u64, buf: u64, iSlot: u64,
        bbJC: u64, bbDone: u64, pjTy: u64, pjFn: u64, frTy: u64, frFn: u64
    ) {
        let empty: u64 = unsafe { UnsafeRawBuffer.pointerToU64("") }
        let b: u64 = ct[19]
        var ca = Span<u64>(stack: 2)
        let c0: u64 = PureCapiRtCore.c3(api[24], ct[5], 0, 0)
        let c1: u64 = PureCapiRtCore.c3(api[24], ct[5], 1, 0)
        let c3: u64 = PureCapiRtCore.c3(api[24], ct[5], 3, 0)
        let bbJL: u64 = PureCapiRtCore.c3(api[4], ct[17], tgF, unsafe { UnsafeRawBuffer.pointerToU64("tg_jl") })
        let bbJB: u64 = PureCapiRtCore.c3(api[4], ct[17], tgF, unsafe { UnsafeRawBuffer.pointerToU64("tg_jb") })
        let bbJJ: u64 = PureCapiRtCore.c3(api[4], ct[17], tgF, unsafe { UnsafeRawBuffer.pointerToU64("tg_jj") })
        let bbJN: u64 = PureCapiRtCore.c3(api[4], ct[17], tgF, unsafe { UnsafeRawBuffer.pointerToU64("tg_jn") })
        let bbFr: u64 = PureCapiRtCore.c3(api[4], ct[17], tgF, unsafe { UnsafeRawBuffer.pointerToU64("tg_fr") })
        let _p5: u64 = PureCapiRtCore.c2(api[3], b, bbJC)
        let _si2: u64 = PureCapiRtCore.c3(api[34], b, c0, iSlot)
        let _br6: u64 = PureCapiRtCore.c2(api[53], b, bbJL)
        let _p6: u64 = PureCapiRtCore.c2(api[3], b, bbJL)
        let iv1: u64 = PureCapiRtCore.c4(api[33], b, ct[5], iSlot, empty)
        let _br7: u64 = PureCapiRtCore.c4(api[54], b, PureCapiRtCore.c5(api[45], b, 36, iv1, nArg, empty), bbJB, bbFr)
        let _p7: u64 = PureCapiRtCore.c2(api[3], b, bbJB)
        ca[0] = PureCapiRtCore.c4(api[37], b, iv1, c3, empty)
        let jtP: u64 = PureCapiRtCore.c6(api[50], b, ct[5], buf, unsafe { UnsafeRawBuffer.pointerToU64(ca.ptr) }, 1, empty)
        let tidV: u64 = PureCapiRtCore.c4(api[33], b, ct[5], jtP, empty)
        let _br8: u64 = PureCapiRtCore.c4(api[54], b, PureCapiRtCore.c5(api[45], b, 33, tidV, c0, empty), bbJJ, bbJN)
        let _p8: u64 = PureCapiRtCore.c2(api[3], b, bbJJ)
        ca[0] = tidV
        ca[1] = PureCapiRtCore.c1(api[25], ct[6])
        let _jr: u64 = PureCapiRtCore.c6(api[57], b, pjTy, pjFn, unsafe { UnsafeRawBuffer.pointerToU64(ca.ptr) }, 2, empty)
        let _br9: u64 = PureCapiRtCore.c2(api[53], b, bbJN)
        let _p9: u64 = PureCapiRtCore.c2(api[3], b, bbJN)
        let _si3: u64 = PureCapiRtCore.c3(api[34], b, PureCapiRtCore.c4(api[35], b, iv1, c1, empty), iSlot)
        let _br10: u64 = PureCapiRtCore.c2(api[53], b, bbJL)
        let _p10: u64 = PureCapiRtCore.c2(api[3], b, bbFr)
        ca[0] = buf
        let _fr: u64 = PureCapiRtCore.c6(api[57], b, frTy, frFn, unsafe { UnsafeRawBuffer.pointerToU64(ca.ptr) }, 1, empty)
        let _br11: u64 = PureCapiRtCore.c2(api[53], b, bbDone)
        let _p11: u64 = PureCapiRtCore.c2(api[3], b, bbDone)
        let _rd: u64 = PureCapiRtCore.c1(api[56], b)
    }

    /// Declares Darwin `os_unfair_lock_{lock,unlock}` and emits POSIX pthread `__al_tg_run(i64 %n, ptr %fn, ptr %cap)`.
    private static fun emitTaskGroupRuntime(
        _ api: Span<u64>, _ ct: Span<u64>, calTy: u64, calFn: u64, frTy: u64, frFn: u64,
        pcTy: u64, pcFn: u64, pjTy: u64, pjFn: u64
    ) {
        let empty: u64 = unsafe { UnsafeRawBuffer.pointerToU64("") }
        let b: u64 = ct[19]
        var ps = Span<u64>(stack: 4)
        var ca = Span<u64>(stack: 4)
        ps[0] = ct[6]
        let lkTy: u64 = PureCapiRtCore.c4(api[13], ct[0], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 1, 0)
        let _lk0: u64 = PureCapiRtCore.c3(api[10], ct[18], unsafe { UnsafeRawBuffer.pointerToU64("os_unfair_lock_lock") }, lkTy)
        let _lk1: u64 = PureCapiRtCore.c3(api[10], ct[18], unsafe { UnsafeRawBuffer.pointerToU64("os_unfair_lock_unlock") }, lkTy)
        let fnTy: u64 = PureCapiRtCore.c4(api[13], ct[6], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 1, 0)
        ps[0] = ct[5]
        ps[1] = ct[6]
        ps[2] = ct[6]
        let tgF: u64 = PureCapiRtCore.defineInternalFn(api, ct, "__al_tg_run", fty: PureCapiRtCore.c4(api[13], ct[0], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 3, 0))
        let nArg: u64 = PureCapiRtCore.c2(api[5], tgF, 0)
        let fnArg: u64 = PureCapiRtCore.c2(api[5], tgF, 1)
        let capArg: u64 = PureCapiRtCore.c2(api[5], tgF, 2)
        let c0: u64 = PureCapiRtCore.c3(api[24], ct[5], 0, 0)
        let c1: u64 = PureCapiRtCore.c3(api[24], ct[5], 1, 0)
        let c2: u64 = PureCapiRtCore.c3(api[24], ct[5], 2, 0)
        let c3: u64 = PureCapiRtCore.c3(api[24], ct[5], 3, 0)
        let bbAlloc: u64 = PureCapiRtCore.c3(api[4], ct[17], tgF, unsafe { UnsafeRawBuffer.pointerToU64("tg_al") })
        let bbDone: u64 = PureCapiRtCore.c3(api[4], ct[17], tgF, unsafe { UnsafeRawBuffer.pointerToU64("tg_dn") })
        let _br0: u64 = PureCapiRtCore.c4(api[54], b, PureCapiRtCore.c5(api[45], b, 38, nArg, c0, empty), bbAlloc, bbDone)
        let _p0: u64 = PureCapiRtCore.c2(api[3], b, bbAlloc)
        ca[0] = nArg
        ca[1] = PureCapiRtCore.c3(api[24], ct[5], 24, 0)
        let buf: u64 = PureCapiRtCore.c6(api[57], b, calTy, calFn, unsafe { UnsafeRawBuffer.pointerToU64(ca.ptr) }, 2, empty)
        let iSlot: u64 = PureCapiRtCore.c3(api[31], b, ct[5], empty)
        let _si0: u64 = PureCapiRtCore.c3(api[34], b, c0, iSlot)
        let bbSC: u64 = PureCapiRtCore.c3(api[4], ct[17], tgF, unsafe { UnsafeRawBuffer.pointerToU64("tg_sc") })
        let bbSB: u64 = PureCapiRtCore.c3(api[4], ct[17], tgF, unsafe { UnsafeRawBuffer.pointerToU64("tg_sb") })
        let bbSF: u64 = PureCapiRtCore.c3(api[4], ct[17], tgF, unsafe { UnsafeRawBuffer.pointerToU64("tg_sf") })
        let bbSN: u64 = PureCapiRtCore.c3(api[4], ct[17], tgF, unsafe { UnsafeRawBuffer.pointerToU64("tg_sn") })
        let bbJC: u64 = PureCapiRtCore.c3(api[4], ct[17], tgF, unsafe { UnsafeRawBuffer.pointerToU64("tg_jc") })
        let _br1: u64 = PureCapiRtCore.c4(api[54], b, PureCapiRtCore.c5(api[45], b, 33, buf, PureCapiRtCore.c1(api[25], ct[6]), empty), bbSC, bbDone)
        let _p1: u64 = PureCapiRtCore.c2(api[3], b, bbSC)
        let iv0: u64 = PureCapiRtCore.c4(api[33], b, ct[5], iSlot, empty)
        let _br2: u64 = PureCapiRtCore.c4(api[54], b, PureCapiRtCore.c5(api[45], b, 36, iv0, nArg, empty), bbSB, bbJC)
        let _p2: u64 = PureCapiRtCore.c2(api[3], b, bbSB)
        let base0: u64 = PureCapiRtCore.c4(api[37], b, iv0, c3, empty)
        ca[0] = base0
        let tidP: u64 = PureCapiRtCore.c6(api[50], b, ct[5], buf, unsafe { UnsafeRawBuffer.pointerToU64(ca.ptr) }, 1, empty)
        ca[0] = PureCapiRtCore.c4(api[35], b, base0, c1, empty)
        let argP: u64 = PureCapiRtCore.c6(api[50], b, ct[5], buf, unsafe { UnsafeRawBuffer.pointerToU64(ca.ptr) }, 1, empty)
        ca[0] = PureCapiRtCore.c4(api[35], b, base0, c2, empty)
        let widP: u64 = PureCapiRtCore.c6(api[50], b, ct[5], buf, unsafe { UnsafeRawBuffer.pointerToU64(ca.ptr) }, 1, empty)
        let _st0: u64 = PureCapiRtCore.c3(api[34], b, capArg, argP)
        let _st1: u64 = PureCapiRtCore.c3(api[34], b, iv0, widP)
        ca[0] = tidP
        ca[1] = PureCapiRtCore.c1(api[25], ct[6])
        ca[2] = fnArg
        ca[3] = argP
        let rc: u64 = PureCapiRtCore.c6(api[57], b, pcTy, pcFn, unsafe { UnsafeRawBuffer.pointerToU64(ca.ptr) }, 4, empty)
        let _br3: u64 = PureCapiRtCore.c4(api[54], b, PureCapiRtCore.c5(api[45], b, 32, rc, PureCapiRtCore.c3(api[24], ct[4], 0, 0), empty), bbSN, bbSF)
        let _p3: u64 = PureCapiRtCore.c2(api[3], b, bbSF)
        let _st2: u64 = PureCapiRtCore.c3(api[34], b, c0, tidP)
        ca[0] = argP
        let _inl: u64 = PureCapiRtCore.c6(api[57], b, fnTy, fnArg, unsafe { UnsafeRawBuffer.pointerToU64(ca.ptr) }, 1, empty)
        let _br4: u64 = PureCapiRtCore.c2(api[53], b, bbSN)
        let _p4: u64 = PureCapiRtCore.c2(api[3], b, bbSN)
        let _si1: u64 = PureCapiRtCore.c3(api[34], b, PureCapiRtCore.c4(api[35], b, iv0, c1, empty), iSlot)
        let _br5: u64 = PureCapiRtCore.c2(api[53], b, bbSC)
        PureCapiRtInterp.emitTgJoinAndFree(api, ct, tgF: tgF, nArg: nArg, buf: buf, iSlot: iSlot, bbJC: bbJC, bbDone: bbDone, pjTy: pjTy, pjFn: pjFn, frTy: frTy, frFn: frFn)
    }

    /// Emits POSIX pthread structured-concurrency helpers (`__al_async_alloc`, `__al_async_spawn`, `__al_async_join`, `__al_async_drop`, `__al_async_span`).
    private static fun emitAsyncRuntime(_ api: Span<u64>, _ ct: Span<u64>, calTy: u64, calFn: u64, frTy: u64, frFn: u64) {
        let empty: u64 = unsafe { UnsafeRawBuffer.pointerToU64("") }
        let b: u64 = ct[19]
        var ps = Span<u64>(stack: 4)
        var ca = Span<u64>(stack: 4)
        ps[0] = ct[6]
        ps[1] = ct[6]
        ps[2] = ct[6]
        ps[3] = ct[6]
        let pcTy: u64 = PureCapiRtCore.c4(api[13], ct[4], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 4, 0)
        let pcFn: u64 = PureCapiRtCore.c3(api[10], ct[18], unsafe { UnsafeRawBuffer.pointerToU64("pthread_create") }, pcTy)
        ps[0] = ct[5]
        ps[1] = ct[6]
        let pjTy: u64 = PureCapiRtCore.c4(api[13], ct[4], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 2, 0)
        let pjFn: u64 = PureCapiRtCore.c3(api[10], ct[18], unsafe { UnsafeRawBuffer.pointerToU64("pthread_join") }, pjTy)

        let _af: u64 = PureCapiRtCore.defineInternalFn(api, ct, "__al_async_alloc", fty: PureCapiRtCore.c4(api[13], ct[6], 0, 0, 0))
        ca[0] = PureCapiRtCore.c3(api[24], ct[5], 64, 0)
        ca[1] = PureCapiRtCore.c3(api[24], ct[5], 8, 0)
        let _ra: u64 = PureCapiRtCore.c2(api[55], b, PureCapiRtCore.c6(api[57], b, calTy, calFn, unsafe { UnsafeRawBuffer.pointerToU64(ca.ptr) }, 2, empty))

        ps[0] = ct[6]
        ps[1] = ct[6]
        let sf: u64 = PureCapiRtCore.defineInternalFn(api, ct, "__al_async_spawn", fty: PureCapiRtCore.c4(api[13], ct[0], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 2, 0))
        let sCtx: u64 = PureCapiRtCore.c2(api[5], sf, 1)
        ca[0] = sCtx
        ca[1] = PureCapiRtCore.c1(api[25], ct[6])
        ca[2] = PureCapiRtCore.c2(api[5], sf, 0)
        ca[3] = sCtx
        let rc: u64 = PureCapiRtCore.c6(api[57], b, pcTy, pcFn, unsafe { UnsafeRawBuffer.pointerToU64(ca.ptr) }, 4, empty)
        // If `pthread_create` fails (`rc != 0`), clear `ctx[0]` so join never passes an invalid `pthread_t`.
        let bbOk: u64 = PureCapiRtCore.c3(api[4], ct[17], sf, unsafe { UnsafeRawBuffer.pointerToU64("sp_ok") })
        let bbFail: u64 = PureCapiRtCore.c3(api[4], ct[17], sf, unsafe { UnsafeRawBuffer.pointerToU64("sp_fail") })
        let _sbr: u64 = PureCapiRtCore.c4(api[54], b, PureCapiRtCore.c5(api[45], b, 32, rc, PureCapiRtCore.c3(api[24], ct[4], 0, 0), empty), bbOk, bbFail)
        let _pf: u64 = PureCapiRtCore.c2(api[3], b, bbFail)
        let _fz: u64 = PureCapiRtCore.c3(api[34], b, PureCapiRtCore.c3(api[24], ct[5], 0, 0), sCtx)
        let _fbr: u64 = PureCapiRtCore.c2(api[53], b, bbOk)
        let _po: u64 = PureCapiRtCore.c2(api[3], b, bbOk)
        let _rs: u64 = PureCapiRtCore.c1(api[56], b)

        PureCapiRtInterp.emitAsyncJoinAndDrop(api, ct, pjTy: pjTy, pjFn: pjFn, frTy: frTy, frFn: frFn)
        PureCapiRtInterp.emitTaskGroupRuntime(api, ct, calTy: calTy, calFn: calFn, frTy: frTy, frFn: frFn, pcTy: pcTy, pcFn: pcFn, pjTy: pjTy, pjFn: pjFn)

        ps[0] = ct[6]
        ps[1] = ct[5]
        let spf: u64 = PureCapiRtCore.defineInternalFn(api, ct, "__al_async_span", fty: PureCapiRtCore.c4(api[13], ct[7], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 2, 0))
        let s0: u64 = PureCapiRtCore.c5(api[52], b, PureCapiRtCore.c1(api[26], ct[7]), PureCapiRtCore.c2(api[5], spf, 0), 0, empty)
        let s1: u64 = PureCapiRtCore.c5(api[52], b, s0, PureCapiRtCore.c2(api[5], spf, 1), 1, empty)
        let _rsp: u64 = PureCapiRtCore.c2(api[55], b, s1)
        // __al_cls_set(i64 %id, ptr %ctx) & __al_cls_get(i64 %id) -> ptr (256-slot table for outlined closures!)
        let arrTy: u64 = PureCapiRtCore.c2(api[23], ct[6], 256)
        let clsTbl: u64 = PureCapiRtCore.c3(api[27], ct[18], arrTy, unsafe { UnsafeRawBuffer.pointerToU64("__al_cls_envs") })
        let _cg0: u64 = PureCapiRtCore.c2(api[6], clsTbl, 8)
        let _cg1: u64 = PureCapiRtCore.c2(api[28], clsTbl, PureCapiRtCore.c1(api[25], arrTy))
        ps[0] = ct[5]
        ps[1] = ct[6]
        let csf: u64 = PureCapiRtCore.defineInternalFn(api, ct, "__al_cls_set", fty: PureCapiRtCore.c4(api[13], ct[0], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 2, 0))
        ca[0] = PureCapiRtCore.c4(api[40], b, PureCapiRtCore.c2(api[5], csf, 0), PureCapiRtCore.c3(api[24], ct[5], 255, 0), empty)
        let sp0: u64 = PureCapiRtCore.c6(api[50], b, ct[6], clsTbl, unsafe { UnsafeRawBuffer.pointerToU64(ca.ptr) }, 1, empty)
        let _cs1: u64 = PureCapiRtCore.c3(api[34], b, PureCapiRtCore.c2(api[5], csf, 1), sp0)
        let _cs2: u64 = PureCapiRtCore.c1(api[56], b)
        let cgf: u64 = PureCapiRtCore.defineInternalFn(api, ct, "__al_cls_get", fty: PureCapiRtCore.c4(api[13], ct[6], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 1, 0))
        ca[0] = PureCapiRtCore.c4(api[40], b, PureCapiRtCore.c2(api[5], cgf, 0), PureCapiRtCore.c3(api[24], ct[5], 255, 0), empty)
        let gp0: u64 = PureCapiRtCore.c6(api[50], b, ct[6], clsTbl, unsafe { UnsafeRawBuffer.pointerToU64(ca.ptr) }, 1, empty)
        let _cg2: u64 = PureCapiRtCore.c2(api[55], b, PureCapiRtCore.c4(api[33], b, ct[6], gp0, empty))
    }

    /// Emits 128-bit saturating arithmetic helpers (`__al_uadd_sat_i128`, `__al_usub_sat_i128`, `__al_sadd_sat_i128`,
    /// `__al_ssub_sat_i128`, `__al_umul_sat_i128`, `__al_smul_sat_i128`) backed by LLVM's native overflow intrinsics.
    private static fun emitWideSatRuntime(_ api: Span<u64>, _ ct: Span<u64>) {
        let empty: u64 = unsafe { UnsafeRawBuffer.pointerToU64("") }
        let b: u64 = ct[19]
        let t128: u64 = ct[23]
        var ps = Span<u64>(stack: 2)
        var ca = Span<u64>(stack: 2)
        ps[0] = t128
        ps[1] = t128
        let binTy: u64 = PureCapiRtCore.c4(api[13], t128, unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 2, 0)
        // Direct LLVM saturating add/sub intrinsics (`@llvm.{u,s}{add,sub}.sat.i128`)
        for k in 0..4 {
            let fnName: Str = k == 0 ? "__al_uadd_sat_i128" : (k == 1 ? "__al_usub_sat_i128" : (k == 2 ? "__al_sadd_sat_i128" : "__al_ssub_sat_i128"))
            let intrName: Str = k == 0 ? "llvm.uadd.sat.i128" : (k == 1 ? "llvm.usub.sat.i128" : (k == 2 ? "llvm.sadd.sat.i128" : "llvm.ssub.sat.i128"))
            let intr: u64 = PureCapiRtCore.c3(api[10], ct[18], unsafe { UnsafeRawBuffer.pointerToU64(intrName) }, binTy)
            let f: u64 = PureCapiRtCore.defineInternalFn(api, ct, fnName, fty: binTy)
            ca[0] = PureCapiRtCore.c2(api[5], f, 0)
            ca[1] = PureCapiRtCore.c2(api[5], f, 1)
            let _r: u64 = PureCapiRtCore.c2(api[55], b, PureCapiRtCore.c6(api[57], b, binTy, intr, unsafe { UnsafeRawBuffer.pointerToU64(ca.ptr) }, 2, empty))
        }
        // Saturating mul via `@llvm.{u,s}mul.with.overflow.i128` -> literal `{ i128, i1 }`
        ps[0] = t128
        ps[1] = ct[1]
        let ovSt: u64 = PureCapiRtCore.c4(api[100], ct[17], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 2, 0)
        ps[0] = t128
        ps[1] = t128
        let ovFnTy: u64 = PureCapiRtCore.c4(api[13], ovSt, unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 2, 0)
        let uIntr: u64 = PureCapiRtCore.c3(api[10], ct[18], unsafe { UnsafeRawBuffer.pointerToU64("llvm.umul.with.overflow.i128") }, ovFnTy)
        let uf: u64 = PureCapiRtCore.defineInternalFn(api, ct, "__al_umul_sat_i128", fty: binTy)
        ca[0] = PureCapiRtCore.c2(api[5], uf, 0)
        ca[1] = PureCapiRtCore.c2(api[5], uf, 1)
        let uRes: u64 = PureCapiRtCore.c6(api[57], b, ovFnTy, uIntr, unsafe { UnsafeRawBuffer.pointerToU64(ca.ptr) }, 2, empty)
        let uVal: u64 = PureCapiRtCore.c4(api[51], b, uRes, 0, empty)
        let uOv: u64 = PureCapiRtCore.c4(api[51], b, uRes, 1, empty)
        let uMax: u64 = PureCapiRtCore.c3(api[24], t128, 0xFFFF_FFFF_FFFF_FFFF, 1)
        let _ru: u64 = PureCapiRtCore.c2(api[55], b, PureCapiRtCore.c5(api[61], b, uOv, uMax, uVal, empty))

        let sIntr: u64 = PureCapiRtCore.c3(api[10], ct[18], unsafe { UnsafeRawBuffer.pointerToU64("llvm.smul.with.overflow.i128") }, ovFnTy)
        let sf: u64 = PureCapiRtCore.defineInternalFn(api, ct, "__al_smul_sat_i128", fty: binTy)
        let sa: u64 = PureCapiRtCore.c2(api[5], sf, 0)
        let sb: u64 = PureCapiRtCore.c2(api[5], sf, 1)
        ca[0] = sa
        ca[1] = sb
        let sRes: u64 = PureCapiRtCore.c6(api[57], b, ovFnTy, sIntr, unsafe { UnsafeRawBuffer.pointerToU64(ca.ptr) }, 2, empty)
        let sVal: u64 = PureCapiRtCore.c4(api[51], b, sRes, 0, empty)
        let sOv: u64 = PureCapiRtCore.c4(api[51], b, sRes, 1, empty)
        // Sign of overflow = sign of `sa ^ sb`: negative -> `i128.min` (`1 << 127`), non-negative -> `i128.max` (`(1 << 127) - 1`).
        let sMin: u64 = PureCapiRtCore.c4(api[43], b, PureCapiRtCore.c3(api[24], t128, 1, 0), PureCapiRtCore.c3(api[24], t128, 127, 0), empty)
        let sMax: u64 = PureCapiRtCore.c4(api[36], b, sMin, PureCapiRtCore.c3(api[24], t128, 1, 0), empty)
        let isNeg: u64 = PureCapiRtCore.c5(api[45], b, 40, PureCapiRtCore.c4(api[42], b, sa, sb, empty), PureCapiRtCore.c3(api[24], t128, 0, 0), empty)
        let clamped: u64 = PureCapiRtCore.c5(api[61], b, isNeg, sMin, sMax, empty)
        let _rs: u64 = PureCapiRtCore.c2(api[55], b, PureCapiRtCore.c5(api[61], b, sOv, clamped, sVal, empty))
    }

    /// Initializes all 8 string interpolation runtime helpers + 5 POSIX pthread async & closure helpers + 6 wide-int sat helpers.
    pub static fun initInterp(_ api: Span<u64>, _ ct: Span<u64>, calTy: u64, calFn: u64, frTy: u64, frFn: u64) {
        var fns = Span<u64>(stack: 2)
        PureCapiRtInterp.emitNewAndBytes(api, ct, calTy: calTy, calFn: calFn, &fns)
        PureCapiRtInterp.emitScalarFormatters(api, ct, byTy: fns[0], byFn: fns[1])
        PureCapiRtInterp.emitAsyncRuntime(api, ct, calTy: calTy, calFn: calFn, frTy: frTy, frFn: frFn)
        PureCapiRtInterp.emitWideSatRuntime(api, ct)
    }
}
