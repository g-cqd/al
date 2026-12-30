/// Arrow-aligned columnar `Table` (`al.std.data.table`, `proven mod`, zero new allocator types, zero leaks).
///
/// Stores arbitrary named typed columns (`int64`, `float64`, `utf8`) in contiguous Arrow-layout arenas
/// built strictly on `Array<T>` and `String`, with elidable per-column LSB validity bitmaps (`0` bytes
/// when a column has zero nulls), zero-copy `Span<i64>` / `Span<f64>` column slices, `Stats` integration,
/// and `TerminalSanitizer`-hardened `formatTable`.
///
/// ```al
/// var t = Table()
/// var xs = Int64Column()
/// xs.append(10)
/// xs.append(20)
/// expect(t.addInt64Column(b"x", xs) && t.rowCount == 2 && t.sumI64Checked(0).value == 30)
/// xs.release()
/// t.release()
/// ```
proven mod al.std.data.table

use al.std.collections.array
use al.std.core.ops
use al.std.crypto.siphash
use al.std.data.column
use al.std.math.stats
use al.std.text.string
use al.std.text.string_fmt
use al.std.text.terminal_sanitize
use al.std.text.text_stream

/// Linear Arrow-aligned columnar table (`8` flat 1-level fields, `0` new allocator types, deterministic `release()`).
pub linear struct Table: Releasable {
    var rowTotal: usize
    // Stride-6 metadata per column: [kind, dataOff, nullOff, nullCount, nameOff, nameLen]
    var colMeta: Array<usize>
    var colNameBytes: String
    var i64Data: Array<i64>
    var f64Bits: Array<u64>
    var strOffsets: Array<usize>
    var strBytes: String
    var nullBits: Array<u64>

    private static fun noNullSentinel() -> usize
    spec { effects no_alloc, no_recursion } { 0x7FFF_FFFF }

    /// Creates an empty `Table` with zero heap allocations.
    pub init() {
        Table(
            rowTotal: 0,
            colMeta: Array<usize>(),
            colNameBytes: String(),
            i64Data: Array<i64>(),
            f64Bits: Array<u64>(),
            strOffsets: Array<usize>(),
            strBytes: String(),
            nullBits: Array<u64>()
        )
    }

    /// Number of rows in the table.
    pub var rowCount: usize { self.rowTotal }

    /// Number of columns in the table.
    pub var columnCount: usize { self.colMeta.count / 6 }

    /// `true` iff the table has zero columns or zero rows.
    pub var isEmpty: bool { self.colMeta.count < 6 || self.rowTotal == 0 }

    /// Total words allocated in the shared elidable validity bitmap (`0` when all columns are dense!).
    pub var validityWordsAllocated: usize { self.nullBits.count }

    /// Returns the `ColumnKind` of column `col` (defaults to `.int64` if out of bounds).
    pub fun columnKind(_ col: usize) -> ColumnKind {
        let m: usize = col *% 6
        if m >= self.colMeta.count { return .int64 }
        let raw: usize = self.colMeta.get(m)
        raw == 1 ? .float64 : (raw == 2 ? .utf8 : .int64)
    }

    /// Returns zero-copy UTF-8 column name for `col` (empty span if out of bounds).
    pub fun columnName(_ col: usize) -> Span<u8> {
        let m: usize = col *% 6
        if m +% 5 >= self.colMeta.count { return b"" }
        let lo: usize = self.colMeta.get(m +% 4)
        let len: usize = self.colMeta.get(m +% 5)
        let sub = self.colNameBytes.asSubstring()
        if sub.address == 0 || len == 0 || lo +% len > sub.count { return b"" }
        unsafe { Span((sub.address +% (lo as u64)) as *u8, count: len) }
    }

    /// Finds the 0-based index of column `name`, or `-1` if not found.
    pub fun findColumn(_ name: Span<u8>) -> i64 {
        let cols: usize = self.columnCount
        var c: usize = 0
        while c < cols limit 16_384 {
            let cn: Span<u8> = self.columnName(c)
            if cn.count == name.count {
                var eq = true
                for k in 0..cn.count { if cn[k] != name[k] { eq = false
                    break } }
                if eq { return c as i64 }
            }
            c +%= 1
        }
        -1
    }

    /// Returns null count for column `col`.
    pub fun columnNullCount(_ col: usize) -> usize {
        let m: usize = col *% 6 +% 3
        m < self.colMeta.count ? self.colMeta.get(m) : 0
    }

    /// Returns `true` iff cell `(col, row)` is null (`O(1)` fast path when column has zero nulls).
    pub fun isNull(col: usize, row: usize) -> bool {
        let m: usize = col *% 6
        if m +% 5 >= self.colMeta.count || row >= self.rowTotal { return true }
        let nOff: usize = self.colMeta.get(m +% 2)
        if nOff == Table.noNullSentinel() { return false }
        let wordIdx: usize = nOff +% (row >> 6)
        if wordIdx >= self.nullBits.count { return false }
        ((self.nullBits.get(wordIdx) >> ((row & 63) as u64)) & 1) == 0
    }

    private mutating fun registerColumnMeta(_ name: Span<u8>, kind: ColumnKind, dataOff: usize, nullCount: usize, _ validity: Array<u64>) {
        let nameOff: usize = self.colNameBytes.count
        self.colNameBytes.appendBytes(name)
        let _p: Span<u8> = self.colNameBytes.asSpan()
        self.colMeta.append(kind.rawValue as usize)
        self.colMeta.append(dataOff)
        if nullCount == 0 {
            self.colMeta.append(Table.noNullSentinel())
        } else {
            let nStart: usize = self.nullBits.count
            let needWords: usize = (self.rowTotal +% 63) / 64
            for w in 0..needWords {
                self.nullBits.append(w < validity.count ? validity.get(w) : 0xFFFF_FFFF_FFFF_FFFF)
            }
            self.colMeta.append(nStart)
        }
        self.colMeta.append(nullCount)
        self.colMeta.append(nameOff)
        self.colMeta.append(name.count)
    }

    /// Copies a contiguous `Int64Column` into this `Table` (caller retains ownership of `col`). Returns `false` on row-count mismatch.
    pub mutating fun addInt64Column(_ name: Span<u8>, _ col: Int64Column) -> bool {
        if self.colMeta.count == 0 { self.rowTotal = col.count }
        else if col.count != self.rowTotal { return false }
        let startOff: usize = self.i64Data.count
        for i in 0..col.count { self.i64Data.append(col.get(at: i)) }
        self.registerColumnMeta(name, kind: .int64, dataOff: startOff, nullCount: col.nullCount, col.validity)
        true
    }

    /// Copies a contiguous `Float64Column` into this `Table` (caller retains ownership of `col`). Returns `false` on row-count mismatch.
    pub mutating fun addFloat64Column(_ name: Span<u8>, _ col: Float64Column) -> bool {
        if self.colMeta.count == 0 { self.rowTotal = col.count }
        else if col.count != self.rowTotal { return false }
        let startOff: usize = self.f64Bits.count
        for i in 0..col.count { self.f64Bits.append(Math.f64ToBits(col.get(at: i))) }
        self.registerColumnMeta(name, kind: .float64, dataOff: startOff, nullCount: col.nullCount, col.validity)
        true
    }

    /// Copies an Arrow-layout `StringColumn` into this `Table` (caller retains ownership of `col`). Returns `false` on row-count mismatch.
    pub mutating fun addStringColumn(_ name: Span<u8>, _ col: StringColumn) -> bool {
        if self.colMeta.count == 0 { self.rowTotal = col.count }
        else if col.count != self.rowTotal { return false }
        let offStart: usize = self.strOffsets.count
        self.strOffsets.append(self.strBytes.count)
        for i in 0..col.count {
            if !col.isNull(at: i) { self.strBytes.appendBytes(col.sliceAt(i)) }
            self.strOffsets.append(self.strBytes.count)
        }
        let _p: Span<u8> = self.strBytes.asSpan()
        self.registerColumnMeta(name, kind: .utf8, dataOff: offStart, nullCount: col.nullCount, col.validity)
        true
    }

    /// Returns a zero-copy `Span<i64>` over column `col` (`count == rowCount`, or empty if wrong kind/bounds).
    pub fun columnI64Span(_ col: usize) -> Span<i64> {
        let m: usize = col *% 6
        if m +% 5 >= self.colMeta.count || self.colMeta.get(m) != 0 || self.rowTotal == 0 {
            return unsafe { Span(0 as *i64, count: 0) }
        }
        let raw: Span<u8> = self.i64Data.asSpan()
        let baseOff: u64 = (self.colMeta.get(m +% 1) as u64) *% 8
        unsafe { Span((raw.rawPtr as u64 +% baseOff) as *i64, count: self.rowTotal) }
    }

    /// Returns a zero-copy `Span<f64>` over column `col` (`count == rowCount`, or empty if wrong kind/bounds).
    pub fun columnF64Span(_ col: usize) -> Span<f64> {
        let m: usize = col *% 6
        if m +% 5 >= self.colMeta.count || self.colMeta.get(m) != 1 || self.rowTotal == 0 {
            return unsafe { Span(0 as *f64, count: 0) }
        }
        let raw: Span<u8> = self.f64Bits.asSpan()
        let baseOff: u64 = (self.colMeta.get(m +% 1) as u64) *% 8
        unsafe { Span((raw.rawPtr as u64 +% baseOff) as *f64, count: self.rowTotal) }
    }

    /// Reads `i64` cell `(col, row)` (`0` if out of bounds, wrong kind, or null).
    pub fun getI64(col: usize, row: usize) -> i64 {
        let m: usize = col *% 6
        if m +% 5 >= self.colMeta.count || self.colMeta.get(m) != 0 || row >= self.rowTotal || self.isNull(col: col, row: row) {
            return 0
        }
        self.i64Data.get(self.colMeta.get(m +% 1) +% row)
    }

    /// Reads exact IEEE-754 `f64` cell `(col, row)` (`0.0` if out of bounds, wrong kind, or null).
    pub fun getF64(col: usize, row: usize) -> f64 {
        let m: usize = col *% 6
        if m +% 5 >= self.colMeta.count || self.colMeta.get(m) != 1 || row >= self.rowTotal || self.isNull(col: col, row: row) {
            return 0.0
        }
        Math.bitsToF64(self.f64Bits.get(self.colMeta.get(m +% 1) +% row))
    }

    /// Returns zero-copy UTF-8 slice for string cell `(col, row)` (empty if out of bounds, wrong kind, or null).
    pub fun getStr(col: usize, row: usize) -> Span<u8> {
        let m: usize = col *% 6
        if m +% 5 >= self.colMeta.count || self.colMeta.get(m) != 2 || row >= self.rowTotal || self.isNull(col: col, row: row) {
            return b""
        }
        let base: usize = self.colMeta.get(m +% 1)
        if base +% row +% 1 >= self.strOffsets.count { return b"" }
        let lo: usize = self.strOffsets.get(base +% row)
        let hi: usize = self.strOffsets.get(base +% row +% 1)
        let sub = self.strBytes.asSubstring()
        if sub.address == 0 || lo >= hi || hi > sub.count { return b"" }
        unsafe { Span((sub.address +% (lo as u64)) as *u8, count: hi -% lo) }
    }

    /// Returns `true` iff cells `(colA, rowA)` in `self` and `(colB, rowB)` in `other` have identical non-null keys.
    pub fun cellEquals(_ colA: usize, rowA: usize, _ other: Table, colB: usize, rowB: usize) -> bool {
        let nA: bool = self.isNull(col: colA, row: rowA)
        let nB: bool = other.isNull(col: colB, row: rowB)
        if nA || nB { return nA && nB }
        let k: ColumnKind = self.columnKind(colA)
        if k != other.columnKind(colB) { return false }
        if k == .int64 { return self.getI64(col: colA, row: rowA) == other.getI64(col: colB, row: rowB) }
        if k == .float64 {
            let a: f64 = self.getF64(col: colA, row: rowA)
            let b: f64 = other.getF64(col: colB, row: rowB)
            return (a != a && b != b) || a == b
        }
        let sa: Span<u8> = self.getStr(col: colA, row: rowA)
        let sb: Span<u8> = other.getStr(col: colB, row: rowB)
        if sa.count != sb.count { return false }
        for i in 0..sa.count { if sa[i] != sb[i] { return false } }
        true
    }

    /// Computes keyed `SipHash-1-3` for any cell `(col, row)` (canonicalizing `-0.0 -> +0.0` and `NaN` for `f64`).
    pub fun hashCell(k0: u64, k1: u64, col: usize, row: usize) -> u64 {
        if self.isNull(col: col, row: row) { return SipHash.hash13U64(k0: k0, k1: k1, 0xDEAD_0000_0000_0000) }
        let k: ColumnKind = self.columnKind(col)
        if k == .int64 { return SipHash.hash13U64(k0: k0, k1: k1, self.getI64(col: col, row: row) as u64) }
        if k == .float64 {
            let v: f64 = self.getF64(col: col, row: row)
            let bits: u64 = v != v ? 0x7FF8_0000_0000_0000 : (v == 0.0 ? 0 : Math.f64ToBits(v))
            return SipHash.hash13U64(k0: k0, k1: k1, bits)
        }
        let s: Span<u8> = self.getStr(col: col, row: row)
        SipHash.hash13(k0: k0, k1: k1, s, len: s.count)
    }

    /// Computes overflow-checked sum of `int64` column `col` (skipping nulls).
    pub fun sumI64Checked(_ col: usize) -> CheckedSumI64 {
        let m: usize = col *% 6
        if m +% 5 >= self.colMeta.count || self.colMeta.get(m) != 0 {
            return CheckedSumI64(value: 0, validCount: 0, overflowed: false)
        }
        var acc = Span<i64>(stack: 1)
        var validCnt: usize = 0
        let base: usize = self.colMeta.get(m +% 1)
        let hasN: bool = self.colMeta.get(m +% 2) != Table.noNullSentinel()
        for r in 0..self.rowTotal {
            if hasN && self.isNull(col: col, row: r) { continue }
            if !ValidityOps.checkedAddI64(acc[0], self.i64Data.get(base +% r), &acc) {
                return CheckedSumI64(value: 0, validCount: validCnt, overflowed: true)
            }
            validCnt +%= 1
        }
        CheckedSumI64(value: acc[0], validCount: validCnt, overflowed: false)
    }

    /// Computes unbounded `StatsSummary` over `float64` column `col` (zero-copy fast path when dense, `0` leaks).
    pub fun summarizeF64(_ col: usize, policy: NanPolicy = .skipNonFinite) -> StatsSummary {
        let m: usize = col *% 6
        if m +% 5 >= self.colMeta.count || self.colMeta.get(m) != 1 || self.rowTotal == 0 {
            return Stats.summarize(unsafe { Span(0 as *f64, count: 0) }, count: 0, policy: policy)
        }
        if self.colMeta.get(m +% 2) == Table.noNullSentinel() {
            let sp: Span<f64> = self.columnF64Span(col)
            return Stats.summarize(sp, count: sp.count, policy: policy)
        }
        var dense = Span<f64>(heap: self.rowTotal)
        defer { dense.deallocate() }
        var k: usize = 0
        for r in 0..self.rowTotal {
            if !self.isNull(col: col, row: r) {
                dense[k] = self.getF64(col: col, row: r)
                k +%= 1
            }
        }
        Stats.summarize(dense, count: k, policy: policy)
    }

    private static fun appendSanitizedCell(sb: inout String, _ raw: Span<u8>, maxWidth: usize) {
        var tmp = Span<u8>(stack: 512)
        let n: usize = TerminalSanitizer.writeSafe(&tmp, at: 0, raw)
        let lim: usize = n < maxWidth ? n : maxWidth
        for i in 0..lim {
            let b: u8 = tmp[i]
            sb.append(b == '|' ? '_' : b)
        }
    }

    private fun appendCellText(sb: inout String, col: usize, row: usize, maxWidth: usize) {
        if self.isNull(col: col, row: row) { sb.appendBytes(b"null")
            return }
        let k: ColumnKind = self.columnKind(col)
        if k == .int64 { sb.appendI64(self.getI64(col: col, row: row)) }
        else if k == .float64 {
            let v: f64 = self.getF64(col: col, row: row)
            if Stats.isFinite(v) { sb.appendFixed(v, decimals: 4) } else { sb.appendBytes(b"NaN") }
        } else { Table.appendSanitizedCell(&sb, self.getStr(col: col, row: row), maxWidth: maxWidth) }
    }

    /// Formats up to `maxRows` rows as a `TerminalSanitizer`-hardened Markdown/ASCII table (`0` ANSI/BiDi escapes).
    pub fun formatTable(maxRows: usize = 20, maxCellWidth: usize = 32) -> String {
        var sb = String(capacity: 256)
        let capW: usize = maxCellWidth > 0 && maxCellWidth <= 512 ? maxCellWidth : 32
        let cols: usize = self.columnCount
        sb.appendBytes(b"|")
        for c in 0..cols {
            sb.append(' ')
            Table.appendSanitizedCell(&sb, self.columnName(c), maxWidth: capW)
            sb.appendBytes(b" |")
        }
        sb.append('\n')
        sb.appendBytes(b"|")
        for _ in 0..cols { sb.appendBytes(b"---|") }
        sb.append('\n')
        let showRows: usize = self.rowTotal < maxRows ? self.rowTotal : maxRows
        for r in 0..showRows {
            sb.appendBytes(b"|")
            for c in 0..cols {
                sb.append(' ')
                self.appendCellText(&sb, col: c, row: r, maxWidth: capW)
                sb.appendBytes(b" |")
            }
            sb.append('\n')
        }
        sb
    }

    private static fun writeMarkdownEscaped(to out: inout some TextOutputStream, _ raw: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion } {
        var clean = Span<u8>(stack: 512)
        let n: usize = TerminalSanitizer.writeSafe(&clean, at: 0, raw, allowNewlineTab: true)
        var seg: usize = 0
        for i in 0..n {
            let b: u8 = clean[i]
            if b == '|' || b == '\n' || b == '\r' || b == '\t' {
                if i > seg { guard out.write(text: clean[seg..i]) else { return false } }
                let rep: Span<u8> = b == '|' ? b"\\|" : b" "
                guard out.write(text: rep) else { return false }
                seg = i +% 1
            }
        }
        seg < n ? out.write(text: clean[seg..n]) : true
    }

    private fun writeMarkdownCell(to out: inout some TextOutputStream, col: usize, row: usize) -> bool {
        if self.isNull(col: col, row: row) { return out.write(text: b"null") }
        let k: ColumnKind = self.columnKind(col)
        if k == .int64 {
            var ib = Span<u8>(stack: 24)
            let n: usize = TextFormatBuf.formatI64(self.getI64(col: col, row: row), into: &ib)
            return out.write(text: ib[0..n])
        }
        if k == .float64 {
            let v: f64 = self.getF64(col: col, row: row)
            if !Stats.isFinite(v) { return out.write(text: b"NaN") }
            var fb = Span<u8>(stack: 32)
            let n: usize = StringFmt.formatFixed(v, decimals: 4, &fb)
            return out.write(text: fb[0..n])
        }
        Table.writeMarkdownEscaped(to: &out, self.getStr(col: col, row: row))
    }

    /// Streams up to `maxRows` rows as a crisp Markdown table straight into any `TextOutputStream`
    /// (`TextSpanSink` 0-alloc, `String`, `File`), escaping `|`, `\n`, `\r`, `\t`, and stripping ANSI/BiDi escapes.
    pub fun writeMarkdown(to out: inout some TextOutputStream, maxRows: usize = 64) -> bool {
        let cols: usize = self.columnCount
        guard out.write(text: b"|") else { return false }
        for c in 0..cols {
            guard out.write(text: b" "), Table.writeMarkdownEscaped(to: &out, self.columnName(c)), out.write(text: b" |") else { return false }
        }
        guard out.write(text: b"\n|") else { return false }
        for _ in 0..cols { guard out.write(text: b"---|") else { return false } }
        guard out.write(text: b"\n") else { return false }
        let showRows: usize = self.rowTotal < maxRows ? self.rowTotal : maxRows
        for r in 0..showRows {
            guard out.write(text: b"|") else { return false }
            for c in 0..cols {
                guard out.write(text: b" "), self.writeMarkdownCell(to: &out, col: c, row: r), out.write(text: b" |") else { return false }
            }
            guard out.write(text: b"\n") else { return false }
        }
        true
    }

    /// Buffer-free helper rendering up to `maxRows` rows as an owned Markdown table `String`.
    pub fun toMarkdown(maxRows: usize = 64) -> String {
        var sb = String(capacity: 256)
        _ = self.writeMarkdown(to: &sb, maxRows: maxRows)
        sb
    }

    /// Streams a non-consuming summary `"Table(rows=<r>, cols=<c>)"` (`0` allocs on `TextSpanSink`).
    pub fun writeSummary(to out: inout some TextOutputStream) -> bool {
        TextStreamFmt.writeText(to: &out, b"Table(rows=")
            && TextStreamFmt.writeU64(to: &out, self.rowTotal as u64)
            && TextStreamFmt.writeText(to: &out, b", cols=")
            && TextStreamFmt.writeU64(to: &out, self.columnCount as u64)
            && TextStreamFmt.writeByte(to: &out, ')')
    }

    /// Formats this table's dimensions into an owned `String` without consuming `self`.
    pub fun summaryString() -> String { var s = String(capacity: 48)
        _ = self.writeSummary(to: &s)
        s }

    /// Releases all flat Arrow column arenas cleanly (`0` leaks).
    pub consuming fun release() {
        self.colMeta.release()
        self.colNameBytes.release()
        self.i64Data.release()
        self.f64Bits.release()
        self.strOffsets.release()
        self.strBytes.release()
        self.nullBits.release()
    }
}

suite "al.std.data.table — Arrow-Aligned Columnar Table & Sanitized Formatting" {
    test "builds multi-column Table with elidable validity, zero-copy Spans, Stats & sanitized formatTable" {
        var t = Table()
        var names = StringColumn()
        names.appendBytes(b"alpha")
        names.appendBytes([0x62, 0x1B, 0x5D, 0x35, 0x32, 0x07, 0x65])
        var vals = Float64Column()
        vals.append(10.0)
        vals.append(20.0)
        var ids = Int64Column()
        ids.append(1)
        ids.append(2)
        expect(t.addStringColumn(b"name", names))
        expect(t.addFloat64Column(b"val", vals))
        expect(t.addInt64Column(b"id", ids))
        names.release()
        vals.release()
        ids.release()
        expect(t.rowCount == 2 && t.columnCount == 3 && t.validityWordsAllocated == 0)
        expect(t.findColumn(b"val") == 1 && t.columnF64Span(1)[1] == 20.0 && t.columnI64Span(2)[0] == 1)
        expect(t.sumI64Checked(2).value == 3 && t.summarizeF64(1).mean == 15.0)
        var fmt: String = t.formatTable()
        expect(TerminalSanitizer.isClean(fmt.asSpan(), allowNewlineTab: true))
        fmt.release()
        t.release()
    }
}
