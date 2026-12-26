/// Pure-`al` AST Interpreter & Test Runner for the Real In-Browser WASM Playground (`t752`).
proven mod al_playground_eval

use compiler.ast.arena
use compiler.parser.cursor

/// Flat zero-allocation AST evaluator operating on packed `env: Span<i64>` (`[0..256)` keys, `[256..512)` values, `[512..528)` state).
pub struct PlaygroundEval {
    /// Appends one byte into `out` using cursor `env[520]`.
    pub static fun putB(_ b: u8, env: inout Span<i64>, out: inout Span<u8>)
    spec { effects no_alloc; requires env.count >= 528 } {
        let p = env[520] as usize
        if p < out.count { out[p] = b
            env[520] = (p +% 1) as i64 }
    }

    /// Appends byte slice `s` into `out` using cursor `env[520]`.
    pub static fun putS(_ s: Span<u8>, env: inout Span<i64>, out: inout Span<u8>)
    spec { effects no_alloc; requires env.count >= 528 } {
        for i in 0..s.count { PlaygroundEval.putB(s[i], &env, &out) }
    }

    /// Appends signed decimal `val` into `out`.
    pub static fun putI64(val: i64, env: inout Span<i64>, out: inout Span<u8>)
    spec { effects no_alloc; requires env.count >= 528 } {
        var v = val as u64
        if val < 0 { PlaygroundEval.putB('-', &env, &out)
            v = 0 -% (val as u64) }
        var tmp = Span<u8>(stack: 24)
        var n: usize = 0
        if v == 0 { tmp[0] = '0'
            n = 1 }
        else { for v > 0 && n < 24 limit 24 { tmp[n] = '0' +% ((v % 10) as u8)
            v = v / 10
            n +%= 1 } }
        var k: usize = n
        for k > 0 limit 24 { k -%= 1
            PlaygroundEval.putB(tmp[k], &env, &out) }
    }

    private static fun hexDigit(_ b: u8) -> i64
    spec { effects no_alloc } {
        if b >= '0' && b <= '9' { return (b -% '0') as i64 }
        if b >= 'a' && b <= 'f' { return ((b -% 'a') +% 10) as i64 }
        (b >= 'A' && b <= 'F') ? (((b -% 'A') +% 10) as i64) : -1
    }

    private static fun parseBase(_ src: Span<u8>, off: usize, len: usize) -> i64
    spec { effects no_alloc } {
        if len < 2 || off +% 1 >= src.count || src[off] != '0' { return 10 }
        let p: u8 = src[off +% 1]
        (p == 'x' || p == 'X') ? 16 : ((p == 'b' || p == 'B') ? 2 : ((p == 'o' || p == 'O') ? 8 : 10))
    }

    private static fun parseIntToken(_ src: Span<u8>, _ tok: u64) -> i64
    spec { effects no_alloc } {
        let off: usize = tokenOffset(tok)
        let len: usize = tokenLength(tok)
        if len == 0 || off +% len > src.count { return 0 }
        let base: i64 = PlaygroundEval.parseBase(src, off: off, len: len)
        var i: usize = base == 10 ? off : (off +% 2)
        var acc: i64 = 0
        for i < off +% len limit 64 {
            if src[i] != '_' { let d: i64 = PlaygroundEval.hexDigit(src[i])
                if d < 0 || d >= base { break }
                acc = (acc *% base) +% d }
            i +%= 1
        }
        acc
    }

    private static fun lookupSlot(key: i64, _ env: Span<i64>) -> usize
    spec { effects no_alloc; requires env.count >= 528 } {
        var i = env[512] as usize
        let fBase = env[518] as usize
        for i > fBase limit 256 {
            i -%= 1
            if i < 256 && env[i] == key { return i }
        }
        0xFFFF_FFFF
    }

    private static fun bindVar(key: i64, val: i64, env: inout Span<i64>)
    spec { effects no_alloc; requires env.count >= 528 } {
        let slot: usize = PlaygroundEval.lookupSlot(key: key, env)
        if slot != 0xFFFF_FFFF { env[256 +% slot] = val
            return }
        let top = env[512] as usize
        if top < 256 { env[top] = key
            env[256 +% top] = val
            env[512] = (top +% 1) as i64 }
    }

