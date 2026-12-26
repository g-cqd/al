/// Reject #258: Unsigned `u64` right shift by `s >= 64` (`requires s <= 70` permits poison shift `64..70`).
proven mod fixtures.verify.reject.arith_u64_shift_gte_64

pub fun bad(_ x: u64, _ s: u64) -> u64
spec {
    effects no_alloc, no_recursion
    requires s <= 70
} {
    x >> s
}
