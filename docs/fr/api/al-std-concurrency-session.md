# al.std.concurrency.session · API · al

> Unbounded session-typed actor state machines (`ConnectionSession`, `TaskLifecycleSession`) proven by `AemiFormal.Symbolic` IC3/PDR. (3 symbols in concurrency/session.al).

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

Sur cette page

1. [ConnectionSession](https://g-cqd.github.io/al/fr/api/al-std-concurrency-session#connectionsession)
2. [Outcome](https://g-cqd.github.io/al/fr/api/al-std-concurrency-session#outcome)
3. [Outcome.unwrap_or](https://g-cqd.github.io/al/fr/api/al-std-concurrency-session#outcome-unwrap-or)

1. [Accueil](https://g-cqd.github.io/al/fr/)
2. [API](https://g-cqd.github.io/al/fr/api)
3. al.std.concurrency.session

CONCURRENCY · safe · 3 SYMBOLS · ☑ 2 VERIFIED

## al.std.concurrency.session

Unbounded session-typed actor state machines (\`ConnectionSession\`, \`TaskLifecycleSession\`) proven by \`AemiFormal.Symbolic\` IC3/PDR.

Source: [`concurrency/session.al`](https://g-cqd.github.io/al/fr/api/source/concurrency-session-al)· [View concurrency/session.al on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/session.al)

Symbols in al.std.concurrency.session

[ConnectionSession (session)](https://g-cqd.github.io/al/fr/api/al-std-concurrency-session#connectionsession) [Outcome (enum)](https://g-cqd.github.io/al/fr/api/al-std-concurrency-session#outcome)

## [ConnectionSession](https://g-cqd.github.io/al/fr/api/al-std-concurrency-session#connectionsession)

session 5 states ☑ IC3 PROVEN

```al
pub session ConnectionSession
```

Definition: [concurrency/session.al:8](https://g-cqd.github.io/al/fr/api/source/concurrency-session-al#L8)· [GitHub L8](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/session.al#L8)

Formally verified actor session state machine (`AemiFormal.Symbolic` IC3/PDR).

IC3 proves unboundedly that [`ConnectionSession`](#connectionsession) stays within valid states and
can NEVER reach the `forbid`den `corrupted` state from `idle`.

State Transitions

`state idle -> open | closed`

`state open -> authed | closed`

`state authed -> closed`

`state closed -> `

## [Outcome](https://g-cqd.github.io/al/fr/api/al-std-concurrency-session#outcome)

enum

```al
pub enum Outcome
```

Definition: [concurrency/session.al:18](https://g-cqd.github.io/al/fr/api/source/concurrency-session-al#L18)· [GitHub L18](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/session.al#L18)

Tagged algebraic `enum` carrying heterogeneous payloads (`%enum.Outcome = type { i8, i64 }`) with compile-time exhaustive `switch` checking in `AlCheck`.

Cases

`case empty`

`case ok(i64)`

`case failed(i32)`

Referenced by (7)

- [concurrency/session.al:24](https://g-cqd.github.io/al/fr/api/source/concurrency-session-al#L24) — `pub fun unwrap_or(_ outcome: Outcome, fallback: i64) -> i64 {`
- [concurrency/session.al:35](https://g-cqd.github.io/al/fr/api/source/concurrency-session-al#L35) — `let a: Outcome = Outcome.empty`
- [concurrency/session.al:36](https://g-cqd.github.io/al/fr/api/source/concurrency-session-al#L36) — `let b: Outcome = Outcome.ok(42)`
- [concurrency/session.al:37](https://g-cqd.github.io/al/fr/api/source/concurrency-session-al#L37) — `let c: Outcome = Outcome.failed(7)`
- [concurrency/session.al:38](https://g-cqd.github.io/al/fr/api/source/concurrency-session-al#L38) — `Outcome.unwrap_or(a, fallback: 99) == 99`
- [concurrency/session.al:39](https://g-cqd.github.io/al/fr/api/source/concurrency-session-al#L39) — `&& Outcome.unwrap_or(b, fallback: 0) == 42`
- [concurrency/session.al:40](https://g-cqd.github.io/al/fr/api/source/concurrency-session-al#L40) — `&& Outcome.unwrap_or(c, fallback: 0) == -7`

### [Outcome.unwrap_or](https://g-cqd.github.io/al/fr/api/al-std-concurrency-session#outcome-unwrap-or)

method ☑ FormalSAT VERIFIED

```al
pub fun unwrap_or(_ outcome: Outcome, fallback: i64) -> i64
```

Definition: [concurrency/session.al:24](https://g-cqd.github.io/al/fr/api/source/concurrency-session-al#L24)· [GitHub L24](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/session.al#L24)

Evaluates an [`Outcome`](#outcome) exhaustively via tagged payload pattern matching.

Referenced by (3)

- [concurrency/session.al:38](https://g-cqd.github.io/al/fr/api/source/concurrency-session-al#L38) — `Outcome.unwrap_or(a, fallback: 99) == 99`
- [concurrency/session.al:39](https://g-cqd.github.io/al/fr/api/source/concurrency-session-al#L39) — `&& Outcome.unwrap_or(b, fallback: 0) == 42`
- [concurrency/session.al:40](https://g-cqd.github.io/al/fr/api/source/concurrency-session-al#L40) — `&& Outcome.unwrap_or(c, fallback: 0) == -7`

[Previous Module al.std.concurrency.parallel](https://g-cqd.github.io/al/fr/api/al-std-concurrency-parallel) [Next Module al.std.concurrency.sync](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync)

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

Sur cette page

1. [ConnectionSession](https://g-cqd.github.io/al/fr/api/al-std-concurrency-session#connectionsession)
2. [Outcome](https://g-cqd.github.io/al/fr/api/al-std-concurrency-session#outcome)
3. [Outcome.unwrap_or](https://g-cqd.github.io/al/fr/api/al-std-concurrency-session#outcome-unwrap-or)
