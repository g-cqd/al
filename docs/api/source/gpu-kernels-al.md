# gpu/kernels.al · Source · al

> Syntax-highlighted source code for al.std.gpu.kernels (gpu/kernels.al) with line anchors and clickable API links.

[Back](https://g-cqd.github.io/al/api)

[Guides](https://g-cqd.github.io/al/guides) [API](https://g-cqd.github.io/al/api) [Architecture](https://g-cqd.github.io/al/architecture) [GitHub](https://github.com/g-cqd/al)

Guides

- [All Guides](https://g-cqd.github.io/al/guides)
- [First Steps](https://g-cqd.github.io/al/guides/01-getting-started)
- [Data: Structs & Enums](https://g-cqd.github.io/al/guides/02-structs-and-enums)
- [Collections & Errors](https://g-cqd.github.io/al/guides/03-errors-and-collections)
- [Memory Without Headaches](https://g-cqd.github.io/al/guides/04-memory-model)
- [Protocols & Functional Style](https://g-cqd.github.io/al/guides/05-protocols-and-fp)
- [KeyPaths, Builders & Metaprogramming](https://g-cqd.github.io/al/guides/06-metaprogramming-and-dsls)
- [Contracts, Proofs & Reflection](https://g-cqd.github.io/al/guides/07-verification-and-reflection)
- [SIMD, Constant-Time & WebAssembly](https://g-cqd.github.io/al/guides/08-simd-and-wasm)
- [Actors & Native Hot Reload](https://g-cqd.github.io/al/guides/09-actors-and-hot-reload)
- [Backends, Linking & Packages](https://g-cqd.github.io/al/guides/10-backends-linking-packages)
- [Syntax Highlighting & Tooling](https://g-cqd.github.io/al/guides/11-syntax-highlighting)
- [Concurrency, Sync, Native FFI & Testing](https://g-cqd.github.io/al/guides/12-concurrency-sync-and-testing)
- [Documentation Format & API Site Generation](https://g-cqd.github.io/al/guides/13-documentation-format)

Reference

- [Standard Library API](https://g-cqd.github.io/al/api)
- [Architecture](https://g-cqd.github.io/al/architecture)

Navigation

Guides

- [All Guides](https://g-cqd.github.io/al/guides)
- [First Steps](https://g-cqd.github.io/al/guides/01-getting-started)
- [Data: Structs & Enums](https://g-cqd.github.io/al/guides/02-structs-and-enums)
- [Collections & Errors](https://g-cqd.github.io/al/guides/03-errors-and-collections)
- [Memory Without Headaches](https://g-cqd.github.io/al/guides/04-memory-model)
- [Protocols & Functional Style](https://g-cqd.github.io/al/guides/05-protocols-and-fp)
- [KeyPaths, Builders & Metaprogramming](https://g-cqd.github.io/al/guides/06-metaprogramming-and-dsls)
- [Contracts, Proofs & Reflection](https://g-cqd.github.io/al/guides/07-verification-and-reflection)
- [SIMD, Constant-Time & WebAssembly](https://g-cqd.github.io/al/guides/08-simd-and-wasm)
- [Actors & Native Hot Reload](https://g-cqd.github.io/al/guides/09-actors-and-hot-reload)
- [Backends, Linking & Packages](https://g-cqd.github.io/al/guides/10-backends-linking-packages)
- [Syntax Highlighting & Tooling](https://g-cqd.github.io/al/guides/11-syntax-highlighting)
- [Concurrency, Sync, Native FFI & Testing](https://g-cqd.github.io/al/guides/12-concurrency-sync-and-testing)
- [Documentation Format & API Site Generation](https://g-cqd.github.io/al/guides/13-documentation-format)

Reference

- [Standard Library API](https://g-cqd.github.io/al/api)
- [Architecture](https://g-cqd.github.io/al/architecture)

1. [Home](https://g-cqd.github.io/al/)
2. [API](https://g-cqd.github.io/al/api)
3. gpu/kernels.al

SOURCE · al.std.gpu.kernels

## gpu/kernels.al

Reference scalar kernel specifications ([`GpuKernels`](/api/al-std-gpu-kernels#gpukernels)) verified by `FormalSAT` for GPU parity testing.

[← Back to al.std.gpu.kernels API](https://g-cqd.github.io/al/api/al-std-gpu-kernels) [View gpu/kernels.al on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/gpu/kernels.al)

Jump to definition

[GpuKernels :5](https://g-cqd.github.io/al/api/source/gpu-kernels-al#L5)

```al
/// Reference scalar kernel specifications (`GpuKernels`) verified by `FormalSAT` for GPU parity testing.
mod al.std.gpu.kernels

/// Scalar reference specifications for Apple Silicon Metal compute kernels.
pub struct GpuKernels {
    /// Elementwise `u32` vector addition (`out[i] = a[i] +% b[i]`).
    target(scalar)
    pub fun vec_add_u32(_ a: Span<u32>, _ b: Span<u32>, mut out: Span<u32>)
    spec {
        requires a.len == b.len
        requires out.len == a.len
    } {
        for i in 0..a.len {
            out[i] = a[i] +% b[i]
        }
    }

    /// Fused multiply-add (`out[i] = a[i] *% scale +% b[i]`).
    target(scalar)
    pub fun fma_u32(_ a: Span<u32>, _ b: Span<u32>, scale: u32, mut out: Span<u32>)
    spec {
        requires a.len == b.len
        requires out.len == a.len
    } {
        for i in 0..a.len {
            out[i] = (a[i] *% scale) +% b[i]
        }
    }
}

```

[al](https://g-cqd.github.io/al/) [Guides](https://g-cqd.github.io/al/guides) [API](https://g-cqd.github.io/al/api) [Architecture](https://g-cqd.github.io/al/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette
