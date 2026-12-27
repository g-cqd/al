/// Formally verified AX-1 bitvector proof-optimization queries over `SemTnum` slots (`proven`, RT-AX-1A hardened).
///
/// Every arithmetic, shift, and `zext` query is **exact-width and signedness-parameterized** (`bw ∈ {8, 16, 32, 64}`)
/// over the 4-word `AbstractBV` (`[lo, hi, value, mask]`) layout defined in `bootstrap.semir.verify_tnum`.
proven mod compiler.semir.verify_facts

use compiler.semir.types

/// Width- and signedness-exact O(1) proof queries over `AbstractBV` slots (`proven`).
pub struct SemProofFacts {
    /// Returns exact integer bit width (`8`/`16`/`32`/`64`, or `0` for non-integer `SemType`).
    pub static fun bitWidthForType(_ typeID: u32) -> u8
    spec {
        effects no_alloc, no_recursion
        ensures result == 0 || result == 8 || result == 16 || result == 32 || result == 64
    } {
        if typeID == SemType.typeU8 || typeID == SemType.typeI8 {
            return 8
        }
        if typeID == SemType.typeU16 || typeID == SemType.typeI16 {
            return 16
        }
        if typeID == SemType.typeU32 || typeID == SemType.typeI32 {
            return 32
        }
        if typeID == SemType.typeU64 || typeID == SemType.typeI64 || typeID == SemType.typeUsize {
            return 64
        }
        0
    }

    /// Returns `true` iff `typeID` is a signed integer `SemType` (`i8`/`i16`/`i32`/`i64`).
    pub static fun isSignedType(_ typeID: u32) -> bool
    spec {
        effects no_alloc, no_recursion
    } {
        typeID == SemType.typeI8 || typeID == SemType.typeI16
            || typeID == SemType.typeI32 || typeID == SemType.typeI64
    }
    /// Maximum unsigned value for integer width `bw ∈ {8, 16, 32, 64}` (`0` otherwise).
    pub static fun uMaxForWidth(_ bw: u8) -> u64
    spec {
        effects no_alloc, no_recursion
    } {
        if bw == 8 {
            return 0xFF
        }
        if bw == 16 {
            return 0xFFFF
        }
        if bw == 32 {
            return 0xFFFF_FFFF
        }
        if bw == 64 {
            return 0xFFFF_FFFF_FFFF_FFFF
        }
        0
    }

    /// Maximum non-negative signed value (`2^(bw-1) - 1`) for width `bw ∈ {8, 16, 32, 64}` (`0` otherwise).
    pub static fun sMaxForWidth(_ bw: u8) -> u64
    spec {
        effects no_alloc, no_recursion
    } {
        if bw == 8 {
            return 0x7F
        }
        if bw == 16 {
            return 0x7FFF
        }
        if bw == 32 {
            return 0x7FFF_FFFF
        }
        if bw == 64 {
            return 0x7FFF_FFFF_FFFF_FFFF
        }
        0
    }

    /// Exact-width unsigned `a + b` no-overflow proof (`hiA <= uMax && hiB <= uMax && hiA <= uMax - hiB`).
    pub static fun mustBeUnsignedAddNoOverflow(_ slots: Span<u64>, a: usize, b: usize, bw: u8) -> bool
    spec {
        effects no_alloc, no_recursion
        requires a < 250_000 && b < 250_000 && (a * 4) + 4 <= slots.count && (b * 4) + 4 <= slots.count
    } {
        let uMax: u64 = SemProofFacts.uMaxForWidth(bw)
        if uMax == 0 {
            return false
        }
        let hiA: u64 = slots[(a * 4) + 1]
        let hiB: u64 = slots[(b * 4) + 1]
        hiA <= uMax && hiB <= uMax && hiA <= (uMax - hiB)
    }

