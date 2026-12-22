/// W15 Phase-2 Red-TDD (Theorem T4c — Power-of-Two Invariant Modulo Elimination, `4.78x`):
/// Given runtime `cap` proven power-of-two (`requires cap >= 1 && (cap & (cap - 1)) == 0`),
/// `x % cap` SHOULD lower to `and i64 %p0, %mask` with ZERO `urem` instructions.
proven mod fixtures.verify.pco.w15_pow2_invariant_mod

/// Runtime power-of-two modulo: target is `x & (cap - 1)` with `0` `urem` in LLVM IR.
pub fun pcoPow2RuntimeMod(_ x: u64, cap: u64) -> u64
spec {
    effects no_alloc, no_recursion
    requires cap >= 1 && cap <= 1_073_741_824 && (cap & (cap -% 1)) == 0
    ensures result < cap
} {
    x % cap
}

suite "W15 Phase-2 Red-TDD — Power-of-Two Invariant Runtime Modulo" {
    test "pcoPow2RuntimeMod matches bitmask across runtime power-of-two capacities" {
        expect(pcoPow2RuntimeMod(1000, cap: 256) == 232)
        expect(pcoPow2RuntimeMod(65_537, cap: 65_536) == 1)
    }
}
