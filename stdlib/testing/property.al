mod al.std.testing.property

/// Deterministic SplitMix64 generator & unbiased range projection for property tests.
pub struct SplitMix64 {
    var state: u64

    /// Advances a SplitMix64 state by one golden-ratio Weyl increment (`0x9E3779B97F4A7C15`).
    pub fun step(_ state: u64) -> u64 {
        state +% 0x9E3779B97F4A7C15
    }

    /// Finalizes a SplitMix64 state into a uniformly distributed `u64` sample.
    pub fun mix(_ state: u64) -> u64 {
        let z1: u64 = (state ^ (state >> 30)) *% 0xBF58476D1CE4E5B9
        let z2: u64 = (z1 ^ (z1 >> 27)) *% 0x94D049BB133111EB
        z2 ^ (z2 >> 31)
    }

    /// Projects an arbitrary `u32` sample into `[lo, lo + mask]` via branchless bit masking.
    ///
    /// Verified by FormalSAT across all $2^{32}$ samples when `lo <= 0xFFFFFFFF - mask`.
    pub fun sample_masked(_ raw: u32, lo: u32, mask: u32) -> u32
    spec {
        requires lo <= 0xFFFFFFFF - mask
        ensures  result >= lo && result <= lo + mask
    } {
        lo + (raw & mask)
    }
}

suite "SplitMix64 Property Testing" {
    test "SplitMix64 is seed-reproducible and stays in masked bounds" for seed in [1, 42, 1337] {
        let r1: u64 = SplitMix64.mix(SplitMix64.step(seed as u64))
        let r2: u64 = SplitMix64.mix(SplitMix64.step(seed as u64))
        let bounded: u32 = SplitMix64.sample_masked(r1 as u32, lo: 10, mask: 15)
        r1 == r2 && bounded >= 10 && bounded <= 25
    }
}
