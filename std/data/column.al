/// Arrow-aligned columnar storage primitives (`al.std.data.column`, `proven mod`, zero new allocator types):
/// `Int64Column`, `Float64Column`, and `StringColumn` built directly on `Array<T>`, `String`, `Span<T>`,
/// and an elidable Arrow LSB validity bitmap (`0` heap bytes when `nullCount == 0`!).
///
/// ```al
/// var col = Float64Column()
/// col.append(10.0)
/// col.append(20.0)
/// col.append(30.0)
/// expect(col.count == 3 && !col.hasNulls && col.mean() == 20.0)
/// col.release()
/// ```
proven mod al.std.data.column

use al.std.collections.array
use al.std.core.ops
use al.std.core.protocols
use al.std.crypto.siphash
use al.std.math.stats
use al.std.text.string
use al.std.text.text_stream
/// Column element data type tag for Arrow-aligned `Table` schemas.
pub enum ColumnKind: u32 {
    /// Contiguous 64-bit signed integer column (`Array<i64>`).
    case int64 = 0
    /// Contiguous IEEE-754 64-bit float column (`Array<f64>`).
    case float64 = 1
    /// Arrow-style UTF-8 offset + contiguous byte arena column (`Array<u64>` + `String`).
    case utf8 = 2
}

/// Result of overflow-checked `i64` column summation (`CheckedSumI64`).
pub struct CheckedSumI64: Equatable, TextOutputStreamable, Sendable {
    /// Exact sum when `!overflowed` (`0` on overflow).
    pub let value: i64
    /// Count of non-null `i64` elements summed.
    pub let validCount: usize
    /// `true` iff intermediate addition exceeded `[i64.min, i64.max]`.
    pub let overflowed: bool

    /// `TextOutputStreamable`: streams `"CheckedSumI64(value=<v>, valid=<n>, overflow=<true|false>)"`.
    pub fun write(to out: inout some TextOutputStream) -> bool {
        TextStreamFmt.writeText(to: &out, b"CheckedSumI64(value=")
            && TextStreamFmt.writeI64(to: &out, self.value)
            && TextStreamFmt.writeText(to: &out, b", valid=")
            && TextStreamFmt.writeU64(to: &out, self.validCount as u64)
            && TextStreamFmt.writeText(to: &out, self.overflowed ? b", overflow=true)" : b", overflow=false)")
    }

    /// Formats this checked sum into an owned `String`.
    pub fun toString() -> String { var s = String(capacity: 64)
        _ = self.write(to: &s)
        s }
}

/// Arrow LSB validity bitmap operations (`(bitmap[row >> 6] >> (row & 63)) & 1`, elided when `nullCount == 0`).
pub struct ValidityOps: Sendable {
    /// Returns `true` iff `row` is non-null (`O(1)` fast path when `nullCount == 0`).
    pub static fun isValid(_ bitmap: Array<u64>, nullCount: usize, row: usize) -> bool
    spec { effects no_alloc, no_recursion } {
        if nullCount == 0 { return true }
        let word: usize = row >> 6
        if word >= bitmap.count { return true }
        ((bitmap.get(word) >> ((row & 63) as u64)) & 1) != 0
    }

    /// Ensures `bitmap` has valid all-ones words covering `[0..prevLen)` before recording the first null.
    pub static fun materializeOnes(bitmap: inout Array<u64>, prevLen: usize) {
        let words: usize = (prevLen +% 63) / 64
        for _ in 0..words { bitmap.append(0xFFFF_FFFF_FFFF_FFFF) }
    }

    /// Appends or updates one validity bit (`1` = valid, `0` = null) at bit index `row`.
    pub static fun appendBit(bitmap: inout Array<u64>, row: usize, valid: bool) {
        let word: usize = row >> 6
        let bit = (row & 63) as u64
        let mask: u64 = (1 as u64) << bit
        while bitmap.count <= word limit 67_108_864 { bitmap.append(0) }
        let cur: u64 = bitmap.get(word)
        bitmap.set(word, valid ? (cur | mask) : (cur & (0xFFFF_FFFF_FFFF_FFFF ^ mask)))
    }

    /// Checked signed 64-bit addition: writes `a + b` into `outSum[0]` and returns `false` on overflow.
    pub static fun checkedAddI64(_ a: i64, _ b: i64, outSum: inout Span<i64>) -> bool
    spec { effects no_alloc, no_recursion
    requires outSum.count >= 1 } {
        let maxI: i64 = 9_223_372_036_854_775_807
        let minI: i64 = -9_223_372_036_854_775_807 -% 1
        if b > 0 && a > maxI -% b { return false }
        if b < 0 && a < minI -% b { return false }
        outSum[0] = a +% b
        true
    }
}

