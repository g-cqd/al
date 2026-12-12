# CpuReferenceDevice · al.std.gpu.metal · al

> Deterministic headless CPU compute fallback (CpuReferenceDevice: ComputeDevice) for CI tests. — struct in al.std.gpu.metal.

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

1. [is_gpu](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal/cpureferencedevice#is-gpu)
2. [page_size](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal/cpureferencedevice#page-size)
3. [align_page](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal/cpureferencedevice#align-page)
4. [create](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal/cpureferencedevice#create)
5. [record_dispatch](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal/cpureferencedevice#record-dispatch)

[API](https://g-cqd.github.io/al/fr/api) / [al.std.gpu.metal](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal) / CpuReferenceDevice

STRUCT · al.std.gpu.metal

## CpuReferenceDevice

[gpu/metal.al:198](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L198) [View on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/gpu/metal.al#L198)

```al
pub struct CpuReferenceDevice: ComputeDevice
```

Deterministic headless CPU compute fallback (`CpuReferenceDevice: ComputeDevice`) for CI tests.

Fields

`var dispatches: u32`

Methods (5)

[is_gpu](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal/cpureferencedevice#is-gpu)

Returns `false` because `CpuReferenceDevice` executes deterministically on CPU without GPU hardware.

[page_size](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal/cpureferencedevice#page-size)

Returns the 128-byte Apple Silicon CPU cache-line alignment unit (`128`).

[align_page](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal/cpureferencedevice#align-page)

Rounds `bytes` up to a 128-byte Apple Silicon cache line.

[create](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal/cpureferencedevice#create)

Creates a fresh `CpuReferenceDevice` with `0` recorded dispatches.

[record_dispatch](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal/cpureferencedevice#record-dispatch)

Increments and returns the recorded dispatch counter for test assertions.

## [is_gpu](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal/cpureferencedevice#is-gpu)

 FormalSAT VERIFIED

[L202](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L202) [GitHub L202](https://github.com/g-cqd/al/blob/main/stdlib/gpu/metal.al#L202)

```al
pub fun is_gpu() -> bool
```

Returns `false` because `CpuReferenceDevice` executes deterministically on CPU without GPU hardware.

## [page_size](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal/cpureferencedevice#page-size)

 FormalSAT VERIFIED

[L205](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L205) [GitHub L205](https://github.com/g-cqd/al/blob/main/stdlib/gpu/metal.al#L205)

```al
pub fun page_size() -> usize
```

Returns the 128-byte Apple Silicon CPU cache-line alignment unit (`128`).

## [align_page](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal/cpureferencedevice#align-page)

1 requires · 2 ensures FormalSAT PROVEN (4)

[L211](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L211) [GitHub L211](https://github.com/g-cqd/al/blob/main/stdlib/gpu/metal.al#L211)

```al
pub fun align_page(_ bytes: usize) -> usize
```

Rounds `bytes` up to a 128-byte Apple Silicon cache line.

**Returns:** Byte count rounded up to a 128-byte multiple.

| Parameter | Description |
| --- | --- |
| `bytes` |

Unaligned byte count (`<= 0xFFFF0000`).

 |

## [create](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal/cpureferencedevice#create)

 FormalSAT VERIFIED

[L223](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L223) [GitHub L223](https://github.com/g-cqd/al/blob/main/stdlib/gpu/metal.al#L223)

```al
pub fun create() -> CpuReferenceDevice
```

Creates a fresh `CpuReferenceDevice` with `0` recorded dispatches.

**Returns:** Initialized headless reference device.

## [record_dispatch](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal/cpureferencedevice#record-dispatch)

 FormalSAT VERIFIED

[L230](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L230) [GitHub L230](https://github.com/g-cqd/al/blob/main/stdlib/gpu/metal.al#L230)

```al
pub fun record_dispatch(mut self) -> u32
```

Increments and returns the recorded dispatch counter for test assertions.

**Returns:** Updated total dispatch count.

[Previous in al.std.gpu.metal Metal](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal/metal)

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

Sur cette page

1. [is_gpu](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal/cpureferencedevice#is-gpu)
2. [page_size](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal/cpureferencedevice#page-size)
3. [align_page](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal/cpureferencedevice#align-page)
4. [create](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal/cpureferencedevice#create)
5. [record_dispatch](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal/cpureferencedevice#record-dispatch)
