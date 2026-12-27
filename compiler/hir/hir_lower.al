/// Typed `AstToHir` Lowerer with Zero-Splicing Batch-A Desugaring & Lossless Spans (`proven`, `no_alloc`).
///
/// Lowers a parsed `AstArena` module directly into flat SoA `HirArena` + unified `HirTypePool`
/// + `HirDefTable` with exact original `(spanOff, spanLen)` preserved on every lowered & desugared node:
///   - `var x: T?` implicit `nil`, `if let`/`guard let`/`while let`, `a?.b`, `try?`, `??`
///   - `switch` range cases `0..10`/`0..=10`, `if case`, typed `catch .v`
///   - Labeled loops `outer: for`/`break outer`, closures & `$0`, bare ops, trailing closures, `.enumerated()`
proven mod compiler.hir.hir_lower

use compiler.ast.arena
use compiler.ast.tok_hash
use compiler.hir.hir_arena
use compiler.hir.hir_types
use compiler.lexer.token
use compiler.semir.types
/// Typed `AstArena` -> `HirArena` lowerer (`proven`, zero UTF-8 text splicing, lossless source spans).
/// Internal `ctx[0..7]` packs `[hirNodeCnt, hirExtraCnt, hirOverflow, desugarCnt, typeCnt, defCnt, depth]`.
pub struct AstToHir {
    private static fun tokSpanOff(_ tokens: Span<u64>, tokIdx: u32) -> u32
    spec { effects no_alloc, no_recursion } { (tokIdx as usize) < tokens.count ? (tokenOffset(tokens[tokIdx as usize]) as u32) : 0 }
    private static fun tokSpanLen(_ tokens: Span<u64>, tokIdx: u32) -> u32
    spec { effects no_alloc, no_recursion } { (tokIdx as usize) < tokens.count ? (tokenLength(tokens[tokIdx as usize]) as u32) : 0 }
    private static fun tokHash(_ src: Span<u8>, _ tokens: Span<u64>, tokIdx: u32) -> u32
    spec { effects no_alloc, no_recursion } {
        TokHash.fnv32TokenAt(src, tokens, tokIdx, fallback: 0)
    }
    private static fun internOpt(typeTable: inout Span<u64>, ctx: inout Span<u32>, innerTy: u32) -> u32
    spec { effects no_alloc, no_recursion; requires ctx.count >= 7 && typeTable.count <= 1_000_000 } {
        var tc = Span<u32>(stack: 1)
        tc[0] = ctx[4]
        let out: u32 = HirTypePool.internOptional(&typeTable, &tc, innerType: innerTy, qualifiers: 0)
        ctx[4] = tc[0]
        out
    }
    private static fun addCtxDef(defs: inout Span<u32>, ctx: inout Span<u32>, kind: u32, flags: u32, nameHash: u32, typeID: u32, spanOff: u32) -> u32
    spec { effects no_alloc, no_recursion; requires ctx.count >= 7 && defs.count <= 2_000_000 } {
        var dc = Span<u32>(stack: 1)
        dc[0] = ctx[5]
        let id: u32 = HirDefTable.addDef(&defs, &dc, kind: kind, flags: flags, nameHash: nameHash, typeID: typeID, spanOff: spanOff)
        ctx[5] = dc[0]
        id
    }
    /// Resolves an `AstKind.typeReference` node into a canonical `HirTypePool` `TypeID`.
    pub static fun resolveTypeNode(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, typeNode: u32, typeTable: inout Span<u64>, ctx: inout Span<u32>, _ defs: Span<u32>) -> u32
    spec { effects no_alloc; requires ctx.count >= 7 && typeTable.count <= 1_000_000 } {
        if typeNode == 0 { return HirTypePool.tyU64 }
        let tokIdx: u32 = AstArena.nodeToken(ast, typeNode)
        let isOpt: bool = (AstArena.nodeAux(ast, typeNode) & 32) != 0
        var baseTy: u32 = HirTypePool.tyU64
        if (tokIdx as usize) < tokens.count {
            let t: u64 = tokens[tokIdx as usize]
            let builtin: u32 = HirTypePool.resolveBuiltinToken(src, t)
            if builtin != 0 {
                baseTy = builtin
            } else if AstArena.tokenIsWord(src, t, 0x6E617053, len: 4) {
                let eN: u32 = AstArena.nodeA(ast, typeNode)
                let eTok = eN != 0 ? (AstArena.nodeToken(ast, eN) as usize) : tokens.count
                let eTy: u32 = eTok < tokens.count ? HirTypePool.resolveBuiltinToken(src, tokens[eTok]) : HirTypePool.tyU8
                var tc = Span<u32>(stack: 1)
                tc[0] = ctx[4]
                baseTy = HirTypePool.internSpan(&typeTable, &tc, elemType: eTy != 0 ? eTy : HirTypePool.tyU8, isMut: false, qualifiers: 0)
                ctx[4] = tc[0]
            } else {
                let did: u32 = HirDefTable.lookupName(defs, defCount: ctx[5], nameHash: AstToHir.tokHash(src, tokens, tokIdx: tokIdx))
                if did != 0 && HirDefTable.defTypeID(defs, did) != 0 { baseTy = HirDefTable.defTypeID(defs, did) }
            }
        }
        isOpt ? AstToHir.internOpt(&typeTable, &ctx, innerTy: baseTy) : baseTy
    }
    private static fun inferBinaryType(opTokKind: u32, lhsTy: u32, rhsTy: u32) -> u32
    spec { effects no_alloc, no_recursion } {
        if opTokKind == 45 || opTokKind == 46 || (opTokKind >= 48 && opTokKind <= 51) || opTokKind == 66 || opTokKind == 68 { return HirTypePool.tyBool }
        lhsTy != 0 ? lhsTy : (rhsTy != 0 ? rhsTy : HirTypePool.tyU64)
    }
    private static fun lowerLiteralOrIdent(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, node: u32, hirNodes: inout Span<u32>, ctx: inout Span<u32>, _ defs: Span<u32>) -> u32
    spec { effects no_alloc; requires ctx.count >= 7 && hirNodes.count <= 4_000_000 } {
        let k: u32 = AstArena.nodeKind(ast, node)
        let aux: u32 = AstArena.nodeAux(ast, node)
        let tok: u32 = AstArena.nodeToken(ast, node)
        let sOff: u32 = AstToHir.tokSpanOff(tokens, tokIdx: tok)
        let sLen: u32 = AstToHir.tokSpanLen(tokens, tokIdx: tok)
        if k == AstKind.intLiteral {
            if aux == 4 {
                ctx[3] +%= 1
                return HirArena.alloc(&hirNodes, &ctx, kind: HirKind.nilLit, flags: 0, typeID: HirTypePool.tyNil, spanOff: sOff, spanLen: sLen, lhs: 0, rhs: 0, aux: 0, defID: 0)
            }
            return HirArena.alloc(&hirNodes, &ctx, kind: HirKind.intLit, flags: aux, typeID: aux == 1 ? HirTypePool.tyF64 : HirTypePool.tyU64, spanOff: sOff, spanLen: sLen, lhs: tok, rhs: 0, aux: aux, defID: 0)
        }
        if k == AstKind.boolLiteral { return HirArena.alloc(&hirNodes, &ctx, kind: HirKind.boolLit, flags: 0, typeID: HirTypePool.tyBool, spanOff: sOff, spanLen: sLen, lhs: aux, rhs: 0, aux: 0, defID: 0) }
        if k == AstKind.stringLiteral || k == AstKind.charLiteral { return HirArena.alloc(&hirNodes, &ctx, kind: HirKind.strLit, flags: aux, typeID: k == AstKind.charLiteral ? HirTypePool.tyU8 : HirTypePool.tyString, spanOff: sOff, spanLen: sLen, lhs: tok, rhs: 0, aux: aux, defID: 0) }
        let h: u32 = AstToHir.tokHash(src, tokens, tokIdx: tok)
        let did: u32 = HirDefTable.lookupName(defs, defCount: ctx[5], nameHash: h)
        let ty: u32 = (did != 0 && HirDefTable.defTypeID(defs, did) != 0) ? HirDefTable.defTypeID(defs, did) : HirTypePool.tyU64
        HirArena.alloc(&hirNodes, &ctx, kind: HirKind.localRef, flags: aux, typeID: ty, spanOff: sOff, spanLen: sLen, lhs: tok, rhs: 0, aux: h, defID: did)
    }
    private static fun lowerCallArg(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ astExtra: Span<u32>, argNode: u32, hirNodes: inout Span<u32>, hirExtra: inout Span<u32>, ctx: inout Span<u32>, typeTable: inout Span<u64>, defs: inout Span<u32>) -> u32
    spec { effects no_alloc; requires ctx.count >= 7 && hirNodes.count <= 4_000_000 && typeTable.count <= 1_000_000 && defs.count <= 2_000_000 } {
        let valAst: u32 = AstArena.nodeKind(ast, argNode) == AstKind.callArgument ? AstArena.nodeA(ast, argNode) : argNode
        let aTok: u32 = AstArena.nodeToken(ast, valAst)
        let tk: u8 = (aTok as usize) < tokens.count ? tokenKind(tokens[aTok as usize]) : 0
        if AstArena.nodeKind(ast, valAst) == AstKind.ident && tk >= 45 && tk <= 71 {
            ctx[3] +%= 1
            return HirArena.alloc(&hirNodes, &ctx, kind: HirKind.closureExpr, flags: 0x200, typeID: HirTypePool.tyU64, spanOff: AstToHir.tokSpanOff(tokens, tokIdx: aTok), spanLen: AstToHir.tokSpanLen(tokens, tokIdx: aTok), lhs: 0, rhs: 0, aux: 0x200 | (tk as u32), defID: 0)
        }
        AstToHir.lowerExpr(src, tokens, ast, astExtra, node: valAst, &hirNodes, &hirExtra, &ctx, &typeTable, &defs)
    }
    private static fun lowerCallOrClosure(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ astExtra: Span<u32>, node: u32, hirNodes: inout Span<u32>, hirExtra: inout Span<u32>, ctx: inout Span<u32>, typeTable: inout Span<u64>, defs: inout Span<u32>) -> u32
    spec { effects no_alloc; requires ctx.count >= 7 && hirNodes.count <= 4_000_000 && typeTable.count <= 1_000_000 && defs.count <= 2_000_000 } {
        let tok: u32 = AstArena.nodeToken(ast, node)
        let sOff: u32 = AstToHir.tokSpanOff(tokens, tokIdx: tok)
        let sLen: u32 = AstToHir.tokSpanLen(tokens, tokIdx: tok)
        if AstArena.nodeKind(ast, node) == AstKind.closureExpression {
            ctx[3] +%= 1
            let isShort: u32 = (AstArena.nodeAux(ast, node) & 0x100) != 0 ? 0x100 : 0
            let bodyH: u32 = AstArena.nodeB(ast, node) != 0 ? AstToHir.lowerExpr(src, tokens, ast, astExtra, node: AstArena.nodeB(ast, node), &hirNodes, &hirExtra, &ctx, &typeTable, &defs) : 0
            return HirArena.alloc(&hirNodes, &ctx, kind: HirKind.closureExpr, flags: isShort, typeID: HirTypePool.tyU64, spanOff: sOff, spanLen: sLen, lhs: 0, rhs: bodyH, aux: isShort, defID: 0)
        }
        let calAst: u32 = AstArena.nodeA(ast, node)
        let calH: u32 = calAst != 0 ? AstToHir.lowerExpr(src, tokens, ast, astExtra, node: calAst, &hirNodes, &hirExtra, &ctx, &typeTable, &defs) : 0
        let argOff = AstArena.nodeB(ast, node) as usize
        let argCnt = (AstArena.nodeAux(ast, node) & 0xFF) as usize
        var hArgs = Span<u32>(stack: 32)
        var hn: usize = 0
        for i in 0..argCnt {
            if argOff +% i >= astExtra.count || hn >= 32 { break }
            hArgs[hn] = AstToHir.lowerCallArg(src, tokens, ast, astExtra, argNode: astExtra[argOff +% i], &hirNodes, &hirExtra, &ctx, &typeTable, &defs)
            hn +%= 1
        }
        let eOff: u32 = HirArena.commitExtra(&hirExtra, &ctx, hArgs, count: hn)
        let retTy: u32 = calH != 0 && HirArena.typeID(hirNodes, calH) != 0 ? HirArena.typeID(hirNodes, calH) : HirTypePool.tyU64
        HirArena.alloc(&hirNodes, &ctx, kind: HirKind.callExpr, flags: hn as u32, typeID: retTy, spanOff: sOff, spanLen: sLen, lhs: calH, rhs: eOff, aux: hn as u32, defID: 0)
    }
    private static fun lowerTernaryOrSuffix(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ astExtra: Span<u32>, node: u32, lh: u32, hirNodes: inout Span<u32>, hirExtra: inout Span<u32>, ctx: inout Span<u32>, typeTable: inout Span<u64>, defs: inout Span<u32>) -> u32
    spec { effects no_alloc; requires ctx.count >= 7 && hirNodes.count <= 4_000_000 && typeTable.count <= 1_000_000 && defs.count <= 2_000_000 } {
        let k: u32 = AstArena.nodeKind(ast, node)
        let tok: u32 = AstArena.nodeToken(ast, node)
        let sOff: u32 = AstToHir.tokSpanOff(tokens, tokIdx: tok)
        let sLen: u32 = AstToHir.tokSpanLen(tokens, tokIdx: tok)
        if k == AstKind.ternary {
            let pair = AstArena.nodeB(ast, node) as usize
            let thH: u32 = AstToHir.lowerExpr(src, tokens, ast, astExtra, node: pair < astExtra.count ? astExtra[pair] : 0, &hirNodes, &hirExtra, &ctx, &typeTable, &defs)
            let elH: u32 = AstToHir.lowerExpr(src, tokens, ast, astExtra, node: pair +% 1 < astExtra.count ? astExtra[pair +% 1] : 0, &hirNodes, &hirExtra, &ctx, &typeTable, &defs)
            if AstArena.nodeAux(ast, node) == 1 {
                ctx[3] +%= 1
                let oTy: u32 = AstToHir.internOpt(&typeTable, &ctx, innerTy: HirArena.typeID(hirNodes, thH))
                return HirArena.alloc(&hirNodes, &ctx, kind: HirKind.optMatch, flags: 0, typeID: oTy, spanOff: sOff, spanLen: sLen, lhs: lh, rhs: thH, aux: HirKind.optChain, defID: 0)
            }
            let pOff: u32 = ctx[1]
            let _p1: bool = HirArena.pushExtra(&hirExtra, &ctx, thH)
            let _p2: bool = HirArena.pushExtra(&hirExtra, &ctx, elH)
            return HirArena.alloc(&hirNodes, &ctx, kind: HirKind.ifBranch, flags: 1, typeID: HirArena.typeID(hirNodes, thH), spanOff: sOff, spanLen: sLen, lhs: lh, rhs: pOff, aux: 1, defID: 0)
        }
        if k == AstKind.castExpression {
            let tTy: u32 = AstToHir.resolveTypeNode(src, tokens, ast, typeNode: AstArena.nodeB(ast, node), &typeTable, &ctx, defs)
            return HirArena.alloc(&hirNodes, &ctx, kind: HirKind.castExpr, flags: 0, typeID: tTy, spanOff: sOff, spanLen: sLen, lhs: lh, rhs: 0, aux: 0, defID: 0)
        }
        if k == AstKind.index {
            let idxH: u32 = AstToHir.lowerExpr(src, tokens, ast, astExtra, node: AstArena.nodeB(ast, node), &hirNodes, &hirExtra, &ctx, &typeTable, &defs)
            let elemTy: u32 = HirTypePool.unwrapInnerType(typeTable, ctx[4], HirArena.typeID(hirNodes, lh))
            return HirArena.alloc(&hirNodes, &ctx, kind: HirKind.indexExpr, flags: 0, typeID: elemTy != 0 ? elemTy : HirTypePool.tyU64, spanOff: sOff, spanLen: sLen, lhs: lh, rhs: idxH, aux: 0, defID: 0)
        }
        HirArena.alloc(&hirNodes, &ctx, kind: HirKind.memberExpr, flags: 0, typeID: HirTypePool.tyU64, spanOff: sOff, spanLen: sLen, lhs: lh, rhs: 0, aux: AstToHir.tokHash(src, tokens, tokIdx: tok), defID: 0)
    }
    private static fun lowerOpOrChainExpr(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ astExtra: Span<u32>, node: u32, hirNodes: inout Span<u32>, hirExtra: inout Span<u32>, ctx: inout Span<u32>, typeTable: inout Span<u64>, defs: inout Span<u32>) -> u32
    spec { effects no_alloc; requires ctx.count >= 7 && hirNodes.count <= 4_000_000 && typeTable.count <= 1_000_000 && defs.count <= 2_000_000 } {
        let k: u32 = AstArena.nodeKind(ast, node)
        let aux: u32 = AstArena.nodeAux(ast, node)
        let tok: u32 = AstArena.nodeToken(ast, node)
        let sOff: u32 = AstToHir.tokSpanOff(tokens, tokIdx: tok)
        let sLen: u32 = AstToHir.tokSpanLen(tokens, tokIdx: tok)
        let lh: u32 = AstToHir.lowerExpr(src, tokens, ast, astExtra, node: AstArena.nodeA(ast, node), &hirNodes, &hirExtra, &ctx, &typeTable, &defs)
        if k == AstKind.unary || k == AstKind.tryExpression {
            if k == AstKind.unary && aux == 98 {
                ctx[3] +%= 1
                let oTy: u32 = AstToHir.internOpt(&typeTable, &ctx, innerTy: HirArena.typeID(hirNodes, lh))
                return HirArena.alloc(&hirNodes, &ctx, kind: HirKind.optMatch, flags: 0, typeID: oTy, spanOff: sOff, spanLen: sLen, lhs: lh, rhs: 0, aux: HirKind.optTry, defID: 0)
            }
            let uTy: u32 = aux == 71 ? HirTypePool.tyBool : HirArena.typeID(hirNodes, lh)
            return HirArena.alloc(&hirNodes, &ctx, kind: HirKind.unaryOp, flags: 0, typeID: uTy != 0 ? uTy : HirTypePool.tyU64, spanOff: sOff, spanLen: sLen, lhs: lh, rhs: 0, aux: aux, defID: 0)
        }
        if k == AstKind.binary {
            let rh: u32 = AstToHir.lowerExpr(src, tokens, ast, astExtra, node: AstArena.nodeB(ast, node), &hirNodes, &hirExtra, &ctx, &typeTable, &defs)
            if aux == 78 {
                ctx[3] +%= 1
                let inner: u32 = HirTypePool.unwrapInnerType(typeTable, ctx[4], HirArena.typeID(hirNodes, lh))
                let cTy: u32 = inner != 0 ? inner : HirArena.typeID(hirNodes, rh)
                return HirArena.alloc(&hirNodes, &ctx, kind: HirKind.optMatch, flags: 0, typeID: cTy != 0 ? cTy : HirTypePool.tyU64, spanOff: sOff, spanLen: sLen, lhs: lh, rhs: rh, aux: HirKind.optCoalesce, defID: 0)
            }
            let bTy: u32 = AstToHir.inferBinaryType(opTokKind: aux, lhsTy: HirArena.typeID(hirNodes, lh), rhsTy: HirArena.typeID(hirNodes, rh))
            return HirArena.alloc(&hirNodes, &ctx, kind: HirKind.binaryOp, flags: 0, typeID: bTy, spanOff: sOff, spanLen: sLen, lhs: lh, rhs: rh, aux: aux, defID: 0)
        }
        AstToHir.lowerTernaryOrSuffix(src, tokens, ast, astExtra, node: node, lh: lh, &hirNodes, &hirExtra, &ctx, &typeTable, &defs)
    }
    /// Lowers any AST expression into a typed `HirId` with lossless `(spanOff, spanLen)`.
    pub static fun lowerExpr(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ astExtra: Span<u32>, node: u32, hirNodes: inout Span<u32>, hirExtra: inout Span<u32>, ctx: inout Span<u32>, typeTable: inout Span<u64>, defs: inout Span<u32>) -> u32
    spec { effects no_alloc; requires ctx.count >= 7 && hirNodes.count <= 4_000_000 && typeTable.count <= 1_000_000 && defs.count <= 2_000_000 } {
        if node == 0 || ctx[6] > 32 {
            return HirArena.alloc(&hirNodes, &ctx, kind: HirKind.intLit, flags: 0, typeID: HirTypePool.tyU64, spanOff: 0, spanLen: 0, lhs: 0, rhs: 0, aux: 0, defID: 0)
        }
        ctx[6] +%= 1
        let k: u32 = AstArena.nodeKind(ast, node)
        var out: u32 = 0
        if k == AstKind.intLiteral || k == AstKind.boolLiteral || k == AstKind.stringLiteral || k == AstKind.charLiteral || k == AstKind.ident {
            out = AstToHir.lowerLiteralOrIdent(src, tokens, ast, node: node, &hirNodes, &ctx, defs)
        } else if k == AstKind.call || k == AstKind.closureExpression {
            out = AstToHir.lowerCallOrClosure(src, tokens, ast, astExtra, node: node, &hirNodes, &hirExtra, &ctx, &typeTable, &defs)
        } else {
            out = AstToHir.lowerOpOrChainExpr(src, tokens, ast, astExtra, node: node, &hirNodes, &hirExtra, &ctx, &typeTable, &defs)
        }
        ctx[6] -%= 1
        out
    }
    private static fun lowerCaseArm(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ astExtra: Span<u32>, armAst: u32, hirNodes: inout Span<u32>, hirExtra: inout Span<u32>, ctx: inout Span<u32>, typeTable: inout Span<u64>, defs: inout Span<u32>) -> u32
    spec { effects no_alloc; requires ctx.count >= 7 && hirNodes.count <= 4_000_000 && typeTable.count <= 1_000_000 && defs.count <= 2_000_000 } {
        let aTok: u32 = AstArena.nodeToken(ast, armAst)
        let pOff = AstArena.nodeA(ast, armAst) as usize
        let pCnt: u32 = AstArena.nodeAux(ast, armAst) & 0xFF
        var patH: u32 = 0
        if pCnt > 0 && pOff < astExtra.count {
            let pAst: u32 = astExtra[pOff]
            if AstArena.nodeKind(ast, pAst) == AstKind.sliceExpression {
                ctx[3] +%= 1
                let rOff = AstArena.nodeB(ast, pAst) as usize
                let loH: u32 = rOff < astExtra.count ? AstToHir.lowerExpr(src, tokens, ast, astExtra, node: astExtra[rOff], &hirNodes, &hirExtra, &ctx, &typeTable, &defs) : 0
                let hiH: u32 = rOff +% 1 < astExtra.count ? AstToHir.lowerExpr(src, tokens, ast, astExtra, node: astExtra[rOff +% 1], &hirNodes, &hirExtra, &ctx, &typeTable, &defs) : 0
                let pTok: u32 = AstArena.nodeToken(ast, pAst)
                patH = HirArena.alloc(&hirNodes, &ctx, kind: HirKind.rangePat, flags: 0, typeID: HirTypePool.tyBool, spanOff: AstToHir.tokSpanOff(tokens, tokIdx: pTok), spanLen: AstToHir.tokSpanLen(tokens, tokIdx: pTok), lhs: loH, rhs: hiH, aux: AstArena.nodeAux(ast, pAst), defID: 0)
            } else {
                patH = AstToHir.lowerExpr(src, tokens, ast, astExtra, node: pAst, &hirNodes, &hirExtra, &ctx, &typeTable, &defs)
            }
        }
        let bodyH: u32 = AstToHir.lowerBlock(src, tokens, ast, astExtra, blkNode: AstArena.nodeB(ast, armAst), &hirNodes, &hirExtra, &ctx, &typeTable, &defs)
        HirArena.alloc(&hirNodes, &ctx, kind: HirKind.caseArm, flags: 0, typeID: HirTypePool.tyVoid, spanOff: AstToHir.tokSpanOff(tokens, tokIdx: aTok), spanLen: AstToHir.tokSpanLen(tokens, tokIdx: aTok), lhs: patH, rhs: bodyH, aux: pCnt, defID: 0)
    }
    private static fun lowerSwitchOrCatch(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ astExtra: Span<u32>, sid: u32, hirNodes: inout Span<u32>, hirExtra: inout Span<u32>, ctx: inout Span<u32>, typeTable: inout Span<u64>, defs: inout Span<u32>) -> u32
    spec { effects no_alloc; requires ctx.count >= 7 && hirNodes.count <= 4_000_000 && typeTable.count <= 1_000_000 && defs.count <= 2_000_000 } {
        let tok: u32 = AstArena.nodeToken(ast, sid)
        let sOff: u32 = AstToHir.tokSpanOff(tokens, tokIdx: tok)
        let sLen: u32 = AstToHir.tokSpanLen(tokens, tokIdx: tok)
        if AstArena.nodeKind(ast, sid) == AstKind.doCatchStatement {
            let tryH: u32 = AstToHir.lowerBlock(src, tokens, ast, astExtra, blkNode: AstArena.nodeA(ast, sid), &hirNodes, &hirExtra, &ctx, &typeTable, &defs)
            let catchH: u32 = AstToHir.lowerBlock(src, tokens, ast, astExtra, blkNode: AstArena.nodeB(ast, sid), &hirNodes, &hirExtra, &ctx, &typeTable, &defs)
            let isTyped: u32 = AstArena.nodeAux(ast, sid)
            if isTyped != 0 { ctx[3] +%= 1 }
            return HirArena.alloc(&hirNodes, &ctx, kind: HirKind.doCatch, flags: isTyped, typeID: HirTypePool.tyVoid, spanOff: sOff, spanLen: sLen, lhs: tryH, rhs: catchH, aux: isTyped, defID: 0)
        }
        let scrutH: u32 = AstToHir.lowerExpr(src, tokens, ast, astExtra, node: AstArena.nodeA(ast, sid), &hirNodes, &hirExtra, &ctx, &typeTable, &defs)
        let armOff = AstArena.nodeB(ast, sid) as usize
        let armCnt = (AstArena.nodeAux(ast, sid) & 0xFF) as usize
        var hArms = Span<u32>(stack: 32)
        var an: usize = 0
        for i in 0..armCnt {
            if armOff +% i >= astExtra.count || an >= 32 { break }
            hArms[an] = AstToHir.lowerCaseArm(src, tokens, ast, astExtra, armAst: astExtra[armOff +% i], &hirNodes, &hirExtra, &ctx, &typeTable, &defs)
            an +%= 1
        }
        let outOff: u32 = HirArena.commitExtra(&hirExtra, &ctx, hArms, count: an)
        HirArena.alloc(&hirNodes, &ctx, kind: HirKind.switchStmt, flags: an as u32, typeID: HirTypePool.tyVoid, spanOff: sOff, spanLen: sLen, lhs: scrutH, rhs: outOff, aux: an as u32, defID: 0)
    }
    private static fun isEnumeratedCall(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, iterAst: u32) -> bool
    spec { effects no_alloc, no_recursion } {
        if AstArena.nodeKind(ast, iterAst) != AstKind.call { return false }
        let cal: u32 = AstArena.nodeA(ast, iterAst)
        if AstArena.nodeKind(ast, cal) != AstKind.member { return false }
        let mTok = AstArena.nodeToken(ast, cal) as usize
        mTok < tokens.count && AstArena.tokenMatches(src, tokens[mTok], b"enumerated")
    }
    private static fun lowerIfStmt(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ astExtra: Span<u32>, sid: u32, hirNodes: inout Span<u32>, hirExtra: inout Span<u32>, ctx: inout Span<u32>, typeTable: inout Span<u64>, defs: inout Span<u32>) -> u32
    spec { effects no_alloc; requires ctx.count >= 7 && hirNodes.count <= 4_000_000 && typeTable.count <= 1_000_000 && defs.count <= 2_000_000 } {
        let aux: u32 = AstArena.nodeAux(ast, sid)
        let tok: u32 = AstArena.nodeToken(ast, sid)
        let sOff: u32 = AstToHir.tokSpanOff(tokens, tokIdx: tok)
        let sLen: u32 = AstToHir.tokSpanLen(tokens, tokIdx: tok)
        let condRaw: u32 = AstToHir.lowerExpr(src, tokens, ast, astExtra, node: AstArena.nodeA(ast, sid), &hirNodes, &hirExtra, &ctx, &typeTable, &defs)
        var condH: u32 = condRaw
        var bindDef: u32 = 0
        if aux == 1 || aux == 2 {
            ctx[3] +%= 1
            let innerTy: u32 = HirTypePool.unwrapInnerType(typeTable, ctx[4], HirArena.typeID(hirNodes, condRaw))
            bindDef = AstToHir.addCtxDef(&defs, &ctx, kind: HirDefTable.defLocal, flags: 0, nameHash: AstToHir.tokHash(src, tokens, tokIdx: tok), typeID: innerTy != 0 ? innerTy : HirTypePool.tyU64, spanOff: sOff)
            condH = HirArena.alloc(&hirNodes, &ctx, kind: HirKind.optMatch, flags: 0, typeID: HirTypePool.tyBool, spanOff: sOff, spanLen: sLen, lhs: condRaw, rhs: 0, aux: aux == 1 ? HirKind.optIfLet : HirKind.optGuardLet, defID: bindDef)
        }
        let pair = AstArena.nodeB(ast, sid) as usize
        let thH: u32 = pair < astExtra.count && astExtra[pair] != 0 ? AstToHir.lowerBlock(src, tokens, ast, astExtra, blkNode: astExtra[pair], &hirNodes, &hirExtra, &ctx, &typeTable, &defs) : 0
        let elH: u32 = pair +% 1 < astExtra.count && astExtra[pair +% 1] != 0 ? AstToHir.lowerBlock(src, tokens, ast, astExtra, blkNode: astExtra[pair +% 1], &hirNodes, &hirExtra, &ctx, &typeTable, &defs) : 0
        let pOff: u32 = ctx[1]
        let _e1: bool = HirArena.pushExtra(&hirExtra, &ctx, thH)
        let _e2: bool = HirArena.pushExtra(&hirExtra, &ctx, elH)
        HirArena.alloc(&hirNodes, &ctx, kind: HirKind.ifBranch, flags: aux, typeID: HirTypePool.tyVoid, spanOff: sOff, spanLen: sLen, lhs: condH, rhs: pOff, aux: aux, defID: bindDef)
    }
    private static fun lowerLoopStmt(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ astExtra: Span<u32>, sid: u32, hirNodes: inout Span<u32>, hirExtra: inout Span<u32>, ctx: inout Span<u32>, typeTable: inout Span<u64>, defs: inout Span<u32>) -> u32
    spec { effects no_alloc; requires ctx.count >= 7 && hirNodes.count <= 4_000_000 && typeTable.count <= 1_000_000 && defs.count <= 2_000_000 } {
        let k: u32 = AstArena.nodeKind(ast, sid)
        let tok: u32 = AstArena.nodeToken(ast, sid)
        let sOff: u32 = AstToHir.tokSpanOff(tokens, tokIdx: tok)
        let sLen: u32 = AstToHir.tokSpanLen(tokens, tokIdx: tok)
        var mode: u32 = HirKind.loopCond
        var hdrH: u32 = 0
        var loopDef: u32 = 0
        if k == AstKind.forRange {
            let isIncl: u32 = AstArena.nodeAux(ast, sid) & 1
            mode = isIncl != 0 ? HirKind.loopRangeIncl : HirKind.loopRangeExcl
            let rOff = AstArena.nodeA(ast, sid) as usize
            let loH: u32 = rOff < astExtra.count ? AstToHir.lowerExpr(src, tokens, ast, astExtra, node: astExtra[rOff], &hirNodes, &hirExtra, &ctx, &typeTable, &defs) : 0
            let hiH: u32 = rOff +% 1 < astExtra.count ? AstToHir.lowerExpr(src, tokens, ast, astExtra, node: astExtra[rOff +% 1], &hirNodes, &hirExtra, &ctx, &typeTable, &defs) : 0
            let loTy: u32 = loH != 0 && HirArena.typeID(hirNodes, loH) != 0 ? HirArena.typeID(hirNodes, loH) : HirTypePool.tyU64
            hdrH = HirArena.alloc(&hirNodes, &ctx, kind: HirKind.rangePat, flags: isIncl, typeID: HirTypePool.tyBool, spanOff: sOff, spanLen: sLen, lhs: loH, rhs: hiH, aux: isIncl, defID: 0)
            loopDef = AstToHir.addCtxDef(&defs, &ctx, kind: HirDefTable.defLocal, flags: 0, nameHash: AstToHir.tokHash(src, tokens, tokIdx: tok), typeID: loTy, spanOff: sOff)
        } else if k == AstKind.forIn {
            let iterAst: u32 = AstArena.nodeA(ast, sid)
            mode = AstToHir.isEnumeratedCall(src, tokens, ast, iterAst: iterAst) ? HirKind.loopEnumerated : HirKind.loopForIn
            if mode == HirKind.loopEnumerated { ctx[3] +%= 1 }
            hdrH = AstToHir.lowerExpr(src, tokens, ast, astExtra, node: iterAst, &hirNodes, &hirExtra, &ctx, &typeTable, &defs)
            let iterInner: u32 = HirTypePool.unwrapInnerType(typeTable, ctx[4], HirArena.typeID(hirNodes, hdrH))
            loopDef = AstToHir.addCtxDef(&defs, &ctx, kind: HirDefTable.defLocal, flags: 0, nameHash: AstToHir.tokHash(src, tokens, tokIdx: tok), typeID: iterInner != 0 ? iterInner : HirTypePool.tyU64, spanOff: sOff)
        } else {
            hdrH = AstToHir.lowerExpr(src, tokens, ast, astExtra, node: AstArena.nodeA(ast, sid), &hirNodes, &hirExtra, &ctx, &typeTable, &defs)
            loopDef = AstToHir.addCtxDef(&defs, &ctx, kind: HirDefTable.defLabel, flags: mode, nameHash: AstToHir.tokHash(src, tokens, tokIdx: tok), typeID: HirTypePool.tyVoid, spanOff: sOff)
        }
        let bodyH: u32 = AstToHir.lowerBlock(src, tokens, ast, astExtra, blkNode: AstArena.nodeB(ast, sid), &hirNodes, &hirExtra, &ctx, &typeTable, &defs)
        HirArena.alloc(&hirNodes, &ctx, kind: HirKind.loopStmt, flags: mode, typeID: HirTypePool.tyVoid, spanOff: sOff, spanLen: sLen, lhs: hdrH, rhs: bodyH, aux: mode, defID: loopDef)
    }
    private static fun lowerBindOrAssign(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ astExtra: Span<u32>, sid: u32, hirNodes: inout Span<u32>, hirExtra: inout Span<u32>, ctx: inout Span<u32>, typeTable: inout Span<u64>, defs: inout Span<u32>) -> u32
    spec { effects no_alloc; requires ctx.count >= 7 && hirNodes.count <= 4_000_000 && typeTable.count <= 1_000_000 && defs.count <= 2_000_000 } {
        let k: u32 = AstArena.nodeKind(ast, sid)
        let tok: u32 = AstArena.nodeToken(ast, sid)
        let sOff: u32 = AstToHir.tokSpanOff(tokens, tokIdx: tok)
        let sLen: u32 = AstToHir.tokSpanLen(tokens, tokIdx: tok)
        if k == AstKind.assignStatement {
            let lh: u32 = AstToHir.lowerExpr(src, tokens, ast, astExtra, node: AstArena.nodeA(ast, sid), &hirNodes, &hirExtra, &ctx, &typeTable, &defs)
            let rh: u32 = AstToHir.lowerExpr(src, tokens, ast, astExtra, node: AstArena.nodeB(ast, sid), &hirNodes, &hirExtra, &ctx, &typeTable, &defs)
            return HirArena.alloc(&hirNodes, &ctx, kind: HirKind.assign, flags: 0, typeID: HirTypePool.tyVoid, spanOff: sOff, spanLen: sLen, lhs: lh, rhs: rh, aux: AstArena.nodeAux(ast, sid), defID: 0)
        }
        let annTy: u32 = AstArena.nodeA(ast, sid) != 0 ? AstToHir.resolveTypeNode(src, tokens, ast, typeNode: AstArena.nodeA(ast, sid), &typeTable, &ctx, defs) : 0
        let initH: u32 = AstToHir.lowerExpr(src, tokens, ast, astExtra, node: AstArena.nodeB(ast, sid), &hirNodes, &hirExtra, &ctx, &typeTable, &defs)
        let ty: u32 = annTy != 0 ? annTy : HirArena.typeID(hirNodes, initH)
        let isVar: bool = k == AstKind.variableStatement
        let did: u32 = AstToHir.addCtxDef(&defs, &ctx, kind: HirDefTable.defLocal, flags: isVar ? 1 : 0, nameHash: AstToHir.tokHash(src, tokens, tokIdx: tok), typeID: ty, spanOff: sOff)
        HirArena.alloc(&hirNodes, &ctx, kind: isVar ? HirKind.varBinding : HirKind.letBinding, flags: 0, typeID: ty, spanOff: sOff, spanLen: sLen, lhs: 0, rhs: initH, aux: 0, defID: did)
    }
    private static fun lowerJumpOrExprStmt(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ astExtra: Span<u32>, sid: u32, hirNodes: inout Span<u32>, hirExtra: inout Span<u32>, ctx: inout Span<u32>, typeTable: inout Span<u64>, defs: inout Span<u32>) -> u32
    spec { effects no_alloc; requires ctx.count >= 7 && hirNodes.count <= 4_000_000 && typeTable.count <= 1_000_000 && defs.count <= 2_000_000 } {
        let k: u32 = AstArena.nodeKind(ast, sid)
        let tok: u32 = AstArena.nodeToken(ast, sid)
        let sOff: u32 = AstToHir.tokSpanOff(tokens, tokIdx: tok)
        let sLen: u32 = AstToHir.tokSpanLen(tokens, tokIdx: tok)
        if k == AstKind.returnStatement || k == AstKind.throwStatement {
            let vH: u32 = AstArena.nodeA(ast, sid) != 0 ? AstToHir.lowerExpr(src, tokens, ast, astExtra, node: AstArena.nodeA(ast, sid), &hirNodes, &hirExtra, &ctx, &typeTable, &defs) : 0
            return HirArena.alloc(&hirNodes, &ctx, kind: k == AstKind.throwStatement ? HirKind.throwStmt : HirKind.returnStmt, flags: 0, typeID: HirTypePool.tyNever, spanOff: sOff, spanLen: sLen, lhs: vH, rhs: 0, aux: 0, defID: 0)
        }
        if k == AstKind.breakStatement || k == AstKind.continueStatement {
            let lblH: u32 = AstArena.nodeA(ast, sid) != 0 ? AstToHir.tokHash(src, tokens, tokIdx: AstArena.nodeA(ast, sid)) : 0
            let lDef: u32 = lblH != 0 ? HirDefTable.lookupName(defs, defCount: ctx[5], nameHash: lblH) : 0
            return HirArena.alloc(&hirNodes, &ctx, kind: k == AstKind.breakStatement ? HirKind.breakStmt : HirKind.continueStmt, flags: 0, typeID: HirTypePool.tyNever, spanOff: sOff, spanLen: sLen, lhs: 0, rhs: 0, aux: lblH, defID: lDef)
        }
        if k == AstKind.expressionStatement { return AstToHir.lowerExpr(src, tokens, ast, astExtra, node: AstArena.nodeA(ast, sid), &hirNodes, &hirExtra, &ctx, &typeTable, &defs) }
        HirArena.alloc(&hirNodes, &ctx, kind: HirKind.intLit, flags: 0, typeID: HirTypePool.tyU64, spanOff: sOff, spanLen: sLen, lhs: 0, rhs: 0, aux: 0, defID: 0)
    }
    private static fun lowerStmt(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ astExtra: Span<u32>, sid: u32, hirNodes: inout Span<u32>, hirExtra: inout Span<u32>, ctx: inout Span<u32>, typeTable: inout Span<u64>, defs: inout Span<u32>) -> u32
    spec { effects no_alloc; requires ctx.count >= 7 && hirNodes.count <= 4_000_000 && typeTable.count <= 1_000_000 && defs.count <= 2_000_000 } {
        let k: u32 = AstArena.nodeKind(ast, sid)
        if k == AstKind.letStatement || k == AstKind.variableStatement || k == AstKind.assignStatement {
            return AstToHir.lowerBindOrAssign(src, tokens, ast, astExtra, sid: sid, &hirNodes, &hirExtra, &ctx, &typeTable, &defs)
        }
        if k == AstKind.ifStatement { return AstToHir.lowerIfStmt(src, tokens, ast, astExtra, sid: sid, &hirNodes, &hirExtra, &ctx, &typeTable, &defs) }
        if k == AstKind.forRange || k == AstKind.forIn || k == AstKind.forCondition { return AstToHir.lowerLoopStmt(src, tokens, ast, astExtra, sid: sid, &hirNodes, &hirExtra, &ctx, &typeTable, &defs) }
        if k == AstKind.switchStatement || k == AstKind.doCatchStatement { return AstToHir.lowerSwitchOrCatch(src, tokens, ast, astExtra, sid: sid, &hirNodes, &hirExtra, &ctx, &typeTable, &defs) }
        AstToHir.lowerJumpOrExprStmt(src, tokens, ast, astExtra, sid: sid, &hirNodes, &hirExtra, &ctx, &typeTable, &defs)
    }
    /// Lowers an `AstKind.block` statement sequence into a `HirKind.block` node.
    pub static fun lowerBlock(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ astExtra: Span<u32>, blkNode: u32, hirNodes: inout Span<u32>, hirExtra: inout Span<u32>, ctx: inout Span<u32>, typeTable: inout Span<u64>, defs: inout Span<u32>) -> u32
    spec { effects no_alloc; requires ctx.count >= 7 && hirNodes.count <= 4_000_000 && typeTable.count <= 1_000_000 && defs.count <= 2_000_000 } {
        if blkNode == 0 || ctx[6] > 32 { return HirArena.alloc(&hirNodes, &ctx, kind: HirKind.block, flags: 0, typeID: HirTypePool.tyVoid, spanOff: 0, spanLen: 0, lhs: 0, rhs: 0, aux: 0, defID: 0) }
        ctx[6] +%= 1
        let tok: u32 = AstArena.nodeToken(ast, blkNode)
        let off = AstArena.nodeA(ast, blkNode) as usize
        let cnt = AstArena.nodeB(ast, blkNode) as usize
        var stmts = Span<u32>(stack: 128)
        var sn: usize = 0
        for i in 0..cnt {
            if off +% i >= astExtra.count || sn >= 128 { break }
            stmts[sn] = AstToHir.lowerStmt(src, tokens, ast, astExtra, sid: astExtra[off +% i], &hirNodes, &hirExtra, &ctx, &typeTable, &defs)
            sn +%= 1
        }
        ctx[6] -%= 1
        let hOff: u32 = HirArena.commitExtra(&hirExtra, &ctx, stmts, count: sn)
        HirArena.alloc(&hirNodes, &ctx, kind: HirKind.block, flags: 0, typeID: HirTypePool.tyVoid, spanOff: AstToHir.tokSpanOff(tokens, tokIdx: tok), spanLen: AstToHir.tokSpanLen(tokens, tokIdx: tok), lhs: hOff, rhs: sn as u32, aux: 0, defID: 0)
    }
    private static fun lowerFnDecl(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ astExtra: Span<u32>, decl: u32, hirNodes: inout Span<u32>, hirExtra: inout Span<u32>, ctx: inout Span<u32>, typeTable: inout Span<u64>, defs: inout Span<u32>) -> u32
    spec { effects no_alloc; requires ctx.count >= 7 && hirNodes.count <= 4_000_000 && typeTable.count <= 1_000_000 && defs.count <= 2_000_000 } {
        let tok: u32 = AstArena.nodeToken(ast, decl)
        let sOff: u32 = AstToHir.tokSpanOff(tokens, tokIdx: tok)
        let metaOff = AstArena.nodeA(ast, decl) as usize
        let pOff: usize = metaOff < astExtra.count ? (astExtra[metaOff] as usize) : 0
        let pCnt: usize = metaOff +% 1 < astExtra.count ? (astExtra[metaOff +% 1] as usize) : 0
        let retAst: u32 = metaOff +% 2 < astExtra.count ? astExtra[metaOff +% 2] : 0
        let retTy: u32 = retAst != 0 ? AstToHir.resolveTypeNode(src, tokens, ast, typeNode: retAst, &typeTable, &ctx, defs) : HirTypePool.tyVoid
        let fnDef: u32 = AstToHir.addCtxDef(&defs, &ctx, kind: HirDefTable.defFn, flags: AstArena.nodeAux(ast, decl), nameHash: AstToHir.tokHash(src, tokens, tokIdx: tok), typeID: retTy, spanOff: sOff)
        for i in 0..pCnt {
            if pOff +% i >= astExtra.count { break }
            let pn: u32 = astExtra[pOff +% i]
            let pTok: u32 = AstArena.nodeToken(ast, pn)
            let pTy: u32 = AstToHir.resolveTypeNode(src, tokens, ast, typeNode: AstArena.nodeA(ast, pn), &typeTable, &ctx, defs)
            let _pd: u32 = AstToHir.addCtxDef(&defs, &ctx, kind: HirDefTable.defParam, flags: 0, nameHash: AstToHir.tokHash(src, tokens, tokIdx: pTok), typeID: pTy, spanOff: AstToHir.tokSpanOff(tokens, tokIdx: pTok))
        }
        let bodyH: u32 = AstToHir.lowerBlock(src, tokens, ast, astExtra, blkNode: AstArena.nodeB(ast, decl), &hirNodes, &hirExtra, &ctx, &typeTable, &defs)
        HirArena.alloc(&hirNodes, &ctx, kind: HirKind.fnDecl, flags: AstArena.nodeAux(ast, decl), typeID: retTy, spanOff: sOff, spanLen: AstToHir.tokSpanLen(tokens, tokIdx: tok), lhs: pCnt as u32, rhs: bodyH, aux: tok, defID: fnDef)
    }
    private static fun lowerTypeDecl(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, decl: u32, hirNodes: inout Span<u32>, ctx: inout Span<u32>, typeTable: inout Span<u64>, defs: inout Span<u32>) -> u32
    spec { effects no_alloc; requires ctx.count >= 7 && hirNodes.count <= 4_000_000 && typeTable.count <= 1_000_000 && defs.count <= 2_000_000 } {
        let k: u32 = AstArena.nodeKind(ast, decl)
        let tok: u32 = AstArena.nodeToken(ast, decl)
        let sOff: u32 = AstToHir.tokSpanOff(tokens, tokIdx: tok)
        let dKind: u32 = k == AstKind.structDeclaration ? HirDefTable.defStruct : (k == AstKind.enumDeclaration ? HirDefTable.defEnum : HirDefTable.defProtocol)
        let hKind: u32 = k == AstKind.structDeclaration ? HirKind.structDecl : (k == AstKind.enumDeclaration ? HirKind.enumDecl : HirKind.protocolDecl)
        let dID: u32 = AstToHir.addCtxDef(&defs, &ctx, kind: dKind, flags: 0, nameHash: AstToHir.tokHash(src, tokens, tokIdx: tok), typeID: 0, spanOff: sOff)
        var tc = Span<u32>(stack: 1)
        tc[0] = ctx[4]
        let ty: u32 = k == AstKind.structDeclaration ? HirTypePool.internStruct(&typeTable, &tc, defId: dID, isLocal: false, qualifiers: 0) : (k == AstKind.enumDeclaration ? HirTypePool.internEnum(&typeTable, &tc, defId: dID, qualifiers: 0) : HirTypePool.internProtocol(&typeTable, &tc, defId: dID, isSealed: false))
        ctx[4] = tc[0]
        HirArena.alloc(&hirNodes, &ctx, kind: hKind, flags: 0, typeID: ty, spanOff: sOff, spanLen: AstToHir.tokSpanLen(tokens, tokIdx: tok), lhs: 0, rhs: 0, aux: tok, defID: dID)
    }
    private static fun lowerDecl(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ astExtra: Span<u32>, decl: u32, hirNodes: inout Span<u32>, hirExtra: inout Span<u32>, ctx: inout Span<u32>, typeTable: inout Span<u64>, defs: inout Span<u32>) -> u32
    spec { effects no_alloc; requires ctx.count >= 7 && hirNodes.count <= 4_000_000 && typeTable.count <= 1_000_000 && defs.count <= 2_000_000 } {
        let k: u32 = AstArena.nodeKind(ast, decl)
        if k == AstKind.funDeclaration { return AstToHir.lowerFnDecl(src, tokens, ast, astExtra, decl: decl, &hirNodes, &hirExtra, &ctx, &typeTable, &defs) }
        if k == AstKind.structDeclaration || k == AstKind.enumDeclaration || k == AstKind.protocolDeclaration { return AstToHir.lowerTypeDecl(src, tokens, ast, decl: decl, &hirNodes, &ctx, &typeTable, &defs) }
        0
    }
    /// Lowers an entire parsed `AstKind.moduleNode` into a verified typed `HirArena` root `HirKind.moduleDecl`.
    pub static fun lowerModule(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ astExtra: Span<u32>, modNode: u32,
        hirNodes: inout Span<u32>, hirExtra: inout Span<u32>, hirState: inout Span<u32>,
        typeTable: inout Span<u64>, typeCount: inout Span<u32>, defs: inout Span<u32>, defCount: inout Span<u32>
    ) -> u32
    spec { effects no_alloc; requires hirState.count >= 4 && typeCount.count >= 1 && defCount.count >= 1 && hirNodes.count <= 4_000_000 && typeTable.count <= 1_000_000 && defs.count <= 2_000_000 } {
        var ctx = Span<u32>(stack: 7)
        HirArena.initState(&ctx)
        var tc = Span<u32>(stack: 1)
        var dc = Span<u32>(stack: 1)
        HirTypePool.initPool(&typeTable, &tc)
        HirDefTable.initDefs(&dc)
        ctx[4] = tc[0]
        ctx[5] = dc[0]
        ctx[6] = 0
        let dOff = AstArena.nodeA(ast, modNode) as usize
        let dCnt = AstArena.nodeB(ast, modNode) as usize
        var hDecls = Span<u32>(stack: 128)
        var dn: usize = 0
        for i in 0..dCnt {
            if dOff +% i >= astExtra.count || dn >= 128 { break }
            let dh: u32 = AstToHir.lowerDecl(src, tokens, ast, astExtra, decl: astExtra[dOff +% i], &hirNodes, &hirExtra, &ctx, &typeTable, &defs)
            if dh != 0 {
                hDecls[dn] = dh
                dn +%= 1
            }
        }
        let mTok: u32 = AstArena.nodeToken(ast, modNode)
        let mOff: u32 = HirArena.commitExtra(&hirExtra, &ctx, hDecls, count: dn)
        let root: u32 = HirArena.alloc(&hirNodes, &ctx, kind: HirKind.moduleDecl, flags: 0, typeID: HirTypePool.tyVoid, spanOff: AstToHir.tokSpanOff(tokens, tokIdx: mTok), spanLen: AstToHir.tokSpanLen(tokens, tokIdx: mTok), lhs: mOff, rhs: dn as u32, aux: mTok, defID: 0)
        for k in 0..4 { hirState[k] = ctx[k] }
        typeCount[0] = ctx[4]
        defCount[0] = ctx[5]
        root
    }
}
