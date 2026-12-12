# Argon2 · al.std.crypto.argon2 · al

> Timing-safe NEON+SHA3 RFC 9106 Argon2 (Argon2d, Argon2i, Argon2id) in 100% pure al: - Imports Blake2b (al.std.crypto.blake2b) and ConstantTime (al.std.crypto.constant_time) via use - Hardware ARMv8.4 PSTATE.DIT + 128-bit Simd2<u64> (UMULL.2D + XAR + EOR3 + EXT.16B) - Page-aligned mmap/munmap memory arena with volatile zeroing + constant-time Argon2.verify — struct in al.std.crypto.argon2.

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

1. [valid_params](https://g-cqd.github.io/al/fr/api/al-std-crypto-argon2/argon2#valid-params)
2. [lane_length](https://g-cqd.github.io/al/fr/api/al-std-crypto-argon2/argon2#lane-length)
3. [blamka](https://g-cqd.github.io/al/fr/api/al-std-crypto-argon2/argon2#blamka)
4. [reference_column](https://g-cqd.github.io/al/fr/api/al-std-crypto-argon2/argon2#reference-column)
5. [hash](https://g-cqd.github.io/al/fr/api/al-std-crypto-argon2/argon2#hash)
6. [verify](https://g-cqd.github.io/al/fr/api/al-std-crypto-argon2/argon2#verify)

[API](https://g-cqd.github.io/al/fr/api) / [al.std.crypto.argon2](https://g-cqd.github.io/al/fr/api/al-std-crypto-argon2) / Argon2

STRUCT · al.std.crypto.argon2

## Argon2

[crypto/argon2.al:14](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L14) [View on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/crypto/argon2.al#L14)

```al
pub struct Argon2
```

Timing-safe NEON+SHA3 RFC 9106 Argon2 (`Argon2d`, `Argon2i`, `Argon2id`) in 100% pure `al`: - Imports [`Blake2b`](/fr/api/al-std-crypto-blake2b/blake2b) (`al.std.crypto.blake2b`) and [`ConstantTime`](/fr/api/al-std-crypto-constant_time/constanttime) (`al.std.crypto.constant_time`) via `use` - Hardware ARMv8.4 `PSTATE.DIT` + 128-bit `Simd2<u64>` (`UMULL.2D` + `XAR` + `EOR3` + `EXT.16B`) - Page-aligned `mmap`/`munmap` memory arena with volatile zeroing + constant-time [`verify`](#verify)

Methods (6)

[valid_params](https://g-cqd.github.io/al/fr/api/al-std-crypto-argon2/argon2#valid-params)

RFC 9106 parameter validation (proven by FormalSAT).

[lane_length](https://g-cqd.github.io/al/fr/api/al-std-crypto-argon2/argon2#lane-length)

Computes RFC 9106 `lane_length = (memory_kib / (4 \* lanes)) \* 4` (proven multiple of 4).

[blamka](https://g-cqd.github.io/al/fr/api/al-std-crypto-argon2/argon2#blamka)

RFC 9106 BlaMka multiply-add: `x + y + 2 \* lo32(x) \* lo32(y) (mod 2^64)`.

[reference_column](https://g-cqd.github.io/al/fr/api/al-std-crypto-argon2/argon2#reference-column)

RFC 9106 §3.4.1.2 branchless reference column calculation.

[hash](https://g-cqd.github.io/al/fr/api/al-std-crypto-argon2/argon2#hash)

Computes full RFC 9106 Argon2 (`variant`: 0=d, 1=i, 2=id) under hardware `PSTATE.DIT` + `mmap`/`munmap` + volatile wipe.

[verify](https://g-cqd.github.io/al/fr/api/al-std-crypto-argon2/argon2#verify)

Constant-time password verification: derives tag under `PSTATE.DIT`, compares via `ConstantTime.equal_bytes`, wipes computed tag.

## [valid_params](https://g-cqd.github.io/al/fr/api/al-std-crypto-argon2/argon2#valid-params)

1 ensures FormalSAT PROVEN (2)

[L16](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L16) [GitHub L16](https://github.com/g-cqd/al/blob/main/stdlib/crypto/argon2.al#L16)

```al
pub fun valid_params(memory_kib: u32, passes: u32, lanes: u32, tag_len: u32) -> bool
```

RFC 9106 parameter validation (proven by FormalSAT).

## [lane_length](https://g-cqd.github.io/al/fr/api/al-std-crypto-argon2/argon2#lane-length)

2 requires · 1 ensures FormalSAT PROVEN (5)

[L24](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L24) [GitHub L24](https://github.com/g-cqd/al/blob/main/stdlib/crypto/argon2.al#L24)

```al
pub fun lane_length(memory_kib: u32, lanes: u32) -> u32
```

Computes RFC 9106 `lane_length = (memory_kib / (4 * lanes)) * 4` (proven multiple of 4).

## [blamka](https://g-cqd.github.io/al/fr/api/al-std-crypto-argon2/argon2#blamka)

 FormalSAT VERIFIED

[L34](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L34) [GitHub L34](https://github.com/g-cqd/al/blob/main/stdlib/crypto/argon2.al#L34)

```al
pub fun blamka(_ x: u64, _ y: u64) -> u64
```

RFC 9106 BlaMka multiply-add: `x + y + 2 * lo32(x) * lo32(y) (mod 2^64)`.

## [reference_column](https://g-cqd.github.io/al/fr/api/al-std-crypto-argon2/argon2#reference-column)

 FormalSAT PROVEN (3)

[L105](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L105) [GitHub L105](https://github.com/g-cqd/al/blob/main/stdlib/crypto/argon2.al#L105)

```al
pub fun reference_column(pass: u32, slice: u32, lane_len: u32, index: u32, pseudo_low: u32, same_lane: bool) -> u32
```

RFC 9106 §3.4.1.2 branchless reference column calculation.

## [hash](https://g-cqd.github.io/al/fr/api/al-std-crypto-argon2/argon2#hash)

 FormalSAT VERIFIED

[L265](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L265) [GitHub L265](https://github.com/g-cqd/al/blob/main/stdlib/crypto/argon2.al#L265)

```al
pub fun hash(_ pwd: Span<u8>, _ salt: Span<u8>, _ secret: Span<u8>, _ ad: Span<u8>, memory_kib: u32, passes: u32, lanes: u32, variant: u32, threads: u32, mut tag_out: Span<u8>) -> i32
```

Computes full RFC 9106 Argon2 (`variant`: 0=d, 1=i, 2=id) under hardware `PSTATE.DIT` + `mmap`/`munmap` + volatile wipe.

## [verify](https://g-cqd.github.io/al/fr/api/al-std-crypto-argon2/argon2#verify)

 FormalSAT VERIFIED

[L288](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L288) [GitHub L288](https://github.com/g-cqd/al/blob/main/stdlib/crypto/argon2.al#L288)

```al
pub fun verify(_ expected_tag: Span<u8>, _ pwd: Span<u8>, _ salt: Span<u8>, _ secret: Span<u8>, _ ad: Span<u8>, memory_kib: u32, passes: u32, lanes: u32, variant: u32, threads: u32) -> bool
```

Constant-time password verification: derives tag under `PSTATE.DIT`, compares via [`ConstantTime.equal_bytes`](/fr/api/al-std-crypto-constant_time/constanttime#equal-bytes), wipes computed tag.

[Previous in al.std.crypto.argon2 Argon2Variant](https://g-cqd.github.io/al/fr/api/al-std-crypto-argon2/argon2variant)

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

Sur cette page

1. [valid_params](https://g-cqd.github.io/al/fr/api/al-std-crypto-argon2/argon2#valid-params)
2. [lane_length](https://g-cqd.github.io/al/fr/api/al-std-crypto-argon2/argon2#lane-length)
3. [blamka](https://g-cqd.github.io/al/fr/api/al-std-crypto-argon2/argon2#blamka)
4. [reference_column](https://g-cqd.github.io/al/fr/api/al-std-crypto-argon2/argon2#reference-column)
5. [hash](https://g-cqd.github.io/al/fr/api/al-std-crypto-argon2/argon2#hash)
6. [verify](https://g-cqd.github.io/al/fr/api/al-std-crypto-argon2/argon2#verify)
