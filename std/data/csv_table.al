/// Vectorized SIMD CSV <-> Arrow-aligned `Table` loader & CWE-1236-safe exporter (`al.std.data.csv_table`, `proven mod`).
///
/// Reuses `Simd16<u8>` `CSV.nextFieldChecked`, `AsciiNum.parseI64Checked` / `parseF64Checked`, UTF-8 BOM
/// stripping, automatic schema inference (`int64` -> `float64` -> `utf8` with Arrow validity-bit nulls on
/// empty/`null`/`NA` cells), DoS caps (`maxRows`, `maxColumns`, `maxFieldBytes`, `rejectNul`), and
/// OWASP CWE-1236 formula-neutralized CSV export (`CsvTable.toCsvSafe`).
///
/// ```al
/// let raw: Span<u8> = b"region,qty,price\nus,2,10.5\neu,3,20.0\n"
/// var t: Table = CsvTable.fromCsv(raw)
/// expect(t.rowCount == 2 && t.columnCount == 3 && t.sumI64Checked(1).value == 5)
/// t.release()
/// ```
proven mod al.std.data.csv_table

use al.std.collections.array
use al.std.data.column
use al.std.data.table
use al.std.encoding.csv
use al.std.math.stats
use al.std.text.ascii_num
use al.std.text.string
use al.std.text.string_fmt
use al.std.text.text_stream

/// SIMD CSV loader and CWE-1236 formula-safe exporter for `Table` (`proven mod`, zero leaks).
pub struct CsvTable: Sendable {
    @inline(always)
    private static fun countQuotedRange(_ src: Span<u8>, from start: usize, len n: usize, quote: u8, inQuote: inout bool) -> usize
    spec { effects no_alloc, no_recursion; requires start <= src.count && n <= src.count -% start } {
        var rows: usize = 0
        for j in 0..n {
            let b: u8 = src[start +% j]
            if b == quote { inQuote = !inQuote }
            else if !inQuote && b == '\n' { rows +%= 1 }
        }
        rows
    }

    /// Single-proxy `@target(simd)` 64B `anyNonzero + movemask64` + 16B CSV row counter (counts unquoted `\n` newlines).
    pub @target(simd) static fun countUnquotedNewlines(_ src: Span<u8>, from start: usize, quote: u8) -> usize
    spec { effects no_alloc, no_recursion; requires start <= src.count && src.count <= 1_000_000_000 } {
        let count: usize = src.count
        let vQt = Simd16<u8>.splat(quote)
        let vLF = Simd16<u8>.splat('\n')
        var inQuote = false
        var rows: usize = 0
        var i: usize = start
        while i + 64 <= count invariant i <= count limit count - i {
            let c0 = Simd16<u8>.load(src, at: i)
            let c1 = Simd16<u8>.load(src, at: i +% 16)
            let c2 = Simd16<u8>.load(src, at: i +% 32)
            let c3 = Simd16<u8>.load(src, at: i +% 48)
            if (c0.eqMask(vQt) | c1.eqMask(vQt) | c2.eqMask(vQt) | c3.eqMask(vQt)).anyNonzero() {
                rows +%= CsvTable.countQuotedRange(src, from: i, len: 64, quote: quote, &inQuote)
            } else if !inQuote {
                let l0 = c0.eqMask(vLF)
                let l1 = c1.eqMask(vLF)
                let l2 = c2.eqMask(vLF)
                let l3 = c3.eqMask(vLF)
                if (l0 | l1 | l2 | l3).anyNonzero() { rows +%= Bits.popcount64(l0.movemask64(l1, l2, l3)) as usize }
            }
            i += 64
        }
        while i + 16 <= count invariant i <= count limit count - i {
            let chunk = Simd16<u8>.load(src, at: i)
            if chunk.eqMask(vQt).anyNonzero() { rows +%= CsvTable.countQuotedRange(src, from: i, len: 16, quote: quote, &inQuote) }
            else if !inQuote { rows +%= Bits.popcount32(chunk.eqMask(vLF).movemask() & 0xFFFF) as usize }
            i += 16
        }
        rows +% CsvTable.countQuotedRange(src, from: i, len: count -% i, quote: quote, &inQuote)
    }

    /// Single-proxy `@target(scalar)` fallback for `countUnquotedNewlines`.
    pub @target(scalar) static fun countUnquotedNewlines(_ src: Span<u8>, from start: usize, quote: u8) -> usize
    spec { effects no_alloc, no_recursion; requires start <= src.count && src.count <= 1_000_000_000 } {
        var inQuote = false
        CsvTable.countQuotedRange(src, from: start, len: src.count -% start, quote: quote, &inQuote)
    }

    @inline(always)
    private static fun delimMask16(_ c: Simd16<u8>, _ vDel: Simd16<u8>, _ vLF: Simd16<u8>, _ vCR: Simd16<u8>) -> Simd16<u8>
    spec { effects no_alloc, no_recursion } { c.eqMask(vDel) | c.eqMask(vLF) | c.eqMask(vCR) }

    /// Single-proxy `@target(simd)` 64B `anyNonzero + movemask64 + trailingZeros64` + 16B CSV delimiter/newline scanner.
    pub @target(simd) static fun findNextDelimiter(_ src: Span<u8>, from start: usize, delimiter: u8) -> usize
    spec { effects no_alloc, no_recursion; requires start <= src.count && src.count <= 1_000_000_000; ensures result <= src.count } {
        let count: usize = src.count
        let vDel = Simd16<u8>.splat(delimiter)
        let vLF = Simd16<u8>.splat('\n')
        let vCR = Simd16<u8>.splat('\r')
        var i: usize = start
        while i + 64 <= count invariant i <= count limit count - i {
            let m0 = CsvTable.delimMask16(Simd16<u8>.load(src, at: i), vDel, vLF, vCR)
            let m1 = CsvTable.delimMask16(Simd16<u8>.load(src, at: i +% 16), vDel, vLF, vCR)
            let m2 = CsvTable.delimMask16(Simd16<u8>.load(src, at: i +% 32), vDel, vLF, vCR)
            let m3 = CsvTable.delimMask16(Simd16<u8>.load(src, at: i +% 48), vDel, vLF, vCR)
            if (m0 | m1 | m2 | m3).anyNonzero() {
                let hit: usize = i +% (Bits.trailingZeros64(m0.movemask64(m1, m2, m3)) as usize)
                return hit <= count ? hit : count
            }
            i += 64
        }
        while i + 16 <= count invariant i <= count limit count - i {
            let m: u32 = CsvTable.delimMask16(Simd16<u8>.load(src, at: i), vDel, vLF, vCR).movemask() & 0xFFFF
            if m != 0 {
                let hit: usize = i +% (Bits.trailingZeros32(m) as usize)
                return hit <= count ? hit : count
            }
            i += 16
        }
        while i < count invariant i <= count limit 16 {
            let b: u8 = src[i]
            if b == delimiter || b == '\n' || b == '\r' { return i }
            i += 1
        }
        count
    }

    /// Single-proxy `@target(scalar)` fallback for `findNextDelimiter`.
    pub @target(scalar) static fun findNextDelimiter(_ src: Span<u8>, from start: usize, delimiter: u8) -> usize
    spec { effects no_alloc, no_recursion; requires start <= src.count && src.count <= 1_000_000_000; ensures result <= src.count } {
        for i in start..src.count {
            let b: u8 = src[i]
            if b == delimiter || b == '\n' || b == '\r' { return i }
        }
        src.count
    }

    private static fun isNullLiteral(_ src: Span<u8>, start: usize, end: usize) -> bool
    spec { effects no_alloc, no_recursion
    requires start <= end && end <= src.count } {
        let len: usize = end -% start
        if len == 0 { return true }
        if len == 2 && src[start] == 'N' && src[start +% 1] == 'A' { return true }
        len == 4 && src[start] == 'n' && src[start +% 1] == 'u' && src[start +% 2] == 'l' && src[start +% 3] == 'l'
    }

