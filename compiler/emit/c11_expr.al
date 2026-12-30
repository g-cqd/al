/// `al` Stage-1 C11 expression emitter over the flat SoA `AstArena` (SH3).
///
/// Emits all expressions in the `bootstrap/` language subset into strict `-std=c11 -Wall -Wextra -Werror`
/// C11: literals, identifiers, `Span` indexing (`s.ptr[i]`), `.count`, `Struct.fn` -> `Struct__fn`,
/// `StackBuf.alloc*` compound literals, casts, unary/binary/wrapping ops, and ternary `?:`.
proven mod compiler.emit.c11_expr

use compiler.emit.c11_expr_ops
use compiler.emit.c11_opt_wrap

use compiler.ast.arena
use compiler.emit.c11_buf
use compiler.emit.c11_prop
use compiler.emit.c11_raii
use compiler.parser.cursor
use compiler.sema.symbols
use compiler.sema.symbols_ty
use compiler.verify.target_facts

/// Expression-level C11 code generator over `AstArena` nodes.
pub struct C11ExprEmit {
    private static fun emitStackbufCall(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, methodToken: u32, argumentOffset: u32, out: inout Span<u8>, cur: inout Span<u32>) {
        let mtok: u64 = (methodToken as usize) < tokens.count ? tokens[methodToken as usize] : 0
        var spanType: u32 = SemaTy.typeSpanU8
        var elementType: u32 = SemaTy.typeU8
        if tokenLength(mtok) == 9 {
            let is64: bool = (tokenOffset(mtok) +% 8) < src.count && src[tokenOffset(mtok) +% 8] == 52
            spanType = is64 ? SemaTy.typeSpanU64 : SemaTy.typeSpanU32
            elementType = is64 ? SemaTy.typeU64 : SemaTy.typeU32
        }
        let countExpression: u32 = AstArena.nodeA(ast, (argumentOffset as usize) < extra.count ? extra[argumentOffset as usize] : 0)
        C11Buf.putB(&out, &cur, '(')
        C11Buf.putCType(&out, &cur, spanType)
        C11ExprOps.putBytes(b"){ (", &out, &cur)
        C11Buf.putCType(&out, &cur, elementType)
        C11Buf.putB(&out, &cur, '[')
        C11ExprEmit.emitExpression(src, tokens, ast, extra, countExpression, &out, &cur)
        C11ExprOps.putBytes(b"]){0}, (size_t)(", &out, &cur)
        C11ExprEmit.emitExpression(src, tokens, ast, extra, countExpression, &out, &cur)
        C11ExprOps.putBytes(b") }", &out, &cur)
    }

    private static fun emitStructCtorNamed(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, typeToken: u32, argumentOffset: u32, argc: usize, out: inout Span<u8>, cur: inout Span<u32>) {
        C11ExprOps.putBytes(b"__extension__ ({ ", &out, &cur)
        C11Buf.putToken(src, tokens, typeToken, &out, &cur)
        C11ExprOps.putBytes(b" _d = _al_def_", &out, &cur)
        C11Buf.putToken(src, tokens, typeToken, &out, &cur)
        C11ExprOps.putBytes(b"(); ", &out, &cur)
        for i in 0..argc {
            if (argumentOffset as usize) +% i < extra.count {
                let an: u32 = extra[(argumentOffset as usize) +% i]
                let lbl: u32 = AstArena.nodeToken(ast, an)
                if lbl > 0 { C11ExprOps.putBytes(b"_d.", &out, &cur)
                    C11Buf.putToken(src, tokens, lbl -% 1, &out, &cur)
                    C11ExprOps.putBytes(b" = ", &out, &cur)
                    C11ExprEmit.emitExpression(src, tokens, ast, extra, AstArena.nodeA(ast, an), &out, &cur)
                    C11ExprOps.putBytes(b"; ", &out, &cur) }
            }
        }
        C11ExprOps.putBytes(b"_d; })", &out, &cur)
    }
    private static fun emitStructCtor(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, typeToken: u32, argumentOffset: u32, argc: usize, out: inout Span<u8>, cur: inout Span<u32>) {
        if argc == 0 { C11ExprOps.putBytes(b"_al_def_", &out, &cur)
            C11Buf.putToken(src, tokens, typeToken, &out, &cur)
            C11ExprOps.putBytes(b"()", &out, &cur)
            return }
        var hasNamed = false
        for j in 0..argc { if (argumentOffset as usize) +% j < extra.count && AstArena.nodeToken(ast, extra[(argumentOffset as usize) +% j]) > 0 { hasNamed = true } }
        if hasNamed { C11ExprEmit.emitStructCtorNamed(src, tokens, ast, extra, typeToken: typeToken, argumentOffset: argumentOffset, argc: argc, &out, &cur)
            return }
        C11Buf.putB(&out, &cur, 40)
        C11Buf.putToken(src, tokens, typeToken, &out, &cur)
        C11ExprOps.putBytes(b"){ ", &out, &cur)
        for i in 0..argc { if i > 0 { C11ExprOps.putBytes(b", ", &out, &cur) }
            if (argumentOffset as usize) +% i < extra.count { C11ExprEmit.emitExpression(src, tokens, ast, extra, AstArena.nodeA(ast, extra[(argumentOffset as usize) +% i]), &out, &cur) } }
        C11ExprOps.putBytes(b" }", &out, &cur)
    }

