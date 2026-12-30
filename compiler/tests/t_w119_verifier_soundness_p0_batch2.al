/// Wave 119 (`t1240` — `W119-A`) Verification Suite: P0 Verifier Soundness Batch 2.
///
/// Proves via live `SelfHostCheck.verifyModule2` adversarial probes & valid counterparts (`0` leaks):
/// 1. `P1e`/`P4c` Multi-statement body safety: rejects multi-stmt `let x = a; x / b` (`INT_MIN / -1` and
///    div-by-zero), `let s = 32; x << s` (exact bitwidth shift poison), and `let k = i; xs[k]` (unguarded
///    dynamic Span OOB), while accepting guarded multi-stmt versions (`if i >= xs.count { return 0 }`, `requires b > 0`);
/// 2. `P5d` Non-constant variable call-site `requires` propagation: rejects `requires y < 0` calling
///    `needsPos(y)` (`requires x > 0`) AND `let z = y; needsPos(z)`, while accepting `requires y > 0` and
///    dead-branch `if y > 0 { return needsPos(y) }`;
/// 3. `PRF-C4` Struct-scoped static method call-site `requires`: rejects `S.callee(0)` and `requires y < 5`
///    calling `S.callee(y)` when `S.callee` has `requires x >= 10`, while accepting `S.callee(10)` and `requires y >= 10`.
proven mod compiler.tests.t_w119_verifier_soundness_p0_batch2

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

test "W119 P1e/P4c multi-statement body safety catches div overflow, div-by-zero, shift poison, and unguarded Span index" {
    // Reject: multi-stmt i32 INT_MIN / -1 via `let x = a; x / b`
    expect(verifySrc(b"proven mod m\npub fun badDiv(_ a: i32, _ b: i32) -> i32 spec { requires b != 0 } {\n    let x: i32 = a\n    x / b\n}\n") > 0)
    // Reject: multi-stmt div-by-zero via `let y = b; a / y`
    expect(verifySrc(b"proven mod m\npub fun badZero(_ a: i64, _ b: i64) -> i64 spec { requires a >= 0 } {\n    let y: i64 = b\n    a / y\n}\n") > 0)
    // Reject: multi-stmt shift poison via `let s: u32 = 32; x << s`
    expect(verifySrc(b"proven mod m\npub fun badShift(_ x: u32) -> u32 {\n    let s: u32 = 32\n    x << s\n}\n") > 0)
    // Reject: multi-stmt unguarded dynamic Span OOB via `let k = i; xs[k]`
    expect(verifySrc(b"proven mod m\npub fun badIdx(_ xs: Span<u64>, _ i: usize) -> u64 {\n    let k: usize = i\n    xs[k]\n}\n") > 0)

    // Accept: guarded multi-stmt versions
    expect(verifySrc(b"proven mod m\npub fun okDiv(_ a: i32, _ b: i32) -> i32 spec { requires b > 0 } {\n    let x: i32 = a\n    x / b\n}\n") == 0)
    expect(verifySrc(b"proven mod m\npub fun okShift(_ x: u32) -> u32 {\n    let s: u32 = 31\n    x << s\n}\n") == 0)
    expect(verifySrc(b"proven mod m\npub fun okIdx(_ xs: Span<u64>, _ i: usize) -> u64 {\n    if i >= xs.count { return 0 }\n    let k: usize = i\n    xs[k]\n}\n") == 0)
    expect(verifySrc(b"proven mod m\npub fun okReqIdx(_ xs: Span<u64>, _ i: usize) -> u64 spec { requires i < xs.count } {\n    let k: usize = i\n    xs[k]\n}\n") == 0)
}

test "W119 P5d non-constant variable call-site requires propagation rejects violated variable bounds and accepts guarded" {
    // Reject: `requires y < 0` calling `needsPos(y)` (`requires x > 0`)
    expect(verifySrc(b"proven mod m\nfun needsPos(_ x: i64) -> i64 spec { requires x > 0 } { x }\npub fun bad(_ y: i64) -> i64 spec { requires y < 0 } { needsPos(y) }\n") > 0)
    // Reject: `let z = y; needsPos(z)` with `requires y < 0`
    expect(verifySrc(b"proven mod m\nfun needsPos(_ x: i64) -> i64 spec { requires x > 0 } { x }\npub fun badLet(_ y: i64) -> i64 spec { requires y < 0 } {\n    let z: i64 = y\n    needsPos(z)\n}\n") > 0)
    // Reject: upper-bounded caller `requires y >= 10` calling `needsSmall(y)` (`requires x < 5`)
    expect(verifySrc(b"proven mod m\nfun needsSmall(_ x: i64) -> i64 spec { requires x < 5 } { x }\npub fun badHi(_ y: i64) -> i64 spec { requires y >= 10 } { needsSmall(y) }\n") > 0)

    // Accept: satisfied variable bounds & dead guarded branch
    expect(verifySrc(b"proven mod m\nfun needsPos(_ x: i64) -> i64 spec { requires x > 0 } { x }\npub fun ok(_ y: i64) -> i64 spec { requires y > 0 } { needsPos(y) }\n") == 0)
    expect(verifySrc(b"proven mod m\nfun needsPos(_ x: i64) -> i64 spec { requires x > 0 } { x }\npub fun okDead(_ y: i64) -> i64 spec { requires y < 0 } {\n    if y > 0 { return needsPos(y) }\n    0\n}\n") == 0)
}

test "W119 PRF-C4 struct-scoped static method call-site requires rejects constant and variable violations" {
    // Reject: constant violation `S.callee(0)` against `requires x >= 10`
    expect(verifySrc(b"proven mod m\npub struct S {\n    pub static fun callee(_ x: i64) -> i64 spec { requires x >= 10 } { x }\n}\npub fun badConst() -> i64 { S.callee(0) }\n") > 0)
    // Reject: variable violation `requires y < 5` calling `S.callee(y)`
    expect(verifySrc(b"proven mod m\npub struct S {\n    pub static fun callee(_ x: i64) -> i64 spec { requires x >= 10 } { x }\n}\npub fun badVar(_ y: i64) -> i64 spec { requires y < 5 } { S.callee(y) }\n") > 0)

    // Accept: satisfied constant & variable calls to `S.callee`
    expect(verifySrc(b"proven mod m\npub struct S {\n    pub static fun callee(_ x: i64) -> i64 spec { requires x >= 10 } { x }\n}\npub fun okConst() -> i64 { S.callee(10) }\npub fun okVar(_ y: i64) -> i64 spec { requires y >= 10 } { S.callee(y) }\n") == 0)
}
