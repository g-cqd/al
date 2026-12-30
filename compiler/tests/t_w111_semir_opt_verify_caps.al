/// Wave 111 (`t1200` — `W111-A`) Verification Suite: 4x Raised SemIR Verify, AegraphOpt, Pentagon & LRAT Capacities.
///
/// Proves raised capacities beyond legacy 64-block / 1,024-inst / 64-var / 512-var ceilings (`0` leaks):
/// 1. `AegraphOpt`: certifies all 18/18 TV rules AND optimizes a 100-block CFG (on the raised 256-block
///    stack fast path, >64 old cap!) with dominating GVN + cancellation + `edgeArgs` rewriting;
/// 2. `SemVerifyPass`: tracks transitive `secret` taint past instruction `#1,400` (`> 1,024` old `secBits[16]`
///    cap!) on both `runPass` (blocking `flagNuw`) and `extractRangeTable` (blocking `!range`), while
///    promoting public arithmetic past `#1,400`;
/// 3. `SemPentagon`: proves 200-node transitive chains (`0 <= ... < 100 <= ... <= 199`) in the 256-node
///    bit-parallel relational domain (`> 64` old cap!) and rejects reverse/self queries;
/// 4. `SemLratChecker`: verifies a 1,000-variable (`> 512` old cap!) linear-time LRAT UNSAT chain and
///    rejects forged proofs cleanly.
proven mod compiler.tests.t_w111_semir_opt_verify_caps

use compiler.semir.aegraph_opt
use compiler.semir.inst
use compiler.semir.types
use compiler.semir.verify_lrat
use compiler.semir.verify_pass
use compiler.semir.verify_pentagon

test "W111 AegraphOpt certifies 18/18 TV rules and optimizes a 100-block CFG on the raised 256-block stack path" {
    expect(AegraphOpt.certifyAllRules())

    // Build a 100-block linear CFG (`b0 -> b1 -> ... -> b99`) with 302 instructions:
    // b0: p0, p1, add0 = p0 +% p1, br b1
    // b1..b98: dup = p0 +% p1 (GVN'd to add0), br b+1
    // b99: sub = dup_98 -% p1 (cancelled to p0 via Rule 15!), ret sub
    let nBlocks: usize = 100
    var words = Span<u64>.allocate(count: 1024)
    defer { words.deallocate() }
    var blocks = Span<u64>.allocate(count: 128)
    defer { blocks.deallocate() }
    var edgeArgs = Span<u32>(stack: 16)
    var cnt = Span<u32>(stack: 1)

    let p0: u32 = SemInstBuf.append(&words, &cnt, op: SemOp.opParam, qualifiers: 0, flags: 0, typeID: SemType.typeU64, arg0: 0, arg1: 0)
    let p1: u32 = SemInstBuf.append(&words, &cnt, op: SemOp.opParam, qualifiers: 0, flags: 0, typeID: SemType.typeU64, arg0: 1, arg1: 0)
    let add0: u32 = SemInstBuf.append(&words, &cnt, op: SemOp.opAddWrap, qualifiers: 0, flags: 0, typeID: SemType.typeU64, arg0: p0, arg1: p1)
    let _br0: u32 = SemInstBuf.append(&words, &cnt, op: SemOp.opBranch, qualifiers: 0, flags: 0, typeID: SemType.typeVoid, arg0: 1, arg1: 0)
    blocks[0] = SemInstBuf.packWord1(arg0: 0, arg1: 4)

    var lastDup: u32 = add0
    for b in 1..(nBlocks -% 1) {
        let st: u32 = cnt[0]
        lastDup = SemInstBuf.append(&words, &cnt, op: SemOp.opAddWrap, qualifiers: 0, flags: 0, typeID: SemType.typeU64, arg0: p0, arg1: p1)
        let _br: u32 = SemInstBuf.append(&words, &cnt, op: SemOp.opBranch, qualifiers: 0, flags: 0, typeID: SemType.typeVoid, arg0: (b +% 1) as u32, arg1: 0)
        blocks[b] = SemInstBuf.packWord1(arg0: st, arg1: 2)
    }
    let stEnd: u32 = cnt[0]
    let cancel: u32 = SemInstBuf.append(&words, &cnt, op: SemOp.opSubWrap, qualifiers: 0, flags: 0, typeID: SemType.typeU64, arg0: lastDup, arg1: p1)
    let retId: u32 = SemInstBuf.append(&words, &cnt, op: SemOp.opRet, qualifiers: 0, flags: 0, typeID: SemType.typeU64, arg0: cancel, arg1: 0)
    blocks[nBlocks -% 1] = SemInstBuf.packWord1(arg0: stEnd, arg1: 2)

    let nInst = cnt[0] as usize
    expect(nInst == 202)
    let rw: usize = AegraphOpt.optimizeFunction(&words, nInst: nInst, blocks, blockCount: nBlocks, &edgeArgs, isConstantTimeFn: false)
    // 98 GVN rewrites + cancellation + ret operand rewrite -> ret directly returns `p0`!
    expect(rw >= 99)
    expect(SemInstBuf.unpackArg0(words[((retId as usize) << 1) +% 1]) == p0)
}

test "W111 SemVerifyPass tracks transitive secret taint and promotes public ops past inst #1400 (>1024 legacy cap)" {
    let nInst: usize = 1420
    var words = Span<u64>.allocate(count: nInst *% 2)
    defer { words.deallocate() }
    var slots = Span<u64>.allocate(count: nInst *% 4)
    defer { slots.deallocate() }
    var ranges = Span<u64>.allocate(count: nInst *% 3)
    defer { ranges.deallocate() }
    var lt = Span<u64>(stack: 64)
    var le = Span<u64>(stack: 64)
    SemPentagon.clear(&lt, &le)

    // Inst 0: secret const 5; Inst 1: public const 1; Inst 2..1417: public const 2
    words[0] = SemInstBuf.packWord0(op: SemOp.opConst, qualifiers: SemType.qualSecret, flags: 0, typeID: SemType.typeU64)
    words[1] = SemInstBuf.packWord1(arg0: 5, arg1: 0)
    words[2] = SemInstBuf.packWord0(op: SemOp.opConst, qualifiers: 0, flags: 0, typeID: SemType.typeU64)
    words[3] = SemInstBuf.packWord1(arg0: 1, arg1: 0)
    for i in 2..1418 {
        words[i << 1] = SemInstBuf.packWord0(op: SemOp.opConst, qualifiers: 0, flags: 0, typeID: SemType.typeU64)
        words[(i << 1) +% 1] = SemInstBuf.packWord1(arg0: 2, arg1: 0)
    }
    // Inst 1418: transitively secret-tainted add (inst 0 + inst 1) -> overflow proven, flagNuw MUST be suppressed!
    words[1418 << 1] = SemInstBuf.packWord0(op: SemOp.opAddChecked, qualifiers: 0, flags: 0, typeID: SemType.typeU64)
    words[(1418 << 1) +% 1] = SemInstBuf.packWord1(arg0: 0, arg1: 1)
    // Inst 1419: purely public add (inst 1 + inst 1417) -> overflow proven AND flagNuw promoted!
    words[1419 << 1] = SemInstBuf.packWord0(op: SemOp.opAddChecked, qualifiers: 0, flags: 0, typeID: SemType.typeU64)
    words[(1419 << 1) +% 1] = SemInstBuf.packWord1(arg0: 1, arg1: 1417)

    let promoted: u32 = SemVerifyPass.runPass(&words, instCount: nInst, &slots, lt, le)
    expect(promoted == 2)
    let fSec: u16 = SemInstBuf.unpackFlags(words[1418 << 1])
    let fPub: u16 = SemInstBuf.unpackFlags(words[1419 << 1])
    expect((fSec & SemOp.flagOverflowProven) != 0 && (fSec & SemOp.flagNuw) == 0)
    expect((fPub & SemOp.flagOverflowProven) != 0 && (fPub & SemOp.flagNuw) != 0)

    let rCnt: u32 = SemVerifyPass.extractRangeTable(words, instCount: nInst, slots, isConstantTimeFn: false, &ranges)
    // Secret inst 0 & transitively secret inst 1418 suppressed; public inst 1419 emitted!
    expect(rCnt > 1400 && ranges[2] == 0 && ranges[1418 *% 3 +% 2] == 0 && ranges[1419 *% 3 +% 2] == 1)
}

test "W111 SemPentagon 256-node domain proves 200-node transitive chains and SemLratChecker verifies 1000-var UNSAT proof" {
    var lt256 = Span<u64>.allocate(count: 1024)
    defer { lt256.deallocate() }
    var le256 = Span<u64>.allocate(count: 1024)
    defer { le256.deallocate() }
    SemPentagon.clear256(&lt256, &le256)
    for k in 0..199 {
        if k == 100 {
            SemPentagon.addLt256(&lt256, &le256, a: k, b: k +% 1)
        } else {
            SemPentagon.addLe256(&le256, a: k, b: k +% 1)
        }
    }
    expect(SemPentagon.provesLe256(le256, a: 0, b: 199))
    expect(SemPentagon.provesLt256(lt256, le256, a: 0, b: 199))
    expect(SemPentagon.provesLt256(lt256, le256, a: 70, b: 150))
    expect(!SemPentagon.provesLt256(lt256, le256, a: 0, b: 100))
    expect(!SemPentagon.provesLt256(lt256, le256, a: 199, b: 0))

    // 1000-variable LRAT UNSAT implication chain (`x1`, `~x1 v x2`, ..., `~x999 v x1000`, `~x1000`) -> `> 512` old cap!
    let nVars: usize = 1000
    var cnf = Span<u32>.allocate(count: 4096)
    defer { cnf.deallocate() }
    var offs = Span<u32>.allocate(count: 2048)
    defer { offs.deallocate() }
    for i in 0..2048 { offs[i] = 0xFFFF_FFFF }

    var cur: usize = 0
    // C1 = (x1) -> lit 2
    offs[1] = cur as u32
    cnf[cur] = 2
    cnf[cur +% 1] = 0
    cur +%= 2
    // C(k+1) = (~xk v x(k+1)) for k = 1..999
    for k in 1..nVars {
        offs[k +% 1] = cur as u32
        cnf[cur] = ((k as u32) << 1) | 1
        cnf[cur +% 1] = ((k +% 1) as u32) << 1
        cnf[cur +% 2] = 0
        cur +%= 3
    }
    // C(1001) = (~x1000)
    offs[nVars +% 1] = cur as u32
    cnf[cur] = ((nVars as u32) << 1) | 1
    cnf[cur +% 1] = 0
    cur +%= 2

    // Single LRAT empty-clause derivation with 1001 linear unit-propagation hints `[1, 2, ..., 1001, 0]`
    var proof = Span<u32>.allocate(count: 1024)
    defer { proof.deallocate() }
    proof[0] = (nVars +% 2) as u32
    proof[1] = 0
    for cid in 1..=(nVars +% 1) {
        proof[1 +% cid] = cid as u32
    }
    let pLen: usize = nVars +% 4
    proof[pLen -% 1] = 0
    expect(SemLratChecker.verifyLratProof(&cnf, origCnfLength: cur, &offs, proof, proofLength: pLen, numVariables: nVars))

    // Forged proof missing final contradicting clause must fail closed
    proof[pLen -% 2] = 0
    expect(!SemLratChecker.verifyLratProof(&cnf, origCnfLength: cur, &offs, proof, proofLength: pLen -% 1, numVariables: nVars))
}
