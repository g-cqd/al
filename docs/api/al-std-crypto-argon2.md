# al.std.crypto.argon2 · API · al

> Timing-safe NEON+SHA3 RFC 9106 Argon2 (Argon2d, Argon2i, Argon2id) password KDF under hardware PSTATE.DIT + mmap/munmap + volatile wipe. (8 symbols in crypto/argon2.al).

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

1. [Structures](https://g-cqd.github.io/al/api/al-std-crypto-argon2#structures)
2. [Enumerations](https://g-cqd.github.io/al/api/al-std-crypto-argon2#enumerations)

1. [Home](https://g-cqd.github.io/al/)
2. [API](https://g-cqd.github.io/al/api)
3. al.std.crypto.argon2

CRYPTO · safe · 2 TYPES · 8 SYMBOLS

## al.std.crypto.argon2

Timing-safe NEON+SHA3 RFC 9106 Argon2 (`Argon2d`, `Argon2i`, `Argon2id`) password KDF under hardware `PSTATE.DIT` + `mmap`/`munmap` + volatile wipe.

Source [crypto/argon2.al](https://g-cqd.github.io/al/api/source/crypto-argon2-al) [View on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/crypto/argon2.al)· Imports [al.std.crypto.blake2b](https://g-cqd.github.io/al/api/al-std-crypto-blake2b) [al.std.crypto.constant_time](https://g-cqd.github.io/al/api/al-std-crypto-constant_time)

## Structures

[Argon2struct 6](https://g-cqd.github.io/al/api/al-std-crypto-argon2/argon2)

Timing-safe NEON+SHA3 RFC 9106 Argon2 (`Argon2d`, `Argon2i`, `Argon2id`) in 100% pure `al`: - Imports `Blake2b` (`al.std.crypto.blake2b`) and `ConstantTime` (`al.std.crypto.constant_time`) via `use` - Hardware ARMv8.4 `PSTATE.DIT` + 128-bit `Simd2\<u64>` (`UMULL.2D` + `XAR` + `EOR3` + `EXT.16B`) - Page-aligned `mmap`/`munmap` memory arena with volatile zeroing + constant-time `Argon2.verify`

## Enumerations

[Argon2Variantenum](https://g-cqd.github.io/al/api/al-std-crypto-argon2/argon2variant)

RFC 9106 Argon2 variants (`d = 0`, `i = 1`, `id = 2`).

[Previous Module al.std.concurrency.thread](https://g-cqd.github.io/al/api/al-std-concurrency-thread) [Next Module al.std.crypto.blake2b](https://g-cqd.github.io/al/api/al-std-crypto-blake2b)

[al](https://g-cqd.github.io/al/) [Guides](https://g-cqd.github.io/al/guides) [API](https://g-cqd.github.io/al/api) [Architecture](https://g-cqd.github.io/al/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

On this page

1. [Structures](https://g-cqd.github.io/al/api/al-std-crypto-argon2#structures)
2. [Enumerations](https://g-cqd.github.io/al/api/al-std-crypto-argon2#enumerations)
