# testing/assert.al · Source · al

> Syntax-highlighted source code for al.std.testing.assert (testing/assert.al) with line anchors.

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
3. testing/assert.al

SOURCE · al.std.testing.assert

## testing/assert.al

[← Back to al.std.testing.assert API](https://g-cqd.github.io/al/fr/api/al-std-testing-assert) · [View on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/testing/assert.al)

| [1](https://g-cqd.github.io/al/fr/api/source/testing-assert-al#L1) |

mod al.std.testing.assert

 |
| [2](https://g-cqd.github.io/al/fr/api/source/testing-assert-al#L2) | |
| [3](https://g-cqd.github.io/al/fr/api/source/testing-assert-al#L3) |

/// Formally verified assertion helpers organized on the `Assert` value namespace.

 |
| [4](https://g-cqd.github.io/al/fr/api/source/testing-assert-al#L4) |

pub struct Assert {

 |
| [5](https://g-cqd.github.io/al/fr/api/source/testing-assert-al#L5) |

    pub fun eq_i32(_ actual: i32, _ expected: i32) -> bool

 |
| [6](https://g-cqd.github.io/al/fr/api/source/testing-assert-al#L6) |

    spec {

 |
| [7](https://g-cqd.github.io/al/fr/api/source/testing-assert-al#L7) |

        ensures result == (actual == expected)

 |
| [8](https://g-cqd.github.io/al/fr/api/source/testing-assert-al#L8) |

    } {

 |
| [9](https://g-cqd.github.io/al/fr/api/source/testing-assert-al#L9) |

        actual == expected

 |
| [10](https://g-cqd.github.io/al/fr/api/source/testing-assert-al#L10) |

    }

 |
| [11](https://g-cqd.github.io/al/fr/api/source/testing-assert-al#L11) | |
| [12](https://g-cqd.github.io/al/fr/api/source/testing-assert-al#L12) |

    pub fun eq_u64(_ actual: u64, _ expected: u64) -> bool

 |
| [13](https://g-cqd.github.io/al/fr/api/source/testing-assert-al#L13) |

    spec {

 |
| [14](https://g-cqd.github.io/al/fr/api/source/testing-assert-al#L14) |

        ensures result == (actual == expected)

 |
| [15](https://g-cqd.github.io/al/fr/api/source/testing-assert-al#L15) |

    } {

 |
| [16](https://g-cqd.github.io/al/fr/api/source/testing-assert-al#L16) |

        actual == expected

 |
| [17](https://g-cqd.github.io/al/fr/api/source/testing-assert-al#L17) |

    }

 |
| [18](https://g-cqd.github.io/al/fr/api/source/testing-assert-al#L18) | |
| [19](https://g-cqd.github.io/al/fr/api/source/testing-assert-al#L19) |

    pub fun eq_usize(_ actual: usize, _ expected: usize) -> bool

 |
| [20](https://g-cqd.github.io/al/fr/api/source/testing-assert-al#L20) |

    spec {

 |
| [21](https://g-cqd.github.io/al/fr/api/source/testing-assert-al#L21) |

        ensures result == (actual == expected)

 |
| [22](https://g-cqd.github.io/al/fr/api/source/testing-assert-al#L22) |

    } {

 |
| [23](https://g-cqd.github.io/al/fr/api/source/testing-assert-al#L23) |

        actual == expected

 |
| [24](https://g-cqd.github.io/al/fr/api/source/testing-assert-al#L24) |

    }

 |
| [25](https://g-cqd.github.io/al/fr/api/source/testing-assert-al#L25) | |
| [26](https://g-cqd.github.io/al/fr/api/source/testing-assert-al#L26) |

    pub fun in_range(_ value: i32, from lo: i32, to hi: i32) -> bool

 |
| [27](https://g-cqd.github.io/al/fr/api/source/testing-assert-al#L27) |

    spec {

 |
| [28](https://g-cqd.github.io/al/fr/api/source/testing-assert-al#L28) |

        requires lo <= hi

 |
| [29](https://g-cqd.github.io/al/fr/api/source/testing-assert-al#L29) |

        ensures result == (value >= lo && value <= hi)

 |
| [30](https://g-cqd.github.io/al/fr/api/source/testing-assert-al#L30) |

    } {

 |
| [31](https://g-cqd.github.io/al/fr/api/source/testing-assert-al#L31) |

        value >= lo && value <= hi

 |
| [32](https://g-cqd.github.io/al/fr/api/source/testing-assert-al#L32) |

    }

 |
| [33](https://g-cqd.github.io/al/fr/api/source/testing-assert-al#L33) |

}

 |
| [34](https://g-cqd.github.io/al/fr/api/source/testing-assert-al#L34) | |
| [35](https://g-cqd.github.io/al/fr/api/source/testing-assert-al#L35) |

suite "Assert" {

 |
| [36](https://g-cqd.github.io/al/fr/api/source/testing-assert-al#L36) |

    test "Assert comparisons and bounds match exact predicates" for v in [0, 5, 10] {

 |
| [37](https://g-cqd.github.io/al/fr/api/source/testing-assert-al#L37) |

        Assert.eq_i32(v, v)

 |
| [38](https://g-cqd.github.io/al/fr/api/source/testing-assert-al#L38) |

            && Assert.eq_u64(42, 42)

 |
| [39](https://g-cqd.github.io/al/fr/api/source/testing-assert-al#L39) |

            && Assert.eq_usize(128, 128)

 |
| [40](https://g-cqd.github.io/al/fr/api/source/testing-assert-al#L40) |

            && Assert.in_range(v, from: 0, to: 10)

 |
| [41](https://g-cqd.github.io/al/fr/api/source/testing-assert-al#L41) |

    }

 |
| [42](https://g-cqd.github.io/al/fr/api/source/testing-assert-al#L42) |

}

 |
| [43](https://g-cqd.github.io/al/fr/api/source/testing-assert-al#L43) | |

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette
