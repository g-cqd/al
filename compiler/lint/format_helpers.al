/// Formally verified byte, line, spacing, and import-sorting helpers for the `al` formatter (`proven`).
proven mod al.compiler.lint.format_helpers

/// `al` low-level formatting primitives (zero allocation, zero recursion, FormalSAT-proven bounds).
pub struct FormatHelpers {
    /// Returns `true` for ASCII horizontal whitespace (`' '` or `'\t'`).
    pub static fun isHorizSpace(_ b: u8) -> bool
    spec {
        effects no_alloc, no_recursion
        ensures result == (b == ' ' || b == '\t')
    } { b == ' ' || b == '\t' }

    /// Returns `true` for ASCII identifier/number characters (`A-Z`, `a-z`, `0-9`, `_`).
    pub static fun isWordByte(_ b: u8) -> bool
    spec { effects no_alloc, no_recursion } {
        (b >= 'A' && b <= 'Z') || (b >= 'a' && b <= 'z') || (b >= '0' && b <= '9') || b == '_'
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
            p +%= 1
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
            p +%= 1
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
        while i < hi && FormatHelpers.isHorizSpace(src[i]) invariant i >= lo && i <= hi limit hi - i {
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
        while e > lo && (src[e - 1] == ' ' || src[e - 1] == '\t' || src[e - 1] == '\r')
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
        var esc = false
        while i < hi invariant i >= lo + 1 && i <= hi limit hi - i {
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
        while i + 2 < hi invariant i >= lo + 3 && i <= hi limit hi - i {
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
        while i + 1 < hi invariant i >= lo + 2 && i <= hi limit hi - i {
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

    private static fun hasRawCloseAt(_ src: Span<u8>, at i: usize, to hi: usize, hashes: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && i < hi && hi <= src.count && hashes <= 16
    } {
        if src[i] != 34 || hi - (i + 1) < hashes {
            return false
        }
        for h in 0..hashes {
            if src[i + 1 + h] != 35 {
                return false
            }
        }
        true
    }

    /// Scans past a raw string literal `#"..."#` / `##"..."##` starting at `lo` (where `src[lo] == '#'`),
    /// returning the offset just past the closing `"#+` (or `lo` if not a raw string literal).
    pub static fun scanRawStringInline(_ src: Span<u8>, from lo: usize, to hi: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && lo < hi && hi <= src.count
        ensures result >= lo && result <= hi
    } {
        var hashes: usize = 0
        var i: usize = lo
        while i < hi && src[i] == 35 && hashes < 16 invariant i >= lo && i <= hi limit hi - i {
            hashes += 1
            i += 1
        }
        if hashes == 0 || i >= hi || src[i] != 34 {
            return lo
        }
        i += 1
        while i < hi invariant i <= hi limit hi - i {
            if FormatHelpers.hasRawCloseAt(src, at: i, to: hi, hashes: hashes) {
                return i + 1 + hashes
            }
            i += 1
        }
        hi
    }

    /// If `src[i..hi)` starts a non-code span (`#"..."#`, `"""..."""`, `"..."`, `'...'`, or `/* ... */`),
    /// returns the offset just past that span (`> i`); otherwise returns `i`.
    pub static fun scanNonCodeAt(_ src: Span<u8>, at i: usize, to hi: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && i < hi && hi <= src.count
        ensures result >= i && result <= hi
    } {
        let c: u8 = src[i]
        if c == 35 {
            return FormatHelpers.scanRawStringInline(src, from: i, to: hi)
        }
        if c == 34 {
            return (hi - i >= 3 && src[i + 1] == 34 && src[i + 2] == 34)
            ? FormatHelpers.scanTripleQuoteInline(src, from: i, to: hi)
            : FormatHelpers.scanQuotedLiteral(src, from: i, to: hi)
        }
        if c == 39 {
            return FormatHelpers.scanQuotedLiteral(src, from: i, to: hi)
        }
        (c == 47 && hi - i >= 2 && src[i + 1] == 42) ? FormatHelpers.scanBlockCommentInline(src, from: i, to: hi) : i
    }

    private static fun isTripleAt(_ src: Span<u8>, at i: usize, to hi: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && i <= hi && hi <= src.count
    } {
        hi - i >= 3 && src[i] == 34 && src[i + 1] == 34 && src[i + 2] == 34
    }

    pub static fun isTwoBytesAt(_ src: Span<u8>, at i: usize, to hi: usize, _ b0: u8, _ b1: u8) -> bool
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
        while i < hi invariant i >= lo && i <= hi limit hi - i {
            if st[tqSlot] != 0 {
                if FormatHelpers.isTripleAt(src, at: i, to: hi) {
                    st[tqSlot] = 0
                    i += 3
                } else {
                    i += 1
                }
            } else if st[bcSlot] != 0 {
                i = FormatHelpers.stepMultilineInBlock(src, at: i, to: hi, &st, bcSlot: bcSlot)
            } else {
                i = FormatHelpers.stepMultilineNormal(src, at: i, to: hi, &st, tqSlot: tqSlot, bcSlot: bcSlot)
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
        while i < hi invariant i >= lo && i <= hi limit hi - i {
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
        while i < hi invariant i >= lo && i <= hi limit hi - i {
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
        while i < hi && (src[i] == '}' || src[i] == ')' || src[i] == ']') invariant i >= lo && i <= hi limit hi - i {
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
        if (c0 == '&' && c1 == '&') || (c0 == '|' && c1 == '|') {
            return true
        }
        c0 == '.' && c1 != '.' && FormatHelpers.isWordByte(c1)
    }
}

test "FormatHelpers trims whitespace, counts leading closes, and detects continuation lines" {
    let line: Span<u8> = "   }}  "
    let s: usize = FormatHelpers.trimStart(line, from: 0, to: line.count)
    let e: usize = FormatHelpers.trimEnd(line, from: s, to: line.count)
    expect(s == 3 && e == 5 && FormatHelpers.countLeadingCloses(line, from: s, to: e) == 2)
    let cont1: Span<u8> = "&& ok"
    let cont2: Span<u8> = ".foo()"
    let nonCont: Span<u8> = "..<10"
    expect(FormatHelpers.isContinuationStart(cont1, from: 0, to: cont1.count))
    expect(FormatHelpers.isContinuationStart(cont2, from: 0, to: cont2.count))
    expect(!FormatHelpers.isContinuationStart(nonCont, from: 0, to: nonCont.count))
}
