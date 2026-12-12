# Blake2b · al.std.crypto.blake2b · al

> RFC 7693 BLAKE2b cryptographic hash (1–64 byte digests) written in pure al. Uses SWAR nibble-packed sigma message schedule (zero table memory traffic!). — struct in al.std.crypto.blake2b.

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

1. [compress](https://g-cqd.github.io/al/api/al-std-crypto-blake2b/blake2b#compress)
2. [hash](https://g-cqd.github.io/al/api/al-std-crypto-blake2b/blake2b#hash)

[API](https://g-cqd.github.io/al/api) / [al.std.crypto.blake2b](https://g-cqd.github.io/al/api/al-std-crypto-blake2b) / Blake2b

STRUCT · al.std.crypto.blake2b

## Blake2b

[crypto/blake2b.al:6](https://g-cqd.github.io/al/api/source/crypto-blake2b-al#L6) [View on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/crypto/blake2b.al#L6)

```al
pub struct Blake2b
```

RFC 7693 BLAKE2b cryptographic hash (1–64 byte digests) written in pure `al`. Uses SWAR nibble-packed `sigma` message schedule (zero table memory traffic!).

Methods (2)

[compress](https://g-cqd.github.io/al/api/al-std-crypto-blake2b/blake2b#compress)

Compresses one 128-byte block `m` (`16 x u64`) into `state` (`8 x u64`).

[hash](https://g-cqd.github.io/al/api/al-std-crypto-blake2b/blake2b#hash)

Computes unkeyed RFC 7693 BLAKE2b digest (`1 \<= digest_len \<= 64`) under hardware `PSTATE.DIT`.

## [compress](https://g-cqd.github.io/al/api/al-std-crypto-blake2b/blake2b#compress)

 FormalSAT VERIFIED

[L58](https://g-cqd.github.io/al/api/source/crypto-blake2b-al#L58) [GitHub L58](https://github.com/g-cqd/al/blob/main/stdlib/crypto/blake2b.al#L58)

```al
pub fun compress(mut state: Span<u64>, _ m: Span<u64>, count_low: u64, count_high: u64, is_last: bool)
```

Compresses one 128-byte block `m` (`16 x u64`) into `state` (`8 x u64`).

## [hash](https://g-cqd.github.io/al/api/al-std-crypto-blake2b/blake2b#hash)

 FormalSAT VERIFIED

[L96](https://g-cqd.github.io/al/api/source/crypto-blake2b-al#L96) [GitHub L96](https://github.com/g-cqd/al/blob/main/stdlib/crypto/blake2b.al#L96)

```al
pub fun hash(_ data: Span<u8>, byte_len: usize, mut out: Span<u8>, digest_len: usize)
```

Computes unkeyed RFC 7693 BLAKE2b digest (`1 <= digest_len <= 64`) under hardware `PSTATE.DIT`.

[Back to Module al.std.crypto.blake2b](https://g-cqd.github.io/al/api/al-std-crypto-blake2b)

[al](https://g-cqd.github.io/al/) [Guides](https://g-cqd.github.io/al/guides) [API](https://g-cqd.github.io/al/api) [Architecture](https://g-cqd.github.io/al/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

On this page

1. [compress](https://g-cqd.github.io/al/api/al-std-crypto-blake2b/blake2b#compress)
2. [hash](https://g-cqd.github.io/al/api/al-std-crypto-blake2b/blake2b#hash)
