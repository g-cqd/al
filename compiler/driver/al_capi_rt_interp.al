/// `al` string interpolation runtime helpers (`compiler/driver/al_capi_rt_interp.al`).
///
/// Emits self-contained internal LLVM functions for `"\(expr)"` and `"""...\(expr)..."""`:
/// - `@__al_interp_new() -> %al_span` (`{ ptr, i64 }` buffer with `ptr = calloc(4096, 1)`, `len = 0`)
/// - `@__al_interp_bytes(%al_span s, ptr p, i64 n) -> %al_span` (appends `n` bytes via `memcpy`, clamping safely to `4095` + NUL)
/// - `@__al_interp_cstr(%al_span s, ptr p) -> %al_span` (`strlen(p)` + `__al_interp_bytes`)
/// - `@__al_interp_i64(%al_span s, i64 v) -> %al_span` (`snprintf("%lld")` + `__al_interp_bytes`)
/// - `@__al_interp_u64(%al_span s, i64 v) -> %al_span` (`snprintf("%llu")` + `__al_interp_bytes`)
/// - `@__al_interp_f64(%al_span s, double v) -> %al_span` (`snprintf("%.6g")` + `__al_interp_bytes`)
/// - `@__al_interp_bool(%al_span s, i1 v) -> %al_span` (appends `"true"` / `"false"`)
///
/// Zero external `std/` imports required — works in EVERY `.al` module and auto-frees at scope exit via `llvm_raii`!
mod compiler.driver.al_capi_rt_interp

use compiler.driver.al_capi_rt_core

pub struct DriverCapiRtInterp {
    private static fun makeFmtGlobal(_ api: Span<u64>, _ ct: Span<u64>, _ name: Str, _ text: Str, len: u64) -> u64 {
        let g: u64 = DriverCapiRtCore.c3(api[27], ct[18], DriverCapiRtCore.c2(api[23], ct[2], len +% 1), name as u64)
        let _l: u64 = DriverCapiRtCore.c2(api[6], g, 9)
        let _c: u64 = DriverCapiRtCore.c2(api[29], g, 1)
        let _i: u64 = DriverCapiRtCore.c2(api[28], g, DriverCapiRtCore.c4(api[30], ct[17], text as u64, len, 0))
        g
    }

    private static fun emitNewAndBytes(_ api: Span<u64>, _ ct: Span<u64>, calTy: u64, calFn: u64, is32: bool, outFns: inout Span<u64>) {
        let empty: u64 = ""
        let b: u64 = ct[19]
        var ps = Span<u64>(stack: 4)
        var ca = Span<u64>(stack: 4)
        // __al_interp_new() -> %al_span { calloc(4096, 1), 0 }
        let newTy: u64 = DriverCapiRtCore.c4(api[13], ct[7], 0, 0, 0)
        let _nf: u64 = DriverCapiRtCore.defineInternalFn(api, ct, "__al_interp_new", fty: newTy)
        ca[0] = DriverCapiRtCore.c3(api[24], ct[5], 4096, 0)
        ca[1] = DriverCapiRtCore.c3(api[24], ct[5], 1, 0)
        let p: u64 = DriverCapiRtCore.c6(api[57], b, calTy, calFn, ca.rawPtr as u64, 2, empty)
        let s0: u64 = DriverCapiRtCore.c5(api[52], b, DriverCapiRtCore.c1(api[26], ct[7]), p, 0, empty)
        let s1: u64 = DriverCapiRtCore.c5(api[52], b, s0, DriverCapiRtCore.c3(api[24], ct[5], 0, 0), 1, empty)
        let _r0: u64 = DriverCapiRtCore.c2(api[55], b, s1)

        // declare ptr @memcpy(ptr, ptr, size_t)
        let szTy: u64 = is32 ? ct[4] : ct[5]
        ps[0] = ct[6]
        ps[1] = ct[6]
        ps[2] = szTy
        let mcTy: u64 = DriverCapiRtCore.c4(api[13], ct[6], ps.rawPtr as u64, 3, 0)
        let mcFn: u64 = DriverCapiRtCore.c3(api[10], ct[18], "memcpy" as u64, mcTy)

        // __al_interp_bytes(%al_span s, ptr src, i64 n) -> %al_span
        ps[0] = ct[7]
        ps[1] = ct[6]
        ps[2] = ct[5]
        let byTy: u64 = DriverCapiRtCore.c4(api[13], ct[7], ps.rawPtr as u64, 3, 0)
        let byFn: u64 = DriverCapiRtCore.defineInternalFn(api, ct, "__al_interp_bytes", fty: byTy)
        let sp: u64 = DriverCapiRtCore.c2(api[5], byFn, 0)
        let srcP: u64 = DriverCapiRtCore.c2(api[5], byFn, 1)
        let nIn: u64 = DriverCapiRtCore.c2(api[5], byFn, 2)
        let dstBase: u64 = DriverCapiRtCore.c4(api[51], b, sp, 0, empty)
        let curLen: u64 = DriverCapiRtCore.c4(api[51], b, sp, 1, empty)
        let capMax: u64 = DriverCapiRtCore.c3(api[24], ct[5], 4095, 0)
        let rem: u64 = DriverCapiRtCore.c4(api[36], b, capMax, curLen, empty)
        let fits: u64 = DriverCapiRtCore.c5(api[45], b, 37, nIn, rem, empty)
        let take: u64 = DriverCapiRtCore.c5(api[61], b, fits, nIn, rem, empty)
        let isZ: u64 = DriverCapiRtCore.c5(api[45], b, 32, take, DriverCapiRtCore.c3(api[24], ct[5], 0, 0), empty)
        let bbCopy: u64 = DriverCapiRtCore.c3(api[4], ct[17], byFn, "cp" as u64)
        let bbDone: u64 = DriverCapiRtCore.c3(api[4], ct[17], byFn, "dn" as u64)
        let _br: u64 = DriverCapiRtCore.c4(api[54], b, isZ, bbDone, bbCopy)
        let _pc: u64 = DriverCapiRtCore.c2(api[3], b, bbCopy)
        ca[0] = curLen
        let dstAt: u64 = DriverCapiRtCore.c6(api[50], b, ct[2], dstBase, ca.rawPtr as u64, 1, empty)
        ca[0] = dstAt
        ca[1] = srcP
        ca[2] = is32 ? DriverCapiRtCore.c4(api[47], b, take, ct[4], empty) : take
        let _mc: u64 = DriverCapiRtCore.c6(api[57], b, mcTy, mcFn, ca.rawPtr as u64, 3, empty)
        let newLen: u64 = DriverCapiRtCore.c4(api[35], b, curLen, take, empty)
        ca[0] = newLen
        let nulP: u64 = DriverCapiRtCore.c6(api[50], b, ct[2], dstBase, ca.rawPtr as u64, 1, empty)
        let _sn: u64 = DriverCapiRtCore.c3(api[34], b, DriverCapiRtCore.c3(api[24], ct[2], 0, 0), nulP)
        let _r1: u64 = DriverCapiRtCore.c2(api[55], b, DriverCapiRtCore.c5(api[52], b, sp, newLen, 1, empty))
        let _pd: u64 = DriverCapiRtCore.c2(api[3], b, bbDone)
        let _r2: u64 = DriverCapiRtCore.c2(api[55], b, sp)
        outFns[0] = byTy
        outFns[1] = byFn
    }

    private static fun emitScalarFormatters(_ api: Span<u64>, _ ct: Span<u64>, byTy: u64, byFn: u64, is32: bool) {
        let empty: u64 = ""
        let b: u64 = ct[19]
        let szTy: u64 = is32 ? ct[4] : ct[5]
        var ps = Span<u64>(stack: 4)
        var ca = Span<u64>(stack: 4)
        // declare size_t @strlen(ptr) & i32 @snprintf(ptr, size_t, ptr, ...)
        ps[0] = ct[6]
        let slTy: u64 = DriverCapiRtCore.c4(api[13], szTy, ps.rawPtr as u64, 1, 0)
        let slFn: u64 = DriverCapiRtCore.c3(api[10], ct[18], "strlen" as u64, slTy)
        ps[0] = ct[6]
        ps[1] = szTy
        ps[2] = ct[6]
        let snTy: u64 = DriverCapiRtCore.c4(api[13], ct[4], ps.rawPtr as u64, 3, 1)
        let snFn: u64 = DriverCapiRtCore.c3(api[10], ct[18], "snprintf" as u64, snTy)

        // __al_interp_cstr(%al_span s, ptr p) -> %al_span
        ps[0] = ct[7]
        ps[1] = ct[6]
        let csFn: u64 = DriverCapiRtCore.defineInternalFn(api, ct, "__al_interp_cstr", fty: DriverCapiRtCore.c4(api[13], ct[7], ps.rawPtr as u64, 2, 0))
        ca[0] = DriverCapiRtCore.c2(api[5], csFn, 1)
        let rawLen: u64 = DriverCapiRtCore.c6(api[57], b, slTy, slFn, ca.rawPtr as u64, 1, empty)
        let cLen: u64 = is32 ? DriverCapiRtCore.c4(api[46], b, rawLen, ct[5], empty) : rawLen
        ca[0] = DriverCapiRtCore.c2(api[5], csFn, 0)
        ca[1] = DriverCapiRtCore.c2(api[5], csFn, 1)
        ca[2] = cLen
        let _rcs: u64 = DriverCapiRtCore.c2(api[55], b, DriverCapiRtCore.c6(api[57], b, byTy, byFn, ca.rawPtr as u64, 3, empty))

        let fmtI: u64 = DriverCapiRtInterp.makeFmtGlobal(api, ct, ".al_ifmt_i", "%lld", len: 4)
        let fmtU: u64 = DriverCapiRtInterp.makeFmtGlobal(api, ct, ".al_ifmt_u", "%llu", len: 4)
        let fmtF: u64 = DriverCapiRtInterp.makeFmtGlobal(api, ct, ".al_ifmt_f", "%.6g", len: 4)
        let fmtFx: u64 = DriverCapiRtInterp.makeFmtGlobal(api, ct, ".al_ifmt_fx", "%.*f", len: 4)
        let sTrue: u64 = DriverCapiRtInterp.makeFmtGlobal(api, ct, ".al_ifmt_t", "true", len: 4)
        let sFalse: u64 = DriverCapiRtInterp.makeFmtGlobal(api, ct, ".al_ifmt_fa", "false", len: 5)
        DriverCapiRtInterp.emitOneSnprintf(api, ct, name: "__al_interp_i64", valTy: ct[5], fmtG: fmtI, snTy: snTy, snFn: snFn, byTy: byTy, byFn: byFn, szTy: szTy)
        DriverCapiRtInterp.emitOneSnprintf(api, ct, name: "__al_interp_u64", valTy: ct[5], fmtG: fmtU, snTy: snTy, snFn: snFn, byTy: byTy, byFn: byFn, szTy: szTy)
        DriverCapiRtInterp.emitOneSnprintf(api, ct, name: "__al_interp_f64", valTy: ct[25], fmtG: fmtF, snTy: snTy, snFn: snFn, byTy: byTy, byFn: byFn, szTy: szTy)
        DriverCapiRtInterp.emitFixedSnprintf(api, ct, fmtG: fmtFx, snTy: snTy, snFn: snFn, byTy: byTy, byFn: byFn, szTy: szTy)

        // __al_interp_bool(%al_span s, i1 v) -> %al_span
        ps[0] = ct[7]
        ps[1] = ct[1]
        let bf: u64 = DriverCapiRtCore.defineInternalFn(api, ct, "__al_interp_bool", fty: DriverCapiRtCore.c4(api[13], ct[7], ps.rawPtr as u64, 2, 0))
        let bv: u64 = DriverCapiRtCore.c2(api[5], bf, 1)
        ca[0] = DriverCapiRtCore.c2(api[5], bf, 0)
        ca[1] = DriverCapiRtCore.c5(api[61], b, bv, sTrue, sFalse, empty)
        ca[2] = DriverCapiRtCore.c5(api[61], b, bv, DriverCapiRtCore.c3(api[24], ct[5], 4, 0), DriverCapiRtCore.c3(api[24], ct[5], 5, 0), empty)
        let _rb: u64 = DriverCapiRtCore.c2(api[55], b, DriverCapiRtCore.c6(api[57], b, byTy, byFn, ca.rawPtr as u64, 3, empty))
    }

