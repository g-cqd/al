/// Soundness gap: `unsafe { p[0] }` inside a `proven mod` function declaring `spec { effects no_alloc, no_recursion }` (without `effects unsafe`) passes `al verify` (`rc=0`).
proven mod fixtures.verify.xfail_gaps.gap_unsafe_block_without_effect

pub fun hiddenUnsafe(p: *u64) -> u64
spec { effects no_alloc, no_recursion } {
    unsafe { p[0] }
}
