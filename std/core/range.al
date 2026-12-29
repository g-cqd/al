/// Swift-inspired `Range<Bound>` (`lower..<upper`), `ClosedRange<Bound>` (`lower...upper`),
/// and `BidirectionalCollection` range-slice foundations (`proven mod`).
///
/// Complements `std/core/protocols.al` (`RawRepresentable`, `Identifiable`, `CaseIterable`, `OptionSet`)
/// and `std/core/numeric.al` (`Strideable`), providing zero-allocation, formally verified half-open
/// and closed interval values with computed properties (`count`, `isEmpty`, `lowerBound`, `upperBound`).
///
/// ```al
/// let r = Range(lower: 2, upper: 7)
/// expect(!r.isEmpty && r.count == 5 && r.contains(2) && !r.contains(7))
/// let cr = ClosedRange(lower: 2, upper: 7)
/// expect(!cr.isEmpty && cr.count == 6 && cr.contains(7) && cr.clamped(99) == 7)
/// ```
proven mod al.std.core.range

use al.std.core.ops
use al.std.text.string
use al.std.text.text_stream

/// Half-open interval `[lowerBound, upperBound)` (`lowerBound <= upperBound`), matching Swift `Range`.
pub struct Range: Equatable, Hashable, TextOutputStreamable, Sendable {
    /// Inclusive lower bound of the half-open interval.
    pub let lowerBound: i64
    /// Exclusive upper bound of the half-open interval (`>= lowerBound`).
    pub let upperBound: i64

    /// Constructs a canonical half-open `Range` (clamping `upper < lower` to an empty range at `lower`).
    pub init(lower: i64, upper: i64)
    spec {
        effects no_alloc, no_recursion
        ensures result.lowerBound <= result.upperBound
    } {
        Range(lowerBound: lower, upperBound: upper >= lower ? upper : lower)
    }

    /// Empty half-open range at `0..<0`.
    pub static let empty: Range = Range(lowerBound: 0, upperBound: 0)

    /// Returns `true` when the interval contains zero elements (`lowerBound == upperBound`).
    pub var isEmpty: bool spec { effects no_alloc, no_recursion } { self.lowerBound >= self.upperBound }

    /// Number of integer elements contained in `lowerBound..<upperBound`.
    pub var count: usize spec { effects no_alloc, no_recursion } {
        self.upperBound > self.lowerBound ? ((self.upperBound -% self.lowerBound) as usize) : 0
    }

    /// Returns `true` iff `lowerBound <= value && value < upperBound`.
    pub fun contains(_ value: i64) -> bool
    spec { effects no_alloc, no_recursion } {
        value >= self.lowerBound && value < self.upperBound
    }

    /// Returns `true` iff `self` and `other` share at least one element.
    pub fun overlaps(_ other: Range) -> bool
    spec { effects no_alloc, no_recursion } {
        !self.isEmpty && !other.isEmpty && self.lowerBound < other.upperBound && other.lowerBound < self.upperBound
    }

    /// Returns the half-open intersection of `self` and `other` (empty when disjoint).
    pub fun clamped(to limits: Range) -> Range
    spec { effects no_alloc, no_recursion } {
        let lo: i64 = self.lowerBound > limits.lowerBound ? self.lowerBound : limits.lowerBound
        let hi: i64 = self.upperBound < limits.upperBound ? self.upperBound : limits.upperBound
        Range(lower: lo, upper: hi)
    }

    /// Structural equality (`Equatable`) and `Hashable` are compiler-synthesized from the protocol conformance!

    /// `TextOutputStreamable`: formats `"<lowerBound>..<<upperBound>"` straight into `out` (`0` heap allocs).
    pub fun write(to out: inout some TextOutputStream) -> bool
    spec { effects no_alloc, no_recursion } {
        var loB = Span<u8>(stack: 24)
        var hiB = Span<u8>(stack: 24)
        let loN: usize = TextFormatBuf.formatI64(self.lowerBound, into: &loB)
        let hiN: usize = TextFormatBuf.formatI64(self.upperBound, into: &hiB)
        out.write(text: loB[0..loN]) && out.write(text: b"..<") && out.write(text: hiB[0..hiN])
    }

