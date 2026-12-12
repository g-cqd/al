# al.std.simd · API · al

> First-class portable 128-bit hardware SIMD vectors (`Simd2<u64>`, `Simd4<u32>`, `Simd4<f32>` FMA, `Simd16<u8>`) lowering to NEON, SHA3, AVX2, and WASM `v128`. (3 symbols in simd/simd.al).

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

1. [SimdOps](https://g-cqd.github.io/al/api/al-std-simd#simdops)
2. [SimdOps.xor_sum_u64](https://g-cqd.github.io/al/api/al-std-simd#simdops-xor-sum-u64)
3. [SimdOps.equal_16](https://g-cqd.github.io/al/api/al-std-simd#simdops-equal-16)

1. [Home](https://g-cqd.github.io/al/)
2. [API](https://g-cqd.github.io/al/api)
3. al.std.simd

SIMD · safe · 3 SYMBOLS · ☑ 2 VERIFIED

## al.std.simd

First-class portable 128-bit hardware SIMD vectors (\`Simd2\<u64>\`, \`Simd4\<u32>\`, \`Simd4\<f32>\` FMA, \`Simd16\<u8>\`) lowering to NEON, SHA3, AVX2, and WASM \`v128\`.

Source: [`simd/simd.al`](https://g-cqd.github.io/al/api/source/simd-simd-al)· [View simd/simd.al on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/simd/simd.al)

Symbols in al.std.simd

[SimdOps (struct)](https://g-cqd.github.io/al/api/al-std-simd#simdops)

## [SimdOps](https://g-cqd.github.io/al/api/al-std-simd#simdops)

struct

```al
pub struct SimdOps
```

Definition: [simd/simd.al:10](https://g-cqd.github.io/al/api/source/simd-simd-al#L10)· [GitHub L10](https://github.com/g-cqd/al/blob/main/stdlib/simd/simd.al#L10)

Portable 128-bit hardware SIMD vector helpers (`Simd2<u64>`, `Simd4<u32>`, `Simd16<u8>`).

Lowers directly to native LLVM vectors:
  - Apple Silicon: NEON (`UMULL.2D`, `ADD.2D`, `EXT.16B`, `ZIP1`/`ZIP2`) + ARMv8.2 SHA3 (`XAR`, `EOR3`)
  - x86-64: SSE4 / AVX2 (`VPMULUDQ`, `VPADDD`, `VPXORD`)
  - WebAssembly: `v128` SIMD

Referenced by (2)

- [simd/simd.al:57](https://g-cqd.github.io/al/api/source/simd-simd-al#L57) — `let same: bool = SimdOps.equal_16(bytes_a, bytes_b)`
- [simd/simd.al:59](https://g-cqd.github.io/al/api/source/simd-simd-al#L59) — `let diff: bool = !SimdOps.equal_16(bytes_a, bytes_b)`

### [SimdOps.xor_sum_u64](https://g-cqd.github.io/al/api/al-std-simd#simdops-xor-sum-u64)

method ☑ FormalSAT VERIFIED

```al
pub fun xor_sum_u64(_ a: Span<u64>, _ b: Span<u64>) -> u64
```

Definition: [simd/simd.al:12](https://g-cqd.github.io/al/api/source/simd-simd-al#L12)· [GitHub L12](https://github.com/g-cqd/al/blob/main/stdlib/simd/simd.al#L12)

Vectorized `u64` XOR-accumulate over 2-lane `Simd2<u64>` pairs.

### [SimdOps.equal_16](https://g-cqd.github.io/al/api/al-std-simd#simdops-equal-16)

method ☑ FormalSAT VERIFIED

```al
pub fun equal_16(_ a: Span<u8>, _ b: Span<u8>) -> bool
```

Definition: [simd/simd.al:25](https://g-cqd.github.io/al/api/source/simd-simd-al#L25)· [GitHub L25](https://github.com/g-cqd/al/blob/main/stdlib/simd/simd.al#L25)

Vectorized 16-byte constant-time equality check using `Simd16<u8>`.

Referenced by (2)

- [simd/simd.al:57](https://g-cqd.github.io/al/api/source/simd-simd-al#L57) — `let same: bool = SimdOps.equal_16(bytes_a, bytes_b)`
- [simd/simd.al:59](https://g-cqd.github.io/al/api/source/simd-simd-al#L59) — `let diff: bool = !SimdOps.equal_16(bytes_a, bytes_b)`

[Previous Module al.std.crypto.constant_time](https://g-cqd.github.io/al/api/al-std-crypto-constant_time) [Next Module al.std.gpu.device](https://g-cqd.github.io/al/api/al-std-gpu-device)

[al](https://g-cqd.github.io/al/) [Guides](https://g-cqd.github.io/al/guides) [API](https://g-cqd.github.io/al/api) [Architecture](https://g-cqd.github.io/al/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

On this page

1. [SimdOps](https://g-cqd.github.io/al/api/al-std-simd#simdops)
2. [SimdOps.xor_sum_u64](https://g-cqd.github.io/al/api/al-std-simd#simdops-xor-sum-u64)
3. [SimdOps.equal_16](https://g-cqd.github.io/al/api/al-std-simd#simdops-equal-16)
