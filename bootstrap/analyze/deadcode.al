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
    pub static fun none() -> u32 spec { ensures result == 0xFFFF_FFFF } { 0xFFFF_FFFF }

    private static fun expandBreadthFirst(
        u: usize, n: usize, _ rowOffsets: Span<u32>, _ columnIndices: Span<u32>, level: u8,
        tailInput: usize, queue: inout Span<u32>, status: inout Span<u8>
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires u < n && n <= 65_536 && n + 1 <= rowOffsets.count && n <= queue.count && n <= status.count && tailInput <= n
        ensures result <= n
    } {
        var tail: usize = tailInput
        let lo: usize = rowOffsets[u] as usize
        let hi: usize = rowOffsets[u + 1] as usize
        if lo > hi || hi > columnIndices.count {
            return tail
        }
        for e in lo..hi invariant tail <= n {
            let v: usize = columnIndices[e] as usize
            if v < n && status[v] < level && tail < n {
                status[v] = level
                queue[tail] = v as u32
                tail = tail + 1
            }
        }
        tail
    }

    private static fun breadthFirstMark(
        n: usize,
        _ rowOffsets: Span<u32>,
        _ columnIndices: Span<u32>,
        _ rootFlags: Span<u8>,
        mask: u8,
        level: u8,
        queue: inout Span<u32>,
        status: inout Span<u8>
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires n <= 65_536 && n + 1 <= rowOffsets.count && n <= rootFlags.count && n <= queue.count && n <= status.count
    } {
        var tail: usize = 0
        for i in 0..n invariant tail <= n {
            if (rootFlags[i] & mask) != 0 && status[i] < level && tail < n {
                status[i] = level
                queue[tail] = i as u32
                tail = tail + 1
            }
        }
        var head: usize = 0
        for _ in 0..n invariant tail <= n {
            if head >= tail {
                break
            }
            let u: usize = queue[head] as usize
            head = head + 1
            if u < n {
                tail = DeadCodeKernel.expandBreadthFirst(u: u, n: n, rowOffsets, columnIndices, level: level, tailInput: tail, inout queue, inout status)
            }
        }
        tail
    }

    /// Computes two-level reachability over CSR graph `0..n`:
    /// `root_flags[v]`: `bit 0` = production root (`pub`/API/`main`/`native`/`seam`), `bit 1` = test root.
    /// Writes `status[v]`: `2 = live in production`, `1 = reachable only from tests`, `0 = dead`.
    /// Returns count of completely dead nodes (`status == 0`).
    pub static fun leveledReachability(
        n: usize,
        _ rowOffsets: Span<u32>,
        _ columnIndices: Span<u32>,
        _ rootFlags: Span<u8>,
        queue: inout Span<u32>,
        status: inout Span<u8>
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires n <= 65_536 && n + 1 <= rowOffsets.count && n <= rootFlags.count && n <= queue.count && n <= status.count
        ensures result <= n
    } {
        for i in 0..n {
            status[i] = 0
        }
        let _p: usize = DeadCodeKernel.breadthFirstMark(n: n, rowOffsets, columnIndices, rootFlags, mask: 1, level: 2, inout queue, inout status)
        let _t: usize = DeadCodeKernel.breadthFirstMark(n: n, rowOffsets, columnIndices, rootFlags, mask: 2, level: 1, inout queue, inout status)
        var deadCount: usize = 0
        for i in 0..n invariant deadCount <= i {
            if status[i] == 0 {
                deadCount = deadCount + 1
            }
        }
        deadCount
    }

    /// Runs BFS inside the `status == target_status` subgraph starting at `seed`, tagging every
    /// unassigned reachable dead node with `group_root[v] = seed`.
    private static fun assignCluster(
        n: usize,
        seed: usize,
        _ rowOffsets: Span<u32>,
        _ columnIndices: Span<u32>,
        _ status: Span<u8>,
        targetStatus: u8,
        queue: inout Span<u32>,
        groupRoots: inout Span<u32>
    )
    spec {
        effects no_alloc, no_recursion
        requires seed < n && n <= 65_536 && n + 1 <= rowOffsets.count && n <= status.count && n <= queue.count && n <= groupRoots.count
    } {
        let nil: u32 = DeadCodeKernel.none()
        groupRoots[seed] = seed as u32
        queue[0] = seed as u32
        var head: usize = 0
        var tail: usize = 1
        for _ in 0..n invariant tail <= n {
            if head >= tail || head >= n {
                break
            }
            let u: usize = queue[head] as usize
            head = head + 1
            if u >= n {
                continue
            }
            let lo: usize = rowOffsets[u] as usize
            let hi: usize = rowOffsets[u + 1] as usize
            if lo > hi || hi > columnIndices.count {
                continue
            }
            for e in lo..hi invariant tail <= n {
                let v: usize = columnIndices[e] as usize
                if v < n && status[v] == targetStatus && groupRoots[v] == nil && tail < n {
                    groupRoots[v] = seed as u32
                    queue[tail] = v as u32
                    tail = tail + 1
                }
            }
        }
    }

    private static fun computeSubgraphInDegree(
        n: usize, _ rowOffsets: Span<u32>, _ columnIndices: Span<u32>, _ status: Span<u8>, targetStatus: u8, inDegree: inout Span<u32>
    )
    spec {
        effects no_alloc, no_recursion
        requires n <= 65_536 && n + 1 <= rowOffsets.count && n <= status.count && n <= inDegree.count
    } {
        for i in 0..n {
            inDegree[i] = 0
        }
        for u in 0..n {
            if status[u] != targetStatus {
                continue
            }
            let lo: usize = rowOffsets[u] as usize
            let hi: usize = rowOffsets[u + 1] as usize
            if lo > hi || hi > columnIndices.count {
                continue
            }
            for e in lo..hi {
                let v: usize = columnIndices[e] as usize
                if v < n && v != u && status[v] == targetStatus {
                    inDegree[v] = inDegree[v] +% 1
                }
            }
        }
    }

    /// Groups all nodes with `status[v] == target_status` onto their outermost dead root (`DeadCodeGroups`).
    pub static fun deadGroupRoots(
        n: usize,
        _ rowOffsets: Span<u32>,
        _ columnIndices: Span<u32>,
        _ status: Span<u8>,
        targetStatus: u8,
        inDegree: inout Span<u32>,
        queue: inout Span<u32>,
        groupRoots: inout Span<u32>
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires n <= 65_536 && n + 1 <= rowOffsets.count && n <= status.count
        requires n <= inDegree.count && n <= queue.count && n <= groupRoots.count
        ensures result <= n
    } {
        let nil: u32 = DeadCodeKernel.none()
        for i in 0..n {
            groupRoots[i] = nil
        }
        DeadCodeKernel.computeSubgraphInDegree(n: n, rowOffsets, columnIndices, status, targetStatus: targetStatus, inout inDegree)
        var roots: usize = 0
        for i in 0..n invariant roots <= n {
            if status[i] == targetStatus && inDegree[i] == 0 && groupRoots[i] == nil && roots < n {
                DeadCodeKernel.assignCluster(n: n, seed: i, rowOffsets, columnIndices, status, targetStatus: targetStatus, inout queue, inout groupRoots)
                roots = roots + 1
            }
        }
        for i in 0..n invariant roots <= n {
            if status[i] == targetStatus && groupRoots[i] == nil && roots < n {
                DeadCodeKernel.assignCluster(n: n, seed: i, rowOffsets, columnIndices, status, targetStatus: targetStatus, inout queue, inout groupRoots)
                roots = roots + 1
            }
        }
        roots
    }
}

