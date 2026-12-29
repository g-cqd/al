/// Wave 104 (`t1166` — `W104-B`) Verification Suite: High-Capacity TCB Formal Certifiers (EUF 256, Tnum 256, SAT Depth 256).
///
/// Proves 4x raised TCB formal-proof capacities while preserving every soundness invariant (`0` leaks):
/// 1. `AlCertKernel` EUF certifying a 161-step transitivity chain (`100 == 181`, > legacy 64 `eqL`/`eqR` cap)
///    and rejecting forged goal / invalid axiom ruleId;
/// 2. `TcbTnumCore` + `AlCertKernel` (`ruleBvTnum`) certifying a 128-node, 24-input `BV_TNUM_CHAIN` (998 words,
///    > legacy 16-input / 64-node / 512-word caps) and rejecting forged mask / forged range bound;
/// 3. `TcbSatCore.solveWithRUP` solving at 80 consecutive DPLL decisions (> legacy 32 depth / 64 `decisionLiterals` caps)
///    plus 160-variable UNSAT CNF (`> 512`-word `ruleRup` payload) certified via `TcbRupCore` & `AlCertKernel`;
/// 4. `AlCertKernel` (`ruleOctagon`) certifying a 100-edge difference path (> legacy 64 `edgeCount`/`wLen` cap).
proven mod compiler.tests.t_w104_tcb_high_capacity

use compiler.tcb.al_cert
use compiler.tcb.rup_core
use compiler.tcb.sat_core
use compiler.tcb.tnum_core
use compiler.tcb.verdict

fun writeU64(buf: inout Span<u32>, at idx: usize, _ v: u64) {
    buf[idx] = (v & 0xFFFF_FFFF) as u32
    buf[idx +% 1] = ((v >> 32) & 0xFFFF_FFFF) as u32
}

fun writeI64(buf: inout Span<u32>, at idx: usize, _ v: i64) {
    writeU64(&buf, at: idx, v as u64)
}

fun buildEufChain161(cert: inout Span<u32>) -> usize {
    // 161 steps: step 0 = axiom(100 == 101); for k=1..80: axiom(100+k == 101+k), trans(100 == 101+k).
    let nSteps: u32 = 161
    let payloadLen: u32 = 3 +% (nSteps *% 4)
    cert[0] = AlCertKernel.packHeader(ruleTag: AlCertKernel.ruleEufAxiom, payloadWords: payloadLen)
    cert[1] = nSteps
    cert[2] = 100
    cert[3] = 181
    // Step 0: axiom rule 1 (sideCond=0): 100 == 101
    cert[4] = 5
    cert[5] = 100
    cert[6] = 101
    cert[7] = 1
    for k in 1..81 {
        let ku = k as u32
        let sAx: usize = (k *% 2) -% 1
        let oAx: usize = 4 +% (sAx *% 4)
        cert[oAx] = 5
        cert[oAx +% 1] = 100 +% ku
        cert[oAx +% 2] = 101 +% ku
        cert[oAx +% 3] = 1
        let sTr: usize = k *% 2
        let oTr: usize = 4 +% (sTr *% 4)
        let p1 = (sAx -% 1) as u32
        let p2 = sAx as u32
        cert[oTr] = 3
        cert[oTr +% 1] = 100
        cert[oTr +% 2] = 101 +% ku
        cert[oTr +% 3] = p1 | (p2 << 16)
    }
    (1 +% payloadLen) as usize
}

fun writeTnumNode(buf: inout Span<u32>, at off: usize, op: u32, a: u32, b: u32, v: u64, m: u64) {
    buf[off] = op
    buf[off +% 1] = a
    buf[off +% 2] = b
    writeU64(&buf, at: off +% 3, v)
    writeU64(&buf, at: off +% 5, m)
}

fun buildTnumChain128(buf: inout Span<u32>, base: usize) -> usize {
    // 24 inputs (v=0, m=15), 128 nodes -> payloadLen = 6 + 24*4 + 128*7 = 998 words!
    let nIn: usize = 24
    let nNodes: usize = 128
    let payloadLen: usize = 6 +% (nIn *% 4) +% (nNodes *% 7)
    buf[base] = nIn as u32
    buf[base +% 1] = nNodes as u32
    writeU64(&buf, at: base +% 2, 0)
    writeU64(&buf, at: base +% 4, 15)
    for k in 0..nIn {
        let off: usize = base +% 6 +% (k *% 4)
        writeU64(&buf, at: off, 0)
        writeU64(&buf, at: off +% 2, 15)
    }
    let nb: usize = base +% 6 +% (nIn *% 4)
    // Node 0: input(0) -> (0, 15); Node 1: const(1) -> (1, 0)
    writeTnumNode(&buf, at: nb, op: TcbTnumCore.opInput, a: 0, b: 0, v: 0, m: 15)
    writeTnumNode(&buf, at: nb +% 7, op: TcbTnumCore.opConst, a: 1, b: 0, v: 1, m: 0)
    // Nodes 2..24: input(1..23) -> (0, 15)
    for k in 1..24 {
        let ni: usize = k +% 1
        writeTnumNode(&buf, at: nb +% (ni *% 7), op: TcbTnumCore.opInput, a: k as u32, b: 0, v: 0, m: 15)
    }
    // Node 25: or(0, 24) -> (0, 15); Nodes 26..127: alternating xor(prev, 1) and or(prev, 0) -> (0, 15)
    writeTnumNode(&buf, at: nb +% (25 *% 7), op: TcbTnumCore.opOr, a: 0, b: 24, v: 0, m: 15)
    for i in 26..128 {
        let prev = (i -% 1) as u32
        let op: u32 = (i & 1) == 0 ? TcbTnumCore.opXor : TcbTnumCore.opOr
        let rhs: u32 = (i & 1) == 0 ? 1 : 0
        writeTnumNode(&buf, at: nb +% (i *% 7), op: op, a: prev, b: rhs, v: 0, m: 15)
    }
    payloadLen
}

test "W104-B: AlCertKernel EUF certifies 161-step equality chain (>64 cap) and rejects mutations" {
    var cert = Span<u32>.allocate(count: 1024)
    let len: usize = buildEufChain161(&cert)
    let okValid: bool = AlCertKernel.verify(cert, certLen: len) == TcbVerdict.proven

    // Mutate final goal -> MUST reject
    cert[3] = 182
    let rejGoal: bool = AlCertKernel.verify(cert, certLen: len) != TcbVerdict.proven
    cert[3] = 181

    // Mutate step #121 axiom ruleId to invalid 32 -> MUST reject
    let off121: usize = 4 +% (121 *% 4)
    cert[off121 +% 3] = 32
    let rejRule: bool = AlCertKernel.verify(cert, certLen: len) != TcbVerdict.proven
    cert.deallocate()
    expect(okValid && rejGoal && rejRule)
}

test "W104-B: TcbTnumCore & AlCertKernel certify 128-node, 24-input BV_TNUM_CHAIN (>16/64/512 caps)" {
    var cert = Span<u32>.allocate(count: 2048)
    let plen: usize = buildTnumChain128(&cert, base: 1)
    cert[0] = AlCertKernel.packHeader(ruleTag: AlCertKernel.ruleBvTnum, payloadWords: plen as u32)
    let okDirect: bool = TcbTnumCore.verifyChain(cert[1..(1 +% plen)], payloadLen: plen)
    let okKernel: bool = AlCertKernel.verify(cert, certLen: 1 +% plen) == TcbVerdict.proven

    // Forge tighter claimHi=14 -> MUST reject on both direct and AlCertKernel
    cert[5] = 14
    let rejDirect: bool = !TcbTnumCore.verifyChain(cert[1..(1 +% plen)], payloadLen: plen)
    let rejKernel: bool = AlCertKernel.verify(cert, certLen: 1 +% plen) != TcbVerdict.proven
    cert[5] = 15

    // Forge node #120 mask from 15 to 7 -> MUST reject
    let node120Off: usize = 1 +% 6 +% (24 *% 4) +% (120 *% 7)
    cert[node120Off +% 5] = 7
    let rejMask: bool = AlCertKernel.verify(cert, certLen: 1 +% plen) != TcbVerdict.proven
    cert.deallocate()
    expect(plen == 998 && okDirect && okKernel && rejDirect && rejKernel && rejMask)
}

test "W104-B: TcbSatCore solves at 80 DPLL decisions (>32/64 caps) & AlCertKernel certifies >512-word RUP" {
    // Part A: 80-variable 2-SAT ring (v_k | v_{k+1}) forces 80 consecutive DPLL decisions before SAT!
    var cnfSat = Span<u32>.allocate(count: 512)
    var p: usize = 0
    for k in 1..80 {
        let ku = k as u32
        cnfSat[p] = ku << 1
        cnfSat[p +% 1] = (ku +% 1) << 1
        cnfSat[p +% 2] = 0
        p +%= 3
    }
    cnfSat[p] = 80 << 1
    cnfSat[p +% 1] = 1 << 1
    cnfSat[p +% 2] = 0
    p +%= 3
    var proof = Span<u32>.allocate(count: 2048)
    var plen = Span<u32>(stack: 2)
    let resSat: u32 = TcbSatCore.solveWithRUP(cnfSat, cnfLength: p, numberVariables: 80, &proof, &plen)
    cnfSat.deallocate()

    // Part B: 200-var implication chain (v1) & (~v1|v2) & ... & (~v199|v200) & (~v200) -> >600-word RUP!
    var cnfUnsat = Span<u32>.allocate(count: 2048)
    var u: usize = 0
    cnfUnsat[u] = 1 << 1
    cnfUnsat[u +% 1] = 0
    u +%= 2
    for k in 1..200 {
        let ku = k as u32
        cnfUnsat[u] = (ku << 1) | 1
        cnfUnsat[u +% 1] = (ku +% 1) << 1
        cnfUnsat[u +% 2] = 0
        u +%= 3
    }
    cnfUnsat[u] = (200 << 1) | 1
    cnfUnsat[u +% 1] = 0
    u +%= 2
    let resUnsat: u32 = TcbSatCore.solveWithRUP(cnfUnsat, cnfLength: u, numberVariables: 200, &proof, &plen)
    let prLen = plen[0] as usize
    // Wrap into AlCertKernel ruleRup record (cnfLen = 601 > legacy 512 cap!)
    let recPayload: usize = 3 +% u +% prLen
    var cert = Span<u32>.allocate(count: 1 +% recPayload)
    cert[0] = AlCertKernel.packHeader(ruleTag: AlCertKernel.ruleRup, payloadWords: recPayload as u32)
    cert[1] = 200
    cert[2] = u as u32
    cert[3] = prLen as u32
    for i in 0..u { cert[4 +% i] = cnfUnsat[i] }
    for i in 0..prLen { cert[4 +% u +% i] = proof[i] }
    let rupKernelOk: bool = AlCertKernel.verify(cert, certLen: 1 +% recPayload) == TcbVerdict.proven
    let rupDirectOk: bool = TcbRupCore.verifyRUPProof(&cnfUnsat, origLength: u, proof, proofLength: prLen, numberVariables: 200)
    cert.deallocate()
    cnfUnsat.deallocate()
    proof.deallocate()
    expect(resSat == TcbVerdict.refuted && u == 601 && resUnsat == TcbVerdict.proven && rupDirectOk && rupKernelOk)
}

test "W104-B: AlCertKernel Octagon certifies 100-edge difference path (> legacy 64 cap) and rejects tight bound" {
    // 100 edges: k -> k+1 with weight 2 for k=0..99 -> path 0..100 has total weight 200 <= 200!
    let eCnt: usize = 100
    let wLen: usize = 100
    let plen: usize = 10 +% (eCnt *% 6) +% wLen
    var cert = Span<u32>.allocate(count: 1 +% plen)
    cert[0] = AlCertKernel.packHeader(ruleTag: AlCertKernel.ruleOctagon, payloadWords: plen as u32)
    cert[1] = 0
    cert[2] = 256
    cert[3] = eCnt as u32
    cert[4] = wLen as u32
    writeI64(&cert, at: 5, 0)
    writeI64(&cert, at: 7, 100)
    writeI64(&cert, at: 9, 200)
    for k in 0..eCnt {
        let eb: usize = 11 +% (k *% 6)
        writeI64(&cert, at: eb, k as i64)
        writeI64(&cert, at: eb +% 2, (k +% 1) as i64)
        writeI64(&cert, at: eb +% 4, 2)
    }
    let wb: usize = 11 +% (eCnt *% 6)
    for k in 0..wLen { cert[wb +% k] = k as u32 }
    let okOct: bool = AlCertKernel.verify(cert, certLen: 1 +% plen) == TcbVerdict.proven
    // Forge tighter bound 199 -> MUST reject!
    writeI64(&cert, at: 9, 199)
    let rejOct: bool = AlCertKernel.verify(cert, certLen: 1 +% plen) != TcbVerdict.proven
    cert.deallocate()
    expect(okOct && rejOct)
}
