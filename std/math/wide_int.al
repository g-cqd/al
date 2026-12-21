/// 128-bit integers (`u128`, `i128`) and exact integer constants.
///
/// Integer literals and literal-only expressions are exact (up to 256 bits) and must fit the type of their use:
/// `(1 << 64) - 1` is `u64.max`, `1 << 100` needs a `u128`, and `let x: u8 = 256` is a compile error.
/// `FormalSAT` reasons about `u128`/`i128` exactly, as 128-bit bit-vectors.
proven mod al.std.math.wide_int

/// A pair carrying an 8-bit tag alongside a 128-bit payload to verify 16-byte alignment in struct layout.
pub struct TaggedU128: Sendable {
    /// Leading 8-bit discriminant tag stored before the 16-byte aligned payload.
    pub let tag: u8
    /// Unsigned 128-bit payload value.
    pub let value: u128
}

/// Full 64 x 64 -> 128-bit product of two `u64` values; never overflows.
///
/// ```al
/// let p: u128 = mulWide(3, 4)
/// p == 12
/// ```
///
/// @param a First factor.
/// @param b Second factor.
/// @returns The exact product `a * b` as a `u128`.
pub fun mulWide(_ a: u64, _ b: u64) -> u128
spec {
    ensures result <= 340282366920938463426481119284349108225
} {
    let x: u128 = a as u128
    let y: u128 = b as u128
    x * y
}

/// The high 64 bits of a `u128`.
///
/// @param v Input 128-bit unsigned integer.
/// @returns Upper 64 bits `v >> 64`.
pub fun high64(_ v: u128) -> u64
spec {
    ensures (result as u128) == v >> 64
} {
    (v >> 64) as u64
}

/// The low 64 bits of a `u128` (truncating cast).
///
/// @param v Input 128-bit unsigned integer.
/// @returns Lower 64 bits `v & 0xFFFF_FFFF_FFFF_FFFF`.
pub fun low64(_ v: u128) -> u64
spec {
    ensures (result as u128) == v & 0xFFFF_FFFF_FFFF_FFFF
} {
    v as u64
}

/// Truncating signed 128-bit division with the two trapping cases ruled out by the contract.
///
/// @param a Signed 128-bit dividend.
/// @param b Signed 128-bit non-zero divisor.
/// @returns Truncating quotient `a / b`.
pub fun divI128(_ a: i128, by b: i128) -> i128
spec {
    requires b != 0
    requires a != -(1 << 127) || b != -1
} {
    a / b
}

/// Unsigned 128-bit saturating addition.
///
/// @param a First addend.
/// @param b Second addend.
/// @returns `a + b` clamped to `u128.max`.
pub fun addSatU128(_ a: u128, _ b: u128) -> u128
spec {
    ensures result >= a
    ensures result >= b
} {
    a +| b
}

/// Signed 128-bit saturating multiplication.
///
/// @param a First factor.
/// @param b Second factor.
/// @returns `a * b` clamped to `i128.min ... i128.max`.
pub fun mulSatI128(_ a: i128, _ b: i128) -> i128
spec {
    effects no_alloc, no_recursion
} {
    a *| b
}

suite "128-bit integers and exact constants" {
    test "u64 x u64 widening multiply keeps every bit" {
        let p: u128 = mulWide(0xFFFF_FFFF_FFFF_FFFF, 0xFFFF_FFFF_FFFF_FFFF)
        expect(high64(p) == 0xFFFF_FFFF_FFFF_FFFE)
        expect(low64(p) == 1)
    }

    test "literals beyond 64 bits are exact" {
        let big: u128 = 1267650600228229401496703205376
        let casted: u128 = (1 << 100) as u128
        expect(big == 1 << 100)
        expect(big == casted)
        expect(high64(big) == 1 << 36)
        expect(low64(big) == 0)
    }

    test "i128 extremes, casts, signed division, and saturating multiplication" {
        let minV: i128 = -170141183460469231731687303715884105728
        let maxV: i128 = (1 << 127) - 1
        let castMin: i128 = (-170141183460469231731687303715884105728) as i128
        expect(divI128(minV, by: 2) == -85070591730234615865843651857942052864)
        expect(divI128(-7, by: 2) == -3)
        expect(castMin == minV)
        expect(mulSatI128(maxV, 2) == maxV)
        expect(mulSatI128(maxV, -2) == minV)
        expect(mulSatI128(minV, 2) == minV)
    }

    test "u128 saturating add and 16-byte aligned struct field" {
        let top: u128 = (1 << 128) - 1
        let item = TaggedU128(tag: 7, value: (1 << 100) + 42)
        expect(addSatU128(top, 1) == top)
        expect(item.tag == 7)
        expect(high64(item.value) == 1 << 36)
        expect(low64(item.value) == 42)
    }

    test "constant expressions fold exactly before narrowing" {
        let allOnes: u64 = (1 << 64) - 1
        let top: u128 = (1 << 128) - 1
        expect(allOnes == 0xFFFF_FFFF_FFFF_FFFF)
        expect(high64(top) == allOnes)
        expect(low64(top) == allOnes)
    }
}
