# al.std.text.utf8 · API · al

> SIMD-accelerated (`Simd16<u8>`) RFC 3629 UTF-8 validator rejecting overlong encodings, UTF-16 surrogates, and out-of-range codepoints. (4 symbols in text/utf8.al).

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

TEXT · safe · 4 SYMBOLS · ☑ 3 VERIFIED

## al.std.text.utf8

SIMD-accelerated (\`Simd16\<u8>\`) RFC 3629 UTF-8 validator rejecting overlong encodings, UTF-16 surrogates, and out-of-range codepoints.

Source: [`text/utf8.al`](https://g-cqd.github.io/al/fr/api/source/text-utf8-al)· [View text/utf8.al on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/text/utf8.al)

Symbols in al.std.text.utf8

[Utf8 (struct)](https://g-cqd.github.io/al/fr/api/al-std-text-utf8#utf8)

## [Utf8](https://g-cqd.github.io/al/fr/api/al-std-text-utf8#utf8)

struct

```al
pub struct Utf8
```

Definition: [text/utf8.al:9](https://g-cqd.github.io/al/fr/api/source/text-utf8-al#L9)· [GitHub L9](https://github.com/g-cqd/al/blob/main/stdlib/text/utf8.al#L9)

SIMD-accelerated RFC 3629 UTF-8 validator & ASCII fast-path scanner in pure `al`.

Uses 128-bit `Simd16<u8>` chunks (`(chunk & 0x80).all_zero()`) to validate 16 ASCII bytes
per cycle, falling back to exact RFC 3629 multi-byte rules (rejecting overlong sequences,
UTF-16 surrogates `U+D800..U+DFFF`, and codepoints `> U+10FFFF`).

Referenced by (8)

- [text/utf8.al:27](https://g-cqd.github.io/al/fr/api/source/text-utf8-al#L27) — `if !Utf8.is_continuation(b1) || !Utf8.is_continuation(b2) { return false }`
- [text/utf8.al:34](https://g-cqd.github.io/al/fr/api/source/text-utf8-al#L34) — `if !Utf8.is_continuation(b1) || !Utf8.is_continuation(b2) || !Utf8.is_continuation(b3) { return false }`
- [text/utf8.al:50](https://g-cqd.github.io/al/fr/api/source/text-utf8-al#L50) — `let w: usize = Utf8.expected_width(b0)`
- [text/utf8.al:53](https://g-cqd.github.io/al/fr/api/source/text-utf8-al#L53) — `if w == 2 { return Utf8.is_continuation(bytes\[i + 1\]) ? 2 : 0 }`
- [text/utf8.al:54](https://g-cqd.github.io/al/fr/api/source/text-utf8-al#L54) — `if w == 3 { return Utf8.validate_3byte(b0, bytes\[i + 1\], bytes\[i + 2\]) ? 3 : 0 }`
- [text/utf8.al:55](https://g-cqd.github.io/al/fr/api/source/text-utf8-al#L55) — `Utf8.validate_4byte(b0, bytes\[i + 1\], bytes\[i + 2\], bytes\[i + 3\]) ? 4 : 0`
- [text/utf8.al:70](https://g-cqd.github.io/al/fr/api/source/text-utf8-al#L70) — `let step: usize = Utf8.sequence_len(bytes, at: i)`
- [text/utf8.al:97](https://g-cqd.github.io/al/fr/api/source/text-utf8-al#L97) — `Utf8.is_valid(ascii) && Utf8.is_valid(utf8_ok) && !Utf8.is_valid(surrogate) && !Utf8.is_valid(overlong)`

### [Utf8.is_continuation](https://g-cqd.github.io/al/fr/api/al-std-text-utf8#utf8-is-continuation)

method 1 ensures ☑ FormalSAT PROVEN (1)

```al
pub fun is_continuation(_ b: u8) -> bool
```

Definition: [text/utf8.al:11](https://g-cqd.github.io/al/fr/api/source/text-utf8-al#L11)· [GitHub L11](https://github.com/g-cqd/al/blob/main/stdlib/text/utf8.al#L11)

Returns `true` when `b` is a valid UTF-8 continuation byte (`10xxxxxx`).

Referenced by (3)

- [text/utf8.al:27](https://g-cqd.github.io/al/fr/api/source/text-utf8-al#L27) — `if !Utf8.is_continuation(b1) || !Utf8.is_continuation(b2) { return false }`
- [text/utf8.al:34](https://g-cqd.github.io/al/fr/api/source/text-utf8-al#L34) — `if !Utf8.is_continuation(b1) || !Utf8.is_continuation(b2) || !Utf8.is_continuation(b3) { return false }`
- [text/utf8.al:53](https://g-cqd.github.io/al/fr/api/source/text-utf8-al#L53) — `if w == 2 { return Utf8.is_continuation(bytes\[i + 1\]) ? 2 : 0 }`

### [Utf8.is_ascii_byte](https://g-cqd.github.io/al/fr/api/al-std-text-utf8#utf8-is-ascii-byte)

method 1 ensures ☑ FormalSAT PROVEN (1)

```al
pub fun is_ascii_byte(_ b: u8) -> bool
```

Definition: [text/utf8.al:19](https://g-cqd.github.io/al/fr/api/source/text-utf8-al#L19)· [GitHub L19](https://github.com/g-cqd/al/blob/main/stdlib/text/utf8.al#L19)

Returns `true` when `b` is a 7-bit ASCII byte (`0xxxxxxx`).

### [Utf8.is_valid](https://g-cqd.github.io/al/fr/api/al-std-text-utf8#utf8-is-valid)

method ☑ FormalSAT VERIFIED

```al
pub fun is_valid(_ bytes: Span<u8>) -> bool
```

Definition: [text/utf8.al:59](https://g-cqd.github.io/al/fr/api/source/text-utf8-al#L59)· [GitHub L59](https://github.com/g-cqd/al/blob/main/stdlib/text/utf8.al#L59)

Validates an entire byte span as strict RFC 3629 UTF-8 using a 16-byte `Simd16<u8>` ASCII fast-path.

Referenced by (1)

- [text/utf8.al:97](https://g-cqd.github.io/al/fr/api/source/text-utf8-al#L97) — `Utf8.is_valid(ascii) && Utf8.is_valid(utf8_ok) && !Utf8.is_valid(surrogate) && !Utf8.is_valid(overlong)`

[Previous Module al.std.net.tcp](https://g-cqd.github.io/al/fr/api/al-std-net-tcp) [Next Module al.std.testing.assert](https://g-cqd.github.io/al/fr/api/al-std-testing-assert)

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

Sur cette page

1. [Utf8](https://g-cqd.github.io/al/fr/api/al-std-text-utf8#utf8)
2. [Utf8.is_continuation](https://g-cqd.github.io/al/fr/api/al-std-text-utf8#utf8-is-continuation)
3. [Utf8.is_ascii_byte](https://g-cqd.github.io/al/fr/api/al-std-text-utf8#utf8-is-ascii-byte)
4. [Utf8.is_valid](https://g-cqd.github.io/al/fr/api/al-std-text-utf8#utf8-is-valid)
