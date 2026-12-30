/// `al` Stage-1 C11 statement & block emitter over the flat SoA `AstArena` (SH3/SH6).
proven mod compiler.emit.c11_stmt

use compiler.ast.arena
use compiler.emit.c11_buf
use compiler.emit.c11_expr
use compiler.emit.c11_expr_ops
use compiler.emit.c11_opt_wrap
use compiler.emit.c11_prop
use compiler.emit.c11_raii
use compiler.parser.cursor
use compiler.sema.symbols
use compiler.sema.symbols_ty

/// Statement & block C11 code generator over `AstArena`.
pub struct C11StmtEmit {
    private static fun emitIfLet(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ node: u32, tailReturn: bool, out: inout Span<u8>, cur: inout Span<u32>) {
        let pair = AstArena.nodeB(ast, node) as usize
        let thenBlock: u32 = pair < extra.count ? extra[pair] : 0
        let elseN: u32 = pair +% 1 < extra.count ? extra[pair +% 1] : 0
        let isGuard: bool = AstArena.nodeAux(ast, node) == 2
        let bindTok: u32 = AstArena.nodeToken(ast, node)
        let optExpr: u32 = AstArena.nodeA(ast, node)
        let isOpt: bool = C11OptWrap.isOptI64Node(src, tokens, ast, cur, node: optExpr)
        C11Buf.putIndent(&out, &cur)
        C11ExprOps.putBytes(b"int64_t ", &out, &cur)
        C11Buf.putToken(src, tokens, bindTok, &out, &cur)
        C11ExprOps.putBytes(isOpt ? b" = (" : b" = (int64_t)(", &out, &cur)
        C11ExprEmit.emitExpression(src, tokens, ast, extra, optExpr, &out, &cur)
        C11ExprOps.putBytes(isOpt ? b").val;\n" : b");\n", &out, &cur)
        C11Buf.putIndent(&out, &cur)
        C11ExprOps.putBytes(isGuard ? b"if (!(" : b"if ((", &out, &cur)
        C11ExprEmit.emitExpression(src, tokens, ast, extra, isOpt ? optExpr : 0, &out, &cur)
        C11OptWrap.emitIfLetTail(isOpt: isOpt, isGuard: isGuard, src, tokens, bindTok: bindTok, &out, &cur)
        C11StmtEmit.emitBlockBody(src, tokens, ast, extra, isGuard ? elseN : thenBlock, tailReturn: tailReturn, &out, &cur)
        C11Buf.putIndent(&out, &cur)
        if !isGuard && elseN != 0 {
            C11Buf.putW(&out, &cur, 0x65736C65207D, len: 6)
            C11Buf.putW(&out, &cur, 0x0A7B20, len: 3)
            C11StmtEmit.emitBlockBody(src, tokens, ast, extra, elseN, tailReturn: tailReturn, &out, &cur)
            C11Buf.putIndent(&out, &cur)
        }
        C11Buf.putW(&out, &cur, 0x0A7D, len: 2)
    }
    private static fun emitIf(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ node: u32, tailReturn: bool, out: inout Span<u8>, cur: inout Span<u32>) {
        if AstArena.nodeAux(ast, node) != 0 {
            C11StmtEmit.emitIfLet(src, tokens, ast, extra, node, tailReturn: tailReturn, &out, &cur)
            return
        }
        let pair = AstArena.nodeB(ast, node) as usize
        let thenBlock: u32 = pair < extra.count ? extra[pair] : 0
        let elseN: u32 = pair +% 1 < extra.count ? extra[pair +% 1] : 0
        C11Buf.putIndent(&out, &cur)
        C11Buf.putW(&out, &cur, 0x28206669, len: 4)
        C11ExprEmit.emitUnparen(src, tokens, ast, extra, AstArena.nodeA(ast, node), &out, &cur)
        C11Buf.putW(&out, &cur, 0x0A7B2029, len: 4)
        C11StmtEmit.emitBlockBody(src, tokens, ast, extra, thenBlock, tailReturn: tailReturn, &out, &cur)
        C11Buf.putIndent(&out, &cur)
        if elseN == 0 {
            C11Buf.putW(&out, &cur, 0x0A7D, len: 2)
            return
        }
        C11Buf.putW(&out, &cur, 0x65736C65207D, len: 6)
        if AstArena.nodeKind(ast, elseN) == AstKind.ifStatement {
            C11Buf.putB(&out, &cur, 10)
            C11StmtEmit.emitIf(src, tokens, ast, extra, elseN, tailReturn: tailReturn, &out, &cur)
            return
        }
        C11Buf.putW(&out, &cur, 0x0A7B20, len: 3)
        C11StmtEmit.emitBlockBody(src, tokens, ast, extra, elseN, tailReturn: tailReturn, &out, &cur)
        C11Buf.putIndent(&out, &cur)
        C11Buf.putW(&out, &cur, 0x0A7D, len: 2)
    }

