---
title: "Basics and Types"
summary: "Bindings, fixed-width integers, checked vs wrapping arithmetic, floating-point numbers, strings, spans, value structs, and type aliases."
order: 3
part: "Language Guide"
---

`al` favors explicit, predictable machine representations. Every type has a well-defined size, alignment, and overflow contract across macOS, iOS, Linux, and WebAssembly.

## Bindings: `let`, `var`, and `static let`

- **`let`** declares an immutable local binding or struct field.
- **`var`** declares a mutable local binding or struct field.
- **`pub static let`** (or `private static let`) declares a compile-time constant on a type. Constants are folded directly into LLVM IR and C11 output and surfaced as first-class entries in `al doc`.

<!-- al:snippet docs/snippets/book_03_basics.al#http_limits -->
```al
pub struct HttpLimits {
    /// Maximum header block size in bytes (64 KiB).
    pub static let maxHeaderBytes: usize = 65_536
    /// Default keep-alive timeout in milliseconds.
    pub static let keepAliveMs: u64 = 30_000
}
```

Boolean constants built from compile-time `Target` facts (such as `pub static let isApple: bool = Target.os != .linux`) can be used directly in `if` conditions to select platform code at compile time — see [Systems, SIMD & Multi-Target](/book/09-systems-simd-and-targets/).

## Fixed-Width Integers

| Type | Width | Range | Notes |
| --- | --- | --- | --- |
| `u8`, `u16`, `u32`, `u64`, `u128` | 8–128 bits | `0 .. 2^N - 1` | Unsigned fixed-width integers |
| `i8`, `i16`, `i32`, `i64`, `i128` | 8–128 bits | `-2^(N-1) .. 2^(N-1) - 1` | Two's-complement signed integers |
| `usize`, `isize` | Pointer width (`Target.pointerBits`) | 32-bit or 64-bit | Used for lengths, offsets, and `Span<T>` indexing |

Integer literals support underscores for readability and decimal, hex (`0x`), binary (`0b`), and octal (`0o`) prefixes:

<!-- al:snippet docs/snippets/book_03_basics.al#literals -->
```al
let mask: u32 = 0x10_0000
let flags: u8 = 0b1010_0101
let mode: u32 = 0o755
let budget: u64 = 1_000_000
```

## Checked vs. Wrapping Arithmetic

Standard operators (`+`, `-`, `*`, `/`, `%`) represent checked arithmetic; pair them with `spec` contracts in `proven` modules to document and verify domain bounds (see `docs/SOUNDNESS_RECORD.md` for current implicit-obligation coverage).

When modular two's-complement wraparound is intentional (hashes, ring counters, cryptography), use explicit wrapping operators:

| Checked | Wrapping | Semantics |
| --- | --- | --- |
| `a + b` | `a +% b` | Addition (wrapping is `mod 2^N`) |
| `a - b` | `a -% b` | Subtraction (wrapping is `mod 2^N`) |
| `a * b` | `a *% b` | Multiplication (wrapping is `mod 2^N`) |

<!-- al:snippet docs/snippets/book_03_basics.al#fnv1a_step -->
```al
pub fun fnv1aStep(_ hash: u64, byte: u8) -> u64 {
    (hash ^ (byte as u64)) *% 0x0000_0100_0000_01B3
}
```

Implicit lossy conversions are rejected by the type checker. Always convert explicitly with `as`:

<!-- al:snippet docs/snippets/book_03_basics.al#explicit_cast -->
```al
let wide: u64 = 1024
let narrow = wide as u32
```

## Floating-Point Numbers & Booleans

- **`f32`** (IEEE 754 binary32) and **`f64`** (IEEE 754 binary64).
- Use `al.std.math.float_math` (`FloatMath.sanitize`, `FloatMath.clamp`, `FloatMath.isFinite`) at trust boundaries to defend against `NaN` and `±Inf`.
- **`bool`** accepts only `true` or `false`. Logical `&&` and `||` strictly require `bool` operands (never integers) and short-circuit left-to-right.

## Strings (`Str`) and Borrowed Slices (`Span<T>`)

- **`Str`** is an immutable UTF-8 string slice (compile-time `.count` is available on string literals; use `Span<u8>` or `String` for dynamic byte buffers). Triple-quoted `"""..."""` literals support multi-line text.
- **`Span<T>`** is a zero-allocation borrowed view `(pointer, count)` over contiguous memory with bounds-checked indexing (`xs[i]`, `xs.count`).

<!-- al:snippet docs/snippets/book_03_basics.al#sum_bytes -->
```al
pub fun sumBytes(_ data: Span<u8>) -> u64 {
    var acc: u64 = 0
    for i in 0..data.count {
        acc = acc +% (data[i] as u64)
    }
    acc
}
```

## Value Structs & Type Aliases (`type`)

Return multiple values cleanly with lightweight stack-allocated value structs, or declare named aliases with `type`:

<!-- al:snippet docs/snippets/book_03_basics.al#div_rem -->
```al
pub type PixelCoord = i32

pub struct DivRem {
    pub let quotient: u64
    pub let remainder: u64
}

pub fun divRem(_ a: u64, by b: u64) -> DivRem
spec {
    requires b != 0
} {
    DivRem(quotient: a / b, remainder: a % b)
}
```
