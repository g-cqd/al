/// Swift-inspired zero-cost numeric protocol lattice:
/// `AdditiveArithmetic`, `Numeric`, `SignedNumeric`, `Strideable`,
/// `BinaryInteger`, `FixedWidthInteger`, `SignedInteger`, `UnsignedInteger`,
/// `FloatingPoint`, and `BinaryFloatingPoint`, plus built-in primitive conformances and
/// zero-overhead computed properties & hardware bit-manipulation on `u32`, `u64`, and `i64`.
///
/// ```al
/// let a: u32 = 0x1234_5678
/// expect(a.byteSwapped == 0x7856_3412 && a.bigEndian == 0x7856_3412)
/// ```
proven mod al.std.core.numeric

use al.std.core.literals
use al.std.core.ops

/// A type with values that support addition, subtraction, and an additive identity (`zero`).
pub protocol AdditiveArithmetic: Equatable {
    static fun zero() -> Self
    operator fun +(self, _ other: Self) -> Self
    operator fun -(self, _ other: Self) -> Self
}

/// A type with values that support multiplication and integer-literal initialization.
pub protocol Numeric: AdditiveArithmetic, ExpressibleByIntegerLiteral {
    associatedtype Magnitude: Comparable
    var magnitude: Magnitude { get }
    operator fun *(self, _ other: Self) -> Self
}

/// A numeric type that can represent both positive and negative values (`-x`, `abs()`).
pub protocol SignedNumeric: Numeric {
    var negated: Self { get }
}

/// A continuous, one-dimensional value that can be offset and measured (`distance(to:)`, `advanced(by:)`).
pub protocol Strideable: Comparable {
    associatedtype Stride: SignedNumeric
    fun distance(to other: Self) -> Stride
    fun advanced(by n: Stride) -> Self
}

/// An integer type with binary representation, bitwise operations, and quotient/remainder arithmetic.
pub protocol BinaryInteger: Hashable, Numeric, Strideable {
    static fun isSigned() -> bool
    static fun bitWidth() -> u32
}

/// An integer type that uses a fixed size for every instance (`minValue`, `maxValue`, `byteSwapped`, bit counts).
pub protocol FixedWidthInteger: BinaryInteger {
    static fun minValue() -> Self
    static fun maxValue() -> Self
    var byteSwapped: Self { get }
    var leadingZeroBitCount: u32 { get }
    var trailingZeroBitCount: u32 { get }
    var nonzeroBitCount: u32 { get }
}

/// A signed integer type (`i32`, `i64`, `i128`).
pub protocol SignedInteger: BinaryInteger, SignedNumeric {}

/// An unsigned integer type (`u8`, `u16`, `u32`, `u64`, `usize`, `u128`).
pub protocol UnsignedInteger: BinaryInteger {}

/// An IEEE-754 floating-point number (`f32`, `f64`).
/// Intentionally omits `Hashable` because IEEE-754 `NaN != NaN` breaks hash/equality invariants for `Dictionary` keys.
pub protocol FloatingPoint: SignedNumeric, Strideable {
    var isNaN: bool { get }
    var isFinite: bool { get }
    var isZero: bool { get }
    fun squareRoot() -> Self
    fun rounded() -> Self
    fun floorValue() -> Self
    fun ceilValue() -> Self
}

/// A radix-2 IEEE-754 floating-point type initialized from floating-point literals.
pub protocol BinaryFloatingPoint: FloatingPoint, ExpressibleByFloatLiteral {}

extend AdditiveArithmetic {
    /// `true` when this value equals `Self.zero()`.
    pub var isAdditiveZero: bool spec { effects no_alloc, no_recursion } {
        self == Self.zero()
    }
}

extend FixedWidthInteger {
    /// Big-endian representation on little-endian hosts (byte-swapped).
    pub var bigEndian: Self spec { effects no_alloc, no_recursion } {
        self.byteSwapped
    }

    /// Little-endian representation (identity on Apple Silicon & x86-64).
    pub var littleEndian: Self spec { effects no_alloc, no_recursion } {
        self
    }

    /// `true` when `self` is a non-zero power of two (`nonzeroBitCount == 1`).
    pub var isPowerOfTwo: bool spec { effects no_alloc, no_recursion } {
        self.nonzeroBitCount == 1
    }
}

