/// `al.std.tools.dev_watch` — Zero-allocation `al dev` incremental file-change detector and
/// reverse-dependency transitive invalidation planner (`proven`, `no_alloc`, `no_recursion`).
/// Computes FNV-1a 64-bit content fingerprints (immune to filesystem mtime skew) and marks
/// the exact minimal dirty module closure across a package/module import DAG.
///
/// ```al
/// let edges: Span<u32> = [0, 1, 1, 2]
/// let oldH: Span<u64> = [1, 1, 1]
/// let newH: Span<u64> = [1, 1, 2]
/// var dirty = Span<u8>(stack: 4)
/// DevWatch.computeDirtyClosure(nodeCount: 3, edges, edgeCount: 2, oldH, newH, &dirty) == 3
/// ```
proven mod al.std.tools.dev_watch

/// Zero-allocation `al dev` incremental rebuild & invalidation engine (`proven`).
pub struct DevWatch: Sendable {
    /// Computes an FNV-1a 64-bit content fingerprint of `src[0..length)`.
    pub static fun fingerprint(_ src: Span<u8>, length: usize) -> u64
    spec {
        effects no_alloc, no_recursion
        requires length <= src.count && length <= 1_000_000
    } {
        var h: u64 = 14_695_981_039_346_656_037
        for i in 0..length {
            h = (h ^ (src[i] as u64)) *% 1_099_511_628_211
        }
        h
    }

    /// Runs one reverse-dependency propagation sweep over `edges[0..edgeCount*2]` (`importer -> imported`).
    /// Returns `true` iff at least one newly dirty module was marked.
    private static fun propagateOnce(
        nodeCount: usize,
        _ edges: Span<u32>,
        edgeCount: usize,
        dirty: inout Span<u8>
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        requires nodeCount <= dirty.count && nodeCount <= 256 && edgeCount <= 1024 && edgeCount *% 2 <= edges.count
    } {
        var changed: bool = false
        for e in 0..edgeCount {
            let importer = edges[e *% 2] as usize
            let imported = edges[e *% 2 +% 1] as usize
            if importer < nodeCount && imported < nodeCount && dirty[imported] != 0 && dirty[importer] == 0 {
                dirty[importer] = 1
                changed = true
            }
        }
        changed
    }

    /// Computes the exact minimal dirty module closure in `outDirty[0..nodeCount)` (`1` = rebuild, `0` = reuse cache).
    /// Directed edges `edges[e*2] -> edges[e*2+1]` mean `importer` depends on `imported`.
    /// Returns the total number of dirty modules requiring re-verification / re-compilation.
    pub static fun computeDirtyClosure(
        nodeCount: usize,
        _ edges: Span<u32>,
        edgeCount: usize,
        _ oldHashes: Span<u64>,
        _ newHashes: Span<u64>,
        outDirty: inout Span<u8>
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires nodeCount <= 256 && nodeCount <= oldHashes.count && nodeCount <= newHashes.count && nodeCount <= outDirty.count
        requires edgeCount <= 1024 && edgeCount *% 2 <= edges.count
        ensures result <= nodeCount
    } {
        for i in 0..nodeCount {
            outDirty[i] = oldHashes[i] != newHashes[i] ? 1 : 0
        }
        for _pass in 0..nodeCount {
            if !DevWatch.propagateOnce(nodeCount: nodeCount, edges, edgeCount: edgeCount, &outDirty) {
                break
            }
        }
        var count: usize = 0
        for i in 0..nodeCount invariant count <= i {
            if outDirty[i] != 0 {
                count +%= 1
            }
        }
        count
    }
}

suite "al.std.tools.dev_watch — al dev Fingerprint & Reverse-Import Invalidation Planner" {
    test "propagates minimal dirty closure across module DAG without touching unrelated branches" {
        // Module graph: 0 (app) -> 1 (http) -> 2 (core); 3 (cli) -> 4 (fmt) [unrelated branch]
        let edges: Span<u32> = [0, 1, 1, 2, 3, 4]
        let hA: u64 = DevWatch.fingerprint("mod a", length: 5)
        let hB: u64 = DevWatch.fingerprint("mod b", length: 5)
        let oldH: Span<u64> = [hA, hA, hA, hA, hA]
        let newH: Span<u64> = [hA, hA, hB, hA, hA]
        var dirty = Span<u8>(stack: 8)

        // Editing leaf module 2 (core) invalidates {2, 1, 0} only; modules 3 and 4 remain cached.
        let nDirty: usize = DevWatch.computeDirtyClosure(nodeCount: 5, edges, edgeCount: 3, oldH, newH, &dirty)
        expect(nDirty == 3 && dirty[0] == 1 && dirty[1] == 1 && dirty[2] == 1 && dirty[3] == 0 && dirty[4] == 0)

        // No edits -> 0 dirty modules (instant warm rebuild)
        let nClean: usize = DevWatch.computeDirtyClosure(nodeCount: 5, edges, edgeCount: 3, oldH, oldH, &dirty)
        expect(nClean == 0)
    }
}
