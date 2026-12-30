/// Wave 121 (`t1250` — `W121-A`) Verification Suite: Symbolic Affine Difference (`x - y`),
/// Disjunction Case-Split (`!A => B`), & `--strict-specs` (`PRF-P0-2` + `VRF-T05`).
///
/// Proves via live `SelfHostCheck.verifyModule2` & `SpecVerifier.verifyModuleStrict` (`0` leaks):
/// 1. `P5e` Symbolic affine refutation: `x + 2` claiming `ensures result == x + 1` -> REJECTED even in default mode!
/// 2. `PRF-C2` Symbolic affine ordering: `x + 5` claiming `ensures result <= x` -> REJECTED; `ensures result >= x`
///    and `let y = x + 2; y + 3` claiming `ensures result == x + 5` -> PROVED (`rep[3] >= 1`)!
/// 3. `PRF-C3` Disjunction case-split & gap refutation: `result ∈ [0, 10]` claiming `result == 0 || result == 1`
///    -> REJECTED; `x & 1` and `x == 0 ? 0 : 1` claiming `result == 0 || result == 1` -> PROVED (`rep[3] >= 1`)!
/// 4. `--strict-specs`: rejects unproved overlapping/approximate `ensures` while accepting RUP-proved specs,
///    and `DriverDiag.isDiagInlineFlag("--strict-specs")` recognizes the CLI flag cleanly.
proven mod compiler.tests.t_w121_relational_diff_strict_specs

use compiler.ast.parse_mod
use compiler.driver.al_diag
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

test "W121 P5e/PRF-C2 symbolic affine diff refutes x+2 == x+1 and x+5 <= x, proves x+5 >= x and let chains" {
    var rep = Span<u32>(stack: 12)

    // P5e: x + 2 claiming result == x + 1 -> REJECTED in default mode!
    expect(verifySrc(b"proven mod m\npub fun badOff(_ x: i32) -> i32 spec { requires x >= 0 && x <= 100; ensures result == x + 1 } { x + 2 }\n", strict: false, &rep) > 0)
    // PRF-C2: x + 5 claiming result <= x -> REJECTED in default mode!
    expect(verifySrc(b"proven mod m\npub fun badLe(_ x: i32) -> i32 spec { requires x >= 0 && x <= 10; ensures result <= x } { x + 5 }\n", strict: false, &rep) > 0)
    // Wrapping +% inside safe bounds: x +% 5 claiming result <= x -> REJECTED!
    expect(verifySrc(b"proven mod m\npub fun badWrapLe(_ x: i32) -> i32 spec { requires x >= 0 && x <= 10; ensures result <= x } { x +% 5 }\n", strict: false, &rep) > 0)

    // Positive proof: x + 5 claiming result >= x -> PROVED (rep[3] >= 1)!
    expect(verifySrc(b"proven mod m\npub fun okGe(_ x: i32) -> i32 spec { requires x >= 0 && x <= 100; ensures result >= x } { x + 5 }\n", strict: false, &rep) == 0 && rep[3] >= 1)
    // Multi-step let chain: let y = x + 2; y + 3 claiming result == x + 5 -> PROVED (rep[3] >= 1)!
    expect(verifySrc(b"proven mod m\npub fun okLet(_ x: i32) -> i32 spec { requires x >= 0 && x <= 100; ensures result == x + 5 } {\n    let y: i32 = x + 2\n    y + 3\n}\n", strict: false, &rep) == 0 && rep[3] >= 1)
    // Ternary join with shared base: x > 0 ? x + 1 : x + 3 claiming result >= x -> PROVED; result <= x -> REJECTED!
    expect(verifySrc(b"proven mod m\npub fun okTern(_ x: i32) -> i32 spec { requires x >= -10 && x <= 10; ensures result >= x } { x > 0 ? x + 1 : x + 3 }\n", strict: false, &rep) == 0 && rep[3] >= 1)
    expect(verifySrc(b"proven mod m\npub fun badTern(_ x: i32) -> i32 spec { requires x >= -10 && x <= 10; ensures result <= x } { x > 0 ? x + 1 : x + 3 }\n", strict: false, &rep) > 0)
}

test "W121 PRF-C3 disjunction case-split proves x&1 / ternary == 0||1 and refutes [0,10] == 0||1" {
    var rep = Span<u32>(stack: 12)

    // PRF-C3: exact result in [0, 10] claiming result == 0 || result == 1 -> REJECTED!
    expect(verifySrc(b"proven mod m\npub fun badDisj(_ x: i32) -> i32 spec { requires x >= 0 && x <= 10; ensures result == 0 || result == 1 } { x }\n", strict: false, &rep) > 0)
    // Positive proof via !A => B case-split: (x & 1) claiming result == 0 || result == 1 -> PROVED!
    expect(verifySrc(b"proven mod m\npub fun okBit(_ x: u32) -> u32 spec { ensures result == 0 || result == 1 } { x & 1 }\n", strict: false, &rep) == 0 && rep[3] >= 1)
    // Positive proof via !A => B case-split: ternary returning 0 or 1 -> PROVED!
    expect(verifySrc(b"proven mod m\npub fun okTernBit(_ x: i32) -> i32 spec { ensures result == 0 || result == 1 } { x == 0 ? 0 : 1 }\n", strict: false, &rep) == 0 && rep[3] >= 1)
    // Disjoint convex-hull merge {1, 4} -> NOT falsely refuted in default mode!
    expect(verifySrc(b"proven mod m\npub fun okTwoConst(_ x: i32) -> i32 spec { ensures result == 1 || result == 4 } { x == 0 ? 1 : 4 }\n", strict: false, &rep) == 0)
}

test "W121 --strict-specs fails closed on unproved overlapping/approximate ensures and passes proved specs" {
    var rep = Span<u32>(stack: 12)
    expect(DriverDiag.isDiagInlineFlag("--strict-specs"))

    // Two-var overlapping relational `a <= 10 && b <= 10` claiming `result <= b` (unproved):
    // strict mode MUST fail closed!
    let overlapSrc: Span<u8> = b"proven mod m\npub fun f(_ a: u32, _ b: u32) -> u32 spec { requires a <= 10 && b <= 10; ensures result <= b } { a + b }\n"
    expect(verifySrc(overlapSrc, strict: true, &rep) > 0)

    // Proved affine contract passes under --strict-specs with RUP proof!
    let provedSrc: Span<u8> = b"proven mod m\npub fun g(_ x: i32) -> i32 spec { requires x >= 0 && x <= 100; ensures result >= x; ensures result <= 105 } { x + 5 }\n"
    expect(verifySrc(provedSrc, strict: true, &rep) == 0 && rep[3] >= 2)
}
