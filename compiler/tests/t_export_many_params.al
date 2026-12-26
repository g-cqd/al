/// E2E Regression Suite — `t711` High-Arity `@export("C")` Zero-Copy `Span<T>` & `inout Span<T>` Kernels.
///
/// Exercises 14-expanded-C-ABI-param (`5 Span<u32>` + `4 u32`) and 16-expanded-C-ABI-param
/// (`4 inout Span<u32>` + `1 Span<u32>` + `2 u32`) `@export` kernels under `--sanitize=all`.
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

test "14-expanded and 16-expanded C-ABI param @export kernels run cleanly under --sanitize=all" {
    var a = Span<u32>(stack: 4)
    var b = Span<u32>(stack: 4)
    var c = Span<u32>(stack: 4)
    var d = Span<u32>(stack: 4)
    var e = Span<u32>(stack: 4)
    for i in 0..4 {
        let v = (i +% 1) as u32
        a[i] = v
        b[i] = v *% 2
        c[i] = v *% 3
        d[i] = v *% 4
        e[i] = v *% 5
    }
    // Sum of (1+2+3+4+5)*(1+2+3+4) = 15 * 10 = 150, plus (10+20+30+40) = 100 -> 250
    let direct14: u64 = sum14CParams(a, b, c, d, e, 10, 20, 30, 40)
    expect(direct14 == 250)
    let c14: u64 = al_sum_14_cparams(a.rawPtr, 4, b.rawPtr, 4, c.rawPtr, 4, d.rawPtr, 4, e.rawPtr, 4, 10, 20, 30, 40)
    expect(c14 == 250)

    var o0 = Span<u32>(stack: 6)
    var o1 = Span<u32>(stack: 6)
    var o2 = Span<u32>(stack: 6)
    var o3 = Span<u32>(stack: 6)
    var l0 = Span<usize>(stack: 1)
    var l1 = Span<usize>(stack: 1)
    var l2 = Span<usize>(stack: 1)
    var l3 = Span<usize>(stack: 1)
    // src = [1, 2, 3, 4], scale = 2, bias = 5 -> base = [7, 9, 11, 13]
    // per elem sum = 4*base + 6 -> 34 + 42 + 50 + 58 = 184
    let c16: u64 = al_mix_16_cparams(o0.rawPtr, 6, l0.rawPtr, o1.rawPtr, 6, l1.rawPtr, o2.rawPtr, 6, l2.rawPtr, o3.rawPtr, 6, l3.rawPtr, a.rawPtr, 4, 2, 5)
    expect(c16 == 184)
    expect(l0[0] == 4 && l1[0] == 4 && l2[0] == 4 && l3[0] == 4)
    expect(o0[0] == 7 && o1[0] == 8 && o2[0] == 9 && o3[0] == 10)
    expect(o0[3] == 13 && o1[3] == 14 && o2[3] == 15 && o3[3] == 16)
}
