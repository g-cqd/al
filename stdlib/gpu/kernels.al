/// Reference scalar kernel specifications (`GpuKernels`) verified by `FormalSAT` for GPU parity testing.
mod al.std.gpu.kernels

/// Scalar reference specifications for Apple Silicon Metal compute kernels.
pub struct GpuKernels {
    /// Elementwise `u32` vector addition (`out[i] = a[i] +% b[i]`).
    target(scalar)
    pub fun vec_add_u32(_ a: Span<u32>, _ b: Span<u32>, mut out: Span<u32>)
    spec {
        requires a.count == b.count
        requires out.count == a.count
    } {
        for i in 0..a.count {
            out[i] = a[i] +% b[i]
        }
    }

    /// Fused multiply-add (`out[i] = a[i] *% scale +% b[i]`).
    target(scalar)
    pub fun fma_u32(_ a: Span<u32>, _ b: Span<u32>, scale: u32, mut out: Span<u32>)
    spec {
        requires a.count == b.count
        requires out.count == a.count
    } {
        for i in 0..a.count {
            out[i] = (a[i] *% scale) +% b[i]
        }
    }
}

suite "GpuKernels" {
    test "vec_add_u32 and fma_u32 scalar reference specifications" {
        var a: Span<u32> = StackBuf.alloc_u32(4)
        var b: Span<u32> = StackBuf.alloc_u32(4)
        var out: Span<u32> = StackBuf.alloc_u32(4)
        for i in 0..4 {
            a[i] = (i as u32) + 1
            b[i] = ((i as u32) + 1) * 10
        }
        GpuKernels.vec_add_u32(a, b, mut out)
        let add_ok: bool = out[0] == 11 && out[3] == 44
        GpuKernels.fma_u32(a, b, scale: 3, mut out)
        add_ok && out[0] == 13 && out[3] == 52
    }
}
