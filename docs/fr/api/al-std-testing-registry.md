# al.std.testing.registry · API · al

> API documentation for al.std.testing.registry (6 symbols) in testing/registry.al.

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
2. [ContinuationRegistry.compaction_floor](https://g-cqd.github.io/al/fr/api/al-std-testing-registry#continuationregistry-compaction_floor)
3. [ContinuationRegistry.counted_live](https://g-cqd.github.io/al/fr/api/al-std-testing-registry#continuationregistry-counted_live)
4. [ContinuationRegistry.stale_slots](https://g-cqd.github.io/al/fr/api/al-std-testing-registry#continuationregistry-stale_slots)
5. [ContinuationRegistry.should_compact](https://g-cqd.github.io/al/fr/api/al-std-testing-registry#continuationregistry-should_compact)
6. [ContinuationRegistry.next_waiter_id](https://g-cqd.github.io/al/fr/api/al-std-testing-registry#continuationregistry-next_waiter_id)

1. [Accueil](https://g-cqd.github.io/al/fr/)
2. [API](https://g-cqd.github.io/al/fr/api)
3. al.std.testing.registry

TESTING · safe · 6 SYMBOLS

## al.std.testing.registry

Source: [`testing/registry.al`](https://g-cqd.github.io/al/fr/api/source/testing-registry-al) · [View testing/registry.al on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/testing/registry.al)

## ContinuationRegistry {#continuationregistry}

`struct`

```al
public struct ContinuationRegistry
```

**Definition:** [`testing/registry.al:8`](/fr/api/source/testing-registry-al#L8) · [GitHub `L8`](https://github.com/g-cqd/al/blob/main/stdlib/testing/registry.al#L8)

Shared ordered continuation registry backing both [`TestClock`](/fr/api/al-std-testing-clock#testclock) (key = deadline) and `EventProbe<Event>` (key = event threshold).

Uses an ordered min-heap paired with an `O(1)` liveness table for lazy cancellation
and amortized `O(1)` heap compaction once stale slots exceed live entries above the floor.

**Referenced by (5):**

- [`testing/registry.al:57`](/fr/api/source/testing-registry-al#L57) — `ContinuationRegistry<u64, u32>.counted_live(5, uncounted: u as usize) == 5 - (u as usize)`
- [`testing/registry.al:61`](/fr/api/source/testing-registry-al#L61) — `!ContinuationRegistry<u64, u32>.should_compact(20, live_total: 2)`
- [`testing/registry.al:62`](/fr/api/source/testing-registry-al#L62) — `&& !ContinuationRegistry<u64, u32>.should_compact(32, live_total: 16)`
- [`testing/registry.al:63`](/fr/api/source/testing-registry-al#L63) — `&& ContinuationRegistry<u64, u32>.should_compact(33, live_total: 16)`
- [`testing/registry.al:64`](/fr/api/source/testing-registry-al#L64) — `&& ContinuationRegistry<u64, u32>.stale_slots(40, live_total: 12) == 28`

---

### ContinuationRegistry.compaction_floor {#continuationregistry-compaction_floor}

`method` · **☑ FormalSAT VERIFIED**

```al
fun ContinuationRegistry.compaction_floor() -> named(name: "usize", args: [])
```

**Definition:** [`testing/registry.al:15`](/fr/api/source/testing-registry-al#L15) · [GitHub `L15`](https://github.com/g-cqd/al/blob/main/stdlib/testing/registry.al#L15)

Minimum stored slot count before lazy-deletion compaction triggers.

---

### ContinuationRegistry.counted_live {#continuationregistry-counted_live}

`method` · `1 requires · 2 ensures` · **☑ FormalSAT PROVEN (3)**

```al
fun ContinuationRegistry.counted_live(live_total: named(name: "usize", args: []), uncounted: named(name: "usize", args: [])) -> named(name: "usize", args: [])
```

**Definition:** [`testing/registry.al:20`](/fr/api/source/testing-registry-al#L20) · [GitHub `L20`](https://github.com/g-cqd/al/blob/main/stdlib/testing/registry.al#L20)

Returns the number of counted (non-harness) live parked continuations.

Verified by FormalSAT: never underflows when `uncounted <= live_total`.

---

### ContinuationRegistry.stale_slots {#continuationregistry-stale_slots}

`method` · `1 requires · 1 ensures` · **☑ FormalSAT PROVEN (2)**

```al
fun ContinuationRegistry.stale_slots(stored_slots: named(name: "usize", args: []), live_total: named(name: "usize", args: [])) -> named(name: "usize", args: [])
```

**Definition:** [`testing/registry.al:30`](/fr/api/source/testing-registry-al#L30) · [GitHub `L30`](https://github.com/g-cqd/al/blob/main/stdlib/testing/registry.al#L30)

Returns the number of stale (lazily cancelled) slots currently occupying the heap.

---

### ContinuationRegistry.should_compact {#continuationregistry-should_compact}

`method` · `2 requires · 1 ensures` · **☑ FormalSAT PROVEN (2)**

```al
fun ContinuationRegistry.should_compact(stored_slots: named(name: "usize", args: []), live_total: named(name: "usize", args: [])) -> named(name: "bool", args: [])
```

**Definition:** [`testing/registry.al:40`](/fr/api/source/testing-registry-al#L40) · [GitHub `L40`](https://github.com/g-cqd/al/blob/main/stdlib/testing/registry.al#L40)

Decides whether to compact the heap: triggers only when `stored_slots >= 32` and stale slots strictly outnumber live entries (`stale > live`), ensuring amortized `O(1)`.

---

### ContinuationRegistry.next_waiter_id {#continuationregistry-next_waiter_id}

`method` · **☑ FormalSAT VERIFIED**

```al
fun ContinuationRegistry.next_waiter_id(current: named(name: "u64", args: [])) -> named(name: "u64", args: [])
```

**Definition:** [`testing/registry.al:50`](/fr/api/source/testing-registry-al#L50) · [GitHub `L50`](https://github.com/g-cqd/al/blob/main/stdlib/testing/registry.al#L50)

Advances the monotonic waiter ID sequence with wrapping `u64` semantics.

---

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

Sur cette page

1. [ContinuationRegistry](https://g-cqd.github.io/al/fr/api/al-std-testing-registry#continuationregistry)
2. [ContinuationRegistry.compaction_floor](https://g-cqd.github.io/al/fr/api/al-std-testing-registry#continuationregistry-compaction_floor)
3. [ContinuationRegistry.counted_live](https://g-cqd.github.io/al/fr/api/al-std-testing-registry#continuationregistry-counted_live)
4. [ContinuationRegistry.stale_slots](https://g-cqd.github.io/al/fr/api/al-std-testing-registry#continuationregistry-stale_slots)
5. [ContinuationRegistry.should_compact](https://g-cqd.github.io/al/fr/api/al-std-testing-registry#continuationregistry-should_compact)
6. [ContinuationRegistry.next_waiter_id](https://g-cqd.github.io/al/fr/api/al-std-testing-registry#continuationregistry-next_waiter_id)
