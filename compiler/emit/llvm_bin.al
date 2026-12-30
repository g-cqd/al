/// Zero-Text Binary Strongly-Typed LLVM IR Module Packer (`LlvmBinEmit`).
proven mod compiler.emit.llvm_bin
use compiler.ast.arena
use compiler.ast.parse_stmt
use compiler.emit.llvm_ast
use compiler.emit.llvm_ast_helpers
use compiler.emit.llvm_async
use compiler.emit.llvm_bin_pack
use compiler.emit.llvm_builder
use compiler.emit.llvm_egraph_opt
use compiler.emit.llvm_emit_err
use compiler.emit.llvm_expr_init
use compiler.emit.llvm_ir_ty
use compiler.emit.llvm_lower_expr
use compiler.emit.llvm_obj
use compiler.emit.llvm_pco
use compiler.emit.llvm_proto
use compiler.emit.llvm_spec_guard
use compiler.emit.llvm_sync
use compiler.sema.symbols
use compiler.sema.symbols_proto
use compiler.verify.const_check
use compiler.verify.proof_token
use compiler.verify.target_facts
/// `al` zero-text binary typed-IR module emitter.
pub struct LlvmBinEmit {
    /// Applies VRF-T10 `ProofToken` UB-flag gating across a binary LLVM IR stream (`0` flags in `constant_time`).
    pub static fun gateIrStreamWithProofToken(ir: inout Span<u64>, instCount: usize, token: u64, inConstantTime: bool) -> u32 { ProofToken.sanitizeIrStream(&ir, instCount: instCount, token: token, inConstantTime: inConstantTime) }
    private static fun finalizeFunctionIr(_ ast: Span<u32>, functionNode: u32, ir: inout Span<u64>, _ bst: Span<u32>) {
        let isCtOpt: bool = (AstArena.nodeAux(ast, functionNode) & 1056) != 0 || (bst.count >= 82 && bst[81] != 0)
        _ = LlvmEgraphOpt.rewriteAlgebraicStream(&ir, instOff: 0, instCnt: bst[0] as usize, isConstantTime: isCtOpt)
        _ = LlvmBinEmit.gateIrStreamWithProofToken(&ir, instCount: bst[0] as usize, token: ProofToken.packProvenToken(factMask: ProofToken.flagNuw | ProofToken.flagNsw | ProofToken.flagExact, certified: !isCtOpt, isSecretOrCt: isCtOpt), inConstantTime: isCtOpt)
    }
    private static fun checkConstDecl(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, ownerToken: u32, functionNode: u32, bst: inout Span<u32>) {
        if !ConstCheck.isValidConstant(src, tokens, ast, extra, syms, symCount: bst[25], moduleRoot: bst[23], ownerToken: ownerToken, functionNode: functionNode) { LlvmEmitErr.record(&bst, code: LlvmEmitErr.invalidConstDecl(), tok: AstArena.nodeToken(ast, functionNode)) }
    }
    private static fun checkTargetReserved(_ src: Span<u8>, _ tokens: Span<u64>, tok: u32, bst: inout Span<u32>) {
        if (tok as usize) < tokens.count && TargetFactsEval.isTargetWord(src, tokens[tok as usize]) { LlvmEmitErr.record(&bst, code: LlvmEmitErr.runtimeTargetFact(), tok: tok) }
    }
    private static fun packParamTid(_ ast: Span<u32>, pn: u32, pty: LlvmTy) -> u32 { ((AstArena.nodeAux(ast, pn) & 3) == 1 && pty.id == 6) ? (pty.id | 0x80) : (pty.id & 0x7F) }
    private static fun activateMultiOpaqueParam(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, pn: u32, idx: usize, bst: inout Span<u32>) {
        if bst.count < 273 || bst[256] == 0 { return }
        let n = bst[256] as usize
        for m in 0..4 {
            if m < n && (bst[257 +% m] as usize) == idx {
                bst[252] = (idx as u32) | 0x10000
                bst[253] = bst[261 +% m]
                let pt: u32 = AstArena.nodeToken(ast, pn)
                bst[269 +% m] = (pt as usize) < tokens.count ? ((AstArena.tokenHash(src, tokens[pt as usize]) & 0xFFFF_FFFF) as u32) : 0
                return
            }
        }
    }
    private static fun setupParamOpaque(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, pn: u32, idx: usize, isGenP: bool, bst: inout Span<u32>) -> u32 {
        if isGenP { bst[252] = (idx as u32) | 0x10000
            bst[253] = (bst[251] & 0x8000_0000) != 0 ? bst[251] : (bst[251] -% 1) }
        else { LlvmBinEmit.activateMultiOpaqueParam(src, tokens, ast, pn: pn, idx: idx, &bst) }
        let realConf: u32 = bst.count >= 254 ? bst[253] : 0xFFFF_FFFF
        if bst.count >= 254 && (realConf & 0x8000_0000) != 0 && realConf != 0xFFFF_FFFF { bst[253] = 0xFFFF_FFFF
            return realConf }
        0xFFFF_FFFF
    }
    private static fun bindParamWithOpaque(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>, _ info: Span<u32>, pty: LlvmTy, lvars: inout Span<u64>, ir: inout Span<u64>, bst: inout Span<u32>) {
        // info: [pn, idx, ownerToken, bodyNode, isGenP]
        let savedOpq: u32 = bst.count >= 254 ? bst[252] : 0
        let savedConf: u32 = bst.count >= 254 ? bst[253] : 0
        let xConf: u32 = LlvmBinEmit.setupParamOpaque(src, tokens, ast, pn: info[0], idx: info[1] as usize, isGenP: info[4] != 0, &bst)
        if info[4] != 0 && (AstArena.nodeAux(ast, info[0]) & 3) == 1 { LlvmObjOps.lvarBindSSAOwner(src, tokens, AstArena.nodeToken(ast, info[0]), LlvmBuilder.parameterSSA(parameterIndex: info[1], pty), ownerToken: bst[253], &lvars, &bst) }
        else { LlvmObjOps.bindFunctionParam(src, tokens, ast, syms, pn: info[0], paramIdx: info[1], pty: pty, ownerToken: info[2], bodyNode: info[3], &lvars, &ir, &bst) }
        if xConf != 0xFFFF_FFFF { bst[253] = xConf }
        LlvmProto.fixOpaqueParamStructWords(src, tokens, syms, paramIdx: info[1], &bst)
        if bst.count >= 254 { bst[252] = savedOpq
            bst[253] = savedConf }
    }
    private static fun bindOnePackedParam(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>, pn: u32, idx: usize, ownerToken: u32, bodyNode: u32, packed: inout Span<u64>, lvars: inout Span<u64>, ir: inout Span<u64>, bst: inout Span<u32>) {
        LlvmBinEmit.checkTargetReserved(src, tokens, tok: AstArena.nodeToken(ast, pn), &bst)
        let isGenP: bool = LlvmProto.isActiveGenericParam(src, tokens, ast, pn: pn, bst)
        let pty: LlvmTy = isGenP ? ((AstArena.nodeAux(ast, pn) & 3) == 1 ? LlvmTy.pointerType : LlvmTy.userObject) : LlvmObjOps.parameterLLVMTypeWithSyms(src, tokens, ast, syms, symbolCount: bst[25], ownerToken: ownerToken, pn)
        let enc = LlvmBinEmit.packParamTid(ast, pn: pn, pty: pty) as u64
        if idx < 8 { packed[0] = packed[0] | (enc << ((idx *% 8) as u64)) }
        else if idx < 16 { packed[1] = packed[1] | (enc << (((idx -% 8) *% 8) as u64)) }
        else if idx < 24 { packed[2] = packed[2] | (enc << (((idx -% 16) *% 8) as u64)) }
        var pInfo = Span<u32>(stack: 5)
        pInfo[0] = pn
        pInfo[1] = idx as u32
        pInfo[2] = ownerToken
        pInfo[3] = bodyNode
        pInfo[4] = isGenP ? 1 : 0
        LlvmBinEmit.bindParamWithOpaque(src, tokens, ast, syms, pInfo, pty: pty, &lvars, &ir, &bst)
    }
    private static fun setThrowsType(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, functionNode: u32, ownerToken: u32, metadataOffset: usize, retId: u32, bst: inout Span<u32>) {
        if bst.count < 82 { return }
        let throwsN: u32 = metadataOffset +% 4 < extra.count ? extra[metadataOffset +% 4] : 0
        bst[80] = throwsN != 0 ? AstArena.nodeToken(ast, throwsN) : 0xFFFF_FFFF
        if bst.count >= 215 {
            bst[210] = LlvmPco.isRegThrowsFn(src, tokens, ast, extra, syms, symCount: bst[25], metadataOffset: metadataOffset, retId: retId) ? 1 : 0
            bst[214] = (bst[210] == 0 && retId == 13) ? LlvmObjOps.compactReturnTyForFn(src, tokens, ast, extra, syms, symCount: bst[25], functionNode: functionNode, ownerToken: ownerToken, retId: retId) : 0
        }
    }
    private static fun needsGenericFunSpecs(_ tokens: Span<u64>, _ ast: Span<u32>, _ bst: Span<u32>, functionNode: u32) -> bool {
        var gp = Span<u32>(stack: 2)
        (bst.count >= 255 && bst[254] == 0) && SemaProto.findFunGenericBound(tokens, ast, functionNode: functionNode, &gp)
    }
    private static fun packGenericFunSpecs(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, functionNode: u32, ir: inout Span<u64>, bst: inout Span<u32>, lvars: inout Span<u64>, cpool: inout Span<u32>, binaryOutput: inout Span<u64>, cur: inout Span<u32>) {
        var gp = Span<u32>(stack: 2)
        if bst.count < 255 || !SemaProto.findFunGenericBound(tokens, ast, functionNode: functionNode, &gp) { return }
        var confs = Span<u32>.allocate(count: 128)
        var cnt: usize = SemaProto.collectGenericFunArgs(src, tokens, ast, extra, syms, symCount: bst[25], moduleRoot: bst[23], functionNode: functionNode, boundToken: gp[1], &confs)
        cnt = LlvmProto.collectGenericInferredConformers(src, tokens, ast, extra, syms, symCount: bst[25], moduleRoot: bst[23], functionNode: functionNode, gp, &confs, countIn: cnt)
        let savedParam: u32 = bst[250]
        let savedArg: u32 = bst[251]
        let savedTag: u32 = bst[254]
        var seenTags = Span<u32>.allocate(count: 256)
        var sCnt: usize = 0
        for ci in 0..cnt {
            if LlvmProto.isProtocolOwner(src, tokens, syms, symCount: bst[25], ownerToken: confs[ci]) { continue }
            let tag: u32 = SemaProto.opaqueSpecTag(SemaTable.ownerPrefixHash(src, tokens, ownerToken: confs[ci]))
            if !LlvmProto.recordUniqueSpecTag(tag: tag, &seenTags, &sCnt) { continue }
            bst[250] = gp[0] +% 1
            bst[251] = confs[ci] +% 1
            bst[254] = tag
            LlvmBinEmit.packOneFunction(src, tokens, ast, extra, syms, functionNode: functionNode, &ir, &bst, &lvars, &cpool, &binaryOutput, &cur)
        }
        seenTags.deallocate()
        confs.deallocate()
        bst[250] = savedParam
        bst[251] = savedArg
        bst[254] = savedTag
    }
    private static fun needsOpaqueSpecs(_ ast: Span<u32>, _ extra: Span<u32>, _ bst: Span<u32>, pOffset: usize, pCount: usize) -> bool {
        (bst.count < 255 || bst[252] == 0) && SemaProto.findOpaqueParamIndex(ast, extra, pOffset: pOffset, pCount: pCount) != 0xFFFF_FFFF
    }
    private static fun seedSingleOpaqueTuples(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, pTok: u32, _ bst: Span<u32>, tuples: inout Span<u32>) -> usize {
        var confs = Span<u32>.allocate(count: 128)
        let cCnt: usize = SemaProto.collectConformers(src, tokens, ast, extra, moduleRoot: bst[23], protoToken: pTok, &confs)
        var tCnt: usize = 0
        for ci in 0..cCnt {
            if tCnt *% 8 +% 8 > tuples.count { break }
            if SemaProto.isBoundedGenericStruct(src, tokens, ast, extra, syms, symCount: bst[25], ownerTok: confs[ci]) { continue }
            tuples[tCnt *% 8] = confs[ci]
            tuples[tCnt *% 8 +% 4] = 0xFFFF_FFFF
            tCnt +%= 1
        }
        confs.deallocate()
        tCnt
    }
    private static fun setupOpaqueTupleBst(_ src: Span<u8>, _ tokens: Span<u64>, _ syms: Span<u64>, _ opqs: Span<u32>, _ tup: Span<u32>, nOpq: usize, bst: inout Span<u32>) -> bool {
        var prefs = Span<u64>(stack: 4)
        for m in 0..nOpq {
            if (tup[m] & 0x8000_0000) == 0 && LlvmProto.isProtocolOwner(src, tokens, syms, symCount: bst[25], ownerToken: tup[m]) { return false }
            prefs[m] = LlvmProto.combinedConformerPrefix(src, tokens, syms, confEnc: tup[m], argEnc: tup[4 +% m])
            if prefs[m] == 0 { return false }
            bst[257 +% m] = opqs[m]
            bst[261 +% m] = tup[m]
            let ga: u32 = tup[4 +% m]
            bst[265 +% m] = ga == 0xFFFF_FFFF ? 0 : ((ga & 0x8000_0000) != 0 ? ga : (ga +% 1))
            bst[269 +% m] = 0
        }
        bst[256] = nOpq as u32
        bst[252] = opqs[0] | 0x10000
        bst[253] = tup[0]
        bst[254] = SemaProto.multiOpaqueSpecTag(prefs, count: nOpq)
        true
    }
    private static fun collectOpaqueTuples(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, functionNode: u32, pOff: usize, _ opqs: Span<u32>, nOpq: usize, _ bst: Span<u32>, tuples: inout Span<u32>) -> usize {
        let hasSelf: bool = pOff < extra.count && (AstArena.nodeAux(ast, extra[pOff]) & 3) >= 2
        var opqArgs = Span<u32>(stack: 4)
        for m in 0..nOpq { opqArgs[m] = hasSelf && opqs[m] > 0 ? (opqs[m] -% 1) : opqs[m] }
        var n: usize = LlvmProto.collectMultiOpaqueCallSites(src, tokens, ast, extra, syms, fnTok: AstArena.nodeToken(ast, functionNode), opqArgs, nOpq: nOpq, bst, &tuples, countIn: 0)
        if nOpq == 1 {
            var localT = Span<u32>.allocate(count: 1024)
            let lc: usize = LlvmBinEmit.seedSingleOpaqueTuples(src, tokens, ast, extra, syms, pTok: AstArena.nodeToken(ast, AstArena.nodeA(ast, extra[pOff +% (opqs[0] as usize)])), bst, &localT)
            for li in 0..lc { n = LlvmProto.appendUniqueTuple(src, tokens, syms, localT[(li *% 8)..(li *% 8 +% 8)], nOpq: 1, &tuples, count: n) }
            localT.deallocate()
        }
        LlvmProto.seedCrossModuleOpaqueTuples(src, tokens, ast, extra, syms, pOff: pOff, opqs, nOpq: nOpq, bst, &tuples, countIn: n) }
    private static fun packOpaqueSpecs(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, functionNode: u32, ir: inout Span<u64>, bst: inout Span<u32>, lvars: inout Span<u64>, cpool: inout Span<u32>, binaryOutput: inout Span<u64>, cur: inout Span<u32>) {
        let metaOff = AstArena.nodeA(ast, functionNode) as usize
        let pOff = extra[metaOff] as usize
        var opqs = Span<u32>(stack: 4)
        let nOpq: usize = SemaProto.collectOpaqueParamIndices(ast, extra, pOffset: pOff, pCount: extra[metaOff +% 1] as usize, &opqs)
        if bst.count < 273 || nOpq == 0 || pOff +% (opqs[0] as usize) >= extra.count { return }
        var tuples = Span<u32>.allocate(count: 8192)
        let tCnt: usize = LlvmBinEmit.collectOpaqueTuples(src, tokens, ast, extra, syms, functionNode: functionNode, pOff: pOff, opqs, nOpq: nOpq, bst, &tuples)
        var saved = Span<u32>(stack: 22)
        for k in 0..22 { saved[k] = bst[252 +% k] }
        var seenTags = Span<u32>.allocate(count: 1024)
        var sCnt: usize = 0
        for ti in 0..tCnt {
            if LlvmBinEmit.setupOpaqueTupleBst(src, tokens, syms, opqs, tuples[(ti *% 8)..(ti *% 8 +% 8)], nOpq: nOpq, &bst) && LlvmProto.recordUniqueSpecTag(tag: bst[254], &seenTags, &sCnt) {
                LlvmBinEmit.packOneFunction(src, tokens, ast, extra, syms, functionNode: functionNode, &ir, &bst, &lvars, &cpool, &binaryOutput, &cur) } }
        seenTags.deallocate()
        tuples.deallocate()
        for k in 0..22 { bst[252 +% k] = saved[k] } }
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
        LlvmBinPack.flushMeta(bst, &cur)
        let w0: u64 = LlvmBinPack.packHeader(flags: 17, returnIdentifier: sig[0] as u32, pCount: sig[1] as usize, testIdentifier: meta[0])
        LlvmBinPack.writeRecord(w0, 0xFFFF_FFFF_FFFF_FFFF, (bst[0] as u64) | ((bst[6] as u64) << 32), sig[2], 0, ir, cpool, &binaryOutput, &cur)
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
        bst[24] = LlvmTy.pointerType.id
        bst[26] = cur.count >= 10 ? cur[9] : 0
        let ctxParam: LlvmVal = LlvmBuilder.parameterSSA(parameterIndex: 0, LlvmTy.pointerType)
        LlvmAsync.unpackCapturesIntoWorker(parentLvars, snapCount: qMeta[qb +% 3] as usize, ctxParam: ctxParam, &wLvars, &ir, &bst, &cpool)
        let resSlot: LlvmVal = LlvmBuilder.alloca(&ir, &bst, retTy)
        LlvmAstLower.lowerBlockIntoSlot(src, tokens, ast, extra, syms, &wLvars, blk: qMeta[qb +% 1], slot: resSlot, targetTy: retTy, &ir, &bst, &cpool)
        LlvmAsync.emitWorkerReturn(ctxParam: ctxParam, resultVal: LlvmBuilder.load(&ir, &bst, resSlot, retTy), &ir, &bst, &cpool)
        LlvmBinPack.flushMeta(bst, &cur)
        let w0: u64 = LlvmBinPack.packHeader(flags: 17, returnIdentifier: LlvmTy.pointerType.id, pCount: 1, testIdentifier: qMeta[qb])
        LlvmBinPack.writeRecord(w0, 0xFFFF_FFFF_FFFF_FFFF, (bst[0] as u64) | ((bst[6] as u64) << 32), LlvmTy.pointerType.id as u64, 0, ir, cpool, &binaryOutput, &cur)
    }
    private static fun packPendingAsyncThunks(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, _ parentLvars: Span<u64>, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>, binaryOutput: inout Span<u64>, cur: inout Span<u32>) {
        let qCnt = (bst.count >= 256 ? bst[184] : 0) as usize
        if qCnt == 0 {
            return
        }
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
    private static fun effectiveRetId(_ bst: Span<u32>, _ retId: u32) -> u32 {
        if bst.count >= 211 && bst[210] != 0 {
            return LlvmTy.regThrow.id
        }
        (retId == 13 && bst.count >= 215 && bst[214] >= 45 && bst[214] <= 48) ? bst[214] : retId
    }
    private static fun activeSpecTag(_ bst: Span<u32>) -> u32 {
        bst.count >= 255 ? bst[254] : 0
    }
    private static fun bindPackedParams(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>,
        functionNode: u32, ownerToken: u32,
        packed: inout Span<u64>, lvars: inout Span<u64>, ir: inout Span<u64>, bst: inout Span<u32>
    ) {
        let metaOff = AstArena.nodeA(ast, functionNode) as usize
        let pOffset = extra[metaOff] as usize
        let pCount = extra[metaOff +% 1] as usize
        let body: u32 = AstArena.nodeB(ast, functionNode)
        for i in 0..pCount {
            if pOffset +% i < extra.count {
                LlvmBinEmit.bindOnePackedParam(src, tokens, ast, syms, pn: extra[pOffset +% i], idx: i, ownerToken: ownerToken, bodyNode: body, &packed, &lvars, &ir, &bst)
            }
        }
    }
    private static fun packOneFunction(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, functionNode: u32, ir: inout Span<u64>, bst: inout Span<u32>, lvars: inout Span<u64>, cpool: inout Span<u32>, binaryOutput: inout Span<u64>, cur: inout Span<u32>) {
        let body: u32 = AstArena.nodeB(ast, functionNode)
        let metadataOffset = AstArena.nodeA(ast, functionNode) as usize
        if metadataOffset +% 2 >= extra.count {
            return
        }
        let pOffset = extra[metadataOffset] as usize
        let pCount = extra[metadataOffset +% 1] as usize
        let ownerToken: u32 = bst.count >= 29 ? bst[28] : 0xFFFF_FFFF
        let returnType: LlvmTy = (AstArena.nodeAux(ast, functionNode) & 16) != 0 ? LlvmTy.userObject : LlvmProto.resolveTypeOrSelf(src, tokens, ast, syms, symCount: bst[25], ownerToken: ownerToken, typeNode: extra[metadataOffset +% 2])
        if body == 0 {
            LlvmBinPack.packExternFunction(src, tokens, ast, extra, functionNode: functionNode, pOffset: pOffset, pCount: pCount, returnType: returnType, ir, cpool, &binaryOutput, &cur)
            return
        }
        if LlvmBinEmit.needsOpaqueSpecs(ast, extra, bst, pOffset: pOffset, pCount: pCount) {
            LlvmBinEmit.packOpaqueSpecs(src, tokens, ast, extra, syms, functionNode: functionNode, &ir, &bst, &lvars, &cpool, &binaryOutput, &cur)
            return
        }
        if LlvmBinEmit.needsGenericFunSpecs(tokens, ast, bst, functionNode: functionNode) {
            LlvmBinEmit.packGenericFunSpecs(src, tokens, ast, extra, syms, functionNode: functionNode, &ir, &bst, &lvars, &cpool, &binaryOutput, &cur)
            return
        }
        LlvmBuilder.initialize(&bst)
        if pCount > 24 {
            LlvmEmitErr.record(&bst, code: LlvmEmitErr.tooManyParams(), tok: AstArena.nodeToken(ast, functionNode))
            LlvmBinPack.flushMeta(bst, &cur)
            return
        }
        bst[24] = returnType.id
        bst[26] = cur.count >= 10 ? cur[9] : 0
        LlvmBinEmit.setThrowsType(src, tokens, ast, extra, syms, functionNode: functionNode, ownerToken: ownerToken, metadataOffset: metadataOffset, retId: returnType.id, &bst)
        LlvmBinEmit.checkConstDecl(src, tokens, ast, extra, syms, ownerToken: ownerToken, functionNode: functionNode, &bst)
        var packed = Span<u64>(stack: 3)
        LlvmBinEmit.checkTargetReserved(src, tokens, tok: AstArena.nodeToken(ast, functionNode), &bst)
        LlvmBinEmit.bindPackedParams(src, tokens, ast, extra, syms, functionNode: functionNode, ownerToken: ownerToken, &packed, &lvars, &ir, &bst)
        let isInit: bool = (AstArena.nodeAux(ast, functionNode) & 16) != 0
        let initSelf: LlvmVal = isInit ? LlvmObjOps.bindInitSelf(src, tokens, syms, &ir, &bst, ownerToken: ownerToken, &lvars) : LlvmVal(reg: 0, ty: LlvmTy.voidType)
        LlvmAstHelpers.emitCtPrologue(ast, functionNode: functionNode, &ir, &bst, &cpool)
        LlvmSpecGuard.emitRequiresGuards(src, tokens, ast, extra, syms, lvars, functionNode: functionNode, metadataOffset: metadataOffset, &ir, &bst, &cpool)
        let savedRet: u32 = bst[21]
        bst[21] = (!isInit && extra[metadataOffset +% 2] != 0) ? AstArena.nodeToken(ast, extra[metadataOffset +% 2]) : 0xFFFF_FFFF
        LlvmAstLower.lowerBlock(src, tokens, ast, extra, syms, &lvars, body, tailReturn: !LlvmTy.isEquals(returnType, LlvmTy.voidType), &ir, &bst, &cpool)
        bst[21] = savedRet
        LlvmAstHelpers.emitCtEpilogueIfOpen(&ir, &bst, &cpool)
        LlvmObjOps.emitInitOrDefaultReturn(&ir, &bst, isInit: isInit, initSelf: initSelf, expected: returnType)
        LlvmBinEmit.finalizeFunctionIr(ast, functionNode: functionNode, &ir, bst)
        LlvmBinPack.flushMeta(bst, &cur)
        let emitNameTok: u32 = LlvmBinPack.emitFunNameToken(src, tokens, ast, extra, syms, symCount: bst[25], ownerToken: ownerToken, functionNode: functionNode, pOffset: pOffset, pCount: pCount, specTag: LlvmBinEmit.activeSpecTag(bst))
        let w0: u64 = LlvmBinPack.packHeader(flags: LlvmBinPack.packFnFlags(src, tokens, ast, extra, functionNode: functionNode, ownerToken: ownerToken, pOffset: pOffset, pCount: pCount), returnIdentifier: LlvmBinEmit.effectiveRetId(bst, returnType.id), pCount: pCount, testIdentifier: 0)
        let emitOwnerTok: u32 = LlvmProto.packedOwnerToken(ownerToken: ownerToken, bst)
        LlvmBinPack.writeRecordExt(w0, (emitOwnerTok as u64) | ((emitNameTok as u64) << 32), (bst[0] as u64) | ((bst[6] as u64) << 32), packed[0], packed[1], packed[2], ir, cpool, &binaryOutput, &cur)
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
        let islot: LlvmVal = LlvmBuilder.alloca(&ir, &bst, LlvmTy.i64)
        LlvmBuilder.store(&ir, &bst, LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64, 0), into: islot, ty: LlvmTy.i64)
        let lc: u32 = LlvmBuilder.nextLabel(&bst)
        let lb: u32 = LlvmBuilder.nextLabel(&bst)
        let ls: u32 = LlvmBuilder.nextLabel(&bst)
        let lf: u32 = LlvmBuilder.nextLabel(&bst)
        let le: u32 = LlvmBuilder.nextLabel(&bst)
        LlvmBuilder.br(&ir, &bst, to: lc)
        LlvmBuilder.label(&ir, &bst, lc)
        let iv: LlvmVal = LlvmBuilder.load(&ir, &bst, islot, LlvmTy.i64)
        LlvmBuilder.conditionBranch(&ir, &bst, LlvmBuilder.icmp(&ir, &bst, LlvmOp.icmpUlt, iv, highV), thenL: lb, elseL: le)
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
            if i +% 1 == cnt && AstArena.nodeKind(ast, sn) == AstKind.expressionStatement {
                let cv: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, AstArena.nodeA(ast, sn), &ir, &bst, &cpool)
                let failed: LlvmVal = LlvmBuilder.load(&ir, &bst, LlvmVal(reg: bst[75], ty: LlvmTy.pointerType), LlvmTy.i1)
                var okV: LlvmVal = LlvmBuilder.icmp(&ir, &bst, LlvmOp.icmpEquals, failed, LlvmBuilder.iconst(&ir, &bst, LlvmTy.i1, 0))
                if cv.ty.id != 0 {
                    okV = LlvmBuilder.binop(&ir, &bst, LlvmOp.bitAnd, LlvmBuilder.coerce(&ir, &bst, cv, to: LlvmTy.i1), okV)
                }
                LlvmBuilder.conditionBranch(&ir, &bst, okV, thenL: ls, elseL: lf)
            } else {
                LlvmAstLower.lowerStatement(src, tokens, ast, extra, syms, &lvars, sn, tailReturn: false, &ir, &bst, &cpool)
            }
        }
        LlvmBuilder.br(&ir, &bst, to: ls)
        LlvmBuilder.label(&ir, &bst, lf)
        LlvmBuilder.ret(&ir, &bst, LlvmBuilder.iconst(&ir, &bst, LlvmTy.i1, 0), expected: LlvmTy.i1)
        LlvmBuilder.label(&ir, &bst, ls)
        LlvmBuilder.store(&ir, &bst, LlvmBuilder.binop(&ir, &bst, LlvmOp.add, LlvmBuilder.load(&ir, &bst, islot, LlvmTy.i64), LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64, 1)), into: islot, ty: LlvmTy.i64)
        LlvmBuilder.br(&ir, &bst, to: lc)
        LlvmBuilder.label(&ir, &bst, le)
        LlvmBuilder.ret(&ir, &bst, LlvmBuilder.iconst(&ir, &bst, LlvmTy.i1, 1), expected: LlvmTy.i1)
    }
    private static fun packTestFunction(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, testNode: u32, ir: inout Span<u64>, bst: inout Span<u32>, lvars: inout Span<u64>, cpool: inout Span<u32>, binaryOutput: inout Span<u64>, cur: inout Span<u32>) {
        if cur.count < 4 { return }
        let tid: u32 = cur[3]
        cur[3] = tid +% 1
        LlvmBuilder.initialize(&bst)
        bst[24] = LlvmTy.i1.id
        bst[26] = cur.count >= 10 ? cur[9] : 0
        LlvmAstLower.initTestFailSlot(&ir, &bst)
        if AstArena.nodeAux(ast, testNode) == 1 { LlvmBinEmit.lowerParamTest(src, tokens, ast, extra, syms, &lvars, fnode: AstArena.nodeA(ast, testNode), &ir, &bst, &cpool) }
        else { LlvmAstLower.lowerBlock(src, tokens, ast, extra, syms, &lvars, AstArena.nodeB(ast, testNode), tailReturn: true, &ir, &bst, &cpool) }
        if bst[3] == 0 { LlvmAstLower.emitTestReturn(LlvmVal(reg: 0, ty: LlvmTy.voidType), isVoidVal: true, expected: LlvmTy.i1, &ir, &bst) }
        LlvmBinPack.flushMeta(bst, &cur)
        LlvmBinPack.writeRecord(LlvmBinPack.packHeader(flags: 2, returnIdentifier: LlvmTy.i1.id, pCount: 0, testIdentifier: tid), 0xFFFF_FFFF | ((AstArena.nodeToken(ast, testNode) as u64) << 32), (bst[0] as u64) | ((bst[6] as u64) << 32), 0, 0, ir, cpool, &binaryOutput, &cur)
        LlvmBinEmit.packPendingAsyncThunks(src, tokens, ast, extra, syms, lvars, &ir, &bst, &cpool, &binaryOutput, &cur)
    }
    private static fun packStructBodyOnce(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, stateNode: u32, ir: inout Span<u64>, bst: inout Span<u32>, lvars: inout Span<u64>, cpool: inout Span<u32>, binaryOutput: inout Span<u64>, cur: inout Span<u32>) {
        let mOffset = AstArena.nodeA(ast, stateNode) as usize
        let mCount = AstArena.nodeB(ast, stateNode) as usize
        for j in 0..mCount {
            if mOffset +% j < extra.count && AstArena.nodeKind(ast, extra[mOffset +% j]) == AstKind.funDeclaration {
                let mFn: u32 = extra[mOffset +% j]
                if LlvmBinPack.shouldEmitTargetVariant(src, tokens, ast, extra, dOffset: mOffset, dCount: mCount, fnNode: mFn, targetCode: bst[79]) {
                    LlvmBinEmit.packOneFunction(src, tokens, ast, extra, syms, functionNode: mFn, &ir, &bst, &lvars, &cpool, &binaryOutput, &cur)
                }
            }
        }
        var pDefs = Span<u32>(stack: 64)
        let pCnt: usize = LlvmProto.collectDefaultMethods(src, tokens, ast, extra, moduleRoot: bst[23], stateNode: stateNode, &pDefs)
        for pi in 0..pCnt {
            LlvmBinEmit.packOneFunction(src, tokens, ast, extra, syms, functionNode: pDefs[pi], &ir, &bst, &lvars, &cpool, &binaryOutput, &cur)
        }
    }
    private static fun packGenericStructSpecs(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, stateNode: u32, ir: inout Span<u64>, bst: inout Span<u32>, lvars: inout Span<u64>, cpool: inout Span<u32>, binaryOutput: inout Span<u64>, cur: inout Span<u32>) -> bool {
        var gp = Span<u32>(stack: 2)
        if !SemaProto.findGenericBound(ast, extra, stateNode: stateNode, &gp) { return false }
        let stTok: u32 = AstArena.nodeToken(ast, stateNode)
        let useTag: bool = SemaProto.hasGenericFieldBySym(syms, symIdx: SemaTable.lookup(syms, symbolCount: bst[25], SemaTable.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: stTok)))
        var confs = Span<u32>.allocate(count: 128)
        let cnt: usize = SemaProto.collectConformers(src, tokens, ast, extra, moduleRoot: bst[23], protoToken: gp[1], &confs)
        let stHash: u64 = SemaTable.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: stTok)
        var seenTags = Span<u32>.allocate(count: 256)
        var sCnt: usize = 0
        for ci in 0..cnt {
            if SemaTable.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: confs[ci]) == stHash || LlvmProto.isProtocolOwner(src, tokens, syms, symCount: bst[25], ownerToken: confs[ci]) || SemaProto.isBoundedGenericStruct(src, tokens, ast, extra, syms, symCount: bst[25], ownerTok: confs[ci]) { continue }
            let tag: u32 = useTag ? SemaProto.opaqueSpecTag(SemaTable.ownerPrefixHash(src, tokens, ownerToken: confs[ci])) : 0
            if !LlvmProto.recordUniqueSpecTag(tag: tag, &seenTags, &sCnt) { continue }
            bst[250] = gp[0] +% 1
            bst[251] = confs[ci] +% 1
            bst[254] = tag
            LlvmBinEmit.packStructBodyOnce(src, tokens, ast, extra, syms, stateNode: stateNode, &ir, &bst, &lvars, &cpool, &binaryOutput, &cur)
        }
        var xConfs = Span<u32>.allocate(count: 128)
        let xCnt: usize = SemaProto.collectCrossModuleConformers(src, tokens, syms, symCount: bst[25], protoToken: gp[1], wantGeneric: false, &xConfs, countIn: 0)
        for xi in 0..xCnt {
            let sIdx: u32 = xConfs[xi] & 0x7FFF_FFFF
            if SemaTable.symbolFileIdentifier(syms, sIdx) == bst[78] { continue }
            let xTag: u32 = SemaProto.opaqueSpecTag(SemaProto.structPrefixBySym(syms, symIdx: sIdx))
            if !LlvmProto.recordUniqueSpecTag(tag: xTag, &seenTags, &sCnt) { continue }
            bst[250] = gp[0] +% 1
            bst[251] = xConfs[xi]
            bst[254] = xTag
            LlvmBinEmit.packStructBodyOnce(src, tokens, ast, extra, syms, stateNode: stateNode, &ir, &bst, &lvars, &cpool, &binaryOutput, &cur)
        }
        xConfs.deallocate()
        seenTags.deallocate()
        confs.deallocate()
        bst[250] = 0
        bst[251] = 0
        bst[254] = 0
        (cnt +% xCnt) > 0
    }
    private static fun packStructFunctions(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, stateNode: u32, ir: inout Span<u64>, bst: inout Span<u32>, lvars: inout Span<u64>, cpool: inout Span<u32>, binaryOutput: inout Span<u64>, cur: inout Span<u32>) {
        let stTok: u32 = AstArena.nodeToken(ast, stateNode)
        if (AstArena.nodeAux(ast, stateNode) & 32) != 0 && LlvmProto.isProtocolOwner(src, tokens, syms, symCount: bst[25], ownerToken: stTok) { return }
        if bst.count >= 29 { bst[28] = stTok }
        LlvmBinPack.validateStructDecl(src, tokens, ast, syms, stateNode: stateNode, bst, &cur)
        if bst.count >= 255 && LlvmBinEmit.packGenericStructSpecs(src, tokens, ast, extra, syms, stateNode: stateNode, &ir, &bst, &lvars, &cpool, &binaryOutput, &cur) { return }
        LlvmBinEmit.packStructBodyOnce(src, tokens, ast, extra, syms, stateNode: stateNode, &ir, &bst, &lvars, &cpool, &binaryOutput, &cur)
    }
    private static fun packTopDecl(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, d: u32, ir: inout Span<u64>, bst: inout Span<u32>, lvars: inout Span<u64>, cpool: inout Span<u32>, binaryOutput: inout Span<u64>, cur: inout Span<u32>) {
        let dk: u32 = AstArena.nodeKind(ast, d)
        let moduleRoot: u32 = bst[23]
        if dk == AstKind.funDeclaration {
            if LlvmBinPack.shouldEmitTargetVariant(src, tokens, ast, extra, dOffset: AstArena.nodeA(ast, moduleRoot) as usize, dCount: AstArena.nodeB(ast, moduleRoot) as usize, fnNode: d, targetCode: bst[79]) {
                bst[28] = 0xFFFF_FFFF
                LlvmBinEmit.packOneFunction(src, tokens, ast, extra, syms, functionNode: d, &ir, &bst, &lvars, &cpool, &binaryOutput, &cur)
            }
        } else if dk == AstKind.structDeclaration || dk == AstKind.enumDeclaration {
            LlvmBinEmit.packStructFunctions(src, tokens, ast, extra, syms, stateNode: d, &ir, &bst, &lvars, &cpool, &binaryOutput, &cur)
        } else if dk == AstKind.testDeclaration && cur.count >= 8 && cur[7] != 0 && LlvmBinPack.testMatchesFilter(src, tokens, testTok: AstArena.nodeToken(ast, d), cur) {
            LlvmBinEmit.packTestFunction(src, tokens, ast, extra, syms, testNode: d, &ir, &bst, &lvars, &cpool, &binaryOutput, &cur)
        }
    }
    /// Lowers & packs an entire parsed module into zero-text binary `bin_out: Span<u64>`.
    pub static fun emitModuleBinary(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, symbolCount: u32, moduleRoot: u32, binaryOutput: inout Span<u64>, cur: inout Span<u32>) -> usize {
        var ir = Span<u64>(heap: 16_384)
        var bst = Span<u32>(stack: 276)
        var lvars = Span<u64>(stack: 256)
        var cpool = Span<u32>(heap: 16_384)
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
        ir.deallocate()
        if cur.count >= 13 { cur[12] = bst[183] }
        cur.count > 0 ? (cur[0] as usize) : 0
    }
}