    private static fun emitInterpSlot(_ src: Span<u8>, lo: usize, hi: usize, env: inout Span<i64>, out: inout Span<u8>)
    spec { effects no_alloc; requires env.count >= 528 } {
        var h: u64 = 14_695_981_039_346_656_037
        for k in lo..hi { h = (h ^ (src[k] as u64)) *% 1_099_511_628_211 }
        let slot: usize = PlaygroundEval.lookupSlot(key: h as i64, env)
        if slot != 0xFFFF_FFFF { PlaygroundEval.putI64(val: env[256 +% slot], &env, &out)
            return }
        for k in lo..hi { PlaygroundEval.putB(src[k], &env, &out) }
    }

    private static fun emitEsc(_ c: u8, env: inout Span<i64>, out: inout Span<u8>)
    spec { effects no_alloc; requires env.count >= 528 } {
        PlaygroundEval.putB(c == 'n' ? '\n' : (c == 't' ? '\t' : (c == 'r' ? '\r' : c)), &env, &out)
    }

    private static fun emitStringTok(_ src: Span<u8>, _ tok: u64, interp: bool, env: inout Span<i64>, out: inout Span<u8>)
    spec { effects no_alloc; requires env.count >= 528 } {
        let off: usize = tokenOffset(tok)
        let len: usize = tokenLength(tok)
        if len < 2 || off +% len > src.count { return }
        var i: usize = off +% 1
        let hi: usize = off +% len -% 1
        for i < hi limit 2048 {
            if src[i] == '\\' && i +% 1 < hi {
                if interp && src[i +% 1] == '(' {
                    var e: usize = i +% 2
                    for e < hi && src[e] != ')' limit 64 { e +%= 1 }
                    PlaygroundEval.emitInterpSlot(src, lo: i +% 2, hi: e, &env, &out)
                    i = e < hi ? (e +% 1) : hi
                } else { PlaygroundEval.emitEsc(src[i +% 1], &env, &out)
                    i +%= 2 }
            } else { PlaygroundEval.putB(src[i], &env, &out)
                i +%= 1 }
        }
    }

    private static fun findFunInStruct(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, stNode: u32, fnHash: u64) -> u32
    spec { effects no_alloc } {
        let mOff = AstArena.nodeA(ast, stNode) as usize
        let mCnt = AstArena.nodeB(ast, stNode) as usize
        for j in 0..mCnt {
            if mOff +% j >= extra.count { break }
            let m: u32 = extra[mOff +% j]
            let ft = AstArena.nodeToken(ast, m) as usize
            if AstArena.nodeKind(ast, m) == AstKind.funDeclaration && ft < tokens.count && AstArena.tokenHash(src, tokens[ft]) == fnHash { return m }
        }
        0
    }

    private static fun findFunction(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, root: u32, ownerHash: u64, fnHash: u64) -> u32
    spec { effects no_alloc } {
        let dOff = AstArena.nodeA(ast, root) as usize
        let dCnt = AstArena.nodeB(ast, root) as usize
        for i in 0..dCnt {
            if dOff +% i >= extra.count { break }
            let d: u32 = extra[dOff +% i]
            let dk: u32 = AstArena.nodeKind(ast, d)
            let tk = AstArena.nodeToken(ast, d) as usize
            if ownerHash == 0 && dk == AstKind.funDeclaration && tk < tokens.count && AstArena.tokenHash(src, tokens[tk]) == fnHash { return d }
            if ownerHash != 0 && dk == AstKind.structDeclaration && tk < tokens.count && AstArena.tokenHash(src, tokens[tk]) == ownerHash {
                let f: u32 = PlaygroundEval.findFunInStruct(src, tokens, ast, extra, stNode: d, fnHash: fnHash)
                if f != 0 { return f }
            }
        }
        0
    }

    private static fun evalDivMod(isMod: bool, l: i64, r: i64, env: inout Span<i64>) -> i64
    spec { effects no_alloc; requires env.count >= 528 } {
        if r == 0 || (l < -9_223_372_036_854_775_807 && r == -1) { env[513] = 4
            return 0 }
        let ua: u64 = l < 0 ? (0 -% (l as u64)) : (l as u64)
        let ub: u64 = r < 0 ? (0 -% (r as u64)) : (r as u64)
        if ub == 0 { env[513] = 4
            return 0 }
        if isMod { let rem = (ua % ub) as i64
            return l < 0 ? (0 -% rem) : rem }
        let q = (ua / ub) as i64
        ((l < 0) != (r < 0)) ? (0 -% q) : q
    }