    private static fun emitSwitch(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ node: u32, tailReturn: bool, out: inout Span<u8>, cur: inout Span<u32>
    ) {
        C11Buf.putIndent(&out, &cur)
        C11Buf.putW(&out, &cur, 0x28686374697773, len: 7) // "switch("
        C11ExprEmit.emitExpression(src, tokens, ast, extra, AstArena.nodeA(ast, node), &out, &cur)
        C11Buf.putW(&out, &cur, 0x0A7B2029, len: 4)
        let armOffset = AstArena.nodeB(ast, node) as usize
        let armN = AstArena.nodeAux(ast, node) as usize
        for i in 0..armN {
            if armOffset +% i >= extra.count { break }
            let arm: u32 = extra[armOffset +% i]
            let patternN = (AstArena.nodeAux(ast, arm) & 0xFF) as usize
            let patternOffset = AstArena.nodeA(ast, arm) as usize
            if patternN == 0 {
                C11Buf.putIndent(&out, &cur)
                C11Buf.putW(&out, &cur, 0x3A746C7561666564, len: 8)
                C11Buf.putW(&out, &cur, 0x0A7B20, len: 3)
            } else {
                for j in 0..patternN {
                    if patternOffset +% j < extra.count && !C11OptWrap.tryEmitSwitchRange(src, tokens, ast, extra, pat: extra[patternOffset +% j], &out, &cur) {
                        C11Buf.putIndent(&out, &cur)
                        C11Buf.putW(&out, &cur, 0x2065736163, len: 5)
                        C11ExprEmit.emitExpression(src, tokens, ast, extra, extra[patternOffset +% j], &out, &cur)
                        C11Buf.putW(&out, &cur, 0x0A3A, len: 2)
                    }
                }
                C11Buf.putIndent(&out, &cur)
                C11Buf.putW(&out, &cur, 0x0A7B, len: 2)
            }
            C11StmtEmit.emitBlockBody(src, tokens, ast, extra, AstArena.nodeB(ast, arm), tailReturn: tailReturn, &out, &cur)
            C11Buf.putIndent(&out, &cur)
            C11Buf.putW(&out, &cur, 0x61657262207D, len: 6)
            C11Buf.putW(&out, &cur, 0x0A3B6B, len: 3)
        }
        C11Buf.putIndent(&out, &cur)
        C11Buf.putW(&out, &cur, 0x0A7D, len: 2)
    }

    private static fun emitLabeledJump(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ node: u32, isBreak: bool, out: inout Span<u8>, cur: inout Span<u32>) {
        if cur.count >= 64 { C11StmtEmit.emitCleanupsRange(src, tokens, ast, extra, from: cur[58] as usize, to: cur[32] as usize, isError: false, skipRetId: 0, &out, &cur) }
        C11Buf.putIndent(&out, &cur)
        let lbl: u32 = AstArena.nodeAux(ast, node)
        if lbl != 0 { C11ExprOps.putBytes(isBreak ? b"goto _al_brk_" : b"goto _al_cnt_", &out, &cur)
            C11Buf.putToken(src, tokens, lbl -% 1, &out, &cur)
            C11Buf.putW(&out, &cur, 0x0A3B, len: 2)
            return }
        if isBreak { C11Buf.putW(&out, &cur, 0x0A3B6B61657262, len: 7) } else { C11Buf.putW(&out, &cur, 0x65756E69746E6F63, len: 8)
            C11Buf.putW(&out, &cur, 0x0A3B, len: 2) }
    }
    private static fun emitLoopEndLabel(_ src: Span<u8>, _ tokens: Span<u64>, lbl: u32, isCont: bool, out: inout Span<u8>, cur: inout Span<u32>) {
        if lbl == 0 { return }
        C11Buf.putIndent(&out, &cur)
        C11ExprOps.putBytes(isCont ? b"_al_cnt_" : b"_al_brk_", &out, &cur)
        C11Buf.putToken(src, tokens, lbl -% 1, &out, &cur)
        C11ExprOps.putBytes(b":;\n", &out, &cur)
    }

