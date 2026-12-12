# SimdOps · al.std.simd · al

> Portable 128-bit hardware SIMD vector helpers (Simd2<u64>, Simd4<u32>, Simd16<u8>). — struct in al.std.simd.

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

1. [xor_sum_u64](https://g-cqd.github.io/al/fr/api/al-std-simd/simdops#xor-sum-u64)
2. [equal_16](https://g-cqd.github.io/al/fr/api/al-std-simd/simdops#equal-16)

[API](https://g-cqd.github.io/al/fr/api) / [al.std.simd](https://g-cqd.github.io/al/fr/api/al-std-simd) / SimdOps

STRUCT · al.std.simd

## SimdOps

[simd/simd.al:10](https://g-cqd.github.io/al/fr/api/source/simd-simd-al#L10) [View on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/simd/simd.al#L10)

```al
pub struct SimdOps
```

Portable 128-bit hardware SIMD vector helpers (`Simd2<u64>`, `Simd4<u32>`, `Simd16<u8>`).

Lowers directly to native LLVM vectors:
  - Apple Silicon: NEON (`UMULL.2D`, `ADD.2D`, `EXT.16B`, `ZIP1`/`ZIP2`) + ARMv8.2 SHA3 (`XAR`, `EOR3`)
  - x86-64: SSE4 / AVX2 (`VPMULUDQ`, `VPADDD`, `VPXORD`)
  - WebAssembly: `v128` SIMD

Methods (2)

[xor_sum_u64](https://g-cqd.github.io/al/fr/api/al-std-simd/simdops#xor-sum-u64)

Vectorized `u64` XOR-accumulate over 2-lane `Simd2\<u64>` pairs.

[equal_16](https://g-cqd.github.io/al/fr/api/al-std-simd/simdops#equal-16)

Vectorized 16-byte constant-time equality check using `Simd16\<u8>`.

## [xor_sum_u64](https://g-cqd.github.io/al/fr/api/al-std-simd/simdops#xor-sum-u64)

 FormalSAT VERIFIED

[L12](https://g-cqd.github.io/al/fr/api/source/simd-simd-al#L12) [GitHub L12](https://github.com/g-cqd/al/blob/main/stdlib/simd/simd.al#L12)

```al
pub fun xor_sum_u64(_ a: Span<u64>, _ b: Span<u64>) -> u64
```

Vectorized `u64` XOR-accumulate over 2-lane `Simd2<u64>` pairs.

## [equal_16](https://g-cqd.github.io/al/fr/api/al-std-simd/simdops#equal-16)

 FormalSAT VERIFIED

[L25](https://g-cqd.github.io/al/fr/api/source/simd-simd-al#L25) [GitHub L25](https://github.com/g-cqd/al/blob/main/stdlib/simd/simd.al#L25)

```al
pub fun equal_16(_ a: Span<u8>, _ b: Span<u8>) -> bool
```

Vectorized 16-byte constant-time equality check using `Simd16<u8>`.

[Back to Module al.std.simd](https://g-cqd.github.io/al/fr/api/al-std-simd)

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

Sur cette page

1. [xor_sum_u64](https://g-cqd.github.io/al/fr/api/al-std-simd/simdops#xor-sum-u64)
2. [equal_16](https://g-cqd.github.io/al/fr/api/al-std-simd/simdops#equal-16)
