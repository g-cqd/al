/// Strongly-Typed AST -> `LlvmBuilder` Statement, Module & Test Lowering (Zero Strings) (SH12).
///
/// Lowers full functions, structs, `if`/`else if`/`else`, `switch`/`case`/`default`, `for i in lo..hi`,
/// `for cond`, `break`/`continue`, compound assigns, `return`, and inline `test` blocks strictly
/// into nominal `LlvmBuilder` SSA IR, then serializes via `LlvmRender`.
/// `bst[24]=ret_ty_id`, `bst[25]=sym_cnt`.
proven mod compiler.emit.llvm_ast

use compiler.emit.llvm_ast_helpers
use compiler.emit.llvm_ast_stmt
use compiler.emit.llvm_stmt_slot

use compiler.ast.arena
use compiler.emit.c11_buf
use compiler.emit.llvm_builder
use compiler.emit.llvm_computed
use compiler.emit.llvm_ir_ty
use compiler.emit.llvm_lower_expr
use compiler.emit.llvm_obj
use compiler.emit.llvm_obj_render
use compiler.emit.llvm_pco
use compiler.emit.llvm_proto
use compiler.emit.llvm_render
use compiler.emit.llvm_spec_guard
use compiler.parser.cursor
use compiler.sema.symbols
use compiler.verify.target_facts

/// Strongly-typed statement & module lowering engine (zero text generation during lowering).
pub struct LlvmAstLower {
    pub static fun initTestFailSlot(ir: inout Span<u64>, bst: inout Span<u32>) { LlvmAstHelpers.initTestFailSlot(&ir, &bst) }
    pub static fun emitTestReturn(_ v: LlvmVal, isVoidVal: bool, expected: LlvmTy, ir: inout Span<u64>, bst: inout Span<u32>) { LlvmAstHelpers.emitTestReturn(v, isVoidVal: isVoidVal, expected: expected, &ir, &bst) }
    pub static fun lowerStatement(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, lvars: inout Span<u64>, _ node: u32, tailReturn: bool, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>) { LlvmAstStmt.lowerStatement(src, tokens, ast, extra, syms, &lvars, node, tailReturn: tailReturn, &ir, &bst, &cpool) }
    pub static fun lowerBlock(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, lvars: inout Span<u64>, _ node: u32, tailReturn: bool, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>) { LlvmAstStmt.lowerBlock(src, tokens, ast, extra, syms, &lvars, node, tailReturn: tailReturn, &ir, &bst, &cpool) }
    pub static fun lowerBlockIntoSlot(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, lvars: inout Span<u64>, blk: u32, slot: LlvmVal, targetTy: LlvmTy, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>) { LlvmAstStmt.lowerBlockIntoSlot(src, tokens, ast, extra, syms, &lvars, blk: blk, slot: slot, targetTy: targetTy, &ir, &bst, &cpool) }

    private static fun fnRetTypeToken(_ ast: Span<u32>, functionNode: u32, retTypeNode: u32) -> u32 {
        ((AstArena.nodeAux(ast, functionNode) & 16) == 0 && retTypeNode != 0) ? AstArena.nodeToken(ast, retTypeNode) : 0xFFFF_FFFF
    }

    private static fun setThrowsType(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, functionNode: u32, ownerToken: u32, metadataOffset: usize, retId: u32, bst: inout Span<u32>
    ) {
        if bst.count < 82 {
            return
        }
        let throwsN: u32 = metadataOffset +% 4 < extra.count ? extra[metadataOffset +% 4] : 0
        bst[80] = throwsN != 0 ? AstArena.nodeToken(ast, throwsN) : 0xFFFF_FFFF
        if bst.count >= 215 {
            bst[210] = LlvmPco.isRegThrowsFn(src, tokens, ast, extra, syms, symCount: bst[25], metadataOffset: metadataOffset, retId: retId) ? 1 : 0
            bst[214] = (bst[210] == 0 && retId == 13) ? LlvmObjOps.compactReturnTyForFn(src, tokens, ast, extra, syms, symCount: bst[25], functionNode: functionNode, ownerToken: ownerToken, retId: retId) : 0
        }
    }

    private static fun recordFnMemClass(_ ast: Span<u32>, _ extra: Span<u32>, functionNode: u32, body: u32, _ ir: Span<u64>, _ cpool: Span<u32>, bst: inout Span<u32>) {
        if bst.count < 210 {
            return
        }
        let isDivFn: bool = (AstArena.nodeAux(ast, functionNode) & Wire.funDivFlag()) != 0
            || LlvmProto.hasUnboundedForCond(ast, extra, blockN: body, depth: 0)
        bst[209] = isDivFn ? 0 : LlvmPco.analyzeFnMemClass(ir, cpool, instOff: 0, instCnt: bst[0] as usize)
    }

    private static fun emitOneFunction(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, functionNode: u32,
        ir: inout Span<u64>, bst: inout Span<u32>, lvars: inout Span<u64>, cpool: inout Span<u32>,
        out: inout Span<u8>, cur: inout Span<u32>
    ) {
        let body: u32 = AstArena.nodeB(ast, functionNode)
        let metadataOffset = AstArena.nodeA(ast, functionNode) as usize
        if metadataOffset +% 2 >= extra.count {
            return
        }
        let pOffset = extra[metadataOffset] as usize
        let pCount = extra[metadataOffset +% 1] as usize
        let ownerToken: u32 = bst.count >= 29 ? bst[28] : 0xFFFF_FFFF
        let returnType: LlvmTy = (AstArena.nodeAux(ast, functionNode) & 16) != 0 ? LlvmTy.userObject() : LlvmProto.resolveTypeOrSelf(src, tokens, ast, syms, symCount: bst[25], ownerToken: ownerToken, typeNode: extra[metadataOffset +% 2])
        if body == 0 {
            if (AstArena.nodeAux(ast, functionNode) & 2) != 0 {
                LlvmObjRender.renderExternDeclaration(src, tokens, ast, extra, functionNode: functionNode, pOffset: pOffset, pCount: pCount, returnType: returnType, &out, &cur)
            }
            return
        }
        LlvmBuilder.initialize(&bst)
        bst[24] = returnType.id
        bst[26] = cur.count >= 10 ? cur[9] : 0
        LlvmAstLower.setThrowsType(src, tokens, ast, extra, syms, functionNode: functionNode, ownerToken: ownerToken, metadataOffset: metadataOffset, retId: returnType.id, &bst)
        for i in 0..pCount {
            if pOffset +% i < extra.count {
                let pn: u32 = extra[pOffset +% i]
                let pty: LlvmTy = LlvmObjOps.parameterLLVMTypeWithSyms(src, tokens, ast, syms, symbolCount: bst[25], ownerToken: ownerToken, pn)
                LlvmObjOps.bindFunctionParam(src, tokens, ast, syms, pn: pn, paramIdx: i as u32, pty: pty, ownerToken: ownerToken, bodyNode: body, &lvars, &ir, &bst)
            }
        }
        let isInit: bool = (AstArena.nodeAux(ast, functionNode) & 16) != 0
        let initSelf: LlvmVal = isInit ? LlvmObjOps.bindInitSelf(src, tokens, syms, &ir, &bst, ownerToken: ownerToken, &lvars) : LlvmVal(reg: 0, ty: LlvmTy.voidType())
        LlvmAstHelpers.emitCtPrologue(ast, functionNode: functionNode, &ir, &bst, &cpool)
        LlvmSpecGuard.emitRequiresGuards(src, tokens, ast, extra, syms, lvars, functionNode: functionNode, metadataOffset: metadataOffset, &ir, &bst, &cpool)
        bst[21] = LlvmAstLower.fnRetTypeToken(ast, functionNode: functionNode, retTypeNode: extra[metadataOffset +% 2])
        LlvmAstStmt.lowerBlock(src, tokens, ast, extra, syms, &lvars, body, tailReturn: !LlvmTy.isEquals(returnType, LlvmTy.voidType()), &ir, &bst, &cpool)
        bst[21] = 0xFFFF_FFFF
        LlvmAstHelpers.emitCtEpilogueIfOpen(&ir, &bst, &cpool)
        LlvmObjOps.emitInitOrDefaultReturn(&ir, &bst, isInit: isInit, initSelf: initSelf, expected: returnType)
        LlvmAstLower.flushMeta(bst, &cur)
        if bst.count >= 28 && bst[27] != 0 {
            LlvmRender.renderStringGlobals(src, tokens, ir, instructionCount: bst[0] as usize, &out, &cur)
        }
        LlvmAstLower.recordFnMemClass(ast, extra, functionNode: functionNode, body: body, ir, cpool, &bst)
        LlvmObjRender.renderFunctionHeader(src, tokens, ast, extra, syms, bst, functionNode: functionNode, ownerToken: ownerToken, pOffset: pOffset, pCount: pCount, &out, &cur)
        LlvmRender.renderBody(src, tokens, ir, cpool, instructionCount: bst[0] as usize, &out, &cur)
        C11Buf.putW(&out, &cur, 0x0A0A7D, len: 3)
    }

    private static fun flushMeta(_ bst: Span<u32>, cur: inout Span<u32>) {
        if cur.count >= 10 {
            cur[9] = bst[26]
        }
        if cur.count >= 9 && bst.count >= 32 {
            cur[8] +%= bst[31]
        }
    }

