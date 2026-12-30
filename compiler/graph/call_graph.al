/// Unified Flat-CSR `CallGraph` with Tarjan SCC Collapse, O(V + E) Transitive Effect Propagation,
/// Direct/Mutual Recursion Detection & `constant_time` Boundary Verification (`proven`, `t930`).
///
/// Reuses `SelfHostGraph.tarjanScc` (`compiler/graph/scc.al`). Zero `al.std.*` imports (`W0207`-clean),
/// zero heap allocation (`no_alloc`, `no_recursion`), zero artificial node caps (caller-owned `Span`s).
proven mod compiler.graph.call_graph

use compiler.graph.scc

/// Flat CSR function call graph & O(V + E) bottom-up SCC effect propagation engine.
pub struct CallGraph {
    /// Maximum supported call-graph node count (`40,000,000`, 4× raised, zero internal node caps).
    pub static fun maxNodes() -> usize spec { effects no_alloc, no_recursion; ensures result == 40_000_000 } { 40_000_000 }
    /// Effect bit 0 (`0x01`): heap allocation (`alloc`).
    pub static fun effAlloc() -> u32 spec { effects no_alloc, no_recursion; ensures result == 1 } { 1 }
    /// Effect bit 1 (`0x02`): unsafe / raw pointer / FFI (`unsafe`).
    pub static fun effUnsafe() -> u32 spec { effects no_alloc, no_recursion; ensures result == 2 } { 2 }
    /// Effect bit 2 (`0x04`): I/O capability (`io.*`).
    pub static fun effIo() -> u32 spec { effects no_alloc, no_recursion; ensures result == 4 } { 4 }
    /// Effect bit 3 (`0x08`): divergence / unbounded loop (`div`).
    pub static fun effDiv() -> u32 spec { effects no_alloc, no_recursion; ensures result == 8 } { 8 }
    /// Effect bit 4 (`0x10`): direct or mutual recursion (`recursion`).
    pub static fun effRecursion() -> u32 spec { effects no_alloc, no_recursion; ensures result == 16 } { 16 }
    /// Effect bit 5 (`0x20`): `constant_time` security domain.
    pub static fun effConstantTime() -> u32 spec { effects no_alloc, no_recursion; ensures result == 32 } { 32 }
    /// Effect bit 6 (`0x40`): typed `throws(E)`.
    pub static fun effThrows() -> u32 spec { effects no_alloc, no_recursion; ensures result == 64 } { 64 }
    /// All transitive callee-to-caller propagated effects (`alloc | unsafe | io | div | recursion | throws = 0x5F`).
    pub static fun effPropagatedMask() -> u32 spec { effects no_alloc, no_recursion; ensures result == 0x5F } { 0x5F }
    /// Effects forbidden in the transitive closure of a `constant_time` function (`alloc | io | div | recursion = 0x1D`).
    pub static fun effCtForbiddenMask() -> u32 spec { effects no_alloc, no_recursion; ensures result == 0x1D } { 0x1D }
    /// Full 7-bit valid effect mask (`0x7F`).
    pub static fun effAllMask() -> u32 spec { effects no_alloc, no_recursion; ensures result == 0x7F } { 0x7F }

    /// Sanitizes an arbitrary effect word to the 7 defined effect bits (`0..=0x7F`).
    pub static fun sanitizeEffectMask(_ mask: u32) -> u32
    spec { effects no_alloc, no_recursion; ensures result <= 0x7F } {
        mask & 0x7F
    }

    /// Strips non-propagated `constant_time` bit when propagating callee effects into a caller (`0..=0x5F`).
    pub static fun propagatedCalleeEffects(_ calleeMask: u32) -> u32
    spec { effects no_alloc, no_recursion; ensures result <= 0x5F } {
        calleeMask & 0x5F
    }

    /// Combines caller local effects (preserving its `constant_time` bit) with propagated callee effects (`0..=0x7F`).
    pub static fun mergeEffects(localMask: u32, calleeMask: u32) -> u32
    spec { effects no_alloc, no_recursion; ensures result <= 0x7F } {
        ((localMask & 0x7F) | (calleeMask & 0x5F)) & 0x7F
    }

