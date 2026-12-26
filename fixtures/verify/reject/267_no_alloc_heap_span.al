/// Reject #267 (`AL-SEC-09` / `PQ-SEC-01` / `t682`): `effects no_alloc` function MUST reject
/// heap-allocating `Span` / `OutputSpan` constructors (`heap:`, `mapped:`, `capacity: > 4096`, `.allocate`).
proven mod fixtures.verify.reject.no_alloc_heap_span

pub fun leakHeapBuf() -> usize
spec {
    effects no_alloc, no_recursion
} {
    var out = OutputSpan<u8>(heap: 8192)
    out.count
}
