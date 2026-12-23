/// Pure-`al` compile-time constant validator (`static let` & module-level `let`).
///
/// Validates B2 invariants: rejects forbidden `Span`/`Secret` constant types, duplicate/enum/static-fn
/// name clashes, non-constant calls inside constant initializers, and direct/mutual constant cycles.
proven mod compiler.verify.const_check

use compiler.ast.arena
use compiler.parser.cursor
use compiler.sema.symbols

/// Static constant expression and cycle validator shared by `LlvmBinEmit` and `SelfHostCheck`.
pub struct ConstCheck {
    private static fun findInContainer(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        containerNode: u32, targetKey: u64, ownerTok: u32
    ) -> u32 {
        let off = AstArena.nodeA(ast, containerNode) as usize
        let cnt = AstArena.nodeB(ast, containerNode) as usize
        for i in 0..cnt {
            if off +% i >= extra.count {
                break
            }
            let m: u32 = extra[off +% i]
            if AstArena.nodeKind(ast, m) == AstKind.funDeclaration() && (AstArena.nodeAux(ast, m) & 0x800) != 0 {
                let h: u64 = SemaTable.qualHash(src, tokens, ownerToken: ownerTok, nameToken: AstArena.nodeToken(ast, m))
                if (h != 0 ? h : 1) == targetKey {
                    return m
                }
            }
        }
        0
    }

    private static fun findInModule(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, moduleRoot: u32, targetKey: u64
    ) -> u32 {
        let dOff = AstArena.nodeA(ast, moduleRoot) as usize
        let dCnt = AstArena.nodeB(ast, moduleRoot) as usize
        for i in 0..dCnt {
            if dOff +% i >= extra.count {
                break
            }
            let d: u32 = extra[dOff +% i]
            let dk: u32 = AstArena.nodeKind(ast, d)
            if dk == AstKind.funDeclaration() && (AstArena.nodeAux(ast, d) & 0x800) != 0 {
                let h: u64 = SemaTable.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: AstArena.nodeToken(ast, d))
                if (h != 0 ? h : 1) == targetKey {
                    return d
                }
            } else if dk == AstKind.structDeclaration() || dk == AstKind.enumDeclaration() {
                let found: u32 = ConstCheck.findInContainer(src, tokens, ast, extra, containerNode: d, targetKey: targetKey, ownerTok: AstArena.nodeToken(ast, d))
                if found != 0 {
                    return found
                }
            }
        }
        0
    }

    private static fun isAllowedCall(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>,
        symCount: u32, ownerTok: u32, callNode: u32
    ) -> bool {
        let callee: u32 = AstArena.nodeA(ast, callNode)
        if AstArena.nodeKind(ast, callee) != AstKind.ident() {
            return false
        }
        let ctok: u32 = AstArena.nodeToken(ast, callee)
        if (ctok as usize) >= tokens.count {
            return false
        }
        if ownerTok != 0xFFFF_FFFF && AstArena.tokenIsWord(src, tokens[ctok as usize], 0x666C6553, len: 4) {
            return true
        }
        let s: u32 = SemaTable.lookup(syms, symbolCount: symCount, SemaTable.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: ctok))
        if s == 0xFFFF_FFFF {
            return false
        }
        let fl: u32 = SemaTable.symbolFlags(syms, s)
        fl == 0x20 || fl == 0x80
    }

    private static fun resolveIdentRefKey(
        _ src: Span<u8>, _ tokens: Span<u64>, _ syms: Span<u64>, symCount: u32, ownerTok: u32, nt: u32
    ) -> u64 {
        if ownerTok != 0xFFFF_FFFF {
            let oh: u64 = SemaTable.qualHash(src, tokens, ownerToken: ownerTok, nameToken: nt)
            let os: u32 = SemaTable.lookup(syms, symbolCount: symCount, oh)
            if os != 0xFFFF_FFFF && SemaTable.symbolIsConstant(syms, os) {
                return oh != 0 ? oh : 1
            }
        }
        let mh: u64 = SemaTable.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: nt)
        let ms: u32 = SemaTable.lookup(syms, symbolCount: symCount, mh)
        (ms != 0xFFFF_FFFF && SemaTable.symbolIsConstant(syms, ms)) ? (mh != 0 ? mh : 1) : 0
    }

    private static fun resolveRefKey(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>, symCount: u32, ownerTok: u32, node: u32
    ) -> u64 {
        let k: u32 = AstArena.nodeKind(ast, node)
        if k == AstKind.ident() && AstArena.nodeAux(ast, node) == 0 {
            return ConstCheck.resolveIdentRefKey(src, tokens, syms, symCount: symCount, ownerTok: ownerTok, nt: AstArena.nodeToken(ast, node))
        }
        if k == AstKind.member() && AstArena.nodeA(ast, node) != 0 {
            let b: u32 = AstArena.nodeA(ast, node)
            if AstArena.nodeKind(ast, b) == AstKind.ident() {
                let qh: u64 = SemaTable.qualHash(src, tokens, ownerToken: AstArena.nodeToken(ast, b), nameToken: AstArena.nodeToken(ast, node))
                let qs: u32 = SemaTable.lookup(syms, symbolCount: symCount, qh)
                if qs != 0xFFFF_FFFF && SemaTable.symbolIsConstant(syms, qs) {
                    return qh != 0 ? qh : 1
                }
            }
        }
        0
    }

    private static fun checkCallExpr(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, _ ctx: Span<u32>, callNode: u32, targetKey: u64, depth: u32
    ) -> bool {
        if !ConstCheck.isAllowedCall(src, tokens, ast, syms, symCount: ctx[0], ownerTok: ctx[2], callNode: callNode) {
            return false
        }
        let argOff = AstArena.nodeB(ast, callNode) as usize
        let argc = AstArena.nodeAux(ast, callNode) as usize
        for i in 0..argc {
            if argOff +% i < extra.count {
                if !ConstCheck.checkExpr(src, tokens, ast, extra, syms, ctx, exprNode: AstArena.nodeA(ast, extra[argOff +% i]), targetKey: targetKey, depth: depth +% 1) {
                    return false
                }
            }
        }
        true
    }

    private static fun checkConstRef(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, _ ctx: Span<u32>, refKey: u64, targetKey: u64, depth: u32
    ) -> bool {
        if refKey == targetKey {
            return false
        }
        let nextDecl: u32 = ConstCheck.findInModule(src, tokens, ast, extra, moduleRoot: ctx[1], targetKey: refKey)
        if nextDecl == 0 {
            return true
        }
        let nb: u32 = AstArena.nodeB(ast, nextDecl)
        let nbo = AstArena.nodeA(ast, nb) as usize
        if nbo >= extra.count {
            return true
        }
        let nextSym: u32 = SemaTable.lookup(syms, symbolCount: ctx[0], refKey)
        var nextCtx = Span<u32>(stack: 4)
        nextCtx[0] = ctx[0]
        nextCtx[1] = ctx[1]
        nextCtx[2] = nextSym != 0xFFFF_FFFF ? SemaTable.symbolOwnerToken(syms, nextSym) : 0xFFFF_FFFF
        ConstCheck.checkExpr(src, tokens, ast, extra, syms, nextCtx, exprNode: AstArena.nodeA(ast, extra[nbo]), targetKey: targetKey, depth: depth +% 1)
    }

    private static fun isConstZeroDiv(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, exprNode: u32) -> bool {
        let op: u32 = AstArena.nodeAux(ast, exprNode)
        if op != 55 && op != 56 {
            return false
        }
        let rhs: u32 = AstArena.nodeB(ast, exprNode)
        AstArena.nodeKind(ast, rhs) == AstKind.intLiteral()
            && AstArena.tokenMatches(src, tokens[AstArena.nodeToken(ast, rhs) as usize], b"0")
    }

    private static fun checkBinaryExpr(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, _ ctx: Span<u32>, exprNode: u32, targetKey: u64, depth: u32
    ) -> bool {
        !ConstCheck.isConstZeroDiv(src, tokens, ast, exprNode: exprNode)
            && ConstCheck.checkExpr(src, tokens, ast, extra, syms, ctx, exprNode: AstArena.nodeA(ast, exprNode), targetKey: targetKey, depth: depth +% 1)
            && ConstCheck.checkExpr(src, tokens, ast, extra, syms, ctx, exprNode: AstArena.nodeB(ast, exprNode), targetKey: targetKey, depth: depth +% 1)
    }

    private static fun checkCompound(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, _ ctx: Span<u32>, exprNode: u32, targetKey: u64, depth: u32
    ) -> bool {
        let k: u32 = AstArena.nodeKind(ast, exprNode)
        if k == AstKind.binary() {
            return ConstCheck.checkBinaryExpr(src, tokens, ast, extra, syms, ctx, exprNode: exprNode, targetKey: targetKey, depth: depth)
        }
        if k == AstKind.unary() || k == AstKind.castExpression() || k == AstKind.member() {
            return ConstCheck.checkExpr(src, tokens, ast, extra, syms, ctx, exprNode: AstArena.nodeA(ast, exprNode), targetKey: targetKey, depth: depth +% 1)
        }
        if k == AstKind.ternary() {
            let pair = AstArena.nodeB(ast, exprNode) as usize
            if !ConstCheck.checkExpr(src, tokens, ast, extra, syms, ctx, exprNode: AstArena.nodeA(ast, exprNode), targetKey: targetKey, depth: depth +% 1) {
                return false
            }
            if pair < extra.count && !ConstCheck.checkExpr(src, tokens, ast, extra, syms, ctx, exprNode: extra[pair], targetKey: targetKey, depth: depth +% 1) {
                return false
            }
            if pair +% 1 < extra.count && !ConstCheck.checkExpr(src, tokens, ast, extra, syms, ctx, exprNode: extra[pair +% 1], targetKey: targetKey, depth: depth +% 1) {
                return false
            }
        }
        true
    }

    private static fun checkExpr(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, _ ctx: Span<u32>, exprNode: u32, targetKey: u64, depth: u32
    ) -> bool {
        if exprNode == 0 || depth > 16 {
            return depth <= 16
        }
        if AstArena.nodeKind(ast, exprNode) == AstKind.call() {
            return ConstCheck.checkCallExpr(src, tokens, ast, extra, syms, ctx, callNode: exprNode, targetKey: targetKey, depth: depth)
        }
        let refKey: u64 = ConstCheck.resolveRefKey(src, tokens, ast, syms, symCount: ctx[0], ownerTok: ctx[2], node: exprNode)
        if refKey != 0 {
            return ConstCheck.checkConstRef(src, tokens, ast, extra, syms, ctx, refKey: refKey, targetKey: targetKey, depth: depth)
        }
        ConstCheck.checkCompound(src, tokens, ast, extra, syms, ctx, exprNode: exprNode, targetKey: targetKey, depth: depth)
    }

    /// Returns `true` iff constant declaration `functionNode` passes type, clash, purity, and cycle checks.
    pub static fun isValidConstant(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, symCount: u32, moduleRoot: u32, ownerToken: u32, functionNode: u32
    ) -> bool {
        if (AstArena.nodeAux(ast, functionNode) & 0x800) == 0 {
            return true
        }
        let h: u64 = SemaTable.qualHash(src, tokens, ownerToken: ownerToken, nameToken: AstArena.nodeToken(ast, functionNode))
        let key: u64 = h != 0 ? h : 1
        let csym: u32 = SemaTable.lookup(syms, symbolCount: symCount, key)
        if csym != 0xFFFF_FFFF && SemaTable.symbolConstHasError(syms, csym) {
            return false
        }
        let body: u32 = AstArena.nodeB(ast, functionNode)
        let boff = AstArena.nodeA(ast, body) as usize
        if body == 0 || boff >= extra.count {
            return true
        }
        var ctx = Span<u32>(stack: 4)
        ctx[0] = symCount
        ctx[1] = moduleRoot
        ctx[2] = ownerToken
        ConstCheck.checkExpr(src, tokens, ast, extra, syms, ctx, exprNode: AstArena.nodeA(ast, extra[boff]), targetKey: key, depth: 0)
    }
}

test "ConstCheck treats non-const functions as valid and validates literal-returning const decls" {
    let src: Span<u8> = "K 42"
    var toks = Span<u64>(stack: 2)
    toks[0] = ((25 as u64) << 56) | ((1 as u64) << 32) | 0
    toks[1] = ((26 as u64) << 56) | ((2 as u64) << 32) | 2
    var ast = Span<u32>(stack: 32)
    var extra = Span<u32>(stack: 8)
    var syms = Span<u64>(stack: 8)
    var st = Span<u32>(stack: 8)
    st[1] = 1
    let plainFn: u32 = AstArena.alloc(&ast, &st, kind: AstKind.funDeclaration(), aux: 0, tok: 0, a: 0, b: 0)
    expect(ConstCheck.isValidConstant(src, toks, ast, extra, syms, symCount: 0, moduleRoot: 0, ownerToken: 0xFFFF_FFFF, functionNode: plainFn))
    let litN: u32 = AstArena.alloc(&ast, &st, kind: AstKind.intLiteral(), aux: 0, tok: 1, a: 0, b: 0)
    let esN: u32 = AstArena.alloc(&ast, &st, kind: AstKind.expressionStatement(), aux: 0, tok: 1, a: litN, b: 0)
    extra[0] = esN
    let blkN: u32 = AstArena.alloc(&ast, &st, kind: AstKind.block(), aux: 0, tok: 0, a: 0, b: 1)
    let constFn: u32 = AstArena.alloc(&ast, &st, kind: AstKind.funDeclaration(), aux: 0x800, tok: 0, a: 0, b: blkN)
    expect(ConstCheck.isValidConstant(src, toks, ast, extra, syms, symCount: 0, moduleRoot: 0, ownerToken: 0xFFFF_FFFF, functionNode: constFn))
}
