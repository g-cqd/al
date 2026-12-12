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

Data-parallel work partitioning, cache-line alignment (`64B`), and bounded worker scaling ([`Parallel`](/fr/api/al-std-concurrency-parallel#parallel)).

[← Back to al.std.concurrency.parallel API](https://g-cqd.github.io/al/fr/api/al-std-concurrency-parallel) [View concurrency/parallel.al on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/parallel.al)

Jump to definition

[Parallel :6](https://g-cqd.github.io/al/fr/api/source/concurrency-parallel-al#L6) [RingBuffer :65](https://g-cqd.github.io/al/fr/api/source/concurrency-parallel-al#L65)

```al
/// Data-parallel work partitioning, cache-line alignment (`64B`), and bounded worker scaling (`Parallel`).
mod al.std.concurrency.parallel

/// Apple Silicon cache-line-aligned parallel work partitioning (`Parallel`)
/// and bounded lock-free ring math (`RingBuffer`).
pub struct Parallel {
    /// Apple Silicon (M1–M4) L1/L2 cache-line size is 128 bytes.
    pub fun cacheline_bytes() -> usize { 128 }

    /// Rounds `size` up to the next 128-byte Apple Silicon cache-line boundary.
    pub fun align_cacheline(_ size: usize) -> usize
    spec {
        requires size <= 0xFFFFFF00
        ensures  result >= size
        ensures  (result & 127) == 0
    } {
        (size + 127) & (~127)
    }

    /// Clamps requested worker thread count into `[1, max_workers]`.
    pub fun clamp_workers(_ requested: usize, max_workers: usize) -> usize
    spec {
        requires max_workers >= 1
        ensures  result >= 1 && result <= max_workers
    } {
        requested < 1 ? 1 : (requested > max_workers ? max_workers : requested)
    }

    /// Computes the 128-byte cache-line-aligned disjoint chunk stride across `workers` threads.
    pub fun chunk_stride(_ total_len: usize, workers: usize) -> usize
    spec {
        requires workers >= 1 && workers <= 256
        requires total_len <= 0x7FFFFF00
        ensures  (result & 127) == 0
    } {
        let raw: usize = total_len == 0 ? 0 : ((total_len - 1) / workers) + 1
        Parallel.align_cacheline(raw)
    }

    /// Computes the start index for `worker_id` given `stride` and `total_len`.
    pub fun chunk_start(_ worker_id: usize, stride: usize, total_len: usize) -> usize
    spec {
        requires worker_id <= 256
        requires stride <= 0x00FFFFFF
        ensures  result <= total_len
    } {
        let pos: usize = worker_id * stride
        pos < total_len ? pos : total_len
    }

    /// Computes the exclusive end index (`start <= result <= total_len`).
    pub fun chunk_end(_ start: usize, stride: usize, total_len: usize) -> usize
    spec {
        requires start <= total_len
        requires stride <= 0x7FFFFFFF
        requires total_len <= 0x7FFFFFFF
        ensures  result >= start && result <= total_len
    } {
        let rem: usize = total_len - start
        stride < rem ? (start + stride) : total_len
    }
}

/// Lock-free bounded SPSC/MPMC ring buffer cursor arithmetic.
pub struct RingBuffer {
    var head: usize
    var tail: usize

    /// Maps a monotonic cursor into `[0, cap)` for a power-of-two capacity `cap`.
    pub fun slot(_ cursor: usize, cap: usize) -> usize
    spec {
        requires cap > 0 && (cap & (cap - 1)) == 0
        ensures  result < cap
    } {
        cursor & (cap - 1)
    }

    /// Computes queued item count (`tail - head`).
    pub fun len(_ head: usize, tail: usize) -> usize
    spec {
        requires tail >= head
        ensures  result == tail - head
    } {
        tail - head
    }
}

suite "Parallel & RingBuffer" {
    test "Parallel 128-byte alignment and disjoint chunk bounds" for w in [1, 4, 8] {
        let stride: usize = Parallel.chunk_stride(4096, workers: w as usize)
        let s: usize = Parallel.chunk_start(0, stride: stride, total_len: 4096)
        let e: usize = Parallel.chunk_end(s, stride: stride, total_len: 4096)
        (stride & 127) == 0 && s <= e && e <= 4096
    }

    test "RingBuffer power-of-two slot wraps inside capacity" {
        RingBuffer.slot(1029, cap: 1024) == 5 && RingBuffer.len(10, tail: 16) == 6
    }
}

```

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette
