# Utf8 · al.std.text.utf8 · al

> SIMD-accelerated RFC 3629 UTF-8 validator & ASCII fast-path scanner in pure al. — struct in al.std.text.utf8.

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

1. [is_continuation](https://g-cqd.github.io/al/fr/api/al-std-text-utf8/utf8#is-continuation)
2. [is_ascii_byte](https://g-cqd.github.io/al/fr/api/al-std-text-utf8/utf8#is-ascii-byte)
3. [is_valid](https://g-cqd.github.io/al/fr/api/al-std-text-utf8/utf8#is-valid)

[API](https://g-cqd.github.io/al/fr/api) / [al.std.text.utf8](https://g-cqd.github.io/al/fr/api/al-std-text-utf8) / Utf8

STRUCT · al.std.text.utf8

## Utf8

[text/utf8.al:9](https://g-cqd.github.io/al/fr/api/source/text-utf8-al#L9) [View on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/text/utf8.al#L9)

```al
pub struct Utf8
```

SIMD-accelerated RFC 3629 UTF-8 validator & ASCII fast-path scanner in pure `al`.

Uses 128-bit `Simd16<u8>` chunks (`(chunk & 0x80).all_zero()`) to validate 16 ASCII bytes
per cycle, falling back to exact RFC 3629 multi-byte rules (rejecting overlong sequences,
UTF-16 surrogates `U+D800..U+DFFF`, and codepoints `> U+10FFFF`).

Methods (3)

[is_continuation](https://g-cqd.github.io/al/fr/api/al-std-text-utf8/utf8#is-continuation)

Returns `true` when `b` is a valid UTF-8 continuation byte (`10xxxxxx`).

[is_ascii_byte](https://g-cqd.github.io/al/fr/api/al-std-text-utf8/utf8#is-ascii-byte)

Returns `true` when `b` is a 7-bit ASCII byte (`0xxxxxxx`).

[is_valid](https://g-cqd.github.io/al/fr/api/al-std-text-utf8/utf8#is-valid)

Validates an entire byte span as strict RFC 3629 UTF-8 using a 16-byte `Simd16\<u8>` ASCII fast-path.

## [is_continuation](https://g-cqd.github.io/al/fr/api/al-std-text-utf8/utf8#is-continuation)

1 ensures FormalSAT PROVEN (1)

[L11](https://g-cqd.github.io/al/fr/api/source/text-utf8-al#L11) [GitHub L11](https://github.com/g-cqd/al/blob/main/stdlib/text/utf8.al#L11)

```al
pub fun is_continuation(_ b: u8) -> bool
```

Returns `true` when `b` is a valid UTF-8 continuation byte (`10xxxxxx`).

## [is_ascii_byte](https://g-cqd.github.io/al/fr/api/al-std-text-utf8/utf8#is-ascii-byte)

1 ensures FormalSAT PROVEN (1)

[L19](https://g-cqd.github.io/al/fr/api/source/text-utf8-al#L19) [GitHub L19](https://github.com/g-cqd/al/blob/main/stdlib/text/utf8.al#L19)

```al
pub fun is_ascii_byte(_ b: u8) -> bool
```

Returns `true` when `b` is a 7-bit ASCII byte (`0xxxxxxx`).

## [is_valid](https://g-cqd.github.io/al/fr/api/al-std-text-utf8/utf8#is-valid)

 FormalSAT VERIFIED

[L59](https://g-cqd.github.io/al/fr/api/source/text-utf8-al#L59) [GitHub L59](https://github.com/g-cqd/al/blob/main/stdlib/text/utf8.al#L59)

```al
pub fun is_valid(_ bytes: Span<u8>) -> bool
```

Validates an entire byte span as strict RFC 3629 UTF-8 using a 16-byte `Simd16<u8>` ASCII fast-path.

[Back to Module al.std.text.utf8](https://g-cqd.github.io/al/fr/api/al-std-text-utf8)

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

Sur cette page

1. [is_continuation](https://g-cqd.github.io/al/fr/api/al-std-text-utf8/utf8#is-continuation)
2. [is_ascii_byte](https://g-cqd.github.io/al/fr/api/al-std-text-utf8/utf8#is-ascii-byte)
3. [is_valid](https://g-cqd.github.io/al/fr/api/al-std-text-utf8/utf8#is-valid)
