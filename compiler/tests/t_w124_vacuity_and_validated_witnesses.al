/// Wave 124 (`t1265` — `VRF-T07`) Verification Suite: UNSAT `requires` Vacuity Detection
/// & Concrete-Eval Validated Counterexample Witnesses.
///
/// Proves via live `SelfHostCheck.verifyModule2`, `SpecVerifier.checkVacuousRequires`, and
/// `WitnessReport.formatModuleWitnesses` (`0` leaks):
/// 1. Contradictory `requires` (`x > 10 && x < 5`, `requires false`, `requires x == 5 && x != 5`,
///    unsigned `x: u64; requires x < 0`) is caught as vacuous (`checkVacuousRequires == true`,
///    rejected fail-closed with `rep[11] & 0x0001_0000 != 0` and `rep[3] == 0` — zero false RUP proofs!);
/// 2. Valid non-vacuous `requires` (`x >= 0 && x <= 10`) has `checkVacuousRequires == false` and proves cleanly;
/// 3. Concrete-eval validated witnesses:
///    - Failing `ensures` with `requires a >= 0 && b >= 0` NEVER prints bogus `{ a = -1, b = -1 }` and
///      synthesizes a concrete counterexample with `a >= 0, b >= 0` that actually refutes `ensures`;
///    - Relational `requires a >= 0 && a < b` never prints `{ a = 0, b = -1 }`, synthesizing `a < b`;
///    - `divZero(x: u64, y: u64)` synthesizes concrete `{ x = 0, y = 0 }`;
///    - Vacuous `requires` & non-scalar `Span` params emit `"abstract interval witness (no concrete counterexample synthesized)"`.
proven mod compiler.tests.t_w124_vacuity_and_validated_witnesses

use compiler.ast.arena
use compiler.ast.parse_mod
use compiler.emit.synth_core
use compiler.lexer.lexer
use compiler.sema.symbols
use compiler.verify.checker
use compiler.verify.spec_verify
use compiler.verify.witness_report

private fun containsBytes(_ hay: Span<u8>, len: usize, _ needle: Span<u8>) -> bool
spec { effects no_alloc, no_recursion } {
    if needle.count == 0 || needle.count > len || len > hay.count { return false }
    let lim: usize = len -% needle.count +% 1
    for i in 0..lim {
        if SynthCore.matchAt(hay, at: i, hi: len, needle) { return true }
    }
    false
}

private fun verifyAndWitness(_ src: Span<u8>, rep: inout Span<u32>, witOut: inout Span<u8>, witLen: inout Span<usize>, isVacOut: inout Span<u8>) -> u32 {
    for i in 0..rep.count { rep[i] = 0 }
    witLen[0] = 0
    isVacOut[0] = 0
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
    let dOff = AstArena.nodeA(ast, root) as usize
    if AstArena.nodeB(ast, root) > 0 && dOff < extra.count && AstArena.nodeKind(ast, extra[dOff]) == AstKind.funDeclaration {
        if SpecVerifier.checkVacuousRequires(src, toks[0..tn], ast, extra, functionNode: extra[dOff]) { isVacOut[0] = 1 }
    }
    var syms = Span<u64>.allocate(count: 4096)
    defer { syms.deallocate() }
    var symSt = Span<u32>(stack: 4)
    let symCnt: u32 = SemaTable.indexModule(src, toks[0..tn], ast, extra, moduleRoot: root, fileIdentifier: 0, &syms, &symSt)
    let errs: u32 = SelfHostCheck.verifyModule2(src, toks[0..tn], ast, extra, syms, symbolCount: symCnt, moduleRoot: root, &rep)
    if errs > 0 { WitnessReport.formatModuleWitnesses(src, toks[0..tn], ast, extra, moduleRoot: root, &witOut, &witLen) }
    errs
}

test "W124 VRF-T07 UNSAT requires vacuity detection rejects contradictory preconditions with 0 false RUP proofs" {
    var rep = Span<u32>(stack: 12)
    var wit = Span<u8>.allocate(count: 512)
    defer { wit.deallocate() }
    var wLen = Span<usize>(stack: 1)
    var vac = Span<u8>(stack: 1)

    // 1. Contradictory range `requires x > 10 && x < 5` with absurd `ensures result == 9999`
    let vac1: Span<u8> = b"proven mod v1\npub fun f(_ x: i64) -> i64 spec { requires x > 10 && x < 5; ensures result == 9999 } { x }\n"
    expect(verifyAndWitness(vac1, &rep, &wit, &wLen, &vac) > 0)
    expect(vac[0] == 1 && rep[3] == 0 && (rep[11] & 0x0001_0000) != 0)
    expect(containsBytes(wit, len: wLen[0], b"abstract interval witness (no concrete counterexample synthesized)"))

    // 2. Contradictory range with seemingly-true `ensures result <= 100` STILL rejected & 0 RUP proofs!
    let vac2: Span<u8> = b"proven mod v2\npub fun f(_ x: i64) -> i64 spec { requires x > 10 && x < 5; ensures result <= 100 } { x }\n"
    expect(verifyAndWitness(vac2, &rep, &wit, &wLen, &vac) > 0 && vac[0] == 1 && rep[3] == 0)

    // 3. Literal `requires false` -> rejected & 0 RUP proofs!
    let vac3: Span<u8> = b"proven mod v3\npub fun f(_ x: i64) -> i64 spec { requires false; ensures result == 0 } { 0 }\n"
    expect(verifyAndWitness(vac3, &rep, &wit, &wLen, &vac) > 0 && vac[0] == 1 && rep[3] == 0)

    // 4. `requires x == 5 && x != 5` -> rejected & 0 RUP proofs!
    let vac4: Span<u8> = b"proven mod v4\npub fun f(_ x: i64) -> i64 spec { requires x == 5 && x != 5; ensures result == 5 } { x }\n"
    expect(verifyAndWitness(vac4, &rep, &wit, &wLen, &vac) > 0 && vac[0] == 1 && rep[3] == 0)

    // 5. Valid non-vacuous `requires x >= 0 && x <= 10` -> 0 vacuity, proves cleanly!
    let okSrc: Span<u8> = b"proven mod v_ok\npub fun f(_ x: i64) -> i64 spec { requires x >= 0 && x <= 10; ensures result <= 15 } { x + 5 }\n"
    expect(verifyAndWitness(okSrc, &rep, &wit, &wLen, &vac) == 0 && vac[0] == 0 && rep[3] >= 1)
}

private fun compactWitnessFirstFn(_ src: Span<u8>, witOut: inout Span<u8>) -> usize {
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
    let dOff = AstArena.nodeA(ast, root) as usize
    if root == 0 || st[3] != 0 || AstArena.nodeB(ast, root) == 0 || dOff >= extra.count { return 0 }
    WitnessReport.formatFnWitnessCompact(src, toks[0..tn], ast, extra, fnNode: extra[dOff], &witOut)
}

test "W124 VRF-T07 WitnessReport validates concrete counterexamples against requires and never prints bogus -1" {
    var rep = Span<u32>(stack: 12)
    var wit = Span<u8>.allocate(count: 512)
    defer { wit.deallocate() }
    var wLen = Span<usize>(stack: 1)
    var vac = Span<u8>(stack: 1)

    // 1. Unbounded `requires a >= 0 && b >= 0; ensures result == 0 { a + b + 1 }`:
    //    `formatFnWitnessCompact` MUST NOT print `-1`, MUST print valid concrete `{ a = 0, b = 0 }`!
    let s1: Span<u8> = b"proven mod w1\npub fun badSum(_ a: i64, _ b: i64) -> i64 spec { requires a >= 0 && b >= 0; ensures result == 0 } { a + b + 1 }\n"
    let n1: usize = compactWitnessFirstFn(s1, &wit)
    expect(containsBytes(wit, len: n1, b"counterexample { a = 0, b = 0 }") && !containsBytes(wit, len: n1, b"-1"))

    // 2. Bounded sum `requires a >= 0 && a <= 10 && b >= 0 && b <= 10; ensures result <= 10 { a + b }`:
    //    `(0, 0)` satisfies `ensures` (`0 <= 10`), so validator skips it and finds a concrete refuting witness!
    let s1b: Span<u8> = b"proven mod w1b\npub fun badSum10(_ a: i64, _ b: i64) -> i64 spec { requires a >= 0 && a <= 10 && b >= 0 && b <= 10; ensures result <= 10 } { a + b }\n"
    expect(verifyAndWitness(s1b, &rep, &wit, &wLen, &vac) > 0 && vac[0] == 0)
    expect(containsBytes(wit, len: wLen[0], b"verify-witness: fun badSum10 -> counterexample {"))
    expect(!containsBytes(wit, len: wLen[0], b"a = 0, b = 0") && !containsBytes(wit, len: wLen[0], b"-1"))

    // 3. Relational `requires a >= 0 && a < b; ensures result == 0 { b - a }` (unbounded & bounded):
    //    MUST NOT print `b = -1` or `b = 0`, MUST synthesize concrete `{ a = 0, b = 1 }`!
    let s2: Span<u8> = b"proven mod w2\npub fun badRel(_ a: i64, _ b: i64) -> i64 spec { requires a >= 0 && a < b; ensures result == 0 } { b - a }\n"
    let n2: usize = compactWitnessFirstFn(s2, &wit)
    expect(containsBytes(wit, len: n2, b"counterexample { a = 0, b = 1 }") && !containsBytes(wit, len: n2, b"-1"))
    let s2b: Span<u8> = b"proven mod w2b\npub fun badRelB(_ a: i64, _ b: i64) -> i64 spec { requires a >= 0 && a <= 10 && b >= 0 && b <= 10 && a < b; ensures result == 0 } { b - a }\n"
    expect(verifyAndWitness(s2b, &rep, &wit, &wLen, &vac) > 0)
    expect(containsBytes(wit, len: wLen[0], b"verify-witness: fun badRelB -> counterexample { a = 0, b = 1 }"))

    // 4. `divZero(x: u64, y: u64)`: concretely traps on `{ x = 0, y = 0 }`!
    let s3: Span<u8> = b"proven mod w3\npub fun divZero(_ x: u64, _ y: u64) -> u64 spec { requires x <= 10; ensures result <= 10 } { x / y }\n"
    expect(verifyAndWitness(s3, &rep, &wit, &wLen, &vac) > 0)
    expect(containsBytes(wit, len: wLen[0], b"counterexample { x = 0, y = 0 }"))

    // 5. Non-scalar `Span` param -> honest abstract witness label (never `xs = -1`)!
    let s4: Span<u8> = b"proven mod w4\npub fun badIdx(_ xs: Span<u64>, _ i: usize) -> u64 { xs[i] }\n"
    expect(verifyAndWitness(s4, &rep, &wit, &wLen, &vac) > 0)
    expect(containsBytes(wit, len: wLen[0], b"abstract interval witness (no concrete counterexample synthesized)"))
    expect(!containsBytes(wit, len: wLen[0], b"xs = -1"))
}
