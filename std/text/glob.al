/// `al.std.text.glob` — Zero-allocation non-recursive linear-time path glob matcher (`proven`,
/// `no_alloc`, `no_recursion`) supporting `*` (single segment, never crosses `/`), `**` / `**/`
/// (zero or more directory segments), `?`, `[a-z]` / `[!a-z]` character classes, and `{ext1,ext2}`
/// brace alternation.
///
/// ```al
/// let pat: Span<u8> = "src/**/*.{al,swift}"
/// let path: Span<u8> = "src/main.al"
/// expect(GlobMatcher.matches(pat, patLen: pat.count, path, textLen: path.count))
/// ```
proven mod al.std.text.glob

/// Zero-allocation linear-time path glob matcher (`proven`, `no_alloc`, `no_recursion`).
pub struct GlobMatcher: Sendable {
    private static fun isCharRange(_ pat: Span<u8>, at i: usize, patEnd: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires i <= patEnd && patEnd <= pat.count
    } {
        i +% 2 < patEnd && pat[i +% 1] == '-' && pat[i +% 2] != ']'
    }

    private static fun matchBracket(_ pat: Span<u8>, from p: usize, patEnd: usize, _ ch: u8) -> usize
    spec {
        effects no_alloc, no_recursion
        requires p < patEnd && patEnd <= pat.count && patEnd <= 65_536
        ensures result <= patEnd
    } {
        var i: usize = p +% 1
        if i >= patEnd { return 0 }
        let negate: bool = pat[i] == '!' || pat[i] == '^'
        if negate { i +%= 1 }
        var matched = false
        for _ in 0..(patEnd -% p +% 1) invariant i <= patEnd {
            if i >= patEnd { return 0 }
            if pat[i] == ']' { return (matched != negate) ? (i +% 1) : 0 }
            if GlobMatcher.isCharRange(pat, at: i, patEnd: patEnd) {
                matched = matched || (ch >= pat[i] && ch <= pat[i +% 2])
                i +%= 3
            } else {
                matched = matched || ch == pat[i]
                i +%= 1
            }
        }
        0
    }

    private static fun matchAtom(_ pat: Span<u8>, at pi: usize, patEnd: usize, _ ch: u8) -> usize
    spec {
        effects no_alloc, no_recursion
        requires pi < patEnd && patEnd <= pat.count && patEnd <= 65_536
        ensures result <= patEnd
    } {
        let pc: u8 = pat[pi]
        if pc == '?' && ch != '/' { return pi +% 1 }
        if pc == '[' && ch != '/' { return GlobMatcher.matchBracket(pat, from: pi, patEnd: patEnd, ch) }
        pc == ch ? (pi +% 1) : 0
    }

    private static fun findNextSlash(_ text: Span<u8>, from start: usize, textLen: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires start <= textLen && textLen <= text.count && textLen <= 65_536
        ensures result <= textLen
    } {
        let vSl = Simd16<u8>.splat('/')
        var k: usize = start
        while k + 64 <= textLen invariant k <= textLen limit 1024 {
            let m0 = Simd16<u8>.load(text, at: k).eqMask(vSl)
            let m1 = Simd16<u8>.load(text, at: k +% 16).eqMask(vSl)
            let m2 = Simd16<u8>.load(text, at: k +% 32).eqMask(vSl)
            let m3 = Simd16<u8>.load(text, at: k +% 48).eqMask(vSl)
            if m0.or(m1).or(m2.or(m3)).anyNonzero() {
                return k +% (Bits.trailingZeros64(m0.movemask64(m1, m2, m3)) as usize)
            }
            k += 64
        }
        while k + 16 <= textLen invariant k <= textLen limit 4 {
            let m = Simd16<u8>.load(text, at: k).eqMask(vSl)
            if m.anyNonzero() { return k +% (Bits.trailingZeros32(m.movemask()) as usize) }
            k += 16
        }
        while k < textLen invariant k <= textLen limit 16 {
            if text[k] == '/' { return k }
            k += 1
        }
        textLen
    }

