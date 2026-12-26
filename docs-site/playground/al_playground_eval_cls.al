/// First-Class Closures & Higher-Order Function Support for the Browser WASM Playground (`t782`).
///
/// Hydrates `AstKind.closureExpression` bodies once into the module's AST arena via `AstStmtParser.parseBlock`,
/// and represents runtime closure values as tagged arena handles (`0x5A1B_0000_0000_0000 | offset`) capturing
/// outer bindings by value in `env[528..env.count)`.
proven mod al_playground_eval_cls

use compiler.ast.arena
use compiler.ast.parse_stmt
use compiler.parser.cursor

/// Pure, zero-`unsafe` closure hydration, value-capture boxing, and frame binding helpers.
pub struct PlaygroundEvalCls {
    pub static var closureTag: u64 { 0x5A1B_0000_0000_0000 }
    pub static var tagMask: u64 { 0xFFFF_0000_0000_0000 }

    /// Returns `true` iff `h` is a tagged closure handle in the flat evaluator arena.
    pub static fun isClosureHandle(_ h: i64) -> bool
    spec { effects no_alloc, no_recursion } {
        ((h as u64) & PlaygroundEvalCls.tagMask) == PlaygroundEvalCls.closureTag
    }

    private static fun findMatchingBrace(_ tokens: Span<u64>, lb: u32) -> u32
    spec { effects no_alloc, no_recursion } {
        var idx = lb as usize
        if idx >= tokens.count { return lb }
        var depth: i64 = 0
        for idx < tokens.count limit 2048 {
            let k: u8 = tokenKind(tokens[idx])
            if k == 33 { depth +%= 1 }
            else if k == 34 {
                depth -%= 1
                if depth <= 0 { return idx as u32 }
            }
            idx +%= 1
        }
        lb
    }

    private static fun findInToken(_ src: Span<u8>, _ tokens: Span<u64>, lb: u32, endTok: u32) -> u32
    spec { effects no_alloc, no_recursion } {
        var idx: usize = (lb as usize) +% 1
        let hi = endTok as usize
        var pDepth: i64 = 0
        var bDepth: i64 = 0
        for idx < hi && idx < tokens.count limit 256 {
            let k: u8 = tokenKind(tokens[idx])
            if k == 35 { pDepth +%= 1 }
            else if k == 36 { pDepth -%= 1 }
            else if k == 37 { bDepth +%= 1 }
            else if k == 38 { bDepth -%= 1 }
            else if pDepth == 0 && bDepth == 0 && AstArena.tokenMatches(src, tokens[idx], b"in") {
                return idx as u32
            }
            idx +%= 1
        }
        0
    }

    /// Parses every `AstKind.closureExpression` body once into `ast`/`extra` (`nodeA = bodyBlk`, `nodeB = hdrEnd`).
    pub static fun hydrateClosures(
        _ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>
    ) {
        var id: u32 = 1
        for id < st[1] limit 1024 {
            if AstArena.nodeKind(ast, id) == AstKind.closureExpression && AstArena.nodeA(ast, id) == 0 {
                let lb: u32 = AstArena.nodeToken(ast, id)
                let endTok: u32 = PlaygroundEvalCls.findMatchingBrace(tokens, lb: lb)
                let inTok: u32 = PlaygroundEvalCls.findInToken(src, tokens, lb: lb, endTok: endTok)
                let hdrEnd: u32 = inTok != 0 ? inTok : lb
                st[0] = hdrEnd
                let savedErr: u32 = st[3]
                let blk: u32 = AstStmtParser.parseBlock(src, tokens, &ast, &extra, &st)
                st[3] = savedErr
                let base: usize = (id as usize) *% 4
                if base +% 3 < ast.count {
                    ast[base +% 2] = blk
                    ast[base +% 3] = hdrEnd
                }
            }
            id +%= 1
        }
    }

    private static fun collectExplicitCaps(
        _ src: Span<u8>, _ tokens: Span<u64>, startIdx: usize, hi: usize,
        _ env: Span<i64>, capKeys: inout Span<i64>, capVals: inout Span<i64>, outNext: inout Span<usize>
    ) -> usize
    spec { effects no_alloc; requires env.count >= 528 && outNext.count >= 1 } {
        var idx: usize = startIdx +% 1
        var cnt: usize = 0
        for idx < hi && idx < tokens.count limit 64 {
            let k: u8 = tokenKind(tokens[idx])
            if k == 38 {
                outNext[0] = idx +% 1
                return cnt
            }
            if k == 25 && cnt < capKeys.count {
                let key = AstArena.tokenHash(src, tokens[idx]) as i64
                let sl: usize = PlaygroundEvalOps.lookupSlot(key: key, env)
                capKeys[cnt] = key
                capVals[cnt] = sl != 0xFFFF_FFFF ? env[256 +% sl] : 0
                cnt +%= 1
            }
            idx +%= 1
        }
        outNext[0] = idx
        cnt
    }

    private static fun collectFrameCaps(_ env: Span<i64>, capKeys: inout Span<i64>, capVals: inout Span<i64>) -> usize
    spec { effects no_alloc, no_recursion; requires env.count >= 528 } {
        let fBase = env[518] as usize
        let top = env[512] as usize
        var cnt: usize = 0
        var i: usize = fBase
        for i < top && i < 256 && cnt < capKeys.count limit 16 {
            capKeys[cnt] = env[i]
            capVals[cnt] = env[256 +% i]
            cnt +%= 1
            i +%= 1
        }
        cnt
    }

    private static fun parenDelta(_ k: u8) -> i64
    spec { effects no_alloc, no_recursion } {
        (k == 35 || k == 37) ? 1 : ((k == 36 || k == 38) ? -1 : 0)
    }

    private static fun isNamedIdent(_ src: Span<u8>, _ tok: u64) -> bool
    spec { effects no_alloc, no_recursion } {
        tokenKind(tok) == 25 && !AstArena.tokenMatches(src, tok, b"_")
    }

    private static fun parseOneParenParam(
        _ src: Span<u8>, _ tokens: Span<u64>, startIdx: usize, hi: usize, outNext: inout Span<usize>
    ) -> i64
    spec { effects no_alloc, no_recursion; requires outNext.count >= 1 } {
        var idx: usize = startIdx
        var pDepth: i64 = 0
        var inType = false
        var lastKey: i64 = 0
        let lim: usize = hi <= tokens.count ? hi : tokens.count
        for idx < lim limit 64 {
            let k: u8 = tokenKind(tokens[idx])
            if pDepth == 0 && (k == 36 || k == 39) {
                outNext[0] = k == 39 ? (idx +% 1) : idx
                return lastKey
            }
            pDepth +%= PlaygroundEvalCls.parenDelta(k)
            if pDepth == 0 && k == 41 { inType = true }
            if pDepth == 0 && !inType && PlaygroundEvalCls.isNamedIdent(src, tokens[idx]) {
                lastKey = AstArena.tokenHash(src, tokens[idx]) as i64
            }
            idx +%= 1
        }
        outNext[0] = idx
        lastKey
    }

    private static fun parseParenParams(
        _ src: Span<u8>, _ tokens: Span<u64>, startIdx: usize, hi: usize, paramKeys: inout Span<i64>
    ) -> usize
    spec { effects no_alloc, no_recursion } {
        var idx: usize = startIdx +% 1
        var cnt: usize = 0
        var nextBox = Span<usize>(stack: 1)
        for idx < hi && idx < tokens.count && tokenKind(tokens[idx]) != 36 limit 16 {
            let key: i64 = PlaygroundEvalCls.parseOneParenParam(src, tokens, startIdx: idx, hi: hi, &nextBox)
            if key != 0 && cnt < paramKeys.count {
                paramKeys[cnt] = key
                cnt +%= 1
            }
            idx = nextBox[0] > idx ? nextBox[0] : (idx +% 1)
        }
        cnt
    }

    private static fun parseBareParams(
        _ src: Span<u8>, _ tokens: Span<u64>, startIdx: usize, hi: usize, paramKeys: inout Span<i64>
    ) -> usize
    spec { effects no_alloc, no_recursion } {
        var idx: usize = startIdx
        var cnt: usize = 0
        for idx < hi && idx < tokens.count limit 32 {
            let k: u8 = tokenKind(tokens[idx])
            if k == 25 && !AstArena.tokenMatches(src, tokens[idx], b"_") && cnt < paramKeys.count {
                paramKeys[cnt] = AstArena.tokenHash(src, tokens[idx]) as i64
                cnt +%= 1
            }
            idx +%= 1
        }
        cnt
    }

    private static fun parseClosureParams(
        _ src: Span<u8>, _ tokens: Span<u64>, lb: usize, hdrEnd: usize, startIdx: usize, paramKeys: inout Span<i64>
    ) -> usize
    spec { effects no_alloc, no_recursion } {
        if hdrEnd <= lb || startIdx >= hdrEnd || startIdx >= tokens.count { return 0 }
        tokenKind(tokens[startIdx]) == 35
            ? PlaygroundEvalCls.parseParenParams(src, tokens, startIdx: startIdx, hi: hdrEnd, &paramKeys)
            : PlaygroundEvalCls.parseBareParams(src, tokens, startIdx: startIdx, hi: hdrEnd, &paramKeys)
    }

