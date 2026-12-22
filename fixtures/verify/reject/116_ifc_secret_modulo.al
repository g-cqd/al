/// Negative fixture #116 (Wave-2 Adversarial Attack): variable-latency modulo `%` on `secret u64` inside `effects constant_time` (`rc=4`).
proven mod fixtures.verify.reject.ifc_secret_modulo

pub fun secretMod(_ a: secret u64, _ b: u64) -> secret u64
spec {
    effects constant_time, no_alloc, no_recursion
    requires b >= 1
} {
    a % b
}
