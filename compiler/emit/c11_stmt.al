/// `al` Stage-1 C11 statement & block emitter over the flat SoA `AstArena` (SH3/SH6).
proven mod compiler.emit.c11_stmt

use compiler.ast.arena
use compiler.emit.c11_buf
use compiler.emit.c11_expr
use compiler.emit.c11_expr_ops
use compiler.emit.c11_raii
use compiler.parser.cursor
use compiler.sema.symbols
use compiler.sema.symbols_ty

/// Statement & block C11 code generator over `AstArena`.
pub struct C11StmtEmit {
    private static fun emitAssignOpcode(_ ak: u32, out: inout Span<u8>, cur: inout Span<u32>) {
        switch ak {
            case 47 { C11Buf.putW(&out, &cur, 0x203D20, len: 3) }
            case 79, 92 { C11Buf.putW(&out, &cur, 0x203D2B20, len: 4) }
            case 80, 93 { C11Buf.putW(&out, &cur, 0x203D2D20, len: 4) }
            case 81, 94 { C11Buf.putW(&out, &cur, 0x203D2A20, len: 4) }
            case 82 { C11Buf.putW(&out, &cur, 0x203D7C20, len: 4) }
            case 83 { C11Buf.putW(&out, &cur, 0x203D2620, len: 4) }
            case 84 { C11Buf.putW(&out, &cur, 0x203D5E20, len: 4) }
            case 95 { C11Buf.putW(&out, &cur, 0x203D3C3C20, len: 5) }
            default { C11Buf.putW(&out, &cur, 0x203D3E3E20, len: 5) }
        }
    }

