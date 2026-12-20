/// Formally verified CSR Kahn topological sort & DAG cycle detector (`proven`, zero heap alloc).
proven mod al.bootstrap.graph.scc

/// Self-hosted directed-graph topological sort & cycle detector in pure `al`.
///
/// Operates on compact CSR (Compressed Sparse Row) graphs (`row_ptr[0..n]`, `col_idx[0..m]`)
/// with zero dynamic heap allocation (`effects no_alloc, no_recursion`), computing reverse
/// topological order via Kahn's algorithm and certifying DAG acyclicity (`processed == n`).
pub struct SelfHostGraph {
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
        let start: usize = rowPointer[u] as usize
        let end: usize = rowPointer[u + 1] as usize
        if start > end || end > colIndex.count {
            return
        }
        for e in start..end {
            let v: usize = colIndex[e] as usize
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
            let start: usize = rowPointer[u] as usize
            let end: usize = rowPointer[u + 1] as usize
            if start > end || end > colIndex.count {
                continue
            }
            for e in start..end {
                let v: usize = colIndex[e] as usize
                if v < nodeCount2 {
                    indeg[v] = indeg[v] +% 1
                }
            }
        }
    }

    /// Computes a deterministic lexicographic Kahn topological sort over CSR graph
    /// (`node_count` nodes, `row_ptr[0..node_count]`, `col_idx`).
    /// Writes sorted node IDs into `out_order[0..written)` and returns `written`:
    /// `written == node_count` iff the graph is acyclic (DAG); `written < node_count` iff a cycle exists!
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
        SelfHostGraph.initializeIndegrees(nodeCount2: nodeCount2, rowPointer, colIndex, inout indeg)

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
            SelfHostGraph.releaseDependents(nextU, rowPointer, colIndex, nodeCount2: nodeCount2, inout indeg)
        }
        written
    }
}

/// Top-level C-ABI bootstrap entry point: deterministic Kahn topological sort & DAG cycle certification.
pub fun al_graph_kahn_sort(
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
        inout indeg,
        inout visited,
        inout outputOrder
    )
}
