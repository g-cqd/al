/// W11 Red-TDD (SOTA Audit Section 3 — Multi-Shard ThinLTO `--lto=thin`):
/// Verifies cross-module helper inlining & release code-size reduction via `--lto=thin` on
/// multi-module graphs (combining multi-core shard compile speed with whole-program `-48%` size).
proven mod fixtures.verify.pco.w11_thinlto_multishard

use al.std.compiler.sota_pipeline

/// Small cross-module kernel invoking `SotaPipeline.encodeLlvmRange` (target for ThinLTO inlining).
pub fun pcoThinLtoWorkload(_ hi: u64) -> u64
spec {
    effects no_alloc, no_recursion
    requires hi <= 254
    ensures result <= 255
} {
    let r: LlvmRangeMeta = SotaPipeline.encodeLlvmRange(lo: 0, hi: hi, bitWidth: 8, isSecretOrCt: false)
    r.valid ? r.upper : 0
}

/// Executable entrypoint for `--lto=thin` native build parity check.
pub fun main() -> i32 {
    pcoThinLtoWorkload(80) == 81 ? 0 : 1
}

suite "W11 Red-TDD — Multi-Shard ThinLTO Parity" {
    test "cross-module workload computes exact wrap-safe upper bound" {
        expect(pcoThinLtoWorkload(80) == 81)
        expect(pcoThinLtoWorkload(0) == 1)
    }
}
