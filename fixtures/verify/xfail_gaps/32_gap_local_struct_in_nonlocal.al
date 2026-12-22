/// Adversarial Soundness Gap #32: `local struct` stored inside a non-`local` escaping struct.
/// Spec rule: non-`local` types must not contain `local struct` fields.
/// Current verifier accepts this (`rc=0`) — must be rejected (`rc=4`).
proven mod fixtures.verify.xfail_gaps.local_struct_in_nonlocal

pub local struct LocalToken {
    pub let id: u64
}

pub struct EscapingBox {
    pub let tok: LocalToken
}
