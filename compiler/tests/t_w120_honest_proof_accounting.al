/// Wave 120 (`t1245` — `W120-A`) Verification Suite: Honest RUP Proof Accounting & Separate TCB Self-Check.
///
/// Proves (`VRF-T01` + `PRF-P0-4`, `0` leaks):
/// 1. Empty module -> `0` errors, `rep[3] == 0` (TCB self-check passes & sets `rep[11] & 1`, zero inflation);
/// 2. Module with 0-`ensures` function -> `0` errors, `rep[3] == 0`;
/// 3. Literal `ensures true` -> `0` errors, `rep[3] == 0` (trivial tautology never inflates RUP proof count),
///    while literal `ensures false` -> still rejected fail-closed (`errs > 0`);
/// 4. Genuine `requires x <= 10; ensures result <= 15` -> `0` errors, `rep[3] >= 1` (real RUP-certified proof);
/// 5. `DriverDiag.isDiagInlineFlag("--stats")` recognizes `--stats` for `al verify --stats` tier `T0..T3` output.
proven mod compiler.tests.t_w120_honest_proof_accounting

use compiler.ast.parse_mod
use compiler.driver.al_diag
use compiler.lexer.lexer
use compiler.sema.symbols
use compiler.verify.checker

private fun verifySrc(_ src: Span<u8>, rep: inout Span<u32>) -> u32 {
    for i in 0..rep.count { rep[i] = 0 }
    var toks = Span<u64>.allocate(count: 1024)
    defer { toks.deallocate() }
    var scratch = Span<u8>(stack: 16)
    let tn: usize = lexTokenize(src, &toks, &scratch)
    var ast = Span<u32>.allocate(count: 4096)
    defer { ast.deallocate() }
    var extra = Span<u32>.allocate(count: 1024)
    defer { extra.deallocate() }
    var st = Span<u32>(stack: 8)
    let root: u32 = AstModParser.parseModule(src, toks[0..tn], &ast, &extra, &st)
    if root == 0 || st[3] != 0 { return 999 }
    var syms = Span<u64>.allocate(count: 2048)
    defer { syms.deallocate() }
    var symSt = Span<u32>(stack: 4)
    let symCnt: u32 = SemaTable.indexModule(src, toks[0..tn], ast, extra, moduleRoot: root, fileIdentifier: 0, &syms, &symSt)
    SelfHostCheck.verifyModule2(src, toks[0..tn], ast, extra, syms, symbolCount: symCnt, moduleRoot: root, &rep)
}

test "W120 empty, 0-ensures, and literal ensures-true modules report 0 RUP proofs with TCB self-check ok" {
    var rep = Span<u32>(stack: 12)

    // (a) Empty module -> 0 errors, 0 user RUP proofs, TCB self-check bit (rep[11] & 1) set!
    expect(verifySrc(b"proven mod empty_m\n", &rep) == 0)
    expect(rep[2] == 0 && rep[3] == 0 && (rep[11] & 1) != 0)

    // (b) 0-ensures function -> 0 errors, 0 user RUP proofs, TCB ok!
    expect(verifySrc(b"proven mod no_ens\npub fun inc(_ x: u64) -> u64 spec { effects no_alloc, no_recursion } { x +% 1 }\n", &rep) == 0)
    expect(rep[0] == 1 && rep[2] == 0 && rep[3] == 0 && (rep[11] & 1) != 0)

    // (c) Literal `ensures true` -> 0 errors, 0 user RUP proofs (no tautology inflation!); `ensures false` -> rejected!
    expect(verifySrc(b"proven mod triv\npub fun f(_ x: u64) -> u64 spec { ensures true } { x }\n", &rep) == 0)
    expect(rep[2] == 0 && rep[3] == 0 && (rep[11] & 1) != 0)
    expect(verifySrc(b"proven mod bad_triv\npub fun f(_ x: u64) -> u64 spec { ensures false } { x }\n", &rep) > 0)
}

test "W120 genuine bounded ensures increments rep[3] >= 1 and --stats flag is recognized by DriverDiag" {
    var rep = Span<u32>(stack: 12)

    // (d) Genuine obligation `requires x <= 10; ensures result <= 15` -> 0 errors, rep[3] >= 1!
    expect(verifySrc(b"proven mod real_rup\npub fun add5(_ x: u64) -> u64 spec { requires x <= 10; ensures result <= 15 } { x + 5 }\n", &rep) == 0)
    expect(rep[2] == 0 && rep[3] >= 1 && (rep[11] & 1) != 0)

    // Two genuine obligations -> rep[3] >= 2
    expect(verifySrc(b"proven mod two_rup\npub fun clamp10(_ x: u64) -> u64 spec { requires x <= 10; ensures result >= 5; ensures result <= 15 } { x + 5 }\n", &rep) == 0)
    expect(rep[2] == 0 && rep[3] >= 2)

    expect(DriverDiag.isDiagInlineFlag("--stats"))
}
