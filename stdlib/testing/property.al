/// Deterministic property-testing randomness (`RandomSource`, `SplitMix64`, and `FixedRandom`) with `FormalSAT`-proven range bounds.
mod al.std.testing.property

/// Protocol seam for randomness ([[SplitMix64]] for seeded property testing,
/// [[FixedRandom]] for deterministic boundary-case test doubles).
pub protocol RandomSource {
    fun is_deterministic() -> bool
    fun sample_masked(_ raw: u32, lo: u32, mask: u32) -> u32
    spec {
        requires lo <= 0xFFFFFFFF - mask
        ensures  result >= lo && result <= lo + mask
    }
}

/// Deterministic SplitMix64 generator & unbiased range projection for property tests.
pub struct SplitMix64: RandomSource {
    var state: u64

    /// Always returns `true` because [[SplitMix64]] is strictly seed-reproducible.
    pub fun is_deterministic() -> bool
    spec { ensures result == true } { true }

    /// Advances a SplitMix64 state by one golden-ratio Weyl increment (`0x9E3779B97F4A7C15`).
    ///
    /// @param state Current 64-bit generator state.
    /// @returns Next internal generator state.
    pub fun step(_ state: u64) -> u64
    spec { ensures result == (state +% 0x9E3779B97F4A7C15) } {
        state +% 0x9E3779B97F4A7C15
    }

    /// Finalizes a SplitMix64 state into a uniformly distributed `u64` sample.
    ///
    /// @param state Generator state word to avalanche.
    /// @returns Finalized 64-bit pseudorandom output.
    pub fun mix(_ state: u64) -> u64
    spec { effects no_alloc, no_recursion } {
        let z1: u64 = (state ^ (state >> 30)) *% 0xBF58476D1CE4E5B9
        let z2: u64 = (z1 ^ (z1 >> 27)) *% 0x94D049BB133111EB
        z2 ^ (z2 >> 31)
    }

    /// Projects an arbitrary `u32` sample into `[lo, lo + mask]` via branchless bit masking.
    ///
    /// @param raw Unbounded 32-bit random sample.
    /// @param lo Inclusive lower bound (`lo <= u32.max - mask`).
    /// @param mask Bitmask applied to `raw`.
    /// @returns Value guaranteed in `[lo, lo + mask]`.
    pub fun sample_masked(_ raw: u32, lo: u32, mask: u32) -> u32
    spec {
        requires lo <= 0xFFFFFFFF - mask
        ensures  result >= lo && result <= lo + mask
    } {
        lo + (raw & mask)
    }

    /// Creates a stateful seeded [[SplitMix64]] PRNG instance.
    ///
    /// @param seed Initial 64-bit seed value.
    /// @returns Seeded [[SplitMix64]] generator.
    pub fun create(seed: u64) -> SplitMix64
    spec { ensures result.state == seed } {
        SplitMix64(state: seed)
    }

    /// Advances the generator state in place and returns the next 64-bit sample.
    ///
    /// @returns Next pseudorandom `u64` value.
    pub fun next(mut self) -> u64
    spec { effects no_alloc, no_recursion } {
        self.state = SplitMix64.step(self.state)
        SplitMix64.mix(self.state)
    }
}

/// Deterministic constant-value test double implementing [[RandomSource]] for exact boundary tests.
pub struct FixedRandom: RandomSource {
    let fixed_value: u64
    var draws: u32

    /// Always returns `true` because [[FixedRandom]] yields a constant fixed sequence.
    pub fun is_deterministic() -> bool
    spec { ensures result == true } { true }

    /// Creates a [[FixedRandom]] double that returns `value` on every `draw()`.
    ///
    /// @param value Constant `u64` value returned by each draw.
    /// @returns Initialized [[FixedRandom]] with `draws == 0`.
    pub fun create(_ value: u64) -> FixedRandom
    spec {
        ensures result.fixed_value == value
        ensures result.draws == 0
    } {
        FixedRandom(fixed_value: value, draws: 0)
    }

    /// Increments the draw counter and returns `fixed_value`.
    ///
    /// @returns Configured `fixed_value`.
    pub fun draw(mut self) -> u64
    spec { ensures result == self.fixed_value } {
        self.draws += 1
        self.fixed_value
    }

    /// Projects `raw` into `[lo, lo + mask]` satisfying the [[RandomSource]] law.
    ///
    /// @param raw Input 32-bit sample.
    /// @param lo Inclusive lower bound.
    /// @param mask Bitmask applied to `raw`.
    /// @returns Masked value in `[lo, lo + mask]`.
    pub fun sample_masked(_ raw: u32, lo: u32, mask: u32) -> u32
    spec {
        requires lo <= 0xFFFFFFFF - mask
        ensures  result >= lo && result <= lo + mask
    } {
        lo + (raw & mask)
    }
}

suite "RandomSource, SplitMix64 & FixedRandom" {
    test "SplitMix64 is seed-reproducible and stays in masked bounds" for seed in [1, 42, 1337] {
        var rng1: SplitMix64 = SplitMix64.create(seed: seed as u64)
        var rng2: SplitMix64 = SplitMix64.create(seed: seed as u64)
        let r1: u64 = rng1.next()
        let r2: u64 = rng2.next()
        let bounded: u32 = SplitMix64.sample_masked(r1 as u32, lo: 10, mask: 15)
        r1 == r2 && bounded >= 10 && bounded <= 25
    }

    test "FixedRandom test double records draw counts and satisfies RandomSource law" {
        var fixed: FixedRandom = FixedRandom.create(0xFFFF)
        let v1: u64 = fixed.draw()
        let v2: u64 = fixed.draw()
        FixedRandom.is_deterministic()
            && v1 == 0xFFFF
            && v2 == 0xFFFF
            && fixed.draws == 2
            && FixedRandom.sample_masked(v1 as u32, lo: 10, mask: 7) == 17
    }
}