    /// Allocates a value-capturing closure handle inside `env[528..env.count)` for hydrated `node`.
    pub static fun allocClosure(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, node: u32, env: inout Span<i64>
    ) -> i64
    spec { effects no_alloc; requires env.count >= 528 } {
        let bodyBlk: u32 = AstArena.nodeA(ast, node)
        let lb = AstArena.nodeToken(ast, node) as usize
        let hdrEnd = AstArena.nodeB(ast, node) as usize
        var capKeys = Span<i64>(stack: 16)
        var capVals = Span<i64>(stack: 16)
        var paramKeys = Span<i64>(stack: 8)
        var nextPos = Span<usize>(stack: 1)
        nextPos[0] = lb +% 1
        let hasCapList: bool = hdrEnd > lb && lb +% 1 < tokens.count && tokenKind(tokens[lb +% 1]) == 37
        let capCnt: usize = hasCapList
            ? PlaygroundEvalCls.collectExplicitCaps(src, tokens, startIdx: lb +% 1, hi: hdrEnd, env, &capKeys, &capVals, &nextPos)
            : PlaygroundEvalCls.collectFrameCaps(env, &capKeys, &capVals)
        let paramCnt: usize = PlaygroundEvalCls.parseClosureParams(src, tokens, lb: lb, hdrEnd: hdrEnd, startIdx: nextPos[0], &paramKeys)
        let need: usize = 3 +% (capCnt *% 2) +% paramCnt
        let off = env[523] as usize
        if off < 528 || off +% need > env.count || off >= 65_535 {
            env[513] = 4
            return 0
        }
        env[off] = bodyBlk as i64
        env[off +% 1] = capCnt as i64
        env[off +% 2] = paramCnt as i64
        for i in 0..capCnt {
            env[off +% 3 +% i] = capKeys[i]
            env[off +% 3 +% capCnt +% i] = capVals[i]
        }
        for j in 0..paramCnt { env[off +% 3 +% (capCnt *% 2) +% j] = paramKeys[j] }
        env[523] = (off +% need) as i64
        (PlaygroundEvalCls.closureTag | ((off as u64) & 0xFFFF)) as i64
    }

    /// Returns the hydrated `AstKind.block` node for closure handle `h`, or `0`.
    pub static fun bodyBlockOf(_ h: i64, _ env: Span<i64>) -> u32
    spec { effects no_alloc, no_recursion } {
        if !PlaygroundEvalCls.isClosureHandle(h) { return 0 }
        let off = ((h as u64) & 0xFFFF) as usize
        (off >= 528 && off < env.count) ? (env[off] as u32) : 0
    }

    /// Pushes closure captures and positional call arguments into the active frame.
    pub static fun bindClosureFrame(_ h: i64, _ argVals: Span<i64>, lim: usize, env: inout Span<i64>)
    spec { effects no_alloc; requires env.count >= 528 } {
        if !PlaygroundEvalCls.isClosureHandle(h) { return }
        let off = ((h as u64) & 0xFFFF) as usize
        if off < 528 || off +% 3 > env.count { return }
        let capCnt = env[off +% 1] as usize
        let paramCnt = env[off +% 2] as usize
        if capCnt > 16 || paramCnt > 8 || off +% 3 +% (capCnt *% 2) +% paramCnt > env.count { return }
        for i in 0..capCnt {
            PlaygroundEvalOps.bindVar(key: env[off +% 3 +% i], val: env[off +% 3 +% capCnt +% i], &env)
        }
        let pLim: usize = paramCnt <= lim ? paramCnt : lim
        let pBase: usize = off +% 3 +% (capCnt *% 2)
        for j in 0..pLim {
            PlaygroundEvalOps.bindVar(key: env[pBase +% j], val: argVals[j], &env)
        }
    }

    /// Binds positional call arguments to a `funDeclaration` parameter list (skipping hidden `self`).
    pub static fun bindCallParams(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        fnNode: u32, _ argVals: Span<i64>, lim: usize, env: inout Span<i64>
    )
    spec { effects no_alloc; requires env.count >= 528 } {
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
                if pt < tokens.count {
                    PlaygroundEvalOps.bindVar(key: AstArena.tokenHash(src, tokens[pt]) as i64, val: argVals[i], &env)
                }
            }
        }
    }

    /// Returns `true` iff `node` is an uppercase identifier (type/namespace receiver like `Math`, `Bits`, `Point`).
    pub static fun isUpperIdent(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, node: u32) -> bool
    spec { effects no_alloc, no_recursion } {
        let ti = AstArena.nodeToken(ast, node) as usize
        let off: usize = (AstArena.nodeKind(ast, node) == AstKind.ident && ti < tokens.count) ? tokenOffset(tokens[ti]) : src.count
        off < src.count && src[off] >= 'A' && src[off] <= 'Z'
    }

    /// Resets per-test / `main()` interpreter state registers inside `env`.
    pub static fun resetRun(root: u32, env: inout Span<i64>)
    spec { effects no_alloc, no_recursion; requires env.count >= 528 } {
        for i in 512..520 { env[i] = 0 }
        env[514] = 200_000
        env[516] = root as i64
        env[523] = 528
    }
}
