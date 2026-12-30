/// Wave 110 (`t1196` — `W110-B`) Verification Suite: High-Capacity `SpecVerifier`, `SpecSafety`, `SpecEval`, `AxiomVerifier` & `ProtocolAxiomVerifier`.
///
/// Proves 4x raised formal-verification & protocol-axiom capacities while preserving fail-closed soundness (`0` leaks):
/// 1. `SpecVerifier`: 50 sequential local bindings (> legacy 31 `stack: 132` env cap) + 16-conjunct `requires`/`ensures`
///    (> legacy depth 8 cap) proves valid postconditions with RUP certificates and rejects false postconditions;
/// 2. `SpecVerifier` + `SpecSafety`: 120-iteration constant loop unroll (> legacy 64 cap) + 10-deep nested `if`
///    (> legacy depth 6 cap) proves valid bounds and fails closed on false bounds;
/// 3. `SpecEval`: evaluates a 24-deep nested arithmetic expression (> legacy depth 12) & wide bitmask `x & 0xFFFFF`;
/// 4. `ProtocolAxiomVerifier` + `AxiomVerifier` + `AxiomEnv`: verifies an 8-parameter protocol axiom (> legacy 4 cap),
///    a 12-field conforming struct (> legacy 6 cap), and a 20-deep axiom expression (> legacy depth 14) while failing
///    closed on a violated law.
proven mod compiler.tests.t_w110_spec_axiom_high_capacity

use compiler.ast.arena
use compiler.ast.parse_mod
use compiler.emit.synth_core
use compiler.lexer.lexer
use compiler.verify.axiom_env
use compiler.verify.axiom_verify
use compiler.verify.protocol_axioms
use compiler.verify.spec_verify
use compiler.verify.spec_verify_eval

fun parseAndVerifySpec(_ src: Span<u8>, len: usize, rep: inout Span<u32>) -> u32 {
    var toks = Span<u64>.allocate(count: 8_192)
    var scratch = Span<u8>(stack: 64)
    var ast = Span<u32>.allocate(count: 16_384)
    var extra = Span<u32>.allocate(count: 8_192)
    var st = Span<u32>(stack: 8)
    defer { toks.deallocate() }
    defer { ast.deallocate() }
    defer { extra.deallocate() }
    let tn: usize = lexTokenize(src[0..len], &toks, &scratch)
    let root: u32 = AstModParser.parseModule(src[0..len], toks[0..tn], &ast, &extra, &st)
    if root == 0 || st[3] != 0 { return 999 }
    SpecVerifier.verifyModuleSpecs(src[0..len], toks[0..tn], ast, extra, moduleRoot: root, &rep)
}

fun parseAndVerifyAxioms(_ src: Span<u8>, len: usize, rep: inout Span<u32>) -> u32 {
    var toks = Span<u64>.allocate(count: 8_192)
    var scratch = Span<u8>(stack: 64)
    var ast = Span<u32>.allocate(count: 16_384)
    var extra = Span<u32>.allocate(count: 8_192)
    var st = Span<u32>(stack: 8)
    defer { toks.deallocate() }
    defer { ast.deallocate() }
    defer { extra.deallocate() }
    let tn: usize = lexTokenize(src[0..len], &toks, &scratch)
    let root: u32 = AstModParser.parseModule(src[0..len], toks[0..tn], &ast, &extra, &st)
    if root == 0 || st[3] != 0 { return 999 }
    ProtocolAxiomVerifier.verifyModuleAxioms(src[0..len], toks[0..tn], ast, extra, moduleRoot: root, &rep)
}