    private static fun hasLocalTag(_ src: Span<u8>, _ tokens: Span<u64>, varTok: u32, tag: u32, _ cur: Span<u32>) -> bool {
        if cur.count < 32 || (varTok as usize) >= tokens.count { return false }
        let vh: u64 = AstArena.tokenHash(src, tokens[varTok as usize])
        for i in 0..(cur[6] as usize) {
            let slot: usize = 8 +% (i *% 2)
            if slot +% 1 < cur.count && cur[slot +% 1] == tag && (cur[slot] as usize) < tokens.count && AstArena.tokenHash(src, tokens[cur[slot] as usize]) == vh { return true }
        }
        false
    }
    private static fun emitCallArgItem(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, an: u32, out: inout Span<u8>, cur: inout Span<u32>) {
        let av: u32 = AstArena.nodeA(ast, an)
        if AstArena.nodeAux(ast, an) != 0 && AstArena.nodeKind(ast, av) == AstKind.ident {
            let vt: u32 = AstArena.nodeToken(ast, av)
            if C11ExprEmit.hasLocalTag(src, tokens, varTok: vt, tag: 0xC000_0002, cur) { C11Buf.putToken(src, tokens, vt, &out, &cur)
                return }
            if C11ExprEmit.hasLocalTag(src, tokens, varTok: vt, tag: 0xC000_0004, cur) { C11Buf.putB(&out, &cur, 38)
                C11Buf.putToken(src, tokens, vt, &out, &cur)
                return }
        }
        C11ExprEmit.emitExpression(src, tokens, ast, extra, av, &out, &cur)
    }
    private static fun emitCallArgumentsTail(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, argumentOffset: u32, argc: usize, hasFirst: bool, out: inout Span<u8>, cur: inout Span<u32>) {
        for i in 0..argc { if hasFirst || i > 0 { C11Buf.putW(&out, &cur, 0x202C, len: 2) }
            if (argumentOffset as usize) +% i < extra.count { C11ExprEmit.emitCallArgItem(src, tokens, ast, extra, an: extra[(argumentOffset as usize) +% i], &out, &cur) } }
        C11Buf.putB(&out, &cur, 41)
    }
    private static fun emitHeapOrMappedCall(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, countExpr: u32, ek: u32, isMapped: bool, out: inout Span<u8>, cur: inout Span<u32>) {
        C11ExprOps.putBytes(isMapped ? (ek == 2 ? b"HeapBuf__mmap_u64(" : b"HeapBuf__mmap(") : (ek == 2 ? b"HeapBuf__alloc_u64(" : (ek == 1 ? b"HeapBuf__alloc_u32(" : b"HeapBuf__alloc(")), &out, &cur)
        C11ExprEmit.emitExpression(src, tokens, ast, extra, countExpr, &out, &cur)
        C11Buf.putB(&out, &cur, 41)
    }
    private static fun spanPtrElemKind(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, etok: u32, ptrExpr: u32) -> u32 {
        if etok != 0 && (etok as usize) < tokens.count && tokenKind(tokens[etok as usize]) != 35 { return C11ExprOps.c11SpanElemKind(src, tokens, etok: etok) }
        if AstArena.nodeKind(ast, ptrExpr) == AstKind.castExpression { let pty: u32 = SemaTable.resolveType(src, tokens, ast, AstArena.nodeB(ast, ptrExpr))
            return (pty == 32 || pty == 34) ? 2 : ((pty == 31 || pty == 33) ? 1 : 0) }
        0
    }
    private static fun emitStructSpanStackInit(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, etok: u32, countExpr: u32, out: inout Span<u8>, cur: inout Span<u32>) { C11ExprOps.putBytes(b"(al_span_u8){ (uint8_t *)(", &out, &cur)
        C11Buf.putToken(src, tokens, etok, &out, &cur)
        C11Buf.putB(&out, &cur, '[')
        C11ExprEmit.emitExpression(src, tokens, ast, extra, countExpr, &out, &cur)
        C11ExprOps.putBytes(b"]){0}, (size_t)(", &out, &cur)
        C11ExprEmit.emitExpression(src, tokens, ast, extra, countExpr, &out, &cur)
        C11ExprOps.putBytes(b") }", &out, &cur) }
    private static fun emitSpanPtrInit(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, etok: u32, countExpr: u32, lenExpr: u32, out: inout Span<u8>, cur: inout Span<u32>) {
        let ek: u32 = C11ExprEmit.spanPtrElemKind(src, tokens, ast, etok: etok, ptrExpr: countExpr)
        C11ExprOps.putBytes(ek == 2 ? b"((al_span_u64){ (uint64_t *)(uintptr_t)(" : (ek == 1 ? b"((al_span_u32){ (uint32_t *)(uintptr_t)(" : b"((al_span_u8){ (uint8_t *)(uintptr_t)("), &out, &cur)
        C11ExprEmit.emitExpression(src, tokens, ast, extra, countExpr, &out, &cur)
        C11ExprOps.putBytes(b"), (size_t)(", &out, &cur)
        C11ExprEmit.emitExpression(src, tokens, ast, extra, lenExpr, &out, &cur)
        C11ExprOps.putBytes(b") })", &out, &cur)
    }
    private static fun emitSpanCtorCall(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, node: u32, forceHeap: bool, out: inout Span<u8>, cur: inout Span<u32>) {
        let argOff = AstArena.nodeB(ast, node) as usize
        let argWrap: u32 = argOff < extra.count ? extra[argOff] : 0
        let countExpr: u32 = AstArena.nodeA(ast, argWrap)
        let etok: u32 = AstArena.nodeToken(ast, node)
        if !forceHeap && AstArena.nodeAux(ast, node) == 2 && argOff +% 1 < extra.count { C11ExprEmit.emitSpanPtrInit(src, tokens, ast, extra, etok: etok, countExpr: countExpr, lenExpr: AstArena.nodeA(ast, extra[argOff +% 1]), &out, &cur)
            return }
        let mode: u32 = C11ExprOps.spanCtorMode(src, tokens, ast, rawLbl: AstArena.nodeToken(ast, argWrap), countExpr: countExpr, forceHeap: forceHeap)
        if mode == 0 && C11ExprOps.isUpperSpanElemTok(src, tokens, etok: etok) { C11ExprEmit.emitStructSpanStackInit(src, tokens, ast, extra, etok: etok, countExpr: countExpr, &out, &cur)
            return }
        let ek: u32 = C11ExprOps.c11SpanElemKind(src, tokens, etok: etok)
        if mode != 0 { C11ExprEmit.emitHeapOrMappedCall(src, tokens, ast, extra, countExpr: countExpr, ek: ek == 3 ? 2 : ek, isMapped: mode == 2, &out, &cur)
            return }
        C11Buf.putB(&out, &cur, 40)
        C11Buf.putCType(&out, &cur, C11OptWrap.spanSemaTy(ek))
        C11ExprOps.putBytes(b"){ (", &out, &cur)
        C11Buf.putCType(&out, &cur, C11OptWrap.spanElemSemaTy(ek))
        C11Buf.putB(&out, &cur, 91)
        C11ExprEmit.emitExpression(src, tokens, ast, extra, countExpr, &out, &cur)
        C11ExprOps.putBytes(b"]){0}, (size_t)(", &out, &cur)
        C11ExprEmit.emitExpression(src, tokens, ast, extra, countExpr, &out, &cur)
        C11ExprOps.putBytes(b") }", &out, &cur)
    }
    private static fun tryEmitRawBufGeneric(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, node: u32, base: u32, mtok: u32, argumentOffset: u32, argc: usize, out: inout Span<u8>, cur: inout Span<u32>) -> bool {
        let etok: u32 = AstArena.nodeToken(ast, node)
        let btok: u32 = AstArena.nodeToken(ast, base)
        if etok == 0 || (btok as usize) >= tokens.count || !AstArena.tokenIsLongWord(src, tokens[btok as usize], 0x6152656661736E55, 0x72656666754277, len: 15) { return false }
        let mt: u64 = tokens[mtok as usize]
        let isMk: bool = AstArena.tokenIsWord(src, mt, 0x6E617053656B616D, len: 8)
        if !isMk && !AstArena.tokenIsWord(src, mt, 0x64616F6C, len: 4) && !AstArena.tokenIsWord(src, mt, 0x65726F7473, len: 5) { return false }
        C11ExprEmit.emitExpression(src, tokens, ast, extra, base, &out, &cur)
        C11Buf.putW(&out, &cur, 0x5F5F, len: 2)
        C11Buf.putToken(src, tokens, mtok, &out, &cur)
        C11ExprOps.putRawBufElemSuffix(isMk: isMk, ek: C11ExprOps.c11SpanElemKind(src, tokens, etok: etok), &out, &cur)
        C11Buf.putB(&out, &cur, 40)
        C11ExprEmit.emitCallArgumentsTail(src, tokens, ast, extra, argumentOffset: argumentOffset, argc: argc, hasFirst: false, &out, &cur)
        true
    }
    private static fun tryEmitModernMemberCall(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, node: u32, base: u32, mtok: u32, argumentOffset: u32, argc: usize, out: inout Span<u8>, cur: inout Span<u32>) -> bool {
        if (mtok as usize) >= tokens.count { return false }
        let mt: u64 = tokens[mtok as usize]
        if argc == 0 && AstArena.tokenIsLongWord(src, mt, 0x61636F6C6C616564, 0x6574, len: 10) {
            C11Raii.emitDeallocPrefix(isIdent: AstArena.nodeKind(ast, base) == AstKind.ident, &out, &cur)
            C11ExprEmit.emitExpression(src, tokens, ast, extra, base, &out, &cur)
            C11Buf.putB(&out, &cur, 41)
            return true
        }
        if AstArena.nodeKind(ast, base) != AstKind.ident { return false }
        let btok: u32 = AstArena.nodeToken(ast, base)
        if (btok as usize) < tokens.count && AstArena.tokenIsWord(src, tokens[btok as usize], 0x6E617053, len: 4) && AstArena.tokenIsWord(src, mt, 0x657461636F6C6C61, len: 8) {
            C11ExprEmit.emitSpanCtorCall(src, tokens, ast, extra, node: node, forceHeap: true, &out, &cur)
            return true
        }
        C11ExprEmit.tryEmitRawBufGeneric(src, tokens, ast, extra, node: node, base: base, mtok: mtok, argumentOffset: argumentOffset, argc: argc, &out, &cur)
    }

    private static fun emitCall(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ node: u32, out: inout Span<u8>, cur: inout Span<u32>) {
        let callee: u32 = AstArena.nodeA(ast, node)
        let argumentOffset: u32 = AstArena.nodeB(ast, node)
        let argc = AstArena.nodeAux(ast, node) as usize
        if C11ExprOps.isUpperIdentifier(src, tokens, ast, callee) {
            let ct: u32 = AstArena.nodeToken(ast, callee)
            if (ct as usize) < tokens.count && AstArena.tokenIsWord(src, tokens[ct as usize], 0x6E617053, len: 4) { C11ExprEmit.emitSpanCtorCall(src, tokens, ast, extra, node: node, forceHeap: false, &out, &cur)
                return }
            C11ExprEmit.emitStructCtor(src, tokens, ast, extra, typeToken: ct, argumentOffset: argumentOffset, argc: argc, &out, &cur)
            return
        }
        if AstArena.nodeKind(ast, callee) == AstKind.member {
            let base: u32 = AstArena.nodeA(ast, callee)
            let mtok: u32 = AstArena.nodeToken(ast, callee)
            if C11ExprEmit.tryEmitModernMemberCall(src, tokens, ast, extra, node: node, base: base, mtok: mtok, argumentOffset: argumentOffset, argc: argc, &out, &cur) { return }
            if C11ExprOps.isStackbufIdentifier(src, tokens, ast, base) { C11ExprEmit.emitStackbufCall(src, tokens, ast, extra, methodToken: mtok, argumentOffset: argumentOffset, &out, &cur)
                return }
            if C11ExprOps.isSelfIdentifier(src, tokens, ast, base) && cur.count >= 6 && cur[4] != 0xFFFF_FFFF {
                C11Buf.putToken(src, tokens, cur[4], &out, &cur)
                C11Buf.putW(&out, &cur, 0x5F5F, len: 2)
                C11Buf.putToken(src, tokens, mtok, &out, &cur)
                C11Buf.putW(&out, &cur, 0x666C657328, len: 5)
                C11ExprEmit.emitCallArgumentsTail(src, tokens, ast, extra, argumentOffset: argumentOffset, argc: argc, hasFirst: true, &out, &cur)
                return
            }
            if AstArena.nodeKind(ast, base) == AstKind.ident {
                let vtok: u32 = AstArena.nodeToken(ast, base)
                let stateType: u32 = C11ExprOps.lookupLocalStruct(src, tokens, cur, vtok)
                if stateType != 0xFFFF_FFFF {
                    C11Buf.putToken(src, tokens, stateType, &out, &cur)
                    C11Buf.putW(&out, &cur, 0x5F5F, len: 2)
                    C11Buf.putToken(src, tokens, mtok, &out, &cur)
                    C11Buf.putW(&out, &cur, 0x2628, len: 2)
                    C11Buf.putToken(src, tokens, vtok, &out, &cur)
                    C11ExprEmit.emitCallArgumentsTail(src, tokens, ast, extra, argumentOffset: argumentOffset, argc: argc, hasFirst: true, &out, &cur)
                    return
                }
            }
            C11ExprEmit.emitExpression(src, tokens, ast, extra, base, &out, &cur)
            C11Buf.putW(&out, &cur, 0x5F5F, len: 2)
            C11Buf.putToken(src, tokens, mtok, &out, &cur)
        } else { C11ExprEmit.emitExpression(src, tokens, ast, extra, callee, &out, &cur) }
        C11Buf.putB(&out, &cur, 40)
        C11ExprEmit.emitCallArgumentsTail(src, tokens, ast, extra, argumentOffset: argumentOffset, argc: argc, hasFirst: false, &out, &cur)
    }

    private static fun emitUnary(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ node: u32, out: inout Span<u8>, cur: inout Span<u32>) {
        let op: u32 = AstArena.nodeAux(ast, node)
        if op == 99 { C11ExprEmit.emitExpression(src, tokens, ast, extra, AstArena.nodeA(ast, node), &out, &cur)
            return }
        if op == 98 {
            C11ExprOps.putBytes(b"__extension__ ({ _al_err_flag = 0; int64_t _tqv = (int64_t)(", &out, &cur)
            C11ExprEmit.emitExpression(src, tokens, ast, extra, AstArena.nodeA(ast, node), &out, &cur)
            C11ExprOps.putBytes(b"); _al_err_flag ? AL_OPT_NONE : AL_OPT_SOME(_tqv); })", &out, &cur)
            return
        }
        C11Buf.putB(&out, &cur, 40)
        C11Buf.putB(&out, &cur, op == 54 ? 42 : (op == 53 ? 45 : (op == 70 ? 126 : 33)))
        C11ExprEmit.emitExpression(src, tokens, ast, extra, AstArena.nodeA(ast, node), &out, &cur)
        C11Buf.putB(&out, &cur, 41)
    }

    private static fun emitCoalesce(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, lhs: u32, rhs: u32, out: inout Span<u8>, cur: inout Span<u32>) {
        let isOpt: bool = C11OptWrap.isOptI64Node(src, tokens, ast, cur, node: lhs)
        C11ExprOps.putBytes(isOpt ? b"((" : b"(((", &out, &cur)
        C11ExprEmit.emitExpression(src, tokens, ast, extra, lhs, &out, &cur)
        C11ExprOps.putBytes(isOpt ? b").has ? (" : b") != 0) ? (", &out, &cur)
        C11ExprEmit.emitExpression(src, tokens, ast, extra, lhs, &out, &cur)
        C11ExprOps.putBytes(isOpt ? b").val : (" : b") : (", &out, &cur)
        C11ExprEmit.emitExpression(src, tokens, ast, extra, rhs, &out, &cur)
        C11ExprOps.putBytes(b"))", &out, &cur)
    }
    private static fun tryEmitSpecialBinary(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, op: u32, lhs: u32, rhs: u32, out: inout Span<u8>, cur: inout Span<u32>) -> bool {
        if op == 78 { C11ExprEmit.emitCoalesce(src, tokens, ast, extra, lhs: lhs, rhs: rhs, &out, &cur)
            return true }
        if op >= 57 && op <= 59 {
            C11OptWrap.emitWrapPrefix(op, &out, &cur)
            C11ExprEmit.emitExpression(src, tokens, ast, extra, lhs, &out, &cur)
            C11ExprOps.putBytes(b", ", &out, &cur)
            C11ExprEmit.emitExpression(src, tokens, ast, extra, rhs, &out, &cur)
            C11Buf.putB(&out, &cur, ')')
            return true
        }
        if (op == 48 || op == 49) && C11OptWrap.isOptNilCmp(src, tokens, ast, cur, lhs: lhs, rhs: rhs) {
            C11ExprOps.putBytes(op == 48 ? b"(!(" : b"(!!(", &out, &cur)
            C11ExprEmit.emitExpression(src, tokens, ast, extra, C11OptWrap.isOptI64Node(src, tokens, ast, cur, node: lhs) ? lhs : rhs, &out, &cur)
            C11ExprOps.putBytes(b").has)", &out, &cur)
            return true
        }
        false
    }
    private static fun emitBinary(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ node: u32, out: inout Span<u8>, cur: inout Span<u32>) {
        if C11ExprOps.emitTargetCompare(src, tokens, ast, node: node, &out, &cur) { return }
        let op: u32 = AstArena.nodeAux(ast, node)
        let lhs: u32 = AstArena.nodeA(ast, node)
        let rhs: u32 = AstArena.nodeB(ast, node)
        if C11ExprEmit.tryEmitSpecialBinary(src, tokens, ast, extra, op: op, lhs: lhs, rhs: rhs, &out, &cur) { return }
        if (op == 48 || op == 49) && (C11ExprOps.isLocalStructIdent(src, tokens, ast, cur, node: lhs) || C11ExprOps.isLocalStructIdent(src, tokens, ast, cur, node: rhs)) {
            C11ExprOps.emitMemcmpOpen(&out, &cur)
            C11ExprEmit.emitExpression(src, tokens, ast, extra, lhs, &out, &cur)
            C11ExprOps.emitMemcmpMid(&out, &cur)
            C11ExprEmit.emitExpression(src, tokens, ast, extra, rhs, &out, &cur)
            C11ExprOps.emitMemcmpSizeof(&out, &cur)
            C11ExprEmit.emitExpression(src, tokens, ast, extra, lhs, &out, &cur)
            C11ExprOps.emitMemcmpClose(isNeq: op == 49, &out, &cur)
            return
        }
        C11Buf.putB(&out, &cur, 40)
        C11ExprEmit.emitExpression(src, tokens, ast, extra, lhs, &out, &cur)
        C11ExprOps.emitBinaryOpcode(op, &out, &cur)
        C11ExprEmit.emitExpression(src, tokens, ast, extra, rhs, &out, &cur)
        C11Buf.putB(&out, &cur, 41)
    }
    private static fun emitTernary(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ node: u32, out: inout Span<u8>, cur: inout Span<u32>) { let pair = AstArena.nodeB(ast, node) as usize
        C11Buf.putB(&out, &cur, 40)
        C11ExprEmit.emitExpression(src, tokens, ast, extra, AstArena.nodeA(ast, node), &out, &cur)
        C11Buf.putW(&out, &cur, 0x203F20, len: 3)
        C11ExprEmit.emitExpression(src, tokens, ast, extra, pair < extra.count ? extra[pair] : 0, &out, &cur)
        C11Buf.putW(&out, &cur, 0x203A20, len: 3)
        C11ExprEmit.emitExpression(src, tokens, ast, extra, pair +% 1 < extra.count ? extra[pair +% 1] : 0, &out, &cur)
        C11Buf.putB(&out, &cur, 41) }
    /// Emits an expression without outer parentheses when it is a binary node (avoids `-Wparentheses-equality`).
    pub static fun emitUnparen(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ node: u32, out: inout Span<u8>, cur: inout Span<u32>) {
        if node != 0 && AstArena.nodeKind(ast, node) == 36 {
            let op: u32 = AstArena.nodeAux(ast, node)
            let lhs: u32 = AstArena.nodeA(ast, node)
            let rhs: u32 = AstArena.nodeB(ast, node)
            if C11ExprOps.emitTargetCompare(src, tokens, ast, node: node, &out, &cur) || C11ExprEmit.tryEmitSpecialBinary(src, tokens, ast, extra, op: op, lhs: lhs, rhs: rhs, &out, &cur) { return }
            C11ExprEmit.emitExpression(src, tokens, ast, extra, lhs, &out, &cur)
            C11ExprOps.emitBinaryOpcode(op, &out, &cur)
            C11ExprEmit.emitExpression(src, tokens, ast, extra, rhs, &out, &cur)
            return
        }
        C11ExprEmit.emitExpression(src, tokens, ast, extra, node, &out, &cur)
    }

