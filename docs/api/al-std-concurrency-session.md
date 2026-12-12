# al.std.concurrency.session · API · al

> API documentation for al.std.concurrency.session (3 symbols) in concurrency/session.al.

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
3. [Outcome.unwrap_or](https://g-cqd.github.io/al/api/al-std-concurrency-session#outcome-unwrap_or)

1. [Home](https://g-cqd.github.io/al/)
2. [API](https://g-cqd.github.io/al/api)
3. al.std.concurrency.session

CONCURRENCY · safe · 3 SYMBOLS

## al.std.concurrency.session

Source: [`concurrency/session.al`](https://g-cqd.github.io/al/api/source/concurrency-session-al) · [View concurrency/session.al on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/session.al)

## ConnectionSession {#connectionsession}

`session` · **☑ IC3 PROVEN**

```al
session ConnectionSession (5 states)
```

**Definition:** [`concurrency/session.al:7`](/api/source/concurrency-session-al#L7) · [GitHub `L7`](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/session.al#L7)

Formally verified actor session state machine (`AemiFormal.Symbolic` IC3/PDR).

IC3 proves unboundedly that [`ConnectionSession`](#connectionsession) stays within valid states and
can NEVER reach the `forbid`den `corrupted` state from `idle`.

---

## Outcome {#outcome}

`enum`

```al
enum Outcome { empty, ok, failed }
```

**Definition:** [`concurrency/session.al:17`](/api/source/concurrency-session-al#L17) · [GitHub `L17`](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/session.al#L17)

Tagged algebraic `enum` carrying heterogeneous payloads (`%enum.Outcome = type { i8, i64 }`) with compile-time exhaustive `switch` checking in `AlCheck`.

**Referenced by (7):**

- [`concurrency/session.al:23`](/api/source/concurrency-session-al#L23) — `pub fun unwrap_or(_ outcome: Outcome, fallback: i64) -> i64 {`
- [`concurrency/session.al:34`](/api/source/concurrency-session-al#L34) — `let a: Outcome = Outcome.empty`
- [`concurrency/session.al:35`](/api/source/concurrency-session-al#L35) — `let b: Outcome = Outcome.ok(42)`
- [`concurrency/session.al:36`](/api/source/concurrency-session-al#L36) — `let c: Outcome = Outcome.failed(7)`
- [`concurrency/session.al:37`](/api/source/concurrency-session-al#L37) — `Outcome.unwrap_or(a, fallback: 99) == 99`
- [`concurrency/session.al:38`](/api/source/concurrency-session-al#L38) — `&& Outcome.unwrap_or(b, fallback: 0) == 42`
- [`concurrency/session.al:39`](/api/source/concurrency-session-al#L39) — `&& Outcome.unwrap_or(c, fallback: 0) == -7`

---

### Outcome.unwrap_or {#outcome-unwrap_or}

`method` · **☑ FormalSAT VERIFIED**

```al
fun Outcome.unwrap_or(outcome: named(name: "Outcome", args: []), fallback: named(name: "i64", args: [])) -> named(name: "i64", args: [])
```

**Definition:** [`concurrency/session.al:23`](/api/source/concurrency-session-al#L23) · [GitHub `L23`](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/session.al#L23)

Evaluates an [`Outcome`](#outcome) exhaustively via tagged payload pattern matching.

**Referenced by (3):**

- [`concurrency/session.al:37`](/api/source/concurrency-session-al#L37) — `Outcome.unwrap_or(a, fallback: 99) == 99`
- [`concurrency/session.al:38`](/api/source/concurrency-session-al#L38) — `&& Outcome.unwrap_or(b, fallback: 0) == 42`
- [`concurrency/session.al:39`](/api/source/concurrency-session-al#L39) — `&& Outcome.unwrap_or(c, fallback: 0) == -7`

---

[al](https://g-cqd.github.io/al/) [Guides](https://g-cqd.github.io/al/guides) [API](https://g-cqd.github.io/al/api) [Architecture](https://g-cqd.github.io/al/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

On this page

1. [ConnectionSession](https://g-cqd.github.io/al/api/al-std-concurrency-session#connectionsession)
2. [Outcome](https://g-cqd.github.io/al/api/al-std-concurrency-session#outcome)
3. [Outcome.unwrap_or](https://g-cqd.github.io/al/api/al-std-concurrency-session#outcome-unwrap_or)
