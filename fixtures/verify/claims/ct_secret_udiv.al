/// Claim fixture (`PostRaCtCert` bit 1): division (`udiv`) inside `effects constant_time` on public `u64`
/// inputs (bypassing SemIR `secret`-type taint) compiles to variable-latency ARM64 `udiv` and MUST be
/// rejected by `al build-obj -O2 --cert-ct` (`REJECT mask=2`).
proven mod fixtures.verify.claims.ct_secret_udiv

pub fun ctDiv(a: u64, b: u64) -> u64
spec { effects constant_time } {
    a / (b | 1)
}
