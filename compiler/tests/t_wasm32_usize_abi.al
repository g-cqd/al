/// Regression test for Wave 43 `t803`: `wasm32` `@export("C")` `usize` / `isize` ABI (`i32`, zero JS `BigInt`).
proven mod t_wasm32_usize_abi

/// Exported `Span<u32>` + `usize` kernel: on `wasm32`, `xs_len`, `out_cap`, and return `usize` all lower to native `i32`.
@export("al_t803_sum_u32")
pub fun sumU32(_ xs: Span<u32>, _ out: inout Span<u32>) -> usize
spec { effects no_alloc, no_recursion } {
    var acc: usize = 0
    for i in 0..xs.count {
        acc +%= xs[i] as usize
    }
    if out.count > 0 { out[0] = acc as u32 }
    acc
}

/// Direct C-ABI `usize` + `u64` mix: on `wasm32`, `n` & return `usize` are `i32` while `u64` stays `i64`.
@export("C")
pub fun al_t803_usize_add(_ n: usize, _ delta: usize, _ mask: u64) -> usize
spec { effects no_alloc, no_recursion } {
    (n +% delta) & ((mask & 0xFFFF_FFFF) as usize)
}

/// Named export wrapping scalar `usize` params and return value.
@export("al_t803_scale_usize")
pub fun scaleUsize(_ count: usize, _ stride: usize) -> usize
spec { effects no_alloc, no_recursion } {
    count *% stride
}

suite "t_wasm32_usize_abi — Native & WASM32 usize ABI parity" {
    test "exported usize and Span kernels compute exact results on native hosts" {
        var xs = Span<u32>(stack: 4)
        xs[0] = 10
        xs[1] = 20
        xs[2] = 30
        xs[3] = 40
        var out = Span<u32>(stack: 2)
        expect(sumU32(xs, &out) == 100)
        expect(out[0] == 100)
        expect(al_t803_usize_add(40, 2, 0xFF) == 42)
        expect(scaleUsize(12, 8) == 96)
    }
}
