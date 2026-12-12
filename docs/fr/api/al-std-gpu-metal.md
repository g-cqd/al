# al.std.gpu.metal · API · al

> Apple Silicon Metal GPU compute geometry, 16 KiB page alignment, 1D/2D/GEMM dispatch (`Metal`), and deterministic CPU reference fallback (`CpuReferenceDevice`). (19 symbols in gpu/metal.al).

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

GPU · safe · 19 SYMBOLS · ☑ 15 VERIFIED

## al.std.gpu.metal

Apple Silicon Metal GPU compute geometry, 16 KiB page alignment, 1D/2D/GEMM dispatch (\`Metal\`), and deterministic CPU reference fallback (\`CpuReferenceDevice\`).

Source: [`gpu/metal.al`](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al)· [View gpu/metal.al on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/gpu/metal.al)· Imports: [`al.std.gpu.device`](https://g-cqd.github.io/al/fr/api/al-std-gpu-device)

Symbols in al.std.gpu.metal

[ComputeDevice (protocol)](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal#computedevice) [UnifiedBuffer (linear struct)](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal#unifiedbuffer) [Metal (struct)](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal#metal) [CpuReferenceDevice (struct)](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal#cpureferencedevice)

## [ComputeDevice](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal#computedevice)

protocol

```al
pub protocol ComputeDevice
```

Definition: [gpu/metal.al:9](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L9)· [GitHub L9](https://github.com/g-cqd/al/blob/main/stdlib/gpu/metal.al#L9)

Protocol seam separating Apple Silicon GPU compute ([`Metal`](#metal)) from deterministic headless CPU reference execution ([`CpuReferenceDevice`](#cpureferencedevice)) in CI tests. `FormalSAT` verifies `align_page` never shrinks `bytes` on every conforming compute device!

Protocol Requirements

`pub fun is_gpu() -> bool`

`pub fun page_size() -> usize`

`pub fun align_page(_ bytes: usize) -> usize`

Referenced by (2)

- [gpu/metal.al:26](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L26) — `pub struct Metal: ComputeDevice {`
- [gpu/metal.al:198](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L198) — `pub struct CpuReferenceDevice: ComputeDevice {`

## [UnifiedBuffer](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal#unifiedbuffer)

linear struct

```al
pub linear struct UnifiedBuffer
```

Definition: [gpu/metal.al:20](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L20)· [GitHub L20](https://github.com/g-cqd/al/blob/main/stdlib/gpu/metal.al#L20)

Linear handle representing a Metal Unified Memory buffer (`storageModeShared` on Apple Silicon).

Fields

`let byte_len: usize`

`let aligned_bytes: usize`

## [Metal](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal#metal)

struct

```al
pub struct Metal: ComputeDevice
```

Definition: [gpu/metal.al:26](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L26)· [GitHub L26](https://github.com/g-cqd/al/blob/main/stdlib/gpu/metal.al#L26)

Apple Silicon Metal GPU geometry, 16 KiB Unified Memory alignment & typed-throwing kernel dispatch (`Metal: ComputeDevice`).

Referenced by (14)

- [gpu/metal.al:84](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L84) — `let aligned: usize = Metal.align_page(count \* 4)`
- [gpu/metal.al:101](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L101) — `enc.dispatch_1d(groups: Metal.threadgroups_for(count as u32, threads_per_group: threads_per_group), threads: threads_per_group)`
- [gpu/metal.al:124](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L124) — `let aligned: usize = Metal.align_page(total \* 4)`
- [gpu/metal.al:142](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L142) — `gx: Metal.threadgroups_for(cols, threads_per_group: tile),`
- [gpu/metal.al:143](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L143) — `gy: Metal.threadgroups_for(rows, threads_per_group: tile),`
- [gpu/metal.al:170](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L170) — `let aligned: usize = Metal.align_page(total \* 4)`
- [gpu/metal.al:188](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L188) — `let g: u32 = Metal.threadgroups_for(n, threads_per_group: tile)`
- [gpu/metal.al:238](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L238) — `let aligned: usize = Metal.align_page((count as usize) \* 4)`
- [gpu/metal.al:239](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L239) — `let tg: u32 = Metal.optimal_threadgroup(count as u32)`
- [gpu/metal.al:240](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L240) — `let groups: u32 = Metal.threadgroups_for(count as u32, threads_per_group: tg)`
- [gpu/metal.al:241](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L241) — `Metal.is_gpu()`
- [gpu/metal.al:258](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L258) — `try Metal.run_vec_add_u32(count: 1_048_576, threads_per_group: 256)`
- [gpu/metal.al:262](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L262) — `try Metal.run_tiled_mat_add_u32(rows: 128, cols: 128, tile: 16)`
- [gpu/metal.al:266](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L266) — `try Metal.run_tiled_gemm_f32(n: 64, tile: 16)`

### [Metal.is_gpu](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal#metal-is-gpu)

method ☑ FormalSAT VERIFIED

```al
pub fun is_gpu() -> bool
```

Definition: [gpu/metal.al:28](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L28)· [GitHub L28](https://github.com/g-cqd/al/blob/main/stdlib/gpu/metal.al#L28)

Returns `true` because [`Metal`](#metal) dispatches compute kernels onto the Apple Silicon GPU.

Referenced by (1)

- [gpu/metal.al:241](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L241) — `Metal.is_gpu()`

### [Metal.page_size](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal#metal-page-size)

method ☑ FormalSAT VERIFIED

```al
pub fun page_size() -> usize
```

Definition: [gpu/metal.al:31](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L31)· [GitHub L31](https://github.com/g-cqd/al/blob/main/stdlib/gpu/metal.al#L31)

Apple Silicon hardware virtual memory page size is 16 KiB (`16_384` bytes).

### [Metal.simd_width](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal#metal-simd-width)

method ☑ FormalSAT VERIFIED

```al
pub fun simd_width() -> u32
```

Definition: [gpu/metal.al:34](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L34)· [GitHub L34](https://github.com/g-cqd/al/blob/main/stdlib/gpu/metal.al#L34)

Apple Silicon GPU SIMD-group (warp/wavefront) width is 32 threads.

### [Metal.max_threads_per_group](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal#metal-max-threads-per-group)

method ☑ FormalSAT VERIFIED

```al
pub fun max_threads_per_group() -> u32
```

Definition: [gpu/metal.al:37](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L37)· [GitHub L37](https://github.com/g-cqd/al/blob/main/stdlib/gpu/metal.al#L37)

Maximum threads per threadgroup on Apple M1–M4 GPUs.

### [Metal.align_page](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal#metal-align-page)

method 1 requires · 2 ensures ☑ FormalSAT PROVEN (4)

```al
pub fun align_page(_ bytes: usize) -> usize
```

Definition: [gpu/metal.al:40](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L40)· [GitHub L40](https://github.com/g-cqd/al/blob/main/stdlib/gpu/metal.al#L40)

Rounds `bytes` up to the next 16 KiB Apple Silicon page boundary.

Referenced by (4)

- [gpu/metal.al:84](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L84) — `let aligned: usize = Metal.align_page(count \* 4)`
- [gpu/metal.al:124](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L124) — `let aligned: usize = Metal.align_page(total \* 4)`
- [gpu/metal.al:170](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L170) — `let aligned: usize = Metal.align_page(total \* 4)`
- [gpu/metal.al:238](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L238) — `let aligned: usize = Metal.align_page((count as usize) \* 4)`

### [Metal.threadgroups_for](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal#metal-threadgroups-for)

method 1 requires · 2 ensures ☑ FormalSAT PROVEN (5)

```al
pub fun threadgroups_for(_ element_count: u32, threads_per_group: u32) -> u32
```

Definition: [gpu/metal.al:50](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L50)· [GitHub L50](https://github.com/g-cqd/al/blob/main/stdlib/gpu/metal.al#L50)

Computes threadgroup count for `element_count` items with `threads_per_group` threads.

Referenced by (5)

- [gpu/metal.al:101](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L101) — `enc.dispatch_1d(groups: Metal.threadgroups_for(count as u32, threads_per_group: threads_per_group), threads: threads_per_group)`
- [gpu/metal.al:142](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L142) — `gx: Metal.threadgroups_for(cols, threads_per_group: tile),`
- [gpu/metal.al:143](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L143) — `gy: Metal.threadgroups_for(rows, threads_per_group: tile),`
- [gpu/metal.al:188](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L188) — `let g: u32 = Metal.threadgroups_for(n, threads_per_group: tile)`
- [gpu/metal.al:240](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L240) — `let groups: u32 = Metal.threadgroups_for(count as u32, threads_per_group: tg)`

### [Metal.optimal_threadgroup](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal#metal-optimal-threadgroup)

method 2 ensures ☑ FormalSAT PROVEN (2)

```al
pub fun optimal_threadgroup(_ element_count: u32) -> u32
```

Definition: [gpu/metal.al:60](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L60)· [GitHub L60](https://github.com/g-cqd/al/blob/main/stdlib/gpu/metal.al#L60)

Selects an optimal Apple Silicon threadgroup size (multiple of 32, clamped to `[32, 256]`).

Referenced by (1)

- [gpu/metal.al:239](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L239) — `let tg: u32 = Metal.optimal_threadgroup(count as u32)`

### [Metal.run_vec_add_u32](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal#metal-run-vec-add-u32)

method 2 requires ☑ FormalSAT PROVEN (3)

```al
pub fun run_vec_add_u32(count: usize, threads_per_group: u32) throws(MetalError) -> bool
```

Definition: [gpu/metal.al:70](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L70)· [GitHub L70](https://github.com/g-cqd/al/blob/main/stdlib/gpu/metal.al#L70)

Dispatches a 1D Apple Silicon Metal compute shader (`vec_add_u32`) over `count` elements using linear [`MetalDevice`](/fr/api/al-std-gpu-device#metaldevice) / [`MetalBuffer`](/fr/api/al-std-gpu-device#metalbuffer) / [`MetalPipeline`](/fr/api/al-std-gpu-device#metalpipeline) + typed `throws(MetalError)` + `defer`.

Referenced by (1)

- [gpu/metal.al:258](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L258) — `try Metal.run_vec_add_u32(count: 1_048_576, threads_per_group: 256)`

### [Metal.run_tiled_mat_add_u32](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal#metal-run-tiled-mat-add-u32)

method 2 requires ☑ FormalSAT PROVEN (4)

```al
pub fun run_tiled_mat_add_u32(rows: u32, cols: u32, tile: u32) throws(MetalError) -> bool
```

Definition: [gpu/metal.al:109](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L109)· [GitHub L109](https://github.com/g-cqd/al/blob/main/stdlib/gpu/metal.al#L109)

Dispatches a checked 2D tiled Metal compute kernel (`mat_add_2d`) over a `rows x cols` grid.

Referenced by (1)

- [gpu/metal.al:262](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L262) — `try Metal.run_tiled_mat_add_u32(rows: 128, cols: 128, tile: 16)`

### [Metal.run_tiled_gemm_f32](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal#metal-run-tiled-gemm-f32)

method 2 requires ☑ FormalSAT PROVEN (7)

```al
pub fun run_tiled_gemm_f32(n: u32, tile: u32) throws(MetalError) -> bool
```

Definition: [gpu/metal.al:155](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L155)· [GitHub L155](https://github.com/g-cqd/al/blob/main/stdlib/gpu/metal.al#L155)

Dispatches a checked 2D shared-memory tiled `f32` GEMM (`C = A * B`, `n x n`, 16x16 tiles) directly on the Apple Silicon GPU using linear [`MetalBuffer`](/fr/api/al-std-gpu-device#metalbuffer) `f32` loads/stores + `throws(MetalError)`.

Referenced by (1)

- [gpu/metal.al:266](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L266) — `try Metal.run_tiled_gemm_f32(n: 64, tile: 16)`

## [CpuReferenceDevice](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal#cpureferencedevice)

struct

```al
pub struct CpuReferenceDevice: ComputeDevice
```

Definition: [gpu/metal.al:198](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L198)· [GitHub L198](https://github.com/g-cqd/al/blob/main/stdlib/gpu/metal.al#L198)

Deterministic headless CPU compute fallback (`CpuReferenceDevice: ComputeDevice`) for CI tests.

Fields

`var dispatches: u32`

Referenced by (5)

- [gpu/metal.al:223](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L223) — `pub fun create() -> CpuReferenceDevice {`
- [gpu/metal.al:224](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L224) — `CpuReferenceDevice(dispatches: 0)`
- [gpu/metal.al:249](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L249) — `var dev: CpuReferenceDevice = CpuReferenceDevice.create()`
- [gpu/metal.al:251](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L251) — `!CpuReferenceDevice.is_gpu()`
- [gpu/metal.al:252](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L252) — `&& CpuReferenceDevice.align_page(1) == 128`

### [CpuReferenceDevice.is_gpu](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal#cpureferencedevice-is-gpu)

method ☑ FormalSAT VERIFIED

```al
pub fun is_gpu() -> bool
```

Definition: [gpu/metal.al:202](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L202)· [GitHub L202](https://github.com/g-cqd/al/blob/main/stdlib/gpu/metal.al#L202)

Returns `false` because [`CpuReferenceDevice`](#cpureferencedevice) executes deterministically on CPU without GPU hardware.

Referenced by (1)

- [gpu/metal.al:251](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L251) — `!CpuReferenceDevice.is_gpu()`

### [CpuReferenceDevice.page_size](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal#cpureferencedevice-page-size)

method ☑ FormalSAT VERIFIED

```al
pub fun page_size() -> usize
```

Definition: [gpu/metal.al:205](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L205)· [GitHub L205](https://github.com/g-cqd/al/blob/main/stdlib/gpu/metal.al#L205)

Returns the 128-byte Apple Silicon CPU cache-line alignment unit (`128`).

### [CpuReferenceDevice.align_page](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal#cpureferencedevice-align-page)

method 1 requires · 2 ensures ☑ FormalSAT PROVEN (4)

```al
pub fun align_page(_ bytes: usize) -> usize
```

Definition: [gpu/metal.al:211](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L211)· [GitHub L211](https://github.com/g-cqd/al/blob/main/stdlib/gpu/metal.al#L211)

Rounds `bytes` up to a 128-byte Apple Silicon cache line.

**Returns:** Byte count rounded up to a 128-byte multiple.

| Parameter | Description |
| --- | --- |
| `bytes` |

Unaligned byte count (`<= 0xFFFF0000`).

 |

Referenced by (1)

- [gpu/metal.al:252](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L252) — `&& CpuReferenceDevice.align_page(1) == 128`

### [CpuReferenceDevice.create](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal#cpureferencedevice-create)

method ☑ FormalSAT VERIFIED

```al
pub fun create() -> CpuReferenceDevice
```

Definition: [gpu/metal.al:223](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L223)· [GitHub L223](https://github.com/g-cqd/al/blob/main/stdlib/gpu/metal.al#L223)

Creates a fresh [`CpuReferenceDevice`](#cpureferencedevice) with `0` recorded dispatches.

**Returns:** Initialized headless reference device.

Referenced by (1)

- [gpu/metal.al:249](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L249) — `var dev: CpuReferenceDevice = CpuReferenceDevice.create()`

### [CpuReferenceDevice.record_dispatch](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal#cpureferencedevice-record-dispatch)

method ☑ FormalSAT VERIFIED

```al
pub fun record_dispatch(mut self) -> u32
```

Definition: [gpu/metal.al:230](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L230)· [GitHub L230](https://github.com/g-cqd/al/blob/main/stdlib/gpu/metal.al#L230)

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
