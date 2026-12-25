// Reject: heap allocation (`Span<u8>(heap: 64)`) hidden inside a `switch` arm in a `no_alloc` function
// MUST be caught by `SelfHostCheckWalk`!
proven mod fixtures.verify.reject.no_alloc_switch_heap_span

pub fun leakInSwitch(_ x: u32) -> usize
spec { effects no_alloc, no_recursion } {
    switch x {
        case 0 {
            var bad = Span<u8>(heap: 64)
            let n: usize = bad.count
            bad.deallocate()
            return n
        }
        default { return 0 }
    }
    0
}
