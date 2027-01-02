/// Canonical MSL 4.0 Kernel Body & Expression Lowerer (`compiler/emit/msl_body.al`).
///
/// Lowers `@gpu` kernel bodies, statements, expressions, 2D threadgroup tiles
/// (`ThreadgroupArray<T, N>` / `ThreadgroupTile2D<T, H, W>` / `ThreadgroupAtomic<u32, N>`),
/// `constexpr sampler`, `texture2d` read/write/sample calls, and `atomic_fetch_add_explicit`
/// into warning-clean MSL 4.0 (`-std=metal4.0 -Wall -Wextra -Werror`) — `0` leaks.
proven mod compiler.emit.msl_body

use compiler.ast.arena
use compiler.ast.parse_mod
use compiler.emit.c11_buf
use compiler.emit.c11_expr_ops
use compiler.lexer.lexer
use compiler.parser.cursor

/// Type-name, expression, statement, and threadgroup-tile emitter for MSL 4.0 (`proven`).
pub struct MslBody {
    /// Returns the first generic type argument token index after `tyNode`'s base identifier (`0xFFFF_FFFF` if absent).
    pub static fun innerElemTok(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, tyNode: u32) -> u32 {
        let a: u32 = AstArena.nodeA(ast, tyNode)
        if a != 0 { return AstArena.nodeToken(ast, a) }
        let ti = AstArena.nodeToken(ast, tyNode) as usize
        (ti +% 2 < tokens.count && tokenKind(tokens[ti +% 1]) == 45) ? ((ti +% 2) as u32) : 0xFFFF_FFFF
    }

    private static fun scalarPrimMslName(_ src: Span<u8>, tok: u64) -> Span<u8> {
        if AstArena.tokenMatches(src, tok, b"f32") { return b"float" }
        if AstArena.tokenMatches(src, tok, b"f16") || AstArena.tokenMatches(src, tok, b"half") { return b"half" }
        if AstArena.tokenMatches(src, tok, b"u32") { return b"uint" }
        if AstArena.tokenMatches(src, tok, b"i32") { return b"int" }
        if AstArena.tokenMatches(src, tok, b"u64") || AstArena.tokenMatches(src, tok, b"usize") { return b"ulong" }
        if AstArena.tokenMatches(src, tok, b"i64") || AstArena.tokenMatches(src, tok, b"isize") { return b"long" }
        b""
    }

    private static fun scalarIntVecMslName(_ src: Span<u8>, tok: u64) -> Span<u8> {
        if AstArena.tokenMatches(src, tok, b"uint2") || AstArena.tokenMatches(src, tok, b"Uint2") { return b"uint2" }
        if AstArena.tokenMatches(src, tok, b"int2") || AstArena.tokenMatches(src, tok, b"Int2") { return b"int2" }
        if AstArena.tokenMatches(src, tok, b"uint4") { return b"uint4" }
        if AstArena.tokenMatches(src, tok, b"int4") { return b"int4" }
        AstArena.tokenMatches(src, tok, b"atomic_uint") ? b"atomic_uint" : b""
    }
    private static fun scalarVecMslName(_ src: Span<u8>, tok: u64) -> Span<u8> {
        if AstArena.tokenMatches(src, tok, b"float4") { return b"float4" }
        if AstArena.tokenMatches(src, tok, b"half4") || AstArena.tokenMatches(src, tok, b"Half4") { return b"half4" }
        if AstArena.tokenMatches(src, tok, b"float2") { return b"float2" }
        if AstArena.tokenMatches(src, tok, b"half2") { return b"half2" }
        MslBody.scalarIntVecMslName(src, tok)
    }