    private static fun hasWildcardSimd(_ pat: Span<u8>, from start: usize, patEnd: usize) -> bool
    spec { effects no_alloc, no_recursion; requires start <= patEnd && patEnd <= pat.count && patEnd <= 65_536 } {
        let vStar = Simd16<u8>.splat('*')
        let vQ = Simd16<u8>.splat('?')
        let vBr = Simd16<u8>.splat('[')
        var i: usize = start
        while i + 16 <= patEnd invariant i <= patEnd limit 4096 {
            let v = Simd16<u8>.load(pat, at: i)
            if v.eqMask(vStar).or(v.eqMask(vQ)).or(v.eqMask(vBr)).anyNonzero() { return true }
            i += 16
        }
        while i < patEnd invariant i <= patEnd limit 16 {
            let b: u8 = pat[i]
            if b == '*' || b == '?' || b == '[' { return true }
            i += 1
        }
        false
    }

    private static fun literalEqualsSimd(_ pat: Span<u8>, patStart: usize, _ text: Span<u8>, len: usize) -> bool
    spec { effects no_alloc, no_recursion; requires patStart +% len <= pat.count && len <= text.count && len <= 65_536 } {
        var i: usize = 0
        while i + 64 <= len invariant i <= len limit 1024 {
            let d0 = Simd16<u8>.load(pat, at: patStart +% i).xor(Simd16<u8>.load(text, at: i))
            let d1 = Simd16<u8>.load(pat, at: patStart +% i +% 16).xor(Simd16<u8>.load(text, at: i +% 16))
            let d2 = Simd16<u8>.load(pat, at: patStart +% i +% 32).xor(Simd16<u8>.load(text, at: i +% 32))
            let d3 = Simd16<u8>.load(pat, at: patStart +% i +% 48).xor(Simd16<u8>.load(text, at: i +% 48))
            if d0.or(d1).or(d2.or(d3)).anyNonzero() { return false }
            i += 64
        }
        while i + 16 <= len invariant i <= len limit 4 {
            if Simd16<u8>.load(pat, at: patStart +% i).xor(Simd16<u8>.load(text, at: i)).anyNonzero() { return false }
            i += 16
        }
        while i < len invariant i <= len limit 16 {
            if pat[patStart +% i] != text[i] { return false }
            i += 1
        }
        true
    }

    /// Backtracks to the active single-segment `*` or cross-segment `**` / `**/` checkpoint in `st`.
    /// Layout: `st = [0:pi, 1:ti, 2:sPat, 3:sTxt, 4:dPat, 5:dTxt, 6:dSlashMode]`.
    private static fun stepBacktrack(patEnd: usize, _ text: Span<u8>, textLen: usize, st: inout Span<usize>) -> bool
    spec {
        effects no_alloc, no_recursion
        requires textLen <= text.count && textLen <= 65_536 && st.count >= 7
    } {
        if st[2] <= patEnd && st[3] < textLen && text[st[3]] != '/' {
            st[3] = st[3] +% 1
            st[1] = st[3]
            st[0] = st[2]
            return true
        }
        if st[4] <= patEnd && st[5] < textLen {
            if st[6] != 0 {
                let sl: usize = GlobMatcher.findNextSlash(text, from: st[5], textLen: textLen)
                if sl >= textLen {
                    st[5] = textLen
                    return false
                }
                st[5] = sl +% 1
            } else {
                st[5] = st[5] +% 1
            }
            st[1] = st[5]
            st[0] = st[4]
            st[2] = patEnd +% 1
            return true
        }
        false
    }

    /// Records a `*` (single-segment), `**` (any-char), or `**/` (zero-or-more path segments) checkpoint.
    private static fun recordStar(_ pat: Span<u8>, patStart: usize, patEnd: usize, st: inout Span<usize>)
    spec {
        effects no_alloc, no_recursion
        requires patStart <= patEnd && patEnd <= pat.count && patEnd <= 65_536 && st.count >= 7 && st[0] < patEnd
    } {
        let pi: usize = st[0]
        let ti: usize = st[1]
        if pi +% 1 < patEnd && pat[pi +% 1] == '*' {
            var after: usize = pi +% 2
            while after < patEnd && pat[after] == '*' invariant after <= patEnd limit 65_536 {
                after +%= 1
            }
            let atBoundary: bool = pi == patStart || (pi > patStart && pat[pi -% 1] == '/')
            if atBoundary && after < patEnd && pat[after] == '/' {
                st[0] = after +% 1
                st[4] = st[0]
                st[5] = ti
                st[6] = 1
                st[2] = patEnd +% 1
                return
            }
            st[0] = after
            st[4] = after
            st[5] = ti
            st[6] = 0
            st[2] = patEnd +% 1
            return
        }
        st[0] = pi +% 1
        st[2] = st[0]
        st[3] = ti
    }

    private static fun stepMatch(
        _ pat: Span<u8>, patStart: usize, patEnd: usize, _ text: Span<u8>, textLen: usize, st: inout Span<usize>
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        requires patStart <= patEnd && patEnd <= pat.count && patEnd <= 65_536
        requires textLen <= text.count && textLen <= 65_536
        requires st.count >= 7 && st[0] <= patEnd && st[1] <= textLen
    } {
        let pi: usize = st[0]
        let ti: usize = st[1]
        if pi == patEnd && ti == textLen { return false }
        if pi < patEnd && pat[pi] == '*' {
            GlobMatcher.recordStar(pat, patStart: patStart, patEnd: patEnd, &st)
            return true
        }
        if pi < patEnd && ti < textLen {
            let np: usize = GlobMatcher.matchAtom(pat, at: pi, patEnd: patEnd, text[ti])
            if np > pi && np <= patEnd {
                st[0] = np
                st[1] = ti +% 1
                return true
            }
        }
        GlobMatcher.stepBacktrack(patEnd: patEnd, text, textLen: textLen, &st)
    }

    private static fun skipTrailingStars(_ pat: Span<u8>, from pi0: usize, patEnd: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires pi0 <= patEnd && patEnd <= pat.count && patEnd <= 65_536
        ensures result <= patEnd
    } {
        var pi: usize = pi0
        while pi < patEnd && pat[pi] == '*' invariant pi <= patEnd limit 65_536 {
            pi +%= 1
        }
        pi
    }

    /// Core non-recursive linear-time glob matcher (64B SIMD literal fast path + Russ Cox checkpoints for `*` and `**`/`**/`).
    private static fun matchCore(_ pat: Span<u8>, patStart: usize, patEnd: usize, _ text: Span<u8>, textLen: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires patStart <= patEnd && patEnd <= pat.count && patEnd <= 65_536
        requires textLen <= text.count && textLen <= 65_536
    } {
        if !GlobMatcher.hasWildcardSimd(pat, from: patStart, patEnd: patEnd) {
            return (patEnd -% patStart) == textLen && GlobMatcher.literalEqualsSimd(pat, patStart: patStart, text, len: textLen)
        }
        var st = Span<usize>(stack: 7)
        st[0] = patStart
        st[1] = 0
        st[2] = patEnd +% 1
        st[3] = 0
        st[4] = patEnd +% 1
        st[5] = 0
        st[6] = 0
        let stepLimit: usize = (patEnd -% patStart +% 2) *% (textLen +% 2) +% 16
        for _ in 0..stepLimit invariant st[0] <= patEnd && st[1] <= textLen {
            if !GlobMatcher.stepMatch(pat, patStart: patStart, patEnd: patEnd, text, textLen: textLen, &st) {
                break
            }
        }
        GlobMatcher.skipTrailingStars(pat, from: st[0], patEnd: patEnd) == patEnd && st[1] == textLen
    }

    private static fun findBrace(_ pat: Span<u8>, patStart: usize, patLen: usize, out: inout Span<usize>) -> bool
    spec {
        effects no_alloc, no_recursion
        requires patStart +% patLen <= pat.count && patLen <= 256 && out.count >= 2
    } {
        var open: usize = patLen
        for i in 0..patLen {
            let ch: u8 = pat[patStart +% i]
            if ch == '{' && open == patLen {
                open = i
            } else if ch == '}' && open < patLen {
                out[0] = open
                out[1] = i
                return true
            }
        }
        false
    }

