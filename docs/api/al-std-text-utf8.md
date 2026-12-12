# al.std.text.utf8 · API · al

> API documentation for al.std.text.utf8 (4 symbols) in text/utf8.al.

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

1. [Utf8](https://g-cqd.github.io/al/api/al-std-text-utf8#utf8)
2. [Utf8.is_continuation](https://g-cqd.github.io/al/api/al-std-text-utf8#utf8-is_continuation)
3. [Utf8.is_ascii_byte](https://g-cqd.github.io/al/api/al-std-text-utf8#utf8-is_ascii_byte)
4. [Utf8.is_valid](https://g-cqd.github.io/al/api/al-std-text-utf8#utf8-is_valid)

1. [Home](https://g-cqd.github.io/al/)
2. [API](https://g-cqd.github.io/al/api)
3. al.std.text.utf8

TEXT · safe · 4 SYMBOLS

## al.std.text.utf8

Source: [`text/utf8.al`](https://g-cqd.github.io/al/api/source/text-utf8-al) · [View text/utf8.al on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/text/utf8.al)

## Utf8 {#utf8}

`struct`

```al
public struct Utf8
```

**Definition:** [`text/utf8.al:8`](/api/source/text-utf8-al#L8) · [GitHub `L8`](https://github.com/g-cqd/al/blob/main/stdlib/text/utf8.al#L8)

SIMD-accelerated RFC 3629 UTF-8 validator & ASCII fast-path scanner in pure `al`.

Uses 128-bit `Simd16<u8>` chunks (`(chunk & 0x80).all_zero()`) to validate 16 ASCII bytes
per cycle, falling back to exact RFC 3629 multi-byte rules (rejecting overlong sequences,
UTF-16 surrogates `U+D800..U+DFFF`, and codepoints `> U+10FFFF`).

**Referenced by (8):**

- [`text/utf8.al:26`](/api/source/text-utf8-al#L26) — `if !Utf8.is_continuation(b1) || !Utf8.is_continuation(b2) { return false }`
- [`text/utf8.al:33`](/api/source/text-utf8-al#L33) — `if !Utf8.is_continuation(b1) || !Utf8.is_continuation(b2) || !Utf8.is_continuation(b3) { return false }`
- [`text/utf8.al:49`](/api/source/text-utf8-al#L49) — `let w: usize = Utf8.expected_width(b0)`
- [`text/utf8.al:52`](/api/source/text-utf8-al#L52) — `if w == 2 { return Utf8.is_continuation(bytes[i + 1]) ? 2 : 0 }`
- [`text/utf8.al:53`](/api/source/text-utf8-al#L53) — `if w == 3 { return Utf8.validate_3byte(b0, bytes[i + 1], bytes[i + 2]) ? 3 : 0 }`
- [`text/utf8.al:54`](/api/source/text-utf8-al#L54) — `Utf8.validate_4byte(b0, bytes[i + 1], bytes[i + 2], bytes[i + 3]) ? 4 : 0`
- [`text/utf8.al:69`](/api/source/text-utf8-al#L69) — `let step: usize = Utf8.sequence_len(bytes, at: i)`
- [`text/utf8.al:96`](/api/source/text-utf8-al#L96) — `Utf8.is_valid(ascii) && Utf8.is_valid(utf8_ok) && !Utf8.is_valid(surrogate) && !Utf8.is_valid(overlong)`

---

### Utf8.is_continuation {#utf8-is_continuation}

`method` · `1 ensures` · **☑ FormalSAT PROVEN (1)**

```al
fun Utf8.is_continuation(b: named(name: "u8", args: [])) -> named(name: "bool", args: [])
```

**Definition:** [`text/utf8.al:10`](/api/source/text-utf8-al#L10) · [GitHub `L10`](https://github.com/g-cqd/al/blob/main/stdlib/text/utf8.al#L10)

Returns `true` when `b` is a valid UTF-8 continuation byte (`10xxxxxx`).

**Referenced by (3):**

- [`text/utf8.al:26`](/api/source/text-utf8-al#L26) — `if !Utf8.is_continuation(b1) || !Utf8.is_continuation(b2) { return false }`
- [`text/utf8.al:33`](/api/source/text-utf8-al#L33) — `if !Utf8.is_continuation(b1) || !Utf8.is_continuation(b2) || !Utf8.is_continuation(b3) { return false }`
- [`text/utf8.al:52`](/api/source/text-utf8-al#L52) — `if w == 2 { return Utf8.is_continuation(bytes[i + 1]) ? 2 : 0 }`

---

### Utf8.is_ascii_byte {#utf8-is_ascii_byte}

`method` · `1 ensures` · **☑ FormalSAT PROVEN (1)**

```al
fun Utf8.is_ascii_byte(b: named(name: "u8", args: [])) -> named(name: "bool", args: [])
```

**Definition:** [`text/utf8.al:18`](/api/source/text-utf8-al#L18) · [GitHub `L18`](https://github.com/g-cqd/al/blob/main/stdlib/text/utf8.al#L18)

Returns `true` when `b` is a 7-bit ASCII byte (`0xxxxxxx`).

---

### Utf8.is_valid {#utf8-is_valid}

`method` · **☑ FormalSAT VERIFIED**

```al
fun Utf8.is_valid(bytes: named(name: "Span", args: [AlParse.TypeExpr.named(name: "u8", args: [])])) -> named(name: "bool", args: [])
```

**Definition:** [`text/utf8.al:58`](/api/source/text-utf8-al#L58) · [GitHub `L58`](https://github.com/g-cqd/al/blob/main/stdlib/text/utf8.al#L58)

Validates an entire byte span as strict RFC 3629 UTF-8 using a 16-byte `Simd16<u8>` ASCII fast-path.

**Referenced by (1):**

- [`text/utf8.al:96`](/api/source/text-utf8-al#L96) — `Utf8.is_valid(ascii) && Utf8.is_valid(utf8_ok) && !Utf8.is_valid(surrogate) && !Utf8.is_valid(overlong)`

---

[al](https://g-cqd.github.io/al/) [Guides](https://g-cqd.github.io/al/guides) [API](https://g-cqd.github.io/al/api) [Architecture](https://g-cqd.github.io/al/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

On this page

1. [Utf8](https://g-cqd.github.io/al/api/al-std-text-utf8#utf8)
2. [Utf8.is_continuation](https://g-cqd.github.io/al/api/al-std-text-utf8#utf8-is_continuation)
3. [Utf8.is_ascii_byte](https://g-cqd.github.io/al/api/al-std-text-utf8#utf8-is_ascii_byte)
4. [Utf8.is_valid](https://g-cqd.github.io/al/api/al-std-text-utf8#utf8-is_valid)
