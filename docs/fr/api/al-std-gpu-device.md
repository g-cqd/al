# al.std.gpu.device · API · al

> Typed linear Apple Silicon Metal GPU primitives (MetalDevice, MetalQueue, MetalPipeline, MetalBuffer, MetalEncoder) with throws(MetalError). (24 symbols in gpu/device.al).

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
3. [MetalBuffer.write_u32](https://g-cqd.github.io/al/fr/api/al-std-gpu-device#metalbuffer-write-u32)
4. [MetalBuffer.read_u32](https://g-cqd.github.io/al/fr/api/al-std-gpu-device#metalbuffer-read-u32)
5. [MetalBuffer.write_f32](https://g-cqd.github.io/al/fr/api/al-std-gpu-device#metalbuffer-write-f32)
6. [MetalBuffer.read_f32](https://g-cqd.github.io/al/fr/api/al-std-gpu-device#metalbuffer-read-f32)
7. [MetalBuffer.release](https://g-cqd.github.io/al/fr/api/al-std-gpu-device#metalbuffer-release)
8. [MetalPipeline](https://g-cqd.github.io/al/fr/api/al-std-gpu-device#metalpipeline)
9. [MetalPipeline.release](https://g-cqd.github.io/al/fr/api/al-std-gpu-device#metalpipeline-release)
10. [MetalEncoder](https://g-cqd.github.io/al/fr/api/al-std-gpu-device#metalencoder)
11. [MetalEncoder.set_pipeline](https://g-cqd.github.io/al/fr/api/al-std-gpu-device#metalencoder-set-pipeline)
12. [MetalEncoder.bind_buffer](https://g-cqd.github.io/al/fr/api/al-std-gpu-device#metalencoder-bind-buffer)
13. [MetalEncoder.bind_u32](https://g-cqd.github.io/al/fr/api/al-std-gpu-device#metalencoder-bind-u32)
14. [MetalEncoder.dispatch_1d](https://g-cqd.github.io/al/fr/api/al-std-gpu-device#metalencoder-dispatch-1d)
15. [MetalEncoder.dispatch_2d](https://g-cqd.github.io/al/fr/api/al-std-gpu-device#metalencoder-dispatch-2d)
16. [MetalEncoder.commit_and_wait](https://g-cqd.github.io/al/fr/api/al-std-gpu-device#metalencoder-commit-and-wait)
17. [MetalQueue](https://g-cqd.github.io/al/fr/api/al-std-gpu-device#metalqueue)
18. [MetalQueue.begin_compute](https://g-cqd.github.io/al/fr/api/al-std-gpu-device#metalqueue-begin-compute)
19. [MetalQueue.release](https://g-cqd.github.io/al/fr/api/al-std-gpu-device#metalqueue-release)
20. [MetalDevice](https://g-cqd.github.io/al/fr/api/al-std-gpu-device#metaldevice)
21. [MetalDevice.system_default](https://g-cqd.github.io/al/fr/api/al-std-gpu-device#metaldevice-system-default)
22. [MetalDevice.new_queue](https://g-cqd.github.io/al/fr/api/al-std-gpu-device#metaldevice-new-queue)
23. [MetalDevice.compile_pipeline](https://g-cqd.github.io/al/fr/api/al-std-gpu-device#metaldevice-compile-pipeline)
24. [MetalDevice.new_shared_buffer](https://g-cqd.github.io/al/fr/api/al-std-gpu-device#metaldevice-new-shared-buffer)

1. [Accueil](https://g-cqd.github.io/al/fr/)
2. [API](https://g-cqd.github.io/al/fr/api)
3. al.std.gpu.device

GPU · safe · 24 SYMBOLS · 18 VERIFIED

## al.std.gpu.device

Typed linear Apple Silicon Metal GPU primitives ([`MetalDevice`](#metaldevice), [`MetalQueue`](#metalqueue), [`MetalPipeline`](#metalpipeline), [`MetalBuffer`](#metalbuffer), [`MetalEncoder`](#metalencoder)) with `throws(MetalError)`.

Source [gpu/device.al](https://g-cqd.github.io/al/fr/api/source/gpu-device-al) [View on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/gpu/device.al)

Topics

Structures

[MetalBuffer](https://g-cqd.github.io/al/fr/api/al-std-gpu-device#metalbuffer)

Linear zero-copy Apple Silicon Unified Memory buffer (`MTLBuffer`, `storageModeShared`).

[MetalPipeline](https://g-cqd.github.io/al/fr/api/al-std-gpu-device#metalpipeline)

Linear compiled Apple Silicon Metal compute pipeline (`MTLComputePipelineState`).

[MetalEncoder](https://g-cqd.github.io/al/fr/api/al-std-gpu-device#metalencoder)

Active Metal compute command encoder (`MTLCommandBuffer` + `MTLComputeCommandEncoder`).

[MetalQueue](https://g-cqd.github.io/al/fr/api/al-std-gpu-device#metalqueue)

Linear Metal GPU command submission queue (`MTLCommandQueue`).

[MetalDevice](https://g-cqd.github.io/al/fr/api/al-std-gpu-device#metaldevice)

Handle to the system default Apple Silicon Metal GPU (`MTLDevice`).

Enumerations

[MetalError](https://g-cqd.github.io/al/fr/api/al-std-gpu-device#metalerror)

Typed error domain for Apple Silicon Metal GPU device, pipeline, and buffer operations.

## [MetalError](https://g-cqd.github.io/al/fr/api/al-std-gpu-device#metalerror)

enum

[gpu/device.al:5](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L5) [GitHub L5](https://github.com/g-cqd/al/blob/main/stdlib/gpu/device.al#L5)

```al
pub enum MetalError
```

Typed error domain for Apple Silicon Metal GPU device, pipeline, and buffer operations.

Cases

`case no_device`

`case queue_creation_failed`

`case shader_compile_failed`

`case function_not_found`

`case pipeline_creation_failed`

`case buffer_allocation_failed`

## [MetalBuffer](https://g-cqd.github.io/al/fr/api/al-std-gpu-device#metalbuffer)

linear struct

[gpu/device.al:18](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L18) [GitHub L18](https://github.com/g-cqd/al/blob/main/stdlib/gpu/device.al#L18)

```al
pub linear struct MetalBuffer
```

Linear zero-copy Apple Silicon Unified Memory buffer (`MTLBuffer`, `storageModeShared`).

Declared `linear` so `AlCheck` proves at compile time that every allocated buffer is
explicitly released (`defer { buf.release() }` or `buf.release()`) and never double-released.

Fields

`let handle: u64`

`let contents: u64`

`let byte_len: usize`

Methods

### [MetalBuffer.write_u32](https://g-cqd.github.io/al/fr/api/al-std-gpu-device#metalbuffer-write-u32)

method FormalSAT VERIFIED

[gpu/device.al:24](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L24) [GitHub L24](https://github.com/g-cqd/al/blob/main/stdlib/gpu/device.al#L24)

```al
pub fun write_u32(self, at index: usize, _ value: u32)
```

Writes a 32-bit unsigned integer at element index `index` in shared Unified Memory.

### [MetalBuffer.read_u32](https://g-cqd.github.io/al/fr/api/al-std-gpu-device#metalbuffer-read-u32)

method FormalSAT VERIFIED

[gpu/device.al:29](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L29) [GitHub L29](https://github.com/g-cqd/al/blob/main/stdlib/gpu/device.al#L29)

```al
pub fun read_u32(self, at index: usize) -> u32
```

Reads a 32-bit unsigned integer from element index `index` in shared Unified Memory.

### [MetalBuffer.write_f32](https://g-cqd.github.io/al/fr/api/al-std-gpu-device#metalbuffer-write-f32)

method FormalSAT VERIFIED

[gpu/device.al:34](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L34) [GitHub L34](https://github.com/g-cqd/al/blob/main/stdlib/gpu/device.al#L34)

```al
pub fun write_f32(self, at index: usize, _ value: f32)
```

Writes an IEEE-754 `f32` at element index `index` in shared Unified Memory.

### [MetalBuffer.read_f32](https://g-cqd.github.io/al/fr/api/al-std-gpu-device#metalbuffer-read-f32)

method FormalSAT VERIFIED

[gpu/device.al:39](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L39) [GitHub L39](https://github.com/g-cqd/al/blob/main/stdlib/gpu/device.al#L39)

```al
pub fun read_f32(self, at index: usize) -> f32
```

Reads an IEEE-754 `f32` from element index `index` in shared Unified Memory.

### [MetalBuffer.release](https://g-cqd.github.io/al/fr/api/al-std-gpu-device#metalbuffer-release)

method FormalSAT VERIFIED

[gpu/device.al:44](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L44) [GitHub L44](https://github.com/g-cqd/al/blob/main/stdlib/gpu/device.al#L44)

```al
pub fun release(move self)
```

Consumes this linear buffer handle and releases the underlying Objective-C `MTLBuffer`.

## [MetalPipeline](https://g-cqd.github.io/al/fr/api/al-std-gpu-device#metalpipeline)

linear struct

[gpu/device.al:52](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L52) [GitHub L52](https://github.com/g-cqd/al/blob/main/stdlib/gpu/device.al#L52)

```al
pub linear struct MetalPipeline
```

Linear compiled Apple Silicon Metal compute pipeline (`MTLComputePipelineState`).

Fields

`let handle: u64`

Methods

### [MetalPipeline.release](https://g-cqd.github.io/al/fr/api/al-std-gpu-device#metalpipeline-release)

method FormalSAT VERIFIED

[gpu/device.al:56](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L56) [GitHub L56](https://github.com/g-cqd/al/blob/main/stdlib/gpu/device.al#L56)

```al
pub fun release(move self)
```

Consumes this linear pipeline handle and releases the underlying `MTLComputePipelineState`.

## [MetalEncoder](https://g-cqd.github.io/al/fr/api/al-std-gpu-device#metalencoder)

struct

[gpu/device.al:64](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L64) [GitHub L64](https://github.com/g-cqd/al/blob/main/stdlib/gpu/device.al#L64)

```al
pub struct MetalEncoder
```

Active Metal compute command encoder (`MTLCommandBuffer` + `MTLComputeCommandEncoder`).

Fields

`let cmd: u64`

`let enc: u64`

Methods

### [MetalEncoder.set_pipeline](https://g-cqd.github.io/al/fr/api/al-std-gpu-device#metalencoder-set-pipeline)

method FormalSAT VERIFIED

[gpu/device.al:69](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L69) [GitHub L69](https://github.com/g-cqd/al/blob/main/stdlib/gpu/device.al#L69)

```al
pub fun set_pipeline(self, _ pipeline: MetalPipeline)
```

Selects the compiled compute pipeline for subsequent dispatches.

### [MetalEncoder.bind_buffer](https://g-cqd.github.io/al/fr/api/al-std-gpu-device#metalencoder-bind-buffer)

method FormalSAT VERIFIED

[gpu/device.al:74](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L74) [GitHub L74](https://github.com/g-cqd/al/blob/main/stdlib/gpu/device.al#L74)

```al
pub fun bind_buffer(self, _ buffer: MetalBuffer, at index: u64)
```

Binds a [`MetalBuffer`](#metalbuffer) at buffer slot `index` with zero offset.

### [MetalEncoder.bind_u32](https://g-cqd.github.io/al/fr/api/al-std-gpu-device#metalencoder-bind-u32)

method FormalSAT VERIFIED

[gpu/device.al:79](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L79) [GitHub L79](https://github.com/g-cqd/al/blob/main/stdlib/gpu/device.al#L79)

```al
pub fun bind_u32(self, _ value: u32, at index: u64)
```

Binds a constant 32-bit unsigned integer uniform at buffer slot `index`.

### [MetalEncoder.dispatch_1d](https://g-cqd.github.io/al/fr/api/al-std-gpu-device#metalencoder-dispatch-1d)

method FormalSAT VERIFIED

[gpu/device.al:84](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L84) [GitHub L84](https://github.com/g-cqd/al/blob/main/stdlib/gpu/device.al#L84)

```al
pub fun dispatch_1d(self, groups: u32, threads: u32)
```

Dispatches a 1D compute grid (`groups` threadgroups × `threads` threads per group).

### [MetalEncoder.dispatch_2d](https://g-cqd.github.io/al/fr/api/al-std-gpu-device#metalencoder-dispatch-2d)

method FormalSAT VERIFIED

[gpu/device.al:89](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L89) [GitHub L89](https://github.com/g-cqd/al/blob/main/stdlib/gpu/device.al#L89)

```al
pub fun dispatch_2d(self, gx: u32, gy: u32, tx: u32, ty: u32)
```

Dispatches a 2D tiled compute grid (`gx × gy` threadgroups × `tx × ty` threads per tile).

### [MetalEncoder.commit_and_wait](https://g-cqd.github.io/al/fr/api/al-std-gpu-device#metalencoder-commit-and-wait)

method FormalSAT VERIFIED

[gpu/device.al:94](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L94) [GitHub L94](https://github.com/g-cqd/al/blob/main/stdlib/gpu/device.al#L94)

```al
pub fun commit_and_wait(self)
```

Ends encoding, commits the command buffer to the GPU, and waits synchronously for completion.

## [MetalQueue](https://g-cqd.github.io/al/fr/api/al-std-gpu-device#metalqueue)

linear struct

[gpu/device.al:102](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L102) [GitHub L102](https://github.com/g-cqd/al/blob/main/stdlib/gpu/device.al#L102)

```al
pub linear struct MetalQueue
```

Linear Metal GPU command submission queue (`MTLCommandQueue`).

Fields

`let handle: u64`

Methods

### [MetalQueue.begin_compute](https://g-cqd.github.io/al/fr/api/al-std-gpu-device#metalqueue-begin-compute)

method FormalSAT VERIFIED

[gpu/device.al:106](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L106) [GitHub L106](https://github.com/g-cqd/al/blob/main/stdlib/gpu/device.al#L106)

```al
pub fun begin_compute(self) -> MetalEncoder
```

Allocates a command buffer and opens a compute command encoder on this queue.

### [MetalQueue.release](https://g-cqd.github.io/al/fr/api/al-std-gpu-device#metalqueue-release)

method FormalSAT VERIFIED

[gpu/device.al:113](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L113) [GitHub L113](https://github.com/g-cqd/al/blob/main/stdlib/gpu/device.al#L113)

```al
pub fun release(move self)
```

Consumes this linear queue handle and releases the underlying `MTLCommandQueue`.

## [MetalDevice](https://g-cqd.github.io/al/fr/api/al-std-gpu-device#metaldevice)

struct

[gpu/device.al:121](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L121) [GitHub L121](https://github.com/g-cqd/al/blob/main/stdlib/gpu/device.al#L121)

```al
pub struct MetalDevice
```

Handle to the system default Apple Silicon Metal GPU (`MTLDevice`).

Fields

`let handle: u64`

Methods

### [MetalDevice.system_default](https://g-cqd.github.io/al/fr/api/al-std-gpu-device#metaldevice-system-default)

method FormalSAT VERIFIED

[gpu/device.al:125](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L125) [GitHub L125](https://github.com/g-cqd/al/blob/main/stdlib/gpu/device.al#L125)

```al
pub fun system_default() throws(MetalError) -> MetalDevice
```

Acquires the system default Metal GPU device, throwing `MetalError.no_device` if unavailable.

### [MetalDevice.new_queue](https://g-cqd.github.io/al/fr/api/al-std-gpu-device#metaldevice-new-queue)

method FormalSAT VERIFIED

[gpu/device.al:132](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L132) [GitHub L132](https://github.com/g-cqd/al/blob/main/stdlib/gpu/device.al#L132)

```al
pub fun new_queue(self) throws(MetalError) -> MetalQueue
```

Creates a new linear [`MetalQueue`](#metalqueue) on this device, throwing `MetalError.queue_creation_failed` on failure.

### [MetalDevice.compile_pipeline](https://g-cqd.github.io/al/fr/api/al-std-gpu-device#metaldevice-compile-pipeline)

method FormalSAT VERIFIED

[gpu/device.al:148](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L148) [GitHub L148](https://github.com/g-cqd/al/blob/main/stdlib/gpu/device.al#L148)

```al
pub fun compile_pipeline(self, source: Str, entry: Str) throws(MetalError) -> MetalPipeline
```

Compiles a Metal Shading Language (MSL) compute kernel into a linear [`MetalPipeline`](#metalpipeline).

Release the returned pipeline with `defer { pipe.release() }` so `AlCheck` proves
zero GPU pipeline leaks on both normal return and `throw` paths.

**Returns:** Linear [`MetalPipeline`](#metalpipeline) ready to bind on a [`MetalEncoder`](#metalencoder).

**Throws:**

- [`MetalError`](#metalerror) — `shader_compile_failed`, `function_not_found`, or `pipeline_creation_failed`.

**See also:** [`MetalEncoder`](#metalencoder), [`MetalBuffer`](#metalbuffer)

| Parameter | Description |
| --- | --- |
| `source` |

Metal Shading Language source code containing the `kernel` function.

 |
| `entry` |

Name of the `kernel` entry point inside `source`.

 |

### [MetalDevice.new_shared_buffer](https://g-cqd.github.io/al/fr/api/al-std-gpu-device#metaldevice-new-shared-buffer)

method FormalSAT VERIFIED

[gpu/device.al:165](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L165) [GitHub L165](https://github.com/g-cqd/al/blob/main/stdlib/gpu/device.al#L165)

```al
pub fun new_shared_buffer(self, bytes: usize) throws(MetalError) -> MetalBuffer
```

Allocates a linear `storageModeShared` zero-copy Unified Memory [`MetalBuffer`](#metalbuffer) of `bytes` bytes.

[Previous Module al.std.simd](https://g-cqd.github.io/al/fr/api/al-std-simd) [Next Module al.std.gpu.kernels](https://g-cqd.github.io/al/fr/api/al-std-gpu-kernels)

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

Sur cette page

1. [MetalError](https://g-cqd.github.io/al/fr/api/al-std-gpu-device#metalerror)
2. [MetalBuffer](https://g-cqd.github.io/al/fr/api/al-std-gpu-device#metalbuffer)
3. [MetalBuffer.write_u32](https://g-cqd.github.io/al/fr/api/al-std-gpu-device#metalbuffer-write-u32)
4. [MetalBuffer.read_u32](https://g-cqd.github.io/al/fr/api/al-std-gpu-device#metalbuffer-read-u32)
5. [MetalBuffer.write_f32](https://g-cqd.github.io/al/fr/api/al-std-gpu-device#metalbuffer-write-f32)
6. [MetalBuffer.read_f32](https://g-cqd.github.io/al/fr/api/al-std-gpu-device#metalbuffer-read-f32)
7. [MetalBuffer.release](https://g-cqd.github.io/al/fr/api/al-std-gpu-device#metalbuffer-release)
8. [MetalPipeline](https://g-cqd.github.io/al/fr/api/al-std-gpu-device#metalpipeline)
9. [MetalPipeline.release](https://g-cqd.github.io/al/fr/api/al-std-gpu-device#metalpipeline-release)
10. [MetalEncoder](https://g-cqd.github.io/al/fr/api/al-std-gpu-device#metalencoder)
11. [MetalEncoder.set_pipeline](https://g-cqd.github.io/al/fr/api/al-std-gpu-device#metalencoder-set-pipeline)
12. [MetalEncoder.bind_buffer](https://g-cqd.github.io/al/fr/api/al-std-gpu-device#metalencoder-bind-buffer)
13. [MetalEncoder.bind_u32](https://g-cqd.github.io/al/fr/api/al-std-gpu-device#metalencoder-bind-u32)
14. [MetalEncoder.dispatch_1d](https://g-cqd.github.io/al/fr/api/al-std-gpu-device#metalencoder-dispatch-1d)
15. [MetalEncoder.dispatch_2d](https://g-cqd.github.io/al/fr/api/al-std-gpu-device#metalencoder-dispatch-2d)
16. [MetalEncoder.commit_and_wait](https://g-cqd.github.io/al/fr/api/al-std-gpu-device#metalencoder-commit-and-wait)
17. [MetalQueue](https://g-cqd.github.io/al/fr/api/al-std-gpu-device#metalqueue)
18. [MetalQueue.begin_compute](https://g-cqd.github.io/al/fr/api/al-std-gpu-device#metalqueue-begin-compute)
19. [MetalQueue.release](https://g-cqd.github.io/al/fr/api/al-std-gpu-device#metalqueue-release)
20. [MetalDevice](https://g-cqd.github.io/al/fr/api/al-std-gpu-device#metaldevice)
21. [MetalDevice.system_default](https://g-cqd.github.io/al/fr/api/al-std-gpu-device#metaldevice-system-default)
22. [MetalDevice.new_queue](https://g-cqd.github.io/al/fr/api/al-std-gpu-device#metaldevice-new-queue)
23. [MetalDevice.compile_pipeline](https://g-cqd.github.io/al/fr/api/al-std-gpu-device#metaldevice-compile-pipeline)
24. [MetalDevice.new_shared_buffer](https://g-cqd.github.io/al/fr/api/al-std-gpu-device#metaldevice-new-shared-buffer)
