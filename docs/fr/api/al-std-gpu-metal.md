# al.std.gpu.metal · API · al

> Apple Silicon Metal GPU compute geometry, 16 KiB page alignment, 1D/2D/GEMM dispatch (Metal), and deterministic CPU reference fallback (CpuReferenceDevice). (19 symbols in gpu/metal.al).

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

1. [ComputeDevice](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal#computedevice)
2. [UnifiedBuffer](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal#unifiedbuffer)
3. [Metal](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal#metal)
4. [Metal.is_gpu](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal#metal-is-gpu)
5. [Metal.page_size](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal#metal-page-size)
6. [Metal.simd_width](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal#metal-simd-width)
7. [Metal.max_threads_per_group](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal#metal-max-threads-per-group)
8. [Metal.align_page](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal#metal-align-page)
9. [Metal.threadgroups_for](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal#metal-threadgroups-for)
10. [Metal.optimal_threadgroup](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal#metal-optimal-threadgroup)
11. [Metal.run_vec_add_u32](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal#metal-run-vec-add-u32)
12. [Metal.run_tiled_mat_add_u32](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal#metal-run-tiled-mat-add-u32)
13. [Metal.run_tiled_gemm_f32](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal#metal-run-tiled-gemm-f32)
14. [CpuReferenceDevice](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal#cpureferencedevice)
15. [CpuReferenceDevice.is_gpu](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal#cpureferencedevice-is-gpu)
16. [CpuReferenceDevice.page_size](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal#cpureferencedevice-page-size)
17. [CpuReferenceDevice.align_page](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal#cpureferencedevice-align-page)
18. [CpuReferenceDevice.create](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal#cpureferencedevice-create)
19. [CpuReferenceDevice.record_dispatch](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal#cpureferencedevice-record-dispatch)

1. [Accueil](https://g-cqd.github.io/al/fr/)
2. [API](https://g-cqd.github.io/al/fr/api)
3. al.std.gpu.metal

GPU · safe · 19 SYMBOLS · 15 VERIFIED

## al.std.gpu.metal

Apple Silicon Metal GPU compute geometry, 16 KiB page alignment, 1D/2D/GEMM dispatch ([`Metal`](#metal)), and deterministic CPU reference fallback ([`CpuReferenceDevice`](#cpureferencedevice)).

Source [gpu/metal.al](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al) [View on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/gpu/metal.al)· Imports [al.std.gpu.device](https://g-cqd.github.io/al/fr/api/al-std-gpu-device)

Topics

Protocols & Sessions

[ComputeDevice](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal#computedevice)

Protocol seam separating Apple Silicon GPU compute (`Metal`) from deterministic headless CPU reference execution (`CpuReferenceDevice`) in CI tests. `FormalSAT` verifies `align_page` never shrinks `bytes` on every conforming compute device!

Structures

[UnifiedBuffer](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal#unifiedbuffer)

Linear handle representing a Metal Unified Memory buffer (`storageModeShared` on Apple Silicon).

[Metal](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal#metal)

Apple Silicon Metal GPU geometry, 16 KiB Unified Memory alignment & typed-throwing kernel dispatch (`Metal: ComputeDevice`).

[CpuReferenceDevice](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal#cpureferencedevice)

Deterministic headless CPU compute fallback (`CpuReferenceDevice: ComputeDevice`) for CI tests.

## [ComputeDevice](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal#computedevice)

protocol

[gpu/metal.al:9](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L9) [GitHub L9](https://github.com/g-cqd/al/blob/main/stdlib/gpu/metal.al#L9)

```al
pub protocol ComputeDevice
```

Protocol seam separating Apple Silicon GPU compute ([`Metal`](#metal)) from deterministic headless CPU reference execution ([`CpuReferenceDevice`](#cpureferencedevice)) in CI tests. `FormalSAT` verifies `align_page` never shrinks `bytes` on every conforming compute device!

Protocol Requirements

`pub fun is_gpu() -> bool`

`pub fun page_size() -> usize`

`pub fun align_page(_ bytes: usize) -> usize`

## [UnifiedBuffer](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal#unifiedbuffer)

linear struct

[gpu/metal.al:20](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L20) [GitHub L20](https://github.com/g-cqd/al/blob/main/stdlib/gpu/metal.al#L20)

```al
pub linear struct UnifiedBuffer
```

Linear handle representing a Metal Unified Memory buffer (`storageModeShared` on Apple Silicon).

Fields

`let byte_len: usize`

`let aligned_bytes: usize`

## [Metal](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal#metal)

struct

[gpu/metal.al:26](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L26) [GitHub L26](https://github.com/g-cqd/al/blob/main/stdlib/gpu/metal.al#L26)

```al
pub struct Metal: ComputeDevice
```

Apple Silicon Metal GPU geometry, 16 KiB Unified Memory alignment & typed-throwing kernel dispatch (`Metal: ComputeDevice`).

Methods

### [Metal.is_gpu](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal#metal-is-gpu)

method FormalSAT VERIFIED

[gpu/metal.al:28](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L28) [GitHub L28](https://github.com/g-cqd/al/blob/main/stdlib/gpu/metal.al#L28)

```al
pub fun is_gpu() -> bool
```

Returns `true` because [`Metal`](#metal) dispatches compute kernels onto the Apple Silicon GPU.

### [Metal.page_size](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal#metal-page-size)

method FormalSAT VERIFIED

[gpu/metal.al:31](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L31) [GitHub L31](https://github.com/g-cqd/al/blob/main/stdlib/gpu/metal.al#L31)

```al
pub fun page_size() -> usize
```

Apple Silicon hardware virtual memory page size is 16 KiB (`16_384` bytes).

### [Metal.simd_width](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal#metal-simd-width)

method FormalSAT VERIFIED

[gpu/metal.al:34](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L34) [GitHub L34](https://github.com/g-cqd/al/blob/main/stdlib/gpu/metal.al#L34)

```al
pub fun simd_width() -> u32
```

Apple Silicon GPU SIMD-group (warp/wavefront) width is 32 threads.

### [Metal.max_threads_per_group](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal#metal-max-threads-per-group)

method FormalSAT VERIFIED

[gpu/metal.al:37](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L37) [GitHub L37](https://github.com/g-cqd/al/blob/main/stdlib/gpu/metal.al#L37)

```al
pub fun max_threads_per_group() -> u32
```

Maximum threads per threadgroup on Apple M1–M4 GPUs.

### [Metal.align_page](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal#metal-align-page)

method 1 requires · 2 ensures FormalSAT PROVEN (4)

[gpu/metal.al:40](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L40) [GitHub L40](https://github.com/g-cqd/al/blob/main/stdlib/gpu/metal.al#L40)

```al
pub fun align_page(_ bytes: usize) -> usize
```

Rounds `bytes` up to the next 16 KiB Apple Silicon page boundary.

### [Metal.threadgroups_for](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal#metal-threadgroups-for)

method 1 requires · 2 ensures FormalSAT PROVEN (5)

[gpu/metal.al:50](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L50) [GitHub L50](https://github.com/g-cqd/al/blob/main/stdlib/gpu/metal.al#L50)

```al
pub fun threadgroups_for(_ element_count: u32, threads_per_group: u32) -> u32
```

Computes threadgroup count for `element_count` items with `threads_per_group` threads.

### [Metal.optimal_threadgroup](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal#metal-optimal-threadgroup)

method 2 ensures FormalSAT PROVEN (2)

[gpu/metal.al:60](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L60) [GitHub L60](https://github.com/g-cqd/al/blob/main/stdlib/gpu/metal.al#L60)

```al
pub fun optimal_threadgroup(_ element_count: u32) -> u32
```

Selects an optimal Apple Silicon threadgroup size (multiple of 32, clamped to `[32, 256]`).

### [Metal.run_vec_add_u32](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal#metal-run-vec-add-u32)

method 2 requires FormalSAT PROVEN (3)

[gpu/metal.al:70](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L70) [GitHub L70](https://github.com/g-cqd/al/blob/main/stdlib/gpu/metal.al#L70)

```al
pub fun run_vec_add_u32(count: usize, threads_per_group: u32) throws(MetalError) -> bool
```

Dispatches a 1D Apple Silicon Metal compute shader (`vec_add_u32`) over `count` elements using linear [`MetalDevice`](/fr/api/al-std-gpu-device#metaldevice) / [`MetalBuffer`](/fr/api/al-std-gpu-device#metalbuffer) / [`MetalPipeline`](/fr/api/al-std-gpu-device#metalpipeline) + typed `throws(MetalError)` + `defer`.

### [Metal.run_tiled_mat_add_u32](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal#metal-run-tiled-mat-add-u32)

method 2 requires FormalSAT PROVEN (4)

[gpu/metal.al:109](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L109) [GitHub L109](https://github.com/g-cqd/al/blob/main/stdlib/gpu/metal.al#L109)

```al
pub fun run_tiled_mat_add_u32(rows: u32, cols: u32, tile: u32) throws(MetalError) -> bool
```

Dispatches a checked 2D tiled Metal compute kernel (`mat_add_2d`) over a `rows x cols` grid.

### [Metal.run_tiled_gemm_f32](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal#metal-run-tiled-gemm-f32)

method 2 requires FormalSAT PROVEN (7)

[gpu/metal.al:155](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L155) [GitHub L155](https://github.com/g-cqd/al/blob/main/stdlib/gpu/metal.al#L155)

```al
pub fun run_tiled_gemm_f32(n: u32, tile: u32) throws(MetalError) -> bool
```

Dispatches a checked 2D shared-memory tiled `f32` GEMM (`C = A * B`, `n x n`, 16x16 tiles) directly on the Apple Silicon GPU using linear [`MetalBuffer`](/fr/api/al-std-gpu-device#metalbuffer) `f32` loads/stores + `throws(MetalError)`.

## [CpuReferenceDevice](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal#cpureferencedevice)

struct

[gpu/metal.al:198](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L198) [GitHub L198](https://github.com/g-cqd/al/blob/main/stdlib/gpu/metal.al#L198)

```al
pub struct CpuReferenceDevice: ComputeDevice
```

Deterministic headless CPU compute fallback (`CpuReferenceDevice: ComputeDevice`) for CI tests.

Fields

`var dispatches: u32`

Methods

### [CpuReferenceDevice.is_gpu](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal#cpureferencedevice-is-gpu)

method FormalSAT VERIFIED

[gpu/metal.al:202](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L202) [GitHub L202](https://github.com/g-cqd/al/blob/main/stdlib/gpu/metal.al#L202)

```al
pub fun is_gpu() -> bool
```

Returns `false` because [`CpuReferenceDevice`](#cpureferencedevice) executes deterministically on CPU without GPU hardware.

### [CpuReferenceDevice.page_size](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal#cpureferencedevice-page-size)

method FormalSAT VERIFIED

[gpu/metal.al:205](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L205) [GitHub L205](https://github.com/g-cqd/al/blob/main/stdlib/gpu/metal.al#L205)

```al
pub fun page_size() -> usize
```

Returns the 128-byte Apple Silicon CPU cache-line alignment unit (`128`).

### [CpuReferenceDevice.align_page](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal#cpureferencedevice-align-page)

method 1 requires · 2 ensures FormalSAT PROVEN (4)

[gpu/metal.al:211](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L211) [GitHub L211](https://github.com/g-cqd/al/blob/main/stdlib/gpu/metal.al#L211)

```al
pub fun align_page(_ bytes: usize) -> usize
```

Rounds `bytes` up to a 128-byte Apple Silicon cache line.

**Returns:** Byte count rounded up to a 128-byte multiple.

| Parameter | Description |
| --- | --- |
| `bytes` |

Unaligned byte count (`<= 0xFFFF0000`).

 |

### [CpuReferenceDevice.create](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal#cpureferencedevice-create)

method FormalSAT VERIFIED

[gpu/metal.al:223](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L223) [GitHub L223](https://github.com/g-cqd/al/blob/main/stdlib/gpu/metal.al#L223)

```al
pub fun create() -> CpuReferenceDevice
```

Creates a fresh [`CpuReferenceDevice`](#cpureferencedevice) with `0` recorded dispatches.

**Returns:** Initialized headless reference device.

### [CpuReferenceDevice.record_dispatch](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal#cpureferencedevice-record-dispatch)

method FormalSAT VERIFIED

[gpu/metal.al:230](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L230) [GitHub L230](https://github.com/g-cqd/al/blob/main/stdlib/gpu/metal.al#L230)

```al
pub fun record_dispatch(mut self) -> u32
```

Increments and returns the recorded dispatch counter for test assertions.

**Returns:** Updated total dispatch count.

[Previous Module al.std.gpu.kernels](https://g-cqd.github.io/al/fr/api/al-std-gpu-kernels) [Next Module al.std.io.file](https://g-cqd.github.io/al/fr/api/al-std-io-file)

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

Sur cette page

1. [ComputeDevice](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal#computedevice)
2. [UnifiedBuffer](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal#unifiedbuffer)
3. [Metal](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal#metal)
4. [Metal.is_gpu](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal#metal-is-gpu)
5. [Metal.page_size](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal#metal-page-size)
6. [Metal.simd_width](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal#metal-simd-width)
7. [Metal.max_threads_per_group](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal#metal-max-threads-per-group)
8. [Metal.align_page](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal#metal-align-page)
9. [Metal.threadgroups_for](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal#metal-threadgroups-for)
10. [Metal.optimal_threadgroup](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal#metal-optimal-threadgroup)
11. [Metal.run_vec_add_u32](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal#metal-run-vec-add-u32)
12. [Metal.run_tiled_mat_add_u32](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal#metal-run-tiled-mat-add-u32)
13. [Metal.run_tiled_gemm_f32](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal#metal-run-tiled-gemm-f32)
14. [CpuReferenceDevice](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal#cpureferencedevice)
15. [CpuReferenceDevice.is_gpu](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal#cpureferencedevice-is-gpu)
16. [CpuReferenceDevice.page_size](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal#cpureferencedevice-page-size)
17. [CpuReferenceDevice.align_page](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal#cpureferencedevice-align-page)
18. [CpuReferenceDevice.create](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal#cpureferencedevice-create)
19. [CpuReferenceDevice.record_dispatch](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal#cpureferencedevice-record-dispatch)
