/// E2E Regression Suite — BSOTA-9 P0-3 Zero-Copy `@export("C")` `Span<T>`, `inout Span<T>`,
/// and `inout OutputRawSpan` Trampolines with NULL/Alignment/Overflow/Disjoint Guards.
proven mod al.compiler.tests.t_ffi_zero_copy

use std.collections.output_span

@export("al_zc_dot_f32")
pub fun dotF32(_ a: Span<f32>, _ b: Span<f32>) -> f32
spec { effects no_alloc, no_recursion } {
    let n: usize = a.count <= b.count ? a.count : b.count
    var acc: f32 = 0.0
    for i in 0..n { acc += a[i] * b[i] }
    acc
}

@export("al_zc_scale_f32")
pub fun scaleF32(_ src: Span<f32>, _ dst: inout Span<f32>, scale: f32) -> usize
spec { effects no_alloc, no_recursion } {
    let n: usize = src.count <= dst.count ? src.count : dst.count
    for i in 0..n { dst[i] = src[i] * scale }
    dst = dst[0..n]
    n
}

@export("al_zc_pack_le32")
pub fun packLE32(_ v: u32, _ out: inout OutputRawSpan) -> bool
spec { effects no_alloc, no_recursion } {
    out.appendLE32(v)
}

@export("C")
pub fun al_zc_sum_u64(_ xs: Span<u64>) -> u64
spec { effects no_alloc, no_recursion } {
    var acc: u64 = 0
    for i in 0..xs.count { acc +%= xs[i] }
    acc
}

pub struct ZcKernels {
    @export("al_zc_axpy_f32")
    pub static fun axpy(_ x: Span<f32>, _ y: inout Span<f32>, alpha: f32)
    spec { effects no_alloc, no_recursion } {
        let n: usize = x.count <= y.count ? x.count : y.count
        for i in 0..n { y[i] = y[i] + alpha * x[i] }
        y = y[0..n]
    }
}

test "Zero-copy @export(\"C\") Span<T>, inout Span<T>, and inout OutputRawSpan trampolines" {
    var a = Span<f32>(stack: 4)
    var b = Span<f32>(stack: 4)
    var dst = Span<f32>(stack: 6)
    a[0] = 1.0
    a[1] = 2.0
    a[2] = 3.0
    a[3] = 4.0
    b[0] = 10.0
    b[1] = 20.0
    b[2] = 30.0
    b[3] = 40.0
    expect(dotF32(a, b) == 300.0)
    expect(al_zc_dot_f32(a.rawPtr, 4, b.rawPtr, 4) == 300.0)
    // Empty (NULL, 0) span is valid & zero-UB
    let nullF32: *f32 = unsafe { 0 as *f32 }
    expect(al_zc_dot_f32(nullF32, 0, b.rawPtr, 4) == 0.0)

    // inout Span<f32> writes back exact shrunk count into out_len
    var outLen = Span<usize>(stack: 1)
    let wrote: usize = al_zc_scale_f32(a.rawPtr, 4, dst.rawPtr, 6, outLen.rawPtr, scale: 2.5)
    expect(wrote == 4 && outLen[0] == 4)
    expect(dst[0] == 2.5 && dst[1] == 5.0 && dst[2] == 7.5 && dst[3] == 10.0)

    // NULL out_len pointer is safely ignored on void struct static export
    let nullUsize: *usize = unsafe { 0 as *usize }
    al_zc_axpy_f32(a.rawPtr, 4, dst.rawPtr, 4, nullUsize, alpha: 1.0)
    expect(dst[0] == 3.5 && dst[3] == 14.0)

    // inout OutputRawSpan writes packed bytes & reports exact written byte count
    var rawOut = Span<u8>(stack: 8)
    outLen[0] = 99
    let ok: bool = al_zc_pack_le32(0x1122_3344, rawOut.rawPtr, 8, outLen.rawPtr)
    expect(ok && outLen[0] == 4)
    expect(rawOut[0] == 0x44 && rawOut[1] == 0x33 && rawOut[2] == 0x22 && rawOut[3] == 0x11)

    // Same-name top-level @export("C") Span<u64> trampoline
    var words = Span<u64>(stack: 3)
    words[0] = 100
    words[1] = 200
    words[2] = 300
    expect(al_zc_sum_u64(words.rawPtr, 3) == 600)
}
