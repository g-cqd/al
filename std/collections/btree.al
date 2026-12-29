/// Apple Silicon 128 B Cache-Line B-Tree Ordered Map & Set (`BTreeMap`, `BTreeSet`).
///
/// Order `B = 8` (`MAX_KEYS = 15`, `15 × 8 B keys + 8 B header = 128 B` — exact 1 Apple M-series cache line
/// per key array) stored in flat arena-allocated arrays (zero per-node malloc fragmentation) with RAII cleanup.
///
/// ```al
/// var map = BTreeMap()
/// map.set(20, 200)
/// map.set(5, 50)
/// expect(map.minKeyOr(0) == 5 && map.getOr(20, fallback: 0) == 200)
/// map.release()
/// ```
proven mod al.std.collections.btree

use al.std.collections.array
use al.std.core.ops
use al.std.text.string
use al.std.text.text_stream

/// Linear flat-arena 128 B cache-line B-Tree ordered map (`u64 -> u64`, order `B = 8`, `MAX_KEYS = 15`).
pub linear struct BTreeMap: Releasable {
    // Per-node flat arena pools (stride 16 for keys/vals/children, stride 1 for count/isLeaf):
    // keys[node * 16 + i], vals[node * 16 + i], children[node * 16 + i] (0..=15)
    var nodeCounts: Array<u64>
    var nodeLeaf: Array<u64>
    var keys: Array<u64>
    var vals: Array<u64>
    var children: Array<u64>
    var rootNode: usize
    var entryCount: usize

    /// Creates an empty `BTreeMap` with zero heap allocation.
    pub init() {
        BTreeMap(
            nodeCounts: Array<u64>(),
            nodeLeaf: Array<u64>(),
            keys: Array<u64>(),
            vals: Array<u64>(),
            children: Array<u64>(),
            rootNode: 0xFFFF_FFFF_FFFF_FFFF,
            entryCount: 0
        )
    }

    private mutating fun allocNode(isLeaf: bool) -> usize {
        let id: usize = self.nodeCounts.count
        self.nodeCounts.append(0)
        self.nodeLeaf.append(isLeaf ? 1 : 0)
        for _i in 0..16 {
            self.keys.append(0)
            self.vals.append(0)
            self.children.append(0)
        }
        id
    }

    /// Number of key-value pairs stored in sorted key order.
    pub var count: usize { self.entryCount }

    /// `true` when the map is empty.
    pub var isEmpty: bool { self.entryCount == 0 }

    private fun findKeyInNode(_ node: usize, key: u64) -> usize {
        let cnt = self.nodeCounts.get(node) as usize
        let base: usize = node << 4
        var lo: usize = 0
        var hi: usize = cnt
        while lo < hi limit 8 {
            let mid: usize = lo +% ((hi -% lo) >> 1)
            if self.keys.get(base +% mid) < key {
                lo = mid +% 1
            } else {
                hi = mid
            }
        }
        lo
    }

    /// Looks up `key` in `O(log_16 n)` with cache-line binary search, returning `fallback` if absent.
    pub fun getOr(_ key: u64, fallback: u64) -> u64 {
        if self.rootNode == 0xFFFF_FFFF_FFFF_FFFF {
            return fallback
        }
        var cur: usize = self.rootNode
        for _depth in 0..32 {
            let cnt = self.nodeCounts.get(cur) as usize
            let pos: usize = self.findKeyInNode(cur, key: key)
            let base: usize = cur << 4
            if pos < cnt && self.keys.get(base +% pos) == key {
                return self.vals.get(base +% pos)
            }
            if self.nodeLeaf.get(cur) != 0 {
                return fallback
            }
            cur = self.children.get(base +% pos) as usize
        }
        fallback
    }

    /// Returns `true` iff `key` is present in the map.
    pub fun containsKey(_ key: u64) -> bool {
        if self.rootNode == 0xFFFF_FFFF_FFFF_FFFF {
            return false
        }
        var cur: usize = self.rootNode
        for _depth in 0..32 {
            let cnt = self.nodeCounts.get(cur) as usize
            let pos: usize = self.findKeyInNode(cur, key: key)
            let base: usize = cur << 4
            if pos < cnt && self.keys.get(base +% pos) == key {
                return true
            }
            if self.nodeLeaf.get(cur) != 0 {
                return false
            }
            cur = self.children.get(base +% pos) as usize
        }
        false
    }

    /// Returns the smallest key in the map, or `fallback` if empty.
    pub fun minKeyOr(_ fallback: u64) -> u64 {
        if self.rootNode == 0xFFFF_FFFF_FFFF_FFFF || self.entryCount == 0 {
            return fallback
        }
        var cur: usize = self.rootNode
        for _depth in 0..32 {
            if self.nodeLeaf.get(cur) != 0 {
                return self.keys.get(cur << 4)
            }
            cur = self.children.get(cur << 4) as usize
        }
        fallback
    }

    /// Returns the largest key in the map, or `fallback` if empty.
    pub fun maxKeyOr(_ fallback: u64) -> u64 {
        if self.rootNode == 0xFFFF_FFFF_FFFF_FFFF || self.entryCount == 0 {
            return fallback
        }
        var cur: usize = self.rootNode
        for _depth in 0..32 {
            let cnt = self.nodeCounts.get(cur) as usize
            if self.nodeLeaf.get(cur) != 0 {
                return self.keys.get((cur << 4) +% cnt -% 1)
            }
            cur = self.children.get((cur << 4) +% cnt) as usize
        }
        fallback
    }

    private mutating fun splitChild(parent: usize, childIdx: usize) {
        let pBase: usize = parent << 4
        let full = self.children.get(pBase +% childIdx) as usize
        let fBase: usize = full << 4
        let isLeaf: bool = self.nodeLeaf.get(full) != 0
        let right: usize = self.allocNode(isLeaf: isLeaf)
        let rBase: usize = right << 4
        for j in 0..7 {
            let fk: u64 = self.keys.get(fBase +% 8 +% j)
            let fv: u64 = self.vals.get(fBase +% 8 +% j)
            self.keys.set(rBase +% j, fk)
            self.vals.set(rBase +% j, fv)
        }
        if !isLeaf {
            for j in 0..8 {
                let fc: u64 = self.children.get(fBase +% 8 +% j)
                self.children.set(rBase +% j, fc)
            }
        }
        self.nodeCounts.set(right, 7)
        self.nodeCounts.set(full, 7)
        let pCnt = self.nodeCounts.get(parent) as usize
        var j: usize = pCnt
        while j > childIdx limit 16 {
            let pc: u64 = self.children.get(pBase +% j)
            let pk: u64 = self.keys.get(pBase +% j -% 1)
            let pv: u64 = self.vals.get(pBase +% j -% 1)
            self.children.set(pBase +% j +% 1, pc)
            self.keys.set(pBase +% j, pk)
            self.vals.set(pBase +% j, pv)
            j = j -% 1
        }
        self.children.set(pBase +% childIdx +% 1, right as u64)
        let mk: u64 = self.keys.get(fBase +% 7)
        let mv: u64 = self.vals.get(fBase +% 7)
        self.keys.set(pBase +% childIdx, mk)
        self.vals.set(pBase +% childIdx, mv)
        self.nodeCounts.set(parent, (pCnt +% 1) as u64)
    }

    private mutating fun insertLeafAt(_ node: usize, pos: usize, key: u64, value: u64) {
        let base: usize = node << 4
        let cnt = self.nodeCounts.get(node) as usize
        var j: usize = cnt
        while j > pos limit 16 {
            let lk: u64 = self.keys.get(base +% j -% 1)
            let lv: u64 = self.vals.get(base +% j -% 1)
            self.keys.set(base +% j, lk)
            self.vals.set(base +% j, lv)
            j = j -% 1
        }
        self.keys.set(base +% pos, key)
        self.vals.set(base +% pos, value)
        self.nodeCounts.set(node, (cnt +% 1) as u64)
        self.entryCount = self.entryCount +% 1
    }

    /// Inserts or updates `(key, value)` in `O(log_16 n)` with proactive top-down splitting.
    pub mutating fun set(_ key: u64, _ value: u64) {
        if self.rootNode == 0xFFFF_FFFF_FFFF_FFFF {
            let r: usize = self.allocNode(isLeaf: true)
            self.rootNode = r
            self.keys.set(r << 4, key)
            self.vals.set(r << 4, value)
            self.nodeCounts.set(r, 1)
            self.entryCount = 1
            return
        }
        if self.nodeCounts.get(self.rootNode) == 15 {
            let newRoot: usize = self.allocNode(isLeaf: false)
            self.children.set(newRoot << 4, self.rootNode as u64)
            self.rootNode = newRoot
            self.splitChild(parent: newRoot, childIdx: 0)
        }
        var cur: usize = self.rootNode
        for _depth in 0..32 {
            let cnt = self.nodeCounts.get(cur) as usize
            var pos: usize = self.findKeyInNode(cur, key: key)
            let base: usize = cur << 4
            if pos < cnt && self.keys.get(base +% pos) == key {
                self.vals.set(base +% pos, value)
                return
            }
            if self.nodeLeaf.get(cur) != 0 {
                self.insertLeafAt(cur, pos: pos, key: key, value: value)
                return
            }
            var child = self.children.get(base +% pos) as usize
            if self.nodeCounts.get(child) == 15 {
                self.splitChild(parent: cur, childIdx: pos)
                if self.keys.get(base +% pos) == key {
                    self.vals.set(base +% pos, value)
                    return
                }
                if key > self.keys.get(base +% pos) {
                    pos = pos +% 1
                }
                child = self.children.get(base +% pos) as usize
            }
            cur = child
        }
    }

    /// Consumes this `BTreeMap` and frees all arena pools (`Releasable`).
    pub consuming fun release() {
        self.nodeCounts.release()
        self.nodeLeaf.release()
        self.keys.release()
        self.vals.release()
        self.children.release()
    }

    /// Looks up `key` in `O(log_16 n)`, returning `nil` if absent.
    pub fun get(_ key: u64) -> u64? {
        self.containsKey(key) ? self.getOr(key, fallback: 0) : nil
    }

    /// Returns the smallest key in the map, or `nil` if empty.
    pub fun minKey() -> u64? {
        self.isEmpty ? nil : self.minKeyOr(0)
    }

    /// Returns the largest key in the map, or `nil` if empty.
    pub fun maxKey() -> u64? {
        self.isEmpty ? nil : self.maxKeyOr(0)
    }

    /// Streams `"BTreeMap(count=<n>, nodes=<m>)"` into any `inout some TextOutputStream` (`no_alloc`).
    pub fun writeSummary(to stream: inout some TextOutputStream) -> bool
    spec { effects no_alloc, no_recursion } {
        TextStreamFmt.writeText(to: &stream, b"BTreeMap(count=")
            && TextStreamFmt.writeU64(to: &stream, self.entryCount as u64)
            && TextStreamFmt.writeText(to: &stream, b", nodes=")
            && TextStreamFmt.writeU64(to: &stream, self.nodeCounts.count as u64)
            && TextStreamFmt.writeByte(to: &stream, ')')
    }

    /// Formats `"BTreeMap(count=<n>, nodes=<m>)"` into an owned `String` (`0` leaks).
    pub fun toString() -> String {
        var s = String(capacity: 40)
        _ = self.writeSummary(to: &s)
        s
    }
}

