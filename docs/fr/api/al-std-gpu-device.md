# al.std.gpu.device · API · al

> API documentation for al.std.gpu.device (24 symbols) in gpu/device.al.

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

1. [MetalError](https://g-cqd.github.io/al/fr/api/al-std-gpu-device#metalerror)
2. [MetalBuffer](https://g-cqd.github.io/al/fr/api/al-std-gpu-device#metalbuffer)
3. [MetalBuffer.write_u32](https://g-cqd.github.io/al/fr/api/al-std-gpu-device#metalbuffer-write_u32)
4. [MetalBuffer.read_u32](https://g-cqd.github.io/al/fr/api/al-std-gpu-device#metalbuffer-read_u32)
5. [MetalBuffer.write_f32](https://g-cqd.github.io/al/fr/api/al-std-gpu-device#metalbuffer-write_f32)
6. [MetalBuffer.read_f32](https://g-cqd.github.io/al/fr/api/al-std-gpu-device#metalbuffer-read_f32)
7. [MetalBuffer.release](https://g-cqd.github.io/al/fr/api/al-std-gpu-device#metalbuffer-release)
8. [MetalPipeline](https://g-cqd.github.io/al/fr/api/al-std-gpu-device#metalpipeline)
9. [MetalPipeline.release](https://g-cqd.github.io/al/fr/api/al-std-gpu-device#metalpipeline-release)
10. [MetalEncoder](https://g-cqd.github.io/al/fr/api/al-std-gpu-device#metalencoder)
11. [MetalEncoder.set_pipeline](https://g-cqd.github.io/al/fr/api/al-std-gpu-device#metalencoder-set_pipeline)
12. [MetalEncoder.bind_buffer](https://g-cqd.github.io/al/fr/api/al-std-gpu-device#metalencoder-bind_buffer)
13. [MetalEncoder.bind_u32](https://g-cqd.github.io/al/fr/api/al-std-gpu-device#metalencoder-bind_u32)
14. [MetalEncoder.dispatch_1d](https://g-cqd.github.io/al/fr/api/al-std-gpu-device#metalencoder-dispatch_1d)
15. [MetalEncoder.dispatch_2d](https://g-cqd.github.io/al/fr/api/al-std-gpu-device#metalencoder-dispatch_2d)
16. [MetalEncoder.commit_and_wait](https://g-cqd.github.io/al/fr/api/al-std-gpu-device#metalencoder-commit_and_wait)
17. [MetalQueue](https://g-cqd.github.io/al/fr/api/al-std-gpu-device#metalqueue)
18. [MetalQueue.begin_compute](https://g-cqd.github.io/al/fr/api/al-std-gpu-device#metalqueue-begin_compute)
19. [MetalQueue.release](https://g-cqd.github.io/al/fr/api/al-std-gpu-device#metalqueue-release)
20. [MetalDevice](https://g-cqd.github.io/al/fr/api/al-std-gpu-device#metaldevice)
21. [MetalDevice.system_default](https://g-cqd.github.io/al/fr/api/al-std-gpu-device#metaldevice-system_default)
22. [MetalDevice.new_queue](https://g-cqd.github.io/al/fr/api/al-std-gpu-device#metaldevice-new_queue)
23. [MetalDevice.compile_pipeline](https://g-cqd.github.io/al/fr/api/al-std-gpu-device#metaldevice-compile_pipeline)
24. [MetalDevice.new_shared_buffer](https://g-cqd.github.io/al/fr/api/al-std-gpu-device#metaldevice-new_shared_buffer)

1. [Accueil](https://g-cqd.github.io/al/fr/)
2. [API](https://g-cqd.github.io/al/fr/api)
3. al.std.gpu.device

GPU · safe · 24 SYMBOLS

## al.std.gpu.device

Source: [`gpu/device.al`](https://g-cqd.github.io/al/fr/api/source/gpu-device-al) · [View gpu/device.al on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/gpu/device.al)

## MetalError {#metalerror}

`enum`

```al
enum MetalError { no_device, queue_creation_failed, shader_compile_failed, function_not_found, pipeline_creation_failed, buffer_allocation_failed }
```

**Definition:** [`gpu/device.al:4`](/fr/api/source/gpu-device-al#L4) · [GitHub `L4`](https://github.com/g-cqd/al/blob/main/stdlib/gpu/device.al#L4)

Typed error domain for Apple Silicon Metal GPU device, pipeline, and buffer operations.

**Referenced by (14):**

- [`gpu/device.al:124`](/fr/api/source/gpu-device-al#L124) — `pub fun system_default() throws(MetalError) -> MetalDevice {`
- [`gpu/device.al:126`](/fr/api/source/gpu-device-al#L126) — `if raw == 0 { throw MetalError.no_device }`
- [`gpu/device.al:131`](/fr/api/source/gpu-device-al#L131) — `pub fun new_queue(self) throws(MetalError) -> MetalQueue {`
- [`gpu/device.al:133`](/fr/api/source/gpu-device-al#L133) — `if q == 0 { throw MetalError.queue_creation_failed }`
- [`gpu/device.al:147`](/fr/api/source/gpu-device-al#L147) — `pub fun compile_pipeline(self, source: Str, entry: Str) throws(MetalError) -> MetalPipeline {`
- [`gpu/device.al:150`](/fr/api/source/gpu-device-al#L150) — `if library == 0 { throw MetalError.shader_compile_failed }`
- [`gpu/device.al:154`](/fr/api/source/gpu-device-al#L154) — `throw MetalError.function_not_found`
- [`gpu/device.al:159`](/fr/api/source/gpu-device-al#L159) — `if pipe == 0 { throw MetalError.pipeline_creation_failed }`
- [`gpu/device.al:164`](/fr/api/source/gpu-device-al#L164) — `pub fun new_shared_buffer(self, bytes: usize) throws(MetalError) -> MetalBuffer {`
- [`gpu/device.al:166`](/fr/api/source/gpu-device-al#L166) — `if raw == 0 { throw MetalError.buffer_allocation_failed }`
- [`gpu/device.al:170`](/fr/api/source/gpu-device-al#L170) — `throw MetalError.buffer_allocation_failed`
- [`gpu/metal.al:68`](/fr/api/source/gpu-metal-al#L68) — `pub fun run_vec_add_u32(count: usize, threads_per_group: u32) throws(MetalError) -> bool`
- [`gpu/metal.al:107`](/fr/api/source/gpu-metal-al#L107) — `pub fun run_tiled_mat_add_u32(rows: u32, cols: u32, tile: u32) throws(MetalError) -> bool`
- [`gpu/metal.al:153`](/fr/api/source/gpu-metal-al#L153) — `pub fun run_tiled_gemm_f32(n: u32, tile: u32) throws(MetalError) -> bool`

---

## MetalBuffer {#metalbuffer}

`linear struct`

```al
public linear struct MetalBuffer
```

**Definition:** [`gpu/device.al:17`](/fr/api/source/gpu-device-al#L17) · [GitHub `L17`](https://github.com/g-cqd/al/blob/main/stdlib/gpu/device.al#L17)

Linear zero-copy Apple Silicon Unified Memory buffer (`MTLBuffer`, `storageModeShared`).

Declared `linear` so `AlCheck` proves at compile time that every allocated buffer is
explicitly released (`defer { buf.release() }` or `buf.release()`) and never double-released.

**Referenced by (13):**

- [`gpu/device.al:73`](/fr/api/source/gpu-device-al#L73) — `pub fun bind_buffer(self, _ buffer: MetalBuffer, at index: u64) {`
- [`gpu/device.al:164`](/fr/api/source/gpu-device-al#L164) — `pub fun new_shared_buffer(self, bytes: usize) throws(MetalError) -> MetalBuffer {`
- [`gpu/device.al:172`](/fr/api/source/gpu-device-al#L172) — `MetalBuffer(handle: raw, contents: ptr, byte_len: bytes)`
- [`gpu/device.al:179`](/fr/api/source/gpu-device-al#L179) — `let buf: MetalBuffer = try dev.new_shared_buffer(bytes: 16384)`
- [`gpu/metal.al:83`](/fr/api/source/gpu-metal-al#L83) — `let buf_a: MetalBuffer = try dev.new_shared_buffer(bytes: aligned)`
- [`gpu/metal.al:84`](/fr/api/source/gpu-metal-al#L84) — `let buf_b: MetalBuffer = try dev.new_shared_buffer(bytes: aligned)`
- [`gpu/metal.al:85`](/fr/api/source/gpu-metal-al#L85) — `let buf_out: MetalBuffer = try dev.new_shared_buffer(bytes: aligned)`
- [`gpu/metal.al:123`](/fr/api/source/gpu-metal-al#L123) — `let buf_a: MetalBuffer = try dev.new_shared_buffer(bytes: aligned)`
- [`gpu/metal.al:124`](/fr/api/source/gpu-metal-al#L124) — `let buf_b: MetalBuffer = try dev.new_shared_buffer(bytes: aligned)`
- [`gpu/metal.al:125`](/fr/api/source/gpu-metal-al#L125) — `let buf_out: MetalBuffer = try dev.new_shared_buffer(bytes: aligned)`
- [`gpu/metal.al:169`](/fr/api/source/gpu-metal-al#L169) — `let buf_a: MetalBuffer = try dev.new_shared_buffer(bytes: aligned)`
- [`gpu/metal.al:170`](/fr/api/source/gpu-metal-al#L170) — `let buf_b: MetalBuffer = try dev.new_shared_buffer(bytes: aligned)`
- [`gpu/metal.al:171`](/fr/api/source/gpu-metal-al#L171) — `let buf_c: MetalBuffer = try dev.new_shared_buffer(bytes: aligned)`

---

### MetalBuffer.write_u32 {#metalbuffer-write_u32}

`method` · **☑ FormalSAT VERIFIED**

```al
fun MetalBuffer.write_u32(self, index: named(name: "usize", args: []), value: named(name: "u32", args: []))
```

**Definition:** [`gpu/device.al:23`](/fr/api/source/gpu-device-al#L23) · [GitHub `L23`](https://github.com/g-cqd/al/blob/main/stdlib/gpu/device.al#L23)

Writes a 32-bit unsigned integer at element index `index` in shared Unified Memory.

---

### MetalBuffer.read_u32 {#metalbuffer-read_u32}

`method` · **☑ FormalSAT VERIFIED**

```al
fun MetalBuffer.read_u32(self, index: named(name: "usize", args: [])) -> named(name: "u32", args: [])
```

**Definition:** [`gpu/device.al:28`](/fr/api/source/gpu-device-al#L28) · [GitHub `L28`](https://github.com/g-cqd/al/blob/main/stdlib/gpu/device.al#L28)

Reads a 32-bit unsigned integer from element index `index` in shared Unified Memory.

---

### MetalBuffer.write_f32 {#metalbuffer-write_f32}

`method` · **☑ FormalSAT VERIFIED**

```al
fun MetalBuffer.write_f32(self, index: named(name: "usize", args: []), value: named(name: "f32", args: []))
```

**Definition:** [`gpu/device.al:33`](/fr/api/source/gpu-device-al#L33) · [GitHub `L33`](https://github.com/g-cqd/al/blob/main/stdlib/gpu/device.al#L33)

Writes an IEEE-754 `f32` at element index `index` in shared Unified Memory.

---

### MetalBuffer.read_f32 {#metalbuffer-read_f32}

`method` · **☑ FormalSAT VERIFIED**

```al
fun MetalBuffer.read_f32(self, index: named(name: "usize", args: [])) -> named(name: "f32", args: [])
```

**Definition:** [`gpu/device.al:38`](/fr/api/source/gpu-device-al#L38) · [GitHub `L38`](https://github.com/g-cqd/al/blob/main/stdlib/gpu/device.al#L38)

Reads an IEEE-754 `f32` from element index `index` in shared Unified Memory.

---

### MetalBuffer.release {#metalbuffer-release}

`method` · **☑ FormalSAT VERIFIED**

```al
fun MetalBuffer.release(move self)
```

**Definition:** [`gpu/device.al:43`](/fr/api/source/gpu-device-al#L43) · [GitHub `L43`](https://github.com/g-cqd/al/blob/main/stdlib/gpu/device.al#L43)

Consumes this linear buffer handle and releases the underlying Objective-C `MTLBuffer`.

---

## MetalPipeline {#metalpipeline}

`linear struct`

```al
public linear struct MetalPipeline
```

**Definition:** [`gpu/device.al:51`](/fr/api/source/gpu-device-al#L51) · [GitHub `L51`](https://github.com/g-cqd/al/blob/main/stdlib/gpu/device.al#L51)

Linear compiled Apple Silicon Metal compute pipeline (`MTLComputePipelineState`).

**Referenced by (7):**

- [`gpu/device.al:68`](/fr/api/source/gpu-device-al#L68) — `pub fun set_pipeline(self, _ pipeline: MetalPipeline) {`
- [`gpu/device.al:147`](/fr/api/source/gpu-device-al#L147) — `pub fun compile_pipeline(self, source: Str, entry: Str) throws(MetalError) -> MetalPipeline {`
- [`gpu/device.al:160`](/fr/api/source/gpu-device-al#L160) — `MetalPipeline(handle: pipe)`
- [`gpu/device.al:185`](/fr/api/source/gpu-device-al#L185) — `let bad: MetalPipeline = try dev.compile_pipeline(`
- [`gpu/metal.al:76`](/fr/api/source/gpu-metal-al#L76) — `let pipe: MetalPipeline = try dev.compile_pipeline(`
- [`gpu/metal.al:115`](/fr/api/source/gpu-metal-al#L115) — `let pipe: MetalPipeline = try dev.compile_pipeline(`
- [`gpu/metal.al:161`](/fr/api/source/gpu-metal-al#L161) — `let pipe: MetalPipeline = try dev.compile_pipeline(`

---

### MetalPipeline.release {#metalpipeline-release}

`method` · **☑ FormalSAT VERIFIED**

```al
fun MetalPipeline.release(move self)
```

**Definition:** [`gpu/device.al:43`](/fr/api/source/gpu-device-al#L43) · [GitHub `L43`](https://github.com/g-cqd/al/blob/main/stdlib/gpu/device.al#L43)

Consumes this linear buffer handle and releases the underlying Objective-C `MTLBuffer`.

---

## MetalEncoder {#metalencoder}

`struct`

```al
public struct MetalEncoder
```

**Definition:** [`gpu/device.al:63`](/fr/api/source/gpu-device-al#L63) · [GitHub `L63`](https://github.com/g-cqd/al/blob/main/stdlib/gpu/device.al#L63)

Active Metal compute command encoder (`MTLCommandBuffer` + `MTLComputeCommandEncoder`).

**Referenced by (5):**

- [`gpu/device.al:105`](/fr/api/source/gpu-device-al#L105) — `pub fun begin_compute(self) -> MetalEncoder {`
- [`gpu/device.al:108`](/fr/api/source/gpu-device-al#L108) — `MetalEncoder(cmd: cmd, enc: enc)`
- [`gpu/metal.al:93`](/fr/api/source/gpu-metal-al#L93) — `let enc: MetalEncoder = queue.begin_compute()`
- [`gpu/metal.al:133`](/fr/api/source/gpu-metal-al#L133) — `let enc: MetalEncoder = queue.begin_compute()`
- [`gpu/metal.al:180`](/fr/api/source/gpu-metal-al#L180) — `let enc: MetalEncoder = queue.begin_compute()`

---

### MetalEncoder.set_pipeline {#metalencoder-set_pipeline}

`method` · **☑ FormalSAT VERIFIED**

```al
fun MetalEncoder.set_pipeline(self, pipeline: named(name: "MetalPipeline", args: []))
```

**Definition:** [`gpu/device.al:68`](/fr/api/source/gpu-device-al#L68) · [GitHub `L68`](https://github.com/g-cqd/al/blob/main/stdlib/gpu/device.al#L68)

Selects the compiled compute pipeline for subsequent dispatches.

---

### MetalEncoder.bind_buffer {#metalencoder-bind_buffer}

`method` · **☑ FormalSAT VERIFIED**

```al
fun MetalEncoder.bind_buffer(self, buffer: named(name: "MetalBuffer", args: []), index: named(name: "u64", args: []))
```

**Definition:** [`gpu/device.al:73`](/fr/api/source/gpu-device-al#L73) · [GitHub `L73`](https://github.com/g-cqd/al/blob/main/stdlib/gpu/device.al#L73)

Binds a [`MetalBuffer`](#metalbuffer) at buffer slot `index` with zero offset.

---

### MetalEncoder.bind_u32 {#metalencoder-bind_u32}

`method` · **☑ FormalSAT VERIFIED**

```al
fun MetalEncoder.bind_u32(self, value: named(name: "u32", args: []), index: named(name: "u64", args: []))
```

**Definition:** [`gpu/device.al:78`](/fr/api/source/gpu-device-al#L78) · [GitHub `L78`](https://github.com/g-cqd/al/blob/main/stdlib/gpu/device.al#L78)

Binds a constant 32-bit unsigned integer uniform at buffer slot `index`.

---

### MetalEncoder.dispatch_1d {#metalencoder-dispatch_1d}

`method` · **☑ FormalSAT VERIFIED**

```al
fun MetalEncoder.dispatch_1d(self, groups: named(name: "u32", args: []), threads: named(name: "u32", args: []))
```

**Definition:** [`gpu/device.al:83`](/fr/api/source/gpu-device-al#L83) · [GitHub `L83`](https://github.com/g-cqd/al/blob/main/stdlib/gpu/device.al#L83)

Dispatches a 1D compute grid (`groups` threadgroups × `threads` threads per group).

---

### MetalEncoder.dispatch_2d {#metalencoder-dispatch_2d}

`method` · **☑ FormalSAT VERIFIED**

```al
fun MetalEncoder.dispatch_2d(self, gx: named(name: "u32", args: []), gy: named(name: "u32", args: []), tx: named(name: "u32", args: []), ty: named(name: "u32", args: []))
```

**Definition:** [`gpu/device.al:88`](/fr/api/source/gpu-device-al#L88) · [GitHub `L88`](https://github.com/g-cqd/al/blob/main/stdlib/gpu/device.al#L88)

Dispatches a 2D tiled compute grid (`gx × gy` threadgroups × `tx × ty` threads per tile).

---

### MetalEncoder.commit_and_wait {#metalencoder-commit_and_wait}

`method` · **☑ FormalSAT VERIFIED**

```al
fun MetalEncoder.commit_and_wait(self)
```

**Definition:** [`gpu/device.al:93`](/fr/api/source/gpu-device-al#L93) · [GitHub `L93`](https://github.com/g-cqd/al/blob/main/stdlib/gpu/device.al#L93)

Ends encoding, commits the command buffer to the GPU, and waits synchronously for completion.

---

## MetalQueue {#metalqueue}

`linear struct`

```al
public linear struct MetalQueue
```

**Definition:** [`gpu/device.al:101`](/fr/api/source/gpu-device-al#L101) · [GitHub `L101`](https://github.com/g-cqd/al/blob/main/stdlib/gpu/device.al#L101)

Linear Metal GPU command submission queue (`MTLCommandQueue`).

**Referenced by (5):**

- [`gpu/device.al:131`](/fr/api/source/gpu-device-al#L131) — `pub fun new_queue(self) throws(MetalError) -> MetalQueue {`
- [`gpu/device.al:134`](/fr/api/source/gpu-device-al#L134) — `MetalQueue(handle: q)`
- [`gpu/metal.al:74`](/fr/api/source/gpu-metal-al#L74) — `let queue: MetalQueue = try dev.new_queue()`
- [`gpu/metal.al:113`](/fr/api/source/gpu-metal-al#L113) — `let queue: MetalQueue = try dev.new_queue()`
- [`gpu/metal.al:159`](/fr/api/source/gpu-metal-al#L159) — `let queue: MetalQueue = try dev.new_queue()`

---

### MetalQueue.begin_compute {#metalqueue-begin_compute}

`method` · **☑ FormalSAT VERIFIED**

```al
fun MetalQueue.begin_compute(self) -> named(name: "MetalEncoder", args: [])
```

**Definition:** [`gpu/device.al:105`](/fr/api/source/gpu-device-al#L105) · [GitHub `L105`](https://github.com/g-cqd/al/blob/main/stdlib/gpu/device.al#L105)

Allocates a command buffer and opens a compute command encoder on this queue.

---

### MetalQueue.release {#metalqueue-release}

`method` · **☑ FormalSAT VERIFIED**

```al
fun MetalQueue.release(move self)
```

**Definition:** [`gpu/device.al:43`](/fr/api/source/gpu-device-al#L43) · [GitHub `L43`](https://github.com/g-cqd/al/blob/main/stdlib/gpu/device.al#L43)

Consumes this linear buffer handle and releases the underlying Objective-C `MTLBuffer`.

---

## MetalDevice {#metaldevice}

`struct`

```al
public struct MetalDevice
```

**Definition:** [`gpu/device.al:120`](/fr/api/source/gpu-device-al#L120) · [GitHub `L120`](https://github.com/g-cqd/al/blob/main/stdlib/gpu/device.al#L120)

Handle to the system default Apple Silicon Metal GPU (`MTLDevice`).

**Referenced by (6):**

- [`gpu/device.al:124`](/fr/api/source/gpu-device-al#L124) — `pub fun system_default() throws(MetalError) -> MetalDevice {`
- [`gpu/device.al:127`](/fr/api/source/gpu-device-al#L127) — `MetalDevice(handle: raw)`
- [`gpu/device.al:178`](/fr/api/source/gpu-device-al#L178) — `let dev: MetalDevice = try MetalDevice.system_default()`
- [`gpu/metal.al:73`](/fr/api/source/gpu-metal-al#L73) — `let dev: MetalDevice = try MetalDevice.system_default()`
- [`gpu/metal.al:112`](/fr/api/source/gpu-metal-al#L112) — `let dev: MetalDevice = try MetalDevice.system_default()`
- [`gpu/metal.al:158`](/fr/api/source/gpu-metal-al#L158) — `let dev: MetalDevice = try MetalDevice.system_default()`

---

### MetalDevice.system_default {#metaldevice-system_default}

`method` · **☑ FormalSAT VERIFIED**

```al
fun MetalDevice.system_default() throws(named(name: "MetalError", args: [])) -> named(name: "MetalDevice", args: [])
```

**Definition:** [`gpu/device.al:124`](/fr/api/source/gpu-device-al#L124) · [GitHub `L124`](https://github.com/g-cqd/al/blob/main/stdlib/gpu/device.al#L124)

Acquires the system default Metal GPU device, throwing `MetalError.no_device` if unavailable.

**Referenced by (4):**

- [`gpu/device.al:178`](/fr/api/source/gpu-device-al#L178) — `let dev: MetalDevice = try MetalDevice.system_default()`
- [`gpu/metal.al:73`](/fr/api/source/gpu-metal-al#L73) — `let dev: MetalDevice = try MetalDevice.system_default()`
- [`gpu/metal.al:112`](/fr/api/source/gpu-metal-al#L112) — `let dev: MetalDevice = try MetalDevice.system_default()`
- [`gpu/metal.al:158`](/fr/api/source/gpu-metal-al#L158) — `let dev: MetalDevice = try MetalDevice.system_default()`

---

### MetalDevice.new_queue {#metaldevice-new_queue}

`method` · **☑ FormalSAT VERIFIED**

```al
fun MetalDevice.new_queue(self) throws(named(name: "MetalError", args: [])) -> named(name: "MetalQueue", args: [])
```

**Definition:** [`gpu/device.al:131`](/fr/api/source/gpu-device-al#L131) · [GitHub `L131`](https://github.com/g-cqd/al/blob/main/stdlib/gpu/device.al#L131)

Creates a new linear [`MetalQueue`](#metalqueue) on this device, throwing `MetalError.queue_creation_failed` on failure.

---

### MetalDevice.compile_pipeline {#metaldevice-compile_pipeline}

`method` · **☑ FormalSAT VERIFIED**

```al
fun MetalDevice.compile_pipeline(self, source: named(name: "Str", args: []), entry: named(name: "Str", args: [])) throws(named(name: "MetalError", args: [])) -> named(name: "MetalPipeline", args: [])
```

**Definition:** [`gpu/device.al:147`](/fr/api/source/gpu-device-al#L147) · [GitHub `L147`](https://github.com/g-cqd/al/blob/main/stdlib/gpu/device.al#L147)

Compiles a Metal Shading Language (MSL) compute kernel into a linear [`MetalPipeline`](#metalpipeline).

Release the returned pipeline with `defer { pipe.release() }` so `AlCheck` proves
zero GPU pipeline leaks on both normal return and `throw` paths.

| Parameter | Description |
| --- | --- |
| `source` | Metal Shading Language source code containing the `kernel` function. |
| `entry` | Name of the `kernel` entry point inside `source`. |

**Returns:** Linear [`MetalPipeline`](#metalpipeline) ready to bind on a [`MetalEncoder`](#metalencoder).

**Throws:**

- [`MetalError`](#metalerror) — `shader_compile_failed`, `function_not_found`, or `pipeline_creation_failed`.

**See also:** [`MetalEncoder`](#metalencoder), [`MetalBuffer`](#metalbuffer)

---

### MetalDevice.new_shared_buffer {#metaldevice-new_shared_buffer}

`method` · **☑ FormalSAT VERIFIED**

```al
fun MetalDevice.new_shared_buffer(self, bytes: named(name: "usize", args: [])) throws(named(name: "MetalError", args: [])) -> named(name: "MetalBuffer", args: [])
```

**Definition:** [`gpu/device.al:164`](/fr/api/source/gpu-device-al#L164) · [GitHub `L164`](https://github.com/g-cqd/al/blob/main/stdlib/gpu/device.al#L164)

Allocates a linear `storageModeShared` zero-copy Unified Memory [`MetalBuffer`](#metalbuffer) of `bytes` bytes.

---

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

Sur cette page

1. [MetalError](https://g-cqd.github.io/al/fr/api/al-std-gpu-device#metalerror)
2. [MetalBuffer](https://g-cqd.github.io/al/fr/api/al-std-gpu-device#metalbuffer)
3. [MetalBuffer.write_u32](https://g-cqd.github.io/al/fr/api/al-std-gpu-device#metalbuffer-write_u32)
4. [MetalBuffer.read_u32](https://g-cqd.github.io/al/fr/api/al-std-gpu-device#metalbuffer-read_u32)
5. [MetalBuffer.write_f32](https://g-cqd.github.io/al/fr/api/al-std-gpu-device#metalbuffer-write_f32)
6. [MetalBuffer.read_f32](https://g-cqd.github.io/al/fr/api/al-std-gpu-device#metalbuffer-read_f32)
7. [MetalBuffer.release](https://g-cqd.github.io/al/fr/api/al-std-gpu-device#metalbuffer-release)
8. [MetalPipeline](https://g-cqd.github.io/al/fr/api/al-std-gpu-device#metalpipeline)
9. [MetalPipeline.release](https://g-cqd.github.io/al/fr/api/al-std-gpu-device#metalpipeline-release)
10. [MetalEncoder](https://g-cqd.github.io/al/fr/api/al-std-gpu-device#metalencoder)
11. [MetalEncoder.set_pipeline](https://g-cqd.github.io/al/fr/api/al-std-gpu-device#metalencoder-set_pipeline)
12. [MetalEncoder.bind_buffer](https://g-cqd.github.io/al/fr/api/al-std-gpu-device#metalencoder-bind_buffer)
13. [MetalEncoder.bind_u32](https://g-cqd.github.io/al/fr/api/al-std-gpu-device#metalencoder-bind_u32)
14. [MetalEncoder.dispatch_1d](https://g-cqd.github.io/al/fr/api/al-std-gpu-device#metalencoder-dispatch_1d)
15. [MetalEncoder.dispatch_2d](https://g-cqd.github.io/al/fr/api/al-std-gpu-device#metalencoder-dispatch_2d)
16. [MetalEncoder.commit_and_wait](https://g-cqd.github.io/al/fr/api/al-std-gpu-device#metalencoder-commit_and_wait)
17. [MetalQueue](https://g-cqd.github.io/al/fr/api/al-std-gpu-device#metalqueue)
18. [MetalQueue.begin_compute](https://g-cqd.github.io/al/fr/api/al-std-gpu-device#metalqueue-begin_compute)
19. [MetalQueue.release](https://g-cqd.github.io/al/fr/api/al-std-gpu-device#metalqueue-release)
20. [MetalDevice](https://g-cqd.github.io/al/fr/api/al-std-gpu-device#metaldevice)
21. [MetalDevice.system_default](https://g-cqd.github.io/al/fr/api/al-std-gpu-device#metaldevice-system_default)
22. [MetalDevice.new_queue](https://g-cqd.github.io/al/fr/api/al-std-gpu-device#metaldevice-new_queue)
23. [MetalDevice.compile_pipeline](https://g-cqd.github.io/al/fr/api/al-std-gpu-device#metaldevice-compile_pipeline)
24. [MetalDevice.new_shared_buffer](https://g-cqd.github.io/al/fr/api/al-std-gpu-device#metaldevice-new_shared_buffer)
