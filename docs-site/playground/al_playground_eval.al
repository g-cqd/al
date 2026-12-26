/// Pure-`al` AST Interpreter & Test Runner for the Real In-Browser WASM Playground (`t772`).
proven mod al_playground_eval

use compiler.ast.arena
use compiler.parser.cursor

/// Pure, zero-`unsafe`, fuel-bounded AST evaluator running inside WebAssembly (`wasm32`).
pub struct PlaygroundEval {
    private static fun evalPrintCall(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, callNode: u32, env: inout Span<i64>, out: inout Span<u8>) {
        let aOff = AstArena.nodeB(ast, callNode) as usize
        let argc = AstArena.nodeAux(ast, callNode) as usize
        let addNl: bool = env[521] != 0
        for i in 0..argc {
            if aOff +% i >= extra.count { break }
            if i > 0 { PlaygroundEvalOps.putB(' ', &env, &out) }
            let argE: u32 = AstArena.nodeA(ast, extra[aOff +% i])
            if AstArena.nodeKind(ast, argE) == AstKind.stringLiteral {
                let st = AstArena.nodeToken(ast, argE) as usize
                if st < tokens.count { PlaygroundEvalOps.emitStringTok(src, tokens[st], interp: true, &env, &out) }
            } else { PlaygroundEvalOps.putVal(val: PlaygroundEval.evalExpr(src, tokens, ast, extra, node: argE, &env, &out), &env, &out) }
        }
        if addNl { PlaygroundEvalOps.putB('\n', &env, &out) }
    }

    private static fun bindCallParams(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, fnNode: u32, _ argVals: Span<i64>, lim: usize, env: inout Span<i64>) {
        let mOff = AstArena.nodeA(ast, fnNode) as usize
        if mOff +% 1 >= extra.count { return }
        let pOff = extra[mOff] as usize
        let pCnt = extra[mOff +% 1] as usize
        let p0Tok = (pCnt > 0 && pOff < extra.count) ? (AstArena.nodeToken(ast, extra[pOff]) as usize) : tokens.count
        let skipSelf: usize = (p0Tok < tokens.count && AstArena.tokenMatches(src, tokens[p0Tok], b"self")) ? 1 : 0
        let avail: usize = pCnt > skipSelf ? (pCnt -% skipSelf) : 0
        let pLim: usize = avail <= lim ? avail : lim
        for i in 0..pLim {
            if pOff +% skipSelf +% i < extra.count {
                let pt = AstArena.nodeToken(ast, extra[pOff +% skipSelf +% i]) as usize
                if pt < tokens.count { PlaygroundEvalOps.bindVar(key: AstArena.tokenHash(src, tokens[pt]) as i64, val: argVals[i], &env) }
            }
        }
    }

    private static fun invokeFnBody(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, fnNode: u32, selfHandle: i64, _ argVals: Span<i64>, lim: usize, env: inout Span<i64>, out: inout Span<u8>) -> i64 {
        let savedTop: i64 = env[512]
        let savedBase: i64 = env[518]
        env[518] = savedTop
        if selfHandle != 0 { PlaygroundEvalOps.bindVar(key: PlaygroundEvalOps.hashBytes(b"self") as i64, val: selfHandle, &env) }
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

    private static fun evalStructCtor(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, structNode: u32, callNode: u32, env: inout Span<i64>, out: inout Span<u8>) -> i64 {
        let h: i64 = PlaygroundEvalOps.allocStruct(src, tokens, ast, extra, structNode: structNode, &env)
        if h == 0 { return 0 }
        let aOff = AstArena.nodeB(ast, callNode) as usize
        let argc = AstArena.nodeAux(ast, callNode) as usize
        for i in 0..argc {
            if aOff +% i >= extra.count { break }
            let argNode: u32 = extra[aOff +% i]
            let val: i64 = PlaygroundEval.evalExpr(src, tokens, ast, extra, node: AstArena.nodeA(ast, argNode), &env, &out)
            let lbl: u32 = AstArena.nodeToken(ast, argNode)
            if lbl > 0 && ((lbl -% 1) as usize) < tokens.count {
                let fSlot: usize = PlaygroundEvalOps.structFieldSlot(h, fieldHash: AstArena.tokenHash(src, tokens[(lbl -% 1) as usize]), env)
                if fSlot != 0xFFFF_FFFF { env[fSlot] = val }
            } else { PlaygroundEvalOps.setStructFieldAt(h, fIdx: i, val: val, &env) }
        }
        h
    }

    private static fun evalCallArgs(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, callNode: u32, argVals: inout Span<i64>, env: inout Span<i64>, out: inout Span<u8>) -> usize {
        let aOff = AstArena.nodeB(ast, callNode) as usize
        let argc = AstArena.nodeAux(ast, callNode) as usize
        let lim: usize = argc <= argVals.count ? argc : argVals.count
        for i in 0..lim {
            if aOff +% i < extra.count { argVals[i] = PlaygroundEval.evalExpr(src, tokens, ast, extra, node: AstArena.nodeA(ast, extra[aOff +% i]), &env, &out) }
        }
        lim
    }

    private static fun isUpperIdent(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, node: u32) -> bool {
        let ti = AstArena.nodeToken(ast, node) as usize
        let off: usize = (AstArena.nodeKind(ast, node) == AstKind.ident && ti < tokens.count) ? tokenOffset(tokens[ti]) : src.count
        off < src.count && src[off] >= 'A' && src[off] <= 'Z'
    }

    private static fun evalStaticCall(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, callNode: u32, cal: u32, fnHash: u64, env: inout Span<i64>, out: inout Span<u8>) -> i64 {
        var argVals = Span<i64>(stack: 12)
        let lim: usize = PlaygroundEval.evalCallArgs(src, tokens, ast, extra, callNode: callNode, &argVals, &env, &out)
        let bt = AstArena.nodeToken(ast, AstArena.nodeA(ast, cal)) as usize
        let mt = AstArena.nodeToken(ast, cal) as usize
        if bt < tokens.count && mt < tokens.count {
            if AstArena.tokenMatches(src, tokens[bt], b"Math") { return PlaygroundEvalFp.evalMathCall(src, tokens[mt], argVals, argc: lim, &env) }
            if AstArena.tokenMatches(src, tokens[bt], b"Bits") { return PlaygroundEvalOps.evalBitsCall(src, tokens[mt], argVals, argc: lim) }
        }
        let oh: u64 = bt < tokens.count ? AstArena.tokenHash(src, tokens[bt]) : 0
        let fnNode: u32 = PlaygroundEvalOps.findFunction(src, tokens, ast, extra, root: env[516] as u32, ownerHash: oh, fnHash: fnHash)
        fnNode != 0 ? PlaygroundEval.invokeFnBody(src, tokens, ast, extra, fnNode: fnNode, selfHandle: 0, argVals, lim: lim, &env, &out) : 0
    }

    private static fun evalMemberCall(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, callNode: u32, cal: u32, fnHash: u64, env: inout Span<i64>, out: inout Span<u8>) -> i64 {
        let baseN: u32 = AstArena.nodeA(ast, cal)
        if PlaygroundEval.isUpperIdent(src, tokens, ast, node: baseN) { return PlaygroundEval.evalStaticCall(src, tokens, ast, extra, callNode: callNode, cal: cal, fnHash: fnHash, &env, &out) }
        let recv: i64 = PlaygroundEval.evalExpr(src, tokens, ast, extra, node: baseN, &env, &out)
        let stNode: u32 = PlaygroundEvalOps.structNodeOf(recv, env)
        let mFn: u32 = stNode != 0 ? PlaygroundEvalOps.findFunInStruct(src, tokens, ast, extra, stNode: stNode, fnHash: fnHash) : 0
        if mFn == 0 { return 0 }
        var argVals = Span<i64>(stack: 12)
        let lim: usize = PlaygroundEval.evalCallArgs(src, tokens, ast, extra, callNode: callNode, &argVals, &env, &out)
        PlaygroundEval.invokeFnBody(src, tokens, ast, extra, fnNode: mFn, selfHandle: recv, argVals, lim: lim, &env, &out)
    }

    private static fun evalIdentCall(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, callNode: u32, t: u64, env: inout Span<i64>, out: inout Span<u8>) -> i64 {
        if AstArena.tokenMatches(src, t, b"Span") {
            let aOff = AstArena.nodeB(ast, callNode) as usize
            if AstArena.nodeAux(ast, callNode) == 0 || aOff >= extra.count { return 0 }
            let cnt: i64 = PlaygroundEval.evalExpr(src, tokens, ast, extra, node: AstArena.nodeA(ast, extra[aOff]), &env, &out)
            return PlaygroundEvalOps.allocSpan(count: cnt, &env)
        }
        let nameH: u64 = AstArena.tokenHash(src, t)
        let stNode: u32 = PlaygroundEvalOps.findStruct(src, tokens, ast, extra, root: env[516] as u32, nameHash: nameH)
        if stNode != 0 { return PlaygroundEval.evalStructCtor(src, tokens, ast, extra, structNode: stNode, callNode: callNode, &env, &out) }
        let fnNode: u32 = PlaygroundEvalOps.findFunction(src, tokens, ast, extra, root: env[516] as u32, ownerHash: 0, fnHash: nameH)
        if fnNode == 0 { return 0 }
        var argVals = Span<i64>(stack: 12)
        let lim: usize = PlaygroundEval.evalCallArgs(src, tokens, ast, extra, callNode: callNode, &argVals, &env, &out)
        PlaygroundEval.invokeFnBody(src, tokens, ast, extra, fnNode: fnNode, selfHandle: 0, argVals, lim: lim, &env, &out)
    }

    private static fun evalExpectCall(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, callNode: u32, env: inout Span<i64>, out: inout Span<u8>) -> i64 {
        let aOff = AstArena.nodeB(ast, callNode) as usize
        if AstArena.nodeAux(ast, callNode) == 0 || aOff >= extra.count { return 0 }
        let v: i64 = PlaygroundEval.evalExpr(src, tokens, ast, extra, node: AstArena.nodeA(ast, extra[aOff]), &env, &out)
        if v == 0 { env[515] +%= 1 }
        v
    }

    private static fun evalCall(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, callNode: u32, env: inout Span<i64>, out: inout Span<u8>) -> i64 {
        if env[517] >= 48 { env[513] = 4
            return 0 }
        let cal: u32 = AstArena.nodeA(ast, callNode)
        let ck: u32 = AstArena.nodeKind(ast, cal)
        let ct = AstArena.nodeToken(ast, cal) as usize
        if (ck != AstKind.ident && ck != AstKind.member) || ct >= tokens.count { return 0 }
        let t: u64 = tokens[ct]
        if ck == AstKind.ident && (AstArena.tokenMatches(src, t, b"expect") || AstArena.tokenMatches(src, t, b"require")) { return PlaygroundEval.evalExpectCall(src, tokens, ast, extra, callNode: callNode, &env, &out) }
        if AstArena.tokenMatches(src, t, b"println") || AstArena.tokenMatches(src, t, b"print") { env[521] = AstArena.tokenMatches(src, t, b"println") ? 1 : 0
            PlaygroundEval.evalPrintCall(src, tokens, ast, extra, callNode: callNode, &env, &out)
            return 0 }
        if ck == AstKind.member { return PlaygroundEval.evalMemberCall(src, tokens, ast, extra, callNode: callNode, cal: cal, fnHash: AstArena.tokenHash(src, t), &env, &out) }
        PlaygroundEval.evalIdentCall(src, tokens, ast, extra, callNode: callNode, t: t, &env, &out)
    }

    private static fun evalMemberExpr(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, node: u32, env: inout Span<i64>, out: inout Span<u8>) -> i64 {
        let baseN: u32 = AstArena.nodeA(ast, node)
        let mt = AstArena.nodeToken(ast, node) as usize
        if mt >= tokens.count { return 0 }
        let mHash: u64 = AstArena.tokenHash(src, tokens[mt])
        if AstArena.nodeKind(ast, baseN) == AstKind.ident {
            let bt = AstArena.nodeToken(ast, baseN) as usize
            if bt < tokens.count {
                var found = Span<u32>(stack: 1)
                let ev: i64 = PlaygroundEvalOps.lookupEnumCase(src, tokens, ast, extra, root: env[516] as u32, enumHash: AstArena.tokenHash(src, tokens[bt]), caseHash: mHash, &found)
                if found[0] != 0 { return ev }
            }
        }
        let baseV: i64 = PlaygroundEval.evalExpr(src, tokens, ast, extra, node: baseN, &env, &out)
        if PlaygroundEvalFp.isFloatHandle(baseV) { return PlaygroundEvalFp.evalFloatMember(src, tokens[mt], baseV, &env) }
        if PlaygroundEvalOps.isSpanHandle(baseV) && AstArena.tokenMatches(src, tokens[mt], b"count") { return PlaygroundEvalOps.spanCount(baseV, env) }
        if !PlaygroundEvalOps.isStructHandle(baseV) && AstArena.tokenMatches(src, tokens[mt], b"rawValue") { return baseV }
        let fSlot: usize = PlaygroundEvalOps.structFieldSlot(baseV, fieldHash: mHash, env)
        fSlot != 0xFFFF_FFFF ? env[fSlot] : 0
    }

    private static fun evalArrayLit(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, node: u32, env: inout Span<i64>, out: inout Span<u8>) -> i64 {
        if (AstArena.nodeAux(ast, node) & 0x8000) != 0 { return 0 }
        let off = AstArena.nodeA(ast, node) as usize
        let cnt = AstArena.nodeB(ast, node) as usize
        let h: i64 = PlaygroundEvalOps.allocSpan(count: cnt as i64, &env)
        if h == 0 { return 0 }
        for i in 0..cnt {
            if off +% i >= extra.count { break }
            let v: i64 = PlaygroundEval.evalExpr(src, tokens, ast, extra, node: extra[off +% i], &env, &out)
            let sl: usize = PlaygroundEvalOps.spanElemSlot(h, idx: i as i64, &env)
            if sl != 0xFFFF_FFFF { env[sl] = v }
        }
        h
    }

    private static fun evalBinaryExpr(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, node: u32, env: inout Span<i64>, out: inout Span<u8>) -> i64 {
        let op: u32 = AstArena.nodeAux(ast, node)
        let l: i64 = PlaygroundEval.evalExpr(src, tokens, ast, extra, node: AstArena.nodeA(ast, node), &env, &out)
        if op == 66 { return l == 0 ? 0 : (PlaygroundEval.evalExpr(src, tokens, ast, extra, node: AstArena.nodeB(ast, node), &env, &out) != 0 ? 1 : 0) }
        if op == 68 { return l != 0 ? 1 : (PlaygroundEval.evalExpr(src, tokens, ast, extra, node: AstArena.nodeB(ast, node), &env, &out) != 0 ? 1 : 0) }
        if op == 78 { return l != PlaygroundEvalOps.nilSentinel ? l : PlaygroundEval.evalExpr(src, tokens, ast, extra, node: AstArena.nodeB(ast, node), &env, &out) }
        let r: i64 = PlaygroundEval.evalExpr(src, tokens, ast, extra, node: AstArena.nodeB(ast, node), &env, &out)
        PlaygroundEvalOps.evalBinOp(op, l: l, r: r, &env)
    }

    private static fun evalSliceExpr(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, node: u32, env: inout Span<i64>, out: inout Span<u8>) -> i64 {
        let b: i64 = PlaygroundEval.evalExpr(src, tokens, ast, extra, node: AstArena.nodeA(ast, node), &env, &out)
        let p = AstArena.nodeB(ast, node) as usize
        if p +% 1 >= extra.count { return 0 }
        let loN: u32 = extra[p]
        let hiN: u32 = extra[p +% 1]
        let lo: i64 = loN != 0 ? PlaygroundEval.evalExpr(src, tokens, ast, extra, node: loN, &env, &out) : 0
        var hi: i64 = hiN != 0 ? PlaygroundEval.evalExpr(src, tokens, ast, extra, node: hiN, &env, &out) : PlaygroundEvalOps.spanCount(b, env)
        if AstArena.nodeAux(ast, node) != 0 && hiN != 0 { hi +%= 1 }
        PlaygroundEvalOps.sliceSpan(b, lo: lo, hi: hi, &env)
    }

    private static fun evalIndexOrCast(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, node: u32, env: inout Span<i64>, out: inout Span<u8>) -> i64 {
        let k: u32 = AstArena.nodeKind(ast, node)
        if k == AstKind.index {
            let b: i64 = PlaygroundEval.evalExpr(src, tokens, ast, extra, node: AstArena.nodeA(ast, node), &env, &out)
            let ix: i64 = PlaygroundEval.evalExpr(src, tokens, ast, extra, node: AstArena.nodeB(ast, node), &env, &out)
            let sl: usize = PlaygroundEvalOps.spanElemSlot(b, idx: ix, &env)
            return sl != 0xFFFF_FFFF ? env[sl] : 0
        }
        if k == AstKind.sliceExpression { return PlaygroundEval.evalSliceExpr(src, tokens, ast, extra, node: node, &env, &out) }
        if k == AstKind.structLiteral { return PlaygroundEval.evalArrayLit(src, tokens, ast, extra, node: node, &env, &out) }
        if k == AstKind.castExpression {
            let iv: i64 = PlaygroundEval.evalExpr(src, tokens, ast, extra, node: AstArena.nodeA(ast, node), &env, &out)
            return PlaygroundEvalFp.evalCast(src, tokens, ast, tyNode: AstArena.nodeB(ast, node), val: iv, &env)
        }
        k == 44 ? PlaygroundEval.evalExpr(src, tokens, ast, extra, node: AstArena.nodeA(ast, node), &env, &out) : 0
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
        if k == AstKind.member { return PlaygroundEval.evalMemberExpr(src, tokens, ast, extra, node: node, &env, &out) }
        PlaygroundEval.evalIndexOrCast(src, tokens, ast, extra, node: node, &env, &out)
    }

    private static fun evalUnaryExpr(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, node: u32, env: inout Span<i64>, out: inout Span<u8>) -> i64 {
        let op: u32 = AstArena.nodeAux(ast, node)
        let v: i64 = PlaygroundEval.evalExpr(src, tokens, ast, extra, node: AstArena.nodeA(ast, node), &env, &out)
        if op == 53 { return PlaygroundEvalFp.isFloatHandle(v) ? PlaygroundEvalFp.negateFloat(v, &env) : (0 -% v) }
        op == 70 ? (~v) : (op == 99 ? v : (v == 0 ? 1 : 0))
    }

    private static fun evalIdentExpr(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, node: u32, _ env: Span<i64>) -> i64 {
        let ti = AstArena.nodeToken(ast, node) as usize
        if ti >= tokens.count { return 0 }
        let t: u64 = tokens[ti]
        if AstArena.nodeAux(ast, node) == 1 {
            var found = Span<u32>(stack: 1)
            return PlaygroundEvalOps.lookupEnumCase(src, tokens, ast, extra, root: env[516] as u32, enumHash: 0, caseHash: AstArena.tokenHash(src, t), &found)
        }
        if AstArena.tokenMatches(src, t, b"nil") { return PlaygroundEvalOps.nilSentinel }
        let sl: usize = PlaygroundEvalOps.lookupSlot(key: AstArena.tokenHash(src, t) as i64, env)
        sl != 0xFFFF_FFFF ? env[256 +% sl] : 0
    }

    private static fun evalExpr(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, node: u32, env: inout Span<i64>, out: inout Span<u8>) -> i64 {
        if node == 0 || env[513] != 0 || env[514] <= 0 { return 0 }
        env[514] -%= 1
        let k: u32 = AstArena.nodeKind(ast, node)
        if k == AstKind.intLiteral {
            let ti = AstArena.nodeToken(ast, node) as usize
            if ti >= tokens.count { return 0 }
            return AstArena.nodeAux(ast, node) == 1 ? PlaygroundEvalFp.boxF64Bits(bits: PlaygroundEvalFp.parseFloatToken(src, tokens[ti]), &env) : PlaygroundEvalOps.parseIntToken(src, tokens[ti])
        }
        if k == AstKind.boolLiteral { return AstArena.nodeAux(ast, node) != 0 ? 1 : 0 }
        if k == AstKind.ident { return PlaygroundEval.evalIdentExpr(src, tokens, ast, extra, node: node, env) }
        if k == AstKind.unary { return PlaygroundEval.evalUnaryExpr(src, tokens, ast, extra, node: node, &env, &out) }
        PlaygroundEval.evalExprHi(src, tokens, ast, extra, node: node, &env, &out)
    }

    private static fun shouldStopLoop(env: inout Span<i64>) -> bool {
        if env[513] == 2 { env[513] = 0
            return true }
        if env[513] == 3 { env[513] = 0 }
        env[513] != 0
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
            if vKey != 0 { PlaygroundEvalOps.bindVar(key: vKey, val: iv, &env) }
            PlaygroundEval.evalBlock(src, tokens, ast, extra, blk: AstArena.nodeB(ast, stmt), &env, &out)
            if PlaygroundEval.shouldStopLoop(&env) { break }
            iv +%= 1
        }
    }

