/// Direct Unit & IR-Lowering Coverage Suite for `compiler/emit/` LLVM AST/Expr Walkers (`BSOTA-47 W62-D`, `t932`).
///
/// Directly imports & verifies all 8 remaining zero-direct-test LLVM walker files:
/// - `compiler.emit.llvm_ast` (`LlvmAstLower`)
/// - `compiler.emit.llvm_ast_assign` (`LlvmAstAssign`)
/// - `compiler.emit.llvm_ast_stmt` (`LlvmAstStmt`)
/// - `compiler.emit.llvm_expr_emit2` (`LlvmExprEmit2`)
/// - `compiler.emit.llvm_expr_p1` (`LlvmExprP1`)
/// - `compiler.emit.llvm_expr_p2` (`LlvmExprP2`)
/// - `compiler.emit.llvm_expr_p5` (`LlvmExprP5`)
/// - `compiler.emit.llvm_lower_expr` (`LlvmExprLower`)
proven mod al.compiler.tests.t_emit_llvm_walkers_coverage

use compiler.ast.arena
use compiler.ast.parse_expr
use compiler.ast.parse_mod
use compiler.ast.parse_stmt
use compiler.emit.llvm_ast
use compiler.emit.llvm_ast_assign
use compiler.emit.llvm_ast_stmt
use compiler.emit.llvm_builder
use compiler.emit.llvm_expr_emit2
use compiler.emit.llvm_expr_p1
use compiler.emit.llvm_expr_p2
use compiler.emit.llvm_expr_p5
use compiler.emit.llvm_ir_ty
use compiler.emit.llvm_lower_expr
use compiler.lexer.lexer
use compiler.sema.symbols

test "LlvmExprP1, LlvmExprP2 & LlvmExprP5 handle int/lvar/nil/SIMD8/owner helpers cleanly" {
    var ir = Span<u64>(heap: 512)
    var bst = Span<u32>(stack: 256)
    var cpool = Span<u32>(stack: 64)
    var lvars = Span<u64>(stack: 128)
    LlvmBuilder.initialize(&bst)

    // 1. LlvmExprP1: parseInt, lvarBindSSA / lvarFind, predicates, promote/widen helpers
    let src: Span<u8> = b"42 0xFF myVar nil add sub mul lane xor"
    var toks = Span<u64>(heap: 32)
    var scratch = Span<u8>(stack: 16)
    let tn: usize = lexTokenize(src, &toks, &scratch)
    expect(tn >= 9)
    expect(LlvmExprP1.parseInt(src, toks[0..tn], 0) == 42 && LlvmExprP1.parseInt(src, toks[0..tn], 1) == 255)
    expect(LlvmExprP1.isSpanType(LlvmTy.spanU8.id) && !LlvmExprP1.isSpanType(LlvmTy.i64.id))
    expect(LlvmExprP1.isNegatedStructOp(49) && !LlvmExprP1.isNegatedStructOp(48))

    let v42: LlvmVal = LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64, 42)
    LlvmExprP1.lvarBindSSA(src, toks[0..tn], 2, v42, &lvars, &bst)
    let found: LlvmVal = LlvmExprP1.lvarFind(src, toks[0..tn], 2, lvars, bst)
    expect(found.ty.id == LlvmTy.i64.id && (found.reg & 0xFFFF) == v42.reg)

    // 2. LlvmExprP2: isNilIdentNode & lowerNumOrNoopLit
    var ast = Span<u32>(heap: 256)
    var extra = Span<u32>(heap: 128)
    var pst = Span<u32>(stack: 8)
    AstArena.initializeState(&pst)
    let nilN: u32 = AstArena.alloc(&ast, &pst, kind: AstKind.ident, aux: 0, tok: 3, a: 0, b: 0)
    let varN: u32 = AstArena.alloc(&ast, &pst, kind: AstKind.ident, aux: 0, tok: 2, a: 0, b: 0)
    let intN: u32 = AstArena.alloc(&ast, &pst, kind: AstKind.intLiteral, aux: 0, tok: 0, a: 0, b: 0)
    expect(LlvmExprP2.isNilIdentNode(src, toks[0..tn], ast, node: nilN))
    expect(!LlvmExprP2.isNilIdentNode(src, toks[0..tn], ast, node: varN))
    let numV: LlvmVal = LlvmExprP2.lowerNumOrNoopLit(src, toks[0..tn], ast, node: intN, &ir, &bst)
    expect(numV.ty.id == LlvmTy.i64.id)

    // 3. LlvmExprP5: SIMD8<u16> method dispatch tokens + emitSimd8Method + push/restore peer owner
    expect(LlvmExprP5.synthSimd8Method(src, toks[7]) == 0xFFFF_FF7A)
    expect(LlvmExprP5.synthSimd8Method(src, toks[4]) == 0xFFFF_FF7B)
    expect(LlvmExprP5.synthSimd8Method(src, toks[5]) == 0xFFFF_FF7C)
    expect(LlvmExprP5.synthSimd8Method(src, toks[6]) == 0xFFFF_FF7D)
    expect(LlvmExprP5.synthSimd8Method(src, toks[8]) == 0xFFFF_FF80)
    var rawR = Span<u32>(stack: 2)
    var rawT = Span<u32>(stack: 2)
    let sv0: LlvmVal = LlvmBuilder.iconst(&ir, &bst, LlvmTy.simd8U16, 0)
    rawR[0] = LlvmBuilder.iconst(&ir, &bst, LlvmTy.i32, 0).reg
    rawT[0] = LlvmTy.i32.id
    let laneV: LlvmVal = LlvmExprP5.emitSimd8Method(sv: sv0, synthTok: 0xFFFF_FF7A, rawR, rawT, argc: 1, &ir, &bst, &cpool)
    expect(laneV.ty.id == LlvmTy.i16.id)
    var saved = Span<u32>(stack: 3)
    saved[0] = 0xFFFF_FFFF
    LlvmExprP5.restoreBinaryPeerOwner(saved, &bst)
    expect(bst[21] == 0xFFFF_FFFF)
}

test "LlvmExprEmit2 & LlvmExprLower lower expressions, ternary, short-circuit, nil-coalesce & binary ops" {
    var ir = Span<u64>(heap: 512)
    var bst = Span<u32>(stack: 256)
    var cpool = Span<u32>(stack: 64)
    var lvars = Span<u64>(stack: 128)
    var syms = Span<u64>(stack: 64)
    LlvmBuilder.initialize(&bst)

    let src: Span<u8> = b"(10 +% 20) *% 2"
    var toks = Span<u64>(heap: 64)
    var scratch = Span<u8>(stack: 16)
    let tn: usize = lexTokenize(src, &toks, &scratch)
    var ast = Span<u32>(heap: 512)
    var extra = Span<u32>(heap: 256)
    var pst = Span<u32>(stack: 8)
    AstArena.initializeState(&pst)
    let exprN: u32 = AstExprParser.parseExpression(src, toks[0..tn], &ast, &extra, &pst)
    expect(pst[3] == 0)

    let beforeInst: u32 = bst[0]
    let res: LlvmVal = LlvmExprLower.lower(src, toks[0..tn], ast, extra, syms, symbolCount: 0, lvars, exprN, &ir, &bst, &cpool)
    expect(res.ty.id == LlvmTy.i64.id && bst[0] > beforeInst)

    // Direct LlvmExprEmit2 control-flow wrappers: ternary & short-circuit &&
    let cond: LlvmVal = LlvmBuilder.iconst(&ir, &bst, LlvmTy.i1, 1)
    var tLbls = Span<u32>(stack: 2)
    let predT: u32 = LlvmExprEmit2.beginTernary(cond, &ir, &bst, &tLbls)
    let tv: LlvmVal = LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64, 7)
    let ev: LlvmVal = LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64, 9)
    let merged: LlvmVal = LlvmExprEmit2.endTernary(tv, predT: predT, ev, tLbls, &ir, &bst)
    expect(merged.ty.id == LlvmTy.i64.id)

    var scMeta = Span<u32>(stack: 3)
    LlvmExprEmit2.beginShortCircuit(cond, isAnd: true, &ir, &bst, &scMeta)
    let scRes: LlvmVal = LlvmExprEmit2.endShortCircuit(cond, isAnd: true, scMeta, &ir, &bst)
    expect(scRes.ty.id == LlvmTy.i1.id)
}

test "LlvmAstLower, LlvmAstStmt & LlvmAstAssign lower blocks, lets, assigns, loops & slot-expressions" {
    let src: Span<u8> = b"{\n    var acc: i64 = 1\n    acc += 5\n    for i in 0..3 {\n        acc += i\n    }\n    acc\n}\n"
    var toks = Span<u64>(heap: 256)
    var scratch = Span<u8>(stack: 16)
    let tn: usize = lexTokenize(src, &toks, &scratch)
    var ast = Span<u32>(heap: 1024)
    var extra = Span<u32>(heap: 512)
    var pst = Span<u32>(stack: 8)
    AstArena.initializeState(&pst)
    let blkN: u32 = AstStmtParser.parseBlock(src, toks[0..tn], &ast, &extra, &pst)
    expect(pst[3] == 0 && AstArena.nodeKind(ast, blkN) == AstKind.block)

    var ir = Span<u64>(heap: 1024)
    var bst = Span<u32>(stack: 256)
    var cpool = Span<u32>(stack: 64)
    var lvars = Span<u64>(stack: 128)
    var syms = Span<u64>(stack: 64)
    LlvmBuilder.initialize(&bst)
    LlvmAstLower.initTestFailSlot(&ir, &bst)
    let outSlot: LlvmVal = LlvmBuilder.alloca(&ir, &bst, LlvmTy.i64)
    LlvmAstLower.lowerBlockIntoSlot(src, toks[0..tn], ast, extra, syms, &lvars, blk: blkN, slot: outSlot, targetTy: LlvmTy.i64, &ir, &bst, &cpool)
    let loaded: LlvmVal = LlvmBuilder.load(&ir, &bst, outSlot, LlvmTy.i64)
    LlvmAstLower.emitTestReturn(loaded, isVoidVal: false, expected: LlvmTy.i32, &ir, &bst)
    expect(bst[0] >= 20 && bst[2] >= 3)

    // Direct LlvmAstStmt.lowerStatement + LlvmAstAssign.lowerAssign & resolveLocalOwner checks
    LlvmBuilder.initialize(&bst)
    let bOff = AstArena.nodeA(ast, blkN) as usize
    let letNode: u32 = extra[bOff]
    let asgnNode: u32 = extra[bOff +% 1]
    LlvmAstAssign.lowerLetPlain(src, toks[0..tn], ast, extra, syms, &lvars, letNode, declarationType: LlvmTy.i64, &ir, &bst, &cpool)
    let beforeAsgn: u32 = bst[0]
    LlvmAstAssign.lowerAssign(src, toks[0..tn], ast, extra, syms, lvars, asgnNode, &ir, &bst, &cpool)
    expect(bst[0] > beforeAsgn)
    expect(LlvmAstAssign.resolveLocalOwner(src, toks[0..tn], ast, typeN: 0, initializeN: 0, ty: LlvmTy.i64, otokPre: 0xFFFF_FFFF) == 0xFFFF_FFFF)
    LlvmAstStmt.lowerStatement(src, toks[0..tn], ast, extra, syms, &lvars, extra[bOff +% 2], tailReturn: false, &ir, &bst, &cpool)
    expect(bst[2] >= 3)
}
