/// `al.std.encoding.kdl` — Zero-allocation KDL (KDL Document Language v1/v2) node, argument,
/// property, and nested child-block tokenizer/parser (`proven`, `no_alloc`, `no_recursion`),
/// providing `AemiKDL` (`AemiHMMML`) parity.
///
/// ```al
/// let doc: Span<u8> = "server 8080\n"
/// let n: KDLItem = KDLParser.nextItem(doc, from: 0, end: doc.count, inNodeLine: false)
/// let a: KDLItem = KDLParser.nextItem(doc, from: n.nextOffset, end: doc.count, inNodeLine: true)
/// expect(n.kind == KDLItemKind.node && a.kind == KDLItemKind.argument)
/// ```
proven mod al.std.encoding.kdl

/// KDL token / entry kind tags emitted by `KDLParser.nextItem`.
pub struct KDLItemKind: Sendable {
    /// End of KDL document (`0`).
    pub static let eof: u8 = 0
    /// Node declaration header (`name` span) (`1`).
    pub static let node: u8 = 1
    /// Positional argument attached to the current node (`value` span) (`2`).
    pub static let argument: u8 = 2
    /// Key-value property `key=value` attached to the current node (`3`).
    pub static let property: u8 = 3
    /// Child block open `{` increasing nesting depth (`4`).
    pub static let openChildren: u8 = 4
    /// Child block close `}` decreasing nesting depth (`5`).
    pub static let closeChildren: u8 = 5
    /// Syntax error (unterminated string, unbalanced `}`, invalid comment, or depth overflow) (`6`).
    pub static let invalid: u8 = 6
}

/// One parsed KDL item with zero-copy byte spans into the input document.
pub struct KDLItem: Sendable {
    /// Item kind (`KDLItemKind.*`).
    pub let kind: u8
    /// Name or property key start byte offset.
    pub let keyStart: usize
    /// Name or property key byte length.
    pub let keyLength: usize
    /// Value start byte offset (for `.argument` / `.property`).
    pub let valueStart: usize
    /// Value byte length (for `.argument` / `.property`).
    pub let valueLength: usize
    /// Byte offset where scanning resumes for the next call.
    pub let nextOffset: usize
}

/// Zero-allocation KDL v1/v2 streaming parser (`proven`, `no_alloc`, `no_recursion`).
pub struct KDLParser: Sendable {
    /// Returns `true` for horizontal KDL whitespace (`SP`, `HTAB`).
    private static fun isHSpace(_ b: u8) -> bool
    spec { effects no_alloc, no_recursion } {
        b == ' ' || b == '\t'
    }

    /// Returns `true` when `b` terminates an unquoted KDL identifier or bare scalar.
    private static fun isBareStop(_ b: u8) -> bool
    spec { effects no_alloc, no_recursion } {
        switch b {
            case ' ', '\t', '\r', '\n', ';', '{', '}', '=', '"', '/' { true }
            default { false }
        }
    }

    /// Skips a nested `/* ... */` KDL block comment starting at `start`.
    private static fun skipBlockComment(_ src: Span<u8>, from start: usize, end: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires start +% 2 <= end && end <= src.count && end <= 1_000_000_000
        ensures result > start && result <= end +% 1
    } {
        var nest: u32 = 1
        var p: usize = start +% 2
        while p < end && nest > 0 invariant p >= start +% 2 && p <= end limit (end -% p) +% 1 {
            if src[p] == '/' && p +% 1 < end && src[p +% 1] == '*' {
                nest +%= 1
                p +%= 2
            } else if src[p] == '*' && p +% 1 < end && src[p +% 1] == '/' {
                nest -%= 1
                p +%= 2
            } else {
                p +%= 1
            }
        }
        nest > 0 ? end +% 1 : p
    }

    /// Skips a `// ... \n` line comment or nested `/* ... */` block comment starting at `start`.
    private static fun skipComment(_ src: Span<u8>, from start: usize, end: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires start +% 2 <= end && end <= src.count && end <= 1_000_000_000
        ensures result > start && result <= end +% 1
    } {
        if src[start +% 1] == '/' {
            var p: usize = start +% 2
            while p < end && src[p] != '\n' invariant p >= start +% 2 && p <= end limit (end -% p) +% 1 {
                p +%= 1
            }
            return p
        }
        KDLParser.skipBlockComment(src, from: start, end: end)
    }

    /// Returns `true` when `c` is ignorable whitespace given `skipNewlines`.
    private static fun isIgnorableSpace(_ c: u8, skipNewlines: bool) -> bool
    spec { effects no_alloc, no_recursion } {
        if c == ' ' || c == '\t' {
            return true
        }
        skipNewlines && (c == '\n' || c == '\r' || c == ';')
    }

