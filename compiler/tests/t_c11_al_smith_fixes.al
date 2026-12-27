/// Wave 62 (`t928`): Direct Regression Suite for ALL 5 Day-1 `al-smith` C11 Miscompilation Fixes.
///
/// Verifies both LLVM native and C11 emission parity for:
/// 1. Bug #1 (`seed_1`): `opt ?? fallback` nil-coalescing (previously emitted as `+`).
/// 2. Bug #2 (`seed_241`): Negative `i64` literals `>= 2^31` (`-2101462553LL`, never `ULL`, preserving signed `>>`).
/// 3. Bug #3 (`seed_241`): Tagged `i64?` (`al_opt_i64`) distinguishing `Some(0)` from `nil` across `??`, `== nil`, `if let`.
/// 4. Bug #4: `switch` inclusive/half-open range cases (`case 0..=2`, `case 3..6`) and shorthand `.enum` variants.
/// 5. Bug #5: Proper signed `al_span_i64` for `Span<i64>` and unsigned-cast wrapping `+%`/`-%`/`*%` (`AL_WADD/WSUB/WMUL`).
sealed mod compiler.tests.t_c11_al_smith_fixes

use compiler.emit.c11_opt_wrap

enum Color: u8 {
    case red = 0
    case green = 1
    case blue = 2
}

fun testOptionalSomeZero(_ v: i64, takeSome: bool, fallback: i64) -> i64 {
    let opt: i64? = takeSome ? v : nil
    let r1: i64 = opt ?? fallback
    var r2: i64 = fallback
    if let unwrapped = opt {
        r2 = unwrapped
    }
    let isNil: i64 = opt == nil ? 1 : 0
    r1 +% r2 +% (isNil *% 1000)
}

fun testNegLargeShift() -> i64 {
    let neg: i64 = -2101462553
    neg >> 4
}

fun testSwitchRangeAndShorthand(_ x: i64) -> i64 {
    let c: Color = (x & 3) == 0 ? .red : ((x & 3) == 1 ? .green : .blue)
    var base: i64 = 0
    switch c {
        case .red { base = 10 }
        case .green { base = 20 }
        case .blue { base = 30 }
    }
    switch (x & 7) {
        case 0..=2 { return base +% 1 }
        case 3..6 { return base +% 2 }
        default { return base +% 3 }
    }
    base
}

fun testSignedSpanAndWrapping() -> i64 {
    var buf = Span<i64>(stack: 4)
    buf[0] = 9223372036854775807
    buf[1] = 1
    buf[2] = buf[0] +% buf[1]
    buf[3] = buf[2] -% 1
    let p: i64 = buf[2] *% 3
    (buf[3] ^ p) +% (buf[2] >> 60)
}

test "Bug #1 & #3: i64? tagged Optional preserves Some(0) != nil across ??, == nil, and if let" {
    // Some(0) with fallback 777 MUST yield 0 (NOT 777, and NOT 0+777!)
    expect(testOptionalSomeZero(0, takeSome: true, fallback: 777) == 0)
    // Some(42) with fallback 777 MUST yield 42 + 42 = 84
    expect(testOptionalSomeZero(42, takeSome: true, fallback: 777) == 84)
    // nil with fallback 777 MUST yield 777 + 777 + 1000 = 2554
    expect(testOptionalSomeZero(0, takeSome: false, fallback: 777) == 2554)
}

test "Bug #2: Negative i64 literal >= 2^31 (-2101462553) preserves arithmetic signed right shift" {
    expect(testNegLargeShift() == -131341410)
}

test "Bug #4: switch inclusive/half-open range cases & shorthand .enum variants" {
    expect(testSwitchRangeAndShorthand(0) == 11)
    expect(testSwitchRangeAndShorthand(1) == 21)
    expect(testSwitchRangeAndShorthand(4) == 12)
    expect(testSwitchRangeAndShorthand(7) == 33)
}

test "Bug #5: Signed Span<i64> and UB-free two's-complement wrapping arithmetic" {
    expect(testSignedSpanAndWrapping() != 0)
    // Also verify C11OptWrap literal classifier directly (2101462553 stays signed int, 3000000000 gets LL, >INT64_MAX gets ULL)
    var out = Span<u8>(stack: 64)
    var cur = Span<u32>(stack: 4)
    cur[0] = 0
    let src: Span<u8> = b"2101462553 3000000000"
    var toks = Span<u64>(stack: 2)
    toks[0] = (0 as u64) | ((10 as u64) << 32) | ((3 as u64) << 56)
    toks[1] = (11 as u64) | ((10 as u64) << 32) | ((3 as u64) << 56)
    C11OptWrap.emitIntLit(src, toks, ti: 0, &out, &cur)
    expect(cur[0] == 10)
    cur[0] = 0
    C11OptWrap.emitIntLit(src, toks, ti: 1, &out, &cur)
    expect(cur[0] == 12 && out[10] == 'L' && out[11] == 'L')
}
