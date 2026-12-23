/// Pure-`al` Interactive REPL Statement & Expression Evaluator (`proven mod`).
proven mod compiler.wasm.repl_eval

use compiler.emit.synth_core
use compiler.lexer.lexer
use compiler.parser.cursor
use compiler.wasm.repl_expr
use compiler.wasm.repl_out

/// Fuel-bounded expression, call, control-flow & statement evaluator over `al_lex_tokenize` tokens.
pub struct ReplEval {
    private static fun stepFuel(st: inout Span<i64>) -> bool {
        if st[5] != 0 {
            return false
        }
        if st[4] <= 0 {
            st[5] = 3
            return false
        }
        st[4] -%= 1
        true
    }

    private static fun evalStringArg(
        _ src: Span<u8>, _ fns: Span<u32>, tok: u64,
        env: inout Span<i64>, st: inout Span<i64>,
        out: inout Span<u8>, cur: inout Span<usize>
    ) {
        let off: usize = tokenOffset(tok)
        let len: usize = tokenLength(tok)
        if len < 2 || off +% len > src.count {
            return
        }
        var b = Span<usize>(stack: 2)
        ReplExpr.stripStringDelims(src, off: off, len: len, &b)
        var i: usize = b[0]
        let hi: usize = b[1]
        for i < hi limit 8192 {
            if src[i] == 92 && i +% 1 < hi {
                i = ReplEval.evalStringEscape(src, at: i, hi: hi, fns, &env, &st, &out, &cur)
                continue
            }
            ReplOut.putByte(src[i], &out, &cur)
            i +%= 1
        }
    }

    private static fun evalStringEscape(
        _ src: Span<u8>, at i: usize, hi: usize, _ fns: Span<u32>,
        env: inout Span<i64>, st: inout Span<i64>,
        out: inout Span<u8>, cur: inout Span<usize>
    ) -> usize {
        let nx: u8 = src[i +% 1]
        if nx == 110 {
            ReplOut.putByte(10, &out, &cur)
            return i +% 2
        }
        if nx == 40 {
            let closeP: usize = SynthCore.findByte(src, from: i +% 2, hi: hi, ch: 41)
            if closeP < hi {
                ReplEval.evalInterpSlice(src, lo: i +% 2, hi: closeP, fns, &env, &st, &out, &cur)
                return closeP +% 1
            }
        }
        ReplOut.putByte(nx, &out, &cur)
        i +% 2
    }

    private static fun evalInterpSlice(
        _ src: Span<u8>, lo: usize, hi: usize, _ fns: Span<u32>,
        env: inout Span<i64>, st: inout Span<i64>,
        out: inout Span<u8>, cur: inout Span<usize>
    ) {
        let sub: Span<u8> = src[lo..hi]
        var subToks = Span<u64>(stack: 128)
        var scratch = Span<u8>(stack: 128)
        let n: usize = al_lex_tokenize(sub, &subToks, &scratch)
        if n == 0 {
            return
        }
        for k in 0..n {
            subToks[k] = subToks[k] +% (lo as u64)
        }
        let savedPos: i64 = st[0]
        let savedN: i64 = st[1]
        st[0] = 0
        st[1] = n as i64
        let v: i64 = ReplEval.evalExpr(src, subToks, fns, &env, &st, &out, &cur, minPrec: 1)
        st[0] = savedPos
        st[1] = savedN
        ReplOut.putI64(v, &out, &cur)
    }

    private static fun evalCall(
        _ src: Span<u8>, _ toks: Span<u64>, _ fns: Span<u32>,
        nameLo: usize, nameHi: usize, env: inout Span<i64>, st: inout Span<i64>,
        out: inout Span<u8>, cur: inout Span<usize>
    ) -> i64 {
        let n = st[1] as usize
        st[0] +%= 1
        var args = Span<i64>(stack: 16)
        var argc: usize = 0
        for (st[0] as usize) < n && ReplExpr.tokKindAt(toks, idx: st[0] as usize, n: n) != 36 limit 16 {
            let p = st[0] as usize
            if p +% 1 < n && ReplExpr.tokKindAt(toks, idx: p +% 1, n: n) == 41 {
                st[0] +%= 2
            }
            args[argc] = ReplEval.evalExpr(src, toks, fns, &env, &st, &out, &cur, minPrec: 1)
            argc +%= 1
            if ReplExpr.tokKindAt(toks, idx: st[0] as usize, n: n) == 39 {
                st[0] +%= 1
            }
        }
        if ReplExpr.tokKindAt(toks, idx: st[0] as usize, n: n) == 36 {
            st[0] +%= 1
        }
        var bHit = Span<u32>(stack: 1)
        let bv: i64 = ReplExpr.evalBuiltinCall(src, nameLo: nameLo, nameHi: nameHi, args, argc: argc, &bHit)
        if bHit[0] != 0 {
            return bv
        }
        let fIdx: usize = ReplExpr.fnFind(src, fns, fnCount: st[3] as usize, lo: nameLo, hi: nameHi)
        fIdx == 0 ? 0 : ReplEval.invokeFn(src, toks, fns, fnSlot: fIdx -% 1, args, argc: argc, &env, &st, &out, &cur)
    }

    private static fun bindFnParams(
        _ src: Span<u8>, _ toks: Span<u64>, pStart: usize, pEnd: usize,
        _ args: Span<i64>, argc: usize, env: inout Span<i64>, st: inout Span<i64>
    ) {
        var p: usize = pStart
        var ai: usize = 0
        for p < pEnd && ai < argc limit 16 {
            if ReplExpr.tokIs(src, toks, idx: p, n: pEnd, b"_") {
                p +%= 1
            }
            if p +% 1 < pEnd && ReplExpr.tokKindAt(toks, idx: p +% 1, n: pEnd) != 41 && ReplExpr.tokKindAt(toks, idx: p +% 1, n: pEnd) != 39 {
                p +%= 1
            }
            if p < pEnd {
                let t: u64 = toks[p]
                let nLo: usize = tokenOffset(t)
                ReplExpr.envSet(src, &env, &st, lo: nLo, hi: nLo +% tokenLength(t), val: args[ai], create: true)
                ai +%= 1
                p +%= 1
            }
            p = ReplExpr.skipTypeAnnot(src, toks, pos0: p, n: pEnd)
            if p < pEnd && ReplExpr.tokKindAt(toks, idx: p, n: pEnd) == 39 {
                p +%= 1
            }
        }
    }

    /// Invokes indexed function `fnSlot` with `args[0..argc]`, preserving caller state & env depth.
    pub static fun invokeFn(
        _ src: Span<u8>, _ toks: Span<u64>, _ fns: Span<u32>, fnSlot: usize,
        _ args: Span<i64>, argc: usize, env: inout Span<i64>, st: inout Span<i64>,
        out: inout Span<u8>, cur: inout Span<usize>
    ) -> i64 {
        let base: usize = fnSlot *% 6
        let savedPos: i64 = st[0]
        let savedEnv: i64 = st[2]
        let savedRet: i64 = st[6]
        let savedVal: i64 = st[7]
        ReplEval.bindFnParams(src, toks, pStart: fns[base +% 2] as usize, pEnd: fns[base +% 3] as usize, args, argc: argc, &env, &st)
        st[6] = 0
        st[7] = 0
        let last: i64 = ReplEval.execBlock(src, toks, fns, openIdx: fns[base +% 4] as usize, closeIdx: fns[base +% 5] as usize, &env, &st, &out, &cur)
        let res: i64 = st[6] != 0 ? st[7] : last
        st[0] = savedPos
        st[2] = savedEnv
        st[6] = savedRet
        st[7] = savedVal
        res
    }

    private static fun evalIdentOrLit(
        _ src: Span<u8>, _ toks: Span<u64>, _ fns: Span<u32>, tok: u64,
        env: inout Span<i64>, st: inout Span<i64>,
        out: inout Span<u8>, cur: inout Span<usize>
    ) -> i64 {
        let n = st[1] as usize
        let lo: usize = tokenOffset(tok)
        let hi: usize = lo +% tokenLength(tok)
        if lo < src.count && src[lo] >= 48 && src[lo] <= 57 {
            return ReplExpr.parseIntToken(src, tok)
        }
        if SynthCore.eqWord(src, lo: lo, hi: hi, b"true") {
            return 1
        }
        if SynthCore.eqWord(src, lo: lo, hi: hi, b"false") {
            return 0
        }
        if ReplExpr.tokKindAt(toks, idx: st[0] as usize, n: n) == 35 {
            return ReplEval.evalCall(src, toks, fns, nameLo: lo, nameHi: hi, &env, &st, &out, &cur)
        }
        var fnd = Span<u32>(stack: 1)
        ReplExpr.envGet(src, env, count: st[2] as usize, lo: lo, hi: hi, &fnd)
    }

    private static fun evalAtom(
        _ src: Span<u8>, _ toks: Span<u64>, _ fns: Span<u32>,
        env: inout Span<i64>, st: inout Span<i64>,
        out: inout Span<u8>, cur: inout Span<usize>
    ) -> i64 {
        let n = st[1] as usize
        let p = st[0] as usize
        if p >= n || !ReplEval.stepFuel(&st) {
            return 0
        }
        if ReplExpr.tokKindAt(toks, idx: p, n: n) == 35 {
            st[0] +%= 1
            let v: i64 = ReplEval.evalExpr(src, toks, fns, &env, &st, &out, &cur, minPrec: 1)
            if ReplExpr.tokKindAt(toks, idx: st[0] as usize, n: n) == 36 {
                st[0] +%= 1
            }
            return v
        }
        if ReplExpr.tokIs(src, toks, idx: p, n: n, b"-") {
            st[0] +%= 1
            return 0 -% ReplEval.evalAtom(src, toks, fns, &env, &st, &out, &cur)
        }
        if ReplExpr.tokIs(src, toks, idx: p, n: n, b"!") {
            st[0] +%= 1
            return ReplEval.evalAtom(src, toks, fns, &env, &st, &out, &cur) == 0 ? 1 : 0
        }
        if ReplExpr.tokIs(src, toks, idx: p, n: n, b"~") {
            st[0] +%= 1
            return ~ReplEval.evalAtom(src, toks, fns, &env, &st, &out, &cur)
        }
        st[0] +%= 1
        ReplEval.evalIdentOrLit(src, toks, fns, tok: toks[p], &env, &st, &out, &cur)
    }

    private static fun evalExpr(
        _ src: Span<u8>, _ toks: Span<u64>, _ fns: Span<u32>,
        env: inout Span<i64>, st: inout Span<i64>,
        out: inout Span<u8>, cur: inout Span<usize>, minPrec: u32
    ) -> i64 {
        let n = st[1] as usize
        var lhs: i64 = ReplEval.evalAtom(src, toks, fns, &env, &st, &out, &cur)
        if ReplExpr.tokIs(src, toks, idx: st[0] as usize, n: n, b"as") {
            st[0] +%= 2
        }
        for (st[0] as usize) < n && st[5] == 0 limit 256 {
            let p = st[0] as usize
            let prec: u32 = ReplExpr.binPrec(src, toks, idx: p, n: n)
            if prec == 0 || prec < minPrec {
                break
            }
            let opTok: u64 = toks[p]
            st[0] +%= 1
            let rhs: i64 = ReplEval.evalExpr(src, toks, fns, &env, &st, &out, &cur, minPrec: prec +% 1)
            lhs = ReplExpr.applyBinOp(src, opTok, lhs: lhs, rhs: rhs, &st)
        }
        if minPrec == 1 && ReplExpr.tokIs(src, toks, idx: st[0] as usize, n: n, b"?") {
            st[0] +%= 1
            let thenV: i64 = ReplEval.evalExpr(src, toks, fns, &env, &st, &out, &cur, minPrec: 1)
            if ReplExpr.tokKindAt(toks, idx: st[0] as usize, n: n) == 41 {
                st[0] +%= 1
            }
            let elseV: i64 = ReplEval.evalExpr(src, toks, fns, &env, &st, &out, &cur, minPrec: 1)
            return lhs != 0 ? thenV : elseV
        }
        lhs
    }

    private static fun execPrintStmt(
        _ src: Span<u8>, _ toks: Span<u64>, _ fns: Span<u32>,
        env: inout Span<i64>, st: inout Span<i64>,
        out: inout Span<u8>, cur: inout Span<usize>
    ) {
        let n = st[1] as usize
        if ReplExpr.tokKindAt(toks, idx: st[0] as usize, n: n) == 35 {
            st[0] +%= 1
        }
        let p = st[0] as usize
        if p < n && ReplExpr.tokKindAt(toks, idx: p, n: n) != 36 {
            let t: u64 = toks[p]
            let off: usize = tokenOffset(t)
            if off < src.count && (src[off] == 34 || src[off] == 35) {
                ReplEval.evalStringArg(src, fns, tok: t, &env, &st, &out, &cur)
                st[0] +%= 1
            } else {
                let v: i64 = ReplEval.evalExpr(src, toks, fns, &env, &st, &out, &cur, minPrec: 1)
                ReplOut.putI64(v, &out, &cur)
            }
        }
        if ReplExpr.tokKindAt(toks, idx: st[0] as usize, n: n) == 36 {
            st[0] +%= 1
        }
        ReplOut.putByte(10, &out, &cur)
    }

    private static fun execIfStmt(
        _ src: Span<u8>, _ toks: Span<u64>, _ fns: Span<u32>,
        env: inout Span<i64>, st: inout Span<i64>,
        out: inout Span<u8>, cur: inout Span<usize>
    ) -> i64 {
        let n = st[1] as usize
        st[0] +%= 1
        let cond: i64 = ReplEval.evalExpr(src, toks, fns, &env, &st, &out, &cur, minPrec: 1)
        let thenOpen = st[0] as usize
        let thenClose: usize = ReplExpr.findMatching(toks, openIdx: thenOpen, n: n, openK: 33, closeK: 34)
        var res: i64 = cond != 0 ? ReplEval.execBlock(src, toks, fns, openIdx: thenOpen, closeIdx: thenClose, &env, &st, &out, &cur) : 0
        st[0] = (thenClose +% 1) as i64
        if ReplExpr.tokIs(src, toks, idx: st[0] as usize, n: n, b"else") {
            st[0] +%= 1
            if ReplExpr.tokIs(src, toks, idx: st[0] as usize, n: n, b"if") {
                let er: i64 = ReplEval.execIfStmt(src, toks, fns, &env, &st, &out, &cur)
                return cond != 0 ? res : er
            }
            let eOpen = st[0] as usize
            let eClose: usize = ReplExpr.findMatching(toks, openIdx: eOpen, n: n, openK: 33, closeK: 34)
            if cond == 0 {
                res = ReplEval.execBlock(src, toks, fns, openIdx: eOpen, closeIdx: eClose, &env, &st, &out, &cur)
            }
            st[0] = (eClose +% 1) as i64
        }
        res
    }

    private static fun execForStmt(
        _ src: Span<u8>, _ toks: Span<u64>, _ fns: Span<u32>,
        env: inout Span<i64>, st: inout Span<i64>,
        out: inout Span<u8>, cur: inout Span<usize>
    ) {
        let n = st[1] as usize
        st[0] +%= 1
        let varTok: u64 = toks[st[0] as usize]
        let vLo: usize = tokenOffset(varTok)
        let vHi: usize = vLo +% tokenLength(varTok)
        st[0] +%= 2
        let loV: i64 = ReplEval.evalExpr(src, toks, fns, &env, &st, &out, &cur, minPrec: 1)
        let inclusive: bool = ReplExpr.tokIs(src, toks, idx: st[0] as usize, n: n, b"...")
        st[0] +%= 1
        let hiV: i64 = ReplEval.evalExpr(src, toks, fns, &env, &st, &out, &cur, minPrec: 1)
        for (st[0] as usize) < n && ReplExpr.tokKindAt(toks, idx: st[0] as usize, n: n) != 33 limit 64 {
            st[0] +%= 1
        }
        let bOpen = st[0] as usize
        let bClose: usize = ReplExpr.findMatching(toks, openIdx: bOpen, n: n, openK: 33, closeK: 34)
        let savedEnv: i64 = st[2]
        ReplExpr.envSet(src, &env, &st, lo: vLo, hi: vHi, val: loV, create: true)
        var i: i64 = loV
        let endV: i64 = inclusive ? (hiV +% 1) : hiV
        for i < endV && st[5] == 0 && st[6] == 0 limit 100_000 {
            ReplExpr.envSet(src, &env, &st, lo: vLo, hi: vHi, val: i, create: false)
            let _ = ReplEval.execBlock(src, toks, fns, openIdx: bOpen, closeIdx: bClose, &env, &st, &out, &cur)
            i +%= 1
        }
        st[2] = savedEnv
        st[0] = (bClose +% 1) as i64
    }

    private static fun isAssignOpAt(_ src: Span<u8>, _ toks: Span<u64>, idx: usize, n: usize) -> u32 {
        if ReplExpr.tokIs(src, toks, idx: idx, n: n, b"=") {
            return 1
        }
        if ReplExpr.tokIs(src, toks, idx: idx, n: n, b"+=") || ReplExpr.tokIs(src, toks, idx: idx, n: n, b"+%=") {
            return 2
        }
        (ReplExpr.tokIs(src, toks, idx: idx, n: n, b"-=") || ReplExpr.tokIs(src, toks, idx: idx, n: n, b"-%=")) ? 3 : 0
    }

    private static fun execLetOrAssign(
        _ src: Span<u8>, _ toks: Span<u64>, _ fns: Span<u32>,
        env: inout Span<i64>, st: inout Span<i64>,
        out: inout Span<u8>, cur: inout Span<usize>, isDecl: bool
    ) -> i64 {
        let n = st[1] as usize
        if isDecl {
            st[0] +%= 1
        }
        let nameTok: u64 = toks[st[0] as usize]
        let nLo: usize = tokenOffset(nameTok)
        let nHi: usize = nLo +% tokenLength(nameTok)
        st[0] = ReplExpr.skipTypeAnnot(src, toks, pos0: (st[0] as usize) +% 1, n: n) as i64
        let opKind: u32 = ReplEval.isAssignOpAt(src, toks, idx: st[0] as usize, n: n)
        if opKind == 0 {
            return 0
        }
        st[0] +%= 1
        let rhs: i64 = ReplEval.evalExpr(src, toks, fns, &env, &st, &out, &cur, minPrec: 1)
        var nextV: i64 = rhs
        if opKind >= 2 {
            var fnd = Span<u32>(stack: 1)
            let curV: i64 = ReplExpr.envGet(src, env, count: st[2] as usize, lo: nLo, hi: nHi, &fnd)
            nextV = opKind == 2 ? (curV +% rhs) : (curV -% rhs)
        }
        ReplExpr.envSet(src, &env, &st, lo: nLo, hi: nHi, val: nextV, create: isDecl)
        nextV
    }

    private static fun execExpectStmt(
        _ src: Span<u8>, _ toks: Span<u64>, _ fns: Span<u32>,
        env: inout Span<i64>, st: inout Span<i64>,
        out: inout Span<u8>, cur: inout Span<usize>
    ) -> i64 {
        let n = st[1] as usize
        let p = st[0] as usize
        st[0] +%= 2
        let ok: i64 = ReplEval.evalExpr(src, toks, fns, &env, &st, &out, &cur, minPrec: 1)
        if ReplExpr.tokKindAt(toks, idx: st[0] as usize, n: n) == 36 {
            st[0] +%= 1
        }
        if ok == 0 {
            st[5] = 4
            ReplOut.putBytes(b"expect(...) failed at line ", &out, &cur)
            ReplOut.putU64(ReplOut.lineAt(src, offset: tokenOffset(toks[p])), &out, &cur)
            ReplOut.putByte(10, &out, &cur)
        }
        ok
    }

    /// Executes one statement starting at `st[0]`.
    pub static fun execStmt(
        _ src: Span<u8>, _ toks: Span<u64>, _ fns: Span<u32>,
        env: inout Span<i64>, st: inout Span<i64>,
        out: inout Span<u8>, cur: inout Span<usize>
    ) -> i64 {
        let n = st[1] as usize
        let p = st[0] as usize
        if p >= n || !ReplEval.stepFuel(&st) {
            return 0
        }
        if ReplExpr.tokKindAt(toks, idx: p, n: n) == 40 {
            st[0] +%= 1
            return 0
        }
        if ReplExpr.tokIs(src, toks, idx: p, n: n, b"let") || ReplExpr.tokIs(src, toks, idx: p, n: n, b"var") {
            return ReplEval.execLetOrAssign(src, toks, fns, &env, &st, &out, &cur, isDecl: true)
        }
        if ReplExpr.tokIs(src, toks, idx: p, n: n, b"return") {
            st[0] +%= 1
            st[7] = ReplEval.evalExpr(src, toks, fns, &env, &st, &out, &cur, minPrec: 1)
            st[6] = 1
            return st[7]
        }
        if ReplExpr.tokIs(src, toks, idx: p, n: n, b"if") {
            return ReplEval.execIfStmt(src, toks, fns, &env, &st, &out, &cur)
        }
        if ReplExpr.tokIs(src, toks, idx: p, n: n, b"for") {
            ReplEval.execForStmt(src, toks, fns, &env, &st, &out, &cur)
            return 0
        }
        ReplEval.execStmtOther(src, toks, fns, &env, &st, &out, &cur)
    }

    private static fun execStmtOther(
        _ src: Span<u8>, _ toks: Span<u64>, _ fns: Span<u32>,
        env: inout Span<i64>, st: inout Span<i64>,
        out: inout Span<u8>, cur: inout Span<usize>
    ) -> i64 {
        let n = st[1] as usize
        let p = st[0] as usize
        if ReplExpr.tokIs(src, toks, idx: p, n: n, b"expect") && ReplExpr.tokKindAt(toks, idx: p +% 1, n: n) == 35 {
            return ReplEval.execExpectStmt(src, toks, fns, &env, &st, &out, &cur)
        }
        if ReplExpr.tokIs(src, toks, idx: p, n: n, b"IO") && ReplExpr.tokIs(src, toks, idx: p +% 2, n: n, b"println") {
            st[0] +%= 3
            ReplEval.execPrintStmt(src, toks, fns, &env, &st, &out, &cur)
            return 0
        }
        if ReplExpr.tokIs(src, toks, idx: p, n: n, b"print") && ReplExpr.tokKindAt(toks, idx: p +% 1, n: n) == 35 {
            st[0] +%= 1
            ReplEval.execPrintStmt(src, toks, fns, &env, &st, &out, &cur)
            return 0
        }
        if p +% 1 < n && ReplEval.isAssignOpAt(src, toks, idx: p +% 1, n: n) != 0 {
            return ReplEval.execLetOrAssign(src, toks, fns, &env, &st, &out, &cur, isDecl: false)
        }
        ReplEval.evalExpr(src, toks, fns, &env, &st, &out, &cur, minPrec: 1)
    }

    /// Executes all statements inside brace block `(openIdx..closeIdx)`.
    pub static fun execBlock(
        _ src: Span<u8>, _ toks: Span<u64>, _ fns: Span<u32>,
        openIdx: usize, closeIdx: usize, env: inout Span<i64>, st: inout Span<i64>,
        out: inout Span<u8>, cur: inout Span<usize>
    ) -> i64 {
        let savedEnv: i64 = st[2]
        st[0] = (openIdx +% 1) as i64
        var last: i64 = 0
        for (st[0] as usize) < closeIdx && st[5] == 0 && st[6] == 0 limit 8192 {
            if tokenKind(toks[st[0] as usize]) == 0 {
                break
            }
            let before: i64 = st[0]
            last = ReplEval.execStmt(src, toks, fns, &env, &st, &out, &cur)
            if st[0] == before {
                st[0] +%= 1
            }
        }
        st[2] = savedEnv
        last
    }
}