/// Arrow-aligned contiguous `i64` column with elidable LSB validity bitmap (`0 B` when `nullCount == 0`).
pub linear struct Int64Column: Releasable, CustomStringConvertible {
    var values: Array<i64>
    var validity: Array<u64>
    var nullTotal: usize

    /// Creates an empty `Int64Column` with zero heap allocation.
    pub init() {
        Int64Column(values: Array<i64>(), validity: Array<u64>(), nullTotal: 0)
    }

    /// Creates an empty `Int64Column` pre-allocated for `capacity` elements (`0` validity bytes until a null is appended).
    pub init(capacity: usize) {
        Int64Column(values: Array<i64>(capacity: capacity), validity: Array<u64>(), nullTotal: 0)
    }

    /// Number of rows (including nulls).
    pub var count: usize { self.values.count }

    /// Number of null entries.
    pub var nullCount: usize { self.nullTotal }

    /// `true` iff at least one entry is null.
    pub var hasNulls: bool { self.nullTotal > 0 }

    /// `true` iff `row` is null.
    pub fun isNull(at row: usize) -> bool {
        !ValidityOps.isValid(self.validity, nullCount: self.nullTotal, row: row)
    }

    /// Returns the raw `i64` value at `row` (`0` if out of bounds or null).
    pub fun get(at row: usize) -> i64 {
        row < self.values.count ? self.values.get(row) : 0
    }

    /// Zero-copy borrowed `Span<i64>` over all live elements `[0..self.count)`.
    pub fun asSpan() -> Span<i64> {
        let raw: Span<u8> = self.values.asSpan()
        unsafe { Span(raw.rawPtr as *i64, count: self.values.count) }
    }

    /// Appends a non-null `i64` value.
    pub mutating fun append(_ value: i64) {
        let idx: usize = self.values.count
        self.values.append(value)
        if self.nullTotal > 0 { ValidityOps.appendBit(&self.validity, row: idx, valid: true) }
    }

    /// Appends a null entry (lazily materializing the Arrow LSB validity bitmap on first null).
    pub mutating fun appendNull() {
        let idx: usize = self.values.count
        if self.nullTotal == 0 { ValidityOps.materializeOnes(&self.validity, prevLen: idx) }
        self.values.append(0)
        ValidityOps.appendBit(&self.validity, row: idx, valid: false)
        self.nullTotal +%= 1
    }

    /// Computes overflow-checked sum over all non-null rows (fails closed with `overflowed == true` instead of wrapping).
    pub fun sumChecked() -> CheckedSumI64 {
        var acc = Span<i64>(stack: 1)
        var validCnt: usize = 0
        for i in 0..self.values.count {
            if self.isNull(at: i) { continue }
            if !ValidityOps.checkedAddI64(acc[0], self.values.get(i), &acc) {
                return CheckedSumI64(value: 0, validCount: validCnt, overflowed: true)
            }
            validCnt +%= 1
        }
        CheckedSumI64(value: acc[0], validCount: validCnt, overflowed: false)
    }

    /// Legible `CustomStringConvertible` summary (`Int64Column(count=N, nulls=M, [a, b, ...])`), zero leaks.
    pub fun description() -> String {
        var sb = String(capacity: 64)
        sb.appendBytes(b"Int64Column(count=")
        sb.appendI64(self.values.count as i64)
        sb.appendBytes(b", nulls=")
        sb.appendI64(self.nullTotal as i64)
        sb.appendBytes(b", [")
        let preview: usize = self.values.count < 4 ? self.values.count : 4
        for i in 0..preview {
            if i > 0 { sb.appendBytes(b", ") }
            if self.isNull(at: i) { sb.appendBytes(b"nil") } else { sb.appendI64(self.values.get(i)) }
        }
        if self.values.count > 4 { sb.appendBytes(b", ...") }
        sb.appendBytes(b"])")
        sb
    }

    /// Streams a non-consuming summary `"Int64Column(count=<n>, nulls=<m>)"` (`0` allocs on `TextSpanSink`).
    pub fun writeSummary(to out: inout some TextOutputStream) -> bool {
        TextStreamFmt.writeText(to: &out, b"Int64Column(count=")
            && TextStreamFmt.writeU64(to: &out, self.values.count as u64)
            && TextStreamFmt.writeText(to: &out, b", nulls=")
            && TextStreamFmt.writeU64(to: &out, self.nullTotal as u64)
            && TextStreamFmt.writeByte(to: &out, ')')
    }

    /// Formats this column summary into an owned `String` without consuming `self`.
    pub fun summaryString() -> String { var s = String(capacity: 48)
        _ = self.writeSummary(to: &s)
        s }

    /// Releases backing `Array<i64>` and optional validity bitmap cleanly.
    pub consuming fun release() {
        self.values.release()
        self.validity.release()
    }
}

