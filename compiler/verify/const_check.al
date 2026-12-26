/// `al` compile-time constant validator (`static let` & module-level `let`).
///
/// Validates B2 invariants: rejects forbidden `Span`/`Secret` constant types, duplicate/enum/static-fn
/// name clashes, non-constant calls inside constant initializers, and direct/mutual constant cycles.
proven mod compiler.verify.const_check

use compiler.ast.arena
use compiler.parser.cursor
use compiler.sema.symbols
use compiler.verify.ast_walk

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

    private static fun checkCompound(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, _ ctx: Span<u32>, exprNode: u32, targetKey: u64, depth: u32
    ) -> bool {
        let k: u32 = AstArena.nodeKind(ast, exprNode)
        if k == AstKind.binary() && ConstCheck.isConstZeroDiv(src, tokens, ast, exprNode: exprNode) {
            return false
        }
        var kids = Span<u32>(stack: 16)
        let n: usize = AstExprWalk.directChildren(ast, extra, node: exprNode, includeCallee: true, &kids)
        for i in 0..n {
            if !ConstCheck.checkExpr(src, tokens, ast, extra, syms, ctx, exprNode: kids[i], targetKey: targetKey, depth: depth +% 1) {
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

    private static fun skipWs(_ s: Span<u8>, from lo: usize, to hi: usize) -> usize
    spec { effects no_alloc, no_recursion } {
        var i: usize = lo
        for i < hi && (s[i] == 32 || s[i] == 9 || s[i] == 13) limit 256 { i +%= 1 }
        i
    }

    private static fun trimEnd(_ s: Span<u8>, from lo: usize, to hi: usize) -> usize
    spec { effects no_alloc, no_recursion } {
        var i: usize = hi
        for i > lo && (s[i -% 1] == 32 || s[i -% 1] == 9 || s[i -% 1] == 13) limit 256 { i -%= 1 }
        i
    }

    private static fun parseDigit(_ b: u8, hex: bool) -> u64
    spec { effects no_alloc, no_recursion } {
        if b >= '0' && b <= '9' { return (b -% '0') as u64 }
        if hex && b >= 'a' && b <= 'f' { return (10 +% (b -% 'a')) as u64 }
        if hex && b >= 'A' && b <= 'F' { return (10 +% (b -% 'A')) as u64 }
        16
    }

    private static fun parseDigits(_ s: Span<u8>, from p0: usize, to hi: usize, hex: bool, ok: inout Span<u32>) -> u64
    spec { effects no_alloc, no_recursion; requires ok.count >= 1 } {
        var v: u64 = 0
        var digits: usize = 0
        var p: usize = p0
        let base: u64 = hex ? 16 : 10
        for p < hi limit 64 {
            let b: u8 = s[p]
            p +%= 1
            if b == '_' { continue }
            let d: u64 = ConstCheck.parseDigit(b, hex: hex)
            if d >= base {
                ok[0] = 0
                return 0
            }
            v = v *% base +% d
            digits +%= 1
        }
        if digits == 0 { ok[0] = 0 }
        v
    }

    private static fun parseIntAtom(_ s: Span<u8>, from lo0: usize, to hi0: usize, ok: inout Span<u32>) -> i64
    spec { effects no_alloc, no_recursion; requires ok.count >= 1 } {
        let lo: usize = ConstCheck.skipWs(s, from: lo0, to: hi0)
        let hi: usize = ConstCheck.trimEnd(s, from: lo, to: hi0)
        if lo >= hi || hi > s.count { ok[0] = 0
            return 0 }
        var neg = false
        var p: usize = lo
        if s[p] == '-' {
            neg = true
            p = ConstCheck.skipWs(s, from: p +% 1, to: hi)
        }
        let isHex: bool = p +% 2 <= hi && s[p] == '0' && (s[p +% 1] == 'x' || s[p +% 1] == 'X')
        let v: u64 = ConstCheck.parseDigits(s, from: isHex ? (p +% 2) : p, to: hi, hex: isHex, &ok)
        neg ? (0 -% (v as i64)) : (v as i64)
    }

    private static fun isUnaryPrev(_ b: u8) -> bool
    spec { effects no_alloc, no_recursion } { b == '+' || b == '-' || b == '*' || b == '/' || b == '(' || b == '<' || b == '>' }

    private static fun matchOpCode(_ s: Span<u8>, from lo: usize, at i: usize, targetKind: u32) -> u32
    spec { effects no_alloc, no_recursion; requires i < s.count } {
        let b: u8 = s[i]
        if targetKind == 1 && i > lo && !ConstCheck.isUnaryPrev(s[i -% 1]) { return b == '+' ? 1 : (b == '-' ? 2 : 0) }
        if targetKind == 2 {
            switch b {
                case 42 { return 3 }
                case 47 { return 4 }
                case 37 { return 5 }
                default { return 0 }
            }
        }
        (targetKind == 3 && i > lo && b == s[i -% 1]) ? (b == '<' ? 6 : (b == '>' ? 7 : 0)) : 0
    }

    private static fun findTopLevelOp(_ s: Span<u8>, from lo: usize, to hi: usize, targetKind: u32, outOp: inout Span<usize>) -> u32
    spec { effects no_alloc, no_recursion; requires outOp.count >= 2 && hi <= s.count } {
        var depth: usize = 0
        var i: usize = hi
        for _step in 0..512 {
            if i <= lo { break }
            i -%= 1
            let b: u8 = s[i]
            if b == ')' { depth +%= 1 }
            else if b == '(' && depth > 0 { depth -%= 1 }
            else if depth == 0 {
                let m: u32 = ConstCheck.matchOpCode(s, from: lo, at: i, targetKind: targetKind)
                if m != 0 {
                    outOp[0] = m >= 6 ? (i -% 1) : i
                    outOp[1] = m >= 6 ? 2 : 1
                    return m
                }
            }
        }
        0
    }

    /// Evaluates a constant integer expression (`+`, `-`, `*`, `/`, `%`, `<<`, `>>`, decimal/hex) with zero allocation.
    pub static fun evalConstInt(_ s: Span<u8>, from lo0: usize, to hi0: usize, ok: inout Span<u32>) -> i64
    spec { effects no_alloc, no_recursion; requires ok.count >= 1 && hi0 <= s.count } {
        let lo: usize = ConstCheck.skipWs(s, from: lo0, to: hi0)
        let hi: usize = ConstCheck.trimEnd(s, from: lo, to: hi0)
        var opPos = Span<usize>(stack: 2)
        var op: u32 = ConstCheck.findTopLevelOp(s, from: lo, to: hi, targetKind: 3, &opPos)
        if op == 0 { op = ConstCheck.findTopLevelOp(s, from: lo, to: hi, targetKind: 1, &opPos) }
        if op == 0 { op = ConstCheck.findTopLevelOp(s, from: lo, to: hi, targetKind: 2, &opPos) }
        if op == 0 { return ConstCheck.parseIntAtom(s, from: lo, to: hi, &ok) }
        let l: i64 = ConstCheck.parseIntAtom(s, from: lo, to: opPos[0], &ok)
        let r: i64 = ConstCheck.parseIntAtom(s, from: opPos[0] +% opPos[1], to: hi, &ok)
        if ok[0] == 0 { return 0 }
        switch op {
            case 1 { l +% r }
            case 2 { l -% r }
            case 3 { l *% r }
            case 4 { r != 0 ? (l / r) : 0 }
            case 5 { r != 0 ? (l % r) : 0 }
            case 6 { (r >= 0 && r < 64) ? (((l as u64) << (r as u64)) as i64) : 0 }
            default { (r >= 0 && r < 64) ? (((l as u64) >> (r as u64)) as i64) : 0 }
        }
    }

    private static fun eqCmpCode(_ b: u8) -> u32
    spec { effects no_alloc, no_recursion } {
        b == 61 ? 1 : (b == 33 ? 2 : (b == 60 ? 3 : (b == 62 ? 4 : 0)))
    }

    private static fun cmpOpAt(_ s: Span<u8>, from lo: usize, to hi: usize, at i: usize, outPos: inout Span<usize>) -> u32
    spec { effects no_alloc, no_recursion; requires outPos.count >= 2 && i < hi && hi <= s.count } {
        let b: u8 = s[i]
        let n: u8 = i +% 1 < hi ? s[i +% 1] : 0
        if n == '=' {
            outPos[0] = i
            outPos[1] = 2
            return ConstCheck.eqCmpCode(b)
        }
        let prev: u8 = i > lo ? s[i -% 1] : 0
        if (b == 60 || b == 62) && n != b && prev != b {
            outPos[0] = i
            outPos[1] = 1
            return b == 60 ? 5 : 6
        }
        0
    }

    private static fun findCmpOp(_ s: Span<u8>, from lo: usize, to hi: usize, outPos: inout Span<usize>) -> u32
    spec { effects no_alloc, no_recursion; requires outPos.count >= 2 && hi <= s.count } {
        for i in lo..hi {
            let c: u32 = ConstCheck.cmpOpAt(s, from: lo, to: hi, at: i, &outPos)
            if c != 0 { return c }
        }
        0
    }

    /// Evaluates a compile-time `#assert(lhs <op> rhs)` comparison (`==`, `!=`, `<=`, `>=`, `<`, `>`),
    /// recording exact evaluated `(lhs, rhs, opCode)` in `outVals[0..3)` (`t661`).
    pub static fun evalAssertComparison(_ s: Span<u8>, from lo: usize, to hi: usize, outVals: inout Span<i64>) -> bool
    spec { effects no_alloc, no_recursion; requires outVals.count >= 3 && hi <= s.count } {
        var opPos = Span<usize>(stack: 2)
        let op: u32 = ConstCheck.findCmpOp(s, from: lo, to: hi, &opPos)
        if op == 0 { return false }
        var ok = Span<u32>(stack: 1)
        ok[0] = 1
        let lhs: i64 = ConstCheck.evalConstInt(s, from: lo, to: opPos[0], &ok)
        let rhs: i64 = ConstCheck.evalConstInt(s, from: opPos[0] +% opPos[1], to: hi, &ok)
        outVals[0] = lhs
        outVals[1] = rhs
        outVals[2] = op as i64
        if ok[0] == 0 { return false }
        switch op {
            case 1 { lhs == rhs }
            case 2 { lhs != rhs }
            case 3 { lhs <= rhs }
            case 4 { lhs >= rhs }
            case 5 { lhs < rhs }
            default { lhs > rhs }
        }
    }

    private static fun appendBytes(_ lit: Span<u8>, out: inout Span<u8>, pos: usize) -> usize
    spec { effects no_alloc, no_recursion } {
        var p: usize = pos
        for i in 0..lit.count {
            if p < out.count {
                out[p] = lit[i]
                p +%= 1
            }
        }
        p
    }

    private static fun appendI64(_ v: i64, out: inout Span<u8>, pos: usize) -> usize
    spec { effects no_alloc, no_recursion } {
        var p: usize = pos
        var u = v as u64
        if v < 0 {
            if p < out.count {
                out[p] = '-'
                p +%= 1
            }
            u = 0 -% u
        }
        var digits = Span<u8>(stack: 24)
        var dn: usize = 0
        if u == 0 { digits[0] = '0'
            dn = 1 }
        for u > 0 limit 24 {
            digits[dn] = 48 +% ((u % 10) as u8)
            dn +%= 1
            u = u / 10
        }
        for k in 0..dn { if p < out.count { out[p] = digits[dn -% 1 -% k]
            p +%= 1 } }
        p
    }

    /// Formats `#assert` failure diagnostic with exact evaluated LHS & RHS (`t661`):
    /// `"#assert failed at line <L>: left = <actual>, right = <expected>"`.
    pub static fun formatAssertFailure(lhs: i64, rhs: i64, lineNo: u32, out: inout Span<u8>) -> usize
    spec { effects no_alloc, no_recursion } {
        var p: usize = ConstCheck.appendBytes(b"#assert failed at line ", &out, pos: 0)
        p = ConstCheck.appendI64(lineNo as i64, &out, pos: p)
        p = ConstCheck.appendBytes(b": left = ", &out, pos: p)
        p = ConstCheck.appendI64(lhs, &out, pos: p)
        p = ConstCheck.appendBytes(b", right = ", &out, pos: p)
        p = ConstCheck.appendI64(rhs, &out, pos: p)
        if p < out.count { out[p] = 0 }
        p
    }
}

test "ConstCheck treats non-const functions as valid and formats exact #assert LHS/RHS failures" {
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

    // t661: #assert(a == b) / #assert(a <= b) evaluated left/right diagnostics
    var vals = Span<i64>(stack: 3)
    expect(ConstCheck.evalAssertComparison(b"2 + 2 == 4", from: 0, to: 10, &vals) && vals[0] == 4 && vals[1] == 4)
    expect(ConstCheck.evalAssertComparison(b"1 << 4 <= 16", from: 0, to: 12, &vals) && vals[0] == 16 && vals[1] == 16)
    expect(!ConstCheck.evalAssertComparison(b"2 + 2 == 5", from: 0, to: 10, &vals) && vals[0] == 4 && vals[1] == 5)
    var msg = Span<u8>(stack: 96)
    let mLen: usize = ConstCheck.formatAssertFailure(lhs: vals[0], rhs: vals[1], lineNo: 7, &msg)
    let want: Span<u8> = b"#assert failed at line 7: left = 4, right = 5"
    expect(mLen == want.count)
    for i in 0..want.count { expect(msg[i] == want[i]) }
    expect(!ConstCheck.evalAssertComparison(b"10 <= 3", from: 0, to: 7, &vals) && vals[0] == 10 && vals[1] == 3)
}