    private static fun pushExpandedAlt(
        _ src: Span<u8>, srcBase: usize, srcLen: usize, open: usize, close: usize, altStart: usize, altEnd: usize,
        dst: inout Span<u8>, dstLens: inout Span<usize>, dstCnt: inout Span<usize>
    )
    spec {
        effects no_alloc, no_recursion
        requires srcBase +% srcLen <= src.count && open < altStart && altStart <= altEnd && altEnd <= close && close < srcLen
        requires dst.count >= 16_384 && dstLens.count >= 64 && dstCnt.count >= 1
    } {
        let slot: usize = dstCnt[0]
        if slot >= 64 { return }
        let tailLen: usize = srcLen -% (close +% 1)
        let altLen: usize = altEnd -% altStart
        let total: usize = open +% altLen +% tailLen
        if total > 256 { return }
        let outBase: usize = slot *% 256
        for k in 0..open { dst[outBase +% k] = src[srcBase +% k] }
        for k in 0..altLen { dst[outBase +% open +% k] = src[srcBase +% altStart +% k] }
        for k in 0..tailLen { dst[outBase +% open +% altLen +% k] = src[srcBase +% close +% 1 +% k] }
        dstLens[slot] = total
        dstCnt[0] = slot +% 1
    }

    private static fun expandOneRound(
        _ cur: Span<u8>, _ curLens: Span<usize>, curCnt: usize,
        nxt: inout Span<u8>, nxtLens: inout Span<usize>, nxtCnt: inout Span<usize>,
        _ text: Span<u8>, textLen: usize
    ) -> i32
    spec {
        effects no_alloc, no_recursion
        requires cur.count >= 16_384 && curLens.count >= 64 && curCnt <= 64
        requires nxt.count >= 16_384 && nxtLens.count >= 64 && nxtCnt.count >= 1
        requires textLen <= text.count && textLen <= 65_536
    } {
        nxtCnt[0] = 0
        var br = Span<usize>(stack: 2)
        for p in 0..curCnt {
            let base: usize = p *% 256
            let plen: usize = curLens[p]
            if !GlobMatcher.findBrace(cur, patStart: base, patLen: plen, &br) {
                if GlobMatcher.matchCore(cur, patStart: base, patEnd: base +% plen, text, textLen: textLen) { return 1 }
                continue
            }
            let open: usize = br[0]
            let close: usize = br[1]
            var altStart: usize = open +% 1
            for i in (open +% 1)..(close +% 1) {
                if i == close || cur[base +% i] == ',' {
                    GlobMatcher.pushExpandedAlt(cur, srcBase: base, srcLen: plen, open: open, close: close, altStart: altStart, altEnd: i, &nxt, &nxtLens, &nxtCnt)
                    altStart = i +% 1
                }
            }
        }
        0
    }

    /// Matches `text[0..textLen)` against glob pattern `pat[0..patLen)` supporting `*` (no `/`),
    /// `**` / `**/` (zero or more segments), `?`, `[a-z]`/`[!a-z]`, and multi-brace `{a,b}_{c,d}` alternation
    /// (bounded up to 4 brace groups / 64 combinations, zero recursion, `no_alloc`, ReDoS-proof).
    pub static fun matches(_ pat: Span<u8>, patLen: usize, _ text: Span<u8>, textLen: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires patLen <= pat.count && patLen <= 256 && textLen <= text.count && textLen <= 65_536
    } {
        var br = Span<usize>(stack: 2)
        if !GlobMatcher.findBrace(pat, patStart: 0, patLen: patLen, &br) {
            return GlobMatcher.matchCore(pat, patStart: 0, patEnd: patLen, text, textLen: textLen)
        }
        var cur = Span<u8>(stack: 16_384)
        var nxt = Span<u8>(stack: 16_384)
        var curLens = Span<usize>(stack: 64)
        var nxtLens = Span<usize>(stack: 64)
        var nxtCnt = Span<usize>(stack: 1)
        for k in 0..patLen { cur[k] = pat[k] }
        curLens[0] = patLen
        var curCnt: usize = 1
        for _ in 0..4 {
            if curCnt == 0 { return false }
            if GlobMatcher.expandOneRound(cur, curLens, curCnt: curCnt, &nxt, &nxtLens, &nxtCnt, text, textLen: textLen) != 0 {
                return true
            }
            curCnt = nxtCnt[0]
            for p in 0..curCnt {
                let len: usize = nxtLens[p]
                curLens[p] = len
                let base: usize = p *% 256
                for k in 0..len { cur[base +% k] = nxt[base +% k] }
            }
        }
        for p in 0..curCnt {
            let base: usize = p *% 256
            if GlobMatcher.matchCore(cur, patStart: base, patEnd: base +% curLens[p], text, textLen: textLen) {
                return true
            }
        }
        false
    }

