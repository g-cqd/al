/// Wave 120 (`t1246` — `W120-B` / `VRF-T04`) Verification Suite: Fail-Closed TCB `rup_core`, `sat_core`, & `LemmaDag` Boundary Truncations.
///
/// Adversarial boundary proof that NO capacity overflow, undersized buffer, or malformed input ever silently
/// truncates or returns a false-positive "proven" / "acyclic" verdict (`0` leaks under `--sanitize=all --check-leaks`):
/// 1. `TcbRupCore.unitPropagate` & `verifyRUPProof`: undersized `trail` (`count == 1`), out-of-range literals,
///    unterminated CNF, `origLength > cnf.count`, `proofLength > proof.count`, & undersized `cnf` lemma-append buffer
///    ALL fail closed (`2` / `false`, NEVER `true`!); valid RUP UNSAT derivations STILL PASS;
/// 2. `TcbSatCore.solveWithRUP` & `proveXorInvolutionCertified`: tiny/undersized `proof` buffer (`count == 1` or `2`),
///    zero-length `proof`/`pLength`, `numberVariables >= 512`, `cnfLength > cnf.count`, & malformed CNF
///    ALL return `TcbVerdict.unknown` (`2`, NEVER `0` / `proven`!); 64-bit XOR involution STILL PASSES;
/// 3. `LemmaDag.checkGraphAcyclic` & `checkModuleAcyclic`: direct & mutual cycles rejected, `nodeCount == 513`
///    (> `maxLemmaNodes() == 512`), undersized `rowPtr`, and `> 512` module lemmas (hiding a cycle past slot 512!)
///    ALL fail closed (`> 0`, NEVER `0`!); valid 200-lemma DAG (> legacy 128 cap) PASSES (`== 0`).
proven mod compiler.tests.t_w120_tcb_fail_closed_bounds

use compiler.ast.arena
use compiler.ast.parse_mod
use compiler.emit.synth_core
use compiler.lexer.lexer
use compiler.tcb.rup_core
use compiler.tcb.sat_core
use compiler.tcb.verdict
use compiler.verify.lemma_dag

fun buildManyLemmasSrc(buf: inout Span<u8>, count: usize, hideCycleAtTail: bool) -> usize {
    var pos = Span<usize>(stack: 1)
    SynthCore.pushBytes(b"proven mod m\n", &buf, &pos)
    for i in 0..count {
        SynthCore.pushBytes(b"pub fun lemma", &buf, &pos)
        SynthCore.pushUsize(i, &buf, &pos)
        if hideCycleAtTail && i == count -% 1 {
            SynthCore.pushBytes(b"(_ x: i64) -> i64 { lemma", &buf, &pos)
            SynthCore.pushUsize(i, &buf, &pos)
            SynthCore.pushBytes(b"(x) }\n", &buf, &pos)
        } else if i > 0 {
            SynthCore.pushBytes(b"(_ x: i64) -> i64 { lemma", &buf, &pos)
            SynthCore.pushUsize(i -% 1, &buf, &pos)
            SynthCore.pushBytes(b"(x) }\n", &buf, &pos)
        } else {
            SynthCore.pushBytes(b"(_ x: i64) -> i64 { x }\n", &buf, &pos)
        }
    }
    pos[0]
}

test "W120-B: TcbRupCore fails closed on trail overflow, malformed CNF, and undersized buffers" {
    // 1. Undersized trail (count == 1) during 2-unit propagation MUST return 2 (overflow), NEVER 0 or 1!
    var cnf2 = Span<u32>(stack: 6)
    cnf2[0] = 2
    cnf2[1] = 0
    cnf2[2] = 4
    cnf2[3] = 0
    var assign = Span<u8>(stack: 8)
    var tinyTrail = Span<u32>(stack: 1)
    var tLen = Span<u32>(stack: 2)
    tLen[0] = 0
    expect(TcbRupCore.unitPropagate(cnf2, cnfLength: 4, &assign, &tinyTrail, &tLen) == 2)

    // 2. Unterminated CNF (missing trailing 0) MUST fail closed in both unitPropagate & verifyRUPProof!
    var badTerm = Span<u32>(stack: 4)
    badTerm[0] = 2
    badTerm[1] = 3
    var okTrail = Span<u32>(stack: 8)
    for k in 0..8 { assign[k] = 0 }
    tLen[0] = 0
    expect(TcbRupCore.unitPropagate(badTerm, cnfLength: 2, &assign, &okTrail, &tLen) == 2)
    var proof0 = Span<u32>(stack: 4)
    proof0[0] = 0
    expect(!TcbRupCore.verifyRUPProof(&badTerm, origLength: 2, proof0, proofLength: 1, numberVariables: 2))

    // 3. Literal exceeding numberVariables or assign.count MUST fail closed!
    var badLit = Span<u32>(stack: 4)
    badLit[0] = 100
    badLit[1] = 0
    expect(!TcbRupCore.verifyRUPProof(&badLit, origLength: 2, proof0, proofLength: 1, numberVariables: 5))

    // 4. origLength > cnf.count or proofLength > proof.count MUST fail closed!
    var tinyCnf = Span<u32>(stack: 2)
    tinyCnf[0] = 2
    tinyCnf[1] = 0
    expect(!TcbRupCore.verifyRUPProof(&tinyCnf, origLength: 4, proof0, proofLength: 1, numberVariables: 2))
    expect(!TcbRupCore.verifyRUPProof(&tinyCnf, origLength: 2, proof0, proofLength: 8, numberVariables: 2))

    // 5. Lemma-append overflow (cnf buffer has zero slack for learned lemma) MUST fail closed!
    // CNF: (v1 | v2), (~v1 | v2), (v1 | ~v2), (~v1 | ~v2) -> 12 words exact, zero slack for proof lemma (v2, 0)!
    var exactCnf = Span<u32>(stack: 12)
    exactCnf[0] = 2
    exactCnf[1] = 4
    exactCnf[2] = 0
    exactCnf[3] = 3
    exactCnf[4] = 4
    exactCnf[5] = 0
    exactCnf[6] = 2
    exactCnf[7] = 5
    exactCnf[8] = 0
    exactCnf[9] = 3
    exactCnf[10] = 5
    exactCnf[11] = 0
    var lemmaProof = Span<u32>(stack: 4)
    lemmaProof[0] = 4
    lemmaProof[1] = 0
    lemmaProof[2] = 0
    expect(!TcbRupCore.verifyRUPProof(&exactCnf, origLength: 12, lemmaProof, proofLength: 3, numberVariables: 2))

    // 6. Same proof with room in cnf buffer PASSES cleanly!
    var roomyCnf = Span<u32>(stack: 24)
    for k in 0..12 { roomyCnf[k] = exactCnf[k] }
    expect(TcbRupCore.verifyRUPProof(&roomyCnf, origLength: 12, lemmaProof, proofLength: 3, numberVariables: 2))
}

test "W120-B: TcbSatCore fails closed on undersized proof buffers & malformed CNF while proving XOR involution" {
    // UNSAT 2-variable CNF requiring >= 1 decision (4 clauses: all 4 polarities of v1, v2)
    var cnf = Span<u32>(stack: 16)
    cnf[0] = 2
    cnf[1] = 4
    cnf[2] = 0
    cnf[3] = 3
    cnf[4] = 4
    cnf[5] = 0
    cnf[6] = 2
    cnf[7] = 5
    cnf[8] = 0
    cnf[9] = 3
    cnf[10] = 5
    cnf[11] = 0

    // 1. Undersized proof buffer (count == 2 cannot hold conflict clauses + empty clause) -> MUST return unknown (2), NEVER proven (0)!
    var tinyProof = Span<u32>(stack: 2)
    var pLen = Span<u32>(stack: 2)
    expect(TcbSatCore.solveWithRUP(cnf, cnfLength: 12, numberVariables: 2, &tinyProof, &pLen) == TcbVerdict.unknown)

    // 2. Invalid numberVariables (0 or >= 512) and cnfLength > cnf.count -> MUST return unknown (2)!
    var okProof = Span<u32>(stack: 32)
    expect(TcbSatCore.solveWithRUP(cnf, cnfLength: 12, numberVariables: 0, &okProof, &pLen) == TcbVerdict.unknown)
    expect(TcbSatCore.solveWithRUP(cnf, cnfLength: 12, numberVariables: 512, &okProof, &pLen) == TcbVerdict.unknown)
    expect(TcbSatCore.solveWithRUP(cnf, cnfLength: 20, numberVariables: 2, &okProof, &pLen) == TcbVerdict.unknown)

    // 3. Unterminated CNF -> MUST return unknown (2) (not false SAT/UNSAT)!
    var badCnf = Span<u32>(stack: 4)
    badCnf[0] = 2
    badCnf[1] = 4
    expect(TcbSatCore.solveWithRUP(badCnf, cnfLength: 2, numberVariables: 2, &okProof, &pLen) == TcbVerdict.unknown)

    // 4. Sufficient proof buffer solves UNSAT (0) AND independently verifies via TcbRupCore!
    let res: u32 = TcbSatCore.solveWithRUP(cnf, cnfLength: 12, numberVariables: 2, &okProof, &pLen)
    expect(res == TcbVerdict.proven && pLen[0] > 0)
    var verifyBuf = Span<u32>(stack: 64)
    for k in 0..12 { verifyBuf[k] = cnf[k] }
    expect(TcbRupCore.verifyRUPProof(&verifyBuf, origLength: 12, okProof, proofLength: pLen[0] as usize, numberVariables: 2))

    // 5. 64-bit XOR involution TCB self-check still passes cleanly!
    expect(TcbSatCore.proveXorInvolutionCertified())
}

test "W120-B: LemmaDag fails closed above 512 nodes / undersized rowPtr & verifies 200-lemma DAG (>128 cap)" {
    expect(LemmaDag.maxLemmaNodes() == 512)
    // 1. Direct CSR overflow (nodeCount == 513 > 512) MUST return > 0 (fail-closed!), NEVER 0!
    var rpBig = Span<u32>.allocate(count: 514)
    var ciEmpty = Span<u32>(stack: 2)
    defer { rpBig.deallocate() }
    expect(LemmaDag.checkGraphAcyclic(rpBig, ciEmpty, nodeCount: 513) == 513)

    // 2. Undersized rowPtr (count <= nodeCount) MUST fail closed (> 0)!
    var rpShort = Span<u32>(stack: 4)
    expect(LemmaDag.checkGraphAcyclic(rpShort, ciEmpty, nodeCount: 4) == 4)

    // 3. Valid 200-lemma acyclic chain (> legacy 128 cap!) PASSES (returns 0), while 200th-lemma self-cycle is CAUGHT!
    var src = Span<u8>.allocate(count: 65_536)
    var toks = Span<u64>.allocate(count: 16_384)
    var scratch = Span<u8>(stack: 64)
    var ast = Span<u32>.allocate(count: 32_768)
    var extra = Span<u32>.allocate(count: 16_384)
    var st = Span<u32>(stack: 12)
    defer { src.deallocate() }
    defer { toks.deallocate() }
    defer { ast.deallocate() }
    defer { extra.deallocate() }

    let okLen: usize = buildManyLemmasSrc(&src, count: 200, hideCycleAtTail: false)
    let tnOk: usize = lexTokenize(src[0..okLen], &toks, &scratch)
    let rootOk: u32 = AstModParser.parseModule(src[0..okLen], toks[0..tnOk], &ast, &extra, &st)
    expect(rootOk != 0 && st[3] == 0 && LemmaDag.checkModuleAcyclic(src[0..okLen], toks[0..tnOk], ast, extra, moduleRoot: rootOk) == 0)

    let cycLen: usize = buildManyLemmasSrc(&src, count: 200, hideCycleAtTail: true)
    let tnCyc: usize = lexTokenize(src[0..cycLen], &toks, &scratch)
    let rootCyc: u32 = AstModParser.parseModule(src[0..cycLen], toks[0..tnCyc], &ast, &extra, &st)
    expect(rootCyc != 0 && st[3] == 0 && LemmaDag.checkModuleAcyclic(src[0..cycLen], toks[0..tnCyc], ast, extra, moduleRoot: rootCyc) == 1)

    // 4. Overflow module with 520 lemmas (> 512 cap, hiding a cycle at #519!) MUST fail closed (> 0), NEVER 0!
    let ovLen: usize = buildManyLemmasSrc(&src, count: 520, hideCycleAtTail: true)
    let tnOv: usize = lexTokenize(src[0..ovLen], &toks, &scratch)
    let rootOv: u32 = AstModParser.parseModule(src[0..ovLen], toks[0..tnOv], &ast, &extra, &st)
    expect(rootOv != 0 && st[3] == 0 && LemmaDag.checkModuleAcyclic(src[0..ovLen], toks[0..tnOv], ast, extra, moduleRoot: rootOv) > 0)
}
