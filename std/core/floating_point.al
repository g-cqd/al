/// IEEE-754 floating-point extensions (`f32`, `f64`) conforming to `BinaryFloatingPoint` / `FloatingPoint`.
///
/// ```al
/// let x: f64 = -3.5
/// expect(x.magnitude == 3.5 && x.negated == 3.5 && x.isFinite)
/// expect(x.distance(to: 1.5) == 5.0)
/// ```
proven mod al.std.core.floating_point

use al.std.core.numeric

extend f64: BinaryFloatingPoint {
    /// Additive identity `0.0`.
    pub static fun zero() -> f64
    spec { effects no_alloc, no_recursion } { 0.0 }

    /// Arithmetic negation (`-self`).
    pub var negated: f64 spec { effects no_alloc, no_recursion } { -self }

    /// Non-negative absolute value (`|self|`).
    pub var magnitude: f64 spec { effects no_alloc, no_recursion } { self < 0.0 ? -self : self }

    /// `true` when `self` is IEEE-754 NaN.
    pub var isNaN: bool spec { effects no_alloc, no_recursion } { self != self }

    /// `true` when `self` equals `+0.0` or `-0.0`.
    pub var isZero: bool spec { effects no_alloc, no_recursion } { self == 0.0 }

    /// `true` when `self` is neither infinite nor NaN.
    pub var isFinite: bool spec { effects no_alloc, no_recursion } { (self - self) == 0.0 }

    /// Returns the signed distance from `self` to `other` (`other - self`).
    pub fun distance(to other: f64) -> f64
    spec { effects no_alloc, no_recursion } { other - self }

    /// Returns `self` offset by `n` (`self + n`).
    pub fun advanced(by n: f64) -> f64
    spec { effects no_alloc, no_recursion } { self + n }
}

extend f32: BinaryFloatingPoint {
    /// Additive identity `0.0`.
    pub static fun zero() -> f32
    spec { effects no_alloc, no_recursion } { 0.0 }

    /// Arithmetic negation (`-self`).
    pub var negated: f32 spec { effects no_alloc, no_recursion } { -self }

    /// Non-negative absolute value (`|self|`).
    pub var magnitude: f32 spec { effects no_alloc, no_recursion } { self < 0.0 ? -self : self }

    /// `true` when `self` is IEEE-754 NaN.
    pub var isNaN: bool spec { effects no_alloc, no_recursion } { self != self }

    /// `true` when `self` equals `+0.0` or `-0.0`.
    pub var isZero: bool spec { effects no_alloc, no_recursion } { self == 0.0 }

    /// `true` when `self` is neither infinite nor NaN.
    pub var isFinite: bool spec { effects no_alloc, no_recursion } { (self - self) == 0.0 }

    /// Returns the signed distance from `self` to `other` (`other - self`).
    pub fun distance(to other: f32) -> f32
    spec { effects no_alloc, no_recursion } { other - self }

    /// Returns `self` offset by `n` (`self + n`).
    pub fun advanced(by n: f32) -> f32
    spec { effects no_alloc, no_recursion } { self + n }
}

suite "BinaryFloatingPoint extensions on f32 and f64" {
    test "f64 and f32 magnitude, negated, isFinite, isNaN, isZero, and Strideable distance/advanced" {
        let x: f64 = -3.5
        expect(x.magnitude == 3.5)
        expect(x.negated == 3.5)
        expect(x.isFinite)
        expect(!x.isNaN)
        expect((0.0 as f64).isZero)
        expect(x.distance(to: 1.5) == 5.0 && x.advanced(by: 5.0) == 1.5)
        let y: f32 = -2.25
        expect(y.magnitude == 2.25)
        expect(y.negated == 2.25)
        expect(y.isFinite)
        expect(!y.isNaN)
        expect((0.0 as f32).isZero)
        expect(y.distance(to: 0.75) == 3.0 && y.advanced(by: 3.0) == 0.75)
    }
}
