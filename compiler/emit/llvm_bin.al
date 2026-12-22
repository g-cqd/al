/// Zero-Text Binary Strongly-Typed LLVM IR Module Packer (`LlvmBinEmit`, SH16).
proven mod compiler.emit.llvm_bin

use compiler.ast.arena
use compiler.ast.parse_stmt
use compiler.emit.llvm_ast
use compiler.emit.llvm_ast_helpers
use compiler.emit.llvm_async
use compiler.emit.llvm_builder
use compiler.emit.llvm_expr_init
use compiler.emit.llvm_ir_ty
use compiler.emit.llvm_lower_expr
use compiler.emit.llvm_obj
use compiler.emit.llvm_proto
use compiler.emit.llvm_spec_guard
use compiler.emit.llvm_sync
use compiler.sema.symbols
use compiler.sema.symbols_proto
use compiler.verify.const_check
use compiler.verify.target_facts

/// Pure-`al` zero-text binary typed-IR module emitter.
pub struct LlvmBinEmit {
    private static fun writeRecord(_ w0: u64, _ w1: u64, _ w2: u64, _ w3: u64, _ w4: u64, _ ir: Span<u64>, _ cpool: Span<u32>, binaryOutput: inout Span<u64>, cur: inout Span<u32>) {
        if cur.count == 0 { return }
        let instructionCount = (w2 & 0xFFFF_FFFF) as usize
        let cpoolCount = ((w2 >> 32) & 0xFFFF_FFFF) as usize
        let cpWords2: usize = (cpoolCount +% 1) / 2
        var p = cur[0] as usize
        if p +% 5 +% (instructionCount *% 2) +% cpWords2 > binaryOutput.count { return }
        binaryOutput[p] = w0
        binaryOutput[p +% 1] = w1
        binaryOutput[p +% 2] = w2
        binaryOutput[p +% 3] = w3
        binaryOutput[p +% 4] = w4
        p = p +% 5
        let irWords: usize = instructionCount *% 2
        for i in 0..irWords { binaryOutput[p +% i] = ir[i] }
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
        LlvmBinEmit.writeRecord(w0e, w1e, 0, packedLo, packedHi, ir, cpool, &binaryOutput, &cur)
    }

    private static fun emitFunNameToken(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, symCount: u32, ownerToken: u32, functionNode: u32, pOffset: usize, pCount: usize, specTag: u32
    ) -> u32 {
        if specTag != 0 { return (AstArena.nodeToken(ast, functionNode) & 0xFFFFF) | (specTag << 20) }
        let fAux: u32 = AstArena.nodeAux(ast, functionNode)
        let opCode: u32 = (fAux >> 5) & 7
        if opCode != 0 {
            if opCode == 7 { return pCount == 3 ? 0xFFFF_FF9D : 0xFFFF_FF9C }
            return 0xFFFF_FF90 +% opCode
        }
        if (fAux & 16) != 0 && pCount < 16 {
            let lblTok: u32 = (pCount > 0 && pOffset < extra.count) ? AstArena.nodeB(ast, extra[pOffset]) : 0xFFFF_FFFF
            return SemaTable.initSynthToken(src, tokens, pCount: pCount as u32, firstLabelTok: lblTok)
        }
        let ovTag: u32 = SemaTable.methodOverloadTagForDecl(src, tokens, ast, extra, syms, symCount: symCount, ownerToken: ownerToken, functionNode: functionNode, pOffset: pOffset, pCount: pCount)
        ovTag != 0 ? ((AstArena.nodeToken(ast, functionNode) & 0xFFFFF) | (ovTag << 20)) : AstArena.nodeToken(ast, functionNode)
    }

    private static fun packFnFlags(_ ast: Span<u32>, _ extra: Span<u32>, functionNode: u32, ownerToken: u32, pOffset: usize, pCount: usize) -> u32 {
        let faux: u32 = AstArena.nodeAux(ast, functionNode)
        let isDiv: bool = (faux & Wire.funDivFlag()) != 0 || LlvmProto.hasUnboundedForCond(ast, extra, blockN: AstArena.nodeB(ast, functionNode), depth: 0)
        let isRoSelf: bool = ownerToken != 0xFFFF_FFFF && pCount > 0 && pOffset < extra.count && (AstArena.nodeAux(ast, extra[pOffset]) & 3) == 2 && (AstArena.nodeAux(ast, extra[pOffset]) & Wire.paramOwnedFlag()) == 0
        (ownerToken != 0xFFFF_FFFF ? 1 : 0) | (isDiv ? 8 : 0) | ((faux & 8) != 0 ? 128 : 0) | (isRoSelf ? 512 : 0)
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
        LlvmBinEmit.checkTargetReserved(src, tokens, tok: AstArena.nodeToken(ast, pn), &bst)
        let pty: LlvmTy = LlvmObjOps.parameterLLVMTypeWithSyms(src, tokens, ast, syms, symbolCount: bst[25], ownerToken: ownerToken, pn)
        if idx < 8 {
            packed[0] = packed[0] | (((pty.id & 0xFF) as u64) << ((idx *% 8) as u64))
        }
        else if idx < 16 {
            packed[1] = packed[1] | (((pty.id & 0xFF) as u64) << (((idx -% 8) *% 8) as u64))
        }
        LlvmObjOps.bindFunctionParam(src, tokens, ast, syms, pn: pn, paramIdx: idx as u32, pty: pty, ownerToken: ownerToken, &lvars, &ir, &bst)
    }

    private static fun setThrowsType(_ ast: Span<u32>, _ extra: Span<u32>, metadataOffset: usize, bst: inout Span<u32>) {
        if bst.count < 82 {
            return
        }
        let throwsN: u32 = metadataOffset +% 4 < extra.count ? extra[metadataOffset +% 4] : 0
        bst[80] = throwsN != 0 ? AstArena.nodeToken(ast, throwsN) : 0xFFFF_FFFF
    }

    private static fun needsOpaqueSpecs(_ ast: Span<u32>, _ extra: Span<u32>, _ bst: Span<u32>, pOffset: usize, pCount: usize) -> bool {
        (bst.count < 255 || bst[252] == 0) && SemaProto.findOpaqueParamIndex(ast, extra, pOffset: pOffset, pCount: pCount) != 0xFFFF_FFFF
    }

    private static fun packOpaqueSpecs(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>,
        functionNode: u32, ir: inout Span<u64>, bst: inout Span<u32>, lvars: inout Span<u64>, cpool: inout Span<u32>,
        binaryOutput: inout Span<u64>, cur: inout Span<u32>
    ) {
        let metaOff = AstArena.nodeA(ast, functionNode) as usize
        let pOff = extra[metaOff] as usize
        let opqIdx: u32 = SemaProto.findOpaqueParamIndex(ast, extra, pOffset: pOff, pCount: extra[metaOff +% 1] as usize)
        if bst.count < 255 || opqIdx == 0xFFFF_FFFF || pOff +% (opqIdx as usize) >= extra.count { return }
        let pTok: u32 = AstArena.nodeToken(ast, AstArena.nodeA(ast, extra[pOff +% (opqIdx as usize)]))
        var confs = Span<u32>(stack: 16)
        let cnt: usize = SemaProto.collectConformers(src, tokens, ast, extra, moduleRoot: bst[23], protoToken: pTok, &confs)
        for ci in 0..cnt {
            bst[252] = opqIdx | 0x10000
            bst[253] = confs[ci]
            bst[254] = SemaProto.opaqueSpecTag(SemaTable.ownerPrefixHash(src, tokens, ownerToken: confs[ci]))
            LlvmBinEmit.packOneFunction(src, tokens, ast, extra, syms, functionNode: functionNode, &ir, &bst, &lvars, &cpool, &binaryOutput, &cur)
        }
        bst[252] = 0
        bst[253] = 0
        bst[254] = 0
    }

    private static fun packOneClosureThunk(_ src: Span<u8>, _ tokens: Span<u64>, _ syms: Span<u64>, _ parentLvars: Span<u64>, _ meta: Span<u32>, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>, binaryOutput: inout Span<u64>, cur: inout Span<u32>) {
        var wLvars = Span<u64>(stack: 256)
        LlvmBuilder.initialize(&bst)
        bst[26] = cur.count >= 10 ? cur[9] : 0
        let parseStart: u32 = LlvmSync.prepareClosureThunkPrologue(src, tokens, parentLvars, meta, &wLvars, &ir, &bst, &cpool)
        var cAst = Span<u32>(stack: 4096)
        var cExt = Span<u32>(stack: 2048)
        var cSt = Span<u32>(stack: 8)
        AstArena.initializeState(&cSt)
        cSt[0] = parseStart
        let blkN: u32 = AstStmtParser.parseBlock(src, tokens, &cAst, &cExt, &cSt)
        LlvmAstLower.lowerBlock(src, tokens, cAst, cExt, syms, &wLvars, blkN, tailReturn: meta[2] == LlvmSync.withLockTag(), &ir, &bst, &cpool)
        var sig = Span<u64>(stack: 3)
        LlvmSync.finishClosureThunkEpilogue(tag: meta[2], &ir, &bst, &cpool, &sig)
        LlvmBinEmit.flushMeta(bst, &cur)
        let w0: u64 = LlvmBinEmit.packHeader(flags: 17, returnIdentifier: sig[0] as u32, pCount: sig[1] as usize, testIdentifier: meta[0])
        LlvmBinEmit.writeRecord(w0, 0xFFFF_FFFF_FFFF_FFFF, (bst[0] as u64) | ((bst[6] as u64) << 32), sig[2], 0, ir, cpool, &binaryOutput, &cur)
        LlvmBinEmit.packPendingAsyncThunks(src, tokens, cAst, cExt, syms, wLvars, &ir, &bst, &cpool, &binaryOutput, &cur)
    }

    private static fun packOneAsyncThunk(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, _ parentLvars: Span<u64>, _ qMeta: Span<u32>, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>, binaryOutput: inout Span<u64>, cur: inout Span<u32>) {
        let qb: usize = (qMeta[64] as usize) *% 4
        if (qMeta[qb +% 2] & 0xE000_0000) != 0 {
            LlvmBinEmit.packOneClosureThunk(src, tokens, syms, parentLvars, qMeta[qb..(qb +% 4)], &ir, &bst, &cpool, &binaryOutput, &cur)
            return
        }
        let retTy = LlvmTy.fromIdentifier(qMeta[qb +% 2])
        var wLvars = Span<u64>(stack: 256)
        LlvmBuilder.initialize(&bst)
        bst[24] = LlvmTy.pointerType().id
        bst[26] = cur.count >= 10 ? cur[9] : 0
        let ctxParam: LlvmVal = LlvmBuilder.parameterSSA(parameterIndex: 0, LlvmTy.pointerType())
        LlvmAsync.unpackCapturesIntoWorker(parentLvars, snapCount: qMeta[qb +% 3] as usize, ctxParam: ctxParam, &wLvars, &ir, &bst, &cpool)
        let resSlot: LlvmVal = LlvmBuilder.alloca(&ir, &bst, retTy)
        LlvmAstLower.lowerBlockIntoSlot(src, tokens, ast, extra, syms, &wLvars, blk: qMeta[qb +% 1], slot: resSlot, targetTy: retTy, &ir, &bst, &cpool)
        LlvmAsync.emitWorkerReturn(ctxParam: ctxParam, resultVal: LlvmBuilder.load(&ir, &bst, resSlot, retTy), &ir, &bst, &cpool)
        LlvmBinEmit.flushMeta(bst, &cur)
        let w0: u64 = LlvmBinEmit.packHeader(flags: 17, returnIdentifier: LlvmTy.pointerType().id, pCount: 1, testIdentifier: qMeta[qb])
        LlvmBinEmit.writeRecord(w0, 0xFFFF_FFFF_FFFF_FFFF, (bst[0] as u64) | ((bst[6] as u64) << 32), LlvmTy.pointerType().id as u64, 0, ir, cpool, &binaryOutput, &cur)
    }

    private static fun packPendingAsyncThunks(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, _ parentLvars: Span<u64>, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>, binaryOutput: inout Span<u64>, cur: inout Span<u32>) {
        let qCnt = (bst.count >= 256 ? bst[184] : 0) as usize
        if qCnt == 0 { return }
        var qMeta = Span<u32>(stack: 66)
        let lim: usize = qCnt <= 16 ? qCnt : 16
        for q in 0..lim {
            let cb: usize = 188 +% (q *% 4)
            qMeta[q *% 4] = bst[cb]
            qMeta[q *% 4 +% 1] = bst[cb +% 1]
            qMeta[q *% 4 +% 2] = bst[cb +% 2]
            qMeta[q *% 4 +% 3] = bst[cb +% 3]
        }
        for q in 0..lim {
            qMeta[64] = q as u32
            LlvmBinEmit.packOneAsyncThunk(src, tokens, ast, extra, syms, parentLvars, qMeta, &ir, &bst, &cpool, &binaryOutput, &cur)
        }
    }

    private static fun activeSpecTag(_ bst: Span<u32>) -> u32 {
        bst.count >= 255 ? bst[254] : 0
    }

    private static fun packOneFunction(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, functionNode: u32, ir: inout Span<u64>, bst: inout Span<u32>, lvars: inout Span<u64>, cpool: inout Span<u32>, binaryOutput: inout Span<u64>, cur: inout Span<u32>) {
        let body: u32 = AstArena.nodeB(ast, functionNode)
        let metadataOffset = AstArena.nodeA(ast, functionNode) as usize
        if metadataOffset +% 2 >= extra.count { return }
        let pOffset = extra[metadataOffset] as usize
        let pCount = extra[metadataOffset +% 1] as usize
        let ownerToken: u32 = bst.count >= 29 ? bst[28] : 0xFFFF_FFFF
        let returnType: LlvmTy = (AstArena.nodeAux(ast, functionNode) & 16) != 0 ? LlvmTy.userObject() : LlvmProto.resolveTypeOrSelf(src, tokens, ast, syms, symCount: bst[25], ownerToken: ownerToken, typeNode: extra[metadataOffset +% 2])
        if body == 0 {
            LlvmBinEmit.packExternFunction(src, tokens, ast, extra, functionNode: functionNode, pOffset: pOffset, pCount: pCount, returnType: returnType, ir, cpool, &binaryOutput, &cur)
            return
        }
        if LlvmBinEmit.needsOpaqueSpecs(ast, extra, bst, pOffset: pOffset, pCount: pCount) {
            LlvmBinEmit.packOpaqueSpecs(src, tokens, ast, extra, syms, functionNode: functionNode, &ir, &bst, &lvars, &cpool, &binaryOutput, &cur)
            return
        }
        LlvmBuilder.initialize(&bst)
        bst[24] = returnType.id
        bst[26] = cur.count >= 10 ? cur[9] : 0
        LlvmBinEmit.setThrowsType(ast, extra, metadataOffset: metadataOffset, &bst)
        LlvmBinEmit.checkConstDecl(src, tokens, ast, extra, syms, ownerToken: ownerToken, functionNode: functionNode, &bst)
        var packed = Span<u64>(stack: 2)
        LlvmBinEmit.checkTargetReserved(src, tokens, tok: AstArena.nodeToken(ast, functionNode), &bst)
        for i in 0..pCount {
            if pOffset +% i < extra.count { LlvmBinEmit.bindOnePackedParam(src, tokens, ast, syms, pn: extra[pOffset +% i], idx: i, ownerToken: ownerToken, &packed, &lvars, &ir, &bst) }
        }
        let isInit: bool = (AstArena.nodeAux(ast, functionNode) & 16) != 0
        let initSelf: LlvmVal = isInit ? LlvmObjOps.bindInitSelf(src, tokens, syms, &ir, &bst, ownerToken: ownerToken, &lvars) : LlvmVal(reg: 0, ty: LlvmTy.voidType())
        LlvmAstHelpers.emitCtPrologue(ast, functionNode: functionNode, &ir, &bst, &cpool)
        LlvmSpecGuard.emitRequiresGuards(src, tokens, ast, extra, syms, lvars, functionNode: functionNode, metadataOffset: metadataOffset, &ir, &bst, &cpool)
        let savedRet: u32 = bst[21]
        bst[21] = (!isInit && extra[metadataOffset +% 2] != 0) ? AstArena.nodeToken(ast, extra[metadataOffset +% 2]) : 0xFFFF_FFFF
        LlvmAstLower.lowerBlock(src, tokens, ast, extra, syms, &lvars, body, tailReturn: !LlvmTy.isEquals(returnType, LlvmTy.voidType()), &ir, &bst, &cpool)
        bst[21] = savedRet
        LlvmAstHelpers.emitCtEpilogueIfOpen(&ir, &bst, &cpool)
        LlvmObjOps.emitInitOrDefaultReturn(&ir, &bst, isInit: isInit, initSelf: initSelf, expected: returnType)
        LlvmBinEmit.flushMeta(bst, &cur)
        let emitNameTok: u32 = LlvmBinEmit.emitFunNameToken(src, tokens, ast, extra, syms, symCount: bst[25], ownerToken: ownerToken, functionNode: functionNode, pOffset: pOffset, pCount: pCount, specTag: LlvmBinEmit.activeSpecTag(bst))
        let w0: u64 = LlvmBinEmit.packHeader(flags: LlvmBinEmit.packFnFlags(ast, extra, functionNode: functionNode, ownerToken: ownerToken, pOffset: pOffset, pCount: pCount), returnIdentifier: returnType.id, pCount: pCount, testIdentifier: 0)
        let emitOwnerTok: u32 = LlvmProto.packedOwnerToken(ownerToken: ownerToken, bst)
        LlvmBinEmit.writeRecord(w0, (emitOwnerTok as u64) | ((emitNameTok as u64) << 32), (bst[0] as u64) | ((bst[6] as u64) << 32), packed[0], packed[1], ir, cpool, &binaryOutput, &cur)
        LlvmBinEmit.packPendingAsyncThunks(src, tokens, ast, extra, syms, lvars, &ir, &bst, &cpool, &binaryOutput, &cur)
    }

