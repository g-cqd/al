/// Pure-`al` **Difference-Constraint Graph Solver & Zero-Alloc Farkas Witness Checker** (`std/formal/diff_graph.al`).
///
/// Solves systems of difference constraints `x_v - x_u <= c` (`Bellman-Ford` over `i64` weights with
/// exact overflow-checked arithmetic) and independently verifies compact proof witnesses in strictly
/// linear `O(|witness|)` time with `effects no_alloc, no_recursion`:
///   - `replayDiffPath`: proves `x_to - x_from <= bound` by replaying a contiguous edge chain.
///   - `replayNegCycle`: proves UNSAT (`⊥`) by replaying a closed cycle with checked weight sum `< 0`.
///   - `checkSatModel`: independently verifies a concrete `i64` model satisfies every constraint.
///
/// ```al
/// var path = Span<u32>(stack: 8)
/// let pLen: usize = DiffGraph.proveUpperBound(numNodes: 5, edgeCount: 3, [2, 3, 2], [1, 2, 4], [-1, 0, -1], fromNode: 3, toNode: 4, bound: -1, &path)
/// expect(pLen == 2 && DiffGraph.replayDiffPath(numNodes: 5, edgeCount: 3, [2, 3, 2], [1, 2, 4], [-1, 0, -1], path, pathLen: pLen, fromNode: 3, toNode: 4, bound: -1))
/// ```
proven mod al.std.formal.diff_graph

/// Verified difference-constraint solver and `O(|witness|)` zero-allocation witness checker.
pub struct DiffGraph: Sendable {
    /// Exact overflow-checked `i64` addition (`ok[0] = 1` iff exact, `0` on signed overflow/underflow).
    pub static fun checkedAdd(_ a: i64, _ b: i64, ok: inout Span<u8>) -> i64
    spec {
        effects no_alloc, no_recursion
        requires ok.count >= 1
    } {
        let hi: i64 = 9223372036854775807
        let lo: i64 = -9223372036854775807 -% 1
        if b > 0 && a > hi -% b {
            ok[0] = 0
            return hi
        }
        if b < 0 && a < lo -% b {
            ok[0] = 0
            return lo
        }
        ok[0] = 1
        a +% b
    }

    /// Exact overflow-checked `i64` subtraction `a - b` (`ok[0] = 1` iff exact, `0` on overflow).
    pub static fun checkedSub(_ a: i64, _ b: i64, ok: inout Span<u8>) -> i64
    spec {
        effects no_alloc, no_recursion
        requires ok.count >= 1
    } {
        let hi: i64 = 9223372036854775807
        let lo: i64 = -9223372036854775807 -% 1
        if b < 0 && a > hi +% b {
            ok[0] = 0
            return hi
        }
        if b > 0 && a < lo +% b {
            ok[0] = 0
            return lo
        }
        ok[0] = 1
        a -% b
    }

    /// Validates graph dimensions and edge endpoints (`numNodes in 1..256`, every endpoint `< numNodes`).
    pub static fun validateGraph(
        numNodes: usize,
        edgeCount: usize,
        _ src: Span<u32>,
        _ dst: Span<u32>,
        _ wt: Span<i64>
    ) -> bool
    spec { effects no_alloc, no_recursion } {
        if numNodes == 0 || numNodes > 256 || edgeCount > src.count || edgeCount > dst.count || edgeCount > wt.count {
            return false
        }
        for e in 0..edgeCount {
            if (src[e] as usize) >= numNodes || (dst[e] as usize) >= numNodes {
                return false
            }
        }
        true
    }

