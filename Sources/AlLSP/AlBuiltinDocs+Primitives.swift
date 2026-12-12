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
            name: "StackBuf",
            signature: "intrinsic struct StackBuf",
            summary: "Fast stack-allocated scratch `Span` (`alloca`), zero heap overhead.",
            example: "var tmp: Span<u8> = StackBuf.alloc(64)"
        ),
        Entry(
            name: "alloc",
            owner: "StackBuf",
            signature: "StackBuf.alloc(_ count: usize) -> Span<u8>",
            summary: "Allocates `count` stack bytes as `Span<u8>`.",
            params: ["count: usize"]
        ),
        Entry(
            name: "alloc_u64",
            owner: "StackBuf",
            signature: "StackBuf.alloc_u64(_ count: usize) -> Span<u64>",
            summary: "Allocates `count` 64-bit words on the stack as `Span<u64>`.",
            params: ["count: usize"]
        ),
        Entry(
            name: "HeapBuf",
            signature: "intrinsic struct HeapBuf",
            summary:
                "Direct heap (`calloc`/`free`) and page-aligned anonymous VM (`mmap`/`munmap` with volatile wipe) buffer allocator."
        ),
        Entry(
            name: "alloc",
            owner: "HeapBuf",
            signature: "HeapBuf.alloc(_ count: usize) -> Span<u8>",
            summary: "Allocates zeroed heap bytes (`calloc`). Release with `HeapBuf.free(buf)`.",
            params: ["count: usize"]
        ),
        Entry(
            name: "alloc_u64",
            owner: "HeapBuf",
            signature: "HeapBuf.alloc_u64(_ count: usize) -> Span<u64>",
            summary: "Allocates zeroed `u64` words on the heap. Release with `HeapBuf.free_u64(buf)`.",
            params: ["count: usize"]
        ),
        Entry(
            name: "free",
            owner: "HeapBuf",
            signature: "HeapBuf.free(_ buf: Span<u8>)",
            summary: "Releases a `Span<u8>` allocated by `HeapBuf.alloc`.",
            params: ["buf: Span<u8>"]
        ),
        Entry(
            name: "free_u64",
            owner: "HeapBuf",
            signature: "HeapBuf.free_u64(_ buf: Span<u64>)",
            summary: "Releases a `Span<u64>` allocated by `HeapBuf.alloc_u64`.",
            params: ["buf: Span<u64>"]
        ),
        Entry(
            name: "mmap_u64",
            owner: "HeapBuf",
            signature: "HeapBuf.mmap_u64(_ words: usize) -> Span<u64>",
            summary:
                "Maps page-aligned anonymous memory (`MAP_PRIVATE | MAP_ANON`) for arenas or cryptographic working sets.",
            params: ["words: usize"]
        ),
        Entry(
            name: "munmap_u64",
            owner: "HeapBuf",
            signature: "HeapBuf.munmap_u64(_ buf: Span<u64>)",
            summary:
                "Zeroes mapped pages with non-eliminable volatile `memset` and immediately returns pages to the OS via `munmap`.",
            params: ["buf: Span<u64>"]
        )
    ]
}
