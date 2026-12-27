/// `al` Stage-1/2 C11 Expression Helpers, Constant `Span` Literal Hoisting (`t602`), &
/// ISO C11 Protocol Synthesis (`: Equatable, Hashable, CustomStringConvertible`, `t640`).
proven mod compiler.emit.c11_expr_ops

use compiler.ast.arena
use compiler.emit.c11_buf
use compiler.parser.cursor
use compiler.sema.symbols
use compiler.sema.symbols_ty
use compiler.verify.target_facts

/// Expression-level C11 helpers, constant `Span` hoisting, and protocol synthesis.
pub struct C11ExprOps {
    /// Emits raw ASCII byte slice `s` directly into `out`.
    pub static fun putBytes(_ s: Span<u8>, out: inout Span<u8>, cur: inout Span<u32>) {
        for i in 0..s.count { C11Buf.putB(&out, &cur, s[i]) }
    }

    private static fun emitTargetMacro(_ name: Span<u8>, neg: bool, out: inout Span<u8>, cur: inout Span<u32>) -> bool {
        if neg { C11Buf.putB(&out, &cur, 33) }
        C11ExprOps.putBytes(name, &out, &cur)
        true
    }

    private static fun emitTargetFactCase(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, fk: u32, op: u32, caseNode: u32, out: inout Span<u8>, cur: inout Span<u32>) -> bool {
        let cTok: u32 = TargetFactsEval.dotCaseToken(ast, node: caseNode)
        let ord: u32 = cTok != 0xFFFF_FFFF ? TargetFactsEval.caseOrdinal(src, tokens, fk: fk, caseTok: cTok) : 0
        if fk == 1 && (ord == 1 || ord == 3) { return C11ExprOps.emitTargetMacro(ord == 3 ? b"AL_TARGET_OS_LINUX" : b"AL_TARGET_OS_MACOS", neg: op == 49, &out, &cur) }
        if fk == 2 && (ord == 1 || ord == 2) { return C11ExprOps.emitTargetMacro(ord == 1 ? b"AL_TARGET_ARCH_ARM64" : b"AL_TARGET_ARCH_X86_64", neg: op == 49, &out, &cur) }
        false
    }

    private static fun pickOsOrArchFact(_ fl: u32, _ fr: u32) -> u32 { (fl == 1 || fl == 2) ? fl : ((fr == 1 || fr == 2) ? fr : 0) }

    /// Emits portable C11 target-macro checks for `Target.os` / `Target.arch` comparisons.
    pub static fun emitTargetCompare(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, node: u32, out: inout Span<u8>, cur: inout Span<u32>) -> bool {
        let lhs: u32 = AstArena.nodeA(ast, node)
        let rhs: u32 = AstArena.nodeB(ast, node)
        let fl: u32 = TargetFactsEval.targetMemberKind(src, tokens, ast, node: lhs)
        let fr: u32 = TargetFactsEval.targetMemberKind(src, tokens, ast, node: rhs)
        let fk: u32 = C11ExprOps.pickOsOrArchFact(fl, fr)
        let op: u32 = AstArena.nodeAux(ast, node)
        if fk != 0 && (op == 48 || op == 49) && C11ExprOps.emitTargetFactCase(src, tokens, ast, fk: fk, op: op, caseNode: (fl == 1 || fl == 2) ? rhs : lhs, &out, &cur) { return true }
        let tf: u32 = TargetFactsEval.evalEnumCompare(src, tokens, ast, node: node, targetCode: 0)
        if tf == 1 || tf == 2 {
            C11Buf.putB(&out, &cur, tf == 2 ? 49 : 48)
            return true
        }
        false
    }

    /// Returns `true` iff `node` is a local struct identifier recorded in `cur[8..30]`.
    pub static fun isLocalStructIdent(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ cur: Span<u32>, node: u32) -> bool {
        AstArena.nodeKind(ast, node) == AstKind.ident
            && C11ExprOps.lookupLocalStruct(src, tokens, cur, AstArena.nodeToken(ast, node)) != 0xFFFF_FFFF
    }

    /// Emits `(memcmp(&(` prefix for POD struct equality in C11.
    pub static fun emitMemcmpOpen(out: inout Span<u8>, cur: inout Span<u32>) { C11ExprOps.putBytes(b"(memcmp(&(", &out, &cur) }
    /// Emits `), &(` separator for POD struct equality in C11.
    pub static fun emitMemcmpMid(out: inout Span<u8>, cur: inout Span<u32>) { C11ExprOps.putBytes(b"), &(", &out, &cur) }
    /// Emits `), sizeof(` separator for POD struct equality in C11.
    pub static fun emitMemcmpSizeof(out: inout Span<u8>, cur: inout Span<u32>) { C11ExprOps.putBytes(b"), sizeof(", &out, &cur) }
    /// Emits `)) == 0)` or `)) != 0)` trailer for POD struct equality in C11.
    pub static fun emitMemcmpClose(isNeq: bool, out: inout Span<u8>, cur: inout Span<u32>) { C11ExprOps.putBytes(isNeq ? b")) != 0)" : b")) == 0)", &out, &cur) }

    pub static fun emitBinaryOpcode(_ op: u32, out: inout Span<u8>, cur: inout Span<u32>) {
        switch op {
            case 45 { C11ExprOps.putBytes(b" < ", &out, &cur) }
            case 46 { C11ExprOps.putBytes(b" > ", &out, &cur) }
            case 48 { C11ExprOps.putBytes(b" == ", &out, &cur) }
            case 49 { C11ExprOps.putBytes(b" != ", &out, &cur) }
            case 50 { C11ExprOps.putBytes(b" <= ", &out, &cur) }
            case 51 { C11ExprOps.putBytes(b" >= ", &out, &cur) }
            case 52, 57 { C11ExprOps.putBytes(b" + ", &out, &cur) }
            case 53, 58 { C11ExprOps.putBytes(b" - ", &out, &cur) }
            case 54, 59 { C11ExprOps.putBytes(b" * ", &out, &cur) }
            case 55 { C11ExprOps.putBytes(b" / ", &out, &cur) }
            case 56 { C11ExprOps.putBytes(b" % ", &out, &cur) }
            case 65 { C11ExprOps.putBytes(b" & ", &out, &cur) }
            case 66 { C11ExprOps.putBytes(b" && ", &out, &cur) }
            case 67 { C11ExprOps.putBytes(b" | ", &out, &cur) }
            case 68 { C11ExprOps.putBytes(b" || ", &out, &cur) }
            case 69 { C11ExprOps.putBytes(b" ^ ", &out, &cur) }
            case 90 { C11ExprOps.putBytes(b" << ", &out, &cur) }
            case 91 { C11ExprOps.putBytes(b" >> ", &out, &cur) }
            default { C11ExprOps.putBytes(b" + ", &out, &cur) }
        }
    }

    pub static fun isStackbufIdentifier(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ node: u32) -> bool {
        if AstArena.nodeKind(ast, node) != AstKind.ident { return false }
        let ti = AstArena.nodeToken(ast, node) as usize
        ti < tokens.count && AstArena.tokenIsWord(src, tokens[ti], 0x6675426B63617453, len: 8)
    }

    pub static fun isUpperIdentifier(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ node: u32) -> bool {
        if AstArena.nodeKind(ast, node) != AstKind.ident { return false }
        let ti = AstArena.nodeToken(ast, node) as usize
        if ti >= tokens.count { return false }
        let off: usize = tokenOffset(tokens[ti])
        off < src.count && src[off] >= 65 && src[off] <= 90
    }

    pub static fun isSelfIdentifier(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ node: u32) -> bool {
        if AstArena.nodeKind(ast, node) != AstKind.ident { return false }
        let ti = AstArena.nodeToken(ast, node) as usize
        ti < tokens.count && AstArena.tokenIsWord(src, tokens[ti], 0x666C6573, len: 4)
    }

    /// Returns `true` iff `etok` names an UpperCamelCase user struct type (not a built-in scalar).
    pub static fun isUpperSpanElemTok(_ src: Span<u8>, _ tokens: Span<u64>, etok: u32) -> bool {
        if etok == 0 || (etok as usize) >= tokens.count { return false }
        let off: usize = tokenOffset(tokens[etok as usize])
        off < src.count && src[off] >= 65 && src[off] <= 90
    }

    /// Records a local struct (`elemOrOwner`) or `Span<Struct>` (`elemTok | 0x8000_0000`) binding in `cur[8..32)`.
    pub static fun recordLocalSlot(nt: u32, val: u32, cur: inout Span<u32>) {
        if cur.count < 32 || val == 0 || val == 0xFFFF_FFFF { return }
        let ln = cur[6] as usize
        if ln < 12 {
            cur[8 +% (ln *% 2)] = nt
            cur[8 +% (ln *% 2) +% 1] = val
            cur[6] = (ln +% 1) as u32
        }
    }

    /// Looks up a local slot matching `wantSpanBit` (`0` = struct, `0x8000_0000` = `Span<Struct>`).
    private static fun lookupLocalSlot(_ src: Span<u8>, _ tokens: Span<u64>, _ cur: Span<u32>, _ variableToken: u32, wantSpanBit: u32) -> u32 {
        if cur.count < 8 || (variableToken as usize) >= tokens.count { return 0xFFFF_FFFF }
        let vh: u64 = AstArena.tokenHash(src, tokens[variableToken as usize])
        let n = cur[6] as usize
        for i in 0..n {
            let slot: usize = 8 +% (i *% 2)
            if slot +% 1 < cur.count && (cur[slot +% 1] & 0x8000_0000) == wantSpanBit {
                let stateToken = cur[slot] as usize
                if stateToken < tokens.count && AstArena.tokenHash(src, tokens[stateToken]) == vh { return cur[slot +% 1] & 0x7FFF_FFFF }
            }
        }
        0xFFFF_FFFF
    }

    pub static fun lookupLocalStructSpan(_ src: Span<u8>, _ tokens: Span<u64>, _ cur: Span<u32>, _ variableToken: u32) -> u32 {
        C11ExprOps.lookupLocalSlot(src, tokens, cur, variableToken, wantSpanBit: 0x8000_0000)
    }

    pub static fun lookupLocalStruct(_ src: Span<u8>, _ tokens: Span<u64>, _ cur: Span<u32>, _ variableToken: u32) -> u32 {
        C11ExprOps.lookupLocalSlot(src, tokens, cur, variableToken, wantSpanBit: 0)
    }

    pub static fun c11SpanElemKind(_ src: Span<u8>, _ tokens: Span<u64>, etok: u32) -> u32 {
        if (etok as usize) >= tokens.count { return 0 }
        let t: u64 = tokens[etok as usize]
        if AstArena.tokenIsWord(src, t, 0x343669, len: 3) { return 3 }
        if AstArena.tokenIsWord(src, t, 0x343675, len: 3) || AstArena.tokenIsWord(src, t, 0x657A697375, len: 5) { return 2 }
        (AstArena.tokenIsWord(src, t, 0x323375, len: 3) || AstArena.tokenIsWord(src, t, 0x323369, len: 3)) ? 1 : 0
    }

    private static fun parseSmallDec(_ src: Span<u8>, _ tok: u64) -> u64 {
        let off = (tok & 0xFFFF_FFFF) as usize
        let len = ((tok >> 32) & 0xF_FFFF) as usize
        var v: u64 = 0
        for i in 0..len {
            if off +% i >= src.count { break }
            let b: u8 = src[off +% i]
            if b == '_' { continue }
            if b < '0' || b > '9' { return 5000 }
            v = v *% 10 +% ((b -% '0') as u64)
            if v > 4096 { return v }
        }
        v
    }

    private static fun isElem1BOr4B(_ src: Span<u8>, _ tok: u64) -> u64
    spec { effects no_alloc, no_recursion } {
        if AstArena.tokenMatches(src, tok, b"u8") || AstArena.tokenMatches(src, tok, b"i8") || AstArena.tokenMatches(src, tok, b"bool") { return 1 }
        if AstArena.tokenMatches(src, tok, b"u16") || AstArena.tokenMatches(src, tok, b"i16") { return 2 }
        (AstArena.tokenMatches(src, tok, b"u32") || AstArena.tokenMatches(src, tok, b"i32") || AstArena.tokenMatches(src, tok, b"f32")) ? 4 : 0
    }

    private static fun isElem16B(_ src: Span<u8>, _ tok: u64) -> bool
    spec { effects no_alloc, no_recursion } {
        AstArena.tokenMatches(src, tok, b"u128") || AstArena.tokenMatches(src, tok, b"i128") || AstArena.tokenMatches(src, tok, b"Simd16")
            || AstArena.tokenMatches(src, tok, b"Simd4") || AstArena.tokenMatches(src, tok, b"Simd2") || AstArena.tokenMatches(src, tok, b"Simd4F32")
            || AstArena.tokenMatches(src, tok, b"Span") || AstArena.tokenMatches(src, tok, b"Str")
    }

    /// Exact primitive/built-in byte size for `Span<T>(capacity: N)` stack-vs-heap byte budgeting (`CH-10-1`).
    pub static fun elemBytesForToken(_ src: Span<u8>, _ tok: u64) -> u64
    spec { effects no_alloc, no_recursion } {
        let sm: u64 = C11ExprOps.isElem1BOr4B(src, tok)
        if sm != 0 { return sm }
        if AstArena.tokenMatches(src, tok, b"u64") || AstArena.tokenMatches(src, tok, b"i64") || AstArena.tokenMatches(src, tok, b"usize") || AstArena.tokenMatches(src, tok, b"isize") || AstArena.tokenMatches(src, tok, b"f64") { return 8 }
        C11ExprOps.isElem16B(src, tok) ? 16 : 64
    }

    private static fun spanElemBytesBeforeLabel(_ src: Span<u8>, _ tokens: Span<u64>, lblTok: u32) -> u64 {
        if lblTok < 3 || (lblTok as usize) >= tokens.count { return 8 }
        let closeIdx = (lblTok -% 2) as usize
        if tokenKind(tokens[closeIdx]) != 46 { return 8 }
        var depth: u32 = 1
        var j: usize = closeIdx
        for _step in 0..16 {
            if j == 0 { return 8 }
            j -%= 1
            let tk: u8 = tokenKind(tokens[j])
            if tk == 46 { depth +%= 1 }
            else if tk == 45 {
                depth -%= 1
                if depth == 0 { return (j +% 1) < closeIdx ? C11ExprOps.elemBytesForToken(src, tokens[j +% 1]) : 8 }
            }
        }
        8
    }

    /// Byte-size-aware `Span<T>(capacity: N)` mode decider (`0 = stack`, `1 = heap`, `2 = mapped`).
    pub static fun spanCtorModeWithElemBytes(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, rawLbl: u32, countExpr: u32,
        elemBytes: u64, forceHeap: bool
    ) -> u32 {
        if forceHeap { return 1 }
        let lblTok: u32 = rawLbl > 0 ? (rawLbl -% 1) : 0xFFFF_FFFF
        if (lblTok as usize) >= tokens.count { return 0 }
        let lt: u64 = tokens[lblTok as usize]
        if AstArena.tokenIsWord(src, lt, 0x70616568, len: 4) { return 1 }
        if AstArena.tokenIsWord(src, lt, 0x64657070616D, len: 6) { return 2 }
        if AstArena.tokenIsWord(src, lt, 0x7974696361706163, len: 8) {
            if AstArena.nodeKind(ast, countExpr) != AstKind.intLiteral { return 1 }
            let ct: u32 = AstArena.nodeToken(ast, countExpr)
            if (ct as usize) >= tokens.count { return 1 }
            let n: u64 = C11ExprOps.parseSmallDec(src, tokens[ct as usize])
            let stride: u64 = elemBytes > 0 ? elemBytes : 8
            return (n > 4096 || n *% stride > 4096) ? 1 : 0
        }
        0
    }

    pub static fun spanCtorMode(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, rawLbl: u32, countExpr: u32, forceHeap: bool) -> u32 {
        let lblTok: u32 = rawLbl > 0 ? (rawLbl -% 1) : 0xFFFF_FFFF
        let elemBytes: u64 = C11ExprOps.spanElemBytesBeforeLabel(src, tokens, lblTok: lblTok)
        C11ExprOps.spanCtorModeWithElemBytes(src, tokens, ast, rawLbl: rawLbl, countExpr: countExpr, elemBytes: elemBytes, forceHeap: forceHeap)
    }

    pub static fun putRawBufElemSuffix(isMk: bool, ek: u32, out: inout Span<u8>, cur: inout Span<u32>) {
        if isMk {
            if ek == 2 { C11ExprOps.putBytes(b"U64", &out, &cur) }
            else if ek == 1 { C11ExprOps.putBytes(b"U32", &out, &cur) }
            return
        }
        C11ExprOps.putBytes(ek == 2 ? b"_u64" : (ek == 1 ? b"_u32" : b"_u8"), &out, &cur)
    }

    /// Maps compact span kind (`0=u8`, `1=u32`, `2=u64`, `3=i64`) to its `SemaTy` span code.
    pub static fun spanKindToSemaSpan(_ sk: u32) -> u32 { sk == 0 ? SemaTy.typeSpanU8 : (sk == 1 ? SemaTy.typeSpanU32 : (sk == 3 ? SemaTy.typeSpanI64 : SemaTy.typeSpanU64)) }

    /// Maps compact span kind (`0=u8`, `1=u32`, `2=u64`, `3=i64`) to its `SemaTy` element code.
    pub static fun spanKindToSemaElem(_ sk: u32) -> u32 { sk == 0 ? SemaTy.typeU8 : (sk == 1 ? SemaTy.typeU32 : (sk == 3 ? SemaTy.typeI64 : SemaTy.typeU64)) }

    /// Maps an AST `typeNode` to compact span kind (`0=u8`, `1=u32`, `2=u64`, `3=i64`).
    pub static fun spanKindFromTypeNode(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, typeNode: u32) -> u32 {
        if typeNode == 0 { return 2 }
        let ty: u32 = SemaTable.resolveType(src, tokens, ast, typeNode)
        ty == SemaTy.typeSpanU8 ? 0 : ((ty == SemaTy.typeSpanU32 || ty == 28) ? 1 : (ty == SemaTy.typeSpanI64 ? 3 : 2))
    }

    /// Returns `true` iff AST `node` is a C11 compile-time constant scalar expression.
    pub static fun isConstSpanElem(_ ast: Span<u32>, node: u32) -> bool {
        if node == 0 { return false }
        let k: u32 = AstArena.nodeKind(ast, node)
        if k == AstKind.intLiteral || k == AstKind.boolLiteral { return true }
        k == AstKind.unary && (AstArena.nodeAux(ast, node) == 53 || AstArena.nodeAux(ast, node) == 70) && AstArena.nodeKind(ast, AstArena.nodeA(ast, node)) == AstKind.intLiteral
    }

    /// Returns `true` iff `node` is a non-empty constant-element array literal `[c0, c1, ...]`.
    pub static fun isConstArrayLit(_ ast: Span<u32>, _ extra: Span<u32>, node: u32) -> bool {
        if node == 0 || AstArena.nodeKind(ast, node) != AstKind.structLiteral || (AstArena.nodeAux(ast, node) & 0x8000) != 0 { return false }
        let off = AstArena.nodeA(ast, node) as usize
        let cnt = AstArena.nodeB(ast, node) as usize
        if cnt == 0 || off +% cnt > extra.count { return false }
        for i in 0..cnt { if !C11ExprOps.isConstSpanElem(ast, node: extra[off +% i]) { return false } }
        true
    }

    private static fun emitConstElem(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, node: u32, out: inout Span<u8>, cur: inout Span<u32>) {
        let k: u32 = AstArena.nodeKind(ast, node)
        if k == AstKind.intLiteral { C11Buf.putIntToken(src, tokens, AstArena.nodeToken(ast, node), &out, &cur) }
        else if k == AstKind.boolLiteral { C11ExprOps.putBytes(AstArena.nodeAux(ast, node) != 0 ? b"true" : b"false", &out, &cur) }
        else {
            C11Buf.putB(&out, &cur, AstArena.nodeAux(ast, node) == 53 ? '-' : '~')
            C11Buf.putIntToken(src, tokens, AstArena.nodeToken(ast, AstArena.nodeA(ast, node)), &out, &cur)
        }
    }

    /// Looks up a hoisted/typed `Span` array literal entry for `node` in `cur[948..960)` (`0` if absent).
    pub static fun lookupSpanLit(_ cur: Span<u32>, node: u32) -> u32 {
        if cur.count < 960 { return 0 }
        let n = cur[61] as usize
        for i in 0..n {
            if i >= 12 { break }
            if (cur[948 +% i] & 0xFFFFF) == (node & 0xFFFFF) { return cur[948 +% i] }
        }
        0
    }

    private static fun recordAndEmitSpanLit(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        litNode: u32, sk: u32, allowStatic: bool, out: inout Span<u8>, cur: inout Span<u32>
    ) {
        if cur.count < 960 || (AstArena.nodeAux(ast, litNode) & 0x8000) != 0 { return }
        let cnt = AstArena.nodeB(ast, litNode) as usize
        let idx = cur[61] as usize
        if cnt == 0 || idx >= 12 { return }
        let isStatic: bool = allowStatic && C11ExprOps.isConstArrayLit(ast, extra, node: litNode)
        cur[948 +% idx] = (litNode & 0xFFFFF) | ((sk & 3) << 20) | (isStatic ? 0x0040_0000 : 0) | ((idx as u32) << 23)
        cur[61] = (idx +% 1) as u32
        if !isStatic { return }
        let off = AstArena.nodeA(ast, litNode) as usize
        C11ExprOps.putBytes(b"\nstatic const ", &out, &cur)
        C11Buf.putCType(&out, &cur, C11ExprOps.spanKindToSemaElem(sk))
        C11ExprOps.putBytes(b" _al_lit_", &out, &cur)
        C11Buf.putU32(&out, &cur, cur[60])
        C11Buf.putB(&out, &cur, '_')
        C11Buf.putU32(&out, &cur, idx as u32)
        C11ExprOps.putBytes(b"[] = { ", &out, &cur)
        for i in 0..cnt {
            if i > 0 { C11ExprOps.putBytes(b", ", &out, &cur) }
            C11ExprOps.emitConstElem(src, tokens, ast, node: extra[off +% i], &out, &cur)
        }
        C11ExprOps.putBytes(b" };\n", &out, &cur)
    }

    private static fun scanExprLits(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        expr: u32, sk: u32, allowStatic: bool, depth: u32, out: inout Span<u8>, cur: inout Span<u32>
    ) {
        if expr == 0 || depth > 12 { return }
        let k: u32 = AstArena.nodeKind(ast, expr)
        if k == AstKind.structLiteral {
            C11ExprOps.recordAndEmitSpanLit(src, tokens, ast, extra, litNode: expr, sk: sk, allowStatic: allowStatic, &out, &cur)
            return
        }
        if k == AstKind.ternary {
            let p = AstArena.nodeB(ast, expr) as usize
            if p +% 1 < extra.count {
                C11ExprOps.scanExprLits(src, tokens, ast, extra, expr: extra[p], sk: sk, allowStatic: allowStatic, depth: depth +% 1, &out, &cur)
                C11ExprOps.scanExprLits(src, tokens, ast, extra, expr: extra[p +% 1], sk: sk, allowStatic: allowStatic, depth: depth +% 1, &out, &cur)
            }
        } else if k == AstKind.call {
            let off = AstArena.nodeB(ast, expr) as usize
            for i in 0..(AstArena.nodeAux(ast, expr) as usize) {
                if off +% i < extra.count { C11ExprOps.scanExprLits(src, tokens, ast, extra, expr: AstArena.nodeA(ast, extra[off +% i]), sk: 2, allowStatic: true, depth: depth +% 1, &out, &cur) }
            }
        } else if k == AstKind.unary || k == AstKind.castExpression || k == 44 {
            C11ExprOps.scanExprLits(src, tokens, ast, extra, expr: AstArena.nodeA(ast, expr), sk: sk, allowStatic: allowStatic, depth: depth +% 1, &out, &cur)
        }
    }

    private static fun scanBlockLits(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        blk: u32, retSk: u32, isRoot: bool, depth: u32, out: inout Span<u8>, cur: inout Span<u32>
    ) {
        if blk == 0 || depth > 12 { return }
        if AstArena.nodeKind(ast, blk) != AstKind.block {
            C11ExprOps.scanStmtLits(src, tokens, ast, extra, stmt: blk, retSk: retSk, isTail: isRoot, depth: depth +% 1, &out, &cur)
            return
        }
        let off = AstArena.nodeA(ast, blk) as usize
        let cnt = AstArena.nodeB(ast, blk) as usize
        for i in 0..cnt {
            if off +% i >= extra.count { break }
            C11ExprOps.scanStmtLits(src, tokens, ast, extra, stmt: extra[off +% i], retSk: retSk, isTail: isRoot && i +% 1 == cnt, depth: depth +% 1, &out, &cur)
        }
    }

    private static fun scanCtrlLits(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        stmt: u32, retSk: u32, isTail: bool, depth: u32, out: inout Span<u8>, cur: inout Span<u32>
    ) {
        let k: u32 = AstArena.nodeKind(ast, stmt)
        if k == AstKind.ifStatement {
            let p = AstArena.nodeB(ast, stmt) as usize
            if p +% 1 < extra.count {
                C11ExprOps.scanBlockLits(src, tokens, ast, extra, blk: extra[p], retSk: retSk, isRoot: isTail, depth: depth +% 1, &out, &cur)
                C11ExprOps.scanBlockLits(src, tokens, ast, extra, blk: extra[p +% 1], retSk: retSk, isRoot: isTail, depth: depth +% 1, &out, &cur)
            }
        } else if k == AstKind.forRange || k == AstKind.forCondition || k == AstKind.forIn {
            C11ExprOps.scanBlockLits(src, tokens, ast, extra, blk: AstArena.nodeB(ast, stmt), retSk: retSk, isRoot: false, depth: depth +% 1, &out, &cur)
        } else if k == AstKind.switchStatement {
            let off = AstArena.nodeB(ast, stmt) as usize
            for i in 0..(AstArena.nodeAux(ast, stmt) as usize) {
                if off +% i < extra.count { C11ExprOps.scanBlockLits(src, tokens, ast, extra, blk: AstArena.nodeB(ast, extra[off +% i]), retSk: retSk, isRoot: isTail, depth: depth +% 1, &out, &cur) }
            }
        }
    }

    private static fun scanStmtLits(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        stmt: u32, retSk: u32, isTail: bool, depth: u32, out: inout Span<u8>, cur: inout Span<u32>
    ) {
        let k: u32 = AstArena.nodeKind(ast, stmt)
        if k == AstKind.letStatement || k == AstKind.variableStatement {
            C11ExprOps.scanExprLits(src, tokens, ast, extra, expr: AstArena.nodeB(ast, stmt), sk: C11ExprOps.spanKindFromTypeNode(src, tokens, ast, typeNode: AstArena.nodeA(ast, stmt)), allowStatic: k == AstKind.letStatement, depth: depth +% 1, &out, &cur)
        } else if k == AstKind.returnStatement || k == AstKind.expressionStatement {
            C11ExprOps.scanExprLits(src, tokens, ast, extra, expr: AstArena.nodeA(ast, stmt), sk: (k == AstKind.returnStatement || isTail) ? retSk : 2, allowStatic: true, depth: depth +% 1, &out, &cur)
        } else if k == AstKind.assignStatement {
            C11ExprOps.scanExprLits(src, tokens, ast, extra, expr: AstArena.nodeB(ast, stmt), sk: 2, allowStatic: false, depth: depth +% 1, &out, &cur)
        } else {
            C11ExprOps.scanCtrlLits(src, tokens, ast, extra, stmt: stmt, retSk: retSk, isTail: isTail, depth: depth, &out, &cur)
        }
    }

    /// Pre-hoists constant-element immutable `Span<T> = [...]` literals inside `body` to file-scope `static const` arrays (`t602`).
    pub static fun hoistSpanLiteralsInFn(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        body: u32, retTypeNode: u32, out: inout Span<u8>, cur: inout Span<u32>
    ) {
        if cur.count < 960 || body == 0 { return }
        cur[60] = cur[60] +% 1
        cur[61] = 0
        C11ExprOps.scanBlockLits(src, tokens, ast, extra, blk: body, retSk: C11ExprOps.spanKindFromTypeNode(src, tokens, ast, typeNode: retTypeNode), isRoot: true, depth: 0, &out, &cur)
    }

    /// Returns `true` iff `functionNode` is an `operator fun` or `ValueDeriveSynth`-injected `hash(_alSynthHasher)`.
    pub static fun isSkippableSynthOrOpFun(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, functionNode: u32) -> bool {
        if ((AstArena.nodeAux(ast, functionNode) >> 5) & 7) != 0 { return true }
        let fnTok = AstArena.nodeToken(ast, functionNode) as usize
        if fnTok >= tokens.count || !AstArena.tokenMatches(src, tokens[fnTok], b"hash") { return false }
        let mOff = AstArena.nodeA(ast, functionNode) as usize
        if mOff +% 1 >= extra.count || extra[mOff +% 1] != 2 { return false }
        let pOff = extra[mOff] as usize
        let p1 = pOff +% 1 < extra.count ? (AstArena.nodeToken(ast, extra[pOff +% 1]) as usize) : tokens.count
        p1 < tokens.count && AstArena.tokenMatches(src, tokens[p1], b"_alSynthHasher")
    }

    private static fun protoBitForTok(_ src: Span<u8>, _ tokens: Span<u64>, tok: u32, isConformance: bool) -> u32 {
        if (tok as usize) >= tokens.count { return 0 }
        let t: u64 = tokens[tok as usize]
        if isConformance { return AstArena.tokenMatches(src, t, b"Equatable") ? 1 : (AstArena.tokenMatches(src, t, b"Hashable") ? 2 : (AstArena.tokenMatches(src, t, b"CustomStringConvertible") ? 4 : 0)) }
        AstArena.tokenMatches(src, t, b"equals") ? 1 : (AstArena.tokenMatches(src, t, b"hash") ? 2 : (AstArena.tokenMatches(src, t, b"description") ? 4 : 0))
    }

    /// Returns protocol synthesis bitmask (`1=Equatable`, `2=Hashable`, `4=CustomStringConvertible`) for a struct.
    pub static fun structProtoMask(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, stateNode: u32) -> u32 {
        let mOff = AstArena.nodeA(ast, stateNode) as usize
        let mCnt = AstArena.nodeB(ast, stateNode) as usize
        var want: u32 = 0
        var manual: u32 = 0
        var hasFields = false
        for j in 0..mCnt {
            if mOff +% j >= extra.count { break }
            let m: u32 = extra[mOff +% j]
            let mk: u32 = AstArena.nodeKind(ast, m)
            if mk == AstKind.fieldDeclaration { hasFields = true }
            else if mk == AstKind.conformanceDeclaration && AstArena.nodeAux(ast, m) == 0 { want |= C11ExprOps.protoBitForTok(src, tokens, tok: AstArena.nodeToken(ast, m), isConformance: true) }
            else if mk == AstKind.funDeclaration && !C11ExprOps.isSkippableSynthOrOpFun(src, tokens, ast, extra, functionNode: m) { manual |= C11ExprOps.protoBitForTok(src, tokens, tok: AstArena.nodeToken(ast, m), isConformance: false) }
        }
        hasFields ? (want & ~manual) : 0
    }
}

test "C11ExprOps emits C11 binary ops, enforces 4096-byte ceiling, and hoists static const Span literals" {
    var out = Span<u8>(stack: 256)
    var cur = Span<u32>(stack: 1024)
    C11ExprOps.emitBinaryOpcode(48, &out, &cur)
    C11ExprOps.emitBinaryOpcode(90, &out, &cur)
    C11ExprOps.emitBinaryOpcode(66, &out, &cur)
    expect(cur[0] == 12 && out[1] == '=' && out[5] == '<' && out[9] == '&')
    let src: Span<u8> = "Span<u64>(capacity:512) 513 Simd16"
    var toks = Span<u64>(stack: 10)
    toks[0] = ((25 as u64) << 56) | ((4 as u64) << 32) | 0
    toks[1] = ((45 as u64) << 56) | ((1 as u64) << 32) | 4
    toks[2] = ((25 as u64) << 56) | ((3 as u64) << 32) | 5
    toks[3] = ((46 as u64) << 56) | ((1 as u64) << 32) | 8
    toks[4] = ((35 as u64) << 56) | ((1 as u64) << 32) | 9
    toks[5] = ((25 as u64) << 56) | ((8 as u64) << 32) | 10
    toks[6] = ((41 as u64) << 56) | ((1 as u64) << 32) | 18
    toks[7] = ((26 as u64) << 56) | ((3 as u64) << 32) | 19
    toks[8] = ((26 as u64) << 56) | ((3 as u64) << 32) | 24
    toks[9] = ((25 as u64) << 56) | ((6 as u64) << 32) | 28
    var ast = Span<u32>(stack: 32)
    var extra = Span<u32>(stack: 16)
    var st = Span<u32>(stack: 8)
    AstArena.initializeState(&st)
    let lit512: u32 = AstArena.alloc(&ast, &st, kind: AstKind.intLiteral, aux: 0, tok: 7, a: 0, b: 0)
    let lit513: u32 = AstArena.alloc(&ast, &st, kind: AstKind.intLiteral, aux: 0, tok: 8, a: 0, b: 0)
    expect(C11ExprOps.spanCtorMode(src, toks, ast, rawLbl: 6, countExpr: lit512, forceHeap: false) == 0)
    expect(C11ExprOps.spanCtorMode(src, toks, ast, rawLbl: 6, countExpr: lit513, forceHeap: false) == 1)
    expect(C11ExprOps.elemBytesForToken(src, toks[9]) == 16)
    extra[0] = lit512
    extra[1] = lit513
    let arrN: u32 = AstArena.alloc(&ast, &st, kind: AstKind.structLiteral, aux: 2, tok: 0, a: 0, b: 2)
    extra[2] = AstArena.alloc(&ast, &st, kind: AstKind.returnStatement, aux: 0, tok: 0, a: arrN, b: 0)
    let blk: u32 = AstArena.alloc(&ast, &st, kind: AstKind.block, aux: 0, tok: 0, a: 2, b: 1)
    cur[0] = 0
    C11ExprOps.hoistSpanLiteralsInFn(src, toks, ast, extra, body: blk, retTypeNode: 0, &out, &cur)
    expect(cur[61] == 1 && (C11ExprOps.lookupSpanLit(cur, node: arrN) & 0x0040_0000) != 0 && cur[0] > 20)
}
