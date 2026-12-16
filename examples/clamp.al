proven mod aemi.math

/// Verified integer arithmetic helpers scoped on `Math`.
pub struct Math {
    /// Branchless range clamp proven to stay within `[low, high]`.
    pub static fun clamp(_ value: i32, from low: i32, to high: i32) -> i32
    spec {
        requires low <= high
        ensures  result >= low && result <= high
    } {
        value < low ? low : (value > high ? high : value)
    }

    /// Overflow-free midpoint verified at 32-bit portable `usize` bounds (`wasm32` + `arm64`).
    pub static fun midpoint(_ lo: usize, _ hi: usize) -> usize
    spec {
        requires lo <= hi
        ensures  result >= lo && result <= hi
    } {
        lo + ((hi - lo) >> 1)
    }
}

suite "Math" {
    test "Math.clamp enforces lower, interior, and upper bounds" {
        expect(Math.clamp(-50, from: 0, to: 100) == 0)
        expect(Math.clamp(42, from: 0, to: 100) == 42)
        expect(Math.clamp(250, from: 0, to: 100) == 100)
    }

    test "Math.midpoint handles values above 2^31 without overflow" {
        expect(Math.midpoint(3_000_000_000, 4_000_000_000) == 3_500_000_000)
    }
}