    private static fun clampSnprintfLen(_ api: Span<u64>, _ ct: Span<u64>, n32: u64, maxLen: u64) -> u64 {
        let empty: u64 = ""
        let b: u64 = ct[19]
        let pos: u64 = DriverCapiRtCore.c5(api[45], b, 38, n32, DriverCapiRtCore.c3(api[24], ct[4], 0, 0), empty)
        let n64: u64 = DriverCapiRtCore.c5(api[61], b, pos, DriverCapiRtCore.c4(api[46], b, n32, ct[5], empty), DriverCapiRtCore.c3(api[24], ct[5], 0, 0), empty)
        let maxC: u64 = DriverCapiRtCore.c3(api[24], ct[5], maxLen, 0)
        let fits: u64 = DriverCapiRtCore.c5(api[45], b, 36, n64, maxC, empty)
        DriverCapiRtCore.c5(api[61], b, fits, n64, maxC, empty)
    }

    private static fun emitOneSnprintf(
        _ api: Span<u64>, _ ct: Span<u64>, name: Str, valTy: u64, fmtG: u64,
        snTy: u64, snFn: u64, byTy: u64, byFn: u64, szTy: u64
    ) {
        let empty: u64 = ""
        let b: u64 = ct[19]
        var ps = Span<u64>(stack: 2)
        var ca = Span<u64>(stack: 4)
        ps[0] = ct[7]
        ps[1] = valTy
        let f: u64 = DriverCapiRtCore.defineInternalFn(api, ct, name, fty: DriverCapiRtCore.c4(api[13], ct[7], ps.rawPtr as u64, 2, 0))
        let buf: u64 = DriverCapiRtCore.c4(api[32], b, ct[2], DriverCapiRtCore.c3(api[24], ct[5], 64, 0), empty)
        ca[0] = buf
        ca[1] = DriverCapiRtCore.c3(api[24], szTy, 64, 0)
        ca[2] = fmtG
        ca[3] = DriverCapiRtCore.c2(api[5], f, 1)
        let n32: u64 = DriverCapiRtCore.c6(api[57], b, snTy, snFn, ca.rawPtr as u64, 4, empty)
        let safeN: u64 = DriverCapiRtInterp.clampSnprintfLen(api, ct, n32: n32, maxLen: 63)
        ca[0] = DriverCapiRtCore.c2(api[5], f, 0)
        ca[1] = buf
        ca[2] = safeN
        let _r: u64 = DriverCapiRtCore.c2(api[55], b, DriverCapiRtCore.c6(api[57], b, byTy, byFn, ca.rawPtr as u64, 3, empty))
    }

    private static fun emitFixedSnprintf(
        _ api: Span<u64>, _ ct: Span<u64>, fmtG: u64,
        snTy: u64, snFn: u64, byTy: u64, byFn: u64, szTy: u64
    ) {
        let empty: u64 = ""
        let b: u64 = ct[19]
        var ps = Span<u64>(stack: 3)
        var ca = Span<u64>(stack: 5)
        ps[0] = ct[7]
        ps[1] = ct[25]
        ps[2] = ct[4]
        let f: u64 = DriverCapiRtCore.defineInternalFn(api, ct, "__al_interp_f64_fixed", fty: DriverCapiRtCore.c4(api[13], ct[7], ps.rawPtr as u64, 3, 0))
        // 384 B covers full IEEE-754 `-DBL_MAX` (~323 chars with `fixed: 12`) + NUL without truncation or stack OOB (BSOTA-44C F-01).
        let buf: u64 = DriverCapiRtCore.c4(api[32], b, ct[2], DriverCapiRtCore.c3(api[24], ct[5], 384, 0), empty)
        ca[0] = buf
        ca[1] = DriverCapiRtCore.c3(api[24], szTy, 384, 0)
        ca[2] = fmtG
        ca[3] = DriverCapiRtCore.c2(api[5], f, 2)
        ca[4] = DriverCapiRtCore.c2(api[5], f, 1)
        let n32: u64 = DriverCapiRtCore.c6(api[57], b, snTy, snFn, ca.rawPtr as u64, 5, empty)
        let safeN: u64 = DriverCapiRtInterp.clampSnprintfLen(api, ct, n32: n32, maxLen: 383)
        ca[0] = DriverCapiRtCore.c2(api[5], f, 0)
        ca[1] = buf
        ca[2] = safeN
        let _r: u64 = DriverCapiRtCore.c2(api[55], b, DriverCapiRtCore.c6(api[57], b, byTy, byFn, ca.rawPtr as u64, 3, empty))
    }

