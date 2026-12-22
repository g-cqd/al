/// Adversarial Soundness Gap #50 (Dynamic Unbounded `Span` Indexing):
/// Indexing `xs[i]` in `proven mod` without proving `i < xs.count` traps at runtime.
/// Constant OOB is rejected (`reject/111`), but dynamic `i` currently passes (`rc=0`); must reject (`rc=4`).
proven mod fixtures.verify.xfail_gaps.span_dynamic_oob_index

pub fun dynamicOob(_ xs: Span<u64>, _ i: usize) -> u64
spec { effects no_alloc, no_recursion } {
    xs[i]
}
