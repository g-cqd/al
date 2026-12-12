# ContinuationRegistry · al.std.testing.registry · al

> Shared ordered continuation registry backing both TestClock (key = deadline) and EventProbe<Event> (key = event threshold). — struct in al.std.testing.registry.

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

1. [compaction_floor](https://g-cqd.github.io/al/fr/api/al-std-testing-registry/continuationregistry#compaction-floor)
2. [counted_live](https://g-cqd.github.io/al/fr/api/al-std-testing-registry/continuationregistry#counted-live)
3. [stale_slots](https://g-cqd.github.io/al/fr/api/al-std-testing-registry/continuationregistry#stale-slots)
4. [should_compact](https://g-cqd.github.io/al/fr/api/al-std-testing-registry/continuationregistry#should-compact)
5. [next_waiter_id](https://g-cqd.github.io/al/fr/api/al-std-testing-registry/continuationregistry#next-waiter-id)

[API](https://g-cqd.github.io/al/fr/api) / [al.std.testing.registry](https://g-cqd.github.io/al/fr/api/al-std-testing-registry) / ContinuationRegistry

STRUCT · al.std.testing.registry

## ContinuationRegistry

[testing/registry.al:9](https://g-cqd.github.io/al/fr/api/source/testing-registry-al#L9) [View on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/testing/registry.al#L9)

```al
pub struct ContinuationRegistry<Key, Value>
```

Shared ordered continuation registry backing both [`TestClock`](/fr/api/al-std-testing-clock/testclock) (key = deadline) and `EventProbe<Event>` (key = event threshold).

Uses an ordered min-heap paired with an `O(1)` liveness table for lazy cancellation
and amortized `O(1)` heap compaction once stale slots exceed live entries above the floor.

Fields

`var live_total: usize`

`var uncounted: usize`

`var stored_slots: usize`

`var next_id: u64`

Methods (5)

[compaction_floor](https://g-cqd.github.io/al/fr/api/al-std-testing-registry/continuationregistry#compaction-floor)

Minimum stored slot count before lazy-deletion compaction triggers.

[counted_live](https://g-cqd.github.io/al/fr/api/al-std-testing-registry/continuationregistry#counted-live)

Returns the number of counted (non-harness) live parked continuations.

[stale_slots](https://g-cqd.github.io/al/fr/api/al-std-testing-registry/continuationregistry#stale-slots)

Returns the number of stale (lazily cancelled) slots currently occupying the heap.

[should_compact](https://g-cqd.github.io/al/fr/api/al-std-testing-registry/continuationregistry#should-compact)

Decides whether to compact the heap: triggers only when `stored_slots >= 32` and stale slots strictly outnumber live entries (`stale > live`), ensuring amortized `O(1)`.

[next_waiter_id](https://g-cqd.github.io/al/fr/api/al-std-testing-registry/continuationregistry#next-waiter-id)

Advances the monotonic waiter ID sequence with wrapping `u64` semantics.

## [compaction_floor](https://g-cqd.github.io/al/fr/api/al-std-testing-registry/continuationregistry#compaction-floor)

 FormalSAT VERIFIED

[L16](https://g-cqd.github.io/al/fr/api/source/testing-registry-al#L16) [GitHub L16](https://github.com/g-cqd/al/blob/main/stdlib/testing/registry.al#L16)

```al
pub fun compaction_floor() -> usize
```

Minimum stored slot count before lazy-deletion compaction triggers.

## [counted_live](https://g-cqd.github.io/al/fr/api/al-std-testing-registry/continuationregistry#counted-live)

1 requires · 2 ensures FormalSAT PROVEN (3)

[L21](https://g-cqd.github.io/al/fr/api/source/testing-registry-al#L21) [GitHub L21](https://github.com/g-cqd/al/blob/main/stdlib/testing/registry.al#L21)

```al
pub fun counted_live(_ live_total: usize, uncounted: usize) -> usize
```

Returns the number of counted (non-harness) live parked continuations.

Verified by FormalSAT: never underflows when `uncounted <= live_total`.

## [stale_slots](https://g-cqd.github.io/al/fr/api/al-std-testing-registry/continuationregistry#stale-slots)

1 requires · 1 ensures FormalSAT PROVEN (2)

[L31](https://g-cqd.github.io/al/fr/api/source/testing-registry-al#L31) [GitHub L31](https://github.com/g-cqd/al/blob/main/stdlib/testing/registry.al#L31)

```al
pub fun stale_slots(_ stored_slots: usize, live_total: usize) -> usize
```

Returns the number of stale (lazily cancelled) slots currently occupying the heap.

## [should_compact](https://g-cqd.github.io/al/fr/api/al-std-testing-registry/continuationregistry#should-compact)

2 requires · 1 ensures FormalSAT PROVEN (2)

[L41](https://g-cqd.github.io/al/fr/api/source/testing-registry-al#L41) [GitHub L41](https://github.com/g-cqd/al/blob/main/stdlib/testing/registry.al#L41)

```al
pub fun should_compact(_ stored_slots: usize, live_total: usize) -> bool
```

Decides whether to compact the heap: triggers only when `stored_slots >= 32` and stale slots strictly outnumber live entries (`stale > live`), ensuring amortized `O(1)`.

## [next_waiter_id](https://g-cqd.github.io/al/fr/api/al-std-testing-registry/continuationregistry#next-waiter-id)

 FormalSAT VERIFIED

[L51](https://g-cqd.github.io/al/fr/api/source/testing-registry-al#L51) [GitHub L51](https://github.com/g-cqd/al/blob/main/stdlib/testing/registry.al#L51)

```al
pub fun next_waiter_id(_ current: u64) -> u64
```

Advances the monotonic waiter ID sequence with wrapping `u64` semantics.

[Back to Module al.std.testing.registry](https://g-cqd.github.io/al/fr/api/al-std-testing-registry)

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

Sur cette page

1. [compaction_floor](https://g-cqd.github.io/al/fr/api/al-std-testing-registry/continuationregistry#compaction-floor)
2. [counted_live](https://g-cqd.github.io/al/fr/api/al-std-testing-registry/continuationregistry#counted-live)
3. [stale_slots](https://g-cqd.github.io/al/fr/api/al-std-testing-registry/continuationregistry#stale-slots)
4. [should_compact](https://g-cqd.github.io/al/fr/api/al-std-testing-registry/continuationregistry#should-compact)
5. [next_waiter_id](https://g-cqd.github.io/al/fr/api/al-std-testing-registry/continuationregistry#next-waiter-id)
