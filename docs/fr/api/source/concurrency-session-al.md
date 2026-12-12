# concurrency/session.al · Source · al

> Syntax-highlighted source code for al.std.concurrency.session (concurrency/session.al) with line anchors and clickable API links.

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

Unbounded session-typed actor state machines ([`ConnectionSession`](/fr/api/al-std-concurrency-session#connectionsession), `TaskLifecycleSession`) proven by `AemiFormal.Symbolic` IC3/PDR.

[← Back to al.std.concurrency.session API](https://g-cqd.github.io/al/fr/api/al-std-concurrency-session) [View concurrency/session.al on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/session.al)

Jump to definition

[ConnectionSession :8](https://g-cqd.github.io/al/fr/api/source/concurrency-session-al#L8) [Outcome :18](https://g-cqd.github.io/al/fr/api/source/concurrency-session-al#L18)

```al
/// Unbounded session-typed actor state machines (`ConnectionSession`, `TaskLifecycleSession`) proven by `AemiFormal.Symbolic` IC3/PDR.
mod al.std.concurrency.session

/// Formally verified actor session state machine (`AemiFormal.Symbolic` IC3/PDR).
///
/// IC3 proves unboundedly that `ConnectionSession` stays within valid states and
/// can NEVER reach the `forbid`den `corrupted` state from `idle`.
pub session ConnectionSession {
    state idle   -> open | closed
    state open   -> authed | closed
    state authed -> closed
    state closed
    forbid corrupted
}

/// Tagged algebraic `enum` carrying heterogeneous payloads (`%enum.Outcome = type { i8, i64 }`)
/// with compile-time exhaustive `switch` checking in `AlCheck`.
pub enum Outcome {
    case empty
    case ok(i64)
    case failed(i32)

    /// Evaluates an `Outcome` exhaustively via tagged payload pattern matching.
    pub fun unwrap_or(_ outcome: Outcome, fallback: i64) -> i64 {
        switch outcome {
            case .empty     { fallback }
            case .ok(val)   { val }
            case .failed(e) { -(e as i64) }
        }
    }
}

suite "Session IC3 & Tagged Algebraic Enum" {
    test "Outcome constructs unit and payload cases and extracts payloads in exhaustive switch" {
        let a: Outcome = Outcome.empty
        let b: Outcome = Outcome.ok(42)
        let c: Outcome = Outcome.failed(7)
        Outcome.unwrap_or(a, fallback: 99) == 99
            && Outcome.unwrap_or(b, fallback: 0) == 42
            && Outcome.unwrap_or(c, fallback: 0) == -7
    }
}

```

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette
