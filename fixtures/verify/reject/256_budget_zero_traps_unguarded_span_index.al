/// Reject #256: `@budget(maxTraps: 0)` function with an unguarded `Span` index `buf[idx]` MUST be rejected!
proven mod fixtures.verify.reject.budget_zero_traps_unguarded_span_index

@budget(maxTraps: 0)
pub fun bad(_ buf: Span<u8>, _ idx: usize) -> u8 {
    buf[idx]
}
