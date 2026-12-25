/// Reject fixture: raw pointer indexing `p[0]` in a `proven mod` function whose `spec { effects ... }` omits `unsafe` MUST fail closed even without an `unsafe { ... }` block.
proven mod reject_raw_ptr_index_without_unsafe_effect

pub fun indexRaw(p: *u64) -> u64
spec { effects no_alloc, no_recursion } {
    p[0]
}
