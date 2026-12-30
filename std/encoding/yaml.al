/// Indentation-aware YAML / HMMML line & mapping scanner (`proven`, zero heap).
/// Handles indentation depth, `---`/`...` markers, `- ` sequence items, `key: value` mappings, and `#` comments.
///
/// ```al
/// var out = Span<u8>(stack: 32)
/// let n: usize = YAML.writeMapping(&out, at: 0, depth: 0, "host", "localhost")
/// expect(n == 16 && out[0..n] == b"host: localhost\n")
/// ```
proven mod al.std.encoding.yaml

use al.std.encoding.json.builder
use al.std.text.string
use al.std.text.text_stream

/// Compact diagnostic summary of a `YAML.scanSummary` pass (`Equatable`, `TextOutputStreamable`, `Sendable`, `0`-alloc).
pub struct YAMLParseSummary: Equatable, TextOutputStreamable, Sendable {
    /// `true` iff every line parsed cleanly within `maxEntries` and `maxIndent`.
    pub let valid: bool
    /// Total significant YAML lines (mappings, sequences, scalars) scanned.
    pub let entries: usize
    /// Deepest leading-space indentation observed.
    pub let maxIndentSeen: usize
    /// Number of `---`/`...` document markers observed.
    pub let documents: usize

    /// `TextOutputStreamable`: formats `"YAML(valid=<bool>, entries=<e>, maxIndent=<i>, docs=<d>)"` (`0` allocs).
    pub fun write(to out: inout some TextOutputStream) -> bool
    spec { effects no_alloc, no_recursion } {
        TextStreamFmt.writeText(to: &out, b"YAML(valid=")
            && TextStreamFmt.writeText(to: &out, self.valid ? b"true" : b"false")
            && TextStreamFmt.writeText(to: &out, b", entries=") && TextStreamFmt.writeU64(to: &out, self.entries as u64)
            && TextStreamFmt.writeText(to: &out, b", maxIndent=") && TextStreamFmt.writeU64(to: &out, self.maxIndentSeen as u64)
            && TextStreamFmt.writeText(to: &out, b", docs=") && TextStreamFmt.writeU64(to: &out, self.documents as u64)
            && TextStreamFmt.writeByte(to: &out, ')')
    }

    /// Formats this summary into an owned `String`.
    pub fun toString() -> String {
        var s = String(capacity: 64)
        _ = self.write(to: &s)
        s
    }
}

/// Classification of one non-empty YAML / HMMML line.
pub struct YAMLLineKind: Sendable {
    /// End of input (`0`).
    pub static let eof: u32 = 0
    /// Malformed indentation (tabs) or syntax error (`1`).
    pub static let invalid: u32 = 1
    /// Document marker (`---` or `...`, `2`).
    pub static let documentMarker: u32 = 2
    /// Sequence item `- <value>` (`3`).
    pub static let sequenceItem: u32 = 3
    /// Mapping entry `key: <value>` (`4`).
    pub static let mapping: u32 = 4
    /// Plain scalar line (`5`).
    pub static let scalar: u32 = 5
}

/// Decoded YAML line pointing into the source buffer (zero copy).
pub struct YAMLEntry: Sendable {
    /// Line kind (`YAMLLineKind.*`).
    pub let kind: u32
    /// Leading space indentation count.
    pub let indent: usize
    /// Key start offset (for `mapping`; `0` otherwise).
    pub let keyStart: usize
    /// Key end offset (exclusive).
    pub let keyEnd: usize
    /// Value start offset (empty slice when nested block follows on next line).
    pub let valueStart: usize
    /// Value end offset (exclusive).
    pub let valueEnd: usize
    /// Offset of the next line.
    pub let nextOffset: usize

    /// Zero-copy borrowed key bytes within `doc`.
    @inline(always) pub fun keySpan(_ doc: Span<u8>) -> Span<u8>
    spec { effects no_alloc, no_recursion; requires self.keyStart <= self.keyEnd && self.keyEnd <= doc.count } {
        doc[self.keyStart..self.keyEnd]
    }

    /// Zero-copy borrowed value bytes within `doc`.
    @inline(always) pub fun valueSpan(_ doc: Span<u8>) -> Span<u8>
    spec { effects no_alloc, no_recursion; requires self.valueStart <= self.valueEnd && self.valueEnd <= doc.count } {
        doc[self.valueStart..self.valueEnd]
    }
}

/// YAML / HMMML streaming scanner and emitter (`proven`, zero heap).
pub struct YAML: Sendable {
    private static fun emptyEntry(_ kind: u32, indent: usize, next: usize) -> YAMLEntry
    spec { effects no_alloc, no_recursion } {
        YAMLEntry(kind: kind, indent: indent, keyStart: 0, keyEnd: 0, valueStart: 0, valueEnd: 0, nextOffset: next)
    }

    @inline(always)
    private static fun clampLimit(_ target: usize, limit: usize) -> usize spec { effects no_alloc, no_recursion } { target <= limit ? target : limit }

    @inline(always)
    private static fun stop3Mask16(_ v: Simd16<u8>, _ v0: Simd16<u8>, _ v1: Simd16<u8>, _ v2: Simd16<u8>) -> Simd16<u8>
    spec { effects no_alloc, no_recursion } { v.eqMask(v0) | v.eqMask(v1) | v.eqMask(v2) }

    /// 64B `anyNonzero + movemask64` + 16B scanner stopping at any of 3 bytes (`b0`, `b1`, `b2`).
    private @target(simd) static fun findAny3(_ buf: Span<u8>, from start: usize, end limit: usize, _ b0: u8, _ b1: u8, _ b2: u8) -> usize
    spec { effects no_alloc, no_recursion; requires start <= limit && limit <= buf.count && buf.count <= 1_000_000_000; ensures result >= start && result <= limit } {
        var p: usize = start
        let v0 = Simd16<u8>.splat(b0)
        let v1 = Simd16<u8>.splat(b1)
        let v2 = Simd16<u8>.splat(b2)
        while p + 64 <= limit invariant p >= start && p <= limit limit limit - p + 1 {
            let m0 = YAML.stop3Mask16(Simd16<u8>.load(buf, at: p), v0, v1, v2)
            let m1 = YAML.stop3Mask16(Simd16<u8>.load(buf, at: p + 16), v0, v1, v2)
            let m2 = YAML.stop3Mask16(Simd16<u8>.load(buf, at: p + 32), v0, v1, v2)
            let m3 = YAML.stop3Mask16(Simd16<u8>.load(buf, at: p + 48), v0, v1, v2)
            if (m0 | m1 | m2 | m3).anyNonzero() { return YAML.clampLimit(p + (Bits.trailingZeros64(m0.movemask64(m1, m2, m3)) as usize), limit: limit) }
            p += 64
        }
        while p + 16 <= limit invariant p >= start && p <= limit limit limit - p + 1 {
            let mask: u32 = YAML.stop3Mask16(Simd16<u8>.load(buf, at: p), v0, v1, v2).movemask()
            if mask != 0 { return YAML.clampLimit(p + (Bits.trailingZeros32(mask) as usize), limit: limit) }
            p += 16
        }
        while p < limit invariant p >= start && p <= limit limit limit - p + 1 {
            let c: u8 = buf[p]
            if c == b0 || c == b1 || c == b2 { return p }
            p += 1
        }
        limit
    }

    private @target(scalar) static fun findAny3(_ buf: Span<u8>, from start: usize, end limit: usize, _ b0: u8, _ b1: u8, _ b2: u8) -> usize
    spec { effects no_alloc, no_recursion; requires start <= limit && limit <= buf.count && buf.count <= 1_000_000_000; ensures result >= start && result <= limit } {
        var p: usize = start
        while p < limit invariant p >= start && p <= limit limit limit - p + 1 {
            let c: u8 = buf[p]
            if c == b0 || c == b1 || c == b2 { return p }
            p += 1
        }
        limit
    }

    /// 64B `anyNonzero + movemask64` + 16B scan for `'\n'`.
    @inline(always)
    private static fun lineEnd(_ buf: Span<u8>, from start: usize, end limit: usize) -> usize
    spec { effects no_alloc, no_recursion; requires start <= limit && limit <= buf.count && buf.count <= 1_000_000_000; ensures result >= start && result <= limit } {
        YAML.findAny3(buf, from: start, end: limit, '\n', '\n', '\n')
    }

    private static fun trimRight(_ buf: Span<u8>, start: usize, end limit: usize) -> usize
    spec { effects no_alloc, no_recursion; requires start <= limit && limit <= buf.count && buf.count <= 1_000_000_000; ensures result >= start && result <= limit } {
        var e: usize = limit
        while e > start && (buf[e - 1] == ' ' || buf[e - 1] == '\t' || buf[e - 1] == '\r') invariant e >= start && e <= limit limit e - start + 1 { e -= 1 }
        e
    }

    private static fun stepQuote(_ buf: Span<u8>, p: usize, limit: usize, inQ: inout u8) -> usize
    spec { effects no_alloc, no_recursion; requires p < limit && limit <= buf.count; ensures result > p && result <= limit } {
        let c: u8 = buf[p]
        if inQ == 0 {
            if c == '"' || c == '\'' { inQ = c }
            return p + 1
        }
        if inQ == '"' && c == '\\' && p + 1 < limit { return p + 2 }
        if c == inQ { inQ = 0 }
        p + 1
    }

    private static fun stripComment(_ buf: Span<u8>, from start: usize, end limit: usize) -> usize
    spec { effects no_alloc, no_recursion; requires start <= limit && limit <= buf.count && buf.count <= 1_000_000_000; ensures result >= start && result <= limit } {
        var p: usize = start
        var inQ: u8 = 0
        while p < limit invariant p >= start && p <= limit limit limit - p + 1 {
            if inQ == 0 {
                p = YAML.findAny3(buf, from: p, end: limit, '#', '"', '\'')
                if p >= limit { break }
                if buf[p] == '#' && (p == start || buf[p - 1] == ' ' || buf[p - 1] == '\t') { return YAML.trimRight(buf, start: start, end: p) }
            }
            p = YAML.stepQuote(buf, p: p, limit: limit, &inQ)
        }
        YAML.trimRight(buf, start: start, end: limit)
    }

    private static fun findMappingColon(_ buf: Span<u8>, from start: usize, end limit: usize) -> usize
    spec { effects no_alloc, no_recursion; requires start <= limit && limit <= buf.count && buf.count <= 1_000_000_000; ensures result >= start && result <= limit } {
        var p: usize = start
        var inQ: u8 = 0
        while p < limit invariant p >= start && p <= limit limit limit - p + 1 {
            if inQ == 0 {
                p = YAML.findAny3(buf, from: p, end: limit, ':', '"', '\'')
                if p >= limit { break }
                if buf[p] == ':' && (p + 1 == limit || buf[p + 1] == ' ' || buf[p + 1] == '\t') { return p }
            }
            p = YAML.stepQuote(buf, p: p, limit: limit, &inQ)
        }
        limit
    }

    /// 64B `anyNonzero + movemask64` + 16B space skipper (`' '`, plus `'\t'` when `allowTab`).
    private @target(simd) static fun skipSpaces(_ buf: Span<u8>, from start: usize, end limit: usize, allowTab: bool) -> usize
    spec { effects no_alloc, no_recursion; requires start <= limit && limit <= buf.count && buf.count <= 1_000_000_000; ensures result >= start && result <= limit } {
        var p: usize = start
        let vSp = Simd16<u8>.splat(' ')
        let vAlt = Simd16<u8>.splat(allowTab ? '\t' : ' ')
        let vAll = Simd16<u8>.splat(0xFF)
        while p + 64 <= limit invariant p >= start && p <= limit limit limit - p + 1 {
            let m0 = (Simd16<u8>.load(buf, at: p).eqMask(vSp) | Simd16<u8>.load(buf, at: p).eqMask(vAlt)) ^ vAll
            let m1 = (Simd16<u8>.load(buf, at: p + 16).eqMask(vSp) | Simd16<u8>.load(buf, at: p + 16).eqMask(vAlt)) ^ vAll
            let m2 = (Simd16<u8>.load(buf, at: p + 32).eqMask(vSp) | Simd16<u8>.load(buf, at: p + 32).eqMask(vAlt)) ^ vAll
            let m3 = (Simd16<u8>.load(buf, at: p + 48).eqMask(vSp) | Simd16<u8>.load(buf, at: p + 48).eqMask(vAlt)) ^ vAll
            if (m0 | m1 | m2 | m3).anyNonzero() { return YAML.clampLimit(p + (Bits.trailingZeros64(m0.movemask64(m1, m2, m3)) as usize), limit: limit) }
            p += 64
        }
        while p + 16 <= limit invariant p >= start && p <= limit limit limit - p + 1 {
            let v = Simd16<u8>.load(buf, at: p)
            let mask: u32 = ((v.eqMask(vSp) | v.eqMask(vAlt)) ^ vAll).movemask()
            if mask != 0 { return YAML.clampLimit(p + (Bits.trailingZeros32(mask) as usize), limit: limit) }
            p += 16
        }
        while p < limit && (buf[p] == ' ' || (allowTab && buf[p] == '\t')) invariant p >= start && p <= limit limit limit - p + 1 { p += 1 }
        p
    }

    private @target(scalar) static fun skipSpaces(_ buf: Span<u8>, from start: usize, end limit: usize, allowTab: bool) -> usize
    spec { effects no_alloc, no_recursion; requires start <= limit && limit <= buf.count && buf.count <= 1_000_000_000; ensures result >= start && result <= limit } {
        var p: usize = start
        while p < limit && (buf[p] == ' ' || (allowTab && buf[p] == '\t')) invariant p >= start && p <= limit limit limit - p + 1 { p += 1 }
        p
    }

    @inline(always)
    private static fun ctrlOrQuoteMask16(_ v: Simd16<u8>, _ vQ: Simd16<u8>, _ vSq: Simd16<u8>, _ vE0: Simd16<u8>, _ vZero: Simd16<u8>) -> Simd16<u8>
    spec { effects no_alloc, no_recursion } { v.eqMask(vQ) | v.eqMask(vSq) | (v & vE0).eqMask(vZero) }

    /// Fast 64B `anyNonzero + movemask64` plain-byte skip for `hasUnclosedQuoteOrControl` (stops at `"`, `'`, or `< 0x20`).
    private @target(simd) static fun skipCleanLine(_ buf: Span<u8>, from start: usize, end limit: usize) -> usize
    spec { effects no_alloc, no_recursion; requires start <= limit && limit <= buf.count && buf.count <= 1_000_000_000; ensures result >= start && result <= limit } {
        var p: usize = start
        let vQ = Simd16<u8>.splat('"')
        let vSq = Simd16<u8>.splat('\'')
        let vE0 = Simd16<u8>.splat(0xE0)
        let vZero = Simd16<u8>.zero()
        while p + 64 <= limit invariant p >= start && p <= limit limit limit - p + 1 {
            let m0 = YAML.ctrlOrQuoteMask16(Simd16<u8>.load(buf, at: p), vQ, vSq, vE0, vZero)
            let m1 = YAML.ctrlOrQuoteMask16(Simd16<u8>.load(buf, at: p + 16), vQ, vSq, vE0, vZero)
            let m2 = YAML.ctrlOrQuoteMask16(Simd16<u8>.load(buf, at: p + 32), vQ, vSq, vE0, vZero)
            let m3 = YAML.ctrlOrQuoteMask16(Simd16<u8>.load(buf, at: p + 48), vQ, vSq, vE0, vZero)
            if (m0 | m1 | m2 | m3).anyNonzero() { return YAML.clampLimit(p + (Bits.trailingZeros64(m0.movemask64(m1, m2, m3)) as usize), limit: limit) }
            p += 64
        }
        while p + 16 <= limit invariant p >= start && p <= limit limit limit - p + 1 {
            let mask: u32 = YAML.ctrlOrQuoteMask16(Simd16<u8>.load(buf, at: p), vQ, vSq, vE0, vZero).movemask()
            if mask != 0 { return YAML.clampLimit(p + (Bits.trailingZeros32(mask) as usize), limit: limit) }
            p += 16
        }
        p
    }

    private @target(scalar) static fun skipCleanLine(_ buf: Span<u8>, from start: usize, end limit: usize) -> usize
    spec { effects no_alloc, no_recursion; requires start <= limit && limit <= buf.count && buf.count <= 1_000_000_000; ensures result >= start && result <= limit } { start }

    private static fun hasUnclosedQuoteOrControl(_ buf: Span<u8>, from start: usize, end limit: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires start <= limit && limit <= buf.count && buf.count <= 1_000_000_000
    } {
        var p: usize = start
        var inQ: u8 = 0
        while p < limit invariant p >= start && p <= limit limit limit - p + 1 {
            if inQ == 0 {
                p = YAML.skipCleanLine(buf, from: p, end: limit)
                if p >= limit { break }
            }
            let c: u8 = buf[p]
            if (c < 32 && c != '\t' && c != '\r') || (inQ == '"' && c == '\\' && p + 1 >= limit) { return true }
            p = YAML.stepQuote(buf, p: p, limit: limit, &inQ)
        }
        inQ != 0
    }

    private static fun isSafeYamlKey(_ key: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion } {
        guard key.count > 0 else { return false }
        for i in 0..key.count {
            let c: u8 = key[i]
            let ok: bool = (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') || c == '_' || c == '-' || c == '.'
            if !ok { return false }
        }
        true
    }

    @inline(always)
    private static fun badCtrlMask16(_ v: Simd16<u8>, _ vE0: Simd16<u8>, _ vZero: Simd16<u8>, _ vTab: Simd16<u8>, _ vAll: Simd16<u8>) -> Simd16<u8>
    spec { effects no_alloc, no_recursion } { (v & vE0).eqMask(vZero) & (v.eqMask(vTab) ^ vAll) }

    private @target(simd) static fun hasLineBreakOrControl(_ value: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion; requires value.count <= 1_000_000_000 } {
        let count: usize = value.count
        let vE0 = Simd16<u8>.splat(0xE0)
        let vZero = Simd16<u8>.zero()
        let vTab = Simd16<u8>.splat('\t')
        let vAll = Simd16<u8>.splat(0xFF)
        var i: usize = 0
        while i + 64 <= count invariant i <= count limit count - i {
            let m0 = YAML.badCtrlMask16(Simd16<u8>.load(value, at: i), vE0, vZero, vTab, vAll)
            let m1 = YAML.badCtrlMask16(Simd16<u8>.load(value, at: i + 16), vE0, vZero, vTab, vAll)
            let m2 = YAML.badCtrlMask16(Simd16<u8>.load(value, at: i + 32), vE0, vZero, vTab, vAll)
            let m3 = YAML.badCtrlMask16(Simd16<u8>.load(value, at: i + 48), vE0, vZero, vTab, vAll)
            if (m0 | m1 | m2 | m3).anyNonzero() { return true }
            i += 64
        }
        while i + 16 <= count invariant i <= count limit count - i {
            if YAML.badCtrlMask16(Simd16<u8>.load(value, at: i), vE0, vZero, vTab, vAll).anyNonzero() { return true }
            i += 16
        }
        while i < count invariant i <= count limit 16 {
            if value[i] < 32 && value[i] != '\t' { return true }
            i += 1
        }
        false
    }

    private @target(scalar) static fun hasLineBreakOrControl(_ value: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion; requires value.count <= 1_000_000_000 } {
        for i in 0..value.count { if value[i] < 32 && value[i] != '\t' { return true } }
        false
    }

    private static fun isDocMarker(_ slice: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion } {
        switch slice {
            case b"---", b"..." { true }
            default { false }
        }
    }

    private static fun classifyLine(_ buf: Span<u8>, start: usize, end: usize, indent: usize, nextLine: usize) -> YAMLEntry
    spec {
        effects no_alloc, no_recursion
        requires start < end && end <= buf.count && buf.count <= 1_000_000_000
    } {
        if YAML.hasUnclosedQuoteOrControl(buf, from: start, end: end) {
            return YAML.emptyEntry(YAMLLineKind.invalid, indent: indent, next: nextLine)
        }
        if indent == 0 && end - start == 3 && YAML.isDocMarker(buf[start..end]) {
            return YAML.emptyEntry(YAMLLineKind.documentMarker, indent: 0, next: nextLine)
        }
        if buf[start] == '-' && (start + 1 == end || buf[start + 1] == ' ') {
            let vs: usize = YAML.skipSpaces(buf, from: start + 1, end: end, allowTab: false)
            return YAMLEntry(kind: YAMLLineKind.sequenceItem, indent: indent, keyStart: 0, keyEnd: 0, valueStart: vs, valueEnd: end, nextOffset: nextLine)
        }
        let colon: usize = YAML.findMappingColon(buf, from: start, end: end)
        if colon < end {
            let ke: usize = YAML.trimRight(buf, start: start, end: colon)
            let vs: usize = YAML.skipSpaces(buf, from: colon + 1, end: end, allowTab: true)
            return YAMLEntry(kind: YAMLLineKind.mapping, indent: indent, keyStart: start, keyEnd: ke, valueStart: vs, valueEnd: end, nextOffset: nextLine)
        }
        YAMLEntry(kind: YAMLLineKind.scalar, indent: indent, keyStart: 0, keyEnd: 0, valueStart: start, valueEnd: end, nextOffset: nextLine)
    }

    /// Scans the next significant YAML / HMMML line from `buf[from..end)`.
    /// Rejects leading tab indentation (`YAMLLineKind.invalid`, per YAML 1.2 §6.1).
    pub static fun nextEntry(_ buf: Span<u8>, from start: usize, end limit: usize) -> YAMLEntry
    spec {
        effects no_alloc, no_recursion
        requires start <= limit && limit <= buf.count && buf.count <= 1_000_000_000
    } {
        var p: usize = start
        while p < limit invariant p >= start && p <= limit limit limit - p + 1 {
            let eol: usize = YAML.lineEnd(buf, from: p, end: limit)
            let nextLine: usize = eol < limit ? (eol + 1) : limit
            let s: usize = YAML.skipSpaces(buf, from: p, end: eol, allowTab: false)
            if s < eol && buf[s] == '\t' {
                return YAML.emptyEntry(YAMLLineKind.invalid, indent: s - p, next: nextLine)
            }
            let e: usize = YAML.stripComment(buf, from: s, end: eol)
            if s < e { return YAML.classifyLine(buf, start: s, end: e, indent: s - p, nextLine: nextLine) }
            p = nextLine
        }
        YAML.emptyEntry(YAMLLineKind.eof, indent: 0, next: limit)
    }

    /// Scans an entire YAML document zero-alloc with configurable DoS-safe `maxEntries` (default `100_000`, cap `1_000_000`)
    /// and `maxIndent` (default `256`, cap `1_024`). Fails closed on tab indentation, unclosed quotes, or exceeded caps.
    pub static fun scanSummary(_ doc: Span<u8>, maxEntries: usize = 100_000, maxIndent: usize = 256) -> YAMLParseSummary
    spec {
        effects no_alloc, no_recursion
        requires doc.count <= 1_000_000_000 && maxEntries <= 1_000_000 && maxIndent <= 1_024
    } {
        var pos: usize = 0
        var entries: usize = 0
        var maxInd: usize = 0
        var docs: usize = 0
        var steps: usize = 0
        while pos < doc.count && steps <= maxEntries invariant pos <= doc.count && steps <= maxEntries + 1 limit maxEntries + 2 {
            let e: YAMLEntry = YAML.nextEntry(doc, from: pos, end: doc.count)
            if e.kind == YAMLLineKind.eof { return YAMLParseSummary(valid: true, entries: entries, maxIndentSeen: maxInd, documents: docs) }
            if e.kind == YAMLLineKind.invalid || e.indent > maxIndent || e.nextOffset <= pos || e.nextOffset > doc.count || steps == maxEntries {
                return YAMLParseSummary(valid: false, entries: entries, maxIndentSeen: maxInd, documents: docs)
            }
            if e.indent > maxInd { maxInd = e.indent }
            if e.kind == YAMLLineKind.documentMarker { docs += 1 } else { entries += 1 }
            pos = e.nextOffset
            steps += 1
        }
        YAMLParseSummary(valid: pos >= doc.count, entries: entries, maxIndentSeen: maxInd, documents: docs)
    }

    /// Writes `<indent>key: value\n` into `out[at..)`; rejects unsafe keys or control/newline injection returning `out.count + 1`.
    pub static fun writeMapping(out: inout Span<u8>, at cursor: usize, depth: usize, _ key: Span<u8>, _ value: Span<u8>) -> usize
    spec {
        effects no_alloc, no_recursion
        requires depth <= 1_024 && cursor <= out.count + 1 && out.count <= 1_000_000_000
        requires key.count <= 1_000_000_000 && value.count <= 1_000_000_000
        ensures result <= out.count + 1
    } {
        guard YAML.isSafeYamlKey(key), !YAML.hasLineBreakOrControl(value) else { return out.count + 1 }
        var o: usize = JSONBuilder.indent(&out, at: cursor, depth: depth)
        o = JSONBuilder.raw(&out, at: o, key)
        o = JSONBuilder.raw(&out, at: o, b": ")
        o = JSONBuilder.raw(&out, at: o, value)
        JSONBuilder.byte(&out, at: o, '\n')
    }
}

test "YAML parses document markers, indented mappings, sequence items, comments and rejects tab indentation" {
    let doc: Span<u8> = """
        ---
        server:
          port: 8080 # web
          hosts:
            - 127.0.0.1
        ...
        """
    let e1: YAMLEntry = YAML.nextEntry(doc, from: 0, end: doc.count)
    let e2: YAMLEntry = YAML.nextEntry(doc, from: e1.nextOffset, end: doc.count)
    let e3: YAMLEntry = YAML.nextEntry(doc, from: e2.nextOffset, end: doc.count)
    let e4: YAMLEntry = YAML.nextEntry(doc, from: e3.nextOffset, end: doc.count)
    let e5: YAMLEntry = YAML.nextEntry(doc, from: e4.nextOffset, end: doc.count)
    let e6: YAMLEntry = YAML.nextEntry(doc, from: e5.nextOffset, end: doc.count)
    let tabBad: Span<u8> = "\tkey: 1\n"
    let bad: YAMLEntry = YAML.nextEntry(tabBad, from: 0, end: tabBad.count)
    var out = Span<u8>(stack: 64)
    let w: usize = YAML.writeMapping(&out, at: 0, depth: 1, b"port", b"8080")
    expect(e1.kind == YAMLLineKind.documentMarker && e6.kind == YAMLLineKind.documentMarker)
    expect(e2.kind == YAMLLineKind.mapping && e2.indent == 0 && e2.valueStart == e2.valueEnd)
    expect(e3.kind == YAMLLineKind.mapping && e3.indent == 2 && e3.valueSpan(doc) == b"8080")
    expect(e5.kind == YAMLLineKind.sequenceItem && e5.indent == 4 && e5.valueSpan(doc) == b"127.0.0.1")
    expect(bad.kind == YAMLLineKind.invalid && w == 13 && out[0..w] == b"  port: 8080\n")
}

test "YAML handles comment-only EOF cleanly & writeMapping fails closed on tiny buffer" {
    let onlyComments: Span<u8> = "# header\n   # indented\n\n"
    expect(YAML.nextEntry(onlyComments, from: 0, end: onlyComments.count).kind == YAMLLineKind.eof)
    var tiny = Span<u8>(stack: 4)
    expect(YAML.writeMapping(&tiny, at: 0, depth: 1, b"host", b"localhost") > tiny.count)
    let unclosed: Span<u8> = "key: \"unterminated\n"
    expect(YAML.nextEntry(unclosed, from: 0, end: unclosed.count).kind == YAMLLineKind.invalid)
    var out = Span<u8>(stack: 64)
    expect(YAML.writeMapping(&out, at: 0, depth: 0, b"k", b"v\nevil: true") > out.count)
    expect(YAML.writeMapping(&out, at: 0, depth: 0, b"bad:key", b"v") > out.count)
}
