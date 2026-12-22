/// Negative fixture: `effects no_alloc` function allocates a heap `Span<u8>(capacity: 64)`.
proven mod fixtures.verify.reject.spec_no_alloc_heap_span

pub fun secretAlloc() -> usize
spec {
    effects no_alloc, no_recursion
} {
    var s = Span<u8>(capacity: 64)
    s.count
}
