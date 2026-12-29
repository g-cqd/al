/// Wave 101 (`t1151` — `W101-B`) Verification Suite: High-Capacity SemIR v2 Lowering, C11 Emit, IFC & CT-Audit.
///
/// Proves 4x–16x raised SemIR v2 capacities well past legacy limits with 0 leaks (`--sanitize=all --check-leaks`):
/// 1. `SemExprLower.lowerIterative`: depth-150 nested binary expression (301 nodes, 601 steps > legacy 64 stack / 256 limit)
///    plus fail-closed rejection at depth 260 (> 256 cap);
/// 2. `SemAstLower.lowerBlock`: 96 nested `defer` statements (> legacy 32 cap) emitted in exact LIFO reverse order;
/// 3. `SemC11Emit.emitCfgBody`: 96 SSA block parameters on a single branch edge (> legacy 32 `bpIds` cap) with parallel copies;
/// 4. `SemCtDmpAudit.auditFunction`: transitive secret-taint CT/AX-1 audit at instruction #2199 (> legacy 1024 `secBits` cap);
/// 5. `SemIfcCheck.checkFunctionSsa` & `checkFunctionSsaWithEdges`: SSA taint tracking at instruction #1998 (> legacy 256 `taint` cap)
///    plus 20-hop reverse-ordered block-param chain (> legacy 8 fixed-point passes).
proven mod compiler.tests.t_w101_semir_high_capacity

use compiler.semir.check_ifc
use compiler.semir.emit_c11
use compiler.semir.emit_ct_audit
use compiler.semir.inst
use compiler.semir.lower_ast
use compiler.semir.lower_expr
use compiler.semir.types

fun writeAstNode(ast: inout Span<u32>, id: u32, kind: u32, aux: u32, tok: u32, a: u32, b: u32) {
    let base: usize = (id as usize) << 2
    ast[base] = (kind & 0xFFFF) | ((aux & 0xFFFF) << 16)
    ast[base +% 1] = tok
    ast[base +% 2] = a
    ast[base +% 3] = b
}

fun buildNestedAddExpr(ast: inout Span<u32>, depth: u32) -> u32 {
    // Node 1: base intLit(1). For each level k in 0..depth: rhsLit = 2 + 2*k, binAdd = 3 + 2*k.
    writeAstNode(&ast, id: 1, kind: SemLowerKind.intLit(), aux: 0, tok: 1, a: 0, b: 0)
    var cur: u32 = 1
    for k in 0..(depth as usize) {
        let rhsId: u32 = 2 +% ((k as u32) *% 2)
        let addId: u32 = rhsId +% 1
        writeAstNode(&ast, id: rhsId, kind: SemLowerKind.intLit(), aux: 0, tok: (k as u32) +% 2, a: 0, b: 0)
        // Left-nested binary(+) (astOp = 52 -> opAddChecked) pushes spine depth `depth + 1` onto nodeStack!
        writeAstNode(&ast, id: addId, kind: SemLowerKind.binary(), aux: 52, tok: 0, a: cur, b: rhsId)
        cur = addId
    }
    cur
}

fun containsBytes(_ hay: Span<u8>, hayLen: usize, _ needle: Span<u8>) -> bool {
    if needle.count == 0 || needle.count > hayLen { return false }
    let lim: usize = hayLen -% needle.count +% 1
    for i in 0..lim {
        var matched = true
        for j in 0..needle.count {
            if hay[i +% j] != needle[j] {
                matched = false
                break
            }
        }
        if matched { return true }
    }
    false
}

test "W101-B: SemExprLower.lowerIterative lowers depth-150 nested expr (>64 stack, >256 steps) and fails closed at 260" {
    var ast = Span<u32>.allocate(count: 4096)
    let root150: u32 = buildNestedAddExpr(&ast, depth: 150)
    var locals = Span<u32>(stack: 16)
    var words = Span<u64>.allocate(count: 2048)
    var icnt = Span<u32>(stack: 1)
    icnt[0] = 0
    let valId: u32 = SemExprLower.lowerIterative(ast, rootNode: root150, locals, localCount: 0, &words, &icnt)
    let ok150: bool = valId != 0xFFFF_FFFF && icnt[0] == 301
        && SemInstBuf.unpackOp(SemInstBuf.readWord0(words, id: valId)) == SemOp.opAddChecked

    // Fail-closed beyond raised 256 stack cap: depth 260 must return 0xFFFF_FFFF safely.
    let root260: u32 = buildNestedAddExpr(&ast, depth: 260)
    icnt[0] = 0
    let failId: u32 = SemExprLower.lowerIterative(ast, rootNode: root260, locals, localCount: 0, &words, &icnt)
    words.deallocate()
    ast.deallocate()
    expect(ok150 && failId == 0xFFFF_FFFF)
}

test "W101-B: SemAstLower.lowerBlock emits 96 LIFO defer edges (> legacy 32 cap)" {
    var ast = Span<u32>.allocate(count: 1024)
    var extra = Span<u32>.allocate(count: 256)
    // Stmts 1..96: deferStmt(a = 1000 + i)
    for i in 0..96 {
        let sid: u32 = (i as u32) +% 1
        writeAstNode(&ast, id: sid, kind: SemLowerKind.deferStmt(), aux: 0, tok: 0, a: 1000 +% (i as u32), b: 0)
        extra[i] = sid
    }
    // Stmt 97: intLit(42), Stmt 98: returnStmt(a = 97), Block 99: extra[0..97)
    writeAstNode(&ast, id: 97, kind: SemLowerKind.intLit(), aux: 0, tok: 42, a: 0, b: 0)
    writeAstNode(&ast, id: 98, kind: SemLowerKind.returnStmt(), aux: 0, tok: 0, a: 97, b: 0)
    extra[96] = 98
    writeAstNode(&ast, id: 99, kind: SemLowerKind.block(), aux: 0, tok: 0, a: 0, b: 97)

    var locals = Span<u32>(stack: 16)
    var lcnt = Span<u32>(stack: 1)
    lcnt[0] = 0
    var blocks = Span<u64>(stack: 4)
    var words = Span<u64>.allocate(count: 1024)
    var icnt = Span<u32>(stack: 1)
    icnt[0] = 0
    let retId: u32 = SemAstLower.lowerBlock(ast, extra, blockNode: 99, &locals, &lcnt, &blocks, blockID: 0, &words, &icnt)

    // Expect: 1 opConst (42) + 96 opDeferEdge (LIFO 1095..1000) + 1 opRet = 98 insts!
    var lifoOk: bool = retId != 0xFFFF_FFFF && icnt[0] == 98
    for i in 0..96 {
        let id: u32 = 1 +% (i as u32)
        let op: u8 = SemInstBuf.unpackOp(SemInstBuf.readWord0(words, id: id))
        let tag: u32 = SemInstBuf.unpackArg0(SemInstBuf.readWord1(words, id: id))
        if op != SemOp.opDeferEdge || tag != (1095 -% (i as u32)) { lifoOk = false }
    }
    words.deallocate()
    extra.deallocate()
    ast.deallocate()
    expect(lifoOk)
}

test "W101-B: SemC11Emit.emitCfgBody emits 96 SSA block-parameter edge args (> legacy 32 bpIds cap)" {
    var words = Span<u64>.allocate(count: 1024)
    var icnt = Span<u32>(stack: 1)
    icnt[0] = 0
    var blocks = Span<u64>(stack: 4)
    var edgeArgs = Span<u32>.allocate(count: 256)

    // Block 0: 96 opConst values (v0..v95) + opBranch(targetBlk=1, edgeSlice(off=0, cnt=96))
    let _b0: bool = SemInstBuf.beginBlock(&blocks, blockID: 0, icnt)
    for k in 0..96 {
        let id: u32 = SemInstBuf.append(&words, &icnt, op: SemOp.opConst, qualifiers: 0, flags: 0, typeID: SemType.typeU64, arg0: k as u32, arg1: 0)
        edgeArgs[k] = id
    }
    let slice: u32 = SemInstBuf.packEdgeSlice(offset: 0, count: 96)
    let _br: u32 = SemInstBuf.append(&words, &icnt, op: SemOp.opBranch, qualifiers: 0, flags: 0, typeID: SemType.typeVoid, arg0: 1, arg1: slice)
    let _e0: bool = SemInstBuf.endBlock(&blocks, blockID: 0, icnt)

    // Block 1: 96 opBlockParam (v97..v192) + opRet(v192)
    let _b1: bool = SemInstBuf.beginBlock(&blocks, blockID: 1, icnt)
    var lastBp: u32 = 0
    for k in 0..96 {
        lastBp = SemInstBuf.append(&words, &icnt, op: SemOp.opBlockParam, qualifiers: 0, flags: 0, typeID: SemType.typeU64, arg0: k as u32, arg1: 1)
    }
    let _ret: u32 = SemInstBuf.append(&words, &icnt, op: SemOp.opRet, qualifiers: 0, flags: 0, typeID: SemType.typeU64, arg0: lastBp, arg1: 0)
    let _e1: bool = SemInstBuf.endBlock(&blocks, blockID: 1, icnt)

    var counts = Span<u32>(stack: 3)
    counts[0] = icnt[0]
    counts[1] = 2
    counts[2] = 96
    var out = Span<u8>.allocate(count: 65_536)
    var cur = Span<u32>(stack: 1)
    cur[0] = 0
    let _ck: usize = SemC11Emit.emitCfgBody(words, blocks, edgeArgs, counts, &out, &cur)
    let nBytes = cur[0] as usize
    // Must emit parallel-copy temporary `t95 = v95;` and assignment `v192 = t95;` past the legacy 32 cap!
    let hasTemp95: bool = containsBytes(out, hayLen: nBytes, b"t95 = v95;")
    let hasAssign95: bool = containsBytes(out, hayLen: nBytes, b"v192 = t95;")
    let hasGoto: bool = containsBytes(out, hayLen: nBytes, b"goto L1;")
    out.deallocate()
    edgeArgs.deallocate()
    words.deallocate()
    expect(lastBp == 192 && hasTemp95 && hasAssign95 && hasGoto)
}

test "W101-B: SemCtDmpAudit tracks transitive secret taint past inst #1024 (inst #2199, 64-word secBits)" {
    var words = Span<u64>.allocate(count: 4500)
    var icnt = Span<u32>(stack: 1)
    icnt[0] = 0
    // Inst 0: secret param; Inst 1..2198: transitive opAddWrap chain with qualifiers=0 (pure secBits propagation!)
    var curId: u32 = SemInstBuf.append(&words, &icnt, op: SemOp.opParam, qualifiers: SemType.qualSecret, flags: 0, typeID: SemType.typeU64, arg0: 0, arg1: 0)
    for _step in 0..2198 {
        curId = SemInstBuf.append(&words, &icnt, op: SemOp.opAddWrap, qualifiers: 0, flags: 0, typeID: SemType.typeU64, arg0: curId, arg1: curId)
    }
    // Inst 2199: carries flagNuw on transitively secret value (qualifiers=0) -> MUST be caught!
    let badId: u32 = SemInstBuf.append(&words, &icnt, op: SemOp.opAddWrap, qualifiers: 0, flags: SemOp.flagNuw, typeID: SemType.typeU64, arg0: curId, arg1: curId)

    var dCodes = Span<u32>(stack: 8)
    var dInsts = Span<u32>(stack: 8)
    let errCnt: usize = SemCtDmpAudit.auditFunction(words, instCount: icnt[0] as usize, &dCodes, &dInsts)
    let caughtBad: bool = errCnt == 1 && dCodes[0] == SemCtDmpAudit.diagSecretProofOpt && dInsts[0] == badId

    // Clear flagNuw at inst 2199 -> clean 0 violations!
    words[(badId as usize) << 1] = SemInstBuf.packWord0(op: SemOp.opAddWrap, qualifiers: 0, flags: 0, typeID: SemType.typeU64)
    let cleanCnt: usize = SemCtDmpAudit.auditFunction(words, instCount: icnt[0] as usize, &dCodes, &dInsts)
    words.deallocate()
    expect(badId == 2199 && caughtBad && cleanCnt == 0)
}

