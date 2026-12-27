---
title: "Basics & Types"
summary: "Bindings, packed wire headers, fixed-width integers, checked vs wrapping arithmetic, Str, Span<T>, and explicit casts in VeriGate."
order: 7
part: "Language Fundamentals"
---

`al` is statically and strongly typed. Every value has a known layout at compile time, numeric conversions are always explicit, and overflow semantics are never ambiguous.

## Bindings & Constants

- **`let`** declares an immutable binding (`let maxMtu: usize = 1_500`).
- **`var`** declares a mutable local binding (`var offset: usize = 0`).
- **`static let`** on a `struct` defines module-level or type-scoped constants, and **`packed struct`** pins exact wire layouts with zero padding:

<!-- al:snippet docs/snippets/verigate_03_types.al#wire_limits -->
```al
@packed(be) pub struct WireHeader {
    pub let version: u8
    pub let flags: u8
    pub let streamId: u32
    pub let payloadLen: u16
}

pub struct VeriGateLimits {
    /// Maximum frame size in bytes (64 KiB).
    pub static let maxFrameBytes: usize = 65_536
    /// Default idle session timeout in milliseconds.
    pub static let keepAliveMs: u64 = 30_000
}
```

## Numeric Types

| Family | Types | Notes |
| --- | --- | --- |
| Unsigned integers | `u8`, `u16`, `u32`, `u64`, `u128`, `usize` | Fixed-width; `usize` matches `Target.pointerBits` |
| Signed integers | `i8`, `i16`, `i32`, `i64`, `i128`, `isize` | Two's complement |
| Floating point | `f32`, `f64` | IEEE 754 binary32 / binary64 |
| Booleans | `bool` | Strictly `true` or `false` (no implicit integer truthiness) |

Integer literals support underscores for readability and decimal, hex (`0x`), binary (`0b`), and octal (`0o`) prefixes:

<!-- al:snippet docs/snippets/verigate_03_types.al#literals -->
```al
let magicMask: u32 = 0x10_0000
let wireFlags: u8 = 0b1010_0101
let socketPerms: u32 = 0o755
let mtuBudget: u64 = 1_000_000
```

## Checked vs. Wrapping Arithmetic

Standard operators (`+`, `-`, `*`, `/`, `%`) express checked arithmetic verified by `al verify` and guarded against undefined overflow. When `VeriGate` intentionally computes two's-complement wraparound (hashing, ring-buffer indices, PRNGs), use the explicit wrapping operators `+%`, `-%`, and `*%`:

<!-- al:snippet docs/snippets/verigate_03_types.al#fnv1a_step -->
```al
pub fun fnv1aStep(_ hash: u64, byte: u8) -> u64 {
    (hash ^ (byte as u64)) *% 0x0000_0100_0000_01B3
}
```

## Explicit Conversions (`as`)

`al` never silently widens or narrows numbers across types. Use `as` to make every conversion visible:

<!-- al:snippet docs/snippets/verigate_03_types.al#explicit_cast -->
```al
let wideSeq: u64 = 1024
let shortSeq = wideSeq as u32
```

## Strings (`Str`) & Byte Slices (`Span<T>`)

- **`Str`** is an immutable, NUL-terminated UTF-8 slice (`let proto: Str = "verigate/1"`). String literals support `"\(expr)"` interpolation, raw strings `#"..."#`, multiline `"""..."""`, and byte-slice literals `b"VG1"` (`Span<u8>`).
- **`Span<T>`** is a borrowed `(ptr, count)` slice with bounds-checked indexing `xs[i]`, stack allocation via `Span<T>(stack: N)`, and `.rawPtr` (`*T`) when interfacing with low-level routines:

<!-- al:snippet docs/snippets/verigate_03_types.al#sum_bytes -->
```al
pub fun sumFrameBytes(_ data: Span<u8>) -> u64 {
    var acc: u64 = 0
    for i in 0..data.count {
        acc = acc +% (data[i] as u64)
    }
    acc
}
```

## Type Aliases & Return Structs

Use `type` aliases for domain clarity (`pub type StreamId = u32`) and named `struct` return values instead of positional tuples:

<!-- al:snippet docs/snippets/verigate_03_types.al#chunk_split -->
```al
pub type StreamId = u32

pub struct ChunkSplit {
    pub let fullChunks: u64
    pub let remainderBytes: u64
}

pub fun splitChunks(_ totalBytes: u64, chunkSize: u64) -> ChunkSplit
spec {
    requires chunkSize != 0
} {
    ChunkSplit(fullChunks: totalBytes / chunkSize, remainderBytes: totalBytes % chunkSize)
}
```