    private static fun emitAsyncJoinAndDrop(_ api: Span<u64>, _ ct: Span<u64>, pjTy: u64, pjFn: u64, frTy: u64, frFn: u64) {
        let empty: u64 = ""
        let b: u64 = ct[19]
        var ps = Span<u64>(stack: 2)
        var ca = Span<u64>(stack: 2)
        // __al_async_join(ptr %ctx) -> i64 (`if ctx[0] != 0 { pthread_join(ctx[0], null); ctx[0] = 0 }; ret ctx[1]`)
        // Idempotent Repeated `await x` / reads return cached `ctx[1]` safely without double-join or UAF.
        ps[0] = ct[6]
        let jf: u64 = DriverCapiRtCore.defineInternalFn(api, ct, "__al_async_join", fty: DriverCapiRtCore.c4(api[13], ct[5], ps.rawPtr as u64, 1, 0))
        let ctxP: u64 = DriverCapiRtCore.c2(api[5], jf, 0)
        let tid: u64 = DriverCapiRtCore.c4(api[33], b, ct[5], ctxP, empty)
        let bbJoin: u64 = DriverCapiRtCore.c3(api[4], ct[17], jf, "join" as u64)
        let bbDone: u64 = DriverCapiRtCore.c3(api[4], ct[17], jf, "done" as u64)
        let needJoin: u64 = DriverCapiRtCore.c5(api[45], b, 33, tid, DriverCapiRtCore.c3(api[24], ct[5], 0, 0), empty)
        let _br0: u64 = DriverCapiRtCore.c4(api[54], b, needJoin, bbJoin, bbDone)
        let _p1: u64 = DriverCapiRtCore.c2(api[3], b, bbJoin)
        ca[0] = tid
        ca[1] = DriverCapiRtCore.c1(api[25], ct[6])
        let _jc: u64 = DriverCapiRtCore.c6(api[57], b, pjTy, pjFn, ca.rawPtr as u64, 2, empty)
        let _z0: u64 = DriverCapiRtCore.c3(api[34], b, DriverCapiRtCore.c3(api[24], ct[5], 0, 0), ctxP)
        let _br1: u64 = DriverCapiRtCore.c2(api[53], b, bbDone)
        let _p2: u64 = DriverCapiRtCore.c2(api[3], b, bbDone)
        ca[0] = DriverCapiRtCore.c3(api[24], ct[5], 1, 0)
        let resP: u64 = DriverCapiRtCore.c6(api[50], b, ct[5], ctxP, ca.rawPtr as u64, 1, empty)
        let _rj: u64 = DriverCapiRtCore.c2(api[55], b, DriverCapiRtCore.c4(api[33], b, ct[5], resP, empty))

        // __al_async_drop(ptr %ctx) -> void (`__al_async_join(ctx); free(ctx)`) — RAII scope-exit structured-concurrency cleanup.
        let jTy: u64 = DriverCapiRtCore.c4(api[13], ct[5], ps.rawPtr as u64, 1, 0)
        let df: u64 = DriverCapiRtCore.defineInternalFn(api, ct, "__al_async_drop", fty: DriverCapiRtCore.c4(api[13], ct[0], ps.rawPtr as u64, 1, 0))
        ca[0] = DriverCapiRtCore.c2(api[5], df, 0)
        let _dj: u64 = DriverCapiRtCore.c6(api[57], b, jTy, jf, ca.rawPtr as u64, 1, empty)
        let _df: u64 = DriverCapiRtCore.c6(api[57], b, frTy, frFn, ca.rawPtr as u64, 1, empty)
        let _rd: u64 = DriverCapiRtCore.c1(api[56], b)
    }

    private static fun emitTgJoinAndFree(
        _ api: Span<u64>, _ ct: Span<u64>, tgF: u64, nArg: u64, buf: u64, iSlot: u64,
        bbJC: u64, bbDone: u64, pjTy: u64, pjFn: u64, frTy: u64, frFn: u64
    ) {
        let empty: u64 = ""
        let b: u64 = ct[19]
        var ca = Span<u64>(stack: 2)
        let c0: u64 = DriverCapiRtCore.c3(api[24], ct[5], 0, 0)
        let c1: u64 = DriverCapiRtCore.c3(api[24], ct[5], 1, 0)
        let c3: u64 = DriverCapiRtCore.c3(api[24], ct[5], 3, 0)
        let bbJL: u64 = DriverCapiRtCore.c3(api[4], ct[17], tgF, "tg_jl" as u64)
        let bbJB: u64 = DriverCapiRtCore.c3(api[4], ct[17], tgF, "tg_jb" as u64)
        let bbJJ: u64 = DriverCapiRtCore.c3(api[4], ct[17], tgF, "tg_jj" as u64)
        let bbJN: u64 = DriverCapiRtCore.c3(api[4], ct[17], tgF, "tg_jn" as u64)
        let bbFr: u64 = DriverCapiRtCore.c3(api[4], ct[17], tgF, "tg_fr" as u64)
        let _p5: u64 = DriverCapiRtCore.c2(api[3], b, bbJC)
        let _si2: u64 = DriverCapiRtCore.c3(api[34], b, c0, iSlot)
        let _br6: u64 = DriverCapiRtCore.c2(api[53], b, bbJL)
        let _p6: u64 = DriverCapiRtCore.c2(api[3], b, bbJL)
        let iv1: u64 = DriverCapiRtCore.c4(api[33], b, ct[5], iSlot, empty)
        let _br7: u64 = DriverCapiRtCore.c4(api[54], b, DriverCapiRtCore.c5(api[45], b, 36, iv1, nArg, empty), bbJB, bbFr)
        let _p7: u64 = DriverCapiRtCore.c2(api[3], b, bbJB)
        ca[0] = DriverCapiRtCore.c4(api[37], b, iv1, c3, empty)
        let jtP: u64 = DriverCapiRtCore.c6(api[50], b, ct[5], buf, ca.rawPtr as u64, 1, empty)
        let tidV: u64 = DriverCapiRtCore.c4(api[33], b, ct[5], jtP, empty)
        let _br8: u64 = DriverCapiRtCore.c4(api[54], b, DriverCapiRtCore.c5(api[45], b, 33, tidV, c0, empty), bbJJ, bbJN)
        let _p8: u64 = DriverCapiRtCore.c2(api[3], b, bbJJ)
        ca[0] = tidV
        ca[1] = DriverCapiRtCore.c1(api[25], ct[6])
        let _jr: u64 = DriverCapiRtCore.c6(api[57], b, pjTy, pjFn, ca.rawPtr as u64, 2, empty)
        let _br9: u64 = DriverCapiRtCore.c2(api[53], b, bbJN)
        let _p9: u64 = DriverCapiRtCore.c2(api[3], b, bbJN)
        let _si3: u64 = DriverCapiRtCore.c3(api[34], b, DriverCapiRtCore.c4(api[35], b, iv1, c1, empty), iSlot)
        let _br10: u64 = DriverCapiRtCore.c2(api[53], b, bbJL)
        let _p10: u64 = DriverCapiRtCore.c2(api[3], b, bbFr)
        ca[0] = buf
        let _fr: u64 = DriverCapiRtCore.c6(api[57], b, frTy, frFn, ca.rawPtr as u64, 1, empty)
        let _br11: u64 = DriverCapiRtCore.c2(api[53], b, bbDone)
        let _p11: u64 = DriverCapiRtCore.c2(api[3], b, bbDone)
        let _rd: u64 = DriverCapiRtCore.c1(api[56], b)
    }

