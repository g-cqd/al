/// TOML v1.0 line/entry scanner & emitter (port of `AemiSerialization` TOML support).
/// Proven, zero-heap scanner accelerated with `Simd16<u8>` newline, comment, quote, and nibble-LUT delimiter scanning
/// for `[section]`, `[[array]]`, `key = value`, comments (`#`), and quoted/bare keys.
///
/// ```al
/// let doc: Span<u8> = "[pkg]\nname = \"al\"\n"
/// let s: TOMLEntry = TOML.nextEntry(doc, from: 0, end: doc.count)
/// let kv: TOMLEntry = TOML.nextEntry(doc, from: s.nextOffset, end: doc.count)
/// expect(s.kind == TOMLLineKind.table && kv.kind == TOMLLineKind.keyValue)
/// ```
proven mod al.std.encoding.toml

use al.std.encoding.json.builder
use al.std.text.string
use al.std.text.substring
use al.std.text.text_stream
use al.std.text.utf8

/// Compact diagnostic summary of a `TOML.scanSummary` pass (`Equatable`, `TextOutputStreamable`, `Sendable`, `0`-alloc).
pub struct TOMLParseSummary: Equatable, TextOutputStreamable, Sendable {
    /// `true` iff every line parsed cleanly within `maxEntries`.
    pub let valid: bool
    /// Number of `[table]` and `[[array]]` headers scanned.
    pub let tables: usize
    /// Number of `key = value` entries scanned.
    pub let entries: usize
    /// Total source bytes scanned.
    pub let bytesScanned: usize
    /// `TextOutputStreamable`: formats `"TOML(valid=<bool>, tables=<t>, entries=<e>, bytes=<b>)"` (`0` allocs).
    pub fun write(to out: inout some TextOutputStream) -> bool spec { effects no_alloc, no_recursion } {
        TextStreamFmt.writeText(to: &out, b"TOML(valid=")
            && TextStreamFmt.writeText(to: &out, self.valid ? b"true" : b"false")
            && TextStreamFmt.writeText(to: &out, b", tables=") && TextStreamFmt.writeU64(to: &out, self.tables as u64)
            && TextStreamFmt.writeText(to: &out, b", entries=") && TextStreamFmt.writeU64(to: &out, self.entries as u64)
            && TextStreamFmt.writeText(to: &out, b", bytes=") && TextStreamFmt.writeU64(to: &out, self.bytesScanned as u64)
            && TextStreamFmt.writeByte(to: &out, ')')
    }
    /// Formats this summary into an owned `String`.
    pub fun toString() -> String { var s = String(capacity: 64)
        _ = self.write(to: &s)
        s }
}

/// Classification of one non-empty TOML line.
pub struct TOMLLineKind: Sendable {
    /// End of input (`0`).
    pub static let eof: u32 = 0
    /// Malformed line (`1`).
    pub static let invalid: u32 = 1
    /// Table header `[table.name]` (`2`).
    pub static let table: u32 = 2
    /// Array-of-tables header `[[table.name]]` (`3`).
    pub static let arrayTable: u32 = 3
    /// Key-value assignment `key = value` (`4`).
    pub static let keyValue: u32 = 4
}

/// Decoded TOML line pointing directly into the source buffer (zero copy).
pub struct TOMLEntry: Sendable {
    /// Line classification (`TOMLLineKind.*`).
    pub let kind: u32
    /// Start byte offset of key or table name.
    pub let keyStart: usize
    /// End byte offset (exclusive) of key or table name.
    pub let keyEnd: usize
    /// Start byte offset of value (for `keyValue`; `0` otherwise).
    pub let valueStart: usize
    /// End byte offset (exclusive) of value (with trailing comment/whitespace stripped).
    pub let valueEnd: usize
    /// Start byte offset of the next line.
    pub let nextOffset: usize
}

/// Register-resident 16-byte SIMD delimiter window for `parseKeyValueLine`.
private struct TOMLSimdWindow: Sendable {
    var base: usize
    var end: usize
    var mask: u32
}

/// TOML v1.0 streaming line parser and writer (`proven`, zero heap, `Simd16<u8>`-accelerated).
pub struct TOML: Sendable {
    private static fun emptyEntry(_ kind: u32, next: usize) -> TOMLEntry spec { effects no_alloc, no_recursion } {
        TOMLEntry(kind: kind, keyStart: 0, keyEnd: 0, valueStart: 0, valueEnd: 0, nextOffset: next)
    }

    @inline(always)
    private static fun skipWS(_ buf: Span<u8>, from start: usize, end limit: usize) -> usize
    spec { effects no_alloc, no_recursion; requires start <= limit && limit <= buf.count && buf.count <= 1_000_000_000; ensures result >= start && result <= limit } {
        var p: usize = start
        while p < limit && (buf[p] == ' ' || buf[p] == '\t') invariant p >= start && p <= limit limit limit - p + 1 { p += 1 }
        p
    }

    @inline(always)
    private static fun trimRightWS(_ buf: Span<u8>, start: usize, end limit: usize) -> usize
    spec { effects no_alloc, no_recursion; requires start <= limit && limit <= buf.count && buf.count <= 1_000_000_000; ensures result >= start && result <= limit } {
        var e: usize = limit
        while e > start && (buf[e - 1] == ' ' || buf[e - 1] == '\t' || buf[e - 1] == '\r') invariant e >= start && e <= limit limit e - start + 1 { e -= 1 }
        e
    }

    @inline(always)
    private static fun clampLimit(_ target: usize, limit: usize) -> usize spec { effects no_alloc, no_recursion } { target <= limit ? target : limit }

    /// SIMD 64B `anyNonzero + movemask64` + 16B scan for `\n` (fast comment & end-of-line skipping).
    @inline(always)
    private static fun lineEnd(_ buf: Span<u8>, from start: usize, end limit: usize) -> usize
    spec { effects no_alloc, no_recursion; requires start <= limit && limit <= buf.count && buf.count <= 1_000_000_000; ensures result >= start && result <= limit } {
        var p: usize = start
        let vLf = Simd16<u8>.splat('\n')
        while p + 64 <= limit invariant p >= start && p <= limit limit limit - p + 1 {
            let m0 = Simd16<u8>.load(buf, at: p).eqMask(vLf)
            let m1 = Simd16<u8>.load(buf, at: p + 16).eqMask(vLf)
            let m2 = Simd16<u8>.load(buf, at: p + 32).eqMask(vLf)
            let m3 = Simd16<u8>.load(buf, at: p + 48).eqMask(vLf)
            if (m0 | m1 | m2 | m3).anyNonzero() { return TOML.clampLimit(p + (Bits.trailingZeros64(m0.movemask64(m1, m2, m3)) as usize), limit: limit) }
            p += 64
        }
        while p + 16 <= limit invariant p >= start && p <= limit limit limit - p + 1 {
            let mask: u32 = Simd16<u8>.load(buf, at: p).eqMask(vLf).movemask()
            if mask != 0 { return TOML.clampLimit(p + (Bits.trailingZeros32(mask) as usize), limit: limit) }
            p += 16
        }
        while p < limit && buf[p] != '\n' invariant p >= start && p <= limit limit limit - p + 1 { p += 1 }
        p
    }

    private static fun stripComment(_ buf: Span<u8>, from start: usize, end limit: usize) -> usize
    spec { effects no_alloc, no_recursion; requires start <= limit && limit <= buf.count && buf.count <= 1_000_000_000; ensures result >= start && result <= limit } {
        var p: usize = start
        var inQuote: u8 = 0
        while p < limit invariant p >= start && p <= limit limit limit - p + 1 {
            let c: u8 = buf[p]
            if inQuote == 0 {
                if c == '#' { return TOML.trimRightWS(buf, start: start, end: p) }
                if c == '"' || c == '\'' { inQuote = c }
                p += 1
            } else if inQuote == '"' && c == '\\' && p + 1 < limit { p += 2 }
            else {
                if c == inQuote { inQuote = 0 }
                p += 1
            }
        }
        TOML.trimRightWS(buf, start: start, end: limit)
    }

    @inline(always)
    private static fun isBareKeyChar(_ c: u8) -> bool spec { effects no_alloc, no_recursion } {
        (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') || c == '_' || c == '-'
    }

    private static fun isValidKeyPath(_ buf: Span<u8>, start: usize, end: usize) -> bool
    spec { effects no_alloc, no_recursion; requires start <= end && end <= buf.count && buf.count <= 1_000_000_000 } {
        var p: usize = TOML.skipWS(buf, from: start, end: end)
        if p >= end { return false }
        while p < end invariant p >= start && p <= end limit end - p + 1 {
            let c: u8 = buf[p]
            if TOML.isQuoteByte(c) {
                let qp: usize = TOML.skipQuoted(buf, from: p + 1, limit: end, quote: c)
                if qp > end { return false }
                p = qp
            } else if TOML.isBareKeyChar(c) {
                while p < end && TOML.isBareKeyChar(buf[p]) invariant p >= start && p <= end limit end - p + 1 { p += 1 }
            } else { return false }
            p = TOML.skipWS(buf, from: p, end: end)
            if p >= end { return true }
            if buf[p] != '.' { return false }
            p = TOML.skipWS(buf, from: p + 1, end: end)
            if p >= end { return false }
        }
        false
    }

    private static fun parseTableHeader(_ buf: Span<u8>, start: usize, end: usize, nextLine: usize) -> TOMLEntry
    spec { effects no_alloc, no_recursion; requires start < end && end <= buf.count && buf.count <= 1_000_000_000 } {
        let isArray: bool = start + 1 < end && buf[start + 1] == '['
        let openLen: usize = isArray ? 2 : 1
        if end < start + openLen * 2 || buf[end - 1] != ']' { return TOML.emptyEntry(TOMLLineKind.invalid, next: nextLine) }
        if isArray && buf[end - 2] != ']' { return TOML.emptyEntry(TOMLLineKind.invalid, next: nextLine) }
        let ks: usize = TOML.skipWS(buf, from: start + openLen, end: end - openLen)
        let ke: usize = TOML.trimRightWS(buf, start: ks, end: end - openLen)
        if ks >= ke || !TOML.isValidKeyPath(buf, start: ks, end: ke) { return TOML.emptyEntry(TOMLLineKind.invalid, next: nextLine) }
        TOMLEntry(kind: isArray ? TOMLLineKind.arrayTable : TOMLLineKind.table, keyStart: ks, keyEnd: ke, valueStart: 0, valueEnd: 0, nextOffset: nextLine)
    }

    @inline(always)
    private static fun bracketDelta(_ c: u8) -> i32 spec { effects no_alloc, no_recursion } { c == '[' ? 1 : (c == ']' ? -1 : 0) }
    @inline(always)
    private static fun braceDelta(_ c: u8) -> i32 spec { effects no_alloc, no_recursion } { c == '{' ? 1 : (c == '}' ? -1 : 0) }
    @inline(always)
    private static fun isCtrlByte(_ c: u8) -> bool spec { effects no_alloc, no_recursion } { c < 32 && c != '\t' && c != '\r' }
    @inline(always)
    private static fun isQuoteByte(_ c: u8) -> bool spec { effects no_alloc, no_recursion } { c == '"' || c == '\'' }
    @inline(always)
    private static fun isTopEq(c: u8, eq: usize, limit: usize, arrD: i32, brcD: i32) -> bool spec { effects no_alloc, no_recursion } {
        c == '=' && eq == limit && arrD == 0 && brcD == 0
    }
    @inline(always)
    private static fun isBadDquoteEsc(_ buf: Span<u8>, p: usize, limit: usize) -> bool
    spec { effects no_alloc, no_recursion; requires p < limit && limit <= buf.count } { p + 1 >= limit || buf[p + 1] == '\n' }

    private static fun finishKeyValueLine(_ buf: Span<u8>, start: usize, eq: usize, codeEnd: usize, nextP: usize, ok: bool) -> TOMLEntry
    spec { effects no_alloc, no_recursion; requires start <= codeEnd && codeEnd <= buf.count && buf.count <= 1_000_000_000 } {
        if !ok { return TOML.emptyEntry(TOMLLineKind.invalid, next: nextP) }
        let endTrim: usize = TOML.trimRightWS(buf, start: start, end: codeEnd)
        if eq >= endTrim { return TOML.emptyEntry(TOMLLineKind.invalid, next: nextP) }
        let ke: usize = TOML.trimRightWS(buf, start: start, end: eq)
        let vs: usize = TOML.skipWS(buf, from: eq + 1, end: endTrim)
        if start >= ke || vs >= endTrim || buf[vs] == '=' || !TOML.isValidKeyPath(buf, start: start, end: ke) { return TOML.emptyEntry(TOMLLineKind.invalid, next: nextP) }
        TOMLEntry(kind: TOMLLineKind.keyValue, keyStart: start, keyEnd: ke, valueStart: vs, valueEnd: endTrim, nextOffset: nextP)
    }

    @inline(always)
    private static fun quotedMask16(_ c: Simd16<u8>, _ vQ: Simd16<u8>, _ vBs: Simd16<u8>, _ vCtrl: Simd16<u8>, _ vZero: Simd16<u8>) -> Simd16<u8>
    spec { effects no_alloc, no_recursion } { c.eqMask(vQ) | c.eqMask(vBs) | (c & vCtrl).eqMask(vZero) }

    /// SIMD 64B `anyNonzero + movemask64` + 16B scan inside a quoted TOML string (stops at quote, `\`, or `< 0x20`).
    @inline(always)
    private static fun skipPlainQuotedSimd(_ buf: Span<u8>, from start: usize, limit: usize, quote: u8) -> usize
    spec { effects no_alloc, no_recursion; requires start <= limit && limit <= buf.count && buf.count <= 1_000_000_000; ensures result >= start && result <= limit } {
        var p: usize = start
        let vQ = Simd16<u8>.splat(quote)
        let vBs = Simd16<u8>.splat(quote == '"' ? '\\' : quote)
        let vCtrl = Simd16<u8>.splat(0xE0)
        let vZero = Simd16<u8>.zero()
        while p + 64 <= limit invariant p >= start && p <= limit limit limit - p + 1 {
            let m0 = TOML.quotedMask16(Simd16<u8>.load(buf, at: p), vQ, vBs, vCtrl, vZero)
            let m1 = TOML.quotedMask16(Simd16<u8>.load(buf, at: p + 16), vQ, vBs, vCtrl, vZero)
            let m2 = TOML.quotedMask16(Simd16<u8>.load(buf, at: p + 32), vQ, vBs, vCtrl, vZero)
            let m3 = TOML.quotedMask16(Simd16<u8>.load(buf, at: p + 48), vQ, vBs, vCtrl, vZero)
            if (m0 | m1 | m2 | m3).anyNonzero() { return TOML.clampLimit(p + (Bits.trailingZeros64(m0.movemask64(m1, m2, m3)) as usize), limit: limit) }
            p += 64
        }
        while p + 16 <= limit invariant p >= start && p <= limit limit limit - p + 1 {
            let mask: u32 = TOML.quotedMask16(Simd16<u8>.load(buf, at: p), vQ, vBs, vCtrl, vZero).movemask()
            if mask != 0 { return TOML.clampLimit(p + (Bits.trailingZeros32(mask) as usize), limit: limit) }
            p += 16
        }
        p
    }

    /// Scans from just after an opening quote (`"` or `'`) until the matching closing quote, returning the index
    /// after the closing quote, or `limit + 1` on unclosed quote / control byte / trailing `\` before `\n`.
    @inline(always)
    private static fun skipQuoted(_ buf: Span<u8>, from start: usize, limit: usize, quote: u8) -> usize
    spec { effects no_alloc, no_recursion; requires start <= limit && limit <= buf.count && buf.count <= 1_000_000_000; ensures result >= start && result <= limit + 1 } {
        var p: usize = start
        while p < limit invariant p >= start && p <= limit limit limit - p + 1 {
            if p + 16 <= limit { p = TOML.skipPlainQuotedSimd(buf, from: p, limit: limit, quote: quote) }
            if p >= limit { return limit + 1 }
            let c: u8 = buf[p]
            if c == '\n' || TOML.isCtrlByte(c) { return limit + 1 }
            if quote == '"' && c == '\\' {
                if TOML.isBadDquoteEsc(buf, p: p, limit: limit) { return limit + 1 }
                p += 2
            } else if c == quote {
                return p + 1
            } else {
                p += 1
            }
        }
        limit + 1
    }

    @inline(always)
    private static fun nextLineAfter(_ buf: Span<u8>, from start: usize, end limit: usize) -> usize
    spec { effects no_alloc, no_recursion; requires start <= limit && limit <= buf.count && buf.count <= 1_000_000_000; ensures result >= start && result <= limit } {
        let eol: usize = TOML.lineEnd(buf, from: start, end: limit)
        eol < limit ? (eol + 1) : limit
    }

    @inline(always)
    private static fun nextSpecialPos(_ buf: Span<u8>, from pIn: usize, limit: usize, _ loLut: Simd16<u8>, _ hiLut: Simd16<u8>, win: inout TOMLSimdWindow) -> usize
    spec { effects no_alloc, no_recursion; requires pIn <= limit && limit <= buf.count && buf.count <= 1_000_000_000; ensures result >= pIn && result <= limit } {
        var p: usize = pIn
        let loMask = Simd16<u8>.splat(0x0F)
        let vCtrl = Simd16<u8>.splat(0xE0)
        let vZero = Simd16<u8>.zero()
        let vAll = Simd16<u8>.splat(0xFF)
        while p < limit invariant p >= pIn && p <= limit limit limit - p + 1 {
            if p < win.end && p >= win.base {
                let off = (p - win.base) as u32
                let remM: u32 = off < 16 ? (win.mask & (0xFFFF << off)) : 0
                if remM != 0 {
                    let hit: usize = win.base + (Bits.trailingZeros32(remM) as usize)
                    win.mask = remM & (remM -% 1)
                    return hit <= limit ? hit : limit
                }
                p = win.end
                win.mask = 0
                if p >= limit { return limit }
            }
            if p + 16 > limit { return p }
            let v = Simd16<u8>.load(buf, at: p)
            let cls: Simd16<u8> = loLut.tbl(v & loMask) & hiLut.tbl(v.shr(4))
            let m: u32 = ((cls.eqMask(vZero) ^ vAll) | (v & vCtrl).eqMask(vZero)).movemask()
            win.base = p
            win.end = p + 16
            if m != 0 {
                win.mask = m & (m -% 1)
                let hit: usize = p + (Bits.trailingZeros32(m) as usize)
                return hit <= limit ? hit : limit
            }
            win.mask = 0
            p += 16
        }
        limit
    }

    @inline(always)
    private static fun isBadStructState(c: u8, arrD: i32, brcD: i32) -> bool spec { effects no_alloc, no_recursion } { TOML.isCtrlByte(c) || (arrD | brcD) < 0 }
    @inline(always)
    private static fun isLineOrComment(_ c: u8) -> bool spec { effects no_alloc, no_recursion } { c == '\n' || c == '#' }
    @inline(always)
    private static fun isValidKvFinal(bad: bool, arrD: i32, brcD: i32) -> bool spec { effects no_alloc, no_recursion } { !bad && arrD == 0 && brcD == 0 }
    private static fun parseKeyValueLine(_ buf: Span<u8>, start: usize, limit: usize) -> TOMLEntry
    spec { effects no_alloc, no_recursion; requires start < limit && limit <= buf.count && buf.count <= 1_000_000_000 } {
        let loBytes: Span<u8> = [0, 0, 1, 1, 0, 0, 0, 1, 0, 0, 0, 12, 0, 14, 0, 0]
        let hiBytes: Span<u8> = [0, 0, 1, 2, 0, 4, 0, 8, 0, 0, 0, 0, 0, 0, 0, 0]
        let loLut = Simd16<u8>.load(loBytes, at: 0)
        let hiLut = Simd16<u8>.load(hiBytes, at: 0)
        var win = TOMLSimdWindow(base: 0, end: 0, mask: 0)
        var p: usize = start
        var eq: usize = limit
        var codeEnd: usize = limit
        var arrD: i32 = 0
        var brcD: i32 = 0
        var bad = false
        while p < limit invariant p >= start && p <= limit limit limit - p + 1 {
            p = TOML.nextSpecialPos(buf, from: p, limit: limit, loLut, hiLut, &win)
            if p >= limit { break }
            let c: u8 = buf[p]
            if TOML.isLineOrComment(c) {
                codeEnd = p
                p = c == '\n' ? (p + 1) : TOML.nextLineAfter(buf, from: p + 1, end: limit)
                break
            }
            if TOML.isQuoteByte(c) {
                let qp: usize = TOML.skipQuoted(buf, from: p + 1, limit: limit, quote: c)
                if qp > limit { return TOML.emptyEntry(TOMLLineKind.invalid, next: TOML.nextLineAfter(buf, from: p + 1, end: limit)) }
                p = qp
                continue
            }
            eq = TOML.isTopEq(c: c, eq: eq, limit: limit, arrD: arrD, brcD: brcD) ? p : eq
            arrD +%= TOML.bracketDelta(c)
            brcD +%= TOML.braceDelta(c)
            bad = bad || TOML.isBadStructState(c: c, arrD: arrD, brcD: brcD)
            p += 1
        }
        TOML.finishKeyValueLine(buf, start: start, eq: eq, codeEnd: codeEnd, nextP: p, ok: TOML.isValidKvFinal(bad: bad, arrD: arrD, brcD: brcD))
    }

    /// Scans the next TOML table header or `key = value` entry from `buf[from..end)`, skipping blank and `#` comment lines.
    pub static fun nextEntry(_ buf: Span<u8>, from start: usize, end limit: usize) -> TOMLEntry
    spec { effects no_alloc, no_recursion; requires start <= limit && limit <= buf.count && buf.count <= 1_000_000_000 } {
        var p: usize = start
        while p < limit invariant p >= start && p <= limit limit limit - p + 1 {
            let c: u8 = buf[p]
            if c == ' ' || c == '\t' || c == '\r' || c == '\n' { p += 1
                continue }
            if c == '#' { p = TOML.nextLineAfter(buf, from: p + 1, end: limit)
                continue }
            if c == '[' {
                let eol: usize = TOML.lineEnd(buf, from: p, end: limit)
                let nextLine: usize = eol < limit ? (eol + 1) : limit
                return TOML.parseTableHeader(buf, start: p, end: TOML.stripComment(buf, from: p, end: eol), nextLine: nextLine)
            }
            return TOML.parseKeyValueLine(buf, start: p, limit: limit)
        }
        TOML.emptyEntry(TOMLLineKind.eof, next: limit)
    }

    private static fun isSafeBareKey(_ key: Span<u8>) -> bool spec { effects no_alloc, no_recursion } {
        TOML.isValidKeyPath(key, start: 0, end: key.count)
    }
    /// Zero-copy unquoting of a TOML basic (`"..."`) or literal (`'...'`) string slice `doc[start..end)`.
    pub static fun unquoteSlice(_ doc: Span<u8>, start: usize, end: usize) -> Substring?
    spec { effects no_alloc, no_recursion; requires start <= end && end <= doc.count && doc.count <= 1_000_000_000 } {
        if end < start + 2 { return nil }
        let q: u8 = doc[start]
        if (q != '"' && q != '\'') || doc[end - 1] != q { return nil }
        let innerStart: usize = start + 1
        let innerEnd: usize = end - 1
        for i in innerStart..innerEnd {
            let c: u8 = doc[i]
            if c == q || TOML.isCtrlByte(c) || c == '\r' || c == '\n' || (q == '"' && c == '\\') { return nil }
        }
        Substring.fromRange(doc, from: innerStart, to: innerEnd)
    }
    private static fun hexDigitVal(_ c: u8) -> u32 spec { effects no_alloc, no_recursion } {
        if c >= '0' && c <= '9' { return (c - '0') as u32 }
        if c >= 'a' && c <= 'f' { return (c - 'a' + 10) as u32 }
        (c >= 'A' && c <= 'F') ? ((c - 'A' + 10) as u32) : 0xFFFF_FFFF
    }
    private static fun parseHexCodepoint(_ doc: Span<u8>, from pos: usize, digits: usize, end: usize) -> u32
    spec { effects no_alloc, no_recursion; requires pos <= end && end <= doc.count && doc.count <= 1_000_000_000 } {
        if digits > end - pos { return 0xFFFF_FFFF }
        var cp: u32 = 0
        for i in 0..digits {
            let d: u32 = TOML.hexDigitVal(doc[pos + i])
            if d == 0xFFFF_FFFF { return 0xFFFF_FFFF }
            cp = (cp << 4) | d
        }
        (cp > 0x10_FFFF || (cp >= 0xD800 && cp <= 0xDFFF)) ? 0xFFFF_FFFF : cp
    }
    private static fun simpleEscapeByte(_ esc: u8) -> u8 spec { effects no_alloc, no_recursion } {
        esc == 'b' ? 8 : (esc == 't' ? '\t' : (esc == 'n' ? '\n' : (esc == 'f' ? 12 : (esc == 'r' ? '\r' : ((esc == '"' || esc == '\\') ? esc : 0)))))
    }
    private static fun decodeEscape(_ doc: Span<u8>, at pos: usize, end: usize, out: inout String) -> usize {
        if pos + 1 >= end { return 0 }
        let esc: u8 = doc[pos + 1]
        let sb: u8 = TOML.simpleEscapeByte(esc)
        if sb != 0 { out.append(sb)
            return 2 }
        if esc != 'u' && esc != 'U' { return 0 }
        let nHex: usize = esc == 'u' ? 4 : 8
        let cp: u32 = TOML.parseHexCodepoint(doc, from: pos + 2, digits: nHex, end: end)
        if cp == 0xFFFF_FFFF { return 0 }
        _ = UTF8.writeCodePoint(to: &out, cp)
        2 + nHex
    }
    /// Scans an entire TOML document zero-alloc with configurable DoS-safe `maxEntries` (default `100_000`, cap `1_000_000`).
    pub static fun scanSummary(_ doc: Span<u8>, maxEntries: usize = 100_000) -> TOMLParseSummary
    spec { effects no_alloc, no_recursion; requires doc.count <= 1_000_000_000 && maxEntries <= 1_000_000 } {
        var pos: usize = 0
        var tables: usize = 0
        var entries: usize = 0
        var steps: usize = 0
        while pos < doc.count && steps <= maxEntries invariant pos <= doc.count && steps <= maxEntries + 1 limit maxEntries + 2 {
            let e: TOMLEntry = TOML.nextEntry(doc, from: pos, end: doc.count)
            if e.kind == TOMLLineKind.eof { return TOMLParseSummary(valid: true, tables: tables, entries: entries, bytesScanned: doc.count) }
            if e.kind == TOMLLineKind.invalid || e.nextOffset <= pos || e.nextOffset > doc.count || steps == maxEntries {
                return TOMLParseSummary(valid: false, tables: tables, entries: entries, bytesScanned: pos)
            }
            if e.kind == TOMLLineKind.keyValue { entries += 1 } else { tables += 1 }
            pos = e.nextOffset
            steps += 1
        }
        TOMLParseSummary(valid: pos >= doc.count, tables: tables, entries: entries, bytesScanned: pos)
    }
    /// Unquotes a TOML basic (`"..."`) or literal (`'...'`) string into an owned 24B SSO `String`,
    /// decoding all TOML v1.0 escapes (`\b \t \n \f \r \" \\ \uXXXX \UXXXXXXXX`). Returns `nil` if malformed.
    pub static fun unquoteString(_ doc: Span<u8>, start: usize, end: usize) -> String? {
        if end < start + 2 || end > doc.count { return nil }
        if let raw: Substring = TOML.unquoteSlice(doc, start: start, end: end) { var s = String()
            s.appendSubstring(raw)
            return s }
        if doc[start] != '"' || doc[end - 1] != '"' { return nil }
        let innerEnd: usize = end - 1
        var out = String()
        var p: usize = start + 1
        while p < innerEnd limit innerEnd - start + 1 {
            let c: u8 = doc[p]
            if c == '"' || TOML.isCtrlByte(c) || c == '\r' || c == '\n' { out.release()
                return nil }
            if c == '\\' {
                let adv: usize = TOML.decodeEscape(doc, at: p, end: innerEnd, &out)
                if adv == 0 { out.release()
                    return nil }
                p += adv
            } else { out.append(c)
                p += 1 }
        }
        out
    }

    /// Writes `key = "escaped"\n` into `out[at..)`; rejects unsafe keys (newline/table injection) returning `out.count + 1`.
    pub static fun writeStringEntry(out: inout Span<u8>, at cursor: usize, _ key: Span<u8>, _ value: Span<u8>, length n: usize) -> usize
    spec { effects no_alloc, no_recursion; requires n <= value.count && value.count <= 1_000_000_000 && key.count <= 1_000_000_000 && cursor <= out.count + 1 && out.count <= 1_000_000_000; ensures result <= out.count + 1 } {
        if !TOML.isSafeBareKey(key) { return out.count + 1 }
        var o: usize = JSONBuilder.raw(&out, at: cursor, key)
        o = JSONBuilder.raw(&out, at: o, " = ")
        o = JSONBuilder.string(&out, at: o, value, length: n)
        JSONBuilder.byte(&out, at: o, '\n')
    }
}

test "TOML scans table headers, array-of-tables, key=value with inline comments and emits entries" {
    let doc: Span<u8> = "# config comment exceeding sixteen bytes for SIMD path\n[server]\nhost = \"api-gateway-internal-01.prod.example.com#literal\" # trailing\nport = 8080 # http\n[[workers]]\nname = \"w1\"\n"
    let e1: TOMLEntry = TOML.nextEntry(doc, from: 0, end: doc.count)
    let e2: TOMLEntry = TOML.nextEntry(doc, from: e1.nextOffset, end: doc.count)
    let e3: TOMLEntry = TOML.nextEntry(doc, from: e2.nextOffset, end: doc.count)
    let e4: TOMLEntry = TOML.nextEntry(doc, from: e3.nextOffset, end: doc.count)
    let e5: TOMLEntry = TOML.nextEntry(doc, from: e4.nextOffset, end: doc.count)
    var out = Span<u8>(stack: 64)
    let w: usize = TOML.writeStringEntry(&out, at: 0, "name", "w1", length: 2)
    expect(e1.kind == TOMLLineKind.table && doc[e1.keyStart..e1.keyEnd] == b"server" && e2.kind == TOMLLineKind.keyValue && doc[e2.valueStart..e2.valueEnd] == b"\"api-gateway-internal-01.prod.example.com#literal\"")
    expect(e3.kind == TOMLLineKind.keyValue && doc[e3.valueStart..e3.valueEnd] == b"8080" && e4.kind == TOMLLineKind.arrayTable && doc[e4.keyStart..e4.keyEnd] == b"workers")
    expect(e5.kind == TOMLLineKind.keyValue && w == 12 && out[0..w] == b"name = \"w1\"\n")
}

test "TOML reaches EOF cleanly & rejects malformed table headers and missing equals" {
    let onlyComments: Span<u8> = "# just a long comment spanning more than sixteen bytes\n   \n"
    expect(TOML.nextEntry(onlyComments, from: 0, end: onlyComments.count).kind == TOMLLineKind.eof && TOML.nextEntry(b"[unclosed\n", from: 0, end: 10).kind == TOMLLineKind.invalid)
    expect(TOML.nextEntry(b"orphan_key_without_value\n", from: 0, end: 25).kind == TOMLLineKind.invalid && TOML.nextEntry(b"tbl = { a = 1\n", from: 0, end: 14).kind == TOMLLineKind.invalid)
    var out = Span<u8>(stack: 64)
    expect(TOML.writeStringEntry(&out, at: 0, "bad\n[sec]", "v", length: 1) > out.count)
}
