/// Adversarial Soundness Gap #55 (`local struct` Escaping Inside Associated-Value `enum`):
/// `local struct StackSlice` cannot be returned directly (`reject/100`) or stored in a non-local struct (`reject/101`),
/// but can currently be smuggled inside an associated-value `enum` payload (`rc=0`); must reject (`rc=4`).
proven mod fixtures.verify.xfail_gaps.local_struct_in_enum_escape

pub local struct StackSlice {
    pub let ptr: u64
}

pub enum EscapeWrap {
    case wrapped(StackSlice)
}