    private static fun evalBinOp(op: u32, l: i64, r: i64, env: inout Span<i64>) -> i64
    spec { effects no_alloc; requires env.count >= 528 } {
        switch op {
            case 45 { l < r ? 1 : 0 }
            case 46 { l > r ? 1 : 0 }
            case 48 { l == r ? 1 : 0 }
            case 49 { l != r ? 1 : 0 }
            case 50 { l <= r ? 1 : 0 }
            case 51 { l >= r ? 1 : 0 }
            case 52, 57, 75 { l +% r }
            case 53, 58, 76 { l -% r }
            case 54, 59, 77 { l *% r }
            case 55 { PlaygroundEval.evalDivMod(isMod: false, l: l, r: r, &env) }
            case 56 { PlaygroundEval.evalDivMod(isMod: true, l: l, r: r, &env) }
            case 65 { l & r }
            case 67 { l | r }
            case 69 { l ^ r }
            case 90, 95 { l << ((r as u64) & 63) }
            case 91, 96 { ((l as u64) >> ((r as u64) & 63)) as i64 }
            default { 0 }
        }
    }

    private static fun applyAssign(op: u32, cur: i64, rhs: i64) -> i64
    spec { effects no_alloc } {
        switch op {
            case 47 { rhs }
            case 79, 92 { cur +% rhs }
            case 80, 93 { cur -% rhs }
            case 81, 94 { cur *% rhs }
            case 82 { cur | rhs }
            case 83 { cur & rhs }
            case 84 { cur ^ rhs }
            case 95 { cur << ((rhs as u64) & 63) }
            default { ((cur as u64) >> ((rhs as u64) & 63)) as i64 }
        }
    }

    private static fun evalPrintCall(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, callNode: u32, env: inout Span<i64>, out: inout Span<u8>) {
        let aOff = AstArena.nodeB(ast, callNode) as usize
        let argc = AstArena.nodeAux(ast, callNode) as usize
        let addNl: bool = env[521] != 0
        for i in 0..argc {
            if aOff +% i >= extra.count { break }
            if i > 0 { PlaygroundEval.putB(' ', &env, &out) }
            let argE: u32 = AstArena.nodeA(ast, extra[aOff +% i])
            if AstArena.nodeKind(ast, argE) == AstKind.stringLiteral {
                let st = AstArena.nodeToken(ast, argE) as usize
                if st < tokens.count { PlaygroundEval.emitStringTok(src, tokens[st], interp: true, &env, &out) }
            } else { PlaygroundEval.putI64(val: PlaygroundEval.evalExpr(src, tokens, ast, extra, node: argE, &env, &out), &env, &out) }
        }
        if addNl { PlaygroundEval.putB('\n', &env, &out) }
    }

    private static fun bindCallParams(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, fnNode: u32, _ argVals: Span<i64>, lim: usize, env: inout Span<i64>) {
        let mOff = AstArena.nodeA(ast, fnNode) as usize
        if mOff +% 1 >= extra.count { return }
        let pOff = extra[mOff] as usize
        let pLim: usize = (extra[mOff +% 1] as usize) <= lim ? (extra[mOff +% 1] as usize) : lim
        for i in 0..pLim {
            if pOff +% i < extra.count {
                let pt = AstArena.nodeToken(ast, extra[pOff +% i]) as usize
                if pt < tokens.count { PlaygroundEval.bindVar(key: AstArena.tokenHash(src, tokens[pt]) as i64, val: argVals[i], &env) }
            }
        }
    }

