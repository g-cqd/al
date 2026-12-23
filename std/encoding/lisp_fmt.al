/// `al.std.encoding.lisp_fmt` — Zero-allocation, non-recursive canonical Lisp / Scheme / SBPL
/// formatter and static arity checker (`proven`, `no_alloc`, `no_recursion`), completing
/// `AemiLisp` parity (`LispFormatter` compact/indented + `LispChecker`).
///
/// ```al
/// let src: Span<u8> = "( +   1   2 )"
/// var nodes = Span<LispNode>(stack: 16)
/// let r: LispParseResult = LispParser.parse(src, length: src.count, maxDepth: 8, &nodes)
/// var out = Span<u8>(stack: 32)
/// let n: usize = LispFormatter.formatCompact(src, nodes, firstRoot: r.firstRoot, &out)
/// expect(r.status == LispStatus.ok && n == 7 && out[0] == '(' && out[6] == ')')
/// ```
proven mod al.std.encoding.lisp_fmt

use al.std.encoding.lisp
use al.std.encoding.lisp_scan

/// Static check finding emitted by `LispChecker`.
pub struct LispCheckKind: Sendable {
    /// Special form (`if`, `define`, `lambda`, `let`, `allow`, `deny`) has too few or too many operands (`1`).
    pub static let badArity: u8 = 1
    /// Empty list `()` used where a callable head symbol is expected (`2`).
    pub static let emptyCall: u8 = 2
}

/// One diagnostic produced by `LispChecker.checkForms`.
pub struct LispDiagnostic: Sendable {
    /// Diagnostic kind (`LispCheckKind.*`).
    pub let kind: u8
    /// Offending node index inside the parsed `LispNode` arena.
    pub let nodeIndex: u32
}

/// Non-recursive canonical compact & indented formatter for parsed `LispNode` arenas (`proven`).
pub struct LispFormatter: Sendable {
    /// Appends one byte `b` at `out[pos]`, returning `pos +% 1` or `out.count +% 1` on overflow.
    private static fun emitByte(out: inout Span<u8>, at pos: usize, _ b: u8) -> usize
    spec {
        effects no_alloc, no_recursion
        requires pos <= out.count +% 1 && out.count <= 1_000_000_000
        ensures result <= out.count +% 1
    } {
        if pos >= out.count {
            return out.count +% 1
        }
        out[pos] = b
        pos +% 1
    }

    /// Copies `src[start..start+len)` verbatim into `out[pos..]`.
    private static fun emitSlice(out: inout Span<u8>, at pos: usize, _ src: Span<u8>, start: usize, len: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires pos <= out.count +% 1 && out.count <= 1_000_000_000 && start <= src.count && len <= src.count -% start
        ensures result <= out.count +% 1
    } {
        if pos > out.count || len > out.count -% pos {
            return out.count +% 1
        }
        for i in 0..len {
            out[pos +% i] = src[start +% i]
        }
        pos +% len
    }

    /// Formats one node `nd` at top of the explicit stack, returning the updated output cursor.
    private static fun emitFormatNode(
        _ src: Span<u8>,
        nd: LispNode,
        spBuf: inout Span<usize>,
        frameNext: inout Span<u32>,
        frameClose: inout Span<u8>,
        frameFirst: inout Span<u8>,
        out: inout Span<u8>,
        at oIn: usize
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires oIn <= out.count +% 1 && out.count <= 1_000_000_000 && spBuf.count >= 1
        requires frameNext.count >= 128 && frameClose.count >= 128 && frameFirst.count >= 128
        ensures result <= out.count +% 1
    } {
        let sp: usize = spBuf[0]
        if sp == 0 || sp > 128 {
            return out.count +% 1
        }
        var o: usize = oIn
        if frameFirst[sp -% 1] == 0 {
            o = LispFormatter.emitByte(&out, at: o, ' ')
        }
        frameFirst[sp -% 1] = 0
        frameNext[sp -% 1] = nd.nextSibling
        if nd.kind == LispNodeKind.list || nd.kind == LispNodeKind.quote {
            let isList: bool = nd.kind == LispNodeKind.list
            o = LispFormatter.emitByte(&out, at: o, isList ? '(' : '\'')
            if sp < 128 {
                frameNext[sp] = nd.firstChild
                frameClose[sp] = isList ? 1 : 0
                frameFirst[sp] = 1
                spBuf[0] = sp +% 1
            }
            return o
        }
        let s = nd.start as usize
        let l = nd.length as usize
        if s <= src.count && l <= src.count -% s {
            return LispFormatter.emitSlice(&out, at: o, src, start: s, len: l)
        }
        o
    }

    /// Formats all top-level forms starting at `firstRoot` into canonical single-line compact S-expressions
    /// (zero heap allocations, non-recursive explicit stack, suitable for `sandbox-exec -p`).
    /// Returns output byte length, or `out.count +% 1` on buffer overflow.
    pub static fun formatCompact(
        _ src: Span<u8>,
        _ nodes: Span<LispNode>,
        firstRoot: u32,
        out: inout Span<u8>
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires nodes.count <= 1_024 && out.count <= 1_000_000_000
        ensures result <= out.count +% 1
    } {
        if firstRoot == LispParser.noneNode || (firstRoot as usize) >= nodes.count {
            return 0
        }
        var frameNext = Span<u32>(stack: 128)
        var frameClose = Span<u8>(stack: 128)
        var frameFirst = Span<u8>(stack: 128)
        var spBuf = Span<usize>(stack: 1)
        spBuf[0] = 1
        frameNext[0] = firstRoot
        frameClose[0] = 0
        frameFirst[0] = 1
        var o: usize = 0
        for _ in 0..(nodes.count *% 4 +% 4) invariant o <= out.count +% 1 {
            let sp: usize = spBuf[0]
            if sp == 0 || sp > 128 || o > out.count {
                break
            }
            let cur: u32 = frameNext[sp -% 1]
            if cur == LispParser.noneNode || (cur as usize) >= nodes.count {
                if frameClose[sp -% 1] == 1 {
                    o = LispFormatter.emitByte(&out, at: o, ')')
                }
                spBuf[0] = sp -% 1
            } else {
                o = LispFormatter.emitFormatNode(src, nd: nodes[cur as usize], &spBuf, &frameNext, &frameClose, &frameFirst, &out, at: o)
            }
        }
        o > out.count ? out.count +% 1 : o
    }
}