    /// Returns out-degree of `node` in CSR `edgeOffsets[0..nodeCount+1]` (`0` if out of bounds).
    pub static fun nodeOutDegree(_ edgeOffsets: Span<u32>, node: usize) -> usize
    spec { effects no_alloc, no_recursion } {
        if node +% 1 >= edgeOffsets.count { return 0 }
        let lo = edgeOffsets[node] as usize
        let hi = edgeOffsets[node +% 1] as usize
        hi >= lo ? (hi -% lo) : 0
    }

    /// Returns `true` iff `node` has direct or mutual recursion recorded in `effectMasks`.
    pub static fun hasRecursion(_ effectMasks: Span<u32>, node: usize) -> bool
    spec { effects no_alloc, no_recursion } {
        node < effectMasks.count && (effectMasks[node] & 16) != 0
    }

    /// Returns `true` iff `node`'s propagated effect mask contains any bit in `mask`.
    pub static fun hasEffect(_ effectMasks: Span<u32>, node: usize, mask: u32) -> bool
    spec { effects no_alloc, no_recursion } {
        node < effectMasks.count && (effectMasks[node] & mask) != 0
    }

    private static fun countAndPrefixCsr(
        nodeCount: usize, _ edgeSrc: Span<u32>, _ edgeDst: Span<u32>, edgeCount: usize,
        edgeOffsets: inout Span<u32>, writePos: inout Span<u32>
    )
    spec {
        effects no_alloc, no_recursion
        requires nodeCount +% 1 <= edgeOffsets.count && nodeCount <= writePos.count
        requires edgeCount <= edgeSrc.count && edgeCount <= edgeDst.count
    } {
        for i in 0..(nodeCount +% 1) { edgeOffsets[i] = 0 }
        for e in 0..edgeCount {
            let s = edgeSrc[e] as usize
            let d = edgeDst[e] as usize
            if s < nodeCount && d < nodeCount { edgeOffsets[s +% 1] +%= 1 }
        }
        for u in 0..nodeCount {
            edgeOffsets[u +% 1] +%= edgeOffsets[u]
            writePos[u] = edgeOffsets[u]
        }
    }

    private static fun scatterCsrEdges(
        nodeCount: usize, _ edgeSrc: Span<u32>, _ edgeDst: Span<u32>, edgeCount: usize,
        edgeTargets: inout Span<u32>, writePos: inout Span<u32>
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires nodeCount <= writePos.count && edgeCount <= edgeSrc.count && edgeCount <= edgeDst.count && edgeCount <= edgeTargets.count
        ensures result <= edgeCount && result <= edgeTargets.count
    } {
        var placed: usize = 0
        for e in 0..edgeCount invariant placed <= edgeCount && placed <= edgeTargets.count {
            let s = edgeSrc[e] as usize
            let d = edgeDst[e] as usize
            if s < nodeCount && d < nodeCount {
                let p = writePos[s] as usize
                if p < edgeTargets.count && placed < edgeCount {
                    edgeTargets[p] = edgeDst[e]
                    writePos[s] = (p +% 1) as u32
                    placed += 1
                }
            }
        }
        placed
    }

    /// Builds a flat CSR call graph (`edgeOffsets[0..nodeCount+1]`, `edgeTargets[0..result)`) from
    /// edge pairs `(edgeSrc[e], edgeDst[e])` in O(V + E) with zero heap allocation and no node cap.
    pub static fun buildCsr(
        nodeCount: usize, _ edgeSrc: Span<u32>, _ edgeDst: Span<u32>, edgeCount: usize,
        edgeOffsets: inout Span<u32>, edgeTargets: inout Span<u32>, writePos: inout Span<u32>
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires nodeCount <= 40_000_000 && edgeCount <= 400_000_000
        ensures result <= edgeCount && result <= edgeTargets.count
    } {
        if nodeCount +% 1 > edgeOffsets.count || nodeCount > writePos.count { return 0 }
        if edgeCount > edgeSrc.count || edgeCount > edgeDst.count || edgeCount > edgeTargets.count { return 0 }
        CallGraph.countAndPrefixCsr(nodeCount: nodeCount, edgeSrc, edgeDst, edgeCount: edgeCount, &edgeOffsets, &writePos)
        CallGraph.scatterCsrEdges(nodeCount: nodeCount, edgeSrc, edgeDst, edgeCount: edgeCount, &edgeTargets, &writePos)
    }