    private static fun emitForRange(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ node: u32, lbl: u32, out: inout Span<u8>, cur: inout Span<u32>) {
        let ivarToken: u32 = AstArena.nodeToken(ast, node)
        let isIncl: bool = (AstArena.nodeAux(ast, node) & 1) != 0
        let pair = AstArena.nodeA(ast, node) as usize
        let lo: u32 = pair < extra.count ? extra[pair] : 0
        let hi: u32 = pair +% 1 < extra.count ? extra[pair +% 1] : 0
        let isWild: bool = (ivarToken as usize) < tokens.count && AstArena.tokenIsWord(src, tokens[ivarToken as usize], 95, len: 1)
        let wid: u32 = cur.count >= 3 ? cur[2] : 0
        if cur.count >= 3 { cur[2] = wid +% 1 }
        C11Buf.putIndent(&out, &cur)
        C11ExprOps.putBytes(b"for (size_t ", &out, &cur)
        C11Raii.emitLoopVar(src, tokens, isWild: isWild, wid: wid, ivarToken: ivarToken, &out, &cur)
        C11ExprOps.putBytes(b" = (size_t)(", &out, &cur)
        C11ExprEmit.emitExpression(src, tokens, ast, extra, lo, &out, &cur)
        C11ExprOps.putBytes(b"); ", &out, &cur)
        C11Raii.emitLoopVar(src, tokens, isWild: isWild, wid: wid, ivarToken: ivarToken, &out, &cur)
        C11ExprOps.putBytes(isIncl ? b" <= (size_t)(" : b" < (size_t)(", &out, &cur)
        C11ExprEmit.emitExpression(src, tokens, ast, extra, hi, &out, &cur)
        C11ExprOps.putBytes(b"); ++", &out, &cur)
        C11Raii.emitLoopVar(src, tokens, isWild: isWild, wid: wid, ivarToken: ivarToken, &out, &cur)
        C11ExprOps.putBytes(b") {\n", &out, &cur)
        let prevLoop: u32 = C11Raii.pushWatermark(slot: 58, &cur)
        C11StmtEmit.emitBlockBody(src, tokens, ast, extra, AstArena.nodeB(ast, node), tailReturn: false, &out, &cur)
        C11Raii.popWatermark(slot: 58, prev: prevLoop, &cur)
        C11StmtEmit.emitLoopEndLabel(src, tokens, lbl: lbl, isCont: true, &out, &cur)
        C11Buf.putIndent(&out, &cur)
        C11Buf.putW(&out, &cur, 0x0A7D, len: 2)
        C11StmtEmit.emitLoopEndLabel(src, tokens, lbl: lbl, isCont: false, &out, &cur)
    }

    private static fun emitWhileLoop(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ node: u32, lbl: u32, out: inout Span<u8>, cur: inout Span<u32>) {
        C11Buf.putIndent(&out, &cur)
        C11Buf.putW(&out, &cur, 0x2820656C696877, len: 7)
        C11ExprEmit.emitUnparen(src, tokens, ast, extra, AstArena.nodeA(ast, node), &out, &cur)
        C11Buf.putW(&out, &cur, 0x0A7B2029, len: 4)
        let prevLoop: u32 = C11Raii.pushWatermark(slot: 58, &cur)
        C11StmtEmit.emitBlockBody(src, tokens, ast, extra, AstArena.nodeB(ast, node), tailReturn: false, &out, &cur)
        C11Raii.popWatermark(slot: 58, prev: prevLoop, &cur)
        C11StmtEmit.emitLoopEndLabel(src, tokens, lbl: lbl, isCont: true, &out, &cur)
        C11Buf.putIndent(&out, &cur)
        C11Buf.putW(&out, &cur, 0x0A7D, len: 2)
        C11StmtEmit.emitLoopEndLabel(src, tokens, lbl: lbl, isCont: false, &out, &cur)
    }

    private static fun emitInferredSpanType(_ src: Span<u8>, _ tokens: Span<u64>, etok: u32, out: inout Span<u8>, cur: inout Span<u32>) -> u32 {
        let sty: u32 = C11OptWrap.spanSemaTy(C11ExprOps.c11SpanElemKind(src, tokens, etok: etok))
        C11Buf.putCType(&out, &cur, sty)
        sty
    }
    private static fun emitInferredCallType(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, initNode: u32, out: inout Span<u8>, cur: inout Span<u32>, inferredOwner: inout Span<u32>) -> u32 {
        let callee: u32 = AstArena.nodeA(ast, initNode)
        let ck: u32 = AstArena.nodeKind(ast, callee)
        let typeTok: u32 = ck == AstKind.ident
        ? AstArena.nodeToken(ast, callee)
        : (ck == AstKind.member ? AstArena.nodeToken(ast, AstArena.nodeA(ast, callee)) : 0xFFFF_FFFF)
        if (typeTok as usize) < tokens.count && AstArena.tokenIsWord(src, tokens[typeTok as usize], 0x6E617053, len: 4) {
            return C11StmtEmit.emitInferredSpanType(src, tokens, etok: AstArena.nodeToken(ast, initNode), &out, &cur)
        }
        if (typeTok as usize) < tokens.count {
            let off: usize = tokenOffset(tokens[typeTok as usize])
            if off < src.count && src[off] >= 65 && src[off] <= 90 {
                C11Buf.putToken(src, tokens, typeTok, &out, &cur)
                inferredOwner[0] = typeTok
                return SemaTy.typeUser
            }
        }
        C11Buf.putCType(&out, &cur, SemaTy.typeU64)
        SemaTy.typeU64
    }

    private static fun emitInferredLocalType(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, initNode: u32,
        out: inout Span<u8>, cur: inout Span<u32>, inferredOwner: inout Span<u32>
    ) -> u32 {
        let eff: u32 = (AstArena.nodeKind(ast, initNode) == AstKind.unary && AstArena.nodeAux(ast, initNode) == 99) ? AstArena.nodeA(ast, initNode) : initNode
        let ik: u32 = AstArena.nodeKind(ast, eff)
        if ik == AstKind.boolLiteral {
            C11Buf.putCType(&out, &cur, SemaTy.typeBool)
            return SemaTy.typeBool
        }
        if ik == AstKind.call {
            return C11StmtEmit.emitInferredCallType(src, tokens, ast, initNode: eff, &out, &cur, &inferredOwner)
        }
        if ik == AstKind.castExpression {
            return C11Buf.putTypeNode(src, tokens, ast, AstArena.nodeB(ast, eff), &out, &cur)
        }
        let mOwner: u32 = C11Prop.inferExprOwnerTok(src, tokens, ast, cur, node: eff)
        if mOwner != 0xFFFF_FFFF {
            C11Buf.putToken(src, tokens, mOwner, &out, &cur)
            inferredOwner[0] = mOwner
            return SemaTy.typeUser
        }
        C11Buf.putCType(&out, &cur, SemaTy.typeU64)
        SemaTy.typeU64
    }

    private static fun emitLetRhs(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        ty: u32, hasType: bool, initNode: u32, out: inout Span<u8>, cur: inout Span<u32>
    ) {
        if hasType && C11Buf.isPtrOrAddrSemaTy(ty) {
            C11Buf.putCastPrefix(ty, withUintptr: true, &out, &cur)
            C11ExprEmit.emitExpression(src, tokens, ast, extra, initNode, &out, &cur)
            C11Buf.putW(&out, &cur, 0x2929, len: 2)
            return
        }
        C11ExprEmit.emitExpression(src, tokens, ast, extra, initNode, &out, &cur)
    }

    private static fun emitAnnotatedLetType(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, typeNode: u32, out: inout Span<u8>, cur: inout Span<u32>) -> u32 {
        if C11OptWrap.isOptI64Type(src, tokens, ast, typeNode: typeNode) {
            C11ExprOps.putBytes(b"al_opt_i64", &out, &cur)
            return 0x4000_0001
        }
        let tk = AstArena.nodeToken(ast, typeNode) as usize
        if (AstArena.nodeAux(ast, typeNode) & 32) != 0 && tk < tokens.count {
            let ty: u32 = SemaTable.resolvePrimitiveToken(src, tokens[tk])
            if ty != 0 { C11Buf.putCType(&out, &cur, ty)
                return ty }
        }
        C11Buf.putTypeNode(src, tokens, ast, typeNode, &out, &cur)
    }

    private static fun recordLetMeta(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, nt: u32, ty: u32, ownerTok: u32, initNode: u32, cur: inout Span<u32>) {
        if ty == 0x4000_0001 { C11ExprOps.recordLocalSlot(nt: nt, val: 0x4000_0001, &cur) }
        else if ty == SemaTy.typeUser { C11ExprOps.recordLocalSlot(nt: nt, val: ownerTok, &cur) }
        else if AstArena.nodeKind(ast, initNode) == AstKind.call && C11ExprOps.isUpperSpanElemTok(src, tokens, etok: AstArena.nodeToken(ast, initNode)) { C11ExprOps.recordLocalSlot(nt: nt, val: AstArena.nodeToken(ast, initNode) | 0x8000_0000, &cur) }
        else if ty >= 1 && ty <= 8 { C11ExprOps.recordLocalSlot(nt: nt, val: 0xC000_0004, &cur) }
        if C11Raii.isHeapSpanInit(src, tokens, ast, extra, initNode: initNode) { C11Raii.record(nt: nt, &cur) }
    }

    private static fun emitLetStatement(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ node: u32, out: inout Span<u8>, cur: inout Span<u32>) {
        let typeNode: u32 = AstArena.nodeA(ast, node)
        let initNode: u32 = AstArena.nodeB(ast, node)
        let nt: u32 = AstArena.nodeToken(ast, node)
        C11Buf.putIndent(&out, &cur)
        var inferredOwner = Span<u32>(stack: 1)
        inferredOwner[0] = typeNode != 0 ? AstArena.nodeToken(ast, typeNode) : 0xFFFF_FFFF
        let ty: u32 = typeNode != 0
            ? C11StmtEmit.emitAnnotatedLetType(src, tokens, ast, typeNode: typeNode, &out, &cur)
            : C11StmtEmit.emitInferredLocalType(src, tokens, ast, initNode: initNode, &out, &cur, &inferredOwner)
        C11StmtEmit.recordLetMeta(src, tokens, ast, extra, nt: nt, ty: ty, ownerTok: inferredOwner[0], initNode: initNode, &cur)
        C11Buf.putB(&out, &cur, 32)
        C11Buf.putToken(src, tokens, nt, &out, &cur)
        C11Buf.putW(&out, &cur, 0x203D20, len: 3)
        if ty == 0x4000_0001 { C11ExprEmit.emitOptI64Expr(src, tokens, ast, extra, initNode, &out, &cur) }
        else { C11StmtEmit.emitLetRhs(src, tokens, ast, extra, ty: ty, hasType: typeNode != 0, initNode: initNode, &out, &cur) }
        C11Buf.putW(&out, &cur, 0x0A3B, len: 2)
        if AstArena.nodeKind(ast, initNode) == AstKind.tryExpression { C11StmtEmit.emitTryCheck(src, tokens, ast, extra, &out, &cur) }
        if (nt as usize) < tokens.count {
            let toff: usize = tokenOffset(tokens[nt as usize])
            if toff < src.count && src[toff] == 95 {
                C11Buf.putIndent(&out, &cur)
                C11ExprOps.putBytes(b"(void)", &out, &cur)
                C11Buf.putToken(src, tokens, nt, &out, &cur)
                C11ExprOps.putBytes(b";\n", &out, &cur)
            }
        }
    }

    private static fun emitCleanupsRange(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, from: usize, to: usize, isError: bool, skipRetId: u32, out: inout Span<u8>, cur: inout Span<u32>) {
        if cur.count < 64 || to <= from { return }
        var i: usize = to
        while i > from && 33 +% (i -% 1) < cur.count limit 96 {
            i -%= 1
            let entry: u32 = cur[33 +% i]
            if (entry & 0x8000_0000) != 0 { if (entry & 0x4000_0000) == 0 || isError { C11StmtEmit.emitBlockBody(src, tokens, ast, extra, blk: entry & 0x3FFF_FFFF, tailReturn: false, &out, &cur) } }
            else { C11Raii.emitSpanFree(src, tokens, nt: entry, skipRetId: skipRetId, &out, &cur) }
        }
    }
    private static fun emitErrorReturn(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, out: inout Span<u8>, cur: inout Span<u32>) {
        let inCatch: bool = cur.count >= 32 && cur[30] > 0
        let fromMark: usize = (inCatch && cur.count >= 64) ? (cur[59] as usize) : 0
        let toMark: usize = C11Raii.mark(cur)
        if C11Raii.hasActive(cur, from: fromMark, to: toMark) { C11StmtEmit.emitCleanupsRange(src, tokens, ast, extra, from: fromMark, to: toMark, isError: true, skipRetId: 0, &out, &cur)
            C11Buf.putIndent(&out, &cur) }
        C11Raii.emitErrorJumpOrReturn(src, tokens, ast, inCatch: inCatch, &out, &cur)
    }
    private static fun emitTryCheck(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, out: inout Span<u8>, cur: inout Span<u32>) {
        C11Buf.putIndent(&out, &cur)
        C11ExprOps.putBytes(b"if (_al_err_flag) {\n", &out, &cur)
        C11Buf.putIndent(&out, &cur)
        C11StmtEmit.emitErrorReturn(src, tokens, ast, extra, &out, &cur)
        C11Buf.putIndent(&out, &cur)
        C11Buf.putW(&out, &cur, 0x0A7D, len: 2)
    }
    private static fun emitThrow(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ node: u32, out: inout Span<u8>, cur: inout Span<u32>) {
        C11Buf.putIndent(&out, &cur)
        C11ExprOps.putBytes(b"_al_err_code = (int64_t)(", &out, &cur)
        C11ExprEmit.emitExpression(src, tokens, ast, extra, AstArena.nodeA(ast, node), &out, &cur)
        C11ExprOps.putBytes(b"); _al_err_flag = 1;\n", &out, &cur)
        C11Buf.putIndent(&out, &cur)
        C11StmtEmit.emitErrorReturn(src, tokens, ast, extra, &out, &cur)
    }