    /// Declares Darwin `os_unfair_lock_{lock,unlock}` and emits POSIX pthread `__al_tg_run(i64 %n, ptr %fn, ptr %cap)`.
    private static fun emitTaskGroupRuntime(
        _ api: Span<u64>, _ ct: Span<u64>, calTy: u64, calFn: u64, frTy: u64, frFn: u64,
        pcTy: u64, pcFn: u64, pjTy: u64, pjFn: u64
    ) {
        let empty: u64 = ""
        let b: u64 = ct[19]
        var ps = Span<u64>(stack: 4)
        var ca = Span<u64>(stack: 4)
        ps[0] = ct[6]
        let lkTy: u64 = DriverCapiRtCore.c4(api[13], ct[0], ps.rawPtr as u64, 1, 0)
        let _lk0: u64 = DriverCapiRtCore.c3(api[10], ct[18], "os_unfair_lock_lock" as u64, lkTy)
        let _lk1: u64 = DriverCapiRtCore.c3(api[10], ct[18], "os_unfair_lock_unlock" as u64, lkTy)
        let fnTy: u64 = DriverCapiRtCore.c4(api[13], ct[6], ps.rawPtr as u64, 1, 0)
        ps[0] = ct[5]
        ps[1] = ct[6]
        ps[2] = ct[6]
        let tgF: u64 = DriverCapiRtCore.defineInternalFn(api, ct, "__al_tg_run", fty: DriverCapiRtCore.c4(api[13], ct[0], ps.rawPtr as u64, 3, 0))
        let nArg: u64 = DriverCapiRtCore.c2(api[5], tgF, 0)
        let fnArg: u64 = DriverCapiRtCore.c2(api[5], tgF, 1)
        let capArg: u64 = DriverCapiRtCore.c2(api[5], tgF, 2)
        let c0: u64 = DriverCapiRtCore.c3(api[24], ct[5], 0, 0)
        let c1: u64 = DriverCapiRtCore.c3(api[24], ct[5], 1, 0)
        let c2: u64 = DriverCapiRtCore.c3(api[24], ct[5], 2, 0)
        let c3: u64 = DriverCapiRtCore.c3(api[24], ct[5], 3, 0)
        let bbAlloc: u64 = DriverCapiRtCore.c3(api[4], ct[17], tgF, "tg_al" as u64)
        let bbDone: u64 = DriverCapiRtCore.c3(api[4], ct[17], tgF, "tg_dn" as u64)
        let _br0: u64 = DriverCapiRtCore.c4(api[54], b, DriverCapiRtCore.c5(api[45], b, 38, nArg, c0, empty), bbAlloc, bbDone)
        let _p0: u64 = DriverCapiRtCore.c2(api[3], b, bbAlloc)
        ca[0] = nArg
        ca[1] = DriverCapiRtCore.c3(api[24], ct[5], 24, 0)
        let buf: u64 = DriverCapiRtCore.c6(api[57], b, calTy, calFn, ca.rawPtr as u64, 2, empty)
        let iSlot: u64 = DriverCapiRtCore.c3(api[31], b, ct[5], empty)
        let _si0: u64 = DriverCapiRtCore.c3(api[34], b, c0, iSlot)
        let bbSC: u64 = DriverCapiRtCore.c3(api[4], ct[17], tgF, "tg_sc" as u64)
        let bbSB: u64 = DriverCapiRtCore.c3(api[4], ct[17], tgF, "tg_sb" as u64)
        let bbSF: u64 = DriverCapiRtCore.c3(api[4], ct[17], tgF, "tg_sf" as u64)
        let bbSN: u64 = DriverCapiRtCore.c3(api[4], ct[17], tgF, "tg_sn" as u64)
        let bbJC: u64 = DriverCapiRtCore.c3(api[4], ct[17], tgF, "tg_jc" as u64)
        let _br1: u64 = DriverCapiRtCore.c4(api[54], b, DriverCapiRtCore.c5(api[45], b, 33, buf, DriverCapiRtCore.c1(api[25], ct[6]), empty), bbSC, bbDone)
        let _p1: u64 = DriverCapiRtCore.c2(api[3], b, bbSC)
        let iv0: u64 = DriverCapiRtCore.c4(api[33], b, ct[5], iSlot, empty)
        let _br2: u64 = DriverCapiRtCore.c4(api[54], b, DriverCapiRtCore.c5(api[45], b, 36, iv0, nArg, empty), bbSB, bbJC)
        let _p2: u64 = DriverCapiRtCore.c2(api[3], b, bbSB)
        let base0: u64 = DriverCapiRtCore.c4(api[37], b, iv0, c3, empty)
        ca[0] = base0
        let tidP: u64 = DriverCapiRtCore.c6(api[50], b, ct[5], buf, ca.rawPtr as u64, 1, empty)
        ca[0] = DriverCapiRtCore.c4(api[35], b, base0, c1, empty)
        let argP: u64 = DriverCapiRtCore.c6(api[50], b, ct[5], buf, ca.rawPtr as u64, 1, empty)
        ca[0] = DriverCapiRtCore.c4(api[35], b, base0, c2, empty)
        let widP: u64 = DriverCapiRtCore.c6(api[50], b, ct[5], buf, ca.rawPtr as u64, 1, empty)
        let _st0: u64 = DriverCapiRtCore.c3(api[34], b, capArg, argP)
        let _st1: u64 = DriverCapiRtCore.c3(api[34], b, iv0, widP)
        ca[0] = tidP
        ca[1] = DriverCapiRtCore.c1(api[25], ct[6])
        ca[2] = fnArg
        ca[3] = argP
        let rc: u64 = DriverCapiRtCore.c6(api[57], b, pcTy, pcFn, ca.rawPtr as u64, 4, empty)
        let _br3: u64 = DriverCapiRtCore.c4(api[54], b, DriverCapiRtCore.c5(api[45], b, 32, rc, DriverCapiRtCore.c3(api[24], ct[4], 0, 0), empty), bbSN, bbSF)
        let _p3: u64 = DriverCapiRtCore.c2(api[3], b, bbSF)
        let _st2: u64 = DriverCapiRtCore.c3(api[34], b, c0, tidP)
        ca[0] = argP
        let _inl: u64 = DriverCapiRtCore.c6(api[57], b, fnTy, fnArg, ca.rawPtr as u64, 1, empty)
        let _br4: u64 = DriverCapiRtCore.c2(api[53], b, bbSN)
        let _p4: u64 = DriverCapiRtCore.c2(api[3], b, bbSN)
        let _si1: u64 = DriverCapiRtCore.c3(api[34], b, DriverCapiRtCore.c4(api[35], b, iv0, c1, empty), iSlot)
        let _br5: u64 = DriverCapiRtCore.c2(api[53], b, bbSC)
        DriverCapiRtInterp.emitTgJoinAndFree(api, ct, tgF: tgF, nArg: nArg, buf: buf, iSlot: iSlot, bbJC: bbJC, bbDone: bbDone, pjTy: pjTy, pjFn: pjFn, frTy: frTy, frFn: frFn)
    }

