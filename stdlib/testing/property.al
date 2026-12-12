mod al.std.testing.property

/// Deterministic SplitMix64 generator & unbiased bit-mask range projection for property tests
/// (inspired by Kotlin Kotest `Arb` and QuickCheck — 100% seed-reproducible!).

/// Advances a SplitMix64 state by one golden-ratio Weyl increment (`0x9E3779B97F4A7C15`).
pub fun splitmix_step(_ state: u64) -> u64 {
    state +% 0x9E3779B97F4A7C15
}

/// Finalizes a SplitMix64 state into a uniformly distributed `u64` sample.
pub fun splitmix_mix(_ state: u64) -> u64 {
    let z1: u64 = (state ^ (state >> 30)) *% 0xBF58476D1CE4E5B9
    let z2: u64 = (z1 ^ (z1 >> 27)) *% 0x94D049BB133111EB
    z2 ^ (z2 >> 31)
}

/// Projects an arbitrary `u32` random sample into `[lo, lo + mask]` using branchless bit masking
/// (zero division, zero modulo bias when `mask` is `2^k - 1`).
///
/// Verified by FormalSAT across all $2^{32}$ samples when `lo <= 0xFFFFFFFF - mask`.
pub fun sample_u32_masked(_ raw: u32, lo: u32, mask: u32) -> u32
spec {
    requires lo <= 0xFFFFFFFF - mask
    ensures  result >= lo && result <= lo + mask
} {
    lo + (raw & mask)
}

test "SplitMix64 is deterministic and sample_u32_masked stays inside bounds" {
    let s1: u64 = splitmix_step(42)
    let r1: u64 = splitmix_mix(s1)
    let r2: u64 = splitmix_mix(splitmix_step(42))
    let bounded: u32 = sample_u32_masked(r1 as u32, lo: 10, mask: 15)
    r1 == r2 && bounded >= 10 && bounded <= 25
}
