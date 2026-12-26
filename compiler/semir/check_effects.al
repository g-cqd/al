/// Unified Dual-Lattice `SemEffectCheck` Engine (`>= 8,192` functions, `proven`, `no_alloc`, `no_recursion`, C11-seed-safe).
///
/// Implements TWO directionally sound lattices over CSR call graphs (`rowPtr[0..fnCount]`, `colIdx`):
/// 1. **Bottom-Up Covariant Effect Lattice (`u64`, `join = |`):**
///    - `bit 0` (`1`): `effNoAlloc` — declared `effects no_alloc` (forbids direct/transitive `effAlloc`)
///    - `bit 1` (`2`): `effNoRecursion` — declared `effects no_recursion` (forbids cycles & indirect recursion)
///    - `bit 2` (`4`): `effConstantTime` — declared `effects constant_time` (CT root / scope seed)
///    - `bit 3` (`8`): `effUnsafe` — uses or declares `effects unsafe`
///    - `bit 4` (`16`): `effAlloc` — performs heap allocation (`HeapBuf`/`UnsafeRawBuffer`)
///    - `bit 5` (`32`): `effNonDet` — non-deterministic op (clock/CSPRNG/indirect call)
///    - `bit 6` (`64`): `effCtForbidden` — secret-branch/div/mem-idx/`async` forbidden inside `inCtScope`
///    - `bit 7` (`128`): `effRec` — participates in or reaches a call-graph cycle / indirect recursion
///    - `bits 8..31` (`effIoMask`): capability bits for `effects io.<cap>` (`io.stdio`, `io.fs`, `io.net`, `io.clock`, ...)
/// 2. **Top-Down Contravariant Security Context (`inCtScope`, via `SemEffectCt`):**
///    - Propagates `inCtScope` downward from `effects constant_time` roots to transitive callees, catching
///      `CT_FORBIDDEN` (`alloc | io | async | div | nonDet`) anywhere in the CT subgraph and `W0206` nested DIT
///      on private/inlined helpers WITHOUT forcing leaf helpers to carry `effects constant_time`.
///
/// Diagnostic codes written to `diagOut[0]` (with offending function ID in `diagOut[1]`):
/// - `0`: clean (`diagOk`)
/// - `1`: `no_alloc` violated (`diagNoAllocViolated`)
/// - `2`: `no_recursion` violated (`diagNoRecursionViolated`)
/// - `3`: undeclared `unsafe` (`diagUndeclaredUnsafe`)
/// - `4`: undeclared `io.<cap>` (`diagUndeclaredIo`)
/// - `5`: legacy non-CT callee violation (`diagNonConstantTimeCall`)
/// - `6`: CT-forbidden op (`alloc`/`io`/`async`/`div`/`nonDet`) inside `inCtScope` (`diagCtForbiddenInScope`)
/// - `7`: `W0206` redundant nested `constant_time` (`MSR DIT`) on private/inlined helper (`diagRedundantNestedDit`)
/// - `8`: fail-closed capacity overflow (`fnCount > 8_192` or undersized buffers) (`diagCapacityOverflow`)
proven mod compiler.semir.check_effects

use compiler.graph.scc
use compiler.semir.check_effects_ct

/// Unified `>= 8,192`-function dual-lattice effect, recursion & `constant_time` verifier (`proven`, C11-seed-safe).
pub struct SemEffectCheck {
    // Maximum capacity & effect bit constants
    pub static fun maxFunctions() -> usize spec { effects no_alloc, no_recursion; ensures result == 8_192 } { 8_192 }
    pub static fun effNoAlloc() -> u64 spec { effects no_alloc, no_recursion; ensures result == 1 } { 1 }
    pub static fun effNoRecursion() -> u64 spec { effects no_alloc, no_recursion; ensures result == 2 } { 2 }
    pub static fun effConstantTime() -> u64 spec { effects no_alloc, no_recursion; ensures result == 4 } { 4 }
    pub static fun effUnsafe() -> u64 spec { effects no_alloc, no_recursion; ensures result == 8 } { 8 }
    pub static fun effAlloc() -> u64 spec { effects no_alloc, no_recursion; ensures result == 16 } { 16 }
    pub static fun effNonDet() -> u64 spec { effects no_alloc, no_recursion; ensures result == 32 } { 32 }
    pub static fun effCtForbidden() -> u64 spec { effects no_alloc, no_recursion; ensures result == 64 } { 64 }
    pub static fun effRec() -> u64 spec { effects no_alloc, no_recursion; ensures result == 128 } { 128 }
    pub static fun effIoCap(_ capIndex: u64) -> u64
    spec { effects no_alloc, no_recursion; requires capIndex < 24; ensures result != 0 } { 1 << (8 + capIndex) }
    /// Conservative covariant effect mask joined onto any function with an unconstrained indirect call (`ALLOC|REC|IO_ALL|NONDET`).
    pub static fun effIndirectConservative() -> u64 spec { effects no_alloc, no_recursion } { 0xFFFF_FFB0 }

    // Diagnostic codes
    pub static var diagOk: u32 spec { effects no_alloc, no_recursion; ensures result == 0 } { 0 }
    pub static var diagNoAllocViolated: u32 spec { effects no_alloc, no_recursion; ensures result == 1 } { 1 }
    pub static var diagNoRecursionViolated: u32 spec { effects no_alloc, no_recursion; ensures result == 2 } { 2 }
    pub static var diagUndeclaredUnsafe: u32 spec { effects no_alloc, no_recursion; ensures result == 3 } { 3 }
    pub static var diagUndeclaredIo: u32 spec { effects no_alloc, no_recursion; ensures result == 4 } { 4 }
    pub static var diagNonConstantTimeCall: u32 spec { effects no_alloc, no_recursion; ensures result == 5 } { 5 }
    pub static var diagCtForbiddenInScope: u32 spec { effects no_alloc, no_recursion; ensures result == 6 } { 6 }
    pub static var diagRedundantNestedDit: u32 spec { effects no_alloc, no_recursion; ensures result == 7 } { 7 }
    pub static var diagCapacityOverflow: u32 spec { effects no_alloc, no_recursion; ensures result == 8 } { 8 }

    /// Propagates one pass of `actualEffects[u] |= (actualEffects[v] & covariantMask)` across CSR call edges `u -> v`.
    /// `covariantMask = 0xFFFF_FFF8` (`effUnsafe | effAlloc | effNonDet | effCtForbidden | effRec | effIoMask`).
    private static fun propagateStep(
        fnCount: usize, _ rowPtr: Span<u32>, _ colIdx: Span<u32>, actualEffects: inout Span<u64>
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        requires fnCount <= 8_192 && fnCount <= actualEffects.count
    } {
        var changed = false
        for u in 0..fnCount {
            if u + 1 >= rowPtr.count { continue }
            let start = rowPtr[u] as usize
            let end = rowPtr[u + 1] as usize
            if start > end || end > colIdx.count { continue }
            for e in start..end {
                let v = colIdx[e] as usize
                if v < fnCount {
                    let propagated: u64 = actualEffects[v] & 0xFFFF_FFF8
                    let merged: u64 = actualEffects[u] | propagated
                    if merged != actualEffects[u] {
                        actualEffects[u] = merged
                        changed = true
                    }
                }
            }
        }
        changed
    }

    private static fun hasRecursiveCallee(
        u: usize, fnCount: usize, _ rowPtr: Span<u32>, _ colIdx: Span<u32>, _ visited: Span<u8>
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        requires u < fnCount && fnCount <= 8_192 && fnCount <= visited.count
    } {
        if u + 1 >= rowPtr.count { return false }
        let start = rowPtr[u] as usize
        let end = rowPtr[u + 1] as usize
        if start > end || end > colIdx.count { return false }
        for e in start..end {
            let v = colIdx[e] as usize
            if v < fnCount && (v == u || visited[v] == 0) { return true }
        }
        false
    }

    /// Seeds `effRec` into `actualEffects[u]` for every node on or directly entering a Kahn cycle (supports all `fnCount <= 8_192`!).
    /// Subsequent monotone `propagateStep` passes propagate `effRec` cleanly to all transitive cycle ancestors with ZERO fixed-64 stack array!
    private static fun seedCycleEffects(
        fnCount: usize, _ rowPtr: Span<u32>, _ colIdx: Span<u32>, _ visited: Span<u8>, actualEffects: inout Span<u64>
    )
    spec {
        effects no_alloc, no_recursion
        requires fnCount <= 8_192 && fnCount <= visited.count && fnCount <= actualEffects.count
    } {
        for u in 0..fnCount {
            if SemEffectCheck.hasRecursiveCallee(u: u, fnCount: fnCount, rowPtr, colIdx, visited) {
                actualEffects[u] = actualEffects[u] | SemEffectCheck.effRec()
            }
        }
    }

    /// Checks whether a `constant_time` function `u` directly calls any non-`constant_time` callee (legacy strict mode).
    private static fun violatesConstantTimeLegacy(
        u: usize, fnCount: usize, _ rowPtr: Span<u32>, _ colIdx: Span<u32>, _ declaredEffects: Span<u64>
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        requires u < fnCount && fnCount <= 8_192 && fnCount <= declaredEffects.count
    } {
        if (declaredEffects[u] & SemEffectCheck.effConstantTime()) == 0 || u + 1 >= rowPtr.count { return false }
        let start = rowPtr[u] as usize
        let end = rowPtr[u + 1] as usize
        if start > end || end > colIdx.count { return false }
        for e in start..end {
            let v = colIdx[e] as usize
            if v < fnCount && (declaredEffects[v] & SemEffectCheck.effConstantTime()) == 0 { return true }
        }
        false
    }

    /// Audits covariant effects (`no_alloc`, `no_recursion`, `unsafe`, `io.<cap>`) for a single function `u`.
    private static fun auditCovariantEffects(decl: u64, actual: u64) -> u32
    spec {
        effects no_alloc, no_recursion
        ensures result <= 4
    } {
        if (decl & SemEffectCheck.effNoAlloc()) != 0 && (actual & SemEffectCheck.effAlloc()) != 0 {
            return SemEffectCheck.diagNoAllocViolated
        }
        if (decl & SemEffectCheck.effNoRecursion()) != 0 && (actual & SemEffectCheck.effRec()) != 0 {
            return SemEffectCheck.diagNoRecursionViolated
        }
        if (actual & SemEffectCheck.effUnsafe()) != 0 && (decl & SemEffectCheck.effUnsafe()) == 0 {
            return SemEffectCheck.diagUndeclaredUnsafe
        }
        let actualIo: u64 = actual & 0xFFFF_FF00
        let declIo: u64 = decl & 0xFFFF_FF00
        if (actualIo & ~declIo) != 0 {
            return SemEffectCheck.diagUndeclaredIo
        }
        0
    }

    private static fun validateBuffers(
        fnCount: usize,
        declLen: usize, dirLen: usize, actLen: usize, indegLen: usize, visLen: usize, topoLen: usize
    ) -> bool
    spec { effects no_alloc, no_recursion } {
        fnCount <= SemEffectCheck.maxFunctions()
            && fnCount <= declLen && fnCount <= dirLen && fnCount <= actLen
            && fnCount <= indegLen && fnCount <= visLen && fnCount <= topoLen
    }

    private static fun runFixedPoint(
        fnCount: usize, _ rowPtr: Span<u32>, _ colIdx: Span<u32>, actualEffects: inout Span<u64>
    )
    spec {
        effects no_alloc, no_recursion
        requires fnCount <= 8_192 && fnCount <= actualEffects.count
    } {
        for _pass in 0..fnCount {
            if !SemEffectCheck.propagateStep(fnCount: fnCount, rowPtr, colIdx, &actualEffects) {
                break
            }
        }
    }

