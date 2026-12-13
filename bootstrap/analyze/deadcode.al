/// Pure-`al` `deadwood` engine: leveled CSR reachability & dead-cluster root grouping (`proven`).
///
/// Operates directly on flat CSR declaration/reference graphs (`row_ptr`, `col_idx`), powering
/// both `al deadcode` (via `CAlBootstrap`) and self-hosted `al3`:
/// - `leveled_reach`: exact two-level BFS (`status`: `0 = dead`, `1 = test-only`, `2 = live-prod`)
/// - `dead_group_roots`: exact `deadwood` `DeadCodeGroups` — collapses transitively-dead chains
///   and isolated dead cycles onto their single outermost dead root so each cluster reports ONCE!
proven mod al.bootstrap.analyze.deadcode

/// Zero-allocation CSR declaration reachability & dead-code group clustering (`proven`, `no_alloc`, `no_recursion`).
pub struct DeadCodeKernel {
    pub fun none() -> u32 spec { ensures result == 0xFFFF_FFFF } { 0xFFFF_FFFF }

    private fun expand_bfs(
        u: usize, n: usize, _ row_ptr: Span<u32>, _ col_idx: Span<u32>, level: u8,
        tail_in: usize, mut queue: Span<u32>, mut status: Span<u8>
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires u < n && n <= 65_536 && n + 1 <= row_ptr.count && n <= queue.count && n <= status.count && tail_in <= n
        ensures  result <= n
    } {
        var tail: usize = tail_in
        let lo: usize = row_ptr[u] as usize
        let hi: usize = row_ptr[u + 1] as usize
        if lo > hi || hi > col_idx.count { return tail }
        for e in lo..hi invariant tail <= n {
            let v: usize = col_idx[e] as usize
            if v < n && status[v] < level && tail < n {
                status[v] = level
                queue[tail] = v as u32
                tail = tail + 1
            }
        }
        tail
    }

    private fun bfs_mark(
        n: usize,
        _ row_ptr: Span<u32>,
        _ col_idx: Span<u32>,
        _ root_flags: Span<u8>,
        mask: u8,
        level: u8,
        mut queue: Span<u32>,
        mut status: Span<u8>
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires n <= 65_536 && n + 1 <= row_ptr.count && n <= root_flags.count && n <= queue.count && n <= status.count
    } {
        var tail: usize = 0
        for i in 0..n invariant tail <= n {
            if (root_flags[i] & mask) != 0 && status[i] < level && tail < n {
                status[i] = level
                queue[tail] = i as u32
                tail = tail + 1
            }
        }
        var head: usize = 0
        for _ in 0..n invariant tail <= n {
            if head >= tail { break }
            let u: usize = queue[head] as usize
            head = head + 1
            if u < n {
                tail = DeadCodeKernel.expand_bfs(u: u, n: n, row_ptr, col_idx, level: level, tail_in: tail, mut queue, mut status)
            }
        }
        tail
    }

    /// Computes two-level reachability over CSR graph `0..n`:
    /// `root_flags[v]`: `bit 0` = production root (`pub`/API/`main`/`native`/`seam`), `bit 1` = test root.
    /// Writes `status[v]`: `2 = live in production`, `1 = reachable only from tests`, `0 = dead`.
    /// Returns count of completely dead nodes (`status == 0`).
    pub fun leveled_reach(
        n: usize,
        _ row_ptr: Span<u32>,
        _ col_idx: Span<u32>,
        _ root_flags: Span<u8>,
        mut queue: Span<u32>,
        mut status: Span<u8>
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires n <= 65_536 && n + 1 <= row_ptr.count && n <= root_flags.count && n <= queue.count && n <= status.count
        ensures  result <= n
    } {
        for i in 0..n { status[i] = 0 }
        let _p: usize = DeadCodeKernel.bfs_mark(n: n, row_ptr, col_idx, root_flags, mask: 1, level: 2, mut queue, mut status)
        let _t: usize = DeadCodeKernel.bfs_mark(n: n, row_ptr, col_idx, root_flags, mask: 2, level: 1, mut queue, mut status)
        var dead_cnt: usize = 0
        for i in 0..n invariant dead_cnt <= i {
            if status[i] == 0 { dead_cnt = dead_cnt + 1 }
        }
        dead_cnt
    }

    /// Runs BFS inside the `status == target_status` subgraph starting at `seed`, tagging every
    /// unassigned reachable dead node with `group_root[v] = seed`.
    private fun assign_cluster(
        n: usize,
        seed: usize,
        _ row_ptr: Span<u32>,
        _ col_idx: Span<u32>,
        _ status: Span<u8>,
        target_status: u8,
        mut queue: Span<u32>,
        mut group_root: Span<u32>
    )
    spec {
        effects no_alloc, no_recursion
        requires seed < n && n <= 65_536 && n + 1 <= row_ptr.count && n <= status.count && n <= queue.count && n <= group_root.count
    } {
        let nil: u32 = DeadCodeKernel.none()
        group_root[seed] = seed as u32
        queue[0] = seed as u32
        var head: usize = 0
        var tail: usize = 1
        for _ in 0..n invariant tail <= n {
            if head >= tail || head >= n { break }
            let u: usize = queue[head] as usize
            head = head + 1
            if u >= n { continue }
            let lo: usize = row_ptr[u] as usize
            let hi: usize = row_ptr[u + 1] as usize
            if lo > hi || hi > col_idx.count { continue }
            for e in lo..hi invariant tail <= n {
                let v: usize = col_idx[e] as usize
                if v < n && status[v] == target_status && group_root[v] == nil && tail < n {
                    group_root[v] = seed as u32
                    queue[tail] = v as u32
                    tail = tail + 1
                }
            }
        }
    }

    private fun compute_subgraph_indeg(
        n: usize, _ row_ptr: Span<u32>, _ col_idx: Span<u32>, _ status: Span<u8>, target_status: u8, mut in_deg: Span<u32>
    )
    spec {
        effects no_alloc, no_recursion
        requires n <= 65_536 && n + 1 <= row_ptr.count && n <= status.count && n <= in_deg.count
    } {
        for i in 0..n { in_deg[i] = 0 }
        for u in 0..n {
            if status[u] != target_status { continue }
            let lo: usize = row_ptr[u] as usize
            let hi: usize = row_ptr[u + 1] as usize
            if lo > hi || hi > col_idx.count { continue }
            for e in lo..hi {
                let v: usize = col_idx[e] as usize
                if v < n && v != u && status[v] == target_status { in_deg[v] = in_deg[v] +% 1 }
            }
        }
    }

    /// Groups all nodes with `status[v] == target_status` onto their outermost dead root (`DeadCodeGroups`).
    pub fun dead_group_roots(
        n: usize,
        _ row_ptr: Span<u32>,
        _ col_idx: Span<u32>,
        _ status: Span<u8>,
        target_status: u8,
        mut in_deg: Span<u32>,
        mut queue: Span<u32>,
        mut group_root: Span<u32>
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires n <= 65_536 && n + 1 <= row_ptr.count && n <= status.count
        requires n <= in_deg.count && n <= queue.count && n <= group_root.count
        ensures  result <= n
    } {
        let nil: u32 = DeadCodeKernel.none()
        for i in 0..n { group_root[i] = nil }
        DeadCodeKernel.compute_subgraph_indeg(n: n, row_ptr, col_idx, status, target_status: target_status, mut in_deg)
        var roots: usize = 0
        for i in 0..n invariant roots <= n {
            if status[i] == target_status && in_deg[i] == 0 && group_root[i] == nil && roots < n {
                DeadCodeKernel.assign_cluster(n: n, seed: i, row_ptr, col_idx, status, target_status: target_status, mut queue, mut group_root)
                roots = roots + 1
            }
        }
        for i in 0..n invariant roots <= n {
            if status[i] == target_status && group_root[i] == nil && roots < n {
                DeadCodeKernel.assign_cluster(n: n, seed: i, row_ptr, col_idx, status, target_status: target_status, mut queue, mut group_root)
                roots = roots + 1
            }
        }
        roots
    }
}

/// C-ABI entry point: two-level CSR reachability (`0=dead`, `1=test-only`, `2=live-prod`).
pub fun al_dead_leveled_reach(
    n: usize,
    _ row_ptr: Span<u32>,
    _ col_idx: Span<u32>,
    _ root_flags: Span<u8>,
    mut queue: Span<u32>,
    mut status: Span<u8>
) -> usize
spec {
    effects no_alloc, no_recursion
    requires n <= 65_536 && n + 1 <= row_ptr.count && n <= root_flags.count && n <= queue.count && n <= status.count
} {
    DeadCodeKernel.leveled_reach(n: n, row_ptr, col_idx, root_flags, mut queue, mut status)
}

/// C-ABI entry point: collapses dead chains & cycles onto outermost dead roots (`DeadCodeGroups`).
pub fun al_dead_group_roots(
    n: usize,
    _ row_ptr: Span<u32>,
    _ col_idx: Span<u32>,
    _ status: Span<u8>,
    target_status: u8,
    mut in_deg: Span<u32>,
    mut queue: Span<u32>,
    mut group_root: Span<u32>
) -> usize
spec {
    effects no_alloc, no_recursion
    requires n <= 65_536 && n + 1 <= row_ptr.count && n <= status.count
    requires n <= in_deg.count && n <= queue.count && n <= group_root.count
} {
    DeadCodeKernel.dead_group_roots(n: n, row_ptr, col_idx, status, target_status: target_status, mut in_deg, mut queue, mut group_root)
}

test "DeadCodeKernel computes leveled reachability and collapses dead chains & cycles onto 1 root each" {
    // 6 nodes: 0(prod root)->1, 2(dead root)->3(dead leaf), 4<->5 (isolated dead cycle)
    var row_ptr: Span<u32> = [0, 1, 1, 2, 2, 3, 4]
    var col_idx: Span<u32> = [1, 3, 5, 4]
    var rflags: Span<u8> = [1, 0, 0, 0, 0, 0]
    var q: Span<u32> = StackBuf.alloc_u32(6)
    var st: Span<u8> = StackBuf.alloc(6)
    let dead_n: usize = al_dead_leveled_reach(n: 6, row_ptr, col_idx, rflags, mut q, mut st)
    var indeg: Span<u32> = StackBuf.alloc_u32(6)
    var groot: Span<u32> = StackBuf.alloc_u32(6)
    let root_n: usize = al_dead_group_roots(n: 6, row_ptr, col_idx, st, target_status: 0, mut indeg, mut q, mut groot)
    dead_n == 4 && st[0] == 2 && st[1] == 2 && root_n == 2
        && groot[2] == 2 && groot[3] == 2 && groot[4] == 4 && groot[5] == 4
}
