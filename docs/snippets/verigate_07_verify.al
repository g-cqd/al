/// VeriGate Chapter 7: Formal proofs, ring slots, #assert(reflect.*), @budget, and transitive effects io.*.
// al:region ring_and_clamp
proven mod verigate.verify

/// Maps `seq` into a power-of-two VeriGate ring buffer with 0 division instructions.
pub fun ringSlot(_ seq: usize, capacity: usize) -> usize
spec {
    requires capacity > 0 && (capacity & (capacity - 1)) == 0
    ensures  result < capacity
} {
    seq & (capacity - 1)
}

/// Clamps request count into `0...max`; proven for all i64 inputs.
pub fun safeRateLimit(_ reqs: i64, max: i64) -> i64
spec {
    requires max >= 0
    ensures  result >= 0 && result <= max
} {
    if reqs < 0 {
        0
    } else if reqs > max {
        max
    } else {
        reqs
    }
}

test "VeriGate ringSlot and safeRateLimit verify and execute" {
    expect(ringSlot(19, capacity: 16) == 3)
    expect(safeRateLimit(-10, max: 100) == 0)
    expect(safeRateLimit(42, max: 100) == 42)
    expect(safeRateLimit(250, max: 100) == 100)
}
// al:endregion ring_and_clamp
