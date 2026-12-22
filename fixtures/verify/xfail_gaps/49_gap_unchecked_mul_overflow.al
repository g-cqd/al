/// Adversarial Soundness Gap #49 (Checked Multiplication Overflow in `proven mod`):
/// Unbounded checked `a * b` on `u64` without `requires` traps on overflow (`a = 2^32, b = 2^32`).
/// Verifier currently accepts this (`rc=0`); must reject (`rc=4`).
proven mod fixtures.verify.xfail_gaps.unchecked_mul_overflow

pub fun uncheckedMul(_ a: u64, _ b: u64) -> u64
spec { effects no_alloc, no_recursion } {
    a * b
}
