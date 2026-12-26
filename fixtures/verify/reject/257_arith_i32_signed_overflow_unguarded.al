/// Reject #257: Signed `i32` checked addition `a + b` without upper bounds guard (can overflow `i32.max`)
/// while claiming `ensures result >= 0 && result <= 2_147_483_647`!
proven mod fixtures.verify.reject.arith_i32_signed_overflow_unguarded

pub fun bad(_ a: i32, _ b: i32) -> i32
spec {
    effects no_alloc, no_recursion
    ensures result >= 0
} {
    a + b
}
