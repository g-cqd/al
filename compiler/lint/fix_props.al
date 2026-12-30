/// Automated Source-Level Computed-Property Migrator (`al fix --migrate-props`, `t595` / BSOTA-12).
///
/// Zero-allocation, C11-seed-safe (`proven mod`, `no_alloc`, `no_recursion`) token-driven rewriter:
/// 1. Finds pure 0-arg `W0212` getter declarations (`pub fun isFoo() -> T`, `pub fun count() -> usize`,
///    `pub static fun empty() -> T`, etc.) outside `protocol` bodies, skipping `mutating`, `consuming`,
///    `native`, `@export(...)`, `throws`, void, bodyless, and parameterized functions.
/// 2. Rewrites declarations in-place: `fun name() -> T` -> `var name: T` (preserving visibility,
///    `static`, `spec { ... }`, doc comments, and indentation byte-for-byte).
/// 3. Rewrites unambiguous `.name()` call sites in the same file -> `.name`.
proven mod compiler.lint.fix_props

use compiler.lexer.lexer
use compiler.lexer.token
use compiler.lint.diag_codes
use compiler.parser.cursor

/// Zero-allocation token-driven source migrator for `W0212` (`prefer_computed_property`, up to `256` decls/file).
pub struct FixProps {
    /// Maximum migrable declarations per file (`256`, 4× raised).
    pub static fun maxDecls() -> usize spec { effects no_alloc, no_recursion; ensures result == 256 } { 256 }
    private static fun tokEq(_ src: Span<u8>, _ tok: u64, _ pat: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion } {
        let l: usize = tokenLength(tok)
        let o: usize = tokenOffset(tok)
        if l != pat.count || o > src.count || l > src.count -% o { return false }
        for k in 0..pat.count {
            if src[o +% k] != pat[k] { return false }
        }
        true
    }

    private static fun hashTok(_ src: Span<u8>, _ tok: u64) -> u64
    spec { effects no_alloc, no_recursion } {
        let l: usize = tokenLength(tok)
        let o: usize = tokenOffset(tok)
        if l == 0 || o > src.count || l > src.count -% o { return 0 }
        var h: u64 = 0xCBF2_9CE4_8422_2325
        for k in 0..l {
            h = (h ^ (src[o +% k] as u64)) *% 0x0000_0100_0000_01B3
        }
        h != 0 ? h : 1
    }

    private static fun hasStaticBefore(_ src: Span<u8>, _ toks: Span<u64>, funPos: usize) -> bool
    spec { effects no_alloc, no_recursion } {
        funPos > 0 && FixProps.tokEq(src, toks[funPos -% 1], b"static")
    }

    private static fun isStaticPropName(_ src: Span<u8>, _ tok: u64) -> bool
    spec { effects no_alloc, no_recursion } {
        FixProps.tokEq(src, tok, b"zero")
            || FixProps.tokEq(src, tok, b"empty")
            || FixProps.tokEq(src, tok, b"null")
    }

    private static fun isArrowTermTok(_ tk: u8) -> bool
    spec { effects no_alloc, no_recursion } {
        tk == 4 || tk == 34 || tk == 40
    }

    /// Returns `true` iff the return type after `->` at `arrowPos` is followed by a function body `{` (optionally after `spec { ... }`).
    private static fun hasBodyAfterArrow(_ src: Span<u8>, _ toks: Span<u64>, arrowPos: usize) -> bool
    spec { effects no_alloc, no_recursion } {
        var i: usize = arrowPos +% 1
        var angle: usize = 0
        for _step in 0..128 {
            if i >= toks.count { return false }
            let tk: u8 = tokenKind(toks[i])
            if tk == 45 { angle +%= 1 }
            else if tk == 46 && angle > 0 { angle -%= 1 }
            else if angle == 0 {
                if tk == 33 || FixProps.tokEq(src, toks[i], b"spec") { return true }
                if FixProps.isArrowTermTok(tk) { return false }
            }
            i +%= 1
        }
        false
    }

    private static fun isMigrableGetterAt(_ src: Span<u8>, _ toks: Span<u64>, funPos: usize) -> bool
    spec { effects no_alloc, no_recursion } {
        if funPos +% 5 >= toks.count || tokenKind(toks[funPos]) != 4 { return false }
        if tokenKind(toks[funPos +% 2]) != 35 || tokenKind(toks[funPos +% 3]) != 36 { return false }
        if tokenKind(toks[funPos +% 4]) != 72 { return false }
        if !FixProps.hasBodyAfterArrow(src, toks, arrowPos: funPos +% 4) { return false }
        if DiagCodes.isPreferComputedPropAt(src, toks, funPos: funPos) { return true }
        FixProps.hasStaticBefore(src, toks, funPos: funPos) && FixProps.isStaticPropName(src, toks[funPos +% 1])
    }

    private static fun skipBalancedBrace(_ toks: Span<u64>, from lbracePos: usize) -> usize
    spec { effects no_alloc, no_recursion } {
        var i: usize = lbracePos
        var depth: usize = 0
        for _step in 0..16_384 {
            if i >= toks.count { return i }
            let tk: u8 = tokenKind(toks[i])
            if tk == 33 { depth +%= 1 }
            else if tk == 34 {
                if depth <= 1 { return i +% 1 }
                depth -%= 1
            }
            i +%= 1
        }
        i
    }

    private static fun skipProtocolBlock(_ toks: Span<u64>, from protoPos: usize) -> usize
    spec { effects no_alloc, no_recursion } {
        var i: usize = protoPos +% 1
        for _step in 0..128 {
            if i >= toks.count { return i }
            if tokenKind(toks[i]) == 33 {
                return FixProps.skipBalancedBrace(toks, from: i)
            }
            i +%= 1
        }
        protoPos +% 1
    }

    private static fun collectMigrableDecls(
        _ src: Span<u8>, _ toks: Span<u64>, declIdx: inout Span<usize>, nameHashes: inout Span<u64>
    ) -> usize
    spec { effects no_alloc, no_recursion } {
        var count: usize = 0
        var i: usize = 0
        for _step in 0..262_144 {
            if i >= toks.count { break }
            if FixProps.tokEq(src, toks[i], b"protocol") {
                i = FixProps.skipProtocolBlock(toks, from: i)
                continue
            }
            if FixProps.isMigrableGetterAt(src, toks, funPos: i) && count < declIdx.count && count < nameHashes.count {
                declIdx[count] = i
                nameHashes[count] = FixProps.hashTok(src, toks[i +% 1])
                count +%= 1
            }
            i +%= 1
        }
        count
    }

    private static fun containsHash(_ hashes: Span<u64>, count: usize, _ target: u64) -> bool
    spec { effects no_alloc, no_recursion; requires count <= hashes.count } {
        if target == 0 { return false }
        for i in 0..count {
            if hashes[i] == target { return true }
        }
        false
    }

    private static fun appendBytes(_ src: Span<u8>, from lo: usize, to hi: usize, out: inout Span<u8>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        if lo > hi || hi > src.count { return false }
        let n: usize = hi -% lo
        if pos[0] > out.count || n > out.count -% pos[0] { return false }
        for k in 0..n {
            out[pos[0] +% k] = src[lo +% k]
        }
        pos[0] +%= n
        true
    }

    private static fun appendLit(_ lit: Span<u8>, out: inout Span<u8>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        if pos[0] > out.count || lit.count > out.count -% pos[0] { return false }
        for k in 0..lit.count {
            out[pos[0] +% k] = lit[k]
        }
        pos[0] +%= lit.count
        true
    }

