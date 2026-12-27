/// Shared LLVM C-API Trampolines & Function/Bounds-Trap Emitters (`proven mod`).
///
/// Consolidates the duplicated `c1..c6` FFI call trampolines, `defFn`, `addTargetFeatures`, and
/// `emitBoundsTrap` helpers previously copy-pasted across `al_capi_neon`, `al_capi_simd`, `al_capi_simd2`,
/// and `al_capi_objc`. All leaf dispatchers are marked `@inline(always)` for zero call overhead.
proven mod compiler.driver.al_capi_core

/// Zero-overhead shared LLVM C-API dispatchers and helper builders (`DriverCapiCore`).
pub struct DriverCapiCore {
    @inline(always)
    pub static fun c1(_ fnAddr: u64, _ a: u64) -> u64 {
        unsafe { UnsafeRawBuffer.call1(fnAddr as Str, a) }
    }

    @inline(always)
    pub static fun c2(_ fnAddr: u64, _ a: u64, _ b: u64) -> u64 {
        unsafe { UnsafeRawBuffer.call2(fnAddr as Str, a, b) }
    }

    @inline(always)
    pub static fun c3(_ fnAddr: u64, _ a: u64, _ b: u64, _ c: u64) -> u64 {
        unsafe { UnsafeRawBuffer.call3(fnAddr as Str, a, b, c) }
    }

    @inline(always)
    pub static fun c4(_ fnAddr: u64, _ a: u64, _ b: u64, _ c: u64, _ d: u64) -> u64 {
        unsafe { UnsafeRawBuffer.call4(fnAddr as Str, a, b, c, d) }
    }

    @inline(always)
    pub static fun c5(_ fnAddr: u64, _ a: u64, _ b: u64, _ c: u64, _ d: u64, _ e: u64) -> u64 {
        unsafe { UnsafeRawBuffer.call5(fnAddr as Str, a, b, c, d, e) }
    }

    @inline(always)
    pub static fun c6(_ fnAddr: u64, _ a: u64, _ b: u64, _ c: u64, _ d: u64, _ e: u64, _ f: u64) -> u64 {
        unsafe { UnsafeRawBuffer.call6(fnAddr as Str, a, b, c, d, e, f) }
    }

    /// Attaches an LLVM string function attribute `"target-features" = feats` when supported by `libLLVM`.
    pub static fun addTargetFeatures(_ api: Span<u64>, _ ct: Span<u64>, fnVal: u64, _ feats: Str, featLen: u64) {
        if api[116] == 0 {
            return
        }
        let kPtr = "target-features" as u64
        let vPtr = feats as u64
        let attr: u64 = DriverCapiCore.c5(api[116], ct[17], kPtr, 15, vPtr, featLen)
        let _add: u64 = DriverCapiCore.c3(api[9], fnVal, 0xFFFF_FFFF, attr)
    }

    /// Defines an `internal` LLVM function with `nounwind` (and optional `alwaysinline` when `alwaysInline == true`),
    /// creates its `"entry"` basic block, and positions the builder `ct[19]` at its end.
    pub static fun defFn(_ api: Span<u64>, _ ct: Span<u64>, _ name: Str, fty: u64, alwaysInline: bool) -> u64 {
        let fnVal: u64 = DriverCapiCore.c3(api[10], ct[18], name as u64, fty)
        let _lk: u64 = DriverCapiCore.c2(api[6], fnVal, 8)
        let _sa: u64 = DriverCapiCore.c3(api[9], fnVal, 0xFFFF_FFFF, ct[16])
        if alwaysInline && ct.count >= 37 && ct[36] != 0 {
            let _ai: u64 = DriverCapiCore.c3(api[9], fnVal, 0xFFFF_FFFF, ct[36])
        }
        let bb: u64 = DriverCapiCore.c3(api[4], ct[17], fnVal, "entry" as u64)
        let _p: u64 = DriverCapiCore.c2(api[3], ct[19], bb)
        fnVal
    }

    /// Emits an overflow-safe `Span` range check (`idx < count && count - idx >= minElems`) trapping via `llvm.trap`.
    pub static fun emitBoundsTrap(_ api: Span<u64>, _ ct: Span<u64>, fnVal: u64, spArg: u64, idxArg: u64, minElems: u64) {
        let em = "" as u64
        let trapTy: u64 = DriverCapiCore.c4(api[13], ct[0], 0, 0, 0)
        let trapFn: u64 = DriverCapiCore.c2(api[11], ct[18], "llvm.trap" as u64)
        let cntVal: u64 = DriverCapiCore.c4(api[51], ct[19], spArg, 1, em)
        let inRng: u64 = DriverCapiCore.c5(api[45], ct[19], 37, idxArg, cntVal, em)
        let rem: u64 = DriverCapiCore.c4(api[36], ct[19], cntVal, idxArg, em)
        let hasN: u64 = DriverCapiCore.c5(api[45], ct[19], 35, rem, DriverCapiCore.c3(api[24], ct[5], minElems, 0), em)
        let ok: u64 = DriverCapiCore.c4(api[40], ct[19], inRng, hasN, em)
        let okBb: u64 = DriverCapiCore.c3(api[4], ct[17], fnVal, "ok" as u64)
        let badBb: u64 = DriverCapiCore.c3(api[4], ct[17], fnVal, "trap" as u64)
        let _br: u64 = DriverCapiCore.c4(api[54], ct[19], ok, okBb, badBb)
        let _p0: u64 = DriverCapiCore.c2(api[3], ct[19], badBb)
        let _tc: u64 = DriverCapiCore.c6(api[57], ct[19], trapTy, trapFn, 0, 0, em)
        let _ur: u64 = DriverCapiCore.c1(api[72], ct[19])
        let _p1: u64 = DriverCapiCore.c2(api[3], ct[19], okBb)
    }
}
