# al.std.concurrency.thread · API · al

> OS hardware CPU topology queries (`sysconf`) and Chase-Lev work-stealing deque arithmetic. (6 symbols in concurrency/thread.al).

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

1. [Thread](https://g-cqd.github.io/al/fr/api/al-std-concurrency-thread#thread)
2. [Thread.sc_nprocessors_onln](https://g-cqd.github.io/al/fr/api/al-std-concurrency-thread#thread-sc-nprocessors-onln)
3. [Thread.online_cpus](https://g-cqd.github.io/al/fr/api/al-std-concurrency-thread#thread-online-cpus)
4. [WorkStealingDeque](https://g-cqd.github.io/al/fr/api/al-std-concurrency-thread#workstealingdeque)
5. [WorkStealingDeque.slot](https://g-cqd.github.io/al/fr/api/al-std-concurrency-thread#workstealingdeque-slot)
6. [WorkStealingDeque.steal_victim](https://g-cqd.github.io/al/fr/api/al-std-concurrency-thread#workstealingdeque-steal-victim)

1. [Accueil](https://g-cqd.github.io/al/fr/)
2. [API](https://g-cqd.github.io/al/fr/api)
3. al.std.concurrency.thread

CONCURRENCY · safe · 6 SYMBOLS · ☑ 4 VERIFIED

## al.std.concurrency.thread

OS hardware CPU topology queries (\`sysconf\`) and Chase-Lev work-stealing deque arithmetic.

Source: [`concurrency/thread.al`](https://g-cqd.github.io/al/fr/api/source/concurrency-thread-al)· [View concurrency/thread.al on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/thread.al)

Symbols in al.std.concurrency.thread

[Thread (struct)](https://g-cqd.github.io/al/fr/api/al-std-concurrency-thread#thread) [WorkStealingDeque (struct)](https://g-cqd.github.io/al/fr/api/al-std-concurrency-thread#workstealingdeque)

## [Thread](https://g-cqd.github.io/al/fr/api/al-std-concurrency-thread#thread)

struct

```al
pub struct Thread
```

Definition: [concurrency/thread.al:8](https://g-cqd.github.io/al/fr/api/source/concurrency-thread-al#L8)· [GitHub L8](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/thread.al#L8)

OS hardware thread topology helpers written directly in `al` via `native` syscalls.

Referenced by (2)

- [concurrency/thread.al:19](https://g-cqd.github.io/al/fr/api/source/concurrency-thread-al#L19) — `let raw: i64 = sysconf(Thread.sc_nprocessors_onln())`
- [concurrency/thread.al:54](https://g-cqd.github.io/al/fr/api/source/concurrency-thread-al#L54) — `Thread.online_cpus() >= 1`

### [Thread.sc_nprocessors_onln](https://g-cqd.github.io/al/fr/api/al-std-concurrency-thread#thread-sc-nprocessors-onln)

method ☑ FormalSAT VERIFIED

```al
pub fun sc_nprocessors_onln() -> i32
```

Definition: [concurrency/thread.al:12](https://g-cqd.github.io/al/fr/api/source/concurrency-thread-al#L12)· [GitHub L12](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/thread.al#L12)

Darwin `sysconf(3)` selector constant `_SC_NPROCESSORS_ONLN` (`58`).

**Returns:** POSIX sysconf constant for online processor count.

Referenced by (1)

- [concurrency/thread.al:19](https://g-cqd.github.io/al/fr/api/source/concurrency-thread-al#L19) — `let raw: i64 = sysconf(Thread.sc_nprocessors_onln())`

### [Thread.online_cpus](https://g-cqd.github.io/al/fr/api/al-std-concurrency-thread#thread-online-cpus)

method ☑ FormalSAT VERIFIED

```al
pub fun online_cpus() -> usize
```

Definition: [concurrency/thread.al:18](https://g-cqd.github.io/al/fr/api/source/concurrency-thread-al#L18)· [GitHub L18](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/thread.al#L18)

Queries the live online CPU core count directly from the macOS kernel via `sysconf(3)`.

**Returns:** Number of active logical CPU cores (minimum `1`).

**See also:** [`WorkStealingDeque`](#workstealingdeque)

Referenced by (1)

- [concurrency/thread.al:54](https://g-cqd.github.io/al/fr/api/source/concurrency-thread-al#L54) — `Thread.online_cpus() >= 1`

## [WorkStealingDeque](https://g-cqd.github.io/al/fr/api/al-std-concurrency-thread#workstealingdeque)

struct

```al
pub struct WorkStealingDeque<T>
```

Definition: [concurrency/thread.al:25](https://g-cqd.github.io/al/fr/api/source/concurrency-thread-al#L25)· [GitHub L25](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/thread.al#L25)

Chase-Lev work-stealing deque circular slot & victim selection arithmetic.

Fields

`var top: usize`

`var bottom: usize`

Referenced by (1)

- [concurrency/thread.al:58](https://g-cqd.github.io/al/fr/api/source/concurrency-thread-al#L58) — `let victim: u32 = WorkStealingDeque\<u64>.steal_victim(2, attempt: attempt as u32, workers: 8)`

### [WorkStealingDeque.slot](https://g-cqd.github.io/al/fr/api/al-std-concurrency-thread#workstealingdeque-slot)

method 1 requires · 1 ensures ☑ FormalSAT PROVEN (3)

```al
pub fun slot(_ index: usize, cap: usize) -> usize
```

Definition: [concurrency/thread.al:30](https://g-cqd.github.io/al/fr/api/source/concurrency-thread-al#L30)· [GitHub L30](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/thread.al#L30)

Maps an unbounded deque cursor into `[0, cap)` for a power-of-two capacity `cap`.

### [WorkStealingDeque.steal_victim](https://g-cqd.github.io/al/fr/api/al-std-concurrency-thread#workstealingdeque-steal-victim)

method 3 requires · 2 ensures ☑ FormalSAT PROVEN (4)

```al
pub fun steal_victim(_ self_id: u32, attempt: u32, workers: u32) -> u32
```

Definition: [concurrency/thread.al:39](https://g-cqd.github.io/al/fr/api/source/concurrency-thread-al#L39)· [GitHub L39](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/thread.al#L39)

Selects a victim worker index guaranteed never to equal `self_id`.

[Previous Module al.std.concurrency.task](https://g-cqd.github.io/al/fr/api/al-std-concurrency-task) [Next Module al.std.crypto.argon2](https://g-cqd.github.io/al/fr/api/al-std-crypto-argon2)

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

Sur cette page

1. [Thread](https://g-cqd.github.io/al/fr/api/al-std-concurrency-thread#thread)
2. [Thread.sc_nprocessors_onln](https://g-cqd.github.io/al/fr/api/al-std-concurrency-thread#thread-sc-nprocessors-onln)
3. [Thread.online_cpus](https://g-cqd.github.io/al/fr/api/al-std-concurrency-thread#thread-online-cpus)
4. [WorkStealingDeque](https://g-cqd.github.io/al/fr/api/al-std-concurrency-thread#workstealingdeque)
5. [WorkStealingDeque.slot](https://g-cqd.github.io/al/fr/api/al-std-concurrency-thread#workstealingdeque-slot)
6. [WorkStealingDeque.steal_victim](https://g-cqd.github.io/al/fr/api/al-std-concurrency-thread#workstealingdeque-steal-victim)
