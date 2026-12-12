# Parallel · al.std.concurrency.parallel · al

> Apple Silicon cache-line-aligned parallel work partitioning (Parallel) and bounded lock-free ring math (RingBuffer). — struct in al.std.concurrency.parallel.

[Back](https://g-cqd.github.io/al/api)

[Guides](https://g-cqd.github.io/al/guides) [API](https://g-cqd.github.io/al/api) [Architecture](https://g-cqd.github.io/al/architecture) [GitHub](https://github.com/g-cqd/al)

Guides

- [All Guides](https://g-cqd.github.io/al/guides)
- [First Steps](https://g-cqd.github.io/al/guides/01-getting-started)
- [Data: Structs & Enums](https://g-cqd.github.io/al/guides/02-structs-and-enums)
- [Collections & Errors](https://g-cqd.github.io/al/guides/03-errors-and-collections)
- [Memory Without Headaches](https://g-cqd.github.io/al/guides/04-memory-model)
- [Protocols & Functional Style](https://g-cqd.github.io/al/guides/05-protocols-and-fp)
- [KeyPaths, Builders & Metaprogramming](https://g-cqd.github.io/al/guides/06-metaprogramming-and-dsls)
- [Contracts, Proofs & Reflection](https://g-cqd.github.io/al/guides/07-verification-and-reflection)
- [SIMD, Constant-Time & WebAssembly](https://g-cqd.github.io/al/guides/08-simd-and-wasm)
- [Actors & Native Hot Reload](https://g-cqd.github.io/al/guides/09-actors-and-hot-reload)
- [Backends, Linking & Packages](https://g-cqd.github.io/al/guides/10-backends-linking-packages)
- [Syntax Highlighting & Tooling](https://g-cqd.github.io/al/guides/11-syntax-highlighting)
- [Concurrency, Sync, Native FFI & Testing](https://g-cqd.github.io/al/guides/12-concurrency-sync-and-testing)
- [Documentation Format & API Site Generation](https://g-cqd.github.io/al/guides/13-documentation-format)

Reference

- [Standard Library API](https://g-cqd.github.io/al/api)
- [Architecture](https://g-cqd.github.io/al/architecture)

Navigation

Guides

- [All Guides](https://g-cqd.github.io/al/guides)
- [First Steps](https://g-cqd.github.io/al/guides/01-getting-started)
- [Data: Structs & Enums](https://g-cqd.github.io/al/guides/02-structs-and-enums)
- [Collections & Errors](https://g-cqd.github.io/al/guides/03-errors-and-collections)
- [Memory Without Headaches](https://g-cqd.github.io/al/guides/04-memory-model)
- [Protocols & Functional Style](https://g-cqd.github.io/al/guides/05-protocols-and-fp)
- [KeyPaths, Builders & Metaprogramming](https://g-cqd.github.io/al/guides/06-metaprogramming-and-dsls)
- [Contracts, Proofs & Reflection](https://g-cqd.github.io/al/guides/07-verification-and-reflection)
- [SIMD, Constant-Time & WebAssembly](https://g-cqd.github.io/al/guides/08-simd-and-wasm)
- [Actors & Native Hot Reload](https://g-cqd.github.io/al/guides/09-actors-and-hot-reload)
- [Backends, Linking & Packages](https://g-cqd.github.io/al/guides/10-backends-linking-packages)
- [Syntax Highlighting & Tooling](https://g-cqd.github.io/al/guides/11-syntax-highlighting)
- [Concurrency, Sync, Native FFI & Testing](https://g-cqd.github.io/al/guides/12-concurrency-sync-and-testing)
- [Documentation Format & API Site Generation](https://g-cqd.github.io/al/guides/13-documentation-format)

Reference

- [Standard Library API](https://g-cqd.github.io/al/api)
- [Architecture](https://g-cqd.github.io/al/architecture)

On this page

1. [cacheline_bytes](https://g-cqd.github.io/al/api/al-std-concurrency-parallel/parallel#cacheline-bytes)
2. [align_cacheline](https://g-cqd.github.io/al/api/al-std-concurrency-parallel/parallel#align-cacheline)
3. [clamp_workers](https://g-cqd.github.io/al/api/al-std-concurrency-parallel/parallel#clamp-workers)
4. [chunk_stride](https://g-cqd.github.io/al/api/al-std-concurrency-parallel/parallel#chunk-stride)
5. [chunk_start](https://g-cqd.github.io/al/api/al-std-concurrency-parallel/parallel#chunk-start)
6. [chunk_end](https://g-cqd.github.io/al/api/al-std-concurrency-parallel/parallel#chunk-end)

[API](https://g-cqd.github.io/al/api) / [al.std.concurrency.parallel](https://g-cqd.github.io/al/api/al-std-concurrency-parallel) / Parallel

STRUCT · al.std.concurrency.parallel

## Parallel

[concurrency/parallel.al:6](https://g-cqd.github.io/al/api/source/concurrency-parallel-al#L6) [View on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/parallel.al#L6)

```al
pub struct Parallel
```

Apple Silicon cache-line-aligned parallel work partitioning (`Parallel`) and bounded lock-free ring math ([`RingBuffer`](/api/al-std-concurrency-parallel/ringbuffer)).

Methods (6)

[cacheline_bytes](https://g-cqd.github.io/al/api/al-std-concurrency-parallel/parallel#cacheline-bytes)

Apple Silicon (M1–M4) L1/L2 cache-line size is 128 bytes.

[align_cacheline](https://g-cqd.github.io/al/api/al-std-concurrency-parallel/parallel#align-cacheline)

Rounds `size` up to the next 128-byte Apple Silicon cache-line boundary.

[clamp_workers](https://g-cqd.github.io/al/api/al-std-concurrency-parallel/parallel#clamp-workers)

Clamps requested worker thread count into `\[1, max_workers\]`.

[chunk_stride](https://g-cqd.github.io/al/api/al-std-concurrency-parallel/parallel#chunk-stride)

Computes the 128-byte cache-line-aligned disjoint chunk stride across `workers` threads.

[chunk_start](https://g-cqd.github.io/al/api/al-std-concurrency-parallel/parallel#chunk-start)

Computes the start index for `worker_id` given `stride` and `total_len`.

[chunk_end](https://g-cqd.github.io/al/api/al-std-concurrency-parallel/parallel#chunk-end)

Computes the exclusive end index (`start \<= result \<= total_len`).

## [cacheline_bytes](https://g-cqd.github.io/al/api/al-std-concurrency-parallel/parallel#cacheline-bytes)

 FormalSAT VERIFIED

[L8](https://g-cqd.github.io/al/api/source/concurrency-parallel-al#L8) [GitHub L8](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/parallel.al#L8)

```al
pub fun cacheline_bytes() -> usize
```

Apple Silicon (M1–M4) L1/L2 cache-line size is 128 bytes.

## [align_cacheline](https://g-cqd.github.io/al/api/al-std-concurrency-parallel/parallel#align-cacheline)

1 requires · 2 ensures FormalSAT PROVEN (3)

[L11](https://g-cqd.github.io/al/api/source/concurrency-parallel-al#L11) [GitHub L11](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/parallel.al#L11)

```al
pub fun align_cacheline(_ size: usize) -> usize
```

Rounds `size` up to the next 128-byte Apple Silicon cache-line boundary.

## [clamp_workers](https://g-cqd.github.io/al/api/al-std-concurrency-parallel/parallel#clamp-workers)

1 requires · 1 ensures FormalSAT PROVEN (1)

[L21](https://g-cqd.github.io/al/api/source/concurrency-parallel-al#L21) [GitHub L21](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/parallel.al#L21)

```al
pub fun clamp_workers(_ requested: usize, max_workers: usize) -> usize
```

Clamps requested worker thread count into `[1, max_workers]`.

## [chunk_stride](https://g-cqd.github.io/al/api/al-std-concurrency-parallel/parallel#chunk-stride)

2 requires · 1 ensures FormalSAT PROVEN (5)

[L30](https://g-cqd.github.io/al/api/source/concurrency-parallel-al#L30) [GitHub L30](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/parallel.al#L30)

```al
pub fun chunk_stride(_ total_len: usize, workers: usize) -> usize
```

Computes the 128-byte cache-line-aligned disjoint chunk stride across `workers` threads.

## [chunk_start](https://g-cqd.github.io/al/api/al-std-concurrency-parallel/parallel#chunk-start)

2 requires · 1 ensures FormalSAT PROVEN (2)

[L41](https://g-cqd.github.io/al/api/source/concurrency-parallel-al#L41) [GitHub L41](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/parallel.al#L41)

```al
pub fun chunk_start(_ worker_id: usize, stride: usize, total_len: usize) -> usize
```

Computes the start index for `worker_id` given `stride` and `total_len`.

## [chunk_end](https://g-cqd.github.io/al/api/al-std-concurrency-parallel/parallel#chunk-end)

3 requires · 1 ensures FormalSAT PROVEN (3)

[L52](https://g-cqd.github.io/al/api/source/concurrency-parallel-al#L52) [GitHub L52](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/parallel.al#L52)

```al
pub fun chunk_end(_ start: usize, stride: usize, total_len: usize) -> usize
```

Computes the exclusive end index (`start <= result <= total_len`).

[Back to Module al.std.concurrency.parallel](https://g-cqd.github.io/al/api/al-std-concurrency-parallel) [Next in al.std.concurrency.parallel RingBuffer](https://g-cqd.github.io/al/api/al-std-concurrency-parallel/ringbuffer)

[al](https://g-cqd.github.io/al/) [Guides](https://g-cqd.github.io/al/guides) [API](https://g-cqd.github.io/al/api) [Architecture](https://g-cqd.github.io/al/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

On this page

1. [cacheline_bytes](https://g-cqd.github.io/al/api/al-std-concurrency-parallel/parallel#cacheline-bytes)
2. [align_cacheline](https://g-cqd.github.io/al/api/al-std-concurrency-parallel/parallel#align-cacheline)
3. [clamp_workers](https://g-cqd.github.io/al/api/al-std-concurrency-parallel/parallel#clamp-workers)
4. [chunk_stride](https://g-cqd.github.io/al/api/al-std-concurrency-parallel/parallel#chunk-stride)
5. [chunk_start](https://g-cqd.github.io/al/api/al-std-concurrency-parallel/parallel#chunk-start)
6. [chunk_end](https://g-cqd.github.io/al/api/al-std-concurrency-parallel/parallel#chunk-end)