    private static fun stripBom(_ src: Span<u8>) -> usize
    spec { effects no_alloc, no_recursion } {
        (src.count >= 3 && src[0] == 0xEF && src[1] == 0xBB && src[2] == 0xBF) ? 3 : 0
    }

    private static fun appendUnescaped(_ src: Span<u8>, start: usize, end: usize, dst: inout StringColumn) {
        let need: usize = end -% start
        if need <= 256 {
            var tmp = Span<u8>(stack: 256)
            let uLen: usize = CSV.unescape(src, start: start, end: end, &tmp)
            dst.appendBytes(tmp[0..uLen])
            return
        }
        var dyn = Span<u8>(heap: need)
        defer { dyn.deallocate() }
        let uLen: usize = CSV.unescape(src, start: start, end: end, &dyn)
        dst.appendBytes(dyn[0..uLen])
    }

    private static fun parseHeaderRow(
        _ src: Span<u8>, at start: usize, options: CsvReadOptions,
        hdrNames: inout StringColumn, okOut: inout Span<u8>
    ) -> usize {
        var cur: usize = start
        var f = CsvField(start: 0, end: 0, quoted: false, endOfRow: false, valid: false)
        var st = Span<u32>(stack: 1)
        while cur < src.count limit 4096 {
            cur = CSV.nextFieldChecked(src, len: src.count, at: cur, options: options, &f, &st)
            if !f.valid { okOut[0] = 0
                return cur }
            if hdrNames.count >= options.maxColumns { okOut[0] = 0
                return cur }
            if f.quoted { CsvTable.appendUnescaped(src, start: f.start, end: f.end, &hdrNames) }
            else { hdrNames.appendBytes(src[f.start..f.end]) }
            if f.endOfRow { okOut[0] = 1
                return cur }
        }
        okOut[0] = hdrNames.count > 0 ? 1 : 0
        cur
    }

    private static fun updateInferredKind(_ src: Span<u8>, _ f: CsvField, curK: u64) -> u64 {
        if f.quoted { return 2 }
        if CsvTable.isNullLiteral(src, start: f.start, end: f.end) { return curK }
        if curK == 0 {
            if AsciiNum.parseI64Checked(src, start: f.start, end: f.end).valid { return 0 }
            return AsciiNum.parseF64Checked(src, start: f.start, end: f.end).valid ? 1 : 2
        }
        if curK == 1 && !AsciiNum.parseF64Checked(src, start: f.start, end: f.end).valid { return 2 }
        curK
    }

    private static fun inferColumnKinds(
        _ src: Span<u8>, dataStart: usize, colCount: usize, options: CsvReadOptions, maxRows: usize,
        kinds: inout Array<u64>, rowCountOut: inout Span<usize>
    ) -> bool {
        for _ in 0..colCount { kinds.append(0) }
        var cur: usize = dataStart
        var rows: usize = 0
        var f = CsvField(start: 0, end: 0, quoted: false, endOfRow: false, valid: false)
        var st = Span<u32>(stack: 1)
        while cur < src.count limit 10_000_000 {
            if rows >= maxRows { return false }
            var c: usize = 0
            while cur < src.count limit 4096 {
                cur = CSV.nextFieldChecked(src, len: src.count, at: cur, options: options, &f, &st)
                if !f.valid { return false }
                if c < colCount {
                    let curK: u64 = kinds.get(c)
                    kinds.set(c, CsvTable.updateInferredKind(src, f, curK: curK))
                }
                c +%= 1
                if f.endOfRow { break }
            }
            rows +%= 1
        }
        rowCountOut[0] = rows
        true
    }

    private static fun parseI64Col(
        _ src: Span<u8>, dataStart: usize, targetCol: usize, rowCount: usize,
        options: CsvReadOptions, colName: Span<u8>, out: inout Table
    ) {
        var cur: usize = dataStart
        var f = CsvField(start: 0, end: 0, quoted: false, endOfRow: false, valid: false)
        var st = Span<u32>(stack: 1)
        var ic = Int64Column(capacity: rowCount)
        for _ in 0..rowCount {
            var c: usize = 0
            var saw = false
            while cur < src.count limit 4096 {
                cur = CSV.nextFieldChecked(src, len: src.count, at: cur, options: options, &f, &st)
                if c == targetCol {
                    saw = true
                    let p: ParsedI64 = (f.valid && !CsvTable.isNullLiteral(src, start: f.start, end: f.end))
                        ? AsciiNum.parseI64Checked(src, start: f.start, end: f.end)
                        : ParsedI64(value: 0, valid: false, overflowed: false)
                    if p.valid { ic.append(p.value) } else { ic.appendNull() }
                }
                c +%= 1
                if f.endOfRow || !f.valid { break }
            }
            if !saw { ic.appendNull() }
        }
        let _ok: bool = out.addInt64Column(colName, ic)
        ic.release()
    }

    private static fun parseF64Col(
        _ src: Span<u8>, dataStart: usize, targetCol: usize, rowCount: usize,
        options: CsvReadOptions, colName: Span<u8>, out: inout Table
    ) {
        var cur: usize = dataStart
        var f = CsvField(start: 0, end: 0, quoted: false, endOfRow: false, valid: false)
        var st = Span<u32>(stack: 1)
        var fc = Float64Column(capacity: rowCount)
        for _ in 0..rowCount {
            var c: usize = 0
            var saw = false
            while cur < src.count limit 4096 {
                cur = CSV.nextFieldChecked(src, len: src.count, at: cur, options: options, &f, &st)
                if c == targetCol {
                    saw = true
                    let p: ParsedF64 = (f.valid && !CsvTable.isNullLiteral(src, start: f.start, end: f.end))
                        ? AsciiNum.parseF64Checked(src, start: f.start, end: f.end)
                        : ParsedF64(value: 0.0, valid: false, overflowed: false)
                    if p.valid { fc.append(p.value) } else { fc.appendNull() }
                }
                c +%= 1
                if f.endOfRow || !f.valid { break }
            }
            if !saw { fc.appendNull() }
        }
        let _ok: bool = out.addFloat64Column(colName, fc)
        fc.release()
    }

    private static fun parseStrCol(
        _ src: Span<u8>, dataStart: usize, targetCol: usize, rowCount: usize,
        options: CsvReadOptions, colName: Span<u8>, out: inout Table
    ) {
        var cur: usize = dataStart
        var f = CsvField(start: 0, end: 0, quoted: false, endOfRow: false, valid: false)
        var st = Span<u32>(stack: 1)
        var sc = StringColumn(capacity: rowCount)
        for _ in 0..rowCount {
            var c: usize = 0
            var saw = false
            while cur < src.count limit 4096 {
                cur = CSV.nextFieldChecked(src, len: src.count, at: cur, options: options, &f, &st)
                if c == targetCol {
                    saw = true
                    if f.valid && f.quoted { CsvTable.appendUnescaped(src, start: f.start, end: f.end, &sc) }
                    else if f.valid && !CsvTable.isNullLiteral(src, start: f.start, end: f.end) { sc.appendBytes(src[f.start..f.end]) }
                    else { sc.appendNull() }
                }
                c +%= 1
                if f.endOfRow || !f.valid { break }
            }
            if !saw { sc.appendNull() }
        }
        let _ok: bool = out.addStringColumn(colName, sc)
        sc.release()
    }

    private static fun parseOneColumn(
        _ src: Span<u8>, dataStart: usize, targetCol: usize, kind: u64, rowCount: usize,
        options: CsvReadOptions, colName: Span<u8>, out: inout Table
    ) {
        if kind == 0 { CsvTable.parseI64Col(src, dataStart: dataStart, targetCol: targetCol, rowCount: rowCount, options: options, colName: colName, &out) }
        else if kind == 1 { CsvTable.parseF64Col(src, dataStart: dataStart, targetCol: targetCol, rowCount: rowCount, options: options, colName: colName, &out) }
        else { CsvTable.parseStrCol(src, dataStart: dataStart, targetCol: targetCol, rowCount: rowCount, options: options, colName: colName, &out) }
    }

