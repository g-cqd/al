// style:disable:file lint file_length -- one statement per line (no ';' separators); split into focused files is tracked
/// Pure-`al` Stage-1 C11 expression emitter over the flat SoA `AstArena` (SH3).
///
/// Emits all expressions in the `bootstrap/` language subset into strict `-std=c11 -Wall -Wextra -Werror`
/// C11: literals, identifiers, `Span` indexing (`s.ptr[i]`), `.count`, `Struct.fn` -> `Struct__fn`,
/// `StackBuf.alloc*` compound literals, casts, unary/binary/wrapping ops, and ternary `?:`.
mod bootstrap.emit.c11_expr

use bootstrap.ast.arena
use bootstrap.emit.c11_buf
use bootstrap.parser.cursor
use bootstrap.sema.symbols
use bootstrap.verify.target_facts

/// Expression-level C11 code generator over `AstArena` nodes.
pub struct C11ExprEmit {
    private static fun emitBinaryOpcode(_ op: u32, out: inout Span<u8>, cur: inout Span<u32>) {
        switch op {
            case 45 { C11Buf.putW(inout out, inout cur, 0x203C20, len: 3) } // " < "
            case 46 { C11Buf.putW(inout out, inout cur, 0x203E20, len: 3) } // " > "
            case 48 { C11Buf.putW(inout out, inout cur, 0x203D3D20, len: 4) } // " == "
            case 49 { C11Buf.putW(inout out, inout cur, 0x203D2120, len: 4) } // " != "
            case 50 { C11Buf.putW(inout out, inout cur, 0x203D3C20, len: 4) } // " <= "
            case 51 { C11Buf.putW(inout out, inout cur, 0x203D3E20, len: 4) } // " >= "
            case 52, 57 { C11Buf.putW(inout out, inout cur, 0x202B20, len: 3) } // " + "
            case 53, 58 { C11Buf.putW(inout out, inout cur, 0x202D20, len: 3) } // " - "
            case 54, 59 { C11Buf.putW(inout out, inout cur, 0x202A20, len: 3) } // " * "
            case 55 { C11Buf.putW(inout out, inout cur, 0x202F20, len: 3) } // " / "
            case 56 { C11Buf.putW(inout out, inout cur, 0x202520, len: 3) } // " % "
            case 65 { C11Buf.putW(inout out, inout cur, 0x202620, len: 3) } // " & "
            case 66 { C11Buf.putW(inout out, inout cur, 0x20262620, len: 4) } // " && "
            case 67 { C11Buf.putW(inout out, inout cur, 0x207C20, len: 3) } // " | "
            case 68 { C11Buf.putW(inout out, inout cur, 0x207C7C20, len: 4) } // " || "
            case 69 { C11Buf.putW(inout out, inout cur, 0x205E20, len: 3) } // " ^ "
            case 90 { C11Buf.putW(inout out, inout cur, 0x203C3C20, len: 4) } // " << "
            case 91 { C11Buf.putW(inout out, inout cur, 0x203E3E20, len: 4) } // " >> "
            default { C11Buf.putW(inout out, inout cur, 0x202B20, len: 3) }
        }
    }

    private static fun isStackbufIdentifier(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ node: u32) -> bool {
        if AstArena.nodeKind(ast, node) != AstKind.ident() {
            return false
        }
        let ti: usize = AstArena.nodeToken(ast, node) as usize
        if ti >= tokens.count {
            return false
        }
        AstArena.tokenIsWord(src, tokens[ti], 0x6675426B63617453, len: 8) // "StackBuf"
    }

    private static fun emitStackbufCall(
        _ src: Span<u8>,
        _ tokens: Span<u64>,
        _ ast: Span<u32>,
        _ extra: Span<u32>,
        methodToken: u32,
        argumentOffset: u32,
        out: inout Span<u8>,
        cur: inout Span<u32>
    ) {
        let mtok: u64 = (methodToken as usize) < tokens.count ? tokens[methodToken as usize] : 0
        var spanType: u32 = SemaTy.typeSpanU8()
        var elementType: u32 = SemaTy.typeU8()
        let mlen: usize = tokenLength(mtok)
        if mlen == 9 {
            // alloc_u32 vs alloc_u64: inspect last byte ('2' vs '4')
            let lastOffset: usize = tokenOffset(mtok) +% 8
            let lastB: u8 = lastOffset < src.count ? src[lastOffset] : 50
            if lastB == 52 {
                spanType = SemaTy.typeSpanU64()
                elementType = SemaTy.typeU64()
            } else {
                spanType = SemaTy.typeSpanU32()
                elementType = SemaTy.typeU32()
            }
        }
        let argumentNode: u32 = (argumentOffset as usize) < extra.count ? extra[argumentOffset as usize] : 0
        let countExpression: u32 = AstArena.nodeA(ast, argumentNode)
        // "(al_span_T){ (elem_T[N]){0}, (size_t)(N) }"
        C11Buf.putB(inout out, inout cur, 40)
        C11Buf.putCType(inout out, inout cur, spanType)
        C11Buf.putW(inout out, inout cur, 0x28207B29, len: 4) // "){ ("
        C11Buf.putCType(inout out, inout cur, elementType)
        C11Buf.putB(inout out, inout cur, 91) // '['
        C11ExprEmit.emitExpression(src, tokens, ast, extra, countExpression, inout out, inout cur)
        C11Buf.putW(inout out, inout cur, 0x2C7D307B295D, len: 6) // "]){0},"
        C11Buf.putW(inout out, inout cur, 0x657A69732820, len: 6) // " (size"
        C11Buf.putW(inout out, inout cur, 0x2829745F, len: 4) // "_t)("
        C11ExprEmit.emitExpression(src, tokens, ast, extra, countExpression, inout out, inout cur)
        C11Buf.putW(inout out, inout cur, 0x7D2029, len: 3) // ") }"
    }

    private static fun isUpperIdentifier(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ node: u32) -> bool {
        if AstArena.nodeKind(ast, node) != AstKind.ident() {
            return false
        }
        let ti: usize = AstArena.nodeToken(ast, node) as usize
        if ti >= tokens.count {
            return false
        }
        let off: usize = tokenOffset(tokens[ti])
        off < src.count && src[off] >= 65 && src[off] <= 90
    }

    private static fun isSelfIdentifier(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ node: u32) -> bool {
        if AstArena.nodeKind(ast, node) != AstKind.ident() {
            return false
        }
        let ti: usize = AstArena.nodeToken(ast, node) as usize
        if ti >= tokens.count {
            return false
        }
        AstArena.tokenIsWord(src, tokens[ti], 0x666C6573, len: 4) // "self"
    }

    private static fun lookupLocalStruct(_ src: Span<u8>, _ tokens: Span<u64>, _ cur: Span<u32>, _ variableToken: u32) -> u32 {
        if cur.count < 8 || (variableToken as usize) >= tokens.count {
            return 0xFFFF_FFFF
        }
        let vh: u64 = AstArena.tokenHash(src, tokens[variableToken as usize])
        let n: usize = cur[6] as usize
        for i in 0..n {
            let slot: usize = 8 +% (i *% 2)
            if slot +% 1 < cur.count {
                let stateToken: usize = cur[slot] as usize
                if stateToken < tokens.count && AstArena.tokenHash(src, tokens[stateToken]) == vh {
                    return cur[slot +% 1]
                }
            }
        }
        0xFFFF_FFFF
    }

    private static fun emitStructCtor(
        _ src: Span<u8>,
        _ tokens: Span<u64>,
        _ ast: Span<u32>,
        _ extra: Span<u32>,
        typeToken: u32,
        argumentOffset: u32,
        argc: usize,
        out: inout Span<u8>,
        cur: inout Span<u32>
    ) {
        // "(TypeName){ .f0 = e0, .f1 = e1 }"
        C11Buf.putB(inout out, inout cur, 40)
        C11Buf.putToken(src, tokens, typeToken, inout out, inout cur)
        C11Buf.putW(inout out, inout cur, 0x207B29, len: 3) // "){ "
        for i in 0..argc {
            if i > 0 {
                C11Buf.putW(inout out, inout cur, 0x202C, len: 2)
            }
            if (argumentOffset as usize) +% i < extra.count {
                let an: u32 = extra[(argumentOffset as usize) +% i]
                let lbl: u32 = AstArena.nodeToken(ast, an)
                if lbl > 0 {
                    C11Buf.putB(inout out, inout cur, 46)
                    C11Buf.putToken(src, tokens, lbl -% 1, inout out, inout cur)
                    C11Buf.putW(inout out, inout cur, 0x203D20, len: 3)
                }
                C11ExprEmit.emitExpression(src, tokens, ast, extra, AstArena.nodeA(ast, an), inout out, inout cur)
            }
        }
        C11Buf.putW(inout out, inout cur, 0x7D20, len: 2)
    }

    private static fun emitCallArgumentsTail(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        argumentOffset: u32, argc: usize, hasFirst: bool, out: inout Span<u8>, cur: inout Span<u32>
    ) {
        for i in 0..argc {
            if hasFirst || i > 0 {
                C11Buf.putW(inout out, inout cur, 0x202C, len: 2)
            }
            if (argumentOffset as usize) +% i < extra.count {
                let argumentNode: u32 = extra[(argumentOffset as usize) +% i]
                C11ExprEmit.emitExpression(src, tokens, ast, extra, AstArena.nodeA(ast, argumentNode), inout out, inout cur)
            }
        }
        C11Buf.putB(inout out, inout cur, 41)
    }

    private static fun c11SpanElemKind(_ src: Span<u8>, _ tokens: Span<u64>, etok: u32) -> u32 {
        if (etok as usize) >= tokens.count {
            return 0
        }
        let t: u64 = tokens[etok as usize]
        if AstArena.tokenIsWord(src, t, 0x343675, len: 3)
            || AstArena.tokenIsWord(src, t, 0x343669, len: 3)
            || AstArena.tokenIsWord(src, t, 0x657A697375, len: 5) { return 2 }
        if AstArena.tokenIsWord(src, t, 0x323375, len: 3)
            || AstArena.tokenIsWord(src, t, 0x323369, len: 3) { return 1 }
        0
    }

    private static fun emitHeapOrMappedCall(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        countExpr: u32, ek: u32, isMapped: bool, out: inout Span<u8>, cur: inout Span<u32>
    ) {
        C11Buf.putW(inout out, inout cur, 0x5F66754270616548, len: 8)
        C11Buf.putB(inout out, inout cur, 95)
        if isMapped {
            C11Buf.putW(inout out, inout cur, 0x70616D6D, len: 4)
            if ek == 2 {
                C11Buf.putW(inout out, inout cur, 0x3436755F, len: 4)
            }
        } else {
            C11Buf.putW(inout out, inout cur, 0x636F6C6C61, len: 5)
            if ek == 2 {
                C11Buf.putW(inout out, inout cur, 0x3436755F, len: 4)
            }
            else if ek == 1 {
                C11Buf.putW(inout out, inout cur, 0x3233755F, len: 4)
            }
        }
        C11Buf.putB(inout out, inout cur, 40)
        C11ExprEmit.emitExpression(src, tokens, ast, extra, countExpr, inout out, inout cur)
        C11Buf.putB(inout out, inout cur, 41)
    }

    private static fun spanCtorMode(_ src: Span<u8>, _ tokens: Span<u64>, rawLbl: u32, forceHeap: bool) -> u32 {
        if forceHeap {
            return 1
        }
        let lblTok: u32 = rawLbl > 0 ? (rawLbl -% 1) : 0xFFFF_FFFF
        if (lblTok as usize) >= tokens.count {
            return 0
        }
        if AstArena.tokenIsWord(src, tokens[lblTok as usize], 0x70616568, len: 4) {
            return 1
        }
        AstArena.tokenIsWord(src, tokens[lblTok as usize], 0x64657070616D, len: 6) ? 2 : 0
    }

    private static fun emitSpanCtorCall(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        node: u32, forceHeap: bool, out: inout Span<u8>, cur: inout Span<u32>
    ) {
        let argOff: usize = AstArena.nodeB(ast, node) as usize
        let argWrap: u32 = argOff < extra.count ? extra[argOff] : 0
        let mode: u32 = C11ExprEmit.spanCtorMode(src, tokens, rawLbl: AstArena.nodeToken(ast, argWrap), forceHeap: forceHeap)
        let ek: u32 = C11ExprEmit.c11SpanElemKind(src, tokens, etok: AstArena.nodeToken(ast, node))
        let countExpr: u32 = AstArena.nodeA(ast, argWrap)
        if mode != 0 {
            C11ExprEmit.emitHeapOrMappedCall(src, tokens, ast, extra, countExpr: countExpr, ek: ek, isMapped: mode == 2, inout out, inout cur)
            return
        }
        let spanType: u32 = ek == 2 ? SemaTy.typeSpanU64() : (ek == 1 ? SemaTy.typeSpanU32() : SemaTy.typeSpanU8())
        let elemType: u32 = ek == 2 ? SemaTy.typeU64() : (ek == 1 ? SemaTy.typeU32() : SemaTy.typeU8())
        C11Buf.putB(inout out, inout cur, 40)
        C11Buf.putCType(inout out, inout cur, spanType)
        C11Buf.putW(inout out, inout cur, 0x28207B29, len: 4)
        C11Buf.putCType(inout out, inout cur, elemType)
        C11Buf.putB(inout out, inout cur, 91)
        C11ExprEmit.emitExpression(src, tokens, ast, extra, countExpr, inout out, inout cur)
        C11Buf.putW(inout out, inout cur, 0x2C7D307B295D, len: 6)
        C11Buf.putW(inout out, inout cur, 0x657A69732820, len: 6)
        C11Buf.putW(inout out, inout cur, 0x2829745F, len: 4)
        C11ExprEmit.emitExpression(src, tokens, ast, extra, countExpr, inout out, inout cur)
        C11Buf.putW(inout out, inout cur, 0x7D2029, len: 3)
    }

    private static fun putRawBufElemSuffix(isMk: bool, ek: u32, out: inout Span<u8>, cur: inout Span<u32>) {
        if isMk {
            if ek == 2 {
                C11Buf.putW(inout out, inout cur, 0x343655, len: 3)
            }
            else if ek == 1 {
                C11Buf.putW(inout out, inout cur, 0x323355, len: 3)
            }
            return
        }
        if ek == 2 {
            C11Buf.putW(inout out, inout cur, 0x3436755F, len: 4)
        }
        else if ek == 1 {
            C11Buf.putW(inout out, inout cur, 0x3233755F, len: 4)
        }
        else {
            C11Buf.putW(inout out, inout cur, 0x38755F, len: 3)
        }
    }

    private static fun tryEmitRawBufGeneric(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        node: u32, base: u32, mtok: u32, argumentOffset: u32, argc: usize, out: inout Span<u8>, cur: inout Span<u32>
    ) -> bool {
        let etok: u32 = AstArena.nodeToken(ast, node)
        let btok: u32 = AstArena.nodeToken(ast, base)
        if etok == 0 || (btok as usize) >= tokens.count || !AstArena.tokenIsLongWord(src, tokens[btok as usize], 0x6152656661736E55, 0x72656666754277, len: 15) {
            return false
        }
        let mt: u64 = tokens[mtok as usize]
        let isMk: bool = AstArena.tokenIsWord(src, mt, 0x6E617053656B616D, len: 8)
        if !isMk && !AstArena.tokenIsWord(src, mt, 0x64616F6C, len: 4) && !AstArena.tokenIsWord(src, mt, 0x65726F7473, len: 5) {
            return false
        }
        C11ExprEmit.emitExpression(src, tokens, ast, extra, base, inout out, inout cur)
        C11Buf.putW(inout out, inout cur, 0x5F5F, len: 2)
        C11Buf.putToken(src, tokens, mtok, inout out, inout cur)
        C11ExprEmit.putRawBufElemSuffix(isMk: isMk, ek: C11ExprEmit.c11SpanElemKind(src, tokens, etok: etok), inout out, inout cur)
        C11Buf.putB(inout out, inout cur, 40)
        C11ExprEmit.emitCallArgumentsTail(src, tokens, ast, extra, argumentOffset: argumentOffset, argc: argc, hasFirst: false, inout out, inout cur)
        true
    }

    private static fun tryEmitModernMemberCall(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        node: u32, base: u32, mtok: u32, argumentOffset: u32, argc: usize, out: inout Span<u8>, cur: inout Span<u32>
    ) -> bool {
        if (mtok as usize) >= tokens.count {
            return false
        }
        let mt: u64 = tokens[mtok as usize]
        if argc == 0 && AstArena.tokenIsLongWord(src, mt, 0x61636F6C6C616564, 0x6574, len: 10) {
            C11Buf.putW(inout out, inout cur, 0x5F66754270616548, len: 8)
            C11Buf.putW(inout out, inout cur, 0x28656572665F, len: 6)
            C11ExprEmit.emitExpression(src, tokens, ast, extra, base, inout out, inout cur)
            C11Buf.putB(inout out, inout cur, 41)
            return true
        }
        if AstArena.nodeKind(ast, base) != AstKind.ident() {
            return false
        }
        let btok: u32 = AstArena.nodeToken(ast, base)
        if (btok as usize) < tokens.count && AstArena.tokenIsWord(src, tokens[btok as usize], 0x6E617053, len: 4)
            && AstArena.tokenIsWord(src, mt, 0x657461636F6C6C61, len: 8)
        {
            C11ExprEmit.emitSpanCtorCall(src, tokens, ast, extra, node: node, forceHeap: true, inout out, inout cur)
            return true
        }
        C11ExprEmit.tryEmitRawBufGeneric(src, tokens, ast, extra, node: node, base: base, mtok: mtok, argumentOffset: argumentOffset, argc: argc, inout out, inout cur)
    }

    private static fun emitCall(
        _ src: Span<u8>,
        _ tokens: Span<u64>,
        _ ast: Span<u32>,
        _ extra: Span<u32>,
        _ node: u32,
        out: inout Span<u8>,
        cur: inout Span<u32>
    ) {
        let callee: u32 = AstArena.nodeA(ast, node)
        let argumentOffset: u32 = AstArena.nodeB(ast, node)
        let argc: usize = AstArena.nodeAux(ast, node) as usize
        if C11ExprEmit.isUpperIdentifier(src, tokens, ast, callee) {
            let ct: u32 = AstArena.nodeToken(ast, callee)
            if (ct as usize) < tokens.count && AstArena.tokenIsWord(src, tokens[ct as usize], 0x6E617053, len: 4) {
                C11ExprEmit.emitSpanCtorCall(src, tokens, ast, extra, node: node, forceHeap: false, inout out, inout cur)
                return
            }
            C11ExprEmit.emitStructCtor(
                src, tokens, ast, extra, typeToken: ct, argumentOffset: argumentOffset, argc: argc, inout out, inout cur
            )
            return
        }
        if AstArena.nodeKind(ast, callee) == AstKind.member() {
            let base: u32 = AstArena.nodeA(ast, callee)
            let mtok: u32 = AstArena.nodeToken(ast, callee)
            if C11ExprEmit.tryEmitModernMemberCall(src, tokens, ast, extra, node: node, base: base, mtok: mtok, argumentOffset: argumentOffset, argc: argc, inout out, inout cur) {
                return
            }
            if C11ExprEmit.isStackbufIdentifier(src, tokens, ast, base) {
                C11ExprEmit.emitStackbufCall(src, tokens, ast, extra, methodToken: mtok, argumentOffset: argumentOffset, inout out, inout cur)
                return
            }
            if C11ExprEmit.isSelfIdentifier(src, tokens, ast, base) && cur.count >= 6 && cur[4] != 0xFFFF_FFFF {
                // `self.method(args)` -> `Owner__method(self, args)`
                C11Buf.putToken(src, tokens, cur[4], inout out, inout cur)
                C11Buf.putW(inout out, inout cur, 0x5F5F, len: 2)
                C11Buf.putToken(src, tokens, mtok, inout out, inout cur)
                C11Buf.putW(inout out, inout cur, 0x666C657328, len: 5) // "(self"
                C11ExprEmit.emitCallArgumentsTail(src, tokens, ast, extra, argumentOffset: argumentOffset, argc: argc, hasFirst: true, inout out, inout cur)
                return
            }
            if AstArena.nodeKind(ast, base) == AstKind.ident() {
                let vtok: u32 = AstArena.nodeToken(ast, base)
                let stateType: u32 = C11ExprEmit.lookupLocalStruct(src, tokens, cur, vtok)
                if stateType != 0xFFFF_FFFF {
                    // `st.method(args)` -> `StructType__method(&st, args)`
                    C11Buf.putToken(src, tokens, stateType, inout out, inout cur)
                    C11Buf.putW(inout out, inout cur, 0x5F5F, len: 2)
                    C11Buf.putToken(src, tokens, mtok, inout out, inout cur)
                    C11Buf.putW(inout out, inout cur, 0x2628, len: 2) // "(&"
                    C11Buf.putToken(src, tokens, vtok, inout out, inout cur)
                    C11ExprEmit.emitCallArgumentsTail(src, tokens, ast, extra, argumentOffset: argumentOffset, argc: argc, hasFirst: true, inout out, inout cur)
                    return
                }
            }
            // Static `Struct.method(...)` -> `Struct__method(...)`
            C11ExprEmit.emitExpression(src, tokens, ast, extra, base, inout out, inout cur)
            C11Buf.putW(inout out, inout cur, 0x5F5F, len: 2)
            C11Buf.putToken(src, tokens, mtok, inout out, inout cur)
        } else {
            C11ExprEmit.emitExpression(src, tokens, ast, extra, callee, inout out, inout cur)
        }
        C11Buf.putB(inout out, inout cur, 40)
        C11ExprEmit.emitCallArgumentsTail(src, tokens, ast, extra, argumentOffset: argumentOffset, argc: argc, hasFirst: false, inout out, inout cur)
    }

    private static fun emitUnary(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ node: u32, out: inout Span<u8>, cur: inout Span<u32>
    ) {
        let op: u32 = AstArena.nodeAux(ast, node)
        C11Buf.putB(inout out, inout cur, 40)
        if op == 53 {
            C11Buf.putB(inout out, inout cur, 45)
        }
        else if op == 70 {
            C11Buf.putB(inout out, inout cur, 126)
        }
        else {
            C11Buf.putB(inout out, inout cur, 33)
        }
        C11ExprEmit.emitExpression(src, tokens, ast, extra, AstArena.nodeA(ast, node), inout out, inout cur)
        C11Buf.putB(inout out, inout cur, 41)
    }

    private static fun emitBinary(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ node: u32, out: inout Span<u8>, cur: inout Span<u32>
    ) {
        let tf: u32 = TargetFactsEval.evalEnumCompare(src, tokens, ast, node: node, targetCode: 0)
        if tf == 1 || tf == 2 {
            C11Buf.putB(inout out, inout cur, tf == 2 ? 49 : 48)
            return
        }
        C11Buf.putB(inout out, inout cur, 40)
        C11ExprEmit.emitExpression(src, tokens, ast, extra, AstArena.nodeA(ast, node), inout out, inout cur)
        C11ExprEmit.emitBinaryOpcode(AstArena.nodeAux(ast, node), inout out, inout cur)
        C11ExprEmit.emitExpression(src, tokens, ast, extra, AstArena.nodeB(ast, node), inout out, inout cur)
        C11Buf.putB(inout out, inout cur, 41)
    }

