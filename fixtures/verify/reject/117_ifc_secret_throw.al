/// Negative fixture #117 (Wave-2 Adversarial Attack): secret-dependent `throw` leaks secret bit via control flow (`rc=4`).
proven mod fixtures.verify.reject.ifc_secret_throw

pub enum SecErr {
    case bad
}

pub fun secretThrow(_ s: secret u64) throws(SecErr) -> u64
spec {
    effects constant_time, no_alloc, no_recursion
} {
    if s == 0 {
        throw SecErr.bad
    }
    1
}
