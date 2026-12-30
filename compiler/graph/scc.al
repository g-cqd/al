/// Formally verified CSR Kahn topological sort, iterative Tarjan SCC & DAG cycle detector (`proven`, zero heap alloc).
proven mod al.compiler.graph.scc

/// Self-hosted directed-graph topological sort & cycle detector in `al`.
///
/// Operates on compact CSR (Compressed Sparse Row) graphs (`row_ptr[0..n]`, `col_idx[0..m]`)
/// with zero dynamic heap allocation (`effects no_alloc, no_recursion`), computing reverse
/// topological order via Kahn's algorithm and certifying DAG acyclicity (`processed == n`).
pub struct SelfHostGraph {
    /// Maximum supported graph node count (`1,000,000,000`, caller-owned CSR buffers, zero internal caps).
    pub static fun maxNodes() -> usize spec { effects no_alloc, no_recursion; ensures result == 1_000_000_000 } { 1_000_000_000 }

    /// Returns `true` when Kahn's topological sort visited every node (proving the graph is a DAG).
    pub static fun isDag(visited: usize, nodeCount2: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        ensures result == (visited == nodeCount2)
    } {
        visited == nodeCount2
    }

    private static fun popZeroIndegree(
        _ indeg: Span<u32>,
        _ visited: Span<u8>,
        nodeCount2: usize
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires nodeCount2 <= 1_000_000_000
        ensures result <= nodeCount2
    } {
        for u in 0..nodeCount2 {
            if u < indeg.count && u < visited.count && visited[u] == 0 && indeg[u] == 0 {
                return u
            }
        }
        nodeCount2
    }

    private static fun releaseDependents(
        _ u: usize,
        _ rowPointer: Span<u32>,
        _ colIndex: Span<u32>,
        nodeCount2: usize,
        indeg: inout Span<u32>
    )
    spec {
        effects no_alloc, no_recursion
        requires u <= 1_000_000_000 && nodeCount2 <= 1_000_000_000
    } {
        if u + 1 >= rowPointer.count {
            return
        }
        let start = rowPointer[u] as usize
        let end = rowPointer[u + 1] as usize
        if start > end || end > colIndex.count {
            return
        }
        for e in start..end {
            let v = colIndex[e] as usize
            if v < nodeCount2 && v < indeg.count && indeg[v] > 0 {
                indeg[v] = indeg[v] - 1
            }
        }
    }

    private static fun initializeIndegrees(
        nodeCount2: usize,
        _ rowPointer: Span<u32>,
        _ colIndex: Span<u32>,
        indeg: inout Span<u32>
    )
    spec {
        effects no_alloc, no_recursion
        requires nodeCount2 <= 1_000_000_000 && nodeCount2 <= indeg.count
    } {
        for u in 0..nodeCount2 {
            if u + 1 >= rowPointer.count {
                continue
            }
            let start = rowPointer[u] as usize
            let end = rowPointer[u + 1] as usize
            if start > end || end > colIndex.count {
                continue
            }
            for e in start..end {
                let v = colIndex[e] as usize
                if v < nodeCount2 {
                    indeg[v] +%= 1
                }
            }
        }
    }

    /// Computes a deterministic lexicographic Kahn topological sort over CSR graph
    /// (`node_count` nodes, `row_ptr[0..node_count]`, `col_idx`).
    /// Writes sorted node IDs into `out_order[0..written)` and returns `written`:
    /// `written == node_count` iff the graph is acyclic (DAG); `written < node_count` iff a cycle exists.
    pub static fun kahnTopoSort(
        nodeCount2: usize,
        _ rowPointer: Span<u32>,
        _ colIndex: Span<u32>,
        indeg: inout Span<u32>,
        visited: inout Span<u8>,
        outputOrder: inout Span<u32>
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires nodeCount2 <= 1_000_000_000
        ensures result <= nodeCount2 && result <= outputOrder.count
    } {
        if nodeCount2 > indeg.count || nodeCount2 > visited.count || nodeCount2 > outputOrder.count {
            return 0
        }
        for i in 0..nodeCount2 {
            indeg[i] = 0
            visited[i] = 0
        }
        SelfHostGraph.initializeIndegrees(nodeCount2: nodeCount2, rowPointer, colIndex, &indeg)

        var written: usize = 0
        for step in 0..nodeCount2 invariant written <= nodeCount2 && written <= outputOrder.count {
            let nextU: usize = SelfHostGraph.popZeroIndegree(indeg, visited, nodeCount2: nodeCount2)
            if nextU >= nodeCount2 {
                return written
            }
            visited[nextU] = 1
            if written < outputOrder.count && written < nodeCount2 {
                outputOrder[written] = nextU as u32
                written += 1
            }
            SelfHostGraph.releaseDependents(nextU, rowPointer, colIndex, nodeCount2: nodeCount2, &indeg)
        }
        written
    }

