/// Unified Flat-CSR `CfgDomGraph`: Iterative RPO, Cooper–Harvey–Kennedy (2001) Immediate Dominators,
/// O(depth) `dominates(a, b)`, Two-Pass CSR Dominance Frontiers & Natural Loop Detection (`proven`, `t930`).
/// Zero `al.std.*` imports (`W0207`-clean), zero heap alloc (`no_alloc`, `no_recursion`), zero block caps.
proven mod compiler.graph.cfg_dom

/// Flat CSR Control-Flow Graph dominator tree, dominance frontier & natural-loop engine.
pub struct CfgDomGraph {
    /// Sentinel value (`0xFFFF_FFFF`) marking unreachable blocks and uninitialized dominator slots.
    pub static fun undef() -> u32 spec { effects no_alloc, no_recursion; ensures result == 0xFFFF_FFFF } { 0xFFFF_FFFF }
    /// Canonical immediate dominator value of `entry` (`idom[entry] == entry`).
    pub static fun entryIdom(_ entry: u32) -> u32 spec { effects no_alloc, no_recursion; ensures result == entry } { entry }
    /// Canonical RPO index of `entry` (`rpoPos[entry] == 0`).
    pub static fun entryRpoIndex() -> u32 spec { effects no_alloc, no_recursion; ensures result == 0 } { 0 }
    /// Maximum supported block count (`40,000,000`, 4× raised, zero internal block caps).
    pub static fun maxBlocks() -> usize spec { effects no_alloc, no_recursion; ensures result == 40_000_000 } { 40_000_000 }
    /// Upper bound on Cooper–Harvey–Kennedy fixpoint iterations (`blockCount + 2`).
    pub static fun maxIdomPasses(blockCount: usize) -> usize
    spec { effects no_alloc, no_recursion; requires blockCount <= 40_000_000; ensures result == blockCount +% 2 && result >= 2 } { blockCount +% 2 }
    /// Minimum required length for CSR offset arrays (`blockCount + 1`).
    pub static fun csrOffsetCount(blockCount: usize) -> usize
    spec { effects no_alloc, no_recursion; requires blockCount <= 40_000_000; ensures result == blockCount +% 1 && result >= 1 } { blockCount +% 1 }
    /// Returns `true` iff `block` is within `0..<blockCount`.
    pub static fun isValidBlock(_ block: u32, blockCount: usize) -> bool
    spec { effects no_alloc, no_recursion; ensures result == ((block as usize) < blockCount) } { (block as usize) < blockCount }
    /// Returns `true` iff `rpoPosValue != undef()` (block is reachable from entry).
    pub static fun isReachablePos(_ rpoPosValue: u32) -> bool
    spec { effects no_alloc, no_recursion; ensures result == (rpoPosValue != 0xFFFF_FFFF) } { rpoPosValue != 0xFFFF_FFFF }

    private static fun countAndPrefixCsr(blockCount: usize, _ edgeSrc: Span<u32>, _ edgeDst: Span<u32>, edgeCount: usize, offsets: inout Span<u32>, writePos: inout Span<u32>)
    spec { effects no_alloc, no_recursion; requires blockCount +% 1 <= offsets.count && blockCount <= writePos.count && edgeCount <= edgeSrc.count && edgeCount <= edgeDst.count } {
        for i in 0..(blockCount +% 1) { offsets[i] = 0 }
        for e in 0..edgeCount {
            let s = edgeSrc[e] as usize
            let d = edgeDst[e] as usize
            if s < blockCount && d < blockCount { offsets[s +% 1] +%= 1 }
        }
        for b in 0..blockCount {
            offsets[b +% 1] +%= offsets[b]
            writePos[b] = offsets[b]
        }
    }
    private static fun scatterCsrEdges(blockCount: usize, _ edgeSrc: Span<u32>, _ edgeDst: Span<u32>, edgeCount: usize, targets: inout Span<u32>, writePos: inout Span<u32>) -> usize
    spec { effects no_alloc, no_recursion; requires blockCount <= writePos.count && edgeCount <= edgeSrc.count && edgeCount <= edgeDst.count && edgeCount <= targets.count; ensures result <= edgeCount && result <= targets.count } {
        var placed: usize = 0
        for e in 0..edgeCount invariant placed <= edgeCount && placed <= targets.count {
            let s = edgeSrc[e] as usize
            let d = edgeDst[e] as usize
            if s < blockCount && d < blockCount {
                let p = writePos[s] as usize
                if p < targets.count && placed < edgeCount {
                    targets[p] = edgeDst[e]
                    writePos[s] = (p +% 1) as u32
                    placed += 1
                }
            }
        }
        placed
    }
    /// Builds CSR successor lists `(offsets, targets)` from `(edgeSrc, edgeDst)` in O(V + E).
    pub static fun buildCsr(blockCount: usize, _ edgeSrc: Span<u32>, _ edgeDst: Span<u32>, edgeCount: usize, offsets: inout Span<u32>, targets: inout Span<u32>, writePos: inout Span<u32>) -> usize
    spec { effects no_alloc, no_recursion; requires blockCount <= 40_000_000 && edgeCount <= 400_000_000; ensures result <= edgeCount && result <= targets.count } {
        if blockCount +% 1 > offsets.count || blockCount > writePos.count || edgeCount > edgeSrc.count || edgeCount > edgeDst.count || edgeCount > targets.count { return 0 }
        CfgDomGraph.countAndPrefixCsr(blockCount: blockCount, edgeSrc, edgeDst, edgeCount: edgeCount, &offsets, &writePos)
        CfgDomGraph.scatterCsrEdges(blockCount: blockCount, edgeSrc, edgeDst, edgeCount: edgeCount, &targets, &writePos)
    }
    private static fun countAndPrefixPreds(blockCount: usize, _ succOffsets: Span<u32>, _ succTargets: Span<u32>, predOffsets: inout Span<u32>, writePos: inout Span<u32>)
    spec { effects no_alloc, no_recursion; requires blockCount +% 1 <= succOffsets.count && blockCount +% 1 <= predOffsets.count && blockCount <= writePos.count } {
        for i in 0..(blockCount +% 1) { predOffsets[i] = 0 }
        for u in 0..blockCount {
            let lo = succOffsets[u] as usize
            let hi = succOffsets[u +% 1] as usize
            if lo > hi || hi > succTargets.count { continue }
            for e in lo..hi {
                let v = succTargets[e] as usize
                if v < blockCount { predOffsets[v +% 1] +%= 1 }
            }
        }
        for b in 0..blockCount {
            predOffsets[b +% 1] +%= predOffsets[b]
            writePos[b] = predOffsets[b]
        }
    }
    private static fun scatterPredEdges(blockCount: usize, _ succOffsets: Span<u32>, _ succTargets: Span<u32>, predTargets: inout Span<u32>, writePos: inout Span<u32>) -> usize
    spec { effects no_alloc, no_recursion; requires blockCount +% 1 <= succOffsets.count && blockCount <= writePos.count; ensures result <= predTargets.count } {
        var placed: usize = 0
        for u in 0..blockCount invariant placed <= predTargets.count {
            let lo = succOffsets[u] as usize
            let hi = succOffsets[u +% 1] as usize
            if lo > hi || hi > succTargets.count { continue }
            for e in lo..hi {
                let v = succTargets[e] as usize
                if v < blockCount {
                    let p = writePos[v] as usize
                    if p < predTargets.count && placed < predTargets.count {
                        predTargets[p] = u as u32
                        writePos[v] = (p +% 1) as u32
                        placed += 1
                    }
                }
            }
        }
        placed
    }
    /// Transposes CSR successor lists into CSR predecessor lists `(predOffsets, predTargets)` in O(V + E).
    pub static fun buildPredecessors(blockCount: usize, _ succOffsets: Span<u32>, _ succTargets: Span<u32>, predOffsets: inout Span<u32>, predTargets: inout Span<u32>, writePos: inout Span<u32>) -> usize
    spec { effects no_alloc, no_recursion; requires blockCount <= 40_000_000; ensures result <= predTargets.count } {
        if blockCount +% 1 > succOffsets.count || blockCount +% 1 > predOffsets.count || blockCount > writePos.count { return 0 }
        CfgDomGraph.countAndPrefixPreds(blockCount: blockCount, succOffsets, succTargets, &predOffsets, &writePos)
        CfgDomGraph.scatterPredEdges(blockCount: blockCount, succOffsets, succTargets, &predTargets, &writePos)
    }

