/// W16 Phase-2 Red-TDD (Theorem T2a — Galois-Domain Bounded Modulo Reduction, `2.95x`):
/// Given `requires m >= 1 && m <= 1_000_000_000 && x < 2 * m`, `x % m` lowers to
/// `icmp uge + sub + select` with ZERO `urem`.
proven mod fixtures.verify.pco.w16_galois_bounded_mod

/// Runtime bounded modulo on `x < 2 * m`: lowers to branchless `x >= m ? x - m : x` (`0` `urem`).
pub fun pcoGaloisMod(_ x: u64, m: u64) -> u64
spec {
    effects no_alloc, no_recursion
    requires m >= 1 && m <= 1_000_000_000 && x < 2 * m
    ensures result < m
} {
    x % m
}

suite "W16 Phase-2 Red-TDD — Galois-Domain Bounded Runtime Modulo" {
    test "pcoGaloisMod matches exact remainder on runtime moduli for x < 2 * m" {
        expect(pcoGaloisMod(1200, m: 1000) == 200)
        expect(pcoGaloisMod(700, m: 1000) == 700)
        expect(pcoGaloisMod(6656, m: 3329) == 3327)
    }
}
