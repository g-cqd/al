/// Insertion-order-preserving hash map (`OrderedDictionary<K, V>`, Swift Collections / Python `dict` layout).
///
/// Stores parallel dense `keys: Array<K>` and `values: Array<V>` arrays indexed by a NEON SwissTable
/// `Dictionary<K, usize>` for `O(1)` lookup, in-place order-preserving updates, and cache-dense iteration.
///
/// ```al
/// var od = OrderedDictionary<u64, u64>()
/// od.set(2, 200)
/// od.set(1, 100)
/// expect(od.keyAt(0) == 2 && od.getOr(1, fallback: 0) == 100)
/// od.release()
/// ```
proven mod al.std.collections.ordered_dictionary

use al.std.collections.array
use al.std.collections.dictionary
use al.std.core.ops
use al.std.text.string
use al.std.text.text_stream

/// Linear insertion-order-preserving hash map (`OrderedDictionary<K, V>`).
pub linear struct OrderedDictionary<K, V>: Releasable {
    var keys: Array<K>
    var values: Array<V>
    var indexByKey: Dictionary<K, usize>

    /// Creates an empty `OrderedDictionary<K, V>` with zero heap allocation.
    pub init() {
        OrderedDictionary<K, V>(keys: Array<K>(), values: Array<V>(), indexByKey: Dictionary<K, usize>())
    }

    /// Number of key-value pairs stored in insertion order.
    pub var count: usize { self.keys.count }

    /// `true` when the dictionary contains zero entries.
    pub var isEmpty: bool { self.keys.isEmpty }

    /// Returns `true` iff `key` is present in `O(1)` expected time.
    pub fun containsKey(_ key: K) -> bool { self.indexByKey.contains(key) }

    /// Returns the dense 0-based position of `key`, or `0xFFFF_FFFF_FFFF_FFFF` if absent.
    pub fun indexOfKey(_ key: K) -> usize {
        self.indexByKey.getOr(key, fallback: 0xFFFF_FFFF_FFFF_FFFF)
    }

    /// Looks up `key` in `O(1)`, returning `fallback` if absent.
    pub fun getOr(_ key: K, fallback: V) -> V {
        let idx: usize = self.indexByKey.getOr(key, fallback: 0xFFFF_FFFF_FFFF_FFFF)
        idx == 0xFFFF_FFFF_FFFF_FFFF ? fallback : self.values.get(idx)
    }

    /// Returns the key at dense insertion-order position `index`.
    pub fun keyAt(_ index: usize) -> K { self.keys.get(index) }

    /// Returns the value at dense insertion-order position `index`.
    pub fun valueAt(_ index: usize) -> V { self.values.get(index) }

    /// Inserts `(key, value)` at the end, or updates `value` in-place preserving `key`'s insertion order.
    pub mutating fun set(_ key: K, _ value: V)
    spec { effects io.rng } {
        let existing: usize = self.indexByKey.getOr(key, fallback: 0xFFFF_FFFF_FFFF_FFFF)
        if existing != 0xFFFF_FFFF_FFFF_FFFF {
            self.values.set(existing, value)
            return
        }
        let idx: usize = self.keys.count
        self.keys.append(key)
        self.values.append(value)
        self.indexByKey.set(key, idx)
    }

    /// Removes `key` in `O(1)` by swapping the final entry into its slot (returns `true` if removed).
    pub mutating fun swapRemove(_ key: K) -> bool
    spec { effects io.rng } {
        let idx: usize = self.indexByKey.getOr(key, fallback: 0xFFFF_FFFF_FFFF_FFFF)
        if idx == 0xFFFF_FFFF_FFFF_FFFF {
            return false
        }
        let lastIdx: usize = self.keys.count -% 1
        let _r: usize? = self.indexByKey.remove(key)
        let lastK: K = self.keys.get(lastIdx)
        let lastV: V = self.values.get(lastIdx)
        if idx != lastIdx {
            self.keys.set(idx, lastK)
            self.values.set(idx, lastV)
            self.indexByKey.set(lastK, idx)
        }
        let _pk: K = self.keys.popOr(lastK)
        let _pv: V = self.values.popOr(lastV)
        true
    }

    /// Consumes this `OrderedDictionary<K, V>` and releases all backing storage (`Releasable`).
    pub consuming fun release() {
        self.keys.release()
        self.values.release()
        self.indexByKey.release()
    }

    /// Looks up `key` in `O(1)`, returning `nil` if absent.
    pub fun get(_ key: K) -> V? {
        let idx: usize = self.indexByKey.getOr(key, fallback: 0xFFFF_FFFF_FFFF_FFFF)
        idx == 0xFFFF_FFFF_FFFF_FFFF ? nil : self.values.get(idx)
    }

    /// Returns the first inserted key, or `nil` if empty.
    pub fun firstKey() -> K? {
        self.keys.isEmpty ? nil : self.keys.get(0)
    }

    /// Returns the most recently appended key, or `nil` if empty.
    pub fun lastKey() -> K? {
        self.keys.isEmpty ? nil : self.keys.get(self.keys.count -% 1)
    }

    /// Streams `"OrderedDictionary(count=<n>)"` into any `inout some TextOutputStream` (`no_alloc`).
    pub fun writeSummary(to stream: inout some TextOutputStream) -> bool
    spec { effects no_alloc, no_recursion } {
        TextStreamFmt.writeText(to: &stream, b"OrderedDictionary(count=")
            && TextStreamFmt.writeU64(to: &stream, self.keys.count as u64)
            && TextStreamFmt.writeByte(to: &stream, ')')
    }

    /// Formats `"OrderedDictionary(count=<n>)"` into an owned `String` (`0` leaks).
    pub fun summaryString() -> String {
        var s = String(capacity: 36)
        _ = self.writeSummary(to: &s)
        s
    }
}

test "OrderedDictionary preserves insertion order on updates and supports O(1) lookup & swapRemove" {
    var od = OrderedDictionary<u64, u64>()
    expect(od.isEmpty && od.count == 0)
    od.set(100, 1)
    od.set(50, 2)
    od.set(200, 3)
    // In-place update must NOT disturb insertion order
    od.set(50, 22)
    expect(od.count == 3 && od.keyAt(0) == 100 && od.keyAt(1) == 50 && od.keyAt(2) == 200)
    expect(od.valueAt(1) == 22 && od.getOr(50, fallback: 0) == 22 && od.getOr(999, fallback: 7) == 7)
    expect(od.swapRemove(100) && !od.containsKey(100) && od.count == 2)
    expect(od.keyAt(0) == 200 && od.valueAt(0) == 3 && od.indexOfKey(200) == 0)
    od.release()
}