    private static fun stepRpoFrame(
        blockCount: usize, _ succOffsets: Span<u32>, _ succTargets: Span<u32>,
        workNode: inout Span<u32>, workEdge: inout Span<u32>, visited: inout Span<u8>,
        postOrder: inout Span<u32>, state: inout Span<usize>
    )
    spec { effects no_alloc, no_recursion; requires state.count >= 2 && blockCount +% 1 <= succOffsets.count && blockCount <= visited.count && blockCount <= workNode.count && blockCount <= workEdge.count && blockCount <= postOrder.count } {
        if state[0] == 0 { return }
        let top: usize = state[0] -% 1
        if top >= blockCount { state[0] = 0
            return }
        let u = workNode[top] as usize
        let ei = workEdge[top] as usize
        let hi = u < blockCount ? (succOffsets[u +% 1] as usize) : 0
        if u < blockCount && ei < hi && ei < succTargets.count {
            workEdge[top] = (ei +% 1) as u32
            let v = succTargets[ei] as usize
            if v < blockCount && visited[v] == 0 && state[0] < blockCount {
                visited[v] = 1
                workNode[state[0]] = v as u32
                workEdge[state[0]] = succOffsets[v]
                state[0] += 1
            }
            return
        }
        state[0] = top
        if state[1] < blockCount {
            postOrder[state[1]] = u as u32
            state[1] += 1
        }
    }

    private static fun rpoBoundsOk(
        blockCount: usize, ent: usize, _ succOffsets: Span<u32>, _ rpoOrder: Span<u32>, _ rpoPos: Span<u32>,
        _ workNode: Span<u32>, _ workEdge: Span<u32>, _ visited: Span<u8>, _ postOrder: Span<u32>
    ) -> bool
    spec { effects no_alloc, no_recursion; requires blockCount <= 40_000_000 } {
        if blockCount == 0 || ent >= blockCount || blockCount +% 1 > succOffsets.count { return false }
        if blockCount > rpoOrder.count || blockCount > rpoPos.count || blockCount > workNode.count { return false }
        blockCount <= workEdge.count && blockCount <= visited.count && blockCount <= postOrder.count
    }

    /// Computes iterative Reverse Postorder (`rpoOrder[0..result)`, `rpoPos[b]`) from `entry` in O(V + E).
    pub static fun computeRpo(
        blockCount: usize, entry: u32, _ succOffsets: Span<u32>, _ succTargets: Span<u32>,
        rpoOrder: inout Span<u32>, rpoPos: inout Span<u32>,
        workNode: inout Span<u32>, workEdge: inout Span<u32>, visited: inout Span<u8>, postOrder: inout Span<u32>
    ) -> usize
    spec { effects no_alloc, no_recursion; requires blockCount <= 40_000_000; ensures result <= blockCount } {
        let ent = entry as usize
        if !CfgDomGraph.rpoBoundsOk(blockCount: blockCount, ent: ent, succOffsets, rpoOrder, rpoPos, workNode, workEdge, visited, postOrder) { return 0 }
        let und: u32 = CfgDomGraph.undef()
        for i in 0..blockCount {
            visited[i] = 0
            rpoPos[i] = und
        }
        var state = Span<usize>(stack: 2)
        visited[ent] = 1
        workNode[0] = entry
        workEdge[0] = succOffsets[ent]
        state[0] = 1
        state[1] = 0
        let budget: usize = (blockCount *% 4) +% (succTargets.count *% 2) +% 4
        for _step in 0..budget {
            if state[0] == 0 { break }
            CfgDomGraph.stepRpoFrame(blockCount: blockCount, succOffsets, succTargets, &workNode, &workEdge, &visited, &postOrder, &state)
        }
        var reach: usize = state[1]
        if reach > blockCount { reach = blockCount }
        for k in 0..reach {
            let b: u32 = postOrder[reach -% 1 -% k]
            rpoOrder[k] = b
            if (b as usize) < blockCount { rpoPos[b as usize] = k as u32 }
        }
        reach
    }

