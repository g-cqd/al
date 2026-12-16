/// Formally verified AX-1 bitvector proof-optimization queries over `SemTnum` slots (`proven`, RT-AX-1A hardened).
///
/// Every arithmetic, shift, and `zext` query is **exact-width and signedness-parameterized** (`bw ∈ {8, 16, 32, 64}`)
/// over the 4-word `AbstractBV` (`[lo, hi, value, mask]`) layout defined in `bootstrap.semir.verify_tnum`.
proven mod bootstrap.semir.verify_facts

/// Width- and signedness-exact O(1) proof queries over `AbstractBV` slots (`proven`).
pub struct SemProofFacts {
    /// Maximum unsigned value for integer width `bw ∈ {8, 16, 32, 64}` (`0` otherwise).
    pub fun uMaxForWidth(_ bw: u8) -> u64
    spec {
        effects no_alloc, no_recursion
    } {
        if bw == 8 { return 0xFF }
        if bw == 16 { return 0xFFFF }
        if bw == 32 { return 0xFFFF_FFFF }
        if bw == 64 { return 0xFFFF_FFFF_FFFF_FFFF }
        0
    }

    /// Maximum non-negative signed value (`2^(bw-1) - 1`) for width `bw ∈ {8, 16, 32, 64}` (`0` otherwise).
    pub fun sMaxForWidth(_ bw: u8) -> u64
    spec {
        effects no_alloc, no_recursion
    } {
        if bw == 8 { return 0x7F }
        if bw == 16 { return 0x7FFF }
        if bw == 32 { return 0x7FFF_FFFF }
        if bw == 64 { return 0x7FFF_FFFF_FFFF_FFFF }
        0
    }

    /// Exact-width unsigned `a + b` no-overflow proof (`hiA <= uMax && hiB <= uMax && hiA <= uMax - hiB`).
    pub fun mustBeUnsignedAddNoOverflow(_ slots: Span<u64>, a: usize, b: usize, bw: u8) -> bool
    spec {
        effects no_alloc, no_recursion
        requires a < 250_000 && b < 250_000 && (a * 4) + 4 <= slots.count && (b * 4) + 4 <= slots.count
    } {
        let uMax: u64 = SemProofFacts.uMaxForWidth(bw)
        if uMax == 0 { return false }
        let hiA: u64 = slots[(a * 4) + 1]
        let hiB: u64 = slots[(b * 4) + 1]
        hiA <= uMax && hiB <= uMax && hiA <= (uMax - hiB)
    }

    /// Exact-width unsigned `a - b` no-underflow proof (`hiA <= uMax && hiB <= uMax && loA >= hiB`).
    pub fun mustBeUnsignedSubNoUnderflow(_ slots: Span<u64>, a: usize, b: usize, bw: u8) -> bool
    spec {
        effects no_alloc, no_recursion
        requires a < 250_000 && b < 250_000 && (a * 4) + 4 <= slots.count && (b * 4) + 4 <= slots.count
    } {
        let uMax: u64 = SemProofFacts.uMaxForWidth(bw)
        if uMax == 0 { return false }
        slots[(a * 4) + 1] <= uMax && slots[(b * 4) + 1] <= uMax && slots[a * 4] >= slots[(b * 4) + 1]
    }

    /// Exact-width unsigned `a * b` no-overflow proof.
    pub fun mustBeUnsignedMulNoOverflow(_ slots: Span<u64>, a: usize, b: usize, bw: u8) -> bool
    spec {
        effects no_alloc, no_recursion
        requires a < 250_000 && b < 250_000 && (a * 4) + 4 <= slots.count && (b * 4) + 4 <= slots.count
    } {
        let uMax: u64 = SemProofFacts.uMaxForWidth(bw)
        if uMax == 0 { return false }
        let hiA: u64 = slots[(a * 4) + 1]
        let hiB: u64 = slots[(b * 4) + 1]
        if hiA > uMax || hiB > uMax { return false }
        if hiA == 0 || hiB == 0 { return true }
        hiA <= (uMax / hiB)
    }

    /// Exact-width non-negative check (`hi <= 2^(bw-1) - 1`, sound for `zext nneg` from `i<bw>`!).
    pub fun mustBeNonNeg(_ slots: Span<u64>, a: usize, bw: u8) -> bool
    spec {
        effects no_alloc, no_recursion
        requires a < 250_000 && (a * 4) + 4 <= slots.count
    } {
        let sMax: u64 = SemProofFacts.sMaxForWidth(bw)
        sMax > 0 && slots[(a * 4) + 1] <= sMax
    }

    /// Exact-width signed `a + b` no-overflow proof on non-negative `[0, sMax]` operands (`add nsw` sound!).
    pub fun mustBeSignedAddNoOverflow(_ slots: Span<u64>, a: usize, b: usize, bw: u8) -> bool
    spec {
        effects no_alloc, no_recursion
        requires a < 250_000 && b < 250_000 && (a * 4) + 4 <= slots.count && (b * 4) + 4 <= slots.count
    } {
        let sMax: u64 = SemProofFacts.sMaxForWidth(bw)
        if sMax == 0 { return false }
        let hiA: u64 = slots[(a * 4) + 1]
        let hiB: u64 = slots[(b * 4) + 1]
        hiA <= sMax && hiB <= sMax && hiA <= (sMax - hiB)
    }

