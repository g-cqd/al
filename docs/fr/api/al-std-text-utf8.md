# al.std.text.utf8 · API · al

> SIMD-accelerated (Simd16<u8>) RFC 3629 UTF-8 validator rejecting overlong encodings, UTF-16 surrogates, and out-of-range codepoints. (4 symbols in text/utf8.al).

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

1. [Utf8](https://g-cqd.github.io/al/fr/api/al-std-text-utf8#utf8)
2. [Utf8.is_continuation](https://g-cqd.github.io/al/fr/api/al-std-text-utf8#utf8-is-continuation)
3. [Utf8.is_ascii_byte](https://g-cqd.github.io/al/fr/api/al-std-text-utf8#utf8-is-ascii-byte)
4. [Utf8.is_valid](https://g-cqd.github.io/al/fr/api/al-std-text-utf8#utf8-is-valid)

1. [Accueil](https://g-cqd.github.io/al/fr/)
2. [API](https://g-cqd.github.io/al/fr/api)
3. al.std.text.utf8

TEXT · safe · 4 SYMBOLS · 3 VERIFIED

## al.std.text.utf8

SIMD-accelerated (`Simd16<u8>`) RFC 3629 UTF-8 validator rejecting overlong encodings, UTF-16 surrogates, and out-of-range codepoints.

Source [text/utf8.al](https://g-cqd.github.io/al/fr/api/source/text-utf8-al) [View on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/text/utf8.al)

Topics

Structures

[Utf8](https://g-cqd.github.io/al/fr/api/al-std-text-utf8#utf8)

SIMD-accelerated RFC 3629 UTF-8 validator & ASCII fast-path scanner in pure `al`.

## [Utf8](https://g-cqd.github.io/al/fr/api/al-std-text-utf8#utf8)

struct

[text/utf8.al:9](https://g-cqd.github.io/al/fr/api/source/text-utf8-al#L9) [GitHub L9](https://github.com/g-cqd/al/blob/main/stdlib/text/utf8.al#L9)

```al
pub struct Utf8
```

SIMD-accelerated RFC 3629 UTF-8 validator & ASCII fast-path scanner in pure `al`.

Uses 128-bit `Simd16<u8>` chunks (`(chunk & 0x80).all_zero()`) to validate 16 ASCII bytes
per cycle, falling back to exact RFC 3629 multi-byte rules (rejecting overlong sequences,
UTF-16 surrogates `U+D800..U+DFFF`, and codepoints `> U+10FFFF`).

Methods

### [Utf8.is_continuation](https://g-cqd.github.io/al/fr/api/al-std-text-utf8#utf8-is-continuation)

method 1 ensures FormalSAT PROVEN (1)

[text/utf8.al:11](https://g-cqd.github.io/al/fr/api/source/text-utf8-al#L11) [GitHub L11](https://github.com/g-cqd/al/blob/main/stdlib/text/utf8.al#L11)

```al
pub fun is_continuation(_ b: u8) -> bool
```

Returns `true` when `b` is a valid UTF-8 continuation byte (`10xxxxxx`).

### [Utf8.is_ascii_byte](https://g-cqd.github.io/al/fr/api/al-std-text-utf8#utf8-is-ascii-byte)

method 1 ensures FormalSAT PROVEN (1)

[text/utf8.al:19](https://g-cqd.github.io/al/fr/api/source/text-utf8-al#L19) [GitHub L19](https://github.com/g-cqd/al/blob/main/stdlib/text/utf8.al#L19)

```al
pub fun is_ascii_byte(_ b: u8) -> bool
```

Returns `true` when `b` is a 7-bit ASCII byte (`0xxxxxxx`).

### [Utf8.is_valid](https://g-cqd.github.io/al/fr/api/al-std-text-utf8#utf8-is-valid)

method FormalSAT VERIFIED

[text/utf8.al:59](https://g-cqd.github.io/al/fr/api/source/text-utf8-al#L59) [GitHub L59](https://github.com/g-cqd/al/blob/main/stdlib/text/utf8.al#L59)

```al
pub fun is_valid(_ bytes: Span<u8>) -> bool
```

Validates an entire byte span as strict RFC 3629 UTF-8 using a 16-byte `Simd16<u8>` ASCII fast-path.

[Previous Module al.std.net.tcp](https://g-cqd.github.io/al/fr/api/al-std-net-tcp) [Next Module al.std.testing.assert](https://g-cqd.github.io/al/fr/api/al-std-testing-assert)

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

Sur cette page

1. [Utf8](https://g-cqd.github.io/al/fr/api/al-std-text-utf8#utf8)
2. [Utf8.is_continuation](https://g-cqd.github.io/al/fr/api/al-std-text-utf8#utf8-is-continuation)
3. [Utf8.is_ascii_byte](https://g-cqd.github.io/al/fr/api/al-std-text-utf8#utf8-is-ascii-byte)
4. [Utf8.is_valid](https://g-cqd.github.io/al/fr/api/al-std-text-utf8#utf8-is-valid)