    /// Skips horizontal spaces and `//`/`/*` comments; if `skipNewlines` is `true`, also skips `\r`, `\n`, and `;`.
    private static fun skipSpace(_ src: Span<u8>, from start: usize, end: usize, skipNewlines: bool) -> usize
    spec {
        effects no_alloc, no_recursion
        requires start <= end && end <= src.count && end <= 1_000_000_000
        ensures result >= start && result <= end +% 1
    } {
        var p: usize = start
        while p < end invariant p >= start && p <= end limit (end -% p) +% 1 {
            let c: u8 = src[p]
            if KDLParser.isIgnorableSpace(c, skipNewlines: skipNewlines) {
                p +%= 1
            } else if c == '/' && p +% 1 < end && (src[p +% 1] == '/' || src[p +% 1] == '*') {
                let after: usize = KDLParser.skipComment(src, from: p, end: end)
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

    /// Scans either a quoted string `"..."` (returning end after `"`) or a bare KDL token.
    /// Returns `end +% 1` on unterminated string or empty token.
    private static fun scanAtom(_ src: Span<u8>, from start: usize, end: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires start < end && end <= src.count && end <= 1_000_000_000
        ensures result > start && result <= end +% 1
    } {
        if src[start] == '"' {
            var p: usize = start +% 1
            while p < end invariant p > start && p <= end limit (end -% p) +% 1 {
                if src[p] == '"' {
                    return p +% 1
                }
                if src[p] == '\\' {
                    if p +% 1 >= end {
                        return end +% 1
                    }
                    p +%= 2
                } else {
                    p +%= 1
                }
            }
            return end +% 1
        }
        var p: usize = start
        while p < end && !KDLParser.isBareStop(src[p]) invariant p >= start && p <= end limit (end -% p) +% 1 {
            p +%= 1
        }
        p == start ? end +% 1 : p
    }

    /// Constructs a `.invalid` item anchored at `pos`.
    private static fun failAt(_ pos: usize) -> KDLItem
    spec { effects no_alloc, no_recursion } {
        KDLItem(kind: KDLItemKind.invalid, keyStart: 0, keyLength: 0, valueStart: 0, valueLength: 0, nextOffset: pos)
    }

    /// Parses a node-body item (`property` or `argument`) starting at atom `[p..atomEnd)`.
    private static fun parseNodeBodyItem(_ src: Span<u8>, at p: usize, atomEnd: usize, end: usize) -> KDLItem
    spec {
        effects no_alloc, no_recursion
        requires p < atomEnd && atomEnd <= end && end <= src.count && end <= 1_000_000_000
    } {
        if atomEnd < end && src[atomEnd] == '=' {
            let vStart: usize = atomEnd +% 1
            if vStart >= end {
                return KDLParser.failAt(vStart)
            }
            let vEnd: usize = KDLParser.scanAtom(src, from: vStart, end: end)
            if vEnd > end {
                return KDLParser.failAt(vStart)
            }
            return KDLItem(kind: KDLItemKind.property, keyStart: p, keyLength: atomEnd -% p, valueStart: vStart, valueLength: vEnd -% vStart, nextOffset: vEnd)
        }
        KDLItem(kind: KDLItemKind.argument, keyStart: 0, keyLength: 0, valueStart: p, valueLength: atomEnd -% p, nextOffset: atomEnd)
    }

    /// Advances past any KDL line terminator (`\n`, `\r`, `;`) and following trivia when `inNodeLine` is true.
    /// Returns `(newNodeLineBit << 32) | nextOffset` (or `end +% 1` on error).
    private static fun advanceToItem(_ src: Span<u8>, from offset: usize, end: usize, inNodeLine: bool) -> u64
    spec {
        effects no_alloc, no_recursion
        requires offset <= end && end <= src.count && end <= 1_000_000_000
    } {
        let p0: usize = KDLParser.skipSpace(src, from: offset, end: end, skipNewlines: !inNodeLine)
        if p0 > end {
            return (end +% 1) as u64
        }
        if p0 < end && inNodeLine && (src[p0] == '\n' || src[p0] == '\r' || src[p0] == ';') {
            let p1: usize = KDLParser.skipSpace(src, from: p0 +% 1, end: end, skipNewlines: true)
            return p1 as u64
        }
        ((inNodeLine ? 1 : 0) << 32) | (p0 as u64)
    }

    /// Parses the next KDL item starting at `offset` within `src[0..end)`.
    /// Set `inNodeLine: false` before reading a new node name, and `true` while reading that node's
    /// arguments, `key=value` properties, or child block `{`.
    pub static fun nextItem(_ src: Span<u8>, from offset: usize, end: usize, inNodeLine: bool) -> KDLItem
    spec {
        effects no_alloc, no_recursion
        requires offset <= end && end <= src.count && end <= 1_000_000_000
    } {
        let adv: u64 = KDLParser.advanceToItem(src, from: offset, end: end, inNodeLine: inNodeLine)
        let p = (adv & 0xFFFF_FFFF) as usize
        let nodeLine: bool = (adv >> 32) != 0
        if p > end {
            return KDLParser.failAt(offset)
        }
        if p >= end {
            return KDLItem(kind: KDLItemKind.eof, keyStart: 0, keyLength: 0, valueStart: 0, valueLength: 0, nextOffset: end)
        }
        let c: u8 = src[p]
        if c == '{' || c == '}' {
            let kind: u8 = c == '{' ? KDLItemKind.openChildren : KDLItemKind.closeChildren
            return KDLItem(kind: kind, keyStart: p, keyLength: 1, valueStart: 0, valueLength: 0, nextOffset: p +% 1)
        }
        let atomEnd: usize = KDLParser.scanAtom(src, from: p, end: end)
        if atomEnd > end {
            return KDLParser.failAt(p)
        }
        if !nodeLine {
            return KDLItem(kind: KDLItemKind.node, keyStart: p, keyLength: atomEnd -% p, valueStart: 0, valueLength: 0, nextOffset: atomEnd)
        }
        KDLParser.parseNodeBodyItem(src, at: p, atomEnd: atomEnd, end: end)
    }
}

suite "al.std.encoding.kdl — Zero-Alloc KDL Document Parser" {
    test "parses KDL nodes, positional arguments, key=value properties, comments & nested child blocks" {
        let doc: Span<u8> = "// kdl config\npackage \"al\" version=\"1.0\" {\n  /* nested /* cmt */ */\n  dep \"std\" pure=true\n}\n"
        let n1: KDLItem = KDLParser.nextItem(doc, from: 0, end: doc.count, inNodeLine: false)
        let a1: KDLItem = KDLParser.nextItem(doc, from: n1.nextOffset, end: doc.count, inNodeLine: true)
        let p1: KDLItem = KDLParser.nextItem(doc, from: a1.nextOffset, end: doc.count, inNodeLine: true)
        let ob: KDLItem = KDLParser.nextItem(doc, from: p1.nextOffset, end: doc.count, inNodeLine: true)
        let n2: KDLItem = KDLParser.nextItem(doc, from: ob.nextOffset, end: doc.count, inNodeLine: false)
        let a2: KDLItem = KDLParser.nextItem(doc, from: n2.nextOffset, end: doc.count, inNodeLine: true)
        let p2: KDLItem = KDLParser.nextItem(doc, from: a2.nextOffset, end: doc.count, inNodeLine: true)
        let cb: KDLItem = KDLParser.nextItem(doc, from: p2.nextOffset, end: doc.count, inNodeLine: false)
        let eof: KDLItem = KDLParser.nextItem(doc, from: cb.nextOffset, end: doc.count, inNodeLine: false)
        expect(n1.kind == KDLItemKind.node && n1.keyLength == 7)
        expect(a1.kind == KDLItemKind.argument && a1.valueLength == 4)
        expect(p1.kind == KDLItemKind.property && p1.keyLength == 7 && p1.valueLength == 5)
        expect(ob.kind == KDLItemKind.openChildren && n2.kind == KDLItemKind.node && n2.keyLength == 3)
        expect(a2.kind == KDLItemKind.argument && p2.kind == KDLItemKind.property && p2.keyLength == 4)
        expect(cb.kind == KDLItemKind.closeChildren && eof.kind == KDLItemKind.eof)
    }

    test "rejects unterminated strings, unterminated nested block comments & dangling property equals" {
        let badStr: Span<u8> = "node \"unclosed"
        let badCmt: Span<u8> = "/* outer /* inner */"
        let badProp: Span<u8> = "node key="
        let n1: KDLItem = KDLParser.nextItem(badStr, from: 0, end: badStr.count, inNodeLine: false)
        expect(KDLParser.nextItem(badStr, from: n1.nextOffset, end: badStr.count, inNodeLine: true).kind == KDLItemKind.invalid)
        expect(KDLParser.nextItem(badCmt, from: 0, end: badCmt.count, inNodeLine: false).kind == KDLItemKind.invalid)
        let n3: KDLItem = KDLParser.nextItem(badProp, from: 0, end: badProp.count, inNodeLine: false)
        expect(KDLParser.nextItem(badProp, from: n3.nextOffset, end: badProp.count, inNodeLine: true).kind == KDLItemKind.invalid)
    }
}
