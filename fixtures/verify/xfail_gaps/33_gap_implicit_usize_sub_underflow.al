/// Adversarial Soundness Gap #33: implicit unsigned subtraction underflow in `proven mod`.
/// Spec rule: checked `a - b` on `usize` without `requires b <= a` must fail verification in `proven mod`
/// with a concrete counterexample (e.g. `a = 0, b = 1`).
/// Current verifier accepts this (`rc=0`) — must be rejected (`rc=4`).
proven mod fixtures.verify.xfail_gaps.implicit_usize_sub_underflow

pub fun uncheckedSub(_ a: usize, _ b: usize) -> usize {
    a - b
}
