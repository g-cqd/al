extension AlBuiltinDocs {
    static let primitiveAndRuntimeEntries: [Entry] = [
        Entry(
            name: "Span",
            signature: "Span<T>",
            summary:
                "Bounds-checked non-owning slice `(ptr, len: usize)`. Loop indexing `a[i]` over `0..a.len` is proven in-bounds by `FormalSAT` (`span_index_in_bounds`)."
        ),
        Entry(
            name: "usize",
            signature: "primitive type usize",
            summary:
                "Pointer-sized unsigned integer (`i64` on arm64/x86_64; verified with portable 32-bit `QF_BV` bounds)."
        ),
        Entry(
            name: "u8",
            signature: "primitive type u8",
            summary:
                "8-bit unsigned integer (`0..=255`). Checked `+`/`-`/`*` by default; wrapping `+%`/`-%`/`*%` and saturating `+|`/`-|` available."
        ),
        Entry(
            name: "u32",
            signature: "primitive type u32",
            summary:
                "32-bit unsigned integer. Checked arithmetic verified overflow-free by `FormalSAT`; use `+%`, `-%`, `*%` for modular arithmetic."
        ),
        Entry(
            name: "u64",
            signature: "primitive type u64",
            summary:
                "64-bit unsigned integer. Checked arithmetic verified overflow-free by `FormalSAT`; use `+%`, `-%`, `*%` for modular arithmetic."
        ),
        Entry(
            name: "i32",
            signature: "primitive type i32",
            summary: "32-bit two's-complement signed integer."
        ),
        Entry(
            name: "i64",
            signature: "primitive type i64",
            summary: "64-bit two's-complement signed integer."
        ),
        Entry(
            name: "Str",
            signature: "primitive type Str",
            summary: "UTF-8 NUL-terminated string literal view lowered to LLVM `private unnamed_addr constant`."
        ),
        Entry(
            name: "init(stack:)",
            owner: "Span",
            signature: "Span<T>(stack: count) -> Span<T>",
            summary:
                "A zeroed span of `count` elements in the stack frame. `count` is a constant; the frame limit is 64 KiB.",
            example: "var tmp = Span<u8>(stack: 64)",
            params: ["stack count: usize"]
        ),
        Entry(
            name: "init(heap:)",
            owner: "Span",
            signature: "Span<T>(heap: count) -> Span<T>",
            summary: "A zeroed heap span of `count` elements, released when its scope ends.",
            params: ["heap count: usize"]
        ),
        Entry(
            name: "init(mapped:)",
            owner: "Span",
            signature: "Span<T>(mapped: count) -> Span<T>",
            summary:
                "Page-aligned anonymous memory (`MAP_PRIVATE | MAP_ANON`) for arenas or cryptographic working sets. Wiped and unmapped when its scope ends.",
            params: ["mapped count: usize"]
        ),
        Entry(
            name: "allocate",
            owner: "Span",
            signature: "Span<T>.allocate(count: usize) -> Span<T>",
            summary:
                "A zeroed heap span the function releases itself with `deallocate()`; the checker rejects leaks, double frees and uses after the release.",
            params: ["count: usize"]
        ),
        Entry(
            name: "deallocate",
            owner: "Span",
            signature: "span.deallocate()",
            summary: "Releases a span obtained from `Span<T>.allocate(count:)` in the same function."
        )
    ]
}