    private static fun emitTernary(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ node: u32, out: inout Span<u8>, cur: inout Span<u32>
    ) {
        let pair: usize = AstArena.nodeB(ast, node) as usize
        let te: u32 = pair < extra.count ? extra[pair] : 0
        let ee: u32 = pair +% 1 < extra.count ? extra[pair +% 1] : 0
        C11Buf.putB(inout out, inout cur, 40)
        C11ExprEmit.emitExpression(src, tokens, ast, extra, AstArena.nodeA(ast, node), inout out, inout cur)
        C11Buf.putW(inout out, inout cur, 0x203F20, len: 3)
        C11ExprEmit.emitExpression(src, tokens, ast, extra, te, inout out, inout cur)
        C11Buf.putW(inout out, inout cur, 0x203A20, len: 3)
        C11ExprEmit.emitExpression(src, tokens, ast, extra, ee, inout out, inout cur)
        C11Buf.putB(inout out, inout cur, 41)
    }

    /// Emits an expression without outer parentheses when it is a binary node (avoids `-Wparentheses-equality`).
    pub static fun emitUnparen(
        _ src: Span<u8>,
        _ tokens: Span<u64>,
        _ ast: Span<u32>,
        _ extra: Span<u32>,
        _ node: u32,
        out: inout Span<u8>,
        cur: inout Span<u32>
    ) {
        if node != 0 && AstArena.nodeKind(ast, node) == 36 {
            let tf: u32 = TargetFactsEval.evalEnumCompare(src, tokens, ast, node: node, targetCode: 0)
            if tf == 1 || tf == 2 {
                C11Buf.putB(inout out, inout cur, tf == 2 ? 49 : 48)
                return
            }
            C11ExprEmit.emitExpression(src, tokens, ast, extra, AstArena.nodeA(ast, node), inout out, inout cur)
            C11ExprEmit.emitBinaryOpcode(AstArena.nodeAux(ast, node), inout out, inout cur)
            C11ExprEmit.emitExpression(src, tokens, ast, extra, AstArena.nodeB(ast, node), inout out, inout cur)
            return
        }
        C11ExprEmit.emitExpression(src, tokens, ast, extra, node, inout out, inout cur)
    }

    private static fun emitSlice(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ node: u32, out: inout Span<u8>, cur: inout Span<u32>) {
        let baseN: u32 = AstArena.nodeA(ast, node)
        let off: usize = AstArena.nodeB(ast, node) as usize
        let loN: u32 = off < extra.count ? extra[off] : 0
        let hiN: u32 = off +% 1 < extra.count ? extra[off +% 1] : 0
        C11Buf.putW(inout out, inout cur, 0x657079745F5F28, len: 7)
        C11Buf.putW(inout out, inout cur, 0x285F5F666F, len: 5)
        C11ExprEmit.emitExpression(src, tokens, ast, extra, baseN, inout out, inout cur)
        C11Buf.putW(inout out, inout cur, 0x702E7B2929, len: 5)
        C11Buf.putW(inout out, inout cur, 0x283D7274, len: 4)
        C11ExprEmit.emitExpression(src, tokens, ast, extra, baseN, inout out, inout cur)
        C11Buf.putW(inout out, inout cur, 0x2B7274702E29, len: 6)
        C11Buf.putB(inout out, inout cur, 40)
        if loN != 0 { C11ExprEmit.emitExpression(src, tokens, ast, extra, loN, inout out, inout cur) } else {
            C11Buf.putB(inout out, inout cur, 48)
        }
        C11Buf.putW(inout out, inout cur, 0x756F632E2C29, len: 6)
        C11Buf.putW(inout out, inout cur, 0x283D746E, len: 4)
        if hiN != 0 { C11ExprEmit.emitExpression(src, tokens, ast, extra, hiN, inout out, inout cur) } else {
            C11Buf.putB(inout out, inout cur, 40)
            C11ExprEmit.emitExpression(src, tokens, ast, extra, baseN, inout out, inout cur)
            C11Buf.putW(inout out, inout cur, 0x746E756F632E29, len: 7)
        }
        if AstArena.nodeAux(ast, node) != 0 {
            C11Buf.putW(inout out, inout cur, 0x312B, len: 2)
        }
        C11Buf.putW(inout out, inout cur, 0x282D29, len: 3)
        if loN != 0 { C11ExprEmit.emitExpression(src, tokens, ast, extra, loN, inout out, inout cur) } else {
            C11Buf.putB(inout out, inout cur, 48)
        }
        C11Buf.putW(inout out, inout cur, 0x7D29, len: 2)
    }

