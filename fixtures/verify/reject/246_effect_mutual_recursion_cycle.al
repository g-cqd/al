/// Reject #246: Mutual recursion cycle (`ping -> pong -> ping`) inside `effects no_recursion`.
proven mod fixtures.verify.reject.effect_mutual_recursion_cycle

pub fun ping(_ n: u64) -> u64
spec { effects no_alloc, no_recursion } {
    n == 0 ? 0 : pong(n -% 1)
}

pub fun pong(_ n: u64) -> u64
spec { effects no_alloc, no_recursion } {
    n == 0 ? 1 : ping(n -% 1)
}
