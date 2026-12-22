proven mod math.kit

/// Proven overflow-free range clamping (`low <= result <= high`).
pub fun clamp(_ value: i32, from low: i32, to high: i32) -> i32
spec {
    effects total
    requires low <= high
    ensures result >= low && result <= high
} {
    if value < low {
        low
    }
    else if value > high {
        high
    }
    else {
        value
    }
}

/// Proven 32-bit-portable overflow-free midpoint (safe on both `wasm32` and `arm64`).
pub fun midpoint(_ lo: usize, _ hi: usize) -> usize
spec {
    effects total
    requires lo <= hi
    ensures result >= lo && result <= hi
} {
    lo + ((hi - lo) >> 1)
}

test "math.kit clamp and overflow-free midpoint satisfy proven bounds" {
    expect(clamp(-5, from: 0, to: 100) == 0)
    expect(clamp(42, from: 0, to: 100) == 42)
    expect(clamp(250, from: 0, to: 100) == 100)
    expect(midpoint(3_000_000_000, 4_000_000_000) == 3_500_000_000)
    expect(midpoint(10, 10) == 10)
}
