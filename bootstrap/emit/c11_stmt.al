// style:disable:file lint file_length -- C11 statement emitter including nested unsafe/block lowering
/// Pure-`al` Stage-1 C11 statement & block emitter over the flat SoA `AstArena` (SH3/SH6).
mod bootstrap.emit.c11_stmt

use bootstrap.ast.arena
use bootstrap.emit.c11_buf
use bootstrap.emit.c11_expr
use bootstrap.parser.cursor
use bootstrap.sema.symbols

/// Statement & block C11 code generator over `AstArena`.
pub struct C11StmtEmit {
    private static fun emitAssignOpcode(_ ak: u32, out: inout Span<u8>, cur: inout Span<u32>) {
        switch ak {
            case 47 { C11Buf.putW(inout out, inout cur, 0x203D20, len: 3) }
            case 79 { C11Buf.putW(inout out, inout cur, 0x203D2B20, len: 4) }
            case 80 { C11Buf.putW(inout out, inout cur, 0x203D2D20, len: 4) }
            case 81 { C11Buf.putW(inout out, inout cur, 0x203D2A20, len: 4) }
            case 82 { C11Buf.putW(inout out, inout cur, 0x203D7C20, len: 4) }
            case 83 { C11Buf.putW(inout out, inout cur, 0x203D2620, len: 4) }
            default { C11Buf.putW(inout out, inout cur, 0x203D5E20, len: 4) }
        }
    }

    private static fun emitIf(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ node: u32, tailReturn: bool, out: inout Span<u8>, cur: inout Span<u32>
    ) {
        let pair: usize = AstArena.nodeB(ast, node) as usize
        let thenBlock: u32 = pair < extra.count ? extra[pair] : 0
        let elseN: u32 = pair +% 1 < extra.count ? extra[pair +% 1] : 0
        C11Buf.putIndent(inout out, inout cur)
        C11Buf.putW(inout out, inout cur, 0x28206669, len: 4) // "if ("
        C11ExprEmit.emitUnparen(src, tokens, ast, extra, AstArena.nodeA(ast, node), inout out, inout cur)
        C11Buf.putW(inout out, inout cur, 0x0A7B2029, len: 4) // ") {\n"
        C11StmtEmit.emitBlockBody(src, tokens, ast, extra, thenBlock, tailReturn: tailReturn, inout out, inout cur)
        C11Buf.putIndent(inout out, inout cur)
        if elseN != 0 {
            C11Buf.putW(inout out, inout cur, 0x65736C65207D, len: 6) // "} else"
            if AstArena.nodeKind(ast, elseN) == AstKind.ifStatement() {
                C11Buf.putB(inout out, inout cur, 10)
                C11StmtEmit.emitIf(src, tokens, ast, extra, elseN, tailReturn: tailReturn, inout out, inout cur)
            } else {
                C11Buf.putW(inout out, inout cur, 0x0A7B20, len: 3)
                C11StmtEmit.emitBlockBody(src, tokens, ast, extra, elseN, tailReturn: tailReturn, inout out, inout cur)
                C11Buf.putIndent(inout out, inout cur)
                C11Buf.putW(inout out, inout cur, 0x0A7D, len: 2)
            }
        } else {
            C11Buf.putW(inout out, inout cur, 0x0A7D, len: 2)
        }
    }

