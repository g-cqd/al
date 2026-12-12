# al.std.concurrency.atomic · API · al

> API documentation for al.std.concurrency.atomic (9 symbols) in concurrency/atomic.al.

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

1. [MemoryOrder](https://g-cqd.github.io/al/fr/api/al-std-concurrency-atomic#memoryorder)
2. [MemoryOrder.has_acquire](https://g-cqd.github.io/al/fr/api/al-std-concurrency-atomic#memoryorder-has_acquire)
3. [MemoryOrder.has_release](https://g-cqd.github.io/al/fr/api/al-std-concurrency-atomic#memoryorder-has_release)
4. [Atomic](https://g-cqd.github.io/al/fr/api/al-std-concurrency-atomic#atomic)
5. [Atomic.create](https://g-cqd.github.io/al/fr/api/al-std-concurrency-atomic#atomic-create)
6. [Atomic.pack_aba](https://g-cqd.github.io/al/fr/api/al-std-concurrency-atomic#atomic-pack_aba)
7. [Atomic.unpack_aba_index](https://g-cqd.github.io/al/fr/api/al-std-concurrency-atomic#atomic-unpack_aba_index)
8. [Atomic.unpack_aba_gen](https://g-cqd.github.io/al/fr/api/al-std-concurrency-atomic#atomic-unpack_aba_gen)
9. [Atomic.cas_step](https://g-cqd.github.io/al/fr/api/al-std-concurrency-atomic#atomic-cas_step)

1. [Accueil](https://g-cqd.github.io/al/fr/)
2. [API](https://g-cqd.github.io/al/fr/api)
3. al.std.concurrency.atomic

CONCURRENCY · safe · 9 SYMBOLS

## al.std.concurrency.atomic

Source: [`concurrency/atomic.al`](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al) · [View concurrency/atomic.al on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/atomic.al)

## MemoryOrder {#memoryorder}

`enum`

```al
enum MemoryOrder { relaxed, acquire, release, acq_rel, seq_cst }
```

**Definition:** [`concurrency/atomic.al:4`](/fr/api/source/concurrency-atomic-al#L4) · [GitHub `L4`](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/atomic.al#L4)

C++20 / Rust / ARM64 LSE memory ordering semantics for `Atomic<T>`.

**Referenced by (5):**

- [`concurrency/atomic.al:76`](/fr/api/source/concurrency-atomic-al#L76) — `MemoryOrder.has_acquire(1)`
- [`concurrency/atomic.al:77`](/fr/api/source/concurrency-atomic-al#L77) — `&& MemoryOrder.has_acquire(3)`
- [`concurrency/atomic.al:78`](/fr/api/source/concurrency-atomic-al#L78) — `&& !MemoryOrder.has_acquire(2)`
- [`concurrency/atomic.al:79`](/fr/api/source/concurrency-atomic-al#L79) — `&& MemoryOrder.has_release(2)`
- [`concurrency/atomic.al:80`](/fr/api/source/concurrency-atomic-al#L80) — `&& MemoryOrder.has_release(4)`

---

### MemoryOrder.has_acquire {#memoryorder-has_acquire}

`method` · `1 requires · 1 ensures` · **☑ FormalSAT PROVEN (1)**

```al
fun MemoryOrder.has_acquire(order: named(name: "u8", args: [])) -> named(name: "bool", args: [])
```

**Definition:** [`concurrency/atomic.al:12`](/fr/api/source/concurrency-atomic-al#L12) · [GitHub `L12`](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/atomic.al#L12)

Returns `true` when `order` guarantees acquire visibility for subsequent reads.

**Referenced by (3):**

- [`concurrency/atomic.al:76`](/fr/api/source/concurrency-atomic-al#L76) — `MemoryOrder.has_acquire(1)`
- [`concurrency/atomic.al:77`](/fr/api/source/concurrency-atomic-al#L77) — `&& MemoryOrder.has_acquire(3)`
- [`concurrency/atomic.al:78`](/fr/api/source/concurrency-atomic-al#L78) — `&& !MemoryOrder.has_acquire(2)`

---

### MemoryOrder.has_release {#memoryorder-has_release}

`method` · `1 requires · 1 ensures` · **☑ FormalSAT PROVEN (1)**

```al
fun MemoryOrder.has_release(order: named(name: "u8", args: [])) -> named(name: "bool", args: [])
```

**Definition:** [`concurrency/atomic.al:21`](/fr/api/source/concurrency-atomic-al#L21) · [GitHub `L21`](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/atomic.al#L21)

Returns `true` when `order` guarantees release visibility for prior writes.

**Referenced by (2):**

- [`concurrency/atomic.al:79`](/fr/api/source/concurrency-atomic-al#L79) — `&& MemoryOrder.has_release(2)`
- [`concurrency/atomic.al:80`](/fr/api/source/concurrency-atomic-al#L80) — `&& MemoryOrder.has_release(4)`

---

## Atomic {#atomic}

`struct`

```al
public struct Atomic
```

**Definition:** [`concurrency/atomic.al:36`](/fr/api/source/concurrency-atomic-al#L36) · [GitHub `L36`](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/atomic.al#L36)

Hardware lock-free atomic value (`Atomic<T>`) lowering directly to ARM64 LSE instructions: - `load()` -> `load atomic acquire` (`LDAR`) - `store(v)` -> `store atomic release` (`STLR`) - `fetch_add(d)` -> `atomicrmw add acq_rel` (`LDADDAL`) - `fetch_sub(d)` -> `atomicrmw sub acq_rel` (`LDADDAL`) - `compare_exchange()` -> `cmpxchg acq_rel acquire` (`CASAL`)

**Referenced by (11):**

- [`concurrency/atomic.al:40`](/fr/api/source/concurrency-atomic-al#L40) — `pub fun create(_ initial: T) -> Atomic<T> {`
- [`concurrency/atomic.al:41`](/fr/api/source/concurrency-atomic-al#L41) — `Atomic<T>(value: initial)`
- [`concurrency/atomic.al:75`](/fr/api/source/concurrency-atomic-al#L75) — `let w: u32 = Atomic<u32>.pack_aba(7, index: 42)`
- [`concurrency/atomic.al:81`](/fr/api/source/concurrency-atomic-al#L81) — `&& Atomic<u32>.unpack_aba_gen(w) == 7`
- [`concurrency/atomic.al:82`](/fr/api/source/concurrency-atomic-al#L82) — `&& Atomic<u32>.unpack_aba_index(w) == 42`
- [`concurrency/atomic.al:83`](/fr/api/source/concurrency-atomic-al#L83) — `&& Atomic<u32>.cas_step(10, expected: 10, desired: 20) == 20`
- [`concurrency/atomic.al:84`](/fr/api/source/concurrency-atomic-al#L84) — `&& Atomic<u32>.cas_step(10, expected: 99, desired: 20) == 10`
- [`concurrency/atomic.al:88`](/fr/api/source/concurrency-atomic-al#L88) — `var counter: Atomic<u64> = Atomic<u64>.create(10)`
- [`concurrency/task.al:109`](/fr/api/source/concurrency-task-al#L109) — `var hits: Atomic<u64> = Atomic<u64>.create(0)`
- [`testing/clock.al:197`](/fr/api/source/testing-clock-al#L197) — `var virtual_now: Atomic<u64> = Atomic<u64>.create(1_000_000)`
- [`testing/probe.al:130`](/fr/api/source/testing-probe-al#L130) — `var count: Atomic<u64> = Atomic<u64>.create(0)`

---

### Atomic.create {#atomic-create}

`method` · **☑ FormalSAT VERIFIED**

```al
fun Atomic.create(initial: named(name: "T", args: [])) -> named(name: "Atomic", args: [AlParse.TypeExpr.named(name: "T", args: [])])
```

**Definition:** [`concurrency/atomic.al:40`](/fr/api/source/concurrency-atomic-al#L40) · [GitHub `L40`](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/atomic.al#L40)

Creates a new hardware atomic initialized to `initial`.

---

### Atomic.pack_aba {#atomic-pack_aba}

`method` · `2 ensures` · **☑ FormalSAT PROVEN (3)**

```al
fun Atomic.pack_aba(gen: named(name: "u16", args: []), idx: named(name: "u16", args: [])) -> named(name: "u32", args: [])
```

**Definition:** [`concurrency/atomic.al:45`](/fr/api/source/concurrency-atomic-al#L45) · [GitHub `L45`](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/atomic.al#L45)

Packs a 16-bit ABA generation counter and 16-bit slot index into one 32-bit atomic word.

---

### Atomic.unpack_aba_index {#atomic-unpack_aba_index}

`method` · **☑ FormalSAT VERIFIED**

```al
fun Atomic.unpack_aba_index(word: named(name: "u32", args: [])) -> named(name: "u16", args: [])
```

**Definition:** [`concurrency/atomic.al:54`](/fr/api/source/concurrency-atomic-al#L54) · [GitHub `L54`](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/atomic.al#L54)

Extracts the 16-bit slot index from a packed ABA atomic word.

---

### Atomic.unpack_aba_gen {#atomic-unpack_aba_gen}

`method` · **☑ FormalSAT PROVEN (1)**

```al
fun Atomic.unpack_aba_gen(word: named(name: "u32", args: [])) -> named(name: "u16", args: [])
```

**Definition:** [`concurrency/atomic.al:59`](/fr/api/source/concurrency-atomic-al#L59) · [GitHub `L59`](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/atomic.al#L59)

Extracts the 16-bit monotonic generation counter from a packed ABA atomic word.

---

### Atomic.cas_step {#atomic-cas_step}

`method` · `2 ensures` · **☑ FormalSAT PROVEN (2)**

```al
fun Atomic.cas_step(current: named(name: "u32", args: []), expected: named(name: "u32", args: []), desired: named(name: "u32", args: [])) -> named(name: "u32", args: [])
```

**Definition:** [`concurrency/atomic.al:64`](/fr/api/source/concurrency-atomic-al#L64) · [GitHub `L64`](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/atomic.al#L64)

Models an atomic compare-and-swap transition on a lock-free state word.

---

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

Sur cette page

1. [MemoryOrder](https://g-cqd.github.io/al/fr/api/al-std-concurrency-atomic#memoryorder)
2. [MemoryOrder.has_acquire](https://g-cqd.github.io/al/fr/api/al-std-concurrency-atomic#memoryorder-has_acquire)
3. [MemoryOrder.has_release](https://g-cqd.github.io/al/fr/api/al-std-concurrency-atomic#memoryorder-has_release)
4. [Atomic](https://g-cqd.github.io/al/fr/api/al-std-concurrency-atomic#atomic)
5. [Atomic.create](https://g-cqd.github.io/al/fr/api/al-std-concurrency-atomic#atomic-create)
6. [Atomic.pack_aba](https://g-cqd.github.io/al/fr/api/al-std-concurrency-atomic#atomic-pack_aba)
7. [Atomic.unpack_aba_index](https://g-cqd.github.io/al/fr/api/al-std-concurrency-atomic#atomic-unpack_aba_index)
8. [Atomic.unpack_aba_gen](https://g-cqd.github.io/al/fr/api/al-std-concurrency-atomic#atomic-unpack_aba_gen)
9. [Atomic.cas_step](https://g-cqd.github.io/al/fr/api/al-std-concurrency-atomic#atomic-cas_step)
