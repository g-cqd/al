# al.std.gpu.kernels · API · al

> API documentation for al.std.gpu.kernels (3 symbols) in gpu/kernels.al.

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
2. [GpuKernels.vec_add_u32](https://g-cqd.github.io/al/fr/api/al-std-gpu-kernels#gpukernels-vec_add_u32)
3. [GpuKernels.fma_u32](https://g-cqd.github.io/al/fr/api/al-std-gpu-kernels#gpukernels-fma_u32)

1. [Accueil](https://g-cqd.github.io/al/fr/)
2. [API](https://g-cqd.github.io/al/fr/api)
3. al.std.gpu.kernels

GPU · safe · 3 SYMBOLS

## al.std.gpu.kernels

Source: [`gpu/kernels.al`](https://g-cqd.github.io/al/fr/api/source/gpu-kernels-al) · [View gpu/kernels.al on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/gpu/kernels.al)

## GpuKernels {#gpukernels}

`struct`

```al
public struct GpuKernels
```

**Definition:** [`gpu/kernels.al:4`](/fr/api/source/gpu-kernels-al#L4) · [GitHub `L4`](https://github.com/g-cqd/al/blob/main/stdlib/gpu/kernels.al#L4)

Scalar reference specifications for Apple Silicon Metal compute kernels.

---

### GpuKernels.vec_add_u32 {#gpukernels-vec_add_u32}

`method` · `2 requires` · **☑ FormalSAT PROVEN (3)**

```al
fun GpuKernels.vec_add_u32(a: named(name: "Span", args: [AlParse.TypeExpr.named(name: "u32", args: [])]), b: named(name: "Span", args: [AlParse.TypeExpr.named(name: "u32", args: [])]), mut out: named(name: "Span", args: [AlParse.TypeExpr.named(name: "u32", args: [])]))
```

**Definition:** [`gpu/kernels.al:7`](/fr/api/source/gpu-kernels-al#L7) · [GitHub `L7`](https://github.com/g-cqd/al/blob/main/stdlib/gpu/kernels.al#L7)

---

### GpuKernels.fma_u32 {#gpukernels-fma_u32}

`method` · `2 requires` · **☑ FormalSAT PROVEN (3)**

```al
fun GpuKernels.fma_u32(a: named(name: "Span", args: [AlParse.TypeExpr.named(name: "u32", args: [])]), b: named(name: "Span", args: [AlParse.TypeExpr.named(name: "u32", args: [])]), scale: named(name: "u32", args: []), mut out: named(name: "Span", args: [AlParse.TypeExpr.named(name: "u32", args: [])]))
```

**Definition:** [`gpu/kernels.al:19`](/fr/api/source/gpu-kernels-al#L19) · [GitHub `L19`](https://github.com/g-cqd/al/blob/main/stdlib/gpu/kernels.al#L19)

---

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

Sur cette page

1. [GpuKernels](https://g-cqd.github.io/al/fr/api/al-std-gpu-kernels#gpukernels)
2. [GpuKernels.vec_add_u32](https://g-cqd.github.io/al/fr/api/al-std-gpu-kernels#gpukernels-vec_add_u32)
3. [GpuKernels.fma_u32](https://g-cqd.github.io/al/fr/api/al-std-gpu-kernels#gpukernels-fma_u32)