    private static fun emitDoCatch(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ node: u32, tailReturn: bool, out: inout Span<u8>, cur: inout Span<u32>
    ) {
        let cid: u32 = cur.count >= 3 ? (cur[2] +% 1) : 1
        if cur.count >= 3 { cur[2] = cid }
        let previousCatch: u32 = cur.count >= 32 ? cur[30] : 0
        if cur.count >= 32 { cur[30] = cid }
        let prevCatchMark: u32 = C11Raii.pushWatermark(slot: 59, &cur)
        C11Raii.emitClearErrFlag(&out, &cur)
        C11StmtEmit.emitBlockBody(src, tokens, ast, extra, AstArena.nodeA(ast, node), tailReturn: tailReturn, &out, &cur)
        C11Raii.popWatermark(slot: 59, prev: prevCatchMark, &cur)
        if cur.count >= 32 { cur[30] = previousCatch }
        C11Buf.putIndent(&out, &cur)
        C11ExprOps.putBytes(b"_al_c", &out, &cur)
        C11Buf.putU32(&out, &cur, cid)
        C11ExprOps.putBytes(b":; if (_al_err_flag) {\n", &out, &cur)
        C11Raii.emitClearErrFlag(&out, &cur)
        let etok: u32 = AstArena.nodeToken(ast, node)
        if etok > 0 && ((etok -% 1) as usize) < tokens.count {
            let eOffset: usize = tokenOffset(tokens[(etok -% 1) as usize])
            if eOffset < src.count && src[eOffset] != 95 {
                C11Buf.putIndent(&out, &cur)
                C11ExprOps.putBytes(b"int64_t ", &out, &cur)
                C11Buf.putToken(src, tokens, etok -% 1, &out, &cur)
                C11ExprOps.putBytes(b" = _al_err_code;\n", &out, &cur)
            }
        }
        C11StmtEmit.emitBlockBody(src, tokens, ast, extra, AstArena.nodeB(ast, node), tailReturn: tailReturn, &out, &cur)
        C11Buf.putIndent(&out, &cur)
        C11Buf.putW(&out, &cur, 0x0A7D, len: 2)
    }

    private static fun emitReturnWithRaii(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        rv: u32, out: inout Span<u8>, cur: inout Span<u32>
    ) {
        let toMark: usize = C11Raii.mark(cur)
        let hasRaii: bool = C11Raii.hasActive(cur, from: 0, to: toMark)
        if hasRaii && rv != 0 && cur.count >= 64 && cur[57] != 0 {
            let rid: u32 = cur[2] +% 1
            cur[2] = rid
            C11Buf.putIndent(&out, &cur)
            C11Raii.emitRetType(src, tokens, ast, &out, &cur)
            C11ExprOps.putBytes(b" _al_r", &out, &cur)
            C11Buf.putU32(&out, &cur, rid)
            C11ExprOps.putBytes(b" = ", &out, &cur)
            C11ExprEmit.emitExpression(src, tokens, ast, extra, rv, &out, &cur)
            C11ExprOps.putBytes(b";\n", &out, &cur)
            let skipId: u32 = C11Raii.isSpanRetType(src, tokens, ast, cur) ? rid : 0
            C11StmtEmit.emitCleanupsRange(src, tokens, ast, extra, from: 0, to: toMark, isError: false, skipRetId: skipId, &out, &cur)
            C11Buf.putIndent(&out, &cur)
            C11ExprOps.putBytes(b"return _al_r", &out, &cur)
            C11Buf.putU32(&out, &cur, rid)
            C11ExprOps.putBytes(b";\n", &out, &cur)
            return
        }
        if hasRaii { C11StmtEmit.emitCleanupsRange(src, tokens, ast, extra, from: 0, to: toMark, isError: false, skipRetId: 0, &out, &cur) }
        C11Buf.putIndent(&out, &cur)
        C11ExprOps.putBytes(b"return", &out, &cur)
        if rv != 0 { C11Buf.putB(&out, &cur, 32)
            C11ExprEmit.emitExpression(src, tokens, ast, extra, rv, &out, &cur) }
        C11Buf.putW(&out, &cur, 0x0A3B, len: 2)
    }

