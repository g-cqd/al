/// Reject #249: Secret value used as `switch` scrutinee inside `effects constant_time` (secret control flow!).
proven mod fixtures.verify.reject.ct_secret_switch_scrutinee

pub fun bad(_ s: secret u64) -> u64
spec { effects constant_time, no_alloc, no_recursion } {
    switch s {
        case 0 { 1 }
        case 1 { 2 }
        default { 3 }
    }
}
