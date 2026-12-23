proven mod docs.snippets.book_07_policies

// al:region ring_index
/// Maps `index` into a ring buffer of power-of-two capacity.
pub fun ringIndex(_ index: usize, capacity: usize) -> usize
spec {
    requires capacity > 0 && (capacity & (capacity - 1)) == 0
    ensures  result < capacity
} {
    index & (capacity - 1)
}
// al:endregion ring_index

// al:region safe_clamp
pub fun safeClamp(_ value: i64, max: i64) -> i64
spec {
    requires max >= 0
    ensures  result >= 0 && result <= max
} {
    if value < 0 {
        0
    } else if value > max {
        max
    } else {
        value
    }
}
// al:endregion safe_clamp

test "policy examples verify and execute" {
    expect(ringIndex(19, capacity: 16) == 3)
    expect(safeClamp(-10, max: 50) == 0)
    expect(safeClamp(25, max: 50) == 25)
    expect(safeClamp(99, max: 50) == 50)
}