    private static fun emitAssignStmt(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ node: u32, out: inout Span<u8>, cur: inout Span<u32>) {
        let lhs: u32 = AstArena.nodeA(ast, node)
        let rhs: u32 = AstArena.nodeB(ast, node)
        if AstArena.nodeAux(ast, node) == 47 && AstArena.nodeKind(ast, lhs) == AstKind.ident && C11Raii.isTrackedIdent(src, tokens, target: AstArena.nodeToken(ast, lhs), cur) && C11Raii.isHeapSpanInit(src, tokens, ast, extra, initNode: rhs) {
            C11Raii.emitSpanFree(src, tokens, nt: AstArena.nodeToken(ast, lhs), skipRetId: 0, &out, &cur)
        }
        C11Buf.putIndent(&out, &cur)
        C11ExprEmit.emitExpression(src, tokens, ast, extra, lhs, &out, &cur)
        C11Raii.emitAssignOpcode(AstArena.nodeAux(ast, node), &out, &cur)
        if AstArena.nodeAux(ast, node) == 47 && C11OptWrap.isOptI64Node(src, tokens, ast, cur, node: lhs) {
            C11ExprEmit.emitOptI64Expr(src, tokens, ast, extra, rhs, &out, &cur)
        } else {
            C11ExprEmit.emitExpression(src, tokens, ast, extra, rhs, &out, &cur)
        }
        C11Buf.putW(&out, &cur, 0x0A3B, len: 2)
        if AstArena.nodeKind(ast, rhs) == AstKind.tryExpression { C11StmtEmit.emitTryCheck(src, tokens, ast, extra, &out, &cur) }
    }

    private static fun emitStatement(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ node: u32, tailReturn: bool, out: inout Span<u8>, cur: inout Span<u32>
    ) {
        switch AstArena.nodeKind(ast, node) {
            case 11, 12 { C11StmtEmit.emitLetStatement(src, tokens, ast, extra, node, &out, &cur) }
            case 13 { C11StmtEmit.emitAssignStmt(src, tokens, ast, extra, node, &out, &cur) }
            case 14 { C11StmtEmit.emitIf(src, tokens, ast, extra, node, tailReturn: tailReturn, &out, &cur) }
            case 15 { C11StmtEmit.emitSwitch(src, tokens, ast, extra, node, tailReturn: tailReturn, &out, &cur) }
            case 17 { C11StmtEmit.emitForRange(src, tokens, ast, extra, node, lbl: 0, &out, &cur) }
            case 18 { C11StmtEmit.emitWhileLoop(src, tokens, ast, extra, node, lbl: 0, &out, &cur) }
            case 19 { C11StmtEmit.emitReturnWithRaii(src, tokens, ast, extra, rv: AstArena.nodeA(ast, node), &out, &cur) }
            case 20 { C11StmtEmit.emitLabeledJump(src, tokens, ast, extra, node, isBreak: true, &out, &cur) }
            case 21 { C11StmtEmit.emitLabeledJump(src, tokens, ast, extra, node, isBreak: false, &out, &cur) }
            case 22 {
                let inner: u32 = AstArena.nodeA(ast, node)
                if tailReturn {
                    C11StmtEmit.emitReturnWithRaii(src, tokens, ast, extra, rv: inner, &out, &cur)
                    return
                }
                C11Buf.putIndent(&out, &cur)
                C11ExprEmit.emitExpression(src, tokens, ast, extra, inner, &out, &cur)
                C11Buf.putW(&out, &cur, 0x0A3B, len: 2)
                if AstArena.nodeKind(ast, inner) == AstKind.tryExpression { C11StmtEmit.emitTryCheck(src, tokens, ast, extra, &out, &cur) }
            }
            case 23 { if AstArena.nodeAux(ast, node) <= 1 { C11Raii.recordDefer(blk: AstArena.nodeA(ast, node), onErr: AstArena.nodeAux(ast, node) == 1, &cur) } }
            case 10 {
                if AstArena.nodeAux(ast, node) == 4 && AstArena.nodeB(ast, node) == 1 && (AstArena.nodeA(ast, node) as usize) < extra.count {
                    let innerLoop: u32 = extra[AstArena.nodeA(ast, node) as usize]
                    let lbl: u32 = AstArena.nodeToken(ast, node) +% 1
                    if AstArena.nodeKind(ast, innerLoop) == AstKind.forRange { C11StmtEmit.emitForRange(src, tokens, ast, extra, innerLoop, lbl: lbl, &out, &cur) }
                    else { C11StmtEmit.emitWhileLoop(src, tokens, ast, extra, innerLoop, lbl: lbl, &out, &cur) }
                } else { C11StmtEmit.emitBlockBody(src, tokens, ast, extra, blk: node, tailReturn: tailReturn, &out, &cur) }
            }
            case 24 { C11StmtEmit.emitThrow(src, tokens, ast, extra, node, &out, &cur) }
            case 25 { C11StmtEmit.emitDoCatch(src, tokens, ast, extra, node, tailReturn: tailReturn, &out, &cur) }
            default {
                if cur.count >= 64 { cur[60] = 900 }
                C11Buf.putIndent(&out, &cur)
                C11Buf.putSlice(b"#error \"E0900: unhandled AST statement kind in C11StmtEmit\"\n", off: 0, len: 60, &out, &cur)
            }
        }
    }

