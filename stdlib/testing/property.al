mod al.std.testing.property

/// Protocol seam for randomness (`SplitMix64` for seeded property testing,
/// `FixedRandom` for deterministic boundary-case test doubles).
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

    pub fun is_deterministic() -> bool { true }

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
    pub fun sample_masked(_ raw: u32, lo: u32, mask: u32) -> u32
    spec {
        requires lo <= 0xFFFFFFFF - mask
        ensures  result >= lo && result <= lo + mask
    } {
        lo + (raw & mask)
    }

    /// Stateful instance helper: creates a seeded PRNG and yields the next `u64`.
    pub fun create(seed: u64) -> SplitMix64 {
        SplitMix64(state: seed)
    }

    pub fun next(mut self) -> u64 {
        self.state = SplitMix64.step(self.state)
        SplitMix64.mix(self.state)
    }
}

/// Deterministic constant-value test double implementing `RandomSource` for exact boundary tests.
pub struct FixedRandom: RandomSource {
    let fixed_value: u64
    var draws: u32

    pub fun is_deterministic() -> bool { true }

    pub fun create(_ value: u64) -> FixedRandom {
        FixedRandom(fixed_value: value, draws: 0)
    }

    pub fun draw(mut self) -> u64 {
        self.draws += 1
        self.fixed_value
    }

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