    private static fun emitSwitch(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ node: u32, tailReturn: bool, out: inout Span<u8>, cur: inout Span<u32>
    ) {
        C11Buf.putIndent(inout out, inout cur)
        C11Buf.putW(inout out, inout cur, 0x28686374697773, len: 7) // "switch("
        C11ExprEmit.emitExpression(src, tokens, ast, extra, AstArena.nodeA(ast, node), inout out, inout cur)
        C11Buf.putW(inout out, inout cur, 0x0A7B2029, len: 4)
        let armOffset: usize = AstArena.nodeB(ast, node) as usize
        let armN: usize = AstArena.nodeAux(ast, node) as usize
        for i in 0..armN {
            if armOffset +% i >= extra.count {
                break
            }
            let arm: u32 = extra[armOffset +% i]
            let patternN: usize = AstArena.nodeAux(ast, arm) as usize
            let patternOffset: usize = AstArena.nodeA(ast, arm) as usize
            if patternN == 0 {
                C11Buf.putIndent(inout out, inout cur)
                C11Buf.putW(inout out, inout cur, 0x3A746C7561666564, len: 8)
                C11Buf.putW(inout out, inout cur, 0x0A7B20, len: 3)
            } else {
                for j in 0..patternN {
                    C11Buf.putIndent(inout out, inout cur)
                    C11Buf.putW(inout out, inout cur, 0x2065736163, len: 5)
                    if patternOffset +% j < extra.count {
                        C11ExprEmit.emitExpression(src, tokens, ast, extra, extra[patternOffset +% j], inout out, inout cur)
                    }
                    C11Buf.putW(inout out, inout cur, 0x0A3A, len: 2)
                }
                C11Buf.putIndent(inout out, inout cur)
                C11Buf.putW(inout out, inout cur, 0x0A7B, len: 2)
            }
            C11StmtEmit.emitBlockBody(
                src, tokens, ast, extra, AstArena.nodeB(ast, arm), tailReturn: tailReturn, inout out, inout cur
            )
            C11Buf.putIndent(inout out, inout cur)
            C11Buf.putW(inout out, inout cur, 0x61657262207D, len: 6)
            C11Buf.putW(inout out, inout cur, 0x0A3B6B, len: 3)
        }
        C11Buf.putIndent(inout out, inout cur)
        C11Buf.putW(inout out, inout cur, 0x0A7D, len: 2)
    }

    private static fun emitForRange(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ node: u32, out: inout Span<u8>, cur: inout Span<u32>
    ) {
        let ivarToken: u32 = AstArena.nodeToken(ast, node)
        let isIncl: bool = AstArena.nodeAux(ast, node) != 0
        let pair: usize = AstArena.nodeA(ast, node) as usize
        let lo: u32 = pair < extra.count ? extra[pair] : 0
        let hi: u32 = pair +% 1 < extra.count ? extra[pair +% 1] : 0
        let isWild: bool = (ivarToken as usize) < tokens.count && AstArena.tokenIsWord(src, tokens[ivarToken as usize], 95, len: 1)
        let wid: u32 = cur.count >= 3 ? cur[2] : 0
        if cur.count >= 3 {
            cur[2] = wid +% 1
        }
        C11Buf.putIndent(inout out, inout cur)
        C11Buf.putW(inout out, inout cur, 0x732820726F66, len: 6)
        C11Buf.putW(inout out, inout cur, 0x20745F657A69, len: 6)
        if isWild {
            C11Buf.putW(inout out, inout cur, 0x775F, len: 2)
            C11Buf.putU32(inout out, inout cur, wid)
        }
        else {
            C11Buf.putToken(src, tokens, ivarToken, inout out, inout cur)
        }
        C11Buf.putW(inout out, inout cur, 0x28203D20, len: 4)
        C11Buf.putW(inout out, inout cur, 0x2829745F657A6973, len: 8)
        C11ExprEmit.emitExpression(src, tokens, ast, extra, lo, inout out, inout cur)
        C11Buf.putW(inout out, inout cur, 0x203B29, len: 3)
        if isWild {
            C11Buf.putW(inout out, inout cur, 0x775F, len: 2)
            C11Buf.putU32(inout out, inout cur, wid)
        }
        else {
            C11Buf.putToken(src, tokens, ivarToken, inout out, inout cur)
        }
        if isIncl {
            C11Buf.putW(inout out, inout cur, 0x203D3C20, len: 4)
        }
        else {
            C11Buf.putW(inout out, inout cur, 0x203C20, len: 3)
        }
        C11Buf.putW(inout out, inout cur, 0x657A697328, len: 5)
        C11Buf.putW(inout out, inout cur, 0x2829745F, len: 4)
        C11ExprEmit.emitExpression(src, tokens, ast, extra, hi, inout out, inout cur)
        C11Buf.putW(inout out, inout cur, 0x2B2B203B29, len: 5)
        if isWild {
            C11Buf.putW(inout out, inout cur, 0x775F, len: 2)
            C11Buf.putU32(inout out, inout cur, wid)
        }
        else {
            C11Buf.putToken(src, tokens, ivarToken, inout out, inout cur)
        }
        C11Buf.putW(inout out, inout cur, 0x0A7B2029, len: 4)
        C11StmtEmit.emitBlockBody(src, tokens, ast, extra, AstArena.nodeB(ast, node), tailReturn: false, inout out, inout cur)
        C11Buf.putIndent(inout out, inout cur)
        C11Buf.putW(inout out, inout cur, 0x0A7D, len: 2)
    }

    private static fun emitLetStatement(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ node: u32, out: inout Span<u8>, cur: inout Span<u32>
    ) {
        let typeNode: u32 = AstArena.nodeA(ast, node)
        let nt: u32 = AstArena.nodeToken(ast, node)
        C11Buf.putIndent(inout out, inout cur)
        let ty: u32 = typeNode != 0
        ? C11Buf.putTypeNode(src, tokens, ast, typeNode, inout out, inout cur)
        : SemaTy.typeU64()
        if typeNode == 0 {
            C11Buf.putCType(inout out, inout cur, SemaTy.typeU64())
        }
        if ty == SemaTy.typeUser() && typeNode != 0 && cur.count >= 32 {
            let ln: usize = cur[6] as usize
            if ln < 12 {
                cur[8 +% (ln *% 2)] = nt
                cur[8 +% (ln *% 2) +% 1] = AstArena.nodeToken(ast, typeNode)
                cur[6] = (ln +% 1) as u32
            }
        }
        C11Buf.putB(inout out, inout cur, 32)
        C11Buf.putToken(src, tokens, nt, inout out, inout cur)
        C11Buf.putW(inout out, inout cur, 0x203D20, len: 3)
        C11ExprEmit.emitExpression(src, tokens, ast, extra, AstArena.nodeB(ast, node), inout out, inout cur)
        C11Buf.putW(inout out, inout cur, 0x0A3B, len: 2)
        if AstArena.nodeKind(ast, AstArena.nodeB(ast, node)) == AstKind.tryExpression() {
            C11StmtEmit.emitTryCheck(inout out, inout cur)
        }
        if (nt as usize) < tokens.count {
            let toff: usize = tokenOffset(tokens[nt as usize])
            if toff < src.count && src[toff] == 95 {
                C11Buf.putIndent(inout out, inout cur)
                C11Buf.putW(inout out, inout cur, 0x2964696F7628, len: 6)
                C11Buf.putToken(src, tokens, nt, inout out, inout cur)
                C11Buf.putW(inout out, inout cur, 0x0A3B, len: 2)
            }
        }
    }

    private static fun emitErrorReturn(out: inout Span<u8>, cur: inout Span<u32>) {
        // Inside `do { ... } catch` (cur[30] > 0) jump to catch label; otherwise return from function.
        if cur.count >= 32 && cur[30] > 0 {
            C11Buf.putW(inout out, inout cur, 0x6F746F67, len: 4) // "goto"
            C11Buf.putW(inout out, inout cur, 0x635F6C615F20, len: 6) // " _al_c"
            C11Buf.putU32(inout out, inout cur, cur[30])
            C11Buf.putW(inout out, inout cur, 0x0A3B, len: 2)
            return
        }
        if cur.count >= 32 && cur[31] != 0 {
            C11Buf.putW(inout out, inout cur, 0x6E7275746572, len: 6)
            C11Buf.putW(inout out, inout cur, 0x0A3B, len: 2)
        } else {
            C11Buf.putW(inout out, inout cur, 0x206E7275746572, len: 7)
            C11Buf.putW(inout out, inout cur, 0x0A3B30, len: 3)
        }
    }

    private static fun emitTryCheck(out: inout Span<u8>, cur: inout Span<u32>) {
        C11Buf.putIndent(inout out, inout cur)
        C11Buf.putW(inout out, inout cur, 0x28206669, len: 4) // "if ("
        C11Buf.putW(inout out, inout cur, 0x72655F6C615F, len: 6) // "_al_er"
        C11Buf.putW(inout out, inout cur, 0x67616C665F72, len: 6) // "r_flag"
        C11Buf.putW(inout out, inout cur, 0x207B2029, len: 4) // ") { "
        C11StmtEmit.emitErrorReturn(inout out, inout cur)
        C11Buf.putIndent(inout out, inout cur)
        C11Buf.putW(inout out, inout cur, 0x0A7D, len: 2)
    }

