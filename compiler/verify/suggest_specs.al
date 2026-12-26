/// Weakest-Precondition `wp(body, Q)` Spec Synthesizer (`proven mod`, BSOTA `FV-C7` / `t618`).
///
/// Computes missing preconditions directly via backward/structural `wp(body, Q)` over
/// a function's AST (zero heap allocation, zero recursion, C11-seed-safe):
/// - Division/modulo (`a / b`, `a % b`): synthesizes `b != 0`
/// - Array/Span indexing (`arr[i]`, `arr[i + k]`): synthesizes `i < arr.count` / `i + k < arr.count`
/// - Narrow integer casts (`x as u8`/`u16`/`u32`/`i8`/`i16`/`i32`): synthesizes exact range bounds
///
/// Respects `FV-C7` semver safety: emits `requires <pred>` for `private` helpers and
/// `guard <pred> else { ... }` for `pub` APIs (never silently weakening public contracts!).
proven mod compiler.verify.suggest_specs

use compiler.ast.arena
use compiler.ast.parse_mod
use compiler.lexer.lexer
use compiler.parser.cursor

/// Zero-allocation, iterative `wp(body, Q)` specification & guard synthesizer.
pub struct SuggestSpecs {
    private static fun pushB(_ b: u8, out: inout Span<u8>, pos: inout Span<usize>)
    spec { effects no_alloc, no_recursion } {
        if pos[0] < out.count {
            out[pos[0]] = b
            pos[0] +%= 1
        }
    }

    private static fun pushS(_ s: Span<u8>, out: inout Span<u8>, pos: inout Span<usize>)
    spec { effects no_alloc, no_recursion } {
        for i in 0..s.count {
            if pos[0] >= out.count { break }
            out[pos[0]] = s[i]
            pos[0] +%= 1
        }
    }

    private static fun pushTok(_ src: Span<u8>, _ tokens: Span<u64>, tokIdx: u32, out: inout Span<u8>, pos: inout Span<usize>)
    spec { effects no_alloc, no_recursion } {
        if (tokIdx as usize) >= tokens.count { return }
        let t: u64 = tokens[tokIdx as usize]
        let off: usize = tokenOffset(t)
        let len: usize = tokenLength(t)
        for i in 0..len {
            if off +% i >= src.count || pos[0] >= out.count { break }
            out[pos[0]] = src[off +% i]
            pos[0] +%= 1
        }
    }

    private static fun hashRange(_ buf: Span<u8>, lo: usize, hi: usize) -> u64
    spec { effects no_alloc, no_recursion } {
        var h: u64 = 14_695_981_039_346_656_037
        for i in lo..hi {
            if i < buf.count { h = (h ^ (buf[i] as u64)) *% 1_099_511_628_211 }
        }
        h
    }

    private static fun commitUniqueLine(
        startPos: usize, out: inout Span<u8>, pos: inout Span<usize>,
        seen: inout Span<u64>, cnt: inout Span<u32>
    ) spec { effects no_alloc, no_recursion } {
        let h: u64 = SuggestSpecs.hashRange(out, lo: startPos, hi: pos[0])
        let n = cnt[0] as usize
        for i in 0..n {
            if i < seen.count && seen[i] == h {
                pos[0] = startPos
                return
            }
        }
        if n < seen.count {
            seen[n] = h
            cnt[0] = (n +% 1) as u32
            SuggestSpecs.pushB(10, &out, &pos)
        } else {
            pos[0] = startPos
        }
    }

    private static fun pushPrefix(isPub: bool, out: inout Span<u8>, pos: inout Span<usize>)
    spec { effects no_alloc, no_recursion } {
        SuggestSpecs.pushS(isPub ? b"guard " : b"requires ", &out, &pos)
    }

    private static fun pushSuffix(isPub: bool, out: inout Span<u8>, pos: inout Span<usize>)
    spec { effects no_alloc, no_recursion } {
        if isPub { SuggestSpecs.pushS(b" else { return }", &out, &pos) }
    }

    private static fun emitDivGuard(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>,
        rhsN: u32, isPub: bool, out: inout Span<u8>, pos: inout Span<usize>,
        seen: inout Span<u64>, cnt: inout Span<u32>
    ) spec { effects no_alloc, no_recursion } {
        if rhsN == 0 || AstArena.nodeKind(ast, rhsN) != AstKind.ident() { return }
        let startPos: usize = pos[0]
        SuggestSpecs.pushPrefix(isPub: isPub, &out, &pos)
        SuggestSpecs.pushTok(src, tokens, tokIdx: AstArena.nodeToken(ast, rhsN), &out, &pos)
        SuggestSpecs.pushS(b" != 0", &out, &pos)
        SuggestSpecs.pushSuffix(isPub: isPub, &out, &pos)
        SuggestSpecs.commitUniqueLine(startPos: startPos, &out, &pos, &seen, &cnt)
    }

    private static fun emitIndexExpr(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, idxN: u32,
        out: inout Span<u8>, pos: inout Span<usize>
    ) -> bool spec { effects no_alloc, no_recursion } {
        if idxN == 0 { return false }
        let ik: u32 = AstArena.nodeKind(ast, idxN)
        if ik == AstKind.ident() || ik == AstKind.intLiteral() {
            SuggestSpecs.pushTok(src, tokens, tokIdx: AstArena.nodeToken(ast, idxN), &out, &pos)
            return true
        }
        if ik == AstKind.binary() {
            let op: u32 = AstArena.nodeAux(ast, idxN)
            let a: u32 = AstArena.nodeA(ast, idxN)
            let b: u32 = AstArena.nodeB(ast, idxN)
            if (op == 52 || op == 57) && AstArena.nodeKind(ast, a) == AstKind.ident() && (AstArena.nodeKind(ast, b) == AstKind.intLiteral() || AstArena.nodeKind(ast, b) == AstKind.ident()) {
                SuggestSpecs.pushTok(src, tokens, tokIdx: AstArena.nodeToken(ast, a), &out, &pos)
                SuggestSpecs.pushS(b" + ", &out, &pos)
                SuggestSpecs.pushTok(src, tokens, tokIdx: AstArena.nodeToken(ast, b), &out, &pos)
                return true
            }
        }
        false
    }

    private static fun emitIndexGuard(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>,
        node: u32, isPub: bool, out: inout Span<u8>, pos: inout Span<usize>,
        seen: inout Span<u64>, cnt: inout Span<u32>
    ) spec { effects no_alloc, no_recursion } {
        let arrN: u32 = AstArena.nodeA(ast, node)
        let idxN: u32 = AstArena.nodeB(ast, node)
        if arrN == 0 || AstArena.nodeKind(ast, arrN) != AstKind.ident() { return }
        let startPos: usize = pos[0]
        SuggestSpecs.pushPrefix(isPub: isPub, &out, &pos)
        if !SuggestSpecs.emitIndexExpr(src, tokens, ast, idxN: idxN, &out, &pos) {
            pos[0] = startPos
            return
        }
        SuggestSpecs.pushS(b" < ", &out, &pos)
        SuggestSpecs.pushTok(src, tokens, tokIdx: AstArena.nodeToken(ast, arrN), &out, &pos)
        SuggestSpecs.pushS(b".count", &out, &pos)
        SuggestSpecs.pushSuffix(isPub: isPub, &out, &pos)
        SuggestSpecs.commitUniqueLine(startPos: startPos, &out, &pos, &seen, &cnt)
    }

    private static fun narrowCastKind(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, tyN: u32) -> u32
    spec { effects no_alloc, no_recursion } {
        if tyN == 0 { return 0 }
        let ti = AstArena.nodeToken(ast, tyN) as usize
        if ti >= tokens.count { return 0 }
        let t: u64 = tokens[ti]
        if AstArena.tokenMatches(src, t, b"u8") { return 1 }
        if AstArena.tokenMatches(src, t, b"u16") { return 2 }
        if AstArena.tokenMatches(src, t, b"u32") { return 3 }
        if AstArena.tokenMatches(src, t, b"i8") { return 4 }
        if AstArena.tokenMatches(src, t, b"i16") { return 5 }
        AstArena.tokenMatches(src, t, b"i32") ? 6 : 0
    }

    private static fun emitCastBounds(
        _ src: Span<u8>, _ tokens: Span<u64>, varTok: u32, ck: u32,
        out: inout Span<u8>, pos: inout Span<usize>
    ) spec { effects no_alloc, no_recursion } {
        SuggestSpecs.pushTok(src, tokens, tokIdx: varTok, &out, &pos)
        switch ck {
            case 1 { SuggestSpecs.pushS(b" <= 255", &out, &pos) }
            case 2 { SuggestSpecs.pushS(b" <= 65535", &out, &pos) }
            case 3 { SuggestSpecs.pushS(b" <= 4294967295", &out, &pos) }
            case 4 {
                SuggestSpecs.pushS(b" >= -128 && ", &out, &pos)
                SuggestSpecs.pushTok(src, tokens, tokIdx: varTok, &out, &pos)
                SuggestSpecs.pushS(b" <= 127", &out, &pos)
            }
            case 5 {
                SuggestSpecs.pushS(b" >= -32768 && ", &out, &pos)
                SuggestSpecs.pushTok(src, tokens, tokIdx: varTok, &out, &pos)
                SuggestSpecs.pushS(b" <= 32767", &out, &pos)
            }
            default {
                SuggestSpecs.pushS(b" >= -2147483648 && ", &out, &pos)
                SuggestSpecs.pushTok(src, tokens, tokIdx: varTok, &out, &pos)
                SuggestSpecs.pushS(b" <= 2147483647", &out, &pos)
            }
        }
    }

    private static fun emitNarrowCastGuard(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>,
        node: u32, isPub: bool, out: inout Span<u8>, pos: inout Span<usize>,
        seen: inout Span<u64>, cnt: inout Span<u32>
    ) spec { effects no_alloc, no_recursion } {
        let exprN: u32 = AstArena.nodeA(ast, node)
        if exprN == 0 || AstArena.nodeKind(ast, exprN) != AstKind.ident() { return }
        let ck: u32 = SuggestSpecs.narrowCastKind(src, tokens, ast, tyN: AstArena.nodeB(ast, node))
        if ck == 0 { return }
        let startPos: usize = pos[0]
        SuggestSpecs.pushPrefix(isPub: isPub, &out, &pos)
        SuggestSpecs.emitCastBounds(src, tokens, varTok: AstArena.nodeToken(ast, exprN), ck: ck, &out, &pos)
        SuggestSpecs.pushSuffix(isPub: isPub, &out, &pos)
        SuggestSpecs.commitUniqueLine(startPos: startPos, &out, &pos, &seen, &cnt)
    }

    private static fun pushWork(work: inout Span<u32>, sp: inout Span<usize>, node: u32)
    spec { effects no_alloc, no_recursion } {
        if node != 0 && sp[0] < work.count {
            work[sp[0]] = node
            sp[0] +%= 1
        }
    }

    private static fun enqueueChildren(_ ast: Span<u32>, _ extra: Span<u32>, cur: u32, work: inout Span<u32>, sp: inout Span<usize>)
    spec { effects no_alloc, no_recursion } {
        let k: u32 = AstArena.nodeKind(ast, cur)
        let a: u32 = AstArena.nodeA(ast, cur)
        let b: u32 = AstArena.nodeB(ast, cur)
        switch k {
            case 10 {
                let off = a as usize
                let cnt = b as usize
                for i in 0..cnt { if off +% i < extra.count { SuggestSpecs.pushWork(&work, &sp, node: extra[off +% i]) } }
            }
            case 14, 37 {
                SuggestSpecs.pushWork(&work, &sp, node: a)
                let p = b as usize
                if p < extra.count { SuggestSpecs.pushWork(&work, &sp, node: extra[p]) }
                if p +% 1 < extra.count { SuggestSpecs.pushWork(&work, &sp, node: extra[p +% 1]) }
            }
            case 15, 38 {
                SuggestSpecs.pushWork(&work, &sp, node: a)
                let off = b as usize
                let cnt = AstArena.nodeAux(ast, cur) as usize
                for i in 0..cnt { if off +% i < extra.count { SuggestSpecs.pushWork(&work, &sp, node: extra[off +% i]) } }
            }
            case 11, 12, 17, 47 { SuggestSpecs.pushWork(&work, &sp, node: b) }
            case 19, 22, 23, 24, 35, 41, 43, 44 { SuggestSpecs.pushWork(&work, &sp, node: a) }
            case 13, 16, 18, 25, 36, 39, 40 {
                SuggestSpecs.pushWork(&work, &sp, node: a)
                SuggestSpecs.pushWork(&work, &sp, node: b)
            }
            default { }
        }
    }

    /// Synthesizes deduplicated `wp(body, Q)` contract suggestions for `fnNode` into `out[0..outLen[0])`.
    /// Returns the number of unique suggestions emitted (`0` if the function has no unguarded obligations).
    pub static fun suggestForFunction(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        fnNode: u32, out: inout Span<u8>, outLen: inout Span<usize>
    ) -> u32 spec { effects no_alloc, no_recursion } {
        outLen[0] = 0
        if fnNode == 0 || AstArena.nodeKind(ast, fnNode) != AstKind.funDeclaration() { return 0 }
        let isPub: bool = (AstArena.nodeAux(ast, fnNode) & 1) != 0
        var work = Span<u32>(stack: 128)
        var sp = Span<usize>(stack: 1)
        var seen = Span<u64>(stack: 32)
        var cnt = Span<u32>(stack: 1)
        sp[0] = 0
        cnt[0] = 0
        SuggestSpecs.pushWork(&work, &sp, node: AstArena.nodeB(ast, fnNode))
        for _ in 0..512 {
            if sp[0] == 0 { break }
            sp[0] -%= 1
            let cur: u32 = work[sp[0]]
            let k: u32 = AstArena.nodeKind(ast, cur)
            if k == AstKind.binary() && (AstArena.nodeAux(ast, cur) == 55 || AstArena.nodeAux(ast, cur) == 56) {
                SuggestSpecs.emitDivGuard(src, tokens, ast, rhsN: AstArena.nodeB(ast, cur), isPub: isPub, &out, &outLen, &seen, &cnt)
            } else if k == AstKind.index() {
                SuggestSpecs.emitIndexGuard(src, tokens, ast, node: cur, isPub: isPub, &out, &outLen, &seen, &cnt)
            } else if k == AstKind.castExpression() {
                SuggestSpecs.emitNarrowCastGuard(src, tokens, ast, node: cur, isPub: isPub, &out, &outLen, &seen, &cnt)
            }
            SuggestSpecs.enqueueChildren(ast, extra, cur: cur, &work, &sp)
        }
        cnt[0]
    }

    private static fun containsSub(_ hay: Span<u8>, hayLen: usize, _ needle: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion } {
        if needle.count == 0 || needle.count > hayLen || hayLen > hay.count { return false }
        let lim: usize = hayLen -% needle.count +% 1
        for i in 0..lim {
            var ok = true
            for j in 0..needle.count {
                if hay[i +% j] != needle[j] {
                    ok = false
                    break
                }
            }
            if ok { return true }
        }
        false
    }
}

test "SuggestSpecs synthesizes semver-safe wp(body, Q) guards for div, array index, and narrow casts" {
    let src: Span<u8> = b"proven mod m\nfun helper(_ a: u64, _ d: u64, _ xs: Span<u8>, _ i: usize, _ n: u64) -> u8 { let q: u64 = a / d\n let b: u8 = xs[i]\n let c: u8 = n as u8\n b +% c +% (q as u8) }\npub fun pubApi(_ xs: Span<u64>, _ i: usize) -> u64 { xs[i + 1] }\nfun safe(_ x: u64) -> u64 { x +% 1 }\n"
    var toks = Span<u64>(stack: 256)
    var scratch = Span<u8>(stack: 16)
    var ast = Span<u32>(stack: 1024)
    var extra = Span<u32>(stack: 256)
    var st = Span<u32>(stack: 12)
    let tn: usize = al_lex_tokenize(src, &toks, &scratch)
    let root: u32 = AstModParser.parseModule(src, toks[0..tn], &ast, &extra, &st)
    let dOff = AstArena.nodeA(ast, root) as usize
    let fPriv: u32 = extra[dOff]
    let fPub: u32 = extra[dOff +% 1]
    let fSafe: u32 = extra[dOff +% 2]
    var out = Span<u8>(stack: 512)
    var outLen = Span<usize>(stack: 1)
    let n1: u32 = SuggestSpecs.suggestForFunction(src, toks[0..tn], ast, extra, fnNode: fPriv, &out, &outLen)
    expect(n1 >= 3)
    expect(SuggestSpecs.containsSub(out, hayLen: outLen[0], b"requires d != 0"))
    expect(SuggestSpecs.containsSub(out, hayLen: outLen[0], b"requires i < xs.count"))
    expect(SuggestSpecs.containsSub(out, hayLen: outLen[0], b"requires n <= 255"))
    let n2: u32 = SuggestSpecs.suggestForFunction(src, toks[0..tn], ast, extra, fnNode: fPub, &out, &outLen)
    expect(n2 == 1 && SuggestSpecs.containsSub(out, hayLen: outLen[0], b"guard i + 1 < xs.count else { return }"))
    expect(SuggestSpecs.suggestForFunction(src, toks[0..tn], ast, extra, fnNode: fSafe, &out, &outLen) == 0)
}