    /// Independently checks that `model[0..numNodes)` satisfies every difference constraint `x_dst - x_src <= wt`.
    pub static fun checkSatModel(
        numNodes: usize,
        edgeCount: usize,
        _ src: Span<u32>,
        _ dst: Span<u32>,
        _ wt: Span<i64>,
        _ model: Span<i64>
    ) -> bool
    spec { effects no_alloc, no_recursion } {
        if !DiffGraph.validateGraph(numNodes: numNodes, edgeCount: edgeCount, src, dst, wt) || model.count < numNodes {
            return false
        }
        var ok = Span<u8>(stack: 1)
        for e in 0..edgeCount {
            let rhs: i64 = DiffGraph.checkedAdd(model[src[e] as usize], wt[e], &ok)
            if ok[0] != 0 {
                if model[dst[e] as usize] > rhs {
                    return false
                }
            } else if wt[e] < 0 {
                return false
            }
        }
        true
    }

    /// Replays a contiguous edge chain from `startNode`, accumulating checked weight sum into `outSum[0]`.
    /// Returns the final destination node, or `0xFFFF_FFFF` on broken chain, OOB edge, or signed overflow.
    private static fun walkEdgeChain(
        edgeCount: usize,
        _ src: Span<u32>,
        _ dst: Span<u32>,
        _ wt: Span<i64>,
        _ edges: Span<u32>,
        edgeLen: usize,
        startNode: u32,
        outSum: inout Span<i64>
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires outSum.count >= 1
    } {
        var cur: u32 = startNode
        var sum: i64 = 0
        var ok = Span<u8>(stack: 1)
        for i in 0..edgeLen {
            let eid = edges[i] as usize
            if eid >= edgeCount || src[eid] != cur {
                return 0xFFFF_FFFF
            }
            sum = DiffGraph.checkedAdd(sum, wt[eid], &ok)
            if ok[0] == 0 {
                return 0xFFFF_FFFF
            }
            cur = dst[eid]
        }
        outSum[0] = sum
        cur
    }

    /// Zero-search, zero-alloc Farkas path witness checker (`O(pathLen)`).
    ///
    /// Returns `true` iff `pathEdges[0..pathLen)` is a contiguous valid edge chain from `fromNode`
    /// to `toNode` whose exact checked weight sum is `<= bound` (proving `x_to - x_from <= bound`).
    pub static fun replayDiffPath(
        numNodes: usize,
        edgeCount: usize,
        _ src: Span<u32>,
        _ dst: Span<u32>,
        _ wt: Span<i64>,
        _ pathEdges: Span<u32>,
        pathLen: usize,
        fromNode: u32,
        toNode: u32,
        bound: i64
    ) -> bool
    spec { effects no_alloc, no_recursion } {
        if !DiffGraph.validateGraph(numNodes: numNodes, edgeCount: edgeCount, src, dst, wt) {
            return false
        }
        if (fromNode as usize) >= numNodes || (toNode as usize) >= numNodes || pathLen > pathEdges.count {
            return false
        }
        if pathLen == 0 {
            return fromNode == toNode && 0 <= bound
        }
        var sum = Span<i64>(stack: 1)
        let endNode: u32 = DiffGraph.walkEdgeChain(
            edgeCount: edgeCount, src, dst, wt, pathEdges, edgeLen: pathLen, startNode: fromNode, &sum
        )
        endNode == toNode && sum[0] <= bound
    }

    /// Zero-search, zero-alloc UNSAT negative-cycle witness checker (`O(cycleLen)`).
    ///
    /// Returns `true` iff `cycleEdges[0..cycleLen)` is a non-empty contiguous closed cycle whose
    /// exact checked weight sum is strictly `< 0` (proving `0 <= sum < 0`, i.e., UNSAT `⊥`).
    pub static fun replayNegCycle(
        numNodes: usize,
        edgeCount: usize,
        _ src: Span<u32>,
        _ dst: Span<u32>,
        _ wt: Span<i64>,
        _ cycleEdges: Span<u32>,
        cycleLen: usize
    ) -> bool
    spec { effects no_alloc, no_recursion } {
        if !DiffGraph.validateGraph(numNodes: numNodes, edgeCount: edgeCount, src, dst, wt) {
            return false
        }
        if cycleLen == 0 || cycleLen > cycleEdges.count || (cycleEdges[0] as usize) >= edgeCount {
            return false
        }
        let startNode: u32 = src[cycleEdges[0] as usize]
        var sum = Span<i64>(stack: 1)
        let endNode: u32 = DiffGraph.walkEdgeChain(
            edgeCount: edgeCount, src, dst, wt, cycleEdges, edgeLen: cycleLen, startNode: startNode, &sum
        )
        endNode == startNode && sum[0] < 0
    }

