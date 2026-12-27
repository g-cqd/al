/// `al` Stage-1 Symbol & Type Table (SH2).
///
/// Resolves types (`u8`..`usize`, `bool`, `void`, `Str`, `Span<T>`) and indexes all top-level
/// functions and `struct` static methods into a flat L1-resident `Span<u64>` symbol table
/// (canonical stride-10 words per symbol).
proven mod compiler.sema.symbols_overload

use compiler.sema.symbols_defaults
use compiler.sema.symbols_meta
use compiler.sema.symbols_proto
use compiler.sema.symbols_traits
use compiler.sema.symbols_ty

use compiler.abi.wire
use compiler.ast.arena
use compiler.ast.tok_hash
use compiler.parser.cursor

/// Compact 4-bit type tags (`0..15`) for Stage-1 self-hosting (`bootstrap/` subset).
pub struct SemaOverload {
    pub static fun overloadQualHash(
        _ src: Span<u8>, _ tokens: Span<u64>, ownerPrefix: u64, nameToken: u32, pCount: u32, allLblHash: u32
    ) -> u64 {
        SemaProto.taggedQualHash(src, tokens, ownerPrefix: ownerPrefix, nameToken: nameToken, tag: SemaDefaults.overloadTag(pCount: pCount, allLblHash: allLblHash))
    }

    /// Computes a deterministic 12-bit tag (`1..4095`, always distinct from `overloadTag`) for a throwing overload.
    pub static fun throwsOverloadTag(pCount: u32, allLblHash: u32) -> u32 {
        let baseTag: u32 = SemaDefaults.overloadTag(pCount: pCount, allLblHash: allLblHash)
        let mixed: u32 = (baseTag ^ 0x05A5) & 0x0FFF
        mixed != 0 && mixed != baseTag ? mixed : ((baseTag +% 1) & 0x0FFF)
    }

    /// Computes the FNV-1a key of a secondary throwing overload (`[Owner.]name_ov<throwsTag>`).
    pub static fun throwsOverloadQualHash(
        _ src: Span<u8>, _ tokens: Span<u64>, ownerPrefix: u64, nameToken: u32, pCount: u32, allLblHash: u32
    ) -> u64 {
        SemaProto.taggedQualHash(src, tokens, ownerPrefix: ownerPrefix, nameToken: nameToken, tag: SemaOverload.throwsOverloadTag(pCount: pCount, allLblHash: allLblHash))
    }

    /// Returns a 12-bit overload tag (`1..4095`) if `functionNode` was registered as a secondary overload (method or free throwing/non-throwing), or `0`.
    pub static fun methodOverloadTagForDecl(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, symCount: u32, ownerToken: u32, functionNode: u32, pOffset: usize, pCount: usize
    ) -> u32 {
        let nameTok: u32 = AstArena.nodeToken(ast, functionNode)
        let pref: u64 = ownerToken != 0xFFFF_FFFF ? SemaMeta.ownerPrefixHash(src, tokens, ownerToken: ownerToken) : 0
        let allLblH: u32 = SemaDefaults.paramLabelsHash16(src, tokens, ast, extra, pOffset: pOffset, pCount: pCount)
        if (AstArena.nodeAux(ast, functionNode) & 4) != 0 {
            let thH: u64 = SemaOverload.throwsOverloadQualHash(src, tokens, ownerPrefix: pref, nameToken: nameTok, pCount: pCount as u32, allLblHash: allLblH)
            return SemaMeta.lookup(syms, symbolCount: symCount, thH) != 0xFFFF_FFFF ? SemaOverload.throwsOverloadTag(pCount: pCount as u32, allLblHash: allLblH) : 0
        }
        let ovH: u64 = SemaOverload.overloadQualHash(src, tokens, ownerPrefix: pref, nameToken: nameTok, pCount: pCount as u32, allLblHash: allLblH)
        SemaMeta.lookup(syms, symbolCount: symCount, ovH) != 0xFFFF_FFFF ? SemaDefaults.overloadTag(pCount: pCount as u32, allLblHash: allLblH) : 0
    }

    /// Computes a compact 12-bit label signature token `0xFFFF_E000 | (hash & 0x0FFF)` for labeled `init(...)` overloads,
    /// or `0xFFFF_FF80 + arity` for unlabeled `init(...)`, guaranteeing distinct same-arity labeled constructors never collide (RT-31 HIGH-2).
    pub static fun initSynthToken(_ src: Span<u8>, _ tokens: Span<u64>, pCount: u32, firstLabelTok: u32) -> u32 {
        if firstLabelTok == 0xFFFF_FFFF || (firstLabelTok as usize) >= tokens.count {
            return pCount < 16 ? (0xFFFF_FF80 +% pCount) : 0xFFFF_FFDD
        }
        let lt: u64 = tokens[firstLabelTok as usize]
        let lo: usize = tokenOffset(lt)
        let ll: usize = tokenLength(lt)
        if ll == 1 && lo < src.count && src[lo] == 95 {
            return pCount < 16 ? (0xFFFF_FF80 +% pCount) : 0xFFFF_FFDD
        }
        let h: u64 = TokHash.fnv64Continue(TokHash.basis64 ^ (pCount as u64), src, off: lo, len: ll)
        let tag = (((h ^ (h >> 32)) ^ (h >> 16)) & 0x0FFF) as u32
        0xFFFF_E000 | tag
    }

    pub static fun hashFirstLabel(_ hIn: u64, _ src: Span<u8>, _ tokens: Span<u64>, lblTok: u32) -> u64 {
        if lblTok == 0xFFFF_FFFF || (lblTok as usize) >= tokens.count {
            return hIn
        }
        let lt: u64 = tokens[lblTok as usize]
        let lo: usize = tokenOffset(lt)
        let ll: usize = tokenLength(lt)
        if ll == 1 && lo < src.count && src[lo] == 95 {
            return hIn
        }
        TokHash.fnv64Continue(TokHash.fnv64Mix(hIn, 58), src, off: lo, len: ll)
    }

    /// Computes FNV-1a hash of `Owner.init#<pCount>[:<firstLabel>]` for overloaded `init(...)`.
    pub static fun initMethodHash(_ src: Span<u8>, _ tokens: Span<u64>, ownerToken: u32, pCount: u32, firstLabelTok: u32) -> u64 {
        var h: u64 = (ownerToken == 0xFFFF_FE01 || ownerToken == 0xFFFF_FE02)
            ? SemaMeta.ownerPrefixHash(src, tokens, ownerToken: ownerToken)
            : TokHash.basis64
        if ownerToken != 0xFFFF_FFFF && (ownerToken as usize) < tokens.count {
            h = TokHash.fnv64Mix(TokHash.fnv64ContinueTokenAt(h, src, tokens, ownerToken), 0x2E)
        }
        h = TokHash.fnv64Continue(h, b"init", off: 0, len: 4)
        if pCount < 16 {
            h = TokHash.fnv64Mix(TokHash.fnv64Mix(h, 35), (48 +% (pCount & 15)) as u8)
        }
        SemaOverload.hashFirstLabel(h, src, tokens, lblTok: firstLabelTok)
    }

    private static fun isDeclStop(_ tk: u8) -> bool { tk == 33 || tk == 34 || tk == 40 || tk == 6 || tk == 7 || tk == 8 }

    private static fun isTargetToken(_ src: Span<u8>, _ tok: u64) -> bool {
        tokenKind(tok) == 32 && AstArena.tokenMatches(src, tok, b"@target")
    }

    private static fun hasTargetVariantPrefix(_ src: Span<u8>, _ tokens: Span<u64>, nameToken: u32) -> bool {
        let hi = nameToken as usize
        let lo: usize = hi > 24 ? (hi -% 24) : 0
        var i: usize = hi < tokens.count ? hi : 0
        while i > lo limit 24 {
            i -%= 1
            if SemaOverload.isDeclStop(tokenKind(tokens[i])) { return false }
            if SemaOverload.isTargetToken(src, tokens[i]) && i +% 1 < hi && tokenKind(tokens[i +% 1]) == 35 { return true }
        }
        false
    }

    private static fun shouldRegisterSecondaryOverload(
        _ src: Span<u8>, _ tokens: Span<u64>, _ syms: Span<u64>, ex: u32,
        ownerToken: u32, nameToken: u32, fAux: u32, pCount: u32
    ) -> bool {
        if ex == 0xFFFF_FFFF {
            return false
        }
        let exFlags: u32 = SemaMeta.symbolFlags(syms, ex)
        if ownerToken == 0xFFFF_FFFF && ((exFlags & 0xB2) != 0 || (fAux & 0x802) != 0) {
            return false
        }
        if (fAux & 0x800) != 0 || (exFlags & 0x80) != 0 {
            return false
        }
        !(SemaOverload.hasTargetVariantPrefix(src, tokens, nameToken: nameToken) && SemaDefaults.symbolParameterCount(syms, ex) == pCount)
    }

    pub static fun funRegHash(
        _ src: Span<u8>, _ tokens: Span<u64>, _ syms: Span<u64>, symCount: u32,
        ownerToken: u32, nameToken: u32, fAux: u32, pCount: u32, firstLabelTok: u32, allLblHash: u32
    ) -> u64 {
        let opCode: u32 = (fAux >> 5) & 7
        if opCode != 0 {
            let effOp: u32 = (opCode == 7 && pCount == 3) ? 8 : opCode
            return SemaDefaults.opMethodHash(src, tokens, ownerToken: ownerToken, opCode: effOp)
        }
        if (fAux & 16) != 0 {
            return SemaOverload.initMethodHash(src, tokens, ownerToken: ownerToken, pCount: pCount, firstLabelTok: firstLabelTok)
        }
        let baseH: u64 = SemaMeta.qualHash(src, tokens, ownerToken: ownerToken, nameToken: nameToken)
        let pref: u64 = ownerToken != 0xFFFF_FFFF ? SemaMeta.ownerPrefixHash(src, tokens, ownerToken: ownerToken) : 0
        if ownerToken != 0xFFFF_FFFF && (fAux & Wire.funAccessorMask) != 0 {
            // Computed-property accessors always take their overload key, leaving `Owner.name` to a same-named method.
            return SemaOverload.overloadQualHash(src, tokens, ownerPrefix: pref, nameToken: nameToken, pCount: pCount, allLblHash: allLblHash)
        }
        let ex: u32 = SemaMeta.lookup(syms, symbolCount: symCount, baseH)
        if SemaOverload.shouldRegisterSecondaryOverload(src, tokens, syms, ex: ex, ownerToken: ownerToken, nameToken: nameToken, fAux: fAux, pCount: pCount) {
            return (fAux & 4) != 0
                ? SemaOverload.throwsOverloadQualHash(src, tokens, ownerPrefix: pref, nameToken: nameToken, pCount: pCount, allLblHash: allLblHash)
                : SemaOverload.overloadQualHash(src, tokens, ownerPrefix: pref, nameToken: nameToken, pCount: pCount, allLblHash: allLblHash)
        }
        baseH
    }

    pub static fun resolveReturnOwnerPrefix(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, retTypeNode: u32, returnType: u32, ownerToken: u32
    ) -> u64 {
        if returnType < 13 || returnType > 16 || retTypeNode == 0 {
            return 0
        }
        let rt: u32 = AstArena.nodeToken(ast, retTypeNode)
        let isSelf: bool = (rt as usize) < tokens.count && AstArena.tokenIsWord(src, tokens[rt as usize], 0x666C6553, len: 4)
        SemaMeta.ownerPrefixHash(src, tokens, ownerToken: isSelf ? ownerToken : rt)
    }

    pub static fun isForbiddenConstType(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, typeNode: u32, resolvedTy: u32) -> bool {
        if (resolvedTy >= 10 && resolvedTy <= 12) || (resolvedTy >= 21 && resolvedTy <= 24) || resolvedTy == 28 {
            return true
        }
        if typeNode == 0 || (AstArena.nodeAux(ast, typeNode) & 2) != 0 {
            return true
        }
        let ti = AstArena.nodeToken(ast, typeNode) as usize
        ti < tokens.count && AstArena.tokenIsWord(src, tokens[ti], 0x746572636553, len: 6)
    }