    private static fun enqueueZeroIndegree(
        u: usize, nodeCount2: usize, _ rowPointer: Span<u32>, _ colIndex: Span<u32>,
        indeg: inout Span<u32>, queue: inout Span<u32>, tailBox: inout Span<usize>
    )
    spec {
        effects no_alloc, no_recursion
        requires u < nodeCount2 && nodeCount2 <= 1_000_000_000 && nodeCount2 <= indeg.count && nodeCount2 <= queue.count && tailBox.count >= 1
    } {
        if u + 1 >= rowPointer.count { return }
        let start = rowPointer[u] as usize
        let end = rowPointer[u + 1] as usize
        if start > end || end > colIndex.count { return }
        for e in start..end {
            let v = colIndex[e] as usize
            if v < nodeCount2 && indeg[v] > 0 {
                indeg[v] = indeg[v] - 1
                if indeg[v] == 0 && tailBox[0] < nodeCount2 {
                    queue[tailBox[0]] = v as u32
                    tailBox[0] += 1
                }
            }
        }
    }

    private static fun seedZeroIndegreeQueue(nodeCount2: usize, _ indeg: Span<u32>, queue: inout Span<u32>, tailBox: inout Span<usize>)
    spec { effects no_alloc, no_recursion; requires nodeCount2 <= 1_000_000_000 && nodeCount2 <= indeg.count && nodeCount2 <= queue.count && tailBox.count >= 1 } {
        tailBox[0] = 0
        for u in 0..nodeCount2 {
            if indeg[u] == 0 && tailBox[0] < nodeCount2 {
                queue[tailBox[0]] = u as u32
                tailBox[0] += 1
            }
        }
    }

    /// O(V + E) linear-time queue-based Kahn topological sort for large CSR DAGs (`no_alloc`, `no_recursion`).
    /// Returns `written`: `written == nodeCount2` iff acyclic; `written < nodeCount2` iff a cycle exists.
    pub static fun kahnTopoSortFast(
        nodeCount2: usize, _ rowPointer: Span<u32>, _ colIndex: Span<u32>,
        indeg: inout Span<u32>, queue: inout Span<u32>, outputOrder: inout Span<u32>
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires nodeCount2 <= 1_000_000_000
        ensures result <= nodeCount2 && result <= outputOrder.count
    } {
        if nodeCount2 > indeg.count || nodeCount2 > queue.count || nodeCount2 > outputOrder.count { return 0 }
        for i in 0..nodeCount2 { indeg[i] = 0 }
        SelfHostGraph.initializeIndegrees(nodeCount2: nodeCount2, rowPointer, colIndex, &indeg)
        var tailBox = Span<usize>(stack: 1)
        SelfHostGraph.seedZeroIndegreeQueue(nodeCount2: nodeCount2, indeg, &queue, &tailBox)
        var head: usize = 0
        var written: usize = 0
        for _step in 0..nodeCount2 invariant written <= nodeCount2 && written <= outputOrder.count {
            if head >= tailBox[0] { return written }
            let u = queue[head] as usize
            head += 1
            if u < nodeCount2 && written < outputOrder.count && written < nodeCount2 {
                outputOrder[written] = u as u32
                written += 1
                SelfHostGraph.enqueueZeroIndegree(u: u, nodeCount2: nodeCount2, rowPointer, colIndex, &indeg, &queue, &tailBox)
            }
        }
        written
    }

    private static fun tarjanPopScc(
        rootU: usize,
        state: inout Span<u32>,
        tarjanStack: inout Span<u32>,
        onStack: inout Span<u8>,
        outCompId: inout Span<u32>
    )
    spec {
        effects no_alloc, no_recursion
        requires state.count >= 4
    } {
        let cid: u32 = state[3]
        state[3] = cid +% 1
        var tTop = state[2] as usize
        if tTop > tarjanStack.count {
            tTop = tarjanStack.count
        }
        let maxPops: usize = tTop
        for _step in 0..maxPops {
            if tTop == 0 {
                break
            }
            tTop -= 1
            if tTop >= tarjanStack.count {
                break
            }
            let w = tarjanStack[tTop] as usize
            if w < onStack.count {
                onStack[w] = 0
            }
            if w < outCompId.count {
                outCompId[w] = cid
            }
            if w == rootU {
                break
            }
        }
        state[2] = tTop as u32
    }