extend u32: FixedWidthInteger, UnsignedInteger {
    /// Additive identity `0`.
    pub static fun zero() -> u32
    spec { effects no_alloc, no_recursion } { 0 }
    /// `true` when `self == 0`.
    pub var isAdditiveZero: bool spec { effects no_alloc, no_recursion } { self == 0 }
    /// `false` (`u32` is unsigned).
    pub static fun isSigned() -> bool
    spec { effects no_alloc, no_recursion } { false }
    /// Fixed width in bits (`32`).
    pub static fun bitWidth() -> u32
    spec { effects no_alloc, no_recursion } { 32 }
    /// Minimum representable `u32` (`0`).
    pub static fun minValue() -> u32
    spec { effects no_alloc, no_recursion } { 0 }
    /// Maximum representable `u32` (`0xFFFF_FFFF`).
    pub static fun maxValue() -> u32
    spec { effects no_alloc, no_recursion } { 0xFFFF_FFFF }
    /// Unsigned magnitude (`self`).
    pub var magnitude: u32 spec { effects no_alloc, no_recursion } { self }
    /// `self` with its 4 bytes reversed (`Bits.byteSwap32`, hardware `REV`/`BSWAP`).
    pub var byteSwapped: u32 spec { effects no_alloc, no_recursion } { Bits.byteSwap32(self) }
    /// Number of leading zero bits (`0..32`, hardware `CLZ`/`LZCNT`).
    pub var leadingZeroBitCount: u32 spec {
        effects no_alloc, no_recursion
        ensures result <= 32
    } {
        let c: u32 = Bits.leadingZeros32(self)
        c <= 32 ? c : 32
    }
    /// Number of trailing zero bits (`0..32`, hardware `CTZ`/`TZCNT`).
    pub var trailingZeroBitCount: u32 spec {
        effects no_alloc, no_recursion
        ensures result <= 32
    } {
        let c: u32 = Bits.trailingZeros32(self)
        c <= 32 ? c : 32
    }
    /// Hamming weight (number of set `1` bits, `0..32`, hardware `CNT`/`POPCNT`).
    pub var nonzeroBitCount: u32 spec { effects no_alloc, no_recursion } { Bits.popcount32(self) }
    /// Canonical BSOTA-11 hardware bit property (`Bits.leadingZeros32`).
    pub var leadingZeros: u32 spec { effects no_alloc, no_recursion } { Bits.leadingZeros32(self) }
    /// Canonical BSOTA-11 hardware bit property (`Bits.trailingZeros32`).
    pub var trailingZeros: u32 spec { effects no_alloc, no_recursion } { Bits.trailingZeros32(self) }
    /// Canonical BSOTA-11 hardware bit property (`Bits.popcount32`).
    pub var popcount: u32 spec { effects no_alloc, no_recursion } { Bits.popcount32(self) }
}

extend u64: FixedWidthInteger, UnsignedInteger {
    /// Additive identity `0`.
    pub static fun zero() -> u64
    spec { effects no_alloc, no_recursion } { 0 }
    /// `true` when `self == 0`.
    pub var isAdditiveZero: bool spec { effects no_alloc, no_recursion } { self == 0 }
    /// `false` (`u64` is unsigned).
    pub static fun isSigned() -> bool
    spec { effects no_alloc, no_recursion } { false }
    /// Fixed width in bits (`64`).
    pub static fun bitWidth() -> u32
    spec { effects no_alloc, no_recursion } { 64 }
    /// Minimum representable `u64` (`0`).
    pub static fun minValue() -> u64
    spec { effects no_alloc, no_recursion } { 0 }
    /// Maximum representable `u64` (`0xFFFF_FFFF_FFFF_FFFF`).
    pub static fun maxValue() -> u64
    spec { effects no_alloc, no_recursion } { 0xFFFF_FFFF_FFFF_FFFF }
    /// Unsigned magnitude (`self`).
    pub var magnitude: u64 spec { effects no_alloc, no_recursion } { self }
    /// `self` with its 8 bytes reversed (`Bits.byteSwap64`, hardware `REV`/`BSWAP`).
    pub var byteSwapped: u64 spec { effects no_alloc, no_recursion } { Bits.byteSwap64(self) }
    /// Number of leading zero bits (`0..64`, hardware `CLZ`/`LZCNT`).
    pub var leadingZeroBitCount: u32 spec { effects no_alloc, no_recursion } { Bits.leadingZeros64(self) as u32 }
    /// Number of trailing zero bits (`0..64`, hardware `CTZ`/`TZCNT`).
    pub var trailingZeroBitCount: u32 spec { effects no_alloc, no_recursion } { Bits.trailingZeros64(self) as u32 }
    /// Hamming weight (number of set `1` bits, `0..64`, hardware `CNT`/`POPCNT`).
    pub var nonzeroBitCount: u32 spec { effects no_alloc, no_recursion } { Bits.popcount64(self) as u32 }
    /// Canonical BSOTA-11 hardware bit property (`Bits.leadingZeros64`).
    pub var leadingZeros: u32 spec { effects no_alloc, no_recursion } { Bits.leadingZeros64(self) as u32 }
    /// Canonical BSOTA-11 hardware bit property (`Bits.trailingZeros64`).
    pub var trailingZeros: u32 spec { effects no_alloc, no_recursion } { Bits.trailingZeros64(self) as u32 }
    /// Canonical BSOTA-11 hardware bit property (`Bits.popcount64`).
    pub var popcount: u32 spec { effects no_alloc, no_recursion } { Bits.popcount64(self) as u32 }
}

