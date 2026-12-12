# al.std.crypto.argon2 · API · al

> Timing-safe NEON+SHA3 RFC 9106 Argon2 (Argon2d, Argon2i, Argon2id) password KDF under hardware PSTATE.DIT + mmap/munmap + volatile wipe. (8 symbols in crypto/argon2.al).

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

1. [Argon2Variant](https://g-cqd.github.io/al/fr/api/al-std-crypto-argon2#argon2variant)
2. [Argon2](https://g-cqd.github.io/al/fr/api/al-std-crypto-argon2#argon2)
3. [Argon2.valid_params](https://g-cqd.github.io/al/fr/api/al-std-crypto-argon2#argon2-valid-params)
4. [Argon2.lane_length](https://g-cqd.github.io/al/fr/api/al-std-crypto-argon2#argon2-lane-length)
5. [Argon2.blamka](https://g-cqd.github.io/al/fr/api/al-std-crypto-argon2#argon2-blamka)
6. [Argon2.reference_column](https://g-cqd.github.io/al/fr/api/al-std-crypto-argon2#argon2-reference-column)
7. [Argon2.hash](https://g-cqd.github.io/al/fr/api/al-std-crypto-argon2#argon2-hash)
8. [Argon2.verify](https://g-cqd.github.io/al/fr/api/al-std-crypto-argon2#argon2-verify)

1. [Accueil](https://g-cqd.github.io/al/fr/)
2. [API](https://g-cqd.github.io/al/fr/api)
3. al.std.crypto.argon2

CRYPTO · safe · 8 SYMBOLS · 6 VERIFIED

## al.std.crypto.argon2

Timing-safe NEON+SHA3 RFC 9106 Argon2 (`Argon2d`, `Argon2i`, `Argon2id`) password KDF under hardware `PSTATE.DIT` + `mmap`/`munmap` + volatile wipe.

Source [crypto/argon2.al](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al) [View on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/crypto/argon2.al)· Imports [al.std.crypto.blake2b](https://g-cqd.github.io/al/fr/api/al-std-crypto-blake2b) [al.std.crypto.constant_time](https://g-cqd.github.io/al/fr/api/al-std-crypto-constant_time)

Topics

Structures

[Argon2](https://g-cqd.github.io/al/fr/api/al-std-crypto-argon2#argon2)

Timing-safe NEON+SHA3 RFC 9106 Argon2 (`Argon2d`, `Argon2i`, `Argon2id`) in 100% pure `al`: - Imports `Blake2b` (`al.std.crypto.blake2b`) and `ConstantTime` (`al.std.crypto.constant_time`) via `use` - Hardware ARMv8.4 `PSTATE.DIT` + 128-bit `Simd2\<u64>` (`UMULL.2D` + `XAR` + `EOR3` + `EXT.16B`) - Page-aligned `mmap`/`munmap` memory arena with volatile zeroing + constant-time `Argon2.verify`

Enumerations

[Argon2Variant](https://g-cqd.github.io/al/fr/api/al-std-crypto-argon2#argon2variant)

RFC 9106 Argon2 variants (`d = 0`, `i = 1`, `id = 2`).

## [Argon2Variant](https://g-cqd.github.io/al/fr/api/al-std-crypto-argon2#argon2variant)

enum

[crypto/argon2.al:8](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L8) [GitHub L8](https://github.com/g-cqd/al/blob/main/stdlib/crypto/argon2.al#L8)

```al
pub enum Argon2Variant: u32
```

RFC 9106 Argon2 variants (`d = 0`, `i = 1`, `id = 2`).

Cases

`case d`

`case i`

`case id`

## [Argon2](https://g-cqd.github.io/al/fr/api/al-std-crypto-argon2#argon2)

struct

[crypto/argon2.al:14](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L14) [GitHub L14](https://github.com/g-cqd/al/blob/main/stdlib/crypto/argon2.al#L14)

```al
pub struct Argon2
```

Timing-safe NEON+SHA3 RFC 9106 Argon2 (`Argon2d`, `Argon2i`, `Argon2id`) in 100% pure `al`: - Imports [`Blake2b`](/fr/api/al-std-crypto-blake2b#blake2b) (`al.std.crypto.blake2b`) and [`ConstantTime`](/fr/api/al-std-crypto-constant_time#constanttime) (`al.std.crypto.constant_time`) via `use` - Hardware ARMv8.4 `PSTATE.DIT` + 128-bit `Simd2<u64>` (`UMULL.2D` + `XAR` + `EOR3` + `EXT.16B`) - Page-aligned `mmap`/`munmap` memory arena with volatile zeroing + constant-time [`Argon2.verify`](#argon2-verify)

Methods

### [Argon2.valid_params](https://g-cqd.github.io/al/fr/api/al-std-crypto-argon2#argon2-valid-params)

method 1 ensures FormalSAT PROVEN (2)

[crypto/argon2.al:16](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L16) [GitHub L16](https://github.com/g-cqd/al/blob/main/stdlib/crypto/argon2.al#L16)

```al
pub fun valid_params(memory_kib: u32, passes: u32, lanes: u32, tag_len: u32) -> bool
```

RFC 9106 parameter validation (proven by FormalSAT).

### [Argon2.lane_length](https://g-cqd.github.io/al/fr/api/al-std-crypto-argon2#argon2-lane-length)

method 2 requires · 1 ensures FormalSAT PROVEN (5)

[crypto/argon2.al:24](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L24) [GitHub L24](https://github.com/g-cqd/al/blob/main/stdlib/crypto/argon2.al#L24)

```al
pub fun lane_length(memory_kib: u32, lanes: u32) -> u32
```

Computes RFC 9106 `lane_length = (memory_kib / (4 * lanes)) * 4` (proven multiple of 4).

### [Argon2.blamka](https://g-cqd.github.io/al/fr/api/al-std-crypto-argon2#argon2-blamka)

method FormalSAT VERIFIED

[crypto/argon2.al:34](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L34) [GitHub L34](https://github.com/g-cqd/al/blob/main/stdlib/crypto/argon2.al#L34)

```al
pub fun blamka(_ x: u64, _ y: u64) -> u64
```

RFC 9106 BlaMka multiply-add: `x + y + 2 * lo32(x) * lo32(y) (mod 2^64)`.

### [Argon2.reference_column](https://g-cqd.github.io/al/fr/api/al-std-crypto-argon2#argon2-reference-column)

method FormalSAT PROVEN (3)

[crypto/argon2.al:105](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L105) [GitHub L105](https://github.com/g-cqd/al/blob/main/stdlib/crypto/argon2.al#L105)

```al
pub fun reference_column(pass: u32, slice: u32, lane_len: u32, index: u32, pseudo_low: u32, same_lane: bool) -> u32
```

RFC 9106 §3.4.1.2 branchless reference column calculation.

### [Argon2.hash](https://g-cqd.github.io/al/fr/api/al-std-crypto-argon2#argon2-hash)

method FormalSAT VERIFIED

[crypto/argon2.al:265](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L265) [GitHub L265](https://github.com/g-cqd/al/blob/main/stdlib/crypto/argon2.al#L265)

```al
pub fun hash(_ pwd: Span<u8>, _ salt: Span<u8>, _ secret: Span<u8>, _ ad: Span<u8>, memory_kib: u32, passes: u32, lanes: u32, variant: u32, threads: u32, mut tag_out: Span<u8>) -> i32
```

Computes full RFC 9106 Argon2 (`variant`: 0=d, 1=i, 2=id) under hardware `PSTATE.DIT` + `mmap`/`munmap` + volatile wipe.

### [Argon2.verify](https://g-cqd.github.io/al/fr/api/al-std-crypto-argon2#argon2-verify)

method FormalSAT VERIFIED

[crypto/argon2.al:288](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L288) [GitHub L288](https://github.com/g-cqd/al/blob/main/stdlib/crypto/argon2.al#L288)

```al
pub fun verify(_ expected_tag: Span<u8>, _ pwd: Span<u8>, _ salt: Span<u8>, _ secret: Span<u8>, _ ad: Span<u8>, memory_kib: u32, passes: u32, lanes: u32, variant: u32, threads: u32) -> bool
```

Constant-time password verification: derives tag under `PSTATE.DIT`, compares via [`ConstantTime.equal_bytes`](/fr/api/al-std-crypto-constant_time#constanttime-equal-bytes), wipes computed tag.

[Previous Module al.std.concurrency.thread](https://g-cqd.github.io/al/fr/api/al-std-concurrency-thread) [Next Module al.std.crypto.blake2b](https://g-cqd.github.io/al/fr/api/al-std-crypto-blake2b)

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

Sur cette page

1. [Argon2Variant](https://g-cqd.github.io/al/fr/api/al-std-crypto-argon2#argon2variant)
2. [Argon2](https://g-cqd.github.io/al/fr/api/al-std-crypto-argon2#argon2)
3. [Argon2.valid_params](https://g-cqd.github.io/al/fr/api/al-std-crypto-argon2#argon2-valid-params)
4. [Argon2.lane_length](https://g-cqd.github.io/al/fr/api/al-std-crypto-argon2#argon2-lane-length)
5. [Argon2.blamka](https://g-cqd.github.io/al/fr/api/al-std-crypto-argon2#argon2-blamka)
6. [Argon2.reference_column](https://g-cqd.github.io/al/fr/api/al-std-crypto-argon2#argon2-reference-column)
7. [Argon2.hash](https://g-cqd.github.io/al/fr/api/al-std-crypto-argon2#argon2-hash)
8. [Argon2.verify](https://g-cqd.github.io/al/fr/api/al-std-crypto-argon2#argon2-verify)
