/// `al` Stage-2 Semantic Checker Walk (E0412/E0413/E0418/E0213/E0214).
proven mod compiler.verify.checker_walk

use compiler.ast.arena
use compiler.ast.tok_hash
use compiler.checker.target_prop
use compiler.emit.llvm_obj
use compiler.parser.cursor
use compiler.sema.intrinsic_registry
use compiler.sema.symbols
use compiler.sema.symbols_target
use compiler.verify.ast_walk
use compiler.verify.checker_soundness
use compiler.verify.target_facts

/// `al` semantic checker & RUP-certified verifier for zero-Swift `al3`.
pub struct SelfHostCheckWalk {
    /// Computes a deterministic 32-bit FNV-1a key from a token's identifier text.
    pub static fun hashIdentTok(_ src: Span<u8>, _ tokens: Span<u64>, tokIdx: u32) -> u32 { TokHash.fnv32TokenAt(src, tokens, tokIdx, fallback: tokIdx) }
    private static fun recordFirstErrTok(rep: inout Span<u32>, tok: u32, subKind: u32) {
        if rep.count >= 10 && rep[9] == 0 { rep[8] = tok
            rep[9] = subKind }
    }
    pub static fun checkConstRange(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, node: u32, rep: inout Span<u32>) {
        let off = AstArena.nodeA(ast, node) as usize
        if off +% 1 >= extra.count { return }
        let lowN: u32 = extra[off]
        let highN: u32 = extra[off +% 1]
        if AstArena.nodeKind(ast, lowN) == AstKind.intLiteral && AstArena.nodeKind(ast, highN) == AstKind.intLiteral {
            if rep.count >= 5 { rep[4] +%= 1 }
            if LlvmObjOps.parseInt(src, tokens, AstArena.nodeToken(ast, lowN)) > LlvmObjOps.parseInt(src, tokens, AstArena.nodeToken(ast, highN)) && rep.count >= 3 { SelfHostCheckWalk.recordFirstErrTok(&rep, tok: AstArena.nodeToken(ast, lowN), subKind: 5)
                rep[2] +%= 1 }
        }
    }
    pub static fun isPrivateViolation(_ syms: Span<u64>, symIdx: u32, curFileId: u32) -> bool { symIdx != 0xFFFF_FFFF && (SemaTable.symbolFlags(syms, symIdx) & 8) != 0 && SemaTable.symbolFileIdentifier(syms, symIdx) != curFileId }
    pub static fun checkResolvedSymbol(_ syms: Span<u64>, symIdx: u32, argc: u32, curFileId: u32, callTok: u32, rep: inout Span<u32>) {
        if symIdx == 0xFFFF_FFFF || rep.count < 3 { return }
        let fl: u32 = SemaTable.symbolFlags(syms, symIdx)
        if SelfHostCheckWalk.isPrivateViolation(syms, symIdx: symIdx, curFileId: curFileId) { SelfHostCheckWalk.recordFirstErrTok(&rep, tok: callTok, subKind: 5)
            rep[2] +%= 1 }
        if (fl & 0xE0) == 0 {
            let maxA: u32 = SemaTable.symbolParameterCount(syms, symIdx)
            let defA: u32 = SemaTable.symbolDefaultParameterCount(syms, symIdx)
            if argc < (maxA >= defA ? (maxA -% defA) : 0) || argc > maxA { SelfHostCheckWalk.recordFirstErrTok(&rep, tok: callTok, subKind: 5)
                rep[2] +%= 1 }
        }
    }
    pub static fun lookupOwnerForLocal(_ src: Span<u8>, _ tokens: Span<u64>, _ lkeys: Span<u32>, _ lowners: Span<u32>, lcnt: usize, nameTok: u32) -> u32 {
        let h: u32 = SelfHostCheckWalk.hashIdentTok(src, tokens, tokIdx: nameTok)
        var i: usize = lcnt
        while i > 0 limit 512 { i -%= 1
            if i < lkeys.count && lkeys[i] == h { return lowners[i] } }
        0xFFFF_FFFF
    }
    private static fun checkIntrinsicHit(_ src: Span<u8>, _ tokens: Span<u64>, ownerKind: u8, callTok: u32, argc: u32, rep: inout Span<u32>) -> bool {
        let desc: u64 = IntrinsicRegistry.lookupToken(src, tokens, ownerKind: ownerKind, nameTok: callTok)
        if desc == 0 { return false }
        if (argc < IntrinsicRegistry.descMinArity(desc) || argc > IntrinsicRegistry.descMaxArity(desc)) && rep.count >= 3 { SelfHostCheckWalk.recordFirstErrTok(&rep, tok: callTok, subKind: IntrinsicRegistry.diagUnknownOrArity)
            rep[2] +%= 1
            return true }
        let reqFeat: u32 = TargetProp.requiredFeaturesForIntrinsic(src, tokens, ownerKind: ownerKind, nameTok: callTok, desc: desc)
        if reqFeat != 0 && rep.count >= 3 && !TargetProp.isFeatureAvailable(rep.count >= 11 ? rep[10] : 0, reqFeat: reqFeat) { SelfHostCheckWalk.recordFirstErrTok(&rep, tok: callTok, subKind: IntrinsicRegistry.diagMissingFeature)
            rep[2] +%= 1 }
        true
    }
    private static fun hasTargetAttr(_ rep: Span<u32>) -> bool { rep.count < 12 || (rep[11] & 2) != 0 }
    private static fun checkCallTargetFast(_ src: Span<u8>, _ tokens: Span<u64>, _ syms: Span<u64>, symCount: u32, _ meta: Span<u32>, curFid: u32, rep: inout Span<u32>) {
        if meta[0] == 0xFFFF_FFFF || (!SelfHostCheckWalk.hasTargetAttr(rep) && SemaTable.symbolFileIdentifier(syms, meta[0]) == curFid) { return }
        let tDiag: u32 = SymbolsTarget.checkCallTarget(src, tokens, syms, symCount: symCount, symIdx: meta[0], ownerTok: meta[6], callTok: meta[5], curFileId: curFid, rep10: rep.count >= 11 ? rep[10] : 0)
        if tDiag != 0 && rep.count >= 3 { SelfHostCheckWalk.recordFirstErrTok(&rep, tok: meta[5], subKind: tDiag)
            rep[2] +%= 1 }
    }
    private static fun checkNonIntrinsicCall(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, symCount: u32, _ lkeys: Span<u32>, _ lowners: Span<u32>, lcnt: usize, _ meta: Span<u32>, rep: inout Span<u32>) {
        if SelfHostCheckWalk.hasCallLabelMismatch(src, tokens, ast, extra, syms, symIdx: meta[0], callNode: meta[1], argc: meta[2], isInst: meta[3] != 0) && rep.count >= 3 { SelfHostCheckWalk.recordFirstErrTok(&rep, tok: meta[5], subKind: 214)
            rep[2] +%= 1
            return }
        let curFid: u32 = rep.count >= 8 ? rep[7] : 0
        SelfHostCheckWalk.checkResolvedSymbol(syms, symIdx: meta[0], argc: meta[4], curFileId: curFid, callTok: meta[5], &rep)
        let ioTok: u32 = CheckerSoundness.checkCallMissingInout(src, tokens, ast, extra, syms, symCount: symCount, lkeys, lowners, lcnt: lcnt, meta, curFid: curFid)
        if ioTok != 0xFFFF_FFFF && rep.count >= 3 { SelfHostCheckWalk.recordFirstErrTok(&rep, tok: ioTok, subKind: 107)
            rep[2] +%= 1 }
        SelfHostCheckWalk.checkCallTargetFast(src, tokens, syms, symCount: symCount, meta, curFid: curFid, &rep)
    }
    private static fun isUpperIdentTok(_ src: Span<u8>, _ tokens: Span<u64>, tok: u32) -> bool {
        let off: usize = (tok as usize) < tokens.count ? tokenOffset(tokens[tok as usize]) : src.count
        off < src.count && src[off] >= 65 && src[off] <= 90
    }
    private static fun isClosedIntrMiss(intrOwner: u8, symIdx: u32, callTok: u32, rep: inout Span<u32>) -> bool {
        if intrOwner == 0 || symIdx != 0xFFFF_FFFF || !IntrinsicRegistry.isClosedIntrinsicOwner(intrOwner) { return false }
        if rep.count >= 3 { SelfHostCheckWalk.recordFirstErrTok(&rep, tok: callTok, subKind: IntrinsicRegistry.diagUnknownOrArity)
            rep[2] +%= 1 }
        true
    }
    pub static fun checkMemberCall(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, symbolCount: u32, _ lkeys: Span<u32>, _ lowners: Span<u32>, lcnt: usize, callNode: u32, curFileId: u32, rep: inout Span<u32>) {
        let callee: u32 = AstArena.nodeA(ast, callNode)
        let argc: u32 = AstArena.nodeAux(ast, callNode)
        let recvN: u32 = AstArena.nodeA(ast, callee)
        let btok: u32 = AstArena.nodeToken(ast, recvN)
        if AstArena.nodeKind(ast, recvN) != AstKind.ident || (btok as usize) >= tokens.count { return }
        let isType: bool = SelfHostCheckWalk.isUpperIdentTok(src, tokens, tok: btok)
        let otok: u32 = isType ? btok : SelfHostCheckWalk.lookupOwnerForLocal(src, tokens, lkeys, lowners, lcnt: lcnt, nameTok: btok)
        if otok == 0xFFFF_FFFF { return }
        let callTok: u32 = AstArena.nodeToken(ast, callee)
        let intrOwner: u8 = IntrinsicRegistry.ownerKindFromToken(src, tokens, ownerTok: otok)
        if intrOwner != 0 && SelfHostCheckWalk.checkIntrinsicHit(src, tokens, ownerKind: intrOwner, callTok: callTok, argc: argc, &rep) { return }
        let effArgc: u32 = isType ? argc : (argc +% 1)
        let symIdx: u32 = CheckerSoundness.resolveMemberSym(src, tokens, ast, extra, syms, symCount: symbolCount, otok: otok, callTok: callTok, callNode: callNode, argc: argc, effArgc: effArgc)
        if SelfHostCheckWalk.isClosedIntrMiss(intrOwner: intrOwner, symIdx: symIdx, callTok: callTok, &rep) { return }
        if CheckerSoundness.isUnimportedMemberCall(src, tokens, syms, symCount: symbolCount, isType: isType, symIdx: symIdx, intrOwner: intrOwner, otok: otok) { SelfHostCheckWalk.recordFirstErrTok(&rep, tok: otok, subKind: 301)
            if rep.count >= 3 { rep[2] +%= 1 }
            return }
        var meta = Span<u32>(stack: 7)
        CheckerSoundness.packCallMeta(symIdx: symIdx, callNode: callNode, argc: argc, isInst: isType ? 0 : 1, effArgc: effArgc, callTok: callTok, ownerTok: otok, &meta)
        SelfHostCheckWalk.checkNonIntrinsicCall(src, tokens, ast, extra, syms, symCount: symbolCount, lkeys, lowners, lcnt: lcnt, meta, &rep)
    }
    private static fun isHeapSpanLabel(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, node: u32, argc: u32) -> bool {
        let off = AstArena.nodeB(ast, node) as usize
        let lim: usize = argc <= 32 ? (argc as usize) : 32
        for i in 0..lim {
            if off +% i >= extra.count { break }
            let rawLbl: u32 = AstArena.nodeToken(ast, extra[off +% i])
            if rawLbl == 0 || ((rawLbl -% 1) as usize) >= tokens.count { continue }
            let lt: u64 = tokens[(rawLbl -% 1) as usize]
            if AstArena.tokenIsWord(src, lt, 0x70616568, len: 4) || AstArena.tokenIsWord(src, lt, 0x64657070616D, len: 6) || AstArena.tokenIsWord(src, lt, 0x7974696361706163, len: 8) { return true }
        }
        false
    }
    private static fun isHeapAllocSpanCtor(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, node: u32, callee: u32, argc: u32) -> bool {
        let cTok: u32 = AstArena.nodeToken(ast, callee)
        if argc == 0 || (cTok as usize) >= tokens.count { return false }
        let ct: u64 = tokens[cTok as usize]
        (AstArena.tokenIsWord(src, ct, 0x6E617053, len: 4) || AstArena.tokenMatches(src, ct, b"OutputSpan") || AstArena.tokenMatches(src, ct, b"OutputRawSpan")) && SelfHostCheckWalk.isHeapSpanLabel(src, tokens, ast, extra, node: node, argc: argc)
    }
    private static fun isHeapAllocMember(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, callee: u32) -> bool {
        let mTok: u32 = AstArena.nodeToken(ast, callee)
        if (mTok as usize) >= tokens.count { return false }
        let t: u64 = tokens[mTok as usize]
        if AstArena.tokenIsWord(src, t, 0x657461636F6C6C61, len: 8) || AstArena.tokenIsWord(src, t, 0x636F6C6C616572, len: 7) { return true }
        let bTok: u32 = AstArena.nodeToken(ast, AstArena.nodeA(ast, callee))
        if (bTok as usize) >= tokens.count { return false }
        let bt: u64 = tokens[bTok as usize]
        (AstArena.tokenIsWord(src, bt, 0x66754270616548, len: 7) || AstArena.tokenIsLongWord(src, bt, 0x6152656661736E55, 0x72656666754277, len: 15)) && (AstArena.tokenIsWord(src, t, 0x636F6C6C61, len: 5) || AstArena.tokenIsWord(src, t, 0x70616D6D, len: 4))
    }
    private static fun isBuiltinCallName(_ src: Span<u8>, _ t: u64) -> bool {
        let m = AstArena.tokenMatches(src, t, b"expect") || AstArena.tokenMatches(src, t, b"require") || AstArena.tokenMatches(src, t, b"assert") || AstArena.tokenMatches(src, t, b"sizeof") || AstArena.tokenMatches(src, t, b"alignof") || AstArena.tokenMatches(src, t, b"panic")
        m || AstArena.tokenMatches(src, t, b"trap") || AstArena.tokenMatches(src, t, b"print") || AstArena.tokenMatches(src, t, b"println") || AstArena.tokenMatches(src, t, b"move") || AstArena.tokenMatches(src, t, b"consume") || AstArena.tokenMatches(src, t, b"old")
    }
    private static fun maybeRecordUnboundDirect(_ src: Span<u8>, _ tokens: Span<u64>, _ lkeys: Span<u32>, lcnt: usize, symIdx: u32, ctok: u32, rep: inout Span<u32>) {
        if symIdx != 0xFFFF_FFFF || (ctok as usize) >= tokens.count { return }
        if SelfHostCheckWalk.lookupOwnerForLocal(src, tokens, lkeys, lkeys, lcnt: lcnt, nameTok: ctok) != 0xFFFF_FFFF { return }
        let b0: u8 = tokenOffset(tokens[ctok as usize]) < src.count ? src[tokenOffset(tokens[ctok as usize])] : 0
        if b0 >= 97 && b0 <= 122 && !SelfHostCheckWalk.isBuiltinCallName(src, tokens[ctok as usize]) { SelfHostCheckWalk.recordFirstErrTok(&rep, tok: ctok, subKind: 301) }
    }
    private static fun checkDirectCall(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, symbolCount: u32, _ lkeys: Span<u32>, _ lowners: Span<u32>, lcnt: usize, node: u32, rep: inout Span<u32>) {
        let callee: u32 = AstArena.nodeA(ast, node)
        let argc: u32 = AstArena.nodeAux(ast, node)
        let ctok: u32 = AstArena.nodeToken(ast, callee)
        if rep.count >= 7 && (rep[6] & 2) != 0 && SelfHostCheckWalk.isHeapAllocSpanCtor(src, tokens, ast, extra, node: node, callee: callee, argc: argc) { SelfHostCheckWalk.recordFirstErrTok(&rep, tok: ctok, subKind: 1)
            rep[2] +%= 1 }
        let symIdx: u32 = SemaTable.lookup(syms, symbolCount: symbolCount, SemaTable.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: ctok))
        if symIdx == 0xFFFF_FFFF && (ctok as usize) < tokens.count && CheckerSoundness.isKnownStdlibType(src, tokens[ctok as usize]) && rep.count >= 3 { SelfHostCheckWalk.recordFirstErrTok(&rep, tok: ctok, subKind: 301)
            rep[2] +%= 1
            return }
        SelfHostCheckWalk.maybeRecordUnboundDirect(src, tokens, lkeys, lcnt: lcnt, symIdx: symIdx, ctok: ctok, &rep)
        var meta = Span<u32>(stack: 7)
        CheckerSoundness.packCallMeta(symIdx: symIdx, callNode: node, argc: argc, isInst: 0, effArgc: argc, callTok: ctok, ownerTok: 0xFFFF_FFFF, &meta)
        SelfHostCheckWalk.checkNonIntrinsicCall(src, tokens, ast, extra, syms, symCount: symbolCount, lkeys, lowners, lcnt: lcnt, meta, &rep)
    }
    pub static fun checkCallNode(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, symbolCount: u32, _ lkeys: Span<u32>, _ lowners: Span<u32>, lcnt: usize, node: u32, rep: inout Span<u32>) {
        if rep.count >= 2 { rep[1] +%= 1 }
        let callee: u32 = AstArena.nodeA(ast, node)
        let ck: u32 = AstArena.nodeKind(ast, callee)
        if ck == AstKind.ident { SelfHostCheckWalk.checkDirectCall(src, tokens, ast, extra, syms, symbolCount: symbolCount, lkeys, lowners, lcnt: lcnt, node: node, &rep)
            return }
        if ck != AstKind.member { return }
        if rep.count >= 7 && (rep[6] & 2) != 0 && SelfHostCheckWalk.isHeapAllocMember(src, tokens, ast, callee: callee) { SelfHostCheckWalk.recordFirstErrTok(&rep, tok: AstArena.nodeToken(ast, callee), subKind: 1)
            rep[2] +%= 1 }
        SelfHostCheckWalk.checkMemberCall(src, tokens, ast, extra, syms, symbolCount: symbolCount, lkeys, lowners, lcnt: lcnt, callNode: node, curFileId: rep.count >= 8 ? rep[7] : 0, &rep)
    }
    pub static fun resolveOwnerTok(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, typeNode: u32, initNode: u32) -> u32 {
        if typeNode != 0 && AstArena.nodeKind(ast, typeNode) == AstKind.typeReference { return AstArena.nodeToken(ast, typeNode) }
        if initNode != 0 && AstArena.nodeKind(ast, initNode) == AstKind.call {
            let callee: u32 = AstArena.nodeA(ast, initNode)
            let ck: u32 = AstArena.nodeKind(ast, callee)
            if ck == AstKind.ident { return AstArena.nodeToken(ast, callee) }
            if ck == AstKind.member {
                let recv: u32 = AstArena.nodeA(ast, callee)
                if AstArena.nodeKind(ast, recv) == AstKind.ident {
                    let rtok: u32 = AstArena.nodeToken(ast, recv)
                    let ok: u8 = IntrinsicRegistry.ownerKindFromToken(src, tokens, ownerTok: rtok)
                    if (ok >= 5 && ok <= 7 || ok == 11) && IntrinsicRegistry.isSimdCtorName(src, tokens, nameTok: AstArena.nodeToken(ast, callee)) { return rtok }
                }
            }
        }
        0xFFFF_FFFF
    }
    pub static fun recordLocalOwner(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, nameTok: u32, typeNode: u32, initNode: u32, lkeys: inout Span<u32>, lowners: inout Span<u32>, lcnt: inout Span<u32>) {
        var otok: u32 = SelfHostCheckWalk.resolveOwnerTok(src, tokens, ast, typeNode: typeNode, initNode: initNode)
        if otok == 0xFFFF_FFFF && typeNode == 0 && initNode != 0 && AstArena.nodeKind(ast, initNode) == AstKind.stringLiteral { otok = AstArena.nodeToken(ast, initNode) }
        if !CheckerSoundness.isRecordableOwnerTok(src, tokens, otok: otok) { return }
        let idx = lcnt[0] as usize
        if idx < lkeys.count { lkeys[idx] = SelfHostCheckWalk.hashIdentTok(src, tokens, tokIdx: nameTok)
            lowners[idx] = otok
            lcnt[0] = (idx +% 1) as u32 }
    }
    private static fun findDefSlotMatch(_ syms: Span<u64>, sbase: usize, defCnt: u32, callH: u32) -> i32 {
        let lim: u32 = defCnt <= 6 ? defCnt : 6
        for ds in 0..(lim as usize) {
            let word: u64 = ds < 4 ? syms[sbase +% 8] : syms[sbase +% 9]
            let sh = (((ds < 4 ? ds : (ds -% 4)) *% 16) as u64)
            if (((word >> sh) & 0xFFFF) as u32) == callH { return ds as i32 }
        }
        -1
    }
    private static fun argLabelHashAt(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, idx: usize) -> u32 {
        if idx >= extra.count { return 0 }
        let rawLbl: u32 = AstArena.nodeToken(ast, extra[idx])
        rawLbl > 0 ? SemaTable.paramLabelHash16(src, tokens, lblTok: rawLbl -% 1) : 0
    }
    private static fun checkCallLabelsLoop(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, sbase: usize, defCnt: u32, firstDef: u32, argOff: usize, argc: u32, isInst: bool) -> bool {
        var prevSlot: i32 = -1
        for i in 0..(argc as usize) {
            let callH: u32 = SelfHostCheckWalk.argLabelHashAt(src, tokens, ast, extra, idx: argOff +% i)
            let matched: i32 = callH != 0 ? SelfHostCheckWalk.findDefSlotMatch(syms, sbase: sbase, defCnt: defCnt, callH: callH) : -1
            if matched < 0 { continue }
            let pos: u32 = (i as u32) +% (isInst ? 1 : 0)
            if matched <= prevSlot || (pos < firstDef && pos != (firstDef +% (matched as u32))) { return true }
            prevSlot = matched
        }
        false
    }
    private static fun hasCallLabelMismatch(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, symIdx: u32, callNode: u32, argc: u32, isInst: bool) -> bool {
        if symIdx == 0xFFFF_FFFF || argc < 2 || syms.count < 40_960 { return false }
        let sbase: usize = (symIdx as usize) *% 10
        let defCnt: u32 = sbase +% 9 < syms.count ? SemaTable.symbolDefaultParameterCount(syms, symIdx) : 0
        if defCnt == 0 || ((syms[sbase +% 9] >> 48) & 0xFFFF) != 0 { return false }
        let maxA: u32 = SemaTable.symbolParameterCount(syms, symIdx)
        SelfHostCheckWalk.checkCallLabelsLoop(src, tokens, ast, extra, syms, sbase: sbase, defCnt: defCnt, firstDef: maxA >= defCnt ? (maxA -% defCnt) : 0, argOff: AstArena.nodeB(ast, callNode) as usize, argc: argc, isInst: isInst)
    }
    private static fun isIntSimdLocal(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ lkeys: Span<u32>, _ lowners: Span<u32>, lcnt: usize, exprN: u32) -> bool {
        if exprN == 0 || AstArena.nodeKind(ast, exprN) != AstKind.ident { return false }
        let otok: u32 = SelfHostCheckWalk.lookupOwnerForLocal(src, tokens, lkeys, lowners, lcnt: lcnt, nameTok: AstArena.nodeToken(ast, exprN))
        let ok: u8 = otok != 0xFFFF_FFFF ? IntrinsicRegistry.ownerKindFromToken(src, tokens, ownerTok: otok) : 0
        if ok != 5 && ok != 6 && ok != 7 && ok != 11 { return false }
        if (otok as usize) +% 2 < tokens.count && tokenKind(tokens[(otok as usize) +% 1]) == 45 {
            let et: u64 = tokens[(otok as usize) +% 2]
            if AstArena.tokenMatches(src, et, b"f32") || AstArena.tokenMatches(src, et, b"f64") { return false }
        }
        true
    }
    private static fun hasBlockExit(_ ast: Span<u32>, _ extra: Span<u32>, blk: u32, depth: u32) -> bool {
        if blk == 0 || depth > 48 { return false }
        let k: u32 = AstArena.nodeKind(ast, blk)
        if k == 20 || k == 19 || k == 24 { return true }
        let off = AstArena.nodeA(ast, blk) as usize
        let p = AstArena.nodeB(ast, blk) as usize
        let lo: usize = k == 14 ? p : off
        let hiRaw: usize = k == 14 ? (p +% 2) : (k == 10 ? (off +% p) : lo)
        let hi: usize = hiRaw <= extra.count ? hiRaw : extra.count
        for idx in lo..hi { if SelfHostCheckWalk.hasBlockExit(ast, extra, blk: extra[idx], depth: depth +% 1) { return true } }
        false
    }
    private static fun checkForCondBound(_ ast: Span<u32>, _ extra: Span<u32>, st: u32, rep: inout Span<u32>) {
        if rep.count < 7 || rep[5] < 2 || (rep[6] & 1) != 0 { return }
        let cn: u32 = AstArena.nodeA(ast, st)
        if AstArena.nodeAux(ast, st) == 0 || (cn != 0 && AstArena.nodeKind(ast, cn) == AstKind.boolLiteral && AstArena.nodeAux(ast, cn) != 0 && !SelfHostCheckWalk.hasBlockExit(ast, extra, blk: AstArena.nodeB(ast, st), depth: 0)) { SelfHostCheckWalk.recordFirstErrTok(&rep, tok: AstArena.nodeToken(ast, st), subKind: 213)
            rep[2] +%= 1 }
    }
    private static fun isStrExpr(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ lkeys: Span<u32>, _ lowners: Span<u32>, lcnt: usize, exprN: u32) -> bool {
        if exprN == 0 { return false }
        let ek: u32 = AstArena.nodeKind(ast, exprN)
        if ek == AstKind.stringLiteral { return true }
        if ek != AstKind.ident { return false }
        let otok: u32 = SelfHostCheckWalk.lookupOwnerForLocal(src, tokens, lkeys, lowners, lcnt: lcnt, nameTok: AstArena.nodeToken(ast, exprN))
        otok != 0xFFFF_FFFF && (otok as usize) < tokens.count && (tokenKind(tokens[otok as usize]) == 29 || AstArena.tokenMatches(src, tokens[otok as usize], b"Str"))
    }
    private static fun isStrLikeLocal(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ lkeys: Span<u32>, _ lowners: Span<u32>, lcnt: usize, exprN: u32) -> bool {
        if exprN == 0 { return false }
        let ek: u32 = AstArena.nodeKind(ast, exprN)
        if ek == AstKind.stringLiteral || (ek == AstKind.binary && AstArena.nodeAux(ast, exprN) == 52) { return true }
        if ek != AstKind.ident { return false }
        let otok: u32 = SelfHostCheckWalk.lookupOwnerForLocal(src, tokens, lkeys, lowners, lcnt: lcnt, nameTok: AstArena.nodeToken(ast, exprN))
        if otok == 0xFFFF_FFFF || (otok as usize) >= tokens.count { return false }
        let t: u64 = tokens[otok as usize]
        AstArena.tokenMatches(src, t, b"Str") || AstArena.tokenMatches(src, t, b"Span") || AstArena.tokenMatches(src, t, b"Substring") || AstArena.tokenMatches(src, t, b"String")
    }
    private static fun checkBinaryTypeError(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ lkeys: Span<u32>, _ lowners: Span<u32>, lcnt: usize, node: u32, rep: inout Span<u32>) {
        let op: u32 = AstArena.nodeAux(ast, node)
        let lhs: u32 = AstArena.nodeA(ast, node)
        let rhs: u32 = AstArena.nodeB(ast, node)
        if op >= 52 && op <= 54 && SelfHostCheckWalk.isIntSimdLocal(src, tokens, ast, lkeys, lowners, lcnt: lcnt, exprN: lhs) { SelfHostCheckWalk.recordFirstErrTok(&rep, tok: AstArena.nodeToken(ast, node), subKind: 418)
            rep[2] +%= 1
            return }
        if op < 52 || op > 62 { return }
        let sL: bool = SelfHostCheckWalk.isStrExpr(src, tokens, ast, lkeys, lowners, lcnt: lcnt, exprN: lhs)
        let sR: bool = SelfHostCheckWalk.isStrExpr(src, tokens, ast, lkeys, lowners, lcnt: lcnt, exprN: rhs)
        if !sL && !sR { return }
        if op == 52 && SelfHostCheckWalk.isStrLikeLocal(src, tokens, ast, lkeys, lowners, lcnt: lcnt, exprN: lhs) && SelfHostCheckWalk.isStrLikeLocal(src, tokens, ast, lkeys, lowners, lcnt: lcnt, exprN: rhs) { return }
        SelfHostCheckWalk.recordFirstErrTok(&rep, tok: AstArena.nodeToken(ast, node), subKind: 101)
        rep[2] +%= 1
    }
    private static fun isNonStrNumericType(_ src: Span<u8>, _ t: u64) -> bool {
        let a = AstArena.tokenMatches(src, t, b"i8") || AstArena.tokenMatches(src, t, b"i16") || AstArena.tokenMatches(src, t, b"i32") || AstArena.tokenMatches(src, t, b"i64") || AstArena.tokenMatches(src, t, b"u8") || AstArena.tokenMatches(src, t, b"u16")
        a || AstArena.tokenMatches(src, t, b"u32") || AstArena.tokenMatches(src, t, b"isize") || AstArena.tokenMatches(src, t, b"usize") || AstArena.tokenMatches(src, t, b"f32") || AstArena.tokenMatches(src, t, b"f64")
    }
    private static fun checkLetInitTypeError(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, st: u32, rep: inout Span<u32>) {
        if rep.count < 3 { return }
        let tyN: u32 = AstArena.nodeA(ast, st)
        let initN: u32 = AstArena.nodeB(ast, st)
        if tyN == 0 || initN == 0 || AstArena.nodeKind(ast, initN) != AstKind.stringLiteral { return }
        let tt = AstArena.nodeToken(ast, tyN) as usize
        if tt >= tokens.count { return }
        let t: u64 = tokens[tt]
        if AstArena.tokenMatches(src, t, b"bool") || (rep.count >= 6 && rep[5] >= 2 && SelfHostCheckWalk.isNonStrNumericType(src, t)) { SelfHostCheckWalk.recordFirstErrTok(&rep, tok: AstArena.nodeToken(ast, initN), subKind: 101)
            rep[2] +%= 1 }
    }
    private static fun checkCallOrCompound(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, symbolCount: u32, _ lkeys: Span<u32>, _ lowners: Span<u32>, lcnt: usize, node: u32, depth: u32, rep: inout Span<u32>) {
        if AstArena.nodeKind(ast, node) == 38 {
            SelfHostCheckWalk.checkCallNode(src, tokens, ast, extra, syms, symbolCount: symbolCount, lkeys, lowners, lcnt: lcnt, node: node, &rep)
            let off = AstArena.nodeB(ast, node) as usize
            let cnt = AstArena.nodeAux(ast, node) as usize
            for i in 0..cnt {
                if off +% i >= extra.count { break }
                let raw: u32 = extra[off +% i]
                SelfHostCheckWalk.checkExpressionWalk(src, tokens, ast, extra, syms, symbolCount: symbolCount, lkeys, lowners, lcnt: lcnt, node: AstArena.nodeKind(ast, raw) == AstKind.callArgument ? AstArena.nodeA(ast, raw) : raw, depth: depth +% 1, &rep)
            }
            return
        }
        var kids = Span<u32>(stack: 16)
        let n: usize = AstExprWalk.directChildren(ast, extra, node: node, includeCallee: true, &kids)
        for i in 0..n { SelfHostCheckWalk.checkExpressionWalk(src, tokens, ast, extra, syms, symbolCount: symbolCount, lkeys, lowners, lcnt: lcnt, node: kids[i], depth: depth +% 1, &rep) }
    }
    private static fun checkUnaryOrBinary(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, symbolCount: u32, _ lkeys: Span<u32>, _ lowners: Span<u32>, lcnt: usize, node: u32, depth: u32, rep: inout Span<u32>) {
        let k: u32 = AstArena.nodeKind(ast, node)
        if k == 36 && rep.count >= 3 { SelfHostCheckWalk.checkBinaryTypeError(src, tokens, ast, lkeys, lowners, lcnt: lcnt, node: node, &rep) }
        else if k == 35 && AstArena.nodeAux(ast, node) == 99 && rep.count >= 7 && (rep[6] & 8) != 0 { SelfHostCheckWalk.recordFirstErrTok(&rep, tok: AstArena.nodeToken(ast, node), subKind: 3)
            rep[2] +%= 1 }
        SelfHostCheckWalk.checkExpressionWalk(src, tokens, ast, extra, syms, symbolCount: symbolCount, lkeys, lowners, lcnt: lcnt, node: AstArena.nodeA(ast, node), depth: depth +% 1, &rep)
        if k == 36 || k == 39 { SelfHostCheckWalk.checkExpressionWalk(src, tokens, ast, extra, syms, symbolCount: symbolCount, lkeys, lowners, lcnt: lcnt, node: AstArena.nodeB(ast, node), depth: depth +% 1, &rep) }
    }
    private static fun isLeafExprKind(_ k: u32) -> bool { (k >= 30 && k <= 34) || k == 45 }
    private static fun isUnaryOrBinaryKind(_ k: u32) -> bool { k == 35 || k == 36 || (k >= 39 && k <= 44 && k != 42) }
    pub static fun checkExpressionWalk(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, symbolCount: u32, _ lkeys: Span<u32>, _ lowners: Span<u32>, lcnt: usize, node: u32, depth: u32, rep: inout Span<u32>) {
        if node == 0 || depth > 64 { return }
        let k: u32 = AstArena.nodeKind(ast, node)
        if SelfHostCheckWalk.isLeafExprKind(k) {
            if k == 32 && rep.count >= 3 && CheckerSoundness.hasNonInterpStruct(src, tokens, syms, symCount: symbolCount, lkeys, lowners, lcnt: lcnt, strTok: AstArena.nodeToken(ast, node)) { SelfHostCheckWalk.recordFirstErrTok(&rep, tok: AstArena.nodeToken(ast, node), subKind: 106)
                rep[2] +%= 1 }
            return
        }
        if SelfHostCheckWalk.isUnaryOrBinaryKind(k) { SelfHostCheckWalk.checkUnaryOrBinary(src, tokens, ast, extra, syms, symbolCount: symbolCount, lkeys, lowners, lcnt: lcnt, node: node, depth: depth, &rep)
            return }
        SelfHostCheckWalk.checkCallOrCompound(src, tokens, ast, extra, syms, symbolCount: symbolCount, lkeys, lowners, lcnt: lcnt, node: node, depth: depth, &rep)
    }
    private static fun checkUnsafeBlock(_ ast: Span<u32>, st: u32, rep: inout Span<u32>) {
        if AstArena.nodeKind(ast, st) == AstKind.block && AstArena.nodeAux(ast, st) == 2 && rep.count >= 7 && (rep[6] & 8) != 0 { SelfHostCheckWalk.recordFirstErrTok(&rep, tok: AstArena.nodeToken(ast, st), subKind: 3)
            rep[2] +%= 1 }
    }
    private static fun checkControlStmt(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, symbolCount: u32, lkeys: inout Span<u32>, lowners: inout Span<u32>, lcnt: inout Span<u32>, st: u32, depth: u32, rep: inout Span<u32>) {
        let k: u32 = AstArena.nodeKind(ast, st)
        if k == AstKind.ifStatement {
            let condN: u32 = AstArena.nodeA(ast, st)
            SelfHostCheckWalk.checkExpressionWalk(src, tokens, ast, extra, syms, symbolCount: symbolCount, lkeys, lowners, lcnt: lcnt[0] as usize, node: condN, depth: 0, &rep)
            let pair = AstArena.nodeB(ast, st) as usize
            if pair +% 1 < extra.count {
                var pm = Span<u32>(stack: 2)
                TargetProp.evalPredicateMask(src, tokens, ast, condNode: condN, depth: 0, &pm)
                let s0: u32 = SymbolsTarget.pushNarrowedCtxRep(&rep, predMask: pm[0])
                SelfHostCheckWalk.checkBlockWalk(src, tokens, ast, extra, syms, symbolCount: symbolCount, &lkeys, &lowners, &lcnt, blk: extra[pair], depth: depth +% 1, &rep)
                TargetProp.restoreRep(&rep, saved: s0)
                let s1: u32 = SymbolsTarget.pushNarrowedCtxRep(&rep, predMask: pm[1])
                SelfHostCheckWalk.checkBlockWalk(src, tokens, ast, extra, syms, symbolCount: symbolCount, &lkeys, &lowners, &lcnt, blk: extra[pair +% 1], depth: depth +% 1, &rep)
                TargetProp.restoreRep(&rep, saved: s1)
            }
            return
        }
        if k == AstKind.switchStatement {
            let scrut: u32 = AstArena.nodeA(ast, st)
            SelfHostCheckWalk.checkExpressionWalk(src, tokens, ast, extra, syms, symbolCount: symbolCount, lkeys, lowners, lcnt: lcnt[0] as usize, node: scrut, depth: 0, &rep)
            let fk: u32 = TargetFactsEval.targetMemberKind(src, tokens, ast, node: scrut)
            let off = AstArena.nodeB(ast, st) as usize
            let cnt = AstArena.nodeAux(ast, st) as usize
            var cov = Span<u32>(stack: 1)
            for i in 0..cnt {
                if off +% i >= extra.count { break }
                let arm: u32 = extra[off +% i]
                let sv: u32 = SymbolsTarget.pushSwitchArmCtxRep(src, tokens, ast, extra, fk: fk, armNode: arm, &cov, &rep)
                SelfHostCheckWalk.checkBlockWalk(src, tokens, ast, extra, syms, symbolCount: symbolCount, &lkeys, &lowners, &lcnt, blk: AstArena.nodeB(ast, arm), depth: depth +% 1, &rep)
                TargetProp.restoreRep(&rep, saved: sv)
            }
            return
        }
        if k == AstKind.doCatchStatement {
            SelfHostCheckWalk.checkBlockWalk(src, tokens, ast, extra, syms, symbolCount: symbolCount, &lkeys, &lowners, &lcnt, blk: AstArena.nodeA(ast, st), depth: depth +% 1, &rep)
            SelfHostCheckWalk.checkBlockWalk(src, tokens, ast, extra, syms, symbolCount: symbolCount, &lkeys, &lowners, &lcnt, blk: AstArena.nodeB(ast, st), depth: depth +% 1, &rep)
        } else if k == AstKind.deferStatement || k == AstKind.block {
            SelfHostCheckWalk.checkUnsafeBlock(ast, st: st, &rep)
            SelfHostCheckWalk.checkBlockWalk(src, tokens, ast, extra, syms, symbolCount: symbolCount, &lkeys, &lowners, &lcnt, blk: k == AstKind.block ? st : AstArena.nodeA(ast, st), depth: depth +% 1, &rep)
        }
    }
    pub static fun checkStatementWalk(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, symbolCount: u32, lkeys: inout Span<u32>, lowners: inout Span<u32>, lcnt: inout Span<u32>, st: u32, depth: u32, rep: inout Span<u32>) {
        switch AstArena.nodeKind(ast, st) {
            case 18 {
                SelfHostCheckWalk.checkForCondBound(ast, extra, st: st, &rep)
                SelfHostCheckWalk.checkExpressionWalk(src, tokens, ast, extra, syms, symbolCount: symbolCount, lkeys, lowners, lcnt: lcnt[0] as usize, node: AstArena.nodeA(ast, st), depth: 0, &rep)
                SelfHostCheckWalk.checkBlockWalk(src, tokens, ast, extra, syms, symbolCount: symbolCount, &lkeys, &lowners, &lcnt, blk: AstArena.nodeB(ast, st), depth: depth +% 1, &rep)
            }
            case 17 {
                SelfHostCheckWalk.checkConstRange(src, tokens, ast, extra, node: st, &rep)
                SelfHostCheckWalk.checkBlockWalk(src, tokens, ast, extra, syms, symbolCount: symbolCount, &lkeys, &lowners, &lcnt, blk: AstArena.nodeB(ast, st), depth: depth +% 1, &rep)
            }
            case 11, 12 {
                SelfHostCheckWalk.recordLocalOwner(src, tokens, ast, nameTok: AstArena.nodeToken(ast, st), typeNode: AstArena.nodeA(ast, st), initNode: AstArena.nodeB(ast, st), &lkeys, &lowners, &lcnt)
                SelfHostCheckWalk.checkLetInitTypeError(src, tokens, ast, st: st, &rep)
                if AstArena.nodeAux(ast, st) != 0 { SelfHostCheckWalk.checkStatementWalk(src, tokens, ast, extra, syms, symbolCount: symbolCount, &lkeys, &lowners, &lcnt, st: AstArena.nodeB(ast, st), depth: depth +% 1, &rep) }
                else { SelfHostCheckWalk.checkExpressionWalk(src, tokens, ast, extra, syms, symbolCount: symbolCount, lkeys, lowners, lcnt: lcnt[0] as usize, node: AstArena.nodeB(ast, st), depth: 0, &rep) }
            }
            case 13 { SelfHostCheckWalk.checkExpressionWalk(src, tokens, ast, extra, syms, symbolCount: symbolCount, lkeys, lowners, lcnt: lcnt[0] as usize, node: AstArena.nodeB(ast, st), depth: 0, &rep) }
            case 19 {
                let rExpr: u32 = AstArena.nodeA(ast, st)
                SelfHostCheckWalk.checkScalarRetStr(src, tokens, ast, lkeys, lowners, lcnt: lcnt[0] as usize, exprN: rExpr, &rep)
                SelfHostCheckWalk.checkExpressionWalk(src, tokens, ast, extra, syms, symbolCount: symbolCount, lkeys, lowners, lcnt: lcnt[0] as usize, node: rExpr, depth: 0, &rep)
            }
            case 22, 24, 25 { SelfHostCheckWalk.checkExpressionWalk(src, tokens, ast, extra, syms, symbolCount: symbolCount, lkeys, lowners, lcnt: lcnt[0] as usize, node: AstArena.nodeA(ast, st), depth: 0, &rep) }
            default { SelfHostCheckWalk.checkControlStmt(src, tokens, ast, extra, syms, symbolCount: symbolCount, &lkeys, &lowners, &lcnt, st: st, depth: depth, &rep) }
        }
    }
    private static fun checkScalarRetStr(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ lkeys: Span<u32>, _ lowners: Span<u32>, lcnt: usize, exprN: u32, rep: inout Span<u32>) {
        if rep.count >= 7 && (rep[6] & 4) != 0 && SelfHostCheckWalk.isStrExpr(src, tokens, ast, lkeys, lowners, lcnt: lcnt, exprN: exprN) { SelfHostCheckWalk.recordFirstErrTok(&rep, tok: AstArena.nodeToken(ast, exprN), subKind: 101)
            rep[2] +%= 1 }
    }
    private static fun checkTailStmtRet(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ lkeys: Span<u32>, _ lowners: Span<u32>, lcnt: usize, st: u32, isTail: bool, rep: inout Span<u32>) {
        if isTail && AstArena.nodeKind(ast, st) == AstKind.expressionStatement && AstArena.nodeAux(ast, st) == 0 { SelfHostCheckWalk.checkScalarRetStr(src, tokens, ast, lkeys, lowners, lcnt: lcnt, exprN: AstArena.nodeA(ast, st), &rep) }
    }
    pub static fun checkBlockWalk(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, symbolCount: u32, lkeys: inout Span<u32>, lowners: inout Span<u32>, lcnt: inout Span<u32>, blk: u32, depth: u32, rep: inout Span<u32>) {
        if blk == 0 || depth > 64 { return }
        if AstArena.nodeKind(ast, blk) != AstKind.block { SelfHostCheckWalk.checkStatementWalk(src, tokens, ast, extra, syms, symbolCount: symbolCount, &lkeys, &lowners, &lcnt, st: blk, depth: depth +% 1, &rep)
            return }
        let savedMask: u32 = rep.count >= 11 ? rep[10] : 0
        let savedF6: u32 = CheckerSoundness.pushScalarRetFlag(src, tokens, bodyTok: AstArena.nodeToken(ast, blk), depth: depth, &rep)
        if SelfHostCheckWalk.hasTargetAttr(rep) { SymbolsTarget.narrowBodyEnclosingRep(src, tokens, ast, blk: blk, depth: depth, &rep) }
        let off = AstArena.nodeA(ast, blk) as usize
        let cnt = AstArena.nodeB(ast, blk) as usize
        for i in 0..cnt {
            if off +% i >= extra.count { break }
            let st: u32 = extra[off +% i]
            SelfHostCheckWalk.checkStatementWalk(src, tokens, ast, extra, syms, symbolCount: symbolCount, &lkeys, &lowners, &lcnt, st: st, depth: depth, &rep)
            SelfHostCheckWalk.checkTailStmtRet(src, tokens, ast, lkeys, lowners, lcnt: lcnt[0] as usize, st: st, isTail: depth == 0 && i +% 1 == cnt, &rep)
            SymbolsTarget.applyEarlyReturnCtxRep(src, tokens, ast, extra, st: st, &rep)
        }
        if rep.count >= 7 { rep[6] = savedF6 }
        if rep.count >= 11 { rep[10] = savedMask }
    }
}
test "SelfHostCheckWalk enforces E0412/E0413/E0418/E0213 and empty/non-block dispatch" {
    let src: Span<u8> = b"Bits popcount32 bogus Simd4 sha256h v"
    var toks = Span<u64>(stack: 8)
    toks[0] = (0 as u64) | ((4 as u64) << 32) | ((25 as u64) << 56)
    toks[1] = (5 as u64) | ((10 as u64) << 32) | ((25 as u64) << 56)
    toks[2] = (16 as u64) | ((5 as u64) << 32) | ((25 as u64) << 56)
    toks[3] = (22 as u64) | ((5 as u64) << 32) | ((25 as u64) << 56)
    toks[4] = (28 as u64) | ((7 as u64) << 32) | ((25 as u64) << 56)
    toks[5] = (36 as u64) | ((1 as u64) << 32) | ((25 as u64) << 56)
    var ast = Span<u32>(stack: 96)
    var extra = Span<u32>(stack: 8)
    var syms = Span<u64>(stack: 8)
    var lk = Span<u32>(stack: 4)
    var lo = Span<u32>(stack: 4)
    var lc = Span<u32>(stack: 1)
    var st = Span<u32>(stack: 8)
    st[1] = 1
    var rep = Span<u32>(stack: 12)
    let emptyBlk: u32 = AstArena.alloc(&ast, &st, kind: AstKind.block, aux: 0, tok: 0, a: 0, b: 0)
    SelfHostCheckWalk.checkBlockWalk(src, toks, ast, extra, syms, symbolCount: 0, &lk, &lo, &lc, blk: emptyBlk, depth: 0, &rep)
    let rBits: u32 = AstArena.alloc(&ast, &st, kind: AstKind.ident, aux: 0, tok: 0, a: 0, b: 0)
    let mOk: u32 = AstArena.alloc(&ast, &st, kind: AstKind.member, aux: 0, tok: 1, a: rBits, b: 0)
    SelfHostCheckWalk.checkCallNode(src, toks, ast, extra, syms, symbolCount: 0, lk, lo, lcnt: 0, node: AstArena.alloc(&ast, &st, kind: AstKind.call, aux: 1, tok: 1, a: mOk, b: 0), &rep)
    expect(rep[2] == 0)
    SelfHostCheckWalk.checkCallNode(src, toks, ast, extra, syms, symbolCount: 0, lk, lo, lcnt: 0, node: AstArena.alloc(&ast, &st, kind: AstKind.call, aux: 2, tok: 1, a: mOk, b: 0), &rep)
    expect(rep[2] == 1 && rep[9] == 412)
    var repB = Span<u32>(stack: 12)
    SelfHostCheckWalk.checkCallNode(src, toks, ast, extra, syms, symbolCount: 0, lk, lo, lcnt: 0, node: AstArena.alloc(&ast, &st, kind: AstKind.call, aux: 1, tok: 2, a: AstArena.alloc(&ast, &st, kind: AstKind.member, aux: 0, tok: 2, a: rBits, b: 0), b: 0), &repB)
    expect(repB[2] == 1 && repB[9] == 412)
    var repW = Span<u32>(stack: 12)
    repW[10] = IntrinsicRegistry.encodeTargetMask(IntrinsicRegistry.wasm32Features)
    SelfHostCheckWalk.checkCallNode(src, toks, ast, extra, syms, symbolCount: 0, lk, lo, lcnt: 0, node: AstArena.alloc(&ast, &st, kind: AstKind.call, aux: 2, tok: 4, a: AstArena.alloc(&ast, &st, kind: AstKind.member, aux: 0, tok: 4, a: AstArena.alloc(&ast, &st, kind: AstKind.ident, aux: 0, tok: 3, a: 0, b: 0), b: 0), b: 0), &repW)
    expect(repW[2] == 1 && repW[9] == 413)
    var rep2 = Span<u32>(stack: 12)
    lk[0] = SelfHostCheckWalk.hashIdentTok(src, toks, tokIdx: 5)
    lo[0] = 3
    let idV: u32 = AstArena.alloc(&ast, &st, kind: AstKind.ident, aux: 0, tok: 5, a: 0, b: 0)
    SelfHostCheckWalk.checkExpressionWalk(src, toks, ast, extra, syms, symbolCount: 0, lk, lo, lcnt: 1, node: AstArena.alloc(&ast, &st, kind: AstKind.binary, aux: 52, tok: 5, a: idV, b: idV), depth: 0, &rep2)
    expect(rep2[2] == 1 && rep2[9] == 418)
    var rep3 = Span<u32>(stack: 12)
    rep3[5] = 2
    SelfHostCheckWalk.checkStatementWalk(src, toks, ast, extra, syms, symbolCount: 0, &lk, &lo, &lc, st: AstArena.alloc(&ast, &st, kind: AstKind.forCondition, aux: 1, tok: 0, a: AstArena.alloc(&ast, &st, kind: AstKind.boolLiteral, aux: 1, tok: 0, a: 0, b: 0), b: emptyBlk), depth: 0, &rep3)
    expect(rep3[2] == 1 && rep3[9] == 213)
}
