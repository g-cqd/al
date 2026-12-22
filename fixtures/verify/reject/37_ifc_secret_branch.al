/// Negative fixture: branching on a `secret u64` inside `effects constant_time` leaks secret via control flow.
proven mod fixtures.verify.reject.ifc_secret_branch

pub fun secretBranch(k: secret u64) -> u64
spec { effects constant_time } {
    if k == 0 {
        return 1
    }
    2
}