    private static fun emitSlice(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ node: u32, out: inout Span<u8>, cur: inout Span<u32>) {
        let baseN: u32 = AstArena.nodeA(ast, node)
        let off = AstArena.nodeB(ast, node) as usize
        let loN: u32 = off < extra.count ? extra[off] : 0
        let hiN: u32 = off +% 1 < extra.count ? extra[off +% 1] : 0
        C11ExprOps.putBytes(b"(__typeof__(", &out, &cur)
        C11ExprEmit.emitExpression(src, tokens, ast, extra, baseN, &out, &cur)
        C11ExprOps.putBytes(b")){.ptr=(", &out, &cur)
        C11ExprEmit.emitExpression(src, tokens, ast, extra, baseN, &out, &cur)
        C11ExprOps.putBytes(b").ptr+(", &out, &cur)
        if loN != 0 { C11ExprEmit.emitExpression(src, tokens, ast, extra, loN, &out, &cur) } else { C11Buf.putB(&out, &cur, 48) }
        C11ExprOps.putBytes(b"),.count=(", &out, &cur)
        if hiN != 0 { C11ExprEmit.emitExpression(src, tokens, ast, extra, hiN, &out, &cur) } else { C11Buf.putB(&out, &cur, 40)
            C11ExprEmit.emitExpression(src, tokens, ast, extra, baseN, &out, &cur)
            C11ExprOps.putBytes(b").count", &out, &cur) }
        if AstArena.nodeAux(ast, node) != 0 { C11ExprOps.putBytes(b"+1", &out, &cur) }
        C11ExprOps.putBytes(b")-(", &out, &cur)
        if loN != 0 { C11ExprEmit.emitExpression(src, tokens, ast, extra, loN, &out, &cur) } else { C11Buf.putB(&out, &cur, 48) }
        C11ExprOps.putBytes(b")}", &out, &cur)
    }
    private static fun emitMember(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ node: u32, out: inout Span<u8>, cur: inout Span<u32>) {
        let baseN: u32 = AstArena.nodeA(ast, node)
        let mtok: u32 = AstArena.nodeToken(ast, node)
        let propRes: u32 = C11Prop.tryEmitComputedMemberPrefix(src, tokens, ast, baseN: baseN, mtok: mtok, &out, &cur)
        if propRes != 0 {
            if propRes == 2 { C11ExprEmit.emitExpression(src, tokens, ast, extra, baseN, &out, &cur)
                C11Buf.putB(&out, &cur, 41) }
            return
        }
        let pk: u32 = C11ExprOps.isUpperIdentifier(src, tokens, ast, baseN) ? 0 : C11Prop.primPropKind(src, tokens, mtok: mtok)
        if pk != 0 && C11Prop.inferExprOwnerTok(src, tokens, ast, cur, node: baseN) == 0xFFFF_FFFF {
            C11Prop.emitPrimPropOpen(pk: pk, &out, &cur)
            C11ExprEmit.emitExpression(src, tokens, ast, extra, baseN, &out, &cur)
            C11Prop.emitPrimPropMid(pk: pk, &out, &cur)
            C11ExprEmit.emitExpression(src, tokens, ast, extra, baseN, &out, &cur)
            C11Buf.putW(&out, &cur, 0x2929, len: 2)
            return
        }
        if (mtok as usize) < tokens.count && AstArena.tokenIsWord(src, tokens[mtok as usize], 0x727450776172, len: 6) { C11ExprEmit.emitExpression(src, tokens, ast, extra, baseN, &out, &cur)
            C11ExprOps.putBytes(b".ptr", &out, &cur)
            return }
        let isPtr: bool = (mtok as usize) < tokens.count && AstArena.tokenIsWord(src, tokens[mtok as usize], 0x727470, len: 3)
        if isPtr { C11ExprOps.putBytes(b"((const char *)(", &out, &cur) }
        C11ExprEmit.emitExpression(src, tokens, ast, extra, baseN, &out, &cur)
        C11Prop.putMemberSep(src, tokens, ast, baseN: baseN, &out, &cur)
        C11Buf.putToken(src, tokens, mtok, &out, &cur)
        if isPtr { C11Buf.putW(&out, &cur, 0x2929, len: 2) }
    }
    private static fun emitArrayLiteral(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ node: u32, out: inout Span<u8>, cur: inout Span<u32>) {
        if (AstArena.nodeAux(ast, node) & 0x8000) != 0 { C11Buf.putB(&out, &cur, 48)
            return }
        let ent: u32 = C11ExprOps.lookupSpanLit(cur, node: node)
        let sk: u32 = ent != 0 ? ((ent >> 20) & 3) : 2
        let elemTy: u32 = C11ExprOps.spanKindToSemaElem(sk)
        let off = AstArena.nodeA(ast, node) as usize
        let cnt = AstArena.nodeB(ast, node) as usize
        C11Buf.putB(&out, &cur, '(')
        C11Buf.putCType(&out, &cur, C11ExprOps.spanKindToSemaSpan(sk))
        if cnt == 0 { C11ExprOps.putBytes(b"){ NULL, 0 }", &out, &cur)
            return }
        if ent != 0 && (ent & 0x0040_0000) != 0 {
            C11ExprOps.putBytes(b"){ (", &out, &cur)
            C11Buf.putCType(&out, &cur, elemTy)
            C11ExprOps.putBytes(b" *)(uintptr_t)_al_lit_", &out, &cur)
            C11Buf.putU32(&out, &cur, cur[60])
            C11Buf.putB(&out, &cur, '_')
            C11Buf.putU32(&out, &cur, (ent >> 23) & 15)
            C11ExprOps.putBytes(b", ", &out, &cur)
            C11Buf.putU32(&out, &cur, cnt as u32)
            C11ExprOps.putBytes(b" }", &out, &cur)
            return
        }
        C11ExprOps.putBytes(b"){ (", &out, &cur)
        C11Buf.putCType(&out, &cur, elemTy)
        C11ExprOps.putBytes(b"[]){ ", &out, &cur)
        for i in 0..cnt { if i > 0 { C11ExprOps.putBytes(b", ", &out, &cur) }
            if off +% i < extra.count { C11ExprEmit.emitExpression(src, tokens, ast, extra, extra[off +% i], &out, &cur) } }
        C11ExprOps.putBytes(b" }, ", &out, &cur)
        C11Buf.putU32(&out, &cur, cnt as u32)
        C11ExprOps.putBytes(b" }", &out, &cur)
    }

    private static fun emitIndexExpr(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ node: u32, out: inout Span<u8>, cur: inout Span<u32>) {
        let baseN: u32 = AstArena.nodeA(ast, node)
        let stElem: u32 = AstArena.nodeKind(ast, baseN) == AstKind.ident ? C11ExprOps.lookupLocalStructSpan(src, tokens, cur, AstArena.nodeToken(ast, baseN)) : 0xFFFF_FFFF
        if stElem != 0xFFFF_FFFF {
            C11ExprOps.putBytes(b"((", &out, &cur)
            C11Buf.putToken(src, tokens, stElem, &out, &cur)
            C11ExprOps.putBytes(b" *)(void *)AL_BASE(", &out, &cur)
            C11ExprEmit.emitExpression(src, tokens, ast, extra, baseN, &out, &cur)
            C11ExprOps.putBytes(b"))[", &out, &cur)
        } else { C11ExprOps.putBytes(b"AL_BASE(", &out, &cur)
            C11ExprEmit.emitExpression(src, tokens, ast, extra, baseN, &out, &cur)
            C11ExprOps.putBytes(b")[", &out, &cur) }
        C11ExprEmit.emitExpression(src, tokens, ast, extra, AstArena.nodeB(ast, node), &out, &cur)
        C11Buf.putB(&out, &cur, 93)
    }

    /// Emits `expr` wrapped as an `al_opt_i64` tagged value (`AL_OPT_NONE` / `AL_OPT_SOME(v)`).
    pub static fun emitOptI64Expr(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ node: u32, out: inout Span<u8>, cur: inout Span<u32>) {
        let k: u32 = AstArena.nodeKind(ast, node)
        if k == AstKind.ident && C11OptWrap.isNilTok(src, tokens, tok: AstArena.nodeToken(ast, node)) { C11ExprOps.putBytes(b"AL_OPT_NONE", &out, &cur)
            return }
        if k == AstKind.unary && AstArena.nodeAux(ast, node) == 98 { C11ExprEmit.emitUnary(src, tokens, ast, extra, node, &out, &cur)
            return }
        if C11OptWrap.isOptI64Node(src, tokens, ast, cur, node: node) { C11Buf.putToken(src, tokens, AstArena.nodeToken(ast, node), &out, &cur)
            return }
        if k == AstKind.ternary {
            let p = AstArena.nodeB(ast, node) as usize
            C11Buf.putB(&out, &cur, '(')
            C11ExprEmit.emitExpression(src, tokens, ast, extra, AstArena.nodeA(ast, node), &out, &cur)
            C11Buf.putW(&out, &cur, 0x203F20, len: 3)
            C11ExprEmit.emitOptI64Expr(src, tokens, ast, extra, p < extra.count ? extra[p] : 0, &out, &cur)
            C11Buf.putW(&out, &cur, 0x203A20, len: 3)
            C11ExprEmit.emitOptI64Expr(src, tokens, ast, extra, p +% 1 < extra.count ? extra[p +% 1] : 0, &out, &cur)
            C11Buf.putB(&out, &cur, ')')
            return
        }
        C11ExprOps.putBytes(b"AL_OPT_SOME(", &out, &cur)
        C11ExprEmit.emitExpression(src, tokens, ast, extra, node, &out, &cur)
        C11Buf.putB(&out, &cur, ')')
    }