/// Ordered set backed by the 128 B cache-line `BTreeMap`.
pub linear struct BTreeSet: Releasable {
    var inner: BTreeMap

    /// Creates an empty `BTreeSet`.
    pub init() { BTreeSet(inner: BTreeMap()) }

    /// Number of unique keys in the set.
    pub var count: usize { self.inner.count }

    /// `true` when the set is empty.
    pub var isEmpty: bool { self.inner.isEmpty }

    /// Inserts `key` in `O(log_16 n)`.
    pub mutating fun insert(_ key: u64) { self.inner.set(key, 1) }

    /// Returns `true` iff `key` is present.
    pub fun contains(_ key: u64) -> bool { self.inner.containsKey(key) }

    /// Returns the smallest key in the set, or `fallback` if empty.
    pub fun minOr(_ fallback: u64) -> u64 { self.inner.minKeyOr(fallback) }

    /// Returns the largest key in the set, or `fallback` if empty.
    pub fun maxOr(_ fallback: u64) -> u64 { self.inner.maxKeyOr(fallback) }

    /// Consumes this `BTreeSet` and frees its arena pools (`Releasable`).
    pub consuming fun release() { self.inner.release() }

    /// Returns the smallest key in the set, or `nil` if empty.
    pub fun min() -> u64? { self.inner.minKey() }

    /// Returns the largest key in the set, or `nil` if empty.
    pub fun max() -> u64? { self.inner.maxKey() }

    /// Streams `"BTreeSet(count=<n>)"` into any `inout some TextOutputStream` (`no_alloc`).
    pub fun writeSummary(to stream: inout some TextOutputStream) -> bool
    spec { effects no_alloc, no_recursion } {
        TextStreamFmt.writeText(to: &stream, b"BTreeSet(count=")
            && TextStreamFmt.writeU64(to: &stream, self.inner.count as u64)
            && TextStreamFmt.writeByte(to: &stream, ')')
    }

    /// Formats `"BTreeSet(count=<n>)"` into an owned `String` (`0` leaks).
    pub fun toString() -> String {
        var s = String(capacity: 32)
        _ = self.writeSummary(to: &s)
        s
    }
}