    private static fun emitTestFunction(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, testNode: u32,
        ir: inout Span<u64>, bst: inout Span<u32>, lvars: inout Span<u64>, cpool: inout Span<u32>, out: inout Span<u8>, cur: inout Span<u32>
    ) {
        if cur.count < 4 {
            return
        }
        let tid: u32 = cur[3]
        cur[3] = tid +% 1
        LlvmBuilder.initialize(&bst)
        bst[24] = LlvmTy.i1().id
        bst[26] = cur.count >= 10 ? cur[9] : 0
        LlvmAstHelpers.initTestFailSlot(&ir, &bst)
        LlvmAstStmt.lowerBlock(src, tokens, ast, extra, syms, &lvars, AstArena.nodeB(ast, testNode), tailReturn: true, &ir, &bst, &cpool)
        if bst[3] == 0 {
            LlvmAstHelpers.emitTestReturn(LlvmVal(reg: 0, ty: LlvmTy.voidType()), isVoidVal: true, expected: LlvmTy.i1(), &ir, &bst)
        }
        LlvmAstLower.flushMeta(bst, &cur)
        if bst.count >= 28 && bst[27] != 0 {
            LlvmRender.renderStringGlobals(src, tokens, ir, instructionCount: bst[0] as usize, &out, &cur)
        }
        C11Buf.putW(&out, &cur, 0x20656E69666564, len: 7)
        C11Buf.putW(&out, &cur, 0x7478656F72657A, len: 7)
        C11Buf.putW(&out, &cur, 0x5F4020316920, len: 6)
        C11Buf.putW(&out, &cur, 0x747365745F6C615F, len: 8)
        C11Buf.putB(&out, &cur, 95)
        C11Buf.putU32(&out, &cur, tid)
        C11Buf.putW(&out, &cur, 0x0A7B202928, len: 5)
        C11Buf.putW(&out, &cur, 0x0A3A7972746E65, len: 7)
        LlvmRender.renderBody(src, tokens, ir, cpool, instructionCount: bst[0] as usize, &out, &cur)
        C11Buf.putW(&out, &cur, 0x0A0A7D, len: 3)
    }

    private static fun emitStructFunctions(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, stateNode: u32,
        ir: inout Span<u64>, bst: inout Span<u32>, lvars: inout Span<u64>, cpool: inout Span<u32>, out: inout Span<u8>, cur: inout Span<u32>
    ) {
        let stTok: u32 = AstArena.nodeToken(ast, stateNode)
        if (AstArena.nodeAux(ast, stateNode) & 32) != 0 && LlvmProto.isProtocolOwner(src, tokens, syms, symCount: bst[25], ownerToken: stTok) {
            return
        }
        if bst.count >= 29 {
            bst[28] = stTok
        }
        let mOffset = AstArena.nodeA(ast, stateNode) as usize
        let mCount = AstArena.nodeB(ast, stateNode) as usize
        for j in 0..mCount {
            if mOffset +% j < extra.count && AstArena.nodeKind(ast, extra[mOffset +% j]) == AstKind.funDeclaration() {
                LlvmAstLower.emitOneFunction(src, tokens, ast, extra, syms, functionNode: extra[mOffset +% j], &ir, &bst, &lvars, &cpool, &out, &cur)
            }
        }
        var pDefs = Span<u32>(stack: 16)
        let pCnt: usize = LlvmProto.collectDefaultMethods(src, tokens, ast, extra, moduleRoot: bst[23], stateNode: stateNode, &pDefs)
        for pi in 0..pCnt {
            LlvmAstLower.emitOneFunction(src, tokens, ast, extra, syms, functionNode: pDefs[pi], &ir, &bst, &lvars, &cpool, &out, &cur)
        }
    }

    private static fun emitTopDecl(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, declNode: u32,
        ir: inout Span<u64>, bst: inout Span<u32>, lvars: inout Span<u64>, cpool: inout Span<u32>,
        out: inout Span<u8>, cur: inout Span<u32>
    ) {
        let dk: u32 = AstArena.nodeKind(ast, declNode)
        if dk == AstKind.funDeclaration() {
            bst[28] = 0xFFFF_FFFF
            LlvmAstLower.emitOneFunction(src, tokens, ast, extra, syms, functionNode: declNode, &ir, &bst, &lvars, &cpool, &out, &cur)
        } else if dk == AstKind.structDeclaration() || dk == AstKind.enumDeclaration() {
            LlvmAstLower.emitStructFunctions(src, tokens, ast, extra, syms, stateNode: declNode, &ir, &bst, &lvars, &cpool, &out, &cur)
        } else if dk == AstKind.testDeclaration() && cur.count >= 8 && cur[7] != 0 {
            LlvmAstLower.emitTestFunction(src, tokens, ast, extra, syms, testNode: declNode, &ir, &bst, &lvars, &cpool, &out, &cur)
        }
    }

