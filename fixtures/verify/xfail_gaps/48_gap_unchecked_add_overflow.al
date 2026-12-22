/// Adversarial Soundness Gap #48 (Checked Addition Overflow in `proven mod`):
/// Unbounded checked `a + b` on `u64` without `requires` traps on overflow (`a = u64.max, b = 1`).
/// Verifier enforces checked `-` underflow (`reject/112`) but currently accepts unchecked `+` (`rc=0`); must reject (`rc=4`).
proven mod fixtures.verify.xfail_gaps.unchecked_add_overflow

pub fun uncheckedAdd(_ a: u64, _ b: u64) -> u64
spec { effects no_alloc, no_recursion } {
    a + b
}
