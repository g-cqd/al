/// Negative fixture: returning a `secret u64` from a function with a public `u64` return type (direct declassification).
proven mod fixtures.verify.reject.ifc_secret_return_public

pub fun leakSecret(k: secret u64) -> u64 {
    k
}
