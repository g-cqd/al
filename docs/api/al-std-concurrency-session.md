# al.std.concurrency.session · API · al

> Unbounded session-typed actor state machines (ConnectionSession, TaskLifecycleSession) proven by AemiFormal.Symbolic IC3/PDR. (3 symbols in concurrency/session.al).

[Back](https://g-cqd.github.io/al/api)

[Guides](https://g-cqd.github.io/al/guides) [API](https://g-cqd.github.io/al/api) [Architecture](https://g-cqd.github.io/al/architecture) [GitHub](https://github.com/g-cqd/al)

Guides

- [All Guides](https://g-cqd.github.io/al/guides)
- [First Steps](https://g-cqd.github.io/al/guides/01-getting-started)
- [Data: Structs & Enums](https://g-cqd.github.io/al/guides/02-structs-and-enums)
- [Collections & Errors](https://g-cqd.github.io/al/guides/03-errors-and-collections)
- [Memory Without Headaches](https://g-cqd.github.io/al/guides/04-memory-model)
- [Protocols & Functional Style](https://g-cqd.github.io/al/guides/05-protocols-and-fp)
- [KeyPaths, Builders & Metaprogramming](https://g-cqd.github.io/al/guides/06-metaprogramming-and-dsls)
- [Contracts, Proofs & Reflection](https://g-cqd.github.io/al/guides/07-verification-and-reflection)
- [SIMD, Constant-Time & WebAssembly](https://g-cqd.github.io/al/guides/08-simd-and-wasm)
- [Actors & Native Hot Reload](https://g-cqd.github.io/al/guides/09-actors-and-hot-reload)
- [Backends, Linking & Packages](https://g-cqd.github.io/al/guides/10-backends-linking-packages)
- [Syntax Highlighting & Tooling](https://g-cqd.github.io/al/guides/11-syntax-highlighting)
- [Concurrency, Sync, Native FFI & Testing](https://g-cqd.github.io/al/guides/12-concurrency-sync-and-testing)
- [Documentation Format & API Site Generation](https://g-cqd.github.io/al/guides/13-documentation-format)

Reference

- [Standard Library API](https://g-cqd.github.io/al/api)
- [Architecture](https://g-cqd.github.io/al/architecture)

Navigation

Guides

- [All Guides](https://g-cqd.github.io/al/guides)
- [First Steps](https://g-cqd.github.io/al/guides/01-getting-started)
- [Data: Structs & Enums](https://g-cqd.github.io/al/guides/02-structs-and-enums)
- [Collections & Errors](https://g-cqd.github.io/al/guides/03-errors-and-collections)
- [Memory Without Headaches](https://g-cqd.github.io/al/guides/04-memory-model)
- [Protocols & Functional Style](https://g-cqd.github.io/al/guides/05-protocols-and-fp)
- [KeyPaths, Builders & Metaprogramming](https://g-cqd.github.io/al/guides/06-metaprogramming-and-dsls)
- [Contracts, Proofs & Reflection](https://g-cqd.github.io/al/guides/07-verification-and-reflection)
- [SIMD, Constant-Time & WebAssembly](https://g-cqd.github.io/al/guides/08-simd-and-wasm)
- [Actors & Native Hot Reload](https://g-cqd.github.io/al/guides/09-actors-and-hot-reload)
- [Backends, Linking & Packages](https://g-cqd.github.io/al/guides/10-backends-linking-packages)
- [Syntax Highlighting & Tooling](https://g-cqd.github.io/al/guides/11-syntax-highlighting)
- [Concurrency, Sync, Native FFI & Testing](https://g-cqd.github.io/al/guides/12-concurrency-sync-and-testing)
- [Documentation Format & API Site Generation](https://g-cqd.github.io/al/guides/13-documentation-format)

Reference

- [Standard Library API](https://g-cqd.github.io/al/api)
- [Architecture](https://g-cqd.github.io/al/architecture)

On this page

1. [ConnectionSession](https://g-cqd.github.io/al/api/al-std-concurrency-session#connectionsession)
2. [Outcome](https://g-cqd.github.io/al/api/al-std-concurrency-session#outcome)
3. [Outcome.unwrap_or](https://g-cqd.github.io/al/api/al-std-concurrency-session#outcome-unwrap-or)

1. [Home](https://g-cqd.github.io/al/)
2. [API](https://g-cqd.github.io/al/api)
3. al.std.concurrency.session

CONCURRENCY · safe · 3 SYMBOLS · 2 VERIFIED

## al.std.concurrency.session

Unbounded session-typed actor state machines ([`ConnectionSession`](#connectionsession), `TaskLifecycleSession`) proven by `AemiFormal.Symbolic` IC3/PDR.

Source [concurrency/session.al](https://g-cqd.github.io/al/api/source/concurrency-session-al) [View on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/session.al)

Topics

Protocols & Sessions

[ConnectionSession](https://g-cqd.github.io/al/api/al-std-concurrency-session#connectionsession)

Formally verified actor session state machine (`AemiFormal.Symbolic` IC3/PDR).

Enumerations

[Outcome](https://g-cqd.github.io/al/api/al-std-concurrency-session#outcome)

Tagged algebraic `enum` carrying heterogeneous payloads (`%enum.Outcome = type { i8, i64 }`) with compile-time exhaustive `switch` checking in `AlCheck`.

## [ConnectionSession](https://g-cqd.github.io/al/api/al-std-concurrency-session#connectionsession)

session 5 states IC3 PROVEN

[concurrency/session.al:8](https://g-cqd.github.io/al/api/source/concurrency-session-al#L8) [GitHub L8](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/session.al#L8)

```al
pub session ConnectionSession
```

Formally verified actor session state machine (`AemiFormal.Symbolic` IC3/PDR).

IC3 proves unboundedly that [`ConnectionSession`](#connectionsession) stays within valid states and
can NEVER reach the `forbid`den `corrupted` state from `idle`.

State Transitions

`state idle -> open | closed`

`state open -> authed | closed`

`state authed -> closed`

`state closed -> `

## [Outcome](https://g-cqd.github.io/al/api/al-std-concurrency-session#outcome)

enum

[concurrency/session.al:18](https://g-cqd.github.io/al/api/source/concurrency-session-al#L18) [GitHub L18](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/session.al#L18)

```al
pub enum Outcome
```

Tagged algebraic `enum` carrying heterogeneous payloads (`%enum.Outcome = type { i8, i64 }`) with compile-time exhaustive `switch` checking in `AlCheck`.

Cases

`case empty`

`case ok(i64)`

`case failed(i32)`

Methods

### [Outcome.unwrap_or](https://g-cqd.github.io/al/api/al-std-concurrency-session#outcome-unwrap-or)

method FormalSAT VERIFIED

[concurrency/session.al:24](https://g-cqd.github.io/al/api/source/concurrency-session-al#L24) [GitHub L24](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/session.al#L24)

```al
pub fun unwrap_or(_ outcome: Outcome, fallback: i64) -> i64
```

Evaluates an [`Outcome`](#outcome) exhaustively via tagged payload pattern matching.

[Previous Module al.std.concurrency.parallel](https://g-cqd.github.io/al/api/al-std-concurrency-parallel) [Next Module al.std.concurrency.sync](https://g-cqd.github.io/al/api/al-std-concurrency-sync)

[al](https://g-cqd.github.io/al/) [Guides](https://g-cqd.github.io/al/guides) [API](https://g-cqd.github.io/al/api) [Architecture](https://g-cqd.github.io/al/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

On this page

1. [ConnectionSession](https://g-cqd.github.io/al/api/al-std-concurrency-session#connectionsession)
2. [Outcome](https://g-cqd.github.io/al/api/al-std-concurrency-session#outcome)
3. [Outcome.unwrap_or](https://g-cqd.github.io/al/api/al-std-concurrency-session#outcome-unwrap-or)
