# ConstantTime · al.std.crypto.constant_time · al

> Hardware timing-safety & constant-time primitives for Apple Silicon (ARMv8.4 PSTATE.DIT + CSDB) and LLVM non-eliminable secret zeroization. — struct in al.std.crypto.constant_time.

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

1. [equal](https://g-cqd.github.io/al/api/al-std-crypto-constant_time/constanttime#equal)
2. [equal_bytes](https://g-cqd.github.io/al/api/al-std-crypto-constant_time/constanttime#equal-bytes)
3. [check_dit_active](https://g-cqd.github.io/al/api/al-std-crypto-constant_time/constanttime#check-dit-active)

[API](https://g-cqd.github.io/al/api) / [al.std.crypto.constant_time](https://g-cqd.github.io/al/api/al-std-crypto-constant_time) / ConstantTime

STRUCT · al.std.crypto.constant_time

## ConstantTime

[crypto/constant_time.al:10](https://g-cqd.github.io/al/api/source/crypto-constant_time-al#L10) [View on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/crypto/constant_time.al#L10)

```al
pub struct ConstantTime
```

Hardware timing-safety & constant-time primitives for Apple Silicon (ARMv8.4 `PSTATE.DIT` + `CSDB`) and LLVM non-eliminable secret zeroization.

Functions marked `effects constant_time` automatically enable Apple's `timingsafe_enable_if_supported()`
(`PSTATE.DIT` bit 24) on entry, emit an ARM64 `csdb` speculative barrier, and restore `PSTATE.DIT`
before every return.

Methods (3)

[equal](https://g-cqd.github.io/al/api/al-std-crypto-constant_time/constanttime#equal)

Constant-time byte-slice comparison whose runtime depends ONLY on `a.len` (never on content). Runs under hardware `PSTATE.DIT` with a compiler optimization barrier on every byte and ARM64 `CSDB`.

[equal_bytes](https://g-cqd.github.io/al/api/al-std-crypto-constant_time/constanttime#equal-bytes)

Plain-span constant-time comparison wrapper for verified tags.

[check_dit_active](https://g-cqd.github.io/al/api/al-std-crypto-constant_time/constanttime#check-dit-active)

Helper verifying hardware `PSTATE.DIT` is active inside any `effects constant_time` function!

## [equal](https://g-cqd.github.io/al/api/al-std-crypto-constant_time/constanttime#equal)

effects constant_time · 1 requires FormalSAT PROVEN (1)

[L13](https://g-cqd.github.io/al/api/source/crypto-constant_time-al#L13) [GitHub L13](https://github.com/g-cqd/al/blob/main/stdlib/crypto/constant_time.al#L13)

```al
pub fun equal(_ a: Span<secret u8>, _ b: Span<secret u8>) -> secret bool
```

Constant-time byte-slice comparison whose runtime depends ONLY on `a.len` (never on content). Runs under hardware `PSTATE.DIT` with a compiler optimization barrier on every byte and ARM64 `CSDB`.

## [equal_bytes](https://g-cqd.github.io/al/api/al-std-crypto-constant_time/constanttime#equal-bytes)

effects constant_time · 1 requires FormalSAT PROVEN (1)

[L26](https://g-cqd.github.io/al/api/source/crypto-constant_time-al#L26) [GitHub L26](https://github.com/g-cqd/al/blob/main/stdlib/crypto/constant_time.al#L26)

```al
pub fun equal_bytes(_ a: Span<u8>, _ b: Span<u8>) -> bool
```

Plain-span constant-time comparison wrapper for verified tags.

## [check_dit_active](https://g-cqd.github.io/al/api/al-std-crypto-constant_time/constanttime#check-dit-active)

effects constant_time FormalSAT VERIFIED

[L39](https://g-cqd.github.io/al/api/source/crypto-constant_time-al#L39) [GitHub L39](https://github.com/g-cqd/al/blob/main/stdlib/crypto/constant_time.al#L39)

```al
pub fun check_dit_active() -> bool
```

Helper verifying hardware `PSTATE.DIT` is active inside any `effects constant_time` function!

[Back to Module al.std.crypto.constant_time](https://g-cqd.github.io/al/api/al-std-crypto-constant_time)

[al](https://g-cqd.github.io/al/) [Guides](https://g-cqd.github.io/al/guides) [API](https://g-cqd.github.io/al/api) [Architecture](https://g-cqd.github.io/al/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

On this page

1. [equal](https://g-cqd.github.io/al/api/al-std-crypto-constant_time/constanttime#equal)
2. [equal_bytes](https://g-cqd.github.io/al/api/al-std-crypto-constant_time/constanttime#equal-bytes)
3. [check_dit_active](https://g-cqd.github.io/al/api/al-std-crypto-constant_time/constanttime#check-dit-active)
