/// IEEE-754 floating-point extensions (`f32`, `f64`) conforming to `BinaryFloatingPoint` / `FloatingPoint`.
safe mod al.std.core.floating_point

use al.std.core.numeric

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

extend f32: BinaryFloatingPoint {
    pub static fun zero() -> f32
    spec { effects no_alloc, no_recursion } { 0.0 }

    pub fun negated() -> f32
    spec { effects no_alloc, no_recursion } { -self }

    pub fun magnitude() -> f32
    spec { effects no_alloc, no_recursion } { self < 0.0 ? -self : self }

    pub fun isNaN() -> bool
    spec { effects no_alloc, no_recursion } { self != self }

    pub fun isZero() -> bool
    spec { effects no_alloc, no_recursion } { self == 0.0 }

    pub fun isFinite() -> bool
    spec { effects no_alloc, no_recursion } { (self - self) == 0.0 }

    pub fun distance(to other: f32) -> f32
    spec { effects no_alloc, no_recursion } { other - self }

    pub fun advanced(by n: f32) -> f32
    spec { effects no_alloc, no_recursion } { self + n }
}

suite "BinaryFloatingPoint extensions on f32 and f64" {
    test "f64 and f32 magnitude, negated, isFinite, isZero, distance, advanced" {
        let x: f64 = -3.5
        let y: f32 = -2.25
        x.magnitude() == 3.5
            && x.negated() == 3.5
            && x.isFinite()
            && !x.isNaN()
            && (0.0 as f64).isZero()
            && x.distance(to: 1.5) == 5.0
            && x.advanced(by: 5.0) == 1.5
            && y.magnitude() == 2.25
            && y.negated() == 2.25
            && y.isFinite()
            && !y.isNaN()
            && (0.0 as f32).isZero()
    }
}
