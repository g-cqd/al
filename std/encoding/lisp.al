/// `al.std.encoding.lisp` — Zero-allocation, non-recursive, arena-allocated Lisp / Scheme / SBPL
/// S-expression parser (`proven`), providing `AemiLisp` parity (`no_alloc`, `no_recursion`, bounded depth).
///
/// ```al
/// let src: Span<u8> = "(+ 1 2)"
/// var nodes = Span<LispNode>(stack: 16)
/// let r: LispParseResult = LispParser.parse(src, length: src.count, maxDepth: 8, &nodes)
/// expect(r.status == LispStatus.ok && r.nodeCount == 4)
/// ```
proven mod al.std.encoding.lisp

use al.std.encoding.lisp_scan

/// Parse outcome codes returned by `LispParser.parse`.
pub struct LispStatus: Sendable {
    /// Parsed cleanly (`0`).
    pub static let ok: u8 = 0
    /// Unmatched closing parenthesis `)` (`1`).
    pub static let unexpectedClose: u8 = 1
    /// Unclosed parenthesis `(` at EOF (`2`).
    pub static let unclosedList: u8 = 2
    /// Unterminated string, regex, or nested `#| ... |#` block comment (`3`).
    pub static let unterminatedLiteral: u8 = 3
    /// List nesting exceeded `maxDepth` (`4`).
    pub static let depthExceeded: u8 = 4
    /// Caller node arena filled (`5`).
    pub static let arenaFull: u8 = 5
    /// Dangling quote `'` with no following datum (`6`).
    pub static let danglingQuote: u8 = 6
}

/// Flat 24-byte arena node (zero per-node heap allocation, linked via child/sibling indices).
pub struct LispNode: Sendable {
    /// Node discriminator (`LispNodeKind.*`).
    pub let kind: u8
    /// Source byte start offset of this datum.
    pub let start: u32
    /// Source byte length of this datum.
    pub let length: u32
    /// First child node index for `.list`/`.quote`, or `LispParser.noneNode`.
    pub let firstChild: u32
    /// Next sibling node index in enclosing list or top-level sequence, or `LispParser.noneNode`.
    pub let nextSibling: u32
    /// Parent node index, or `LispParser.noneNode` for top-level forms.
    pub let parent: u32
}

/// Summary returned by `LispParser.parse`.
pub struct LispParseResult: Sendable {
    /// Parse status (`LispStatus.*`).
    pub let status: u8
    /// Number of nodes written into `nodes[0..nodeCount)`.
    pub let nodeCount: u32
    /// Index of the first top-level form, or `LispParser.noneNode` if empty.
    pub let firstRoot: u32
    /// Byte offset where an error occurred (or `length` on success).
    pub let errorOffset: u32

    /// `true` iff parsing succeeded cleanly.
    pub var isOk: bool { self.status == LispStatus.ok }
}

/// Mutable cursor threaded through iterative `LispParser.parse`.
private struct LispCursor: Sendable {
    var pos: usize
    var nodeCount: u32
    var firstRoot: u32
    var lastRoot: u32
    var depth: usize
}

/// Non-recursive, zero-allocation Lisp / Scheme / SBPL parser (`proven`).
pub struct LispParser: Sendable {
    /// Sentinel index indicating no node (`0xFFFF_FFFF`).
    pub static let noneNode: u32 = 0xFFFF_FFFF
    /// Maximum supported list nesting depth in stack storage (`128`).
    pub static let maxDepthLimit: usize = 128

    /// Links node `idx` into the top-level root chain (when `cur.depth == 0`).
    private static fun attachRoot(idx: u32, cur: inout LispCursor, nodes: inout Span<LispNode>)
    spec { effects no_alloc, no_recursion } {
        if cur.firstRoot == LispParser.noneNode {
            cur.firstRoot = idx
        } else if (cur.lastRoot as usize) < nodes.count {
            let prev: LispNode = nodes[cur.lastRoot as usize]
            nodes[cur.lastRoot as usize] = LispNode(
                kind: prev.kind, start: prev.start, length: prev.length,
                firstChild: prev.firstChild, nextSibling: idx, parent: prev.parent
            )
        }
        cur.lastRoot = idx
    }

    /// Appends node `idx` into the current parent list (or top-level root chain).
    private static fun attachNode(
        idx: u32,
        cur: inout LispCursor,
        nodes: inout Span<LispNode>,
        openNodes: Span<u32>,
        openLastChild: inout Span<u32>
    )
    spec {
        effects no_alloc, no_recursion
        requires cur.depth <= 128 && openNodes.count >= 128 && openLastChild.count >= 128
    } {
        if cur.depth == 0 {
            LispParser.attachRoot(idx, &cur, &nodes)
            return
        }
        let d: usize = cur.depth -% 1
        let parentIdx = openNodes[d] as usize
        let lastChild: u32 = openLastChild[d]
        if lastChild == LispParser.noneNode {
            if parentIdx < nodes.count {
                let par: LispNode = nodes[parentIdx]
                nodes[parentIdx] = LispNode(
                    kind: par.kind, start: par.start, length: par.length,
                    firstChild: idx, nextSibling: par.nextSibling, parent: par.parent
                )
            }
        } else if (lastChild as usize) < nodes.count {
            let prev: LispNode = nodes[lastChild as usize]
            nodes[lastChild as usize] = LispNode(
                kind: prev.kind, start: prev.start, length: prev.length,
                firstChild: prev.firstChild, nextSibling: idx, parent: prev.parent
            )
        }
        openLastChild[d] = idx
    }

    /// Pops any pending single-datum `.quote` frames once their quoted datum finishes.
    private static fun closePendingQuotes(
        endPos: usize,
        cur: inout LispCursor,
        nodes: inout Span<LispNode>,
        openNodes: Span<u32>,
        openIsQuote: Span<u8>
    )
    spec {
        effects no_alloc, no_recursion
        requires cur.depth <= 128 && openNodes.count >= 128 && openIsQuote.count >= 128
    } {
        for cur.depth > 0 && openIsQuote[cur.depth -% 1] == 1 invariant cur.depth <= 128 limit cur.depth +% 1 {
            let qIdx = openNodes[cur.depth -% 1] as usize
            if qIdx < nodes.count {
                let qn: LispNode = nodes[qIdx]
                nodes[qIdx] = LispNode(
                    kind: qn.kind, start: qn.start, length: (endPos as u32) -% qn.start,
                    firstChild: qn.firstChild, nextSibling: qn.nextSibling, parent: qn.parent
                )
            }
            cur.depth -%= 1
        }
    }

    /// Opens a list `(` or quote `'` container frame onto the explicit parser stack.
    private static fun pushFrame(
        kind: u8,
        startPos: usize,
        isQuote: u8,
        maxDepth: usize,
        cur: inout LispCursor,
        nodes: inout Span<LispNode>,
        openNodes: inout Span<u32>,
        openLastChild: inout Span<u32>,
        openIsQuote: inout Span<u8>
    ) -> u8
    spec {
        effects no_alloc, no_recursion
        requires maxDepth <= 128 && cur.depth <= 128 && openNodes.count >= 128 && openLastChild.count >= 128 && openIsQuote.count >= 128
    } {
        if cur.depth >= maxDepth {
            return LispStatus.depthExceeded
        }
        if (cur.nodeCount as usize) >= nodes.count {
            return LispStatus.arenaFull
        }
        let parent: u32 = cur.depth > 0 ? openNodes[cur.depth -% 1] : LispParser.noneNode
        let idx: u32 = cur.nodeCount
        nodes[idx as usize] = LispNode(
            kind: kind, start: startPos as u32, length: 1,
            firstChild: LispParser.noneNode, nextSibling: LispParser.noneNode, parent: parent
        )
        cur.nodeCount +%= 1
        LispParser.attachNode(idx, &cur, &nodes, openNodes, &openLastChild)
        openNodes[cur.depth] = idx
        openLastChild[cur.depth] = LispParser.noneNode
        openIsQuote[cur.depth] = isQuote
        cur.depth +%= 1
        LispStatus.ok
    }

    /// Scans one leaf datum (string, SBPL regex, or atom) starting at `cur.pos` and emits its node.
    private static fun parseLeaf(
        _ src: Span<u8>,
        length: usize,
        cur: inout LispCursor,
        nodes: inout Span<LispNode>,
        openNodes: Span<u32>,
        openLastChild: inout Span<u32>,
        openIsQuote: Span<u8>
    ) -> u8
    spec {
        effects no_alloc, no_recursion
        requires cur.pos < length && length <= src.count && length <= 1_000_000_000
        requires cur.depth <= 128 && openNodes.count >= 128 && openLastChild.count >= 128 && openIsQuote.count >= 128
    } {
        if (cur.nodeCount as usize) >= nodes.count {
            return LispStatus.arenaFull
        }
        let startPos: usize = cur.pos
        let c: u8 = src[startPos]
        var endPos: usize = startPos
        var kind: u8 = LispNodeKind.symbol
        if c == '"' {
            endPos = LispScanner.scanString(src, from: startPos, end: length)
            if endPos > length {
                return LispStatus.unterminatedLiteral
            }
            kind = LispNodeKind.string
        } else if c == '#' && startPos +% 1 < length && src[startPos +% 1] == '"' {
            endPos = LispScanner.scanRegex(src, from: startPos, end: length)
            if endPos > length {
                return LispStatus.unterminatedLiteral
            }
            kind = LispNodeKind.regex
        } else {
            for endPos < length && !LispScanner.isDelimiter(src[endPos]) invariant endPos >= startPos && endPos <= length limit (length -% endPos) +% 1 {
                endPos +%= 1
            }
            kind = LispScanner.classifyAtom(src, start: startPos, atomEnd: endPos)
        }
        let parent: u32 = cur.depth > 0 ? openNodes[cur.depth -% 1] : LispParser.noneNode
        let idx: u32 = cur.nodeCount
        nodes[idx as usize] = LispNode(
            kind: kind, start: startPos as u32, length: (endPos -% startPos) as u32,
            firstChild: LispParser.noneNode, nextSibling: LispParser.noneNode, parent: parent
        )
        cur.nodeCount +%= 1
        LispParser.attachNode(idx, &cur, &nodes, openNodes, &openLastChild)
        cur.pos = endPos
        LispParser.closePendingQuotes(endPos, &cur, &nodes, openNodes, openIsQuote)
        LispStatus.ok
    }

    /// Handles a closing parenthesis `)` in `LispParser.parse`.
    private static fun closeList(
        cur: inout LispCursor,
        nodes: inout Span<LispNode>,
        openNodes: Span<u32>,
        openIsQuote: Span<u8>
    ) -> u8
    spec {
        effects no_alloc, no_recursion
        requires cur.depth <= 128 && openNodes.count >= 128 && openIsQuote.count >= 128
    } {
        if cur.depth == 0 {
            return LispStatus.unexpectedClose
        }
        if openIsQuote[cur.depth -% 1] == 1 {
            return LispStatus.danglingQuote
        }
        let listIdx = openNodes[cur.depth -% 1] as usize
        cur.depth -%= 1
        cur.pos +%= 1
        let endPos: usize = cur.pos
        if listIdx < nodes.count {
            let ln: LispNode = nodes[listIdx]
            nodes[listIdx] = LispNode(
                kind: ln.kind, start: ln.start, length: (endPos as u32) -% ln.start,
                firstChild: ln.firstChild, nextSibling: ln.nextSibling, parent: ln.parent
            )
        }
        LispParser.closePendingQuotes(endPos, &cur, &nodes, openNodes, openIsQuote)
        LispStatus.ok
    }

    /// Parses all top-level S-expressions in `src[0..length)` into caller-owned `nodes` with zero heap allocations.
    pub static fun parse(_ src: Span<u8>, length: usize, maxDepth: usize, nodes: inout Span<LispNode>) -> LispParseResult
    spec {
        effects no_alloc, no_recursion
        requires length <= src.count && length <= 1_000_000_000 && maxDepth >= 1 && maxDepth <= 128
    } {
        var cur = LispCursor(pos: 0, nodeCount: 0, firstRoot: LispParser.noneNode, lastRoot: LispParser.noneNode, depth: 0)
        var openNodes = Span<u32>(stack: 128)
        var openLastChild = Span<u32>(stack: 128)
        var openIsQuote = Span<u8>(stack: 128)
        for _ in 0..(length +% 2) invariant cur.pos <= length && cur.depth <= maxDepth {
            let nextPos: usize = LispScanner.skipTrivia(src, from: cur.pos, end: length)
            if nextPos > length {
                return LispParseResult(status: LispStatus.unterminatedLiteral, nodeCount: cur.nodeCount, firstRoot: cur.firstRoot, errorOffset: cur.pos as u32)
            }
            cur.pos = nextPos
            if cur.pos >= length {
                break
            }
            let startPos: usize = cur.pos
            let c: u8 = src[startPos]
            var st: u8 = LispStatus.ok
            if c == '(' {
                st = LispParser.pushFrame(LispNodeKind.list, startPos: startPos, isQuote: 0, maxDepth: maxDepth, &cur, &nodes, &openNodes, &openLastChild, &openIsQuote)
                cur.pos +%= 1
            } else if c == '\'' {
                st = LispParser.pushFrame(LispNodeKind.quote, startPos: startPos, isQuote: 1, maxDepth: maxDepth, &cur, &nodes, &openNodes, &openLastChild, &openIsQuote)
                cur.pos +%= 1
            } else if c == ')' {
                st = LispParser.closeList(&cur, &nodes, openNodes, openIsQuote)
            } else {
                st = LispParser.parseLeaf(src, length: length, &cur, &nodes, openNodes, &openLastChild, openIsQuote)
            }
            if st != LispStatus.ok {
                return LispParseResult(status: st, nodeCount: cur.nodeCount, firstRoot: cur.firstRoot, errorOffset: cur.pos as u32)
            }
        }
        if cur.depth > 0 {
            let finalSt: u8 = openIsQuote[cur.depth -% 1] == 1 ? LispStatus.danglingQuote : LispStatus.unclosedList
            return LispParseResult(status: finalSt, nodeCount: cur.nodeCount, firstRoot: cur.firstRoot, errorOffset: cur.pos as u32)
        }
        LispParseResult(status: LispStatus.ok, nodeCount: cur.nodeCount, firstRoot: cur.firstRoot, errorOffset: length as u32)
    }

    /// Counts direct children of a `.list` or `.quote` node in `nodes`.
    pub static fun childCount(_ nodes: Span<LispNode>, nodeIndex: u32) -> u32
    spec { effects no_alloc, no_recursion } {
        if (nodeIndex as usize) >= nodes.count {
            return 0
        }
        let root: LispNode = nodes[nodeIndex as usize]
        var cur: u32 = root.firstChild
        var count: u32 = 0
        for _ in 0..nodes.count {
            if cur == LispParser.noneNode || (cur as usize) >= nodes.count {
                break
            }
            count +%= 1
            let nd: LispNode = nodes[cur as usize]
            cur = nd.nextSibling
        }
        count
    }
}

suite "al.std.encoding.lisp — Zero-Alloc Arena Lisp / Scheme / SBPL Parser" {
    test "parses nested Scheme & Apple SBPL forms with comments, regexes, booleans, numbers & quotes" {
        let src: Span<u8> = "; seatbelt\n#| outer #| inner |# end |#\n(allow file-read* (regex #\"^/usr/.*\"#) '(1 #t #x2A))"
        var nodes = Span<LispNode>(stack: 32)
        let r: LispParseResult = LispParser.parse(src, length: src.count, maxDepth: 16, &nodes)
        expect(r.isOk && r.firstRoot == 0 && r.nodeCount == 11)
        let n0: LispNode = nodes[0]
        expect(n0.kind == LispNodeKind.list && LispParser.childCount(nodes, nodeIndex: 0) == 4)
        let n1: LispNode = nodes[n0.firstChild as usize]
        let n2: LispNode = nodes[n1.nextSibling as usize]
        let regexIdx: u32 = n2.nextSibling
        let regexNode: LispNode = nodes[regexIdx as usize]
        expect(regexNode.kind == LispNodeKind.list && LispParser.childCount(nodes, nodeIndex: regexIdx) == 2)
        let rChild0: LispNode = nodes[regexNode.firstChild as usize]
        let regexAtom: LispNode = nodes[rChild0.nextSibling as usize]
        expect(regexAtom.kind == LispNodeKind.regex)
        let quotedIdx: u32 = regexNode.nextSibling
        let quotedNode: LispNode = nodes[quotedIdx as usize]
        expect(quotedNode.kind == LispNodeKind.quote && LispParser.childCount(nodes, nodeIndex: quotedIdx) == 1)
        let quotedListIdx: u32 = quotedNode.firstChild
        let quotedList: LispNode = nodes[quotedListIdx as usize]
        expect(quotedList.kind == LispNodeKind.list && LispParser.childCount(nodes, nodeIndex: quotedListIdx) == 3)
    }

    test "rejects unclosed lists, stray ), dangling quotes, unterminated #| comments & excess depth fail-closed" {
        var nodes = Span<LispNode>(stack: 16)
        let unclosed: Span<u8> = "(define x 1"
        let strayClose: Span<u8> = "(a b))"
        let badQuote: Span<u8> = "(a ')"
        let badComment: Span<u8> = "#| unclosed #| nested |#"
        let deep: Span<u8> = "((((1))))"
        expect(LispParser.parse(unclosed, length: unclosed.count, maxDepth: 8, &nodes).status == LispStatus.unclosedList)
        expect(LispParser.parse(strayClose, length: strayClose.count, maxDepth: 8, &nodes).status == LispStatus.unexpectedClose)
        expect(LispParser.parse(badQuote, length: badQuote.count, maxDepth: 8, &nodes).status == LispStatus.danglingQuote)
        expect(LispParser.parse(badComment, length: badComment.count, maxDepth: 8, &nodes).status == LispStatus.unterminatedLiteral)
        expect(LispParser.parse(deep, length: deep.count, maxDepth: 3, &nodes).status == LispStatus.depthExceeded)
    }
}
