mod al.std.gpu.kernels

/// Scalar reference specification for elementwise `u32` vector addition (`out[i] = a[i] +% b[i]`).
///
/// Shares the exact buffer contract used by Apple Silicon Metal compute shaders (`al_gpu_vec_add_u32`).
target(scalar)
pub fun vec_add_u32(_ a: Span<u32>, _ b: Span<u32>, mut out: Span<u32>)
spec {
    requires a.len == b.len
    requires out.len == a.len
} {
    for i in 0..a.len {
        out[i] = a[i] +% b[i]
    }
}

/// Scalar reference specification for fused multiply-add (`out[i] = a[i] *% scale +% b[i]`).
target(scalar)
pub fun fma_u32(_ a: Span<u32>, _ b: Span<u32>, scale: u32, mut out: Span<u32>)
spec {
    requires a.len == b.len
    requires out.len == a.len
} {
    for i in 0..a.len {
        out[i] = (a[i] *% scale) +% b[i]
    }
}