    private static fun intersect(_ aIn: u32, _ bIn: u32, _ idom: Span<u32>, _ rpoPos: Span<u32>, blockCount: usize) -> u32
    spec { effects no_alloc, no_recursion; requires blockCount <= 40_000_000 && blockCount <= idom.count && blockCount <= rpoPos.count } {
        var f1: u32 = aIn
        var f2: u32 = bIn
        for _step in 0..blockCount {
            if f1 == f2 || (f1 as usize) >= blockCount || (f2 as usize) >= blockCount { break }
            let p1: u32 = rpoPos[f1 as usize]
            let p2: u32 = rpoPos[f2 as usize]
            if p1 > p2 {
                let nxt: u32 = idom[f1 as usize]
                if nxt == f1 || (nxt as usize) >= blockCount { break }
                f1 = nxt
            } else if p2 > p1 {
                let nxt: u32 = idom[f2 as usize]
                if nxt == f2 || (nxt as usize) >= blockCount { break }
                f2 = nxt
            } else { break }
        }
        f1
    }

    private static fun joinPredIdom(
        b: usize, blockCount: usize, _ predOffsets: Span<u32>, _ predTargets: Span<u32>, _ idom: Span<u32>, _ rpoPos: Span<u32>
    ) -> u32
    spec { effects no_alloc, no_recursion; requires b < blockCount && blockCount <= 40_000_000 && blockCount +% 1 <= predOffsets.count && blockCount <= idom.count && blockCount <= rpoPos.count } {
        let und: u32 = CfgDomGraph.undef()
        let lo = predOffsets[b] as usize
        let hi = predOffsets[b +% 1] as usize
        if lo > hi || hi > predTargets.count { return und }
        var cur: u32 = und
        for e in lo..hi {
            let p: u32 = predTargets[e]
            if (p as usize) < blockCount && idom[p as usize] != und {
                cur = cur == und ? p : CfgDomGraph.intersect(p, cur, idom, rpoPos, blockCount: blockCount)
            }
        }
        cur
    }

    private static fun relaxIdomPass(
        blockCount: usize, reachCount: usize, _ predOffsets: Span<u32>, _ predTargets: Span<u32>,
        _ rpoOrder: Span<u32>, _ rpoPos: Span<u32>, idom: inout Span<u32>
    ) -> bool
    spec { effects no_alloc, no_recursion; requires blockCount <= 40_000_000 && reachCount <= blockCount && blockCount +% 1 <= predOffsets.count && blockCount <= rpoOrder.count && blockCount <= rpoPos.count && blockCount <= idom.count } {
        let und: u32 = CfgDomGraph.undef()
        var changed = false
        for ri in 1..reachCount {
            let b = rpoOrder[ri] as usize
            if b >= blockCount { continue }
            let nd: u32 = CfgDomGraph.joinPredIdom(b: b, blockCount: blockCount, predOffsets, predTargets, idom, rpoPos)
            if nd != und && idom[b] != nd {
                idom[b] = nd
                changed = true
            }
        }
        changed
    }