    /// Parses RFC 4180 CSV bytes into an Arrow-aligned `Table` using `Simd16<u8>` scanning and DoS budgets.
    /// Fails closed (returns empty `Table`) on unterminated quotes, embedded `NUL`, or `maxRows`/`maxColumns`/`maxFieldBytes` overflow.
    pub static fun fromCsv(
        _ src: Span<u8>, options: CsvReadOptions = CsvReadOptions.defaults(), maxRows: usize = 10_000_000
    ) -> Table {
        if src.count == 0 { return Table() }
        let start: usize = CsvTable.stripBom(src)
        var hdrNames = StringColumn()
        var kinds = Array<u64>()
        defer { hdrNames.release() }
        defer { kinds.release() }
        var okHdr = Span<u8>(stack: 1)
        let dataStart: usize = CsvTable.parseHeaderRow(src, at: start, options: options, &hdrNames, &okHdr)
        if okHdr[0] == 0 || hdrNames.count == 0 { return Table() }
        var rowCnt = Span<usize>(stack: 1)
        if !CsvTable.inferColumnKinds(src, dataStart: dataStart, colCount: hdrNames.count, options: options, maxRows: maxRows, &kinds, &rowCnt) {
            return Table()
        }
        var out = Table()
        for c in 0..hdrNames.count {
            CsvTable.parseOneColumn(src, dataStart: dataStart, targetCol: c, kind: kinds.get(c), rowCount: rowCnt[0], options: options, colName: hdrNames.sliceAt(c), &out)
        }
        out
    }

    private static fun appendSafeField(sb: inout String, _ raw: Span<u8>, options: CsvWriteOptions) {
        let cap: usize = raw.count *% 2 +% 8
        var tmp = Span<u8>(heap: cap)
        defer { tmp.deallocate() }
        let n: usize = CSV.writeFieldSafe(&tmp, at: 0, raw, length: raw.count, options: options)
        sb.appendBytes(tmp[0..n])
    }

    /// Exports `table` to RFC 4180 CSV with OWASP CWE-1236 spreadsheet formula neutralization on string columns
    /// (preserving negative numbers like `-42.5` cleanly on numeric columns!).
    pub static fun toCsvSafe(_ table: Table, options: CsvWriteOptions = CsvWriteOptions.safe()) -> String {
        var sb = String(capacity: 256)
        let cols: usize = table.columnCount
        for c in 0..cols {
            if c > 0 { sb.append(options.delimiter) }
            CsvTable.appendSafeField(&sb, table.columnName(c), options: options)
        }
        sb.append('\n')
        for r in 0..table.rowCount {
            for c in 0..cols {
                if c > 0 { sb.append(options.delimiter) }
                if table.isNull(col: c, row: r) { continue }
                let k: ColumnKind = table.columnKind(c)
                if k == .int64 { sb.appendI64(table.getI64(col: c, row: r)) }
                else if k == .float64 {
                    let v: f64 = table.getF64(col: c, row: r)
                    if Stats.isFinite(v) { sb.appendFixed(v, decimals: 6) }
                } else { CsvTable.appendSafeField(&sb, table.getStr(col: c, row: r), options: options) }
            }
            sb.append('\n')
        }
        sb
    }

    private static fun writeCsvCell(to out: inout some TextOutputStream, _ table: Table, col: usize, row: usize, options: CsvWriteOptions) -> bool {
        if table.isNull(col: col, row: row) { return true }
        let k: ColumnKind = table.columnKind(col)
        if k == .int64 {
            var ib = Span<u8>(stack: 24)
            let n: usize = TextFormatBuf.formatI64(table.getI64(col: col, row: row), into: &ib)
            return out.write(text: ib[0..n])
        }
        if k == .float64 {
            let v: f64 = table.getF64(col: col, row: row)
            if !Stats.isFinite(v) { return true }
            var fb = Span<u8>(stack: 32)
            let n: usize = StringFmt.formatFixed(v, decimals: 6, &fb)
            return out.write(text: fb[0..n])
        }
        let raw: Span<u8> = table.getStr(col: col, row: row)
        if raw.count <= 256 {
            var tmp = Span<u8>(stack: 520)
            let n: usize = CSV.writeFieldSafe(&tmp, at: 0, raw, length: raw.count, options: options)
            return out.write(text: tmp[0..n])
        }
        var dyn = Span<u8>(heap: raw.count *% 2 +% 8)
        defer { dyn.deallocate() }
        let n: usize = CSV.writeFieldSafe(&dyn, at: 0, raw, length: raw.count, options: options)
        out.write(text: dyn[0..n])
    }