    /// Exact-width unsigned `a - b` no-underflow proof (`hiA <= uMax && hiB <= uMax && loA >= hiB`).
    pub static fun mustBeUnsignedSubNoUnderflow(_ slots: Span<u64>, a: usize, b: usize, bw: u8) -> bool
    spec {
        effects no_alloc, no_recursion
        requires a < 250_000 && b < 250_000 && (a * 4) + 4 <= slots.count && (b * 4) + 4 <= slots.count
    } {
        let uMax: u64 = SemProofFacts.uMaxForWidth(bw)
        if uMax == 0 {
            return false
        }
        slots[(a * 4) + 1] <= uMax && slots[(b * 4) + 1] <= uMax && slots[a * 4] >= slots[(b * 4) + 1]
    }

    /// Exact-width unsigned `a * b` no-overflow proof.
    pub static fun mustBeUnsignedMulNoOverflow(_ slots: Span<u64>, a: usize, b: usize, bw: u8) -> bool
    spec {
        effects no_alloc, no_recursion
        requires a < 250_000 && b < 250_000 && (a * 4) + 4 <= slots.count && (b * 4) + 4 <= slots.count
    } {
        let uMax: u64 = SemProofFacts.uMaxForWidth(bw)
        if uMax == 0 {
            return false
        }
        let hiA: u64 = slots[(a * 4) + 1]
        let hiB: u64 = slots[(b * 4) + 1]
        if hiA > uMax || hiB > uMax {
            return false
        }
        if hiA == 0 || hiB == 0 {
            return true
        }
        hiA <= (uMax / hiB)
    }

    /// Exact-width non-negative check (`hi <= 2^(bw-1) - 1`, sound for `zext nneg` from `i<bw>`!).
    pub static fun mustBeNonNeg(_ slots: Span<u64>, a: usize, bw: u8) -> bool
    spec {
        effects no_alloc, no_recursion
        requires a < 250_000 && (a * 4) + 4 <= slots.count
    } {
        let sMax: u64 = SemProofFacts.sMaxForWidth(bw)
        sMax > 0 && slots[(a * 4) + 1] <= sMax
    }

    /// Exact-width signed `a + b` no-overflow proof on non-negative `[0, sMax]` operands (`add nsw` sound).
    pub static fun mustBeSignedAddNoOverflow(_ slots: Span<u64>, a: usize, b: usize, bw: u8) -> bool
    spec {
        effects no_alloc, no_recursion
        requires a < 250_000 && b < 250_000 && (a * 4) + 4 <= slots.count && (b * 4) + 4 <= slots.count
    } {
        let sMax: u64 = SemProofFacts.sMaxForWidth(bw)
        if sMax == 0 {
            return false
        }
        let hiA: u64 = slots[(a * 4) + 1]
        let hiB: u64 = slots[(b * 4) + 1]
        hiA <= sMax && hiB <= sMax && hiA <= (sMax - hiB)
    }

    /// Exact-width signed `a - b` no-overflow proof on non-negative `[0, sMax]` operands (`a - b ∈ [-sMax, +sMax]`).
    pub static fun mustBeSignedSubNoOverflow(_ slots: Span<u64>, a: usize, b: usize, bw: u8) -> bool
    spec {
        effects no_alloc, no_recursion
        requires a < 250_000 && b < 250_000 && (a * 4) + 4 <= slots.count && (b * 4) + 4 <= slots.count
    } {
        let sMax: u64 = SemProofFacts.sMaxForWidth(bw)
        sMax > 0 && slots[(a * 4) + 1] <= sMax && slots[(b * 4) + 1] <= sMax
    }

    /// Exact-width signed `a * b` no-overflow proof on non-negative `[0, sMax]` operands (`mul nsw` sound).
    pub static fun mustBeSignedMulNoOverflow(_ slots: Span<u64>, a: usize, b: usize, bw: u8) -> bool
    spec {
        effects no_alloc, no_recursion
        requires a < 250_000 && b < 250_000 && (a * 4) + 4 <= slots.count && (b * 4) + 4 <= slots.count
    } {
        let sMax: u64 = SemProofFacts.sMaxForWidth(bw)
        if sMax == 0 {
            return false
        }
        let hiA: u64 = slots[(a * 4) + 1]
        let hiB: u64 = slots[(b * 4) + 1]
        if hiA > sMax || hiB > sMax {
            return false
        }
        if hiA == 0 || hiB == 0 {
            return true
        }
        hiA <= (sMax / hiB)
    }

