/// W14 Red-TDD (SOTA Audit Section 2 — Dormant Single-Pass `TPDE` Fast Dev Backend `--fast`):
/// Pure arithmetic/control-flow kernel validating `al build --fast` (single-pass TPDE codegen
/// bypassing LLVM FastISel) matches `-O2` output bit-exactly.
proven mod fixtures.verify.pco.w14_tpde_fast_dev

/// Bounded arithmetic loop suitable for single-pass TPDE ARM64/x86-64 lowering (`--fast`).
pub fun pcoTpdeKernel(_ a: u64, _ b: u64) -> u64
spec {
    effects no_alloc, no_recursion
    requires a <= 10_000 && b <= 10_000
    ensures result <= 30_000
} {
    let s: u64 = a +% b
    s +% a
}

/// Executable entrypoint for `--fast` vs `-O2` native binary parity check.
pub fun main() -> i32 {
    pcoTpdeKernel(100, 250) == 450 ? 0 : 1
}

suite "W14 Red-TDD — Single-Pass TPDE Fast Dev Backend Parity" {
    test "pcoTpdeKernel produces exact sum" {
        expect(pcoTpdeKernel(100, 250) == 450)
        expect(pcoTpdeKernel(0, 0) == 0)
    }
}
