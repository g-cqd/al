/// Swift-inspired zero-cost collection protocol hierarchy:
/// `IteratorProtocol`, `Sequence<Element>`, `Collection<Element>: Sequence`,
/// `MutableCollection`, `RandomAccessCollection`, and `SpanIterable` (SE-0516 borrowing `Span` iteration).
///
/// Built-in `Span<T>`, `HeapBuf<T>`, and `Str` automatically conform to `Sequence`, `Collection`,
/// and `RandomAccessCollection`. Custom types conforming to `Sequence`, `Collection`, or `SpanIterable`
/// automatically work with `for elem in coll`, subscript indexing `coll[i]`, slicing `coll[lo..hi]`,
/// and partial iterable decomposition `let [first, ...remaining] = coll`.
///
/// ```al
/// let seq = CountSequence(limitValue: 4)
/// var it: CountIterator = seq.makeIterator()
/// expect((it.next() ?? 99) == 0 && (it.next() ?? 99) == 1)
/// ```
proven mod al.std.collections.sequence

/// Stateful single-pass cursor yielding elements of a `Sequence` until `next()` returns `nil`.
pub protocol IteratorProtocol<Element> {
    associatedtype Element
    mutating fun next() -> Element?
}

/// A type providing sequential element-by-element iteration (`for elem in seq`).
pub protocol Sequence<Element> {
    associatedtype Element
}

/// A single-pass stateful sequence driven by an explicit `IteratorProtocol` cursor (`makeIterator()`).
pub protocol IteratorSequence<Element>: Sequence {
    associatedtype Element
    associatedtype Iterator
    fun makeIterator() -> Iterator
}

/// A borrowing, non-copying container exposing a zero-copy `Span<Element>` view (`for elem in linearColl`).
pub protocol SpanIterable<Element> {
    associatedtype Element
    fun asSpan() -> Span<Element>
}

/// A multi-pass indexed sequence supporting `count`, `subscript`, subrange `slice`, and `for elem in coll`.
/// Linear/owned indexed collections (`Array<T>`, `String`, `Span<T>`) implement `count` and `subscript` directly
/// without requiring a separate stateful `Iterator` wrapper (borrowing `for x in coll` lowers directly to indexed loops).
pub protocol Collection<Element>: Sequence {
    associatedtype Element
    fun count() -> usize
    subscript(self, _ index: usize) -> Element
}

extend Collection {
    /// Returns `true` when the collection contains zero elements.
    pub fun isEmpty() -> bool
    spec { effects no_alloc, no_recursion } {
        self.count() == 0
    }
}

/// A `Collection` supporting in-place element mutation via `coll[index] = value`.
pub protocol MutableCollection: Collection {
    subscript(mut self, _ index: usize, _ value: Element)
}

/// A `Collection` supporting both forward and reverse traversal (`indexBefore`, `last`).
pub protocol BidirectionalCollection: Collection {
    fun last() -> Element?
}

/// A `Collection` guaranteeing O(1) random-access indexing (`Span<T>`, `Array<T>`, `Ring<T>`).
pub protocol RandomAccessCollection: BidirectionalCollection {}

/// Zero-allocation counting iterator (`0..<upper`) demonstrating `IteratorProtocol` + `Sequence`.
pub struct CountIterator: IteratorProtocol {
    type Element = u64
    var cursor: u64
    let upper: u64

    /// Advances the cursor and yields the current value, or `nil` when exhausted.
    pub mutating fun next() -> u64?
    spec {
        effects no_alloc, no_recursion
    } {
        if self.cursor >= self.upper {
            return nil
        }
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
    pub fun makeIterator() -> CountIterator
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
        for v in seq limit 16 {
            sum = sum +% v
        }

        let empty = CountSequence(limitValue: 0)
        var emptyCount: u64 = 0
        for _v in empty limit 4 {
            emptyCount = emptyCount +% 1
        }

        expect(sum == 15)
        expect(emptyCount == 0)
    }
}