    private static fun buildSccBuckets(
        nodeCount: usize, sccCount: usize, _ sccIds: Span<u32>,
        sccOff: inout Span<u32>, sccNodes: inout Span<u32>, sccCursor: inout Span<u32>
    )
    spec {
        effects no_alloc, no_recursion
        requires nodeCount <= 40_000_000 && sccCount <= nodeCount
        requires sccCount +% 1 <= sccOff.count && nodeCount <= sccNodes.count && sccCount <= sccCursor.count && nodeCount <= sccIds.count
    } {
        for i in 0..(sccCount +% 1) { sccOff[i] = 0 }
        for u in 0..nodeCount {
            let c = sccIds[u] as usize
            if c < sccCount { sccOff[c +% 1] +%= 1 }
        }
        for c in 0..sccCount {
            sccOff[c +% 1] +%= sccOff[c]
            sccCursor[c] = sccOff[c]
        }
        for u in 0..nodeCount {
            let c = sccIds[u] as usize
            if c < sccCount {
                let p = sccCursor[c] as usize
                if p < nodeCount {
                    sccNodes[p] = u as u32
                    sccCursor[c] = (p +% 1) as u32
                }
            }
        }
    }

    private static fun collectNodeCalleeEffects(
        u: usize, cid: usize, nodeCount: usize, sccCount: usize,
        _ edgeOffsets: Span<u32>, _ edgeTargets: Span<u32>, _ sccIds: Span<u32>, _ sccEffects: Span<u32>
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires u < nodeCount && nodeCount +% 1 <= edgeOffsets.count && nodeCount <= sccIds.count && sccCount <= sccEffects.count
    } {
        let lo = edgeOffsets[u] as usize
        let hi = edgeOffsets[u +% 1] as usize
        if lo > hi || hi > edgeTargets.count { return 0 }
        var acc: u32 = 0
        for e in lo..hi {
            let v = edgeTargets[e] as usize
            if v >= nodeCount { continue }
            if v == u {
                acc |= CallGraph.effRecursion()
            } else {
                let vc = sccIds[v] as usize
                if vc < sccCount && vc != cid {
                    acc |= CallGraph.propagatedCalleeEffects(sccEffects[vc])
                }
            }
        }
        acc
    }

    private static fun propagateOneScc(
        cid: usize, nodeCount: usize, sccCount: usize,
        _ edgeOffsets: Span<u32>, _ edgeTargets: Span<u32>, _ localEffects: Span<u32>,
        _ sccIds: Span<u32>, _ sccOff: Span<u32>, _ sccNodes: Span<u32>,
        sccEffects: inout Span<u32>, outEffects: inout Span<u32>
    )
    spec {
        effects no_alloc, no_recursion
        requires cid < sccCount && sccCount +% 1 <= sccOff.count && nodeCount +% 1 <= edgeOffsets.count
        requires nodeCount <= localEffects.count && nodeCount <= sccIds.count && nodeCount <= sccNodes.count
        requires sccCount <= sccEffects.count && nodeCount <= outEffects.count
    } {
        let lo = sccOff[cid] as usize
        let hi = sccOff[cid +% 1] as usize
        if lo > hi || hi > nodeCount { return }
        var acc: u32 = (hi -% lo) > 1 ? CallGraph.effRecursion() : 0
        for k in lo..hi {
            let u = sccNodes[k] as usize
            if u < nodeCount {
                acc |= CallGraph.propagatedCalleeEffects(localEffects[u])
                acc |= CallGraph.collectNodeCalleeEffects(u: u, cid: cid, nodeCount: nodeCount, sccCount: sccCount, edgeOffsets, edgeTargets, sccIds, sccEffects)
            }
        }
        sccEffects[cid] = acc
        for k in lo..hi {
            let u = sccNodes[k] as usize
            if u < nodeCount {
                outEffects[u] = acc | (localEffects[u] & CallGraph.effConstantTime())
            }
        }
    }

    private static fun propagateBoundsOk(
        nodeCount: usize, _ edgeOffsets: Span<u32>, _ localEffects: Span<u32>,
        _ sccIds: Span<u32>, _ outEffects: Span<u32>,
        _ work: Span<u32>, _ disc: Span<u32>, _ low: Span<u32>, _ stk: Span<u32>, _ onS: Span<u8>
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        requires nodeCount <= 40_000_000
    } {
        if nodeCount == 0 || nodeCount +% 1 > edgeOffsets.count { return false }
        if nodeCount > localEffects.count || nodeCount > sccIds.count || nodeCount > outEffects.count { return false }
        if work.count < nodeCount *% 2 || work.count < nodeCount +% 1 { return false }
        nodeCount <= disc.count && nodeCount <= low.count && nodeCount <= stk.count && nodeCount <= onS.count
    }