/// Arrow-aligned contiguous IEEE-754 `f64` column (`Array<u64>` bit-exact IEEE-754 storage, zero-copy `Span<f64>`, elidable validity).
pub linear struct Float64Column: Releasable, CustomStringConvertible {
    var bits: Array<u64>
    var validity: Array<u64>
    var nullTotal: usize

    /// Creates an empty `Float64Column` with zero heap allocation.
    pub init() {
        Float64Column(bits: Array<u64>(), validity: Array<u64>(), nullTotal: 0)
    }

    /// Creates an empty `Float64Column` pre-allocated for `capacity` elements.
    pub init(capacity: usize) {
        Float64Column(bits: Array<u64>(capacity: capacity), validity: Array<u64>(), nullTotal: 0)
    }

    /// Number of rows (including nulls).
    pub var count: usize { self.bits.count }

    /// Number of null entries.
    pub var nullCount: usize { self.nullTotal }

    /// `true` iff at least one entry is null.
    pub var hasNulls: bool { self.nullTotal > 0 }

    /// `true` iff `row` is null.
    pub fun isNull(at row: usize) -> bool {
        !ValidityOps.isValid(self.validity, nullCount: self.nullTotal, row: row)
    }

    /// Returns the exact IEEE-754 `f64` value at `row` (`0.0` if out of bounds or null).
    pub fun get(at row: usize) -> f64 {
        row < self.bits.count ? Math.bitsToF64(self.bits.get(row)) : 0.0
    }

    /// Zero-copy borrowed `Span<f64>` over all live IEEE-754 elements `[0..self.count)`.
    pub fun asSpan() -> Span<f64> {
        let raw: Span<u8> = self.bits.asSpan()
        unsafe { Span(raw.rawPtr as *f64, count: self.bits.count) }
    }

    /// Appends a non-null `f64` value (preserving exact IEEE-754 bit pattern including `-0.0`).
    pub mutating fun append(_ value: f64) {
        let idx: usize = self.bits.count
        self.bits.append(Math.f64ToBits(value))
        if self.nullTotal > 0 { ValidityOps.appendBit(&self.validity, row: idx, valid: true) }
    }

    /// Appends a null entry (lazily materializing the Arrow LSB validity bitmap on first null).
    pub mutating fun appendNull() {
        let idx: usize = self.bits.count
        if self.nullTotal == 0 { ValidityOps.materializeOnes(&self.validity, prevLen: idx) }
        self.bits.append(0)
        ValidityOps.appendBit(&self.validity, row: idx, valid: false)
        self.nullTotal +%= 1
    }

    /// Computes 1-pass Welford-Chan moments over non-null values (zero-copy fast path when `!hasNulls`).
    pub fun welford(policy: NanPolicy = .skipNonFinite) -> WelfordState {
        if self.nullTotal == 0 {
            let sp: Span<f64> = self.asSpan()
            return Stats.welford(sp, count: sp.count, policy: policy)
        }
        var acc = WelfordState()
        for i in 0..self.bits.count {
            if self.isNull(at: i) { continue }
            let x: f64 = Math.bitsToF64(self.bits.get(i))
            if !Stats.isFinite(x) {
                if policy == .failOnNonFinite { return WelfordState(count: 0, mean: 0.0, m2: 0.0, scale: 1.0, valid: false) }
                continue
            }
            acc = acc.updated(x)
        }
        acc
    }

    /// Returns Welford arithmetic mean over non-null finite values (`0.0` when empty).
    pub fun mean(policy: NanPolicy = .skipNonFinite) -> f64 {
        self.welford(policy: policy).mean
    }

    /// Computes full unbounded `StatsSummary` (R-7 quantiles, MAD, IQR, Tukey outliers) skipping nulls (`0` leaks).
    pub fun summarize(policy: NanPolicy = .skipNonFinite) -> StatsSummary {
        if self.nullTotal == 0 {
            let sp: Span<f64> = self.asSpan()
            return Stats.summarize(sp, count: sp.count, policy: policy)
        }
        let n: usize = self.bits.count
        if n == 0 { return Stats.summarize(self.asSpan(), count: 0, policy: policy) }
        var dense = Span<f64>(heap: n)
        defer { dense.deallocate() }
        var k: usize = 0
        for i in 0..n {
            if !self.isNull(at: i) {
                dense[k] = Math.bitsToF64(self.bits.get(i))
                k +%= 1
            }
        }
        Stats.summarize(dense, count: k, policy: policy)
    }

    /// Legible `CustomStringConvertible` summary (`Float64Column(count=N, nulls=M, [a, b, ...])`), zero leaks.
    pub fun description() -> String {
        var sb = String(capacity: 64)
        sb.appendBytes(b"Float64Column(count=")
        sb.appendI64(self.bits.count as i64)
        sb.appendBytes(b", nulls=")
        sb.appendI64(self.nullTotal as i64)
        sb.appendBytes(b", [")
        let preview: usize = self.bits.count < 4 ? self.bits.count : 4
        for i in 0..preview {
            if i > 0 { sb.appendBytes(b", ") }
            if self.isNull(at: i) { sb.appendBytes(b"nil") } else { sb.appendFixed(Math.bitsToF64(self.bits.get(i)), decimals: 2) }
        }
        if self.bits.count > 4 { sb.appendBytes(b", ...") }
        sb.appendBytes(b"])")
        sb
    }

    /// Streams a non-consuming summary `"Float64Column(count=<n>, nulls=<m>)"` (`0` allocs on `TextSpanSink`).
    pub fun writeSummary(to out: inout some TextOutputStream) -> bool {
        TextStreamFmt.writeText(to: &out, b"Float64Column(count=")
            && TextStreamFmt.writeU64(to: &out, self.bits.count as u64)
            && TextStreamFmt.writeText(to: &out, b", nulls=")
            && TextStreamFmt.writeU64(to: &out, self.nullTotal as u64)
            && TextStreamFmt.writeByte(to: &out, ')')
    }

    /// Formats this column summary into an owned `String` without consuming `self`.
    pub fun summaryString() -> String { var s = String(capacity: 48)
        _ = self.writeSummary(to: &s)
        s }

    /// Releases backing `Array<u64>` and optional validity bitmap cleanly.
    pub consuming fun release() {
        self.bits.release()
        self.validity.release()
    }
}

