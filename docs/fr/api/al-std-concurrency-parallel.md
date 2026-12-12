# al.std.concurrency.parallel · API · al

> API documentation for al.std.concurrency.parallel (10 symbols) in concurrency/parallel.al.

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
2. [Parallel.cacheline_bytes](https://g-cqd.github.io/al/fr/api/al-std-concurrency-parallel#parallel-cacheline_bytes)
3. [Parallel.align_cacheline](https://g-cqd.github.io/al/fr/api/al-std-concurrency-parallel#parallel-align_cacheline)
4. [Parallel.clamp_workers](https://g-cqd.github.io/al/fr/api/al-std-concurrency-parallel#parallel-clamp_workers)
5. [Parallel.chunk_stride](https://g-cqd.github.io/al/fr/api/al-std-concurrency-parallel#parallel-chunk_stride)
6. [Parallel.chunk_start](https://g-cqd.github.io/al/fr/api/al-std-concurrency-parallel#parallel-chunk_start)
7. [Parallel.chunk_end](https://g-cqd.github.io/al/fr/api/al-std-concurrency-parallel#parallel-chunk_end)
8. [RingBuffer](https://g-cqd.github.io/al/fr/api/al-std-concurrency-parallel#ringbuffer)
9. [RingBuffer.slot](https://g-cqd.github.io/al/fr/api/al-std-concurrency-parallel#ringbuffer-slot)
10. [RingBuffer.len](https://g-cqd.github.io/al/fr/api/al-std-concurrency-parallel#ringbuffer-len)

1. [Accueil](https://g-cqd.github.io/al/fr/)
2. [API](https://g-cqd.github.io/al/fr/api)
3. al.std.concurrency.parallel

CONCURRENCY · safe · 10 SYMBOLS

## al.std.concurrency.parallel

Source: [`concurrency/parallel.al`](https://g-cqd.github.io/al/fr/api/source/concurrency-parallel-al) · [View concurrency/parallel.al on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/parallel.al)

## Parallel {#parallel}

`struct`

```al
public struct Parallel
```

**Definition:** [`concurrency/parallel.al:5`](/fr/api/source/concurrency-parallel-al#L5) · [GitHub `L5`](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/parallel.al#L5)

Apple Silicon cache-line-aligned parallel work partitioning ([`Parallel`](#parallel)) and bounded lock-free ring math ([`RingBuffer`](#ringbuffer)).

**Referenced by (4):**

- [`concurrency/parallel.al:36`](/fr/api/source/concurrency-parallel-al#L36) — `Parallel.align_cacheline(raw)`
- [`concurrency/parallel.al:89`](/fr/api/source/concurrency-parallel-al#L89) — `let stride: usize = Parallel.chunk_stride(4096, workers: w as usize)`
- [`concurrency/parallel.al:90`](/fr/api/source/concurrency-parallel-al#L90) — `let s: usize = Parallel.chunk_start(0, stride: stride, total_len: 4096)`
- [`concurrency/parallel.al:91`](/fr/api/source/concurrency-parallel-al#L91) — `let e: usize = Parallel.chunk_end(s, stride: stride, total_len: 4096)`

---

### Parallel.cacheline_bytes {#parallel-cacheline_bytes}

`method` · **☑ FormalSAT VERIFIED**

```al
fun Parallel.cacheline_bytes() -> named(name: "usize", args: [])
```

**Definition:** [`concurrency/parallel.al:7`](/fr/api/source/concurrency-parallel-al#L7) · [GitHub `L7`](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/parallel.al#L7)

Apple Silicon (M1–M4) L1/L2 cache-line size is 128 bytes.

---

### Parallel.align_cacheline {#parallel-align_cacheline}

`method` · `1 requires · 2 ensures` · **☑ FormalSAT PROVEN (3)**

```al
fun Parallel.align_cacheline(size: named(name: "usize", args: [])) -> named(name: "usize", args: [])
```

**Definition:** [`concurrency/parallel.al:10`](/fr/api/source/concurrency-parallel-al#L10) · [GitHub `L10`](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/parallel.al#L10)

Rounds `size` up to the next 128-byte Apple Silicon cache-line boundary.

**Referenced by (1):**

- [`concurrency/parallel.al:36`](/fr/api/source/concurrency-parallel-al#L36) — `Parallel.align_cacheline(raw)`

---

### Parallel.clamp_workers {#parallel-clamp_workers}

`method` · `1 requires · 1 ensures` · **☑ FormalSAT PROVEN (1)**

```al
fun Parallel.clamp_workers(requested: named(name: "usize", args: []), max_workers: named(name: "usize", args: [])) -> named(name: "usize", args: [])
```

**Definition:** [`concurrency/parallel.al:20`](/fr/api/source/concurrency-parallel-al#L20) · [GitHub `L20`](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/parallel.al#L20)

Clamps requested worker thread count into `[1, max_workers]`.

---

### Parallel.chunk_stride {#parallel-chunk_stride}

`method` · `2 requires · 1 ensures` · **☑ FormalSAT PROVEN (5)**

```al
fun Parallel.chunk_stride(total_len: named(name: "usize", args: []), workers: named(name: "usize", args: [])) -> named(name: "usize", args: [])
```

**Definition:** [`concurrency/parallel.al:29`](/fr/api/source/concurrency-parallel-al#L29) · [GitHub `L29`](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/parallel.al#L29)

Computes the 128-byte cache-line-aligned disjoint chunk stride across `workers` threads.

**Referenced by (1):**

- [`concurrency/parallel.al:89`](/fr/api/source/concurrency-parallel-al#L89) — `let stride: usize = Parallel.chunk_stride(4096, workers: w as usize)`

---

### Parallel.chunk_start {#parallel-chunk_start}

`method` · `2 requires · 1 ensures` · **☑ FormalSAT PROVEN (2)**

```al
fun Parallel.chunk_start(worker_id: named(name: "usize", args: []), stride: named(name: "usize", args: []), total_len: named(name: "usize", args: [])) -> named(name: "usize", args: [])
```

**Definition:** [`concurrency/parallel.al:40`](/fr/api/source/concurrency-parallel-al#L40) · [GitHub `L40`](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/parallel.al#L40)

Computes the start index for `worker_id` given `stride` and `total_len`.

**Referenced by (1):**

- [`concurrency/parallel.al:90`](/fr/api/source/concurrency-parallel-al#L90) — `let s: usize = Parallel.chunk_start(0, stride: stride, total_len: 4096)`

---

### Parallel.chunk_end {#parallel-chunk_end}

`method` · `3 requires · 1 ensures` · **☑ FormalSAT PROVEN (3)**

```al
fun Parallel.chunk_end(start: named(name: "usize", args: []), stride: named(name: "usize", args: []), total_len: named(name: "usize", args: [])) -> named(name: "usize", args: [])
```

**Definition:** [`concurrency/parallel.al:51`](/fr/api/source/concurrency-parallel-al#L51) · [GitHub `L51`](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/parallel.al#L51)

Computes the exclusive end index (`start <= result <= total_len`).

**Referenced by (1):**

- [`concurrency/parallel.al:91`](/fr/api/source/concurrency-parallel-al#L91) — `let e: usize = Parallel.chunk_end(s, stride: stride, total_len: 4096)`

---

## RingBuffer {#ringbuffer}

`struct`

```al
public struct RingBuffer
```

**Definition:** [`concurrency/parallel.al:64`](/fr/api/source/concurrency-parallel-al#L64) · [GitHub `L64`](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/parallel.al#L64)

Lock-free bounded SPSC/MPMC ring buffer cursor arithmetic.

**Referenced by (1):**

- [`concurrency/parallel.al:96`](/fr/api/source/concurrency-parallel-al#L96) — `RingBuffer.slot(1029, cap: 1024) == 5 && RingBuffer.len(10, tail: 16) == 6`

---

### RingBuffer.slot {#ringbuffer-slot}

`method` · `1 requires · 1 ensures` · **☑ FormalSAT PROVEN (3)**

```al
fun RingBuffer.slot(cursor: named(name: "usize", args: []), cap: named(name: "usize", args: [])) -> named(name: "usize", args: [])
```

**Definition:** [`concurrency/parallel.al:69`](/fr/api/source/concurrency-parallel-al#L69) · [GitHub `L69`](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/parallel.al#L69)

Maps a monotonic cursor into `[0, cap)` for a power-of-two capacity `cap`.

**Referenced by (1):**

- [`concurrency/parallel.al:96`](/fr/api/source/concurrency-parallel-al#L96) — `RingBuffer.slot(1029, cap: 1024) == 5 && RingBuffer.len(10, tail: 16) == 6`

---

### RingBuffer.len {#ringbuffer-len}

`method` · `1 requires · 1 ensures` · **☑ FormalSAT PROVEN (2)**

```al
fun RingBuffer.len(head: named(name: "usize", args: []), tail: named(name: "usize", args: [])) -> named(name: "usize", args: [])
```

**Definition:** [`concurrency/parallel.al:78`](/fr/api/source/concurrency-parallel-al#L78) · [GitHub `L78`](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/parallel.al#L78)

Computes queued item count (`tail - head`).

**Referenced by (1):**

- [`concurrency/parallel.al:96`](/fr/api/source/concurrency-parallel-al#L96) — `RingBuffer.slot(1029, cap: 1024) == 5 && RingBuffer.len(10, tail: 16) == 6`

---

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

Sur cette page

1. [Parallel](https://g-cqd.github.io/al/fr/api/al-std-concurrency-parallel#parallel)
2. [Parallel.cacheline_bytes](https://g-cqd.github.io/al/fr/api/al-std-concurrency-parallel#parallel-cacheline_bytes)
3. [Parallel.align_cacheline](https://g-cqd.github.io/al/fr/api/al-std-concurrency-parallel#parallel-align_cacheline)
4. [Parallel.clamp_workers](https://g-cqd.github.io/al/fr/api/al-std-concurrency-parallel#parallel-clamp_workers)
5. [Parallel.chunk_stride](https://g-cqd.github.io/al/fr/api/al-std-concurrency-parallel#parallel-chunk_stride)
6. [Parallel.chunk_start](https://g-cqd.github.io/al/fr/api/al-std-concurrency-parallel#parallel-chunk_start)
7. [Parallel.chunk_end](https://g-cqd.github.io/al/fr/api/al-std-concurrency-parallel#parallel-chunk_end)
8. [RingBuffer](https://g-cqd.github.io/al/fr/api/al-std-concurrency-parallel#ringbuffer)
9. [RingBuffer.slot](https://g-cqd.github.io/al/fr/api/al-std-concurrency-parallel#ringbuffer-slot)
10. [RingBuffer.len](https://g-cqd.github.io/al/fr/api/al-std-concurrency-parallel#ringbuffer-len)
