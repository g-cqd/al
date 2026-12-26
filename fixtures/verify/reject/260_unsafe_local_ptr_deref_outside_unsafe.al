// Reject: dereferencing a local raw `*u8` extracted from a struct field outside `unsafe { ... }` in `proven mod`.
proven mod fixtures.verify.reject.unsafe_local_ptr_deref_outside_unsafe

struct PtrBox {
    let p: *u8
}

pub fun bad(_ b: PtrBox) -> u8 {
    let q: *u8 = b.p
    *q
}
