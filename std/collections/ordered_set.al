/// Insertion-order-preserving hash set (`OrderedSet<T>`, Swift Collections / Rust `IndexSet` architecture).
///
/// Combines a contiguous dense `Array<T>` for cache-friendly ordered iteration and `O(1)` random-access
/// indexing with a NEON SwissTable `Dictionary<T, usize>` for `O(1)` expected membership and `indexOf`.
///
/// ```al
/// var os = OrderedSet<u64>()
/// expect(os.append(30) && os.append(10) && !os.append(30))
/// expect(os.count == 2 && os[0] == 30 && os[1] == 10)
/// os.release()
/// ```
proven mod al.std.collections.ordered_set

use al.std.collections.array
use al.std.collections.dictionary
use al.std.core.ops
use al.std.text.string
use al.std.text.text_stream

/// Linear insertion-order-preserving hash set (`OrderedSet<T>`).
pub linear struct OrderedSet<T>: Releasable {
    var elements: Array<T>
    var indexByKey: Dictionary<T, usize>

    /// Creates an empty `OrderedSet<T>` with zero heap allocation.
    pub init() {
        OrderedSet<T>(elements: Array<T>(), indexByKey: Dictionary<T, usize>())
    }

    /// Number of unique elements stored in insertion order.
    pub var count: usize { self.elements.count }

    /// `true` when the set contains zero elements.
    pub var isEmpty: bool { self.elements.isEmpty }

    /// Returns `true` iff `value` is present in `O(1)` expected time.
    pub fun contains(_ value: T) -> bool { self.indexByKey.contains(value) }

    /// Returns the dense 0-based index of `value`, or `0xFFFF_FFFF_FFFF_FFFF` if absent.
    pub fun indexOf(_ value: T) -> usize {
        self.indexByKey.getOr(value, fallback: 0xFFFF_FFFF_FFFF_FFFF)
    }

    /// Random-access getter in insertion order (`set[i]`).
    pub subscript(self, _ index: usize) -> T {
        self.elements.get(index)
    }

    /// Appends `value` if not already present; returns `true` if inserted, `false` if duplicate.
    pub mutating fun append(_ value: T) -> bool
    spec { effects io.rng } {
        if self.indexByKey.contains(value) {
            return false
        }
        let idx: usize = self.elements.count
        self.elements.append(value)
        self.indexByKey.set(value, idx)
        true
    }

    /// Removes `value` in `O(1)` by swapping the last element into its slot (returns `true` if removed).
    pub mutating fun swapRemove(_ value: T) -> bool
    spec { effects io.rng } {
        let idx: usize = self.indexByKey.getOr(value, fallback: 0xFFFF_FFFF_FFFF_FFFF)
        if idx == 0xFFFF_FFFF_FFFF_FFFF {
            return false
        }
        let lastIdx: usize = self.elements.count -% 1
        let _r: usize? = self.indexByKey.remove(value)
        if idx != lastIdx {
            let moved: T = self.elements.get(lastIdx)
            self.elements.set(idx, moved)
            self.indexByKey.set(moved, idx)
        }
        let _pop: T = self.elements.popOr(value)
        true
    }

    /// Consumes this `OrderedSet<T>` and releases both backing containers (`Releasable`).
    pub consuming fun release() {
        self.elements.release()
        self.indexByKey.release()
    }

    /// Returns the first element in insertion order, or `nil` if empty.
    pub fun first() -> T? {
        self.elements.isEmpty ? nil : self.elements.get(0)
    }

    /// Returns the last element in insertion order, or `nil` if empty.
    pub fun last() -> T? {
        self.elements.isEmpty ? nil : self.elements.get(self.elements.count -% 1)
    }

    /// Streams `"OrderedSet(count=<n>)"` into any `inout some TextOutputStream` (`no_alloc`).
    pub fun writeSummary(to stream: inout some TextOutputStream) -> bool
    spec { effects no_alloc, no_recursion } {
        TextStreamFmt.writeText(to: &stream, b"OrderedSet(count=")
            && TextStreamFmt.writeU64(to: &stream, self.elements.count as u64)
            && TextStreamFmt.writeByte(to: &stream, ')')
    }

    /// Formats `"OrderedSet(count=<n>)"` into an owned `String` (`0` leaks).
    pub fun summaryString() -> String {
        var s = String(capacity: 32)
        _ = self.writeSummary(to: &s)
        s
    }
}

test "OrderedSet preserves insertion order, deduplicates in O(1) and supports O(1) swapRemove" {
    var os = OrderedSet<u64>()
    expect(os.isEmpty && os.count == 0)
    expect(os.append(30))
    expect(os.append(10))
    expect(os.append(20))
    expect(!os.append(10))
    expect(os.count == 3 && os[0] == 30 && os[1] == 10 && os[2] == 20)
    expect(os.contains(10) && os.indexOf(20) == 2 && !os.contains(99))
    expect(os.swapRemove(30) && !os.contains(30) && os.count == 2)
    expect(os[0] == 20 && os[1] == 10 && os.indexOf(20) == 0 && os.indexOf(10) == 1)
    os.release()
}