    /// Runs one Bellman-Ford relaxation pass over `0..edgeCount`.
    /// Returns `0` = no update, `1` = updated (`outNode[0]` holds last updated node), `2` = signed underflow.
    private static fun relaxPass(
        edgeCount: usize,
        _ src: Span<u32>,
        _ dst: Span<u32>,
        _ wt: Span<i64>,
        dist: inout Span<i64>,
        predEdge: inout Span<u32>,
        active: inout Span<u8>,
        outNode: inout Span<u32>
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires outNode.count >= 1
    } {
        var changed: bool = false
        var ok = Span<u8>(stack: 1)
        for e in 0..edgeCount {
            let u = src[e] as usize
            let v = dst[e] as usize
            if active[u] == 0 {
                continue
            }
            let cand: i64 = DiffGraph.checkedAdd(dist[u], wt[e], &ok)
            if ok[0] == 0 {
                if wt[e] < 0 {
                    return 2
                }
                continue
            }
            if active[v] == 0 || cand < dist[v] {
                dist[v] = cand
                predEdge[v] = e as u32
                active[v] = 1
                outNode[0] = v as u32
                changed = true
            }
        }
        changed ? 1 : 0
    }

    /// Solves feasibility of `x_dst - x_src <= wt` via Bellman-Ford from a virtual super-source (`dist[*] = 0`).
    /// Returns `0` = SAT (verified model in `outDist`), `1` = UNSAT (negative cycle), `2` = INVALID/OVERFLOW.
    pub static fun solve(
        numNodes: usize,
        edgeCount: usize,
        _ src: Span<u32>,
        _ dst: Span<u32>,
        _ wt: Span<i64>,
        outDist: inout Span<i64>,
        outPredEdge: inout Span<u32>,
        outMeta: inout Span<u32>
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires outMeta.count >= 1
    } {
        if !DiffGraph.validateGraph(numNodes: numNodes, edgeCount: edgeCount, src, dst, wt)
            || outDist.count < numNodes || outPredEdge.count < numNodes {
            return 2
        }
        var active = Span<u8>(stack: 256)
        for i in 0..numNodes {
            outDist[i] = 0
            outPredEdge[i] = 0xFFFF_FFFF
            active[i] = 1
        }
        outMeta[0] = 0
        for pass in 0..numNodes {
            let r: u32 = DiffGraph.relaxPass(
                edgeCount: edgeCount, src, dst, wt, &outDist, &outPredEdge, &active, &outMeta
            )
            if r == 2 {
                return 2
            }
            if r == 0 {
                return DiffGraph.checkSatModel(
                    numNodes: numNodes, edgeCount: edgeCount, src, dst, wt, outDist
                ) ? 0 : 2
            }
            if pass +% 1 == numNodes {
                return 1
            }
        }
        2
    }

    private static fun walkBackN(
        numNodes: usize,
        edgeCount: usize,
        _ src: Span<u32>,
        _ predEdge: Span<u32>,
        seedNode: u32
    ) -> u32
    spec { effects no_alloc, no_recursion } {
        var cur: u32 = seedNode
        for _step in 0..numNodes {
            let pe = predEdge[cur as usize] as usize
            if pe >= edgeCount {
                return 0xFFFF_FFFF
            }
            cur = src[pe]
        }
        cur
    }

