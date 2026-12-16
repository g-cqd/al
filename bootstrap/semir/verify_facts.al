/// Formally verified AX-1 bitvector proof-optimization queries over `SemTnum` slots (`proven`).
///
/// Each query operates in O(1) over the 4-word `AbstractBV` (`[lo, hi, value, mask]`) layout
/// defined in `bootstrap.semir.verify_tnum` and produces mathematically sound predicates for
/// zero-bloat LLVM IR proof flags (`nuw`, `nsw`, `exact`, `nneg`, `disjoint`, `align 16`, `!range`).
proven mod bootstrap.semir.verify_facts

/// O(1) Formally proven bitvector & LLVM-range legality queries over `AbstractBV` slots (`proven`).
pub struct SemProofFacts {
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

    /// O(1) proof that every concrete `x ∈ a` is 16-byte aligned (`(x & 15) == 0`).
    pub fun mustBeAlign16(_ slots: Span<u64>, a: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires a < 250_000 && (a * 4) + 4 <= slots.count
        ensures  result == (((slots[(a * 4) + 2] | slots[(a * 4) + 3]) & 15) == 0)
    } {
        ((slots[(a * 4) + 2] | slots[(a * 4) + 3]) & 15) == 0
    }

    /// O(1) proof that `a >> shiftBits` drops only zero bits (`lshr exact` sound!).
    pub fun mustBeShiftExact(_ slots: Span<u64>, a: usize, shiftBits: u64) -> bool
    spec {
        effects no_alloc, no_recursion
        requires a < 250_000 && (a * 4) + 4 <= slots.count
    } {
        if shiftBits == 0 { return true }
        if shiftBits >= 64 { return false }
        let lowMask: u64 = ((1 as u64) << shiftBits) - 1
        ((slots[(a * 4) + 2] | slots[(a * 4) + 3]) & lowMask) == 0
    }

    /// O(1) proof that every concrete `x ∈ a` has sign bit 0 (`<= i64.max`, `zext nneg` sound!).
    pub fun mustBeNonNeg64(_ slots: Span<u64>, a: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires a < 250_000 && (a * 4) + 4 <= slots.count
        ensures  result == (slots[(a * 4) + 1] <= 0x7FFF_FFFF_FFFF_FFFF)
    } {
        slots[(a * 4) + 1] <= 0x7FFF_FFFF_FFFF_FFFF
    }

    /// O(1) proof that non-negative `a + b` fits in signed `i64` (`add nsw` sound!).
    pub fun mustBeSignedAddNoOverflow(_ slots: Span<u64>, a: usize, b: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires a < 250_000 && b < 250_000 && (a * 4) + 4 <= slots.count && (b * 4) + 4 <= slots.count
    } {
        let hiA: u64 = slots[(a * 4) + 1]
        let hiB: u64 = slots[(b * 4) + 1]
        hiA <= 0x7FFF_FFFF_FFFF_FFFF && hiB <= 0x7FFF_FFFF_FFFF_FFFF && hiA <= (0x7FFF_FFFF_FFFF_FFFF - hiB)
    }

    private fun maxForWidth(_ bitWidth: u8) -> u64
    spec {
        effects no_alloc, no_recursion
    } {
        if bitWidth == 8 { return 0xFF }
        if bitWidth == 16 { return 0xFFFF }
        if bitWidth == 32 { return 0xFFFF_FFFF }
        if bitWidth == 64 { return 0xFFFF_FFFF_FFFF_FFFF }
        0
    }

    /// Validates that `[lo, hi]` can be emitted as LLVM half-open `!range !{iN lo, iN (hi + 1)}`
    /// without violating LLVM IR verifier rules (rejects empty `lo > hi` AND full-domain `[0, max]`).
    pub fun isValidLlvmRange(lo: u64, hi: u64, bitWidth: u8) -> bool
    spec {
        effects no_alloc, no_recursion
        ensures !result || (lo <= hi && (bitWidth == 8 || bitWidth == 16 || bitWidth == 32 || bitWidth == 64))
    } {
        if lo > hi { return false }
        let maxVal: u64 = SemProofFacts.maxForWidth(bitWidth)
        if maxVal == 0 || hi > maxVal { return false }
        !(lo == 0 && hi == maxVal)
    }
}
