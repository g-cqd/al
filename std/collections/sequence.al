/// Swift-inspired zero-cost collection protocol hierarchy:
/// `IteratorProtocol`, `Sequence`, `Collection`, `MutableCollection`, `RandomAccessCollection`, `Sliceable`.
///
/// Built-in `Span<T>`, `HeapBuf<T>`, and `Str` automatically conform to `Sequence`, `Collection`,
/// `RandomAccessCollection`, and `Sliceable`. Custom types conforming to `Sequence` or `Collection`
/// automatically work with `for elem in coll`, subscript indexing `coll[i]`, slicing `coll[lo..hi]`,
/// and partial iterable decomposition `let [first, ...remaining] = coll`.
mod al.std.collections.sequence

/// Stateful single-pass cursor yielding elements of a `Sequence` until `next()` returns `nil`.
pub protocol IteratorProtocol {
    associatedtype Element
    fun next(mut self) -> Element?
}

/// A type providing sequential element-by-element iteration (`for elem in seq`).
pub protocol Sequence {
    associatedtype Element
    associatedtype Iterator
    fun makeIterator(self) -> Iterator
}

/// A multi-pass indexed sequence supporting `count`, `subscript`, and `for elem in coll`.
pub protocol Collection {
    associatedtype Element
    fun count(self) -> usize
    subscript(self, _ index: usize) -> Element
}

/// A `Collection` supporting in-place element mutation via `coll[index] = value`.
pub protocol MutableCollection: Collection {
    subscript(mut self, _ index: usize, _ value: Element)
}

/// A `Collection` guaranteeing O(1) random-access indexing (`Span<T>`, `Array<T>`, `Vector<T>`, `Ring<T>`).
pub protocol RandomAccessCollection: Collection {
    fun isEmpty(self) -> bool
}

/// A `Collection` supporting zero-copy subrange slicing sugar (`coll[lo..hi]`, `coll[lo..=hi]`,
/// `coll[..hi]`, `coll[lo..]`, `coll[..]`).
pub protocol Sliceable {
    associatedtype SubSequence
    fun slice(self, start: usize, end: usize) -> SubSequence
}

/// Zero-allocation counting iterator (`0..<upper`) demonstrating `IteratorProtocol` + `Sequence`.
pub struct CountIterator: IteratorProtocol {
    type Element = u64
    var cursor: u64
    let upper: u64

    /// Advances the cursor and yields the current value, or `nil` when exhausted.
    pub fun next(mut self) -> u64?
    spec {
        effects no_alloc, no_recursion
    } {
        if self.cursor >= self.upper { return nil }
        let current: u64 = self.cursor
        self.cursor = self.cursor +% 1
        current
    }
}

/// Lazy integer range sequence conforming to `Sequence`.
pub struct CountSequence: Sequence, Sendable {
    type Element = u64
    type Iterator = CountIterator
    /// Exclusive upper bound of the generated sequence (`0 ..< limitValue`).
    pub let limitValue: u64

    /// Creates a fresh zero-allocation [[CountIterator]] starting at `0`.
    pub fun makeIterator(self) -> CountIterator
    spec {
        effects no_alloc, no_recursion
        ensures result.cursor == 0
        ensures result.upper == self.limitValue
    } {
        CountIterator(cursor: 0, upper: self.limitValue)
    }
}

suite "IteratorProtocol next() -> Element? & Sequence" {
    test "for-in iterates CountSequence via optional next() and handles empty sequences" {
        let seq = CountSequence(limitValue: 6)
        var sum: u64 = 0
        for v in seq limit 16 { sum = sum +% v }

        let empty = CountSequence(limitValue: 0)
        var emptyCount: u64 = 0
        for _v in empty limit 4 { emptyCount = emptyCount +% 1 }

        sum == 15 && emptyCount == 0
    }
}
