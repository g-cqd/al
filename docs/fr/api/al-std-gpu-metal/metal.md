# Metal · al.std.gpu.metal · al

> Apple Silicon Metal GPU geometry, 16 KiB Unified Memory alignment & typed-throwing kernel dispatch (Metal: ComputeDevice). — struct in al.std.gpu.metal.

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

1. [is_gpu](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal/metal#is-gpu)
2. [page_size](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal/metal#page-size)
3. [simd_width](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal/metal#simd-width)
4. [max_threads_per_group](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal/metal#max-threads-per-group)
5. [align_page](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal/metal#align-page)
6. [threadgroups_for](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal/metal#threadgroups-for)
7. [optimal_threadgroup](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal/metal#optimal-threadgroup)
8. [run_vec_add_u32](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal/metal#run-vec-add-u32)
9. [run_tiled_mat_add_u32](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal/metal#run-tiled-mat-add-u32)
10. [run_tiled_gemm_f32](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal/metal#run-tiled-gemm-f32)

[API](https://g-cqd.github.io/al/fr/api) / [al.std.gpu.metal](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal) / Metal

STRUCT · al.std.gpu.metal

## Metal

[gpu/metal.al:26](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L26) [View on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/gpu/metal.al#L26)

```al
pub struct Metal: ComputeDevice
```

Apple Silicon Metal GPU geometry, 16 KiB Unified Memory alignment & typed-throwing kernel dispatch (`Metal: ComputeDevice`).

Methods (10)

[is_gpu](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal/metal#is-gpu)

Returns `true` because `Metal` dispatches compute kernels onto the Apple Silicon GPU.

[page_size](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal/metal#page-size)

Apple Silicon hardware virtual memory page size is 16 KiB (`16_384` bytes).

[simd_width](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal/metal#simd-width)

Apple Silicon GPU SIMD-group (warp/wavefront) width is 32 threads.

[max_threads_per_group](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal/metal#max-threads-per-group)

Maximum threads per threadgroup on Apple M1–M4 GPUs.

[align_page](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal/metal#align-page)

Rounds `bytes` up to the next 16 KiB Apple Silicon page boundary.

[threadgroups_for](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal/metal#threadgroups-for)

Computes threadgroup count for `element_count` items with `threads_per_group` threads.

[optimal_threadgroup](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal/metal#optimal-threadgroup)

Selects an optimal Apple Silicon threadgroup size (multiple of 32, clamped to `\[32, 256\]`).

[run_vec_add_u32](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal/metal#run-vec-add-u32)

Dispatches a 1D Apple Silicon Metal compute shader (`vec_add_u32`) over `count` elements using linear `MetalDevice` / `MetalBuffer` / `MetalPipeline` + typed `throws(MetalError)` + `defer`.

[run_tiled_mat_add_u32](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal/metal#run-tiled-mat-add-u32)

Dispatches a checked 2D tiled Metal compute kernel (`mat_add_2d`) over a `rows x cols` grid.

[run_tiled_gemm_f32](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal/metal#run-tiled-gemm-f32)

Dispatches a checked 2D shared-memory tiled `f32` GEMM (`C = A \* B`, `n x n`, 16x16 tiles) directly on the Apple Silicon GPU using linear `MetalBuffer` `f32` loads/stores + `throws(MetalError)`.

## [is_gpu](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal/metal#is-gpu)

 FormalSAT VERIFIED

[L28](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L28) [GitHub L28](https://github.com/g-cqd/al/blob/main/stdlib/gpu/metal.al#L28)

```al
pub fun is_gpu() -> bool
```

Returns `true` because `Metal` dispatches compute kernels onto the Apple Silicon GPU.

## [page_size](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal/metal#page-size)

 FormalSAT VERIFIED

[L31](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L31) [GitHub L31](https://github.com/g-cqd/al/blob/main/stdlib/gpu/metal.al#L31)

```al
pub fun page_size() -> usize
```

Apple Silicon hardware virtual memory page size is 16 KiB (`16_384` bytes).

## [simd_width](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal/metal#simd-width)

 FormalSAT VERIFIED

[L34](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L34) [GitHub L34](https://github.com/g-cqd/al/blob/main/stdlib/gpu/metal.al#L34)

```al
pub fun simd_width() -> u32
```

Apple Silicon GPU SIMD-group (warp/wavefront) width is 32 threads.

## [max_threads_per_group](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal/metal#max-threads-per-group)

 FormalSAT VERIFIED

[L37](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L37) [GitHub L37](https://github.com/g-cqd/al/blob/main/stdlib/gpu/metal.al#L37)

```al
pub fun max_threads_per_group() -> u32
```

Maximum threads per threadgroup on Apple M1–M4 GPUs.

## [align_page](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal/metal#align-page)

1 requires · 2 ensures FormalSAT PROVEN (4)

[L40](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L40) [GitHub L40](https://github.com/g-cqd/al/blob/main/stdlib/gpu/metal.al#L40)

```al
pub fun align_page(_ bytes: usize) -> usize
```

Rounds `bytes` up to the next 16 KiB Apple Silicon page boundary.

## [threadgroups_for](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal/metal#threadgroups-for)

1 requires · 2 ensures FormalSAT PROVEN (5)

[L50](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L50) [GitHub L50](https://github.com/g-cqd/al/blob/main/stdlib/gpu/metal.al#L50)

```al
pub fun threadgroups_for(_ element_count: u32, threads_per_group: u32) -> u32
```

Computes threadgroup count for `element_count` items with `threads_per_group` threads.

## [optimal_threadgroup](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal/metal#optimal-threadgroup)

2 ensures FormalSAT PROVEN (2)

[L60](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L60) [GitHub L60](https://github.com/g-cqd/al/blob/main/stdlib/gpu/metal.al#L60)

```al
pub fun optimal_threadgroup(_ element_count: u32) -> u32
```

Selects an optimal Apple Silicon threadgroup size (multiple of 32, clamped to `[32, 256]`).

## [run_vec_add_u32](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal/metal#run-vec-add-u32)

2 requires FormalSAT PROVEN (3)

[L70](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L70) [GitHub L70](https://github.com/g-cqd/al/blob/main/stdlib/gpu/metal.al#L70)

```al
pub fun run_vec_add_u32(count: usize, threads_per_group: u32) throws(MetalError) -> bool
```

Dispatches a 1D Apple Silicon Metal compute shader (`vec_add_u32`) over `count` elements using linear [`MetalDevice`](/fr/api/al-std-gpu-device/metaldevice) / [`MetalBuffer`](/fr/api/al-std-gpu-device/metalbuffer) / [`MetalPipeline`](/fr/api/al-std-gpu-device/metalpipeline) + typed `throws(MetalError)` + `defer`.

## [run_tiled_mat_add_u32](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal/metal#run-tiled-mat-add-u32)

2 requires FormalSAT PROVEN (4)

[L109](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L109) [GitHub L109](https://github.com/g-cqd/al/blob/main/stdlib/gpu/metal.al#L109)

```al
pub fun run_tiled_mat_add_u32(rows: u32, cols: u32, tile: u32) throws(MetalError) -> bool
```

Dispatches a checked 2D tiled Metal compute kernel (`mat_add_2d`) over a `rows x cols` grid.

## [run_tiled_gemm_f32](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal/metal#run-tiled-gemm-f32)

2 requires FormalSAT PROVEN (7)

[L155](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L155) [GitHub L155](https://github.com/g-cqd/al/blob/main/stdlib/gpu/metal.al#L155)

```al
pub fun run_tiled_gemm_f32(n: u32, tile: u32) throws(MetalError) -> bool
```

Dispatches a checked 2D shared-memory tiled `f32` GEMM (`C = A * B`, `n x n`, 16x16 tiles) directly on the Apple Silicon GPU using linear [`MetalBuffer`](/fr/api/al-std-gpu-device/metalbuffer) `f32` loads/stores + `throws(MetalError)`.

[Previous in al.std.gpu.metal UnifiedBuffer](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal/unifiedbuffer) [Next in al.std.gpu.metal CpuReferenceDevice](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal/cpureferencedevice)

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

Sur cette page

1. [is_gpu](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal/metal#is-gpu)
2. [page_size](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal/metal#page-size)
3. [simd_width](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal/metal#simd-width)
4. [max_threads_per_group](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal/metal#max-threads-per-group)
5. [align_page](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal/metal#align-page)
6. [threadgroups_for](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal/metal#threadgroups-for)
7. [optimal_threadgroup](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal/metal#optimal-threadgroup)
8. [run_vec_add_u32](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal/metal#run-vec-add-u32)
9. [run_tiled_mat_add_u32](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal/metal#run-tiled-mat-add-u32)
10. [run_tiled_gemm_f32](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal/metal#run-tiled-gemm-f32)
