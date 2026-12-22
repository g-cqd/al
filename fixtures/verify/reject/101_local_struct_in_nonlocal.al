/// Negative fixture #101 (promoted from Gap #32, fixed in 35e82758): `local struct` stored inside a non-`local` escaping struct.
/// Spec rule: non-`local` types must not contain `local struct` fields.
/// Must be rejected (`rc=4`) by ownership escape checker.
proven mod fixtures.verify.reject.local_struct_in_nonlocal

pub local struct LocalToken {
    pub let id: u64
}

pub struct EscapingBox {
    pub let tok: LocalToken
}