fun build50BindingsSpecSrc(buf: inout Span<u8>, falseEnsures: bool) -> usize {
    var pos = Span<usize>(stack: 1)
    SynthCore.pushBytes(b"proven mod m\npub fun chain50(x: i64) -> i64 spec {\n    requires ", &buf, &pos)
    // 14 chained conjuncts (> legacy depth 8 cap!) narrowing x into [0, 10]
    for i in 0..14 {
        if i > 0 { SynthCore.pushBytes(b" && ", &buf, &pos) }
        SynthCore.pushBytes(i < 7 ? b"x >= 0" : b"x <= 10", &buf, &pos)
    }
    SynthCore.pushBytes(falseEnsures ? b"\n    ensures result <= 40\n} {\n" : b"\n    ensures result >= 50 && result <= 60\n} {\n", &buf, &pos)
    SynthCore.pushBytes(b"    let v0: i64 = x + 1\n", &buf, &pos)
    for i in 1..50 {
        SynthCore.pushBytes(b"    let v", &buf, &pos)
        SynthCore.pushUsize(i, &buf, &pos)
        SynthCore.pushBytes(b": i64 = v", &buf, &pos)
        SynthCore.pushUsize(i -% 1, &buf, &pos)
        SynthCore.pushBytes(b" + 1\n", &buf, &pos)
    }
    SynthCore.pushBytes(b"    v49\n}\n", &buf, &pos)
    pos[0]
}

fun buildDeepLoopAndIfSrc(buf: inout Span<u8>, falseEnsures: bool) -> usize {
    var pos = Span<usize>(stack: 1)
    SynthCore.pushBytes(b"proven mod m\npub fun loop120(x: u64) -> u64 spec {\n    requires x <= 5\n    ensures ", &buf, &pos)
    SynthCore.pushBytes(falseEnsures ? b"result <= 100" : b"result >= 120 && result <= 125", &buf, &pos)
    SynthCore.pushBytes(b"\n} {\n    var acc: u64 = x\n    for _ in 0..120 {\n        acc +%= 1\n    }\n    acc\n}\n", &buf, &pos)
    SynthCore.pushBytes(b"pub fun deepIf10(x: i64) -> i64 spec {\n    requires x >= 0 && x <= 10\n    ensures ", &buf, &pos)
    SynthCore.pushBytes(falseEnsures ? b"result < 0" : b"result >= 1 && result <= 11", &buf, &pos)
    SynthCore.pushBytes(b"\n} {\n", &buf, &pos)
    for i in 0..10 {
        SynthCore.pushBytes(b"    if x >= ", &buf, &pos)
        SynthCore.pushUsize(i, &buf, &pos)
        SynthCore.pushBytes(b" {\n", &buf, &pos)
    }
    SynthCore.pushBytes(b"        return x + 1\n", &buf, &pos)
    for _i in 0..10 {
        SynthCore.pushBytes(b"    }\n", &buf, &pos)
    }
    SynthCore.pushBytes(b"    x + 1\n}\n", &buf, &pos)
    pos[0]
}

fun buildHighCapAxiomSrc(buf: inout Span<u8>, violateLaw: bool) -> usize {
    var pos = Span<usize>(stack: 1)
    SynthCore.pushBytes(b"proven mod m\npub protocol BigLaw {\n    fun sum12() -> u64\n", &buf, &pos)
    // Axiom 1: 8 integer parameters (> legacy 4 pKinds cap) + 20-deep expression (> legacy depth 14)
    SynthCore.pushBytes(b"    axiom eightParamLaw(p0: u64, p1: u64, p2: u64, p3: u64, p4: u64, p5: u64, p6: u64, p7: u64) {\n        ", &buf, &pos)
    SynthCore.pushBytes(b"(p0 +% p1 +% p2 +% p3 +% p4 +% p5 +% p6 +% p7 +% 1 +% 1 +% 1 +% 1 +% 1 +% 1 +% 1 +% 1 +% 1 +% 1 +% 1 +% 1) == ", &buf, &pos)
    SynthCore.pushBytes(violateLaw ? b"(p0 +% p1 +% 999)\n    }\n" : b"(p7 +% p6 +% p5 +% p4 +% p3 +% p2 +% p1 +% p0 +% 12)\n    }\n", &buf, &pos)
    // Axiom 2: Self record parameter on a 12-field struct (> legacy 6 fKinds cap)
    SynthCore.pushBytes(b"    axiom selfTwelveFields(a: Self) {\n        a.sum12() == ", &buf, &pos)
    SynthCore.pushBytes(violateLaw ? b"(a.sum12() +% 1)\n    }\n}\n" : b"a.sum12()\n    }\n}\n", &buf, &pos)
    SynthCore.pushBytes(b"pub struct Rec12: BigLaw {\n", &buf, &pos)
    for f in 0..12 {
        SynthCore.pushBytes(b"    pub let f", &buf, &pos)
        SynthCore.pushUsize(f, &buf, &pos)
        SynthCore.pushBytes(b": u64\n", &buf, &pos)
    }
    SynthCore.pushBytes(b"    pub fun sum12() -> u64 { self.f0 +% self.f1 +% self.f2 +% self.f3 +% self.f4 +% self.f5 +% self.f6 +% self.f7 +% self.f8 +% self.f9 +% self.f10 +% self.f11 }\n}\n", &buf, &pos)
    pos[0]
}

