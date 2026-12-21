// style:disable:file lint file_length -- multiline formatted
/// Zero-Text Binary Strongly-Typed LLVM IR Module Packer (`LlvmBinEmit`, SH16).
///
/// Shares 100% of `LlvmAstLower` + `LlvmExprLower` + `LlvmBuilder` typed lowering, then writes
/// compact binary function records (`ir: Span<u64>` + `cpool: Span<u32>`) straight into `bin_out`
/// for direct `LLVMBuild*` C-API materialization in `libLLVM.dylib` — ZERO `.ll` text formatting,
/// ZERO `put_s`, ZERO `put_u32`, ZERO `LLVMParseIRInContext2` parsing!
mod bootstrap.emit.llvm_bin

use bootstrap.ast.arena
use bootstrap.emit.llvm_ast
use bootstrap.emit.llvm_builder
use bootstrap.emit.llvm_ir_ty
use bootstrap.emit.llvm_lower_expr
use bootstrap.emit.llvm_obj
use bootstrap.sema.symbols
use bootstrap.verify.const_check
use bootstrap.verify.target_facts

/// Pure-`al` zero-text binary typed-IR module emitter.
pub struct LlvmBinEmit {
    private static fun writeRecord(
        _ w0: u64, _ w1: u64, _ w2: u64, _ w3: u64, _ w4: u64,
        _ ir: Span<u64>, _ cpool: Span<u32>, binaryOutput: inout Span<u64>, cur: inout Span<u32>
    ) {
        if cur.count == 0 {
            return
        }
        let instructionCount: usize = (w2 & 0xFFFF_FFFF) as usize
        let cpoolCount: usize = ((w2 >> 32) & 0xFFFF_FFFF) as usize
        let cpWords2: usize = (cpoolCount +% 1) / 2
        let need: usize = 5 +% (instructionCount *% 2) +% cpWords2
        var p: usize = cur[0] as usize
        if p +% need > binaryOutput.count {
            return
        }

        binaryOutput[p] = w0
        binaryOutput[p +% 1] = w1
        binaryOutput[p +% 2] = w2
        binaryOutput[p +% 3] = w3
        binaryOutput[p +% 4] = w4
        p = p +% 5

        let irWords: usize = instructionCount *% 2
        for i in 0..irWords {
            binaryOutput[p +% i] = ir[i]
        }
        p = p +% irWords

        for i in 0..cpWords2 {
            let lo: u64 = (i *% 2 < cpoolCount) ? (cpool[i *% 2] as u64) : 0
            let hi: u64 = (i *% 2 +% 1 < cpoolCount) ? (cpool[i *% 2 +% 1] as u64) : 0
            binaryOutput[p +% i] = lo | (hi << 32)
        }
        cur[0] = (p +% cpWords2) as u32
    }

    private static fun packHeader(flags: u32, returnIdentifier: u32, pCount: usize, testIdentifier: u32) -> u64 {
        0xA1F0 |
        (((flags & 0xFFFF) as u64) << 16) |
        (((returnIdentifier & 0xFF) as u64) << 32) |
        (((pCount & 0xFF) as u64) << 40) |
        (((testIdentifier & 0xFFFF) as u64) << 48)
    }

    private static fun flushMeta(_ bst: Span<u32>, cur: inout Span<u32>) {
        if cur.count >= 10 {
            cur[9] = bst[26]
        }
        if cur.count >= 9 && bst.count >= 32 {
            cur[8] = cur[8] +% bst[31]
        }
    }

    private static fun nativeAbiParamId(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ pnode: u32) -> u32 {
        let rawTy: LlvmTy = LlvmObjOps.parameterLLVMType(src, tokens, ast, pnode)
        LlvmTy.isSpan(rawTy) ? LlvmTy.pointerType().id : rawTy.id
    }

    private static fun packExternFunction(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        functionNode: u32, pOffset: usize, pCount: usize, returnType: LlvmTy,
        _ ir: Span<u64>, _ cpool: Span<u32>, binaryOutput: inout Span<u64>, cur: inout Span<u32>
    ) {
        if (AstArena.nodeAux(ast, functionNode) & 2) == 0 {
            return
        }
        var packedLo: u64 = 0
        var packedHi: u64 = 0
        for i in 0..pCount {
            if pOffset +% i < extra.count && i < 16 {
                let pid: u32 = LlvmBinEmit.nativeAbiParamId(src, tokens, ast, extra[pOffset +% i])
                if i < 8 {
                    packedLo = packedLo | (((pid & 0xFF) as u64) << ((i *% 8) as u64))
                }
                else {
                    packedHi = packedHi | (((pid & 0xFF) as u64) << (((i -% 8) *% 8) as u64))
                }
            }
        }
        let w0e: u64 = LlvmBinEmit.packHeader(flags: 4, returnIdentifier: returnType.id, pCount: pCount, testIdentifier: 0)
        let w1e: u64 = (0xFFFF_FFFF as u64) | ((AstArena.nodeToken(ast, functionNode) as u64) << 32)
        LlvmBinEmit.writeRecord(w0e, w1e, 0, packedLo, packedHi, ir, cpool, inout binaryOutput, inout cur)
    }

    private static fun emitFunNameToken(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, symCount: u32, ownerToken: u32, functionNode: u32, pOffset: usize, pCount: usize
    ) -> u32 {
        let fAux: u32 = AstArena.nodeAux(ast, functionNode)
        let opCode: u32 = (fAux >> 5) & 7
        if opCode != 0 {
            return 0xFFFF_FF90 +% opCode
        }
        if (fAux & 16) != 0 && pCount < 16 {
            let lblTok: u32 = (pCount > 0 && pOffset < extra.count) ? AstArena.nodeB(ast, extra[pOffset]) : 0xFFFF_FFFF
            return SemaTable.initSynthToken(src, tokens, pCount: pCount as u32, firstLabelTok: lblTok)
        }
        let ovTag: u32 = SemaTable.methodOverloadTagForDecl(src, tokens, ast, extra, syms, symCount: symCount, ownerToken: ownerToken, functionNode: functionNode, pOffset: pOffset, pCount: pCount)
        if ovTag != 0 {
            return (AstArena.nodeToken(ast, functionNode) & 0xFFFFF) | (ovTag << 20)
        }
        AstArena.nodeToken(ast, functionNode)
    }

    private static fun packFnFlags(_ ast: Span<u32>, functionNode: u32, ownerToken: u32) -> u32 {
        (ownerToken != 0xFFFF_FFFF ? 1 : 0) | ((AstArena.nodeAux(ast, functionNode) & 128) != 0 ? 8 : 0)
    }

    private static fun checkConstDecl(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, ownerToken: u32, functionNode: u32, bst: inout Span<u32>
    ) {
        if !ConstCheck.isValidConstant(src, tokens, ast, extra, syms, symCount: bst[25], moduleRoot: bst[23], ownerToken: ownerToken, functionNode: functionNode) && bst.count >= 32 {
            bst[31] = bst[31] +% 1
        }
    }

    private static fun checkTargetReserved(_ src: Span<u8>, _ tokens: Span<u64>, tok: u32, bst: inout Span<u32>) {
        if (tok as usize) < tokens.count && TargetFactsEval.isTargetWord(src, tokens[tok as usize]) && bst.count >= 32 {
            bst[31] = bst[31] +% 1
        }
    }

    private static fun bindOnePackedParam(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>,
        pn: u32, idx: usize, ownerToken: u32, packed: inout Span<u64>, lvars: inout Span<u64>, ir: inout Span<u64>, bst: inout Span<u32>
    ) {
        LlvmBinEmit.checkTargetReserved(src, tokens, tok: AstArena.nodeToken(ast, pn), inout bst)
        let pty: LlvmTy = LlvmObjOps.parameterLLVMTypeWithSyms(src, tokens, ast, syms, symbolCount: bst[25], ownerToken: ownerToken, pn)
        if idx < 8 {
            packed[0] = packed[0] | (((pty.id & 0xFF) as u64) << ((idx *% 8) as u64))
        }
        else if idx < 16 {
            packed[1] = packed[1] | (((pty.id & 0xFF) as u64) << (((idx -% 8) *% 8) as u64))
        }
        LlvmObjOps.bindFunctionParam(src, tokens, ast, syms, pn: pn, paramIdx: idx as u32, pty: pty, ownerToken: ownerToken, inout lvars, inout ir, inout bst)
    }

