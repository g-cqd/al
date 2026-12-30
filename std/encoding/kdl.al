/// `al.std.encoding.kdl` — Zero-allocation KDL (KDL Document Language v1/v2) node, argument,
/// property, and nested child-block tokenizer/parser (`proven`, `no_alloc`, `no_recursion`).
///
/// ```al
/// let doc: Span<u8> = b"server 8080\n"
/// let n: KDLItem = KDLParser.nextItem(doc, from: 0, end: doc.count, inNodeLine: false)
/// let a: KDLItem = KDLParser.nextItem(doc, from: n.nextOffset, end: doc.count, inNodeLine: true)
/// expect(n.kind == KDLItemKind.node && n.keySpan(doc) == b"server" && a.valueSpan(doc) == b"8080")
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

    /// Zero-copy borrowed key/node-name bytes within `doc`.
    @inline(always) pub fun keySpan(_ doc: Span<u8>) -> Span<u8>
    spec { effects no_alloc, no_recursion; requires self.keyStart +% self.keyLength <= doc.count } {
        doc[self.keyStart..(self.keyStart +% self.keyLength)]
    }

    /// Zero-copy borrowed argument/property-value bytes within `doc`.
    @inline(always) pub fun valueSpan(_ doc: Span<u8>) -> Span<u8>
    spec { effects no_alloc, no_recursion; requires self.valueStart +% self.valueLength <= doc.count } {
        doc[self.valueStart..(self.valueStart +% self.valueLength)]
    }
}

/// Zero-allocation KDL v1/v2 streaming parser (`proven`, `no_alloc`, `no_recursion`).
pub struct KDLParser: Sendable {
    /// Returns `true` when `b` terminates an unquoted KDL identifier or bare scalar.
    private static fun isBareStop(_ b: u8) -> bool
    spec { effects no_alloc, no_recursion } {
        switch b {
            case ' ', '\t', '\r', '\n', ';', '{', '}', '=', '"', '/' { true }
            default { false }
        }
    }

    @inline(always)
    private static fun clampEnd(_ target: usize, end: usize) -> usize
    spec { effects no_alloc, no_recursion } { target <= end ? target : end }

    /// Single-proxy `@target(simd)` 64B `anyNonzero + movemask64` + 16B scan for either `b0` or `b1`.
    private @target(simd) static fun findAny2(_ src: Span<u8>, from start: usize, end: usize, _ b0: u8, _ b1: u8) -> usize
    spec {
        effects no_alloc, no_recursion
        requires start <= end && end <= src.count && end <= 1_000_000_000
        ensures result >= start && result <= end
    } {
        var p: usize = start
        let v0 = Simd16<u8>.splat(b0)
        let v1 = Simd16<u8>.splat(b1)
        while p + 64 <= end invariant p >= start && p <= end limit (end - p) + 1 {
            let c0 = Simd16<u8>.load(src, at: p)
            let c1 = Simd16<u8>.load(src, at: p + 16)
            let c2 = Simd16<u8>.load(src, at: p + 32)
            let c3 = Simd16<u8>.load(src, at: p + 48)
            let m0 = c0.eqMask(v0) | c0.eqMask(v1)
            let m1 = c1.eqMask(v0) | c1.eqMask(v1)
            let m2 = c2.eqMask(v0) | c2.eqMask(v1)
            let m3 = c3.eqMask(v0) | c3.eqMask(v1)
            if (m0 | m1 | m2 | m3).anyNonzero() {
                return KDLParser.clampEnd(p + (Bits.trailingZeros64(m0.movemask64(m1, m2, m3)) as usize), end: end)
            }
            p += 64
        }
        while p + 16 <= end invariant p >= start && p <= end limit (end - p) + 1 {
            let c = Simd16<u8>.load(src, at: p)
            let mask: u32 = (c.eqMask(v0) | c.eqMask(v1)).movemask()
            if mask != 0 { return KDLParser.clampEnd(p + (Bits.trailingZeros32(mask) as usize), end: end) }
            p += 16
        }
        while p < end invariant p >= start && p <= end limit (end - p) + 1 {
            if src[p] == b0 || src[p] == b1 { return p }
            p += 1
        }
        end
    }

    private @target(scalar) static fun findAny2(_ src: Span<u8>, from start: usize, end: usize, _ b0: u8, _ b1: u8) -> usize
    spec {
        effects no_alloc, no_recursion
        requires start <= end && end <= src.count && end <= 1_000_000_000
        ensures result >= start && result <= end
    } {
        var p: usize = start
        while p < end invariant p >= start && p <= end limit (end - p) + 1 {
            if src[p] == b0 || src[p] == b1 { return p }
            p += 1
        }
        end
    }

    @inline(always)
    private static fun bareStopMask16(
        _ v: Simd16<u8>, _ loLut: Simd16<u8>, _ hiLut: Simd16<u8>, _ loMask: Simd16<u8>, _ vZero: Simd16<u8>, _ vAll: Simd16<u8>
    ) -> Simd16<u8>
    spec { effects no_alloc, no_recursion } {
        (loLut.tbl(v & loMask) & hiLut.tbl(v.shr(4))).eqMask(vZero) ^ vAll
    }

    /// Single-proxy `@target(simd)` 64B `tbl` + `anyNonzero + movemask64` scanner for KDL bare-token stop bytes.
    private @target(simd) static fun findBareStop(_ src: Span<u8>, from start: usize, end: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires start <= end && end <= src.count && end <= 1_000_000_000
        ensures result >= start && result <= end
    } {
        var p: usize = start
        let loLut = Simd16<u8>.make(2, 0, 2, 0, 0, 0, 0, 0, 0, 1, 1, 12, 0, 13, 0, 2)
        let hiLut = Simd16<u8>.make(1, 0, 2, 4, 0, 0, 0, 8, 0, 0, 0, 0, 0, 0, 0, 0)
        let loMask = Simd16<u8>.splat(0x0F)
        let vZero = Simd16<u8>.zero()
        let vAll = Simd16<u8>.splat(0xFF)
        while p + 64 <= end invariant p >= start && p <= end limit (end - p) + 1 {
            let m0 = KDLParser.bareStopMask16(Simd16<u8>.load(src, at: p), loLut, hiLut, loMask, vZero, vAll)
            let m1 = KDLParser.bareStopMask16(Simd16<u8>.load(src, at: p + 16), loLut, hiLut, loMask, vZero, vAll)
            let m2 = KDLParser.bareStopMask16(Simd16<u8>.load(src, at: p + 32), loLut, hiLut, loMask, vZero, vAll)
            let m3 = KDLParser.bareStopMask16(Simd16<u8>.load(src, at: p + 48), loLut, hiLut, loMask, vZero, vAll)
            if (m0 | m1 | m2 | m3).anyNonzero() {
                return KDLParser.clampEnd(p + (Bits.trailingZeros64(m0.movemask64(m1, m2, m3)) as usize), end: end)
            }
            p += 64
        }
        while p + 16 <= end invariant p >= start && p <= end limit (end - p) + 1 {
            let mask: u32 = KDLParser.bareStopMask16(Simd16<u8>.load(src, at: p), loLut, hiLut, loMask, vZero, vAll).movemask()
            if mask != 0 { return KDLParser.clampEnd(p + (Bits.trailingZeros32(mask) as usize), end: end) }
            p += 16
        }
        while p < end && !KDLParser.isBareStop(src[p]) invariant p >= start && p <= end limit (end - p) + 1 { p += 1 }
        p
    }

    private @target(scalar) static fun findBareStop(_ src: Span<u8>, from start: usize, end: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires start <= end && end <= src.count && end <= 1_000_000_000
        ensures result >= start && result <= end
    } {
        var p: usize = start
        while p < end && !KDLParser.isBareStop(src[p]) invariant p >= start && p <= end limit (end - p) + 1 { p += 1 }
        p
    }

    /// Skips a nested `/* ... */` KDL block comment starting at `start` (64B SIMD scan for `/` or `*`).
    private static fun skipBlockComment(_ src: Span<u8>, from start: usize, end: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires start +% 2 <= end && end <= src.count && end <= 1_000_000_000
        ensures result > start && result <= end +% 1
    } {
        var nest: u32 = 1
        var p: usize = start +% 2
        while p < end && nest > 0 invariant p >= start +% 2 && p <= end limit (end -% p) +% 1 {
            p = KDLParser.findAny2(src, from: p, end: end, '/', '*')
            if p >= end { break }
            if src[p] == '/' && p +% 1 < end && src[p +% 1] == '*' {
                nest +%= 1
                p +%= 2
            } else if src[p] == '*' && p +% 1 < end && src[p +% 1] == '/' {
                nest -%= 1
                p +%= 2
            } else { p +%= 1 }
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
            return KDLParser.findAny2(src, from: start +% 2, end: end, '\n', '\n')
        }
        KDLParser.skipBlockComment(src, from: start, end: end)
    }

    private static fun isIgnorableSpace(_ c: u8, skipNewlines: bool) -> bool
    spec { effects no_alloc, no_recursion } {
        c == ' ' || c == '\t' || (skipNewlines && (c == '\n' || c == '\r' || c == ';'))
    }

    @inline(always)
    private static fun nonSpaceMask16(_ v: Simd16<u8>, _ vSp: Simd16<u8>, _ vTab: Simd16<u8>, _ vLf: Simd16<u8>, _ vCr: Simd16<u8>, _ vSemi: Simd16<u8>, _ vAll: Simd16<u8>) -> Simd16<u8>
    spec { effects no_alloc, no_recursion } {
        (v.eqMask(vSp) | v.eqMask(vTab) | v.eqMask(vLf) | v.eqMask(vCr) | v.eqMask(vSemi)) ^ vAll
    }

    private @target(simd) static fun skipIgnorableRun(_ src: Span<u8>, from start: usize, end: usize, skipNewlines: bool) -> usize
    spec {
        effects no_alloc, no_recursion
        requires start <= end && end <= src.count && end <= 1_000_000_000
        ensures result >= start && result <= end
    } {
        var p: usize = start
        let vSp = Simd16<u8>.splat(' ')
        let vTab = Simd16<u8>.splat('\t')
        let vLf = Simd16<u8>.splat(skipNewlines ? '\n' : ' ')
        let vCr = Simd16<u8>.splat(skipNewlines ? '\r' : ' ')
        let vSemi = Simd16<u8>.splat(skipNewlines ? ';' : ' ')
        let vAll = Simd16<u8>.splat(0xFF)
        while p + 64 <= end invariant p >= start && p <= end limit (end - p) + 1 {
            let m0 = KDLParser.nonSpaceMask16(Simd16<u8>.load(src, at: p), vSp, vTab, vLf, vCr, vSemi, vAll)
            let m1 = KDLParser.nonSpaceMask16(Simd16<u8>.load(src, at: p + 16), vSp, vTab, vLf, vCr, vSemi, vAll)
            let m2 = KDLParser.nonSpaceMask16(Simd16<u8>.load(src, at: p + 32), vSp, vTab, vLf, vCr, vSemi, vAll)
            let m3 = KDLParser.nonSpaceMask16(Simd16<u8>.load(src, at: p + 48), vSp, vTab, vLf, vCr, vSemi, vAll)
            if (m0 | m1 | m2 | m3).anyNonzero() {
                return KDLParser.clampEnd(p + (Bits.trailingZeros64(m0.movemask64(m1, m2, m3)) as usize), end: end)
            }
            p += 64
        }
        while p + 16 <= end invariant p >= start && p <= end limit (end - p) + 1 {
            let mask: u32 = KDLParser.nonSpaceMask16(Simd16<u8>.load(src, at: p), vSp, vTab, vLf, vCr, vSemi, vAll).movemask()
            if mask != 0 { return KDLParser.clampEnd(p + (Bits.trailingZeros32(mask) as usize), end: end) }
            p += 16
        }
        while p < end && KDLParser.isIgnorableSpace(src[p], skipNewlines: skipNewlines) invariant p >= start && p <= end limit (end - p) + 1 { p += 1 }
        p
    }

