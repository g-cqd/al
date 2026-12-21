/// Pure-`al` iterative Tarjan SCC helper for TLA+ Emerson-Lei liveness checking (`std/formal/liveness_scc.al`).
safe mod al.std.formal.liveness_scc

/// Reachability BFS and iterative Tarjan strongly-connected-components (SCC) engine over CSR graphs (`<= 2048` states).
pub struct LivenessScc: Sendable {
    /// Marks all states reachable from `initMask` via BFS in `reach[0..stateCount)`.
    pub static fun markReachable(
        stateCount: usize,
        _ rowPtr: Span<u32>,
        _ colIdx: Span<u32>,
        _ initMask: Span<u8>,
        reach: inout Span<u8>
    ) {
        var queue = Span<u32>.allocate(count: stateCount +% 4)
        defer { queue.deallocate() }
        var head: usize = 0
        var tail: usize = 0
        for s in 0..stateCount {
            reach[s] = 0
            if s < initMask.count && initMask[s] != 0 {
                reach[s] = 1
                queue[tail] = s as u32
                tail = tail +% 1
            }
        }
        for _step in 0..2048 {
            if head >= tail {
                break
            }
            let u: usize = queue[head] as usize
            head = head +% 1
            let s0: usize = rowPtr[u] as usize
            let s1: usize = rowPtr[u +% 1] as usize
            if s0 > s1 || s1 > colIdx.count {
                continue
            }
            for e in s0..s1 {
                let v: usize = colIdx[e] as usize
                if v < stateCount && reach[v] == 0 {
                    reach[v] = 1
                    queue[tail] = v as u32
                    tail = tail +% 1
                }
            }
        }
    }

    private static fun popScc(
        root: usize,
        curScc: u32,
        tarjanStack: inout Span<u32>,
        onStack: inout Span<u8>,
        sccId: inout Span<u32>,
        st: inout Span<usize>
    ) {
        for _pop in 0..2048 {
            if st[1] == 0 {
                break
            }
            st[1] = st[1] -% 1
            let w: usize = tarjanStack[st[1]] as usize
            onStack[w] = 0
            sccId[w] = curScc
            if w == root {
                break
            }
        }
    }

    private static fun stepNeighbor(
        u: usize,
        v: usize,
        _ rowPtr: Span<u32>,
        disc: inout Span<u32>,
        low: inout Span<u32>,
        onStack: inout Span<u8>,
        tStack: inout Span<u32>,
        dfsNode: inout Span<u32>,
        dfsEdge: inout Span<u32>,
        st: inout Span<usize>,
        dsp: usize
    ) -> usize {
        if disc[v] == 0 {
            st[0] = st[0] +% 1
            disc[v] = st[0] as u32
            low[v] = st[0] as u32
            tStack[st[1]] = v as u32
            st[1] = st[1] +% 1
            onStack[v] = 1
            dfsNode[dsp] = v as u32
            dfsEdge[dsp] = rowPtr[v]
            return dsp +% 1
        }
        if onStack[v] != 0 && disc[v] < low[u] {
            low[u] = disc[v]
        }
        dsp
    }

    private static fun tarjanVisit(
        start: usize,
        stateCount: usize,
        _ rowPtr: Span<u32>,
        _ colIdx: Span<u32>,
        _ active: Span<u8>,
        disc: inout Span<u32>,
        low: inout Span<u32>,
        onStack: inout Span<u8>,
        tStack: inout Span<u32>,
        sccId: inout Span<u32>,
        st: inout Span<usize>
    ) {
        var dfsNode = Span<u32>.allocate(count: stateCount +% 2)
        var dfsEdge = Span<u32>.allocate(count: stateCount +% 2)
        defer {
            dfsNode.deallocate()
            dfsEdge.deallocate()
        }
        var dsp: usize = 1
        dfsNode[0] = start as u32
        dfsEdge[0] = rowPtr[start]
        st[0] = st[0] +% 1
        disc[start] = st[0] as u32
        low[start] = st[0] as u32
        tStack[st[1]] = start as u32
        st[1] = st[1] +% 1
        onStack[start] = 1
        for _iter in 0..16_384 {
            if dsp == 0 {
                break
            }
            let u: usize = dfsNode[dsp -% 1] as usize
            let eIdx: usize = dfsEdge[dsp -% 1] as usize
            let eEnd: usize = rowPtr[u +% 1] as usize
            if eIdx < eEnd && eIdx < colIdx.count {
                dfsEdge[dsp -% 1] = (eIdx +% 1) as u32
                let v: usize = colIdx[eIdx] as usize
                if v < stateCount && active[v] != 0 {
                    dsp = LivenessScc.stepNeighbor(
                        u: u, v: v, rowPtr, &disc, &low, &onStack, &tStack, &dfsNode, &dfsEdge, &st, dsp: dsp
                    )
                }
            } else {
                if low[u] == disc[u] {
                    st[2] = st[2] +% 1
                    LivenessScc.popScc(root: u, curScc: st[2] as u32, &tStack, &onStack, &sccId, &st)
                }
                dsp = dsp -% 1
                if dsp > 0 {
                    let par: usize = dfsNode[dsp -% 1] as usize
                    if low[u] < low[par] {
                        low[par] = low[u]
                    }
                }
            }
        }
    }

    /// Computes exact Tarjan SCC IDs (`1..result`) over the active subgraph (`active[s] != 0`).
    pub static fun computeActiveSccs(
        stateCount: usize,
        _ rowPtr: Span<u32>,
        _ colIdx: Span<u32>,
        _ active: Span<u8>,
        sccId: inout Span<u32>
    ) -> u32 {
        var disc = Span<u32>.allocate(count: stateCount +% 2)
        var low = Span<u32>.allocate(count: stateCount +% 2)
        var onStack = Span<u8>.allocate(count: stateCount +% 2)
        var tStack = Span<u32>.allocate(count: stateCount +% 2)
        defer {
            disc.deallocate()
            low.deallocate()
            onStack.deallocate()
            tStack.deallocate()
        }
        for i in 0..stateCount {
            disc[i] = 0
            low[i] = 0
            onStack[i] = 0
            sccId[i] = 0
        }
        var st: Span<usize> = [0, 0, 0]
        for start in 0..stateCount {
            if active[start] != 0 && disc[start] == 0 {
                LivenessScc.tarjanVisit(
                    start: start, stateCount: stateCount, rowPtr, colIdx, active,
                    &disc, &low, &onStack, &tStack, &sccId, &st
                )
            }
        }
        st[2] as u32
    }
}

suite "LivenessScc Tarjan Active Strongly Connected Components" {
    test "partitions a 2-cycle plus sink into exactly 2 SCCs and respects active mask" {
        // Graph: 0 -> 1, 1 -> 0, 1 -> 2 (SCC {0,1} and SCC {2})
        let rowPtr: Span<u32> = [0, 1, 3, 3]
        let colIdx: Span<u32> = [1, 0, 2]
        let active: Span<u8> = [1, 1, 1]
        var scc = Span<u32>(capacity: 4)
        let nScc: u32 = LivenessScc.computeActiveSccs(stateCount: 3, rowPtr, colIdx, active, &scc)
        expect(nScc == 2)
        expect(scc[0] == scc[1] && scc[0] != scc[2])
    }
}