    private static fun tracePredReverse(
        numNodes: usize,
        edgeCount: usize,
        _ src: Span<u32>,
        _ pred: Span<u32>,
        startCur: u32,
        stopNode: u32,
        requireNonEmpty: bool,
        outEdges: inout Span<u32>
    ) -> usize
    spec { effects no_alloc, no_recursion } {
        var rev = Span<u32>(stack: 256)
        var len: usize = 0
        var cur: u32 = startCur
        for _k in 0..numNodes {
            if !requireNonEmpty && cur == stopNode {
                break
            }
            let pe = pred[cur as usize] as usize
            if pe >= edgeCount {
                return 0xFFFF_FFFF
            }
            rev[len] = pe as u32
            len +%= 1
            cur = src[pe]
            if cur == stopNode {
                break
            }
        }
        if cur != stopNode {
            return 0xFFFF_FFFF
        }
        for i in 0..len {
            outEdges[i] = rev[len -% 1 -% i]
        }
        len
    }

    /// Extracts an independently verifiable negative-cycle edge witness into `outCycle` after `solve == 1`.
    /// Returns `cycleLen` (`>= 1` on success, `0` on failure); always verified via `replayNegCycle`.
    pub static fun extractNegCycle(
        numNodes: usize,
        edgeCount: usize,
        _ src: Span<u32>,
        _ dst: Span<u32>,
        _ wt: Span<i64>,
        _ predEdge: Span<u32>,
        seedNode: u32,
        outCycle: inout Span<u32>
    ) -> usize
    spec { effects no_alloc, no_recursion } {
        if !DiffGraph.validateGraph(numNodes: numNodes, edgeCount: edgeCount, src, dst, wt)
            || (seedNode as usize) >= numNodes || predEdge.count < numNodes || outCycle.count < numNodes {
            return 0
        }
        let anchor: u32 = DiffGraph.walkBackN(
            numNodes: numNodes, edgeCount: edgeCount, src, predEdge, seedNode: seedNode
        )
        if anchor == 0xFFFF_FFFF {
            return 0
        }
        let len: usize = DiffGraph.tracePredReverse(
            numNodes: numNodes, edgeCount: edgeCount, src, predEdge,
            startCur: anchor, stopNode: anchor, requireNonEmpty: true, &outCycle
        )
        if len == 0 || len == 0xFFFF_FFFF {
            return 0
        }
        DiffGraph.replayNegCycle(
            numNodes: numNodes, edgeCount: edgeCount, src, dst, wt, outCycle, cycleLen: len
        ) ? len : 0
    }

    private static fun runShortestFrom(
        numNodes: usize,
        edgeCount: usize,
        _ src: Span<u32>,
        _ dst: Span<u32>,
        _ wt: Span<i64>,
        fromNode: u32,
        dist: inout Span<i64>,
        pred: inout Span<u32>,
        active: inout Span<u8>
    ) -> bool
    spec { effects no_alloc, no_recursion } {
        var lastNode: Span<u32> = [0]
        for i in 0..numNodes {
            dist[i] = 0
            pred[i] = 0xFFFF_FFFF
            active[i] = 0
        }
        active[fromNode as usize] = 1
        for pass in 0..numNodes {
            let r: u32 = DiffGraph.relaxPass(
                edgeCount: edgeCount, src, dst, wt, &dist, &pred, &active, &lastNode
            )
            if r == 2 || (r == 1 && pass +% 1 == numNodes) {
                return false
            }
            if r == 0 {
                return true
            }
        }
        true
    }