    private static fun emitThrow(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ node: u32, out: inout Span<u8>, cur: inout Span<u32>
    ) {
        C11Buf.putIndent(inout out, inout cur)
        C11Buf.putW(inout out, inout cur, 0x72655F6C615F, len: 6) // "_al_er"
        C11Buf.putW(inout out, inout cur, 0x65646F635F72, len: 6) // "r_code"
        C11Buf.putW(inout out, inout cur, 0x6928203D20, len: 5) // " = (i"
        C11Buf.putW(inout out, inout cur, 0x745F3436746E, len: 6) // "nt64_t"
        C11Buf.putW(inout out, inout cur, 0x2829, len: 2)
        C11ExprEmit.emitExpression(src, tokens, ast, extra, AstArena.nodeA(ast, node), inout out, inout cur)
        C11Buf.putW(inout out, inout cur, 0x5F203B29, len: 4) // "); _"
        C11Buf.putW(inout out, inout cur, 0x7272655F6C61, len: 6) // "al_err"
        C11Buf.putW(inout out, inout cur, 0x67616C665F, len: 5) // "_flag"
        C11Buf.putW(inout out, inout cur, 0x203B31203D20, len: 6) // " = 1; "
        C11StmtEmit.emitErrorReturn(inout out, inout cur)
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
        C11Buf.putIndent(inout out, inout cur)
        C11Buf.putW(inout out, inout cur, 0x72655F6C615F, len: 6)
        C11Buf.putW(inout out, inout cur, 0x67616C665F72, len: 6)
        C11Buf.putW(inout out, inout cur, 0x0A3B30203D20, len: 6) // " = 0;\n"
        C11StmtEmit.emitBlockBody(src, tokens, ast, extra, AstArena.nodeA(ast, node), tailReturn: tailReturn, inout out, inout cur)
        if cur.count >= 32 {
            cur[30] = previousCatch
        }
        C11Buf.putIndent(inout out, inout cur)
        C11Buf.putW(inout out, inout cur, 0x635F6C615F, len: 5) // "_al_c"
        C11Buf.putU32(inout out, inout cur, cid)
        C11Buf.putW(inout out, inout cur, 0x6669203B3A, len: 5) // ":; if"
        C11Buf.putW(inout out, inout cur, 0x615F2820, len: 4) // " (_a"
        C11Buf.putW(inout out, inout cur, 0x7272655F6C, len: 5) // "l_err"
        C11Buf.putW(inout out, inout cur, 0x67616C665F, len: 5) // "_flag"
        C11Buf.putW(inout out, inout cur, 0x0A7B2029, len: 4) // ") {\n"
        C11Buf.putIndent(inout out, inout cur)
        C11Buf.putW(inout out, inout cur, 0x72655F6C615F, len: 6)
        C11Buf.putW(inout out, inout cur, 0x67616C665F72, len: 6)
        C11Buf.putW(inout out, inout cur, 0x0A3B30203D20, len: 6)
        let etok: u32 = AstArena.nodeToken(ast, node)
        if etok > 0 && ((etok -% 1) as usize) < tokens.count {
            let eOffset: usize = tokenOffset(tokens[(etok -% 1) as usize])
            if eOffset < src.count && src[eOffset] != 95 {
                C11Buf.putIndent(inout out, inout cur)
                C11Buf.putW(inout out, inout cur, 0x745F3436746E69, len: 7)
                C11Buf.putB(inout out, inout cur, 32)
                C11Buf.putToken(src, tokens, etok -% 1, inout out, inout cur)
                C11Buf.putW(inout out, inout cur, 0x5F203D20, len: 4)
                C11Buf.putW(inout out, inout cur, 0x7272655F6C61, len: 6)
                C11Buf.putW(inout out, inout cur, 0x65646F635F, len: 5)
                C11Buf.putW(inout out, inout cur, 0x0A3B, len: 2)
            }
        }
        C11StmtEmit.emitBlockBody(src, tokens, ast, extra, AstArena.nodeB(ast, node), tailReturn: tailReturn, inout out, inout cur)
        C11Buf.putIndent(inout out, inout cur)
        C11Buf.putW(inout out, inout cur, 0x0A7D, len: 2)
    }