    private static fun tarjanPushNode(
        nodeU: usize,
        _ rowPointer: Span<u32>,
        state: inout Span<u32>,
        work: inout Span<u32>,
        disc: inout Span<u32>,
        low: inout Span<u32>,
        tarjanStack: inout Span<u32>,
        onStack: inout Span<u8>
    )
    spec {
        effects no_alloc, no_recursion
        requires state.count >= 4 && nodeU < disc.count && nodeU < low.count && nodeU < onStack.count && nodeU + 1 < rowPointer.count
    } {
        let d: u32 = state[0]
        state[0] = d +% 1
        disc[nodeU] = d
        low[nodeU] = d
        let tTop = state[2] as usize
        if tTop < tarjanStack.count {
            tarjanStack[tTop] = nodeU as u32
            state[2] = (tTop +% 1) as u32
            onStack[nodeU] = 1
        }
        let dTop = state[1] as usize
        if dTop + 1 < work.count {
            work[dTop] = nodeU as u32
            work[dTop + 1] = rowPointer[nodeU]
            state[1] = (dTop +% 2) as u32
        }
    }

    private static fun tarjanBoundsOk(
        nodeCount2: usize,
        _ rowPointer: Span<u32>,
        _ work: Span<u32>,
        _ disc: Span<u32>,
        _ low: Span<u32>,
        _ tarjanStack: Span<u32>,
        _ onStack: Span<u8>,
        _ outCompId: Span<u32>
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        requires nodeCount2 <= 1_000_000_000
        ensures !result || (nodeCount2 > 0 && nodeCount2 < rowPointer.count && nodeCount2 <= disc.count && nodeCount2 <= low.count && nodeCount2 <= tarjanStack.count && nodeCount2 <= onStack.count && nodeCount2 <= outCompId.count)
    } {
        if nodeCount2 == 0 || nodeCount2 >= rowPointer.count || work.count < nodeCount2 *% 2 {
            return false
        }
        if nodeCount2 > disc.count || nodeCount2 > low.count {
            return false
        }
        nodeCount2 <= tarjanStack.count && nodeCount2 <= onStack.count && nodeCount2 <= outCompId.count
    }

    private static fun tarjanFinishFrame(
        nodeCount2: usize,
        u: usize,
        dTop: usize,
        state: inout Span<u32>,
        _ work: Span<u32>,
        _ disc: Span<u32>,
        low: inout Span<u32>,
        tarjanStack: inout Span<u32>,
        onStack: inout Span<u8>,
        outCompId: inout Span<u32>
    )
    spec {
        effects no_alloc, no_recursion
        requires state.count >= 4 && dTop >= 2 && dTop <= work.count && u < nodeCount2 && nodeCount2 <= disc.count && nodeCount2 <= low.count
    } {
        state[1] = (dTop - 2) as u32
        if dTop >= 4 {
            let parentU = work[dTop - 4] as usize
            if parentU < nodeCount2 && low[u] < low[parentU] {
                low[parentU] = low[u]
            }
        }
        if low[u] == disc[u] {
            SelfHostGraph.tarjanPopScc(rootU: u, &state, &tarjanStack, &onStack, &outCompId)
        }
    }

    private static fun tarjanStepFrame(
        nodeCount2: usize,
        _ rowPointer: Span<u32>,
        _ colIndex: Span<u32>,
        state: inout Span<u32>,
        work: inout Span<u32>,
        disc: inout Span<u32>,
        low: inout Span<u32>,
        tarjanStack: inout Span<u32>,
        onStack: inout Span<u8>,
        outCompId: inout Span<u32>
    )
    spec {
        effects no_alloc, no_recursion
        requires state.count >= 4 && nodeCount2 <= 1_000_000_000 && nodeCount2 <= disc.count && nodeCount2 <= low.count && nodeCount2 <= onStack.count && nodeCount2 < rowPointer.count
    } {
        let dTop = state[1] as usize
        if dTop < 2 || dTop > work.count {
            state[1] = 0
            return
        }
        let u = work[dTop - 2] as usize
        let eIdx = work[dTop - 1] as usize
        if u >= nodeCount2 {
            state[1] = (dTop - 2) as u32
            return
        }
        let endE = rowPointer[u + 1] as usize
        if eIdx < endE && eIdx < colIndex.count {
            work[dTop - 1] = (eIdx +% 1) as u32
            let v = colIndex[eIdx] as usize
            if v < nodeCount2 {
                if disc[v] == 0 {
                    SelfHostGraph.tarjanPushNode(nodeU: v, rowPointer, &state, &work, &disc, &low, &tarjanStack, &onStack)
                } else if onStack[v] != 0 && disc[v] < low[u] {
                    low[u] = disc[v]
                }
            }
            return
        }
        SelfHostGraph.tarjanFinishFrame(nodeCount2: nodeCount2, u: u, dTop: dTop, &state, work, disc, &low, &tarjanStack, &onStack, &outCompId)
    }