    private static fun idomBoundsOk(blockCount: usize, reachCount: usize, _ predOffsets: Span<u32>, _ rpoOrder: Span<u32>, _ rpoPos: Span<u32>, _ idom: Span<u32>) -> bool
    spec { effects no_alloc, no_recursion; requires blockCount <= 40_000_000 } {
        blockCount > 0 && reachCount > 0 && reachCount <= blockCount && blockCount +% 1 <= predOffsets.count && blockCount <= rpoOrder.count && blockCount <= rpoPos.count && blockCount <= idom.count
    }
    /// Computes Cooper–Harvey–Kennedy (2001) immediate dominators `idom[0..blockCount)` over arbitrary-size CFGs.
    /// Guarantees `idom[entry] == entry` and `idom[b] == undef()` for unreachable blocks; returns pass count `<= blockCount + 2`.
    pub static fun computeIdom(blockCount: usize, reachCount: usize, _ predOffsets: Span<u32>, _ predTargets: Span<u32>, _ rpoOrder: Span<u32>, _ rpoPos: Span<u32>, idom: inout Span<u32>) -> usize
    spec { effects no_alloc, no_recursion; requires blockCount <= 40_000_000; ensures result <= blockCount +% 2 } {
        if !CfgDomGraph.idomBoundsOk(blockCount: blockCount, reachCount: reachCount, predOffsets, rpoOrder, rpoPos, idom) { return 0 }
        let und: u32 = CfgDomGraph.undef()
        for i in 0..blockCount { idom[i] = und }
        let entry: u32 = rpoOrder[0]
        if (entry as usize) >= blockCount { return 0 }
        idom[entry as usize] = CfgDomGraph.entryIdom(entry)
        let maxIters: usize = blockCount +% 2
        var iters: usize = 0
        for _pass in 0..maxIters invariant iters <= blockCount +% 2 {
            if iters < maxIters { iters += 1 }
            if !CfgDomGraph.relaxIdomPass(blockCount: blockCount, reachCount: reachCount, predOffsets, predTargets, rpoOrder, rpoPos, &idom) { break }
        }
        iters
    }

    /// Returns `true` iff `a` dominates `b` in `idom` (O(dom-tree depth), zero recursion, reflexive for `a < blockCount`).
    pub static fun dominates(a: u32, b: u32, blockCount: usize, _ idom: Span<u32>) -> bool
    spec { effects no_alloc, no_recursion; requires blockCount <= 40_000_000 } {
        if (a as usize) >= blockCount || (b as usize) >= blockCount || blockCount > idom.count { return false }
        if a == b { return true }
        let und: u32 = CfgDomGraph.undef()
        var cur: u32 = b
        for _step in 0..blockCount {
            if cur == a { return true }
            if cur == und || (cur as usize) >= blockCount { return false }
            let par: u32 = idom[cur as usize]
            if par == cur { return par == a }
            cur = par
        }
        false
    }

    /// Returns `true` iff `a` strictly dominates `b` (`a != b && dominates(a, b)`).
    pub static fun strictlyDominates(a: u32, b: u32, blockCount: usize, _ idom: Span<u32>) -> bool
    spec { effects no_alloc, no_recursion; requires blockCount <= 40_000_000 } {
        a != b && CfgDomGraph.dominates(a: a, b: b, blockCount: blockCount, idom)
    }

    /// Certifies post-dominator-tree invariants: `idom[entry] == entry`, `dominates(b, b)`, and `dominates(entry, b)` for all reachable `b`.
    pub static fun verifyDomInvariants(entry: u32, blockCount: usize, reachCount: usize, _ rpoOrder: Span<u32>, _ idom: Span<u32>) -> bool
    spec { effects no_alloc, no_recursion; requires blockCount <= 40_000_000 } {
        if (entry as usize) >= blockCount || reachCount == 0 || reachCount > blockCount || blockCount > rpoOrder.count || blockCount > idom.count { return false }
        if idom[entry as usize] != entry { return false }
        for ri in 0..reachCount {
            let b: u32 = rpoOrder[ri]
            if !CfgDomGraph.dominates(a: b, b: b, blockCount: blockCount, idom) || !CfgDomGraph.dominates(a: entry, b: b, blockCount: blockCount, idom) { return false }
        }
        true
    }

    private static fun countReachablePreds(b: usize, blockCount: usize, _ predOffsets: Span<u32>, _ predTargets: Span<u32>, _ idom: Span<u32>) -> usize
    spec { effects no_alloc, no_recursion; requires b < blockCount && blockCount +% 1 <= predOffsets.count && blockCount <= idom.count } {
        let und: u32 = CfgDomGraph.undef()
        let lo = predOffsets[b] as usize
        let hi = predOffsets[b +% 1] as usize
        if lo > hi || hi > predTargets.count { return 0 }
        var cnt: usize = 0
        for e in lo..hi {
            let p = predTargets[e] as usize
            if p < blockCount && idom[p] != und { cnt +%= 1 }
        }
        cnt
    }