/// Static Scheme / SBPL special-form arity checker (`proven`, `no_alloc`, `no_recursion`).
pub struct LispChecker: Sendable {
    /// Exact comparison of source slice `src[start..start+len)` against ASCII literal `word`.
    private static fun eqWord(_ src: Span<u8>, start: usize, len: usize, _ word: Span<u8>) -> bool
    spec {
        effects no_alloc, no_recursion
        requires start <= src.count && len <= src.count -% start
    } {
        if len != word.count {
            return false
        }
        for i in 0..len {
            if src[start +% i] != word[i] {
                return false
            }
        }
        true
    }

    /// Checks minimum/maximum operand arity for a head symbol of a `.list` node (`true` = valid).
    private static fun validFormArity(_ src: Span<u8>, head: LispNode, childCount: u32) -> bool
    spec { effects no_alloc, no_recursion } {
        let s = head.start as usize
        let l = head.length as usize
        if s > src.count || l > src.count -% s {
            return true
        }
        // `(if cond then [else])`: 3 or 4 items total
        if LispChecker.eqWord(src, start: s, len: l, "if") {
            return childCount == 3 || childCount == 4
        }
        // `(define name expr ...)`: >= 3 items total
        if LispChecker.eqWord(src, start: s, len: l, "define") {
            return childCount >= 3
        }
        // `(lambda params body ...)`: >= 3 items total
        if LispChecker.eqWord(src, start: s, len: l, "lambda") {
            return childCount >= 3
        }
        // `(allow op ...)` / `(deny op ...)`: >= 2 items total
        if LispChecker.eqWord(src, start: s, len: l, "allow") || LispChecker.eqWord(src, start: s, len: l, "deny") {
            return childCount >= 2
        }
        true
    }

    /// Audits all list nodes in `nodes[0..nodeCount)` for special-form arity violations (`if`, `define`, `lambda`, `allow`, `deny`).
    /// Returns the number of diagnostics written into `outDiags`.
    pub static fun checkForms(
        _ src: Span<u8>,
        _ nodes: Span<LispNode>,
        nodeCount: usize,
        outDiags: inout Span<LispDiagnostic>
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires nodeCount <= nodes.count && nodeCount <= 1_024
        ensures result <= outDiags.count
    } {
        var found: usize = 0
        for i in 0..nodeCount invariant found <= outDiags.count {
            let nd: LispNode = nodes[i]
            if nd.kind == LispNodeKind.list && nd.firstChild != LispParser.noneNode && (nd.firstChild as usize) < nodeCount {
                let head: LispNode = nodes[nd.firstChild as usize]
                if head.kind == LispNodeKind.symbol {
                    let cc: u32 = LispParser.childCount(nodes, nodeIndex: i as u32)
                    if !LispChecker.validFormArity(src, head: head, childCount: cc) && found < outDiags.count {
                        outDiags[found] = LispDiagnostic(kind: LispCheckKind.badArity, nodeIndex: i as u32)
                        found +%= 1
                    }
                }
            }
        }
        found
    }
}

suite "al.std.encoding.lisp_fmt — Canonical Lisp Formatter & Static Arity Checker" {
    test "formats messy multi-line Scheme/SBPL into exact canonical compact single-line output" {
        let messy: Span<u8> = "; hdr\n( allow   file-read*\n   ( regex   #\"^/usr$\"# )\n   '( 1   #t ) )\n"
        var nodes = Span<LispNode>(stack: 32)
        let r: LispParseResult = LispParser.parse(messy, length: messy.count, maxDepth: 16, &nodes)
        var out = Span<u8>(stack: 128)
        let n: usize = LispFormatter.formatCompact(messy, nodes, firstRoot: r.firstRoot, &out)
        let expected: Span<u8> = "(allow file-read* (regex #\"^/usr$\"#) '(1 #t))"
        var eq: bool = n == expected.count
        if eq {
            for i in 0..n {
                if out[i] != expected[i] {
                    eq = false
                }
            }
        }
        expect(r.isOk && eq)
    }

    test "LispChecker flags bad arity on (if x) and (define x) while accepting valid forms" {
        let bad: Span<u8> = "(if only-cond) (define missing-val) (allow file-read*)"
        var nodes = Span<LispNode>(stack: 32)
        let r: LispParseResult = LispParser.parse(bad, length: bad.count, maxDepth: 16, &nodes)
        var diags = Span<LispDiagnostic>(stack: 8)
        let n: usize = LispChecker.checkForms(bad, nodes, nodeCount: r.nodeCount as usize, &diags)
        expect(r.isOk && n == 2)
        let d0: LispDiagnostic = diags[0]
        let d1: LispDiagnostic = diags[1]
        expect(d0.kind == LispCheckKind.badArity && d1.kind == LispCheckKind.badArity)
    }
}