    /// Strictly iterative, zero-allocation Tarjan Strongly Connected Components over CSR graph
    /// (`nodeCount2` nodes, `rowPointer[0..nodeCount2]`, `colIndex`).
    /// Writes component ID (`0..<numSCCs`, in reverse topological order: sinks first) into `outCompId[u]`
    /// and returns total SCC count (`<= nodeCount2`).
    pub static fun tarjanScc(
        nodeCount2: usize,
        _ rowPointer: Span<u32>,
        _ colIndex: Span<u32>,
        work: inout Span<u32>,
        disc: inout Span<u32>,
        low: inout Span<u32>,
        tarjanStack: inout Span<u32>,
        onStack: inout Span<u8>,
        outCompId: inout Span<u32>
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires nodeCount2 <= 1_000_000_000
    } {
        if !SelfHostGraph.tarjanBoundsOk(nodeCount2: nodeCount2, rowPointer, work, disc, low, tarjanStack, onStack, outCompId) {
            return 0
        }
        for i in 0..nodeCount2 {
            disc[i] = 0
            low[i] = 0
            onStack[i] = 0
            outCompId[i] = 0
        }
        var state = Span<u32>(stack: 4)
        state[0] = 1
        state[1] = 0
        state[2] = 0
        state[3] = 0
        let stepBudget: usize = (nodeCount2 *% 4) +% (colIndex.count *% 2) +% 4
        for start in 0..nodeCount2 {
            if disc[start] != 0 {
                continue
            }
            SelfHostGraph.tarjanPushNode(nodeU: start, rowPointer, &state, &work, &disc, &low, &tarjanStack, &onStack)
            for _step in 0..stepBudget {
                if state[1] == 0 {
                    break
                }
                SelfHostGraph.tarjanStepFrame(nodeCount2: nodeCount2, rowPointer, colIndex, &state, &work, &disc, &low, &tarjanStack, &onStack, &outCompId)
            }
        }
        state[3] as usize
    }
}

/// Top-level C-ABI bootstrap entry point for `al` iterative Tarjan SCC (`bootstrap/graph/scc.al`).
pub fun graphTarjanScc(
    nodeCount2: usize,
    _ rowPointer: Span<u32>,
    _ colIndex: Span<u32>,
    work: inout Span<u32>,
    disc: inout Span<u32>,
    low: inout Span<u32>,
    tarjanStack: inout Span<u32>,
    onStack: inout Span<u8>,
    outCompId: inout Span<u32>
) -> usize
spec {
    effects no_alloc, no_recursion
    requires nodeCount2 <= 1_000_000_000
} {
    SelfHostGraph.tarjanScc(nodeCount2: nodeCount2, rowPointer, colIndex, &work, &disc, &low, &tarjanStack, &onStack, &outCompId)
}

/// Top-level C-ABI bootstrap entry point: deterministic Kahn topological sort & DAG cycle certification.
pub fun graphKahnSort(
    nodeCount2: usize,
    _ rowPointer: Span<u32>,
    _ colIndex: Span<u32>,
    indeg: inout Span<u32>,
    visited: inout Span<u8>,
    outputOrder: inout Span<u32>
) -> usize
spec {
    effects no_alloc, no_recursion
    requires nodeCount2 <= 1_000_000_000
    ensures result <= nodeCount2 && result <= outputOrder.count
} {
    SelfHostGraph.kahnTopoSort(
        nodeCount2: nodeCount2,
        rowPointer,
        colIndex,
        &indeg,
        &visited,
        &outputOrder
    )
}

test "Tarjan SCC collapses mutual cycles and Kahn sort certifies DAG vs cyclic graphs" {
    // Graph: 0 -> 1 -> 0 (cycle), 1 -> 2 (sink)
    var rp: Span<u32> = [0, 1, 3, 3]
    var ci: Span<u32> = [1, 0, 2]
    var work = Span<u32>(stack: 8)
    var disc = Span<u32>(stack: 4)
    var low = Span<u32>(stack: 4)
    var stk = Span<u32>(stack: 4)
    var onS = Span<u8>(stack: 4)
    var cid = Span<u32>(stack: 4)
    let comps: usize = graphTarjanScc(nodeCount2: 3, rp, ci, &work, &disc, &low, &stk, &onS, &cid)
    expect(comps == 2 && cid[0] == cid[1] && cid[0] != cid[2])
    var indeg = Span<u32>(stack: 4)
    var vis = Span<u8>(stack: 4)
    var ord = Span<u32>(stack: 4)
    let kCyc: usize = graphKahnSort(nodeCount2: 3, rp, ci, &indeg, &vis, &ord)
    expect(kCyc < 3)
    var dagRp: Span<u32> = [0, 1, 2, 2]
    var dagCi: Span<u32> = [1, 2]
    let kDag: usize = graphKahnSort(nodeCount2: 3, dagRp, dagCi, &indeg, &vis, &ord)
    expect(kDag == 3 && ord[0] == 0 && ord[1] == 1 && ord[2] == 2)
}
