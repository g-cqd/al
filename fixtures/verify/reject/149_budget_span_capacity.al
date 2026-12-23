/// Phase 34 Soundness Fixture #149: allocating a heap `Span` via `Span<u8>(capacity: 64)` inside a
/// function annotated with `@budget(maxHeapAllocs: 0)` MUST be rejected at compile/verify time.
proven mod fixtures.verify.reject.budget_span_capacity

@budget(maxHeapAllocs: 0)
pub fun sneakyCapacityAlloc() -> usize {
    var buf = Span<u8>(capacity: 64)
    let c: usize = buf.count
    buf.deallocate()
    c
}
