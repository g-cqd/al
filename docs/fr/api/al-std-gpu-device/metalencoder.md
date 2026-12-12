# MetalEncoder · al.std.gpu.device · al

> Active Metal compute command encoder (MTLCommandBuffer + MTLComputeCommandEncoder). — struct in al.std.gpu.device.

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

1. [set_pipeline](https://g-cqd.github.io/al/fr/api/al-std-gpu-device/metalencoder#set-pipeline)
2. [bind_buffer](https://g-cqd.github.io/al/fr/api/al-std-gpu-device/metalencoder#bind-buffer)
3. [bind_u32](https://g-cqd.github.io/al/fr/api/al-std-gpu-device/metalencoder#bind-u32)
4. [dispatch_1d](https://g-cqd.github.io/al/fr/api/al-std-gpu-device/metalencoder#dispatch-1d)
5. [dispatch_2d](https://g-cqd.github.io/al/fr/api/al-std-gpu-device/metalencoder#dispatch-2d)
6. [commit_and_wait](https://g-cqd.github.io/al/fr/api/al-std-gpu-device/metalencoder#commit-and-wait)

[API](https://g-cqd.github.io/al/fr/api) / [al.std.gpu.device](https://g-cqd.github.io/al/fr/api/al-std-gpu-device) / MetalEncoder

STRUCT · al.std.gpu.device

## MetalEncoder

[gpu/device.al:64](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L64) [View on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/gpu/device.al#L64)

```al
pub struct MetalEncoder
```

Active Metal compute command encoder (`MTLCommandBuffer` + `MTLComputeCommandEncoder`).

Fields

`let cmd: u64`

`let enc: u64`

Methods (6)

[set_pipeline](https://g-cqd.github.io/al/fr/api/al-std-gpu-device/metalencoder#set-pipeline)

Selects the compiled compute pipeline for subsequent dispatches.

[bind_buffer](https://g-cqd.github.io/al/fr/api/al-std-gpu-device/metalencoder#bind-buffer)

Binds a `MetalBuffer` at buffer slot `index` with zero offset.

[bind_u32](https://g-cqd.github.io/al/fr/api/al-std-gpu-device/metalencoder#bind-u32)

Binds a constant 32-bit unsigned integer uniform at buffer slot `index`.

[dispatch_1d](https://g-cqd.github.io/al/fr/api/al-std-gpu-device/metalencoder#dispatch-1d)

Dispatches a 1D compute grid (`groups` threadgroups × `threads` threads per group).

[dispatch_2d](https://g-cqd.github.io/al/fr/api/al-std-gpu-device/metalencoder#dispatch-2d)

Dispatches a 2D tiled compute grid (`gx × gy` threadgroups × `tx × ty` threads per tile).

[commit_and_wait](https://g-cqd.github.io/al/fr/api/al-std-gpu-device/metalencoder#commit-and-wait)

Ends encoding, commits the command buffer to the GPU, and waits synchronously for completion.

## [set_pipeline](https://g-cqd.github.io/al/fr/api/al-std-gpu-device/metalencoder#set-pipeline)

 FormalSAT VERIFIED

[L69](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L69) [GitHub L69](https://github.com/g-cqd/al/blob/main/stdlib/gpu/device.al#L69)

```al
pub fun set_pipeline(self, _ pipeline: MetalPipeline)
```

Selects the compiled compute pipeline for subsequent dispatches.

## [bind_buffer](https://g-cqd.github.io/al/fr/api/al-std-gpu-device/metalencoder#bind-buffer)

 FormalSAT VERIFIED

[L74](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L74) [GitHub L74](https://github.com/g-cqd/al/blob/main/stdlib/gpu/device.al#L74)

```al
pub fun bind_buffer(self, _ buffer: MetalBuffer, at index: u64)
```

Binds a [`MetalBuffer`](/fr/api/al-std-gpu-device/metalbuffer) at buffer slot `index` with zero offset.

## [bind_u32](https://g-cqd.github.io/al/fr/api/al-std-gpu-device/metalencoder#bind-u32)

 FormalSAT VERIFIED

[L79](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L79) [GitHub L79](https://github.com/g-cqd/al/blob/main/stdlib/gpu/device.al#L79)

```al
pub fun bind_u32(self, _ value: u32, at index: u64)
```

Binds a constant 32-bit unsigned integer uniform at buffer slot `index`.

## [dispatch_1d](https://g-cqd.github.io/al/fr/api/al-std-gpu-device/metalencoder#dispatch-1d)

 FormalSAT VERIFIED

[L84](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L84) [GitHub L84](https://github.com/g-cqd/al/blob/main/stdlib/gpu/device.al#L84)

```al
pub fun dispatch_1d(self, groups: u32, threads: u32)
```

Dispatches a 1D compute grid (`groups` threadgroups × `threads` threads per group).

## [dispatch_2d](https://g-cqd.github.io/al/fr/api/al-std-gpu-device/metalencoder#dispatch-2d)

 FormalSAT VERIFIED

[L89](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L89) [GitHub L89](https://github.com/g-cqd/al/blob/main/stdlib/gpu/device.al#L89)

```al
pub fun dispatch_2d(self, gx: u32, gy: u32, tx: u32, ty: u32)
```

Dispatches a 2D tiled compute grid (`gx × gy` threadgroups × `tx × ty` threads per tile).

## [commit_and_wait](https://g-cqd.github.io/al/fr/api/al-std-gpu-device/metalencoder#commit-and-wait)

 FormalSAT VERIFIED

[L94](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L94) [GitHub L94](https://github.com/g-cqd/al/blob/main/stdlib/gpu/device.al#L94)

```al
pub fun commit_and_wait(self)
```

Ends encoding, commits the command buffer to the GPU, and waits synchronously for completion.

[Previous in al.std.gpu.device MetalPipeline](https://g-cqd.github.io/al/fr/api/al-std-gpu-device/metalpipeline) [Next in al.std.gpu.device MetalQueue](https://g-cqd.github.io/al/fr/api/al-std-gpu-device/metalqueue)

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

Sur cette page

1. [set_pipeline](https://g-cqd.github.io/al/fr/api/al-std-gpu-device/metalencoder#set-pipeline)
2. [bind_buffer](https://g-cqd.github.io/al/fr/api/al-std-gpu-device/metalencoder#bind-buffer)
3. [bind_u32](https://g-cqd.github.io/al/fr/api/al-std-gpu-device/metalencoder#bind-u32)
4. [dispatch_1d](https://g-cqd.github.io/al/fr/api/al-std-gpu-device/metalencoder#dispatch-1d)
5. [dispatch_2d](https://g-cqd.github.io/al/fr/api/al-std-gpu-device/metalencoder#dispatch-2d)
6. [commit_and_wait](https://g-cqd.github.io/al/fr/api/al-std-gpu-device/metalencoder#commit-and-wait)