    /// Full Unified Dual-Lattice verifier (`>= 8,192` functions, fail-closed `diagCapacityOverflow`):
    /// - Bottom-up covariant propagation (`ALLOC | REC | IO | UNSAFE | NONDET | CT_FORBIDDEN`)
    /// - Conservative indirect-call taint (`metaFlags[u] & metaHasIndirectCall != 0` joins `ALLOC|REC|IO|NONDET`)
    /// - Exact Kahn cycle & ancestor detection across ALL `fnCount <= 8_192` (zero 64-fn cliff!)
    /// - Top-down contravariant `inCtScope` propagation (`diagCtForbiddenInScope` & `W0206` `diagRedundantNestedDit`).
    pub static fun checkModuleEffectsDual(
        fnCount: usize,
        _ rowPtr: Span<u32>,
        _ colIdx: Span<u32>,
        _ declaredEffects: Span<u64>,
        _ directEffects: Span<u64>,
        _ metaFlags: Span<u32>,
        actualEffects: inout Span<u64>,
        indeg: inout Span<u32>,
        visited: inout Span<u8>,
        topoOrder: inout Span<u32>,
        inCtScope: inout Span<u8>,
        diagOut: inout Span<u32>
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires diagOut.count >= 2
        ensures result <= 8
    } {
        diagOut[0] = 0
        diagOut[1] = 0
        let bufOk: bool = SemEffectCheck.validateBuffers(
            fnCount: fnCount, declLen: declaredEffects.count, dirLen: directEffects.count, actLen: actualEffects.count,
            indegLen: indeg.count, visLen: visited.count, topoLen: topoOrder.count
        )
        if !bufOk || fnCount > metaFlags.count || fnCount > inCtScope.count {
            diagOut[0] = SemEffectCheck.diagCapacityOverflow
            return SemEffectCheck.diagCapacityOverflow
        }
        for u in 0..fnCount {
            let ind: u64 = (metaFlags[u] & SemEffectCt.metaHasIndirectCall()) != 0 ? SemEffectCheck.effIndirectConservative() : 0
            actualEffects[u] = directEffects[u] | ind
        }
        let sorted: usize = SelfHostGraph.kahnTopoSort(
            nodeCount2: fnCount, rowPtr, colIdx, &indeg, &visited, &topoOrder
        )
        if !SelfHostGraph.isDag(visited: sorted, nodeCount2: fnCount) {
            SemEffectCheck.seedCycleEffects(fnCount: fnCount, rowPtr, colIdx, visited, &actualEffects)
        }
        SemEffectCheck.runFixedPoint(fnCount: fnCount, rowPtr, colIdx, &actualEffects)
        SemEffectCt.propagateCtScope(fnCount: fnCount, rowPtr, colIdx, declaredEffects, &inCtScope)

        for u in 0..fnCount {
            let covErr: u32 = SemEffectCheck.auditCovariantEffects(decl: declaredEffects[u], actual: actualEffects[u])
            let ctErr: u32 = covErr != 0 ? covErr : SemEffectCt.auditCtContext(
                decl: declaredEffects[u], actual: actualEffects[u], meta: metaFlags[u], ctScopeBits: inCtScope[u]
            )
            if ctErr != 0 {
                diagOut[0] = ctErr
                diagOut[1] = u as u32
                return ctErr
            }
        }
        0
    }

    /// Monomorphic `effects(f)` effect-polymorphism forwarding check (`BSOTA-21`, `t823`).
    ///
    /// Resolves calling a higher-order function with base effects `calleeBaseMask` and a concrete
    /// closure argument whose effect mask is `argClosureEffectMask` from a caller declaring
    /// `callerDeclaredMask` — zero pessimistic `effIndirectConservative()` taint!
    /// - Passes (`0`) in pure `no_alloc` callers when both callee and closure are pure `no_alloc`.
    /// - Rejects allocating (`diagNoAllocViolated`), recursive (`diagNoRecursionViolated`),
    ///   `unsafe` (`diagUndeclaredUnsafe`), or `io.*` (`diagUndeclaredIo`) closures.
    /// - Preserves strict `constant_time` enforcement: rejects non-CT closures (`diagNonConstantTimeCall`)
    ///   and CT-forbidden ops (`diagCtForbiddenInScope`).
    pub static fun resolveForwardedEffects(
        callerDeclaredMask: u64,
        calleeBaseMask: u64,
        argClosureEffectMask: u64
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        ensures result <= 6
    } {
        let effectiveActual: u64 = (calleeBaseMask | argClosureEffectMask) & 0xFFFF_FFF8
        let covErr: u32 = SemEffectCheck.auditCovariantEffects(decl: callerDeclaredMask, actual: effectiveActual)
        if covErr != 0 {
            return covErr
        }
        if (callerDeclaredMask & SemEffectCheck.effConstantTime()) != 0 {
            let ctForbiddenBits: u64 = SemEffectCheck.effAlloc() | SemEffectCheck.effNonDet() | SemEffectCheck.effCtForbidden() | 0xFFFF_FF00
            if (effectiveActual & ctForbiddenBits) != 0 {
                return SemEffectCheck.diagCtForbiddenInScope
            }
            if (argClosureEffectMask & SemEffectCheck.effConstantTime()) == 0 {
                return SemEffectCheck.diagNonConstantTimeCall
            }
        }
        0
    }

    /// Joins a monomorphized forwarded higher-order call's exact covariant effect mask into
    /// `directEffects[callerIdx]` so full CSR fixed-point propagation stays exact without indirect taint.
    pub static fun applyForwardedCallMask(
        callerIdx: usize,
        calleeBaseMask: u64,
        argClosureEffectMask: u64,
        directEffects: inout Span<u64>
    )
    spec {
        effects no_alloc, no_recursion
        requires callerIdx < directEffects.count
    } {
        directEffects[callerIdx] = directEffects[callerIdx] | ((calleeBaseMask | argClosureEffectMask) & 0xFFFF_FFF8)
    }

