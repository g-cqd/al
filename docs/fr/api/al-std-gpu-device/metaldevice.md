# MetalDevice · al.std.gpu.device · al

> Handle to the system default Apple Silicon Metal GPU (MTLDevice). — struct in al.std.gpu.device.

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

1. [system_default](https://g-cqd.github.io/al/fr/api/al-std-gpu-device/metaldevice#system-default)
2. [new_queue](https://g-cqd.github.io/al/fr/api/al-std-gpu-device/metaldevice#new-queue)
3. [compile_pipeline](https://g-cqd.github.io/al/fr/api/al-std-gpu-device/metaldevice#compile-pipeline)
4. [new_shared_buffer](https://g-cqd.github.io/al/fr/api/al-std-gpu-device/metaldevice#new-shared-buffer)

[API](https://g-cqd.github.io/al/fr/api) / [al.std.gpu.device](https://g-cqd.github.io/al/fr/api/al-std-gpu-device) / MetalDevice

STRUCT · al.std.gpu.device

## MetalDevice

[gpu/device.al:121](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L121) [View on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/gpu/device.al#L121)

```al
pub struct MetalDevice
```

Handle to the system default Apple Silicon Metal GPU (`MTLDevice`).

Fields

`let handle: u64`

Methods (4)

[system_default](https://g-cqd.github.io/al/fr/api/al-std-gpu-device/metaldevice#system-default)

Acquires the system default Metal GPU device, throwing `MetalError.no_device` if unavailable.

[new_queue](https://g-cqd.github.io/al/fr/api/al-std-gpu-device/metaldevice#new-queue)

Creates a new linear `MetalQueue` on this device, throwing `MetalError.queue_creation_failed` on failure.

[compile_pipeline](https://g-cqd.github.io/al/fr/api/al-std-gpu-device/metaldevice#compile-pipeline)

Compiles a Metal Shading Language (MSL) compute kernel into a linear `MetalPipeline`.

[new_shared_buffer](https://g-cqd.github.io/al/fr/api/al-std-gpu-device/metaldevice#new-shared-buffer)

Allocates a linear `storageModeShared` zero-copy Unified Memory `MetalBuffer` of `bytes` bytes.

## [system_default](https://g-cqd.github.io/al/fr/api/al-std-gpu-device/metaldevice#system-default)

 FormalSAT VERIFIED

[L125](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L125) [GitHub L125](https://github.com/g-cqd/al/blob/main/stdlib/gpu/device.al#L125)

```al
pub fun system_default() throws(MetalError) -> MetalDevice
```

Acquires the system default Metal GPU device, throwing `MetalError.no_device` if unavailable.

## [new_queue](https://g-cqd.github.io/al/fr/api/al-std-gpu-device/metaldevice#new-queue)

 FormalSAT VERIFIED

[L132](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L132) [GitHub L132](https://github.com/g-cqd/al/blob/main/stdlib/gpu/device.al#L132)

```al
pub fun new_queue(self) throws(MetalError) -> MetalQueue
```

Creates a new linear [`MetalQueue`](/fr/api/al-std-gpu-device/metalqueue) on this device, throwing `MetalError.queue_creation_failed` on failure.

## [compile_pipeline](https://g-cqd.github.io/al/fr/api/al-std-gpu-device/metaldevice#compile-pipeline)

 FormalSAT VERIFIED

[L148](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L148) [GitHub L148](https://github.com/g-cqd/al/blob/main/stdlib/gpu/device.al#L148)

```al
pub fun compile_pipeline(self, source: Str, entry: Str) throws(MetalError) -> MetalPipeline
```

Compiles a Metal Shading Language (MSL) compute kernel into a linear [`MetalPipeline`](/fr/api/al-std-gpu-device/metalpipeline).

Release the returned pipeline with `defer { pipe.release() }` so `AlCheck` proves
zero GPU pipeline leaks on both normal return and `throw` paths.

**Returns:** Linear [`MetalPipeline`](/fr/api/al-std-gpu-device/metalpipeline) ready to bind on a [`MetalEncoder`](/fr/api/al-std-gpu-device/metalencoder).

**Throws:**

- [`MetalError`](/fr/api/al-std-gpu-device/metalerror) — `shader_compile_failed`, `function_not_found`, or `pipeline_creation_failed`.

**See also:** [`MetalEncoder`](/fr/api/al-std-gpu-device/metalencoder), [`MetalBuffer`](/fr/api/al-std-gpu-device/metalbuffer)

| Parameter | Description |
| --- | --- |
| `source` |

Metal Shading Language source code containing the `kernel` function.

 |
| `entry` |

Name of the `kernel` entry point inside `source`.

 |

## [new_shared_buffer](https://g-cqd.github.io/al/fr/api/al-std-gpu-device/metaldevice#new-shared-buffer)

 FormalSAT VERIFIED

[L165](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L165) [GitHub L165](https://github.com/g-cqd/al/blob/main/stdlib/gpu/device.al#L165)

```al
pub fun new_shared_buffer(self, bytes: usize) throws(MetalError) -> MetalBuffer
```

Allocates a linear `storageModeShared` zero-copy Unified Memory [`MetalBuffer`](/fr/api/al-std-gpu-device/metalbuffer) of `bytes` bytes.

[Previous in al.std.gpu.device MetalQueue](https://g-cqd.github.io/al/fr/api/al-std-gpu-device/metalqueue)

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

Sur cette page

1. [system_default](https://g-cqd.github.io/al/fr/api/al-std-gpu-device/metaldevice#system-default)
2. [new_queue](https://g-cqd.github.io/al/fr/api/al-std-gpu-device/metaldevice#new-queue)
3. [compile_pipeline](https://g-cqd.github.io/al/fr/api/al-std-gpu-device/metaldevice#compile-pipeline)
4. [new_shared_buffer](https://g-cqd.github.io/al/fr/api/al-std-gpu-device/metaldevice#new-shared-buffer)
