# al.std.gpu.metal · API · al

> Apple Silicon Metal GPU compute geometry, 16 KiB page alignment, 1D/2D/GEMM dispatch (Metal), and deterministic CPU reference fallback (CpuReferenceDevice). (19 symbols in gpu/metal.al).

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

On this page

1. [Protocols & Sessions](https://g-cqd.github.io/al/api/al-std-gpu-metal#protocols)
2. [Structures](https://g-cqd.github.io/al/api/al-std-gpu-metal#structures)

1. [Home](https://g-cqd.github.io/al/)
2. [API](https://g-cqd.github.io/al/api)
3. al.std.gpu.metal

GPU · safe · 4 TYPES · 19 SYMBOLS

## al.std.gpu.metal

Apple Silicon Metal GPU compute geometry, 16 KiB page alignment, 1D/2D/GEMM dispatch ([`Metal`](/api/al-std-gpu-metal/metal)), and deterministic CPU reference fallback ([`CpuReferenceDevice`](/api/al-std-gpu-metal/cpureferencedevice)).

Source [gpu/metal.al](https://g-cqd.github.io/al/api/source/gpu-metal-al) [View on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/gpu/metal.al)· Imports [al.std.gpu.device](https://g-cqd.github.io/al/api/al-std-gpu-device)

## Protocols & Sessions

[ComputeDeviceprotocol](https://g-cqd.github.io/al/api/al-std-gpu-metal/computedevice)

Protocol seam separating Apple Silicon GPU compute (`Metal`) from deterministic headless CPU reference execution (`CpuReferenceDevice`) in CI tests. `FormalSAT` verifies `align_page` never shrinks `bytes` on every conforming compute device!

## Structures

[UnifiedBufferlinear struct](https://g-cqd.github.io/al/api/al-std-gpu-metal/unifiedbuffer)

Linear handle representing a Metal Unified Memory buffer (`storageModeShared` on Apple Silicon).

[Metalstruct 10](https://g-cqd.github.io/al/api/al-std-gpu-metal/metal)

Apple Silicon Metal GPU geometry, 16 KiB Unified Memory alignment & typed-throwing kernel dispatch (`Metal: ComputeDevice`).

[CpuReferenceDevicestruct 5](https://g-cqd.github.io/al/api/al-std-gpu-metal/cpureferencedevice)

Deterministic headless CPU compute fallback (`CpuReferenceDevice: ComputeDevice`) for CI tests.

[Previous Module al.std.gpu.kernels](https://g-cqd.github.io/al/api/al-std-gpu-kernels) [Next Module al.std.io.file](https://g-cqd.github.io/al/api/al-std-io-file)

[al](https://g-cqd.github.io/al/) [Guides](https://g-cqd.github.io/al/guides) [API](https://g-cqd.github.io/al/api) [Architecture](https://g-cqd.github.io/al/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

On this page

1. [Protocols & Sessions](https://g-cqd.github.io/al/api/al-std-gpu-metal#protocols)
2. [Structures](https://g-cqd.github.io/al/api/al-std-gpu-metal#structures)
