/// Zero-allocation SIMD-accelerated RFC 4180 CSV parser & CWE-1236-safe writer (`proven mod`, `no_alloc`).
///
/// Uses `Simd16<u8>` (`ByteScan.findAny4` scanning `delimiter`, `'"'`, `'\r'`, `'\n'` at 16 bytes/step),
/// fail-closed DoS budgets (`CsvReadOptions`), NUL rejection, and OWASP CWE-1236 formula-injection
/// neutralization (`CSV.writeFieldSafe`).
///
/// ```al
/// let src: Span<u8> = b"a,\"b,c\",d\n"
/// var f = CsvField(start: 0, end: 0, quoted: false, endOfRow: false, valid: false)
/// var cur: usize = CSV.nextField(src, len: src.count, at: 0, delimiter: ',', &f)
/// cur = CSV.nextField(src, len: src.count, at: cur, delimiter: ',', &f)
/// expect(f.valid && f.quoted && f.start == 3 && f.end == 6 && !f.endOfRow)
/// ```
proven mod al.std.encoding.csv

use al.std.intrinsics.simd
use al.std.text.string
use al.std.text.text_stream

/// Status code for fail-closed `CSV.nextFieldChecked`.
pub enum CsvFieldStatus: u32 {
    /// Field parsed cleanly.
    case ok = 0
    /// Quoted field reached EOF without a closing `"`.
    case unterminatedQuote = 1
    /// Field byte span exceeded `CsvReadOptions.maxFieldBytes`.
    case fieldTooLarge = 2
    /// Embedded `NUL` (`0x00`) byte rejected when `CsvReadOptions.rejectNul == true`.
    case nulByteRejected = 3
    /// Cursor is at or past end of input.
    case eof = 4
}

/// DoS and hygiene budgets for `CSV.nextFieldChecked`.
pub struct CsvReadOptions: Equatable, Sendable {
    /// Field separator byte (default `','`; use `'\t'` for TSV).
    pub let delimiter: u8
    /// Maximum byte length of a single field before failing closed with `.fieldTooLarge`.
    pub let maxFieldBytes: usize
    /// Maximum columns permitted per row (`1024` default).
    pub let maxColumns: usize
    /// Reject embedded `0x00` bytes with `.nulByteRejected` (`true` default).
    pub let rejectNul: bool

    /// Hardened defaults (`','`, `1 MiB` max field, `1024` max cols, reject NUL).
    pub static fun defaults() -> CsvReadOptions
    spec { effects no_alloc, no_recursion } {
        CsvReadOptions(delimiter: ',', maxFieldBytes: 1_048_576, maxColumns: 1024, rejectNul: true)
    }
}

/// Policy for `CSV.writeFieldSafe` (OWASP CWE-1236 spreadsheet formula-injection defense).
pub struct CsvWriteOptions: Equatable, Sendable {
    /// Field separator byte (default `','`).
    pub let delimiter: u8
    /// When `true` (default), prefixes leading `=`, `+`, `-`, `@`, `\t`, `\r` cells with `'` inside quotes.
    pub let neutralizeFormulas: bool

    /// Safe-by-default RFC 4180 + CWE-1236 formula-neutralizing policy.
    pub static fun safe() -> CsvWriteOptions
    spec { effects no_alloc, no_recursion } {
        CsvWriteOptions(delimiter: ',', neutralizeFormulas: true)
    }
}

/// One parsed CSV field (`src[start..end)`). When `quoted == true`, call `CSV.unescape` to collapse `"" -> "`.
pub struct CsvField: Equatable, Sendable {
    /// Byte start offset within `src` (after opening quote when `quoted == true`).
    pub let start: usize
    /// Byte end offset within `src` (before closing quote when `quoted == true`).
    pub let end: usize
    /// `true` iff the field was enclosed in `"..."`.
    pub let quoted: bool
    /// `true` iff this field terminated the current row (`\n`, `\r\n`, or EOF).
    pub let endOfRow: bool
    /// `true` iff a valid field was parsed (`false` at EOF, unterminated quote, or budget violation).
    pub let valid: bool
}

/// `Simd16<u8>` RFC 4180 CSV parser and CWE-1236-hardened writer (`proven`, `no_alloc`, `no_recursion`).
pub struct CSV: Sendable {
    /// Copies `src[start..end)` into `out[0..)` collapsing doubled `""` quotes to single `"`. Returns bytes written.
    pub static fun unescape(_ src: Span<u8>, start: usize, end: usize, out: inout Span<u8>) -> usize
    spec {
        effects no_alloc, no_recursion
        requires start <= end && end <= src.count
    } {
        var i: usize = start
        var wp: usize = 0
        while i < end && wp < out.count limit 16_777_216 {
            let b: u8 = src[i]
            out[wp] = b
            wp +%= 1
            if b == '"' && i +% 1 < end && src[i +% 1] == '"' {
                i +%= 2
            } else {
                i +%= 1
            }
        }
        wp
    }

    /// Single-proxy multi-ISA 64B `movemask64` + 16B scanner for one needle byte (0 `unsafe`).
    private @target(simd) static fun findByte1(_ src: Span<u8>, from start: usize, to end: usize, _ needle: u8) -> usize
    spec { effects no_alloc, no_recursion; requires start <= end && end <= src.count; ensures result <= end } {
        let vn = Simd16<u8>.splat(needle)
        var i: usize = start
        while i +% 64 <= end limit 262_144 {
            let m0 = Simd16<u8>.load(src, at: i).eqMask(vn)
            let m1 = Simd16<u8>.load(src, at: i +% 16).eqMask(vn)
            let m2 = Simd16<u8>.load(src, at: i +% 32).eqMask(vn)
            let m3 = Simd16<u8>.load(src, at: i +% 48).eqMask(vn)
            if (m0 | m1 | m2 | m3).anyNonzero() { let hit: usize = i +% (Bits.trailingZeros64(m0.movemask64(m1, m2, m3)) as usize)
                return hit < end ? hit : end }
            i +%= 64
        }
        while i +% 16 <= end limit 4 {
            let mask: u32 = Simd16<u8>.load(src, at: i).eqMask(vn).movemask() & 0xFFFF
            if mask != 0 { let hit: usize = i +% (Bits.trailingZeros32(mask) as usize)
                return hit < end ? hit : end }
            i +%= 16
        }
        while i < end limit 16 { if src[i] == needle { return i }
            i +%= 1 }
        end
    }

    private @target(scalar) static fun findByte1(_ src: Span<u8>, from start: usize, to end: usize, _ needle: u8) -> usize
    spec { effects no_alloc, no_recursion; requires start <= end && end <= src.count; ensures result <= end } {
        var i: usize = start
        while i < end limit 16_777_216 { if src[i] == needle { return i }
            i +%= 1 }
        end
    }

    private static fun mask4(_ c: Simd16<u8>, _ v0: Simd16<u8>, _ v1: Simd16<u8>, _ v2: Simd16<u8>, _ v3: Simd16<u8>) -> Simd16<u8>
    spec { effects no_alloc, no_recursion } { c.eqMask(v0) | c.eqMask(v1) | c.eqMask(v2) | c.eqMask(v3) }

    /// Single-proxy multi-ISA 64B `movemask64` + 16B scanner for 4 CSV structural bytes (`delimiter`, `'"'`, `'\r'`, `'\n'`/`0`).
    private @target(simd) static fun findSpecial4(
        _ src: Span<u8>, from start: usize, to end: usize, _ b0: u8, _ b1: u8, _ b2: u8, _ b3: u8
    ) -> usize
    spec { effects no_alloc, no_recursion; requires start <= end && end <= src.count; ensures result <= end } {
        let v0 = Simd16<u8>.splat(b0)
        let v1 = Simd16<u8>.splat(b1)
        let v2 = Simd16<u8>.splat(b2)
        let v3 = Simd16<u8>.splat(b3)
        var i: usize = start
        while i +% 64 <= end limit 262_144 {
            let m0 = CSV.mask4(Simd16<u8>.load(src, at: i), v0, v1, v2, v3)
            let m1 = CSV.mask4(Simd16<u8>.load(src, at: i +% 16), v0, v1, v2, v3)
            let m2 = CSV.mask4(Simd16<u8>.load(src, at: i +% 32), v0, v1, v2, v3)
            let m3 = CSV.mask4(Simd16<u8>.load(src, at: i +% 48), v0, v1, v2, v3)
            if (m0 | m1 | m2 | m3).anyNonzero() { let hit: usize = i +% (Bits.trailingZeros64(m0.movemask64(m1, m2, m3)) as usize)
                return hit < end ? hit : end }
            i +%= 64
        }
        while i +% 16 <= end limit 4 {
            let mask: u32 = CSV.mask4(Simd16<u8>.load(src, at: i), v0, v1, v2, v3).movemask() & 0xFFFF
            if mask != 0 { let hit: usize = i +% (Bits.trailingZeros32(mask) as usize)
                return hit < end ? hit : end }
            i +%= 16
        }
        while i < end limit 16 { let c: u8 = src[i]
            if c == b0 || c == b1 || c == b2 || c == b3 { return i }
            i +%= 1 }
        end
    }

