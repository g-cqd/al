/// `al.std.encoding.lisp_scan` — Lexical trivia, string, SBPL regex, and atom scanners for
/// `al.std.encoding.lisp` (`proven`, `no_alloc`, `no_recursion`).
///
/// ```al
/// let lit: Span<u8> = "#t"
/// expect(LispScanner.classifyAtom(lit, start: 0, atomEnd: lit.count) == LispNodeKind.boolean)
/// ```
proven mod al.std.encoding.lisp_scan

/// S-expression arena node kind tags.
pub struct LispNodeKind: Sendable {
    /// Parenthesized list `(...)` (`1`).
    pub static let list: u8 = 1
    /// Identifier / symbol atom (`2`).
    pub static let symbol: u8 = 2
    /// Quoted string literal `"..."` (`3`).
    pub static let string: u8 = 3
    /// Integer or float numeric literal (`4`).
    pub static let number: u8 = 4
    /// Boolean literal `#t` / `#f` (`5`).
    pub static let boolean: u8 = 5
    /// Quoted datum `'expr` (`6`).
    pub static let quote: u8 = 6
    /// SBPL regex literal `#"..."#` (`7`).
    pub static let regex: u8 = 7
}

/// Zero-allocation Scheme / R7RS / Apple SBPL token scanners (`proven`, `no_alloc`, `no_recursion`).
pub struct LispScanner: Sendable {
    /// Returns `true` when `b` separates Lisp tokens.
    pub static fun isDelimiter(_ b: u8) -> bool
    spec { effects no_alloc, no_recursion } {
        switch b {
            case ' ', '\t', '\n', '\r', '(', ')', ';', '"' { true }
            default { false }
        }
    }

    /// Skips a nested `#| ... |#` R7RS/SBPL block comment starting at `start`.
    private static fun skipBlockComment(_ src: Span<u8>, from start: usize, end: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires start +% 2 <= end && end <= src.count && end <= 1_000_000_000
        ensures result > start && result <= end +% 1
    } {
        var nest: u32 = 1
        var p: usize = start +% 2
        for p < end && nest > 0 invariant p >= start +% 2 && p <= end limit (end -% p) +% 1 {
            if src[p] == '#' && p +% 1 < end && src[p +% 1] == '|' {
                nest +%= 1
                p +%= 2
            } else if src[p] == '|' && p +% 1 < end && src[p +% 1] == '#' {
                nest -%= 1
                p +%= 2
            } else {
                p +%= 1
            }
        }
        nest > 0 ? end +% 1 : p
    }

    /// Returns `true` when `b` is Lisp horizontal or vertical whitespace.
    private static fun isSpace(_ b: u8) -> bool
    spec { effects no_alloc, no_recursion } {
        b == ' ' || b == '\t' || b == '\n' || b == '\r'
    }

    /// Skips a `; ...` single-line comment to `\n` or `end`.
    private static fun skipLineComment(_ src: Span<u8>, from start: usize, end: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires start <= end && end <= src.count && end <= 1_000_000_000
        ensures result >= start && result <= end
    } {
        var p: usize = start
        for p < end && src[p] != '\n' invariant p >= start && p <= end limit (end -% p) +% 1 {
            p +%= 1
        }
        p
    }

    /// Skips whitespace, `; ... \n` line comments, and nested `#| ... |#` block comments.
    /// Returns the next token byte offset, or `end +% 1` on an unterminated `#|`.
    pub static fun skipTrivia(_ src: Span<u8>, from start: usize, end: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires start <= end && end <= src.count && end <= 1_000_000_000
        ensures result >= start && result <= end +% 1
    } {
        var p: usize = start
        for p < end invariant p >= start && p <= end limit (end -% p) +% 1 {
            let c: u8 = src[p]
            if LispScanner.isSpace(c) {
                p +%= 1
            } else if c == ';' {
                p = LispScanner.skipLineComment(src, from: p, end: end)
            } else if c == '#' && p +% 1 < end && src[p +% 1] == '|' {
                let after: usize = LispScanner.skipBlockComment(src, from: p, end: end)
                if after > end {
                    return end +% 1
                }
                p = after
            } else {
                return p
            }
        }
        p
    }

