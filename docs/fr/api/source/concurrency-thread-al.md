# concurrency/thread.al · Source · al

> Syntax-highlighted source code for al.std.concurrency.thread (concurrency/thread.al) with line anchors and clickable API links.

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

1. [Accueil](https://g-cqd.github.io/al/fr/)
2. [API](https://g-cqd.github.io/al/fr/api)
3. concurrency/thread.al

SOURCE · al.std.concurrency.thread

## concurrency/thread.al

OS hardware CPU topology queries (\`sysconf\`) and Chase-Lev work-stealing deque arithmetic.

[← Back to al.std.concurrency.thread API](https://g-cqd.github.io/al/fr/api/al-std-concurrency-thread)· [View concurrency/thread.al on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/thread.al)

Jump to definition

[Thread :8](https://g-cqd.github.io/al/fr/api/source/concurrency-thread-al#L8) [WorkStealingDeque :25](https://g-cqd.github.io/al/fr/api/source/concurrency-thread-al#L25)

```al
/// OS hardware CPU topology queries (`sysconf`) and Chase-Lev work-stealing deque arithmetic.
mod al.std.concurrency.thread

/// POSIX `sysconf(3)` (`_SC_NPROCESSORS_ONLN = 58` on macOS / Apple Silicon).
native fun sysconf(_ name: i32) -> i64

/// OS hardware thread topology helpers written directly in `al` via `native` syscalls.
pub struct Thread {
    /// Darwin `sysconf(3)` selector constant `_SC_NPROCESSORS_ONLN` (`58`).
    ///
    /// @returns POSIX sysconf constant for online processor count.
    pub fun sc_nprocessors_onln() -> i32 { 58 }

    /// Queries the live online CPU core count directly from the macOS kernel via `sysconf(3)`.
    ///
    /// @returns Number of active logical CPU cores (minimum `1`).
    /// @see WorkStealingDeque
    pub fun online_cpus() -> usize {
        let raw: i64 = sysconf(Thread.sc_nprocessors_onln())
        raw > 0 ? (raw as usize) : 1
    }
}

/// Chase-Lev work-stealing deque circular slot & victim selection arithmetic.
pub struct WorkStealingDeque<T> {
    var top: usize
    var bottom: usize

    /// Maps an unbounded deque cursor into `[0, cap)` for a power-of-two capacity `cap`.
    pub fun slot(_ index: usize, cap: usize) -> usize
    spec {
        requires cap > 0 && (cap & (cap - 1)) == 0
        ensures  result < cap
    } {
        index & (cap - 1)
    }

    /// Selects a victim worker index guaranteed never to equal `self_id`.
    pub fun steal_victim(_ self_id: u32, attempt: u32, workers: u32) -> u32
    spec {
        requires workers >= 2 && workers <= 256
        requires self_id < workers
        requires attempt >= 1 && attempt < workers
        ensures  result < workers
        ensures  result != self_id
    } {
        let sum: u32 = self_id + attempt
        sum >= workers ? (sum - workers) : sum
    }
}

suite "Thread & WorkStealingDeque" {
    test "kernel reports >= 1 online Apple Silicon CPU cores via native sysconf" {
        Thread.online_cpus() >= 1
    }

    test "WorkStealingDeque victim selection never targets self" for attempt in [1, 2, 3, 7] {
        let victim: u32 = WorkStealingDeque<u64>.steal_victim(2, attempt: attempt as u32, workers: 8)
        victim < 8 && victim != 2
    }
}

```

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette
