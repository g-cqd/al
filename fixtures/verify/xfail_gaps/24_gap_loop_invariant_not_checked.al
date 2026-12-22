/// Soundness gap: `for i in 0..10 invariant x == 999` has a blatantly false loop invariant (false even on entry where `x == 0`), yet passes (`rc=0`).
proven mod fixtures.verify.xfail_gaps.gap_loop_invariant_not_checked

pub fun badLoopInv() -> u64 {
    var x: u64 = 0
    for i in 0..10 invariant x == 999 {
        x +%= i
    }
    x
}