    pub static fun evalConstScalarExpr(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, symCount: u32, ownerToken: u32, bodyNode: u32, retTy: u32
    ) -> u64 {
        let boff = AstArena.nodeA(ast, bodyNode) as usize
        if bodyNode == 0 || boff >= extra.count {
            return 0
        }
        let expr: u32 = AstArena.nodeA(ast, extra[boff])
        let k: u32 = AstArena.nodeKind(ast, expr)
        if k == AstKind.intLiteral || k == AstKind.boolLiteral || k == AstKind.ident {
            return SemaDefaults.packDefaultVal(src, tokens, syms, symCount: symCount, ownerToken: ownerToken, defTokIdx: AstArena.nodeToken(ast, expr), isNeg: false, paramTy: retTy)
        }
        if k == AstKind.unary && AstArena.nodeAux(ast, expr) == 53 {
            let sub: u32 = AstArena.nodeA(ast, expr)
            if AstArena.nodeKind(ast, sub) == AstKind.intLiteral {
                return SemaDefaults.packDefaultVal(src, tokens, syms, symCount: symCount, ownerToken: ownerToken, defTokIdx: AstArena.nodeToken(ast, sub), isNeg: true, paramTy: retTy)
            }
        }
        0
    }

    pub static fun registerDotConstAlias(
        _ src: Span<u8>, _ tokens: Span<u64>, nameToken: u32, sbase: usize, stride: usize,
        syms: inout Span<u64>, symbolState: inout Span<u32>
    ) {
        let dh: u64 = SemaMeta.dotHash(src, tokens, nameToken: nameToken)
        let dKey: u64 = dh != 0 ? dh : 1
        let dSlot: usize = SemaMeta.findInsertSlot(syms, dKey, fallbackIndex: symbolState[0] as usize)
        let db: usize = dSlot *% stride
        if db +% stride <= syms.count {
            if syms[db] == 0 {
                for w in 0..stride {
                    syms[db +% w] = syms[sbase +% w]
                }
                syms[db] = dKey
                symbolState[0] +%= 1
            } else if syms[db] == dKey {
                // Mark colliding `.name` dot-alias slot ambiguous (bit 40, RT-42 HIGH-2).
                syms[db +% 9] = syms[db +% 9] | ((1 as u64) << 40)
            }
        }
    }

    pub static fun storeConstantMeta(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        functionNode: u32, retTypeNode: u32, _ meta: Span<u32>, sbase: usize, stride: usize,
        syms: inout Span<u64>, symbolState: inout Span<u32>
    ) {
        if sbase +% 9 >= syms.count {
            return
        }
        let returnType: u32 = meta[0]
        let ownerToken: u32 = meta[1]
        var meta9: u64 = (1 as u64) << 38
        if meta[3] == 0 || SemaOverload.isForbiddenConstType(src, tokens, ast, typeNode: retTypeNode, resolvedTy: returnType) {
            meta9 = meta9 | ((1 as u64) << 39)
        }
        let sc: u64 = SemaOverload.evalConstScalarExpr(src, tokens, ast, extra, syms, symCount: symbolState[0], ownerToken: ownerToken, bodyNode: AstArena.nodeB(ast, functionNode), retTy: returnType)
        syms[sbase +% 5] = sc & 0xFFFF_FFFF
        if (sc & 0x1_0000_0000) != 0 {
            meta9 = meta9 | ((1 as u64) << 32)
        }
        if returnType >= 13 && returnType <= 16 && retTypeNode != 0 {
            let rt: u32 = AstArena.nodeToken(ast, retTypeNode)
            let effRt: u32 = ((rt as usize) < tokens.count && AstArena.tokenIsWord(src, tokens[rt as usize], 0x666C6553, len: 4)) ? ownerToken : rt
            syms[sbase +% 8] = (effRt as u64) | ((meta[2] as u64) << 32)
        }
        syms[sbase +% 9] = (syms[sbase +% 9] & 0x0000_0000_FF00_0000) | meta9
        if ownerToken != 0xFFFF_FFFF {
            SemaOverload.registerDotConstAlias(src, tokens, nameToken: AstArena.nodeToken(ast, functionNode), sbase: sbase, stride: stride, &syms, &symbolState)
        }
    }

