/// C11-Seed-Safe Shared Formal TCB: Overflow-Checked 64-Bit Integer Arithmetic (`proven mod`).
///
/// Strictly C11-seed-safe (`pub static fun`, zero `use al.std.*`, zero `Span=[...]`, unsigned wrap-and-cast
/// so generated C11 has zero signed-overflow UB under `clang -std=c11 -Wpedantic -fsanitize=undefined`).
proven mod compiler.tcb.checked_math

/// Zero-allocation overflow-checked `i64` arithmetic primitives for TCB proof checkers.
pub struct TcbCheckedI64 {
    /// Canonical `i64.max` (`9_223_372_036_854_775_807`).
    pub static fun maxI64() -> i64
    spec { effects no_alloc, no_recursion } { 9_223_372_036_854_775_807 }

    /// Canonical `i64.min` (`-9_223_372_036_854_775_808`).
    pub static fun minI64() -> i64
    spec { effects no_alloc, no_recursion } { (0x8000_0000_0000_0000 as u64) as i64 }

    /// Magnitude `|a|` as exact `u64` (handles `i64.min` -> `2^63` without UB).
    pub static fun absU64(_ a: i64) -> u64
    spec { effects no_alloc, no_recursion } {
        let ua = a as u64
        a < 0 ? (0 -% ua) : ua
    }

    /// Exact unsigned `u64 * u64 -> high 64 bits` via 32-bit limbs (zero overflow).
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

    /// Overflow-checked `a + b` using unsigned wrap; clears `ok[0] = 0` on signed 64-bit overflow.
    pub static fun add(_ a: i64, _ b: i64, ok: inout Span<u32>) -> i64
    spec { effects no_alloc, no_recursion; requires ok.count >= 1 } {
        let sum = ((a as u64) +% (b as u64)) as i64
        if (b > 0 && sum < a) || (b < 0 && sum > a) {
            ok[0] = 0
            return 0
        }
        sum
    }

    /// Overflow-checked `a - b` using unsigned wrap; clears `ok[0] = 0` on signed 64-bit overflow.
    pub static fun sub(_ a: i64, _ b: i64, ok: inout Span<u32>) -> i64
    spec { effects no_alloc, no_recursion; requires ok.count >= 1 } {
        let diff = ((a as u64) -% (b as u64)) as i64
        if (b < 0 && diff < a) || (b > 0 && diff > a) {
            ok[0] = 0
            return 0
        }
        diff
    }

    /// Overflow-checked `a * b` via exact 128-bit magnitude check; clears `ok[0] = 0` on overflow.
    pub static fun mul(_ a: i64, _ b: i64, ok: inout Span<u32>) -> i64
    spec { effects no_alloc, no_recursion; requires ok.count >= 1 } {
        if a == 0 || b == 0 {
            return 0
        }
        let neg: bool = (a < 0) != (b < 0)
        let ua: u64 = TcbCheckedI64.absU64(a)
        let ub: u64 = TcbCheckedI64.absU64(b)
        let hi: u64 = TcbCheckedI64.mulU64Hi(ua, ub)
        let lo: u64 = ua *% ub
        let maxMag: u64 = neg ? 0x8000_0000_0000_0000 : 0x7FFF_FFFF_FFFF_FFFF
        if hi != 0 || lo > maxMag {
            ok[0] = 0
            return 0
        }
        neg ? ((0 -% lo) as i64) : (lo as i64)
    }
}

test "TcbCheckedI64 catches signed 64-bit add/sub/mul overflow fail-closed" {
    var ok = Span<u32>(stack: 1)
    ok[0] = 1
    expect(TcbCheckedI64.add(10, 32, &ok) == 42 && ok[0] == 1)
    let _ovA: i64 = TcbCheckedI64.add(TcbCheckedI64.maxI64(), 1, &ok)
    expect(ok[0] == 0)

    ok[0] = 1
    let _ovS: i64 = TcbCheckedI64.sub(TcbCheckedI64.minI64(), 1, &ok)
    expect(ok[0] == 0)

    ok[0] = 1
    expect(TcbCheckedI64.mul(-7, 6, &ok) == -42 && ok[0] == 1)
    let _ovM: i64 = TcbCheckedI64.mul(1_000_000_000_000, 10_000_000, &ok)
    expect(ok[0] == 0)
}
