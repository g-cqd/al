/// Phase 33 Soundness Fixture #147: allocating a heap `Span` inside a function annotated with
/// `@budget(maxHeapAllocs: 0)` MUST be rejected at compile/verify time.
proven mod fixtures.verify.reject.budget_max_heap_allocs_exceeded

@budget(maxHeapAllocs: 0)
pub fun sneakyHeapAlloc(_ n: usize) -> usize {
    var buf = Span<u32>(heap: n > 0 ? n : 1)
    let c: usize = buf.count
    buf.deallocate()
    c
}