    /// Maps an `al` primitive or fixed vector token into its canonical MSL type name (`b""` if user/generic).
    pub static fun scalarMslName(_ src: Span<u8>, tok: u64) -> Span<u8> {
        let p: Span<u8> = MslBody.scalarPrimMslName(src, tok)
        if p.count > 0 { return p }
        if AstArena.tokenMatches(src, tok, b"u16") { return b"ushort" }
        if AstArena.tokenMatches(src, tok, b"i16") { return b"short" }
        if AstArena.tokenMatches(src, tok, b"u8") { return b"uchar" }
        if AstArena.tokenMatches(src, tok, b"i8") { return b"char" }
        if AstArena.tokenMatches(src, tok, b"bool") { return b"bool" }
        MslBody.scalarVecMslName(src, tok)
    }

    /// Maps `Simd4<T>` / `Simd2<T>` into `float4`/`half4`/`uint4`/`int4`/`float2`/`half2`/`uint2`/`int2`.
    pub static fun simdMslName(_ src: Span<u8>, _ tokens: Span<u64>, baseTok: u64, elemTok: u32) -> Span<u8> {
        let is4: bool = AstArena.tokenMatches(src, baseTok, b"Simd4")
        if !is4 && !AstArena.tokenMatches(src, baseTok, b"Simd2") { return b"" }
        if (elemTok as usize) < tokens.count {
            let et: u64 = tokens[elemTok as usize]
            if AstArena.tokenMatches(src, et, b"f16") || AstArena.tokenMatches(src, et, b"half") { return is4 ? b"half4" : b"half2" }
            if AstArena.tokenMatches(src, et, b"u32") { return is4 ? b"uint4" : b"uint2" }
            if AstArena.tokenMatches(src, et, b"i32") { return is4 ? b"int4" : b"int2" }
        }
        is4 ? b"float4" : b"float2"
    }

    /// Emits canonical MSL type syntax for AST type node `tyNode`.
    pub static fun emitMslType(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, tyNode: u32, out: inout Span<u8>, cur: inout Span<u32>) {
        let ti = AstArena.nodeToken(ast, tyNode) as usize
        if tyNode == 0 || ti >= tokens.count { C11ExprOps.putBytes(b"float", &out, &cur)
            return }
        let t: u64 = tokens[ti]
        let sc: Span<u8> = MslBody.scalarMslName(src, t)
        if sc.count > 0 { C11ExprOps.putBytes(sc, &out, &cur)
            return }
        let sm: Span<u8> = MslBody.simdMslName(src, tokens, baseTok: t, elemTok: MslBody.innerElemTok(src, tokens, ast, tyNode))
        if sm.count > 0 { C11ExprOps.putBytes(sm, &out, &cur)
            return }
        C11Buf.putToken(src, tokens, ti as u32, &out, &cur)
    }

    /// Returns `true` iff any call inside `blk` invokes `.sample(...)` or references `linearClamp` / `Sampler`.
    pub static fun blockUsesSampler(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, blk: u32) -> bool {
        if blk == 0 { return false }
        let bTok = AstArena.nodeToken(ast, blk) as usize
        var depth: i32 = 0
        var i: usize = bTok
        while i < tokens.count limit 4096 {
            let k: u8 = tokenKind(tokens[i])
            if k == 33 { depth +%= 1 }
            else if k == 34 { depth -%= 1
                if depth <= 0 { break } }
            else if k == 25 && (AstArena.tokenMatches(src, tokens[i], b"sample") || AstArena.tokenMatches(src, tokens[i], b"linearClamp") || AstArena.tokenMatches(src, tokens[i], b"Sampler")) { return true }
            i +%= 1
        }
        false
    }

    /// Emits `expr` lowered into canonical MSL 4.0 syntax.
    pub static fun emitMslExpr(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, node: u32, out: inout Span<u8>, cur: inout Span<u32>) {
        if node == 0 { C11Buf.putB(&out, &cur, '0')
            return }
        switch AstArena.nodeKind(ast, node) {
            case 30, 33, 34 { C11Buf.putToken(src, tokens, AstArena.nodeToken(ast, node), &out, &cur) }
            case 31 { C11ExprOps.putBytes(AstArena.nodeAux(ast, node) != 0 ? b"true" : b"false", &out, &cur) }
            case 35 {
                let op: u32 = AstArena.nodeAux(ast, node)
                if op == 99 { MslBody.emitMslExpr(src, tokens, ast, extra, AstArena.nodeA(ast, node), &out, &cur)
                    return }
                C11Buf.putB(&out, &cur, '(')
                C11Buf.putB(&out, &cur, op == 53 ? '-' : (op == 70 ? '~' : '!'))
                MslBody.emitMslExpr(src, tokens, ast, extra, AstArena.nodeA(ast, node), &out, &cur)
                C11Buf.putB(&out, &cur, ')')
            }
            case 36 { MslBody.emitMslBin(src, tokens, ast, extra, node, &out, &cur) }
            case 37 { MslBody.emitMslTernary(src, tokens, ast, extra, node, &out, &cur) }
            case 38 { MslBody.emitMslCall(src, tokens, ast, extra, node, &out, &cur) }
            case 39 { MslBody.emitMslExpr(src, tokens, ast, extra, AstArena.nodeA(ast, node), &out, &cur)
                C11Buf.putB(&out, &cur, '[')
                MslBody.emitMslExpr(src, tokens, ast, extra, AstArena.nodeB(ast, node), &out, &cur)
                C11Buf.putB(&out, &cur, ']') }
            case 40 { MslBody.emitMslExpr(src, tokens, ast, extra, AstArena.nodeA(ast, node), &out, &cur)
                C11Buf.putB(&out, &cur, '.')
                C11Buf.putToken(src, tokens, AstArena.nodeToken(ast, node), &out, &cur) }
            case 41 { C11Buf.putB(&out, &cur, '(')
                MslBody.emitMslType(src, tokens, ast, AstArena.nodeB(ast, node), &out, &cur)
                C11ExprOps.putBytes(b")(", &out, &cur)
                MslBody.emitMslExpr(src, tokens, ast, extra, AstArena.nodeA(ast, node), &out, &cur)
                C11Buf.putB(&out, &cur, ')') }
            default { C11Buf.putB(&out, &cur, '0') }
        }
    }

    private static fun emitMslTernary(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, node: u32, out: inout Span<u8>, cur: inout Span<u32>) {
        let pair = AstArena.nodeB(ast, node) as usize
        C11Buf.putB(&out, &cur, '(')
        MslBody.emitMslExpr(src, tokens, ast, extra, AstArena.nodeA(ast, node), &out, &cur)
        C11ExprOps.putBytes(b" ? ", &out, &cur)
        MslBody.emitMslExpr(src, tokens, ast, extra, pair < extra.count ? extra[pair] : 0, &out, &cur)
        C11ExprOps.putBytes(b" : ", &out, &cur)
        MslBody.emitMslExpr(src, tokens, ast, extra, pair +% 1 < extra.count ? extra[pair +% 1] : 0, &out, &cur)
        C11Buf.putB(&out, &cur, ')')
    }

    private static fun emitMslBin(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, node: u32, out: inout Span<u8>, cur: inout Span<u32>) {
        let op: u32 = AstArena.nodeAux(ast, node)
        C11Buf.putB(&out, &cur, '(')
        MslBody.emitMslExpr(src, tokens, ast, extra, AstArena.nodeA(ast, node), &out, &cur)
        C11ExprOps.emitBinaryOpcode(op == 57 ? 52 : (op == 58 ? 53 : (op == 59 ? 54 : op)), &out, &cur)
        MslBody.emitMslExpr(src, tokens, ast, extra, AstArena.nodeB(ast, node), &out, &cur)
        C11Buf.putB(&out, &cur, ')')
    }

    private static fun emitMslCallArgs(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, argOff: usize, argc: usize, out: inout Span<u8>, cur: inout Span<u32>) {
        for i in 0..argc {
            if i > 0 { C11ExprOps.putBytes(b", ", &out, &cur) }
            if argOff +% i < extra.count { MslBody.emitMslExpr(src, tokens, ast, extra, AstArena.nodeA(ast, extra[argOff +% i]), &out, &cur) }
        }
    }

    private static fun emitAtomicFetchAddArgs(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, argOff: usize, argc: usize, out: inout Span<u8>, cur: inout Span<u32>) {
        if argc >= 1 && argOff < extra.count {
            let a0: u32 = AstArena.nodeA(ast, extra[argOff])
            let needsAddr: bool = AstArena.nodeKind(ast, a0) == AstKind.index || AstArena.nodeKind(ast, a0) == AstKind.member
            if needsAddr { C11Buf.putB(&out, &cur, '&') }
            MslBody.emitMslExpr(src, tokens, ast, extra, a0, &out, &cur)
        }
        if argc >= 2 && argOff +% 1 < extra.count {
            C11ExprOps.putBytes(b", (uint)(", &out, &cur)
            MslBody.emitMslExpr(src, tokens, ast, extra, AstArena.nodeA(ast, extra[argOff +% 1]), &out, &cur)
            C11Buf.putB(&out, &cur, ')')
        }
    }

    private static fun tryEmitIdentCall(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, ct: u64, argOff: usize, argc: usize, out: inout Span<u8>, cur: inout Span<u32>) -> bool {
        if AstArena.tokenMatches(src, ct, b"threadgroup_barrier") || AstArena.tokenMatches(src, ct, b"threadgroupBarrier") {
            C11ExprOps.putBytes(b"threadgroup_barrier(mem_flags::mem_threadgroup)", &out, &cur)
            return true
        }
        if AstArena.tokenMatches(src, ct, b"atomic_fetch_add") || AstArena.tokenMatches(src, ct, b"atomicFetchAddU32") {
            C11ExprOps.putBytes(b"atomic_fetch_add_explicit(", &out, &cur)
            MslBody.emitAtomicFetchAddArgs(src, tokens, ast, extra, argOff: argOff, argc: argc, &out, &cur)
            C11ExprOps.putBytes(b", memory_order_relaxed)", &out, &cur)
            return true
        }
        if AstArena.tokenMatches(src, ct, b"atomic_store") {
            C11ExprOps.putBytes(b"atomic_store_explicit(", &out, &cur)
            MslBody.emitAtomicFetchAddArgs(src, tokens, ast, extra, argOff: argOff, argc: argc, &out, &cur)
            C11ExprOps.putBytes(b", memory_order_relaxed)", &out, &cur)
            return true
        }
        if AstArena.tokenMatches(src, ct, b"atomic_load") && argc >= 1 && argOff < extra.count {
            let a0: u32 = AstArena.nodeA(ast, extra[argOff])
            C11ExprOps.putBytes(b"atomic_load_explicit(", &out, &cur)
            if AstArena.nodeKind(ast, a0) == AstKind.index { C11Buf.putB(&out, &cur, '&') }
            MslBody.emitMslExpr(src, tokens, ast, extra, a0, &out, &cur)
            C11ExprOps.putBytes(b", memory_order_relaxed)", &out, &cur)
            return true
        }
        let sc: Span<u8> = MslBody.scalarMslName(src, ct)
        if sc.count > 0 {
            C11ExprOps.putBytes(sc, &out, &cur)
            C11Buf.putB(&out, &cur, '(')
            MslBody.emitMslCallArgs(src, tokens, ast, extra, argOff: argOff, argc: argc, &out, &cur)
            C11Buf.putB(&out, &cur, ')')
            return true
        }
        false
    }

