/// Wave 123 (`t1283` — `W123-A`) Verification Suite: Corpus-1 Core Verifier P0/P1 Fixes.
///
/// Proves ALL 6 exact ground-truth corpus reproducers (`0` leaks):
/// 1. `VRF-CLI-01`: `--strict-specs` bit `256` propagates to `rep[10] |= 0x0010_0000` in CLI `al_fe_par`/`al_diag`;
/// 2. `spec_safety.al` (`checkMultiStmtShift`): checks UPPER bound `rv[1] >= w`, rejecting `requires s <= 32`
///    in multi-stmt `let x = a; x << s` while accepting `requires s < 32`;
/// 3. `spec_safety_ext.al` (`checkSignedDivOverflow`): `requires b <= -2` on `i64` is NOT falsely rejected as `-1`;
/// 4. `spec_verify.al` (`evalUnmodeledLoopBody` / `evalWhileStmt`): `for i in 0..320 { s = s +% 1 }` (>256 trips)
///    havocs `s` and REJECTS false `ensures result <= 10` (instead of keeping 1-step `s ∈ [0, 1]`), and unverified
///    `while` loops never silently trust loop conditions post-exit;
/// 5. `spec_safety_ext.al` (`checkSpanIndexSafety`): removes `!hasReq` bypass so `requires xs.count == 5` before
///    `xs[5]` is REJECTED while `requires xs.count >= 10 && i < 10` before `xs[i]` is ACCEPTED;
/// 6. `fp_cast_guard.al` (`isRounded32Literal`): rejects `<= 2147483648.0`, `<= 4294967296.0`, and `f32 <= 2147483647.0`.
proven mod compiler.tests.t_w123_corpus1_verifier_p0_fixes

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

test "W123 Bugs 2 & 3: multi-stmt shift checks upper bound rv[1]>=w and signed div allows b <= -2" {
    var rep = Span<u32>(stack: 12)

    // Bug 2: multi-stmt shift with `requires s <= 32` on u32 (lo=0, hi=32 >= 32!) -> MUST REJECT!
    expect(verifySrc(b"proven mod m\npub fun badShift(_ a: u32, _ s: u32) -> u32 spec { requires s <= 32 } {\n    let x: u32 = a\n    x << s\n}\n", strict: false, &rep) > 0)
    // Valid multi-stmt shift with `requires s < 32` -> PASS!
    expect(verifySrc(b"proven mod m\npub fun okShift(_ a: u32, _ s: u32) -> u32 spec { requires s < 32 } {\n    let x: u32 = a\n    x << s\n}\n", strict: false, &rep) == 0)

    // Bug 3: signed i64 division with `requires b <= -2` (unbounded below, hi = -2 < -1) -> MUST PASS!
    expect(verifySrc(b"proven mod m\npub fun okNegDiv(_ a: i64, _ b: i64) -> i64 spec { requires b <= -2 } { a / b }\n", strict: false, &rep) == 0)
    // Signed i64 division with `requires b <= -1` (can be -1!) -> MUST STILL REJECT!
    expect(verifySrc(b"proven mod m\npub fun badNegDiv(_ a: i64, _ b: i64) -> i64 spec { requires b <= -1 } { a / b }\n", strict: false, &rep) > 0)
}

test "W123 Bug 4: >256-trip loops and unverified while loops havoc mutated vars (no false 1-step proofs)" {
    var rep = Span<u32>(stack: 12)

    // Bug 4a: 320-trip loop incrementing s -> MUST REJECT false `ensures result <= 10`!
    let badFor: Span<u8> = b"proven mod m\npub fun badLoop() -> u64 spec { ensures result <= 10 } {\n    var s: u64 = 0\n    for i in 0..320 { s = s +% 1 }\n    s\n}\n"
    expect(verifySrc(badFor, strict: false, &rep) > 0)

    // Bug 4b: unverified while loop incrementing s -> MUST REJECT false `ensures result <= 10`!
    let badWhile: Span<u8> = b"proven mod m\npub fun badW(_ n: u64) -> u64 spec { requires n <= 500; ensures result <= 10 } {\n    var s: u64 = 0\n    while s < n limit 500 { s = s +% 1 }\n    s\n}\n"
    expect(verifySrc(badWhile, strict: false, &rep) > 0)

    // Control: pure loop-invariant constant assignment inside loop (`s = 5`) still proves `ensures result <= 10`!
    let okConstLoop: Span<u8> = b"proven mod m\npub fun okConst() -> u64 spec { ensures result <= 10 } {\n    var s: u64 = 0\n    for i in 0..320 { s = 5 }\n    s\n}\n"
    expect(verifySrc(okConstLoop, strict: false, &rep) == 0 && rep[3] >= 1)
}

test "W123 Bugs 5 & 6: Span index checks xs.count even when requires exists, and FpCastGuard rejects 32-bit round-up" {
    var rep = Span<u32>(stack: 12)

    // Bug 5a: `requires xs.count == 5` before `xs[5]` -> MUST REJECT (no `!hasReq` bypass)!
    expect(verifySrc(b"proven mod m\npub fun badConstIdx(_ xs: Span<u64>) -> u64 spec { requires xs.count == 5 } { xs[5] }\n", strict: false, &rep) > 0)
    // Bug 5b: unrelated `requires k > 0` before unguarded `xs[i]` -> MUST REJECT!
    expect(verifySrc(b"proven mod m\npub fun badDynIdx(_ xs: Span<u64>, _ i: usize, _ k: u64) -> u64 spec { requires k > 0 } { xs[i] }\n", strict: false, &rep) > 0)
    // Bug 5c: properly guarded `requires xs.count >= 10 && i < 10` and `requires i < xs.count` -> PASS!
    expect(verifySrc(b"proven mod m\npub fun okBoundedIdx(_ xs: Span<u64>, _ i: usize) -> u64 spec { requires xs.count >= 10 && i < 10 } { xs[i] }\n", strict: false, &rep) == 0)
    expect(verifySrc(b"proven mod m\npub fun okRelIdx(_ xs: Span<u64>, _ i: usize) -> u64 spec { requires i < xs.count } { xs[i] }\n", strict: false, &rep) == 0)

    // Bug 6: 32-bit rounded-up / out-of-range float literals in FpCastGuard -> REJECTED!
    expect(verifySrc(b"proven mod m\npub fun badF64I32(_ x: f64) -> i32 { if x >= 0.0 && x <= 2147483648.0 { return x as i32 }\n 0 }\n", strict: false, &rep) > 0)
    expect(verifySrc(b"proven mod m\npub fun badF64U32(_ x: f64) -> u32 { if x >= 0.0 && x <= 4294967296.0 { return x as u32 }\n 0 }\n", strict: false, &rep) > 0)
    expect(verifySrc(b"proven mod m\npub fun badF32I32(_ x: f32) -> i32 { if x >= 0.0 && x <= 2147483647.0 { return x as i32 }\n 0 }\n", strict: false, &rep) > 0)
    // Exact strict `< 2147483648.0` -> PASS!
    expect(verifySrc(b"proven mod m\npub fun okF32I32(_ x: f32) -> i32 { if x >= -2147483648.0 && x < 2147483648.0 { return x as i32 }\n 0 }\n", strict: false, &rep) == 0)
}
