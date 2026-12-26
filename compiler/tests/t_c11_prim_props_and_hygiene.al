/// E2E Parity Suite — `BS13-C2` Hygienic Declarative Macros & ISO C11 Primitive Properties (`t724`).
///
/// Verified identically under BOTH:
/// 1. LLVM `-O2` & `--sanitize=all` (`al test --auto --sanitize=all`), AND
/// 2. ISO C11 (`al emit-c` + `clang -std=c11 -Wpedantic -Wall -Wextra -Werror -fsanitize=address,undefined -lm`).
proven mod compiler.tests.t_c11_prim_props_and_hygiene

/// Helper struct with a `.tmp` field to prove hygienic macro mangling never renames member accesses.
pub struct PairTmp {
    pub let tmp: i64
}

/// Declarative macro with an internal `let tmp` binding — hygienically mangled to `__al_m_<id>_tmp`.
macro addDouble(x, dst) = { let tmp: i64 = x *% 2; dst = tmp +% 5 }

/// Declarative macro verifying `.tmp` member access is untouched while local `let tmp` is mangled.
macro addWithField(p, dst) = { let tmp: i64 = p.tmp *% 3; dst = tmp +% 1 }

/// Verifies caller's `let tmp: i64 = 99` is completely immune to macro-internal `let tmp` bindings.
pub fun runHygieneCheck(_ x: i64) -> i64
spec { effects no_alloc, no_recursion } {
    let tmp: i64 = 99
    var outA: i64 = 0
    var outB: i64 = 0
    #addDouble(x, outA)
    let box = PairTmp(tmp: 7)
    #addWithField(box, outB)
    // tmp == 99, outA == x*2 + 5, outB == 7*3 + 1 == 22
    tmp +% outA +% outB
}

/// Verifies `.bitPattern` and `.abs` on `f32` and `f64`.
pub fun verifyFloatProps() -> bool
spec { effects no_alloc, no_recursion } {
    let fNeg: f32 = -1.5
    let dNeg: f64 = -2.25
    fNeg.bitPattern == 0xBFC0_0000
        && dNeg.bitPattern == 0xC002_0000_0000_0000
        && fNeg.abs.bitPattern == 0x3FC0_0000
        && dNeg.abs.bitPattern == 0x4002_0000_0000_0000
}

/// Verifies `.popcount`, `.leadingZeros`, `.trailingZeros`, `.byteSwapped` on `u32`.
pub fun verifyU32Props() -> bool
spec { effects no_alloc, no_recursion } {
    let v: u32 = 0x1234_5678
    let z: u32 = 0
    v.popcount == 13 && z.popcount == 0
        && v.leadingZeros == 3 && z.leadingZeros == 32
        && v.trailingZeros == 3 && z.trailingZeros == 32
        && v.byteSwapped == 0x7856_3412
}

/// Verifies `.popcount`, `.leadingZeros`, `.trailingZeros`, `.byteSwapped` on `u64`.
pub fun verifyU64Props() -> bool
spec { effects no_alloc, no_recursion } {
    let v: u64 = 0x0123_4567_89AB_CDEF
    let z: u64 = 0
    v.popcount == 32 && z.popcount == 0
        && v.leadingZeros == 7 && z.leadingZeros == 64
        && v.trailingZeros == 0 && z.trailingZeros == 64
        && v.byteSwapped == 0xEFCD_AB89_6745_2301
}

pub fun verifyPrimProps() -> u64
spec { effects no_alloc, no_recursion } {
    (verifyFloatProps() && verifyU32Props() && verifyU64Props()) ? 1 : 0
}

pub fun main() -> i32 {
    let hygOk: bool = runHygieneCheck(10) == 146
    let primOk: bool = verifyPrimProps() == 1
    (hygOk && primOk) ? 0 : 1
}

test "t724: hygienic declarative macros preserve caller locals & .tmp fields, and C11/LLVM primitive properties match" {
    expect(runHygieneCheck(10) == 146)
    expect(runHygieneCheck(0) == 126)
    expect(verifyPrimProps() == 1)
}