    /// Emits all statements in block `blk`, turning the final expression into `return` when `tail_ret` is true.
    pub static fun emitBlockBody(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        blk: u32, tailReturn: bool, out: inout Span<u8>, cur: inout Span<u32>
    ) {
        if blk == 0 { return }
        let raiiMark: usize = C11Raii.mark(cur)
        if cur.count >= 2 { cur[1] +%= 1 }
        let off = AstArena.nodeA(ast, blk) as usize
        let cnt = AstArena.nodeB(ast, blk) as usize
        var lastKind: u32 = 0
        for i in 0..cnt {
            if off +% i >= extra.count { break }
            let st: u32 = extra[off +% i]
            lastKind = AstArena.nodeKind(ast, st)
            C11StmtEmit.emitStatement(src, tokens, ast, extra, st, tailReturn: tailReturn && (i +% 1 == cnt), &out, &cur)
        }
        if C11Raii.needsScopeExitCleanup(cur, raiiMark: raiiMark, tailReturn: tailReturn, lastKind: lastKind) { C11StmtEmit.emitCleanupsRange(src, tokens, ast, extra, from: raiiMark, to: cur[32] as usize, isError: false, skipRetId: 0, &out, &cur) }
        if cur.count >= 64 { cur[32] = raiiMark as u32 }
        if cur.count >= 2 && cur[1] > 0 { cur[1] -%= 1 }
    }
}

test "C11StmtEmit lowers single-return block cleanly and fails closed with E0900 on unknown AST kind" {
    let src: Span<u8> = b"42"
    var toks = Span<u64>(stack: 8)
    toks[0] = (0 as u64) | ((2 as u64) << 32) | ((3 as u64) << 56)
    var ast = Span<u32>(stack: 32)
    var extra = Span<u32>(stack: 16)
    var st = Span<u32>(stack: 8)
    AstArena.initializeState(&st)
    var items = Span<u32>(stack: 2)
    items[0] = AstArena.alloc(&ast, &st, kind: AstKind.returnStatement, aux: 0, tok: 0, a: AstArena.alloc(&ast, &st, kind: AstKind.intLiteral, aux: 0, tok: 0, a: 0, b: 0), b: 0)
    let blk: u32 = AstArena.alloc(&ast, &st, kind: AstKind.block, aux: 1, tok: 0, a: AstArena.commitList(&extra, &st, items, count: 1), b: 1)
    var out = Span<u8>(stack: 256)
    var cur = Span<u32>(stack: 64)
    C11StmtEmit.emitBlockBody(src, toks, ast, extra, blk, tailReturn: false, &out, &cur)
    expect(cur[0] >= 10 && cur[60] == 0)
    items[0] = AstArena.alloc(&ast, &st, kind: 55, aux: 0, tok: 0, a: 0, b: 0)
    let badBlk: u32 = AstArena.alloc(&ast, &st, kind: AstKind.block, aux: 1, tok: 0, a: AstArena.commitList(&extra, &st, items, count: 1), b: 1)
    C11StmtEmit.emitBlockBody(src, toks, ast, extra, badBlk, tailReturn: false, &out, &cur)
    expect(cur[60] == 900)
}
