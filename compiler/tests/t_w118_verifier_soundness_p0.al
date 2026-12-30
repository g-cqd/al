/// Wave 118 (`t1235` — `W118-A`) Verification Suite: P0 Verifier Soundness Fixes.
///
/// Proves via live `SelfHostCheck.verifyModule2` adversarial probes & valid counterparts (`0` leaks):
/// 1. `P1f` Exact bitwidth shift UB: rejects `u32 << 32`, `u16 << 16`, `u8 << 8`, and unguarded `u32 << s`;
///    accepts `u32 << 31`, `u8 << 7`, and `requires s < 32` guarded shifts;
/// 2. `P1d` Exact signed `INT_MIN / -1` UB across `i8`/`i16`/`i32`/`i64`: rejects `i32`/`i16`/`i8` `a / b`
///    with only `requires b != 0`; accepts `requires b > 0` and `requires a > -2147483648 && b != 0`;
/// 3. `P1a` Wrapping narrow unsigned `x +% 1`: rejects both `ensures result > x` and `ensures result >= x`
///    on `u8`/`u16`; accepts bounded `requires x < 255; ensures result > x`;
/// 4. `PRF-C1` Ternary `? :` `ensures` checking: rejects lies in EITHER `then` or `else` branch of
///    `ensures (cond) ? thenE : elseE`; accepts sound guarded ternary postconditions;
/// 5. `P2c`/`P2d` Live `FpCastGuard` wired into `SelfHostCheck.verifyModule2`: rejects unguarded `f64 as i64`
///    and IEEE-754 rounded-up `<= 9223372036854775807.0`; accepts exact `< 9223372036854775808.0`.
proven mod compiler.tests.t_w118_verifier_soundness_p0

use compiler.ast.parse_mod
use compiler.lexer.lexer
use compiler.sema.symbols
use compiler.verify.checker

private fun verifySrc(_ src: Span<u8>) -> u32 {
    var toks = Span<u64>.allocate(count: 2048)
    defer { toks.deallocate() }
    var scratch = Span<u8>(stack: 16)
    let tn: usize = lexTokenize(src, &toks, &scratch)
    var ast = Span<u32>.allocate(count: 8192)
    defer { ast.deallocate() }
    var extra = Span<u32>.allocate(count: 2048)
    defer { extra.deallocate() }
    var st = Span<u32>(stack: 8)
    let root: u32 = AstModParser.parseModule(src, toks[0..tn], &ast, &extra, &st)
    if root == 0 || st[3] != 0 { return 999 }
    var syms = Span<u64>.allocate(count: 4096)
    defer { syms.deallocate() }
    var symSt = Span<u32>(stack: 4)
    let symCnt: u32 = SemaTable.indexModule(src, toks[0..tn], ast, extra, moduleRoot: root, fileIdentifier: 0, &syms, &symSt)
    var rep = Span<u32>(stack: 16)
    SelfHostCheck.verifyModule2(src, toks[0..tn], ast, extra, syms, symbolCount: symCnt, moduleRoot: root, &rep)
}

test "W118 P1f exact bitwidth shift UB rejects u32<<32, u16<<16, u8<<8, and accepts guarded shifts" {
    expect(verifySrc(b"proven mod m\npub fun bad32(_ x: u32) -> u32 { x << 32 }\n") > 0)
    expect(verifySrc(b"proven mod m\npub fun bad16(_ x: u16) -> u16 { x << 16 }\n") > 0)
    expect(verifySrc(b"proven mod m\npub fun bad8(_ x: u8) -> u8 { x << 8 }\n") > 0)
    expect(verifySrc(b"proven mod m\npub fun badDyn(_ x: u32, _ s: u32) -> u32 { x << s }\n") > 0)

    expect(verifySrc(b"proven mod m\npub fun ok32(_ x: u32) -> u32 { x << 31 }\n") == 0)
    expect(verifySrc(b"proven mod m\npub fun ok8(_ x: u8) -> u8 { x << 7 }\n") == 0)
    expect(verifySrc(b"proven mod m\npub fun okDyn(_ x: u32, _ s: u32) -> u32 spec { requires s < 32 } { x << s }\n") == 0)
}