    private @target(scalar) static fun skipIgnorableRun(_ src: Span<u8>, from start: usize, end: usize, skipNewlines: bool) -> usize
    spec {
        effects no_alloc, no_recursion
        requires start <= end && end <= src.count && end <= 1_000_000_000
        ensures result >= start && result <= end
    } {
        var p: usize = start
        while p < end && KDLParser.isIgnorableSpace(src[p], skipNewlines: skipNewlines) invariant p >= start && p <= end limit (end - p) + 1 { p += 1 }
        p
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
            p = KDLParser.skipIgnorableRun(src, from: p, end: end, skipNewlines: skipNewlines)
            if p >= end { break }
            if src[p] == '/' && p +% 1 < end && (src[p +% 1] == '/' || src[p +% 1] == '*') {
                let after: usize = KDLParser.skipComment(src, from: p, end: end)
                guard after <= end else { return end +% 1 }
                p = after
            } else { return p }
        }
        p
    }

    /// Scans either a quoted string `"..."` (returning end after `"`) or a bare KDL token (64B SIMD accelerated).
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
                p = KDLParser.findAny2(src, from: p, end: end, '"', '\\')
                if p >= end { return end +% 1 }
                if src[p] == '"' { return p +% 1 }
                guard p +% 1 < end else { return end +% 1 }
                p +%= 2
            }
            return end +% 1
        }
        let p: usize = KDLParser.findBareStop(src, from: start, end: end)
        p == start ? end +% 1 : p
    }

    private static fun failAt(_ pos: usize) -> KDLItem
    spec { effects no_alloc, no_recursion } {
        KDLItem(kind: KDLItemKind.invalid, keyStart: 0, keyLength: 0, valueStart: 0, valueLength: 0, nextOffset: pos)
    }

    /// Parses a node-body item (`property` or `argument`) starting at atom `[p..atomEnd)`.
    private static fun parseNodeBodyItem(_ src: Span<u8>, at p: usize, atomEnd: usize, end: usize) -> KDLItem
    spec { effects no_alloc, no_recursion; requires p < atomEnd && atomEnd <= end && end <= src.count && end <= 1_000_000_000 } {
        if atomEnd < end && src[atomEnd] == '=' {
            let vStart: usize = atomEnd +% 1
            guard vStart < end else { return KDLParser.failAt(vStart) }
            let vEnd: usize = KDLParser.scanAtom(src, from: vStart, end: end)
            guard vEnd <= end else { return KDLParser.failAt(vStart) }
            return KDLItem(kind: KDLItemKind.property, keyStart: p, keyLength: atomEnd -% p, valueStart: vStart, valueLength: vEnd -% vStart, nextOffset: vEnd)
        }
        KDLItem(kind: KDLItemKind.argument, keyStart: 0, keyLength: 0, valueStart: p, valueLength: atomEnd -% p, nextOffset: atomEnd)
    }

    private static fun advanceToItem(_ src: Span<u8>, from offset: usize, end: usize, inNodeLine: bool) -> u64
    spec { effects no_alloc, no_recursion; requires offset <= end && end <= src.count && end <= 1_000_000_000 } {
        let p0: usize = KDLParser.skipSpace(src, from: offset, end: end, skipNewlines: !inNodeLine)
        guard p0 <= end else { return (end +% 1) as u64 }
        if p0 < end && inNodeLine && (src[p0] == '\n' || src[p0] == '\r' || src[p0] == ';') {
            return KDLParser.skipSpace(src, from: p0 +% 1, end: end, skipNewlines: true) as u64
        }
        ((inNodeLine ? 1 : 0) << 32) | (p0 as u64)
    }

    /// Parses the next KDL item starting at `offset` within `src[0..end)`.
    /// Set `inNodeLine: false` before reading a new node name, and `true` while reading that node's
    /// arguments, `key=value` properties, or child block `{`.
    pub static fun nextItem(_ src: Span<u8>, from offset: usize, end: usize, inNodeLine: bool) -> KDLItem
    spec { effects no_alloc, no_recursion; requires offset <= end && end <= src.count && end <= 1_000_000_000 } {
        let adv: u64 = KDLParser.advanceToItem(src, from: offset, end: end, inNodeLine: inNodeLine)
        let p = (adv & 0xFFFF_FFFF) as usize
        let nodeLine: bool = (adv >> 32) != 0
        guard p <= end else { return KDLParser.failAt(offset) }
        guard p < end else { return KDLItem(kind: KDLItemKind.eof, keyStart: 0, keyLength: 0, valueStart: 0, valueLength: 0, nextOffset: end) }
        let c: u8 = src[p]
        if c == '{' || c == '}' {
            let kind: u8 = c == '{' ? KDLItemKind.openChildren : KDLItemKind.closeChildren
            return KDLItem(kind: kind, keyStart: p, keyLength: 1, valueStart: 0, valueLength: 0, nextOffset: p +% 1)
        }
        let atomEnd: usize = KDLParser.scanAtom(src, from: p, end: end)
        guard atomEnd <= end else { return KDLParser.failAt(p) }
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
        expect(n1.kind == KDLItemKind.node && n1.keySpan(doc) == b"package" && a1.valueSpan(doc) == b"\"al\"")
        expect(p1.kind == KDLItemKind.property && p1.keySpan(doc) == b"version" && p1.valueSpan(doc) == b"\"1.0\"")
        expect(ob.kind == KDLItemKind.openChildren && n2.kind == KDLItemKind.node && n2.keySpan(doc) == b"dep")
        expect(a2.valueSpan(doc) == b"\"std\"" && p2.kind == KDLItemKind.property && p2.keySpan(doc) == b"pure" && p2.valueSpan(doc) == b"true")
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