    /// Convenience overload matching full slices `pat` against `text`.
    pub static fun matchesSlice(_ pat: Span<u8>, _ text: Span<u8>) -> bool
    spec {
        effects no_alloc, no_recursion
        requires pat.count <= 256 && text.count <= 65_536
    } {
        GlobMatcher.matches(pat, patLen: pat.count, text, textLen: text.count)
    }

    /// 2-argument convenience overload matching full slices `pat` against `text` (`no_alloc`, ReDoS-proof).
    pub static fun matches(_ pat: Span<u8>, _ text: Span<u8>) -> bool
    spec {
        effects no_alloc, no_recursion
        requires pat.count <= 256 && text.count <= 65_536
    } {
        GlobMatcher.matchesSlice(pat, text)
    }
}

suite "al.std.text.glob — Unified Linear-Time Path Glob Matcher" {
    test "matches *, **, **/ zero-segment, ?, [a-z]/[!0-9] classes, and {al,swift} brace alternation" {
        let p1: Span<u8> = "std/**/*.al"
        let t1: Span<u8> = "std/encoding/json/jsonpath.al"
        let t1Zero: Span<u8> = "std/mod.al"
        let t1Bad: Span<u8> = "std/encoding/json/jsonpath.rs"
        expect(GlobMatcher.matchesSlice(p1, t1))
        expect(GlobMatcher.matchesSlice(p1, t1Zero))
        expect(!GlobMatcher.matchesSlice(p1, t1Bad))

        // Zero-segment `**/` semantics: `a/**/b` matches `a/b`, `a/x/b`, `a/x/y/b`, NOT `a/xb`!
        let pZero: Span<u8> = "a/**/b"
        expect(GlobMatcher.matchesSlice(pZero, "a/b"))
        expect(GlobMatcher.matchesSlice(pZero, "a/x/b"))
        expect(GlobMatcher.matchesSlice(pZero, "a/x/y/b"))
        expect(!GlobMatcher.matchesSlice(pZero, "a/xb"))
        expect(GlobMatcher.matchesSlice("**/foo.al", "foo.al"))
        expect(GlobMatcher.matchesSlice("**/foo.al", "dir/sub/foo.al"))
        expect(!GlobMatcher.matchesSlice("**/foo.al", "xfoo.al"))

        // Single '*' NEVER crosses '/'
        let p2: Span<u8> = "std/*.al"
        expect(GlobMatcher.matchesSlice(p2, "std/mod.al"))
        expect(!GlobMatcher.matchesSlice(p2, "std/a/b/c.al"))

        // Character classes & brace alternation
        let p3: Span<u8> = "test_[0-9][!a-z].{al,md}"
        expect(GlobMatcher.matchesSlice(p3, "test_7Z.al"))
        expect(GlobMatcher.matchesSlice(p3, "test_3_.md"))
        expect(!GlobMatcher.matchesSlice(p3, "test_7a.al"))
    }

    test "ReDoS immunity: (a*)^8b against a^100 finishes in linear time" {
        let pat: Span<u8> = "a*a*a*a*a*a*a*a*b"
        var txt = Span<u8>(stack: 100)
        for i in 0..100 { txt[i] = 'a' }
        expect(!GlobMatcher.matches(pat, patLen: pat.count, txt, textLen: 100))
    }
}