    private static fun setThrowsType(_ ast: Span<u32>, _ extra: Span<u32>, metadataOffset: usize, bst: inout Span<u32>) {
        if bst.count < 82 {
            return
        }
        let throwsN: u32 = metadataOffset +% 4 < extra.count ? extra[metadataOffset +% 4] : 0
        bst[80] = throwsN != 0 ? AstArena.nodeToken(ast, throwsN) : 0xFFFF_FFFF
    }

    private static fun packOneFunction(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, functionNode: u32,
        ir: inout Span<u64>, bst: inout Span<u32>, lvars: inout Span<u64>, cpool: inout Span<u32>,
        binaryOutput: inout Span<u64>, cur: inout Span<u32>
    ) {
        let body: u32 = AstArena.nodeB(ast, functionNode)
        let metadataOffset: usize = AstArena.nodeA(ast, functionNode) as usize
        if metadataOffset +% 2 >= extra.count {
            return
        }
        let pOffset: usize = extra[metadataOffset] as usize
        let pCount: usize = extra[metadataOffset +% 1] as usize
        let returnType: LlvmTy = (AstArena.nodeAux(ast, functionNode) & 16) != 0 ? LlvmTy.userObject() : LlvmTy.fromSema(SemaTable.resolveTypeWithSyms(src, tokens, ast, syms, symbolCount: bst[25], extra[metadataOffset +% 2]))
        if body == 0 {
            LlvmBinEmit.packExternFunction(src, tokens, ast, extra, functionNode: functionNode, pOffset: pOffset, pCount: pCount, returnType: returnType, ir, cpool, inout binaryOutput, inout cur)
            return
        }
        let ownerToken: u32 = bst.count >= 29 ? bst[28] : 0xFFFF_FFFF
        LlvmBuilder.initialize(inout bst)
        bst[24] = returnType.id
        bst[26] = cur.count >= 10 ? cur[9] : 0
        LlvmBinEmit.setThrowsType(ast, extra, metadataOffset: metadataOffset, inout bst)
        LlvmBinEmit.checkConstDecl(src, tokens, ast, extra, syms, ownerToken: ownerToken, functionNode: functionNode, inout bst)
        var packed: Span<u64> = Span<u64>(stack: 2)
        LlvmBinEmit.checkTargetReserved(src, tokens, tok: AstArena.nodeToken(ast, functionNode), inout bst)
        for i in 0..pCount {
            if pOffset +% i < extra.count {
                LlvmBinEmit.bindOnePackedParam(src, tokens, ast, syms, pn: extra[pOffset +% i], idx: i, ownerToken: ownerToken, inout packed, inout lvars, inout ir, inout bst)
            }
        }
        let packedLo: u64 = packed[0]
        let packedHi: u64 = packed[1]
        let isInit: bool = (AstArena.nodeAux(ast, functionNode) & 16) != 0
        let initSelf: LlvmVal = isInit ? LlvmObjOps.bindInitSelf(inout ir, inout bst, ownerToken: ownerToken, inout lvars) : LlvmVal(reg: 0, ty: LlvmTy.voidType())
        let savedRet: u32 = bst[21]
        let retTok: u32 = (AstArena.nodeAux(ast, functionNode) & 16) == 0 && extra[metadataOffset +% 2] != 0
        ? AstArena.nodeToken(ast, extra[metadataOffset +% 2])
        : 0xFFFF_FFFF
        bst[21] = retTok
        LlvmAstLower.lowerBlock(src, tokens, ast, extra, syms, inout lvars, body, tailReturn: !LlvmTy.isEquals(returnType, LlvmTy.voidType()), inout ir, inout bst, inout cpool)
        bst[21] = savedRet
        LlvmObjOps.emitInitOrDefaultReturn(inout ir, inout bst, isInit: isInit, initSelf: initSelf, expected: returnType)
        LlvmBinEmit.flushMeta(bst, inout cur)

        let emitNameTok: u32 = LlvmBinEmit.emitFunNameToken(src, tokens, ast, extra, syms, symCount: bst[25], ownerToken: ownerToken, functionNode: functionNode, pOffset: pOffset, pCount: pCount)
        let w0: u64 = LlvmBinEmit.packHeader(flags: LlvmBinEmit.packFnFlags(ast, functionNode: functionNode, ownerToken: ownerToken), returnIdentifier: returnType.id, pCount: pCount, testIdentifier: 0)
        let w1: u64 = (ownerToken as u64) | ((emitNameTok as u64) << 32)
        let w2: u64 = (bst[0] as u64) | ((bst[6] as u64) << 32)
        LlvmBinEmit.writeRecord(w0, w1, w2, packedLo, packedHi, ir, cpool, inout binaryOutput, inout cur)
    }