    /// Rewrites one matched declaration at `toks[fnIdx]`: `fun name() -> T` -> `var name: T`.
    private static fun rewriteDecl(
        _ src: Span<u8>, _ toks: Span<u64>, fnIdx: usize,
        out: inout Span<u8>, pos: inout Span<usize>, srcCursor: inout Span<usize>
    ) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 && srcCursor.count >= 1 } {
        if fnIdx +% 4 >= toks.count { return false }
        let funOff: usize = tokenOffset(toks[fnIdx])
        let funEnd: usize = funOff +% tokenLength(toks[fnIdx])
        let nameEnd: usize = tokenOffset(toks[fnIdx +% 1]) +% tokenLength(toks[fnIdx +% 1])
        let arrowEnd: usize = tokenOffset(toks[fnIdx +% 4]) +% tokenLength(toks[fnIdx +% 4])
        if !FixProps.appendBytes(src, from: srcCursor[0], to: funOff, &out, &pos) { return false }
        if !FixProps.appendLit(b"var", &out, &pos) { return false }
        if !FixProps.appendBytes(src, from: funEnd, to: nameEnd, &out, &pos) { return false }
        if !FixProps.appendLit(b":", &out, &pos) { return false }
        srcCursor[0] = arrowEnd
        true
    }

    private static fun isMatchingCallAt(_ src: Span<u8>, _ toks: Span<u64>, at idx: usize, _ hashes: Span<u64>, hashCnt: usize) -> bool
    spec { effects no_alloc, no_recursion; requires hashCnt <= hashes.count } {
        if idx +% 3 >= toks.count { return false }
        if tokenKind(toks[idx]) != 42 || tokenKind(toks[idx +% 2]) != 35 || tokenKind(toks[idx +% 3]) != 36 {
            return false
        }
        FixProps.containsHash(hashes, count: hashCnt, FixProps.hashTok(src, toks[idx +% 1]))
    }

    private static fun applyRewrites(
        _ src: Span<u8>, _ toks: Span<u64>, _ declIdx: Span<usize>, _ hashes: Span<u64>, declCnt: usize,
        out: inout Span<u8>, outCounts: inout Span<usize>
    ) -> usize
    spec { effects no_alloc, no_recursion; requires declCnt <= declIdx.count && declCnt <= hashes.count && outCounts.count >= 2 } {
        var pos = Span<usize>(stack: 1)
        var srcCur = Span<usize>(stack: 1)
        var dNext: usize = 0
        var callsFixed: usize = 0
        for i in 0..toks.count {
            if dNext < declCnt && i == declIdx[dNext] {
                if !FixProps.rewriteDecl(src, toks, fnIdx: i, &out, &pos, &srcCur) { return 0 }
                dNext +%= 1
            } else if FixProps.isMatchingCallAt(src, toks, at: i, hashes, hashCnt: declCnt) {
                let lpOff: usize = tokenOffset(toks[i +% 2])
                let rpEnd: usize = tokenOffset(toks[i +% 3]) +% tokenLength(toks[i +% 3])
                if lpOff >= srcCur[0] {
                    if !FixProps.appendBytes(src, from: srcCur[0], to: lpOff, &out, &pos) { return 0 }
                    srcCur[0] = rpEnd
                    callsFixed +%= 1
                }
            }
        }
        if !FixProps.appendBytes(src, from: srcCur[0], to: src.count, &out, &pos) { return 0 }
        outCounts[0] = declCnt
        outCounts[1] = callsFixed
        pos[0]
    }

    /// Migrates safe `W0212` 0-arg pure getters and unambiguous `.prop()` call sites in `src` into `out`.
    /// Stores `(declsRewritten, callSitesRewritten)` in `outCounts[0..2)`. Returns output byte length (`0` on overflow).
    pub static fun migrateProps(
        _ src: Span<u8>, _ toks: Span<u64>, out: inout Span<u8>, outCounts: inout Span<usize>
    ) -> usize
    spec { effects no_alloc, no_recursion; requires outCounts.count >= 2 } {
        var declIdx = Span<usize>(stack: 256)
        var hashes = Span<u64>(stack: 256)
        let declCnt: usize = FixProps.collectMigrableDecls(src, toks, &declIdx, &hashes)
        if declCnt == 0 {
            var pos = Span<usize>(stack: 1)
            outCounts[0] = 0
            outCounts[1] = 0
            return FixProps.appendBytes(src, from: 0, to: src.count, &out, &pos) ? pos[0] : 0
        }
        FixProps.applyRewrites(src, toks, declIdx, hashes, declCnt: declCnt, &out, &outCounts)
    }
}

test "FixProps migrates pure 0-arg getters & call sites, skips protocol/mutating/@export, and is idempotent" {
    let src: Span<u8> = b"mod demo\nprotocol P { fun isEmpty() -> bool }\nstruct S {\n    pub let n: u32\n    pub static fun empty() -> S spec { effects no_alloc } { S(n: 0) }\n    pub fun isEmpty() -> bool { self.n == 0 }\n    pub mutating fun count() -> u32 { self.n }\n    @export(\"C\") pub fun getVal() -> u32 { 1 }\n}\nfun run() -> bool { let s = S.empty()\n s.isEmpty() }\n"
    var toks = Span<u64>(stack: 256)
    var scratch = Span<u8>(stack: 16)
    let tn: usize = lexTokenize(src, &toks, &scratch)
    var out = Span<u8>(stack: 1024)
    var counts = Span<usize>(stack: 2)
    let outLen: usize = FixProps.migrateProps(src, toks[0..tn], &out, &counts)
    // Expect exactly 2 decls (`static fun empty()` + `fun isEmpty()`) and 2 call sites (`S.empty()` + `s.isEmpty()`)
    // while protocol `P.isEmpty()`, `mutating fun count()`, and `@export("C") getVal()` are untouched!
    expect(outLen > 0 && counts[0] == 2 && counts[1] == 2)

    // Idempotency: running a second pass on `out[0..outLen)` performs 0 rewrites and preserves exact length!
    let tn2: usize = lexTokenize(out[0..outLen], &toks, &scratch)
    var out2 = Span<u8>(stack: 1024)
    var counts2 = Span<usize>(stack: 2)
    let outLen2: usize = FixProps.migrateProps(out[0..outLen], toks[0..tn2], &out2, &counts2)
    expect(outLen2 == outLen && counts2[0] == 0 && counts2[1] == 0)
}
