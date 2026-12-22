/// W13 Red-TDD (SOTA Audit Section 2 — Dormant Pre-LLVM E-Graph Saturation `std/compiler/egraph.al`):
/// Algebraic and bitwise identities `(x +% 0) ^ 0`, `((x & 255) & 255)`, and `x ^ x` SHOULD
/// simplify before LLVM IR emission (zero redundant `xor`/`and` instructions in unoptimized IR).
proven mod fixtures.verify.pco.w13_egraph_peephole

/// Redundant identity chain: E-graph saturation collapses `(x +% 0) ^ 0` + `(x ^ x)` -> `x`.
pub fun pcoEgraphIdentity(_ x: u64) -> u64
spec {
    effects no_alloc, no_recursion
    requires x <= 1_000_000
    ensures result == x
} {
    let a: u64 = (x +% 0) ^ 0
    let z: u64 = x ^ x
    a +% z
}

suite "W13 Red-TDD — Pre-LLVM E-Graph Algebraic Saturation" {
    test "identity expression equals input x across values" {
        expect(pcoEgraphIdentity(0) == 0)
        expect(pcoEgraphIdentity(42) == 42)
        expect(pcoEgraphIdentity(999_999) == 999_999)
    }
}
