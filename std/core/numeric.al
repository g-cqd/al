/// Swift-inspired zero-cost numeric protocol lattice:
/// `AdditiveArithmetic`, `Numeric`, `SignedNumeric`, `Strideable`,
/// `BinaryInteger`, `FixedWidthInteger`, `SignedInteger`, `UnsignedInteger`,
/// `FloatingPoint`, and `BinaryFloatingPoint`, plus built-in primitive conformances and
/// zero-overhead arithmetic/bit-manipulation/math methods on `u32`, `u64`, `i64`, and `f64`.
safe mod al.std.core.numeric

use al.std.core.ops
use al.std.core.literals

/// A type with values that support addition, subtraction, and an additive identity (`zero`).
pub protocol AdditiveArithmetic: Equatable {
    static fun zero() -> Self
    operator fun +(self, _ other: Self) -> Self
    operator fun -(self, _ other: Self) -> Self
}

/// A type with values that support multiplication and integer-literal initialization.
pub protocol Numeric: AdditiveArithmetic, ExpressibleByIntegerLiteral {
    associatedtype Magnitude: Comparable
    operator fun *(self, _ other: Self) -> Self
    fun magnitude() -> Magnitude
}

/// A numeric type that can represent both positive and negative values (`-x`, `abs()`).
pub protocol SignedNumeric: Numeric {
    fun negated() -> Self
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
    fun byteSwapped() -> Self
    fun leadingZeroBitCount() -> u32
    fun trailingZeroBitCount() -> u32
    fun nonzeroBitCount() -> u32
}

/// A signed integer type (`i32`, `i64`, `i128`).
pub protocol SignedInteger: BinaryInteger, SignedNumeric {}

/// An unsigned integer type (`u8`, `u16`, `u32`, `u64`, `usize`, `u128`).
pub protocol UnsignedInteger: BinaryInteger {}

/// An IEEE-754 floating-point number (`f32`, `f64`).
/// Intentionally omits `Hashable` because IEEE-754 `NaN != NaN` breaks hash/equality invariants for `Dictionary` keys.
pub protocol FloatingPoint: SignedNumeric, Strideable {
    fun isNaN() -> bool
    fun isFinite() -> bool
    fun isZero() -> bool
    fun squareRoot() -> Self
    fun rounded() -> Self
    fun floorValue() -> Self
    fun ceilValue() -> Self
}

/// A radix-2 IEEE-754 floating-point type initialized from floating-point literals.
pub protocol BinaryFloatingPoint: FloatingPoint, ExpressibleByFloatLiteral {}

extend AdditiveArithmetic {
    /// Returns `true` when this value equals `Self.zero()`.
    pub fun isAdditiveZero() -> bool
    spec { effects no_alloc, no_recursion } {
        self == Self.zero()
    }
}

extend FixedWidthInteger {
    /// Big-endian representation on little-endian hosts (byte-swapped).
    pub fun bigEndian() -> Self
    spec { effects no_alloc, no_recursion } {
        self.byteSwapped()
    }

    /// Little-endian representation (identity on Apple Silicon & x86-64).
    pub fun littleEndian() -> Self
    spec { effects no_alloc, no_recursion } {
        self
    }

    /// Returns `true` when `self` is a non-zero power of two (`(self & (self - 1)) == 0`).
    pub fun isPowerOfTwo() -> bool
    spec { effects no_alloc, no_recursion } {
        self.nonzeroBitCount() == 1
    }
}