    pub static fun paramEnumPrefixKey(_ fnKey: u64, _ argIdx: usize) -> u64 {
        var h: u64 = 14_695_981_039_346_656_037 ^ 0x4550_5F50_4152_414D
        h = (h ^ fnKey) *% 1_099_511_628_211
        h = (h ^ (argIdx as u64)) *% 1_099_511_628_211
        h != 0 ? h : 1
    }

    pub static fun registerParamEnumOwners(
        _ pOffset: usize, _ pCount: u32, fnKey: u64, _ src: Span<u8>, _ tokens: Span<u64>,
        _ ast: Span<u32>, _ extra: Span<u32>, fileIdentifier: u32,
        syms: inout Span<u64>, symbolState: inout Span<u32>
    ) {
        let n: usize = (pCount as usize) <= 16 ? (pCount as usize) : 16
        for i in 0..n {
            if pOffset +% i >= extra.count {
                break
            }
            let pn: u32 = extra[pOffset +% i]
            let ptn: u32 = AstArena.nodeA(ast, pn)
            if ptn != 0 {
                let ptok: u32 = AstArena.nodeToken(ast, ptn)
                let isEn: bool = SemaMeta.isEnumOwner(src, tokens, syms, symCount: symbolState[0], ownerToken: ptok)
                let pty: u32 = SemaMeta.resolveTypeWithSyms(src, tokens, ast, syms, symbolCount: symbolState[0], ptn)
                let isSt: bool = !isEn && pty >= 13 && pty <= 16
                if isEn || isSt {
                    let epKey: u64 = SemaOverload.paramEnumPrefixKey(fnKey, i)
                    let prefH: u64 = SemaMeta.ownerPrefixHash(src, tokens, ownerToken: ptok)
                    if prefH != 0 {
                        SemaDefaults.registerEntry(epKey, returnType: isEn ? SemaTy.typeU32 : SemaTy.typeUser, parameterCount: 0, flags: isEn ? 0x80 : 0x20, fileIdentifier: fileIdentifier, ownerToken: ptok, node: 0, nameToken: 0, packed: prefH, &syms, &symbolState)
                    }
                }
            }
        }
    }

    pub static fun overloadAliasTargetKey(_ aliasKey: u64) -> u64 {
        var h: u64 = 14_695_981_039_346_656_037 ^ 0x4F56_414C_4941_5331
        h = (h ^ aliasKey) *% 1_099_511_628_211
        h != 0 ? h : 1
    }

    pub static fun insertInitAlias(
        _ src: Span<u8>, _ tokens: Span<u64>, ownerToken: u32, altA: u32, firstLabelTok: u32,
        sbase: usize, stride: usize, syms: inout Span<u64>, symbolState: inout Span<u32>
    ) {
        let ah: u64 = SemaOverload.initMethodHash(src, tokens, ownerToken: ownerToken, pCount: altA, firstLabelTok: firstLabelTok)
        let aKey: u64 = ah != 0 ? ah : 1
        let aSlot: usize = SemaMeta.findInsertSlot(syms, aKey, fallbackIndex: symbolState[0] as usize)
        let ab: usize = aSlot *% stride
        if ab +% stride <= syms.count && syms[ab] == 0 {
            for w in 0..stride {
                syms[ab +% w] = syms[sbase +% w]
            }
            syms[ab] = aKey
            symbolState[0] +%= 1
            let tk: u64 = SemaOverload.overloadAliasTargetKey(aKey)
            SemaDefaults.registerEntry(tk, returnType: 0, parameterCount: 0, flags: 0x80, fileIdentifier: 0, ownerToken: 0xFFFF_FFFF, node: 0, nameToken: 0, packed: syms[sbase], &syms, &symbolState)
        }
    }

