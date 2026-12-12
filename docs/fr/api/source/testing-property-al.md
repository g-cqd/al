# testing/property.al · Source · al

> Syntax-highlighted source code for al.std.testing.property (testing/property.al) with line anchors and clickable API links.

[Retour](https://g-cqd.github.io/al/fr/api)

[Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

Guides

- [Tous les guides](https://g-cqd.github.io/al/fr/guides)
- [First Steps](https://g-cqd.github.io/al/fr/guides/01-getting-started)
- [Data: Structs & Enums](https://g-cqd.github.io/al/fr/guides/02-structs-and-enums)
- [Collections & Errors](https://g-cqd.github.io/al/fr/guides/03-errors-and-collections)
- [Memory Without Headaches](https://g-cqd.github.io/al/fr/guides/04-memory-model)
- [Protocols & Functional Style](https://g-cqd.github.io/al/fr/guides/05-protocols-and-fp)
- [KeyPaths, Builders & Metaprogramming](https://g-cqd.github.io/al/fr/guides/06-metaprogramming-and-dsls)
- [Contracts, Proofs & Reflection](https://g-cqd.github.io/al/fr/guides/07-verification-and-reflection)
- [SIMD, Constant-Time & WebAssembly](https://g-cqd.github.io/al/fr/guides/08-simd-and-wasm)
- [Actors & Native Hot Reload](https://g-cqd.github.io/al/fr/guides/09-actors-and-hot-reload)
- [Backends, Linking & Packages](https://g-cqd.github.io/al/fr/guides/10-backends-linking-packages)
- [Syntax Highlighting & Tooling](https://g-cqd.github.io/al/fr/guides/11-syntax-highlighting)
- [Concurrency, Sync, Native FFI & Testing](https://g-cqd.github.io/al/fr/guides/12-concurrency-sync-and-testing)
- [Documentation Format & API Site Generation](https://g-cqd.github.io/al/fr/guides/13-documentation-format)

Référence

- [Standard Library API](https://g-cqd.github.io/al/fr/api)
- [Architecture](https://g-cqd.github.io/al/fr/architecture)

Navigation

Guides

- [Tous les guides](https://g-cqd.github.io/al/fr/guides)
- [First Steps](https://g-cqd.github.io/al/fr/guides/01-getting-started)
- [Data: Structs & Enums](https://g-cqd.github.io/al/fr/guides/02-structs-and-enums)
- [Collections & Errors](https://g-cqd.github.io/al/fr/guides/03-errors-and-collections)
- [Memory Without Headaches](https://g-cqd.github.io/al/fr/guides/04-memory-model)
- [Protocols & Functional Style](https://g-cqd.github.io/al/fr/guides/05-protocols-and-fp)
- [KeyPaths, Builders & Metaprogramming](https://g-cqd.github.io/al/fr/guides/06-metaprogramming-and-dsls)
- [Contracts, Proofs & Reflection](https://g-cqd.github.io/al/fr/guides/07-verification-and-reflection)
- [SIMD, Constant-Time & WebAssembly](https://g-cqd.github.io/al/fr/guides/08-simd-and-wasm)
- [Actors & Native Hot Reload](https://g-cqd.github.io/al/fr/guides/09-actors-and-hot-reload)
- [Backends, Linking & Packages](https://g-cqd.github.io/al/fr/guides/10-backends-linking-packages)
- [Syntax Highlighting & Tooling](https://g-cqd.github.io/al/fr/guides/11-syntax-highlighting)
- [Concurrency, Sync, Native FFI & Testing](https://g-cqd.github.io/al/fr/guides/12-concurrency-sync-and-testing)
- [Documentation Format & API Site Generation](https://g-cqd.github.io/al/fr/guides/13-documentation-format)

Référence

- [Standard Library API](https://g-cqd.github.io/al/fr/api)
- [Architecture](https://g-cqd.github.io/al/fr/architecture)

1. [Accueil](https://g-cqd.github.io/al/fr/)
2. [API](https://g-cqd.github.io/al/fr/api)
3. testing/property.al

SOURCE · al.std.testing.property

## testing/property.al

Deterministic property-testing randomness ([`RandomSource`](/fr/api/al-std-testing-property#randomsource), [`SplitMix64`](/fr/api/al-std-testing-property#splitmix64), and [`FixedRandom`](/fr/api/al-std-testing-property#fixedrandom)) with `FormalSAT`-proven range bounds.

[← Back to al.std.testing.property API](https://g-cqd.github.io/al/fr/api/al-std-testing-property) [View testing/property.al on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/testing/property.al)

Jump to definition

[RandomSource :6](https://g-cqd.github.io/al/fr/api/source/testing-property-al#L6) [SplitMix64 :16](https://g-cqd.github.io/al/fr/api/source/testing-property-al#L16) [FixedRandom :72](https://g-cqd.github.io/al/fr/api/source/testing-property-al#L72)

```al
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
    pub fun is_deterministic() -> bool { true }

    /// Advances a SplitMix64 state by one golden-ratio Weyl increment (`0x9E3779B97F4A7C15`).
    ///
    /// @param state Current 64-bit generator state.
    /// @returns Next internal generator state.
    pub fun step(_ state: u64) -> u64 {
        state +% 0x9E3779B97F4A7C15
    }

    /// Finalizes a SplitMix64 state into a uniformly distributed `u64` sample.
    ///
    /// @param state Generator state word to avalanche.
    /// @returns Finalized 64-bit pseudorandom output.
    pub fun mix(_ state: u64) -> u64 {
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
    pub fun create(seed: u64) -> SplitMix64 {
        SplitMix64(state: seed)
    }

    /// Advances the generator state in place and returns the next 64-bit sample.
    ///
    /// @returns Next pseudorandom `u64` value.
    pub fun next(mut self) -> u64 {
        self.state = SplitMix64.step(self.state)
        SplitMix64.mix(self.state)
    }
}

/// Deterministic constant-value test double implementing [[RandomSource]] for exact boundary tests.
pub struct FixedRandom: RandomSource {
    let fixed_value: u64
    var draws: u32

    /// Always returns `true` because [[FixedRandom]] yields a constant fixed sequence.
    pub fun is_deterministic() -> bool { true }

    /// Creates a [[FixedRandom]] double that returns `value` on every `draw()`.
    ///
    /// @param value Constant `u64` value returned by each draw.
    /// @returns Initialized [[FixedRandom]] with `draws == 0`.
    pub fun create(_ value: u64) -> FixedRandom {
        FixedRandom(fixed_value: value, draws: 0)
    }

    /// Increments the draw counter and returns `fixed_value`.
    ///
    /// @returns Configured `fixed_value`.
    pub fun draw(mut self) -> u64 {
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

```

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette
