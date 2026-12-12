# concurrency/parallel.al · Source · al

> Syntax-highlighted source code for al.std.concurrency.parallel (concurrency/parallel.al) with line anchors and clickable API links.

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
3. concurrency/parallel.al

SOURCE · al.std.concurrency.parallel

## concurrency/parallel.al

Data-parallel work partitioning, cache-line alignment (`64B`), and bounded worker scaling ([`Parallel`](/fr/api/al-std-concurrency-parallel/parallel)).

[← Back to al.std.concurrency.parallel API](https://g-cqd.github.io/al/fr/api/al-std-concurrency-parallel) [View concurrency/parallel.al on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/parallel.al)

Jump to definition

[Parallel :6](https://g-cqd.github.io/al/fr/api/source/concurrency-parallel-al#L6) [RingBuffer :65](https://g-cqd.github.io/al/fr/api/source/concurrency-parallel-al#L65)

1.

/// Data-parallel work partitioning, cache-line alignment (`64B`), and bounded worker scaling (`Parallel`).

2.

mod al.std.concurrency.parallel

3.
4.

/// Apple Silicon cache-line-aligned parallel work partitioning (`Parallel`)

5.

/// and bounded lock-free ring math (`RingBuffer`).

6.

pub struct Parallel {

7.

    /// Apple Silicon (M1–M4) L1/L2 cache-line size is 128 bytes.

8.

    pub fun cacheline_bytes() -> usize { 128 }

9.
10.

    /// Rounds `size` up to the next 128-byte Apple Silicon cache-line boundary.

11.

    pub fun align_cacheline(_ size: usize) -> usize

12.

    spec {

13.

        requires size <= 0xFFFFFF00

14.

        ensures result >= size

15.

        ensures (result & 127) == 0

16.

    } {

17.

        (size + 127) & (~127)

18.

    }

19.
20.

    /// Clamps requested worker thread count into `[1, max_workers]`.

21.

    pub fun clamp_workers(_ requested: usize, max_workers: usize) -> usize

22.

    spec {

23.

        requires max_workers >= 1

24.

        ensures result >= 1 && result <= max_workers

25.

    } {

26.

        requested < 1 ? 1 : (requested > max_workers ? max_workers : requested)

27.

    }

28.
29.

    /// Computes the 128-byte cache-line-aligned disjoint chunk stride across `workers` threads.

30.

    pub fun chunk_stride(_ total_len: usize, workers: usize) -> usize

31.

    spec {

32.

        requires workers >= 1 && workers <= 256

33.

        requires total_len <= 0x7FFFFF00

34.

        ensures (result & 127) == 0

35.

    } {

36.

        let raw: usize = total_len == 0 ? 0 : ((total_len - 1) / workers) + 1

37.

        Parallel.align_cacheline(raw)

38.

    }

39.
40.

    /// Computes the start index for `worker_id` given `stride` and `total_len`.

41.

    pub fun chunk_start(_ worker_id: usize, stride: usize, total_len: usize) -> usize

42.

    spec {

43.

        requires worker_id <= 256

44.

        requires stride <= 0x00FFFFFF

45.

        ensures result <= total_len

46.

    } {

47.

        let pos: usize = worker_id * stride

48.

        pos < total_len ? pos : total_len

49.

    }

50.
51.

    /// Computes the exclusive end index (`start <= result <= total_len`).

52.

    pub fun chunk_end(_ start: usize, stride: usize, total_len: usize) -> usize

53.

    spec {

54.

        requires start <= total_len

55.

        requires stride <= 0x7FFFFFFF

56.

        requires total_len <= 0x7FFFFFFF

57.

        ensures result >= start && result <= total_len

58.

    } {

59.

        let rem: usize = total_len - start

60.

        stride < rem ? (start + stride) : total_len

61.

    }

62.

}

63.
64.

/// Lock-free bounded SPSC/MPMC ring buffer cursor arithmetic.

65.

pub struct RingBuffer {

66.

    var head: usize

67.

    var tail: usize

68.
69.

    /// Maps a monotonic cursor into `[0, cap)` for a power-of-two capacity `cap`.

70.

    pub fun slot(_ cursor: usize, cap: usize) -> usize

71.

    spec {

72.

        requires cap > 0 && (cap & (cap - 1)) == 0

73.

        ensures result < cap

74.

    } {

75.

        cursor & (cap - 1)

76.

    }

77.
78.

    /// Computes queued item count (`tail - head`).

79.

    pub fun len(_ head: usize, tail: usize) -> usize

80.

    spec {

81.

        requires tail >= head

82.

        ensures result == tail - head

83.

    } {

84.

        tail - head

85.

    }

86.

}

87.
88.

suite "Parallel & RingBuffer" {

89.

    test "Parallel 128-byte alignment and disjoint chunk bounds" for w in [1, 4, 8] {

90.

        let stride: usize = Parallel.chunk_stride(4096, workers: w as usize)

91.

        let s: usize = Parallel.chunk_start(0, stride: stride, total_len: 4096)

92.

        let e: usize = Parallel.chunk_end(s, stride: stride, total_len: 4096)

93.

        (stride & 127) == 0 && s <= e && e <= 4096

94.

    }

95.
96.

    test "RingBuffer power-of-two slot wraps inside capacity" {

97.

        RingBuffer.slot(1029, cap: 1024) == 5 && RingBuffer.len(10, tail: 16) == 6

98.

    }

99.

}

100.

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette
