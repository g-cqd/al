/// Reference scalar kernel specifications (`GPUKernels`) verified by `FormalSAT` for GPU parity testing.
proven mod al.std.platform.gpu.kernels

/// Scalar reference specifications for Apple Silicon Metal compute kernels.
pub struct GPUKernels: Sendable {
    /// Elementwise `u32` vector addition (`out[i] = a[i] +% b[i]`).
    ///
    /// ```al
    /// var a: Span<u32> = Span<u32>(capacity: 2)
    /// var b: Span<u32> = Span<u32>(capacity: 2)
    /// var out: Span<u32> = Span<u32>(capacity: 2)
    /// a[0] = 3
    /// a[1] = 7
    /// b[0] = 4
    /// b[1] = 8
    /// GPUKernels.vectorAddU32(a, b, &out)
    /// out[0] == 7 && out[1] == 15
    /// ```
    target(scalar)
    pub static fun vectorAddU32(_ a: Span<u32>, _ b: Span<u32>, out: inout Span<u32>)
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
    pub static fun fmaU32(_ a: Span<u32>, _ b: Span<u32>, scale: u32, out: inout Span<u32>)
    spec {
        requires a.count == b.count
        requires out.count == a.count
    } {
        for i in 0..a.count {
            out[i] = (a[i] *% scale) +% b[i]
        }
    }
}

suite "GPUKernels" {
    test "vec_add_u32 and fma_u32 scalar reference specifications" {
        var a = Span<u32>(capacity: 4)
        var b = Span<u32>(capacity: 4)
        var out = Span<u32>(capacity: 4)
        for i in 0..4 {
            a[i] = (i as u32) + 1
            b[i] = ((i as u32) + 1) * 10
        }
        GPUKernels.vectorAddU32(a, b, &out)
        let addValid: bool = out[0] == 11 && out[3] == 44
        GPUKernels.fmaU32(a, b, scale: 3, &out)
        expect(addValid)
        expect(out[0] == 13)
        expect(out[3] == 52)
    }
}