    /// Runs Tarjan SCC collapse and single-pass O(V + E) bottom-up transitive effect propagation.
    ///
    /// Scratch buffers (caller-owned, zero heap alloc, zero node cap):
    /// - `work`: `>= max(nodeCount * 2, nodeCount + 1)`
    /// - `disc`, `low`, `stk`, `onS`: `>= nodeCount`
    /// Writes component ID (`0..<result`, sinks first) to `sccIds[u]` and transitive effects to `outEffects[u]`.
    /// Returns SCC count `<= nodeCount` (`0` on invalid bounds).
    pub static fun propagateEffects(
        nodeCount: usize, _ edgeOffsets: Span<u32>, _ edgeTargets: Span<u32>, _ localEffects: Span<u32>,
        sccIds: inout Span<u32>, outEffects: inout Span<u32>,
        work: inout Span<u32>, disc: inout Span<u32>, low: inout Span<u32>, stk: inout Span<u32>, onS: inout Span<u8>
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires nodeCount <= 40_000_000
        ensures result <= nodeCount
    } {
        if !CallGraph.propagateBoundsOk(nodeCount: nodeCount, edgeOffsets, localEffects, sccIds, outEffects, work, disc, low, stk, onS) {
            return 0
        }
        var sccCount: usize = SelfHostGraph.tarjanScc(nodeCount2: nodeCount, edgeOffsets, edgeTargets, &work, &disc, &low, &stk, &onS, &sccIds)
        if sccCount > nodeCount { sccCount = nodeCount }
        // Reuse caller scratch cleanly (zero aliasing): work=sccOff, disc=sccNodes, low=sccCursor, stk=sccEffects.
        CallGraph.buildSccBuckets(nodeCount: nodeCount, sccCount: sccCount, sccIds, &work, &disc, &low)
        for cid in 0..sccCount {
            CallGraph.propagateOneScc(cid: cid, nodeCount: nodeCount, sccCount: sccCount, edgeOffsets, edgeTargets, localEffects, sccIds, work, disc, &stk, &outEffects)
        }
        sccCount
    }

    private static fun ctCallsNonCt(
        u: usize, nodeCount: usize, _ edgeOffsets: Span<u32>, _ edgeTargets: Span<u32>, _ ctFlags: Span<u8>
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        requires u < nodeCount && nodeCount +% 1 <= edgeOffsets.count && nodeCount <= ctFlags.count
    } {
        let lo = edgeOffsets[u] as usize
        let hi = edgeOffsets[u +% 1] as usize
        if lo > hi || hi > edgeTargets.count { return false }
        for e in lo..hi {
            let v = edgeTargets[e] as usize
            if v < nodeCount && ctFlags[v] == 0 { return true }
        }
        false
    }

    /// Verifies `constant_time` call-graph boundaries: marks `outViolations[u] = 1` iff `ctFlags[u] != 0`
    /// and `u` calls a non-CT callee or inherits a CT-forbidden effect (`alloc | io | div | recursion`).
    /// Returns total violating `constant_time` node count (`<= nodeCount`).
    pub static fun checkCtBoundary(
        nodeCount: usize, _ edgeOffsets: Span<u32>, _ edgeTargets: Span<u32>,
        _ ctFlags: Span<u8>, _ outEffects: Span<u32>, outViolations: inout Span<u8>
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires nodeCount <= 40_000_000
        ensures result <= nodeCount
    } {
        if nodeCount +% 1 > edgeOffsets.count || nodeCount > ctFlags.count || nodeCount > outEffects.count || nodeCount > outViolations.count {
            return 0
        }
        var violations: usize = 0
        for u in 0..nodeCount invariant violations <= nodeCount {
            outViolations[u] = 0
            if ctFlags[u] == 0 { continue }
            let badEff: bool = (outEffects[u] & CallGraph.effCtForbiddenMask()) != 0
            if badEff || CallGraph.ctCallsNonCt(u: u, nodeCount: nodeCount, edgeOffsets, edgeTargets, ctFlags) {
                outViolations[u] = 1
                if violations < nodeCount { violations += 1 }
            }
        }
        violations
    }

    private static fun expandBfsNode(
        u: usize, dst: usize, nodeCount: usize, _ edgeOffsets: Span<u32>, _ edgeTargets: Span<u32>,
        visited: inout Span<u8>, queue: inout Span<u32>, tailBox: inout Span<usize>
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        requires u < nodeCount && nodeCount +% 1 <= edgeOffsets.count && nodeCount <= visited.count && nodeCount <= queue.count && tailBox.count >= 1
    } {
        let lo = edgeOffsets[u] as usize
        let hi = edgeOffsets[u +% 1] as usize
        if lo > hi || hi > edgeTargets.count { return false }
        for e in lo..hi {
            let v = edgeTargets[e] as usize
            if v == dst { return true }
            if v < nodeCount && visited[v] == 0 && tailBox[0] < nodeCount {
                visited[v] = 1
                queue[tailBox[0]] = v as u32
                tailBox[0] += 1
            }
        }
        false
    }

    /// Iterative O(V + E) reachability query from `src` to `dst` on CSR call graph (no node cap).
    pub static fun canReach(
        nodeCount: usize, _ edgeOffsets: Span<u32>, _ edgeTargets: Span<u32>,
        src: usize, dst: usize, visited: inout Span<u8>, queue: inout Span<u32>
    ) -> bool
    spec { effects no_alloc, no_recursion; requires nodeCount <= 40_000_000 } {
        if src >= nodeCount || dst >= nodeCount || nodeCount +% 1 > edgeOffsets.count || nodeCount > visited.count || nodeCount > queue.count {
            return false
        }
        if src == dst { return true }
        for i in 0..nodeCount { visited[i] = 0 }
        visited[src] = 1
        queue[0] = src as u32
        var head: usize = 0
        var tailBox = Span<usize>(stack: 1)
        tailBox[0] = 1
        for _step in 0..nodeCount {
            if head >= tailBox[0] { break }
            let u = queue[head] as usize
            head += 1
            if u < nodeCount && CallGraph.expandBfsNode(u: u, dst: dst, nodeCount: nodeCount, edgeOffsets, edgeTargets, &visited, &queue, &tailBox) {
                return true
            }
        }
        false
    }
}

test "CallGraph builds CSR, collapses mutual SCC recursion, propagates effects & verifies CT boundary" {
    var src: Span<u32> = [0, 1, 3, 4]
    var dst: Span<u32> = [1, 2, 4, 3]
    var offs = Span<u32>(stack: 6)
    var tgts = Span<u32>(stack: 4)
    var wpos = Span<u32>(stack: 5)
    let m: usize = CallGraph.buildCsr(nodeCount: 5, src, dst, edgeCount: 4, &offs, &tgts, &wpos)
    expect(m == 4 && CallGraph.nodeOutDegree(offs, node: 0) == 1)
    var loc: Span<u32> = [CallGraph.effConstantTime(), CallGraph.effConstantTime(), CallGraph.effAlloc(), 0, CallGraph.effUnsafe()]
    var ct: Span<u8> = [1, 1, 0, 0, 0]
    var scc = Span<u32>(stack: 5)
    var eff = Span<u32>(stack: 5)
    var work = Span<u32>(stack: 12)
    var disc = Span<u32>(stack: 5)
    var low = Span<u32>(stack: 5)
    var stk = Span<u32>(stack: 5)
    var onS = Span<u8>(stack: 5)
    let nscc: usize = CallGraph.propagateEffects(nodeCount: 5, offs, tgts, loc, &scc, &eff, &work, &disc, &low, &stk, &onS)
    expect(nscc == 4 && scc[3] == scc[4] && CallGraph.hasRecursion(eff, node: 3) && CallGraph.hasRecursion(eff, node: 4))
    expect(CallGraph.hasEffect(eff, node: 0, mask: CallGraph.effAlloc()) && CallGraph.hasEffect(eff, node: 3, mask: CallGraph.effUnsafe()))
    var viol = Span<u8>(stack: 5)
    let nv: usize = CallGraph.checkCtBoundary(nodeCount: 5, offs, tgts, ct, eff, &viol)
    expect(nv == 2 && viol[0] == 1 && viol[1] == 1 && viol[2] == 0)
    expect(CallGraph.canReach(nodeCount: 5, offs, tgts, src: 0, dst: 2, &onS, &disc))
    expect(!CallGraph.canReach(nodeCount: 5, offs, tgts, src: 2, dst: 0, &onS, &disc))
}
