/// Overflow-checked integer and exact rational arithmetic for formal proof engines (`proven mod`, `no_alloc`, `no_recursion`).
///
/// Eliminates silent 64-bit wrapping (`+%`, `-%`, `*%`) in `SimplexLra`, `Rational`, `IeeeFp`, and `SpecVerifier`:
/// every arithmetic operation returns an explicit `valid: bool` overflow flag, and 128-bit cross-product comparison
/// (`cmpProduct128`) compares arbitrary `i64 × i64` products without overflow.
///
/// ```al
/// let ok: CheckedI64 = CheckedI64.mul(1_000_000_000_000, 10_000_000)
/// expect(!ok.valid)
/// let safe: CheckedI64 = CheckedI64.add(10, 32)
/// expect(safe.valid && safe.value == 42)
/// ```
proven mod al.std.formal.checked_math

use al.std.core.ops

/// Result of an overflow-checked signed 64-bit operation (`valid == false` on any overflow).
pub struct CheckedI64: Equatable, Hashable, Sendable {
    /// Computed result when `valid == true` (`0` on overflow).
    pub let value: i64
    /// `true` iff the exact mathematical result fits in `i64` (`[i64.min, i64.max]`).
    pub let valid: bool

    /// Canonical `i64.max` (`9_223_372_036_854_775_807`).
    pub static let maxVal: i64 = 9_223_372_036_854_775_807
    /// Canonical `i64.min` (`-9_223_372_036_854_775_808`).
    pub static let minVal: i64 = -9_223_372_036_854_775_807 -% 1

    /// Returns exact `a + b` or `valid = false` on signed 64-bit overflow.
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun add(_ a: i64, _ b: i64) -> CheckedI64
    spec { effects no_alloc, no_recursion } {
        if b > 0 && a > CheckedI64.maxVal -% b {
            return CheckedI64(value: 0, valid: false)
        }
        if b < 0 && a < CheckedI64.minVal -% b {
            return CheckedI64(value: 0, valid: false)
        }
        CheckedI64(value: a +% b, valid: true)
    }

    /// Returns exact `a - b` or `valid = false` on signed 64-bit overflow.
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun sub(_ a: i64, _ b: i64) -> CheckedI64
    spec { effects no_alloc, no_recursion } {
        if b < 0 && a > CheckedI64.maxVal +% b {
            return CheckedI64(value: 0, valid: false)
        }
        if b > 0 && a < CheckedI64.minVal +% b {
            return CheckedI64(value: 0, valid: false)
        }
        CheckedI64(value: a -% b, valid: true)
    }

    /// Returns exact `-a` or `valid = false` when `a == i64.min`.
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun neg(_ a: i64) -> CheckedI64
    spec { effects no_alloc, no_recursion } {
        if a == CheckedI64.minVal {
            return CheckedI64(value: 0, valid: false)
        }
        CheckedI64(value: 0 -% a, valid: true)
    }

    /// Exact unsigned `u64 × u64 -> (hi, lo)` 128-bit product via 32-bit limbs (zero overflow).
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun mulU64Hi(_ a: u64, _ b: u64) -> u64
    spec { effects no_alloc, no_recursion } {
        let aLo: u64 = a & 0xFFFF_FFFF
        let aHi: u64 = a >> 32
        let bLo: u64 = b & 0xFFFF_FFFF
        let bHi: u64 = b >> 32
        let p0: u64 = aLo *% bLo
        let p1: u64 = aLo *% bHi
        let p2: u64 = aHi *% bLo
        let p3: u64 = aHi *% bHi
        let mid: u64 = (p0 >> 32) +% (p1 & 0xFFFF_FFFF) +% (p2 & 0xFFFF_FFFF)
        p3 +% (p1 >> 32) +% (p2 >> 32) +% (mid >> 32)
    }

    /// Magnitude `|a|` as `u64` (exact even for `a == i64.min` → `2^63`).
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun absU64(_ a: i64) -> u64
    spec { effects no_alloc, no_recursion } {
        a < 0 ? (0 -% (a as u64)) : (a as u64)
    }

    /// Returns exact `a * b` or `valid = false` on signed 64-bit overflow (128-bit exact check).
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun mul(_ a: i64, _ b: i64) -> CheckedI64
    spec { effects no_alloc, no_recursion } {
        if a == 0 || b == 0 {
            return CheckedI64(value: 0, valid: true)
        }
        let negRes: bool = (a < 0) != (b < 0)
        let ua: u64 = CheckedI64.absU64(a)
        let ub: u64 = CheckedI64.absU64(b)
        if CheckedI64.mulU64Hi(ua, ub) != 0 {
            return CheckedI64(value: 0, valid: false)
        }
        let lo: u64 = ua *% ub
        if negRes {
            if lo > 0x8000_0000_0000_0000 {
                return CheckedI64(value: 0, valid: false)
            }
            return CheckedI64(value: (0 -% lo) as i64, valid: true)
        }
        if lo > 0x7FFF_FFFF_FFFF_FFFF {
            return CheckedI64(value: 0, valid: false)
        }
        CheckedI64(value: lo as i64, valid: true)
    }

    /// Exact overflow-free comparison of `a * b` vs `c * d` over `ℤ` for any `a, c: i64` and positive `b, d > 0`.
    /// Returns `-1` if `a*b < c*d`, `0` if equal, `1` if `a*b > c*d` (never overflows `i64`!).
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun cmpSignedPosProducts(_ a: i64, _ b: i64, _ c: i64, _ d: i64) -> i32
    spec {
        effects no_alloc, no_recursion
        requires b > 0 && d > 0
        ensures result >= -1 && result <= 1
    } {
        if a < 0 && c >= 0 {
            return -1
        }
        if a >= 0 && c < 0 {
            return 1
        }
        let ua: u64 = CheckedI64.absU64(a)
        let ub = b as u64
        let uc: u64 = CheckedI64.absU64(c)
        let ud = d as u64
        let hiL: u64 = CheckedI64.mulU64Hi(ua, ub)
        let loL: u64 = ua *% ub
        let hiR: u64 = CheckedI64.mulU64Hi(uc, ud)
        let loR: u64 = uc *% ud
        var magCmp: i32 = 0
        if hiL < hiR || (hiL == hiR && loL < loR) {
            magCmp = -1
        } else if hiL > hiR || loL > loR {
            magCmp = 1
        }
        a < 0 ? (0 -% magCmp) : magCmp
    }
}

/// Saturating unsigned 64-bit arithmetic helpers for conservative upper-bound calculations (`IeeeFp`, budgets).
pub struct CheckedU64: Sendable {
    /// Saturating `a + b` (clamps at `u64.max` instead of wrapping to `0`).
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun addSat(_ a: u64, _ b: u64) -> u64
    spec { effects no_alloc, no_recursion } {
        let maxU: u64 = 0xFFFF_FFFF_FFFF_FFFF
        b > maxU -% a ? maxU : (a +% b)
    }

    /// Conservative ceiling division `ceil(x / 2^sh)` without `u64` wraparound (`x == u64.max` never wraps to `0`!).
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun ceilShiftRight(_ x: u64, shift: u32) -> u64
    spec { effects no_alloc, no_recursion } {
        if shift == 0 {
            return x
        }
        if shift >= 64 {
            return x == 0 ? 0 : 1
        }
        let sh = shift as u64
        let mask: u64 = ((1 as u64) << sh) -% 1
        let q: u64 = x >> sh
        (x & mask) != 0 ? (q +% 1) : q
    }
}

#assert(reflect.sizeOf(CheckedI64) == 16)
#assert(reflect.alignOf(CheckedI64) == 8)
#assert(reflect.hasField(CheckedI64, "value"))
#assert(reflect.hasField(CheckedI64, "valid"))
#assert(reflect.isValueType(CheckedI64))
#assert(!reflect.isLinear(CheckedI64))

suite "al.std.formal.checked_math — Exact CheckedI64, 128-Bit Cross-Product Compare & CheckedU64" {
    test "CheckedI64 detects all boundary overflows while staying exact on valid extremes" {
        let maxI: i64 = CheckedI64.maxVal
        let minI: i64 = CheckedI64.minVal
        expect(!CheckedI64.add(maxI, 1).valid && !CheckedI64.add(minI, -1).valid)
        expect(CheckedI64.add(maxI, -1).valid && CheckedI64.add(maxI, -1).value == maxI -% 1)
        expect(!CheckedI64.sub(minI, 1).valid && !CheckedI64.sub(maxI, -1).valid)
        expect(!CheckedI64.neg(minI).valid && CheckedI64.neg(-42).value == 42)
        expect(!CheckedI64.mul(1_000_000_000_000, 18_446_744).valid)
        expect(!CheckedI64.mul(minI, -1).valid)
        let exactMin: CheckedI64 = CheckedI64.mul(-4_294_967_296, 2_147_483_648)
        expect(exactMin.valid && exactMin.value == minI)
    }

    test "cmpSignedPosProducts compares >64-bit cross-products exactly without overflow" {
        // 1e12 / (3e12 + 1) < 2e12 / (3e12 + 3) — previously wrapped in 64-bit Rational.cmp!
        expect(CheckedI64.cmpSignedPosProducts(1_000_000_000_000, 3_000_000_000_003, 2_000_000_000_000, 3_000_000_000_001) == -1)
        expect(CheckedI64.cmpSignedPosProducts(-1_000_000_000_000, 3_000_000_000_003, -2_000_000_000_000, 3_000_000_000_001) == 1)
        expect(CheckedI64.cmpSignedPosProducts(CheckedI64.minVal, CheckedI64.maxVal, CheckedI64.minVal, CheckedI64.maxVal) == 0)
    }

    test "CheckedU64.addSat and ceilShiftRight never wrap u64.max to 0" {
        let maxU: u64 = 0xFFFF_FFFF_FFFF_FFFF
        expect(CheckedU64.addSat(maxU, 10) == maxU)
        expect(CheckedU64.ceilShiftRight(maxU, shift: 11) == 0x0020_0000_0000_0000)
        expect(CheckedU64.ceilShiftRight(0, shift: 11) == 0)
        expect(CheckedU64.ceilShiftRight(1, shift: 11) == 1)
    }
}
