# al.std.testing.registry · API · al

> Explicit continuation suspension registry (`ContinuationRegistry`) preventing lost wakeups and double-resume bugs in async tests. (6 symbols in testing/registry.al).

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

1. [ContinuationRegistry](https://g-cqd.github.io/al/fr/api/al-std-testing-registry#continuationregistry)
2. [ContinuationRegistry.compaction_floor](https://g-cqd.github.io/al/fr/api/al-std-testing-registry#continuationregistry-compaction-floor)
3. [ContinuationRegistry.counted_live](https://g-cqd.github.io/al/fr/api/al-std-testing-registry#continuationregistry-counted-live)
4. [ContinuationRegistry.stale_slots](https://g-cqd.github.io/al/fr/api/al-std-testing-registry#continuationregistry-stale-slots)
5. [ContinuationRegistry.should_compact](https://g-cqd.github.io/al/fr/api/al-std-testing-registry#continuationregistry-should-compact)
6. [ContinuationRegistry.next_waiter_id](https://g-cqd.github.io/al/fr/api/al-std-testing-registry#continuationregistry-next-waiter-id)

1. [Accueil](https://g-cqd.github.io/al/fr/)
2. [API](https://g-cqd.github.io/al/fr/api)
3. al.std.testing.registry

TESTING · safe · 6 SYMBOLS · ☑ 5 VERIFIED

## al.std.testing.registry

Explicit continuation suspension registry (\`ContinuationRegistry\`) preventing lost wakeups and double-resume bugs in async tests.

Source: [`testing/registry.al`](https://g-cqd.github.io/al/fr/api/source/testing-registry-al)· [View testing/registry.al on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/testing/registry.al)

Symbols in al.std.testing.registry

[ContinuationRegistry (struct)](https://g-cqd.github.io/al/fr/api/al-std-testing-registry#continuationregistry)

## [ContinuationRegistry](https://g-cqd.github.io/al/fr/api/al-std-testing-registry#continuationregistry)

struct

```al
pub struct ContinuationRegistry<Key, Value>
```

Definition: [testing/registry.al:9](https://g-cqd.github.io/al/fr/api/source/testing-registry-al#L9)· [GitHub L9](https://github.com/g-cqd/al/blob/main/stdlib/testing/registry.al#L9)

Shared ordered continuation registry backing both [`TestClock`](/fr/api/al-std-testing-clock#testclock) (key = deadline) and `EventProbe<Event>` (key = event threshold).

Uses an ordered min-heap paired with an `O(1)` liveness table for lazy cancellation
and amortized `O(1)` heap compaction once stale slots exceed live entries above the floor.

Fields

`var live_total: usize`

`var uncounted: usize`

`var stored_slots: usize`

`var next_id: u64`

Referenced by (5)

- [testing/registry.al:58](https://g-cqd.github.io/al/fr/api/source/testing-registry-al#L58) — `ContinuationRegistry\<u64, u32>.counted_live(5, uncounted: u as usize) == 5 - (u as usize)`
- [testing/registry.al:62](https://g-cqd.github.io/al/fr/api/source/testing-registry-al#L62) — `!ContinuationRegistry\<u64, u32>.should_compact(20, live_total: 2)`
- [testing/registry.al:63](https://g-cqd.github.io/al/fr/api/source/testing-registry-al#L63) — `&& !ContinuationRegistry\<u64, u32>.should_compact(32, live_total: 16)`
- [testing/registry.al:64](https://g-cqd.github.io/al/fr/api/source/testing-registry-al#L64) — `&& ContinuationRegistry\<u64, u32>.should_compact(33, live_total: 16)`
- [testing/registry.al:65](https://g-cqd.github.io/al/fr/api/source/testing-registry-al#L65) — `&& ContinuationRegistry\<u64, u32>.stale_slots(40, live_total: 12) == 28`

### [ContinuationRegistry.compaction_floor](https://g-cqd.github.io/al/fr/api/al-std-testing-registry#continuationregistry-compaction-floor)

method ☑ FormalSAT VERIFIED

```al
pub fun compaction_floor() -> usize
```

Definition: [testing/registry.al:16](https://g-cqd.github.io/al/fr/api/source/testing-registry-al#L16)· [GitHub L16](https://github.com/g-cqd/al/blob/main/stdlib/testing/registry.al#L16)

Minimum stored slot count before lazy-deletion compaction triggers.

### [ContinuationRegistry.counted_live](https://g-cqd.github.io/al/fr/api/al-std-testing-registry#continuationregistry-counted-live)

method 1 requires · 2 ensures ☑ FormalSAT PROVEN (3)

```al
pub fun counted_live(_ live_total: usize, uncounted: usize) -> usize
```

Definition: [testing/registry.al:21](https://g-cqd.github.io/al/fr/api/source/testing-registry-al#L21)· [GitHub L21](https://github.com/g-cqd/al/blob/main/stdlib/testing/registry.al#L21)

Returns the number of counted (non-harness) live parked continuations.

Verified by FormalSAT: never underflows when `uncounted <= live_total`.

### [ContinuationRegistry.stale_slots](https://g-cqd.github.io/al/fr/api/al-std-testing-registry#continuationregistry-stale-slots)

method 1 requires · 1 ensures ☑ FormalSAT PROVEN (2)

```al
pub fun stale_slots(_ stored_slots: usize, live_total: usize) -> usize
```

Definition: [testing/registry.al:31](https://g-cqd.github.io/al/fr/api/source/testing-registry-al#L31)· [GitHub L31](https://github.com/g-cqd/al/blob/main/stdlib/testing/registry.al#L31)

Returns the number of stale (lazily cancelled) slots currently occupying the heap.

### [ContinuationRegistry.should_compact](https://g-cqd.github.io/al/fr/api/al-std-testing-registry#continuationregistry-should-compact)

method 2 requires · 1 ensures ☑ FormalSAT PROVEN (2)

```al
pub fun should_compact(_ stored_slots: usize, live_total: usize) -> bool
```

Definition: [testing/registry.al:41](https://g-cqd.github.io/al/fr/api/source/testing-registry-al#L41)· [GitHub L41](https://github.com/g-cqd/al/blob/main/stdlib/testing/registry.al#L41)

Decides whether to compact the heap: triggers only when `stored_slots >= 32` and stale slots strictly outnumber live entries (`stale > live`), ensuring amortized `O(1)`.

### [ContinuationRegistry.next_waiter_id](https://g-cqd.github.io/al/fr/api/al-std-testing-registry#continuationregistry-next-waiter-id)

method ☑ FormalSAT VERIFIED

```al
pub fun next_waiter_id(_ current: u64) -> u64
```

Definition: [testing/registry.al:51](https://g-cqd.github.io/al/fr/api/source/testing-registry-al#L51)· [GitHub L51](https://github.com/g-cqd/al/blob/main/stdlib/testing/registry.al#L51)

Advances the monotonic waiter ID sequence with wrapping `u64` semantics.

[Previous Module al.std.testing.property](https://g-cqd.github.io/al/fr/api/al-std-testing-property) [Next Module al.std.testing.task_spy](https://g-cqd.github.io/al/fr/api/al-std-testing-task_spy)

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

Sur cette page

1. [ContinuationRegistry](https://g-cqd.github.io/al/fr/api/al-std-testing-registry#continuationregistry)
2. [ContinuationRegistry.compaction_floor](https://g-cqd.github.io/al/fr/api/al-std-testing-registry#continuationregistry-compaction-floor)
3. [ContinuationRegistry.counted_live](https://g-cqd.github.io/al/fr/api/al-std-testing-registry#continuationregistry-counted-live)
4. [ContinuationRegistry.stale_slots](https://g-cqd.github.io/al/fr/api/al-std-testing-registry#continuationregistry-stale-slots)
5. [ContinuationRegistry.should_compact](https://g-cqd.github.io/al/fr/api/al-std-testing-registry#continuationregistry-should-compact)
6. [ContinuationRegistry.next_waiter_id](https://g-cqd.github.io/al/fr/api/al-std-testing-registry#continuationregistry-next-waiter-id)
