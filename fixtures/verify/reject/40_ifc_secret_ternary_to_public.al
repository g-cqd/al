/// Negative fixture: ternary expression conditioned on `secret u64` flowing into a public `u64` return.
proven mod fixtures.verify.reject.ifc_secret_ternary_to_public

pub fun ternaryLeak(k: secret u64) -> u64 {
    k != 0 ? 1 : 0
}
