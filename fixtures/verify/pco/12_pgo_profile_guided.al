/// W12 Red-TDD (SOTA Audit Section 3 — Profile-Guided Optimization `--pgo-gen` / `--pgo-use`):
/// Skewed hot/cold branch dispatch (99% hot path) validating `--pgo-gen` / `--pgo-use` CLI &
/// LLVM PassBuilder profile ingestion without altering verified semantics.
proven mod fixtures.verify.pco.w12_pgo_profile_guided

/// Hot/cold dispatch kernel where `tag == 0` is 99% hot (target for PGO block placement & ICP).
pub fun pcoSkewedDispatch(_ tag: u32, _ x: u64) -> u64
spec {
    effects no_alloc, no_recursion
    requires x <= 1_000_000
} {
    switch tag {
        case 0 { (x *% 3) +% 1 }
        case 1 { (x *% 7) +% 5 }
        default { (x *% 11) +% 9 }
    }
}

/// Executable entrypoint exercising skewed workload for `--pgo-gen` / `--pgo-use`.
pub fun main() -> i32 {
    var acc: u64 = 0
    for i in 0..1000 {
        let tag: u32 = (i % 100) == 0 ? 1 : 0
        acc +%= pcoSkewedDispatch(tag, i as u64)
    }
    acc > 0 ? 0 : 1
}

suite "W12 Red-TDD — PGO Skewed Dispatch Parity" {
    test "hot and cold arms produce exact arithmetic values" {
        expect(pcoSkewedDispatch(0, 10) == 31)
        expect(pcoSkewedDispatch(1, 10) == 75)
        expect(pcoSkewedDispatch(9, 10) == 119)
    }
}
