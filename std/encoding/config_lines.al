/// `al.std.encoding.config_lines` — Zero-allocation line-oriented configuration parsers
/// (`.editorconfig`, INI / `.gitconfig`, and Java `.properties` key/value/section streams)
/// (`proven`, `no_alloc`, `no_recursion`), completing `AemiConfigLines` (`AemiHMMML`) parity.
///
/// ```al
/// let src: Span<u8> = "[core]\nkey = val\n"
/// let sec: ConfigEntry = ConfigLines.nextEntry(src, from: 0, end: src.count)
/// let kv: ConfigEntry = ConfigLines.nextEntry(src, from: sec.nextOffset, end: src.count)
/// expect(sec.kind == ConfigLineKind.section && kv.kind == ConfigLineKind.pair)
/// ```
proven mod al.std.encoding.config_lines

/// Config-line entry kind tags emitted by `ConfigLines.nextEntry`.
pub struct ConfigLineKind: Sendable {
    /// End of document (`0`).
    pub static let eof: u8 = 0
    /// Section header `[section]` or `[section "subsection"]` (`1`).
    pub static let section: u8 = 1
    /// Key-value assignment (`key = value` or `key: value`) (`2`).
    pub static let pair: u8 = 2
    /// Malformed line (unclosed `[` section header or missing key/separator) (`3`).
    pub static let invalid: u8 = 3
}

/// One parsed line-oriented config entry with zero-copy byte spans into the input document.
pub struct ConfigEntry: Sendable {
    /// Entry kind (`ConfigLineKind.*`).
    pub let kind: u8
    /// Section name or key start byte offset.
    pub let keyStart: usize
    /// Section name or key byte length (trimmed of horizontal whitespace).
    pub let keyLength: usize
    /// Value start byte offset (for `.pair`).
    pub let valueStart: usize
    /// Value byte length (trimmed of horizontal whitespace).
    pub let valueLength: usize
    /// Byte offset where scanning resumes for the next line.
    pub let nextOffset: usize
}

/// Zero-allocation `.editorconfig` / INI / `.gitconfig` / `.properties` parser (`proven`, `no_alloc`, `no_recursion`).
pub struct ConfigLines: Sendable {
    /// Returns `true` for horizontal spaces (`SP`, `HTAB`).
    private static fun isHSpace(_ b: u8) -> bool
    spec { effects no_alloc, no_recursion } {
        b == ' ' || b == '\t'
    }

    @inline(always)
    private static fun clampEnd(_ pos: usize, end: usize) -> usize
    spec { effects no_alloc, no_recursion } { pos <= end ? pos : end }

    /// Single-proxy `@target(simd)` 64B `anyNonzero + movemask64` horizontal whitespace skipper.
    private @target(simd) static fun trimStart(_ src: Span<u8>, from start: usize, end: usize) -> usize
    spec { effects no_alloc, no_recursion; requires start <= end && end <= src.count && end <= 1_000_000_000; ensures result >= start && result <= end } {
        let vSp = Simd16<u8>.splat(' ')
        let vTab = Simd16<u8>.splat('\t')
        let vAll = Simd16<u8>.splat(0xFF)
        var p: usize = start
        while end -% p >= 64 invariant p >= start && p <= end limit end -% p {
            let m0 = (Simd16<u8>.load(src, at: p).eqMask(vSp) | Simd16<u8>.load(src, at: p).eqMask(vTab)) ^ vAll
            let m1 = (Simd16<u8>.load(src, at: p +% 16).eqMask(vSp) | Simd16<u8>.load(src, at: p +% 16).eqMask(vTab)) ^ vAll
            let m2 = (Simd16<u8>.load(src, at: p +% 32).eqMask(vSp) | Simd16<u8>.load(src, at: p +% 32).eqMask(vTab)) ^ vAll
            let m3 = (Simd16<u8>.load(src, at: p +% 48).eqMask(vSp) | Simd16<u8>.load(src, at: p +% 48).eqMask(vTab)) ^ vAll
            if (m0 | m1 | m2 | m3).anyNonzero() { return ConfigLines.clampEnd(p +% (Bits.trailingZeros64(m0.movemask64(m1, m2, m3)) as usize), end: end) }
            p +%= 64
        }
        while end -% p >= 16 invariant p >= start && p <= end limit end -% p {
            let c = Simd16<u8>.load(src, at: p)
            let mask: u32 = ((c.eqMask(vSp) | c.eqMask(vTab)) ^ vAll).movemask() & 0xFFFF
            if mask != 0 { return ConfigLines.clampEnd(p +% (Bits.trailingZeros32(mask) as usize), end: end) }
            p +%= 16
        }
        while p < end && ConfigLines.isHSpace(src[p]) invariant p >= start && p <= end limit 16 { p +%= 1 }
        p
    }

    /// Scalar fallback for `trimStart`.
    private @target(scalar) static fun trimStart(_ src: Span<u8>, from start: usize, end: usize) -> usize
    spec { effects no_alloc, no_recursion; requires start <= end && end <= src.count && end <= 1_000_000_000; ensures result >= start && result <= end } {
        var p: usize = start
        while p < end && ConfigLines.isHSpace(src[p]) invariant p >= start && p <= end limit (end -% p) +% 1 { p +%= 1 }
        p
    }

    /// Trims trailing horizontal whitespace inside `src[start..end)`.
    private static fun trimEnd(_ src: Span<u8>, from start: usize, end: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires start <= end && end <= src.count && end <= 1_000_000_000
        ensures result >= start && result <= end
    } {
        var e: usize = end
        while e > start && ConfigLines.isHSpace(src[e -% 1]) invariant e >= start && e <= end limit (e -% start) +% 1 {
            e -%= 1
        }
        e
    }

    /// Single-proxy `@target(simd)` 64B `anyNonzero + movemask64` line-end (`\n`) scanner.
    private @target(simd) static fun findLineEnd(_ src: Span<u8>, from start: usize, end: usize) -> usize
    spec { effects no_alloc, no_recursion; requires start <= end && end <= src.count && end <= 1_000_000_000; ensures result >= start && result <= end } {
        let vLF = Simd16<u8>.splat('\n')
        var p: usize = start
        while end -% p >= 64 invariant p >= start && p <= end limit end -% p {
            let m0 = Simd16<u8>.load(src, at: p).eqMask(vLF)
            let m1 = Simd16<u8>.load(src, at: p +% 16).eqMask(vLF)
            let m2 = Simd16<u8>.load(src, at: p +% 32).eqMask(vLF)
            let m3 = Simd16<u8>.load(src, at: p +% 48).eqMask(vLF)
            if (m0 | m1 | m2 | m3).anyNonzero() { return ConfigLines.clampEnd(p +% (Bits.trailingZeros64(m0.movemask64(m1, m2, m3)) as usize), end: end) }
            p +%= 64
        }
        while end -% p >= 16 invariant p >= start && p <= end limit end -% p {
            let mask: u32 = Simd16<u8>.load(src, at: p).eqMask(vLF).movemask() & 0xFFFF
            if mask != 0 { return ConfigLines.clampEnd(p +% (Bits.trailingZeros32(mask) as usize), end: end) }
            p +%= 16
        }
        while p < end && src[p] != '\n' invariant p >= start && p <= end limit 16 { p +%= 1 }
        p
    }

    /// Scalar fallback for `findLineEnd`.
    private @target(scalar) static fun findLineEnd(_ src: Span<u8>, from start: usize, end: usize) -> usize
    spec { effects no_alloc, no_recursion; requires start <= end && end <= src.count && end <= 1_000_000_000; ensures result >= start && result <= end } {
        var p: usize = start
        while p < end && src[p] != '\n' invariant p >= start && p <= end limit (end -% p) +% 1 { p +%= 1 }
        p
    }

    /// Single-proxy `@target(simd)` 64B `anyNonzero + movemask64` key/value separator (`=` or `:`) scanner.
    private @target(simd) static fun findSep(_ src: Span<u8>, from start: usize, end: usize, allowColon: bool) -> usize
    spec { effects no_alloc, no_recursion; requires start <= end && end <= src.count && end <= 1_000_000_000; ensures result >= start && result <= end } {
        let vEq = Simd16<u8>.splat('=')
        let vCol = Simd16<u8>.splat(allowColon ? ':' : '=')
        var p: usize = start
        while end -% p >= 64 invariant p >= start && p <= end limit end -% p {
            let m0 = Simd16<u8>.load(src, at: p).eqMask(vEq) | Simd16<u8>.load(src, at: p).eqMask(vCol)
            let m1 = Simd16<u8>.load(src, at: p +% 16).eqMask(vEq) | Simd16<u8>.load(src, at: p +% 16).eqMask(vCol)
            let m2 = Simd16<u8>.load(src, at: p +% 32).eqMask(vEq) | Simd16<u8>.load(src, at: p +% 32).eqMask(vCol)
            let m3 = Simd16<u8>.load(src, at: p +% 48).eqMask(vEq) | Simd16<u8>.load(src, at: p +% 48).eqMask(vCol)
            if (m0 | m1 | m2 | m3).anyNonzero() { return ConfigLines.clampEnd(p +% (Bits.trailingZeros64(m0.movemask64(m1, m2, m3)) as usize), end: end) }
            p +%= 64
        }
        while end -% p >= 16 invariant p >= start && p <= end limit end -% p {
            let c = Simd16<u8>.load(src, at: p)
            let mask: u32 = (c.eqMask(vEq) | c.eqMask(vCol)).movemask() & 0xFFFF
            if mask != 0 { return ConfigLines.clampEnd(p +% (Bits.trailingZeros32(mask) as usize), end: end) }
            p +%= 16
        }
        while p < end invariant p >= start && p <= end limit 16 {
            let b: u8 = src[p]
            if b == '=' || (allowColon && b == ':') { return p }
            p +%= 1
        }
        end
    }

    /// Scalar fallback for `findSep`.
    private @target(scalar) static fun findSep(_ src: Span<u8>, from start: usize, end: usize, allowColon: bool) -> usize
    spec { effects no_alloc, no_recursion; requires start <= end && end <= src.count && end <= 1_000_000_000; ensures result >= start && result <= end } {
        var p: usize = start
        while p < end invariant p >= start && p <= end limit (end -% p) +% 1 {
            let b: u8 = src[p]
            if b == '=' || (allowColon && b == ':') { return p }
            p +%= 1
        }
        end
    }

    /// Parses a `[section]` header on `src[s..contentEnd)`.
    private static fun parseSection(_ src: Span<u8>, start s: usize, contentEnd: usize, nextPos: usize) -> ConfigEntry
    spec {
        effects no_alloc, no_recursion
        requires s < contentEnd && contentEnd <= src.count && contentEnd <= 1_000_000_000
    } {
        if src[contentEnd -% 1] != ']' || contentEnd -% s < 3 {
            return ConfigEntry(kind: ConfigLineKind.invalid, keyStart: s, keyLength: 0, valueStart: 0, valueLength: 0, nextOffset: nextPos)
        }
        let innerStart: usize = ConfigLines.trimStart(src, from: s +% 1, end: contentEnd -% 1)
        let innerEnd: usize = ConfigLines.trimEnd(src, from: innerStart, end: contentEnd -% 1)
        if innerEnd <= innerStart {
            return ConfigEntry(kind: ConfigLineKind.invalid, keyStart: s, keyLength: 0, valueStart: 0, valueLength: 0, nextOffset: nextPos)
        }
        ConfigEntry(kind: ConfigLineKind.section, keyStart: innerStart, keyLength: innerEnd -% innerStart, valueStart: 0, valueLength: 0, nextOffset: nextPos)
    }

    /// Parses a `key = value` or `key: value` assignment on `src[s..contentEnd)`.
    private static fun parsePair(_ src: Span<u8>, start s: usize, contentEnd: usize, allowColon: bool, nextPos: usize) -> ConfigEntry
    spec {
        effects no_alloc, no_recursion
        requires s < contentEnd && contentEnd <= src.count && contentEnd <= 1_000_000_000
    } {
        let sep: usize = ConfigLines.findSep(src, from: s, end: contentEnd, allowColon: allowColon)
        if sep >= contentEnd {
            return ConfigEntry(kind: ConfigLineKind.invalid, keyStart: s, keyLength: 0, valueStart: 0, valueLength: 0, nextOffset: nextPos)
        }
        let kEnd: usize = ConfigLines.trimEnd(src, from: s, end: sep)
        if kEnd <= s {
            return ConfigEntry(kind: ConfigLineKind.invalid, keyStart: s, keyLength: 0, valueStart: 0, valueLength: 0, nextOffset: nextPos)
        }
        let vStart: usize = ConfigLines.trimStart(src, from: sep +% 1, end: contentEnd)
        let vEnd: usize = ConfigLines.trimEnd(src, from: vStart, end: contentEnd)
        ConfigEntry(
            kind: ConfigLineKind.pair,
            keyStart: s,
            keyLength: kEnd -% s,
            valueStart: vStart,
            valueLength: vEnd -% vStart,
            nextOffset: nextPos
        )
    }

    /// Parses the next non-blank, non-comment config line starting at `offset` in `src[0..end)`.
    /// Skips `#` and `;` full-line comments; set `allowColon: true` for Java `.properties` / Python INI.
    pub static fun nextEntry(_ src: Span<u8>, from offset: usize, end: usize, allowColon: bool = true) -> ConfigEntry
    spec {
        effects no_alloc, no_recursion
        requires offset <= end && end <= src.count && end <= 1_000_000_000
    } {
        var p: usize = offset
        for _ in 0..(end -% offset +% 1) invariant p >= offset && p <= end {
            if p >= end {
                return ConfigEntry(kind: ConfigLineKind.eof, keyStart: 0, keyLength: 0, valueStart: 0, valueLength: 0, nextOffset: end)
            }
            let nl: usize = ConfigLines.findLineEnd(src, from: p, end: end)
            let lineEnd: usize = nl > p && src[nl -% 1] == '\r' ? (nl -% 1) : nl
            let nextPos: usize = nl < end ? (nl +% 1) : end
            let s: usize = ConfigLines.trimStart(src, from: p, end: lineEnd)
            let e: usize = ConfigLines.trimEnd(src, from: s, end: lineEnd)
            if s < e && src[s] != '#' && src[s] != ';' {
                if src[s] == '[' {
                    return ConfigLines.parseSection(src, start: s, contentEnd: e, nextPos: nextPos)
                }
                return ConfigLines.parsePair(src, start: s, contentEnd: e, allowColon: allowColon, nextPos: nextPos)
            }
            p = nextPos
        }
        ConfigEntry(kind: ConfigLineKind.eof, keyStart: 0, keyLength: 0, valueStart: 0, valueLength: 0, nextOffset: end)
    }
}

suite "al.std.encoding.config_lines — EditorConfig / GitConfig / INI / Properties Parser" {
    test "parses sections, = and : key-value pairs, skips # and ; comments & CRLF cleanly" {
        let doc: Span<u8> = "# editorconfig\r\nroot = true\r\n\r\n[*.al]\n; indent\nindent_style = space\nindent_size: 4\n"
        let e1: ConfigEntry = ConfigLines.nextEntry(doc, from: 0, end: doc.count)
        let e2: ConfigEntry = ConfigLines.nextEntry(doc, from: e1.nextOffset, end: doc.count)
        let e3: ConfigEntry = ConfigLines.nextEntry(doc, from: e2.nextOffset, end: doc.count)
        let e4: ConfigEntry = ConfigLines.nextEntry(doc, from: e3.nextOffset, end: doc.count)
        let e5: ConfigEntry = ConfigLines.nextEntry(doc, from: e4.nextOffset, end: doc.count)
        expect(e1.kind == ConfigLineKind.pair && e1.keyLength == 4 && e1.valueLength == 4)
        expect(e2.kind == ConfigLineKind.section && e2.keyLength == 4 && doc[e2.keyStart] == '*')
        expect(e3.kind == ConfigLineKind.pair && e3.keyLength == 12 && e3.valueLength == 5)
        expect(e4.kind == ConfigLineKind.pair && e4.keyLength == 11 && e4.valueLength == 1 && doc[e4.valueStart] == '4')
        expect(e5.kind == ConfigLineKind.eof)
    }

    test "rejects unclosed sections, empty sections & lines missing key/separator fail-closed" {
        let badSec: Span<u8> = "[unclosed\n"
        let emptySec: Span<u8> = "[]\n"
        let noSep: Span<u8> = "orphan_token\n"
        let noKey: Span<u8> = " = value\n"
        expect(ConfigLines.nextEntry(badSec, from: 0, end: badSec.count).kind == ConfigLineKind.invalid)
        expect(ConfigLines.nextEntry(emptySec, from: 0, end: emptySec.count).kind == ConfigLineKind.invalid)
        expect(ConfigLines.nextEntry(noSep, from: 0, end: noSep.count).kind == ConfigLineKind.invalid)
        expect(ConfigLines.nextEntry(noKey, from: 0, end: noKey.count).kind == ConfigLineKind.invalid)
    }
}