    /// Emits POSIX pthread structured-concurrency helpers (`__al_async_alloc`, `__al_async_spawn`, `__al_async_join`, `__al_async_drop`, `__al_async_span`).
    private static fun emitAsyncRuntime(_ api: Span<u64>, _ ct: Span<u64>, calTy: u64, calFn: u64, frTy: u64, frFn: u64) {
        let empty: u64 = ""
        let b: u64 = ct[19]
        var ps = Span<u64>(stack: 4)
        var ca = Span<u64>(stack: 4)
        ps[0] = ct[6]
        ps[1] = ct[6]
        ps[2] = ct[6]
        ps[3] = ct[6]
        let pcTy: u64 = DriverCapiRtCore.c4(api[13], ct[4], ps.rawPtr as u64, 4, 0)
        let pcFn: u64 = DriverCapiRtCore.c3(api[10], ct[18], "pthread_create" as u64, pcTy)
        ps[0] = ct[5]
        ps[1] = ct[6]
        let pjTy: u64 = DriverCapiRtCore.c4(api[13], ct[4], ps.rawPtr as u64, 2, 0)
        let pjFn: u64 = DriverCapiRtCore.c3(api[10], ct[18], "pthread_join" as u64, pjTy)

        let _af: u64 = DriverCapiRtCore.defineInternalFn(api, ct, "__al_async_alloc", fty: DriverCapiRtCore.c4(api[13], ct[6], 0, 0, 0))
        ca[0] = DriverCapiRtCore.c3(api[24], ct[5], 64, 0)
        ca[1] = DriverCapiRtCore.c3(api[24], ct[5], 8, 0)
        let _ra: u64 = DriverCapiRtCore.c2(api[55], b, DriverCapiRtCore.c6(api[57], b, calTy, calFn, ca.rawPtr as u64, 2, empty))

        ps[0] = ct[6]
        ps[1] = ct[6]
        let sf: u64 = DriverCapiRtCore.defineInternalFn(api, ct, "__al_async_spawn", fty: DriverCapiRtCore.c4(api[13], ct[0], ps.rawPtr as u64, 2, 0))
        let sCtx: u64 = DriverCapiRtCore.c2(api[5], sf, 1)
        ca[0] = sCtx
        ca[1] = DriverCapiRtCore.c1(api[25], ct[6])
        ca[2] = DriverCapiRtCore.c2(api[5], sf, 0)
        ca[3] = sCtx
        let rc: u64 = DriverCapiRtCore.c6(api[57], b, pcTy, pcFn, ca.rawPtr as u64, 4, empty)
        // If `pthread_create` fails (`rc != 0`), clear `ctx[0]` so join never passes an invalid `pthread_t`.
        let bbOk: u64 = DriverCapiRtCore.c3(api[4], ct[17], sf, "sp_ok" as u64)
        let bbFail: u64 = DriverCapiRtCore.c3(api[4], ct[17], sf, "sp_fail" as u64)
        let _sbr: u64 = DriverCapiRtCore.c4(api[54], b, DriverCapiRtCore.c5(api[45], b, 32, rc, DriverCapiRtCore.c3(api[24], ct[4], 0, 0), empty), bbOk, bbFail)
        let _pf: u64 = DriverCapiRtCore.c2(api[3], b, bbFail)
        let _fz: u64 = DriverCapiRtCore.c3(api[34], b, DriverCapiRtCore.c3(api[24], ct[5], 0, 0), sCtx)
        let _fbr: u64 = DriverCapiRtCore.c2(api[53], b, bbOk)
        let _po: u64 = DriverCapiRtCore.c2(api[3], b, bbOk)
        let _rs: u64 = DriverCapiRtCore.c1(api[56], b)

        DriverCapiRtInterp.emitAsyncJoinAndDrop(api, ct, pjTy: pjTy, pjFn: pjFn, frTy: frTy, frFn: frFn)
        DriverCapiRtInterp.emitTaskGroupRuntime(api, ct, calTy: calTy, calFn: calFn, frTy: frTy, frFn: frFn, pcTy: pcTy, pcFn: pcFn, pjTy: pjTy, pjFn: pjFn)

        ps[0] = ct[6]
        ps[1] = ct[5]
        let spf: u64 = DriverCapiRtCore.defineInternalFn(api, ct, "__al_async_span", fty: DriverCapiRtCore.c4(api[13], ct[7], ps.rawPtr as u64, 2, 0))
        let s0: u64 = DriverCapiRtCore.c5(api[52], b, DriverCapiRtCore.c1(api[26], ct[7]), DriverCapiRtCore.c2(api[5], spf, 0), 0, empty)
        let s1: u64 = DriverCapiRtCore.c5(api[52], b, s0, DriverCapiRtCore.c2(api[5], spf, 1), 1, empty)
        let _rsp: u64 = DriverCapiRtCore.c2(api[55], b, s1)
        // __al_cls_set(i64 %id, ptr %ctx) & __al_cls_get(i64 %id) -> ptr (256-slot table for outlined closures)
        let arrTy: u64 = DriverCapiRtCore.c2(api[23], ct[6], 256)
        let clsTbl: u64 = DriverCapiRtCore.c3(api[27], ct[18], arrTy, "__al_cls_envs" as u64)
        let _cg0: u64 = DriverCapiRtCore.c2(api[6], clsTbl, 8)
        let _cg1: u64 = DriverCapiRtCore.c2(api[28], clsTbl, DriverCapiRtCore.c1(api[25], arrTy))
        ps[0] = ct[5]
        ps[1] = ct[6]
        let csf: u64 = DriverCapiRtCore.defineInternalFn(api, ct, "__al_cls_set", fty: DriverCapiRtCore.c4(api[13], ct[0], ps.rawPtr as u64, 2, 0))
        ca[0] = DriverCapiRtCore.c4(api[40], b, DriverCapiRtCore.c2(api[5], csf, 0), DriverCapiRtCore.c3(api[24], ct[5], 255, 0), empty)
        let sp0: u64 = DriverCapiRtCore.c6(api[50], b, ct[6], clsTbl, ca.rawPtr as u64, 1, empty)
        let _cs1: u64 = DriverCapiRtCore.c3(api[34], b, DriverCapiRtCore.c2(api[5], csf, 1), sp0)
        let _cs2: u64 = DriverCapiRtCore.c1(api[56], b)
        let cgf: u64 = DriverCapiRtCore.defineInternalFn(api, ct, "__al_cls_get", fty: DriverCapiRtCore.c4(api[13], ct[6], ps.rawPtr as u64, 1, 0))
        ca[0] = DriverCapiRtCore.c4(api[40], b, DriverCapiRtCore.c2(api[5], cgf, 0), DriverCapiRtCore.c3(api[24], ct[5], 255, 0), empty)
        let gp0: u64 = DriverCapiRtCore.c6(api[50], b, ct[6], clsTbl, ca.rawPtr as u64, 1, empty)
        let _cg2: u64 = DriverCapiRtCore.c2(api[55], b, DriverCapiRtCore.c4(api[33], b, ct[6], gp0, empty))
    }

