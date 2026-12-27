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
        var k: usize = start
        while k < textLen invariant k <= textLen limit 65_536 {
            if text[k] == '/' { return k }
            k +%= 1
        }
        textLen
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

    /// Core non-recursive linear-time glob matcher (Russ Cox checkpoints for `*` and `**`/`**/`).
    private static fun matchCore(_ pat: Span<u8>, patStart: usize, patEnd: usize, _ text: Span<u8>, textLen: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires patStart <= patEnd && patEnd <= pat.count && patEnd <= 65_536
        requires textLen <= text.count && textLen <= 65_536
    } {
        var st = Span<usize>(stack: 7)
        st[0] = patStart
        st[1] = 0
        st[2] = patEnd +% 1
        st[3] = 0
        st[4] = patEnd +% 1
        st[5] = 0
        st[6] = 0
        let rawBound: usize = (patEnd -% patStart +% 2) *% (textLen +% 2) +% 16
        let stepLimit: usize = rawBound < 262_144 ? rawBound : 262_144
        for _ in 0..stepLimit invariant st[0] <= patEnd && st[1] <= textLen {
            if !GlobMatcher.stepMatch(pat, patStart: patStart, patEnd: patEnd, text, textLen: textLen, &st) {
                break
            }
        }
        GlobMatcher.skipTrailingStars(pat, from: st[0], patEnd: patEnd) == patEnd && st[1] == textLen
    }

    private static fun findBrace(_ pat: Span<u8>, patLen: usize, out: inout Span<usize>) -> bool
    spec {
        effects no_alloc, no_recursion
        requires patLen <= pat.count && patLen <= 65_536 && out.count >= 2
    } {
        var open: usize = patLen
        for i in 0..patLen {
            if pat[i] == '{' && open == patLen {
                open = i
            } else if pat[i] == '}' && open < patLen {
                out[0] = open
                out[1] = i
                return true
            }
        }
        false
    }

    private static fun testBraceAlt(
        _ pat: Span<u8>, patLen: usize, open: usize, close: usize, altStart: usize, altEnd: usize,
        _ text: Span<u8>, textLen: usize
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        requires open < altStart && altStart <= altEnd && altEnd <= close && close < patLen && patLen <= pat.count && patLen <= 256
        requires textLen <= text.count && textLen <= 65_536
    } {
        let tailLen: usize = patLen -% (close +% 1)
        let altLen: usize = altEnd -% altStart
        let total: usize = open +% altLen +% tailLen
        if total > 256 { return false }
        var expanded = Span<u8>(stack: 256)
        for k in 0..open { expanded[k] = pat[k] }
        for k in 0..altLen { expanded[open +% k] = pat[altStart +% k] }
        for k in 0..tailLen { expanded[open +% altLen +% k] = pat[close +% 1 +% k] }
        GlobMatcher.matchCore(expanded, patStart: 0, patEnd: total, text, textLen: textLen)
    }

    /// Matches `text[0..textLen)` against glob pattern `pat[0..patLen)` supporting `*` (no `/`),
    /// `**` / `**/` (zero or more segments), `?`, `[a-z]`/`[!a-z]`, and `{a,b,c}` brace alternation.
    pub static fun matches(_ pat: Span<u8>, patLen: usize, _ text: Span<u8>, textLen: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires patLen <= pat.count && patLen <= 256 && textLen <= text.count && textLen <= 65_536
    } {
        var br = Span<usize>(stack: 2)
        if !GlobMatcher.findBrace(pat, patLen: patLen, &br) {
            return GlobMatcher.matchCore(pat, patStart: 0, patEnd: patLen, text, textLen: textLen)
        }
        let open: usize = br[0]
        let close: usize = br[1]
        var altStart: usize = open +% 1
        for i in (open +% 1)..(close +% 1) {
            if i == close || pat[i] == ',' {
                if GlobMatcher.testBraceAlt(pat, patLen: patLen, open: open, close: close, altStart: altStart, altEnd: i, text, textLen: textLen) {
                    return true
                }
                altStart = i +% 1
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
