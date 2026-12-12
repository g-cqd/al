# gpu/kernels.al · Source · al

> Syntax-highlighted source code for al.std.gpu.kernels (gpu/kernels.al) with line anchors and clickable API links.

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

1. [Accueil](https://g-cqd.github.io/al/fr/)
2. [API](https://g-cqd.github.io/al/fr/api)
3. gpu/kernels.al

SOURCE · al.std.gpu.kernels

## gpu/kernels.al

Reference scalar kernel specifications ([`GpuKernels`](/fr/api/al-std-gpu-kernels/gpukernels)) verified by `FormalSAT` for GPU parity testing.

[← Back to al.std.gpu.kernels API](https://g-cqd.github.io/al/fr/api/al-std-gpu-kernels) [View gpu/kernels.al on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/gpu/kernels.al)

Jump to definition

[GpuKernels :5](https://g-cqd.github.io/al/fr/api/source/gpu-kernels-al#L5)

1.

/// Reference scalar kernel specifications (`GpuKernels`) verified by `FormalSAT` for GPU parity testing.

2.

mod al.std.gpu.kernels

3.
4.

/// Scalar reference specifications for Apple Silicon Metal compute kernels.

5.

pub struct GpuKernels {

6.

    /// Elementwise `u32` vector addition (`out[i] = a[i] +% b[i]`).

7.

    target(scalar)

8.

    pub fun vec_add_u32(_ a: Span<u32>, _ b: Span<u32>, mut out: Span<u32>)

9.

    spec {

10.

        requires a.len == b.len

11.

        requires out.len == a.len

12.

    } {

13.

        for i in 0..a.len {

14.

            out[i] = a[i] +% b[i]

15.

        }

16.

    }

17.
18.

    /// Fused multiply-add (`out[i] = a[i] *% scale +% b[i]`).

19.

    target(scalar)

20.

    pub fun fma_u32(_ a: Span<u32>, _ b: Span<u32>, scale: u32, mut out: Span<u32>)

21.

    spec {

22.

        requires a.len == b.len

23.

        requires out.len == a.len

24.

    } {

25.

        for i in 0..a.len {

26.

            out[i] = (a[i] *% scale) +% b[i]

27.

        }

28.

    }

29.

}

30.

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette
