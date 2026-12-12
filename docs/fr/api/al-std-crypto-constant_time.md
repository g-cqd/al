# al.std.crypto.constant_time · API · al

> Hardware timing-safety primitives (ConstantTime): ARMv8.4 PSTATE.DIT, non-eliminable volatile wipe, optimization barriers, and constant-time equality. (4 symbols in crypto/constant_time.al).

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

1. [ConstantTime](https://g-cqd.github.io/al/fr/api/al-std-crypto-constant_time#constanttime)
2. [ConstantTime.equal](https://g-cqd.github.io/al/fr/api/al-std-crypto-constant_time#constanttime-equal)
3. [ConstantTime.equal_bytes](https://g-cqd.github.io/al/fr/api/al-std-crypto-constant_time#constanttime-equal-bytes)
4. [ConstantTime.check_dit_active](https://g-cqd.github.io/al/fr/api/al-std-crypto-constant_time#constanttime-check-dit-active)

1. [Accueil](https://g-cqd.github.io/al/fr/)
2. [API](https://g-cqd.github.io/al/fr/api)
3. al.std.crypto.constant_time

CRYPTO · safe · 4 SYMBOLS · 3 VERIFIED

## al.std.crypto.constant_time

Hardware timing-safety primitives ([`ConstantTime`](#constanttime)): ARMv8.4 `PSTATE.DIT`, non-eliminable volatile `wipe`, optimization barriers, and constant-time equality.

Source [crypto/constant_time.al](https://g-cqd.github.io/al/fr/api/source/crypto-constant_time-al) [View on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/crypto/constant_time.al)

Topics

Structures

[ConstantTime](https://g-cqd.github.io/al/fr/api/al-std-crypto-constant_time#constanttime)

Hardware timing-safety & constant-time primitives for Apple Silicon (ARMv8.4 `PSTATE.DIT` + `CSDB`) and LLVM non-eliminable secret zeroization.

## [ConstantTime](https://g-cqd.github.io/al/fr/api/al-std-crypto-constant_time#constanttime)

struct

[crypto/constant_time.al:10](https://g-cqd.github.io/al/fr/api/source/crypto-constant_time-al#L10) [GitHub L10](https://github.com/g-cqd/al/blob/main/stdlib/crypto/constant_time.al#L10)

```al
pub struct ConstantTime
```

Hardware timing-safety & constant-time primitives for Apple Silicon (ARMv8.4 `PSTATE.DIT` + `CSDB`) and LLVM non-eliminable secret zeroization.

Functions marked `effects constant_time` automatically enable Apple's `timingsafe_enable_if_supported()`
(`PSTATE.DIT` bit 24) on entry, emit an ARM64 `csdb` speculative barrier, and restore `PSTATE.DIT`
before every return.

Methods

### [ConstantTime.equal](https://g-cqd.github.io/al/fr/api/al-std-crypto-constant_time#constanttime-equal)

method effects constant_time · 1 requires FormalSAT PROVEN (1)

[crypto/constant_time.al:13](https://g-cqd.github.io/al/fr/api/source/crypto-constant_time-al#L13) [GitHub L13](https://github.com/g-cqd/al/blob/main/stdlib/crypto/constant_time.al#L13)

```al
pub fun equal(_ a: Span<secret u8>, _ b: Span<secret u8>) -> secret bool
```

Constant-time byte-slice comparison whose runtime depends ONLY on `a.len` (never on content). Runs under hardware `PSTATE.DIT` with a compiler optimization barrier on every byte and ARM64 `CSDB`.

### [ConstantTime.equal_bytes](https://g-cqd.github.io/al/fr/api/al-std-crypto-constant_time#constanttime-equal-bytes)

method effects constant_time · 1 requires FormalSAT PROVEN (1)

[crypto/constant_time.al:26](https://g-cqd.github.io/al/fr/api/source/crypto-constant_time-al#L26) [GitHub L26](https://github.com/g-cqd/al/blob/main/stdlib/crypto/constant_time.al#L26)

```al
pub fun equal_bytes(_ a: Span<u8>, _ b: Span<u8>) -> bool
```

Plain-span constant-time comparison wrapper for verified tags.

### [ConstantTime.check_dit_active](https://g-cqd.github.io/al/fr/api/al-std-crypto-constant_time#constanttime-check-dit-active)

method effects constant_time FormalSAT VERIFIED

[crypto/constant_time.al:39](https://g-cqd.github.io/al/fr/api/source/crypto-constant_time-al#L39) [GitHub L39](https://github.com/g-cqd/al/blob/main/stdlib/crypto/constant_time.al#L39)

```al
pub fun check_dit_active() -> bool
```

Helper verifying hardware `PSTATE.DIT` is active inside any `effects constant_time` function!

[Previous Module al.std.crypto.blake2b](https://g-cqd.github.io/al/fr/api/al-std-crypto-blake2b) [Next Module al.std.simd](https://g-cqd.github.io/al/fr/api/al-std-simd)

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

Sur cette page

1. [ConstantTime](https://g-cqd.github.io/al/fr/api/al-std-crypto-constant_time#constanttime)
2. [ConstantTime.equal](https://g-cqd.github.io/al/fr/api/al-std-crypto-constant_time#constanttime-equal)
3. [ConstantTime.equal_bytes](https://g-cqd.github.io/al/fr/api/al-std-crypto-constant_time#constanttime-equal-bytes)
4. [ConstantTime.check_dit_active](https://g-cqd.github.io/al/fr/api/al-std-crypto-constant_time#constanttime-check-dit-active)
