/// Reference scalar kernel specifications (`GpuKernels`) verified by `FormalSAT` for GPU parity testing.
mod al.std.gpu.kernels

/// Scalar reference specifications for Apple Silicon Metal compute kernels.
pub struct GpuKernels {
    /// Elementwise `u32` vector addition (`out[i] = a[i] +% b[i]`).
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

    /// Fused multiply-add (`out[i] = a[i] *% scale +% b[i]`).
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
}