test "W110-B: SpecVerifier handles 50 locals (>31 env cap) & 14-conjunct requires (>depth 8) soundly" {
    var src = Span<u8>.allocate(count: 8_192)
    defer { src.deallocate() }
    let okLen: usize = build50BindingsSpecSrc(&src, falseEnsures: false)
    var repOk = Span<u32>(stack: 12)
    repOk[11] = 0xFFFF_FFFF
    let errOk: u32 = parseAndVerifySpec(src, len: okLen, &repOk)

    let badLen: usize = build50BindingsSpecSrc(&src, falseEnsures: true)
    var repBad = Span<u32>(stack: 12)
    repBad[11] = 0xFFFF_FFFF
    let errBad: u32 = parseAndVerifySpec(src, len: badLen, &repBad)
    expect(errOk == 0 && repOk[3] >= 2 && errBad >= 1)
}

test "W110-B: SpecVerifier & SpecSafety unroll 120-iter loop (>64) & 10-deep if (>6) soundly" {
    var src = Span<u8>.allocate(count: 8_192)
    defer { src.deallocate() }
    let okLen: usize = buildDeepLoopAndIfSrc(&src, falseEnsures: false)
    var repOk = Span<u32>(stack: 12)
    repOk[11] = 0xFFFF_FFFF
    let errOk: u32 = parseAndVerifySpec(src, len: okLen, &repOk)

    let badLen: usize = buildDeepLoopAndIfSrc(&src, falseEnsures: true)
    var repBad = Span<u32>(stack: 12)
    repBad[11] = 0xFFFF_FFFF
    let errBad: u32 = parseAndVerifySpec(src, len: badLen, &repBad)
    expect(errOk == 0 && repOk[3] >= 4 && errBad >= 2)
}

test "W110-B: SpecEval evaluates depth-24 arithmetic expr (>depth 12) & wide bitmask 0xFFFFF" {
    var src = Span<u8>.allocate(count: 2_048)
    var pos = Span<usize>(stack: 1)
    defer { src.deallocate() }
    SynthCore.pushBytes(b"proven mod m\npub fun deep24(x: i64) -> i64 spec {\n    requires x >= 0 && x <= 10\n    ensures result >= 24 && result <= 34\n} {\n    x", &src, &pos)
    for _i in 0..24 { SynthCore.pushBytes(b" + 1", &src, &pos) }
    SynthCore.pushBytes(b"\n}\npub fun wideMask(x: i64) -> i64 spec {\n    requires x >= 0 && x <= 2000000\n    ensures result >= 0 && result <= 1048575\n} {\n    x & 1048575\n}\n", &src, &pos)
    var rep = Span<u32>(stack: 12)
    rep[11] = 0xFFFF_FFFF
    let errs: u32 = parseAndVerifySpec(src, len: pos[0], &rep)
    expect(errs == 0 && rep[3] >= 4)
}

test "W110-B: ProtocolAxiomVerifier verifies 8-param axiom (>4), 12-field struct (>6) & 20-deep expr (>14)" {
    expect(AxiomEnv.maxEnvWords() == 800)
    var src = Span<u8>.allocate(count: 8_192)
    defer { src.deallocate() }
    let okLen: usize = buildHighCapAxiomSrc(&src, violateLaw: false)
    var repOk = Span<u32>(stack: 8)
    repOk[5] = 2
    let errOk: u32 = parseAndVerifyAxioms(src, len: okLen, &repOk)

    let badLen: usize = buildHighCapAxiomSrc(&src, violateLaw: true)
    var repBad = Span<u32>(stack: 8)
    repBad[5] = 2
    let errBad: u32 = parseAndVerifyAxioms(src, len: badLen, &repBad)
    expect(errOk == 0 && repOk[4] == 2 && errBad >= 2)
}
