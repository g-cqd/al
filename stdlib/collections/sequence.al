/// Swift-inspired zero-cost collection protocol hierarchy:
/// `IteratorProtocol`, `Sequence`, `Collection`, `MutableCollection`, `RandomAccessCollection`, `Sliceable`.
///
/// Built-in `Span<T>`, `HeapBuf<T>`, and `Str` automatically conform to `Sequence`, `Collection`,
/// `RandomAccessCollection`, and `Sliceable`. Custom types conforming to `Sequence` or `Collection`
/// automatically work with `for elem in coll`, subscript indexing `coll[i]`, slicing `coll[lo..hi]`,
/// and partial iterable decomposition `let [first, ...remaining] = coll`.
proven mod al.std.collections.sequence

/// Stateful single-pass cursor yielding elements of a `Sequence`.
pub protocol IteratorProtocol {
    associatedtype Element
    fun has_next(self) -> bool
    fun next(mut self) -> Element
}

/// A type providing sequential element-by-element iteration (`for elem in seq`).
pub protocol Sequence {
    associatedtype Element
    associatedtype Iterator
    fun make_iterator(self) -> Iterator
}

/// A multi-pass indexed sequence supporting `count`, `subscript`, and `for elem in coll`.
pub protocol Collection {
    associatedtype Element
    fun count(self) -> usize
    subscript(self, _ idx: usize) -> Element
}

/// A `Collection` supporting in-place element mutation via `coll[idx] = val`.
pub protocol MutableCollection: Collection {
    subscript(mut self, _ idx: usize, _ val: Element)
}

/// A `Collection` guaranteeing O(1) random-access indexing (`Span<T>`, `Vec<T>`, `OwnedVec<T>`, `Ring<T>`).
pub protocol RandomAccessCollection: Collection {
    fun is_empty(self) -> bool
}

/// A `Collection` supporting zero-copy subrange slicing sugar (`coll[lo..hi]`, `coll[lo..=hi]`,
/// `coll[..hi]`, `coll[lo..]`, `coll[..]`).
pub protocol Sliceable {
    associatedtype SubSequence
    fun slice(self, start: usize, end: usize) -> SubSequence
}

/// Zero-allocation counting sequence (`0..<upper`) demonstrating `IteratorProtocol` + `Sequence`.
pub struct CountIter: IteratorProtocol {
    type Element = u64
    var cursor: u64
    let upper: u64

    /// Returns `true` while elements remain before `upper`.
    pub fun has_next(self) -> bool
    spec {
        effects no_alloc, no_recursion
        ensures result == (self.cursor < self.upper)
    } { self.cursor < self.upper }

    /// Advances the cursor and yields the current value.
    pub fun next(mut self) -> u64
    spec {
        effects no_alloc, no_recursion
    } {
        let cur: u64 = self.cursor
        self.cursor = self.cursor +% 1
        cur
    }
}

/// Lazy integer range sequence conforming to `Sequence`.
pub struct CountSeq: Sequence {
    type Element = u64
    type Iterator = CountIter
    let limit_val: u64

    /// Creates a fresh zero-allocation [[CountIter]] starting at `0`.
    pub fun make_iterator(self) -> CountIter
    spec {
        effects no_alloc, no_recursion
        ensures result.cursor == 0
        ensures result.upper == self.limit_val
    } {
        CountIter(cursor: 0, upper: self.limit_val)
    }
}
