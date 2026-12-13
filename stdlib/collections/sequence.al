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
    fun hasNext(self) -> bool
    fun next(mut self) -> Element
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

/// A `Collection` guaranteeing O(1) random-access indexing (`Span<T>`, `Array<T>`, `Vec<T>`, `Ring<T>`).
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

    /// Returns `true` while elements remain before `upper`.
    pub fun hasNext(self) -> bool
    spec {
        effects no_alloc, no_recursion
        ensures result == (self.cursor < self.upper)
    } { self.cursor < self.upper }

    /// Advances the cursor and yields the current value.
    pub fun next(mut self) -> u64
    spec {
        effects no_alloc, no_recursion
    } {
        let current: u64 = self.cursor
        self.cursor = self.cursor +% 1
        current
    }
}

/// Lazy integer range sequence conforming to `Sequence`.
pub struct CountSequence: Sequence {
    type Element = u64
    type Iterator = CountIterator
    let limitValue: u64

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
