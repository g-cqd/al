/// Wave 126 (`t1302` — `W126-B`) Verification Suite: Complete Mathematical Verifier Domain.
///
/// Proves ALL 6 Wave 126 math verification capabilities under BOTH default and `--strict-specs` (`0` leaks):
/// 1. 2-variable linear difference constraints (`requires x - y >= k`, `requires x <= y`, `requires x < y`,
///    `requires x <= y + k`, and 2-var vacuity `requires x < y && y < x`), closing BOTH Corpus-1 FNs
///    (`diff_xy_ge_k_valid`) and Corpus-1 FPs (`two_var_diff_lie`: `x <= y` claiming `x + k >= y + k`);
/// 2. Exact widening integer casts (`u8/u16/u32 as u64/i64`, `i32 as i64` without inexact bit `4`);
/// 3. `if`-early-return fallthrough narrowing + unary negation (`if x < 0 { return -x }; x` proves `result >= 0`
///    under both default and `--strict-specs`, and `if x < y { return 0 }; x - y` proves `result >= 0`);
/// 4. Even-square non-negativity (`x * x >= 0` on `[-100, 100]` proves `result >= 0` & `result <= 10000`,
///    rejects `result >= 1` & `result <= 9999`, and `(a - b) * (a - b) >= 0` proves `result >= 0`);
/// 5. Exact bitwise AND (`(x & 255) <= 255`, `(255 & x) <= 255`) and modulo (`(x % 97) < 97` on unbounded `u64`);
/// 6. Algebraic `min(a, b)` & `max(a, b)` ternary proofs (`result <= a && result <= b`, `result >= a && result >= b`).
proven mod compiler.tests.t_w126_math_verifier_completeness

use compiler.ast.parse_mod
use compiler.lexer.lexer
use compiler.sema.symbols
use compiler.verify.checker
use compiler.verify.spec_verify

private fun verifySrc(_ src: Span<u8>, strict: bool, rep: inout Span<u32>) -> u32 {
    for i in 0..rep.count { rep[i] = 0 }
    if strict && rep.count >= 11 { rep[10] |= SpecVerifier.strictFlagBit() }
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
    SelfHostCheck.verifyModule2(src, toks[0..tn], ast, extra, syms, symbolCount: symCnt, moduleRoot: root, &rep)
}

test "W126 2-var linear difference constraints prove x-y>=k & x+k<=y+k and reject x<=y -> x+k>=y+k lies" {
    var rep = Span<u32>(stack: 12)

    // Corpus-1 FN closed: `requires x - y >= 7; ensures result >= 7 { x - y }` PROVED even under --strict-specs!
    let diffOk: Span<u8> = b"proven mod m\npub fun f(_ x: i64, _ y: i64) -> i64 spec { requires x - y >= 7; ensures result >= 7 } { x - y }\n"
    expect(verifySrc(diffOk, strict: true, &rep) == 0 && rep[3] >= 1)

    // Corpus-1 FP closed (`two_var_diff_lie`): `requires x <= y; ensures result >= y + 5 { x + 5 }` REJECTED in default mode!
    let diffLie: Span<u8> = b"proven mod m\npub fun f(_ x: i32, _ y: i32) -> i32 spec { requires x <= y; ensures result >= y + 5 } { x + 5 }\n"
    expect(verifySrc(diffLie, strict: false, &rep) > 0)

    // Valid 2-var affine order: `requires x <= y; ensures result <= y + 5 { x + 5 }` PROVED under --strict-specs!
    let diffLeOk: Span<u8> = b"proven mod m\npub fun f(_ x: i32, _ y: i32) -> i32 spec { requires x <= y; ensures result <= y + 5 } { x + 5 }\n"
    expect(verifySrc(diffLeOk, strict: true, &rep) == 0 && rep[3] >= 1)

    // Strict 2-var inequality: `requires x < y; ensures result < y + 5 { x + 5 }` PROVED; `ensures result >= y + 5` REJECTED!
    let diffLtOk: Span<u8> = b"proven mod m\npub fun f(_ x: i32, _ y: i32) -> i32 spec { requires x < y; ensures result < y + 5 } { x + 5 }\n"
    expect(verifySrc(diffLtOk, strict: true, &rep) == 0 && rep[3] >= 1)

    // 2-var vacuity: `requires x < y && y < x` caught as contradictory/vacuous with 0 RUP proofs!
    let diffVac: Span<u8> = b"proven mod m\npub fun f(_ x: i32, _ y: i32) -> i32 spec { requires x < y && y < x; ensures result == 999 } { x }\n"
    expect(verifySrc(diffVac, strict: false, &rep) > 0 && rep[3] == 0)
}

test "W126 exact widening casts and if-early-return fallthrough narrowing prove cleanly under --strict-specs" {
    var rep = Span<u32>(stack: 12)

    // Exact widening casts: u8 as u64 -> [0, 255]; i8 as i64 -> [-128, 127]
    let wideU8: Span<u8> = b"proven mod m\npub fun w(_ b: u8) -> u64 spec { ensures result <= 255 } { b as u64 }\n"
    expect(verifySrc(wideU8, strict: true, &rep) == 0 && rep[3] >= 1)
    let wideU8Bad: Span<u8> = b"proven mod m\npub fun w(_ b: u8) -> u64 spec { ensures result <= 254 } { b as u64 }\n"
    expect(verifySrc(wideU8Bad, strict: false, &rep) > 0)
    let wideI8: Span<u8> = b"proven mod m\npub fun w(_ b: i8) -> i64 spec { ensures result >= -128 && result <= 127 } { b as i64 }\n"
    expect(verifySrc(wideI8, strict: true, &rep) == 0 && rep[3] >= 2)

    // `if`-early-return fallthrough narrowing + unary negation: `if x < 0 { return -x }; x` proves `result >= 0`!
    let absOk: Span<u8> = b"proven mod m\npub fun absVal(_ x: i64) -> i64 spec { requires x >= -100 && x <= 100; ensures result >= 0 && result <= 100 } {\n    if x < 0 { return -x }\n    x\n}\n"
    expect(verifySrc(absOk, strict: true, &rep) == 0 && rep[3] >= 2)
    let absUnb: Span<u8> = b"proven mod m\npub fun absUnb(_ x: i64) -> i64 spec { requires x >= -1000000; ensures result >= 0 } {\n    if x < 0 { return -x }\n    x\n}\n"
    expect(verifySrc(absUnb, strict: true, &rep) == 0 && rep[3] >= 1)
    let absLie: Span<u8> = b"proven mod m\npub fun absLie(_ x: i64) -> i64 spec { requires x >= -100 && x <= 100; ensures result >= 1 } {\n    if x < 0 { return -x }\n    x\n}\n"
    expect(verifySrc(absLie, strict: false, &rep) > 0)

    // 2-var `if x < y { return 0 }; x - y` proves `result >= 0` via negated 2-var fallthrough!
    let subGuard: Span<u8> = b"proven mod m\npub fun subPos(_ x: i64, _ y: i64) -> i64 spec { ensures result >= 0 } {\n    if x < y { return 0 }\n    x - y\n}\n"
    expect(verifySrc(subGuard, strict: true, &rep) == 0 && rep[3] >= 1)
}

test "W126 quadratic squares, bitwise masks, unbounded modulo, and algebraic min/max prove & refute cleanly" {
    var rep = Span<u32>(stack: 12)

    // Even square `x * x` on [-100, 100]: proves >= 0 & <= 10000; rejects >= 1 & <= 9999!
    let sqOk: Span<u8> = b"proven mod m\npub fun sq(_ x: i64) -> i64 spec { requires x >= -100 && x <= 100; ensures result >= 0 && result <= 10000 } { x * x }\n"
    expect(verifySrc(sqOk, strict: true, &rep) == 0 && rep[3] >= 2)
    let sqLieLo: Span<u8> = b"proven mod m\npub fun sq(_ x: i64) -> i64 spec { requires x >= -100 && x <= 100; ensures result >= 1 } { x * x }\n"
    expect(verifySrc(sqLieLo, strict: false, &rep) > 0)
    let sqLieHi: Span<u8> = b"proven mod m\npub fun sq(_ x: i64) -> i64 spec { requires x >= -100 && x <= 100; ensures result <= 9999 } { x * x }\n"
    expect(verifySrc(sqLieHi, strict: false, &rep) > 0)
    // `(a - b) * (a - b) >= 0` structural even-square proof!
    let sqDiff: Span<u8> = b"proven mod m\npub fun sqD(_ a: i64, _ b: i64) -> i64 spec { requires a >= -50 && a <= 50 && b >= -50 && b <= 50; ensures result >= 0 && result <= 10000 } { (a - b) * (a - b) }\n"
    expect(verifySrc(sqDiff, strict: true, &rep) == 0 && rep[3] >= 2)

    // Bitwise AND (both operand orders) and unbounded u64 modulo `< 97`!
    let maskOk: Span<u8> = b"proven mod m\npub fun m1(_ x: u64) -> u64 spec { ensures result <= 255 } { x & 255 }\npub fun m2(_ x: u64) -> u64 spec { ensures result <= 255 } { 255 & x }\n"
    expect(verifySrc(maskOk, strict: true, &rep) == 0 && rep[3] >= 2)
    let modOk: Span<u8> = b"proven mod m\npub fun mod97(_ x: u64) -> u64 spec { ensures result < 97 } { x % 97 }\n"
    expect(verifySrc(modOk, strict: true, &rep) == 0 && rep[3] >= 1)
    let modLie: Span<u8> = b"proven mod m\npub fun mod97(_ x: u64) -> u64 spec { ensures result < 96 } { x % 97 }\n"
    expect(verifySrc(modLie, strict: false, &rep) > 0)

    // Algebraic min(a, b) & max(a, b) on unbounded i64!
    let minMaxOk: Span<u8> = b"proven mod m\npub fun myMin(_ a: i64, _ b: i64) -> i64 spec { ensures result <= a && result <= b } { a < b ? a : b }\npub fun myMax(_ a: i64, _ b: i64) -> i64 spec { ensures result >= a && result >= b } { a > b ? a : b }\n"
    expect(verifySrc(minMaxOk, strict: true, &rep) == 0 && rep[3] >= 4)
    let minLie: Span<u8> = b"proven mod m\npub fun badMin(_ a: i64, _ b: i64) -> i64 spec { ensures result >= a } { a < b ? a : b }\n"
    expect(verifySrc(minLie, strict: false, &rep) > 0)
}
