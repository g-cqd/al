# al.std.concurrency.atomic · API · al

> Hardware atomic primitives (`Atomic<T>`) lowering to ARM64 LSE (`LDAR`/`STLR`/`LDADDAL`/`CASAL`) and ABA-safe CAS packing. (9 symbols in concurrency/atomic.al).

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
2. [MemoryOrder.has_acquire](https://g-cqd.github.io/al/fr/api/al-std-concurrency-atomic#memoryorder-has-acquire)
3. [MemoryOrder.has_release](https://g-cqd.github.io/al/fr/api/al-std-concurrency-atomic#memoryorder-has-release)
4. [Atomic](https://g-cqd.github.io/al/fr/api/al-std-concurrency-atomic#atomic)
5. [Atomic.create](https://g-cqd.github.io/al/fr/api/al-std-concurrency-atomic#atomic-create)
6. [Atomic.pack_aba](https://g-cqd.github.io/al/fr/api/al-std-concurrency-atomic#atomic-pack-aba)
7. [Atomic.unpack_aba_index](https://g-cqd.github.io/al/fr/api/al-std-concurrency-atomic#atomic-unpack-aba-index)
8. [Atomic.unpack_aba_gen](https://g-cqd.github.io/al/fr/api/al-std-concurrency-atomic#atomic-unpack-aba-gen)
9. [Atomic.cas_step](https://g-cqd.github.io/al/fr/api/al-std-concurrency-atomic#atomic-cas-step)

1. [Accueil](https://g-cqd.github.io/al/fr/)
2. [API](https://g-cqd.github.io/al/fr/api)
3. al.std.concurrency.atomic

CONCURRENCY · safe · 9 SYMBOLS · ☑ 7 VERIFIED

## al.std.concurrency.atomic

Hardware atomic primitives (\`Atomic\<T>\`) lowering to ARM64 LSE (\`LDAR\`/\`STLR\`/\`LDADDAL\`/\`CASAL\`) and ABA-safe CAS packing.

Source: [`concurrency/atomic.al`](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al)· [View concurrency/atomic.al on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/atomic.al)

Symbols in al.std.concurrency.atomic

[MemoryOrder (enum)](https://g-cqd.github.io/al/fr/api/al-std-concurrency-atomic#memoryorder) [Atomic (struct)](https://g-cqd.github.io/al/fr/api/al-std-concurrency-atomic#atomic)

## [MemoryOrder](https://g-cqd.github.io/al/fr/api/al-std-concurrency-atomic#memoryorder)

enum

```al
pub enum MemoryOrder: u8
```

Definition: [concurrency/atomic.al:5](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L5)· [GitHub L5](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/atomic.al#L5)

C++20 / Rust / ARM64 LSE memory ordering semantics for `Atomic<T>`.

Cases

`case relaxed`

`case acquire`

`case release`

`case acq_rel`

`case seq_cst`

Referenced by (5)

- [concurrency/atomic.al:77](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L77) — `MemoryOrder.has_acquire(1)`
- [concurrency/atomic.al:78](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L78) — `&& MemoryOrder.has_acquire(3)`
- [concurrency/atomic.al:79](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L79) — `&& !MemoryOrder.has_acquire(2)`
- [concurrency/atomic.al:80](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L80) — `&& MemoryOrder.has_release(2)`
- [concurrency/atomic.al:81](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L81) — `&& MemoryOrder.has_release(4)`

### [MemoryOrder.has_acquire](https://g-cqd.github.io/al/fr/api/al-std-concurrency-atomic#memoryorder-has-acquire)

method 1 requires · 1 ensures ☑ FormalSAT PROVEN (1)

```al
pub fun has_acquire(_ order: u8) -> bool
```

Definition: [concurrency/atomic.al:13](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L13)· [GitHub L13](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/atomic.al#L13)

Returns `true` when `order` guarantees acquire visibility for subsequent reads.

Referenced by (3)

- [concurrency/atomic.al:77](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L77) — `MemoryOrder.has_acquire(1)`
- [concurrency/atomic.al:78](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L78) — `&& MemoryOrder.has_acquire(3)`
- [concurrency/atomic.al:79](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L79) — `&& !MemoryOrder.has_acquire(2)`

### [MemoryOrder.has_release](https://g-cqd.github.io/al/fr/api/al-std-concurrency-atomic#memoryorder-has-release)

method 1 requires · 1 ensures ☑ FormalSAT PROVEN (1)

```al
pub fun has_release(_ order: u8) -> bool
```

Definition: [concurrency/atomic.al:22](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L22)· [GitHub L22](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/atomic.al#L22)

Returns `true` when `order` guarantees release visibility for prior writes.

Referenced by (2)

- [concurrency/atomic.al:80](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L80) — `&& MemoryOrder.has_release(2)`
- [concurrency/atomic.al:81](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L81) — `&& MemoryOrder.has_release(4)`

## [Atomic](https://g-cqd.github.io/al/fr/api/al-std-concurrency-atomic#atomic)

struct

```al
pub struct Atomic<T>
```

Definition: [concurrency/atomic.al:37](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L37)· [GitHub L37](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/atomic.al#L37)

Hardware lock-free atomic value (`Atomic<T>`) lowering directly to ARM64 LSE instructions: - `load()` -> `load atomic acquire` (`LDAR`) - `store(v)` -> `store atomic release` (`STLR`) - `fetch_add(d)` -> `atomicrmw add acq_rel` (`LDADDAL`) - `fetch_sub(d)` -> `atomicrmw sub acq_rel` (`LDADDAL`) - `compare_exchange()` -> `cmpxchg acq_rel acquire` (`CASAL`)

Fields

`var value: T`

Referenced by (11)

- [concurrency/atomic.al:41](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L41) — `pub fun create(_ initial: T) -> Atomic\<T> {`
- [concurrency/atomic.al:42](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L42) — `Atomic\<T>(value: initial)`
- [concurrency/atomic.al:76](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L76) — `let w: u32 = Atomic\<u32>.pack_aba(7, index: 42)`
- [concurrency/atomic.al:82](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L82) — `&& Atomic\<u32>.unpack_aba_gen(w) == 7`
- [concurrency/atomic.al:83](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L83) — `&& Atomic\<u32>.unpack_aba_index(w) == 42`
- [concurrency/atomic.al:84](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L84) — `&& Atomic\<u32>.cas_step(10, expected: 10, desired: 20) == 20`
- [concurrency/atomic.al:85](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L85) — `&& Atomic\<u32>.cas_step(10, expected: 99, desired: 20) == 10`
- [concurrency/atomic.al:89](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L89) — `var counter: Atomic\<u64> = Atomic\<u64>.create(10)`
- [concurrency/task.al:110](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L110) — `var hits: Atomic\<u64> = Atomic\<u64>.create(0)`
- [testing/clock.al:205](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L205) — `var virtual_now: Atomic\<u64> = Atomic\<u64>.create(1_000_000)`
- [testing/probe.al:131](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L131) — `var count: Atomic\<u64> = Atomic\<u64>.create(0)`

### [Atomic.create](https://g-cqd.github.io/al/fr/api/al-std-concurrency-atomic#atomic-create)

method ☑ FormalSAT VERIFIED

```al
pub fun create(_ initial: T) -> Atomic<T>
```

Definition: [concurrency/atomic.al:41](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L41)· [GitHub L41](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/atomic.al#L41)

Creates a new hardware atomic initialized to `initial`.

### [Atomic.pack_aba](https://g-cqd.github.io/al/fr/api/al-std-concurrency-atomic#atomic-pack-aba)

method 2 ensures ☑ FormalSAT PROVEN (3)

```al
pub fun pack_aba(_ gen: u16, index idx: u16) -> u32
```

Definition: [concurrency/atomic.al:46](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L46)· [GitHub L46](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/atomic.al#L46)

Packs a 16-bit ABA generation counter and 16-bit slot index into one 32-bit atomic word.

### [Atomic.unpack_aba_index](https://g-cqd.github.io/al/fr/api/al-std-concurrency-atomic#atomic-unpack-aba-index)

method ☑ FormalSAT VERIFIED

```al
pub fun unpack_aba_index(_ word: u32) -> u16
```

Definition: [concurrency/atomic.al:55](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L55)· [GitHub L55](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/atomic.al#L55)

Extracts the 16-bit slot index from a packed ABA atomic word.

### [Atomic.unpack_aba_gen](https://g-cqd.github.io/al/fr/api/al-std-concurrency-atomic#atomic-unpack-aba-gen)

method ☑ FormalSAT PROVEN (1)

```al
pub fun unpack_aba_gen(_ word: u32) -> u16
```

Definition: [concurrency/atomic.al:60](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L60)· [GitHub L60](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/atomic.al#L60)

Extracts the 16-bit monotonic generation counter from a packed ABA atomic word.

### [Atomic.cas_step](https://g-cqd.github.io/al/fr/api/al-std-concurrency-atomic#atomic-cas-step)

method 2 ensures ☑ FormalSAT PROVEN (2)

```al
pub fun cas_step(_ current: u32, expected: u32, desired: u32) -> u32
```

Definition: [concurrency/atomic.al:65](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L65)· [GitHub L65](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/atomic.al#L65)

Models an atomic compare-and-swap transition on a lock-free state word.

[Previous Module al.std.memory.arena](https://g-cqd.github.io/al/fr/api/al-std-memory-arena) [Next Module al.std.concurrency.parallel](https://g-cqd.github.io/al/fr/api/al-std-concurrency-parallel)

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

Sur cette page

1. [MemoryOrder](https://g-cqd.github.io/al/fr/api/al-std-concurrency-atomic#memoryorder)
2. [MemoryOrder.has_acquire](https://g-cqd.github.io/al/fr/api/al-std-concurrency-atomic#memoryorder-has-acquire)
3. [MemoryOrder.has_release](https://g-cqd.github.io/al/fr/api/al-std-concurrency-atomic#memoryorder-has-release)
4. [Atomic](https://g-cqd.github.io/al/fr/api/al-std-concurrency-atomic#atomic)
5. [Atomic.create](https://g-cqd.github.io/al/fr/api/al-std-concurrency-atomic#atomic-create)
6. [Atomic.pack_aba](https://g-cqd.github.io/al/fr/api/al-std-concurrency-atomic#atomic-pack-aba)
7. [Atomic.unpack_aba_index](https://g-cqd.github.io/al/fr/api/al-std-concurrency-atomic#atomic-unpack-aba-index)
8. [Atomic.unpack_aba_gen](https://g-cqd.github.io/al/fr/api/al-std-concurrency-atomic#atomic-unpack-aba-gen)
9. [Atomic.cas_step](https://g-cqd.github.io/al/fr/api/al-std-concurrency-atomic#atomic-cas-step)
