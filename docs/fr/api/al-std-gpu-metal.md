# al.std.gpu.metal · API · al

> API documentation for al.std.gpu.metal (19 symbols) in gpu/metal.al.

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
4. [Metal.is_gpu](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal#metal-is_gpu)
5. [Metal.page_size](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal#metal-page_size)
6. [Metal.simd_width](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal#metal-simd_width)
7. [Metal.max_threads_per_group](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal#metal-max_threads_per_group)
8. [Metal.align_page](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal#metal-align_page)
9. [Metal.threadgroups_for](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal#metal-threadgroups_for)
10. [Metal.optimal_threadgroup](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal#metal-optimal_threadgroup)
11. [Metal.run_vec_add_u32](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal#metal-run_vec_add_u32)
12. [Metal.run_tiled_mat_add_u32](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal#metal-run_tiled_mat_add_u32)
13. [Metal.run_tiled_gemm_f32](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal#metal-run_tiled_gemm_f32)
14. [CpuReferenceDevice](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal#cpureferencedevice)
15. [CpuReferenceDevice.is_gpu](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal#cpureferencedevice-is_gpu)
16. [CpuReferenceDevice.page_size](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal#cpureferencedevice-page_size)
17. [CpuReferenceDevice.align_page](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal#cpureferencedevice-align_page)
18. [CpuReferenceDevice.create](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal#cpureferencedevice-create)
19. [CpuReferenceDevice.record_dispatch](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal#cpureferencedevice-record_dispatch)

1. [Accueil](https://g-cqd.github.io/al/fr/)
2. [API](https://g-cqd.github.io/al/fr/api)
3. al.std.gpu.metal

GPU · safe · 19 SYMBOLS

## al.std.gpu.metal

Source: [`gpu/metal.al`](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al) · [View gpu/metal.al on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/gpu/metal.al)

**Imports:** [`al.std.gpu.device`](/fr/api/al-std-gpu-device)

## ComputeDevice {#computedevice}

`protocol`

```al
protocol ComputeDevice
```

**Definition:** [`gpu/metal.al:8`](/fr/api/source/gpu-metal-al#L8) · [GitHub `L8`](https://github.com/g-cqd/al/blob/main/stdlib/gpu/metal.al#L8)

Protocol seam separating Apple Silicon GPU compute ([`Metal`](#metal)) from deterministic headless CPU reference execution ([`CpuReferenceDevice`](#cpureferencedevice)) in CI tests. `FormalSAT` verifies [`align_page`](#align_page) never shrinks `bytes` on every conforming compute device!

**Referenced by (2):**

- [`gpu/metal.al:25`](/fr/api/source/gpu-metal-al#L25) — `pub struct Metal: ComputeDevice {`
- [`gpu/metal.al:196`](/fr/api/source/gpu-metal-al#L196) — `pub struct CpuReferenceDevice: ComputeDevice {`

---

## UnifiedBuffer {#unifiedbuffer}

`linear struct`

```al
public linear struct UnifiedBuffer
```

**Definition:** [`gpu/metal.al:19`](/fr/api/source/gpu-metal-al#L19) · [GitHub `L19`](https://github.com/g-cqd/al/blob/main/stdlib/gpu/metal.al#L19)

Linear handle representing a Metal Unified Memory buffer (`storageModeShared` on Apple Silicon).

---

## Metal {#metal}

`struct`

```al
public struct Metal: named(name: "ComputeDevice", args: [])
```

**Definition:** [`gpu/metal.al:25`](/fr/api/source/gpu-metal-al#L25) · [GitHub `L25`](https://github.com/g-cqd/al/blob/main/stdlib/gpu/metal.al#L25)

Apple Silicon Metal GPU geometry, 16 KiB Unified Memory alignment & typed-throwing kernel dispatch (`Metal: ComputeDevice`).

**Referenced by (14):**

- [`gpu/metal.al:82`](/fr/api/source/gpu-metal-al#L82) — `let aligned: usize = Metal.align_page(count * 4)`
- [`gpu/metal.al:99`](/fr/api/source/gpu-metal-al#L99) — `enc.dispatch_1d(groups: Metal.threadgroups_for(count as u32, threads_per_group: threads_per_group), threads: threads_per_group)`
- [`gpu/metal.al:122`](/fr/api/source/gpu-metal-al#L122) — `let aligned: usize = Metal.align_page(total * 4)`
- [`gpu/metal.al:140`](/fr/api/source/gpu-metal-al#L140) — `gx: Metal.threadgroups_for(cols, threads_per_group: tile),`
- [`gpu/metal.al:141`](/fr/api/source/gpu-metal-al#L141) — `gy: Metal.threadgroups_for(rows, threads_per_group: tile),`
- [`gpu/metal.al:168`](/fr/api/source/gpu-metal-al#L168) — `let aligned: usize = Metal.align_page(total * 4)`
- [`gpu/metal.al:186`](/fr/api/source/gpu-metal-al#L186) — `let g: u32 = Metal.threadgroups_for(n, threads_per_group: tile)`
- [`gpu/metal.al:224`](/fr/api/source/gpu-metal-al#L224) — `let aligned: usize = Metal.align_page((count as usize) * 4)`
- [`gpu/metal.al:225`](/fr/api/source/gpu-metal-al#L225) — `let tg: u32 = Metal.optimal_threadgroup(count as u32)`
- [`gpu/metal.al:226`](/fr/api/source/gpu-metal-al#L226) — `let groups: u32 = Metal.threadgroups_for(count as u32, threads_per_group: tg)`
- [`gpu/metal.al:227`](/fr/api/source/gpu-metal-al#L227) — `Metal.is_gpu()`
- [`gpu/metal.al:244`](/fr/api/source/gpu-metal-al#L244) — `try Metal.run_vec_add_u32(count: 1_048_576, threads_per_group: 256)`
- [`gpu/metal.al:248`](/fr/api/source/gpu-metal-al#L248) — `try Metal.run_tiled_mat_add_u32(rows: 128, cols: 128, tile: 16)`
- [`gpu/metal.al:252`](/fr/api/source/gpu-metal-al#L252) — `try Metal.run_tiled_gemm_f32(n: 64, tile: 16)`

---

### Metal.is_gpu {#metal-is_gpu}

`method` · **☑ FormalSAT VERIFIED**

```al
fun Metal.is_gpu() -> named(name: "bool", args: [])
```

**Definition:** [`gpu/metal.al:9`](/fr/api/source/gpu-metal-al#L9) · [GitHub `L9`](https://github.com/g-cqd/al/blob/main/stdlib/gpu/metal.al#L9)

**Referenced by (1):**

- [`gpu/metal.al:227`](/fr/api/source/gpu-metal-al#L227) — `Metal.is_gpu()`

---

### Metal.page_size {#metal-page_size}

`method` · **☑ FormalSAT VERIFIED**

```al
fun Metal.page_size() -> named(name: "usize", args: [])
```

**Definition:** [`gpu/metal.al:10`](/fr/api/source/gpu-metal-al#L10) · [GitHub `L10`](https://github.com/g-cqd/al/blob/main/stdlib/gpu/metal.al#L10)

---

### Metal.simd_width {#metal-simd_width}

`method` · **☑ FormalSAT VERIFIED**

```al
fun Metal.simd_width() -> named(name: "u32", args: [])
```

**Definition:** [`gpu/metal.al:32`](/fr/api/source/gpu-metal-al#L32) · [GitHub `L32`](https://github.com/g-cqd/al/blob/main/stdlib/gpu/metal.al#L32)

Apple Silicon GPU SIMD-group (warp/wavefront) width is 32 threads.

---

### Metal.max_threads_per_group {#metal-max_threads_per_group}

`method` · **☑ FormalSAT VERIFIED**

```al
fun Metal.max_threads_per_group() -> named(name: "u32", args: [])
```

**Definition:** [`gpu/metal.al:35`](/fr/api/source/gpu-metal-al#L35) · [GitHub `L35`](https://github.com/g-cqd/al/blob/main/stdlib/gpu/metal.al#L35)

Maximum threads per threadgroup on Apple M1–M4 GPUs.

---

### Metal.align_page {#metal-align_page}

`method` · `1 requires · 2 ensures` · **☑ FormalSAT PROVEN (4)**

```al
fun Metal.align_page(bytes: named(name: "usize", args: [])) -> named(name: "usize", args: [])
```

**Definition:** [`gpu/metal.al:11`](/fr/api/source/gpu-metal-al#L11) · [GitHub `L11`](https://github.com/g-cqd/al/blob/main/stdlib/gpu/metal.al#L11)

**Referenced by (4):**

- [`gpu/metal.al:82`](/fr/api/source/gpu-metal-al#L82) — `let aligned: usize = Metal.align_page(count * 4)`
- [`gpu/metal.al:122`](/fr/api/source/gpu-metal-al#L122) — `let aligned: usize = Metal.align_page(total * 4)`
- [`gpu/metal.al:168`](/fr/api/source/gpu-metal-al#L168) — `let aligned: usize = Metal.align_page(total * 4)`
- [`gpu/metal.al:224`](/fr/api/source/gpu-metal-al#L224) — `let aligned: usize = Metal.align_page((count as usize) * 4)`

---

### Metal.threadgroups_for {#metal-threadgroups_for}

`method` · `1 requires · 2 ensures` · **☑ FormalSAT PROVEN (5)**

```al
fun Metal.threadgroups_for(element_count: named(name: "u32", args: []), threads_per_group: named(name: "u32", args: [])) -> named(name: "u32", args: [])
```

**Definition:** [`gpu/metal.al:48`](/fr/api/source/gpu-metal-al#L48) · [GitHub `L48`](https://github.com/g-cqd/al/blob/main/stdlib/gpu/metal.al#L48)

Computes threadgroup count for `element_count` items with `threads_per_group` threads.

**Referenced by (5):**

- [`gpu/metal.al:99`](/fr/api/source/gpu-metal-al#L99) — `enc.dispatch_1d(groups: Metal.threadgroups_for(count as u32, threads_per_group: threads_per_group), threads: threads_per_group)`
- [`gpu/metal.al:140`](/fr/api/source/gpu-metal-al#L140) — `gx: Metal.threadgroups_for(cols, threads_per_group: tile),`
- [`gpu/metal.al:141`](/fr/api/source/gpu-metal-al#L141) — `gy: Metal.threadgroups_for(rows, threads_per_group: tile),`
- [`gpu/metal.al:186`](/fr/api/source/gpu-metal-al#L186) — `let g: u32 = Metal.threadgroups_for(n, threads_per_group: tile)`
- [`gpu/metal.al:226`](/fr/api/source/gpu-metal-al#L226) — `let groups: u32 = Metal.threadgroups_for(count as u32, threads_per_group: tg)`

---

### Metal.optimal_threadgroup {#metal-optimal_threadgroup}

`method` · `2 ensures` · **☑ FormalSAT PROVEN (2)**

```al
fun Metal.optimal_threadgroup(element_count: named(name: "u32", args: [])) -> named(name: "u32", args: [])
```

**Definition:** [`gpu/metal.al:58`](/fr/api/source/gpu-metal-al#L58) · [GitHub `L58`](https://github.com/g-cqd/al/blob/main/stdlib/gpu/metal.al#L58)

Selects an optimal Apple Silicon threadgroup size (multiple of 32, clamped to `[32, 256]`).

**Referenced by (1):**

- [`gpu/metal.al:225`](/fr/api/source/gpu-metal-al#L225) — `let tg: u32 = Metal.optimal_threadgroup(count as u32)`

---

### Metal.run_vec_add_u32 {#metal-run_vec_add_u32}

`method` · `2 requires` · **☑ FormalSAT PROVEN (3)**

```al
fun Metal.run_vec_add_u32(count: named(name: "usize", args: []), threads_per_group: named(name: "u32", args: [])) throws(named(name: "MetalError", args: [])) -> named(name: "bool", args: [])
```

**Definition:** [`gpu/metal.al:68`](/fr/api/source/gpu-metal-al#L68) · [GitHub `L68`](https://github.com/g-cqd/al/blob/main/stdlib/gpu/metal.al#L68)

Dispatches a 1D Apple Silicon Metal compute shader (`vec_add_u32`) over `count` elements using linear [`MetalDevice`](/fr/api/al-std-gpu-device#metaldevice) / [`MetalBuffer`](/fr/api/al-std-gpu-device#metalbuffer) / [`MetalPipeline`](/fr/api/al-std-gpu-device#metalpipeline) + typed `throws(MetalError)` + `defer`.

**Referenced by (1):**

- [`gpu/metal.al:244`](/fr/api/source/gpu-metal-al#L244) — `try Metal.run_vec_add_u32(count: 1_048_576, threads_per_group: 256)`

---

### Metal.run_tiled_mat_add_u32 {#metal-run_tiled_mat_add_u32}

`method` · `2 requires` · **☑ FormalSAT PROVEN (4)**

```al
fun Metal.run_tiled_mat_add_u32(rows: named(name: "u32", args: []), cols: named(name: "u32", args: []), tile: named(name: "u32", args: [])) throws(named(name: "MetalError", args: [])) -> named(name: "bool", args: [])
```

**Definition:** [`gpu/metal.al:107`](/fr/api/source/gpu-metal-al#L107) · [GitHub `L107`](https://github.com/g-cqd/al/blob/main/stdlib/gpu/metal.al#L107)

Dispatches a checked 2D tiled Metal compute kernel (`mat_add_2d`) over a `rows x cols` grid.

**Referenced by (1):**

- [`gpu/metal.al:248`](/fr/api/source/gpu-metal-al#L248) — `try Metal.run_tiled_mat_add_u32(rows: 128, cols: 128, tile: 16)`

---

### Metal.run_tiled_gemm_f32 {#metal-run_tiled_gemm_f32}

`method` · `2 requires` · **☑ FormalSAT PROVEN (7)**

```al
fun Metal.run_tiled_gemm_f32(n: named(name: "u32", args: []), tile: named(name: "u32", args: [])) throws(named(name: "MetalError", args: [])) -> named(name: "bool", args: [])
```

**Definition:** [`gpu/metal.al:153`](/fr/api/source/gpu-metal-al#L153) · [GitHub `L153`](https://github.com/g-cqd/al/blob/main/stdlib/gpu/metal.al#L153)

Dispatches a checked 2D shared-memory tiled `f32` GEMM (`C = A * B`, `n x n`, 16x16 tiles) directly on the Apple Silicon GPU using linear [`MetalBuffer`](/fr/api/al-std-gpu-device#metalbuffer) `f32` loads/stores + `throws(MetalError)`.

**Referenced by (1):**

- [`gpu/metal.al:252`](/fr/api/source/gpu-metal-al#L252) — `try Metal.run_tiled_gemm_f32(n: 64, tile: 16)`

---

## CpuReferenceDevice {#cpureferencedevice}

`struct`

```al
public struct CpuReferenceDevice: named(name: "ComputeDevice", args: [])
```

**Definition:** [`gpu/metal.al:196`](/fr/api/source/gpu-metal-al#L196) · [GitHub `L196`](https://github.com/g-cqd/al/blob/main/stdlib/gpu/metal.al#L196)

Deterministic headless CPU compute fallback (`CpuReferenceDevice: ComputeDevice`) for CI tests.

**Referenced by (5):**

- [`gpu/metal.al:212`](/fr/api/source/gpu-metal-al#L212) — `pub fun create() -> CpuReferenceDevice {`
- [`gpu/metal.al:213`](/fr/api/source/gpu-metal-al#L213) — `CpuReferenceDevice(dispatches: 0)`
- [`gpu/metal.al:235`](/fr/api/source/gpu-metal-al#L235) — `var dev: CpuReferenceDevice = CpuReferenceDevice.create()`
- [`gpu/metal.al:237`](/fr/api/source/gpu-metal-al#L237) — `!CpuReferenceDevice.is_gpu()`
- [`gpu/metal.al:238`](/fr/api/source/gpu-metal-al#L238) — `&& CpuReferenceDevice.align_page(1) == 128`

---

### CpuReferenceDevice.is_gpu {#cpureferencedevice-is_gpu}

`method` · **☑ FormalSAT VERIFIED**

```al
fun CpuReferenceDevice.is_gpu() -> named(name: "bool", args: [])
```

**Definition:** [`gpu/metal.al:9`](/fr/api/source/gpu-metal-al#L9) · [GitHub `L9`](https://github.com/g-cqd/al/blob/main/stdlib/gpu/metal.al#L9)

**Referenced by (1):**

- [`gpu/metal.al:237`](/fr/api/source/gpu-metal-al#L237) — `!CpuReferenceDevice.is_gpu()`

---

### CpuReferenceDevice.page_size {#cpureferencedevice-page_size}

`method` · **☑ FormalSAT VERIFIED**

```al
fun CpuReferenceDevice.page_size() -> named(name: "usize", args: [])
```

**Definition:** [`gpu/metal.al:10`](/fr/api/source/gpu-metal-al#L10) · [GitHub `L10`](https://github.com/g-cqd/al/blob/main/stdlib/gpu/metal.al#L10)

---

### CpuReferenceDevice.align_page {#cpureferencedevice-align_page}

`method` · `1 requires · 2 ensures` · **☑ FormalSAT PROVEN (4)**

```al
fun CpuReferenceDevice.align_page(bytes: named(name: "usize", args: [])) -> named(name: "usize", args: [])
```

**Definition:** [`gpu/metal.al:11`](/fr/api/source/gpu-metal-al#L11) · [GitHub `L11`](https://github.com/g-cqd/al/blob/main/stdlib/gpu/metal.al#L11)

**Referenced by (1):**

- [`gpu/metal.al:238`](/fr/api/source/gpu-metal-al#L238) — `&& CpuReferenceDevice.align_page(1) == 128`

---

### CpuReferenceDevice.create {#cpureferencedevice-create}

`method` · **☑ FormalSAT VERIFIED**

```al
fun CpuReferenceDevice.create() -> named(name: "CpuReferenceDevice", args: [])
```

**Definition:** [`gpu/metal.al:212`](/fr/api/source/gpu-metal-al#L212) · [GitHub `L212`](https://github.com/g-cqd/al/blob/main/stdlib/gpu/metal.al#L212)

**Referenced by (1):**

- [`gpu/metal.al:235`](/fr/api/source/gpu-metal-al#L235) — `var dev: CpuReferenceDevice = CpuReferenceDevice.create()`

---

### CpuReferenceDevice.record_dispatch {#cpureferencedevice-record_dispatch}

`method` · **☑ FormalSAT VERIFIED**

```al
fun CpuReferenceDevice.record_dispatch(mut self) -> named(name: "u32", args: [])
```

**Definition:** [`gpu/metal.al:216`](/fr/api/source/gpu-metal-al#L216) · [GitHub `L216`](https://github.com/g-cqd/al/blob/main/stdlib/gpu/metal.al#L216)

---

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

Sur cette page

1. [ComputeDevice](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal#computedevice)
2. [UnifiedBuffer](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal#unifiedbuffer)
3. [Metal](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal#metal)
4. [Metal.is_gpu](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal#metal-is_gpu)
5. [Metal.page_size](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal#metal-page_size)
6. [Metal.simd_width](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal#metal-simd_width)
7. [Metal.max_threads_per_group](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal#metal-max_threads_per_group)
8. [Metal.align_page](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal#metal-align_page)
9. [Metal.threadgroups_for](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal#metal-threadgroups_for)
10. [Metal.optimal_threadgroup](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal#metal-optimal_threadgroup)
11. [Metal.run_vec_add_u32](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal#metal-run_vec_add_u32)
12. [Metal.run_tiled_mat_add_u32](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal#metal-run_tiled_mat_add_u32)
13. [Metal.run_tiled_gemm_f32](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal#metal-run_tiled_gemm_f32)
14. [CpuReferenceDevice](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal#cpureferencedevice)
15. [CpuReferenceDevice.is_gpu](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal#cpureferencedevice-is_gpu)
16. [CpuReferenceDevice.page_size](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal#cpureferencedevice-page_size)
17. [CpuReferenceDevice.align_page](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal#cpureferencedevice-align_page)
18. [CpuReferenceDevice.create](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal#cpureferencedevice-create)
19. [CpuReferenceDevice.record_dispatch](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal#cpureferencedevice-record_dispatch)
