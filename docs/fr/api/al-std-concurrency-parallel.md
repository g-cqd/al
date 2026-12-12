# al.std.concurrency.parallel · API · al

> Data-parallel work partitioning, cache-line alignment (64B), and bounded worker scaling (Parallel). (10 symbols in concurrency/parallel.al).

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

1. [Parallel](https://g-cqd.github.io/al/fr/api/al-std-concurrency-parallel#parallel)
2. [Parallel.cacheline_bytes](https://g-cqd.github.io/al/fr/api/al-std-concurrency-parallel#parallel-cacheline-bytes)
3. [Parallel.align_cacheline](https://g-cqd.github.io/al/fr/api/al-std-concurrency-parallel#parallel-align-cacheline)
4. [Parallel.clamp_workers](https://g-cqd.github.io/al/fr/api/al-std-concurrency-parallel#parallel-clamp-workers)
5. [Parallel.chunk_stride](https://g-cqd.github.io/al/fr/api/al-std-concurrency-parallel#parallel-chunk-stride)
6. [Parallel.chunk_start](https://g-cqd.github.io/al/fr/api/al-std-concurrency-parallel#parallel-chunk-start)
7. [Parallel.chunk_end](https://g-cqd.github.io/al/fr/api/al-std-concurrency-parallel#parallel-chunk-end)
8. [RingBuffer](https://g-cqd.github.io/al/fr/api/al-std-concurrency-parallel#ringbuffer)
9. [RingBuffer.slot](https://g-cqd.github.io/al/fr/api/al-std-concurrency-parallel#ringbuffer-slot)
10. [RingBuffer.len](https://g-cqd.github.io/al/fr/api/al-std-concurrency-parallel#ringbuffer-len)

1. [Accueil](https://g-cqd.github.io/al/fr/)
2. [API](https://g-cqd.github.io/al/fr/api)
3. al.std.concurrency.parallel

CONCURRENCY · safe · 10 SYMBOLS · 8 VERIFIED

## al.std.concurrency.parallel

Data-parallel work partitioning, cache-line alignment (`64B`), and bounded worker scaling ([`Parallel`](#parallel)).

Source [concurrency/parallel.al](https://g-cqd.github.io/al/fr/api/source/concurrency-parallel-al) [View on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/parallel.al)

Topics

Structures

[Parallel](https://g-cqd.github.io/al/fr/api/al-std-concurrency-parallel#parallel)

Apple Silicon cache-line-aligned parallel work partitioning (`Parallel`) and bounded lock-free ring math (`RingBuffer`).

[RingBuffer](https://g-cqd.github.io/al/fr/api/al-std-concurrency-parallel#ringbuffer)

Lock-free bounded SPSC/MPMC ring buffer cursor arithmetic.

## [Parallel](https://g-cqd.github.io/al/fr/api/al-std-concurrency-parallel#parallel)

struct

[concurrency/parallel.al:6](https://g-cqd.github.io/al/fr/api/source/concurrency-parallel-al#L6) [GitHub L6](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/parallel.al#L6)

```al
pub struct Parallel
```

Apple Silicon cache-line-aligned parallel work partitioning ([`Parallel`](#parallel)) and bounded lock-free ring math ([`RingBuffer`](#ringbuffer)).

Methods

### [Parallel.cacheline_bytes](https://g-cqd.github.io/al/fr/api/al-std-concurrency-parallel#parallel-cacheline-bytes)

method FormalSAT VERIFIED

[concurrency/parallel.al:8](https://g-cqd.github.io/al/fr/api/source/concurrency-parallel-al#L8) [GitHub L8](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/parallel.al#L8)

```al
pub fun cacheline_bytes() -> usize
```

Apple Silicon (M1–M4) L1/L2 cache-line size is 128 bytes.

### [Parallel.align_cacheline](https://g-cqd.github.io/al/fr/api/al-std-concurrency-parallel#parallel-align-cacheline)

method 1 requires · 2 ensures FormalSAT PROVEN (3)

[concurrency/parallel.al:11](https://g-cqd.github.io/al/fr/api/source/concurrency-parallel-al#L11) [GitHub L11](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/parallel.al#L11)

```al
pub fun align_cacheline(_ size: usize) -> usize
```

Rounds `size` up to the next 128-byte Apple Silicon cache-line boundary.

### [Parallel.clamp_workers](https://g-cqd.github.io/al/fr/api/al-std-concurrency-parallel#parallel-clamp-workers)

method 1 requires · 1 ensures FormalSAT PROVEN (1)

[concurrency/parallel.al:21](https://g-cqd.github.io/al/fr/api/source/concurrency-parallel-al#L21) [GitHub L21](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/parallel.al#L21)

```al
pub fun clamp_workers(_ requested: usize, max_workers: usize) -> usize
```

Clamps requested worker thread count into `[1, max_workers]`.

### [Parallel.chunk_stride](https://g-cqd.github.io/al/fr/api/al-std-concurrency-parallel#parallel-chunk-stride)

method 2 requires · 1 ensures FormalSAT PROVEN (5)

[concurrency/parallel.al:30](https://g-cqd.github.io/al/fr/api/source/concurrency-parallel-al#L30) [GitHub L30](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/parallel.al#L30)

```al
pub fun chunk_stride(_ total_len: usize, workers: usize) -> usize
```

Computes the 128-byte cache-line-aligned disjoint chunk stride across `workers` threads.

### [Parallel.chunk_start](https://g-cqd.github.io/al/fr/api/al-std-concurrency-parallel#parallel-chunk-start)

method 2 requires · 1 ensures FormalSAT PROVEN (2)

[concurrency/parallel.al:41](https://g-cqd.github.io/al/fr/api/source/concurrency-parallel-al#L41) [GitHub L41](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/parallel.al#L41)

```al
pub fun chunk_start(_ worker_id: usize, stride: usize, total_len: usize) -> usize
```

Computes the start index for `worker_id` given `stride` and `total_len`.

### [Parallel.chunk_end](https://g-cqd.github.io/al/fr/api/al-std-concurrency-parallel#parallel-chunk-end)

method 3 requires · 1 ensures FormalSAT PROVEN (3)

[concurrency/parallel.al:52](https://g-cqd.github.io/al/fr/api/source/concurrency-parallel-al#L52) [GitHub L52](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/parallel.al#L52)

```al
pub fun chunk_end(_ start: usize, stride: usize, total_len: usize) -> usize
```

Computes the exclusive end index (`start <= result <= total_len`).

## [RingBuffer](https://g-cqd.github.io/al/fr/api/al-std-concurrency-parallel#ringbuffer)

struct

[concurrency/parallel.al:65](https://g-cqd.github.io/al/fr/api/source/concurrency-parallel-al#L65) [GitHub L65](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/parallel.al#L65)

```al
pub struct RingBuffer
```

Lock-free bounded SPSC/MPMC ring buffer cursor arithmetic.

Fields

`var head: usize`

`var tail: usize`

Methods

### [RingBuffer.slot](https://g-cqd.github.io/al/fr/api/al-std-concurrency-parallel#ringbuffer-slot)

method 1 requires · 1 ensures FormalSAT PROVEN (3)

[concurrency/parallel.al:70](https://g-cqd.github.io/al/fr/api/source/concurrency-parallel-al#L70) [GitHub L70](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/parallel.al#L70)

```al
pub fun slot(_ cursor: usize, cap: usize) -> usize
```

Maps a monotonic cursor into `[0, cap)` for a power-of-two capacity `cap`.

### [RingBuffer.len](https://g-cqd.github.io/al/fr/api/al-std-concurrency-parallel#ringbuffer-len)

method 1 requires · 1 ensures FormalSAT PROVEN (2)

[concurrency/parallel.al:79](https://g-cqd.github.io/al/fr/api/source/concurrency-parallel-al#L79) [GitHub L79](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/parallel.al#L79)

```al
pub fun len(_ head: usize, tail: usize) -> usize
```

Computes queued item count (`tail - head`).

[Previous Module al.std.concurrency.atomic](https://g-cqd.github.io/al/fr/api/al-std-concurrency-atomic) [Next Module al.std.concurrency.session](https://g-cqd.github.io/al/fr/api/al-std-concurrency-session)

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

Sur cette page

1. [Parallel](https://g-cqd.github.io/al/fr/api/al-std-concurrency-parallel#parallel)
2. [Parallel.cacheline_bytes](https://g-cqd.github.io/al/fr/api/al-std-concurrency-parallel#parallel-cacheline-bytes)
3. [Parallel.align_cacheline](https://g-cqd.github.io/al/fr/api/al-std-concurrency-parallel#parallel-align-cacheline)
4. [Parallel.clamp_workers](https://g-cqd.github.io/al/fr/api/al-std-concurrency-parallel#parallel-clamp-workers)
5. [Parallel.chunk_stride](https://g-cqd.github.io/al/fr/api/al-std-concurrency-parallel#parallel-chunk-stride)
6. [Parallel.chunk_start](https://g-cqd.github.io/al/fr/api/al-std-concurrency-parallel#parallel-chunk-start)
7. [Parallel.chunk_end](https://g-cqd.github.io/al/fr/api/al-std-concurrency-parallel#parallel-chunk-end)
8. [RingBuffer](https://g-cqd.github.io/al/fr/api/al-std-concurrency-parallel#ringbuffer)
9. [RingBuffer.slot](https://g-cqd.github.io/al/fr/api/al-std-concurrency-parallel#ringbuffer-slot)
10. [RingBuffer.len](https://g-cqd.github.io/al/fr/api/al-std-concurrency-parallel#ringbuffer-len)
