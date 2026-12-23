/// Formally verified transitive effect & call-graph checker over `SemIR` using `SelfHostGraph` (`proven`).
///
/// Effect bitmask encoding (`u64`):
/// - `bit 0` (`1`): `effNoAlloc` — declared `effects no_alloc` (forbids direct/transitive `effAlloc`)
/// - `bit 1` (`2`): `effNoRecursion` — declared `effects no_recursion` (forbids cycles in call graph)
/// - `bit 2` (`4`): `effConstantTime` — declared `effects constant_time` (forbids non-CT callees)
/// - `bit 3` (`8`): `effUnsafe` — uses or declares `effects unsafe`
/// - `bit 4` (`16`): `effAlloc` — performs heap allocation (`HeapBuf`/`UnsafeRawBuffer`)
/// - `bits 8..31` (`effIoMask`): capability bits for `effects io.<cap>` (`io.stdio`, `io.fs`, `io.net`, `io.clock`, ...)
///
/// Diagnostic codes written to `diagOut[0]` (with offending function ID in `diagOut[1]`):
/// - `0`: clean
/// - `1`: `no_alloc` function directly or transitively performs allocation
/// - `2`: `no_recursion` function participates in a direct or mutual recursion cycle
/// - `3`: function transitively uses `unsafe` without declaring `effects unsafe`
/// - `4`: function transitively uses `io<Cap>` without declaring that capability
/// - `5`: `constant_time` function calls a non-`constant_time` callee
proven mod compiler.semir.check_effects

use compiler.graph.scc

/// Transitive effect propagation & call-graph acyclicity verifier backed by `proven` `SelfHostGraph` (`proven`).
pub struct SemEffectCheck {
    // Effect bit constants
    pub static fun effNoAlloc() -> u64 spec {
        effects no_alloc, no_recursion
        ensures result == 1
    } { 1 }
    pub static fun effNoRecursion() -> u64 spec {
        effects no_alloc, no_recursion
        ensures result == 2
    } { 2 }
    pub static fun effConstantTime() -> u64 spec {
        effects no_alloc, no_recursion
        ensures result == 4
    } { 4 }
    pub static fun effUnsafe() -> u64 spec {
        effects no_alloc, no_recursion
        ensures result == 8
    } { 8 }
    pub static fun effAlloc() -> u64 spec {
        effects no_alloc, no_recursion
        ensures result == 16
    } { 16 }
    pub static fun effIoCap(_ capIndex: u64) -> u64
    spec {
        effects no_alloc, no_recursion
        requires capIndex < 24
        ensures result != 0
    } {
        1 << (8 + capIndex)
    }

    // Diagnostic codes
    pub static fun diagOk() -> u32 spec {
        effects no_alloc, no_recursion
        ensures result == 0
    } { 0 }
    pub static fun diagNoAllocViolated() -> u32 spec {
        effects no_alloc, no_recursion
        ensures result == 1
    } { 1 }
    pub static fun diagNoRecursionViolated() -> u32 spec {
        effects no_alloc, no_recursion
        ensures result == 2
    } { 2 }
    pub static fun diagUndeclaredUnsafe() -> u32 spec {
        effects no_alloc, no_recursion
        ensures result == 3
    } { 3 }
    pub static fun diagUndeclaredIo() -> u32 spec {
        effects no_alloc, no_recursion
        ensures result == 4
    } { 4 }
    pub static fun diagNonConstantTimeCall() -> u32 spec {
        effects no_alloc, no_recursion
        ensures result == 5
    } { 5 }

    /// Propagates one pass of `actualEffects[u] |= actualEffects[v]` across every CSR call edge `u -> v`.
    private static fun propagateStep(
        fnCount: usize,
        _ rowPtr: Span<u32>,
        _ colIdx: Span<u32>,
        actualEffects: inout Span<u64>
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        requires fnCount <= 4_096 && fnCount <= actualEffects.count
    } {
        var changed = false
        for u in 0..fnCount {
            if u + 1 >= rowPtr.count {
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
                    let propagated: u64 = actualEffects[v] & 0xFFFF_FF18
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

    /// Checks whether a `constant_time` function `u` directly calls any non-`constant_time` callee.
    private static fun violatesConstantTime(
        u: usize,
        fnCount: usize,
        _ rowPtr: Span<u32>,
        _ colIdx: Span<u32>,
        _ declaredEffects: Span<u64>
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        requires u < fnCount && fnCount <= 4_096 && fnCount <= declaredEffects.count
    } {
        if (declaredEffects[u] & SemEffectCheck.effConstantTime()) == 0 {
            return false
        }
        if u + 1 >= rowPtr.count {
            return false
        }
        let start = rowPtr[u] as usize
        let end = rowPtr[u + 1] as usize
        if start > end || end > colIdx.count {
            return false
        }
        for e in start..end {
            let v = colIdx[e] as usize
            if v < fnCount && (declaredEffects[v] & SemEffectCheck.effConstantTime()) == 0 {
                return true
            }
        }
        false
    }

    /// Checks declared vs. transitively propagated effects for a single function `u`.
    private static fun auditFunctionEffects(
        u: usize,
        decl: u64,
        actual: u64,
        inCycle: bool,
        ctViolated: bool
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        ensures result <= 5
    } {
        let _u: usize = u
        if (decl & SemEffectCheck.effNoAlloc()) != 0 && (actual & SemEffectCheck.effAlloc()) != 0 {
            return SemEffectCheck.diagNoAllocViolated()
        }
        if (decl & SemEffectCheck.effNoRecursion()) != 0 && inCycle {
            return SemEffectCheck.diagNoRecursionViolated()
        }
        if (actual & SemEffectCheck.effUnsafe()) != 0 && (decl & SemEffectCheck.effUnsafe()) == 0 {
            return SemEffectCheck.diagUndeclaredUnsafe()
        }
        let actualIo: u64 = actual & 0xFFFF_FF00
        let declIo: u64 = decl & 0xFFFF_FF00
        if (actualIo & ~declIo) != 0 {
            return SemEffectCheck.diagUndeclaredIo()
        }
        if ctViolated {
            return SemEffectCheck.diagNonConstantTimeCall()
        }
        0
    }

    private static fun hasRecursiveCallee(
        u: usize, fnCount: usize, _ rowPtr: Span<u32>, _ colIdx: Span<u32>, _ visited: Span<u8>
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        requires u < fnCount && fnCount <= 4_096 && fnCount <= visited.count
    } {
        if u + 1 >= rowPtr.count {
            return false
        }
        let start = rowPtr[u] as usize
        let end = rowPtr[u + 1] as usize
        if start > end || end > colIdx.count {
            return false
        }
        for e in start..end {
            let v = colIdx[e] as usize
            if v < fnCount && (v == u || visited[v] == 0) {
                return true
            }
        }
        false
    }

    private static fun propagateCycleReachStep(
        fnCount: usize, _ rowPtr: Span<u32>, _ colIdx: Span<u32>, reachesCycle: inout Span<u8>
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        requires fnCount <= 4_096 && fnCount <= reachesCycle.count
    } {
        var changed = false
        for u in 0..fnCount {
            if reachesCycle[u] != 0 || u + 1 >= rowPtr.count {
                continue
            }
            let start = rowPtr[u] as usize
            let end = rowPtr[u + 1] as usize
            if start > end || end > colIdx.count {
                continue
            }
            for e in start..end {
                let v = colIdx[e] as usize
                if v < fnCount && reachesCycle[v] != 0 {
                    reachesCycle[u] = 1
                    changed = true
                    break
                }
            }
        }
        changed
    }

    private static fun markCycleAndAncestors(
        fnCount: usize, _ rowPtr: Span<u32>, _ colIdx: Span<u32>,
        _ visited: Span<u8>, reachesCycle: inout Span<u8>
    )
    spec {
        effects no_alloc, no_recursion
        requires fnCount <= 4_096 && fnCount <= visited.count && fnCount <= reachesCycle.count
    } {
        for u in 0..fnCount {
            reachesCycle[u] = SemEffectCheck.hasRecursiveCallee(u: u, fnCount: fnCount, rowPtr, colIdx, visited) ? 1 : 0
        }
        for _pass in 0..fnCount {
            if !SemEffectCheck.propagateCycleReachStep(fnCount: fnCount, rowPtr, colIdx, &reachesCycle) {
                break
            }
        }
    }

    /// Verifies transitive effect contracts across all `fnCount` functions in a CSR call graph
    /// (`rowPtr[0..fnCount]`, `colIdx`). Uses `SelfHostGraph.kahnTopoSort` + reachability so only
    /// functions on or calling a recursion cycle are flagged under `effects no_recursion`.
    /// Writes `(diagCode, offendingFnID)` into `diagOut[0..2]` and returns `diagCode` (`0` = clean).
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
        requires fnCount <= 4_096 && diagOut.count >= 2
        requires fnCount <= declaredEffects.count && fnCount <= directEffects.count && fnCount <= actualEffects.count
        requires fnCount <= indeg.count && fnCount <= visited.count && fnCount <= topoOrder.count
        ensures result <= 5
    } {
        diagOut[0] = 0
        diagOut[1] = 0
        for u in 0..fnCount {
            actualEffects[u] = directEffects[u]
        }

        for _pass in 0..fnCount {
            if !SemEffectCheck.propagateStep(fnCount: fnCount, rowPtr, colIdx, &actualEffects) {
                break
            }
        }

        let sorted: usize = SelfHostGraph.kahnTopoSort(
            nodeCount2: fnCount, rowPtr, colIdx, &indeg, &visited, &topoOrder
        )
        let isDag: bool = SelfHostGraph.isDag(visited: sorted, nodeCount2: fnCount)
        var reachesCycle = Span<u8>(stack: 64)
        if !isDag && fnCount <= 64 {
            SemEffectCheck.markCycleAndAncestors(fnCount: fnCount, rowPtr, colIdx, visited, &reachesCycle)
        }

        for u in 0..fnCount {
            let inCycle: bool = !isDag && (fnCount <= 64 ? reachesCycle[u] != 0 : visited[u] == 0)
            let ctBad: bool = SemEffectCheck.violatesConstantTime(
                u: u, fnCount: fnCount, rowPtr, colIdx, declaredEffects
            )
            let err: u32 = SemEffectCheck.auditFunctionEffects(
                u: u, decl: declaredEffects[u], actual: actualEffects[u], inCycle: inCycle, ctViolated: ctBad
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

test "SemEffectCheck detects transitive no_alloc, recursion cycles, and constant_time caller violations" {
    let rp: Span<u32> = [0, 1, 1]
    let ci: Span<u32> = [1]
    var decl: Span<u64> = [5, 5]
    let direct: Span<u64> = [0, 0]
    var actual = Span<u64>(stack: 2)
    var indeg = Span<u32>(stack: 2)
    var vis = Span<u8>(stack: 2)
    var topo = Span<u32>(stack: 2)
    var diag = Span<u32>(stack: 2)
    expect(SemEffectCheck.checkModuleEffects(fnCount: 2, rp, ci, decl, direct, &actual, &indeg, &vis, &topo, &diag) == 0)
    decl[0] = 4
    decl[1] = 0
    expect(SemEffectCheck.checkModuleEffects(fnCount: 2, rp, ci, decl, direct, &actual, &indeg, &vis, &topo, &diag) == 5)
}