    private static fun emitStatement(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ node: u32, tailReturn: bool, out: inout Span<u8>, cur: inout Span<u32>
    ) {
        let k: u32 = AstArena.nodeKind(ast, node)
        switch k {
            case 11, 12 { C11StmtEmit.emitLetStatement(src, tokens, ast, extra, node, inout out, inout cur) }
            case 13 {
                C11Buf.putIndent(inout out, inout cur)
                C11ExprEmit.emitExpression(src, tokens, ast, extra, AstArena.nodeA(ast, node), inout out, inout cur)
                C11StmtEmit.emitAssignOpcode(AstArena.nodeAux(ast, node), inout out, inout cur)
                C11ExprEmit.emitExpression(src, tokens, ast, extra, AstArena.nodeB(ast, node), inout out, inout cur)
                C11Buf.putW(inout out, inout cur, 0x0A3B, len: 2)
            }
            case 14 { C11StmtEmit.emitIf(src, tokens, ast, extra, node, tailReturn: tailReturn, inout out, inout cur) }
            case 15 { C11StmtEmit.emitSwitch(src, tokens, ast, extra, node, tailReturn: tailReturn, inout out, inout cur) }
            case 17 { C11StmtEmit.emitForRange(src, tokens, ast, extra, node, inout out, inout cur) }
            case 18 {
                C11Buf.putIndent(inout out, inout cur)
                C11Buf.putW(inout out, inout cur, 0x2820656C696877, len: 7)
                C11ExprEmit.emitUnparen(src, tokens, ast, extra, AstArena.nodeA(ast, node), inout out, inout cur)
                C11Buf.putW(inout out, inout cur, 0x0A7B2029, len: 4)
                C11StmtEmit.emitBlockBody(src, tokens, ast, extra, AstArena.nodeB(ast, node), tailReturn: false, inout out, inout cur)
                C11Buf.putIndent(inout out, inout cur)
                C11Buf.putW(inout out, inout cur, 0x0A7D, len: 2)
            }
            case 19 {
                C11Buf.putIndent(inout out, inout cur)
                C11Buf.putW(inout out, inout cur, 0x6E7275746572, len: 6)
                let rv: u32 = AstArena.nodeA(ast, node)
                if rv != 0 {
                    C11Buf.putB(inout out, inout cur, 32)
                    C11ExprEmit.emitExpression(src, tokens, ast, extra, rv, inout out, inout cur)
                }
                C11Buf.putW(inout out, inout cur, 0x0A3B, len: 2)
            }
            case 20 {
                C11Buf.putIndent(inout out, inout cur)
                C11Buf.putW(inout out, inout cur, 0x0A3B6B61657262, len: 7)
            }
            case 21 {
                C11Buf.putIndent(inout out, inout cur)
                C11Buf.putW(inout out, inout cur, 0x65756E69746E6F63, len: 8)
                C11Buf.putW(inout out, inout cur, 0x0A3B, len: 2)
            }
            case 22 {
                let inner: u32 = AstArena.nodeA(ast, node)
                C11Buf.putIndent(inout out, inout cur)
                if tailReturn {
                    C11Buf.putW(inout out, inout cur, 0x206E7275746572, len: 7)
                }
                C11ExprEmit.emitExpression(src, tokens, ast, extra, inner, inout out, inout cur)
                C11Buf.putW(inout out, inout cur, 0x0A3B, len: 2)
                if !tailReturn && AstArena.nodeKind(ast, inner) == AstKind.tryExpression() {
                    C11StmtEmit.emitTryCheck(inout out, inout cur)
                }
            }
            case 10 { C11StmtEmit.emitBlockBody(src, tokens, ast, extra, blk: node, tailReturn: tailReturn, inout out, inout cur) }
            case 24 { C11StmtEmit.emitThrow(src, tokens, ast, extra, node, inout out, inout cur) }
            case 25 { C11StmtEmit.emitDoCatch(src, tokens, ast, extra, node, tailReturn: tailReturn, inout out, inout cur) }
            default {}
        }
    }

    /// Emits all statements in block `blk`, turning the final expression into `return` when `tail_ret` is true.
    pub static fun emitBlockBody(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        blk: u32, tailReturn: bool, out: inout Span<u8>, cur: inout Span<u32>
    ) {
        if blk == 0 {
            return
        }
        if cur.count >= 2 {
            cur[1] = cur[1] +% 1
        }
        let off: usize = AstArena.nodeA(ast, blk) as usize
        let cnt: usize = AstArena.nodeB(ast, blk) as usize
        for i in 0..cnt {
            if off +% i < extra.count {
                let isLast: bool = tailReturn && (i +% 1 == cnt)
                C11StmtEmit.emitStatement(src, tokens, ast, extra, extra[off +% i], tailReturn: isLast, inout out, inout cur)
            }
        }
        if cur.count >= 2 && cur[1] > 0 {
            cur[1] = cur[1] -% 1
        }
    }
}