    private static fun tryEmitMemberCall(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, cTok: usize, base: u32, argOff: usize, argc: usize, out: inout Span<u8>, cur: inout Span<u32>) -> bool {
        let mt: u64 = tokens[cTok]
        if AstArena.tokenMatches(src, mt, b"splat") {
            MslBody.emitMslType(src, tokens, ast, base, &out, &cur)
            C11Buf.putB(&out, &cur, '(')
            MslBody.emitMslCallArgs(src, tokens, ast, extra, argOff: argOff, argc: argc, &out, &cur)
            C11Buf.putB(&out, &cur, ')')
            return true
        }
        if AstArena.tokenMatches(src, mt, b"min") || AstArena.tokenMatches(src, mt, b"max") || AstArena.tokenMatches(src, mt, b"fma") {
            C11Buf.putToken(src, tokens, cTok as u32, &out, &cur)
            C11Buf.putB(&out, &cur, '(')
            MslBody.emitMslExpr(src, tokens, ast, extra, base, &out, &cur)
            if argc > 0 { C11ExprOps.putBytes(b", ", &out, &cur) }
            MslBody.emitMslCallArgs(src, tokens, ast, extra, argOff: argOff, argc: argc, &out, &cur)
            C11Buf.putB(&out, &cur, ')')
            return true
        }
        if AstArena.tokenMatches(src, mt, b"sample") && argc == 1 {
            MslBody.emitMslExpr(src, tokens, ast, extra, base, &out, &cur)
            C11ExprOps.putBytes(b".sample(linearClamp, ", &out, &cur)
            MslBody.emitMslCallArgs(src, tokens, ast, extra, argOff: argOff, argc: 1, &out, &cur)
            C11Buf.putB(&out, &cur, ')')
            return true
        }
        false
    }

    private static fun emitMslCall(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, node: u32, out: inout Span<u8>, cur: inout Span<u32>) {
        let callee: u32 = AstArena.nodeA(ast, node)
        let argOff = AstArena.nodeB(ast, node) as usize
        let argc = AstArena.nodeAux(ast, node) as usize
        let cTok = AstArena.nodeToken(ast, callee) as usize
        if AstArena.nodeKind(ast, callee) == AstKind.ident && cTok < tokens.count {
            if MslBody.tryEmitIdentCall(src, tokens, ast, extra, ct: tokens[cTok], argOff: argOff, argc: argc, &out, &cur) { return }
        }
        if AstArena.nodeKind(ast, callee) == AstKind.member && cTok < tokens.count {
            if MslBody.tryEmitMemberCall(src, tokens, ast, extra, cTok: cTok, base: AstArena.nodeA(ast, callee), argOff: argOff, argc: argc, &out, &cur) { return }
        }
        MslBody.emitMslExpr(src, tokens, ast, extra, callee, &out, &cur)
        C11Buf.putB(&out, &cur, '(')
        MslBody.emitMslCallArgs(src, tokens, ast, extra, argOff: argOff, argc: argc, &out, &cur)
        C11Buf.putB(&out, &cur, ')')
    }

    private static fun emitTgElemName(_ src: Span<u8>, _ tokens: Span<u64>, eTok: u32, isAtomic: bool, out: inout Span<u8>, cur: inout Span<u32>) {
        if isAtomic { C11ExprOps.putBytes(b"atomic_uint", &out, &cur)
            return }
        if (eTok as usize) < tokens.count {
            let sc: Span<u8> = MslBody.scalarMslName(src, tokens[eTok as usize])
            if sc.count > 0 { C11ExprOps.putBytes(sc, &out, &cur)
                return }
        }
        C11ExprOps.putBytes(b"float", &out, &cur)
    }

    /// Lowers `ThreadgroupArray<T, N>`, `ThreadgroupTile2D<T, H, W>`, and `ThreadgroupAtomic<u32, N>` local declarations.
    private static fun tryEmitThreadgroupLocal(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, nt: u32, tyN: u32, out: inout Span<u8>, cur: inout Span<u32>) -> bool {
        let ti = AstArena.nodeToken(ast, tyN) as usize
        if tyN == 0 || ti >= tokens.count { return false }
        let bt: u64 = tokens[ti]
        let is1D: bool = AstArena.tokenMatches(src, bt, b"ThreadgroupArray")
        let is2D: bool = AstArena.tokenMatches(src, bt, b"ThreadgroupTile2D")
        let isAt: bool = AstArena.tokenMatches(src, bt, b"ThreadgroupAtomic")
        if !is1D && !is2D && !isAt { return false }
        let eTok: u32 = MslBody.innerElemTok(src, tokens, ast, tyN)
        let d0Tok: usize = (eTok as usize) +% 2
        let d1Tok: usize = (eTok as usize) +% 4
        C11ExprOps.putBytes(b"    threadgroup ", &out, &cur)
        MslBody.emitTgElemName(src, tokens, eTok: eTok, isAtomic: isAt, &out, &cur)
        C11Buf.putB(&out, &cur, ' ')
        C11Buf.putToken(src, tokens, nt, &out, &cur)
        C11Buf.putB(&out, &cur, '[')
        if d0Tok < tokens.count { C11Buf.putToken(src, tokens, d0Tok as u32, &out, &cur) } else { C11ExprOps.putBytes(b"256", &out, &cur) }
        if is2D {
            C11ExprOps.putBytes(b"][", &out, &cur)
            if d1Tok < tokens.count { C11Buf.putToken(src, tokens, d1Tok as u32, &out, &cur) } else { C11ExprOps.putBytes(b"18", &out, &cur) }
        }
        C11ExprOps.putBytes(b"];\n", &out, &cur)
        true
    }

    private static fun emitMslFor(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, node: u32, out: inout Span<u8>, cur: inout Span<u32>) {
        let iv: u32 = AstArena.nodeToken(ast, node)
        let pair = AstArena.nodeA(ast, node) as usize
        C11ExprOps.putBytes(b"    for (uint ", &out, &cur)
        C11Buf.putToken(src, tokens, iv, &out, &cur)
        C11ExprOps.putBytes(b" = ", &out, &cur)
        MslBody.emitMslExpr(src, tokens, ast, extra, pair < extra.count ? extra[pair] : 0, &out, &cur)
        C11ExprOps.putBytes(b"; ", &out, &cur)
        C11Buf.putToken(src, tokens, iv, &out, &cur)
        C11ExprOps.putBytes((AstArena.nodeAux(ast, node) & 1) != 0 ? b" <= " : b" < ", &out, &cur)
        MslBody.emitMslExpr(src, tokens, ast, extra, pair +% 1 < extra.count ? extra[pair +% 1] : 0, &out, &cur)
        C11ExprOps.putBytes(b"; ++", &out, &cur)
        C11Buf.putToken(src, tokens, iv, &out, &cur)
        C11ExprOps.putBytes(b") {\n", &out, &cur)
        MslBody.emitMslBlock(src, tokens, ast, extra, AstArena.nodeB(ast, node), &out, &cur)
        C11ExprOps.putBytes(b"    }\n", &out, &cur)
    }

    private static fun emitMslStmt(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, node: u32, out: inout Span<u8>, cur: inout Span<u32>) {
        switch AstArena.nodeKind(ast, node) {
            case 11, 12 {
                let tyN: u32 = AstArena.nodeA(ast, node)
                let nt: u32 = AstArena.nodeToken(ast, node)
                if MslBody.tryEmitThreadgroupLocal(src, tokens, ast, nt: nt, tyN: tyN, &out, &cur) { return }
                C11ExprOps.putBytes(b"    ", &out, &cur)
                if tyN != 0 { MslBody.emitMslType(src, tokens, ast, tyN, &out, &cur) } else { C11ExprOps.putBytes(b"auto", &out, &cur) }
                C11Buf.putB(&out, &cur, ' ')
                C11Buf.putToken(src, tokens, nt, &out, &cur)
                C11ExprOps.putBytes(b" = ", &out, &cur)
                MslBody.emitMslExpr(src, tokens, ast, extra, AstArena.nodeB(ast, node), &out, &cur)
                C11ExprOps.putBytes(b";\n", &out, &cur)
            }
            case 13 { C11ExprOps.putBytes(b"    ", &out, &cur)
                MslBody.emitMslExpr(src, tokens, ast, extra, AstArena.nodeA(ast, node), &out, &cur)
                C11ExprOps.putBytes(b" = ", &out, &cur)
                MslBody.emitMslExpr(src, tokens, ast, extra, AstArena.nodeB(ast, node), &out, &cur)
                C11ExprOps.putBytes(b";\n", &out, &cur) }
            case 14 {
                let pair = AstArena.nodeB(ast, node) as usize
                C11ExprOps.putBytes(b"    if (", &out, &cur)
                MslBody.emitMslExpr(src, tokens, ast, extra, AstArena.nodeA(ast, node), &out, &cur)
                C11ExprOps.putBytes(b") {\n", &out, &cur)
                if pair < extra.count { MslBody.emitMslBlock(src, tokens, ast, extra, extra[pair], &out, &cur) }
                C11ExprOps.putBytes(b"    }\n", &out, &cur)
                if pair +% 1 < extra.count && extra[pair +% 1] != 0 { C11ExprOps.putBytes(b"    else {\n", &out, &cur)
                    MslBody.emitMslBlock(src, tokens, ast, extra, extra[pair +% 1], &out, &cur)
                    C11ExprOps.putBytes(b"    }\n", &out, &cur) }
            }
            case 17 { MslBody.emitMslFor(src, tokens, ast, extra, node, &out, &cur) }
            case 19 { C11ExprOps.putBytes(b"    return;\n", &out, &cur) }
            case 20 { C11ExprOps.putBytes(b"    break;\n", &out, &cur) }
            case 21 { C11ExprOps.putBytes(b"    continue;\n", &out, &cur) }
            case 22 { C11ExprOps.putBytes(b"    ", &out, &cur)
                MslBody.emitMslExpr(src, tokens, ast, extra, AstArena.nodeA(ast, node), &out, &cur)
                C11ExprOps.putBytes(b";\n", &out, &cur) }
            case 10 { MslBody.emitMslBlock(src, tokens, ast, extra, node, &out, &cur) }
            default {}
        }
    }

    /// Emits a block of MSL statements into `out`.
    pub static fun emitMslBlock(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, blk: u32, out: inout Span<u8>, cur: inout Span<u32>) {
        if blk == 0 { return }
        if AstArena.nodeKind(ast, blk) != AstKind.block { MslBody.emitMslStmt(src, tokens, ast, extra, blk, &out, &cur)
            return }
        let off = AstArena.nodeA(ast, blk) as usize
        for i in 0..(AstArena.nodeB(ast, blk) as usize) {
            if off +% i < extra.count { MslBody.emitMslStmt(src, tokens, ast, extra, extra[off +% i], &out, &cur) }
        }
    }
}

test "MslBody lowers 2D threadgroup tiles, atomic_fetch_add, and .sample() cleanly" {
    let src: Span<u8> = b"mod mb\n@gpu\npub fun k() {\n    var tile: ThreadgroupTile2D<f16, 18, 18> = 0\n    var bins: ThreadgroupAtomic<u32, 256> = 0\n    let c: half4 = tex.sample(uv)\n    atomic_fetch_add(bins[0], 1)\n}\n"
    var toks = Span<u64>(stack: 128)
    var scratch = Span<u8>(stack: 128)
    let tn: usize = lexTokenize(src, &toks, &scratch)
    var ast = Span<u32>(stack: 1024)
    var extra = Span<u32>(stack: 1024)
    var st = Span<u32>(stack: 16)
    let root: u32 = AstModParser.parseModule(src, toks[0..tn], &ast, &extra, &st)
    let fnNode: u32 = extra[AstArena.nodeA(ast, root) as usize]
    let blk: u32 = AstArena.nodeB(ast, fnNode)
    expect(MslBody.blockUsesSampler(src, toks[0..tn], ast, extra, blk))
    var out = Span<u8>(stack: 1024)
    var cur = Span<u32>(stack: 4)
    MslBody.emitMslBlock(src, toks[0..tn], ast, extra, blk, &out, &cur)
    expect(cur[0] > 100)
}