    /// Computes single-source shortest path from `fromNode` to `toNode` and extracts a verified Farkas path witness.
    ///
    /// Returns path length (`>= 1`, or `0` if `fromNode == toNode && bound >= 0`), or `0xFFFF_FFFF` if
    /// `x_to - x_from <= bound` is NOT implied (or overflow/negative cycle occurred).
    pub static fun proveUpperBound(
        numNodes: usize,
        edgeCount: usize,
        _ src: Span<u32>,
        _ dst: Span<u32>,
        _ wt: Span<i64>,
        fromNode: u32,
        toNode: u32,
        bound: i64,
        outPath: inout Span<u32>
    ) -> usize
    spec { effects no_alloc, no_recursion } {
        if !DiffGraph.validateGraph(numNodes: numNodes, edgeCount: edgeCount, src, dst, wt) {
            return 0xFFFF_FFFF
        }
        if (fromNode as usize) >= numNodes || (toNode as usize) >= numNodes || outPath.count < numNodes {
            return 0xFFFF_FFFF
        }
        if fromNode == toNode && 0 <= bound {
            return 0
        }
        var dist = Span<i64>(stack: 256)
        var pred = Span<u32>(stack: 256)
        var active = Span<u8>(stack: 256)
        if !DiffGraph.runShortestFrom(
            numNodes: numNodes, edgeCount: edgeCount, src, dst, wt, fromNode: fromNode, &dist, &pred, &active
        ) || active[toNode as usize] == 0 || dist[toNode as usize] > bound {
            return 0xFFFF_FFFF
        }
        let len: usize = DiffGraph.tracePredReverse(
            numNodes: numNodes, edgeCount: edgeCount, src, pred,
            startCur: toNode, stopNode: fromNode, requireNonEmpty: false, &outPath
        )
        if len == 0xFFFF_FFFF {
            return 0xFFFF_FFFF
        }
        DiffGraph.replayDiffPath(
            numNodes: numNodes, edgeCount: edgeCount, src, dst, wt, outPath,
            pathLen: len, fromNode: fromNode, toNode: toNode, bound: bound
        ) ? len : 0xFFFF_FFFF
    }
}

suite "std.formal.diff_graph — Difference-Constraint Solver & Farkas Witness Checker" {
    test "proves binary-search midpoint bound (mid < n), detects negative cycle & rejects forged witnesses" {
        // Nodes: 0=Z, 1=lo, 2=hi, 3=n, 4=mid
        // Edges: lo - hi <= -1 (hi->lo:-1), hi - n <= 0 (n->hi:0), mid - hi <= -1 (hi->mid:-1)
        let src: Span<u32> = [2, 3, 2]
        let dst: Span<u32> = [1, 2, 4]
        let wt: Span<i64> = [-1, 0, -1]
        var dist = Span<i64>(stack: 8)
        var pred = Span<u32>(stack: 8)
        var meta: Span<u32> = [0]
        let satRes: u32 = DiffGraph.solve(numNodes: 5, edgeCount: 3, src, dst, wt, &dist, &pred, &meta)
        expect(satRes == 0)
        expect(DiffGraph.checkSatModel(numNodes: 5, edgeCount: 3, src, dst, wt, dist))
        var path = Span<u32>(stack: 8)
        let pLen: usize = DiffGraph.proveUpperBound(
            numNodes: 5, edgeCount: 3, src, dst, wt, fromNode: 3, toNode: 4, bound: -1, &path
        )
        expect(pLen == 2)
        expect(DiffGraph.replayDiffPath(
            numNodes: 5, edgeCount: 3, src, dst, wt, path, pathLen: pLen, fromNode: 3, toNode: 4, bound: -1
        ))
        expect(!DiffGraph.replayDiffPath(
            numNodes: 5, edgeCount: 3, src, dst, wt, path, pathLen: pLen, fromNode: 3, toNode: 4, bound: -2
        ))
        let cSrc: Span<u32> = [0, 1, 2]
        let cDst: Span<u32> = [1, 2, 0]
        let cWt: Span<i64> = [2, 2, -5]
        let unsatRes: u32 = DiffGraph.solve(numNodes: 3, edgeCount: 3, cSrc, cDst, cWt, &dist, &pred, &meta)
        expect(unsatRes == 1)
        var cyc = Span<u32>(stack: 8)
        let cLen: usize = DiffGraph.extractNegCycle(
            numNodes: 3, edgeCount: 3, cSrc, cDst, cWt, pred, seedNode: meta[0], &cyc
        )
        expect(cLen == 3)
        expect(DiffGraph.replayNegCycle(numNodes: 3, edgeCount: 3, cSrc, cDst, cWt, cyc, cycleLen: cLen))
        let badCyc: Span<u32> = [0, 0, 2]
        expect(!DiffGraph.replayNegCycle(numNodes: 3, edgeCount: 3, cSrc, cDst, cWt, badCyc, cycleLen: 3))
    }
}
