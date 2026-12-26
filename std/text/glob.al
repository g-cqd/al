/// `al.std.text.glob` — Zero-allocation non-recursive path glob matcher supporting `*`, `**`,
/// `?`, `[a-z]` / `[!a-z]` character classes, and `{ext1,ext2}` brace alternation (`proven`,
/// `no_alloc`, `no_recursion`), completing `AemiConfigLines.EditorConfigGlob` and `swift-search`
/// path-filtering parity.
///
/// ```al
/// let pat: Span<u8> = "src/**/*.{al,swift}"
/// let path: Span<u8> = "src/ml/sdot.al"
/// expect(GlobMatcher.matches(pat, patLen: pat.count, path, textLen: path.count))
/// ```
proven mod al.std.text.glob

/// Zero-allocation path glob matcher (`proven`, `no_alloc`, `no_recursion`).
pub struct GlobMatcher: Sendable {
    /// Returns `true` when `pat[i..]` starts a character range `a-z` before `]`.
    private static fun isCharRange(_ pat: Span<u8>, at i: usize, patEnd: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires i <= patEnd && patEnd <= pat.count
    } {
        i +% 2 < patEnd && pat[i +% 1] == '-' && pat[i +% 2] != ']'
    }

    /// Matches a `[...]` character class starting at `pat[p]` (`p` points to `[`).
    /// Returns the index after `]` on match, `0` on mismatch or unclosed bracket.
    private static fun matchBracket(_ pat: Span<u8>, from p: usize, patEnd: usize, _ ch: u8) -> usize
    spec {
        effects no_alloc, no_recursion
        requires p < patEnd && patEnd <= pat.count && patEnd <= 65_536
        ensures result <= patEnd
    } {
        var i: usize = p +% 1
        if i >= patEnd {
            return 0
        }
        let negate: bool = pat[i] == '!' || pat[i] == '^'
        if negate {
            i +%= 1
        }
        var matched: bool = false
        for _ in 0..(patEnd -% p +% 1) invariant i <= patEnd {
            if i >= patEnd {
                return 0
            }
            if pat[i] == ']' {
                return (matched != negate) ? (i +% 1) : 0
            }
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

    /// Tries to match one single-character atom at `pat[pi]` (`?`, `[...]`, or literal) against `ch`.
    /// Returns the next pattern index (`> pi`) on match, or `0` on mismatch.
    private static fun matchAtom(_ pat: Span<u8>, at pi: usize, patEnd: usize, _ ch: u8) -> usize
    spec {
        effects no_alloc, no_recursion
        requires pi < patEnd && patEnd <= pat.count && patEnd <= 65_536
        ensures result <= patEnd
    } {
        let pc: u8 = pat[pi]
        if pc == '?' && ch != '/' {
            return pi +% 1
        }
        if pc == '[' && ch != '/' {
            return GlobMatcher.matchBracket(pat, from: pi, patEnd: patEnd, ch)
        }
        pc == ch ? (pi +% 1) : 0
    }

    /// Attempts to backtrack to the active `*` or `**` checkpoint inside `st`.
    private static fun stepBacktrack(patEnd: usize, _ text: Span<u8>, textLen: usize, st: inout Span<usize>) -> bool
    spec {
        effects no_alloc, no_recursion
        requires textLen <= text.count && textLen <= 65_536 && st.count >= 6
    } {
        if st[2] <= patEnd && st[3] < textLen && text[st[3]] != '/' {
            st[3] = st[3] +% 1
            st[1] = st[3]
            st[0] = st[2]
            return true
        }
        if st[4] <= patEnd && st[5] < textLen {
            st[5] = st[5] +% 1
            st[1] = st[5]
            st[0] = st[4]
            st[2] = patEnd +% 1
            return true
        }
        false
    }

    /// Records a `*` or `**` wildcard checkpoint in `st` and advances `st[0]` past the wildcard.
    private static fun recordStar(_ pat: Span<u8>, patEnd: usize, st: inout Span<usize>)
    spec {
        effects no_alloc, no_recursion
        requires patEnd <= pat.count && st.count >= 6 && st[0] < patEnd
    } {
        let pi: usize = st[0]
        let ti: usize = st[1]
        if pi +% 1 < patEnd && pat[pi +% 1] == '*' {
            st[0] = pi +% 2
            st[4] = st[0]
            st[5] = ti
            st[2] = patEnd +% 1
            return
        }
        st[0] = pi +% 1
        st[2] = st[0]
        st[3] = ti
    }

    /// Performs one forward or backtrack step of `matchCore` using `st` (`[0]=pi,[1]=ti,[2]=sPat,[3]=sTxt,[4]=dPat,[5]=dTxt`).
    private static fun stepMatch(
        _ pat: Span<u8>,
        patEnd: usize,
        _ text: Span<u8>,
        textLen: usize,
        st: inout Span<usize>
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        requires patEnd <= pat.count && patEnd <= 65_536 && textLen <= text.count && textLen <= 65_536
        requires st.count >= 6 && st[0] <= patEnd && st[1] <= textLen
    } {
        let pi: usize = st[0]
        let ti: usize = st[1]
        if pi == patEnd && ti == textLen {
            return false
        }
        if pi < patEnd && pat[pi] == '*' {
            GlobMatcher.recordStar(pat, patEnd: patEnd, &st)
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

    /// Core non-recursive glob matcher with separate `*` (single-segment) and `**` (cross-segment)
    /// backtrack checkpoints so `std/**/*.al` and `a/**/b/*.al` never clobber outer `**` backtracking.
    private static fun matchCore(_ pat: Span<u8>, patStart: usize, patEnd: usize, _ text: Span<u8>, textLen: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires patStart <= patEnd && patEnd <= pat.count && patEnd <= 65_536
        requires textLen <= text.count && textLen <= 65_536
    } {
        var st = Span<usize>(stack: 6)
        st[0] = patStart
        st[1] = 0
        st[2] = patEnd +% 1
        st[3] = 0
        st[4] = patEnd +% 1
        st[5] = 0
        let limit: usize = (patEnd -% patStart +% textLen +% 4) *% 4
        for _ in 0..limit invariant st[0] <= patEnd && st[1] <= textLen {
            if !GlobMatcher.stepMatch(pat, patEnd: patEnd, text, textLen: textLen, &st) {
                break
            }
        }
        var pi: usize = st[0]
        while pi < patEnd && pat[pi] == '*' invariant pi <= patEnd limit (patEnd -% pi) +% 1 {
            pi +%= 1
        }
        pi == patEnd && st[1] == textLen
    }

    /// Finds the first `{` and matching `}` in `pat[0..patLen)` (`out[0] = open`, `out[1] = close`).
    /// Returns `true` iff a non-empty top-level brace group exists.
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

    /// Expands one `{alt}` branch into `expanded` and tests `matchCore` against `text[0..textLen)`.
    private static fun testBraceAlt(
        _ pat: Span<u8>,
        patLen: usize,
        open: usize,
        close: usize,
        altStart: usize,
        altEnd: usize,
        _ text: Span<u8>,
        textLen: usize
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        requires open < altStart && altStart <= altEnd && altEnd <= close && close < patLen && patLen <= pat.count && patLen <= 256
        requires textLen <= text.count && textLen <= 65_536
    } {
        let tailLen: usize = patLen -% (close +% 1)
        let altLen: usize = altEnd -% altStart
        let total: usize = open +% altLen +% tailLen
        if total > 256 {
            return false
        }
        var expanded = Span<u8>(stack: 256)
        for k in 0..open {
            expanded[k] = pat[k]
        }
        for k in 0..altLen {
            expanded[open +% k] = pat[altStart +% k]
        }
        for k in 0..tailLen {
            expanded[open +% altLen +% k] = pat[close +% 1 +% k]
        }
        GlobMatcher.matchCore(expanded, patStart: 0, patEnd: total, text, textLen: textLen)
    }

    /// Matches `text[0..textLen)` against glob pattern `pat[0..patLen)` supporting `*`, `**`, `?`,
    /// `[a-z]`/`[!a-z]`, and single-level `{a,b,c}` brace expansion (scratch buffer `<= 256` bytes).
    pub static fun matches(_ pat: Span<u8>, patLen: usize, _ text: Span<u8>, textLen: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires patLen <= pat.count && patLen <= 256 && textLen <= text.count && textLen <= 65_536
    } {
        var br = Span<usize>(stack: 2)
        br[0] = 0
        br[1] = 0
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
}

suite "al.std.text.glob — EditorConfig & Path Glob Matcher" {
    test "matches *, **, ?, [a-z]/[!0-9] classes, and {al,swift} brace alternation" {
        let p1: Span<u8> = "std/**/*.al"
        let t1: Span<u8> = "std/encoding/json/jsonpath.al"
        let t1Bad: Span<u8> = "std/encoding/json/jsonpath.rs"
        expect(GlobMatcher.matches(p1, patLen: p1.count, t1, textLen: t1.count))
        expect(!GlobMatcher.matches(p1, patLen: p1.count, t1Bad, textLen: t1Bad.count))

        // Single '*' does not cross '/'
        let p2: Span<u8> = "std/*.al"
        let t2Ok: Span<u8> = "std/mod.al"
        expect(GlobMatcher.matches(p2, patLen: p2.count, t2Ok, textLen: t2Ok.count))
        expect(!GlobMatcher.matches(p2, patLen: p2.count, t1, textLen: t1.count))

        // Character classes & brace alternation
        let p3: Span<u8> = "test_[0-9][!a-z].{al,md}"
        let t3Ok: Span<u8> = "test_7Z.al"
        let t3Ok2: Span<u8> = "test_3_.md"
        let t3Bad: Span<u8> = "test_7a.al"
        expect(GlobMatcher.matches(p3, patLen: p3.count, t3Ok, textLen: t3Ok.count))
        expect(GlobMatcher.matches(p3, patLen: p3.count, t3Ok2, textLen: t3Ok2.count))
        expect(!GlobMatcher.matches(p3, patLen: p3.count, t3Bad, textLen: t3Bad.count))
    }
}
