# al.std.gpu.kernels · API · al

> Reference scalar kernel specifications (GpuKernels) verified by FormalSAT for GPU parity testing. (3 symbols in gpu/kernels.al).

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

1. [GpuKernels](https://g-cqd.github.io/al/fr/api/al-std-gpu-kernels#gpukernels)
2. [GpuKernels.vec_add_u32](https://g-cqd.github.io/al/fr/api/al-std-gpu-kernels#gpukernels-vec-add-u32)
3. [GpuKernels.fma_u32](https://g-cqd.github.io/al/fr/api/al-std-gpu-kernels#gpukernels-fma-u32)

1. [Accueil](https://g-cqd.github.io/al/fr/)
2. [API](https://g-cqd.github.io/al/fr/api)
3. al.std.gpu.kernels

GPU · safe · 3 SYMBOLS · 2 VERIFIED

## al.std.gpu.kernels

Reference scalar kernel specifications ([`GpuKernels`](#gpukernels)) verified by `FormalSAT` for GPU parity testing.

Source [gpu/kernels.al](https://g-cqd.github.io/al/fr/api/source/gpu-kernels-al) [View on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/gpu/kernels.al)

Topics

Structures

[GpuKernels](https://g-cqd.github.io/al/fr/api/al-std-gpu-kernels#gpukernels)

Scalar reference specifications for Apple Silicon Metal compute kernels.

## [GpuKernels](https://g-cqd.github.io/al/fr/api/al-std-gpu-kernels#gpukernels)

struct

[gpu/kernels.al:5](https://g-cqd.github.io/al/fr/api/source/gpu-kernels-al#L5) [GitHub L5](https://github.com/g-cqd/al/blob/main/stdlib/gpu/kernels.al#L5)

```al
pub struct GpuKernels
```

Scalar reference specifications for Apple Silicon Metal compute kernels.

Methods

### [GpuKernels.vec_add_u32](https://g-cqd.github.io/al/fr/api/al-std-gpu-kernels#gpukernels-vec-add-u32)

method 2 requires FormalSAT PROVEN (3)

[gpu/kernels.al:8](https://g-cqd.github.io/al/fr/api/source/gpu-kernels-al#L8) [GitHub L8](https://github.com/g-cqd/al/blob/main/stdlib/gpu/kernels.al#L8)

```al
pub fun vec_add_u32(_ a: Span<u32>, _ b: Span<u32>, mut out: Span<u32>)
```

Elementwise `u32` vector addition (`out[i] = a[i] +% b[i]`).

### [GpuKernels.fma_u32](https://g-cqd.github.io/al/fr/api/al-std-gpu-kernels#gpukernels-fma-u32)

method 2 requires FormalSAT PROVEN (3)

[gpu/kernels.al:20](https://g-cqd.github.io/al/fr/api/source/gpu-kernels-al#L20) [GitHub L20](https://github.com/g-cqd/al/blob/main/stdlib/gpu/kernels.al#L20)

```al
pub fun fma_u32(_ a: Span<u32>, _ b: Span<u32>, scale: u32, mut out: Span<u32>)
```

Fused multiply-add (`out[i] = a[i] *% scale +% b[i]`).

[Previous Module al.std.gpu.device](https://g-cqd.github.io/al/fr/api/al-std-gpu-device) [Next Module al.std.gpu.metal](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal)

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

Sur cette page

1. [GpuKernels](https://g-cqd.github.io/al/fr/api/al-std-gpu-kernels#gpukernels)
2. [GpuKernels.vec_add_u32](https://g-cqd.github.io/al/fr/api/al-std-gpu-kernels#gpukernels-vec-add-u32)
3. [GpuKernels.fma_u32](https://g-cqd.github.io/al/fr/api/al-std-gpu-kernels#gpukernels-fma-u32)