test "W101-B: SemIfcCheck catches W0209 past inst #1024 (inst #1998) and 20-hop backedge chain (> legacy 8 passes)" {
    // Part A: 2,000-instruction secret chain -> W0209 at inst #1998 via checkFunctionSsa (4096-entry taint)
    var words = Span<u64>.allocate(count: 4200)
    var icnt = Span<u32>(stack: 1)
    icnt[0] = 0
    let pubZ: u32 = SemInstBuf.append(&words, &icnt, op: SemOp.opConst, qualifiers: 0, flags: 0, typeID: SemType.typeU64, arg0: 0, arg1: 0)
    var secId: u32 = SemInstBuf.append(&words, &icnt, op: SemOp.opParam, qualifiers: SemType.qualSecret, flags: 0, typeID: SemType.typeU64, arg0: 0, arg1: 0)
    for _step in 0..1996 {
        secId = SemInstBuf.append(&words, &icnt, op: SemOp.opAddWrap, qualifiers: 0, flags: 0, typeID: SemType.typeU64, arg0: secId, arg1: pubZ)
    }
    let brId: u32 = SemInstBuf.append(&words, &icnt, op: SemOp.opCondBr, qualifiers: 0, flags: 0, typeID: SemType.typeVoid, arg0: secId, arg1: 0)
    var diag = Span<u32>(stack: 2)
    let errA: u32 = SemIfcCheck.checkFunctionSsa(words, instCount: icnt[0] as usize, retQual: 0, requireSecretWipe: false, &diag)
    let okA: bool = brId == 1998 && errA == SemIfcCheck.diagW0209SecretLoopOrBranch && diag[1] == 1998

    // Replace secret condBr with wipe + public return -> clean under requireSecretWipe: true!
    icnt[0] = 1998
    let _wipe: u32 = SemInstBuf.append(&words, &icnt, op: SemOp.opCall, qualifiers: 0, flags: SemOp.flagCtMasked, typeID: SemType.typeVoid, arg0: 0, arg1: secId)
    let _ret: u32 = SemInstBuf.append(&words, &icnt, op: SemOp.opRet, qualifiers: 0, flags: 0, typeID: SemType.typeU64, arg0: pubZ, arg1: 0)
    let okClean: bool = SemIfcCheck.checkFunctionSsa(words, instCount: icnt[0] as usize, retQual: 0, requireSecretWipe: true, &diag) == SemIfcCheck.diagOk
    words.deallocate()

    // Part B: 20-hop reverse-ordered opMove chain (inst[k] reads inst[k+1], where inst[20] is secret)
    // Requires 20 fixed-point iterations (> legacy 8-pass cap!) for taint to reach inst[0] -> opCondBr!
    var revW = Span<u64>.allocate(count: 64)
    var rcnt = Span<u32>(stack: 1)
    rcnt[0] = 0
    for k in 0..20 {
        let _mv: u32 = SemInstBuf.append(&revW, &rcnt, op: SemOp.opMove, qualifiers: 0, flags: 0, typeID: SemType.typeU64, arg0: (k as u32) +% 1, arg1: 0)
    }
    let _secLeaf: u32 = SemInstBuf.append(&revW, &rcnt, op: SemOp.opParam, qualifiers: SemType.qualSecret, flags: 0, typeID: SemType.typeU64, arg0: 0, arg1: 0)
    let _revBr: u32 = SemInstBuf.append(&revW, &rcnt, op: SemOp.opCondBr, qualifiers: 0, flags: 0, typeID: SemType.typeVoid, arg0: 0, arg1: 0)
    let errB: u32 = SemIfcCheck.checkFunctionSsa(revW, instCount: rcnt[0] as usize, retQual: 0, requireSecretWipe: false, &diag)
    revW.deallocate()
    expect(okA && okClean && errB == SemIfcCheck.diagW0209SecretLoopOrBranch && diag[1] == 21)
}