    /// Emits any expression AST node into `out`.
    pub static fun emitExpression(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ node: u32, out: inout Span<u8>, cur: inout Span<u32>) {
        if node == 0 { C11Buf.putB(&out, &cur, 48)
            return }
        switch AstArena.nodeKind(ast, node) {
            case 30 { C11OptWrap.emitIntLit(src, tokens, ti: AstArena.nodeToken(ast, node), &out, &cur) }
            case 31 { C11ExprOps.putBytes(AstArena.nodeAux(ast, node) != 0 ? b"true" : b"false", &out, &cur) }
            case 32 { C11Buf.putStringLit(src, tokens, AstArena.nodeToken(ast, node), &out, &cur) }
            case 33, 34 {
                let tok: u32 = AstArena.nodeToken(ast, node)
                if AstArena.nodeAux(ast, node) == 1 { C11ExprOps.putBytes(b"_al_dot_", &out, &cur)
                    C11Buf.putToken(src, tokens, tok, &out, &cur) }
                else if C11OptWrap.isNilTok(src, tokens, tok: tok) { C11Buf.putB(&out, &cur, '0') }
                else if C11ExprEmit.hasLocalTag(src, tokens, varTok: tok, tag: 0xC000_0002, cur) { C11ExprOps.putBytes(b"(*", &out, &cur)
                    C11Buf.putToken(src, tokens, tok, &out, &cur)
                    C11Buf.putB(&out, &cur, 41) } else { C11Buf.putToken(src, tokens, tok, &out, &cur) }
            }
            case 35 { C11ExprEmit.emitUnary(src, tokens, ast, extra, node, &out, &cur) }
            case 36 { C11ExprEmit.emitBinary(src, tokens, ast, extra, node, &out, &cur) }
            case 37 { C11ExprEmit.emitTernary(src, tokens, ast, extra, node, &out, &cur) }
            case 38 { C11ExprEmit.emitCall(src, tokens, ast, extra, node, &out, &cur) }
            case 39 { C11ExprEmit.emitIndexExpr(src, tokens, ast, extra, node, &out, &cur) }
            case 40 { C11ExprEmit.emitMember(src, tokens, ast, extra, node, &out, &cur) }
            case 41 {
                let ty: u32 = SemaTable.resolveType(src, tokens, ast, AstArena.nodeB(ast, node))
                C11Buf.putCastPrefix(ty, withUintptr: C11Buf.isPtrOrAddrSemaTy(ty), &out, &cur)
                C11ExprEmit.emitExpression(src, tokens, ast, extra, AstArena.nodeA(ast, node), &out, &cur)
                C11ExprOps.putBytes(b"))", &out, &cur)
            }
            case 42 { C11ExprEmit.emitArrayLiteral(src, tokens, ast, extra, node, &out, &cur) }
            case 44 { C11ExprEmit.emitExpression(src, tokens, ast, extra, AstArena.nodeA(ast, node), &out, &cur) }
            case 46 { C11ExprEmit.emitSlice(src, tokens, ast, extra, node, &out, &cur) }
            default { C11Buf.putB(&out, &cur, 48) }
        }
    }
}
test "C11ExprEmit lowers integer literal and binary addition cleanly to C11" {
    let src: Span<u8> = b"12 34"
    var toks = Span<u64>(stack: 4)
    toks[0] = (0 as u64) | ((2 as u64) << 32) | ((3 as u64) << 56)
    toks[1] = (3 as u64) | ((2 as u64) << 32) | ((3 as u64) << 56)
    var ast = Span<u32>(stack: 32)
    var extra = Span<u32>(stack: 8)
    var st = Span<u32>(stack: 8)
    AstArena.initializeState(&st)
    let a: u32 = AstArena.alloc(&ast, &st, kind: AstKind.intLiteral, aux: 0, tok: 0, a: 0, b: 0)
    let b: u32 = AstArena.alloc(&ast, &st, kind: AstKind.intLiteral, aux: 0, tok: 1, a: 0, b: 0)
    let addN: u32 = AstArena.alloc(&ast, &st, kind: AstKind.binary, aux: 58, tok: 0, a: a, b: b)
    var out = Span<u8>(stack: 64)
    var cur = Span<u32>(stack: 4)
    C11ExprEmit.emitExpression(src, toks, ast, extra, addN, &out, &cur)
    expect(cur[0] >= 12 && out[0] == 65)
}
