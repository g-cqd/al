/// Protocol default method monomorphization, `Self` substitution, and primitive receiver prefix helpers.
proven mod compiler.emit.llvm_proto

use compiler.abi.wire
use compiler.ast.arena
use compiler.emit.llvm_builder
use compiler.emit.llvm_emit_err
use compiler.emit.llvm_ir_ty
use compiler.emit.llvm_obj
use compiler.emit.llvm_synth_tok
use compiler.sema.symbols
use compiler.sema.symbols_overload
use compiler.sema.symbols_proto
pub struct LlvmProto {
    /// Returns `true` when `ownerToken` names a `protocol` declaration (`flags == 0x10`).
    pub static fun isProtocolOwner(_ src: Span<u8>, _ tokens: Span<u64>, _ syms: Span<u64>, symCount: u32, ownerToken: u32) -> bool { SemaProto.isProtocolOwner(src, tokens, syms, symCount: symCount, ownerToken: ownerToken) }
    /// Returns `true` when `tok` is the exact identifier `"Self"`.
    pub static fun isSelfToken(_ src: Span<u8>, _ tokens: Span<u64>, tok: u32) -> bool { (tok as usize) < tokens.count && AstArena.tokenIsWord(src, tokens[tok as usize], 0x666C6553, len: 4) }
    /// Resolves `typeNode` substituting `Self` with `ownerToken` (supports both primitive and struct owners).
    pub static fun resolveTypeOrSelf(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>, symCount: u32, ownerToken: u32, typeNode: u32) -> LlvmTy {
        if typeNode != 0 && ownerToken != 0xFFFF_FFFF && LlvmProto.isSelfToken(src, tokens, tok: AstArena.nodeToken(ast, typeNode)) { return LlvmObjOps.resolveSelfTypeForOwner(src, tokens, syms, symbolCount: symCount, ownerToken: ownerToken) }
        LlvmTy.fromSema(SemaTable.resolveTypeWithSyms(src, tokens, ast, syms, symbolCount: symCount, typeNode))
    }
    /// Substitutes `"Self"` owner token with the enclosing struct/primitive `bst[28]` owner token.
    pub static fun resolveOwnerOrSelf(_ src: Span<u8>, _ tokens: Span<u64>, _ bst: Span<u32>, tok: u32) -> u32 {
        let curO: u32 = bst.count >= 29 ? bst[28] : 0xFFFF_FFFF
        (curO != 0xFFFF_FFFF && LlvmProto.isSelfToken(src, tokens, tok: tok)) ? curO : tok
    }
    /// Returns the FNV-1a `"<prim>."` owner prefix hash for primitive `LlvmTy` IDs (`u32`, `u64`, `i64`, `f32`, `f64`, etc.), or `0`.
    pub static fun primitivePrefixHash(_ tyId: u32) -> u64 {
        switch tyId {
            case 1 { 0x585A_D7B2_9D32_F5C9 } case 2 { 0x4D3C_E919_3E93_AB02 } case 3 { 0x9486_44E5_31B7_DF63 }
            case 4 { 0xA6B3_16E5_3C41_434D } case 5 { 0xBFDC_8FE5_4A45_C7D4 } case 14 { 0x3BF7_BEC4_806A_18D1 }
            case 15 { 0x1093_EFC4_67D0_C5B8 } case 18 { 0x9FF6_847A_0BAA_C31E } case 19 { 0xCB3E_D37A_242C_74FF }
            case 28 { 0x2B03_C519_2B50_230E } case 29 { 0x2A1C_8CC4_7626_1BEF } default { 0 }
        }
    }
    /// Collects non-overridden protocol default `funDeclaration` nodes for `stateNode` in `moduleRoot`.
    pub static fun collectDefaultMethods(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, moduleRoot: u32, stateNode: u32, out: inout Span<u32>) -> usize { SemaProto.collectDefaultMethods(src, tokens, ast, extra, moduleRoot: moduleRoot, stateNode: stateNode, &out) }
    /// Returns the opaque `some Proto` parameter index (`0..15`) recorded on symbol `symIdx`, or `0xFFFF_FFFF`.
    pub static fun symOpaqueParamIndex(_ syms: Span<u64>, symIdx: u32) -> u32 {
        let base: usize = ((symIdx as usize) *% 10) +% 9
        (symIdx != 0xFFFF_FFFF && base < syms.count && (syms[base] & ((1 as u64) << Wire.symOpaqueParamBit)) != 0) ? (((syms[base] >> 48) & 0x0F) as u32) : 0xFFFF_FFFF }
    /// Computes a hashed `[Owner.]method_ov<tag>` key for a `some Proto` call when argument `argIdx` has concrete prefix `argPref`.
    pub static fun opaqueCallHash(_ src: Span<u8>, _ tokens: Span<u64>, ownerToken: u32, ownerPref: u64, nameToken: u32, argPref: u64) -> u64 {
        argPref == 0 ? 0 : SemaProto.taggedQualHash(src, tokens, ownerPrefix: ownerPref != 0 ? ownerPref : (ownerToken != 0xFFFF_FFFF ? SemaTable.ownerPrefixHash(src, tokens, ownerToken: ownerToken) : 0), nameToken: nameToken, tag: SemaProto.opaqueSpecTag(argPref)) }
    /// Returns `true` iff parameter `pn` uses the active generic protocol type parameter `bst[250] - 1` (`t1009`).
    pub static fun isActiveGenericParam(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, pn: u32, _ bst: Span<u32>) -> bool {
        if bst.count < 254 || bst[250] == 0 || bst[251] == 0 || (AstArena.nodeAux(ast, pn) & 3) >= 2 { return false }
        let tn: u32 = AstArena.nodeA(ast, pn)
        tn != 0 && SemaTable.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: AstArena.nodeToken(ast, tn)) == SemaTable.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: bst[250] -% 1) }
    /// Resolves `confEnc` (local token or `0x8000_0000 | symIdx`) to its `syms` struct symbol index (`0xFFFF_FFFF` if none).
    pub static fun conformerSym(_ src: Span<u8>, _ tokens: Span<u64>, _ syms: Span<u64>, symCount: u32, confEnc: u32) -> u32 {
        confEnc == 0xFFFF_FFFF ? 0xFFFF_FFFF : ((confEnc & 0x8000_0000) != 0 ? (confEnc & 0x7FFF_FFFF) : SemaTable.lookup(syms, symbolCount: symCount, SemaTable.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: confEnc))) }
    /// Resolves `confEnc` (local token or `0x8000_0000 | symIdx`) to its `"Struct."` owner prefix hash (`0` if none).
    pub static fun conformerPrefix(_ src: Span<u8>, _ tokens: Span<u64>, _ syms: Span<u64>, confEnc: u32) -> u64 {
        confEnc == 0xFFFF_FFFF ? 0 : ((confEnc & 0x8000_0000) != 0 ? SemaProto.structPrefixBySym(syms, symIdx: confEnc & 0x7FFF_FFFF) : SemaTable.ownerPrefixHash(src, tokens, ownerToken: confEnc)) }
    /// Combines a conformer prefix with an optional generic type-argument prefix (`LimitedReader` + `SpanReader`, `t1023`).
    pub static fun combinedConformerPrefix(_ src: Span<u8>, _ tokens: Span<u64>, _ syms: Span<u64>, confEnc: u32, argEnc: u32) -> u64 {
        let base: u64 = LlvmProto.conformerPrefix(src, tokens, syms, confEnc: confEnc)
        argEnc == 0xFFFF_FFFF ? base : ((base *% 0x9E37_79B9_7F4A_7C15) ^ LlvmProto.conformerPrefix(src, tokens, syms, confEnc: argEnc)) }
    /// Stamps the concrete conformer's struct word width into `bst[243..246]` for an active `some Proto` or `<V: Proto>` parameter.
    pub static fun fixOpaqueParamStructWords(_ src: Span<u8>, _ tokens: Span<u64>, _ syms: Span<u64>, paramIdx: u32, bst: inout Span<u32>) {
        if bst.count < 254 || paramIdx >= 16 || bst[252] != (paramIdx | 0x10000) { return }
        let ss: u32 = LlvmProto.conformerSym(src, tokens, syms, symCount: bst[25], confEnc: bst[253])
        if ss == 0xFFFF_FFFF { return }
        let rawW: u32 = SemaTable.symbolFieldWordWidth(syms, ss)
        let w: u32 = rawW > 64 ? 64 : (rawW == 0 ? 1 : rawW)
        let slot: usize = 243 +% ((paramIdx >> 2) as usize)
        let sh: u32 = (paramIdx & 3) *% 8
        bst[slot] = (bst[slot] & ~(0xFF << sh)) | ((w & 0xFF) << sh) }
    private static fun isConcreteStructTok(_ src: Span<u8>, _ tokens: Span<u64>, _ syms: Span<u64>, symCount: u32, tok: u32) -> bool {
        if tok == 0xFFFF_FFFF || (tok as usize) >= tokens.count { return false }
        let s: u32 = SemaTable.lookup(syms, symbolCount: symCount, SemaTable.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: tok))
        s != 0xFFFF_FFFF && SemaTable.symbolFlags(syms, s) == 0x20
    }
    private static fun callCtorStructTok(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>, symCount: u32, callN: u32) -> u32 {
        let c: u32 = AstArena.nodeA(ast, callN)
        if c == 0 || AstArena.nodeKind(ast, c) != AstKind.ident { return 0xFFFF_FFFF }
        let ct: u32 = AstArena.nodeToken(ast, c)
        LlvmProto.isConcreteStructTok(src, tokens, syms, symCount: symCount, tok: ct) ? ct : 0xFFFF_FFFF
    }
    private static fun inferBindingStructTok(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>, symCount: u32, declN: u32) -> u32 {
        let dk: u32 = AstArena.nodeKind(ast, declN)
        let tyN: u32 = AstArena.nodeA(ast, declN)
        if tyN != 0 && AstArena.nodeKind(ast, tyN) == AstKind.typeReference && LlvmProto.isConcreteStructTok(src, tokens, syms, symCount: symCount, tok: AstArena.nodeToken(ast, tyN)) { return AstArena.nodeToken(ast, tyN) }
        let initN: u32 = (dk == AstKind.letStatement || dk == AstKind.variableStatement) ? AstArena.nodeB(ast, declN) : 0
        (initN != 0 && AstArena.nodeKind(ast, initN) == AstKind.call) ? LlvmProto.callCtorStructTok(src, tokens, ast, syms, symCount: symCount, callN: initN) : 0xFFFF_FFFF
    }
    private static fun isScopeBoundary(_ k: u32) -> bool { k == AstKind.funDeclaration || k == AstKind.testDeclaration }
    private static fun resolveOpaqueArgStructTok(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>, symCount: u32, argExpr: u32, beforeNode: u32) -> u32 {
        let ak: u32 = AstArena.nodeKind(ast, argExpr)
        if ak == AstKind.call { return LlvmProto.callCtorStructTok(src, tokens, ast, syms, symCount: symCount, callN: argExpr) }
        if ak != AstKind.ident { return 0xFFFF_FFFF }
        let targetH: u64 = SemaTable.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: AstArena.nodeToken(ast, argExpr))
        var cur: u32 = beforeNode
        var steps: u32 = 0
        while cur > 1 && steps < 2048 limit 2048 {
            cur -%= 1
            steps +%= 1
            let dk: u32 = AstArena.nodeKind(ast, cur)
            if LlvmProto.isScopeBoundary(dk) { break }
            if (dk == AstKind.letStatement || dk == AstKind.variableStatement || dk == AstKind.parameterDeclaration) && SemaTable.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: AstArena.nodeToken(ast, cur)) == targetH {
                return LlvmProto.inferBindingStructTok(src, tokens, ast, syms, symCount: symCount, declN: cur)
            }
        }
        0xFFFF_FFFF
    }
    private static fun appendUniqueConformer(_ src: Span<u8>, _ tokens: Span<u64>, tok: u32, out: inout Span<u32>, count: usize) -> usize {
        if count >= out.count { return count }
        let th: u64 = SemaTable.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: tok)
        for i in 0..count { if SemaTable.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: out[i]) == th { return count } }
        out[count] = tok
        count +% 1
    }
    private static fun ctorCallGenericArg(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, symCount: u32, callN: u32) -> u32 {
        let ct: u32 = LlvmProto.callCtorStructTok(src, tokens, ast, syms, symCount: symCount, callN: callN)
        if ct == 0xFFFF_FFFF { return 0xFFFF_FFFF }
        let expArg: u32 = AstArena.nodeToken(ast, callN)
        if LlvmProto.isConcreteStructTok(src, tokens, syms, symCount: symCount, tok: expArg) { return expArg }
        let argOff = AstArena.nodeB(ast, callN) as usize
        let argc = AstArena.nodeAux(ast, callN) as usize
        var gpTok = Span<u32>(stack: 1)
        for i in 0..argc {
            if argOff +% i >= extra.count { break }
            let aw: u32 = extra[argOff +% i]
            let rawLbl: u32 = AstArena.nodeToken(ast, aw)
            if rawLbl > 0 && SemaProto.isGenericFieldOfStruct(src, tokens, ast, extra, syms, symCount: symCount, ownerTok: ct, fieldTok: rawLbl -% 1, &gpTok) { return LlvmProto.resolveOpaqueArgStructTok(src, tokens, ast, syms, symCount: symCount, argExpr: AstArena.nodeA(ast, aw), beforeNode: callN) }
        }
        0xFFFF_FFFF
    }
    private static fun inferBindingGenArg(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, symCount: u32, declN: u32) -> u32 {
        let tyN: u32 = AstArena.nodeA(ast, declN)
        if tyN != 0 && AstArena.nodeKind(ast, tyN) == AstKind.typeReference && AstArena.nodeA(ast, tyN) != 0 {
            let at: u32 = AstArena.nodeToken(ast, AstArena.nodeA(ast, tyN))
            if LlvmProto.isConcreteStructTok(src, tokens, syms, symCount: symCount, tok: at) { return at }
        }
        let dk: u32 = AstArena.nodeKind(ast, declN)
        let initN: u32 = (dk == AstKind.letStatement || dk == AstKind.variableStatement) ? AstArena.nodeB(ast, declN) : 0
        (initN != 0 && AstArena.nodeKind(ast, initN) == AstKind.call) ? LlvmProto.ctorCallGenericArg(src, tokens, ast, extra, syms, symCount: symCount, callN: initN) : 0xFFFF_FFFF
    }
    private static fun decodeGenArgSlot(_ v: u32) -> u32 {
        v == 0 ? 0xFFFF_FFFF : ((v & 0x8000_0000) != 0 ? v : (v -% 1))
    }
    /// If `exprNode` (or `&ident`) names an active `some P` param in `bst[269..272]`, writes its generic arg into `outGenArg[0]` and returns its concrete prefix hash (`0` otherwise, `t1023`).
    pub static fun activeParamPref(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>, exprNode: u32, _ bst: Span<u32>, outGenArg: inout Span<u32>) -> u64 {
        outGenArg[0] = 0xFFFF_FFFF
        if bst.count < 273 || bst[256] == 0 { return 0 }
        let inner: u32 = (AstArena.nodeKind(ast, exprNode) == AstKind.unary && AstArena.nodeAux(ast, exprNode) == 65) ? AstArena.nodeA(ast, exprNode) : exprNode
        if AstArena.nodeKind(ast, inner) != AstKind.ident { return 0 }
        let nt = AstArena.nodeToken(ast, inner) as usize
        if nt >= tokens.count { return 0 }
        let h32 = (AstArena.tokenHash(src, tokens[nt]) & 0xFFFF_FFFF) as u32
        for k in 0..4 {
            if k < (bst[256] as usize) && bst[269 +% k] == h32 {
                outGenArg[0] = LlvmProto.decodeGenArgSlot(bst[265 +% k])
                return LlvmProto.conformerPrefix(src, tokens, syms, confEnc: bst[261 +% k])
            }
        }
        0
    }
    /// Resolves the concrete generic type argument (`SliceIn` or `0x8000_0000 | symIdx`) of a bounded generic struct expr, or `0xFFFF_FFFF`.
    pub static fun resolveGenericStructArgTok(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, symCount: u32, exprNode: u32, beforeNode: u32, _ bst: Span<u32>) -> u32 {
        let ak: u32 = AstArena.nodeKind(ast, exprNode)
        if ak == AstKind.call { return LlvmProto.ctorCallGenericArg(src, tokens, ast, extra, syms, symCount: symCount, callN: exprNode) }
        if ak != AstKind.ident { return 0xFFFF_FFFF }
        var gaBox = Span<u32>(stack: 1)
        if LlvmProto.activeParamPref(src, tokens, ast, syms, exprNode: exprNode, bst, &gaBox) != 0 && gaBox[0] != 0xFFFF_FFFF { return gaBox[0] }
        let targetH: u64 = SemaTable.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: AstArena.nodeToken(ast, exprNode))
        var cur: u32 = beforeNode
        for _step in 0..2048 {
            if cur <= 1 { break }
            cur -%= 1
            let dk: u32 = AstArena.nodeKind(ast, cur)
            if LlvmProto.isScopeBoundary(dk) { break }
            if (dk == AstKind.letStatement || dk == AstKind.variableStatement || dk == AstKind.parameterDeclaration) && SemaTable.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: AstArena.nodeToken(ast, cur)) == targetH {
                return LlvmProto.inferBindingGenArg(src, tokens, ast, extra, syms, symCount: symCount, declN: cur)
            }
        }
        0xFFFF_FFFF
    }
    private static fun tupleMatches(_ src: Span<u8>, _ tokens: Span<u64>, _ syms: Span<u64>, _ a: Span<u32>, aOff: usize, _ b: Span<u32>, nOpq: usize) -> bool {
        for m in 0..nOpq {
            if LlvmProto.conformerPrefix(src, tokens, syms, confEnc: a[aOff +% m]) != LlvmProto.conformerPrefix(src, tokens, syms, confEnc: b[m]) { return false }
            if LlvmProto.conformerPrefix(src, tokens, syms, confEnc: a[aOff +% 4 +% m]) != LlvmProto.conformerPrefix(src, tokens, syms, confEnc: b[4 +% m]) { return false }
        }
        true
    }
    /// Records `tag` into `seen[0..count)` if unseen; returns `true` when newly seen (`t1130`).
    pub static fun recordUniqueSpecTag(tag: u32, seen: inout Span<u32>, count: inout usize) -> bool {
        if tag == 0 { return true }
        for i in 0..count { if seen[i] == tag { return false } }
        if count < seen.count { seen[count] = tag
            count +%= 1 }
        true }
    /// Appends deduplicated conformer tuple `cand[0..8]` into `outTuples`, returning new count (`t1023`).
    pub static fun appendUniqueTuple(_ src: Span<u8>, _ tokens: Span<u64>, _ syms: Span<u64>, _ cand: Span<u32>, nOpq: usize, outTuples: inout Span<u32>, count: usize) -> usize {
        if count *% 8 +% 8 > outTuples.count { return count }
        for i in 0..count { if LlvmProto.tupleMatches(src, tokens, syms, outTuples, aOff: i *% 8, cand, nOpq: nOpq) { return count } }
        for k in 0..8 { outTuples[count *% 8 +% k] = cand[k] }
        count +% 1 }
    private static fun resolveCallSiteTuple(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, symCount: u32, callId: u32, _ opqArgs: Span<u32>, nOpq: usize, _ bst: Span<u32>, cand: inout Span<u32>) -> bool {
        let argc = AstArena.nodeAux(ast, callId) as usize
        let argOff = AstArena.nodeB(ast, callId) as usize
        for m in 0..nOpq {
            let ai = opqArgs[m] as usize
            if ai >= argc || argOff +% ai >= extra.count { return false }
            let ae: u32 = AstArena.nodeA(ast, extra[argOff +% ai])
            let st: u32 = LlvmProto.resolveOpaqueArgStructTok(src, tokens, ast, syms, symCount: symCount, argExpr: ae, beforeNode: callId)
            if st == 0xFFFF_FFFF { return false }
            let isGen: bool = SemaProto.isBoundedGenericStruct(src, tokens, ast, extra, syms, symCount: symCount, ownerTok: st)
            let ga: u32 = isGen ? LlvmProto.resolveGenericStructArgTok(src, tokens, ast, extra, syms, symCount: symCount, exprNode: ae, beforeNode: callId, bst) : 0xFFFF_FFFF
            if isGen && ga == 0xFFFF_FFFF { return false }
            cand[m] = st
            cand[4 +% m] = ga
        }
        true
    }
    /// Collects deduplicated call-site conformer tuples `[conf0..3, genArg0..3]` (stride 8) for `1..4` `some Proto` params (`t1018`).
    pub static fun collectMultiOpaqueCallSites(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, fnTok: u32, _ opqArgs: Span<u32>, nOpq: usize, _ bst: Span<u32>, outTuples: inout Span<u32>, countIn: usize) -> usize {
        let fnH: u64 = SemaTable.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: fnTok)
        let maxN: usize = ast.count / 4
        var n: usize = countIn
        var cand = Span<u32>(stack: 8)
        for id in 1..maxN {
            let k: u32 = AstArena.nodeKind(ast, id as u32)
            if k == 0 || n *% 8 +% 8 > outTuples.count { break }
            if k != AstKind.call { continue }
            let callee: u32 = AstArena.nodeA(ast, id as u32)
            if callee == 0 || SemaTable.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: AstArena.nodeToken(ast, callee)) != fnH { continue }
            for z in 0..8 { cand[z] = 0xFFFF_FFFF }
            if LlvmProto.resolveCallSiteTuple(src, tokens, ast, extra, syms, symCount: bst[25], callId: id as u32, opqArgs, nOpq: nOpq, bst, &cand) {
                n = LlvmProto.appendUniqueTuple(src, tokens, syms, cand, nOpq: nOpq, &outTuples, count: n)
            }
        }
        n
    }
    private static fun seedTwoOpqTuples(_ src: Span<u8>, _ tokens: Span<u64>, _ syms: Span<u64>, _ c0: Span<u32>, k0: usize, _ g0: Span<u32>, kg0: usize, _ c1: Span<u32>, k1: usize, tuples: inout Span<u32>, countIn: usize) -> usize {
        var n: usize = countIn
        var cand = Span<u32>(stack: 8)
        for z in 0..8 { cand[z] = 0xFFFF_FFFF }
        let lim0: usize = k0 <= 256 ? k0 : 256
        let lim1: usize = k1 <= 64 ? k1 : 64
        for i in 0..lim0 { for j in 0..lim1 { cand[0] = c0[i]
            cand[1] = c1[j]
            cand[4] = 0xFFFF_FFFF
            n = LlvmProto.appendUniqueTuple(src, tokens, syms, cand, nOpq: 2, &tuples, count: n) } }
        for gi in 0..kg0 { for i in 0..lim0 { for j in 0..lim1 { cand[0] = g0[gi]
            cand[1] = c1[j]
            cand[4] = c0[i]
            n = LlvmProto.appendUniqueTuple(src, tokens, syms, cand, nOpq: 2, &tuples, count: n) } } }
        n
    }
    /// Appends cross-module conformer tuples from shared `syms` for `1..2` `some Proto` params (incl. bounded generic structs, `t1023`).
    pub static fun seedCrossModuleOpaqueTuples(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, pOff: usize, _ opqs: Span<u32>, nOpq: usize, _ bst: Span<u32>, tuples: inout Span<u32>, countIn: usize) -> usize {
        if nOpq == 0 || nOpq > 2 { return countIn }
        var c0 = Span<u32>.allocate(count: 256)
        var g0 = Span<u32>.allocate(count: 64)
        let p0Tok: u32 = AstArena.nodeToken(ast, AstArena.nodeA(ast, extra[pOff +% (opqs[0] as usize)]))
        let k0: usize = SemaProto.collectCrossModuleConformers(src, tokens, syms, symCount: bst[25], protoToken: p0Tok, wantGeneric: false, &c0, countIn: 0)
        let kg0: usize = SemaProto.collectCrossModuleConformers(src, tokens, syms, symCount: bst[25], protoToken: p0Tok, wantGeneric: true, &g0, countIn: 0)
        var n: usize = countIn
        if nOpq == 2 {
            var c1 = Span<u32>.allocate(count: 64)
            let k1: usize = SemaProto.collectCrossModuleConformers(src, tokens, syms, symCount: bst[25], protoToken: AstArena.nodeToken(ast, AstArena.nodeA(ast, extra[pOff +% (opqs[1] as usize)])), wantGeneric: false, &c1, countIn: 0)
            n = LlvmProto.seedTwoOpqTuples(src, tokens, syms, c0, k0: k0, g0, kg0: kg0, c1, k1: k1, &tuples, countIn: countIn)
            c1.deallocate()
        } else {
            var cand = Span<u32>(stack: 8)
            for z in 0..8 { cand[z] = 0xFFFF_FFFF }
            for i in 0..k0 { cand[0] = c0[i]
                cand[4] = 0xFFFF_FFFF
                n = LlvmProto.appendUniqueTuple(src, tokens, syms, cand, nOpq: 1, &tuples, count: n) }
            for gi in 0..kg0 { for i in 0..k0 { cand[0] = g0[gi]
                cand[4] = c0[i]
                n = LlvmProto.appendUniqueTuple(src, tokens, syms, cand, nOpq: 1, &tuples, count: n) } }
        }
        g0.deallocate()
        c0.deallocate()
        n }
    /// Computes the monomorphized callee hash for a bounded generic struct instance method (`Owner__m_ov<tag>` for generic-field structs, `t1023`).
    pub static fun genStructMethodKey(_ src: Span<u8>, _ tokens: Span<u64>, _ syms: Span<u64>, symCount: u32, structEnc: u32, argEnc: u32, nameToken: u32) -> u64 {
        let sSym: u32 = LlvmProto.conformerSym(src, tokens, syms, symCount: symCount, confEnc: structEnc)
        if !SemaProto.hasGenericFieldBySym(syms, symIdx: sSym) && (structEnc & 0x8000_0000) == 0 && (argEnc & 0x8000_0000) == 0 { return SemaProto.genericSpecQualHash(src, tokens, ownerTok: structEnc, argTok: argEnc, nameTok: nameToken) }
        SemaProto.taggedQualHash(src, tokens, ownerPrefix: LlvmProto.conformerPrefix(src, tokens, syms, confEnc: structEnc), nameToken: nameToken, tag: SemaProto.opaqueSpecTag(LlvmProto.conformerPrefix(src, tokens, syms, confEnc: argEnc))) }
    /// Rewrites `tgt[2..3]` for a bounded generic struct instance call (`lr.nextByte()`, `r.nextByte()`, `t1018`/`t1023`).
    pub static fun applyGenStructInstanceTarget(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, _ bst: Span<u32>, callee: u32, nameToken: u32, node: u32, tgt: inout Span<u32>) -> bool {
        if tgt[0] == 0xFFFF_FFFF || !SemaProto.isBoundedGenericStruct(src, tokens, ast, extra, syms, symCount: bst[25], ownerTok: tgt[0]) { return false }
        let ga: u32 = LlvmProto.resolveGenericStructArgTok(src, tokens, ast, extra, syms, symCount: bst[25], exprNode: AstArena.nodeA(ast, callee), beforeNode: node, bst)
        if ga == 0xFFFF_FFFF { return false }
        LlvmProto.writeHashedTarget(symIdx: tgt[1], key: LlvmProto.genStructMethodKey(src, tokens, syms, symCount: bst[25], structEnc: tgt[0], argEnc: ga, nameToken: nameToken), &tgt)
        true }
    /// Rewrites `tgt[2..3]` for multi-`some` (`2..4` params) or generic-struct-arg opaque calls (`t1018`).
    pub static fun applyMultiOpaqueTarget(_ src: Span<u8>, _ tokens: Span<u64>, nameToken: u32, recvPref: u64, _ argPrefs: Span<u64>, nOpq: usize, tgt: inout Span<u32>) {
        if nOpq == 0 || tgt[1] == 0xFFFF_FFFF { return }
        LlvmProto.writeHashedTarget(symIdx: tgt[1], key: SemaProto.taggedQualHash(src, tokens, ownerPrefix: tgt[0] != 0xFFFF_FFFF ? SemaTable.ownerPrefixHash(src, tokens, ownerToken: tgt[0]) : recvPref, nameToken: nameToken, tag: SemaProto.multiOpaqueSpecTag(argPrefs, count: nOpq)), &tgt) }
    /// Scans call sites of `fnTok` in `ast` to also collect imported concrete struct arguments for `some Proto` monomorphization.
    pub static fun collectOpaqueCallSiteConformers(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, symCount: u32, fnTok: u32, argIdx: usize, out: inout Span<u32>, countIn: usize) -> usize {
        let fnH: u64 = SemaTable.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: fnTok)
        let maxN: usize = ast.count / 4
        var n: usize = countIn
        for id in 1..maxN {
            let k: u32 = AstArena.nodeKind(ast, id as u32)
            if k == 0 || n >= out.count { break }
            if k != AstKind.call { continue }
            let callee: u32 = AstArena.nodeA(ast, id as u32)
            let argOff = AstArena.nodeB(ast, id as u32) as usize
            if callee == 0 || argIdx >= (AstArena.nodeAux(ast, id as u32) as usize) || argOff +% argIdx >= extra.count || SemaTable.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: AstArena.nodeToken(ast, callee)) != fnH { continue }
            let st: u32 = LlvmProto.resolveOpaqueArgStructTok(src, tokens, ast, syms, symCount: symCount, argExpr: AstArena.nodeA(ast, extra[argOff +% argIdx]), beforeNode: id as u32)
            if st != 0xFFFF_FFFF { n = LlvmProto.appendUniqueConformer(src, tokens, tok: st, &out, count: n) } }
        n }
    private static fun collectOneGenericFnConformers(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, symCount: u32, fnNode: u32, paramTok: u32, out: inout Span<u32>, countIn: usize) -> usize {
        let mOff = AstArena.nodeA(ast, fnNode) as usize
        let pOff = extra[mOff] as usize
        let gi: u32 = SemaProto.findGenericParamIndex(src, tokens, ast, extra, pOffset: pOff, pCount: extra[mOff +% 1] as usize, paramTok: paramTok)
        if gi == 0xFFFF_FFFF { return countIn }
        let hasSelf: bool = pOff < extra.count && (AstArena.nodeAux(ast, extra[pOff]) & 3) >= 2
        LlvmProto.collectOpaqueCallSiteConformers(src, tokens, ast, extra, syms, symCount: symCount, fnTok: AstArena.nodeToken(ast, fnNode), argIdx: hasSelf && gi > 0 ? ((gi -% 1) as usize) : (gi as usize), &out, countIn: countIn) }
    /// Collects concrete struct arguments from inferred call sites `fn(x)` (and sibling `<W: Bound>` callers) for `<V: Bound>` (`t1009`).
    pub static fun collectGenericInferredConformers(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, symCount: u32, moduleRoot: u32, functionNode: u32, _ gp: Span<u32>, out: inout Span<u32>, countIn: usize) -> usize {
        var n: usize = LlvmProto.collectOneGenericFnConformers(src, tokens, ast, extra, syms, symCount: symCount, fnNode: functionNode, paramTok: gp[0], &out, countIn: countIn)
        if moduleRoot == 0 { return n }
        let bH: u64 = SemaTable.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: gp[1])
        let dOff = AstArena.nodeA(ast, moduleRoot) as usize
        let dCnt = AstArena.nodeB(ast, moduleRoot) as usize
        var sgp = Span<u32>(stack: 2)
        for di in 0..dCnt {
            if dOff +% di >= extra.count || n >= out.count { break }
            let d: u32 = extra[dOff +% di]
            if d != functionNode && AstArena.nodeKind(ast, d) == AstKind.funDeclaration && SemaProto.findFunGenericBound(tokens, ast, functionNode: d, &sgp) && SemaTable.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: sgp[1]) == bH { n = LlvmProto.collectOneGenericFnConformers(src, tokens, ast, extra, syms, symCount: symCount, fnNode: d, paramTok: sgp[0], &out, countIn: n) } }
        n }

    /// Lowers `for v in seq` over any `Sequence`/`IteratorProtocol` struct (`makeIterator()` -> `mutating fun next() -> Element?`).
    pub static fun lowerSequenceForIn(_ src: Span<u8>, _ tokens: Span<u64>, _ syms: Span<u64>, seqVal: LlvmVal, seqPref: u64, varTok: u32, lvars: inout Span<u64>, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>, outLabels: inout Span<u32>, outRegs: inout Span<u32>) -> bool {
        if seqPref == 0 { return false }
        let mkKey: u64 = LlvmSynthTok.hashSuffixBytes(seqPref, b"makeIterator")
        let mkSym: u32 = SemaTable.lookup(syms, symbolCount: bst[25], mkKey)
        if mkSym == 0xFFFF_FFFF { return false }
        let itPref: u64 = SemaTable.symbolReturnOwnerHash(syms, mkSym)
        if itPref == 0 { return false }
        let nxKey: u64 = LlvmSynthTok.hashSuffixBytes(itPref, b"next")
        let nxSym: u32 = SemaTable.lookup(syms, symbolCount: bst[25], nxKey)
        if nxSym == 0xFFFF_FFFF { return false }
        let seqPtr: LlvmVal = LlvmObjOps.ensureObjPtr(seqVal, &ir, &bst)
        var ar = Span<u32>(stack: 1)
        var at = Span<u32>(stack: 1)
        ar[0] = seqPtr.reg
        at[0] = seqPtr.ty.id
        let itVal: LlvmVal = LlvmObjOps.unpackCompactToObj(&ir, &bst, LlvmBuilder.callDirect(&ir, &bst, &cpool, ownerToken: Wire.calleeTag | ((mkKey & Wire.calleeKeyMask) as u32), nameToken: ((mkKey >> 16) & 0xFFFF_FFFF) as u32, ar, at, argc: 1, returnType: LlvmTy.fromIdentifier(SemaTable.symbolCompactReturnTyId(syms, symCount: bst[25], mkSym))))
        let itSlot: LlvmVal = LlvmBuilder.alloca(&ir, &bst, LlvmTy.userObject)
        LlvmBuilder.store(&ir, &bst, itVal, into: itSlot, ty: LlvmTy.userObject)
        let lc: u32 = LlvmBuilder.nextLabel(&bst)
        let lb: u32 = LlvmBuilder.nextLabel(&bst)
        let ls: u32 = LlvmBuilder.nextLabel(&bst)
        let le: u32 = LlvmBuilder.nextLabel(&bst)
        LlvmBuilder.br(&ir, &bst, to: lc)
        LlvmBuilder.label(&ir, &bst, lc)
        ar[0] = itSlot.reg
        at[0] = LlvmTy.pointerType.id
        let optVal: LlvmVal = LlvmObjOps.unpackCompactToObj(&ir, &bst, LlvmBuilder.callDirect(&ir, &bst, &cpool, ownerToken: Wire.calleeTag | ((nxKey & Wire.calleeKeyMask) as u32), nameToken: ((nxKey >> 16) & 0xFFFF_FFFF) as u32, ar, at, argc: 1, returnType: LlvmTy.fromIdentifier(SemaTable.symbolCompactReturnTyId(syms, symCount: bst[25], nxSym))))
        LlvmBuilder.conditionBranch(&ir, &bst, LlvmBuilder.icmp(&ir, &bst, LlvmOp.icmpNotEquals, LlvmObjOps.objectGet(&ir, &bst, optVal, fieldIndex: 0, fieldType: LlvmTy.i64), LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64, 0)), thenL: lb, elseL: le)
        LlvmBuilder.pushLoop(&bst, contL: ls, endL: le)
        LlvmBuilder.label(&ir, &bst, lb)
        LlvmObjOps.lvarBindSSAOwner(src, tokens, varTok, LlvmObjOps.objectGet(&ir, &bst, optVal, fieldIndex: 1, fieldType: LlvmTy.i64), ownerToken: 0xFFFF_FFFF, &lvars, &bst)
        outLabels[0] = lc
        outLabels[1] = ls
        outLabels[2] = le
        outRegs[0] = 0xFFFF_FFFF
        outRegs[1] = 0
        true
    }
    private static fun isFloatExprNode(_ ast: Span<u32>, _ node: u32) -> bool {
        let k: u32 = AstArena.nodeKind(ast, node)
        (k == AstKind.intLiteral && AstArena.nodeAux(ast, node) == 1) || (k == AstKind.unary && AstArena.nodeAux(ast, node) == 53 && AstArena.nodeKind(ast, AstArena.nodeA(ast, node)) == AstKind.intLiteral && AstArena.nodeAux(ast, AstArena.nodeA(ast, node)) == 1)
    }
    /// Infers the element `Span` type (`Span<f64>` vs `Span<u64>`) for parameterized `test(...)` array literals.
    pub static fun paramArraySpanType(_ ast: Span<u32>, _ extra: Span<u32>, iterN: u32, bst: inout Span<u32>) -> LlvmTy {
        if AstArena.nodeKind(ast, iterN) != AstKind.structLiteral { return LlvmTy.spanU64 }
        let off = AstArena.nodeA(ast, iterN) as usize
        if AstArena.nodeAux(ast, iterN) == 0 { LlvmEmitErr.record(&bst, code: LlvmEmitErr.unsupportedExpr(), tok: AstArena.nodeToken(ast, iterN))
            return LlvmTy.spanU64 }
        (off < extra.count && LlvmProto.isFloatExprNode(ast, extra[off])) ? LlvmTy.spanF64 : LlvmTy.spanU64
    }
    private static fun stmtHasUnboundedForCond(_ ast: Span<u32>, _ extra: Span<u32>, s: u32, depth: u32) -> bool {
        let k: u32 = AstArena.nodeKind(ast, s)
        if k == AstKind.forCondition && AstArena.nodeAux(ast, s) == 0 { return true }
        if k == AstKind.forCondition || k == AstKind.forRange || k == AstKind.forIn { return LlvmProto.hasUnboundedForCond(ast, extra, blockN: AstArena.nodeB(ast, s), depth: depth +% 1) }
        if k == AstKind.ifStatement {
            let pr = AstArena.nodeB(ast, s) as usize
            return pr +% 1 < extra.count && (LlvmProto.hasUnboundedForCond(ast, extra, blockN: extra[pr], depth: depth +% 1) || LlvmProto.hasUnboundedForCond(ast, extra, blockN: extra[pr +% 1], depth: depth +% 1))
        }
        false
    }
    /// Returns `true` iff `blockN` (or `else if` statement) contains any unbounded `for cond { ... }` loop (`aux == 0`, AL-BUG-17).
    pub static fun hasUnboundedForCond(_ ast: Span<u32>, _ extra: Span<u32>, blockN: u32, depth: u32) -> bool {
        if blockN == 0 || depth > 64 { return false }
        if AstArena.nodeKind(ast, blockN) != AstKind.block { return LlvmProto.stmtHasUnboundedForCond(ast, extra, s: blockN, depth: depth) }
        let off = AstArena.nodeA(ast, blockN) as usize
        let cnt = AstArena.nodeB(ast, blockN) as usize
        for i in 0..cnt {
            if off +% i >= extra.count { break }
            if LlvmProto.stmtHasUnboundedForCond(ast, extra, s: extra[off +% i], depth: depth) { return true }
        }
        false
    }

    /// Resolves generic specialization call hash `Owner<Arg>.method` (substituting `bst[250] -> bst[251]` inside monomorphized structs).
    pub static fun resolveGenericCallHash(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>, _ bst: Span<u32>, callee: u32, ownerToken: u32, nameToken: u32) -> u64 {
        if AstArena.nodeKind(ast, callee) != AstKind.member || ownerToken == 0xFFFF_FFFF { return 0 }
        let rawArg: u32 = AstArena.nodeB(ast, callee)
        if rawArg == 0 || (rawArg as usize) >= tokens.count { return 0 }
        let effArg: u32 = (bst.count >= 252 && bst[250] != 0 && SemaTable.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: rawArg) == SemaTable.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: bst[250] -% 1)) ? (bst[251] -% 1) : rawArg
        let aSym: u32 = SemaTable.lookup(syms, symbolCount: bst[25], SemaTable.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: effArg))
        (aSym == 0xFFFF_FFFF || SemaTable.symbolFlags(syms, aSym) != 0x20) ? 0 : SemaProto.genericSpecQualHash(src, tokens, ownerTok: ownerToken, argTok: effArg, nameTok: nameToken) }
    /// Packs `(ownerToken & 0xFFFF) | (bst[251] << 16)` when emitting a monomorphized generic struct (not generic fun `bst[254] != 0`).
    pub static fun packedOwnerToken(ownerToken: u32, _ bst: Span<u32>) -> u32 {
        (!(bst.count >= 255 && bst[254] != 0) && ownerToken != 0xFFFF_FFFF && bst.count >= 252 && bst[251] != 0) ? ((ownerToken & 0xFFFF) | (bst[251] << 16)) : ownerToken }
    /// Substitutes generic type parameter `W` (`bst[250]`) -> concrete conformer (`bst[251]`) in static calls `W.method(...)`.
    pub static fun substGenericOwner(_ src: Span<u8>, _ tokens: Span<u64>, _ bst: Span<u32>, rawOwner: u32) -> u32 {
        (rawOwner != 0xFFFF_FFFF && bst.count >= 252 && bst[250] != 0 && SemaTable.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: rawOwner) == SemaTable.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: bst[250] -% 1)) ? ((bst[251] & 0x8000_0000) != 0 ? 0xFFFF_FFFF : (bst[251] -% 1)) : rawOwner }
    /// Rewrites `tgt[2..3]` to the monomorphized `_ov<hex3>` specialization hash for explicit `fn<Arg>(...)` / `Owner.fn<Arg>(...)`.
    pub static fun applyGenericFunCallTarget(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, _ bst: Span<u32>, callee: u32, nameToken: u32, node: u32, tgt: inout Span<u32>) {
        if tgt[1] == 0xFFFF_FFFF || (AstArena.nodeKind(ast, callee) == AstKind.member && AstArena.nodeB(ast, callee) != 0) { return }
        let callTok: u32 = AstArena.nodeToken(ast, node)
        if (callTok as usize) >= tokens.count || ((tokens[callTok as usize] >> 56) as u8) != 25 || !SemaProto.hasBoundedGenericFun(src, tokens, ast, extra, moduleRoot: bst[23], ownerToken: tgt[0], nameToken: nameToken) { return }
        let effArg: u32 = LlvmProto.substGenericOwner(src, tokens, bst, rawOwner: callTok)
        let aSym: u32 = SemaTable.lookup(syms, symbolCount: bst[25], SemaTable.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: effArg))
        if aSym == 0xFFFF_FFFF || SemaTable.symbolFlags(syms, aSym) != 0x20 { return }
        let specH: u64 = SemaProto.taggedQualHash(src, tokens, ownerPrefix: tgt[0] != 0xFFFF_FFFF ? SemaTable.ownerPrefixHash(src, tokens, ownerToken: tgt[0]) : 0, nameToken: nameToken, tag: SemaProto.opaqueSpecTag(SemaTable.ownerPrefixHash(src, tokens, ownerToken: effArg)))
        tgt[2] = Wire.calleeTag | ((specH & Wire.calleeKeyMask) as u32)
        tgt[3] = ((specH >> 16) & 0xFFFF_FFFF) as u32 }
    /// Returns `true` iff `callNode` is directly wrapped by a `try` expression (allowing intermediate `await` or `unsafe { ... }`).
    pub static fun isDirectTryCall(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, callNode: u32) -> bool {
        var cur: u32 = callNode
        for _step in 0..4 {
            let next: u32 = cur +% 1
            if ((next as usize) *% 4) +% 2 >= ast.count || AstArena.nodeA(ast, next) != cur { return false }
            let nk: u32 = AstArena.nodeKind(ast, next)
            if nk == AstKind.tryExpression {
                let tt = AstArena.nodeToken(ast, next) as usize
                if tt < tokens.count && AstArena.tokenIsWord(src, tokens[tt], 0x797274, len: 3) { return true }
                cur = next
                continue }
            if nk == AstKind.unary && AstArena.nodeAux(ast, next) == 98 { return true }
            if nk == AstKind.unary && AstArena.nodeAux(ast, next) == 99 { cur = next
                continue }
            return false }
        false }
    private static fun lookupOverloadOrAlias(_ syms: Span<u64>, symCount: u32, rawH: u64, outKey: inout Span<u64>) -> u32 {
        outKey[0] = 0
        let s: u32 = SemaTable.lookup(syms, symbolCount: symCount, rawH)
        if s == 0xFFFF_FFFF || SemaTable.symbolIsComputedAccessor(syms, s) { return 0xFFFF_FFFF }
        let ts: u32 = SemaTable.lookup(syms, symbolCount: symCount, SemaTable.overloadAliasTargetKey(rawH))
        outKey[0] = ts != 0xFFFF_FFFF ? SemaTable.symbolPackedWord(syms, ts) : rawH
        ts != 0xFFFF_FFFF ? SemaTable.lookup(syms, symbolCount: symCount, outKey[0]) : s }
    private static fun writeHashedTarget(symIdx: u32, key: u64, tgt: inout Span<u32>) { tgt[1] = symIdx
        tgt[2] = Wire.calleeTag | ((key & Wire.calleeKeyMask) as u32)
        tgt[3] = ((key >> 16) & 0xFFFF_FFFF) as u32 }
    private static fun writeBaseTarget(baseSym: u32, baseH: u64, ownerTok: u32, nameToken: u32, pref: u64, _ bst: Span<u32>, tgt: inout Span<u32>) {
        let useH: bool = (ownerTok == 0xFFFF_FFFF && pref != 0) || (bst.count >= 84 && bst[83] != 0)
        tgt[1] = baseSym
        tgt[2] = useH ? (Wire.calleeTag | ((baseH & Wire.calleeKeyMask) as u32)) : ownerTok
        tgt[3] = useH ? (((baseH >> 16) & 0xFFFF_FFFF) as u32) : nameToken }
    private static fun pickThrowsTarget(_ syms: Span<u64>, _ bst: Span<u32>, thH: u64, baseSym: u32, baseH: u64, ownerTok: u32, nameToken: u32, pref: u64, tgt: inout Span<u32>) {
        var keyBox = Span<u64>(stack: 1)
        let thSym: u32 = LlvmProto.lookupOverloadOrAlias(syms, symCount: bst[25], rawH: thH, &keyBox)
        if thSym != 0xFFFF_FFFF { LlvmProto.writeHashedTarget(symIdx: thSym, key: keyBox[0], &tgt) }
        else if baseSym != 0xFFFF_FFFF && (SemaTable.symbolFlags(syms, baseSym) & 4) != 0 && tgt[1] != baseSym { LlvmProto.writeBaseTarget(baseSym: baseSym, baseH: baseH, ownerTok: ownerTok, nameToken: nameToken, pref: pref, bst, &tgt) } }
    private static fun pickNonThrowsTarget(_ syms: Span<u64>, _ bst: Span<u32>, ovH: u64, baseSym: u32, baseH: u64, ownerTok: u32, nameToken: u32, pref: u64, tgt: inout Span<u32>) {
        var keyBox = Span<u64>(stack: 1)
        let ovSym: u32 = LlvmProto.lookupOverloadOrAlias(syms, symCount: bst[25], rawH: ovH, &keyBox)
        if ovSym != 0xFFFF_FFFF && (SemaTable.symbolFlags(syms, ovSym) & 4) == 0 {
            if tgt[1] != ovSym { LlvmProto.writeHashedTarget(symIdx: ovSym, key: keyBox[0], &tgt) }
            return }
        if baseSym != 0xFFFF_FFFF && (SemaTable.symbolFlags(syms, baseSym) & 4) == 0 && tgt[1] != baseSym && tgt[1] != 0xFFFF_FFFF && (SemaTable.symbolFlags(syms, tgt[1]) & 4) != 0 { LlvmProto.writeBaseTarget(baseSym: baseSym, baseH: baseH, ownerTok: ownerTok, nameToken: nameToken, pref: pref, bst, &tgt) } }
    /// Disambiguates throwing vs non-throwing overloads and rewrites `<H: Protocol>` generic-function calls on `tgt`.
    pub static fun applyCallDisambiguation(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, _ bst: Span<u32>, callee: u32, nameToken: u32, node: u32, isInst: bool, recvPref: u64, tgt: inout Span<u32>) {
        let ownerTok: u32 = tgt[0]
        let pref: u64 = ownerTok != 0xFFFF_FFFF ? SemaTable.ownerPrefixHash(src, tokens, ownerToken: ownerTok) : recvPref
        let argc = AstArena.nodeAux(ast, node) as usize
        let totArgs: u32 = (argc as u32) +% (isInst ? 1 : 0)
        let allLblH: u32 = SemaTable.callArgLabelsHash16(src, tokens, ast, extra, argOffset: AstArena.nodeB(ast, node) as usize, argc: argc)
        let baseH: u64 = pref != 0 ? SemaTable.qualHashFromPrefix(pref, src, tokens, nameToken: nameToken) : SemaTable.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: nameToken)
        let baseSym: u32 = SemaTable.lookup(syms, symbolCount: bst[25], baseH)
        if LlvmProto.isDirectTryCall(src, tokens, ast, callNode: node) { LlvmProto.pickThrowsTarget(syms, bst, thH: SemaOverload.throwsOverloadQualHash(src, tokens, ownerPrefix: pref, nameToken: nameToken, pCount: totArgs, allLblHash: allLblH), baseSym: baseSym, baseH: baseH, ownerTok: ownerTok, nameToken: nameToken, pref: pref, &tgt) }
        else { LlvmProto.pickNonThrowsTarget(syms, bst, ovH: SemaOverload.overloadQualHash(src, tokens, ownerPrefix: pref, nameToken: nameToken, pCount: totArgs, allLblHash: allLblH), baseSym: baseSym, baseH: baseH, ownerTok: ownerTok, nameToken: nameToken, pref: pref, &tgt) }
        LlvmProto.applyGenericFunCallTarget(src, tokens, ast, extra, syms, bst, callee: callee, nameToken: nameToken, node: node, &tgt) }
}
test "LlvmProto primitivePrefixHash and resolveOwnerOrSelf handle primitive & Self types" {
    let h32: u64 = LlvmProto.primitivePrefixHash(LlvmTy.i32.id)
    let h64: u64 = LlvmProto.primitivePrefixHash(LlvmTy.i64.id)
    let hb: u64 = LlvmProto.primitivePrefixHash(LlvmTy.i1.id)
    expect(h32 != 0 && h64 != 0 && hb != 0 && h32 != h64 && h64 != hb)
    let src: Span<u8> = b"Self"
    var toks = Span<u64>(stack: 2)
    toks[0] = (0 as u64) | ((4 as u64) << 32) | ((25 as u64) << 56)
    var bst = Span<u32>(stack: 32)
    bst[28] = 9
    expect(LlvmProto.isSelfToken(src, toks, tok: 0) && LlvmProto.resolveOwnerOrSelf(src, toks, bst, tok: 0) == 9) }
