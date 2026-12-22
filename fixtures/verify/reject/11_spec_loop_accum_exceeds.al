/// Negative fixture: fixed loop accumulates `+20`, violating `ensures result <= 10`.
proven mod fixtures.verify.reject.spec_loop_accum_exceeds

pub fun loopOverflow(x: u64) -> u64
spec {
    effects no_alloc, no_recursion
    requires x <= 5
    ensures result <= 10
} {
    var acc: u64 = x
    for _ in 0..10 {
        acc +%= 2
    }
    acc
}