    private static fun evalForIn(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, stmt: u32, env: inout Span<i64>, out: inout Span<u8>) {
        let seqH: i64 = PlaygroundEval.evalExpr(src, tokens, ast, extra, node: AstArena.nodeA(ast, stmt), &env, &out)
        let cnt: i64 = PlaygroundEvalOps.spanCount(seqH, env)
        let vt = AstArena.nodeToken(ast, stmt) as usize
        let vKey: i64 = vt < tokens.count ? (AstArena.tokenHash(src, tokens[vt]) as i64) : 0
        var i: i64 = 0
        for i < cnt && env[514] > 0 limit 1024 {
            let sl: usize = PlaygroundEvalOps.spanElemSlot(seqH, idx: i, &env)
            if vKey != 0 && sl != 0xFFFF_FFFF { PlaygroundEvalOps.bindVar(key: vKey, val: env[sl], &env) }
            PlaygroundEval.evalBlock(src, tokens, ast, extra, blk: AstArena.nodeB(ast, stmt), &env, &out)
            if PlaygroundEval.shouldStopLoop(&env) { break }
            i +%= 1
        }
    }

    private static fun evalWhileLoop(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, stmt: u32, env: inout Span<i64>, out: inout Span<u8>) {
        let cond: u32 = AstArena.nodeA(ast, stmt)
        for env[514] > 0 limit 65_536 {
            if PlaygroundEval.evalExpr(src, tokens, ast, extra, node: cond, &env, &out) == 0 || env[513] != 0 { break }
            PlaygroundEval.evalBlock(src, tokens, ast, extra, blk: AstArena.nodeB(ast, stmt), &env, &out)
            if PlaygroundEval.shouldStopLoop(&env) { break }
        }
    }

    private static fun evalAssignStmt(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, stmt: u32, env: inout Span<i64>, out: inout Span<u8>) {
        let lhs: u32 = AstArena.nodeA(ast, stmt)
        let rhs: i64 = PlaygroundEval.evalExpr(src, tokens, ast, extra, node: AstArena.nodeB(ast, stmt), &env, &out)
        let op: u32 = AstArena.nodeAux(ast, stmt)
        let lk: u32 = AstArena.nodeKind(ast, lhs)
        if lk == AstKind.ident {
            let nt = AstArena.nodeToken(ast, lhs) as usize
            if nt < tokens.count {
                let key = AstArena.tokenHash(src, tokens[nt]) as i64
                let sl: usize = PlaygroundEvalOps.lookupSlot(key: key, env)
                let nv: i64 = PlaygroundEvalOps.applyAssign(op: op, cur: sl != 0xFFFF_FFFF ? env[256 +% sl] : 0, rhs: rhs, &env)
                PlaygroundEvalOps.bindVar(key: key, val: nv, &env)
            }
            return
        }
        if lk == AstKind.member {
            let baseV: i64 = PlaygroundEval.evalExpr(src, tokens, ast, extra, node: AstArena.nodeA(ast, lhs), &env, &out)
            let mt = AstArena.nodeToken(ast, lhs) as usize
            if mt < tokens.count {
                let fSlot: usize = PlaygroundEvalOps.structFieldSlot(baseV, fieldHash: AstArena.tokenHash(src, tokens[mt]), env)
                if fSlot != 0xFFFF_FFFF { env[fSlot] = PlaygroundEvalOps.applyAssign(op: op, cur: env[fSlot], rhs: rhs, &env) }
            }
            return
        }
        if lk == AstKind.index {
            let b: i64 = PlaygroundEval.evalExpr(src, tokens, ast, extra, node: AstArena.nodeA(ast, lhs), &env, &out)
            let ix: i64 = PlaygroundEval.evalExpr(src, tokens, ast, extra, node: AstArena.nodeB(ast, lhs), &env, &out)
            let sl: usize = PlaygroundEvalOps.spanElemSlot(b, idx: ix, &env)
            if sl != 0xFFFF_FFFF { env[sl] = PlaygroundEvalOps.applyAssign(op: op, cur: env[sl], rhs: rhs, &env) }
        }
    }

    private static fun armMatches(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, arm: u32, subj: i64, env: inout Span<i64>, out: inout Span<u8>) -> bool {
        let aux: u32 = AstArena.nodeAux(ast, arm)
        let patN = (aux & 0xFF) as usize
        if patN == 0 { return true }
        let pOff = AstArena.nodeA(ast, arm) as usize
        var hit = false
        for pi in 0..patN {
            if pOff +% pi < extra.count && PlaygroundEval.evalExpr(src, tokens, ast, extra, node: extra[pOff +% pi], &env, &out) == subj { hit = true
                break }
        }
        if !hit { return false }
        if (aux & 0x100) != 0 && pOff +% patN < extra.count {
            return PlaygroundEval.evalExpr(src, tokens, ast, extra, node: extra[pOff +% patN], &env, &out) != 0
        }
        true
    }

    private static fun evalSwitchStmt(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, stmt: u32, env: inout Span<i64>, out: inout Span<u8>) {
        let subj: i64 = PlaygroundEval.evalExpr(src, tokens, ast, extra, node: AstArena.nodeA(ast, stmt), &env, &out)
        let off = AstArena.nodeB(ast, stmt) as usize
        for i in 0..(AstArena.nodeAux(ast, stmt) as usize) {
            if off +% i >= extra.count { break }
            let arm: u32 = extra[off +% i]
            if PlaygroundEval.armMatches(src, tokens, ast, extra, arm: arm, subj: subj, &env, &out) {
                PlaygroundEval.evalBlock(src, tokens, ast, extra, blk: AstArena.nodeB(ast, arm), &env, &out)
                return
            }
        }
    }

    private static fun evalStmtCtrl(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, stmt: u32, env: inout Span<i64>, out: inout Span<u8>) {
        switch AstArena.nodeKind(ast, stmt) {
            case 17 { PlaygroundEval.evalForRange(src, tokens, ast, extra, stmt: stmt, &env, &out) }
            case 47 { PlaygroundEval.evalForIn(src, tokens, ast, extra, stmt: stmt, &env, &out) }
            case 18 { PlaygroundEval.evalWhileLoop(src, tokens, ast, extra, stmt: stmt, &env, &out) }
            case 15 { PlaygroundEval.evalSwitchStmt(src, tokens, ast, extra, stmt: stmt, &env, &out) }
            case 19 { env[519] = PlaygroundEval.evalExpr(src, tokens, ast, extra, node: AstArena.nodeA(ast, stmt), &env, &out)
                env[513] = 1 }
            case 20 { env[513] = 2 }
            case 21 { env[513] = 3 }
            case 22 { env[519] = PlaygroundEval.evalExpr(src, tokens, ast, extra, node: AstArena.nodeA(ast, stmt), &env, &out) }
            case 10 { PlaygroundEval.evalBlock(src, tokens, ast, extra, blk: stmt, &env, &out) }
            default {}
        }
    }

    private static fun evalIfStmt(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, stmt: u32, env: inout Span<i64>, out: inout Span<u8>) {
        let aux: u32 = AstArena.nodeAux(ast, stmt)
        let v: i64 = PlaygroundEval.evalExpr(src, tokens, ast, extra, node: AstArena.nodeA(ast, stmt), &env, &out)
        let p = AstArena.nodeB(ast, stmt) as usize
        if p +% 1 >= extra.count { return }
        if aux == 1 || aux == 2 {
            let bt = AstArena.nodeToken(ast, stmt) as usize
            let isSome: bool = v != PlaygroundEvalOps.nilSentinel
            if isSome && bt < tokens.count { PlaygroundEvalOps.bindVar(key: AstArena.tokenHash(src, tokens[bt]) as i64, val: v, &env) }
            let br: u32 = aux == 2 ? (isSome ? 0 : extra[p +% 1]) : (isSome ? extra[p] : extra[p +% 1])
            if br != 0 { PlaygroundEval.evalBlock(src, tokens, ast, extra, blk: br, &env, &out) }
            return
        }
        let br: u32 = v != 0 ? extra[p] : extra[p +% 1]
        if br != 0 { PlaygroundEval.evalBlock(src, tokens, ast, extra, blk: br, &env, &out) }
    }

