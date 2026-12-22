/// Adversarial Soundness Gap #31: `local struct` escaping via function return value.
/// Spec rule: `local struct` is non-escaping and must never be returned from a function.
/// Current verifier accepts this (`rc=0`) — must be rejected (`rc=4`).
proven mod fixtures.verify.xfail_gaps.local_struct_return_escape

pub local struct BorrowedView {
    pub let ptr: u64
    pub let len: usize
}

pub fun escapeView() -> BorrowedView {
    BorrowedView(ptr: 0, len: 4)
}