    /// O(1) proof that `a` and `b` have NO overlapping possible 1-bits (`or disjoint` sound).
    pub static fun mustBeDisjoint(_ slots: Span<u64>, a: usize, b: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires a < 250_000 && b < 250_000 && (a * 4) + 4 <= slots.count && (b * 4) + 4 <= slots.count
        ensures result == (((slots[(a * 4) + 2] | slots[(a * 4) + 3]) & (slots[(b * 4) + 2] | slots[(b * 4) + 3])) == 0)
    } {
        let mayA: u64 = slots[(a * 4) + 2] | slots[(a * 4) + 3]
        let mayB: u64 = slots[(b * 4) + 2] | slots[(b * 4) + 3]
        (mayA & mayB) == 0
    }

    /// O(1) proof that every concrete `x ∈ a` is strictly non-zero (`lo >= 1` or some known 1-bit).
    pub static fun mustBeNonZero(_ slots: Span<u64>, a: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires a < 250_000 && (a * 4) + 4 <= slots.count
        ensures result == (slots[a * 4] >= 1 || slots[(a * 4) + 2] != 0)
    } {
        slots[a * 4] >= 1 || slots[(a * 4) + 2] != 0
    }

    /// O(1) proof that a base pointer address `ptr` is 16-byte aligned (`(addr & 15) == 0`).
    pub static fun mustBeAlign16(_ slots: Span<u64>, a: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires a < 250_000 && (a * 4) + 4 <= slots.count
        ensures result == (((slots[(a * 4) + 2] | slots[(a * 4) + 3]) & 15) == 0)
    } {
        ((slots[(a * 4) + 2] | slots[(a * 4) + 3]) & 15) == 0
    }

    /// Exact-width O(1) proof that `a >> shiftBits` is in-bounds (`shiftBits < bw`) and drops only zero bits.
    pub static fun mustBeShiftExact(_ slots: Span<u64>, a: usize, shiftBits: u64, bw: u8) -> bool
    spec {
        effects no_alloc, no_recursion
        requires a < 250_000 && (a * 4) + 4 <= slots.count
    } {
        let uMax: u64 = SemProofFacts.uMaxForWidth(bw)
        if uMax == 0 || shiftBits >= (bw as u64) {
            return false
        }
        if shiftBits == 0 {
            return true
        }
        let lowMask: u64 = ((1 as u64) << shiftBits) - 1
        ((slots[(a * 4) + 2] | slots[(a * 4) + 3]) & lowMask) == 0
    }

    /// Validates that `[lo, hi]` can be emitted as LLVM half-open `!range !{iN lo, iN upper}`
    /// without violating LLVM IR verifier rules (rejects empty `lo > hi` AND full-domain `[0, max]`).
    pub static fun isValidLlvmRange(lo: u64, hi: u64, bitWidth: u8) -> bool
    spec {
        effects no_alloc, no_recursion
        ensures !result || (lo <= hi && (bitWidth == 8 || bitWidth == 16 || bitWidth == 32 || bitWidth == 64))
    } {
        if lo > hi {
            return false
        }
        let maxVal: u64 = SemProofFacts.uMaxForWidth(bitWidth)
        if maxVal == 0 || hi > maxVal {
            return false
        }
        !(lo == 0 && hi == maxVal)
    }

    /// Computes LLVM half-open `!range` upper bound `(hi + 1) mod 2^bw` (wraps `uMax -> 0` cleanly).
    pub static fun llvmRangeUpper(hi: u64, bitWidth: u8) -> u64
    spec {
        effects no_alloc, no_recursion
    } {
        let maxVal: u64 = SemProofFacts.uMaxForWidth(bitWidth)
        if maxVal == 0 {
            return 0
        }
        hi == maxVal ? 0 : (hi +% 1)
    }

