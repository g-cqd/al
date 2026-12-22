/// Soundness gap (SR-03 parity): `defer { return 99 }` attempts an early-return escape out of a `defer` block
/// (Stage-0 SR-03 rejected escaping returns inside `defer`; pure-`al` `al verify` currently accepts `rc=0`).
proven mod fixtures.verify.xfail_gaps.gap_defer_return_escape

pub fun badDeferReturn() -> u64 {
    defer { return 99 }
    1
}
