# MetalPipeline · al.std.gpu.device · al

> Linear compiled Apple Silicon Metal compute pipeline (MTLComputePipelineState). — linear struct in al.std.gpu.device.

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

1. [release](https://g-cqd.github.io/al/fr/api/al-std-gpu-device/metalpipeline#release)

[API](https://g-cqd.github.io/al/fr/api) / [al.std.gpu.device](https://g-cqd.github.io/al/fr/api/al-std-gpu-device) / MetalPipeline

LINEAR STRUCT · al.std.gpu.device

## MetalPipeline

[gpu/device.al:52](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L52) [View on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/gpu/device.al#L52)

```al
pub linear struct MetalPipeline
```

Linear compiled Apple Silicon Metal compute pipeline (`MTLComputePipelineState`).

Fields

`let handle: u64`

Methods (1)

[release](https://g-cqd.github.io/al/fr/api/al-std-gpu-device/metalpipeline#release)

Consumes this linear pipeline handle and releases the underlying `MTLComputePipelineState`.

## [release](https://g-cqd.github.io/al/fr/api/al-std-gpu-device/metalpipeline#release)

 FormalSAT VERIFIED

[L56](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L56) [GitHub L56](https://github.com/g-cqd/al/blob/main/stdlib/gpu/device.al#L56)

```al
pub fun release(move self)
```

Consumes this linear pipeline handle and releases the underlying `MTLComputePipelineState`.

[Previous in al.std.gpu.device MetalBuffer](https://g-cqd.github.io/al/fr/api/al-std-gpu-device/metalbuffer) [Next in al.std.gpu.device MetalEncoder](https://g-cqd.github.io/al/fr/api/al-std-gpu-device/metalencoder)

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

Sur cette page

1. [release](https://g-cqd.github.io/al/fr/api/al-std-gpu-device/metalpipeline#release)
