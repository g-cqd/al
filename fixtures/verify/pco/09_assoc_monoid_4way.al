/// W9 Red-TDD (Study 29 PCO-6 Protocol-Axiom 4-Way Associative Monoid Reduction — `1.98x`):
/// Verified associative `addModQ` (`Q = 3329`) reduction eligible for 4-way tree-height accumulator splitting.
proven mod fixtures.verify.pco.w9_assoc_monoid_4way

use al.std.compiler.pco_lower

/// Associative modular addition over `Q = 3329` (ML-KEM prime).
pub fun pcoAddModQ(_ a: u64, _ b: u64) -> u64
spec {
    effects no_alloc, no_recursion
    requires a <= 3328 && b <= 3328
    ensures result <= 3328
} {
    let s: u64 = a +% b
    s >= 3329 ? (s -% 3329) : s
}

/// Scalar `addModQ` reduction loop — compiler target for automatic PCO-6 4-way accumulator splitting.
pub fun pcoScalarSumModQ(_ xs: Span<u64>, len: usize) -> u64
spec {
    effects no_alloc, no_recursion
    requires len <= xs.count && len <= 65_536
    ensures result <= 3328
} {
    var acc: u64 = 0
    for i in 0..len invariant acc <= 3328 {
        acc = pcoAddModQ(acc, xs[i] % 3329)
    }
    acc
}

suite "W9 Red-TDD — Protocol-Axiom 4-Way Associative Monoid Reduction" {
    test "scalar loop and 4-way PcoLower monoid reduction produce bit-exact ModQ sums" {
        let xs: Span<u64> = [1000, 2000, 3000, 100, 200, 300, 400, 500]
        let s1: u64 = pcoScalarSumModQ(xs, len: xs.count)
        let s4: u64 = PcoLower.reduceAddModQ(xs, len: xs.count, modQ: 3329, hasAssocAxiom: true, hasIdAxiom: true, isSecret: false)
        expect(s1 == s4 && s1 == (7500 % 3329))
    }
}
