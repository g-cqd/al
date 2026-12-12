# testing/property.al · Source · al

> Syntax-highlighted source code for al.std.testing.property (testing/property.al) with line anchors.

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

[← Back to al.std.testing.property API](https://g-cqd.github.io/al/fr/api/al-std-testing-property) · [View on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/testing/property.al)

| [1](https://g-cqd.github.io/al/fr/api/source/testing-property-al#L1) |

mod al.std.testing.property

 |
| [2](https://g-cqd.github.io/al/fr/api/source/testing-property-al#L2) | |
| [3](https://g-cqd.github.io/al/fr/api/source/testing-property-al#L3) |

/// Protocol seam for randomness (`SplitMix64` for seeded property testing,

 |
| [4](https://g-cqd.github.io/al/fr/api/source/testing-property-al#L4) |

/// `FixedRandom` for deterministic boundary-case test doubles).

 |
| [5](https://g-cqd.github.io/al/fr/api/source/testing-property-al#L5) |

pub protocol RandomSource {

 |
| [6](https://g-cqd.github.io/al/fr/api/source/testing-property-al#L6) |

    fun is_deterministic() -> bool

 |
| [7](https://g-cqd.github.io/al/fr/api/source/testing-property-al#L7) |

    fun sample_masked(_ raw: u32, lo: u32, mask: u32) -> u32

 |
| [8](https://g-cqd.github.io/al/fr/api/source/testing-property-al#L8) |

    spec {

 |
| [9](https://g-cqd.github.io/al/fr/api/source/testing-property-al#L9) |

        requires lo <= 0xFFFFFFFF - mask

 |
| [10](https://g-cqd.github.io/al/fr/api/source/testing-property-al#L10) |

        ensures result >= lo && result <= lo + mask

 |
| [11](https://g-cqd.github.io/al/fr/api/source/testing-property-al#L11) |

    }

 |
| [12](https://g-cqd.github.io/al/fr/api/source/testing-property-al#L12) |

}

 |
| [13](https://g-cqd.github.io/al/fr/api/source/testing-property-al#L13) | |
| [14](https://g-cqd.github.io/al/fr/api/source/testing-property-al#L14) |

/// Deterministic SplitMix64 generator & unbiased range projection for property tests.

 |
| [15](https://g-cqd.github.io/al/fr/api/source/testing-property-al#L15) |

pub struct SplitMix64: RandomSource {

 |
| [16](https://g-cqd.github.io/al/fr/api/source/testing-property-al#L16) |

    var state: u64

 |
| [17](https://g-cqd.github.io/al/fr/api/source/testing-property-al#L17) | |
| [18](https://g-cqd.github.io/al/fr/api/source/testing-property-al#L18) |

    pub fun is_deterministic() -> bool { true }

 |
| [19](https://g-cqd.github.io/al/fr/api/source/testing-property-al#L19) | |
| [20](https://g-cqd.github.io/al/fr/api/source/testing-property-al#L20) |

    /// Advances a SplitMix64 state by one golden-ratio Weyl increment (`0x9E3779B97F4A7C15`).

 |
| [21](https://g-cqd.github.io/al/fr/api/source/testing-property-al#L21) |

    pub fun step(_ state: u64) -> u64 {

 |
| [22](https://g-cqd.github.io/al/fr/api/source/testing-property-al#L22) |

        state +% 0x9E3779B97F4A7C15

 |
| [23](https://g-cqd.github.io/al/fr/api/source/testing-property-al#L23) |

    }

 |
| [24](https://g-cqd.github.io/al/fr/api/source/testing-property-al#L24) | |
| [25](https://g-cqd.github.io/al/fr/api/source/testing-property-al#L25) |

    /// Finalizes a SplitMix64 state into a uniformly distributed `u64` sample.

 |
| [26](https://g-cqd.github.io/al/fr/api/source/testing-property-al#L26) |

    pub fun mix(_ state: u64) -> u64 {

 |
| [27](https://g-cqd.github.io/al/fr/api/source/testing-property-al#L27) |

        let z1: u64 = (state ^ (state >> 30)) *% 0xBF58476D1CE4E5B9

 |
| [28](https://g-cqd.github.io/al/fr/api/source/testing-property-al#L28) |

        let z2: u64 = (z1 ^ (z1 >> 27)) *% 0x94D049BB133111EB

 |
| [29](https://g-cqd.github.io/al/fr/api/source/testing-property-al#L29) |

        z2 ^ (z2 >> 31)

 |
| [30](https://g-cqd.github.io/al/fr/api/source/testing-property-al#L30) |

    }

 |
| [31](https://g-cqd.github.io/al/fr/api/source/testing-property-al#L31) | |
| [32](https://g-cqd.github.io/al/fr/api/source/testing-property-al#L32) |

    /// Projects an arbitrary `u32` sample into `[lo, lo + mask]` via branchless bit masking.

 |
| [33](https://g-cqd.github.io/al/fr/api/source/testing-property-al#L33) |

    pub fun sample_masked(_ raw: u32, lo: u32, mask: u32) -> u32

 |
| [34](https://g-cqd.github.io/al/fr/api/source/testing-property-al#L34) |

    spec {

 |
| [35](https://g-cqd.github.io/al/fr/api/source/testing-property-al#L35) |

        requires lo <= 0xFFFFFFFF - mask

 |
| [36](https://g-cqd.github.io/al/fr/api/source/testing-property-al#L36) |

        ensures result >= lo && result <= lo + mask

 |
| [37](https://g-cqd.github.io/al/fr/api/source/testing-property-al#L37) |

    } {

 |
| [38](https://g-cqd.github.io/al/fr/api/source/testing-property-al#L38) |

        lo + (raw & mask)

 |
| [39](https://g-cqd.github.io/al/fr/api/source/testing-property-al#L39) |

    }

 |
| [40](https://g-cqd.github.io/al/fr/api/source/testing-property-al#L40) | |
| [41](https://g-cqd.github.io/al/fr/api/source/testing-property-al#L41) |

    /// Stateful instance helper: creates a seeded PRNG and yields the next `u64`.

 |
| [42](https://g-cqd.github.io/al/fr/api/source/testing-property-al#L42) |

    pub fun create(seed: u64) -> SplitMix64 {

 |
| [43](https://g-cqd.github.io/al/fr/api/source/testing-property-al#L43) |

        SplitMix64(state: seed)

 |
| [44](https://g-cqd.github.io/al/fr/api/source/testing-property-al#L44) |

    }

 |
| [45](https://g-cqd.github.io/al/fr/api/source/testing-property-al#L45) | |
| [46](https://g-cqd.github.io/al/fr/api/source/testing-property-al#L46) |

    pub fun next(mut self) -> u64 {

 |
| [47](https://g-cqd.github.io/al/fr/api/source/testing-property-al#L47) |

        self.state = SplitMix64.step(self.state)

 |
| [48](https://g-cqd.github.io/al/fr/api/source/testing-property-al#L48) |

        SplitMix64.mix(self.state)

 |
| [49](https://g-cqd.github.io/al/fr/api/source/testing-property-al#L49) |

    }

 |
| [50](https://g-cqd.github.io/al/fr/api/source/testing-property-al#L50) |

}

 |
| [51](https://g-cqd.github.io/al/fr/api/source/testing-property-al#L51) | |
| [52](https://g-cqd.github.io/al/fr/api/source/testing-property-al#L52) |

/// Deterministic constant-value test double implementing `RandomSource` for exact boundary tests.

 |
| [53](https://g-cqd.github.io/al/fr/api/source/testing-property-al#L53) |

pub struct FixedRandom: RandomSource {

 |
| [54](https://g-cqd.github.io/al/fr/api/source/testing-property-al#L54) |

    let fixed_value: u64

 |
| [55](https://g-cqd.github.io/al/fr/api/source/testing-property-al#L55) |

    var draws: u32

 |
| [56](https://g-cqd.github.io/al/fr/api/source/testing-property-al#L56) | |
| [57](https://g-cqd.github.io/al/fr/api/source/testing-property-al#L57) |

    pub fun is_deterministic() -> bool { true }

 |
| [58](https://g-cqd.github.io/al/fr/api/source/testing-property-al#L58) | |
| [59](https://g-cqd.github.io/al/fr/api/source/testing-property-al#L59) |

    pub fun create(_ value: u64) -> FixedRandom {

 |
| [60](https://g-cqd.github.io/al/fr/api/source/testing-property-al#L60) |

        FixedRandom(fixed_value: value, draws: 0)

 |
| [61](https://g-cqd.github.io/al/fr/api/source/testing-property-al#L61) |

    }

 |
| [62](https://g-cqd.github.io/al/fr/api/source/testing-property-al#L62) | |
| [63](https://g-cqd.github.io/al/fr/api/source/testing-property-al#L63) |

    pub fun draw(mut self) -> u64 {

 |
| [64](https://g-cqd.github.io/al/fr/api/source/testing-property-al#L64) |

        self.draws += 1

 |
| [65](https://g-cqd.github.io/al/fr/api/source/testing-property-al#L65) |

        self.fixed_value

 |
| [66](https://g-cqd.github.io/al/fr/api/source/testing-property-al#L66) |

    }

 |
| [67](https://g-cqd.github.io/al/fr/api/source/testing-property-al#L67) | |
| [68](https://g-cqd.github.io/al/fr/api/source/testing-property-al#L68) |

    pub fun sample_masked(_ raw: u32, lo: u32, mask: u32) -> u32

 |
| [69](https://g-cqd.github.io/al/fr/api/source/testing-property-al#L69) |

    spec {

 |
| [70](https://g-cqd.github.io/al/fr/api/source/testing-property-al#L70) |

        requires lo <= 0xFFFFFFFF - mask

 |
| [71](https://g-cqd.github.io/al/fr/api/source/testing-property-al#L71) |

        ensures result >= lo && result <= lo + mask

 |
| [72](https://g-cqd.github.io/al/fr/api/source/testing-property-al#L72) |

    } {

 |
| [73](https://g-cqd.github.io/al/fr/api/source/testing-property-al#L73) |

        lo + (raw & mask)

 |
| [74](https://g-cqd.github.io/al/fr/api/source/testing-property-al#L74) |

    }

 |
| [75](https://g-cqd.github.io/al/fr/api/source/testing-property-al#L75) |

}

 |
| [76](https://g-cqd.github.io/al/fr/api/source/testing-property-al#L76) | |
| [77](https://g-cqd.github.io/al/fr/api/source/testing-property-al#L77) |

suite "RandomSource, SplitMix64 & FixedRandom" {

 |
| [78](https://g-cqd.github.io/al/fr/api/source/testing-property-al#L78) |

    test "SplitMix64 is seed-reproducible and stays in masked bounds" for seed in [1, 42, 1337] {

 |
| [79](https://g-cqd.github.io/al/fr/api/source/testing-property-al#L79) |

        var rng1: SplitMix64 = SplitMix64.create(seed: seed as u64)

 |
| [80](https://g-cqd.github.io/al/fr/api/source/testing-property-al#L80) |

        var rng2: SplitMix64 = SplitMix64.create(seed: seed as u64)

 |
| [81](https://g-cqd.github.io/al/fr/api/source/testing-property-al#L81) |

        let r1: u64 = rng1.next()

 |
| [82](https://g-cqd.github.io/al/fr/api/source/testing-property-al#L82) |

        let r2: u64 = rng2.next()

 |
| [83](https://g-cqd.github.io/al/fr/api/source/testing-property-al#L83) |

        let bounded: u32 = SplitMix64.sample_masked(r1 as u32, lo: 10, mask: 15)

 |
| [84](https://g-cqd.github.io/al/fr/api/source/testing-property-al#L84) |

        r1 == r2 && bounded >= 10 && bounded <= 25

 |
| [85](https://g-cqd.github.io/al/fr/api/source/testing-property-al#L85) |

    }

 |
| [86](https://g-cqd.github.io/al/fr/api/source/testing-property-al#L86) | |
| [87](https://g-cqd.github.io/al/fr/api/source/testing-property-al#L87) |

    test "FixedRandom test double records draw counts and satisfies RandomSource law" {

 |
| [88](https://g-cqd.github.io/al/fr/api/source/testing-property-al#L88) |

        var fixed: FixedRandom = FixedRandom.create(0xFFFF)

 |
| [89](https://g-cqd.github.io/al/fr/api/source/testing-property-al#L89) |

        let v1: u64 = fixed.draw()

 |
| [90](https://g-cqd.github.io/al/fr/api/source/testing-property-al#L90) |

        let v2: u64 = fixed.draw()

 |
| [91](https://g-cqd.github.io/al/fr/api/source/testing-property-al#L91) |

        FixedRandom.is_deterministic()

 |
| [92](https://g-cqd.github.io/al/fr/api/source/testing-property-al#L92) |

            && v1 == 0xFFFF

 |
| [93](https://g-cqd.github.io/al/fr/api/source/testing-property-al#L93) |

            && v2 == 0xFFFF

 |
| [94](https://g-cqd.github.io/al/fr/api/source/testing-property-al#L94) |

            && fixed.draws == 2

 |
| [95](https://g-cqd.github.io/al/fr/api/source/testing-property-al#L95) |

            && FixedRandom.sample_masked(v1 as u32, lo: 10, mask: 7) == 17

 |
| [96](https://g-cqd.github.io/al/fr/api/source/testing-property-al#L96) |

    }

 |
| [97](https://g-cqd.github.io/al/fr/api/source/testing-property-al#L97) |

}

 |
| [98](https://g-cqd.github.io/al/fr/api/source/testing-property-al#L98) | |

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette
