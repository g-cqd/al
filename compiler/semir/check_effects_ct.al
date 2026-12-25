/// Top-down contravariant `constant_time` security-context & `W0206` nested-DIT analyzer for `SemEffectCheck`
/// (`proven`, `no_alloc`, `no_recursion`, C11-seed-safe).
///
/// Separates **contravariant top-down `inCtScope` propagation** from bottom-up covariant effect accumulation:
/// - Every `effects constant_time` root (`FLAG_CT_ROOT`) propagates `inCtScope[v] = 1` downward along CSR edges `u -> v`.
/// - Every transitive callee `v` in `inCtScope` MUST satisfy `(actualEffects[v] & ctForbiddenMask) == 0`
///   (`EFF_ALLOC | EFF_IO | EFF_CT_FORBIDDEN | EFF_NONDET`).
/// - Any private/inlined helper callee (`metaFlags[v] & (metaPrivate | metaInlineAlways) != 0`) reached from an outer
///   `inCtScope` caller that ALSO declares `effects constant_time` is flagged with `diagRedundantNestedDit` (`W0206`).
proven mod compiler.semir.check_effects_ct

/// Contravariant `inCtScope` propagation & `W0206` nested-DIT verifier (`proven`, zero heap, C11-seed-safe).
pub struct SemEffectCt {
    /// Maximum function count supported by the unified dual-lattice engine (`8_192`).
    pub static fun maxFunctions() -> usize spec { effects no_alloc, no_recursion; ensures result == 8_192 } { 8_192 }

    /// Metadata flag bit 0: function is `private` / internal helper.
    pub static fun metaPrivate() -> u32 spec { effects no_alloc, no_recursion; ensures result == 1 } { 1 }
    /// Metadata flag bit 1: function carries `@inline(always)`.
    pub static fun metaInlineAlways() -> u32 spec { effects no_alloc, no_recursion; ensures result == 2 } { 2 }
    /// Metadata flag bit 2: function makes an unconstrained indirect call (closure / fn-ptr / existential witness).
    pub static fun metaHasIndirectCall() -> u32 spec { effects no_alloc, no_recursion; ensures result == 4 } { 4 }

    /// Diagnostic code `6`: `inCtScope` function or transitive callee performs CT-forbidden op (`alloc`/`io`/`async`/`div`).
    pub static fun diagCtForbiddenInScope() -> u32 spec { effects no_alloc, no_recursion; ensures result == 6 } { 6 }
    /// Diagnostic code `7`: `W0206` redundant nested `effects constant_time` (`MSR DIT` flush) on private/inlined callee inside `inCtScope`.
    pub static fun diagRedundantNestedDit() -> u32 spec { effects no_alloc, no_recursion; ensures result == 7 } { 7 }
    /// Diagnostic code `8`: fail-closed capacity overflow (`fnCount > maxFunctions()` or undersized caller buffers).
    pub static fun diagCapacityOverflow() -> u32 spec { effects no_alloc, no_recursion; ensures result == 8 } { 8 }

    /// Propagates `inCtScope` downward one pass across CSR edges `u -> v`.
    private static fun propagateCtDownStep(
        fnCount: usize, _ rowPtr: Span<u32>, _ colIdx: Span<u32>, inCtScope: inout Span<u8>
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        requires fnCount <= 8_192 && fnCount <= inCtScope.count
    } {
        var changed = false
        for u in 0..fnCount {
            if inCtScope[u] == 0 || u + 1 >= rowPtr.count {
                continue
            }
            let start = rowPtr[u] as usize
            let end = rowPtr[u + 1] as usize
            if start > end || end > colIdx.count {
                continue
            }
            for e in start..end {
                let v = colIdx[e] as usize
                if v < fnCount && inCtScope[v] == 0 {
                    inCtScope[v] = 1
                    changed = true
                }
            }
        }
        changed
    }

    /// Computes top-down `inCtScope[0..fnCount)` starting from every function declaring `effConstantTime` (`bit 2`).
    /// Bit 0 (`1`) = in CT scope (root or callee); Bit 1 (`2`) = reached as a callee from an outer CT scope.
    pub static fun propagateCtScope(
        fnCount: usize,
        _ rowPtr: Span<u32>,
        _ colIdx: Span<u32>,
        _ declaredEffects: Span<u64>,
        inCtScope: inout Span<u8>
    )
    spec {
        effects no_alloc, no_recursion
        requires fnCount <= 8_192 && fnCount <= declaredEffects.count && fnCount <= inCtScope.count
    } {
        for u in 0..fnCount {
            inCtScope[u] = (declaredEffects[u] & 4) != 0 ? 1 : 0
        }
        for _pass in 0..fnCount {
            if !SemEffectCt.propagateCtDownStep(fnCount: fnCount, rowPtr, colIdx, &inCtScope) {
                break
            }
        }
        for u in 0..fnCount {
            if (inCtScope[u] & 1) == 0 || u + 1 >= rowPtr.count {
                continue
            }
            let start = rowPtr[u] as usize
            let end = rowPtr[u + 1] as usize
            if start > end || end > colIdx.count {
                continue
            }
            for e in start..end {
                let v = colIdx[e] as usize
                if v < fnCount {
                    inCtScope[v] = inCtScope[v] | 2
                }
            }
        }
    }

    /// Checks one function `u` inside `inCtScope` for CT-forbidden ops (`alloc | io | ctForbidden | nonDet`)
    /// and `W0206` redundant nested `effects constant_time` on private/inlined callees.
    /// `ctForbiddenMask = 0xFFFF_FF70` (`effAlloc=16 | effNonDet=32 | effCtForbidden=64 | effIoMask=0xFFFF_FF00`).
    pub static fun auditCtContext(
        decl: u64, actual: u64, meta: u32, ctScopeBits: u8
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        ensures result <= 7
    } {
        if (ctScopeBits & 1) == 0 {
            return 0
        }
        if (actual & 0xFFFF_FF70) != 0 {
            return SemEffectCt.diagCtForbiddenInScope()
        }
        let isNestedCallee: bool = (ctScopeBits & 2) != 0
        let isPrivateOrInline: bool = (meta & (SemEffectCt.metaPrivate() | SemEffectCt.metaInlineAlways())) != 0
        if isNestedCallee && isPrivateOrInline && (decl & 4) != 0 {
            return SemEffectCt.diagRedundantNestedDit()
        }
        0
    }
}

test "SemEffectCt propagates contravariant inCtScope, catches CT_FORBIDDEN & W0206 nested DIT" {
    var rp = Span<u32>(stack: 4)
    rp[0] = 0
    rp[1] = 1
    rp[2] = 2
    rp[3] = 2
    var ci = Span<u32>(stack: 2)
    ci[0] = 1
    ci[1] = 2
    var decl = Span<u64>(stack: 3)
    decl[0] = 4
    decl[1] = 0
    decl[2] = 4
    var scope = Span<u8>(stack: 3)
    SemEffectCt.propagateCtScope(fnCount: 3, rp, ci, decl, &scope)
    expect(scope[0] == 1 && scope[1] == 3 && scope[2] == 3)
    // Helper 1 is clean (no nested constant_time, no CT_FORBIDDEN); helper 2 is private + nested constant_time -> W0206 (7)!
    expect(SemEffectCt.auditCtContext(decl: decl[1], actual: 0, meta: SemEffectCt.metaPrivate(), ctScopeBits: scope[1]) == 0)
    expect(SemEffectCt.auditCtContext(decl: decl[2], actual: 0, meta: SemEffectCt.metaPrivate(), ctScopeBits: scope[2]) == 7)
    // Helper 1 performing alloc (16) or CT_FORBIDDEN (64) inside CT scope -> diagCtForbiddenInScope (6)!
    expect(SemEffectCt.auditCtContext(decl: decl[1], actual: 64, meta: 0, ctScopeBits: scope[1]) == 6)
}