    private static fun walkFrontierFromPred(
        startPred: u32, b: usize, stop: u32, stamp: u32, blockCount: usize, scatter: bool,
        _ idom: Span<u32>, lastMark: inout Span<u32>, dfOffsets: inout Span<u32>, dfNodes: inout Span<u32>, writePos: inout Span<u32>
    )
    spec { effects no_alloc, no_recursion; requires b < blockCount && blockCount <= 40_000_000 && blockCount +% 1 <= dfOffsets.count && blockCount <= idom.count && blockCount <= lastMark.count && blockCount <= writePos.count } {
        let und: u32 = CfgDomGraph.undef()
        var runner: u32 = startPred
        for _step in 0..blockCount {
            if runner == stop || runner == und || (runner as usize) >= blockCount { break }
            let r = runner as usize
            if idom[r] == und { break }
            if lastMark[r] != stamp {
                lastMark[r] = stamp
                if !scatter { dfOffsets[r +% 1] +%= 1 }
                else if (writePos[r] as usize) < dfNodes.count {
                    dfNodes[writePos[r] as usize] = b as u32
                    writePos[r] +%= 1
                }
            }
            let nextR: u32 = idom[r]
            if nextR == runner { break }
            runner = nextR
        }
    }
    private static fun walkFrontierForBlock(
        b: usize, blockCount: usize, scatter: bool, _ predOffsets: Span<u32>, _ predTargets: Span<u32>, _ idom: Span<u32>,
        lastMark: inout Span<u32>, dfOffsets: inout Span<u32>, dfNodes: inout Span<u32>, writePos: inout Span<u32>
    )
    spec { effects no_alloc, no_recursion; requires b < blockCount && blockCount <= 40_000_000 && blockCount +% 1 <= predOffsets.count && blockCount +% 1 <= dfOffsets.count && blockCount <= idom.count && blockCount <= lastMark.count && blockCount <= writePos.count } {
        let stop: u32 = idom[b]
        if stop == CfgDomGraph.undef() || CfgDomGraph.countReachablePreds(b: b, blockCount: blockCount, predOffsets, predTargets, idom) < 2 { return }
        let lo = predOffsets[b] as usize
        let hi = predOffsets[b +% 1] as usize
        if lo > hi || hi > predTargets.count { return }
        let stamp = (b +% 1) as u32
        for e in lo..hi {
            CfgDomGraph.walkFrontierFromPred(startPred: predTargets[e], b: b, stop: stop, stamp: stamp, blockCount: blockCount, scatter: scatter, idom, &lastMark, &dfOffsets, &dfNodes, &writePos)
        }
    }

