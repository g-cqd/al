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

OS hardware CPU topology queries (`sysconf`) and Chase-Lev work-stealing deque arithmetic.

[← Back to al.std.concurrency.thread API](https://g-cqd.github.io/al/fr/api/al-std-concurrency-thread) [View concurrency/thread.al on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/thread.al)

Jump to definition

[Thread :8](https://g-cqd.github.io/al/fr/api/source/concurrency-thread-al#L8) [WorkStealingDeque :25](https://g-cqd.github.io/al/fr/api/source/concurrency-thread-al#L25)

1.

/// OS hardware CPU topology queries (`sysconf`) and Chase-Lev work-stealing deque arithmetic.

2.

mod al.std.concurrency.thread

3.
4.

/// POSIX `sysconf(3)` (`_SC_NPROCESSORS_ONLN = 58` on macOS / Apple Silicon).

5.

native fun sysconf(_ name: i32) -> i64

6.
7.

/// OS hardware thread topology helpers written directly in `al` via `native` syscalls.

8.

pub struct Thread {

9.

    /// Darwin `sysconf(3)` selector constant `_SC_NPROCESSORS_ONLN` (`58`).

10.

    ///

11.

    /// @returns POSIX sysconf constant for online processor count.

12.

    pub fun sc_nprocessors_onln() -> i32 { 58 }

13.
14.

    /// Queries the live online CPU core count directly from the macOS kernel via `sysconf(3)`.

15.

    ///

16.

    /// @returns Number of active logical CPU cores (minimum `1`).

17.

    /// @see WorkStealingDeque

18.

    pub fun online_cpus() -> usize {

19.

        let raw: i64 = sysconf(Thread.sc_nprocessors_onln())

20.

        raw > 0 ? (raw as usize) : 1

21.

    }

22.

}

23.
24.

/// Chase-Lev work-stealing deque circular slot & victim selection arithmetic.

25.

pub struct WorkStealingDeque<T> {

26.

    var top: usize

27.

    var bottom: usize

28.
29.

    /// Maps an unbounded deque cursor into `[0, cap)` for a power-of-two capacity `cap`.

30.

    pub fun slot(_ index: usize, cap: usize) -> usize

31.

    spec {

32.

        requires cap > 0 && (cap & (cap - 1)) == 0

33.

        ensures result < cap

34.

    } {

35.

        index & (cap - 1)

36.

    }

37.
38.

    /// Selects a victim worker index guaranteed never to equal `self_id`.

39.

    pub fun steal_victim(_ self_id: u32, attempt: u32, workers: u32) -> u32

40.

    spec {

41.

        requires workers >= 2 && workers <= 256

42.

        requires self_id < workers

43.

        requires attempt >= 1 && attempt < workers

44.

        ensures result < workers

45.

        ensures result != self_id

46.

    } {

47.

        let sum: u32 = self_id + attempt

48.

        sum >= workers ? (sum - workers) : sum

49.

    }

50.

}

51.
52.

suite "Thread & WorkStealingDeque" {

53.

    test "kernel reports >= 1 online Apple Silicon CPU cores via native sysconf" {

54.

        Thread.online_cpus() >= 1

55.

    }

56.
57.

    test "WorkStealingDeque victim selection never targets self" for attempt in [1, 2, 3, 7] {

58.

        let victim: u32 = WorkStealingDeque<u64>.steal_victim(2, attempt: attempt as u32, workers: 8)

59.

        victim < 8 && victim != 2

60.

    }

61.

}

62.

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette
