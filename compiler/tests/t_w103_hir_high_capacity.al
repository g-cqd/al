/// Wave 103 (`t1161` — `W103-B`) Verification Suite: High-Capacity HIR Lowering & Full 64-Bit `HirPretty`.
///
/// Proves 4x–8x raised HIR capacities well past legacy limits with 0 leaks (`--sanitize=all --check-leaks`):
/// 1. `AstToHir.lowerModule` lowering a 64-arm & 256-arm `switch` (> legacy 32 `hArms` cap & 8-bit mask);
/// 2. `AstToHir.lowerModule` lowering a 96-argument `call` (> legacy 32 `hArgs` cap);
/// 3. `AstToHir.lowerBlock` / `lowerExpr` lowering a 200-stmt block (> legacy 128) & depth-80 expr (> legacy 32);
/// 4. `HirPretty.putU64` / `HirPretty.putI64` printing exact 20-digit `u64.max` (`18446744073709551615`),
///    19-digit `i64.max`, & UB-free `i64.min` (`-9223372036854775808`), plus >24B source span preview;
/// 5. `HirTypePool.internFn` deduplicating a 300-parameter function signature (> legacy 256 cap).
proven mod compiler.tests.t_w103_hir_high_capacity

use compiler.ast.arena
use compiler.hir.hir_arena
use compiler.hir.hir_lower
use compiler.hir.hir_pretty
use compiler.hir.hir_types

fun allocAst(ast: inout Span<u32>, st: inout Span<u32>, kind: u32, aux: u32, tok: u32, a: u32, b: u32) -> u32 {
    AstArena.alloc(&ast, &st, kind: kind, aux: aux, tok: tok, a: a, b: b)
}

fun wrapFnModule(
    ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>, bodyBlk: u32
) -> u32 {
    let fnMeta: u32 = st[2]
    AstArena.pushExtra(&extra, &st, 0)
    AstArena.pushExtra(&extra, &st, 0)
    AstArena.pushExtra(&extra, &st, 0)
    let fnN: u32 = allocAst(&ast, &st, kind: AstKind.funDeclaration, aux: 0, tok: 1, a: fnMeta, b: bodyBlk)
    let modOff: u32 = st[2]
    AstArena.pushExtra(&extra, &st, fnN)
    allocAst(&ast, &st, kind: AstKind.moduleNode, aux: 1, tok: 0, a: modOff, b: 1)
}

fun bytesEqual(_ a: Span<u8>, aLen: usize, _ b: Span<u8>) -> bool {
    if aLen != b.count { return false }
    for i in 0..aLen {
        if a[i] != b[i] { return false }
    }
    true
}

fun containsSubstr(_ hay: Span<u8>, hayLen: usize, _ needle: Span<u8>) -> bool {
    if needle.count == 0 || needle.count > hayLen { return false }
    let lim: usize = hayLen -% needle.count +% 1
    for i in 0..lim {
        var ok = true
        for j in 0..needle.count {
            if hay[i +% j] != needle[j] {
                ok = false
                break
            }
        }
        if ok { return true }
    }
    false
}

fun packTok(_ kind: u64, _ len: u64, _ off: u64) -> u64 {
    (kind << 56) | (len << 32) | off
}

fun makeDummyTokens(toks: inout Span<u64>) {
    // src = "mod fn x 0" -> tok0="mod"(0..3), tok1="fn"(4..6), tok2="x"(7..8), tok3="0"(9..10)
    toks[0] = packTok(25, 3, 0)
    toks[1] = packTok(25, 2, 4)
    toks[2] = packTok(25, 1, 7)
    toks[3] = packTok(26, 1, 9)
}

fun countKind(_ hirNodes: Span<u32>, nodeCount: u32, wantKind: u32) -> u32 {
    var cnt: u32 = 0
    let n = nodeCount as usize
    for i in 1..n {
        if HirArena.kind(hirNodes, i as u32) == wantKind { cnt +%= 1 }
    }
    cnt
}

fun findFirstKind(_ hirNodes: Span<u32>, nodeCount: u32, wantKind: u32) -> u32 {
    let n = nodeCount as usize
    for i in 1..n {
        if HirArena.kind(hirNodes, i as u32) == wantKind { return i as u32 }
    }
    0
}

fun runSwitchLoweringCheck(armCount: usize) -> bool {
    let src: Span<u8> = b"mod fn x 0"
    var toks = Span<u64>(stack: 8)
    makeDummyTokens(&toks)
    var ast = Span<u32>.allocate(count: 16_384)
    var astExtra = Span<u32>.allocate(count: 4096)
    var st = Span<u32>(stack: 8)
    AstArena.initializeState(&st)

    let scrut: u32 = allocAst(&ast, &st, kind: AstKind.ident, aux: 0, tok: 2, a: 0, b: 0)
    var arms = Span<u32>.allocate(count: armCount)
    for k in 0..armCount {
        let patLit: u32 = allocAst(&ast, &st, kind: AstKind.intLiteral, aux: 0, tok: 3, a: 0, b: 0)
        let pOff: u32 = st[2]
        AstArena.pushExtra(&astExtra, &st, patLit)
        let emptyBlk: u32 = allocAst(&ast, &st, kind: AstKind.block, aux: 0, tok: 0, a: 0, b: 0)
        arms[k] = allocAst(&ast, &st, kind: AstKind.caseArm, aux: 1, tok: 3, a: pOff, b: emptyBlk)
    }
    let armOff: u32 = AstArena.commitList(&astExtra, &st, arms, count: armCount)
    let swN: u32 = allocAst(&ast, &st, kind: AstKind.switchStatement, aux: armCount as u32, tok: 1, a: scrut, b: armOff)
    let blkOff: u32 = st[2]
    AstArena.pushExtra(&astExtra, &st, swN)
    let bodyBlk: u32 = allocAst(&ast, &st, kind: AstKind.block, aux: 0, tok: 1, a: blkOff, b: 1)
    let modN: u32 = wrapFnModule(&ast, &astExtra, &st, bodyBlk: bodyBlk)

    var hirNodes = Span<u32>.allocate(count: 32_768)
    var hirExtra = Span<u32>.allocate(count: 4096)
    var hirSt = Span<u32>(stack: 4)
    var typeTbl = Span<u64>.allocate(count: 128)
    var typeCnt = Span<u32>(stack: 1)
    var defs = Span<u32>.allocate(count: 256)
    var defCnt = Span<u32>(stack: 1)
    let _root: u32 = AstToHir.lowerModule(src, toks, ast, astExtra, modNode: modN, &hirNodes, &hirExtra, &hirSt, &typeTbl, &typeCnt, &defs, &defCnt)
    var diag = Span<u32>(stack: 2)
    let vErr: u32 = HirVerifier.verifyArena(hirNodes, hirExtra, hirSt, typeCount: typeCnt[0], srcLen: src.count, &diag)
    let swH: u32 = findFirstKind(hirNodes, nodeCount: hirSt[0], wantKind: HirKind.switchStmt)
    let armCountU32 = armCount as u32
    let ok: bool = hirSt[2] == 0 && vErr == HirVerifier.diagOk && swH != 0
        && HirArena.aux(hirNodes, swH) == armCountU32
        && countKind(hirNodes, nodeCount: hirSt[0], wantKind: HirKind.caseArm) == armCountU32

    defs.deallocate()
    typeTbl.deallocate()
    hirExtra.deallocate()
    hirNodes.deallocate()
    arms.deallocate()
    astExtra.deallocate()
    ast.deallocate()
    ok
}

test "W103-B: AstToHir lowers 64-arm and 256-arm switch statements (> legacy 32 cap & 8-bit mask)" {
    expect(runSwitchLoweringCheck(armCount: 64))
    expect(runSwitchLoweringCheck(armCount: 256))
}

test "W103-B: AstToHir lowers 96-argument call expression (> legacy 32 hArgs cap)" {
    let src: Span<u8> = b"mod fn x 0"
    var toks = Span<u64>(stack: 8)
    makeDummyTokens(&toks)
    var ast = Span<u32>.allocate(count: 8192)
    var astExtra = Span<u32>.allocate(count: 2048)
    var st = Span<u32>(stack: 8)
    AstArena.initializeState(&st)

    let callee: u32 = allocAst(&ast, &st, kind: AstKind.ident, aux: 0, tok: 1, a: 0, b: 0)
    var args = Span<u32>.allocate(count: 96)
    for i in 0..96 {
        let lit: u32 = allocAst(&ast, &st, kind: AstKind.intLiteral, aux: 0, tok: 3, a: 0, b: 0)
        args[i] = allocAst(&ast, &st, kind: AstKind.callArgument, aux: 0, tok: 0, a: lit, b: 0)
    }
    let aOff: u32 = AstArena.commitList(&astExtra, &st, args, count: 96)
    let callN: u32 = allocAst(&ast, &st, kind: AstKind.call, aux: 96, tok: 1, a: callee, b: aOff)
    let exprS: u32 = allocAst(&ast, &st, kind: AstKind.expressionStatement, aux: 0, tok: 1, a: callN, b: 0)
    let blkOff: u32 = st[2]
    AstArena.pushExtra(&astExtra, &st, exprS)
    let bodyBlk: u32 = allocAst(&ast, &st, kind: AstKind.block, aux: 0, tok: 1, a: blkOff, b: 1)
    let modN: u32 = wrapFnModule(&ast, &astExtra, &st, bodyBlk: bodyBlk)

    var hirNodes = Span<u32>.allocate(count: 8192)
    var hirExtra = Span<u32>.allocate(count: 2048)
    var hirSt = Span<u32>(stack: 4)
    var typeTbl = Span<u64>.allocate(count: 128)
    var typeCnt = Span<u32>(stack: 1)
    var defs = Span<u32>.allocate(count: 256)
    var defCnt = Span<u32>(stack: 1)
    let _root: u32 = AstToHir.lowerModule(src, toks, ast, astExtra, modNode: modN, &hirNodes, &hirExtra, &hirSt, &typeTbl, &typeCnt, &defs, &defCnt)
    var diag = Span<u32>(stack: 2)
    let vErr: u32 = HirVerifier.verifyArena(hirNodes, hirExtra, hirSt, typeCount: typeCnt[0], srcLen: src.count, &diag)
    let callH: u32 = findFirstKind(hirNodes, nodeCount: hirSt[0], wantKind: HirKind.callExpr)
    let ok: bool = hirSt[2] == 0 && vErr == HirVerifier.diagOk && callH != 0 && HirArena.aux(hirNodes, callH) == 96

    defs.deallocate()
    typeTbl.deallocate()
    hirExtra.deallocate()
    hirNodes.deallocate()
    args.deallocate()
    astExtra.deallocate()
    ast.deallocate()
    expect(ok)
}

test "W103-B: AstToHir lowers 200-stmt block (>128) & depth-80 binary expr (>32)" {
    let src: Span<u8> = b"mod fn x 0"
    var toks = Span<u64>(stack: 8)
    makeDummyTokens(&toks)
    var ast = Span<u32>.allocate(count: 16_384)
    var astExtra = Span<u32>.allocate(count: 2048)
    var st = Span<u32>(stack: 8)
    AstArena.initializeState(&st)

    var stmts = Span<u32>.allocate(count: 200)
    // First 199 stmts: let x = 0; 200th stmt: depth-80 binary chain
    for i in 0..199 {
        let lit: u32 = allocAst(&ast, &st, kind: AstKind.intLiteral, aux: 0, tok: 3, a: 0, b: 0)
        stmts[i] = allocAst(&ast, &st, kind: AstKind.letStatement, aux: 0, tok: 2, a: 0, b: lit)
    }
    var deep: u32 = allocAst(&ast, &st, kind: AstKind.intLiteral, aux: 0, tok: 3, a: 0, b: 0)
    for _d in 0..80 {
        let rhs: u32 = allocAst(&ast, &st, kind: AstKind.intLiteral, aux: 0, tok: 3, a: 0, b: 0)
        deep = allocAst(&ast, &st, kind: AstKind.binary, aux: 52, tok: 3, a: deep, b: rhs)
    }
    stmts[199] = allocAst(&ast, &st, kind: AstKind.expressionStatement, aux: 0, tok: 3, a: deep, b: 0)
    let bOff: u32 = AstArena.commitList(&astExtra, &st, stmts, count: 200)
    let bodyBlk: u32 = allocAst(&ast, &st, kind: AstKind.block, aux: 0, tok: 1, a: bOff, b: 200)
    let modN: u32 = wrapFnModule(&ast, &astExtra, &st, bodyBlk: bodyBlk)

    var hirNodes = Span<u32>.allocate(count: 16_384)
    var hirExtra = Span<u32>.allocate(count: 2048)
    var hirSt = Span<u32>(stack: 4)
    var typeTbl = Span<u64>.allocate(count: 128)
    var typeCnt = Span<u32>(stack: 1)
    var defs = Span<u32>.allocate(count: 2048)
    var defCnt = Span<u32>(stack: 1)
    let _root: u32 = AstToHir.lowerModule(src, toks, ast, astExtra, modNode: modN, &hirNodes, &hirExtra, &hirSt, &typeTbl, &typeCnt, &defs, &defCnt)
    var diag = Span<u32>(stack: 2)
    let vErr: u32 = HirVerifier.verifyArena(hirNodes, hirExtra, hirSt, typeCount: typeCnt[0], srcLen: src.count, &diag)
    let blkH: u32 = findFirstKind(hirNodes, nodeCount: hirSt[0], wantKind: HirKind.block)
    let binCnt: u32 = countKind(hirNodes, nodeCount: hirSt[0], wantKind: HirKind.binaryOp)
    let ok: bool = hirSt[2] == 0 && vErr == HirVerifier.diagOk && blkH != 0 && HirArena.rhs(hirNodes, blkH) == 200 && binCnt == 80

    defs.deallocate()
    typeTbl.deallocate()
    hirExtra.deallocate()
    hirNodes.deallocate()
    stmts.deallocate()
    astExtra.deallocate()
    ast.deallocate()
    expect(ok)
}

test "W103-B: HirPretty prints full 20-digit u64.max, i64.max, UB-free i64.min & 40-byte span preview" {
    var out = Span<u8>(stack: 64)
    var cur = Span<u32>(stack: 1)

    cur[0] = 0
    HirPretty.putU64(&out, &cur, 0xFFFF_FFFF_FFFF_FFFF)
    expect(bytesEqual(out, aLen: cur[0] as usize, b"18446744073709551615"))

    cur[0] = 0
    HirPretty.putU64(&out, &cur, 0)
    expect(bytesEqual(out, aLen: cur[0] as usize, b"0"))

    cur[0] = 0
    HirPretty.putI64(&out, &cur, 9_223_372_036_854_775_807)
    expect(bytesEqual(out, aLen: cur[0] as usize, b"9223372036854775807"))

    cur[0] = 0
    let minBits: u64 = 0x8000_0000_0000_0000
    let i64Min = minBits as i64
    HirPretty.putI64(&out, &cur, i64Min)
    expect(bytesEqual(out, aLen: cur[0] as usize, b"-9223372036854775808"))

    // Verify printArena renders a 40-byte source span (> legacy 24B preview cap)
    let longSrc: Span<u8> = b"very_long_identifier_name_over_32_bytes_x"
    var nodes = Span<u32>(stack: 32)
    var hst = Span<u32>(stack: 4)
    HirArena.initState(&hst)
    let _id: u32 = HirArena.alloc(&nodes, &hst, kind: HirKind.localRef, flags: 0, typeID: HirTypePool.tyU64, spanOff: 0, spanLen: 41, lhs: 0, rhs: 0, aux: 0, defID: 1)
    var pOut = Span<u8>(stack: 256)
    let pn: usize = HirPretty.printArena(nodes, hst, longSrc, &pOut)
    expect(pn > 50 && containsSubstr(pOut, hayLen: pn, longSrc))
}

test "W103-B: HirTypePool.internFn deduplicates 300-parameter function signature (> legacy 256 cap)" {
    var table = Span<u64>.allocate(count: 128)
    var tCnt = Span<u32>(stack: 1)
    HirTypePool.initPool(&table, &tCnt)
    var fnMeta = Span<u32>.allocate(count: 1024)
    var fnMetaCnt = Span<u32>(stack: 1)
    fnMetaCnt[0] = 0
    var params = Span<u32>.allocate(count: 300)
    for i in 0..300 { params[i] = (i % 2 == 0) ? HirTypePool.tyU64 : HirTypePool.tyBool }
    let f1: u32 = HirTypePool.internFn(&table, &tCnt, &fnMeta, &fnMetaCnt, params, paramCount: 300, retType: HirTypePool.tyI64, effectMask: 3)
    let f2: u32 = HirTypePool.internFn(&table, &tCnt, &fnMeta, &fnMetaCnt, params, paramCount: 300, retType: HirTypePool.tyI64, effectMask: 3)
    params.deallocate()
    fnMeta.deallocate()
    table.deallocate()
    expect(f1 != 0xFFFF_FFFF && f1 == f2)
}
