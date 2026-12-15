internal import AlParse

extension Checker {
    /// The `StackBuf` and `HeapBuf` methods the code generators lower. Any other name used to type-check and then
    /// compile to nothing: `HeapBuf.realloc` produced a null buffer, and a misspelled `HeapBuf.munmapU64` silently
    /// skipped the unmap (and its wipe), leaking the mapping.
    static let bufferMethods: [String: Set<String>] = [
        "StackBuf": ["alloc", "alloc_u32", "alloc_f32", "alloc_u64", "alloc_i64", "alloc_f64"],
        "HeapBuf": [
            "alloc", "alloc_u32", "alloc_f32", "alloc_u64", "alloc_i64", "alloc_f64",
            "free", "free_u32", "free_f32", "free_u64", "free_i64", "free_f64", "mmap", "mmap_u64", "munmap",
            "munmap_u64"
        ]
    ]

    static func checkBufferMethod(_ callee: Expr, ctx: inout FunctionContext) {
        guard case .member(.ident(let base), let method) = callee, let known = bufferMethods[base],
            ctx.env[base] == nil, !known.contains(method)
        else { return }
        ctx.error("'\(base)' has no method '\(method)' (available: \(known.sorted().joined(separator: ", ")))")
    }
}