    pub static fun registerInitAliases(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ meta: Span<u32>, sbase: usize, stride: usize, syms: inout Span<u64>, symbolState: inout Span<u32>
    ) {
        let fAux: u32 = meta[4]
        let pOffset = meta[6] as usize
        let pCount: u32 = meta[7]
        let defCnt: u32 = meta[9]
        if (fAux & 16) == 0 || defCnt == 0 || pCount < defCnt {
            return
        }
        let minA: u32 = pCount -% defCnt
        var altA: u32 = minA
        while altA < pCount limit 8 {
            if altA == 0 {
                SemaOverload.insertInitAlias(src, tokens, ownerToken: meta[1], altA: 0, firstLabelTok: 0xFFFF_FFFF, sbase: sbase, stride: stride, &syms, &symbolState)
            } else {
                let maxStart: u32 = minA == 0 ? (pCount -% altA) : 0
                var si: u32 = 0
                while si <= maxStart limit 8 {
                    let lblTok: u32 = (pOffset +% (si as usize) < extra.count) ? AstArena.nodeB(ast, extra[pOffset +% (si as usize)]) : 0xFFFF_FFFF
                    SemaOverload.insertInitAlias(src, tokens, ownerToken: meta[1], altA: altA, firstLabelTok: lblTok, sbase: sbase, stride: stride, &syms, &symbolState)
                    si +%= 1
                }
            }
            altA +%= 1
        }
    }

    pub static fun insertSymAlias(
        aKey: u64, sbase: usize, stride: usize, syms: inout Span<u64>, symbolState: inout Span<u32>
    ) {
        let aSlot: usize = SemaMeta.findInsertSlot(syms, aKey, fallbackIndex: symbolState[0] as usize)
        let ab: usize = aSlot *% stride
        if ab +% stride > syms.count || syms[ab] != 0 {
            return
        }
        for w in 0..stride {
            syms[ab +% w] = syms[sbase +% w]
        }
        syms[ab] = aKey
        symbolState[0] +%= 1
        let tk: u64 = SemaOverload.overloadAliasTargetKey(aKey)
        SemaDefaults.registerEntry(tk, returnType: 0, parameterCount: 0, flags: 0x80, fileIdentifier: 0, ownerToken: 0xFFFF_FFFF, node: 0, nameToken: 0, packed: syms[sbase], &syms, &symbolState)
    }

    pub static fun registerOverloadDefaultAliases(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ meta: Span<u32>, functionNode: u32, sbase: usize, stride: usize,
        syms: inout Span<u64>, symbolState: inout Span<u32>
    ) {
        let defCnt: u32 = meta[9]
        if defCnt == 0 || (meta[4] & 0x30) != 0 {
            return
        }
        let nameTok: u32 = AstArena.nodeToken(ast, functionNode)
        let baseH: u64 = SemaMeta.qualHash(src, tokens, ownerToken: meta[1], nameToken: nameTok)
        if syms[sbase] == (baseH != 0 ? baseH : 1) {
            return
        }
        let pCount: u32 = meta[7]
        let pref: u64 = meta[1] != 0xFFFF_FFFF ? SemaMeta.ownerPrefixHash(src, tokens, ownerToken: meta[1]) : 0
        let isThrows: bool = (meta[4] & 4) != 0
        let lim: u32 = defCnt <= 6 ? defCnt : 6
        var k: u32 = 1
        while k <= lim limit 6 {
            if k < pCount {
                let subP: u32 = pCount -% k
                let subLblH: u32 = SemaDefaults.paramLabelsHash16(src, tokens, ast, extra, pOffset: meta[6] as usize, pCount: subP as usize)
                let ah: u64 = isThrows
                    ? SemaOverload.throwsOverloadQualHash(src, tokens, ownerPrefix: pref, nameToken: nameTok, pCount: subP, allLblHash: subLblH)
                    : SemaOverload.overloadQualHash(src, tokens, ownerPrefix: pref, nameToken: nameTok, pCount: subP, allLblHash: subLblH)
                SemaOverload.insertSymAlias(aKey: ah != 0 ? ah : 1, sbase: sbase, stride: stride, &syms, &symbolState)
            }
            k +%= 1
        }
    }

