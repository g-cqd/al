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

Deterministic property-testing randomness ([`RandomSource`](/fr/api/al-std-testing-property/randomsource), [`SplitMix64`](/fr/api/al-std-testing-property/splitmix64), and [`FixedRandom`](/fr/api/al-std-testing-property/fixedrandom)) with `FormalSAT`-proven range bounds.

[← Back to al.std.testing.property API](https://g-cqd.github.io/al/fr/api/al-std-testing-property) [View testing/property.al on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/testing/property.al)

Jump to definition

[RandomSource :6](https://g-cqd.github.io/al/fr/api/source/testing-property-al#L6) [SplitMix64 :16](https://g-cqd.github.io/al/fr/api/source/testing-property-al#L16) [FixedRandom :72](https://g-cqd.github.io/al/fr/api/source/testing-property-al#L72)

1.

/// Deterministic property-testing randomness (`RandomSource`, `SplitMix64`, and `FixedRandom`) with `FormalSAT`-proven range bounds.

2.

mod al.std.testing.property

3.
4.

/// Protocol seam for randomness ([[SplitMix64]] for seeded property testing,

5.

/// [[FixedRandom]] for deterministic boundary-case test doubles).

6.

pub protocol RandomSource {

7.

    fun is_deterministic() -> bool

8.

    fun sample_masked(_ raw: u32, lo: u32, mask: u32) -> u32

9.

    spec {

10.

        requires lo <= 0xFFFFFFFF - mask

11.

        ensures result >= lo && result <= lo + mask

12.

    }

13.

}

14.
15.

/// Deterministic SplitMix64 generator & unbiased range projection for property tests.

16.

pub struct SplitMix64: RandomSource {

17.

    var state: u64

18.
19.

    /// Always returns `true` because [[SplitMix64]] is strictly seed-reproducible.

20.

    pub fun is_deterministic() -> bool { true }

21.
22.

    /// Advances a SplitMix64 state by one golden-ratio Weyl increment (`0x9E3779B97F4A7C15`).

23.

    ///

24.

    /// @param state Current 64-bit generator state.

25.

    /// @returns Next internal generator state.

26.

    pub fun step(_ state: u64) -> u64 {

27.

        state +% 0x9E3779B97F4A7C15

28.

    }

29.
30.

    /// Finalizes a SplitMix64 state into a uniformly distributed `u64` sample.

31.

    ///

32.

    /// @param state Generator state word to avalanche.

33.

    /// @returns Finalized 64-bit pseudorandom output.

34.

    pub fun mix(_ state: u64) -> u64 {

35.

        let z1: u64 = (state ^ (state >> 30)) *% 0xBF58476D1CE4E5B9

36.

        let z2: u64 = (z1 ^ (z1 >> 27)) *% 0x94D049BB133111EB

37.

        z2 ^ (z2 >> 31)

38.

    }

39.
40.

    /// Projects an arbitrary `u32` sample into `[lo, lo + mask]` via branchless bit masking.

41.

    ///

42.

    /// @param raw Unbounded 32-bit random sample.

43.

    /// @param lo Inclusive lower bound (`lo <= u32.max - mask`).

44.

    /// @param mask Bitmask applied to `raw`.

45.

    /// @returns Value guaranteed in `[lo, lo + mask]`.

46.

    pub fun sample_masked(_ raw: u32, lo: u32, mask: u32) -> u32

47.

    spec {

48.

        requires lo <= 0xFFFFFFFF - mask

49.

        ensures result >= lo && result <= lo + mask

50.

    } {

51.

        lo + (raw & mask)

52.

    }

53.
54.

    /// Creates a stateful seeded [[SplitMix64]] PRNG instance.

55.

    ///

56.

    /// @param seed Initial 64-bit seed value.

57.

    /// @returns Seeded [[SplitMix64]] generator.

58.

    pub fun create(seed: u64) -> SplitMix64 {

59.

        SplitMix64(state: seed)

60.

    }

61.
62.

    /// Advances the generator state in place and returns the next 64-bit sample.

63.

    ///

64.

    /// @returns Next pseudorandom `u64` value.

65.

    pub fun next(mut self) -> u64 {

66.

        self.state = SplitMix64.step(self.state)

67.

        SplitMix64.mix(self.state)

68.

    }

69.

}

70.
71.

/// Deterministic constant-value test double implementing [[RandomSource]] for exact boundary tests.

72.

pub struct FixedRandom: RandomSource {

73.

    let fixed_value: u64

74.

    var draws: u32

75.
76.

    /// Always returns `true` because [[FixedRandom]] yields a constant fixed sequence.

77.

    pub fun is_deterministic() -> bool { true }

78.
79.

    /// Creates a [[FixedRandom]] double that returns `value` on every `draw()`.

80.

    ///

81.

    /// @param value Constant `u64` value returned by each draw.

82.

    /// @returns Initialized [[FixedRandom]] with `draws == 0`.

83.

    pub fun create(_ value: u64) -> FixedRandom {

84.

        FixedRandom(fixed_value: value, draws: 0)

85.

    }

86.
87.

    /// Increments the draw counter and returns `fixed_value`.

88.

    ///

89.

    /// @returns Configured `fixed_value`.

90.

    pub fun draw(mut self) -> u64 {

91.

        self.draws += 1

92.

        self.fixed_value

93.

    }

94.
95.

    /// Projects `raw` into `[lo, lo + mask]` satisfying the [[RandomSource]] law.

96.

    ///

97.

    /// @param raw Input 32-bit sample.

98.

    /// @param lo Inclusive lower bound.

99.

    /// @param mask Bitmask applied to `raw`.

100.

    /// @returns Masked value in `[lo, lo + mask]`.

101.

    pub fun sample_masked(_ raw: u32, lo: u32, mask: u32) -> u32

102.

    spec {

103.

        requires lo <= 0xFFFFFFFF - mask

104.

        ensures result >= lo && result <= lo + mask

105.

    } {

106.

        lo + (raw & mask)

107.

    }

108.

}

109.
110.

suite "RandomSource, SplitMix64 & FixedRandom" {

111.

    test "SplitMix64 is seed-reproducible and stays in masked bounds" for seed in [1, 42, 1337] {

112.

        var rng1: SplitMix64 = SplitMix64.create(seed: seed as u64)

113.

        var rng2: SplitMix64 = SplitMix64.create(seed: seed as u64)

114.

        let r1: u64 = rng1.next()

115.

        let r2: u64 = rng2.next()

116.

        let bounded: u32 = SplitMix64.sample_masked(r1 as u32, lo: 10, mask: 15)

117.

        r1 == r2 && bounded >= 10 && bounded <= 25

118.

    }

119.
120.

    test "FixedRandom test double records draw counts and satisfies RandomSource law" {

121.

        var fixed: FixedRandom = FixedRandom.create(0xFFFF)

122.

        let v1: u64 = fixed.draw()

123.

        let v2: u64 = fixed.draw()

124.

        FixedRandom.is_deterministic()

125.

            && v1 == 0xFFFF

126.

            && v2 == 0xFFFF

127.

            && fixed.draws == 2

128.

            && FixedRandom.sample_masked(v1 as u32, lo: 10, mask: 7) == 17

129.

    }

130.

}

131.

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette
