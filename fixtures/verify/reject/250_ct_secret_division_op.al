/// Reject #250: Secret value used in variable-latency integer division `/` inside `effects constant_time`.
proven mod fixtures.verify.reject.ct_secret_division_op

pub fun bad(_ a: secret u64, _ b: secret u64) -> secret u64
spec { effects constant_time, no_alloc, no_recursion } {
    a / (b | 1)
}
