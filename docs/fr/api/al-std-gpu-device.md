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

1. [Structures](https://g-cqd.github.io/al/fr/api/al-std-gpu-device#structures)
2. [Enumerations](https://g-cqd.github.io/al/fr/api/al-std-gpu-device#enumerations)

1. [Accueil](https://g-cqd.github.io/al/fr/)
2. [API](https://g-cqd.github.io/al/fr/api)
3. al.std.gpu.device

GPU · safe · 6 TYPES · 24 SYMBOLS

## al.std.gpu.device

Typed linear Apple Silicon Metal GPU primitives ([`MetalDevice`](/fr/api/al-std-gpu-device/metaldevice), [`MetalQueue`](/fr/api/al-std-gpu-device/metalqueue), [`MetalPipeline`](/fr/api/al-std-gpu-device/metalpipeline), [`MetalBuffer`](/fr/api/al-std-gpu-device/metalbuffer), [`MetalEncoder`](/fr/api/al-std-gpu-device/metalencoder)) with `throws(MetalError)`.

Source [gpu/device.al](https://g-cqd.github.io/al/fr/api/source/gpu-device-al) [View on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/gpu/device.al)

## Structures

[MetalBufferlinear struct 5](https://g-cqd.github.io/al/fr/api/al-std-gpu-device/metalbuffer)

Linear zero-copy Apple Silicon Unified Memory buffer (`MTLBuffer`, `storageModeShared`).

[MetalPipelinelinear struct 1](https://g-cqd.github.io/al/fr/api/al-std-gpu-device/metalpipeline)

Linear compiled Apple Silicon Metal compute pipeline (`MTLComputePipelineState`).

[MetalEncoderstruct 6](https://g-cqd.github.io/al/fr/api/al-std-gpu-device/metalencoder)

Active Metal compute command encoder (`MTLCommandBuffer` + `MTLComputeCommandEncoder`).

[MetalQueuelinear struct 2](https://g-cqd.github.io/al/fr/api/al-std-gpu-device/metalqueue)

Linear Metal GPU command submission queue (`MTLCommandQueue`).

[MetalDevicestruct 4](https://g-cqd.github.io/al/fr/api/al-std-gpu-device/metaldevice)

Handle to the system default Apple Silicon Metal GPU (`MTLDevice`).

## Enumerations

[MetalErrorenum](https://g-cqd.github.io/al/fr/api/al-std-gpu-device/metalerror)

Typed error domain for Apple Silicon Metal GPU device, pipeline, and buffer operations.

[Previous Module al.std.simd](https://g-cqd.github.io/al/fr/api/al-std-simd) [Next Module al.std.gpu.kernels](https://g-cqd.github.io/al/fr/api/al-std-gpu-kernels)

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

Sur cette page

1. [Structures](https://g-cqd.github.io/al/fr/api/al-std-gpu-device#structures)
2. [Enumerations](https://g-cqd.github.io/al/fr/api/al-std-gpu-device#enumerations)
