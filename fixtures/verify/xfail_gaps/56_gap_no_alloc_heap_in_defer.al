/// Adversarial Soundness Gap #56 (`effects no_alloc` Bypass Inside `defer`):
/// `Span<u8>(heap: 16)` allocates on the heap inside a `defer` block of a `no_alloc` function.
/// Verifier catches direct heap `Span` (`reject/14`) but misses `defer`-wrapped allocation (`rc=0`); must reject (`rc=4`).
proven mod fixtures.verify.xfail_gaps.no_alloc_heap_in_defer

pub fun allocInDefer() -> u64
spec { effects no_alloc, no_recursion } {
    defer {
        var b = Span<u8>(heap: 16)
        b[0] = 1
    }
    42
}