test "BTreeMap and BTreeSet maintain sorted keys across multi-level splits and updates" {
    var bt = BTreeMap()
    expect(bt.isEmpty && bt.count == 0)
    // Insert 200 keys in pseudo-random order forcing multiple 128 B node splits + depth 3
    for i in 0..200 {
        let k: u64 = ((i as u64) *% 73 +% 19) % 200
        bt.set(k, k *% 10 +% 3)
    }
    expect(bt.count == 200 && bt.minKeyOr(999) == 0 && bt.maxKeyOr(0) == 199)
    // Update existing keys & verify all 200 lookups
    bt.set(42, 4242)
    expect(bt.count == 200 && bt.getOr(42, fallback: 0) == 4242)
    for k in 0..200 {
        let expected: u64 = (k as u64) == 42 ? 4242 : ((k as u64) *% 10 +% 3)
        expect(bt.containsKey(k as u64) && bt.getOr(k as u64, fallback: 0) == expected)
    }
    expect(!bt.containsKey(999) && bt.getOr(999, fallback: 77) == 77)
    bt.release()

    var bs = BTreeSet()
    bs.insert(50)
    bs.insert(10)
    bs.insert(90)
    bs.insert(10)
    expect(bs.count == 3 && bs.contains(50) && bs.minOr(0) == 10 && bs.maxOr(0) == 90)
    bs.release()
}