    private static fun writeSafeCsvHeader(to out: inout some TextOutputStream, _ raw: Span<u8>, options: CsvWriteOptions) -> bool {
        if raw.count <= 256 {
            var tmp = Span<u8>(stack: 520)
            let n: usize = CSV.writeFieldSafe(&tmp, at: 0, raw, length: raw.count, options: options)
            return out.write(text: tmp[0..n])
        }
        var dyn = Span<u8>(heap: raw.count *% 2 +% 8)
        defer { dyn.deallocate() }
        let n: usize = CSV.writeFieldSafe(&dyn, at: 0, raw, length: raw.count, options: options)
        out.write(text: dyn[0..n])
    }

    /// Streams `table` as RFC 4180 CSV with OWASP CWE-1236 formula neutralization straight into any `TextOutputStream`
    /// (`TextSpanSink` 0-alloc, `String`, `File`; byte-for-byte identical to `toCsvSafe`).
    pub static fun writeCsvSafe(
        to out: inout some TextOutputStream, _ table: Table, options: CsvWriteOptions = CsvWriteOptions.safe()
    ) -> bool {
        let cols: usize = table.columnCount
        var sep = Span<u8>(stack: 1)
        sep[0] = options.delimiter
        for c in 0..cols {
            if c > 0 { guard out.write(text: sep) else { return false } }
            guard CsvTable.writeSafeCsvHeader(to: &out, table.columnName(c), options: options) else { return false }
        }
        guard out.write(text: b"\n") else { return false }
        for r in 0..table.rowCount {
            for c in 0..cols {
                if c > 0 { guard out.write(text: sep) else { return false } }
                guard CsvTable.writeCsvCell(to: &out, table, col: c, row: r, options: options) else { return false }
            }
            guard out.write(text: b"\n") else { return false }
        }
        true
    }
}

suite "al.std.data.csv_table — Single-Proxy SIMD CSV Delimiter/Newline Scan & Round-Trip" {
    test "countUnquotedNewlines & findNextDelimiter parity across empty, quoted newlines & odd lengths (0,1,3,5,7,15,17,33)" {
        let raw: Span<u8> = b"region,qty,price\nus,2,10.5\n\"eu\nwest\",3,20.0\nap,NA,15.25\n"
        expect(CsvTable.countUnquotedNewlines(raw, from: 0, quote: '"') == 4)
        expect(CsvTable.findNextDelimiter(raw, from: 0, delimiter: ',') == 6 && CsvTable.findNextDelimiter(raw, from: 17, delimiter: ',') == 19)
        var t: Table = CsvTable.fromCsv(raw)
        expect(t.rowCount == 3 && t.columnCount == 3 && t.sumI64Checked(1).value == 5)
        var exported: String = CsvTable.toCsvSafe(t)
        expect(exported.count > 20)
        exported.release()
        t.release()

        let lens: Span<usize> = [0, 1, 3, 5, 7, 15, 17, 33]
        var buf = Span<u8>(stack: 34)
        for li in 0..lens.count {
            let n: usize = lens[li]
            for k in 0..n { buf[k] = (k % 6 == 5) ? '\n' : ((k % 6 == 2) ? ',' : 'a') }
            let s: Span<u8> = buf[0..n]
            var refLF: usize = 0
            var refDel: usize = n
            for k in 0..n {
                if s[k] == '\n' { refLF += 1 }
                if refDel == n && (s[k] == ',' || s[k] == '\n' || s[k] == '\r') { refDel = k }
            }
            expect(CsvTable.countUnquotedNewlines(s, from: 0, quote: '"') == refLF)
            expect(CsvTable.findNextDelimiter(s, from: 0, delimiter: ',') == refDel)
        }
    }
}