/// Arrow-style flat UTF-8 string column (`offsets: Array<u64>` + packed `bytes: String` + elidable validity bitmap).
pub linear struct StringColumn: Releasable, CustomStringConvertible {
    var offsets: Array<u64>
    var bytes: String
    var validity: Array<u64>
    var nullTotal: usize

    /// Creates an empty `StringColumn` with zero heap allocation.
    pub init() {
        StringColumn(offsets: Array<u64>(), bytes: String(), validity: Array<u64>(), nullTotal: 0)
    }

    /// Creates an empty `StringColumn` pre-allocated for `capacity` entries.
    pub init(capacity: usize) {
        StringColumn(
            offsets: Array<u64>(capacity: capacity +% 1),
            bytes: String(capacity: capacity *% 8),
            validity: Array<u64>(),
            nullTotal: 0
        )
    }

    /// Number of rows stored.
    pub var count: usize { self.offsets.count > 0 ? (self.offsets.count -% 1) : 0 }

    /// Number of null entries.
    pub var nullCount: usize { self.nullTotal }

    /// `true` iff at least one entry is null.
    pub var hasNulls: bool { self.nullTotal > 0 }

    /// `true` iff `row` is null.
    pub fun isNull(at row: usize) -> bool {
        !ValidityOps.isValid(self.validity, nullCount: self.nullTotal, row: row)
    }

    /// Appends one UTF-8 byte slice into the flat arena (`0` per-string heap allocations).
    pub mutating fun appendBytes(_ s: Span<u8>) {
        if self.offsets.count == 0 { self.offsets.append(0) }
        let idx: usize = self.offsets.count -% 1
        self.bytes.appendBytes(s)
        let _p: Span<u8> = self.bytes.asSpan()
        self.offsets.append(self.bytes.count as u64)
        if self.nullTotal > 0 { ValidityOps.appendBit(&self.validity, row: idx, valid: true) }
    }

    /// Appends a null entry (lazily materializing the Arrow LSB validity bitmap on first null).
    pub mutating fun appendNull() {
        if self.offsets.count == 0 { self.offsets.append(0) }
        let idx: usize = self.offsets.count -% 1
        if self.nullTotal == 0 { ValidityOps.materializeOnes(&self.validity, prevLen: idx) }
        self.offsets.append(self.bytes.count as u64)
        ValidityOps.appendBit(&self.validity, row: idx, valid: false)
        self.nullTotal +%= 1
    }

    /// Returns a zero-copy borrowed `Span<u8>` view of row `row` (empty span if out of bounds or null).
    pub fun sliceAt(_ row: usize) -> Span<u8> {
        if row +% 1 >= self.offsets.count || self.isNull(at: row) { return b"" }
        let lo = self.offsets.get(row) as usize
        let hi = self.offsets.get(row +% 1) as usize
        let sub = self.bytes.asSubstring()
        if sub.address == 0 || lo >= hi || hi > sub.count { return b"" }
        unsafe { Span((sub.address +% (lo as u64)) as *u8, count: hi -% lo) }
    }

    /// Returns `true` iff non-null `row` equals `other` byte-for-byte.
    pub fun equalsRow(_ row: usize, _ other: Span<u8>) -> bool {
        if self.isNull(at: row) { return false }
        let s: Span<u8> = self.sliceAt(row)
        if s.count != other.count { return false }
        for i in 0..s.count { if s[i] != other[i] { return false } }
        true
    }

    /// Computes keyed `SipHash-1-3` over row `row` for HashDoS-resistant `groupBy`/`innerJoin`.
    pub fun hashRow(k0: u64, k1: u64, row: usize) -> u64 {
        let s: Span<u8> = self.sliceAt(row)
        SipHash.hash13(k0: k0, k1: k1, s, len: s.count)
    }

    /// Legible `CustomStringConvertible` summary (`StringColumn(count=N, nulls=M)`), zero leaks.
    pub fun description() -> String {
        var sb = String(capacity: 48)
        sb.appendBytes(b"StringColumn(count=")
        sb.appendI64(self.count as i64)
        sb.appendBytes(b", nulls=")
        sb.appendI64(self.nullTotal as i64)
        sb.append(')')
        sb
    }

    /// Streams a non-consuming summary `"StringColumn(count=<n>, nulls=<m>, bytes=<b>)"` (`0` allocs on `TextSpanSink`).
    pub fun writeSummary(to out: inout some TextOutputStream) -> bool {
        TextStreamFmt.writeText(to: &out, b"StringColumn(count=")
            && TextStreamFmt.writeU64(to: &out, self.count as u64)
            && TextStreamFmt.writeText(to: &out, b", nulls=")
            && TextStreamFmt.writeU64(to: &out, self.nullTotal as u64)
            && TextStreamFmt.writeText(to: &out, b", bytes=")
            && TextStreamFmt.writeU64(to: &out, self.bytes.count as u64)
            && TextStreamFmt.writeByte(to: &out, ')')
    }

    /// Formats this string column summary into an owned `String` without consuming `self`.
    pub fun summaryString() -> String { var s = String(capacity: 64)
        _ = self.writeSummary(to: &s)
        s }

    /// Releases offsets, packed UTF-8 byte arena, and optional validity bitmap cleanly.
    pub consuming fun release() {
        self.offsets.release()
        self.bytes.release()
        self.validity.release()
    }
}