    /// Computes the 64-bit FNV-1a hash of `"#ep:<fnKey>:<argIdx>"` for per-parameter enum owner prefix lookup.
    pub static fun markOwnedReceiver(receiverAux: u32, sbase: usize, stride: usize, syms: inout Span<u64>) {
        let _u: usize = stride
        if sbase +% 9 >= syms.count { return }
        let mode: u32 = receiverAux & Wire.paramModeMask
        if mode == Wire.paramModeMutatingSelf {
            syms[sbase +% 9] = syms[sbase +% 9] | ((1 as u64) << Wire.symMutatingSelfBit)
            return
        }
        if mode == Wire.paramModeBorrow && (receiverAux & Wire.paramOwnedFlag) != 0 {
            syms[sbase +% 9] = syms[sbase +% 9] | ((1 as u64) << Wire.symOwnedReceiverBit)
        }
    }

    /// Returns `true` iff method symbol `symbolIndex` consumes its receiver.
    pub static fun markComputedAccessor(fAux: u32, sbase: usize, stride: usize, syms: inout Span<u64>) {
        let _u: usize = stride
        if sbase +% 9 >= syms.count { return }
        if (fAux & Wire.funGetterFlag) != 0 {
            syms[sbase +% 9] = syms[sbase +% 9] | ((1 as u64) << Wire.symGetterBit)
        }
        if (fAux & Wire.funSetterFlag) != 0 {
            syms[sbase +% 9] = syms[sbase +% 9] | ((1 as u64) << Wire.symSetterBit)
        }
    }

    /// Marks a method whose receiver is owned (`consuming fun` / `move self`: param aux mode `2` with bit `0x8000`) in
    /// `syms[sbase+9]` bit 44, so callers can end the receiver's lifetime.
    /// Registers the declared `throws(E)` error type of `functionNode` at synthetic slot `15` and marks
    /// `Wire.symRegThrowsBit` when eligible for zero-global register `throws(E)` ABI (`%al_throw`).
    private static fun registerBaseThrowsFallback(
        _ src: Span<u8>, _ tokens: Span<u64>, ownerToken: u32, nameToken: u32, epKey: u64,
        errTy: u32, fileIdentifier: u32, errTok: u32, prefH: u64, syms: inout Span<u64>, symbolState: inout Span<u32>
    ) {
        let baseH: u64 = SemaMeta.qualHash(src, tokens, ownerToken: ownerToken, nameToken: nameToken)
        let baseEp: u64 = SemaOverload.paramEnumPrefixKey(baseH != 0 ? baseH : 1, 15)
        if baseEp != epKey && SemaMeta.lookup(syms, symbolCount: symbolState[0], baseEp) == 0xFFFF_FFFF {
            SemaDefaults.registerEntry(baseEp, returnType: errTy, parameterCount: 0, flags: 0x80, fileIdentifier: fileIdentifier, ownerToken: errTok, node: 0, nameToken: 0, packed: prefH, &syms, &symbolState)
        }
    }

    private static fun registerThrowsErrorOwner(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        functionNode: u32, retSemaTy: u32, ownerToken: u32, fnKey: u64, fileIdentifier: u32, sbase: usize,
        syms: inout Span<u64>, symbolState: inout Span<u32>
    ) {
        let metaOff = AstArena.nodeA(ast, functionNode) as usize
        let throwsN: u32 = metaOff +% 4 < extra.count ? extra[metaOff +% 4] : 0
        if throwsN == 0 { return }
        let errTok: u32 = AstArena.nodeToken(ast, throwsN)
        let errTy: u32 = SemaMeta.resolveTypeWithSyms(src, tokens, ast, syms, symbolCount: symbolState[0], throwsN)
        let isScalarRet: bool = retSemaTy == SemaTy.typeVoid || (retSemaTy >= 1 && retSemaTy <= 8) || retSemaTy == 40 || retSemaTy == 41
        if isScalarRet && errTy != SemaTy.typeUser && sbase +% 9 < syms.count {
            syms[sbase +% 9] = syms[sbase +% 9] | ((1 as u64) << Wire.symRegThrowsBit)
        }
        let epKey: u64 = SemaOverload.paramEnumPrefixKey(fnKey, 15)
        let prefH: u64 = SemaMeta.ownerPrefixHash(src, tokens, ownerToken: errTok)
        SemaDefaults.registerEntry(epKey, returnType: errTy, parameterCount: 0, flags: 0x80, fileIdentifier: fileIdentifier, ownerToken: errTok, node: 0, nameToken: 0, packed: prefH, &syms, &symbolState)
        SemaOverload.registerBaseThrowsFallback(src, tokens, ownerToken: ownerToken, nameToken: AstArena.nodeToken(ast, functionNode), epKey: epKey, errTy: errTy, fileIdentifier: fileIdentifier, errTok: errTok, prefH: prefH, &syms, &symbolState)
    }