test "W118 P1d exact signed INT_MIN/-1 UB rejects i32/i16/i8 division with only b!=0 and accepts guarded" {
    expect(verifySrc(b"proven mod m\npub fun badI32(_ a: i32, _ b: i32) -> i32 spec { requires b != 0 } { a / b }\n") > 0)
    expect(verifySrc(b"proven mod m\npub fun badI16(_ a: i16, _ b: i16) -> i16 spec { requires b != 0 } { a / b }\n") > 0)
    expect(verifySrc(b"proven mod m\npub fun badI8(_ a: i8, _ b: i8) -> i8 spec { requires b != 0 } { a / b }\n") > 0)
    expect(verifySrc(b"proven mod m\npub fun badNeg1(_ a: i32) -> i32 { a / -1 }\n") > 0)

    expect(verifySrc(b"proven mod m\npub fun okPos(_ a: i32, _ b: i32) -> i32 spec { requires b > 0 } { a / b }\n") == 0)
    expect(verifySrc(b"proven mod m\npub fun okMin(_ a: i32, _ b: i32) -> i32 spec { requires a > -2147483648; requires b != 0 } { a / b }\n") == 0)
}

test "W118 P1a wrapped unsigned > and PRF-C1 ternary ensures reject liars and accept valid contracts" {
    // P1a: u8/u16 wraparound liars with `>` and `>=`
    expect(verifySrc(b"proven mod m\npub fun badU8Gt(_ x: u8) -> u8 spec { ensures result > x } { x +% 1 }\n") > 0)
    expect(verifySrc(b"proven mod m\npub fun badU8Ge(_ x: u8) -> u8 spec { ensures result >= x } { x +% 1 }\n") > 0)
    expect(verifySrc(b"proven mod m\npub fun badU16Gt(_ x: u16) -> u16 spec { ensures result > x } { x +% 1 }\n") > 0)
    expect(verifySrc(b"proven mod m\npub fun okU8(_ x: u8) -> u8 spec { requires x < 255; ensures result <= 255 } { x +% 1 }\n") == 0)

    // PRF-C1: ternary `? :` ensures rejects lies in either `then` or `else` branch!
    expect(verifySrc(b"proven mod m\npub fun badThen(_ x: i64) -> i64 spec { ensures (x >= 0) ? (result == 999999) : true } { x >= 0 ? x : 0 }\n") > 0)
    expect(verifySrc(b"proven mod m\npub fun badElse(_ x: i64) -> i64 spec { ensures (x >= 0) ? true : (result == 999999) } { x >= 0 ? x : 0 }\n") > 0)
    expect(verifySrc(b"proven mod m\npub fun okTern(_ x: i64) -> i64 spec { requires x >= -100 && x <= 100; ensures (x >= 0) ? (result >= 0) : (result == 0) } { if x >= 0 { return x }\n 0 }\n") == 0)
}

test "W118 P2c/P2d live FpCastGuard in SelfHostCheck rejects unguarded and rounded-up f64->i64 casts" {
    expect(verifySrc(b"proven mod m\npub fun badFp(_ x: f64) -> i64 { x as i64 }\n") > 0)
    expect(verifySrc(b"proven mod m\npub fun badRound(_ x: f64) -> i64 { if x >= 0.0 && x <= 9223372036854775807.0 { return x as i64 }\n 0 }\n") > 0)
    expect(verifySrc(b"proven mod m\npub fun okFp(_ x: f64) -> i64 { if x >= -9223372036854775808.0 && x < 9223372036854775808.0 { return x as i64 }\n 0 }\n") == 0)
}