    /// Backwards-compatible CSR call-graph effect checker (`fnCount <= 8_192`, fail-closed `diagCapacityOverflow`).
    /// Preserves all existing callers (`SemPipeline`, `EffectCaps`) while removing the old `fnCount <= 64` cycle cliff.
    pub static fun checkModuleEffects(
        fnCount: usize,
        _ rowPtr: Span<u32>,
        _ colIdx: Span<u32>,
        _ declaredEffects: Span<u64>,
        _ directEffects: Span<u64>,
        actualEffects: inout Span<u64>,
        indeg: inout Span<u32>,
        visited: inout Span<u8>,
        topoOrder: inout Span<u32>,
        diagOut: inout Span<u32>
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires diagOut.count >= 2
        ensures result <= 8
    } {
        diagOut[0] = 0
        diagOut[1] = 0
        let bufOk: bool = SemEffectCheck.validateBuffers(
            fnCount: fnCount, declLen: declaredEffects.count, dirLen: directEffects.count, actLen: actualEffects.count,
            indegLen: indeg.count, visLen: visited.count, topoLen: topoOrder.count
        )
        if !bufOk {
            diagOut[0] = SemEffectCheck.diagCapacityOverflow
            return SemEffectCheck.diagCapacityOverflow
        }
        for u in 0..fnCount {
            actualEffects[u] = directEffects[u]
        }
        let sorted: usize = SelfHostGraph.kahnTopoSort(
            nodeCount2: fnCount, rowPtr, colIdx, &indeg, &visited, &topoOrder
        )
        if !SelfHostGraph.isDag(visited: sorted, nodeCount2: fnCount) {
            SemEffectCheck.seedCycleEffects(fnCount: fnCount, rowPtr, colIdx, visited, &actualEffects)
        }
        SemEffectCheck.runFixedPoint(fnCount: fnCount, rowPtr, colIdx, &actualEffects)

        for u in 0..fnCount {
            let covErr: u32 = SemEffectCheck.auditCovariantEffects(decl: declaredEffects[u], actual: actualEffects[u])
            let err: u32 = covErr != 0 ? covErr : (
                SemEffectCheck.violatesConstantTimeLegacy(u: u, fnCount: fnCount, rowPtr, colIdx, declaredEffects)
                    ? SemEffectCheck.diagNonConstantTimeCall
                    : 0
            )
            if err != 0 {
                diagOut[0] = err
                diagOut[1] = u as u32
                return err
            }
        }
        0
    }
}

