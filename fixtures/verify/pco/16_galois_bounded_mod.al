/// W16 Phase-2 Red-TDD (Theorem T2a — Galois-Domain Bounded Modulo Reduction, `2.95x`):
/// Given `requires a < m && b < m && m >= 1 && m <= 1_000_000_000`, `(a +% b) % m` satisfies
/// `a + b < 2 * m`, so it SHOULD lower to `icmp uge + sub + select` with ZERO `urem`.
proven mod fixtures.verify.pco.w16_galois_bounded_mod

/// Runtime modular addition on `a, b < m`: target is branchless `s >= m ? s - m : s` (`0` `urem`).
pub fun pcoGaloisAddMod(_ a: u64, _ b: u64, m: u64) -> u64
spec {
    effects no_alloc, no_recursion
    requires m >= 1 && m <= 1_000_000_000 && a < m && b < m
    ensures result < m
} {
    (a +% b) % m
}

suite "W16 Phase-2 Red-TDD — Galois-Domain Bounded Runtime Modulo" {
    test "pcoGaloisAddMod matches exact modular sum on runtime moduli" {
        expect(pcoGaloisAddMod(700, 500, m: 1000) == 200)
        expect(pcoGaloisAddMod(300, 400, m: 1000) == 700)
        expect(pcoGaloisAddMod(3328, 3328, m: 3329) == 3327)
    }
}
