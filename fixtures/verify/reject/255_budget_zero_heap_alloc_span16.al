/// Reject #255: `@budget(maxHeapAllocs: 0)` function allocating `Span<u8>(heap: 16)` MUST be rejected!
proven mod fixtures.verify.reject.budget_zero_heap_alloc_span16

@budget(maxHeapAllocs: 0)
pub fun bad() -> usize {
    var buf = Span<u8>(heap: 16)
    let n: usize = buf.count
    buf.deallocate()
    n
}
