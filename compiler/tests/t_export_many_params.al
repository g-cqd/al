/// E2E Regression Suite — `t711` + `t725` High-Arity `@export("C")` Zero-Copy `Span<T>` & `inout Span<T>` Kernels.
///
/// Exercises 14-expanded (`5 Span<u32>` + `4 u32`), 16-expanded (`4 inout Span<u32>` + `1 Span<u32>` + `2 u32`),
/// and 20-expanded (`6 Span<u32>` + `2 inout Span<u32>` + `2 u32`, using the 6-word `0xA1F0` binary IR header)
/// C-ABI `@export` kernels under `--sanitize=all` and `build-obj -O2`.
proven mod al.compiler.tests.t_export_many_params

@export("al_sum_14_cparams")
pub fun sum14CParams(
    _ a: Span<u32>, _ b: Span<u32>, _ c: Span<u32>, _ d: Span<u32>, _ e: Span<u32>,
    _ w0: u32, _ w1: u32, _ w2: u32, _ w3: u32
) -> u64
spec { effects no_alloc, no_recursion } {
    var acc = ((w0 +% w1) +% (w2 +% w3)) as u64
    let n: usize = a.count
    if b.count == n && c.count == n && d.count == n && e.count == n {
        for i in 0..n {
            acc +%= (a[i] as u64) +% (b[i] as u64) +% (c[i] as u64) +% (d[i] as u64) +% (e[i] as u64)
        }
    }
    acc
}

@export("al_mix_16_cparams")
pub fun mix16CParams(
    _ out0: inout Span<u32>, _ out1: inout Span<u32>, _ out2: inout Span<u32>, _ out3: inout Span<u32>,
    _ src: Span<u32>, _ scale: u32, _ bias: u32
) -> u64
spec { effects no_alloc, no_recursion } {
    let n: usize = src.count
    if out0.count < n || out1.count < n || out2.count < n || out3.count < n { return 0 }
    var total: u64 = 0
    for i in 0..n {
        let base: u32 = src[i] *% scale +% bias
        out0[i] = base
        out1[i] = base +% 1
        out2[i] = base +% 2
        out3[i] = base +% 3
        total +%= (out0[i] as u64) +% (out1[i] as u64) +% (out2[i] as u64) +% (out3[i] as u64)
    }
    out0 = out0[0..n]
    out1 = out1[0..n]
    out2 = out2[0..n]
    out3 = out3[0..n]
    total
}

@export("al_sum_20_cparams")
pub fun sum20CParams(
    _ s0: Span<u32>, _ s1: Span<u32>, _ s2: Span<u32>, _ s3: Span<u32>, _ s4: Span<u32>, _ s5: Span<u32>,
    _ dst0: inout Span<u32>, _ dst1: inout Span<u32>, _ mulK: u32, _ addK: u32
) -> u64
spec { effects no_alloc, no_recursion } {
    let n: usize = s0.count
    if s1.count != n || s2.count != n || s3.count != n || s4.count != n || s5.count != n { return 0 }
    if dst0.count < n || dst1.count < n { return 0 }
    var acc: u64 = 0
    for i in 0..n {
        let lo: u32 = (s0[i] +% s1[i] +% s2[i]) *% mulK
        let hi: u32 = (s3[i] +% s4[i] +% s5[i]) +% addK
        dst0[i] = lo
        dst1[i] = hi
        acc +%= (lo as u64) +% (hi as u64)
    }
    dst0 = dst0[0..n]
    dst1 = dst1[0..n]
    acc
}

test "14-expanded, 16-expanded, and 20-expanded C-ABI param @export kernels run cleanly under --sanitize=all" {
    var a = Span<u32>(stack: 4)
    var b = Span<u32>(stack: 4)
    var c = Span<u32>(stack: 4)
    var d = Span<u32>(stack: 4)
    var e = Span<u32>(stack: 4)
    var f = Span<u32>(stack: 4)
    for i in 0..4 {
        let v = (i +% 1) as u32
        a[i] = v
        b[i] = v *% 2
        c[i] = v *% 3
        d[i] = v *% 4
        e[i] = v *% 5
        f[i] = v *% 6
    }
    expect(sum14CParams(a, b, c, d, e, 10, 20, 30, 40) == 250)
    expect(al_sum_14_cparams(a.rawPtr, 4, b.rawPtr, 4, c.rawPtr, 4, d.rawPtr, 4, e.rawPtr, 4, 10, 20, 30, 40) == 250)

    var o0 = Span<u32>(stack: 6)
    var o1 = Span<u32>(stack: 6)
    var o2 = Span<u32>(stack: 6)
    var o3 = Span<u32>(stack: 6)
    var l0 = Span<usize>(stack: 1)
    var l1 = Span<usize>(stack: 1)
    var l2 = Span<usize>(stack: 1)
    var l3 = Span<usize>(stack: 1)
    let c16: u64 = al_mix_16_cparams(o0.rawPtr, 6, l0.rawPtr, o1.rawPtr, 6, l1.rawPtr, o2.rawPtr, 6, l2.rawPtr, o3.rawPtr, 6, l3.rawPtr, a.rawPtr, 4, 2, 5)
    expect(c16 == 184 && l0[0] == 4 && l3[0] == 4 && o0[0] == 7 && o3[3] == 16)

    // 20-expanded C-ABI params (6 Span<u32> + 2 inout Span<u32> + 2 u32 = 12 + 6 + 2 = 20):
    // lo[i] = (1+2+3)*(i+1)*3 = 18*(i+1) -> sum = 180; hi[i] = (4+5+6)*(i+1)+5 = 15*(i+1)+5 -> sum = 170; total = 350
    let c20: u64 = al_sum_20_cparams(
        a.rawPtr, 4, b.rawPtr, 4, c.rawPtr, 4, d.rawPtr, 4, e.rawPtr, 4, f.rawPtr, 4,
        o0.rawPtr, 6, l0.rawPtr, o1.rawPtr, 6, l1.rawPtr, 3, 5
    )
    expect(c20 == 350 && l0[0] == 4 && l1[0] == 4 && o0[0] == 18 && o0[3] == 72 && o1[0] == 20 && o1[3] == 65)
}
