# al.std.simd · API · al

> First-class portable 128-bit hardware SIMD vectors (Simd2<u64>, Simd4<u32>, Simd4<f32> FMA, Simd16<u8>) lowering to NEON, SHA3, AVX2, and WASM v128. (3 symbols in simd/simd.al).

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

1. [SimdOps](https://g-cqd.github.io/al/fr/api/al-std-simd#simdops)
2. [SimdOps.xor_sum_u64](https://g-cqd.github.io/al/fr/api/al-std-simd#simdops-xor-sum-u64)
3. [SimdOps.equal_16](https://g-cqd.github.io/al/fr/api/al-std-simd#simdops-equal-16)

1. [Accueil](https://g-cqd.github.io/al/fr/)
2. [API](https://g-cqd.github.io/al/fr/api)
3. al.std.simd

SIMD · safe · 3 SYMBOLS · 2 VERIFIED

## al.std.simd

First-class portable 128-bit hardware SIMD vectors (`Simd2<u64>`, `Simd4<u32>`, `Simd4<f32>` FMA, `Simd16<u8>`) lowering to NEON, SHA3, AVX2, and WASM `v128`.

Source [simd/simd.al](https://g-cqd.github.io/al/fr/api/source/simd-simd-al) [View on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/simd/simd.al)

Topics

Structures

[SimdOps](https://g-cqd.github.io/al/fr/api/al-std-simd#simdops)

Portable 128-bit hardware SIMD vector helpers (`Simd2\<u64>`, `Simd4\<u32>`, `Simd16\<u8>`).

## [SimdOps](https://g-cqd.github.io/al/fr/api/al-std-simd#simdops)

struct

[simd/simd.al:10](https://g-cqd.github.io/al/fr/api/source/simd-simd-al#L10) [GitHub L10](https://github.com/g-cqd/al/blob/main/stdlib/simd/simd.al#L10)

```al
pub struct SimdOps
```

Portable 128-bit hardware SIMD vector helpers (`Simd2<u64>`, `Simd4<u32>`, `Simd16<u8>`).

Lowers directly to native LLVM vectors:
  - Apple Silicon: NEON (`UMULL.2D`, `ADD.2D`, `EXT.16B`, `ZIP1`/`ZIP2`) + ARMv8.2 SHA3 (`XAR`, `EOR3`)
  - x86-64: SSE4 / AVX2 (`VPMULUDQ`, `VPADDD`, `VPXORD`)
  - WebAssembly: `v128` SIMD

Methods

### [SimdOps.xor_sum_u64](https://g-cqd.github.io/al/fr/api/al-std-simd#simdops-xor-sum-u64)

method FormalSAT VERIFIED

[simd/simd.al:12](https://g-cqd.github.io/al/fr/api/source/simd-simd-al#L12) [GitHub L12](https://github.com/g-cqd/al/blob/main/stdlib/simd/simd.al#L12)

```al
pub fun xor_sum_u64(_ a: Span<u64>, _ b: Span<u64>) -> u64
```

Vectorized `u64` XOR-accumulate over 2-lane `Simd2<u64>` pairs.

### [SimdOps.equal_16](https://g-cqd.github.io/al/fr/api/al-std-simd#simdops-equal-16)

method FormalSAT VERIFIED

[simd/simd.al:25](https://g-cqd.github.io/al/fr/api/source/simd-simd-al#L25) [GitHub L25](https://github.com/g-cqd/al/blob/main/stdlib/simd/simd.al#L25)

```al
pub fun equal_16(_ a: Span<u8>, _ b: Span<u8>) -> bool
```

Vectorized 16-byte constant-time equality check using `Simd16<u8>`.

[Previous Module al.std.crypto.constant_time](https://g-cqd.github.io/al/fr/api/al-std-crypto-constant_time) [Next Module al.std.gpu.device](https://g-cqd.github.io/al/fr/api/al-std-gpu-device)

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

Sur cette page

1. [SimdOps](https://g-cqd.github.io/al/fr/api/al-std-simd#simdops)
2. [SimdOps.xor_sum_u64](https://g-cqd.github.io/al/fr/api/al-std-simd#simdops-xor-sum-u64)
3. [SimdOps.equal_16](https://g-cqd.github.io/al/fr/api/al-std-simd#simdops-equal-16)