    /// Text-IR mirror of `LlvmBinEmit.shouldEmitTargetVariant`: picks the matching `target(scalar|neon|avx2|avx512)` body.
    private static fun shouldEmitTextTargetVariant(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, dOffset: usize, dCount: usize, fnNode: u32, targetCode: u32) -> bool {
        let tCode: u32 = (AstArena.nodeAux(ast, fnNode) >> Wire.funTargetShift()) & 7
        if tCode == 0 {
            return true
        }
        let pref: u32 = targetCode == 0 ? 2 : (targetCode == 1 ? 3 : 1)
        let myHash: u64 = SemaTable.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: AstArena.nodeToken(ast, fnNode))
        var hasPref = false
        for i in 0..dCount {
            if dOffset +% i >= extra.count {
                break
            }
            let d: u32 = extra[dOffset +% i]
            if AstArena.nodeKind(ast, d) == AstKind.funDeclaration() && ((AstArena.nodeAux(ast, d) >> Wire.funTargetShift()) & 7) == pref
                && SemaTable.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: AstArena.nodeToken(ast, d)) == myHash
            {
                hasPref = true
                break
            }
        }
        hasPref ? (tCode == pref) : (tCode == 1)
    }

    /// Lowers & renders an entire parsed module using strictly-typed `LlvmBuilder` + `LlvmRender`.
    pub static fun emitModule(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, symbolCount: u32, moduleRoot: u32, out: inout Span<u8>, cur: inout Span<u32>
    ) -> usize {
        if cur.count > 0 && cur[0] == 0 {
            LlvmRender.emitModuleHeader(&out, &cur)
        }
        var ir = Span<u64>(heap: 16_384)
        var bst = Span<u32>(stack: 256)
        var lvars = Span<u64>(stack: 256)
        var cpool = Span<u32>(stack: 1024)
        bst[25] = symbolCount
        bst[23] = moduleRoot
        bst[79] = cur.count >= 11 ? cur[10] : 0
        bst[78] = cur.count >= 12 ? cur[11] : 0
        let dOffset = AstArena.nodeA(ast, moduleRoot) as usize
        let dCount = AstArena.nodeB(ast, moduleRoot) as usize
        let tgtCode: u32 = bst[79] & 3
        for i in 0..dCount {
            if dOffset +% i >= extra.count {
                break
            }
            let declNode: u32 = extra[dOffset +% i]
            if AstArena.nodeKind(ast, declNode) == AstKind.funDeclaration()
                && !LlvmAstLower.shouldEmitTextTargetVariant(src, tokens, ast, extra, dOffset: dOffset, dCount: dCount, fnNode: declNode, targetCode: tgtCode)
            {
                continue
            }
            LlvmAstLower.emitTopDecl(src, tokens, ast, extra, syms, declNode: declNode, &ir, &bst, &lvars, &cpool, &out, &cur)
        }
        ir.deallocate()
        cur.count > 0 ? (cur[0] as usize) : 0
    }
}

/// Exported pure-`al` C-ABI strongly-typed LLVM IR emitter entrypoint (SH12).
pub fun al_emit_llvm_ast(
    _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
    _ syms: Span<u64>, symbolCount: u32, moduleRoot: u32, out: inout Span<u8>, cur: inout Span<u32>
) -> usize {
    LlvmAstLower.emitModule(src, tokens, ast, extra, syms, symbolCount: symbolCount, moduleRoot: moduleRoot, &out, &cur)
}

test "LlvmAstLower emits valid LLVM IR text for a minimal empty module" {
    let src: Span<u8> = b"mod m\n"
    var toks = Span<u64>(stack: 4)
    toks[0] = (0 as u64) | ((3 as u64) << 32) | ((1 as u64) << 56)
    toks[1] = (4 as u64) | ((1 as u64) << 32) | ((1 as u64) << 56)
    var ast = Span<u32>(stack: 32)
    var extra = Span<u32>(stack: 16)
    var st = Span<u32>(stack: 8)
    AstArena.initializeState(&st)
    let root: u32 = AstArena.alloc(&ast, &st, kind: AstKind.moduleNode(), aux: 0, tok: 1, a: 0, b: 0)
    var syms = Span<u64>(stack: 16)
    var out = Span<u8>(stack: 32_768)
    var cur = Span<u32>(stack: 2)
    cur[0] = 0
    let n: usize = LlvmAstLower.emitModule(src, toks, ast, extra, syms, symbolCount: 0, moduleRoot: root, &out, &cur)
    expect(n > 100)
}
