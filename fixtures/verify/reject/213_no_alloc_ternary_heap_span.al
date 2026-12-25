// Reject: heap allocation (`Span<u8>(capacity: 64)`) hidden inside a ternary branch in a `no_alloc` function
// MUST be caught by `SelfHostCheckWalk` via unified `AstExprWalk.directChildren`!
proven mod fixtures.verify.reject.no_alloc_ternary_heap_span

pub fun leakInTernary(_ pick: bool) -> usize
spec { effects no_alloc, no_recursion } {
    pick ? Span<u8>(capacity: 64).count : 0
}
