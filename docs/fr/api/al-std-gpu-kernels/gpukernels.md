# GpuKernels · al.std.gpu.kernels · al

> Scalar reference specifications for Apple Silicon Metal compute kernels. — struct in al.std.gpu.kernels.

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

1. [vec_add_u32](https://g-cqd.github.io/al/fr/api/al-std-gpu-kernels/gpukernels#vec-add-u32)
2. [fma_u32](https://g-cqd.github.io/al/fr/api/al-std-gpu-kernels/gpukernels#fma-u32)

[API](https://g-cqd.github.io/al/fr/api) / [al.std.gpu.kernels](https://g-cqd.github.io/al/fr/api/al-std-gpu-kernels) / GpuKernels

STRUCT · al.std.gpu.kernels

## GpuKernels

[gpu/kernels.al:5](https://g-cqd.github.io/al/fr/api/source/gpu-kernels-al#L5) [View on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/gpu/kernels.al#L5)

```al
pub struct GpuKernels
```

Scalar reference specifications for Apple Silicon Metal compute kernels.

Methods (2)

[vec_add_u32](https://g-cqd.github.io/al/fr/api/al-std-gpu-kernels/gpukernels#vec-add-u32)

Elementwise `u32` vector addition (`out\[i\] = a\[i\] +% b\[i\]`).

[fma_u32](https://g-cqd.github.io/al/fr/api/al-std-gpu-kernels/gpukernels#fma-u32)

Fused multiply-add (`out\[i\] = a\[i\] \*% scale +% b\[i\]`).

## [vec_add_u32](https://g-cqd.github.io/al/fr/api/al-std-gpu-kernels/gpukernels#vec-add-u32)

2 requires FormalSAT PROVEN (3)

[L8](https://g-cqd.github.io/al/fr/api/source/gpu-kernels-al#L8) [GitHub L8](https://github.com/g-cqd/al/blob/main/stdlib/gpu/kernels.al#L8)

```al
pub fun vec_add_u32(_ a: Span<u32>, _ b: Span<u32>, mut out: Span<u32>)
```

Elementwise `u32` vector addition (`out[i] = a[i] +% b[i]`).

## [fma_u32](https://g-cqd.github.io/al/fr/api/al-std-gpu-kernels/gpukernels#fma-u32)

2 requires FormalSAT PROVEN (3)

[L20](https://g-cqd.github.io/al/fr/api/source/gpu-kernels-al#L20) [GitHub L20](https://github.com/g-cqd/al/blob/main/stdlib/gpu/kernels.al#L20)

```al
pub fun fma_u32(_ a: Span<u32>, _ b: Span<u32>, scale: u32, mut out: Span<u32>)
```

Fused multiply-add (`out[i] = a[i] *% scale +% b[i]`).

[Back to Module al.std.gpu.kernels](https://g-cqd.github.io/al/fr/api/al-std-gpu-kernels)

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

Sur cette page

1. [vec_add_u32](https://g-cqd.github.io/al/fr/api/al-std-gpu-kernels/gpukernels#vec-add-u32)
2. [fma_u32](https://g-cqd.github.io/al/fr/api/al-std-gpu-kernels/gpukernels#fma-u32)