extend u32: FixedWidthInteger, UnsignedInteger {
    pub static fun zero() -> u32
    spec { effects no_alloc, no_recursion } { 0 }

    pub static fun isSigned() -> bool
    spec { effects no_alloc, no_recursion } { false }

    pub static fun bitWidth() -> u32
    spec { effects no_alloc, no_recursion } { 32 }

    pub static fun minValue() -> u32
    spec { effects no_alloc, no_recursion } { 0 }

    pub static fun maxValue() -> u32
    spec { effects no_alloc, no_recursion } { 0xFFFF_FFFF }

    pub fun magnitude() -> u32
    spec { effects no_alloc, no_recursion } { self }

    pub fun byteSwapped() -> u32
    spec { effects no_alloc, no_recursion } {
        ((self & 0x0000_00FF) << 24)
            | ((self & 0x0000_FF00) << 8)
            | ((self >> 8) & 0x0000_FF00)
            | ((self >> 24) & 0x0000_00FF)
    }

    pub fun leadingZeroBitCount() -> u32
    spec { effects no_alloc, no_recursion } {
        if self == 0 { return 32 }
        var x: u32 = self
        var n: u32 = 0
        if (x & 0xFFFF_0000) == 0 {
            n = n +% 16
            x = x << 16
        }
        if (x & 0xFF00_0000) == 0 {
            n = n +% 8
            x = x << 8
        }
        if (x & 0xF000_0000) == 0 {
            n = n +% 4
            x = x << 4
        }
        if (x & 0xC000_0000) == 0 {
            n = n +% 2
            x = x << 2
        }
        if (x & 0x8000_0000) == 0 { n = n +% 1 }
        n
    }

    pub fun trailingZeroBitCount() -> u32
    spec { effects no_alloc, no_recursion } {
        if self == 0 { return 32 }
        var x: u32 = self
        var n: u32 = 0
        if (x & 0x0000_FFFF) == 0 {
            n = n +% 16
            x = x >> 16
        }
        if (x & 0x0000_00FF) == 0 {
            n = n +% 8
            x = x >> 8
        }
        if (x & 0x0000_000F) == 0 {
            n = n +% 4
            x = x >> 4
        }
        if (x & 0x0000_0003) == 0 {
            n = n +% 2
            x = x >> 2
        }
        if (x & 0x0000_0001) == 0 { n = n +% 1 }
        n
    }

    pub fun nonzeroBitCount() -> u32
    spec { effects no_alloc, no_recursion } {
        var x: u32 = self -% ((self >> 1) & 0x5555_5555)
        x = (x & 0x3333_3333) +% ((x >> 2) & 0x3333_3333)
        (((x +% (x >> 4)) & 0x0F0F_0F0F) *% 0x0101_0101) >> 24
    }
}

extend u64: FixedWidthInteger, UnsignedInteger {
    pub static fun zero() -> u64
    spec { effects no_alloc, no_recursion } { 0 }

    pub static fun isSigned() -> bool
    spec { effects no_alloc, no_recursion } { false }

    pub static fun bitWidth() -> u32
    spec { effects no_alloc, no_recursion } { 64 }

    pub static fun minValue() -> u64
    spec { effects no_alloc, no_recursion } { 0 }

    pub static fun maxValue() -> u64
    spec { effects no_alloc, no_recursion } { 0xFFFF_FFFF_FFFF_FFFF }

    pub fun magnitude() -> u64
    spec { effects no_alloc, no_recursion } { self }

    pub fun byteSwapped() -> u64
    spec { effects no_alloc, no_recursion } {
        let lo: u64 = ((self & 0xFFFF_FFFF) as u32).byteSwapped() as u64
        let hi: u64 = (((self >> 32) & 0xFFFF_FFFF) as u32).byteSwapped() as u64
        (lo << 32) | hi
    }

    pub fun leadingZeroBitCount() -> u32
    spec { effects no_alloc, no_recursion } {
        let hi: u32 = ((self >> 32) & 0xFFFF_FFFF) as u32
        if hi != 0 { return hi.leadingZeroBitCount() }
        32 +% ((self & 0xFFFF_FFFF) as u32).leadingZeroBitCount()
    }

    pub fun trailingZeroBitCount() -> u32
    spec { effects no_alloc, no_recursion } {
        let lo: u32 = (self & 0xFFFF_FFFF) as u32
        if lo != 0 { return lo.trailingZeroBitCount() }
        32 +% (((self >> 32) & 0xFFFF_FFFF) as u32).trailingZeroBitCount()
    }

    pub fun nonzeroBitCount() -> u32
    spec { effects no_alloc, no_recursion } {
        let lo: u32 = (self & 0xFFFF_FFFF) as u32
        let hi: u32 = ((self >> 32) & 0xFFFF_FFFF) as u32
        lo.nonzeroBitCount() +% hi.nonzeroBitCount()
    }
}

