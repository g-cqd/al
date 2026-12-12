# MetalBuffer · al.std.gpu.device · al

> Linear zero-copy Apple Silicon Unified Memory buffer (MTLBuffer, storageModeShared). — linear struct in al.std.gpu.device.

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

1. [write_u32](https://g-cqd.github.io/al/fr/api/al-std-gpu-device/metalbuffer#write-u32)
2. [read_u32](https://g-cqd.github.io/al/fr/api/al-std-gpu-device/metalbuffer#read-u32)
3. [write_f32](https://g-cqd.github.io/al/fr/api/al-std-gpu-device/metalbuffer#write-f32)
4. [read_f32](https://g-cqd.github.io/al/fr/api/al-std-gpu-device/metalbuffer#read-f32)
5. [release](https://g-cqd.github.io/al/fr/api/al-std-gpu-device/metalbuffer#release)

[API](https://g-cqd.github.io/al/fr/api) / [al.std.gpu.device](https://g-cqd.github.io/al/fr/api/al-std-gpu-device) / MetalBuffer

LINEAR STRUCT · al.std.gpu.device

## MetalBuffer

[gpu/device.al:18](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L18) [View on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/gpu/device.al#L18)

```al
pub linear struct MetalBuffer
```

Linear zero-copy Apple Silicon Unified Memory buffer (`MTLBuffer`, `storageModeShared`).

Declared `linear` so `AlCheck` proves at compile time that every allocated buffer is
explicitly released (`defer { buf.release() }` or `buf.release()`) and never double-released.

Fields

`let handle: u64`

`let contents: u64`

`let byte_len: usize`

Methods (5)

[write_u32](https://g-cqd.github.io/al/fr/api/al-std-gpu-device/metalbuffer#write-u32)

Writes a 32-bit unsigned integer at element index `index` in shared Unified Memory.

[read_u32](https://g-cqd.github.io/al/fr/api/al-std-gpu-device/metalbuffer#read-u32)

Reads a 32-bit unsigned integer from element index `index` in shared Unified Memory.

[write_f32](https://g-cqd.github.io/al/fr/api/al-std-gpu-device/metalbuffer#write-f32)

Writes an IEEE-754 `f32` at element index `index` in shared Unified Memory.

[read_f32](https://g-cqd.github.io/al/fr/api/al-std-gpu-device/metalbuffer#read-f32)

Reads an IEEE-754 `f32` from element index `index` in shared Unified Memory.

[release](https://g-cqd.github.io/al/fr/api/al-std-gpu-device/metalbuffer#release)

Consumes this linear buffer handle and releases the underlying Objective-C `MTLBuffer`.

## [write_u32](https://g-cqd.github.io/al/fr/api/al-std-gpu-device/metalbuffer#write-u32)

 FormalSAT VERIFIED

[L24](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L24) [GitHub L24](https://github.com/g-cqd/al/blob/main/stdlib/gpu/device.al#L24)

```al
pub fun write_u32(self, at index: usize, _ value: u32)
```

Writes a 32-bit unsigned integer at element index `index` in shared Unified Memory.

## [read_u32](https://g-cqd.github.io/al/fr/api/al-std-gpu-device/metalbuffer#read-u32)

 FormalSAT VERIFIED

[L29](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L29) [GitHub L29](https://github.com/g-cqd/al/blob/main/stdlib/gpu/device.al#L29)

```al
pub fun read_u32(self, at index: usize) -> u32
```

Reads a 32-bit unsigned integer from element index `index` in shared Unified Memory.

## [write_f32](https://g-cqd.github.io/al/fr/api/al-std-gpu-device/metalbuffer#write-f32)

 FormalSAT VERIFIED

[L34](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L34) [GitHub L34](https://github.com/g-cqd/al/blob/main/stdlib/gpu/device.al#L34)

```al
pub fun write_f32(self, at index: usize, _ value: f32)
```

Writes an IEEE-754 `f32` at element index `index` in shared Unified Memory.

## [read_f32](https://g-cqd.github.io/al/fr/api/al-std-gpu-device/metalbuffer#read-f32)

 FormalSAT VERIFIED

[L39](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L39) [GitHub L39](https://github.com/g-cqd/al/blob/main/stdlib/gpu/device.al#L39)

```al
pub fun read_f32(self, at index: usize) -> f32
```

Reads an IEEE-754 `f32` from element index `index` in shared Unified Memory.

## [release](https://g-cqd.github.io/al/fr/api/al-std-gpu-device/metalbuffer#release)

 FormalSAT VERIFIED

[L44](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L44) [GitHub L44](https://github.com/g-cqd/al/blob/main/stdlib/gpu/device.al#L44)

```al
pub fun release(move self)
```

Consumes this linear buffer handle and releases the underlying Objective-C `MTLBuffer`.

[Previous in al.std.gpu.device MetalError](https://g-cqd.github.io/al/fr/api/al-std-gpu-device/metalerror) [Next in al.std.gpu.device MetalPipeline](https://g-cqd.github.io/al/fr/api/al-std-gpu-device/metalpipeline)

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

Sur cette page

1. [write_u32](https://g-cqd.github.io/al/fr/api/al-std-gpu-device/metalbuffer#write-u32)
2. [read_u32](https://g-cqd.github.io/al/fr/api/al-std-gpu-device/metalbuffer#read-u32)
3. [write_f32](https://g-cqd.github.io/al/fr/api/al-std-gpu-device/metalbuffer#write-f32)
4. [read_f32](https://g-cqd.github.io/al/fr/api/al-std-gpu-device/metalbuffer#read-f32)
5. [release](https://g-cqd.github.io/al/fr/api/al-std-gpu-device/metalbuffer#release)
