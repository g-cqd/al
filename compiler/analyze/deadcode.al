/// `al` `deadwood` engine: leveled CSR reachability & dead-cluster root grouping (`proven`).
///
/// Operates directly on flat CSR declaration/reference graphs (`row_ptr`, `col_idx`), powering
/// both `al deadcode` (via `CAlBootstrap`) and self-hosted `al3`:
/// - `leveled_reach`: exact two-level BFS (`status`: `0 = dead`, `1 = test-only`, `2 = live-prod`)
/// - `dead_group_roots`: exact `deadwood` `DeadCodeGroups` — collapses transitively-dead chains
///   and isolated dead cycles onto their single outermost dead root so each cluster reports ONCE.
proven mod al.compiler.analyze.deadcode

/// Zero-allocation CSR declaration reachability & dead-code group clustering (`proven`, `no_alloc`, `no_recursion`).
pub struct DeadCodeKernel {
    pub static fun none() -> u32 spec { ensures result == 0xFFFF_FFFF } { 0xFFFF_FFFF }
    /// Maximum declaration-graph nodes supported by `DeadCodeKernel` (`262,144`, 4× raised).
    pub static fun maxNodes() -> usize spec { effects no_alloc, no_recursion; ensures result == 262_144 } { 262_144 }

    /// Computes 1-based line number of `byteOffset` within `src` (`no_alloc`, `no_recursion`).
    pub static fun lineOfOffset(_ src: Span<u8>, byteOffset: usize) -> u32
    spec { effects no_alloc, no_recursion } {
        let lim: usize = byteOffset <= src.count ? byteOffset : src.count
        var line: u32 = 1
        for i in 0..lim {
            if src[i] == '\n' && line < 0xFFFF_FFFF { line = line + 1 }
        }
        line
    }

    /// Scans balanced `{ ... }` starting at `startTok` (`kind == 33`) and returns the token index past the matching `}`.
    pub static fun bodyTokenEnd(_ tokens: Span<u64>, startTok: usize) -> usize
    spec { effects no_alloc, no_recursion; requires startTok <= tokens.count; ensures result >= startTok && result <= tokens.count } {
        if startTok >= tokens.count || (((tokens[startTok] >> 56) & 0xFF) as u8) != 33 { return startTok }
        var depth: u32 = 0
        var i: usize = startTok
        while i < tokens.count invariant i >= startTok && i <= tokens.count limit tokens.count -% startTok +% 1 {
            let k = ((tokens[i] >> 56) & 0xFF) as u8
            if k == 33 { depth +%= 1 }
            else if k == 34 {
                depth -%= 1
                if depth == 0 { return i +% 1 }
            }
            i +%= 1
        }
        tokens.count
    }

    /// Returns `true` when path `pathPool[pathOff..)` lives in `examples/` or `fixtures/` (whole-program `--islands` entry root).
    pub static fun isEntryPath(_ pathPool: Span<u8>, pathOff: usize) -> bool
    spec { effects no_alloc, no_recursion } {
        let ex: Span<u8> = b"examples/"
        let fx: Span<u8> = b"fixtures/"
        var len: usize = 0
        while pathOff +% len < pathPool.count && pathPool[pathOff +% len] != 0 && len < 1024 limit 1024 { len +%= 1 }
        if len < 9 { return false }
        for s in 0..(len -% 8) {
            let atBoundary: bool = s == 0 || pathPool[pathOff +% s -% 1] == '/'
            if !atBoundary { continue }
            var okE = true
            var okF = true
            for k in 0..9 {
                let b: u8 = pathPool[pathOff +% s +% k]
                if b != ex[k] { okE = false }
                if b != fx[k] { okF = false }
            }
            if okE || okF { return true }
        }
        false
    }

    /// Inserts declaration node `nodeId` into chained hash bucket `(nameHash & mask)` (`hashHead` initialized to `none()`).
    pub static fun hashBucketInsert(hashHead: inout Span<u32>, hashNext: inout Span<u32>, nodeId: usize, nameHash: u64, mask: usize)
    spec { effects no_alloc, no_recursion; requires nodeId < hashNext.count && mask < hashHead.count } {
        let b: usize = (nameHash as usize) & mask
        hashNext[nodeId] = hashHead[b]
        hashHead[b] = nodeId as u32
    }

