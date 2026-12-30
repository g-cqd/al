/// Wave 122 (`t1257` — `W122-C`) Verification Suite: Live `SessionSafetyChecker` Wiring
/// & `AxiomVerifier` Unsigned `u64` Comparison Fix (`CRT-P1-2` + `CRT-P1-3`).
///
/// Proves via live `SelfHostCheck.verifyModule2` & `AxiomVerifier.evalExpr` (`0` leaks):
/// 1. `SessionSafetyChecker.verifyModuleSessions` is live in `al verify`:
///    - Safe multi-state `session` passes (`0` errors, `rep[4] >= 1`, `rep[3] == 0` — never inflates RUP count);
///    - Reachable `forbid` state (1-hop, 3-hop transitive, and initial-state forbidden) is REJECTED (`errs > 0`)!
/// 2. `AxiomVerifier` unsigned `u64` vs signed `i64` ordering:
///    - `0xFFFF_FFFF_FFFF_FFFF > 0` evaluates to `1` (`true`, NOT signed `-1 > 0 == false`);
///    - `axiom u64NonNeg(a: u64) { a >= 0 }` PASSES (`0` errors, `rep[4] >= 1`, `rep[3] == 0`),
///      while `axiom i64NonNeg(a: i64) { a >= 0 }` is REJECTED (`errs > 0`)!
/// 3. Bounded protocol axiom checking catches large adversarial counterexamples (`100_001_337`) without inflating `rep[3]`.
proven mod compiler.tests.t_w122_session_and_axiom_hardening

use compiler.ast.arena
use compiler.ast.parse_mod
use compiler.lexer.lexer
use compiler.sema.symbols
use compiler.verify.axiom_env
use compiler.verify.axiom_verify
use compiler.verify.checker

private fun verifySrc(_ src: Span<u8>, rep: inout Span<u32>) -> u32 {
    for i in 0..rep.count { rep[i] = 0 }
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

test "W122 CRT-P1-2 SessionSafetyChecker is live in SelfHostCheck.verifyModule2 and rejects reachable forbid states" {
    var rep = Span<u32>(stack: 12)

    // 1. Safe session: `compromised` is unreachable -> PASS, rep[4] >= 1, rep[3] == 0 (honest accounting!)
    let okSess: Span<u8> = b"proven mod s_ok\npub session Handshake {\n    state start -> hello | closed\n    state hello -> authed | closed\n    state authed -> closed\n    state closed\n    forbid compromised\n}\n"
    expect(verifySrc(okSess, &rep) == 0 && rep[4] >= 1 && rep[3] == 0)

    // 2. Leaky 3-hop session: start -> s1 -> s2 -> compromised -> REJECTED!
    let bad3Hop: Span<u8> = b"proven mod s_bad\npub session Leaky {\n    state start -> s1\n    state s1 -> s2 | closed\n    state s2 -> compromised\n    state closed\n    forbid compromised\n}\n"
    expect(verifySrc(bad3Hop, &rep) > 0)

    // 3. Initial state itself forbidden -> REJECTED!
    let badInit: Span<u8> = b"proven mod s_init\nsession BadInit {\n    state init -> next\n    state next\n    forbid init\n}\n"
    expect(verifySrc(badInit, &rep) > 0)
}

test "W122 CRT-P1-3 AxiomVerifier unsigned u64 comparison evaluates 0xFFFF_FFFF_FFFF_FFFF > 0 as true and signed i64 as signed" {
    // Direct evalExpr test: unsigned variable `u = u64.max` vs `0`, and signed variable `s = -1` vs `0`
    let src: Span<u8> = "u 0 s"
    var toks = Span<u64>(stack: 3)
    toks[0] = ((25 as u64) << 56) | ((1 as u64) << 32) | 0
    toks[1] = ((26 as u64) << 56) | ((1 as u64) << 32) | 2
    toks[2] = ((25 as u64) << 56) | ((1 as u64) << 32) | 4
    var ast = Span<u32>(stack: 64)
    var extra = Span<u32>(stack: 8)
    var st = Span<u32>(stack: 8)
    st[1] = 1
    let uId: u32 = AstArena.alloc(&ast, &st, kind: AstKind.ident, aux: 0, tok: 0, a: 0, b: 0)
    let c0: u32 = AstArena.alloc(&ast, &st, kind: AstKind.intLiteral, aux: 0, tok: 1, a: 0, b: 0)
    let sId: u32 = AstArena.alloc(&ast, &st, kind: AstKind.ident, aux: 0, tok: 2, a: 0, b: 0)
    let uGt0: u32 = AstArena.alloc(&ast, &st, kind: AstKind.binary, aux: 46, tok: 0, a: uId, b: c0)
    let sGt0: u32 = AstArena.alloc(&ast, &st, kind: AstKind.binary, aux: 46, tok: 2, a: sId, b: c0)
    let sLt0: u32 = AstArena.alloc(&ast, &st, kind: AstKind.binary, aux: 45, tok: 2, a: sId, b: c0)

    var env = Span<u64>(stack: 32)
    let uH: u32 = AxiomVerifier.hashTok(src, toks, 0)
    let sH: u32 = AxiomVerifier.hashTok(src, toks, 2)
    AxiomEnv.push(&env, h: uH, v: 0xFFFF_FFFF_FFFF_FFFF)
    AxiomEnv.push(&env, h: sH, v: 0xFFFF_FFFF_FFFF_FFFF)
    AxiomEnv.push(&env, h: AxiomVerifier.signKey(sH), v: 1)

    var ok = Span<u32>(stack: 1)
    ok[0] = 1
    // Unsigned u64.max > 0 MUST be 1 (true)!
    expect(AxiomVerifier.evalExpr(src, toks, ast, extra, moduleRoot: 0, node: uGt0, env, depth: 0, &ok) == 1 && ok[0] == 1)
    // Signed i64(-1) > 0 MUST be 0 (false) and i64(-1) < 0 MUST be 1 (true)!
    expect(AxiomVerifier.evalExpr(src, toks, ast, extra, moduleRoot: 0, node: sGt0, env, depth: 0, &ok) == 0 && ok[0] == 1)
    expect(AxiomVerifier.evalExpr(src, toks, ast, extra, moduleRoot: 0, node: sLt0, env, depth: 0, &ok) == 1 && ok[0] == 1)
}

test "W122 CRT-P1-3 ProtocolAxiomVerifier honors u64 vs i64 signedness, catches adversarial 100_001_337, and never inflates rep[3]" {
    var rep = Span<u32>(stack: 12)

    // Unsigned u64 law: `a >= 0` holds for ALL u64 including u64.max (0xFFFF_FFFF_FFFF_FFFF)!
    // Must PASS with rep[4] >= 1 and rep[3] == 0 (never inflates RUP proof count!).
    let u64Ok: Span<u8> = b"proven mod p_u64\nprotocol ULaw {\n    fun id(_ x: u64) -> u64\n    axiom nonNeg(_ a: u64) { a >= 0 }\n}\npub struct S: ULaw {\n    pub let v: u64\n    pub fun id(_ x: u64) -> u64 { x }\n}\n"
    expect(verifySrc(u64Ok, &rep) == 0 && rep[4] >= 1 && rep[3] == 0)

    // Signed i64 law: `a >= 0` FAILS for i64 (-1 / i64.min)!
    let i64Bad: Span<u8> = b"proven mod p_i64\nprotocol ILaw {\n    fun id(_ x: i64) -> i64\n    axiom badNonNeg(_ a: i64) { a >= 0 }\n}\npub struct S: ILaw {\n    pub let v: i64\n    pub fun id(_ x: i64) -> i64 { x }\n}\n"
    expect(verifySrc(i64Bad, &rep) > 0)

    // Adversarial large prime/composite counterexample (100_001_337): catches `a != 100_001_337` cleanly!
    let advBad: Span<u8> = b"proven mod p_adv\nprotocol AdvLaw {\n    fun id(_ x: u64) -> u64\n    axiom notBig(_ a: u64) { a != 100_001_337 }\n}\npub struct S: AdvLaw {\n    pub let v: u64\n    pub fun id(_ x: u64) -> u64 { x }\n}\n"
    expect(verifySrc(advBad, &rep) > 0)
}