    /// Formats `"<lowerBound>..<<upperBound>"` into an owned `String` (inline SSO for `<= 16 B`).
    pub fun toString() -> String {
        var s = String(capacity: 32)
        _ = self.write(to: &s)
        s
    }
}

/// Closed interval `[lowerBound, upperBound]` (`lowerBound <= upperBound`), matching Swift `ClosedRange`.
pub struct ClosedRange: Equatable, Hashable, TextOutputStreamable, Sendable {
    /// Inclusive lower bound.
    pub let lowerBound: i64
    /// Inclusive upper bound (`>= lowerBound`).
    pub let upperBound: i64

    /// Constructs a canonical `ClosedRange` (normalizing `upper < lower` to `[lower, lower]`).
    pub init(lower: i64, upper: i64)
    spec {
        effects no_alloc, no_recursion
        ensures result.lowerBound <= result.upperBound
    } {
        ClosedRange(lowerBound: lower, upperBound: upper >= lower ? upper : lower)
    }

    /// Always `false` for a valid closed interval `[a, b]` with `a <= b`.
    pub var isEmpty: bool spec { effects no_alloc, no_recursion } { self.lowerBound > self.upperBound }

    /// Number of integer elements contained in `lowerBound...upperBound`.
    pub var count: usize spec { effects no_alloc, no_recursion } {
        self.upperBound >= self.lowerBound ? (((self.upperBound -% self.lowerBound) as usize) +% 1) : 0
    }

    /// Returns `true` iff `lowerBound <= value && value <= upperBound`.
    pub fun contains(_ value: i64) -> bool
    spec { effects no_alloc, no_recursion } {
        value >= self.lowerBound && value <= self.upperBound
    }

    /// Clamps `value` into `[lowerBound, upperBound]`.
    pub fun clamped(_ value: i64) -> i64
    spec {
        effects no_alloc, no_recursion
        requires self.lowerBound <= self.upperBound
        ensures result >= self.lowerBound && result <= self.upperBound
    } {
        value < self.lowerBound ? self.lowerBound : (value > self.upperBound ? self.upperBound : value)
    }

    /// Returns `true` iff `self` and `other` share at least one element.
    pub fun overlaps(_ other: ClosedRange) -> bool
    spec { effects no_alloc, no_recursion } {
        self.lowerBound <= other.upperBound && other.lowerBound <= self.upperBound
    }

    /// `TextOutputStreamable`: formats `"<lowerBound>...<upperBound>"` straight into `out` (`0` heap allocs).
    pub fun write(to out: inout some TextOutputStream) -> bool
    spec { effects no_alloc, no_recursion } {
        var loB = Span<u8>(stack: 24)
        var hiB = Span<u8>(stack: 24)
        let loN: usize = TextFormatBuf.formatI64(self.lowerBound, into: &loB)
        let hiN: usize = TextFormatBuf.formatI64(self.upperBound, into: &hiB)
        out.write(text: loB[0..loN]) && out.write(text: b"...") && out.write(text: hiB[0..hiN])
    }

    /// Formats `"<lowerBound>...<upperBound>"` into an owned `String` (inline SSO for `<= 16 B`).
    pub fun toString() -> String {
        var s = String(capacity: 32)
        _ = self.write(to: &s)
        s
    }
}

#assert(reflect.sizeOf(Range) == 16)
#assert(reflect.sizeOf(ClosedRange) == 16)
#assert(reflect.isValueType(Range))
#assert(reflect.isValueType(ClosedRange))

test "Range and ClosedRange provide verified Swift-style intervals with computed properties" {
    let r = Range(lower: 10, upper: 15)
    expect(!r.isEmpty && r.count == 5 && r.contains(10) && r.contains(14) && !r.contains(15))
    expect(Range.empty.isEmpty && Range.empty.count == 0)
    let r2 = Range(lower: 13, upper: 20)
    expect(r.overlaps(r2))
    let clipped: Range = r.clamped(to: r2)
    expect(clipped == Range(lower: 13, upper: 15) && clipped.count == 2)

    let cr = ClosedRange(lower: 0, upper: 100)
    expect(!cr.isEmpty && cr.count == 101 && cr.contains(0) && cr.contains(100))
    expect(cr.clamped(-5) == 0 && cr.clamped(50) == 50 && cr.clamped(999) == 100)
    expect(cr.overlaps(ClosedRange(lower: 100, upper: 120)))
}