/// C-ABI entry point: two-level CSR reachability (`0=dead`, `1=test-only`, `2=live-prod`).
pub fun al_dead_leveled_reach(
    n: usize,
    _ rowOffsets: Span<u32>,
    _ columnIndices: Span<u32>,
    _ rootFlags: Span<u8>,
    queue: inout Span<u32>,
    status: inout Span<u8>
) -> usize
spec {
    effects no_alloc, no_recursion
    requires n <= 65_536 && n + 1 <= rowOffsets.count && n <= rootFlags.count && n <= queue.count && n <= status.count
} {
    DeadCodeKernel.leveledReachability(n: n, rowOffsets, columnIndices, rootFlags, inout queue, inout status)
}

/// C-ABI entry point: collapses dead chains & cycles onto outermost dead roots (`DeadCodeGroups`).
pub fun al_dead_group_roots(
    n: usize,
    _ rowOffsets: Span<u32>,
    _ columnIndices: Span<u32>,
    _ status: Span<u8>,
    targetStatus: u8,
    inDegree: inout Span<u32>,
    queue: inout Span<u32>,
    groupRoots: inout Span<u32>
) -> usize
spec {
    effects no_alloc, no_recursion
    requires n <= 65_536 && n + 1 <= rowOffsets.count && n <= status.count
    requires n <= inDegree.count && n <= queue.count && n <= groupRoots.count
} {
    DeadCodeKernel.deadGroupRoots(n: n, rowOffsets, columnIndices, status, targetStatus: targetStatus, inout inDegree, inout queue, inout groupRoots)
}

test "DeadCodeKernel computes leveled reachability and collapses dead chains & cycles onto 1 root each" {
    // 6 nodes: 0(prod root)->1, 2(dead root)->3(dead leaf), 4<->5 (isolated dead cycle)
    var rowOffsets: Span<u32> = [0, 1, 1, 2, 2, 3, 4]
    var columnIndices: Span<u32> = [1, 3, 5, 4]
    var rflags: Span<u8> = [1, 0, 0, 0, 0, 0]
    var q: Span<u32> = Span<u32>(stack: 6)
    var st: Span<u8> = Span<u8>(stack: 6)
    let deadCount: usize = al_dead_leveled_reach(n: 6, rowOffsets, columnIndices, rflags, inout q, inout st)
    var indeg: Span<u32> = Span<u32>(stack: 6)
    var groot: Span<u32> = Span<u32>(stack: 6)
    let rootCount: usize = al_dead_group_roots(n: 6, rowOffsets, columnIndices, st, targetStatus: 0, inout indeg, inout q, inout groot)
    deadCount == 4 && st[0] == 2 && st[1] == 2 && rootCount == 2
        && groot[2] == 2 && groot[3] == 2 && groot[4] == 4 && groot[5] == 4
}