    private static fun dfBoundsOk(blockCount: usize, _ predOffsets: Span<u32>, _ idom: Span<u32>, _ dfOffsets: Span<u32>, _ lastMark: Span<u32>, _ writePos: Span<u32>) -> bool
    spec { effects no_alloc, no_recursion; requires blockCount <= 40_000_000 } {
        blockCount > 0 && blockCount +% 1 <= predOffsets.count && blockCount +% 1 <= dfOffsets.count && blockCount <= idom.count && blockCount <= lastMark.count && blockCount <= writePos.count
    }
    /// Computes deduplicated CSR Dominance Frontiers (`dfOffsets[0..blockCount+1]`, `dfNodes[0..result)`) via CHK Figure 5.
    pub static fun computeDomFrontiers(blockCount: usize, _ predOffsets: Span<u32>, _ predTargets: Span<u32>, _ idom: Span<u32>, dfOffsets: inout Span<u32>, dfNodes: inout Span<u32>, lastMark: inout Span<u32>, writePos: inout Span<u32>) -> usize
    spec { effects no_alloc, no_recursion; requires blockCount <= 40_000_000; ensures result <= dfNodes.count } {
        if !CfgDomGraph.dfBoundsOk(blockCount: blockCount, predOffsets, idom, dfOffsets, lastMark, writePos) { return 0 }
        for i in 0..(blockCount +% 1) { dfOffsets[i] = 0 }
        for i in 0..blockCount { lastMark[i] = 0 }
        for b in 0..blockCount { CfgDomGraph.walkFrontierForBlock(b: b, blockCount: blockCount, scatter: false, predOffsets, predTargets, idom, &lastMark, &dfOffsets, &dfNodes, &writePos) }
        for b in 0..blockCount {
            dfOffsets[b +% 1] +%= dfOffsets[b]
            writePos[b] = dfOffsets[b]
            lastMark[b] = 0
        }
        let total = dfOffsets[blockCount] as usize
        if total > dfNodes.count { return 0 }
        for b in 0..blockCount { CfgDomGraph.walkFrontierForBlock(b: b, blockCount: blockCount, scatter: true, predOffsets, predTargets, idom, &lastMark, &dfOffsets, &dfNodes, &writePos) }
        total
    }
    private static fun recordBackedgesFrom(
        u: usize, blockCount: usize, _ succOffsets: Span<u32>, _ succTargets: Span<u32>, _ idom: Span<u32>,
        isLoopHeader: inout Span<u8>, backedgeSrc: inout Span<u32>, backedgeHdr: inout Span<u32>, foundIn: usize
    ) -> usize
    spec { effects no_alloc, no_recursion; requires u < blockCount && blockCount <= 40_000_000 && blockCount +% 1 <= succOffsets.count && blockCount <= idom.count && blockCount <= isLoopHeader.count && foundIn <= succTargets.count; ensures result <= succTargets.count } {
        let lo = succOffsets[u] as usize
        let hi = succOffsets[u +% 1] as usize
        if lo > hi || hi > succTargets.count { return foundIn }
        var found: usize = foundIn
        for e in lo..hi invariant found <= succTargets.count {
            let h = succTargets[e] as usize
            if h < blockCount && CfgDomGraph.dominates(a: h as u32, b: u as u32, blockCount: blockCount, idom) {
                isLoopHeader[h] = 1
                if found < backedgeSrc.count && found < backedgeHdr.count {
                    backedgeSrc[found] = u as u32
                    backedgeHdr[found] = h as u32
                }
                if found < succTargets.count { found += 1 }
            }
        }
        found
    }
    /// Detects natural loops via dominating backedges `u -> h` where `dominates(h, u)`.
    pub static fun detectNaturalLoops(blockCount: usize, _ succOffsets: Span<u32>, _ succTargets: Span<u32>, _ idom: Span<u32>, isLoopHeader: inout Span<u8>, backedgeSrc: inout Span<u32>, backedgeHdr: inout Span<u32>) -> usize
    spec { effects no_alloc, no_recursion; requires blockCount <= 40_000_000; ensures result <= succTargets.count } {
        if blockCount == 0 || blockCount +% 1 > succOffsets.count || blockCount > idom.count || blockCount > isLoopHeader.count { return 0 }
        let und: u32 = CfgDomGraph.undef()
        for i in 0..blockCount { isLoopHeader[i] = 0 }
        var found: usize = 0
        for u in 0..blockCount invariant found <= succTargets.count {
            if idom[u] != und { found = CfgDomGraph.recordBackedgesFrom(u: u, blockCount: blockCount, succOffsets, succTargets, idom, &isLoopHeader, &backedgeSrc, &backedgeHdr, foundIn: found) }
        }
        found
    }
    private static fun pushLoopPreds(cur: usize, blockCount: usize, _ predOffsets: Span<u32>, _ predTargets: Span<u32>, inLoop: inout Span<u8>, workStack: inout Span<u32>, state: inout Span<usize>)
    spec { effects no_alloc, no_recursion; requires cur < blockCount && blockCount +% 1 <= predOffsets.count && blockCount <= inLoop.count && blockCount <= workStack.count && state.count >= 2 } {
        let lo = predOffsets[cur] as usize
        let hi = predOffsets[cur +% 1] as usize
        if lo > hi || hi > predTargets.count { return }
        for e in lo..hi {
            let p = predTargets[e] as usize
            if p < blockCount && inLoop[p] == 0 && state[0] < blockCount && state[1] < blockCount {
                inLoop[p] = 1
                workStack[state[0]] = p as u32
                state[0] += 1
                state[1] += 1
            }
        }
    }
    /// Collects the natural loop body for backedge `latch -> header` via reverse predecessor walk stopping at `header`.
    pub static fun collectNaturalLoopBody(header: u32, latch: u32, blockCount: usize, _ predOffsets: Span<u32>, _ predTargets: Span<u32>, inLoop: inout Span<u8>, workStack: inout Span<u32>) -> usize
    spec { effects no_alloc, no_recursion; requires blockCount <= 40_000_000; ensures result <= blockCount } {
        let h = header as usize
        let l = latch as usize
        if h >= blockCount || l >= blockCount || blockCount +% 1 > predOffsets.count || blockCount > inLoop.count || blockCount > workStack.count { return 0 }
        for i in 0..blockCount { inLoop[i] = 0 }
        inLoop[h] = 1
        var state = Span<usize>(stack: 2)
        state[0] = 0
        state[1] = 1
        if l != h {
            inLoop[l] = 1
            workStack[0] = latch
            state[0] = 1
            state[1] = 2
        }
        for _step in 0..blockCount {
            if state[0] == 0 { break }
            state[0] -= 1
            let cur = workStack[state[0]] as usize
            if cur < blockCount { CfgDomGraph.pushLoopPreds(cur: cur, blockCount: blockCount, predOffsets, predTargets, &inLoop, &workStack, &state) }
        }
        var cnt: usize = state[1]
        if cnt > blockCount { cnt = blockCount }
        cnt
    }
}

