/// IEEE-754 floating-point extensions (`f32`, `f64`) conforming to `BinaryFloatingPoint` / `FloatingPoint`.
///
/// ```al
/// let x: f64 = -3.5
/// expect(x.magnitude() == 3.5 && x.negated() == 3.5 && x.isFinite())
/// expect(x.distance(to: 1.5) == 5.0)
/// ```
proven mod al.std.core.floating_point

use al.std.core.numeric

extend f64: BinaryFloatingPoint {
    /// Returns the additive identity `0.0`.
    pub static fun zero() -> f64
    spec { effects no_alloc, no_recursion } { 0.0 }

    /// Returns the arithmetic negation (`-self`).
    pub fun negated() -> f64
    spec { effects no_alloc, no_recursion } { -self }

    /// Returns the non-negative absolute value (`|self|`).
    pub fun magnitude() -> f64
    spec { effects no_alloc, no_recursion } { self < 0.0 ? -self : self }

    /// Returns `true` when `self` is IEEE-754 NaN.
    pub fun isNaN() -> bool
    spec { effects no_alloc, no_recursion } { self != self }

    /// Returns `true` when `self` equals `+0.0` or `-0.0`.
    pub fun isZero() -> bool
    spec { effects no_alloc, no_recursion } { self == 0.0 }

    /// Returns `true` when `self` is neither infinite nor NaN.
    pub fun isFinite() -> bool
    spec { effects no_alloc, no_recursion } { (self - self) == 0.0 }

    /// Returns the signed distance from `self` to `other` (`other - self`).
    pub fun distance(to other: f64) -> f64
    spec { effects no_alloc, no_recursion } { other - self }

    /// Returns `self` offset by `n` (`self + n`).
    pub fun advanced(by n: f64) -> f64
    spec { effects no_alloc, no_recursion } { self + n }
}

extend f32: BinaryFloatingPoint {
    /// Returns the additive identity `0.0`.
    pub static fun zero() -> f32
    spec { effects no_alloc, no_recursion } { 0.0 }

    /// Returns the arithmetic negation (`-self`).
    pub fun negated() -> f32
    spec { effects no_alloc, no_recursion } { -self }

    /// Returns the non-negative absolute value (`|self|`).
    pub fun magnitude() -> f32
    spec { effects no_alloc, no_recursion } { self < 0.0 ? -self : self }

    /// Returns `true` when `self` is IEEE-754 NaN.
    pub fun isNaN() -> bool
    spec { effects no_alloc, no_recursion } { self != self }

    /// Returns `true` when `self` equals `+0.0` or `-0.0`.
    pub fun isZero() -> bool
    spec { effects no_alloc, no_recursion } { self == 0.0 }

    /// Returns `true` when `self` is neither infinite nor NaN.
    pub fun isFinite() -> bool
    spec { effects no_alloc, no_recursion } { (self - self) == 0.0 }

    /// Returns the signed distance from `self` to `other` (`other - self`).
    pub fun distance(to other: f32) -> f32
    spec { effects no_alloc, no_recursion } { other - self }

    /// Returns `self` offset by `n` (`self + n`).
    pub fun advanced(by n: f32) -> f32
    spec { effects no_alloc, no_recursion } { self + n }
}

suite "BinaryFloatingPoint extensions on f32 and f64" {
    test "f64 and f32 magnitude, negated, isFinite, isZero, distance, advanced" {
        let x: f64 = -3.5
        let y: f32 = -2.25
        expect(x.magnitude() == 3.5)
        expect(x.negated() == 3.5)
        expect(x.isFinite())
        expect(!x.isNaN())
        expect((0.0 as f64).isZero())
        expect(x.distance(to: 1.5) == 5.0)
        expect(x.advanced(by: 5.0) == 1.5)
        expect(y.magnitude() == 2.25)
        expect(y.negated() == 2.25)
        expect(y.isFinite())
        expect(!y.isNaN())
        expect((0.0 as f32).isZero())
    }
}