    /// Truncates/masks an `AbstractBV` slot to exact integer bit width `bw ∈ {8, 16, 32, 64}`.
    /// Prevents narrow wrapping ops (`u8 200 +% 56 == 0`) from leaking stale unmasked 64-bit `[256, 256]` intervals.
    pub static fun maskSlotToWidth(slots: inout Span<u64>, at id: usize, bw: u8)
    spec {
        effects no_alloc, no_recursion
        requires id < 250_000 && (id * 4) + 4 <= slots.count
    } {
        let uMax: u64 = SemProofFacts.uMaxForWidth(bw)
        if uMax == 0 || bw == 64 {
            return
        }
        let base: usize = id * 4
        let lo: u64 = slots[base]
        let hi: u64 = slots[base + 1]
        let nVal: u64 = slots[base + 2] & uMax
        let nMask: u64 = slots[base + 3] & uMax
        if lo == hi {
            let c: u64 = lo & uMax
            slots[base] = c
            slots[base + 1] = c
            slots[base + 2] = c
            slots[base + 3] = 0
            return
        }
        let maxT: u64 = nVal | nMask
        let nLo: u64 = (hi <= uMax && lo >= nVal) ? lo : nVal
        let nHi: u64 = (hi <= uMax && hi <= maxT) ? hi : maxT
        slots[base] = nLo <= nHi ? nLo : nVal
        slots[base + 1] = nLo <= nHi ? nHi : maxT
        slots[base + 2] = nVal
        slots[base + 3] = nMask
    }

    /// Returns `true` iff `arg0` of opcode `op` is an SSA instruction ID.
    /// False for constants, params, block params, field-key stores, branches, stack-slot sizes, traps, and DIT markers.
    pub static fun arg0IsSsa(_ op: u8) -> bool
    spec {
        effects no_alloc, no_recursion
    } {
        op != 1 && op != 2 && op != 10 && op != 14 && op != 18
            && op != 25 && op != 39 && op != 40 && op != 46 && op != 52
    }

    /// Returns `true` iff `arg1` of opcode `op` is an SSA instruction ID.
    pub static fun arg1IsSsa(_ op: u8) -> bool
    spec {
        effects no_alloc, no_recursion
    } {
        (op >= 3 && op <= 8) || op == 10 || (op >= 21 && op <= 23)
            || (op >= 27 && op <= 37) || (op >= 41 && op <= 45)
            || op == 48 || op == 50 || op == 51
    }

    /// Reads bit `idx` (`0..<65_536`) from a flat `u64` bitset span (`(idx >> 6) < bits.count`).
    pub static fun bitTest(_ bits: Span<u64>, at idx: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires idx < 65_536 && (idx >> 6) < bits.count
    } {
        ((bits[idx >> 6] >> ((idx & 63) as u64)) & 1) != 0
    }

    /// Sets bit `idx` (`0..<65_536`) in a flat `u64` bitset span (`(idx >> 6) < bits.count`).
    pub static fun bitSet(bits: inout Span<u64>, at idx: usize)
    spec {
        effects no_alloc, no_recursion
        requires idx < 65_536 && (idx >> 6) < bits.count
    } {
        let w: usize = idx >> 6
        bits[w] = bits[w] | ((1 as u64) << ((idx & 63) as u64))
    }
}

test "SemProofFacts bitset, SSA operand classifiers, and LLVM range helpers agree" {
    var bits = Span<u64>(stack: 16)
    expect(!SemProofFacts.bitTest(bits, at: 73))
    SemProofFacts.bitSet(&bits, at: 73)
    expect(SemProofFacts.bitTest(bits, at: 73) && !SemProofFacts.bitTest(bits, at: 74))
    expect(!SemProofFacts.arg0IsSsa(1) && !SemProofFacts.arg0IsSsa(2) && SemProofFacts.arg0IsSsa(3))
    expect(SemProofFacts.arg1IsSsa(3) && !SemProofFacts.arg1IsSsa(1))
    expect(SemProofFacts.isValidLlvmRange(lo: 0, hi: 9, bitWidth: 64) && SemProofFacts.llvmRangeUpper(hi: 9, bitWidth: 64) == 10)
}