test "CfgDomGraph computes RPO, CHK idom, dominates, dominance frontiers & natural loops on diamond + loop" {
    var src: Span<u32> = [0, 1, 1, 2, 3, 4, 4]
    var dst: Span<u32> = [1, 2, 3, 4, 4, 1, 5]
    var sOff = Span<u32>(stack: 7)
    var sTgt = Span<u32>(stack: 7)
    var pOff = Span<u32>(stack: 7)
    var pTgt = Span<u32>(stack: 7)
    var wp = Span<u32>(stack: 6)
    expect(CfgDomGraph.buildCsr(blockCount: 6, src, dst, edgeCount: 7, &sOff, &sTgt, &wp) == 7 && CfgDomGraph.buildPredecessors(blockCount: 6, sOff, sTgt, &pOff, &pTgt, &wp) == 7)
    var rpo = Span<u32>(stack: 6)
    var rpos = Span<u32>(stack: 6)
    var wn = Span<u32>(stack: 6)
    var we = Span<u32>(stack: 6)
    var vis = Span<u8>(stack: 6)
    var po = Span<u32>(stack: 6)
    var idom = Span<u32>(stack: 6)
    let rc: usize = CfgDomGraph.computeRpo(blockCount: 6, entry: 0, sOff, sTgt, &rpo, &rpos, &wn, &we, &vis, &po)
    let it: usize = CfgDomGraph.computeIdom(blockCount: 6, reachCount: rc, pOff, pTgt, rpo, rpos, &idom)
    expect(rc == 6 && it >= 1 && idom[0] == 0 && idom[1] == 0 && idom[4] == 1 && idom[5] == 4 && CfgDomGraph.verifyDomInvariants(entry: 0, blockCount: 6, reachCount: rc, rpo, idom))
    var dfOff = Span<u32>(stack: 7)
    var dfN = Span<u32>(stack: 16)
    var lm = Span<u32>(stack: 6)
    var hdrs = Span<u8>(stack: 6)
    var beS = Span<u32>(stack: 4)
    var beH = Span<u32>(stack: 4)
    var inL = Span<u8>(stack: 6)
    expect(CfgDomGraph.computeDomFrontiers(blockCount: 6, pOff, pTgt, idom, &dfOff, &dfN, &lm, &wp) == 4)
    expect(CfgDomGraph.detectNaturalLoops(blockCount: 6, sOff, sTgt, idom, &hdrs, &beS, &beH) == 1 && hdrs[1] == 1)
    expect(CfgDomGraph.collectNaturalLoopBody(header: 1, latch: 4, blockCount: 6, pOff, pTgt, &inL, &wn) == 4)
}
