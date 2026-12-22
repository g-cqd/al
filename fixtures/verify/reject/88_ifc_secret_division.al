/// Soundness gap challenge: variable-latency `k / (d | 1)` on `secret u64` inside `effects constant_time` passes `al verify`
/// (caught later at machine-code level by `al build-obj --cert-ct` with `mask=2`, but not yet at AST/SemIR `al verify`!).
proven mod fixtures.verify.xfail_gaps.gap_ifc_secret_division

pub fun secretDiv(k: secret u64, d: secret u64) -> secret u64
spec { effects constant_time } {
    k / (d | 1)
}