test "SemEffectCheck dual-lattice: 128 fns (>64 cap), cycle ancestors, unsafe/alloc, indirect calls, inCtScope, W0206 & overflow" {
    // 1. Legacy API compatibility check
    var rp2 = Span<u32>(stack: 3)
    rp2[0] = 0
    rp2[1] = 1
    rp2[2] = 1
    var ci2 = Span<u32>(stack: 1)
    ci2[0] = 1
    var decl2 = Span<u64>(stack: 2)
    decl2[0] = 5
    decl2[1] = 5
    var dir2 = Span<u64>(stack: 2)
    dir2[0] = 0
    dir2[1] = 0
    var act2 = Span<u64>(stack: 2)
    var indeg2 = Span<u32>(stack: 2)
    var vis2 = Span<u8>(stack: 2)
    var topo2 = Span<u32>(stack: 2)
    var diag = Span<u32>(stack: 2)
    expect(SemEffectCheck.checkModuleEffects(fnCount: 2, rp2, ci2, decl2, dir2, &act2, &indeg2, &vis2, &topo2, &diag) == 0)
    decl2[0] = 4
    decl2[1] = 0
    expect(SemEffectCheck.checkModuleEffects(fnCount: 2, rp2, ci2, decl2, dir2, &act2, &indeg2, &vis2, &topo2, &diag) == 5)

    // 2. 128-function graph (> old 64 cap!): chain 0->1->...->125, mutual cycle 126<->127, and 125->126 (ancestor of cycle!)
    var rp = Span<u32>(stack: 129)
    var ci = Span<u32>(stack: 128)
    var decl = Span<u64>(stack: 128)
    var dir = Span<u64>(stack: 128)
    var meta = Span<u32>(stack: 128)
    var act = Span<u64>(stack: 128)
    var indeg = Span<u32>(stack: 128)
    var vis = Span<u8>(stack: 128)
    var topo = Span<u32>(stack: 128)
    var scope = Span<u8>(stack: 128)
    for i in 0..128 {
        decl[i] = 0
        dir[i] = 0
        meta[i] = 0
        rp[i] = i as u32
    }
    rp[128] = 128
    for i in 0..126 {
        ci[i] = (i + 1) as u32
    }
    ci[126] = 127
    ci[127] = 126

    // Ancestor fn 0 declaring no_recursion reaches cycle 126<->127 through 126 hops (> 64!) -> MUST fail with diagNoRecursionViolated (2)!
    decl[0] = SemEffectCheck.effNoRecursion()
    let rCyc: u32 = SemEffectCheck.checkModuleEffectsDual(fnCount: 128, rp, ci, decl, dir, meta, &act, &indeg, &vis, &topo, &scope, &diag)
    expect(rCyc == SemEffectCheck.diagNoRecursionViolated && diag[1] == 0)

    // Break cycle (127 -> no edges), verify transitive no_alloc & undeclared unsafe from leaf 127 to root 0!
    rp[128] = 127
    decl[0] = SemEffectCheck.effNoAlloc()
    dir[127] = SemEffectCheck.effAlloc()
    expect(SemEffectCheck.checkModuleEffectsDual(fnCount: 128, rp, ci, decl, dir, meta, &act, &indeg, &vis, &topo, &scope, &diag) == SemEffectCheck.diagNoAllocViolated)

    decl[0] = 0
    dir[127] = SemEffectCheck.effUnsafe()
    expect(SemEffectCheck.checkModuleEffectsDual(fnCount: 128, rp, ci, decl, dir, meta, &act, &indeg, &vis, &topo, &scope, &diag) == SemEffectCheck.diagUndeclaredUnsafe)

    // 3. Conservative indirect-call taint: leaf 127 has metaHasIndirectCall -> violates no_recursion on root 0!
    dir[127] = 0
    decl[0] = SemEffectCheck.effNoRecursion()
    meta[127] = SemEffectCt.metaHasIndirectCall()
    expect(SemEffectCheck.checkModuleEffectsDual(fnCount: 128, rp, ci, decl, dir, meta, &act, &indeg, &vis, &topo, &scope, &diag) == SemEffectCheck.diagNoRecursionViolated)

    // 4. Top-down contravariant inCtScope: root 0 is constant_time, leaf 127 is plain private helper -> CLEAN (0)!
    meta[127] = SemEffectCt.metaPrivate()
    decl[0] = SemEffectCheck.effConstantTime()
    expect(SemEffectCheck.checkModuleEffectsDual(fnCount: 128, rp, ci, decl, dir, meta, &act, &indeg, &vis, &topo, &scope, &diag) == 0)
    expect((scope[127] & 3) == 3)

    // Private helper 127 redundantly declares constant_time inside outer CT scope -> W0206 diagRedundantNestedDit (7)!
    decl[127] = SemEffectCheck.effConstantTime()
    expect(SemEffectCheck.checkModuleEffectsDual(fnCount: 128, rp, ci, decl, dir, meta, &act, &indeg, &vis, &topo, &scope, &diag) == SemEffectCheck.diagRedundantNestedDit && diag[1] == 127)

    // Leaf 127 performs CT_FORBIDDEN op inside CT scope -> diagCtForbiddenInScope (6)!
    decl[127] = 0
    dir[127] = SemEffectCheck.effCtForbidden()
    expect(SemEffectCheck.checkModuleEffectsDual(fnCount: 128, rp, ci, decl, dir, meta, &act, &indeg, &vis, &topo, &scope, &diag) == SemEffectCheck.diagCtForbiddenInScope)

    // 5. Fail-closed capacity overflow (> 8,192 or > buffer length) -> diagCapacityOverflow (8)!
    expect(SemEffectCheck.checkModuleEffectsDual(fnCount: 8_193, rp, ci, decl, dir, meta, &act, &indeg, &vis, &topo, &scope, &diag) == SemEffectCheck.diagCapacityOverflow)
    expect(SemEffectCheck.checkModuleEffects(fnCount: 200, rp, ci, decl, dir, &act, &indeg, &vis, &topo, &diag) == SemEffectCheck.diagCapacityOverflow)
}
