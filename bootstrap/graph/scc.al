mod al.bootstrap.graph.scc

/// Self-hosted directed-graph topological sort & cycle detector in pure `al`.
///
/// Operates on compact CSR (Compressed Sparse Row) graphs (`row_ptr[0..n]`, `col_idx[0..m]`)
/// with zero dynamic heap allocation (`effects no_alloc, no_recursion`), computing reverse
/// topological order via Kahn's algorithm and certifying DAG acyclicity (`processed == n`).
pub struct SelfHostGraph {
    /// Returns `true` when Kahn's topological sort visited every node (proving the graph is a DAG).
    pub fun is_dag(visited: usize, node_count: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        ensures result == (visited == node_count)
    } {
        visited == node_count
    }

    private fun pop_zero_indegree(
        _ indeg: Span<u32>,
        _ visited: Span<u8>,
        node_count: usize
    ) -> usize {
        for u in 0..node_count {
            if u < indeg.count && u < visited.count && visited[u] == 0 && indeg[u] == 0 {
                return u
            }
        }
        node_count
    }

    private fun release_dependents(
        _ u: usize,
        _ row_ptr: Span<u32>,
        _ col_idx: Span<u32>,
        node_count: usize,
        mut indeg: Span<u32>
    ) {
        if u + 1 >= row_ptr.count { return }
        let start: usize = row_ptr[u] as usize
        let end: usize = row_ptr[u + 1] as usize
        if start > end || end > col_idx.count { return }
        for e in start..end {
            let v: usize = col_idx[e] as usize
            if v < node_count && v < indeg.count && indeg[v] > 0 {
                indeg[v] = indeg[v] - 1
            }
        }
    }

    private fun init_indegrees(
        node_count: usize,
        _ row_ptr: Span<u32>,
        _ col_idx: Span<u32>,
        mut indeg: Span<u32>
    ) {
        for u in 0..node_count {
            if u + 1 >= row_ptr.count { continue }
            let start: usize = row_ptr[u] as usize
            let end: usize = row_ptr[u + 1] as usize
            if start > end || end > col_idx.count { continue }
            for e in start..end {
                let v: usize = col_idx[e] as usize
                if v < node_count { indeg[v] = indeg[v] +% 1 }
            }
        }
    }

    /// Computes a deterministic lexicographic Kahn topological sort over CSR graph
    /// (`node_count` nodes, `row_ptr[0..node_count]`, `col_idx`).
    /// Writes sorted node IDs into `out_order[0..written)` and returns `written`:
    /// `written == node_count` iff the graph is acyclic (DAG); `written < node_count` iff a cycle exists!
    pub fun kahn_topo_sort(
        node_count: usize,
        _ row_ptr: Span<u32>,
        _ col_idx: Span<u32>,
        mut indeg: Span<u32>,
        mut visited: Span<u8>,
        mut out_order: Span<u32>
    ) -> usize {
        if node_count > indeg.count || node_count > visited.count || node_count > out_order.count { return 0 }
        for i in 0..node_count { indeg[i] = 0; visited[i] = 0 }
        SelfHostGraph.init_indegrees(node_count: node_count, row_ptr, col_idx, mut indeg)

        var written: usize = 0
        for _step in 0..node_count {
            let next_u: usize = SelfHostGraph.pop_zero_indegree(indeg, visited, node_count: node_count)
            if next_u >= node_count { return written }
            visited[next_u] = 1
            out_order[written] = next_u as u32
            written += 1
            SelfHostGraph.release_dependents(next_u, row_ptr, col_idx, node_count: node_count, mut indeg)
        }
        written
    }
}

/// Top-level C-ABI bootstrap entry point: deterministic Kahn topological sort & DAG cycle certification.
pub fun al_graph_kahn_sort(
    node_count: usize,
    _ row_ptr: Span<u32>,
    _ col_idx: Span<u32>,
    mut indeg: Span<u32>,
    mut visited: Span<u8>,
    mut out_order: Span<u32>
) -> usize {
    SelfHostGraph.kahn_topo_sort(
        node_count: node_count,
        row_ptr,
        col_idx,
        mut indeg,
        mut visited,
        mut out_order
    )
}
