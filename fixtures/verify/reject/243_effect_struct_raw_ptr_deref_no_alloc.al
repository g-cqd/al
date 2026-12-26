/// Reject #243: Struct-wrapped raw `*u8` dereference inside `effects no_alloc` (`unsafe { *(box.p) }`).
proven mod fixtures.verify.reject.effect_struct_raw_ptr_deref_no_alloc

pub struct PtrBox {
    pub let p: *u8
}

pub fun bad(_ box: PtrBox) -> u8
spec { effects no_alloc, no_recursion } {
    unsafe { *(box.p) }
}