    /// Scans a double-quoted string `"..."` (with `\"` / `\\` escapes); returns end offset or `end +% 1`.
    pub static fun scanString(_ src: Span<u8>, from start: usize, end: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires start < end && end <= src.count && end <= 1_000_000_000
        ensures result > start && result <= end +% 1
    } {
        var p: usize = start +% 1
        for p < end invariant p > start && p <= end limit (end -% p) +% 1 {
            let c: u8 = src[p]
            if c == '"' {
                return p +% 1
            }
            if c == '\\' {
                if p +% 1 >= end {
                    return end +% 1
                }
                p +%= 2
            } else {
                p +%= 1
            }
        }
        end +% 1
    }

    /// Scans an SBPL regex literal `#"..."#`; returns end offset or `end +% 1`.
    pub static fun scanRegex(_ src: Span<u8>, from start: usize, end: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires start +% 2 <= end && end <= src.count && end <= 1_000_000_000
        ensures result > start && result <= end +% 1
    } {
        var p: usize = start +% 2
        for p < end invariant p > start && p <= end limit (end -% p) +% 1 {
            if src[p] == '"' && p +% 1 < end && src[p +% 1] == '#' {
                return p +% 2
            }
            if src[p] == '\\' && p +% 1 < end {
                p +%= 2
            } else {
                p +%= 1
            }
        }
        end +% 1
    }

    /// Classifies a `#`-prefixed atom (`#t`, `#f`, `#x...`, `#o...`, `#b...`).
    private static fun classifyHashAtom(_ src: Span<u8>, start: usize, len: usize) -> u8
    spec {
        effects no_alloc, no_recursion
        requires start < src.count && len <= src.count -% start
    } {
        if len < 2 {
            return LispNodeKind.symbol
        }
        let c1: u8 = src[start +% 1]
        if len == 2 && (c1 == 't' || c1 == 'f') {
            return LispNodeKind.boolean
        }
        if len >= 3 && (c1 == 'x' || c1 == 'o' || c1 == 'b') {
            return LispNodeKind.number
        }
        LispNodeKind.symbol
    }

    /// Classifies an unquoted atom `src[start..atomEnd)` as `.boolean`, `.number`, or `.symbol`.
    pub static fun classifyAtom(_ src: Span<u8>, start: usize, atomEnd: usize) -> u8
    spec {
        effects no_alloc, no_recursion
        requires start < atomEnd && atomEnd <= src.count && atomEnd <= 1_000_000_000
    } {
        let len: usize = atomEnd -% start
        let c0: u8 = src[start]
        if c0 == '#' {
            return LispScanner.classifyHashAtom(src, start: start, len: len)
        }
        if c0 >= '0' && c0 <= '9' {
            return LispNodeKind.number
        }
        if (c0 == '-' || c0 == '+') && len > 1 {
            let c1: u8 = src[start +% 1]
            return (c1 >= '0' && c1 <= '9') ? LispNodeKind.number : LispNodeKind.symbol
        }
        LispNodeKind.symbol
    }
}

suite "al.std.encoding.lisp_scan — Scheme & SBPL Lexical Scanners" {
    test "skips nested #| |# block comments and classifies atoms, strings & SBPL regexes" {
        let trivia: Span<u8> = "; line\n#| a #| b |# c |#  42"
        let at: usize = LispScanner.skipTrivia(trivia, from: 0, end: trivia.count)
        expect(at == 26 && LispScanner.classifyAtom(trivia, start: at, atomEnd: trivia.count) == LispNodeKind.number)
        let rx: Span<u8> = "#\"^/tmp/.*\"#"
        expect(LispScanner.scanRegex(rx, from: 0, end: rx.count) == rx.count)
        let boolLit: Span<u8> = "#t"
        expect(LispScanner.classifyAtom(boolLit, start: 0, atomEnd: 2) == LispNodeKind.boolean)
    }
}
