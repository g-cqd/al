# concurrency/session.al · Source · al

> Syntax-highlighted source code for al.std.concurrency.session (concurrency/session.al) with line anchors.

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
3. concurrency/session.al

SOURCE · al.std.concurrency.session

## concurrency/session.al

[← Back to al.std.concurrency.session API](https://g-cqd.github.io/al/fr/api/al-std-concurrency-session) · [View on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/session.al)

| [1](https://g-cqd.github.io/al/fr/api/source/concurrency-session-al#L1) |

mod al.std.concurrency.session

 |
| [2](https://g-cqd.github.io/al/fr/api/source/concurrency-session-al#L2) | |
| [3](https://g-cqd.github.io/al/fr/api/source/concurrency-session-al#L3) |

/// Formally verified actor session state machine (`AemiFormal.Symbolic` IC3/PDR).

 |
| [4](https://g-cqd.github.io/al/fr/api/source/concurrency-session-al#L4) |

///

 |
| [5](https://g-cqd.github.io/al/fr/api/source/concurrency-session-al#L5) |

/// IC3 proves unboundedly that `ConnectionSession` stays within valid states and

 |
| [6](https://g-cqd.github.io/al/fr/api/source/concurrency-session-al#L6) |

/// can NEVER reach the `forbid`den `corrupted` state from `idle`.

 |
| [7](https://g-cqd.github.io/al/fr/api/source/concurrency-session-al#L7) |

pub session ConnectionSession {

 |
| [8](https://g-cqd.github.io/al/fr/api/source/concurrency-session-al#L8) |

    state idle -> open | closed

 |
| [9](https://g-cqd.github.io/al/fr/api/source/concurrency-session-al#L9) |

    state open -> authed | closed

 |
| [10](https://g-cqd.github.io/al/fr/api/source/concurrency-session-al#L10) |

    state authed -> closed

 |
| [11](https://g-cqd.github.io/al/fr/api/source/concurrency-session-al#L11) |

    state closed

 |
| [12](https://g-cqd.github.io/al/fr/api/source/concurrency-session-al#L12) |

    forbid corrupted

 |
| [13](https://g-cqd.github.io/al/fr/api/source/concurrency-session-al#L13) |

}

 |
| [14](https://g-cqd.github.io/al/fr/api/source/concurrency-session-al#L14) | |
| [15](https://g-cqd.github.io/al/fr/api/source/concurrency-session-al#L15) |

/// Tagged algebraic `enum` carrying heterogeneous payloads (`%enum.Outcome = type { i8, i64 }`)

 |
| [16](https://g-cqd.github.io/al/fr/api/source/concurrency-session-al#L16) |

/// with compile-time exhaustive `switch` checking in `AlCheck`.

 |
| [17](https://g-cqd.github.io/al/fr/api/source/concurrency-session-al#L17) |

pub enum Outcome {

 |
| [18](https://g-cqd.github.io/al/fr/api/source/concurrency-session-al#L18) |

    case empty

 |
| [19](https://g-cqd.github.io/al/fr/api/source/concurrency-session-al#L19) |

    case ok(i64)

 |
| [20](https://g-cqd.github.io/al/fr/api/source/concurrency-session-al#L20) |

    case failed(i32)

 |
| [21](https://g-cqd.github.io/al/fr/api/source/concurrency-session-al#L21) | |
| [22](https://g-cqd.github.io/al/fr/api/source/concurrency-session-al#L22) |

    /// Evaluates an `Outcome` exhaustively via tagged payload pattern matching.

 |
| [23](https://g-cqd.github.io/al/fr/api/source/concurrency-session-al#L23) |

    pub fun unwrap_or(_ outcome: Outcome, fallback: i64) -> i64 {

 |
| [24](https://g-cqd.github.io/al/fr/api/source/concurrency-session-al#L24) |

        switch outcome {

 |
| [25](https://g-cqd.github.io/al/fr/api/source/concurrency-session-al#L25) |

            case .empty { fallback }

 |
| [26](https://g-cqd.github.io/al/fr/api/source/concurrency-session-al#L26) |

            case .ok(val) { val }

 |
| [27](https://g-cqd.github.io/al/fr/api/source/concurrency-session-al#L27) |

            case .failed(e) { -(e as i64) }

 |
| [28](https://g-cqd.github.io/al/fr/api/source/concurrency-session-al#L28) |

        }

 |
| [29](https://g-cqd.github.io/al/fr/api/source/concurrency-session-al#L29) |

    }

 |
| [30](https://g-cqd.github.io/al/fr/api/source/concurrency-session-al#L30) |

}

 |
| [31](https://g-cqd.github.io/al/fr/api/source/concurrency-session-al#L31) | |
| [32](https://g-cqd.github.io/al/fr/api/source/concurrency-session-al#L32) |

suite "Session IC3 & Tagged Algebraic Enum" {

 |
| [33](https://g-cqd.github.io/al/fr/api/source/concurrency-session-al#L33) |

    test "Outcome constructs unit and payload cases and extracts payloads in exhaustive switch" {

 |
| [34](https://g-cqd.github.io/al/fr/api/source/concurrency-session-al#L34) |

        let a: Outcome = Outcome.empty

 |
| [35](https://g-cqd.github.io/al/fr/api/source/concurrency-session-al#L35) |

        let b: Outcome = Outcome.ok(42)

 |
| [36](https://g-cqd.github.io/al/fr/api/source/concurrency-session-al#L36) |

        let c: Outcome = Outcome.failed(7)

 |
| [37](https://g-cqd.github.io/al/fr/api/source/concurrency-session-al#L37) |

        Outcome.unwrap_or(a, fallback: 99) == 99

 |
| [38](https://g-cqd.github.io/al/fr/api/source/concurrency-session-al#L38) |

            && Outcome.unwrap_or(b, fallback: 0) == 42

 |
| [39](https://g-cqd.github.io/al/fr/api/source/concurrency-session-al#L39) |

            && Outcome.unwrap_or(c, fallback: 0) == -7

 |
| [40](https://g-cqd.github.io/al/fr/api/source/concurrency-session-al#L40) |

    }

 |
| [41](https://g-cqd.github.io/al/fr/api/source/concurrency-session-al#L41) |

}

 |
| [42](https://g-cqd.github.io/al/fr/api/source/concurrency-session-al#L42) | |

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette
