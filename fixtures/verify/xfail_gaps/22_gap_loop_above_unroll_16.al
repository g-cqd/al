/// Soundness gap: `for _ in 0..20 { acc +%= 1 }` exceeds `SpecVerifier`'s 16-iteration unroll cap, returning unknown (`2`) and silently passing `ensures result <= 5`!
proven mod fixtures.verify.xfail_gaps.gap_loop_above_unroll_16

pub fun largeLoop(x: u64) -> u64
spec {
    effects no_alloc, no_recursion
    requires x <= 1
    ensures result <= 5
} {
    var acc: u64 = x
    for _ in 0..20 {
        acc +%= 1
    }
    acc
}
