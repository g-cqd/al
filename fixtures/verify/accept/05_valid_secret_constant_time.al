/// Positive contrast fixture: branchless XOR/mask manipulation of `secret u64` returning `secret u64`.
proven mod fixtures.verify.accept.valid_secret_constant_time

pub fun ctMix(a: secret u64, b: secret u64) -> secret u64
spec { effects constant_time } {
    (a ^ b) +% 1
}