extend i64: FixedWidthInteger, SignedInteger {
    /// Additive identity `0`.
    pub static fun zero() -> i64
    spec { effects no_alloc, no_recursion } { 0 }
    /// `true` when `self == 0`.
    pub var isAdditiveZero: bool spec { effects no_alloc, no_recursion } { self == 0 }
    /// `true` (`i64` is signed).
    pub static fun isSigned() -> bool
    spec { effects no_alloc, no_recursion } { true }
    /// Fixed width in bits (`64`).
    pub static fun bitWidth() -> u32
    spec { effects no_alloc, no_recursion } { 64 }
    /// Minimum representable `i64` (`-2^63`).
    pub static fun minValue() -> i64
    spec { effects no_alloc, no_recursion } { -9_223_372_036_854_775_807 -% 1 }
    /// Maximum representable `i64` (`2^63 - 1`).
    pub static fun maxValue() -> i64
    spec { effects no_alloc, no_recursion } { 9_223_372_036_854_775_807 }
    /// Two's-complement wrapping negation (`0 -% self`).
    pub var negated: i64 spec { effects no_alloc, no_recursion } { 0 -% self }
    /// Unsigned absolute magnitude (`|self|` as `u64`).
    pub var magnitude: u64 spec { effects no_alloc, no_recursion } { self < 0 ? (0 -% (self as u64)) : (self as u64) }
    /// `self` with its 8 bytes reversed.
    pub var byteSwapped: i64 spec { effects no_alloc, no_recursion } { (self as u64).byteSwapped as i64 }
    /// Number of leading zero bits (`0..64`).
    pub var leadingZeroBitCount: u32 spec { effects no_alloc, no_recursion } { (self as u64).leadingZeroBitCount }
    /// Number of trailing zero bits (`0..64`).
    pub var trailingZeroBitCount: u32 spec { effects no_alloc, no_recursion } { (self as u64).trailingZeroBitCount }
    /// Hamming weight (number of set `1` bits, `0..64`).
    pub var nonzeroBitCount: u32 spec { effects no_alloc, no_recursion } { (self as u64).nonzeroBitCount }
    /// Wrapping signed distance from `self` to `other` (`other -% self`).
    pub fun distance(to other: i64) -> i64
    spec { effects no_alloc, no_recursion } { other -% self }
    /// `self` offset by `n` (`self +% n`).
    pub fun advanced(by n: i64) -> i64
    spec { effects no_alloc, no_recursion } { self +% n }
}

suite "Wave 3 Numeric Protocol Lattice (FixedWidthInteger, SignedInteger, UnsignedInteger)" {
    test "u32, u64, i64 FixedWidthInteger computed properties (byteSwapped, bit counts, power-of-two)" {
        let a: u32 = 0x1234_5678
        let b: u64 = 0x0102_0304_0506_0708
        let p: u64 = 256
        let neg: i64 = -42
        expect(a.byteSwapped == 0x7856_3412)
        expect(b.byteSwapped == 0x0807_0605_0403_0201)
        expect(a.bigEndian == 0x7856_3412)
        expect(a.littleEndian == a)
        expect(p.isPowerOfTwo)
        expect(!(255 as u64).isPowerOfTwo)
        expect(p.leadingZeroBitCount == 55 && p.leadingZeros == 55)
        expect(p.trailingZeroBitCount == 8 && p.trailingZeros == 8)
        expect(p.nonzeroBitCount == 1 && p.popcount == 1)
        expect((0 as u32).isAdditiveZero && !a.isAdditiveZero)
        expect(neg.magnitude == 42 && neg.negated == 42)
        expect(neg.distance(to: 8) == 50)
        expect(neg.advanced(by: 50) == 8)
    }
}
