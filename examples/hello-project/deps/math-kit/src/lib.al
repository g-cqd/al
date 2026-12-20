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