    private static fun evalStmt(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, stmt: u32, env: inout Span<i64>, out: inout Span<u8>) {
        if stmt == 0 || env[513] != 0 || env[514] <= 0 { return }
        env[514] -%= 1
        let k: u32 = AstArena.nodeKind(ast, stmt)
        if k == AstKind.letStatement || k == AstKind.variableStatement {
            let v: i64 = PlaygroundEval.evalExpr(src, tokens, ast, extra, node: AstArena.nodeB(ast, stmt), &env, &out)
            let nt = AstArena.nodeToken(ast, stmt) as usize
            if nt < tokens.count { PlaygroundEvalOps.bindVar(key: AstArena.tokenHash(src, tokens[nt]) as i64, val: v, &env) }
        } else if k == AstKind.assignStatement { PlaygroundEval.evalAssignStmt(src, tokens, ast, extra, stmt: stmt, &env, &out) }
        else if k == AstKind.ifStatement { PlaygroundEval.evalIfStmt(src, tokens, ast, extra, stmt: stmt, &env, &out) }
        else { PlaygroundEval.evalStmtCtrl(src, tokens, ast, extra, stmt: stmt, &env, &out) }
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
        env[523] = 528
    }

    private static fun runOneTest(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ meta: Span<u32>, env: inout Span<i64>, out: inout Span<u8>, summary: inout Span<u32>) {
        PlaygroundEval.resetRun(root: meta[0], &env)
        PlaygroundEval.evalBlock(src, tokens, ast, extra, blk: AstArena.nodeB(ast, meta[1]), &env, &out)
        let failed: bool = env[515] != 0 || env[513] == 4 || env[514] <= 0
        PlaygroundEvalOps.putS(failed ? b"[FAIL] test #" : b"[PASS] test #", &env, &out)
        PlaygroundEvalOps.putI64(val: meta[2] as i64, &env, &out)
        let nt = AstArena.nodeToken(ast, meta[1]) as usize
        if nt > 0 && nt < tokens.count { PlaygroundEvalOps.putS(b" \"", &env, &out)
            PlaygroundEvalOps.emitStringTok(src, tokens[nt], interp: false, &env, &out)
            PlaygroundEvalOps.putB('"', &env, &out) }
        if env[514] <= 0 { PlaygroundEvalOps.putS(b" (step budget exceeded)", &env, &out) }
        PlaygroundEvalOps.putB('\n', &env, &out)
        if failed { summary[1] +%= 1 } else { summary[0] +%= 1 }
    }

    /// Runs every `test "..."` block AND `main()` (if defined) from the parsed AST, writing stdout to `out`.
    pub static fun runModule(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, root: u32, out: inout Span<u8>, summary: inout Span<u32>) {
        var env = Span<i64>(stack: 16_384)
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
        let mFn: u32 = PlaygroundEvalOps.findFunction(src, tokens, ast, extra, root: root, ownerHash: 0, fnHash: PlaygroundEvalOps.hashBytes(b"main"))
        if mFn != 0 {
            PlaygroundEval.resetRun(root: root, &env)
            PlaygroundEval.evalBlock(src, tokens, ast, extra, blk: AstArena.nodeB(ast, mFn), &env, &out)
            summary[2] = 1
            summary[3] = env[519] as u32
            PlaygroundEvalOps.putS(b"main() -> ", &env, &out)
            PlaygroundEvalOps.putI64(val: env[519], &env, &out)
            PlaygroundEvalOps.putB('\n', &env, &out)
        }
        summary[4] = env[520] as u32
    }
}
