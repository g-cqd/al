/// Formally verified byte, line, spacing, and import-sorting helpers for the pure-`al` formatter (`proven`).
// style:disable:file lint file_length -- pure-al formatting primitives; split tracked
proven mod al.bootstrap.lint.format_helpers

/// Pure-`al` low-level formatting primitives (zero allocation, zero recursion, FormalSAT-proven bounds).
pub struct FormatHelpers {
    /// Returns `true` for ASCII horizontal whitespace (`' '` or `'\t'`).
    pub static fun isHorizSpace(_ b: u8) -> bool
    spec {
        effects no_alloc, no_recursion
        ensures result == (b == 32 || b == 9)
    } { b == 32 || b == 9 }

    /// Returns `true` for ASCII identifier/number characters (`A-Z`, `a-z`, `0-9`, `_`).
    pub static fun isWordByte(_ b: u8) -> bool
    spec { effects no_alloc, no_recursion } {
        (b >= 65 && b <= 90) || (b >= 97 && b <= 122) || (b >= 48 && b <= 57) || b == 95
    }

    /// Writes one byte into `out[pos]` if in bounds, returning `pos + 1` (never traps on small buffers).
    pub static fun emitByte(out: inout Span<u8>, at pos: usize, _ b: u8) -> usize
    spec {
        effects no_alloc, no_recursion
        requires pos <= 1_000_000_000
        ensures result == pos + 1
    } {
        if pos < out.count {
            out[pos] = b
        }
        pos + 1
    }

    /// Writes `count` ASCII space bytes into `out` starting at `pos`.
    pub static fun emitSpaces(out: inout Span<u8>, at pos: usize, count: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires pos <= 1_000_000_000 && count <= 256
        ensures result == pos + count
    } {
        var p: usize = pos
        for _i in 0..count {
            if p < out.count {
                out[p] = 32
            }
            p = p +% 1
        }
        pos + count
    }

    /// Copies `src[lo..hi)` verbatim into `out` starting at `pos`.
    pub static fun emitRange(_ src: Span<u8>, from lo: usize, to hi: usize, out: inout Span<u8>, at pos: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 1_000_000_000 && lo <= hi && hi <= src.count && pos <= 1_000_000_000
        ensures result == pos + (hi - lo)
    } {
        var p: usize = pos
        for i in lo..hi {
            if p < out.count {
                out[p] = src[i]
            }
            p = p +% 1
        }
        pos + (hi - lo)
    }

    /// Advances `lo` past leading ASCII spaces and tabs within `[lo, hi)`.
    pub static fun trimStart(_ src: Span<u8>, from lo: usize, to hi: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 1_000_000_000 && lo <= hi && hi <= src.count
        ensures result >= lo && result <= hi
    } {
        var i: usize = lo
        for i < hi && FormatHelpers.isHorizSpace(src[i]) invariant i >= lo && i <= hi limit hi - i {
            i += 1
        }
        i
    }

    /// Retreats `hi` past trailing spaces, tabs, and `\r` within `[lo, hi)`.
    pub static fun trimEnd(_ src: Span<u8>, from lo: usize, to hi: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 1_000_000_000 && lo <= hi && hi <= src.count
        ensures result >= lo && result <= hi
    } {
        var e: usize = hi
        for e > lo && (src[e - 1] == 32 || src[e - 1] == 9 || src[e - 1] == 13)
        invariant e >= lo && e <= hi limit e - lo
        { e -= 1 }
        e
    }

    /// Returns `true` when trimmed slice `src[lo..hi)` begins with `use ` (an import statement).
    pub static fun startsWithUse(_ src: Span<u8>, from lo: usize, to hi: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 1_000_000_000 && lo <= hi && hi <= src.count
    } {
        hi - lo >= 5 && src[lo] == 117 && src[lo + 1] == 115 && src[lo + 2] == 101 && src[lo + 3] == 32
    }

    /// Compares `src[aLo..aHi)` and `src[bLo..bHi)` lexicographically (`-1`, `0`, or `1`).
    pub static fun compareRanges(_ src: Span<u8>, _ aLo: usize, _ aHi: usize, _ bLo: usize, _ bHi: usize) -> i32
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 1_000_000_000 && aLo <= aHi && aHi <= src.count && bLo <= bHi && bHi <= src.count
    } {
        let lenA: usize = aHi - aLo
        let lenB: usize = bHi - bLo
        let lim: usize = lenA < lenB ? lenA : lenB
        for i in 0..lim {
            if src[aLo + i] < src[bLo + i] {
                return -1
            }
            if src[aLo + i] > src[bLo + i] {
                return 1
            }
        }
        if lenA < lenB {
            return -1
        }
        lenA > lenB ? 1 : 0
    }

    /// Scans past a `"..."` or `'...'` literal starting at `lo` (where `src[lo] == quote`),
    /// returning the offset just past the closing quote (or `hi` if unterminated).
    pub static fun scanQuotedLiteral(_ src: Span<u8>, from lo: usize, to hi: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 1_000_000_000 && lo < hi && hi <= src.count
        ensures result > lo && result <= hi
    } {
        let q: u8 = src[lo]
        var i: usize = lo + 1
        var esc: bool = false
        for i < hi invariant i >= lo + 1 && i <= hi limit hi - i {
            let c: u8 = src[i]
            if esc {
                esc = false
            }
            else if c == 92 {
                esc = true
            }
            else if c == q {
                return i + 1
            }
            i += 1
        }
        hi
    }

    /// Scans past an inline `"""..."""` triple-quoted literal starting at `lo`, returning the offset
    /// just past the closing `"""` (or `hi` if it continues onto subsequent lines).
    pub static fun scanTripleQuoteInline(_ src: Span<u8>, from lo: usize, to hi: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && hi <= src.count && lo <= hi && hi - lo >= 3
        ensures result > lo && result <= hi
    } {
        var i: usize = lo + 3
        for i + 2 < hi invariant i >= lo + 3 && i <= hi limit hi - i {
            if src[i] == 34 && src[i + 1] == 34 && src[i + 2] == 34 {
                return i + 3
            }
            i += 1
        }
        hi
    }

    /// Scans past a (possibly nested) `/* ... */` block comment starting at `lo`, returning the offset
    /// just past the matching `*/` (or `hi` if it continues onto subsequent lines).
    pub static fun scanBlockCommentInline(_ src: Span<u8>, from lo: usize, to hi: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && hi <= src.count && lo <= hi && hi - lo >= 2
        ensures result > lo && result <= hi
    } {
        var depth: usize = 1
        var i: usize = lo + 2
        for i + 1 < hi invariant i >= lo + 2 && i <= hi limit hi - i {
            let c0: u8 = src[i]
            let c1: u8 = src[i + 1]
            if c0 == 47 && c1 == 42 {
                if depth < 64 {
                    depth += 1
                }
                i += 2
            } else if c0 == 42 && c1 == 47 {
                if depth <= 1 {
                    return i + 2
                }
                depth -= 1
                i += 2
            } else {
                i += 1
            }
        }
        hi
    }

    /// If `src[i..hi)` starts a non-code span (`"""..."""`, `"..."`, `'...'`, or `/* ... */`),
    /// returns the offset just past that span (`> i`); otherwise returns `i`.
    pub static fun scanNonCodeAt(_ src: Span<u8>, at i: usize, to hi: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && i < hi && hi <= src.count
        ensures result >= i && result <= hi
    } {
        let c: u8 = src[i]
        if c == 34 {
            if hi - i >= 3 && src[i + 1] == 34 && src[i + 2] == 34 {
                return FormatHelpers.scanTripleQuoteInline(src, from: i, to: hi)
            }
            return FormatHelpers.scanQuotedLiteral(src, from: i, to: hi)
        }
        if c == 39 {
            return FormatHelpers.scanQuotedLiteral(src, from: i, to: hi)
        }
        if c == 47 && hi - i >= 2 && src[i + 1] == 42 {
            return FormatHelpers.scanBlockCommentInline(src, from: i, to: hi)
        }
        i
    }

    private static fun isTripleAt(_ src: Span<u8>, at i: usize, to hi: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && i <= hi && hi <= src.count
    } {
        hi - i >= 3 && src[i] == 34 && src[i + 1] == 34 && src[i + 2] == 34
    }

    private static fun isTwoBytesAt(_ src: Span<u8>, at i: usize, to hi: usize, _ b0: u8, _ b1: u8) -> bool
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && i <= hi && hi <= src.count
    } {
        hi - i >= 2 && src[i] == b0 && src[i + 1] == b1
    }

    private static fun stepMultilineInBlock(
        _ src: Span<u8>,
        at i: usize,
        to hi: usize,
        st: inout Span<usize>,
        bcSlot: usize
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && i < hi && hi <= src.count && bcSlot < st.count
        ensures result > i && result <= hi
    } {
        if FormatHelpers.isTwoBytesAt(src, at: i, to: hi, 47, 42) {
            if st[bcSlot] < 64 {
                st[bcSlot] = st[bcSlot] + 1
            }
            return i + 2
        }
        if FormatHelpers.isTwoBytesAt(src, at: i, to: hi, 42, 47) {
            if st[bcSlot] > 0 {
                st[bcSlot] = st[bcSlot] - 1
            }
            return i + 2
        }
        i + 1
    }

    private static fun stepMultilineNormal(
        _ src: Span<u8>,
        at i: usize,
        to hi: usize,
        st: inout Span<usize>,
        tqSlot: usize,
        bcSlot: usize
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && i < hi && hi <= src.count && tqSlot < st.count && bcSlot < st.count
        ensures result > i && result <= hi
    } {
        if FormatHelpers.isTwoBytesAt(src, at: i, to: hi, 47, 47) {
            return hi
        }
        if FormatHelpers.isTripleAt(src, at: i, to: hi) {
            st[tqSlot] = 1
            return i + 3
        }
        if FormatHelpers.isTwoBytesAt(src, at: i, to: hi, 47, 42) {
            st[bcSlot] = 1
            return i + 2
        }
        let c: u8 = src[i]
        if c == 34 || c == 39 {
            return FormatHelpers.scanQuotedLiteral(src, from: i, to: hi)
        }
        i + 1
    }

    /// Updates multiline `inTripleQuote` (`st[tqSlot]`) and nested `blockCommentDepth` (`st[bcSlot]`)
    /// across `src[lo..hi)` in a single pass, stopping at `//` line comments when in normal code.
    pub static fun scanMultilineState(
        _ src: Span<u8>,
        from lo: usize,
        to hi: usize,
        st: inout Span<usize>,
        tqSlot: usize,
        bcSlot: usize
    )
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && lo <= hi && hi <= src.count
        requires tqSlot < st.count && bcSlot < st.count
    } {
        var i: usize = lo
        for i < hi invariant i >= lo && i <= hi limit hi - i {
            if st[tqSlot] != 0 {
                if FormatHelpers.isTripleAt(src, at: i, to: hi) {
                    st[tqSlot] = 0
                    i += 3
                } else {
                    i += 1
                }
            } else if st[bcSlot] != 0 {
                i = FormatHelpers.stepMultilineInBlock(src, at: i, to: hi, inout st, bcSlot: bcSlot)
            } else {
                i = FormatHelpers.stepMultilineNormal(src, at: i, to: hi, inout st, tqSlot: tqSlot, bcSlot: bcSlot)
            }
        }
    }

    /// Returns `true` when code slice `src[lo..hi)` contains any `;` outside strings, chars, `"""`, and `/* */`.
    pub static fun lineHasSemicolon(_ src: Span<u8>, from lo: usize, to hi: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && lo <= hi && hi <= src.count
    } {
        var i: usize = lo
        for i < hi invariant i >= lo && i <= hi limit hi - i {
            let nxt: usize = FormatHelpers.scanNonCodeAt(src, at: i, to: hi)
            if nxt > i {
                i = nxt
            }
            else if src[i] == 59 {
                return true
            }
            else {
                i += 1
            }
        }
        false
    }

    /// Finds the start offset of a `//` line comment inside `src[lo..hi)`, ignoring strings, chars, `"""`, and `/* */`.
    pub static fun findLineComment(_ src: Span<u8>, from lo: usize, to hi: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && lo <= hi && hi <= src.count
        ensures result >= lo && result <= hi
    } {
        var i: usize = lo
        for i < hi invariant i >= lo && i <= hi limit hi - i {
            let nxt: usize = FormatHelpers.scanNonCodeAt(src, at: i, to: hi)
            if nxt > i {
                i = nxt
            }
            else if src[i] == 47 && i + 1 < hi && src[i + 1] == 47 {
                return i
            }
            else {
                i += 1
            }
        }
        hi
    }

    /// Counts leading closing delimiters (`}`, `)`, `]`) at the beginning of a trimmed line.
    pub static fun countLeadingCloses(_ src: Span<u8>, from lo: usize, to hi: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 1_000_000_000 && lo <= hi && hi <= src.count
        ensures result <= hi - lo
    } {
        var i: usize = lo
        for i < hi && (src[i] == 125 || src[i] == 41 || src[i] == 93) invariant i >= lo && i <= hi limit hi - i {
            i += 1
        }
        i - lo
    }

    /// Returns `true` when a trimmed line starts with a continuation operator (`&&`, `||`, or single `.`).
    pub static fun isContinuationStart(_ src: Span<u8>, from lo: usize, to hi: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 1_000_000_000 && lo <= hi && hi <= src.count
    } {
        if hi - lo < 2 {
            return false
        }
        let c0: u8 = src[lo]
        let c1: u8 = src[lo + 1]
        if (c0 == 38 && c1 == 38) || (c0 == 124 && c1 == 124) {
            return true
        }
        c0 == 46 && c1 != 46 && FormatHelpers.isWordByte(c1)
    }

    /// Returns `true` when `src[i..hi)` begins with `-> void` followed by space, `{`, or end-of-code.
    pub static fun isRedundantVoidAt(_ src: Span<u8>, at i: usize, to hi: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 1_000_000_000 && i <= hi && hi <= src.count
    } {
        if hi - i < 7 || src[i] != 45 || src[i + 1] != 62 {
            return false
        }
        let s: usize = FormatHelpers.trimStart(src, from: i + 2, to: hi)
        if hi - s < 4 {
            return false
        }
        if src[s] != 118 || src[s + 1] != 111 || src[s + 2] != 105 || src[s + 3] != 100 {
            return false
        }
        s + 4 == hi || !FormatHelpers.isWordByte(src[s + 4])
    }

    /// Returns the offset right past `-> void` when `isRedundantVoidAt` holds, or `i + 1` otherwise.
    pub static fun skipRedundantVoid(_ src: Span<u8>, at i: usize, to hi: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 1_000_000_000 && i < hi && hi <= src.count
        ensures result > i && result <= hi
    } {
        if !FormatHelpers.isRedundantVoidAt(src, at: i, to: hi) {
            return i + 1
        }
        let s: usize = FormatHelpers.trimStart(src, from: i + 2, to: hi)
        s + 4 <= hi ? s + 4 : hi
    }

    private static fun isWord4At(_ src: Span<u8>, at i: usize, to hi: usize, _ b0: u8, _ b1: u8, _ b2: u8, _ b3: u8) -> bool
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && i <= hi && hi <= src.count
    } {
        if hi - i < 4 || src[i] != b0 || src[i + 1] != b1 || src[i + 2] != b2 || src[i + 3] != b3 {
            return false
        }
        i + 4 == hi || !FormatHelpers.isWordByte(src[i + 4])
    }

    private static fun isWord5Where(_ src: Span<u8>, at i: usize, to hi: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && i <= hi && hi <= src.count
    } {
        if hi - i < 5 || src[i] != 119 || src[i + 1] != 104 || src[i + 2] != 101 || src[i + 3] != 114 || src[i + 4] != 101 {
            return false
        }
        i + 5 == hi || !FormatHelpers.isWordByte(src[i + 5])
    }

    private static fun isVoidReturnFollower(_ src: Span<u8>, at after: usize, to hi: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && after <= hi && hi <= src.count
    } {
        if after >= hi || src[after] == 123 {
            return true
        }
        FormatHelpers.isWord4At(src, at: after, to: hi, 115, 112, 101, 99) || FormatHelpers.isWord5Where(src, at: after, to: hi)
    }

    private static fun isScopeResetByte(_ c: u8) -> bool
    spec { effects no_alloc, no_recursion } { c == 123 || c == 125 || c == 59 }

    private static fun stepVoidPrefixTopLevel(_ src: Span<u8>, lo: usize, at k: usize, to limitIdx: usize, st: inout Span<usize>) -> usize
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && lo <= k && k < limitIdx && limitIdx <= src.count && st.count >= 3
        ensures result > k && result <= limitIdx
    } {
        let c: u8 = src[k]
        if c == 60 && k > lo && FormatHelpers.isWordByte(src[k - 1]) {
            if st[1] < 16 {
                st[1] = st[1] + 1
            }
        } else if c == 62 && st[1] > 0 {
            st[1] = st[1] - 1
        } else if FormatHelpers.isScopeResetByte(c) {
            st[1] = 0
            st[2] = 0
        } else if (c == 58 && st[1] == 0) || c == 61 {
            st[1] = 0
            st[2] = 1
        } else if FormatHelpers.isTwoBytesAt(src, at: k, to: limitIdx, 45, 62) {
            st[2] = 1
            return k + 2
        }
        k + 1
    }

    private static fun stepVoidPrefixScan(_ src: Span<u8>, lo: usize, at k: usize, to limitIdx: usize, st: inout Span<usize>) -> usize
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && lo <= k && k < limitIdx && limitIdx <= src.count && st.count >= 3
        ensures result > k && result <= limitIdx
    } {
        let nxt: usize = FormatHelpers.scanNonCodeAt(src, at: k, to: limitIdx)
        if nxt > k {
            return nxt
        }
        let c: u8 = src[k]
        if c == 40 || c == 91 {
            if st[0] < 64 {
                st[0] = st[0] + 1
            }
            st[1] = 0
            return k + 1
        }
        if c == 41 || c == 93 {
            if st[0] > 0 {
                st[0] = st[0] - 1
            }
            return k + 1
        }
        st[0] != 0 ? k + 1 : FormatHelpers.stepVoidPrefixTopLevel(src, lo: lo, at: k, to: limitIdx, inout st)
    }

    /// Returns `true` iff `src[i..hi)` is a function's own redundant `-> void` return clause —
    /// NEVER matching function-type expressions like `_ cb: () -> void`, `let f: () -> void`,
    /// `typealias F = () -> void`, `fun make() -> () -> void`, or `{ () -> void in ... }`.
    pub static fun isReturnVoidAt(_ src: Span<u8>, from lo: usize, at i: usize, to hi: usize, startParenDepth: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && lo <= i && i < hi && hi <= src.count
    } {
        if !FormatHelpers.isRedundantVoidAt(src, at: i, to: hi) {
            return false
        }
        let endVoid: usize = FormatHelpers.skipRedundantVoid(src, at: i, to: hi)
        let after: usize = FormatHelpers.trimStart(src, from: endVoid, to: hi)
        if !FormatHelpers.isVoidReturnFollower(src, at: after, to: hi) {
            return false
        }
        if startParenDepth == 0 && lo < i && src[lo] == 40 {
            return false
        }
        var st: Span<usize> = [startParenDepth <= 64 ? startParenDepth : 64, 0, 0]
        var k: usize = lo
        for k < i invariant k >= lo && k <= i limit i - k {
            k = FormatHelpers.stepVoidPrefixScan(src, lo: lo, at: k, to: i, inout st)
        }
        st[0] == 0 && st[2] == 0
    }

    private static fun shouldSpaceBrace(_ prev: u8, _ next: u8) -> bool
    spec { effects no_alloc, no_recursion } {
        if prev == 0 || prev == 32 || prev == 40 || prev == 91 || prev == 123 {
            return false
        }
        next != 125 || prev != 123
    }

    private static fun shouldDropSpace(_ nc: u8) -> bool
    spec { effects no_alloc, no_recursion } { nc == 44 || nc == 41 || nc == 93 || nc == 59 }

    private static fun emitSpacedSpace(_ src: Span<u8>, at i: usize, to hi: usize, prev: u8, out: inout Span<u8>, at pos: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 1_000_000_000 && i <= hi && hi <= src.count && pos <= 1_000_000_000
        ensures result >= pos && result <= pos + 1
    } {
        let nxt: usize = FormatHelpers.trimStart(src, from: i, to: hi)
        if nxt >= hi || prev == 0 || prev == 40 || prev == 91 || prev == 32 {
            return pos
        }
        FormatHelpers.shouldDropSpace(src[nxt]) ? pos : FormatHelpers.emitByte(inout out, at: pos, 32)
    }

    /// Returns `true` when `src[lo..hi)` begins with `///` (doc comment) or `pub ` (public declaration).
    pub static fun startsWithDocComment(_ src: Span<u8>, from lo: usize, to hi: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && lo <= hi && hi <= src.count
    } {
        hi - lo >= 3 && src[lo] == 47 && src[lo + 1] == 47 && src[lo + 2] == 47
    }
    pub static fun startsWithPubDecl(_ src: Span<u8>, from lo: usize, to hi: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && lo <= hi && hi <= src.count
    } {
        hi - lo >= 4 && src[lo] == 112 && src[lo + 1] == 117 && src[lo + 2] == 98 && src[lo + 3] == 32
    }

    private static fun equalsLit(_ src: Span<u8>, from lo: usize, to hi: usize, _ pat: Span<u8>) -> bool
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && lo <= hi && hi <= src.count
    } {
        if hi - lo != pat.count {
            return false
        }
        for i in 0..pat.count {
            if src[lo + i] != pat[i] {
                return false
            }
        }
        true
    }

    private static fun startsWithLitBytes(_ src: Span<u8>, from lo: usize, to hi: usize, _ pat: Span<u8>) -> bool
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && lo <= hi && hi <= src.count
    } {
        if hi - lo < pat.count {
            return false
        }
        for i in 0..pat.count {
            if src[lo + i] != pat[i] {
                return false
            }
        }
        true
    }

    /// Returns `true` when `src[lo..hi)` is a standalone declaration modifier line (`nonisolated`,
    /// `concurrent`, `serialized`, `observable`, `target(...)`, or `isolated(...)`) that preserves
    /// a preceding `///` doc comment for the declaration on the following line.
    pub static fun isStandaloneModifierLine(_ src: Span<u8>, from lo: usize, to hi: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && lo <= hi && hi <= src.count
    } {
        if FormatHelpers.equalsLit(src, from: lo, to: hi, "nonisolated") {
            return true
        }
        if FormatHelpers.equalsLit(src, from: lo, to: hi, "concurrent") {
            return true
        }
        if FormatHelpers.equalsLit(src, from: lo, to: hi, "serialized") {
            return true
        }
        if FormatHelpers.equalsLit(src, from: lo, to: hi, "observable") {
            return true
        }
        if hi > lo && src[hi - 1] == 41 {
            if FormatHelpers.startsWithLitBytes(src, from: lo, to: hi, "target(") {
                return true
            }
            if FormatHelpers.startsWithLitBytes(src, from: lo, to: hi, "isolated(") {
                return true
            }
        }
        false
    }

    pub static fun isClosingDelim(_ b: u8) -> bool
    spec { effects no_alloc, no_recursion } { b == 41 || b == 93 || b == 125 }

    /// Returns `true` when `src[i..hi)` is a trailing comma before `)`, `]`, or `}`.
    pub static fun isTrailingCommaBeforeClose(_ src: Span<u8>, at i: usize, to hi: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && i < hi && hi <= src.count
    } {
        if src[i] != 44 {
            return false
        }
        let nxt: usize = FormatHelpers.trimStart(src, from: i + 1, to: hi)
        nxt < hi && (src[nxt] == 41 || src[nxt] == 93 || src[nxt] == 125)
    }

    /// Returns `true` when code range `src[lo..hi)` contains a trailing comma before `)`, `]`, or `}` outside literals/comments.
    pub static fun lineHasTrailingComma(_ src: Span<u8>, from lo: usize, to hi: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && lo <= hi && hi <= src.count
    } {
        var i: usize = lo
        for i < hi invariant i >= lo && i <= hi limit hi - i {
            let nxt: usize = FormatHelpers.scanNonCodeAt(src, at: i, to: hi)
            if nxt > i {
                i = nxt
            }
            else if FormatHelpers.isTrailingCommaBeforeClose(src, at: i, to: hi) {
                return true
            }
            else {
                i += 1
            }
        }
        false
    }

    private static fun emitCodeByte(_ src: Span<u8>, at i: usize, to hi: usize, prev: u8, stripComma: bool, out: inout Span<u8>, at startPos: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && i < hi && hi <= src.count && startPos <= 999_999_990
        ensures result >= startPos && result <= startPos + 2
    } {
        if stripComma && FormatHelpers.isTrailingCommaBeforeClose(src, at: i, to: hi) {
            return startPos
        }
        let c: u8 = src[i]
        var pos: usize = startPos
        let nb: u8 = i + 1 < hi ? src[i + 1] : 0
        if c == 123 && FormatHelpers.shouldSpaceBrace(prev, nb) {
            pos = FormatHelpers.emitByte(inout out, at: pos, 32)
        }
        pos = FormatHelpers.emitByte(inout out, at: pos, c)
        let addAfterComma: bool = c == 44 && i + 1 < hi && !FormatHelpers.isHorizSpace(nb) && nb != 41 && nb != 93 && nb != 125
        if addAfterComma {
            pos = FormatHelpers.emitByte(inout out, at: pos, 32)
        }
        pos
    }

    private static fun shouldStripVoid(_ src: Span<u8>, from lo: usize, at i: usize, to hi: usize, enabled: bool, startParenDepth: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && lo <= i && i < hi && hi <= src.count
    } {
        enabled && FormatHelpers.isReturnVoidAt(src, from: lo, at: i, to: hi, startParenDepth: startParenDepth)
    }

    private static fun clampPos(_ v: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        ensures result <= 900_000_000
    } {
        v <= 900_000_000 ? v : 900_000_000
    }

    private static fun nextPrevAfterCode(_ c: u8, oldPos: usize, newPos: usize) -> u8
    spec { effects no_alloc, no_recursion } {
        (c == 44 && newPos == (oldPos +% 2)) ? 32 : c
    }

    /// Emits a single code slice `src[lo..hi)` (before any `//` comment) with canonical token spacing,
    /// preserving all string/char literals verbatim.
    /// `codeFlags`: bit 0 = strip `-> void`, bit 1 = strip trailing `,`, bits 8..15 = starting paren depth.
    pub static fun emitSpacedCode(
        _ src: Span<u8>,
        from lo: usize,
        to hi: usize,
        out: inout Span<u8>,
        at startPos: usize,
        codeFlags: u32
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && lo <= hi && hi <= src.count && startPos <= 500_000_000
    } {
        let stripVoid: bool = (codeFlags & 1) != 0
        let stripComma: bool = (codeFlags & 2) != 0
        let startParen: usize = ((codeFlags >> 8) & 0xFF) as usize
        var pos: usize = startPos
        var i: usize = lo
        var prev: u8 = 0
        for i < hi invariant i >= lo && i <= hi && pos <= 900_000_000 limit hi - i {
            let endSkip: usize = FormatHelpers.scanNonCodeAt(src, at: i, to: hi)
            if endSkip > i {
                pos = FormatHelpers.clampPos(FormatHelpers.emitRange(src, from: i, to: endSkip, inout out, at: pos))
                prev = src[endSkip - 1]
                i = endSkip
            } else if FormatHelpers.isHorizSpace(src[i]) {
                let np: usize = FormatHelpers.emitSpacedSpace(src, at: i, to: hi, prev: prev, inout out, at: pos)
                if np > pos {
                    prev = 32
                }
                pos = FormatHelpers.clampPos(np)
                i = FormatHelpers.trimStart(src, from: i + 1, to: hi)
            } else if FormatHelpers.shouldStripVoid(src, from: lo, at: i, to: hi, enabled: stripVoid, startParenDepth: startParen) {
                if pos > startPos && prev == 32 {
                    pos -= 1
                    prev = 41
                }
                i = FormatHelpers.skipRedundantVoid(src, at: i, to: hi)
            } else {
                let c: u8 = src[i]
                let np: usize = FormatHelpers.emitCodeByte(src, at: i, to: hi, prev: prev, stripComma: stripComma, inout out, at: pos)
                prev = FormatHelpers.nextPrevAfterCode(c, oldPos: pos, newPos: np)
                pos = FormatHelpers.clampPos(np)
                i += 1
            }
        }
        pos
    }

    private static fun clampOff(_ raw: u32, cap: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        ensures result <= cap
    } {
        let v: usize = raw as usize
        v <= cap ? v : cap
    }

    private static fun clampEnd(_ raw: u32, lo: usize, cap: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires lo <= cap
        ensures result >= lo && result <= cap
    } {
        let v: usize = raw as usize
        (v <= cap && v >= lo) ? v : lo
    }

    private static fun sortRangePairs(_ src: Span<u8>, starts: inout Span<u32>, ends: inout Span<u32>, count: usize)
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && count <= 64 && count <= starts.count && count <= ends.count
    } {
        for i in 0..count {
            for j in (i + 1)..count {
                let aLo: usize = FormatHelpers.clampOff(starts[i], cap: src.count)
                let aHi: usize = FormatHelpers.clampEnd(ends[i], lo: aLo, cap: src.count)
                let bLo: usize = FormatHelpers.clampOff(starts[j], cap: src.count)
                let bHi: usize = FormatHelpers.clampEnd(ends[j], lo: bLo, cap: src.count)
                if FormatHelpers.compareRanges(src, aLo, aHi, bLo, bHi) > 0 {
                    let ts: u32 = starts[i]
                    let te: u32 = ends[i]
                    starts[i] = starts[j]
                    ends[i] = ends[j]
                    starts[j] = ts
                    ends[j] = te
                }
            }
        }
    }

    /// Insertion-sorts and deduplicates a contiguous block of `use ...` import lines (`count <= 64`)
    /// and emits them cleanly into `out`.
    pub static fun emitSortedImports(
        _ src: Span<u8>,
        starts: inout Span<u32>,
        ends: inout Span<u32>,
        count: usize,
        out: inout Span<u8>,
        at startPos: usize
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && count <= 64 && count <= starts.count && count <= ends.count
        requires startPos <= 500_000_000
    } {
        FormatHelpers.sortRangePairs(src, inout starts, inout ends, count: count)
        var pos: usize = startPos
        var prevLo: usize = 0
        var prevHi: usize = 0
        var hasPrev: bool = false
        for k in 0..count {
            let lo: usize = FormatHelpers.clampOff(starts[k], cap: src.count)
            let hi: usize = FormatHelpers.clampEnd(ends[k], lo: lo, cap: src.count)
            let pLo: usize = prevLo <= src.count ? prevLo : src.count
            let pHi: usize = (prevHi <= src.count && prevHi >= pLo) ? prevHi : pLo
            let isDup: bool = hasPrev && FormatHelpers.compareRanges(src, pLo, pHi, lo, hi) == 0
            if !isDup && pos <= 500_000_000 {
                pos = FormatHelpers.emitSpacedCode(src, from: lo, to: hi, inout out, at: pos, codeFlags: 0)
                if pos <= 1_000_000_000 {
                    pos = FormatHelpers.emitByte(inout out, at: pos, 10)
                }
                prevLo = lo
                prevHi = hi
                hasPrev = true
            }
        }
        pos
    }
}