    private static fun evalUserCall(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, callNode: u32, env: inout Span<i64>, out: inout Span<u8>) -> i64 {
        if env[517] >= 48 { env[513] = 4
            return 0 }
        let cal: u32 = AstArena.nodeA(ast, callNode)
        let isMem: bool = AstArena.nodeKind(ast, cal) == AstKind.member
        let fnTok = AstArena.nodeToken(ast, cal) as usize
        let fnHash: u64 = fnTok < tokens.count ? AstArena.tokenHash(src, tokens[fnTok]) : 0
        let bt = isMem ? (AstArena.nodeToken(ast, AstArena.nodeA(ast, cal)) as usize) : tokens.count
        let oh: u64 = bt < tokens.count ? AstArena.tokenHash(src, tokens[bt]) : 0
        let fnNode: u32 = PlaygroundEval.findFunction(src, tokens, ast, extra, root: env[516] as u32, ownerHash: oh, fnHash: fnHash)
        if fnNode == 0 { return 0 }
        let aOff = AstArena.nodeB(ast, callNode) as usize
        let argc = AstArena.nodeAux(ast, callNode) as usize
        var argVals = Span<i64>(stack: 12)
        let lim: usize = argc <= 12 ? argc : 12
        for i in 0..lim { if aOff +% i < extra.count { argVals[i] = PlaygroundEval.evalExpr(src, tokens, ast, extra, node: AstArena.nodeA(ast, extra[aOff +% i]), &env, &out) } }
        let savedTop: i64 = env[512]
        let savedBase: i64 = env[518]
        env[518] = savedTop
        PlaygroundEval.bindCallParams(src, tokens, ast, extra, fnNode: fnNode, argVals, lim: lim, &env)
        env[517] +%= 1
        env[519] = 0
        PlaygroundEval.evalBlock(src, tokens, ast, extra, blk: AstArena.nodeB(ast, fnNode), &env, &out)
        env[517] -%= 1
        env[512] = savedTop
        env[518] = savedBase
        if env[513] == 1 { env[513] = 0 }
        env[519]
    }

    private static fun evalExpectCall(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, callNode: u32, env: inout Span<i64>, out: inout Span<u8>) -> i64 {
        let aOff = AstArena.nodeB(ast, callNode) as usize
        if AstArena.nodeAux(ast, callNode) == 0 || aOff >= extra.count { return 0 }
        let v: i64 = PlaygroundEval.evalExpr(src, tokens, ast, extra, node: AstArena.nodeA(ast, extra[aOff]), &env, &out)
        if v == 0 { env[515] +%= 1 }
        v
    }

    private static fun evalCall(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, callNode: u32, env: inout Span<i64>, out: inout Span<u8>) -> i64 {
        let cal: u32 = AstArena.nodeA(ast, callNode)
        let ck: u32 = AstArena.nodeKind(ast, cal)
        let ct = AstArena.nodeToken(ast, cal) as usize
        if (ck != AstKind.ident && ck != AstKind.member) || ct >= tokens.count { return 0 }
        let t: u64 = tokens[ct]
        if ck == AstKind.ident && (AstArena.tokenMatches(src, t, b"expect") || AstArena.tokenMatches(src, t, b"require")) { return PlaygroundEval.evalExpectCall(src, tokens, ast, extra, callNode: callNode, &env, &out) }
        if AstArena.tokenMatches(src, t, b"println") || AstArena.tokenMatches(src, t, b"print") { env[521] = AstArena.tokenMatches(src, t, b"println") ? 1 : 0
            PlaygroundEval.evalPrintCall(src, tokens, ast, extra, callNode: callNode, &env, &out)
            return 0 }
        PlaygroundEval.evalUserCall(src, tokens, ast, extra, callNode: callNode, &env, &out)
    }

    private static fun evalBinaryExpr(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, node: u32, env: inout Span<i64>, out: inout Span<u8>) -> i64 {
        let op: u32 = AstArena.nodeAux(ast, node)
        let l: i64 = PlaygroundEval.evalExpr(src, tokens, ast, extra, node: AstArena.nodeA(ast, node), &env, &out)
        if op == 66 { return l == 0 ? 0 : (PlaygroundEval.evalExpr(src, tokens, ast, extra, node: AstArena.nodeB(ast, node), &env, &out) != 0 ? 1 : 0) }
        if op == 68 { return l != 0 ? 1 : (PlaygroundEval.evalExpr(src, tokens, ast, extra, node: AstArena.nodeB(ast, node), &env, &out) != 0 ? 1 : 0) }
        let r: i64 = PlaygroundEval.evalExpr(src, tokens, ast, extra, node: AstArena.nodeB(ast, node), &env, &out)
        PlaygroundEval.evalBinOp(op, l: l, r: r, &env)
    }

    private static fun evalExprHi(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, node: u32, env: inout Span<i64>, out: inout Span<u8>) -> i64 {
        let k: u32 = AstArena.nodeKind(ast, node)
        if k == AstKind.binary { return PlaygroundEval.evalBinaryExpr(src, tokens, ast, extra, node: node, &env, &out) }
        if k == AstKind.ternary {
            let c: i64 = PlaygroundEval.evalExpr(src, tokens, ast, extra, node: AstArena.nodeA(ast, node), &env, &out)
            let p = AstArena.nodeB(ast, node) as usize
            return p +% 1 < extra.count ? PlaygroundEval.evalExpr(src, tokens, ast, extra, node: c != 0 ? extra[p] : extra[p +% 1], &env, &out) : 0
        }
        if k == AstKind.call { return PlaygroundEval.evalCall(src, tokens, ast, extra, callNode: node, &env, &out) }
        (k == AstKind.castExpression || k == 44) ? PlaygroundEval.evalExpr(src, tokens, ast, extra, node: AstArena.nodeA(ast, node), &env, &out) : 0
    }

    private static fun evalUnaryExpr(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, node: u32, env: inout Span<i64>, out: inout Span<u8>) -> i64 {
        let op: u32 = AstArena.nodeAux(ast, node)
        let v: i64 = PlaygroundEval.evalExpr(src, tokens, ast, extra, node: AstArena.nodeA(ast, node), &env, &out)
        op == 53 ? (0 -% v) : (op == 70 ? (~v) : (op == 99 ? v : (v == 0 ? 1 : 0)))
    }

    private static fun evalExpr(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, node: u32, env: inout Span<i64>, out: inout Span<u8>) -> i64 {
        if node == 0 || env[513] != 0 || env[514] <= 0 { return 0 }
        env[514] -%= 1
        let k: u32 = AstArena.nodeKind(ast, node)
        if k == AstKind.intLiteral { let ti = AstArena.nodeToken(ast, node) as usize
            return ti < tokens.count ? PlaygroundEval.parseIntToken(src, tokens[ti]) : 0 }
        if k == AstKind.boolLiteral { return AstArena.nodeAux(ast, node) != 0 ? 1 : 0 }
        if k == AstKind.ident {
            let ti = AstArena.nodeToken(ast, node) as usize
            let sl: usize = ti < tokens.count ? PlaygroundEval.lookupSlot(key: AstArena.tokenHash(src, tokens[ti]) as i64, env) : 0xFFFF_FFFF
            return sl != 0xFFFF_FFFF ? env[256 +% sl] : 0
        }
        if k == AstKind.unary { return PlaygroundEval.evalUnaryExpr(src, tokens, ast, extra, node: node, &env, &out) }
        PlaygroundEval.evalExprHi(src, tokens, ast, extra, node: node, &env, &out)
    }

    private static fun evalForRange(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, stmt: u32, env: inout Span<i64>, out: inout Span<u8>) {
        let p = AstArena.nodeA(ast, stmt) as usize
        if p +% 1 >= extra.count { return }
        let lo: i64 = PlaygroundEval.evalExpr(src, tokens, ast, extra, node: extra[p], &env, &out)
        let hi: i64 = PlaygroundEval.evalExpr(src, tokens, ast, extra, node: extra[p +% 1], &env, &out)
        let incl: bool = AstArena.nodeAux(ast, stmt) != 0
        let vt = AstArena.nodeToken(ast, stmt) as usize
        let vKey: i64 = vt < tokens.count ? (AstArena.tokenHash(src, tokens[vt]) as i64) : 0
        var iv: i64 = lo
        for (incl ? (iv <= hi) : (iv < hi)) && env[514] > 0 limit 65_536 {
            if vKey != 0 { PlaygroundEval.bindVar(key: vKey, val: iv, &env) }
            PlaygroundEval.evalBlock(src, tokens, ast, extra, blk: AstArena.nodeB(ast, stmt), &env, &out)
            if env[513] == 2 { env[513] = 0
                break }
            if env[513] == 3 { env[513] = 0 }
            if env[513] != 0 { break }
            iv +%= 1
        }
    }

    private static fun evalWhileLoop(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, stmt: u32, env: inout Span<i64>, out: inout Span<u8>) {
        let cond: u32 = AstArena.nodeA(ast, stmt)
        for env[514] > 0 limit 65_536 {
            if PlaygroundEval.evalExpr(src, tokens, ast, extra, node: cond, &env, &out) == 0 || env[513] != 0 { break }
            PlaygroundEval.evalBlock(src, tokens, ast, extra, blk: AstArena.nodeB(ast, stmt), &env, &out)
            if env[513] == 2 { env[513] = 0
                break }
            if env[513] == 3 { env[513] = 0 }
            if env[513] != 0 { break }
        }
    }

    private static fun evalSwitchStmt(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, stmt: u32, env: inout Span<i64>, out: inout Span<u8>) {
        let subj: i64 = PlaygroundEval.evalExpr(src, tokens, ast, extra, node: AstArena.nodeA(ast, stmt), &env, &out)
        let off = AstArena.nodeB(ast, stmt) as usize
        for i in 0..(AstArena.nodeAux(ast, stmt) as usize) {
            if off +% i >= extra.count { break }
            let arm: u32 = extra[off +% i]
            if AstArena.nodeAux(ast, arm) == 0 || PlaygroundEval.evalExpr(src, tokens, ast, extra, node: AstArena.nodeA(ast, arm), &env, &out) == subj {
                PlaygroundEval.evalBlock(src, tokens, ast, extra, blk: AstArena.nodeB(ast, arm), &env, &out)
                return
            }
        }
    }

    private static fun evalStmtCtrl(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, stmt: u32, env: inout Span<i64>, out: inout Span<u8>) {
        let k: u32 = AstArena.nodeKind(ast, stmt)
        if k == AstKind.forRange { PlaygroundEval.evalForRange(src, tokens, ast, extra, stmt: stmt, &env, &out)
            return }
        if k == AstKind.forCondition { PlaygroundEval.evalWhileLoop(src, tokens, ast, extra, stmt: stmt, &env, &out)
            return }
        if k == AstKind.switchStatement { PlaygroundEval.evalSwitchStmt(src, tokens, ast, extra, stmt: stmt, &env, &out)
            return }
        if k == AstKind.returnStatement { env[519] = PlaygroundEval.evalExpr(src, tokens, ast, extra, node: AstArena.nodeA(ast, stmt), &env, &out)
            env[513] = 1
            return }
        if k == AstKind.breakStatement { env[513] = 2
            return }
        if k == AstKind.continueStatement { env[513] = 3
            return }
        if k == AstKind.expressionStatement { env[519] = PlaygroundEval.evalExpr(src, tokens, ast, extra, node: AstArena.nodeA(ast, stmt), &env, &out)
            return }
        if k == AstKind.block { PlaygroundEval.evalBlock(src, tokens, ast, extra, blk: stmt, &env, &out) }
    }

    private static fun evalAssignStmt(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, stmt: u32, env: inout Span<i64>, out: inout Span<u8>) {
        let lhs: u32 = AstArena.nodeA(ast, stmt)
        let rhs: i64 = PlaygroundEval.evalExpr(src, tokens, ast, extra, node: AstArena.nodeB(ast, stmt), &env, &out)
        let nt = AstArena.nodeToken(ast, lhs) as usize
        if AstArena.nodeKind(ast, lhs) == AstKind.ident && nt < tokens.count {
            let key = AstArena.tokenHash(src, tokens[nt]) as i64
            let sl: usize = PlaygroundEval.lookupSlot(key: key, env)
            PlaygroundEval.bindVar(key: key, val: PlaygroundEval.applyAssign(op: AstArena.nodeAux(ast, stmt), cur: sl != 0xFFFF_FFFF ? env[256 +% sl] : 0, rhs: rhs), &env)
        }
    }

    private static fun evalIfStmt(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, stmt: u32, env: inout Span<i64>, out: inout Span<u8>) {
        let c: i64 = PlaygroundEval.evalExpr(src, tokens, ast, extra, node: AstArena.nodeA(ast, stmt), &env, &out)
        let p = AstArena.nodeB(ast, stmt) as usize
        if p +% 1 < extra.count && (c != 0 ? extra[p] : extra[p +% 1]) != 0 { PlaygroundEval.evalBlock(src, tokens, ast, extra, blk: c != 0 ? extra[p] : extra[p +% 1], &env, &out) }
    }

    private static fun evalStmt(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, stmt: u32, env: inout Span<i64>, out: inout Span<u8>) {
        if stmt == 0 || env[513] != 0 || env[514] <= 0 { return }
        env[514] -%= 1
        let k: u32 = AstArena.nodeKind(ast, stmt)
        if k == AstKind.letStatement || k == AstKind.variableStatement {
            let v: i64 = PlaygroundEval.evalExpr(src, tokens, ast, extra, node: AstArena.nodeB(ast, stmt), &env, &out)
            let nt = AstArena.nodeToken(ast, stmt) as usize
            if nt < tokens.count { PlaygroundEval.bindVar(key: AstArena.tokenHash(src, tokens[nt]) as i64, val: v, &env) }
            return
        }
        if k == AstKind.assignStatement { PlaygroundEval.evalAssignStmt(src, tokens, ast, extra, stmt: stmt, &env, &out)
            return }
        if k == AstKind.ifStatement { PlaygroundEval.evalIfStmt(src, tokens, ast, extra, stmt: stmt, &env, &out)
            return }
        PlaygroundEval.evalStmtCtrl(src, tokens, ast, extra, stmt: stmt, &env, &out)
    }

    private static fun evalBlock(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, blk: u32, env: inout Span<i64>, out: inout Span<u8>) {
        if blk == 0 || env[513] != 0 { return }
        if AstArena.nodeKind(ast, blk) != AstKind.block { PlaygroundEval.evalStmt(src, tokens, ast, extra, stmt: blk, &env, &out)
            return }
        let off = AstArena.nodeA(ast, blk) as usize
        for i in 0..(AstArena.nodeB(ast, blk) as usize) {
            if off +% i >= extra.count || env[513] != 0 || env[514] <= 0 { break }
            PlaygroundEval.evalStmt(src, tokens, ast, extra, stmt: extra[off +% i], &env, &out)
        }
    }

    private static fun resetRun(root: u32, env: inout Span<i64>) {
        for i in 512..520 { env[i] = 0 }
        env[514] = 200_000
        env[516] = root as i64
    }

    private static fun runOneTest(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ meta: Span<u32>, env: inout Span<i64>, out: inout Span<u8>, summary: inout Span<u32>) {
        // meta: [0]=root, [1]=testDeclNode, [2]=tIdx
        PlaygroundEval.resetRun(root: meta[0], &env)
        PlaygroundEval.evalBlock(src, tokens, ast, extra, blk: AstArena.nodeB(ast, meta[1]), &env, &out)
        let failed: bool = env[515] != 0 || env[513] == 4 || env[514] <= 0
        PlaygroundEval.putS(failed ? b"[FAIL] test #" : b"[PASS] test #", &env, &out)
        PlaygroundEval.putI64(val: meta[2] as i64, &env, &out)
        let nt = AstArena.nodeToken(ast, meta[1]) as usize
        if nt > 0 && nt < tokens.count { PlaygroundEval.putS(b" \"", &env, &out)
            PlaygroundEval.emitStringTok(src, tokens[nt], interp: false, &env, &out)
            PlaygroundEval.putB('"', &env, &out) }
        if env[514] <= 0 { PlaygroundEval.putS(b" (step budget exceeded)", &env, &out) }
        PlaygroundEval.putB('\n', &env, &out)
        if failed { summary[1] +%= 1 } else { summary[0] +%= 1 }
    }

    /// Runs every `test "..."` block AND `main()` (if defined) from the parsed AST, writing stdout to `out`.
    pub static fun runModule(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, root: u32, out: inout Span<u8>, summary: inout Span<u32>) {
        var env = Span<i64>(stack: 528)
        let dOff = AstArena.nodeA(ast, root) as usize
        let dCnt = AstArena.nodeB(ast, root) as usize
        var meta = Span<u32>(stack: 3)
        meta[0] = root
        for i in 0..dCnt {
            if dOff +% i >= extra.count { break }
            let d: u32 = extra[dOff +% i]
            if AstArena.nodeKind(ast, d) == AstKind.testDeclaration { meta[1] = d
                PlaygroundEval.runOneTest(src, tokens, ast, extra, meta, &env, &out, &summary)
                meta[2] +%= 1 }
        }
        var mHash: u64 = 14_695_981_039_346_656_037
        let mName: Span<u8> = b"main"
        for k in 0..4 { mHash = (mHash ^ (mName[k] as u64)) *% 1_099_511_628_211 }
        let mFn: u32 = PlaygroundEval.findFunction(src, tokens, ast, extra, root: root, ownerHash: 0, fnHash: mHash)
        if mFn != 0 {
            PlaygroundEval.resetRun(root: root, &env)
            PlaygroundEval.evalBlock(src, tokens, ast, extra, blk: AstArena.nodeB(ast, mFn), &env, &out)
            summary[2] = 1
            summary[3] = env[519] as u32
            PlaygroundEval.putS(b"main() -> ", &env, &out)
            PlaygroundEval.putI64(val: env[519], &env, &out)
            PlaygroundEval.putB('\n', &env, &out)
        }
        summary[4] = env[520] as u32
    }
}