    private static fun markOpaqueParam(_ ast: Span<u32>, _ extra: Span<u32>, _ meta: Span<u32>, sbase: usize, syms: inout Span<u64>) {
        let opqIdx: u32 = SemaProto.findOpaqueParamIndex(ast, extra, pOffset: meta[6] as usize, pCount: meta[7] as usize)
        if opqIdx != 0xFFFF_FFFF && sbase +% 9 < syms.count {
            syms[sbase +% 9] = syms[sbase +% 9] | ((1 as u64) << Wire.symOpaqueParamBit) | (((opqIdx & 0x0F) as u64) << 48)
        }
    }

    private static fun stampRetOwnerTok(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ meta: Span<u32>, functionNode: u32, sbase: usize, stride: usize, syms: inout Span<u64>
    ) {
        let opTok: u32 = (meta[5] != 0 && (AstArena.nodeAux(ast, meta[5]) & 512) != 0) ? SemaProto.inferOpaqueReturnToken(ast, extra, bodyNode: AstArena.nodeB(ast, functionNode)) : 0xFFFF_FFFF
        SemaTraits.stampRetOwnerTok(src, tokens, ast, meta, opTok: opTok, sbase: sbase, stride: stride, &syms)
    }

    pub static fun finishFunExtra(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ packed: Span<u64>, _ meta: Span<u32>, functionNode: u32, sbase: usize, stride: usize,
        syms: inout Span<u64>, symbolState: inout Span<u32>
    ) {
        if (meta[4] & 0x800) != 0 {
            SemaOverload.storeConstantMeta(src, tokens, ast, extra, functionNode: functionNode, retTypeNode: meta[5], meta, sbase: sbase, stride: stride, &syms, &symbolState)
            return
        }
        SemaDefaults.storeDefaults(meta[6] as usize, meta[7], src, tokens, ast, extra, packed, ownerToken: meta[1], sbase: sbase, stride: stride, &syms, &symbolState)
        if meta[1] != 0xFFFF_FFFF {
            SemaOverload.markComputedAccessor(fAux: meta[4], sbase: sbase, stride: stride, &syms)
        }
        if meta[7] > 0 && (meta[6] as usize) < extra.count {
            SemaOverload.markOwnedReceiver(receiverAux: AstArena.nodeAux(ast, extra[meta[6] as usize]), sbase: sbase, stride: stride, &syms)
        }
        SemaOverload.markOpaqueParam(ast, extra, meta, sbase: sbase, &syms)
        SemaProto.markSynthValueMethod(src, tokens, ast, extra, meta, functionNode: functionNode, sbase: sbase, stride: stride, symCount: symbolState[0], &syms)
        SemaOverload.stampRetOwnerTok(src, tokens, ast, extra, meta, functionNode: functionNode, sbase: sbase, stride: stride, &syms)
        SemaOverload.registerParamEnumOwners(meta[6] as usize, meta[7], fnKey: syms[sbase], src, tokens, ast, extra, fileIdentifier: meta[2], &syms, &symbolState)
        SemaOverload.registerThrowsErrorOwner(src, tokens, ast, extra, functionNode: functionNode, retSemaTy: meta[0], ownerToken: meta[1], fnKey: syms[sbase], fileIdentifier: meta[2], sbase: sbase, &syms, &symbolState)
        SemaOverload.registerOverloadDefaultAliases(src, tokens, ast, extra, meta, functionNode: functionNode, sbase: sbase, stride: stride, &syms, &symbolState)
        SemaOverload.registerInitAliases(src, tokens, ast, extra, meta, sbase: sbase, stride: stride, &syms, &symbolState)
    }
}