    private static fun lowerParamTest(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, lvars: inout Span<u64>, fnode: u32, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) {
        let iterN: u32 = AstArena.nodeA(ast, fnode)
        let spTy: LlvmTy = LlvmProto.paramArraySpanType(ast, extra, iterN: iterN, &bst)
        let sp: LlvmVal = LlvmExprInit.lowerTypedInitialize(src, tokens, ast, extra, syms, lvars, initializeN: iterN, ty: spTy, &ir, &bst, &cpool)
        let highV: LlvmVal = LlvmBuilder.spanLength(&ir, &bst, sp)
        let islot: LlvmVal = LlvmBuilder.alloca(&ir, &bst, LlvmTy.i64())
        LlvmBuilder.store(&ir, &bst, LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64(), 0), into: islot, ty: LlvmTy.i64())
        let lc: u32 = LlvmBuilder.nextLabel(&bst)
        let lb: u32 = LlvmBuilder.nextLabel(&bst)
        let ls: u32 = LlvmBuilder.nextLabel(&bst)
        let lf: u32 = LlvmBuilder.nextLabel(&bst)
        let le: u32 = LlvmBuilder.nextLabel(&bst)
        LlvmBuilder.br(&ir, &bst, to: lc)
        LlvmBuilder.label(&ir, &bst, lc)
        let iv: LlvmVal = LlvmBuilder.load(&ir, &bst, islot, LlvmTy.i64())
        LlvmBuilder.conditionBranch(&ir, &bst, LlvmBuilder.icmp(&ir, &bst, LlvmOp.icmpUlt(), iv, highV), thenL: lb, elseL: le)
        LlvmBuilder.label(&ir, &bst, lb)
        LlvmExprLower.lvarBindSSA(src, tokens, AstArena.nodeToken(ast, fnode), LlvmBuilder.loadSpan(&ir, &bst, sp, iv), &lvars, &bst)
        let blk: u32 = AstArena.nodeB(ast, fnode)
        let off = AstArena.nodeA(ast, blk) as usize
        let cnt = AstArena.nodeB(ast, blk) as usize
        for i in 0..cnt {
            if off +% i >= extra.count {
                break
            }
            let sn: u32 = extra[off +% i]
            if i +% 1 == cnt && AstArena.nodeKind(ast, sn) == AstKind.expressionStatement() {
                let cv: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, AstArena.nodeA(ast, sn), &ir, &bst, &cpool)
                let failed: LlvmVal = LlvmBuilder.load(&ir, &bst, LlvmVal(reg: bst[75], ty: LlvmTy.pointerType()), LlvmTy.i1())
                var okV: LlvmVal = LlvmBuilder.icmp(&ir, &bst, LlvmOp.icmpEquals(), failed, LlvmBuilder.iconst(&ir, &bst, LlvmTy.i1(), 0))
                if cv.ty.id != 0 {
                    okV = LlvmBuilder.binop(&ir, &bst, LlvmOp.bitAnd(), LlvmBuilder.coerce(&ir, &bst, cv, to: LlvmTy.i1()), okV)
                }
                LlvmBuilder.conditionBranch(&ir, &bst, okV, thenL: ls, elseL: lf)
            } else {
                LlvmAstLower.lowerStatement(src, tokens, ast, extra, syms, &lvars, sn, tailReturn: false, &ir, &bst, &cpool)
            }
        }
        LlvmBuilder.br(&ir, &bst, to: ls)
        LlvmBuilder.label(&ir, &bst, lf)
        LlvmBuilder.ret(&ir, &bst, LlvmBuilder.iconst(&ir, &bst, LlvmTy.i1(), 0), expected: LlvmTy.i1())
        LlvmBuilder.label(&ir, &bst, ls)
        LlvmBuilder.store(&ir, &bst, LlvmBuilder.binop(&ir, &bst, LlvmOp.add(), LlvmBuilder.load(&ir, &bst, islot, LlvmTy.i64()), LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64(), 1)), into: islot, ty: LlvmTy.i64())
        LlvmBuilder.br(&ir, &bst, to: lc)
        LlvmBuilder.label(&ir, &bst, le)
        LlvmBuilder.ret(&ir, &bst, LlvmBuilder.iconst(&ir, &bst, LlvmTy.i1(), 1), expected: LlvmTy.i1())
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
        LlvmBuilder.initialize(&bst)
        bst[24] = LlvmTy.i1().id
        bst[26] = cur.count >= 10 ? cur[9] : 0
        LlvmAstLower.initTestFailSlot(&ir, &bst)
        if AstArena.nodeAux(ast, testNode) == 1 {
            LlvmBinEmit.lowerParamTest(src, tokens, ast, extra, syms, &lvars, fnode: AstArena.nodeA(ast, testNode), &ir, &bst, &cpool)
        } else {
            LlvmAstLower.lowerBlock(src, tokens, ast, extra, syms, &lvars, AstArena.nodeB(ast, testNode), tailReturn: true, &ir, &bst, &cpool)
        }
        if bst[3] == 0 {
            LlvmAstLower.emitTestReturn(LlvmVal(reg: 0, ty: LlvmTy.voidType()), isVoidVal: true, expected: LlvmTy.i1(), &ir, &bst)
        }
        LlvmBinEmit.flushMeta(bst, &cur)
        let w0: u64 = LlvmBinEmit.packHeader(flags: 2, returnIdentifier: LlvmTy.i1().id, pCount: 0, testIdentifier: tid)
        let w1: u64 = 0xFFFF_FFFF_FFFF_FFFF
        let w2: u64 = (bst[0] as u64) | ((bst[6] as u64) << 32)
        LlvmBinEmit.writeRecord(w0, w1, w2, 0, 0, ir, cpool, &binaryOutput, &cur)
        LlvmBinEmit.packPendingAsyncThunks(src, tokens, ast, extra, syms, lvars, &ir, &bst, &cpool, &binaryOutput, &cur)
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

    private static fun packStructBodyOnce(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, stateNode: u32, ir: inout Span<u64>, bst: inout Span<u32>, lvars: inout Span<u64>, cpool: inout Span<u32>, binaryOutput: inout Span<u64>, cur: inout Span<u32>) {
        let mOffset = AstArena.nodeA(ast, stateNode) as usize
        let mCount = AstArena.nodeB(ast, stateNode) as usize
        for j in 0..mCount {
            if mOffset +% j < extra.count && AstArena.nodeKind(ast, extra[mOffset +% j]) == AstKind.funDeclaration() {
                LlvmBinEmit.packOneFunction(src, tokens, ast, extra, syms, functionNode: extra[mOffset +% j], &ir, &bst, &lvars, &cpool, &binaryOutput, &cur)
            }
        }
        var pDefs = Span<u32>(stack: 16)
        let pCnt: usize = LlvmProto.collectDefaultMethods(src, tokens, ast, extra, moduleRoot: bst[23], stateNode: stateNode, &pDefs)
        for pi in 0..pCnt { LlvmBinEmit.packOneFunction(src, tokens, ast, extra, syms, functionNode: pDefs[pi], &ir, &bst, &lvars, &cpool, &binaryOutput, &cur) }
    }

    private static fun packStructFunctions(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, stateNode: u32, ir: inout Span<u64>, bst: inout Span<u32>, lvars: inout Span<u64>, cpool: inout Span<u32>, binaryOutput: inout Span<u64>, cur: inout Span<u32>) {
        let stTok: u32 = AstArena.nodeToken(ast, stateNode)
        if (AstArena.nodeAux(ast, stateNode) & 32) != 0 && LlvmProto.isProtocolOwner(src, tokens, syms, symCount: bst[25], ownerToken: stTok) { return }
        if bst.count >= 29 { bst[28] = stTok }
        LlvmBinEmit.validateStructDecl(src, tokens, ast, syms, stateNode: stateNode, bst, &cur)
        var gp = Span<u32>(stack: 2)
        if bst.count >= 252 && SemaProto.findGenericBound(ast, extra, stateNode: stateNode, &gp) {
            var confs = Span<u32>(stack: 16)
            let cnt: usize = SemaProto.collectConformers(src, tokens, ast, extra, moduleRoot: bst[23], protoToken: gp[1], &confs)
            for ci in 0..cnt {
                bst[250] = gp[0] +% 1
                bst[251] = confs[ci] +% 1
                LlvmBinEmit.packStructBodyOnce(src, tokens, ast, extra, syms, stateNode: stateNode, &ir, &bst, &lvars, &cpool, &binaryOutput, &cur)
            }
            bst[250] = 0
            bst[251] = 0
            if cnt > 0 { return }
        }
        LlvmBinEmit.packStructBodyOnce(src, tokens, ast, extra, syms, stateNode: stateNode, &ir, &bst, &lvars, &cpool, &binaryOutput, &cur)
    }

    /// Selects whether a `target(scalar|neon|avx2|avx512)` function variant should be emitted for the active target.
    /// `targetCode` in `bst[79] & 3`: `0` = host (`arm64` prefers `neon` over `scalar`), `1` = `x86_64` (`avx2`/`avx512` over `scalar`), `2` = `wasm32` (`scalar`).
    private static fun shouldEmitTargetVariant(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, dOffset: usize, dCount: usize, fnNode: u32, targetCode: u32) -> bool {
        let tCode: u32 = (AstArena.nodeAux(ast, fnNode) >> Wire.funTargetShift()) & 7
        if tCode == 0 {
            return true
        }
        let pref: u32 = targetCode == 0 ? 2 : (targetCode == 1 ? 3 : 1)
        let myTok: u32 = AstArena.nodeToken(ast, fnNode)
        let myHash: u64 = SemaTable.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: myTok)
        var hasPref = false
        for i in 0..dCount {
            if dOffset +% i >= extra.count {
                break
            }
            let d: u32 = extra[dOffset +% i]
            if AstArena.nodeKind(ast, d) != AstKind.funDeclaration() {
                continue
            }
            let dt: u32 = (AstArena.nodeAux(ast, d) >> Wire.funTargetShift()) & 7
            if dt == pref && SemaTable.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: AstArena.nodeToken(ast, d)) == myHash {
                hasPref = true
                break
            }
        }
        hasPref ? (tCode == pref) : (tCode == 1)
    }

    private static fun packTopDecl(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, d: u32,
        ir: inout Span<u64>, bst: inout Span<u32>, lvars: inout Span<u64>, cpool: inout Span<u32>,
        binaryOutput: inout Span<u64>, cur: inout Span<u32>
    ) {
        let dk: u32 = AstArena.nodeKind(ast, d)
        let moduleRoot: u32 = bst[23]
        let dOffset = AstArena.nodeA(ast, moduleRoot) as usize
        let dCount = AstArena.nodeB(ast, moduleRoot) as usize
        if dk == AstKind.funDeclaration() {
            if LlvmBinEmit.shouldEmitTargetVariant(src, tokens, ast, extra, dOffset: dOffset, dCount: dCount, fnNode: d, targetCode: bst[79] & 3) {
                bst[28] = 0xFFFF_FFFF
                LlvmBinEmit.packOneFunction(src, tokens, ast, extra, syms, functionNode: d, &ir, &bst, &lvars, &cpool, &binaryOutput, &cur)
            }
        } else if dk == AstKind.structDeclaration() || dk == AstKind.enumDeclaration() {
            LlvmBinEmit.packStructFunctions(src, tokens, ast, extra, syms, stateNode: d, &ir, &bst, &lvars, &cpool, &binaryOutput, &cur)
        } else if dk == AstKind.testDeclaration() && cur.count >= 8 && cur[7] != 0 {
            LlvmBinEmit.packTestFunction(src, tokens, ast, extra, syms, testNode: d, &ir, &bst, &lvars, &cpool, &binaryOutput, &cur)
        }
    }

    /// Lowers & packs an entire parsed module into zero-text binary `bin_out: Span<u64>`.
    pub static fun emitModuleBinary(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, symbolCount: u32, moduleRoot: u32, binaryOutput: inout Span<u64>, cur: inout Span<u32>
    ) -> usize {
        var ir = Span<u64>(stack: 4096)
        var bst = Span<u32>(stack: 256)
        var lvars = Span<u64>(stack: 256)
        var cpool = Span<u32>(stack: 1024)
        bst[25] = symbolCount
        bst[23] = moduleRoot
        if cur.count >= 11 { bst[79] = cur[10] }
        if cur.count >= 12 { bst[78] = cur[11] }
        bst[183] = cur.count >= 13 ? cur[12] : 0
        let dOffset = AstArena.nodeA(ast, moduleRoot) as usize
        let dCount = AstArena.nodeB(ast, moduleRoot) as usize
        for i in 0..dCount {
            if dOffset +% i >= extra.count { break }
            LlvmBinEmit.packTopDecl(src, tokens, ast, extra, syms, d: extra[dOffset +% i], &ir, &bst, &lvars, &cpool, &binaryOutput, &cur)
        }
        if cur.count >= 13 { cur[12] = bst[183] }
        cur.count > 0 ? (cur[0] as usize) : 0
    }
}