    private static fun emitIf(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ node: u32, tailReturn: bool, out: inout Span<u8>, cur: inout Span<u32>
    ) {
        let pair = AstArena.nodeB(ast, node) as usize
        let thenBlock: u32 = pair < extra.count ? extra[pair] : 0
        let elseN: u32 = pair +% 1 < extra.count ? extra[pair +% 1] : 0
        C11Buf.putIndent(&out, &cur)
        C11Buf.putW(&out, &cur, 0x28206669, len: 4) // "if ("
        C11ExprEmit.emitUnparen(src, tokens, ast, extra, AstArena.nodeA(ast, node), &out, &cur)
        C11Buf.putW(&out, &cur, 0x0A7B2029, len: 4) // ") {\n"
        C11StmtEmit.emitBlockBody(src, tokens, ast, extra, thenBlock, tailReturn: tailReturn, &out, &cur)
        C11Buf.putIndent(&out, &cur)
        if elseN != 0 {
            C11Buf.putW(&out, &cur, 0x65736C65207D, len: 6) // "} else"
            if AstArena.nodeKind(ast, elseN) == AstKind.ifStatement() {
                C11Buf.putB(&out, &cur, 10)
                C11StmtEmit.emitIf(src, tokens, ast, extra, elseN, tailReturn: tailReturn, &out, &cur)
            } else {
                C11Buf.putW(&out, &cur, 0x0A7B20, len: 3)
                C11StmtEmit.emitBlockBody(src, tokens, ast, extra, elseN, tailReturn: tailReturn, &out, &cur)
                C11Buf.putIndent(&out, &cur)
                C11Buf.putW(&out, &cur, 0x0A7D, len: 2)
            }
        } else {
            C11Buf.putW(&out, &cur, 0x0A7D, len: 2)
        }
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
            if armOffset +% i >= extra.count {
                break
            }
            let arm: u32 = extra[armOffset +% i]
            let patternN = AstArena.nodeAux(ast, arm) as usize
            let patternOffset = AstArena.nodeA(ast, arm) as usize
            if patternN == 0 {
                C11Buf.putIndent(&out, &cur)
                C11Buf.putW(&out, &cur, 0x3A746C7561666564, len: 8)
                C11Buf.putW(&out, &cur, 0x0A7B20, len: 3)
            } else {
                for j in 0..patternN {
                    C11Buf.putIndent(&out, &cur)
                    C11Buf.putW(&out, &cur, 0x2065736163, len: 5)
                    if patternOffset +% j < extra.count {
                        C11ExprEmit.emitExpression(src, tokens, ast, extra, extra[patternOffset +% j], &out, &cur)
                    }
                    C11Buf.putW(&out, &cur, 0x0A3A, len: 2)
                }
                C11Buf.putIndent(&out, &cur)
                C11Buf.putW(&out, &cur, 0x0A7B, len: 2)
            }
            C11StmtEmit.emitBlockBody(
                src, tokens, ast, extra, AstArena.nodeB(ast, arm), tailReturn: tailReturn, &out, &cur
            )
            C11Buf.putIndent(&out, &cur)
            C11Buf.putW(&out, &cur, 0x61657262207D, len: 6)
            C11Buf.putW(&out, &cur, 0x0A3B6B, len: 3)
        }
        C11Buf.putIndent(&out, &cur)
        C11Buf.putW(&out, &cur, 0x0A7D, len: 2)
    }

    private static fun emitForRange(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ node: u32, out: inout Span<u8>, cur: inout Span<u32>
    ) {
        let ivarToken: u32 = AstArena.nodeToken(ast, node)
        let isIncl: bool = (AstArena.nodeAux(ast, node) & 1) != 0
        let pair = AstArena.nodeA(ast, node) as usize
        let lo: u32 = pair < extra.count ? extra[pair] : 0
        let hi: u32 = pair +% 1 < extra.count ? extra[pair +% 1] : 0
        let isWild: bool = (ivarToken as usize) < tokens.count && AstArena.tokenIsWord(src, tokens[ivarToken as usize], 95, len: 1)
        let wid: u32 = cur.count >= 3 ? cur[2] : 0
        if cur.count >= 3 {
            cur[2] = wid +% 1
        }
        C11Buf.putIndent(&out, &cur)
        C11Buf.putW(&out, &cur, 0x732820726F66, len: 6)
        C11Buf.putW(&out, &cur, 0x20745F657A69, len: 6)
        if isWild {
            C11Buf.putW(&out, &cur, 0x775F, len: 2)
            C11Buf.putU32(&out, &cur, wid)
        }
        else {
            C11Buf.putToken(src, tokens, ivarToken, &out, &cur)
        }
        C11Buf.putW(&out, &cur, 0x28203D20, len: 4)
        C11Buf.putW(&out, &cur, 0x2829745F657A6973, len: 8)
        C11ExprEmit.emitExpression(src, tokens, ast, extra, lo, &out, &cur)
        C11Buf.putW(&out, &cur, 0x203B29, len: 3)
        if isWild {
            C11Buf.putW(&out, &cur, 0x775F, len: 2)
            C11Buf.putU32(&out, &cur, wid)
        }
        else {
            C11Buf.putToken(src, tokens, ivarToken, &out, &cur)
        }
        if isIncl {
            C11Buf.putW(&out, &cur, 0x203D3C20, len: 4)
        }
        else {
            C11Buf.putW(&out, &cur, 0x203C20, len: 3)
        }
        C11Buf.putW(&out, &cur, 0x657A697328, len: 5)
        C11Buf.putW(&out, &cur, 0x2829745F, len: 4)
        C11ExprEmit.emitExpression(src, tokens, ast, extra, hi, &out, &cur)
        C11Buf.putW(&out, &cur, 0x2B2B203B29, len: 5)
        if isWild {
            C11Buf.putW(&out, &cur, 0x775F, len: 2)
            C11Buf.putU32(&out, &cur, wid)
        }
        else {
            C11Buf.putToken(src, tokens, ivarToken, &out, &cur)
        }
        C11Buf.putW(&out, &cur, 0x0A7B2029, len: 4)
        C11StmtEmit.emitBlockBody(src, tokens, ast, extra, AstArena.nodeB(ast, node), tailReturn: false, &out, &cur)
        C11Buf.putIndent(&out, &cur)
        C11Buf.putW(&out, &cur, 0x0A7D, len: 2)
    }

    private static fun emitInferredSpanType(
        _ src: Span<u8>, _ tokens: Span<u64>, etok: u32,
        out: inout Span<u8>, cur: inout Span<u32>
    ) -> u32 {
        let ek: u32 = C11ExprOps.c11SpanElemKind(src, tokens, etok: etok)
        let sty: u32 = ek == 2 ? SemaTy.typeSpanU64() : (ek == 1 ? SemaTy.typeSpanU32() : SemaTy.typeSpanU8())
        C11Buf.putCType(&out, &cur, sty)
        sty
    }

    private static fun emitInferredCallType(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, initNode: u32,
        out: inout Span<u8>, cur: inout Span<u32>, inferredOwner: inout Span<u32>
    ) -> u32 {
        let callee: u32 = AstArena.nodeA(ast, initNode)
        let ck: u32 = AstArena.nodeKind(ast, callee)
        let typeTok: u32 = ck == AstKind.ident()
        ? AstArena.nodeToken(ast, callee)
        : (ck == AstKind.member() ? AstArena.nodeToken(ast, AstArena.nodeA(ast, callee)) : 0xFFFF_FFFF)
        if (typeTok as usize) < tokens.count && AstArena.tokenIsWord(src, tokens[typeTok as usize], 0x6E617053, len: 4) {
            return C11StmtEmit.emitInferredSpanType(src, tokens, etok: AstArena.nodeToken(ast, initNode), &out, &cur)
        }
        if (typeTok as usize) < tokens.count {
            let off: usize = tokenOffset(tokens[typeTok as usize])
            if off < src.count && src[off] >= 65 && src[off] <= 90 {
                C11Buf.putToken(src, tokens, typeTok, &out, &cur)
                inferredOwner[0] = typeTok
                return SemaTy.typeUser()
            }
        }
        C11Buf.putCType(&out, &cur, SemaTy.typeU64())
        SemaTy.typeU64()
    }

    private static fun emitInferredLocalType(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, initNode: u32,
        out: inout Span<u8>, cur: inout Span<u32>, inferredOwner: inout Span<u32>
    ) -> u32 {
        let eff: u32 = (AstArena.nodeKind(ast, initNode) == AstKind.unary() && AstArena.nodeAux(ast, initNode) == 99) ? AstArena.nodeA(ast, initNode) : initNode
        let ik: u32 = AstArena.nodeKind(ast, eff)
        if ik == AstKind.boolLiteral() {
            C11Buf.putCType(&out, &cur, SemaTy.typeBool())
            return SemaTy.typeBool()
        }
        if ik == AstKind.call() {
            return C11StmtEmit.emitInferredCallType(src, tokens, ast, initNode: eff, &out, &cur, &inferredOwner)
        }
        if ik == AstKind.castExpression() {
            return C11Buf.putTypeNode(src, tokens, ast, AstArena.nodeB(ast, eff), &out, &cur)
        }
        C11Buf.putCType(&out, &cur, SemaTy.typeU64())
        SemaTy.typeU64()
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

    private static fun emitLetStatement(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ node: u32, out: inout Span<u8>, cur: inout Span<u32>
    ) {
        let typeNode: u32 = AstArena.nodeA(ast, node)
        let initNode: u32 = AstArena.nodeB(ast, node)
        let nt: u32 = AstArena.nodeToken(ast, node)
        C11Buf.putIndent(&out, &cur)
        var inferredOwner = Span<u32>(stack: 1)
        inferredOwner[0] = typeNode != 0 ? AstArena.nodeToken(ast, typeNode) : 0xFFFF_FFFF
        let ty: u32 = typeNode != 0
        ? C11Buf.putTypeNode(src, tokens, ast, typeNode, &out, &cur)
        : C11StmtEmit.emitInferredLocalType(src, tokens, ast, initNode: initNode, &out, &cur, &inferredOwner)
        if ty == SemaTy.typeUser() && inferredOwner[0] != 0xFFFF_FFFF && cur.count >= 32 {
            let ln = cur[6] as usize
            if ln < 12 {
                cur[8 +% (ln *% 2)] = nt
                cur[8 +% (ln *% 2) +% 1] = inferredOwner[0]
                cur[6] = (ln +% 1) as u32
            }
        }
        if C11Raii.isHeapSpanInit(src, tokens, ast, extra, initNode: initNode) {
            C11Raii.record(nt: nt, &cur)
        }
        C11Buf.putB(&out, &cur, 32)
        C11Buf.putToken(src, tokens, nt, &out, &cur)
        C11Buf.putW(&out, &cur, 0x203D20, len: 3)
        C11StmtEmit.emitLetRhs(src, tokens, ast, extra, ty: ty, hasType: typeNode != 0, initNode: initNode, &out, &cur)
        C11Buf.putW(&out, &cur, 0x0A3B, len: 2)
        if AstArena.nodeKind(ast, initNode) == AstKind.tryExpression() {
            C11StmtEmit.emitTryCheck(&out, &cur)
        }
        if (nt as usize) < tokens.count {
            let toff: usize = tokenOffset(tokens[nt as usize])
            if toff < src.count && src[toff] == 95 {
                C11Buf.putIndent(&out, &cur)
                C11Buf.putW(&out, &cur, 0x2964696F7628, len: 6)
                C11Buf.putToken(src, tokens, nt, &out, &cur)
                C11Buf.putW(&out, &cur, 0x0A3B, len: 2)
            }
        }
    }

    private static fun emitErrorReturn(out: inout Span<u8>, cur: inout Span<u32>) {
        // Inside `do { ... } catch` (cur[30] > 0) jump to catch label; otherwise return from function.
        if cur.count >= 32 && cur[30] > 0 {
            C11Buf.putW(&out, &cur, 0x6F746F67, len: 4) // "goto"
            C11Buf.putW(&out, &cur, 0x635F6C615F20, len: 6) // " _al_c"
            C11Buf.putU32(&out, &cur, cur[30])
            C11Buf.putW(&out, &cur, 0x0A3B, len: 2)
            return
        }
        if cur.count >= 32 && cur[31] != 0 {
            C11Buf.putW(&out, &cur, 0x6E7275746572, len: 6)
            C11Buf.putW(&out, &cur, 0x0A3B, len: 2)
        } else {
            C11Buf.putW(&out, &cur, 0x206E7275746572, len: 7)
            C11Buf.putW(&out, &cur, 0x0A3B30, len: 3)
        }
    }

    private static fun emitTryCheck(out: inout Span<u8>, cur: inout Span<u32>) {
        C11Buf.putIndent(&out, &cur)
        C11Buf.putW(&out, &cur, 0x28206669, len: 4) // "if ("
        C11Buf.putW(&out, &cur, 0x72655F6C615F, len: 6) // "_al_er"
        C11Buf.putW(&out, &cur, 0x67616C665F72, len: 6) // "r_flag"
        C11Buf.putW(&out, &cur, 0x207B2029, len: 4) // ") { "
        C11StmtEmit.emitErrorReturn(&out, &cur)
        C11Buf.putIndent(&out, &cur)
        C11Buf.putW(&out, &cur, 0x0A7D, len: 2)
    }

    private static fun emitThrow(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ node: u32, out: inout Span<u8>, cur: inout Span<u32>
    ) {
        C11Buf.putIndent(&out, &cur)
        C11Buf.putW(&out, &cur, 0x72655F6C615F, len: 6) // "_al_er"
        C11Buf.putW(&out, &cur, 0x65646F635F72, len: 6) // "r_code"
        C11Buf.putW(&out, &cur, 0x6928203D20, len: 5) // " = (i"
        C11Buf.putW(&out, &cur, 0x745F3436746E, len: 6) // "nt64_t"
        C11Buf.putW(&out, &cur, 0x2829, len: 2)
        C11ExprEmit.emitExpression(src, tokens, ast, extra, AstArena.nodeA(ast, node), &out, &cur)
        C11Buf.putW(&out, &cur, 0x5F203B29, len: 4) // "); _"
        C11Buf.putW(&out, &cur, 0x7272655F6C61, len: 6) // "al_err"
        C11Buf.putW(&out, &cur, 0x67616C665F, len: 5) // "_flag"
        C11Buf.putW(&out, &cur, 0x203B31203D20, len: 6) // " = 1; "
        C11StmtEmit.emitErrorReturn(&out, &cur)
    }

    private static fun emitDoCatch(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ node: u32, tailReturn: bool, out: inout Span<u8>, cur: inout Span<u32>
    ) {
        let cid: u32 = cur.count >= 3 ? (cur[2] +% 1) : 1
        if cur.count >= 3 {
            cur[2] = cid
        }
        let previousCatch: u32 = cur.count >= 32 ? cur[30] : 0
        if cur.count >= 32 {
            cur[30] = cid
        }
        C11Buf.putIndent(&out, &cur)
        C11Buf.putW(&out, &cur, 0x72655F6C615F, len: 6)
        C11Buf.putW(&out, &cur, 0x67616C665F72, len: 6)
        C11Buf.putW(&out, &cur, 0x0A3B30203D20, len: 6) // " = 0;\n"
        C11StmtEmit.emitBlockBody(src, tokens, ast, extra, AstArena.nodeA(ast, node), tailReturn: tailReturn, &out, &cur)
        if cur.count >= 32 {
            cur[30] = previousCatch
        }
        C11Buf.putIndent(&out, &cur)
        C11Buf.putW(&out, &cur, 0x635F6C615F, len: 5) // "_al_c"
        C11Buf.putU32(&out, &cur, cid)
        C11Buf.putW(&out, &cur, 0x6669203B3A, len: 5) // ":; if"
        C11Buf.putW(&out, &cur, 0x615F2820, len: 4) // " (_a"
        C11Buf.putW(&out, &cur, 0x7272655F6C, len: 5) // "l_err"
        C11Buf.putW(&out, &cur, 0x67616C665F, len: 5) // "_flag"
        C11Buf.putW(&out, &cur, 0x0A7B2029, len: 4) // ") {\n"
        C11Buf.putIndent(&out, &cur)
        C11Buf.putW(&out, &cur, 0x72655F6C615F, len: 6)
        C11Buf.putW(&out, &cur, 0x67616C665F72, len: 6)
        C11Buf.putW(&out, &cur, 0x0A3B30203D20, len: 6)
        let etok: u32 = AstArena.nodeToken(ast, node)
        if etok > 0 && ((etok -% 1) as usize) < tokens.count {
            let eOffset: usize = tokenOffset(tokens[(etok -% 1) as usize])
            if eOffset < src.count && src[eOffset] != 95 {
                C11Buf.putIndent(&out, &cur)
                C11Buf.putW(&out, &cur, 0x745F3436746E69, len: 7)
                C11Buf.putB(&out, &cur, 32)
                C11Buf.putToken(src, tokens, etok -% 1, &out, &cur)
                C11Buf.putW(&out, &cur, 0x5F203D20, len: 4)
                C11Buf.putW(&out, &cur, 0x7272655F6C61, len: 6)
                C11Buf.putW(&out, &cur, 0x65646F635F, len: 5)
                C11Buf.putW(&out, &cur, 0x0A3B, len: 2)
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
        C11Raii.disarmExpr(src, tokens, ast, exprNode: rv, &cur)
        let hasRaii: bool = cur.count >= 64 && C11Raii.hasActive(cur, from: 0, to: cur[32] as usize)
        if hasRaii && rv != 0 {
            let rid: u32 = cur[2] +% 1
            cur[2] = rid
            C11Buf.putIndent(&out, &cur)
            C11Buf.putW(&out, &cur, 0x6F7475615F5F, len: 6) // "__auto"
            C11Buf.putW(&out, &cur, 0x20657079745F, len: 6) // "_type "
            C11Buf.putW(&out, &cur, 0x725F6C615F, len: 5) // "_al_r"
            C11Buf.putU32(&out, &cur, rid)
            C11Buf.putW(&out, &cur, 0x203D20, len: 3)
            C11ExprEmit.emitExpression(src, tokens, ast, extra, rv, &out, &cur)
            C11Buf.putW(&out, &cur, 0x0A3B, len: 2)
            C11Raii.emitCleanups(src, tokens, from: 0, to: cur[32] as usize, &out, &cur)
            C11Buf.putIndent(&out, &cur)
            C11Buf.putW(&out, &cur, 0x206E7275746572, len: 7)
            C11Buf.putW(&out, &cur, 0x725F6C615F, len: 5)
            C11Buf.putU32(&out, &cur, rid)
            C11Buf.putW(&out, &cur, 0x0A3B, len: 2)
            return
        }
        if hasRaii {
            C11Raii.emitCleanups(src, tokens, from: 0, to: cur[32] as usize, &out, &cur)
        }
        C11Buf.putIndent(&out, &cur)
        C11Buf.putW(&out, &cur, 0x6E7275746572, len: 6)
        if rv != 0 {
            C11Buf.putB(&out, &cur, 32)
            C11ExprEmit.emitExpression(src, tokens, ast, extra, rv, &out, &cur)
        }
        C11Buf.putW(&out, &cur, 0x0A3B, len: 2)
    }

    private static fun emitStatement(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ node: u32, tailReturn: bool, out: inout Span<u8>, cur: inout Span<u32>
    ) {
        let k: u32 = AstArena.nodeKind(ast, node)
        switch k {
            case 11, 12 { C11StmtEmit.emitLetStatement(src, tokens, ast, extra, node, &out, &cur) }
            case 13 {
                C11Buf.putIndent(&out, &cur)
                C11ExprEmit.emitExpression(src, tokens, ast, extra, AstArena.nodeA(ast, node), &out, &cur)
                C11StmtEmit.emitAssignOpcode(AstArena.nodeAux(ast, node), &out, &cur)
                C11ExprEmit.emitExpression(src, tokens, ast, extra, AstArena.nodeB(ast, node), &out, &cur)
                C11Buf.putW(&out, &cur, 0x0A3B, len: 2)
            }
            case 14 { C11StmtEmit.emitIf(src, tokens, ast, extra, node, tailReturn: tailReturn, &out, &cur) }
            case 15 { C11StmtEmit.emitSwitch(src, tokens, ast, extra, node, tailReturn: tailReturn, &out, &cur) }
            case 17 { C11StmtEmit.emitForRange(src, tokens, ast, extra, node, &out, &cur) }
            case 18 {
                C11Buf.putIndent(&out, &cur)
                C11Buf.putW(&out, &cur, 0x2820656C696877, len: 7)
                C11ExprEmit.emitUnparen(src, tokens, ast, extra, AstArena.nodeA(ast, node), &out, &cur)
                C11Buf.putW(&out, &cur, 0x0A7B2029, len: 4)
                C11StmtEmit.emitBlockBody(src, tokens, ast, extra, AstArena.nodeB(ast, node), tailReturn: false, &out, &cur)
                C11Buf.putIndent(&out, &cur)
                C11Buf.putW(&out, &cur, 0x0A7D, len: 2)
            }
            case 19 { C11StmtEmit.emitReturnWithRaii(src, tokens, ast, extra, rv: AstArena.nodeA(ast, node), &out, &cur) }
            case 20 {
                C11Buf.putIndent(&out, &cur)
                C11Buf.putW(&out, &cur, 0x0A3B6B61657262, len: 7)
            }
            case 21 {
                C11Buf.putIndent(&out, &cur)
                C11Buf.putW(&out, &cur, 0x65756E69746E6F63, len: 8)
                C11Buf.putW(&out, &cur, 0x0A3B, len: 2)
            }
            case 22 {
                let inner: u32 = AstArena.nodeA(ast, node)
                if tailReturn {
                    C11StmtEmit.emitReturnWithRaii(src, tokens, ast, extra, rv: inner, &out, &cur)
                    return
                }
                C11Raii.disarmExpr(src, tokens, ast, exprNode: inner, &cur)
                C11Buf.putIndent(&out, &cur)
                C11ExprEmit.emitExpression(src, tokens, ast, extra, inner, &out, &cur)
                C11Buf.putW(&out, &cur, 0x0A3B, len: 2)
                if AstArena.nodeKind(ast, inner) == AstKind.tryExpression() {
                    C11StmtEmit.emitTryCheck(&out, &cur)
                }
            }
            case 10 { C11StmtEmit.emitBlockBody(src, tokens, ast, extra, blk: node, tailReturn: tailReturn, &out, &cur) }
            case 24 { C11StmtEmit.emitThrow(src, tokens, ast, extra, node, &out, &cur) }
            case 25 { C11StmtEmit.emitDoCatch(src, tokens, ast, extra, node, tailReturn: tailReturn, &out, &cur) }
            default {}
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
        for i in 0..cnt {
            if off +% i < extra.count {
                C11StmtEmit.emitStatement(src, tokens, ast, extra, extra[off +% i], tailReturn: tailReturn && (i +% 1 == cnt), &out, &cur)
            }
        }
        C11Raii.exitScope(src, tokens, raiiMark: raiiMark, tailReturn: tailReturn, &out, &cur)
        if cur.count >= 2 && cur[1] > 0 { cur[1] -%= 1 }
    }
}

test "C11StmtEmit lowers empty and single-return block cleanly to C11" {
    let src: Span<u8> = b"42"
    var toks = Span<u64>(stack: 8)
    toks[0] = (0 as u64) | ((2 as u64) << 32) | ((3 as u64) << 56)
    var ast = Span<u32>(stack: 32)
    var extra = Span<u32>(stack: 16)
    var st = Span<u32>(stack: 8)
    AstArena.initializeState(&st)
    let litN: u32 = AstArena.alloc(&ast, &st, kind: AstKind.intLiteral(), aux: 0, tok: 0, a: 0, b: 0)
    let retN: u32 = AstArena.alloc(&ast, &st, kind: AstKind.returnStatement(), aux: 0, tok: 0, a: litN, b: 0)
    var items = Span<u32>(stack: 2)
    items[0] = retN
    let blk: u32 = AstArena.alloc(&ast, &st, kind: AstKind.block(), aux: 1, tok: 0, a: AstArena.commitList(&extra, &st, items, count: 1), b: 1)
    var out = Span<u8>(stack: 256)
    var cur = Span<u32>(stack: 4)
    C11StmtEmit.emitBlockBody(src, toks, ast, extra, blk, tailReturn: false, &out, &cur)
    expect(cur[0] >= 10)
}