extend i64: FixedWidthInteger, SignedInteger {
    pub static fun zero() -> i64
    spec { effects no_alloc, no_recursion } { 0 }

    pub static fun isSigned() -> bool
    spec { effects no_alloc, no_recursion } { true }

    pub static fun bitWidth() -> u32
    spec { effects no_alloc, no_recursion } { 64 }

    pub static fun minValue() -> i64
    spec { effects no_alloc, no_recursion } { -9_223_372_036_854_775_807 - 1 }

    pub static fun maxValue() -> i64
    spec { effects no_alloc, no_recursion } { 9_223_372_036_854_775_807 }

    pub fun negated() -> i64
    spec { effects no_alloc, no_recursion } {
        0 -% self
    }

    pub fun magnitude() -> u64
    spec { effects no_alloc, no_recursion } {
        self < 0 ? (0 -% (self as u64)) : (self as u64)
    }

    pub fun byteSwapped() -> i64
    spec { effects no_alloc, no_recursion } {
        (self as u64).byteSwapped() as i64
    }

    pub fun leadingZeroBitCount() -> u32
    spec { effects no_alloc, no_recursion } {
        (self as u64).leadingZeroBitCount()
    }

    pub fun trailingZeroBitCount() -> u32
    spec { effects no_alloc, no_recursion } {
        (self as u64).trailingZeroBitCount()
    }

    pub fun nonzeroBitCount() -> u32
    spec { effects no_alloc, no_recursion } {
        (self as u64).nonzeroBitCount()
    }

    pub fun distance(to other: i64) -> i64
    spec { effects no_alloc, no_recursion } {
        other -% self
    }

    pub fun advanced(by n: i64) -> i64
    spec { effects no_alloc, no_recursion } {
        self +% n
    }
}

extend f64: BinaryFloatingPoint {
    pub static fun zero() -> f64
    spec { effects no_alloc, no_recursion } { 0.0 }
    pub fun negated() -> f64
    spec { effects no_alloc, no_recursion } { -self }

    pub fun magnitude() -> f64
    spec { effects no_alloc, no_recursion } { self < 0.0 ? -self : self }

    pub fun isNaN() -> bool
    spec { effects no_alloc, no_recursion } { self != self }

    pub fun isZero() -> bool
    spec { effects no_alloc, no_recursion } { self == 0.0 }

    pub fun isFinite() -> bool
    spec { effects no_alloc, no_recursion } { (self - self) == 0.0 }

    pub fun distance(to other: f64) -> f64
    spec { effects no_alloc, no_recursion } { other - self }

    pub fun advanced(by n: f64) -> f64
    spec { effects no_alloc, no_recursion } { self + n }
}

suite "Wave 3 Numeric Protocol Lattice (FixedWidthInteger, SignedInteger, UnsignedInteger, BinaryFloatingPoint)" {
    test "u32, u64, i64 FixedWidthInteger byteSwapped, bit counts & power-of-two checks" {
        let a: u32 = 0x1234_5678
        let b: u64 = 0x0102_0304_0506_0708
        let p: u64 = 256
        let neg: i64 = -42
        a.byteSwapped() == 0x7856_3412
            && b.byteSwapped() == 0x0807_0605_0403_0201
            && a.bigEndian() == 0x7856_3412
            && a.littleEndian() == a
            && p.isPowerOfTwo()
            && !(255 as u64).isPowerOfTwo()
            && p.leadingZeroBitCount() == 55
            && p.trailingZeroBitCount() == 8
            && p.nonzeroBitCount() == 1
            && neg.magnitude() == 42
            && neg.distance(to: 8) == 50
            && neg.advanced(by: 50) == 8
    }

    test "f64 BinaryFloatingPoint methods (magnitude, negated, isFinite, isZero, distance, advanced)" {
        let x: f64 = -3.5
        x.magnitude() == 3.5
            && x.negated() == 3.5
            && x.isFinite()
            && !x.isNaN()
            && (0.0 as f64).isZero()
            && x.distance(to: 1.5) == 5.0
            && x.advanced(by: 5.0) == 1.5
    }
}
