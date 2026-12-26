/// E2E Regression Suite — `--sanitize=rtsan`, `--sanitize=fast` (PGSE), and RUP-Proof-Gated
/// `LLVMSetNUW` / `LLVMSetNSW` / `LLVMSetExact` / `LLVMSetIsInBounds` (`t619` + `t650`).
proven mod al.compiler.tests.t_rtsan_and_pco_flags

/// Real-time `no_alloc` kernel exercising proven `inbounds` stack-span GEP + `nuw`/`nsw` narrow zext arithmetic + `exact` shift.
pub fun rtDotAndRound(_ a: Span<u32>, _ b: Span<u32>) -> u64
spec { effects no_alloc, no_recursion } {
    var scratch = Span<u64>(stack: 8)
    let lim: usize = a.count <= b.count ? a.count : b.count
    let n: usize = lim <= 8 ? lim : 8
    var acc: u64 = 0
    for i in 0..n {
        let x = a[i] as u64
        let y = b[i] as u64
        let prod: u64 = x *% y
        let aligned: u64 = (prod & 0xFFFF_FFF8) >> 3
        scratch[i] = aligned +% (x +% y)
        acc +%= scratch[i]
    }
    acc
}

/// Unchecked wrapping `pub` boundary: MUST preserve exact 64-bit modular wraparound (NO unsound `nuw`/`nsw`!).
pub fun wrappingPubAdd(_ x: u64, _ y: u64) -> u64
spec { effects no_alloc, no_recursion } {
    x +% y
}

/// Guarded slice & exact shift-roundtrip kernel (`icmp ult` -> `sub nuw`, `(z << 4) >> 4` -> `lshr exact`).
pub fun guardedSubAndShift(_ lo: u64, _ hi: u64, _ small: u32) -> u64
spec { effects no_alloc, no_recursion } {
    var diff: u64 = 0
    if lo < hi {
        diff = hi -% lo
    }
    let wide = small as u64
    let sh: u64 = (wide << 4) >> 4
    diff +% sh
}

test "RUP-proof-gated nuw/nsw/exact/inbounds, no_alloc RTSan kernel, and wrapping pub soundness" {
    var a = Span<u32>(stack: 4)
    var b = Span<u32>(stack: 4)
    a[0] = 8
    a[1] = 16
    a[2] = 24
    a[3] = 32
    b[0] = 2
    b[1] = 3
    b[2] = 4
    b[3] = 5
    // scratch[i] = ((a[i]*b[i]) & ~7) >> 3 + a[i] + b[i]:
    // i=0: 16>>3 + 10 = 12; i=1: 48>>3 + 19 = 25; i=2: 96>>3 + 28 = 40; i=3: 160>>3 + 37 = 57 => sum = 134
    expect(rtDotAndRound(a, b) == 134)
    // Wrapping pub boundary must NOT assume nuw/nsw: u64.max +% 5 == 4
    expect(wrappingPubAdd(0xFFFF_FFFF_FFFF_FFFF, 5) == 4)
    expect(wrappingPubAdd(0x7FFF_FFFF_FFFF_FFFF, 1) == 0x8000_0000_0000_0000)
    // Guarded subtraction + exact shift roundtrip
    expect(guardedSubAndShift(10, 42, 12345) == 12377)
    expect(guardedSubAndShift(50, 10, 99) == 99)
}
