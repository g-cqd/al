/// Zero-allocation iterative S-expression parser (`AemiLisp` port, `proven`, `no_alloc`, `no_recursion`).
///
/// Supports Scheme/R7RS + macOS SBPL syntax:
/// - Lists `(...)`, bracket lists `[...]`, vectors `#(...)`, dotted pairs `(a . b)`
/// - Quoted strings `"..."` (with escape tracking), SBPL regex/raw strings `#"..."`, booleans `#t`/`#f`, chars `#\a`
/// - Quote/quasiquote/unquote/unquote-splicing (`'`, `` ` ``, `,`, `,@`), `;` line & `#|...|#` block comments
/// - Strictly bounded iterative frame stack (`maxDepth = 64`), zero heap allocation, zero recursion.
///
/// ```al
/// var nodes = Span<u32>(stack: 128)
/// var count = Span<usize>(stack: 1)
/// var roots = Span<u32>(stack: 8)
/// let res: SExprParseResult = SExprParser.parse(b"(version 1) (deny default)", &nodes, &count, &roots)
/// expect(res.errorCode == 0 && res.rootCount == 2)
/// ```
proven mod al.std.lisp.parser

use al.std.lisp.sexpr

/// Result summary returned by `SExprParser.parse`.
pub struct SExprParseResult: Sendable {
    /// `0` = ok, `1` = unexpected close, `2` = unclosed delimiter, `3` = unterminated string/comment,
    /// `4` = depth exceeded (`> 64`), `5` = arena/root overflow, `6` = malformed token.
    pub let errorCode: u32
    /// Byte offset of failure (`0` when `errorCode == 0`).
    pub let errorOffset: usize
    /// Number of top-level S-expressions written into `rootsOut[0..rootCount)`.
    pub let rootCount: usize
}

/// Zero-allocation iterative S-expression parser (`proven`, `no_alloc`, `no_recursion`).
pub struct SExprParser: Sendable {
    pub static let maxDepth: usize = 64
    pub static let errOk: u32 = 0
    pub static let errUnexpectedClose: u32 = 1
    pub static let errUnclosed: u32 = 2
    pub static let errUnterminated: u32 = 3
    pub static let errDepthExceeded: u32 = 4
    pub static let errOverflow: u32 = 5
    pub static let errMalformed: u32 = 6

    private static fun isSpace(_ b: u8) -> bool
    spec { effects no_alloc, no_recursion } {
        b == ' ' || b == '\t' || b == '\n' || b == '\r'
    }

    private static fun isDelimiter(_ b: u8) -> bool
    spec { effects no_alloc, no_recursion } {
        SExprParser.isSpace(b) || b == '(' || b == ')' || b == '[' || b == ']' || b == '"' || b == ';'
    }

    private static fun isDigit(_ b: u8) -> bool
    spec { effects no_alloc, no_recursion } {
        b >= '0' && b <= '9'
    }

    private static fun skipBlockComment(_ src: Span<u8>, at start: usize) -> usize
    spec { effects no_alloc, no_recursion; requires start + 2 <= src.count && src.count <= 1_000_000 } {
        var p: usize = start + 2
        var depth: u32 = 1
        while p + 1 < src.count && depth > 0 invariant p <= src.count limit src.count - p + 1 {
            if src[p] == '#' && src[p + 1] == '|' {
                depth += 1
                p += 2
            } else if src[p] == '|' && src[p + 1] == '#' {
                depth -= 1
                p += 2
            } else {
                p += 1
            }
        }
        depth == 0 ? p : (src.count + 1)
    }

    private static fun skipTrivia(_ src: Span<u8>, at start: usize) -> usize
    spec { effects no_alloc, no_recursion; requires start <= src.count && src.count <= 1_000_000 } {
        var p: usize = start
        while p < src.count invariant p <= src.count limit src.count - p + 1 {
            let b: u8 = src[p]
            if SExprParser.isSpace(b) {
                p += 1
            } else if b == ';' {
                while p < src.count && src[p] != '\n' invariant p <= src.count limit src.count - p + 1 { p += 1 }
            } else if b == '#' && p + 1 < src.count && src[p + 1] == '|' {
                let np: usize = SExprParser.skipBlockComment(src, at: p)
                if np > src.count { return src.count + 1 }
                p = np
            } else {
                break
            }
        }
        p
    }

    private static fun scanQuoted(_ src: Span<u8>, at start: usize, flagsOut: inout Span<u32>) -> usize
    spec { effects no_alloc, no_recursion; requires start < src.count && src.count <= 1_000_000 && flagsOut.count >= 1 } {
        var p: usize = start + 1
        flagsOut[0] = 0
        while p < src.count invariant p <= src.count limit src.count - p + 1 {
            let b: u8 = src[p]
            if b == '\\' {
                flagsOut[0] = SExprFlag.hasEscapes
                if p + 1 >= src.count { return src.count + 1 }
                p += 2
            } else if b == '"' {
                return p + 1
            } else {
                p += 1
            }
        }
        src.count + 1
    }

    private static fun classifyAtom(_ src: Span<u8>, start: usize, end: usize) -> u32
    spec { effects no_alloc, no_recursion; requires start < end && end <= src.count && src.count <= 1_000_000 } {
        var p: usize = start
        if (src[p] == '+' || src[p] == '-') && p + 1 < end { p += 1 }
        guard SExprParser.isDigit(src[p]) else { return SExprKind.symbol }
        var sawDot = false
        for i in p..end {
            let b: u8 = src[i]
            if b == '.' && !sawDot {
                sawDot = true
            } else if !SExprParser.isDigit(b) {
                return SExprKind.symbol
            }
        }
        sawDot ? SExprKind.floatVal : SExprKind.integer
    }

    private static fun linkNode(
        nodes: inout Span<u32>,
        stackIds: Span<u32>,
        stackTails: inout Span<u32>,
        depth: usize,
        rootsOut: inout Span<u32>,
        rootCnt: inout Span<usize>,
        nodeId: u32
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        requires depth <= 64 && stackIds.count >= 64 && stackTails.count >= 64 && rootCnt.count >= 1
    } {
        if depth == 0 {
            let rc: usize = rootCnt[0]
            guard rc < rootsOut.count else { return false }
            rootsOut[rc] = nodeId
            rootCnt[0] = rc + 1
            return true
        }
        let top: usize = depth - 1
        let tail: u32 = stackTails[top]
        if tail == 0 {
            SExprArena.setFirstChild(&nodes, parent: stackIds[top], child: nodeId)
        } else {
            SExprArena.setNextSibling(&nodes, prev: tail, next: nodeId)
        }
        stackTails[top] = nodeId
        true
    }

    private static fun unwindQuoteWrappers(
        nodes: inout Span<u32>,
        stackIds: Span<u32>,
        stackClose: Span<u8>,
        depth: usize,
        endOff: u32
    ) -> usize
    spec { effects no_alloc, no_recursion; requires depth <= 64 && stackIds.count >= 64 && stackClose.count >= 64; ensures result <= depth } {
        var d: usize = depth
        for _ in 0..64 {
            if d == 0 || stackClose[d - 1] != 0 { break }
            SExprArena.setSpanEnd(&nodes, stackIds[d - 1], end: endOff)
            d -= 1
        }
        d
    }

    private static fun parseHashAtom(
        _ src: Span<u8>, at start: usize,
        nodes: inout Span<u32>, count: inout Span<usize>,
        outPos: inout Span<usize>, outId: inout Span<u32>
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires start < src.count && src.count <= 1_000_000 && count.count >= 1 && outPos.count >= 1 && outId.count >= 1
    } {
        guard start + 1 < src.count else { return SExprParser.errMalformed }
        let nxt: u8 = src[start + 1]
        if nxt == '"' {
            var fl = Span<u32>(stack: 1)
            let endP: usize = SExprParser.scanQuoted(src, at: start + 1, &fl)
            guard endP <= src.count else { return SExprParser.errUnterminated }
            let id: u32 = SExprArena.alloc(&nodes, &count, kind: SExprKind.hashString, flags: fl[0], start: start as u32, end: endP as u32)
            guard id != 0 else { return SExprParser.errOverflow }
            outPos[0] = endP
            outId[0] = id
            return 0
        }
        if nxt == '\\' {
            var p: usize = start + 2
            guard p < src.count else { return SExprParser.errMalformed }
            p += 1
            while p < src.count && !SExprParser.isDelimiter(src[p]) invariant p <= src.count limit src.count - p + 1 { p += 1 }
            let id: u32 = SExprArena.alloc(&nodes, &count, kind: SExprKind.character, flags: 0, start: start as u32, end: p as u32)
            guard id != 0 else { return SExprParser.errOverflow }
            outPos[0] = p
            outId[0] = id
            return 0
        }
        if (nxt == 't' || nxt == 'f') && (start + 2 >= src.count || SExprParser.isDelimiter(src[start + 2])) {
            let k: u32 = nxt == 't' ? SExprKind.boolTrue : SExprKind.boolFalse
            let id: u32 = SExprArena.alloc(&nodes, &count, kind: k, flags: 0, start: start as u32, end: (start + 2) as u32)
            guard id != 0 else { return SExprParser.errOverflow }
            outPos[0] = start + 2
            outId[0] = id
            return 0
        }
        SExprParser.errMalformed
    }

    private static fun parseAtom(
        _ src: Span<u8>, at start: usize,
        nodes: inout Span<u32>, count: inout Span<usize>,
        outPos: inout Span<usize>, outId: inout Span<u32>
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires start < src.count && src.count <= 1_000_000 && count.count >= 1 && outPos.count >= 1 && outId.count >= 1
    } {
        let b: u8 = src[start]
        if b == '"' {
            var fl = Span<u32>(stack: 1)
            let endP: usize = SExprParser.scanQuoted(src, at: start, &fl)
            guard endP <= src.count else { return SExprParser.errUnterminated }
            let id: u32 = SExprArena.alloc(&nodes, &count, kind: SExprKind.string, flags: fl[0], start: start as u32, end: endP as u32)
            guard id != 0 else { return SExprParser.errOverflow }
            outPos[0] = endP
            outId[0] = id
            return 0
        }
        if b == '#' {
            return SExprParser.parseHashAtom(src, at: start, &nodes, &count, &outPos, &outId)
        }
        var p: usize = start
        while p < src.count && !SExprParser.isDelimiter(src[p]) invariant p <= src.count limit src.count - p + 1 { p += 1 }
        guard p > start else { return SExprParser.errMalformed }
        let kind: u32 = SExprParser.classifyAtom(src, start: start, end: p)
        let id: u32 = SExprArena.alloc(&nodes, &count, kind: kind, flags: 0, start: start as u32, end: p as u32)
        guard id != 0 else { return SExprParser.errOverflow }
        outPos[0] = p
        outId[0] = id
        0
    }

    private static fun openKindAndClose(_ src: Span<u8>, at p: usize, stepOut: inout Span<usize>, closeOut: inout Span<u8>) -> u32
    spec { effects no_alloc, no_recursion; requires p < src.count && stepOut.count >= 1 && closeOut.count >= 1 } {
        let b: u8 = src[p]
        if b == '(' {
            stepOut[0] = 1
            closeOut[0] = ')'
            return SExprKind.list
        }
        if b == '[' {
            stepOut[0] = 1
            closeOut[0] = ']'
            return SExprKind.bracketList
        }
        if b == '#' && p + 1 < src.count && src[p + 1] == '(' {
            stepOut[0] = 2
            closeOut[0] = ')'
            return SExprKind.vector
        }
        if b == '\'' {
            stepOut[0] = 1
            closeOut[0] = 0
            return SExprKind.quote
        }
        if b == '`' {
            stepOut[0] = 1
            closeOut[0] = 0
            return SExprKind.quasiquote
        }
        if b == ',' {
            let isSplice: bool = p + 1 < src.count && src[p + 1] == '@'
            stepOut[0] = isSplice ? 2 : 1
            closeOut[0] = 0
            return isSplice ? SExprKind.unquoteSplicing : SExprKind.unquote
        }
        0
    }

    private static fun handleClose(
        b: u8, p: usize,
        nodes: inout Span<u32>,
        stackIds: Span<u32>,
        stackClose: Span<u8>,
        depthBox: inout Span<usize>
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires depthBox.count >= 1 && depthBox[0] <= 64 && stackIds.count >= 64 && stackClose.count >= 64
    } {
        let d: usize = depthBox[0]
        guard d > 0 && stackClose[d - 1] == b else { return SExprParser.errUnexpectedClose }
        let endOff = (p + 1) as u32
        SExprArena.setSpanEnd(&nodes, stackIds[d - 1], end: endOff)
        depthBox[0] = SExprParser.unwindQuoteWrappers(&nodes, stackIds, stackClose, depth: d - 1, endOff: endOff)
        0
    }

    private static fun stepToken(
        _ src: Span<u8>,
        posBox: inout Span<usize>,
        nodes: inout Span<u32>,
        count: inout Span<usize>,
        rootsOut: inout Span<u32>,
        rootCnt: inout Span<usize>,
        stackIds: inout Span<u32>,
        stackTails: inout Span<u32>,
        stackClose: inout Span<u8>,
        depthBox: inout Span<usize>
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires posBox.count >= 1 && posBox[0] < src.count && src.count <= 1_000_000
        requires count.count >= 1 && rootCnt.count >= 1 && depthBox.count >= 1 && depthBox[0] <= 64
        requires stackIds.count >= 64 && stackTails.count >= 64 && stackClose.count >= 64
    } {
        let p: usize = posBox[0]
        let b: u8 = src[p]
        if b == ')' || b == ']' {
            let err: u32 = SExprParser.handleClose(b: b, p: p, &nodes, stackIds, stackClose, &depthBox)
            if err == 0 { posBox[0] = p + 1 }
            return err
        }
        var step = Span<usize>(stack: 1)
        var closeCh = Span<u8>(stack: 1)
        let openK: u32 = SExprParser.openKindAndClose(src, at: p, &step, &closeCh)
        if openK != 0 {
            let d: usize = depthBox[0]
            guard d < SExprParser.maxDepth else { return SExprParser.errDepthExceeded }
            let id: u32 = SExprArena.alloc(&nodes, &count, kind: openK, flags: 0, start: p as u32, end: (p + step[0]) as u32)
            guard id != 0 else { return SExprParser.errOverflow }
            guard SExprParser.linkNode(&nodes, stackIds, &stackTails, depth: d, &rootsOut, &rootCnt, nodeId: id) else { return SExprParser.errOverflow }
            stackIds[d] = id
            stackTails[d] = 0
            stackClose[d] = closeCh[0]
            depthBox[0] = d + 1
            posBox[0] = p + step[0]
            return 0
        }
        var atomEnd = Span<usize>(stack: 1)
        var atomId = Span<u32>(stack: 1)
        let aErr: u32 = SExprParser.parseAtom(src, at: p, &nodes, &count, &atomEnd, &atomId)
        guard aErr == 0 else { return aErr }
        let d: usize = depthBox[0]
        guard SExprParser.linkNode(&nodes, stackIds, &stackTails, depth: d, &rootsOut, &rootCnt, nodeId: atomId[0]) else { return SExprParser.errOverflow }
        depthBox[0] = SExprParser.unwindQuoteWrappers(&nodes, stackIds, stackClose, depth: d, endOff: atomEnd[0] as u32)
        posBox[0] = atomEnd[0]
        0
    }

    /// Parses all top-level S-expressions from `src` into `nodes` and writes root IDs into `rootsOut`.
    pub static fun parse(
        _ src: Span<u8>,
        nodes: inout Span<u32>,
        count: inout Span<usize>,
        rootsOut: inout Span<u32>
    ) -> SExprParseResult
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 1_000_000 && count.count >= 1
    } {
        count[0] = 0
        var posBox = Span<usize>(stack: 1)
        var rootCnt = Span<usize>(stack: 1)
        var depthBox = Span<usize>(stack: 1)
        var stackIds = Span<u32>(stack: 64)
        var stackTails = Span<u32>(stack: 64)
        var stackClose = Span<u8>(stack: 64)
        posBox[0] = 0
        rootCnt[0] = 0
        depthBox[0] = 0

        for _ in 0..1_000_000 {
            let np: usize = SExprParser.skipTrivia(src, at: posBox[0])
            if np > src.count {
                return SExprParseResult(errorCode: SExprParser.errUnterminated, errorOffset: posBox[0], rootCount: rootCnt[0])
            }
            if np >= src.count { break }
            posBox[0] = np
            let err: u32 = SExprParser.stepToken(
                src, &posBox, &nodes, &count, &rootsOut, &rootCnt, &stackIds, &stackTails, &stackClose, &depthBox
            )
            if err != 0 {
                return SExprParseResult(errorCode: err, errorOffset: posBox[0], rootCount: rootCnt[0])
            }
        }
        if depthBox[0] != 0 {
            return SExprParseResult(errorCode: SExprParser.errUnclosed, errorOffset: src.count, rootCount: rootCnt[0])
        }
        SExprParseResult(errorCode: 0, errorOffset: 0, rootCount: rootCnt[0])
    }
}

test "SExprParser parses nested SBPL, hash strings, quotes, comments, and rejects malformed inputs" {
    let doc: Span<u8> = b"; header\n(version 1)\n(deny default)\n(allow file-read* (subpath (param \"P0\")) (regex #\"^/dev/ttys[0-9]+$\"))\n"
    var nodes = Span<u32>(stack: 256)
    var count = Span<usize>(stack: 1)
    var roots = Span<u32>(stack: 8)
    let res: SExprParseResult = SExprParser.parse(doc, &nodes, &count, &roots)
    expect(res.errorCode == 0 && res.rootCount == 3)
    expect(SExprArena.childCount(nodes, roots[0]) == 2 && SExprArena.childCount(nodes, roots[2]) == 4)
    let regexForm: u32 = SExprArena.childAt(nodes, roots[2], index: 3)
    expect(SExprArena.kind(nodes, SExprArena.childAt(nodes, regexForm, index: 1)) == SExprKind.hashString)

    // Unclosed parenthesis & mismatched bracket MUST fail deterministically
    let bad1: Span<u8> = b"(deny default"
    let r1: SExprParseResult = SExprParser.parse(bad1, &nodes, &count, &roots)
    expect(r1.errorCode == SExprParser.errUnclosed)
    let bad2: Span<u8> = b"(deny default]"
    let r2: SExprParseResult = SExprParser.parse(bad2, &nodes, &count, &roots)
    expect(r2.errorCode == SExprParser.errUnexpectedClose)
}