    /// Emits any expression AST node into `out`.
    pub static fun emitExpression(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ node: u32, out: inout Span<u8>, cur: inout Span<u32>) {
        if node == 0 {
            C11Buf.putB(inout out, inout cur, 48)
            return
        }
        let k: u32 = AstArena.nodeKind(ast, node)
        switch k {
            case 30 { C11Buf.putIntToken(src, tokens, AstArena.nodeToken(ast, node), inout out, inout cur) }
            case 31 {
                if AstArena.nodeAux(ast, node) != 0 {
                    C11Buf.putW(inout out, inout cur, 0x65757274, len: 4)
                }
                else {
                    C11Buf.putW(inout out, inout cur, 0x65736C6166, len: 5)
                }
            }
            case 32, 33, 34 { C11Buf.putToken(src, tokens, AstArena.nodeToken(ast, node), inout out, inout cur) }
            case 35 { C11ExprEmit.emitUnary(src, tokens, ast, extra, node, inout out, inout cur) }
            case 36 { C11ExprEmit.emitBinary(src, tokens, ast, extra, node, inout out, inout cur) }
            case 37 { C11ExprEmit.emitTernary(src, tokens, ast, extra, node, inout out, inout cur) }
            case 38 { C11ExprEmit.emitCall(src, tokens, ast, extra, node, inout out, inout cur) }
            case 39 {
                C11ExprEmit.emitExpression(src, tokens, ast, extra, AstArena.nodeA(ast, node), inout out, inout cur)
                C11Buf.putW(inout out, inout cur, 0x5B7274702E, len: 5)
                C11ExprEmit.emitExpression(src, tokens, ast, extra, AstArena.nodeB(ast, node), inout out, inout cur)
                C11Buf.putB(inout out, inout cur, 93)
            }
            case 40 {
                let baseN: u32 = AstArena.nodeA(ast, node)
                let mtok: u32 = AstArena.nodeToken(ast, node)
                let isPtr: bool = (mtok as usize) < tokens.count && AstArena.tokenIsWord(src, tokens[mtok as usize], 0x727470, len: 3)
                if isPtr {
                    C11Buf.putW(inout out, inout cur, 0x74736E6F632828, len: 7)
                    C11Buf.putW(inout out, inout cur, 0x28292A7261686320, len: 8)
                }
                C11ExprEmit.emitExpression(src, tokens, ast, extra, baseN, inout out, inout cur)
                if C11ExprEmit.isUpperIdentifier(src, tokens, ast, baseN) {
                    C11Buf.putW(inout out, inout cur, 0x5F5F, len: 2)
                }
                else if cur.count >= 6 && cur[5] != 0 && C11ExprEmit.isSelfIdentifier(src, tokens, ast, baseN) {
                    C11Buf.putW(inout out, inout cur, 0x3E2D, len: 2)
                }
                else {
                    C11Buf.putB(inout out, inout cur, 46)
                }
                C11Buf.putToken(src, tokens, mtok, inout out, inout cur)
                if isPtr {
                    C11Buf.putW(inout out, inout cur, 0x2929, len: 2)
                }
            }
            case 41 {
                let ty: u32 = SemaTable.resolveType(src, tokens, ast, AstArena.nodeB(ast, node))
                C11Buf.putW(inout out, inout cur, 0x2828, len: 2)
                C11Buf.putCType(inout out, inout cur, ty)
                C11Buf.putW(inout out, inout cur, 0x2829, len: 2)
                C11ExprEmit.emitExpression(src, tokens, ast, extra, AstArena.nodeA(ast, node), inout out, inout cur)
                C11Buf.putW(inout out, inout cur, 0x2929, len: 2)
            }
            case 44 { C11ExprEmit.emitExpression(src, tokens, ast, extra, AstArena.nodeA(ast, node), inout out, inout cur) }
            case 46 { C11ExprEmit.emitSlice(src, tokens, ast, extra, node, inout out, inout cur) }
            default { C11Buf.putB(inout out, inout cur, 48) }
        }
    }
}
