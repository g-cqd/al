# MetalQueue · al.std.gpu.device · al

> Linear Metal GPU command submission queue (MTLCommandQueue). — linear struct in al.std.gpu.device.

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

1. [begin_compute](https://g-cqd.github.io/al/fr/api/al-std-gpu-device/metalqueue#begin-compute)
2. [release](https://g-cqd.github.io/al/fr/api/al-std-gpu-device/metalqueue#release)

[API](https://g-cqd.github.io/al/fr/api) / [al.std.gpu.device](https://g-cqd.github.io/al/fr/api/al-std-gpu-device) / MetalQueue

LINEAR STRUCT · al.std.gpu.device

## MetalQueue

[gpu/device.al:102](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L102) [View on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/gpu/device.al#L102)

```al
pub linear struct MetalQueue
```

Linear Metal GPU command submission queue (`MTLCommandQueue`).

Fields

`let handle: u64`

Methods (2)

[begin_compute](https://g-cqd.github.io/al/fr/api/al-std-gpu-device/metalqueue#begin-compute)

Allocates a command buffer and opens a compute command encoder on this queue.

[release](https://g-cqd.github.io/al/fr/api/al-std-gpu-device/metalqueue#release)

Consumes this linear queue handle and releases the underlying `MTLCommandQueue`.

## [begin_compute](https://g-cqd.github.io/al/fr/api/al-std-gpu-device/metalqueue#begin-compute)

 FormalSAT VERIFIED

[L106](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L106) [GitHub L106](https://github.com/g-cqd/al/blob/main/stdlib/gpu/device.al#L106)

```al
pub fun begin_compute(self) -> MetalEncoder
```

Allocates a command buffer and opens a compute command encoder on this queue.

## [release](https://g-cqd.github.io/al/fr/api/al-std-gpu-device/metalqueue#release)

 FormalSAT VERIFIED

[L113](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L113) [GitHub L113](https://github.com/g-cqd/al/blob/main/stdlib/gpu/device.al#L113)

```al
pub fun release(move self)
```

Consumes this linear queue handle and releases the underlying `MTLCommandQueue`.

[Previous in al.std.gpu.device MetalEncoder](https://g-cqd.github.io/al/fr/api/al-std-gpu-device/metalencoder) [Next in al.std.gpu.device MetalDevice](https://g-cqd.github.io/al/fr/api/al-std-gpu-device/metaldevice)

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

Sur cette page

1. [begin_compute](https://g-cqd.github.io/al/fr/api/al-std-gpu-device/metalqueue#begin-compute)
2. [release](https://g-cqd.github.io/al/fr/api/al-std-gpu-device/metalqueue#release)
