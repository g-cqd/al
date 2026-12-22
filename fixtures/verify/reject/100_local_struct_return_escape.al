/// Negative fixture #100 (promoted from Gap #31, fixed in 35e82758): `local struct` escaping via function return value.
/// Spec rule: `local struct` is non-escaping and must never be returned from a function.
/// Must be rejected (`rc=4`) by ownership escape checker.
proven mod fixtures.verify.reject.local_struct_return_escape

pub local struct BorrowedView {
    pub let ptr: u64
    pub let len: usize
}

pub fun escapeView() -> BorrowedView {
    BorrowedView(ptr: 0, len: 4)
}