    private @target(scalar) static fun findSpecial4(
        _ src: Span<u8>, from start: usize, to end: usize, _ b0: u8, _ b1: u8, _ b2: u8, _ b3: u8
    ) -> usize
    spec { effects no_alloc, no_recursion; requires start <= end && end <= src.count; ensures result <= end } {
        var i: usize = start
        while i < end limit 16_777_216 { let c: u8 = src[i]
            if c == b0 || c == b1 || c == b2 || c == b3 { return i }
            i +%= 1 }
        end
    }

    private static fun hasNul(_ src: Span<u8>, start: usize, end: usize) -> bool
    spec { effects no_alloc, no_recursion; requires start <= end && end <= src.count } {
        if start >= end { return false }
        CSV.findByte1(src, from: start, to: end, 0) < end
    }

    private static fun consumeRowTerm(_ src: Span<u8>, len: usize, at i: usize, delimiter: u8, outEor: inout Span<u8>) -> usize
    spec { effects no_alloc, no_recursion; requires len <= src.count && outEor.count >= 1 } {
        if i >= len { outEor[0] = 1
            return len }
        if src[i] == delimiter { outEor[0] = 0
            return i +% 1 }
        if src[i] == '\r' && i +% 1 < len && src[i +% 1] == '\n' { outEor[0] = 1
            return i +% 2 }
        outEor[0] = 1
        i +% 1
    }

    private static fun scanQuoted(
        _ src: Span<u8>, len: usize, at cursor: usize, options: CsvReadOptions,
        out: inout CsvField, statusOut: inout Span<u32>
    ) -> usize
    spec { effects no_alloc, no_recursion; requires len <= src.count && statusOut.count >= 1 } {
        let start: usize = cursor +% 1
        var i: usize = start
        let maxEnd: usize = start +% options.maxFieldBytes < len ? (start +% options.maxFieldBytes) : len
        while i < len limit 16_777_216 {
            let hit: usize = CSV.findByte1(src, from: i, to: len, '"')
            if hit >= len {
                statusOut[0] = CsvFieldStatus.unterminatedQuote.rawValue
                out = CsvField(start: start, end: len, quoted: true, endOfRow: true, valid: false)
                return len
            }
            if hit > maxEnd {
                statusOut[0] = CsvFieldStatus.fieldTooLarge.rawValue
                out = CsvField(start: start, end: maxEnd, quoted: true, endOfRow: true, valid: false)
                return len
            }
            if hit +% 1 < len && src[hit +% 1] == '"' {
                i = hit +% 2
                continue
            }
            if options.rejectNul && CSV.hasNul(src, start: start, end: hit) {
                statusOut[0] = CsvFieldStatus.nulByteRejected.rawValue
                out = CsvField(start: start, end: hit, quoted: true, endOfRow: true, valid: false)
                return len
            }
            var eor = Span<u8>(stack: 1)
            let nextCur: usize = CSV.consumeRowTerm(src, len: len, at: hit +% 1, delimiter: options.delimiter, &eor)
            statusOut[0] = CsvFieldStatus.ok.rawValue
            out = CsvField(start: start, end: hit, quoted: true, endOfRow: eor[0] != 0, valid: true)
            return nextCur
        }
        statusOut[0] = CsvFieldStatus.fieldTooLarge.rawValue
        out = CsvField(start: start, end: len, quoted: true, endOfRow: true, valid: false)
        len
    }

    private static fun scanUnquoted(
        _ src: Span<u8>, len: usize, at cursor: usize, options: CsvReadOptions,
        out: inout CsvField, statusOut: inout Span<u32>
    ) -> usize
    spec { effects no_alloc, no_recursion; requires len <= src.count && statusOut.count >= 1 } {
        let stop: usize = CSV.findSpecial4(src, from: cursor, to: len, options.delimiter, '\r', '\n', 0)
        if stop < len && src[stop] == 0 && options.rejectNul {
            statusOut[0] = CsvFieldStatus.nulByteRejected.rawValue
            out = CsvField(start: cursor, end: stop, quoted: false, endOfRow: true, valid: false)
            return len
        }
        var endPos: usize = stop
        if stop < len && src[stop] == 0 {
            endPos = CSV.findSpecial4(src, from: stop +% 1, to: len, options.delimiter, '\r', '\n', '\n')
        }
        if endPos -% cursor > options.maxFieldBytes {
            statusOut[0] = CsvFieldStatus.fieldTooLarge.rawValue
            out = CsvField(start: cursor, end: cursor +% options.maxFieldBytes, quoted: false, endOfRow: true, valid: false)
            return len
        }
        var eor = Span<u8>(stack: 1)
        let nextCur: usize = CSV.consumeRowTerm(src, len: len, at: endPos, delimiter: options.delimiter, &eor)
        statusOut[0] = CsvFieldStatus.ok.rawValue
        out = CsvField(start: cursor, end: endPos, quoted: false, endOfRow: eor[0] != 0, valid: true)
        nextCur
    }

    /// Reads one CSV field from `src[cursor..len)` using `Simd16<u8>` scanning and fail-closed `CsvReadOptions`.
    /// Writes detailed status (`CsvFieldStatus.rawValue`) into `statusOut[0]` and returns the next cursor.
    pub static fun nextFieldChecked(
        _ src: Span<u8>, len: usize, at cursor: usize, options: CsvReadOptions,
        out: inout CsvField, statusOut: inout Span<u32>
    ) -> usize
    spec { effects no_alloc, no_recursion; requires len <= src.count && statusOut.count >= 1 } {
        if cursor >= len {
            statusOut[0] = CsvFieldStatus.eof.rawValue
            out = CsvField(start: len, end: len, quoted: false, endOfRow: true, valid: false)
            return len
        }
        if src[cursor] == '"' {
            return CSV.scanQuoted(src, len: len, at: cursor, options: options, &out, &statusOut)
        }
        CSV.scanUnquoted(src, len: len, at: cursor, options: options, &out, &statusOut)
    }

    /// Reads one CSV field from `src[cursor..len)` using `Simd16<u8>` scanning (`defaults()`, NUL-safe).
    pub static fun nextField(
        _ src: Span<u8>, len: usize, at cursor: usize, delimiter: u8, out: inout CsvField
    ) -> usize
    spec { effects no_alloc, no_recursion; requires len <= src.count } {
        var st = Span<u32>(stack: 1)
        let opts = CsvReadOptions(delimiter: delimiter, maxFieldBytes: 1_048_576, maxColumns: 1024, rejectNul: true)
        CSV.nextFieldChecked(src, len: len, at: cursor, options: opts, &out, &st)
    }

    private static fun isFullwidthTrigger(_ src: Span<u8>, at i: usize, length n: usize) -> bool
    spec { effects no_alloc, no_recursion; requires n <= src.count } {
        if i +% 2 >= n || src[i] != 0xEF || src[i +% 1] != 0xBC { return false }
        let b2: u8 = src[i +% 2]
        // Fullwidth ＋ (U+FF0B=8B), － (U+FF0D=8D), ＝ (U+FF1D=9D), ＠ (U+FF20=A0)
        b2 == 0x8B || b2 == 0x8D || b2 == 0x9D || b2 == 0xA0
    }

    private static fun isAsciiFormulaByte(_ b: u8) -> bool
    spec { effects no_alloc, no_recursion } {
        b == '=' || b == '+' || b == '-' || b == '@' || b == '\t' || b == '\r' || b == '\n' || b == 0x0B || b == 0x0C
    }

    /// Returns `true` iff `src[0..n)` begins (optionally after ASCII spaces or UTF-8 NBSP `0xC2 0xA0`) with an OWASP CWE-1236
    /// spreadsheet formula trigger (`=`, `+`, `-`, `@`, `\t`, `\r`, `\n`, `\v` `0x0B`, `\f` `0x0C`, or fullwidth `＝＋－＠`, `F-14`).
    pub static fun isFormulaTrigger(_ src: Span<u8>, length n: usize) -> bool
    spec { effects no_alloc, no_recursion; requires n <= src.count } {
        if n == 0 { return false }
        var i: usize = 0
        while i < n limit 65_536 {
            if src[i] == ' ' { i +%= 1 }
            else if i +% 1 < n && src[i] == 0xC2 && src[i +% 1] == 0xA0 { i +%= 2 }
            else { break }
        }
        if i >= n { return false }
        CSV.isAsciiFormulaByte(src[i]) || CSV.isFullwidthTrigger(src, at: i, length: n)
    }

    private static fun needsQuoting(_ src: Span<u8>, length n: usize, delimiter: u8) -> bool
    spec { effects no_alloc, no_recursion; requires n <= src.count } {
        if n == 0 { return false }
        CSV.findSpecial4(src, from: 0, to: n, delimiter, '"', '\r', '\n') < n
    }

    private static fun writeQuotedBody(out: inout Span<u8>, at cursor: usize, _ src: Span<u8>, length n: usize, formula: bool) -> usize
    spec { effects no_alloc, no_recursion; requires n <= src.count } {
        // Reserve at least 2 bytes for opening & closing `"` so a truncated write NEVER emits an unclosed quote!
        if cursor +% 2 > out.count { return cursor }
        let bodyLimit: usize = out.count -% 1
        var wp: usize = cursor
        out[wp] = '"'
        wp +%= 1
        if formula && wp < bodyLimit { out[wp] = '\''
            wp +%= 1 }
        for i in 0..n {
            if src[i] == '"' {
                if wp +% 2 <= bodyLimit { out[wp] = '"'
                    out[wp +% 1] = '"'
                    wp +%= 2 }
                else { break }
            } else if wp < bodyLimit { out[wp] = src[i]
                wp +%= 1 }
            else { break }
        }
        out[wp] = '"'
        wp +% 1
    }

    /// Writes `src[0..n)` into `out[cursor..)` with RFC 4180 quoting and optional CWE-1236 formula neutralization.
    pub static fun writeFieldSafe(
        out: inout Span<u8>, at cursor: usize, _ src: Span<u8>, length n: usize, options: CsvWriteOptions
    ) -> usize
    spec { effects no_alloc, no_recursion; requires n <= src.count } {
        let formula: bool = options.neutralizeFormulas && CSV.isFormulaTrigger(src, length: n)
        if formula || CSV.needsQuoting(src, length: n, delimiter: options.delimiter) {
            return CSV.writeQuotedBody(&out, at: cursor, src, length: n, formula: formula)
        }
        var wp: usize = cursor
        for i in 0..n {
            if wp >= out.count { return wp }
            out[wp] = src[i]
            wp +%= 1
        }
        wp
    }

    /// Writes `src[0..n)` into `out[cursor..)` with RFC 4180 quoting (raw mode, `neutralizeFormulas = false`).
    pub static fun writeField(out: inout Span<u8>, at cursor: usize, _ src: Span<u8>, length n: usize, delimiter: u8) -> usize
    spec { effects no_alloc, no_recursion; requires n <= src.count } {
        CSV.writeFieldSafe(&out, at: cursor, src, length: n, options: CsvWriteOptions(delimiter: delimiter, neutralizeFormulas: false))
    }

    private static fun writeQuotedStream(to out: inout some TextOutputStream, _ src: Span<u8>, formula: bool) -> bool
    spec { effects no_alloc, no_recursion } {
        if !TextStreamFmt.writeByte(to: &out, '"') { return false }
        if formula && !TextStreamFmt.writeByte(to: &out, '\'') { return false }
        var seg: usize = 0
        for i in 0..src.count {
            if src[i] == '"' {
                if !out.write(text: src[seg..i]) || !out.write(text: b"\"\"") { return false }
                seg = i +% 1
            }
        }
        out.write(text: src[seg..src.count]) && TextStreamFmt.writeByte(to: &out, '"')
    }

    /// Streams one RFC 4180 CSV field directly into any `inout some TextOutputStream` (`TextSpanSink` 0-alloc or `String`)
    /// with OWASP CWE-1236 formula-injection neutralization (`options = CsvWriteOptions.safe()` by default).
    pub static fun writeField(
        to out: inout some TextOutputStream,
        _ src: Span<u8>,
        options: CsvWriteOptions = CsvWriteOptions.safe()
    ) -> bool
    spec { effects no_alloc, no_recursion } {
        let formula: bool = options.neutralizeFormulas && CSV.isFormulaTrigger(src, length: src.count)
        if !formula && !CSV.needsQuoting(src, length: src.count, delimiter: options.delimiter) {
            return out.write(text: src)
        }
        CSV.writeQuotedStream(to: &out, src, formula: formula)
    }

    /// Buffer-free CSV field unescaper returning an owned `String` (collapses `""` -> `"`, inline SSO for `<= 16 B`).
    pub static fun unescapeString(_ src: Span<u8>, start: usize, end: usize) -> String
    spec { requires start <= end && end <= src.count } {
        let cap: usize = end -% start
        var out = String(capacity: cap)
        var i: usize = start
        while i < end limit cap +% 1 {
            let b: u8 = src[i]
            out.append(b)
            i +%= (b == '"' && i +% 1 < end && src[i +% 1] == '"') ? 2 : 1
        }
        out
    }
}

suite "al.std.encoding.csv — SIMD RFC 4180 CSV & CWE-1236 Formula Defense" {
    test "parses quoted/unquoted/CRLF/TSV fields via Simd16<u8> and rejects unterminated/NUL/oversized" {
        let src: Span<u8> = b"name,note,score\r\n\"Ada, L.\",\"said \"\"hi\"\"\",100\r\nBob,,42"
        var f = CsvField(start: 0, end: 0, quoted: false, endOfRow: false, valid: false)
        var cur: usize = 0
        cur = CSV.nextField(src, len: src.count, at: cur, delimiter: ',', &f)
        expect(f.valid && !f.quoted && !f.endOfRow && f.end -% f.start == 4)
        cur = CSV.nextField(src, len: src.count, at: cur, delimiter: ',', &f)
        expect(f.valid && !f.endOfRow && f.end -% f.start == 4)
        cur = CSV.nextField(src, len: src.count, at: cur, delimiter: ',', &f)
        expect(f.valid && f.endOfRow && f.end -% f.start == 5)
        cur = CSV.nextField(src, len: src.count, at: cur, delimiter: ',', &f)
        expect(f.valid && f.quoted && !f.endOfRow && f.end -% f.start == 7)
        cur = CSV.nextField(src, len: src.count, at: cur, delimiter: ',', &f)
        expect(f.valid && f.quoted && !f.endOfRow)
        var unesc = Span<u8>(stack: 32)
        let ulen: usize = CSV.unescape(src, start: f.start, end: f.end, &unesc)
        expect(ulen == 9 && unesc[5] == '"' && unesc[6] == 'h' && unesc[8] == '"')
        cur = CSV.nextField(src, len: src.count, at: cur, delimiter: ',', &f)
        expect(f.valid && f.endOfRow && f.end -% f.start == 3)
        cur = CSV.nextField(src, len: src.count, at: cur, delimiter: ',', &f)
        expect(f.valid && !f.endOfRow && f.end -% f.start == 3)
        cur = CSV.nextField(src, len: src.count, at: cur, delimiter: ',', &f)
        expect(f.valid && !f.endOfRow && f.end == f.start)
        cur = CSV.nextField(src, len: src.count, at: cur, delimiter: ',', &f)
        expect(f.valid && f.endOfRow && f.end -% f.start == 2)
        cur = CSV.nextField(src, len: src.count, at: cur, delimiter: ',', &f)
        expect(!f.valid)

        // Reject unterminated quote, NUL byte, and fieldTooLarge budget
        var st = Span<u32>(stack: 1)
        let badQ: Span<u8> = b"\"unterminated"
        let _q: usize = CSV.nextFieldChecked(badQ, len: badQ.count, at: 0, options: CsvReadOptions.defaults(), &f, &st)
        expect(!f.valid && st[0] == CsvFieldStatus.unterminatedQuote.rawValue)

        let nulRow: Span<u8> = [0x61, 0x00, 0x62, 0x2C, 0x63]
        let _n: usize = CSV.nextFieldChecked(nulRow, len: nulRow.count, at: 0, options: CsvReadOptions.defaults(), &f, &st)
        expect(!f.valid && st[0] == CsvFieldStatus.nulByteRejected.rawValue)

        let tinyOpts = CsvReadOptions(delimiter: ',', maxFieldBytes: 4, maxColumns: 8, rejectNul: true)
        let _o: usize = CSV.nextFieldChecked(b"abcdef,1", len: 8, at: 0, options: tinyOpts, &f, &st)
        expect(!f.valid && st[0] == CsvFieldStatus.fieldTooLarge.rawValue)
    }

    test "writeFieldSafe neutralizes CWE-1236 spreadsheet formulas while preserving raw writeField" {
        var out = Span<u8>(stack: 64)
        let evil: Span<u8> = b"=CMD|' /C calc'!A0"
        let nSafe: usize = CSV.writeFieldSafe(&out, at: 0, evil, length: evil.count, options: CsvWriteOptions.safe())
        expect(nSafe == evil.count +% 3 && out[0] == '"' && out[1] == '\'' && out[2] == '=' && out[nSafe -% 1] == '"')
        expect(CSV.isFormulaTrigger(b"  +1+1", length: 6) && CSV.isFormulaTrigger(b"@SUM(1)", length: 7))
        expect(!CSV.isFormulaTrigger(b"hello", length: 5))

        let plain: Span<u8> = b"hello"
        let n1: usize = CSV.writeField(&out, at: 0, plain, length: plain.count, delimiter: ',')
        expect(n1 == 5 && out[0] == 'h' && out[4] == 'o')
        let special: Span<u8> = b"a,\"b\""
        let n2: usize = CSV.writeField(&out, at: 0, special, length: special.count, delimiter: ',')
        expect(n2 == 9 && out[0] == '"' && out[3] == '"' && out[4] == '"' && out[8] == '"')

        // Multi-64B-chunk movemask64 parity across all chunk boundaries (0..257)
        let lens: Span<usize> = [0, 1, 15, 16, 31, 32, 63, 64, 65, 127, 128, 129, 257]
        var big = Span<u8>(stack: 258)
        for li in 0..lens.count {
            let n: usize = lens[li]
            for k in 0..n { big[k] = 'a' }
            big[n] = ','
            var rf = CsvField(start: 0, end: 0, quoted: false, endOfRow: false, valid: false)
            let nextC: usize = CSV.nextField(big, len: n +% 1, at: 0, delimiter: ',', &rf)
            expect(rf.valid && !rf.quoted && rf.start == 0 && rf.end == n && !rf.endOfRow && nextC == n +% 1)
        }
        let longRow: Span<u8> = b"abcdefghijklmnopqrstuvwxyz0123456789_long_field,\"quoted_0123456789_abcdef_\"\"end\"\"\",tail\r\n"
        var lf = CsvField(start: 0, end: 0, quoted: false, endOfRow: false, valid: false)
        var lc: usize = CSV.nextField(longRow, len: longRow.count, at: 0, delimiter: ',', &lf)
        expect(lf.valid && !lf.quoted && lf.start == 0 && lf.end == 47 && !lf.endOfRow)
        lc = CSV.nextField(longRow, len: longRow.count, at: lc, delimiter: ',', &lf)
        expect(lf.valid && lf.quoted && lf.start == 49 && lf.end == 81 && !lf.endOfRow)
        lc = CSV.nextField(longRow, len: longRow.count, at: lc, delimiter: ',', &lf)
        expect(lf.valid && !lf.quoted && lf.end -% lf.start == 4 && lf.endOfRow)
    }
}