suite "al.std.data.column — Arrow-Aligned Columns, Elidable Validity & Checked Aggregations" {
    test "Int64Column, Float64Column, and StringColumn support elidable nulls, overflow check & Stats" {
        var ic = Int64Column()
        ic.append(10)
        ic.append(20)
        expect(!ic.hasNulls && ic.validity.count == 0)
        let s1: CheckedSumI64 = ic.sumChecked()
        expect(!s1.overflowed && s1.validCount == 2 && s1.value == 30)
        ic.appendNull()
        ic.append(9_223_372_036_854_775_807)
        expect(ic.hasNulls && ic.nullCount == 1 && ic.isNull(at: 2) && !ic.isNull(at: 0))
        let s2: CheckedSumI64 = ic.sumChecked()
        expect(s2.overflowed)
        ic.release()

        var fc = Float64Column()
        fc.append(1_000_000_004.0)
        fc.append(1_000_000_007.0)
        fc.appendNull()
        fc.append(1_000_000_013.0)
        fc.append(1_000_000_016.0)
        let fs: StatsSummary = fc.summarize()
        expect(fs.valid && fs.count == 4 && Math.abs64(fs.stddev * fs.stddev - 30.0) < 1e-8)
        fc.release()

        var sc = StringColumn()
        sc.appendBytes(b"us-east")
        sc.appendNull()
        sc.appendBytes(b"eu-west")
        expect(sc.count == 3 && sc.nullCount == 1 && sc.equalsRow(0, b"us-east") && sc.isNull(at: 1) && sc.equalsRow(2, b"eu-west"))
        expect(sc.hashRow(k0: 1, k1: 2, row: 0) != sc.hashRow(k0: 1, k1: 2, row: 2))
        sc.release()
    }
}