    private static fun isFloatExprNode(_ ast: Span<u32>, _ node: u32) -> bool {
        let k: u32 = AstArena.nodeKind(ast, node)
        if k == AstKind.intLiteral() && AstArena.nodeAux(ast, node) == 1 {
            return true
        }
        k == AstKind.unary() && AstArena.nodeAux(ast, node) == 53 && AstArena.nodeKind(ast, AstArena.nodeA(ast, node)) == AstKind.intLiteral() && AstArena.nodeAux(ast, AstArena.nodeA(ast, node)) == 1
    }

    private static fun paramArraySpanType(_ ast: Span<u32>, _ extra: Span<u32>, iterN: u32, bst: inout Span<u32>) -> LlvmTy {
        if AstArena.nodeKind(ast, iterN) != AstKind.structLiteral() {
            return LlvmTy.spanU64()
        }
        let cnt: usize = AstArena.nodeAux(ast, iterN) as usize
        let off: usize = AstArena.nodeA(ast, iterN) as usize
        if cnt == 0 {
            if bst.count >= 32 {
                bst[31] = bst[31] +% 1
            }
            return LlvmTy.spanU64()
        }
        if off < extra.count && LlvmBinEmit.isFloatExprNode(ast, extra[off]) {
            return LlvmTy.spanF64()
        }
        LlvmTy.spanU64()
    }

    private static fun lowerParamTest(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, lvars: inout Span<u64>, fnode: u32, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) {
        let iterN: u32 = AstArena.nodeA(ast, fnode)
        let spTy: LlvmTy = LlvmBinEmit.paramArraySpanType(ast, extra, iterN: iterN, inout bst)
        let sp: LlvmVal = LlvmExprLower.lowerTypedInitialize(src, tokens, ast, extra, syms, lvars, initializeN: iterN, ty: spTy, inout ir, inout bst, inout cpool)
        let highV: LlvmVal = LlvmBuilder.spanLength(inout ir, inout bst, sp)
        let islot: LlvmVal = LlvmBuilder.alloca(inout ir, inout bst, LlvmTy.i64())
        LlvmBuilder.store(inout ir, inout bst, LlvmBuilder.iconst(inout ir, inout bst, LlvmTy.i64(), 0), into: islot, ty: LlvmTy.i64())
        let lc: u32 = LlvmBuilder.nextLabel(inout bst)
        let lb: u32 = LlvmBuilder.nextLabel(inout bst)
        let ls: u32 = LlvmBuilder.nextLabel(inout bst)
        let lf: u32 = LlvmBuilder.nextLabel(inout bst)
        let le: u32 = LlvmBuilder.nextLabel(inout bst)
        LlvmBuilder.br(inout ir, inout bst, to: lc)
        LlvmBuilder.label(inout ir, inout bst, lc)
        let iv: LlvmVal = LlvmBuilder.load(inout ir, inout bst, islot, LlvmTy.i64())
        LlvmBuilder.conditionBranch(inout ir, inout bst, LlvmBuilder.icmp(inout ir, inout bst, LlvmOp.icmpUlt(), iv, highV), thenL: lb, elseL: le)
        LlvmBuilder.label(inout ir, inout bst, lb)
        LlvmExprLower.lvarBindSSA(src, tokens, AstArena.nodeToken(ast, fnode), LlvmBuilder.loadSpan(inout ir, inout bst, sp, iv), inout lvars, inout bst)
        let blk: u32 = AstArena.nodeB(ast, fnode)
        let off: usize = AstArena.nodeA(ast, blk) as usize
        let cnt: usize = AstArena.nodeB(ast, blk) as usize
        for i in 0..cnt {
            if off +% i >= extra.count {
                break
            }
            let sn: u32 = extra[off +% i]
            if i +% 1 == cnt && AstArena.nodeKind(ast, sn) == AstKind.expressionStatement() {
                let cv: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, AstArena.nodeA(ast, sn), inout ir, inout bst, inout cpool)
                let failed: LlvmVal = LlvmBuilder.load(inout ir, inout bst, LlvmVal(reg: bst[75], ty: LlvmTy.pointerType()), LlvmTy.i1())
                var okV: LlvmVal = LlvmBuilder.icmp(inout ir, inout bst, LlvmOp.icmpEquals(), failed, LlvmBuilder.iconst(inout ir, inout bst, LlvmTy.i1(), 0))
                if cv.ty.id != 0 {
                    okV = LlvmBuilder.binop(inout ir, inout bst, LlvmOp.bitAnd(), LlvmBuilder.coerce(inout ir, inout bst, cv, to: LlvmTy.i1()), okV)
                }
                LlvmBuilder.conditionBranch(inout ir, inout bst, okV, thenL: ls, elseL: lf)
            } else {
                LlvmAstLower.lowerStatement(src, tokens, ast, extra, syms, inout lvars, sn, tailReturn: false, inout ir, inout bst, inout cpool)
            }
        }
        LlvmBuilder.br(inout ir, inout bst, to: ls)
        LlvmBuilder.label(inout ir, inout bst, lf)
        LlvmBuilder.ret(inout ir, inout bst, LlvmBuilder.iconst(inout ir, inout bst, LlvmTy.i1(), 0), expected: LlvmTy.i1())
        LlvmBuilder.label(inout ir, inout bst, ls)
        LlvmBuilder.store(inout ir, inout bst, LlvmBuilder.binop(inout ir, inout bst, LlvmOp.add(), LlvmBuilder.load(inout ir, inout bst, islot, LlvmTy.i64()), LlvmBuilder.iconst(inout ir, inout bst, LlvmTy.i64(), 1)), into: islot, ty: LlvmTy.i64())
        LlvmBuilder.br(inout ir, inout bst, to: lc)
        LlvmBuilder.label(inout ir, inout bst, le)
        LlvmBuilder.ret(inout ir, inout bst, LlvmBuilder.iconst(inout ir, inout bst, LlvmTy.i1(), 1), expected: LlvmTy.i1())
    }

    private static fun packTestFunction(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, testNode: u32,
        ir: inout Span<u64>, bst: inout Span<u32>, lvars: inout Span<u64>, cpool: inout Span<u32>,
        binaryOutput: inout Span<u64>, cur: inout Span<u32>
    ) {
        if cur.count < 4 {
            return
        }
        let tid: u32 = cur[3]
        cur[3] = tid +% 1
        LlvmBuilder.initialize(inout bst)
        bst[24] = LlvmTy.i1().id
        bst[26] = cur.count >= 10 ? cur[9] : 0
        LlvmAstLower.initTestFailSlot(inout ir, inout bst)
        if AstArena.nodeAux(ast, testNode) == 1 {
            LlvmBinEmit.lowerParamTest(src, tokens, ast, extra, syms, inout lvars, fnode: AstArena.nodeA(ast, testNode), inout ir, inout bst, inout cpool)
        } else {
            LlvmAstLower.lowerBlock(src, tokens, ast, extra, syms, inout lvars, AstArena.nodeB(ast, testNode), tailReturn: true, inout ir, inout bst, inout cpool)
        }
        if bst[3] == 0 {
            LlvmAstLower.emitTestReturn(LlvmVal(reg: 0, ty: LlvmTy.voidType()), isVoidVal: true, expected: LlvmTy.i1(), inout ir, inout bst)
        }
        LlvmBinEmit.flushMeta(bst, inout cur)
        let w0: u64 = LlvmBinEmit.packHeader(flags: 2, returnIdentifier: LlvmTy.i1().id, pCount: 0, testIdentifier: tid)
        let w1: u64 = 0xFFFF_FFFF_FFFF_FFFF
        let w2: u64 = (bst[0] as u64) | ((bst[6] as u64) << 32)
        LlvmBinEmit.writeRecord(w0, w1, w2, 0, 0, ir, cpool, inout binaryOutput, inout cur)
    }

    private static fun validateStructDecl(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>, stateNode: u32, _ bst: Span<u32>, cur: inout Span<u32>) {
        let stTok: u32 = AstArena.nodeToken(ast, stateNode)
        if (stTok as usize) < tokens.count && TargetFactsEval.isTargetWord(src, tokens[stTok as usize]) && cur.count >= 9 {
            cur[8] = cur[8] +% 1
        }
        if AstArena.nodeKind(ast, stateNode) == AstKind.structDeclaration() {
            let ss: u32 = SemaTable.lookup(syms, symbolCount: bst[25], SemaTable.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: stTok))
            if ss != 0xFFFF_FFFF && SemaTable.symbolStructHasCycle(syms, ss) && cur.count >= 9 {
                cur[8] = cur[8] +% 1
            }
        }
    }

    private static fun packStructFunctions(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, stateNode: u32,
        ir: inout Span<u64>, bst: inout Span<u32>, lvars: inout Span<u64>, cpool: inout Span<u32>,
        binaryOutput: inout Span<u64>, cur: inout Span<u32>
    ) {
        if bst.count >= 29 {
            bst[28] = AstArena.nodeToken(ast, stateNode)
        }
        LlvmBinEmit.validateStructDecl(src, tokens, ast, syms, stateNode: stateNode, bst, inout cur)
        let mOffset: usize = AstArena.nodeA(ast, stateNode) as usize
        let mCount: usize = AstArena.nodeB(ast, stateNode) as usize
        for j in 0..mCount {
            if mOffset +% j < extra.count && AstArena.nodeKind(ast, extra[mOffset +% j]) == AstKind.funDeclaration() {
                LlvmBinEmit.packOneFunction(src, tokens, ast, extra, syms, functionNode: extra[mOffset +% j], inout ir, inout bst, inout lvars, inout cpool, inout binaryOutput, inout cur)
            }
        }
    }

    /// Lowers & packs an entire parsed module into zero-text binary `bin_out: Span<u64>`.
    pub static fun emitModuleBinary(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, symbolCount: u32, moduleRoot: u32, binaryOutput: inout Span<u64>, cur: inout Span<u32>
    ) -> usize {
        var ir: Span<u64> = Span<u64>(stack: 4096)
        var bst: Span<u32> = Span<u32>(stack: 84)
        var lvars: Span<u64> = Span<u64>(stack: 256)
        var cpool: Span<u32> = Span<u32>(stack: 1024)
        bst[25] = symbolCount
        bst[23] = moduleRoot
        if cur.count >= 11 {
            bst[79] = cur[10]
        }
        if cur.count >= 12 {
            bst[78] = cur[11]
        }
        let dOffset: usize = AstArena.nodeA(ast, moduleRoot) as usize
        let dCount: usize = AstArena.nodeB(ast, moduleRoot) as usize
        for i in 0..dCount {
            if dOffset +% i >= extra.count {
                break
            }
            let d: u32 = extra[dOffset +% i]
            let dk: u32 = AstArena.nodeKind(ast, d)
            if dk == AstKind.funDeclaration() {
                bst[28] = 0xFFFF_FFFF
                LlvmBinEmit.packOneFunction(src, tokens, ast, extra, syms, functionNode: d, inout ir, inout bst, inout lvars, inout cpool, inout binaryOutput, inout cur)
            } else if dk == AstKind.structDeclaration() || dk == AstKind.enumDeclaration() {
                LlvmBinEmit.packStructFunctions(src, tokens, ast, extra, syms, stateNode: d, inout ir, inout bst, inout lvars, inout cpool, inout binaryOutput, inout cur)
            } else if dk == AstKind.testDeclaration() && cur.count >= 8 && cur[7] != 0 {
                LlvmBinEmit.packTestFunction(src, tokens, ast, extra, syms, testNode: d, inout ir, inout bst, inout lvars, inout cpool, inout binaryOutput, inout cur)
            }
        }
        cur.count > 0 ? (cur[0] as usize) : 0
    }
}
