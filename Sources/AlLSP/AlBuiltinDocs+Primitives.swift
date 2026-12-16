extension AlBuiltinDocs {
    /// Built-in scalar primitive types (grammar-level types without `.al` declarations).
    static let primitiveEntries: [Entry] = [
        Entry(
            name: "u8",
            signature: "u8",
            summary: "8-bit unsigned integer (`0 ... 255`); use `+%`/`-%`/`*%` for modular wrapping."
        ),
        Entry(
            name: "u16",
            signature: "u16",
            summary: "16-bit unsigned integer (`0 ... 65535`)."
        ),
        Entry(
            name: "u32",
            signature: "u32",
            summary: "32-bit unsigned integer (`0 ... 4_294_967_295`)."
        ),
        Entry(
            name: "u64",
            signature: "u64",
            summary: "64-bit unsigned integer."
        ),
        Entry(
            name: "u128",
            signature: "u128",
            summary: "128-bit unsigned integer (16-byte aligned)."
        ),
        Entry(
            name: "usize",
            signature: "usize",
            summary: "Pointer-sized unsigned integer used for `Span` indices, counts, and byte lengths."
        ),
        Entry(
            name: "i32",
            signature: "i32",
            summary: "32-bit signed two's-complement integer (standard `main() -> i32` exit code type)."
        ),
        Entry(
            name: "i64",
            signature: "i64",
            summary: "64-bit signed two's-complement integer."
        ),
        Entry(
            name: "f32",
            signature: "f32",
            summary: "IEEE-754 single-precision floating-point scalar."
        ),
        Entry(
            name: "f64",
            signature: "f64",
            summary: "IEEE-754 double-precision floating-point scalar."
        ),
        Entry(
            name: "bool",
            signature: "bool",
            summary: "Boolean truth value (`true` or `false`)."
        ),
        Entry(
            name: "Str",
            signature: "Str",
            summary: "Immutable UTF-8 string view (C-ABI null-terminated pointer for literals and FFI)."
        )
    ]
}
