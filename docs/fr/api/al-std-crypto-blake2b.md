# al.std.crypto.blake2b · API · al

> Pure-al RFC 7693 BLAKE2b cryptographic hash function (Blake2b.hash) verified against official RFC test vectors. (3 symbols in crypto/blake2b.al).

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

1. [Blake2b](https://g-cqd.github.io/al/fr/api/al-std-crypto-blake2b#blake2b)
2. [Blake2b.compress](https://g-cqd.github.io/al/fr/api/al-std-crypto-blake2b#blake2b-compress)
3. [Blake2b.hash](https://g-cqd.github.io/al/fr/api/al-std-crypto-blake2b#blake2b-hash)

1. [Accueil](https://g-cqd.github.io/al/fr/)
2. [API](https://g-cqd.github.io/al/fr/api)
3. al.std.crypto.blake2b

CRYPTO · safe · 3 SYMBOLS · 2 VERIFIED

## al.std.crypto.blake2b

Pure-`al` RFC 7693 BLAKE2b cryptographic hash function ([`Blake2b.hash`](#blake2b-hash)) verified against official RFC test vectors.

Source [crypto/blake2b.al](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al) [View on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/crypto/blake2b.al)

Topics

Structures

[Blake2b](https://g-cqd.github.io/al/fr/api/al-std-crypto-blake2b#blake2b)

RFC 7693 BLAKE2b cryptographic hash (1–64 byte digests) written in pure `al`. Uses SWAR nibble-packed `sigma` message schedule (zero table memory traffic!).

## [Blake2b](https://g-cqd.github.io/al/fr/api/al-std-crypto-blake2b#blake2b)

struct

[crypto/blake2b.al:6](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L6) [GitHub L6](https://github.com/g-cqd/al/blob/main/stdlib/crypto/blake2b.al#L6)

```al
pub struct Blake2b
```

RFC 7693 BLAKE2b cryptographic hash (1–64 byte digests) written in pure `al`. Uses SWAR nibble-packed `sigma` message schedule (zero table memory traffic!).

Methods

### [Blake2b.compress](https://g-cqd.github.io/al/fr/api/al-std-crypto-blake2b#blake2b-compress)

method FormalSAT VERIFIED

[crypto/blake2b.al:58](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L58) [GitHub L58](https://github.com/g-cqd/al/blob/main/stdlib/crypto/blake2b.al#L58)

```al
pub fun compress(mut state: Span<u64>, _ m: Span<u64>, count_low: u64, count_high: u64, is_last: bool)
```

Compresses one 128-byte block `m` (`16 x u64`) into `state` (`8 x u64`).

### [Blake2b.hash](https://g-cqd.github.io/al/fr/api/al-std-crypto-blake2b#blake2b-hash)

method FormalSAT VERIFIED

[crypto/blake2b.al:96](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L96) [GitHub L96](https://github.com/g-cqd/al/blob/main/stdlib/crypto/blake2b.al#L96)

```al
pub fun hash(_ data: Span<u8>, byte_len: usize, mut out: Span<u8>, digest_len: usize)
```

Computes unkeyed RFC 7693 BLAKE2b digest (`1 <= digest_len <= 64`) under hardware `PSTATE.DIT`.

[Previous Module al.std.crypto.argon2](https://g-cqd.github.io/al/fr/api/al-std-crypto-argon2) [Next Module al.std.crypto.constant_time](https://g-cqd.github.io/al/fr/api/al-std-crypto-constant_time)

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

Sur cette page

1. [Blake2b](https://g-cqd.github.io/al/fr/api/al-std-crypto-blake2b#blake2b)
2. [Blake2b.compress](https://g-cqd.github.io/al/fr/api/al-std-crypto-blake2b#blake2b-compress)
3. [Blake2b.hash](https://g-cqd.github.io/al/fr/api/al-std-crypto-blake2b#blake2b-hash)
