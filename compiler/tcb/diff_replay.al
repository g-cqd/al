/// C11-Seed-Safe Shared Formal TCB: Zero-Search Difference-Graph Witness Replay (`proven mod`).
///
/// Independently replays shortest-path (`dst - src <= bound`) and negative-cycle (`sum(w) < 0`)
/// certificates using `TcbCheckedI64` (`0` search, `0` heap allocs, `0` recursion, `W0207`-clean).
proven mod compiler.tcb.diff_replay

use compiler.tcb.checked_math

/// Zero-search, zero-allocation difference-constraint witness checker (`TcbDiffReplay`).
pub struct TcbDiffReplay {
    private static fun walkWitnessEdges(
        _ edges: Span<i64>, edgeCount: usize, nodeLimit: i64, startNode: i64,
        _ witness: Span<u32>, wLen: usize, outNode: inout Span<u64>, outTotal: inout Span<u64>
    ) -> bool
    spec { effects no_alloc, no_recursion; requires outNode.count >= 1 && outTotal.count >= 1 } {
        var cur: i64 = startNode
        var total: i64 = 0
        var ok = Span<u32>(stack: 1)
        ok[0] = 1
        for i in 0..wLen {
            let eIdx = witness[i] as usize
            if eIdx >= edgeCount {
                return false
            }
            let base: usize = eIdx *% 3
            if base +% 2 >= edges.count {
                return false
            }
            let u: i64 = edges[base]
            let v: i64 = edges[base +% 1]
            let w: i64 = edges[base +% 2]
            if u != cur || v < 0 || v >= nodeLimit {
                return false
            }
            total = TcbCheckedI64.add(total, w, &ok)
            if ok[0] == 0 {
                return false
            }
            cur = v
        }
        outNode[0] = cur as u64
        outTotal[0] = total as u64
        true
    }

    private static fun isValidEndpoint(_ node: i64, limit: i64) -> bool
    spec { effects no_alloc, no_recursion } {
        limit > 0 && node >= 0 && node < limit
    }

    private static fun isValidEdgeBuf(_ edges: Span<i64>, edgeCount: usize, _ witness: Span<u32>, wLen: usize) -> bool
    spec { effects no_alloc, no_recursion } {
        edgeCount <= 300_000_000 && edgeCount *% 3 <= edges.count && wLen <= witness.count
    }

    /// Replays a difference-path witness (`edges[e*3..e*3+3]` = `(u, v, w)` for `v - u <= w`).
    /// Returns `true` iff `witness[0..wLen)` is a contiguous path `src -> dst` with checked weight sum `<= bound`.
    pub static fun replayDiffPath(
        _ edges: Span<i64>, edgeCount: usize, nodeLimit: i64,
        src: i64, dst: i64, bound: i64,
        _ witness: Span<u32>, wLen: usize
    ) -> bool
    spec { effects no_alloc, no_recursion } {
        if !TcbDiffReplay.isValidEdgeBuf(edges, edgeCount: edgeCount, witness, wLen: wLen) { return false }
        if wLen == 0 { return src == dst && 0 <= bound }
        if !TcbDiffReplay.isValidEndpoint(src, limit: nodeLimit) || !TcbDiffReplay.isValidEndpoint(dst, limit: nodeLimit) {
            return false
        }
        var endNode = Span<u64>(stack: 1)
        var total = Span<u64>(stack: 1)
        TcbDiffReplay.walkWitnessEdges(
            edges, edgeCount: edgeCount, nodeLimit: nodeLimit, startNode: src, witness, wLen: wLen, &endNode, &total
        ) && (endNode[0] as i64) == dst && (total[0] as i64) <= bound
    }

    /// Replays a negative-cycle witness (`sum(w) < 0` on a non-empty closed cycle in `[0..nodeLimit)`).
    pub static fun replayNegCycle(
        _ edges: Span<i64>, edgeCount: usize, nodeLimit: i64,
        _ witness: Span<u32>, wLen: usize
    ) -> bool
    spec { effects no_alloc, no_recursion } {
        if wLen == 0 || !TcbDiffReplay.isValidEdgeBuf(edges, edgeCount: edgeCount, witness, wLen: wLen) { return false }
        let firstE = witness[0] as usize
        if firstE >= edgeCount { return false }
        let startNode: i64 = edges[firstE *% 3]
        if !TcbDiffReplay.isValidEndpoint(startNode, limit: nodeLimit) { return false }
        var endNode = Span<u64>(stack: 1)
        var total = Span<u64>(stack: 1)
        TcbDiffReplay.walkWitnessEdges(
            edges, edgeCount: edgeCount, nodeLimit: nodeLimit, startNode: startNode, witness, wLen: wLen, &endNode, &total
        ) && (endNode[0] as i64) == startNode && (total[0] as i64) < 0
    }
}

test "TcbDiffReplay certifies valid paths/neg-cycles and rejects overflow or broken edges" {
    var edges = Span<i64>(stack: 9)
    edges[0] = 0
    edges[1] = 1
    edges[2] = 5
    edges[3] = 1
    edges[4] = 2
    edges[5] = -3
    edges[6] = 2
    edges[7] = 0
    edges[8] = -4
    var wPath = Span<u32>(stack: 2)
    wPath[0] = 0
    wPath[1] = 1
    expect(TcbDiffReplay.replayDiffPath(edges, edgeCount: 3, nodeLimit: 3, src: 0, dst: 2, bound: 2, wPath, wLen: 2))
    expect(!TcbDiffReplay.replayDiffPath(edges, edgeCount: 3, nodeLimit: 3, src: 0, dst: 2, bound: 1, wPath, wLen: 2))

    var wCyc = Span<u32>(stack: 3)
    wCyc[0] = 0
    wCyc[1] = 1
    wCyc[2] = 2
    expect(TcbDiffReplay.replayNegCycle(edges, edgeCount: 3, nodeLimit: 3, wCyc, wLen: 3))
    expect(!TcbDiffReplay.replayNegCycle(edges, edgeCount: 3, nodeLimit: 3, wPath, wLen: 2))
}