    private static fun expandBreadthFirst(
        u: usize, n: usize, _ rowOffsets: Span<u32>, _ columnIndices: Span<u32>, level: u8,
        tailInput: usize, queue: inout Span<u32>, status: inout Span<u8>
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires u < n && n <= 262_144 && n + 1 <= rowOffsets.count && n <= queue.count && n <= status.count && tailInput <= n
        ensures result <= n
    } {
        var tail: usize = tailInput
        let lo = rowOffsets[u] as usize
        let hi = rowOffsets[u + 1] as usize
        if lo > hi || hi > columnIndices.count {
            return tail
        }
        for e in lo..hi invariant tail <= n {
            let v = columnIndices[e] as usize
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
        requires n <= 262_144 && n + 1 <= rowOffsets.count && n <= rootFlags.count && n <= queue.count && n <= status.count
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
            let u = queue[head] as usize
            head = head + 1
            if u < n {
                tail = DeadCodeKernel.expandBreadthFirst(u: u, n: n, rowOffsets, columnIndices, level: level, tailInput: tail, &queue, &status)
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
        requires n <= 262_144 && n + 1 <= rowOffsets.count && n <= rootFlags.count && n <= queue.count && n <= status.count
        ensures result <= n
    } {
        for i in 0..n {
            status[i] = 0
        }
        let _p: usize = DeadCodeKernel.breadthFirstMark(n: n, rowOffsets, columnIndices, rootFlags, mask: 1, level: 2, &queue, &status)
        let _t: usize = DeadCodeKernel.breadthFirstMark(n: n, rowOffsets, columnIndices, rootFlags, mask: 2, level: 1, &queue, &status)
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
        requires seed < n && n <= 262_144 && n + 1 <= rowOffsets.count && n <= status.count && n <= queue.count && n <= groupRoots.count
    } {
        let noneId: u32 = DeadCodeKernel.none()
        groupRoots[seed] = seed as u32
        queue[0] = seed as u32
        var head: usize = 0
        var tail: usize = 1
        for _ in 0..n invariant tail <= n {
            if head >= tail || head >= n {
                break
            }
            let u = queue[head] as usize
            head = head + 1
            if u >= n {
                continue
            }
            let lo = rowOffsets[u] as usize
            let hi = rowOffsets[u + 1] as usize
            if lo > hi || hi > columnIndices.count {
                continue
            }
            for e in lo..hi invariant tail <= n {
                let v = columnIndices[e] as usize
                if v < n && status[v] == targetStatus && groupRoots[v] == noneId && tail < n {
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
        requires n <= 262_144 && n + 1 <= rowOffsets.count && n <= status.count && n <= inDegree.count
    } {
        for i in 0..n {
            inDegree[i] = 0
        }
        for u in 0..n {
            if status[u] != targetStatus {
                continue
            }
            let lo = rowOffsets[u] as usize
            let hi = rowOffsets[u + 1] as usize
            if lo > hi || hi > columnIndices.count {
                continue
            }
            for e in lo..hi {
                let v = columnIndices[e] as usize
                if v < n && v != u && status[v] == targetStatus {
                    inDegree[v] +%= 1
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
        requires n <= 262_144 && n + 1 <= rowOffsets.count && n <= status.count
        requires n <= inDegree.count && n <= queue.count && n <= groupRoots.count
        ensures result <= n
    } {
        let noneId: u32 = DeadCodeKernel.none()
        for i in 0..n {
            groupRoots[i] = noneId
        }
        DeadCodeKernel.computeSubgraphInDegree(n: n, rowOffsets, columnIndices, status, targetStatus: targetStatus, &inDegree)
        var roots: usize = 0
        for i in 0..n invariant roots <= n {
            if status[i] == targetStatus && inDegree[i] == 0 && groupRoots[i] == noneId && roots < n {
                DeadCodeKernel.assignCluster(n: n, seed: i, rowOffsets, columnIndices, status, targetStatus: targetStatus, &queue, &groupRoots)
                roots = roots + 1
            }
        }
        for i in 0..n invariant roots <= n {
            if status[i] == targetStatus && groupRoots[i] == noneId && roots < n {
                DeadCodeKernel.assignCluster(n: n, seed: i, rowOffsets, columnIndices, status, targetStatus: targetStatus, &queue, &groupRoots)
                roots = roots + 1
            }
        }
        roots
    }
}

/// C-ABI entry point: two-level CSR reachability (`0=dead`, `1=test-only`, `2=live-prod`).
pub fun deadLeveledReach(
    n: usize,
    _ rowOffsets: Span<u32>,
    _ columnIndices: Span<u32>,
    _ rootFlags: Span<u8>,
    queue: inout Span<u32>,
    status: inout Span<u8>
) -> usize
spec {
    effects no_alloc, no_recursion
    requires n <= 262_144 && n + 1 <= rowOffsets.count && n <= rootFlags.count && n <= queue.count && n <= status.count
} {
    DeadCodeKernel.leveledReachability(n: n, rowOffsets, columnIndices, rootFlags, &queue, &status)
}

/// C-ABI entry point: collapses dead chains & cycles onto outermost dead roots (`DeadCodeGroups`).
pub fun deadGroupRoots(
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
    requires n <= 262_144 && n + 1 <= rowOffsets.count && n <= status.count
    requires n <= inDegree.count && n <= queue.count && n <= groupRoots.count
} {
    DeadCodeKernel.deadGroupRoots(n: n, rowOffsets, columnIndices, status, targetStatus: targetStatus, &inDegree, &queue, &groupRoots)
}

test "DeadCodeKernel computes leveled reachability and collapses dead chains & cycles onto 1 root each" {
    // 6 nodes: 0(prod root)->1, 2(dead root)->3(dead leaf), 4<->5 (isolated dead cycle)
    var rowOffsets: Span<u32> = [0, 1, 1, 2, 2, 3, 4]
    var columnIndices: Span<u32> = [1, 3, 5, 4]
    var rflags: Span<u8> = [1, 0, 0, 0, 0, 0]
    var q = Span<u32>(stack: 6)
    var st = Span<u8>(stack: 6)
    let deadCount: usize = deadLeveledReach(n: 6, rowOffsets, columnIndices, rflags, &q, &st)
    var indeg = Span<u32>(stack: 6)
    var groot = Span<u32>(stack: 6)
    let rootCount: usize = deadGroupRoots(n: 6, rowOffsets, columnIndices, st, targetStatus: 0, &indeg, &q, &groot)
    expect(deadCount == 4)
    expect(st[0] == 2)
    expect(st[1] == 2)
    expect(rootCount == 2)
    expect(groot[2] == 2)
    expect(groot[3] == 2)
    expect(groot[4] == 4)
    expect(groot[5] == 4)
}