    /// Emits 128-bit saturating arithmetic helpers (`__al_uadd_sat_i128`, `__al_usub_sat_i128`, `__al_sadd_sat_i128`,
    /// `__al_ssub_sat_i128`, `__al_umul_sat_i128`, `__al_smul_sat_i128`) backed by LLVM's native overflow intrinsics.
    private static fun emitWideSatRuntime(_ api: Span<u64>, _ ct: Span<u64>) {
        let empty: u64 = ""
        let b: u64 = ct[19]
        let t128: u64 = ct[23]
        var ps = Span<u64>(stack: 2)
        var ca = Span<u64>(stack: 2)
        ps[0] = t128
        ps[1] = t128
        let binTy: u64 = DriverCapiRtCore.c4(api[13], t128, ps.rawPtr as u64, 2, 0)
        // Direct LLVM saturating add/sub intrinsics (`@llvm.{u,s}{add,sub}.sat.i128`)
        for k in 0..4 {
            let fnName: Str = k == 0 ? "__al_uadd_sat_i128" : (k == 1 ? "__al_usub_sat_i128" : (k == 2 ? "__al_sadd_sat_i128" : "__al_ssub_sat_i128"))
            let intrName: Str = k == 0 ? "llvm.uadd.sat.i128" : (k == 1 ? "llvm.usub.sat.i128" : (k == 2 ? "llvm.sadd.sat.i128" : "llvm.ssub.sat.i128"))
            let intr: u64 = DriverCapiRtCore.c3(api[10], ct[18], intrName as u64, binTy)
            let f: u64 = DriverCapiRtCore.defineInternalFn(api, ct, fnName, fty: binTy)
            ca[0] = DriverCapiRtCore.c2(api[5], f, 0)
            ca[1] = DriverCapiRtCore.c2(api[5], f, 1)
            let _r: u64 = DriverCapiRtCore.c2(api[55], b, DriverCapiRtCore.c6(api[57], b, binTy, intr, ca.rawPtr as u64, 2, empty))
        }
        // Saturating mul via `@llvm.{u,s}mul.with.overflow.i128` -> literal `{ i128, i1 }`
        ps[0] = t128
        ps[1] = ct[1]
        let ovSt: u64 = DriverCapiRtCore.c4(api[100], ct[17], ps.rawPtr as u64, 2, 0)
        ps[0] = t128
        ps[1] = t128
        let ovFnTy: u64 = DriverCapiRtCore.c4(api[13], ovSt, ps.rawPtr as u64, 2, 0)
        let uIntr: u64 = DriverCapiRtCore.c3(api[10], ct[18], "llvm.umul.with.overflow.i128" as u64, ovFnTy)
        let uf: u64 = DriverCapiRtCore.defineInternalFn(api, ct, "__al_umul_sat_i128", fty: binTy)
        ca[0] = DriverCapiRtCore.c2(api[5], uf, 0)
        ca[1] = DriverCapiRtCore.c2(api[5], uf, 1)
        let uRes: u64 = DriverCapiRtCore.c6(api[57], b, ovFnTy, uIntr, ca.rawPtr as u64, 2, empty)
        let uVal: u64 = DriverCapiRtCore.c4(api[51], b, uRes, 0, empty)
        let uOv: u64 = DriverCapiRtCore.c4(api[51], b, uRes, 1, empty)
        let uMax: u64 = DriverCapiRtCore.c3(api[24], t128, 0xFFFF_FFFF_FFFF_FFFF, 1)
        let _ru: u64 = DriverCapiRtCore.c2(api[55], b, DriverCapiRtCore.c5(api[61], b, uOv, uMax, uVal, empty))

        // Signed saturating mul via unsigned-magnitude `llvm.umul.with.overflow.i128` (0 `__muloti4` libcalls on Linux ARM64!).
        let sf: u64 = DriverCapiRtCore.defineInternalFn(api, ct, "__al_smul_sat_i128", fty: binTy)
        let sa: u64 = DriverCapiRtCore.c2(api[5], sf, 0)
        let sb: u64 = DriverCapiRtCore.c2(api[5], sf, 1)
        let z128: u64 = DriverCapiRtCore.c3(api[24], t128, 0, 0)
        let aNeg: u64 = DriverCapiRtCore.c5(api[45], b, 40, sa, z128, empty)
        let bNeg: u64 = DriverCapiRtCore.c5(api[45], b, 40, sb, z128, empty)
        let isNeg: u64 = DriverCapiRtCore.c5(api[45], b, 40, DriverCapiRtCore.c4(api[42], b, sa, sb, empty), z128, empty)
        ca[0] = DriverCapiRtCore.c5(api[61], b, aNeg, DriverCapiRtCore.c4(api[36], b, z128, sa, empty), sa, empty)
        ca[1] = DriverCapiRtCore.c5(api[61], b, bNeg, DriverCapiRtCore.c4(api[36], b, z128, sb, empty), sb, empty)
        let mRes: u64 = DriverCapiRtCore.c6(api[57], b, ovFnTy, uIntr, ca.rawPtr as u64, 2, empty)
        let mag: u64 = DriverCapiRtCore.c4(api[51], b, mRes, 0, empty)
        let mOv: u64 = DriverCapiRtCore.c4(api[51], b, mRes, 1, empty)
        let sMin: u64 = DriverCapiRtCore.c4(api[43], b, DriverCapiRtCore.c3(api[24], t128, 1, 0), DriverCapiRtCore.c3(api[24], t128, 127, 0), empty)
        let sMax: u64 = DriverCapiRtCore.c4(api[36], b, sMin, DriverCapiRtCore.c3(api[24], t128, 1, 0), empty)
        let lim: u64 = DriverCapiRtCore.c5(api[61], b, isNeg, sMin, sMax, empty)
        let sOv: u64 = DriverCapiRtCore.c4(api[41], b, mOv, DriverCapiRtCore.c5(api[45], b, 34, mag, lim, empty), empty)
        let signedVal: u64 = DriverCapiRtCore.c5(api[61], b, isNeg, DriverCapiRtCore.c4(api[36], b, z128, mag, empty), mag, empty)
        let _rs: u64 = DriverCapiRtCore.c2(api[55], b, DriverCapiRtCore.c5(api[61], b, sOv, lim, signedVal, empty))
    }

    /// Initializes all 8 string interpolation runtime helpers + 5 POSIX pthread async & closure helpers + 6 wide-int sat helpers.
    pub static fun initInterp(_ api: Span<u64>, _ ct: Span<u64>, calTy: u64, calFn: u64, frTy: u64, frFn: u64, is32: bool) {
        var fns = Span<u64>(stack: 2)
        DriverCapiRtInterp.emitNewAndBytes(api, ct, calTy: calTy, calFn: calFn, is32: is32, &fns)
        DriverCapiRtInterp.emitScalarFormatters(api, ct, byTy: fns[0], byFn: fns[1], is32: is32)
        DriverCapiRtInterp.emitAsyncRuntime(api, ct, calTy: calTy, calFn: calFn, frTy: frTy, frFn: frFn)
        DriverCapiRtInterp.emitWideSatRuntime(api, ct)
    }
}
