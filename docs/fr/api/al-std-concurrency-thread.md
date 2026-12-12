# al.std.concurrency.thread · API · al

> API documentation for al.std.concurrency.thread (7 symbols) in concurrency/thread.al.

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

1. [sysconf](https://g-cqd.github.io/al/fr/api/al-std-concurrency-thread#sysconf)
2. [Thread](https://g-cqd.github.io/al/fr/api/al-std-concurrency-thread#thread)
3. [Thread.sc_nprocessors_onln](https://g-cqd.github.io/al/fr/api/al-std-concurrency-thread#thread-sc_nprocessors_onln)
4. [Thread.online_cpus](https://g-cqd.github.io/al/fr/api/al-std-concurrency-thread#thread-online_cpus)
5. [WorkStealingDeque](https://g-cqd.github.io/al/fr/api/al-std-concurrency-thread#workstealingdeque)
6. [WorkStealingDeque.slot](https://g-cqd.github.io/al/fr/api/al-std-concurrency-thread#workstealingdeque-slot)
7. [WorkStealingDeque.steal_victim](https://g-cqd.github.io/al/fr/api/al-std-concurrency-thread#workstealingdeque-steal_victim)

1. [Accueil](https://g-cqd.github.io/al/fr/)
2. [API](https://g-cqd.github.io/al/fr/api)
3. al.std.concurrency.thread

CONCURRENCY · safe · 7 SYMBOLS

## al.std.concurrency.thread

Source: [`concurrency/thread.al`](https://g-cqd.github.io/al/fr/api/source/concurrency-thread-al) · [View concurrency/thread.al on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/thread.al)

## sysconf {#sysconf}

`function` · **☑ FormalSAT VERIFIED**

```al
fun sysconf(name: named(name: "i32", args: [])) -> named(name: "i64", args: [])
```

**Definition:** [`concurrency/thread.al:4`](/fr/api/source/concurrency-thread-al#L4) · [GitHub `L4`](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/thread.al#L4)

POSIX `sysconf(3)` (`_SC_NPROCESSORS_ONLN = 58` on macOS / Apple Silicon).

**Referenced by (1):**

- [`concurrency/thread.al:12`](/fr/api/source/concurrency-thread-al#L12) — `let raw: i64 = sysconf(Thread.sc_nprocessors_onln())`

---

## Thread {#thread}

`struct`

```al
public struct Thread
```

**Definition:** [`concurrency/thread.al:7`](/fr/api/source/concurrency-thread-al#L7) · [GitHub `L7`](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/thread.al#L7)

OS hardware thread topology helpers written directly in `al` via `native` syscalls.

**Referenced by (2):**

- [`concurrency/thread.al:12`](/fr/api/source/concurrency-thread-al#L12) — `let raw: i64 = sysconf(Thread.sc_nprocessors_onln())`
- [`concurrency/thread.al:47`](/fr/api/source/concurrency-thread-al#L47) — `Thread.online_cpus() >= 1`

---

### Thread.sc_nprocessors_onln {#thread-sc_nprocessors_onln}

`method` · **☑ FormalSAT VERIFIED**

```al
fun Thread.sc_nprocessors_onln() -> named(name: "i32", args: [])
```

**Definition:** [`concurrency/thread.al:8`](/fr/api/source/concurrency-thread-al#L8) · [GitHub `L8`](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/thread.al#L8)

**Referenced by (1):**

- [`concurrency/thread.al:12`](/fr/api/source/concurrency-thread-al#L12) — `let raw: i64 = sysconf(Thread.sc_nprocessors_onln())`

---

### Thread.online_cpus {#thread-online_cpus}

`method` · **☑ FormalSAT VERIFIED**

```al
fun Thread.online_cpus() -> named(name: "usize", args: [])
```

**Definition:** [`concurrency/thread.al:11`](/fr/api/source/concurrency-thread-al#L11) · [GitHub `L11`](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/thread.al#L11)

Queries the live online CPU core count directly from the macOS kernel via `sysconf(3)`.

**Referenced by (1):**

- [`concurrency/thread.al:47`](/fr/api/source/concurrency-thread-al#L47) — `Thread.online_cpus() >= 1`

---

## WorkStealingDeque {#workstealingdeque}

`struct`

```al
public struct WorkStealingDeque
```

**Definition:** [`concurrency/thread.al:18`](/fr/api/source/concurrency-thread-al#L18) · [GitHub `L18`](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/thread.al#L18)

Chase-Lev work-stealing deque circular slot & victim selection arithmetic.

**Referenced by (1):**

- [`concurrency/thread.al:51`](/fr/api/source/concurrency-thread-al#L51) — `let victim: u32 = WorkStealingDeque<u64>.steal_victim(2, attempt: attempt as u32, workers: 8)`

---

### WorkStealingDeque.slot {#workstealingdeque-slot}

`method` · `1 requires · 1 ensures` · **☑ FormalSAT PROVEN (3)**

```al
fun WorkStealingDeque.slot(index: named(name: "usize", args: []), cap: named(name: "usize", args: [])) -> named(name: "usize", args: [])
```

**Definition:** [`concurrency/thread.al:23`](/fr/api/source/concurrency-thread-al#L23) · [GitHub `L23`](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/thread.al#L23)

Maps an unbounded deque cursor into `[0, cap)` for a power-of-two capacity `cap`.

---

### WorkStealingDeque.steal_victim {#workstealingdeque-steal_victim}

`method` · `3 requires · 2 ensures` · **☑ FormalSAT PROVEN (4)**

```al
fun WorkStealingDeque.steal_victim(self_id: named(name: "u32", args: []), attempt: named(name: "u32", args: []), workers: named(name: "u32", args: [])) -> named(name: "u32", args: [])
```

**Definition:** [`concurrency/thread.al:32`](/fr/api/source/concurrency-thread-al#L32) · [GitHub `L32`](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/thread.al#L32)

Selects a victim worker index guaranteed never to equal `self_id`.

---

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

Sur cette page

1. [sysconf](https://g-cqd.github.io/al/fr/api/al-std-concurrency-thread#sysconf)
2. [Thread](https://g-cqd.github.io/al/fr/api/al-std-concurrency-thread#thread)
3. [Thread.sc_nprocessors_onln](https://g-cqd.github.io/al/fr/api/al-std-concurrency-thread#thread-sc_nprocessors_onln)
4. [Thread.online_cpus](https://g-cqd.github.io/al/fr/api/al-std-concurrency-thread#thread-online_cpus)
5. [WorkStealingDeque](https://g-cqd.github.io/al/fr/api/al-std-concurrency-thread#workstealingdeque)
6. [WorkStealingDeque.slot](https://g-cqd.github.io/al/fr/api/al-std-concurrency-thread#workstealingdeque-slot)
7. [WorkStealingDeque.steal_victim](https://g-cqd.github.io/al/fr/api/al-std-concurrency-thread#workstealingdeque-steal_victim)