    /// Exact-width signed `a - b` no-overflow proof on non-negative `[0, sMax]` operands (`a - b ∈ [-sMax, +sMax]`).
    pub fun mustBeSignedSubNoOverflow(_ slots: Span<u64>, a: usize, b: usize, bw: u8) -> bool
    spec {
        effects no_alloc, no_recursion
        requires a < 250_000 && b < 250_000 && (a * 4) + 4 <= slots.count && (b * 4) + 4 <= slots.count
    } {
        let sMax: u64 = SemProofFacts.sMaxForWidth(bw)
        sMax > 0 && slots[(a * 4) + 1] <= sMax && slots[(b * 4) + 1] <= sMax
    }

    /// Exact-width signed `a * b` no-overflow proof on non-negative `[0, sMax]` operands (`mul nsw` sound!).
    pub fun mustBeSignedMulNoOverflow(_ slots: Span<u64>, a: usize, b: usize, bw: u8) -> bool
    spec {
        effects no_alloc, no_recursion
        requires a < 250_000 && b < 250_000 && (a * 4) + 4 <= slots.count && (b * 4) + 4 <= slots.count
    } {
        let sMax: u64 = SemProofFacts.sMaxForWidth(bw)
        if sMax == 0 { return false }
        let hiA: u64 = slots[(a * 4) + 1]
        let hiB: u64 = slots[(b * 4) + 1]
        if hiA > sMax || hiB > sMax { return false }
        if hiA == 0 || hiB == 0 { return true }
        hiA <= (sMax / hiB)
    }

    /// O(1) proof that `a` and `b` have NO overlapping possible 1-bits (`or disjoint` sound!).
    pub fun mustBeDisjoint(_ slots: Span<u64>, a: usize, b: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires a < 250_000 && b < 250_000 && (a * 4) + 4 <= slots.count && (b * 4) + 4 <= slots.count
        ensures  result == (((slots[(a * 4) + 2] | slots[(a * 4) + 3]) & (slots[(b * 4) + 2] | slots[(b * 4) + 3])) == 0)
    } {
        let mayA: u64 = slots[(a * 4) + 2] | slots[(a * 4) + 3]
        let mayB: u64 = slots[(b * 4) + 2] | slots[(b * 4) + 3]
        (mayA & mayB) == 0
    }

    /// O(1) proof that every concrete `x ∈ a` is strictly non-zero (`lo >= 1` or some known 1-bit).
    pub fun mustBeNonZero(_ slots: Span<u64>, a: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires a < 250_000 && (a * 4) + 4 <= slots.count
        ensures  result == (slots[a * 4] >= 1 || slots[(a * 4) + 2] != 0)
    } {
        slots[a * 4] >= 1 || slots[(a * 4) + 2] != 0
    }

    /// O(1) proof that a base pointer address `ptr` is 16-byte aligned (`(addr & 15) == 0`).
    pub fun mustBeAlign16(_ slots: Span<u64>, a: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires a < 250_000 && (a * 4) + 4 <= slots.count
        ensures  result == (((slots[(a * 4) + 2] | slots[(a * 4) + 3]) & 15) == 0)
    } {
        ((slots[(a * 4) + 2] | slots[(a * 4) + 3]) & 15) == 0
    }

    /// Exact-width O(1) proof that `a >> shiftBits` is in-bounds (`shiftBits < bw`) and drops only zero bits!
    pub fun mustBeShiftExact(_ slots: Span<u64>, a: usize, shiftBits: u64, bw: u8) -> bool
    spec {
        effects no_alloc, no_recursion
        requires a < 250_000 && (a * 4) + 4 <= slots.count
    } {
        let uMax: u64 = SemProofFacts.uMaxForWidth(bw)
        if uMax == 0 || shiftBits >= (bw as u64) { return false }
        if shiftBits == 0 { return true }
        let lowMask: u64 = ((1 as u64) << shiftBits) - 1
        ((slots[(a * 4) + 2] | slots[(a * 4) + 3]) & lowMask) == 0
    }

    /// Validates that `[lo, hi]` can be emitted as LLVM half-open `!range !{iN lo, iN upper}`
    /// without violating LLVM IR verifier rules (rejects empty `lo > hi` AND full-domain `[0, max]`).
    pub fun isValidLlvmRange(lo: u64, hi: u64, bitWidth: u8) -> bool
    spec {
        effects no_alloc, no_recursion
        ensures !result || (lo <= hi && (bitWidth == 8 || bitWidth == 16 || bitWidth == 32 || bitWidth == 64))
    } {
        if lo > hi { return false }
        let maxVal: u64 = SemProofFacts.uMaxForWidth(bitWidth)
        if maxVal == 0 || hi > maxVal { return false }
        !(lo == 0 && hi == maxVal)
    }

    /// Computes LLVM half-open `!range` upper bound `(hi + 1) mod 2^bw` (wraps `uMax -> 0` cleanly!).
    pub fun llvmRangeUpper(hi: u64, bitWidth: u8) -> u64
    spec {
        effects no_alloc, no_recursion
    } {
        let maxVal: u64 = SemProofFacts.uMaxForWidth(bitWidth)
        if maxVal == 0 { return 0 }
        hi == maxVal ? 0 : (hi +% 1)
    }
}
