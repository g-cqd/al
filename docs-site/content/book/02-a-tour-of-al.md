---
title: "Tour 1: Values, Expressions & Safe Arithmetic"
summary: "Guided Tour Part 1 of 5 — let/var bindings, explicit widths, 0x/0b/0o radix literals, raw strings #\"...\"#, checked vs wrapping arithmetic, and Span<T> in VeriGate."
order: 2
part: "Guided Tour"
---

Welcome to the **5-Part Guided Tour of `al`**. Rather than cramming the whole language into one page, this tour walks through every major feature of `al` across five focused stops — all inside our connected **`VeriGate`** zero-trust packet gateway:

1. **Tour 1 (this page):** Values, Expressions & Safe Arithmetic
2. **[Tour 2](/book/02b-tour-control-and-loops/):** Control Flow, Exhaustive `switch` & Bounded Loops
3. **[Tour 3](/book/02c-tour-data-and-objects/):** Data & Non-Class Object Model (`struct`, `linear`, `Box<T>`, `ObjectPool<T>`)
4. **[Tour 4](/book/02d-tour-contracts-and-reflection/):** Formal Contracts, `reflect.*`, Transitive `effects io.*` & `@budget`
5. **[Tour 5](/book/02e-tour-meta-concurrency-systems/):** Metaprogramming (`@derive`, `@propertyWrapper`, `@resultBuilder`, `#macro`), Actors, SIMD & Targets

## What This Stop Covers

- **Immutable by default (`let`) vs mutable (`var`)** with explicit fixed-width types (`u8`, `u32`, `u64`, `usize`, `i64`, `f32`, `bool`).
- **Readable numeric literals in every base:** decimal underscores (`1_048_576`), hex (`0x10_0000`), binary (`0b1010_0101`), and octal (`0o755`).
- **Raw strings (`#"..."#`) & byte slices (`b"VG1"`):** write JSON or regexes without backslash escaping; `al format` preserves raw strings verbatim.
- **Checked vs. wrapping arithmetic:** `+`, `-`, `*`, `/` are verified against overflow and division-by-zero; `+%`, `-%`, `*%` explicitly opt into modular two's-complement wraparound for hashing and ring indices.
- **`Span<T>`:** bounds-checked `(ptr, count)` slice with zero hidden heap allocation.

## Live `VeriGate` Example

<!-- al:snippet docs/snippets/verigate_tour_01_values.al#tour1_values -->
```al
proven mod verigate.tour.values

/// Computes a checked total frame allocation size from header and chunk count.
pub fun computeFrameBytes(_ chunks: u32) -> u32
spec {
    requires chunks <= 1024
    ensures  result <= 16_384
} {
    let headerBytes: u32 = 16
    var count: u32 = chunks
    count += 0
    headerBytes * count
}

/// Explicit wrapping FNV-1a mix (`+%` / `*%`) for streaming packet digests.
pub fun digestBytes(_ data: Span<u8>) -> u64 {
    var h: u64 = 0xCBF2_9CE4_8422_2325
    for i in 0..data.count {
        h = (h ^ (data[i] as u64)) *% 0x0000_0100_0000_01B3
    }
    h
}

test "Tour 1: radix literals, raw strings, checked vs wrapping math & Span<u8>" {
    let mtuMask: u32 = 0x10_0000
    let wireFlags: u8 = 0b1010_0101
    let socketMode: u32 = 0o755
    let rawJson: Span<u8> = #"{"gate":"verigate","ok":true}"#

    expect(mtuMask == 1_048_576 && wireFlags == 165 && socketMode == 493)
    expect(rawJson.count == 29 && rawJson[0] == '{' && rawJson[28] == '}')
    expect(computeFrameBytes(4) == 64)
    expect(digestBytes(b"VG1") != 0)
}
```

## Key Takeaways

- **No silent conversions:** converting `data[i]` (`u8`) to `u64` requires an explicit `as u64` cast.
- **Proof-checked arithmetic:** `computeFrameBytes` proves `headerBytes * count <= 16_384` statically from `requires chunks <= 1024`, eliminating runtime overflow ambiguity.
- **Continue to [Tour 2: Control Flow, Exhaustive `switch` & Bounded Loops](/book/02b-tour-control-and-loops/)** (or jump directly to [Basics & Types](/book/03-basics-and-types/) for the deep dive).
