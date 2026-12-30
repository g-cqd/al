/// Arrow-aligned columnar storage primitives (`al.std.data.column`, `proven mod`, zero new allocator types)
/// with single-proxy `@target(simd|scalar)` `Simd2<f64>` / `Simd4<f32>` columnar numeric kernels
/// (`sum`, `mean`, `min`, `max`, `scale`, `add`, `dot`), `Int64Column`, `Float64Column`, and `StringColumn`.
///
/// ```al
/// var col = Float64Column()
/// col.append(10.0)
/// col.append(20.0)
/// col.append(30.0)
/// expect(col.count == 3 && !col.hasNulls && col.mean() == 20.0 && col.sumSimd() == 60.0)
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
pub enum ColumnKind: u32 { case int64 = 0; case float64 = 1; case utf8 = 2 }

/// Result of overflow-checked `i64` column summation (`CheckedSumI64`).
pub struct CheckedSumI64: Equatable, TextOutputStreamable, Sendable {
    pub let value: i64
    pub let validCount: usize
    pub let overflowed: bool
    pub fun write(to out: inout some TextOutputStream) -> bool {
        TextStreamFmt.writeText(to: &out, b"CheckedSumI64(value=") && TextStreamFmt.writeI64(to: &out, self.value) && TextStreamFmt.writeText(to: &out, b", valid=") && TextStreamFmt.writeU64(to: &out, self.validCount as u64) && TextStreamFmt.writeText(to: &out, self.overflowed ? b", overflow=true)" : b", overflow=false)")
    }
    pub fun toString() -> String { var s = String(capacity: 64)
        _ = self.write(to: &s)
        s }
}
pub struct ValidityOps: Sendable {
    pub static fun isValid(_ bitmap: Array<u64>, nullCount: usize, row: usize) -> bool spec { effects no_alloc, no_recursion } {
        if nullCount == 0 { return true }
        let word: usize = row >> 6
        word >= bitmap.count || ((bitmap.get(word) >> ((row & 63) as u64)) & 1) != 0
    }
    pub static fun materializeOnes(bitmap: inout Array<u64>, prevLen: usize) { for _ in 0..((prevLen +% 63) / 64) { bitmap.append(0xFFFF_FFFF_FFFF_FFFF) } }
    pub static fun appendBit(bitmap: inout Array<u64>, row: usize, valid: bool) {
        let word: usize = row >> 6
        let mask: u64 = (1 as u64) << ((row & 63) as u64)
        while bitmap.count <= word limit 67_108_864 { bitmap.append(0) }
        let cur: u64 = bitmap.get(word)
        bitmap.set(word, valid ? (cur | mask) : (cur & (0xFFFF_FFFF_FFFF_FFFF ^ mask)))
    }
    pub static fun checkedAddI64(_ a: i64, _ b: i64, outSum: inout Span<i64>) -> bool spec { effects no_alloc, no_recursion; requires outSum.count >= 1 } {
        let maxI: i64 = 9_223_372_036_854_775_807
        let minI: i64 = -9_223_372_036_854_775_807 -% 1
        if (b > 0 && a > maxI -% b) || (b < 0 && a < minI -% b) { return false }
        outSum[0] = a +% b
        true
    }
}
/// Single-proxy `@target(simd|scalar)` columnar numeric kernels (`Simd2<f64>` / `Simd4<f32>`, `no_alloc`).
pub struct ColumnSimd: Sendable {
    pub @target(simd) static fun sumF64(_ src: Span<f64>, count: usize) -> f64 spec { effects no_alloc, no_recursion; requires count <= src.count && count <= 1_000_000_000 } {
        var v0 = Simd2<f64>.splat(0.0)
        var i: usize = 0
        while i + 2 <= count invariant i <= count limit count - i {
            let v = Simd2<f64>.load(src, at: i)
            let l0: f64 = v.lane(0)
            let l1: f64 = v.lane(1)
            v0 = v0.add((Stats.isFinite(l0) && Stats.isFinite(l1)) ? v : Simd2<f64>.make(Stats.isFinite(l0) ? l0 : 0.0, Stats.isFinite(l1) ? l1 : 0.0))
            i += 2
        }
        var total: f64 = v0.reduceAdd()
        if i < count && Stats.isFinite(src[i]) { total += src[i] }
        total
    }
    pub @target(scalar) static fun sumF64(_ src: Span<f64>, count: usize) -> f64 spec { effects no_alloc, no_recursion; requires count <= src.count && count <= 1_000_000_000 } {
        var total: f64 = 0.0
        for i in 0..count { if Stats.isFinite(src[i]) { total += src[i] } }
        total
    }
    pub @target(simd) static fun minF64(_ src: Span<f64>, count: usize) -> f64 spec { effects no_alloc, no_recursion; requires count <= src.count && count <= 1_000_000_000 } {
        let posInf: f64 = 1.0 / 0.0
        var vMin = Simd2<f64>.splat(posInf)
        var i: usize = 0
        while i + 2 <= count invariant i <= count limit count - i {
            let v = Simd2<f64>.load(src, at: i)
            let l0: f64 = v.lane(0)
            let l1: f64 = v.lane(1)
            vMin = vMin.min(Simd2<f64>.make(Stats.isFinite(l0) ? l0 : posInf, Stats.isFinite(l1) ? l1 : posInf))
            i += 2
        }
        var best: f64 = vMin.lane(1) < vMin.lane(0) ? vMin.lane(1) : vMin.lane(0)
        if i < count && Stats.isFinite(src[i]) && src[i] < best { best = src[i] }
        Stats.isFinite(best) ? best : 0.0
    }
    pub @target(scalar) static fun minF64(_ src: Span<f64>, count: usize) -> f64 spec { effects no_alloc, no_recursion; requires count <= src.count && count <= 1_000_000_000 } {
        var best: f64 = 1.0 / 0.0
        for i in 0..count { if Stats.isFinite(src[i]) && src[i] < best { best = src[i] } }
        Stats.isFinite(best) ? best : 0.0
    }
    pub @target(simd) static fun maxF64(_ src: Span<f64>, count: usize) -> f64 spec { effects no_alloc, no_recursion; requires count <= src.count && count <= 1_000_000_000 } {
        let negInf: f64 = -1.0 / 0.0
        var vMax = Simd2<f64>.splat(negInf)
        var i: usize = 0
        while i + 2 <= count invariant i <= count limit count - i {
            let v = Simd2<f64>.load(src, at: i)
            let l0: f64 = v.lane(0)
            let l1: f64 = v.lane(1)
            vMax = vMax.max(Simd2<f64>.make(Stats.isFinite(l0) ? l0 : negInf, Stats.isFinite(l1) ? l1 : negInf))
            i += 2
        }
        var best: f64 = vMax.lane(1) > vMax.lane(0) ? vMax.lane(1) : vMax.lane(0)
        if i < count && Stats.isFinite(src[i]) && src[i] > best { best = src[i] }
        Stats.isFinite(best) ? best : 0.0
    }
    pub @target(scalar) static fun maxF64(_ src: Span<f64>, count: usize) -> f64 spec { effects no_alloc, no_recursion; requires count <= src.count && count <= 1_000_000_000 } {
        var best: f64 = -1.0 / 0.0
        for i in 0..count { if Stats.isFinite(src[i]) && src[i] > best { best = src[i] } }
        Stats.isFinite(best) ? best : 0.0
    }
    pub @target(simd) static fun dotF64(_ a: Span<f64>, _ b: Span<f64>, count: usize) -> f64 spec { effects no_alloc, no_recursion; requires count <= a.count && count <= b.count && count <= 1_000_000_000 } {
        var acc = Simd2<f64>.splat(0.0)
        var i: usize = 0
        while i + 2 <= count invariant i <= count limit count - i { acc = Simd2<f64>.load(a, at: i).fma(Simd2<f64>.load(b, at: i), acc)
            i += 2 }
        var total: f64 = acc.reduceAdd()
        if i < count { total = Math.fma64(a[i], b[i], total) }
        total
    }
    pub @target(scalar) static fun dotF64(_ a: Span<f64>, _ b: Span<f64>, count: usize) -> f64 spec { effects no_alloc, no_recursion; requires count <= a.count && count <= b.count && count <= 1_000_000_000 } {
        var total: f64 = 0.0
        for i in 0..count { total = Math.fma64(a[i], b[i], total) }
        total
    }
    pub @target(simd) static fun scaleF64(dst: inout Span<f64>, factor: f64, count: usize) spec { effects no_alloc, no_recursion; requires count <= dst.count && count <= 1_000_000_000 } {
        let vf = Simd2<f64>.splat(factor)
        var i: usize = 0
        while i + 2 <= count invariant i <= count limit count - i { Simd2<f64>.load(dst, at: i).mul(vf).store(&dst, at: i)
            i += 2 }
        if i < count { dst[i] = dst[i] * factor }
    }
    pub @target(scalar) static fun scaleF64(dst: inout Span<f64>, factor: f64, count: usize) spec { effects no_alloc, no_recursion; requires count <= dst.count && count <= 1_000_000_000 } {
        for i in 0..count { dst[i] = dst[i] * factor }
    }
    pub @target(simd) static fun addF64(_ a: Span<f64>, _ b: Span<f64>, count: usize, out: inout Span<f64>) spec { effects no_alloc, no_recursion; requires count <= a.count && count <= b.count && count <= out.count && count <= 1_000_000_000 } {
        var i: usize = 0
        while i + 2 <= count invariant i <= count limit count - i { Simd2<f64>.load(a, at: i).add(Simd2<f64>.load(b, at: i)).store(&out, at: i)
            i += 2 }
        if i < count { out[i] = a[i] + b[i] }
    }
    pub @target(scalar) static fun addF64(_ a: Span<f64>, _ b: Span<f64>, count: usize, out: inout Span<f64>) spec { effects no_alloc, no_recursion; requires count <= a.count && count <= b.count && count <= out.count && count <= 1_000_000_000 } {
        for i in 0..count { out[i] = a[i] + b[i] }
    }
    pub @target(simd) static fun sumF32(_ src: Span<f32>, count: usize) -> f32 spec { effects no_alloc, no_recursion; requires count <= src.count && count <= 1_000_000_000 } {
        var acc = Simd4<f32>.splat(0.0)
        var i: usize = 0
        while i + 4 <= count invariant i <= count limit count - i { acc = acc.add(Simd4<f32>.load(src, at: i))
            i += 4 }
        var total: f32 = acc.reduceAdd()
        while i < count invariant i <= count limit 4 { total += src[i]
            i += 1 }
        total
    }
    pub @target(scalar) static fun sumF32(_ src: Span<f32>, count: usize) -> f32 spec { effects no_alloc, no_recursion; requires count <= src.count && count <= 1_000_000_000 } {
        var total: f32 = 0.0
        for i in 0..count { total += src[i] }
        total
    }
    pub @target(simd) static fun dotF32(_ a: Span<f32>, _ b: Span<f32>, count: usize) -> f32 spec { effects no_alloc, no_recursion; requires count <= a.count && count <= b.count && count <= 1_000_000_000 } {
        var acc = Simd4<f32>.splat(0.0)
        var i: usize = 0
        while i + 4 <= count invariant i <= count limit count - i { acc = Simd4<f32>.load(a, at: i).fma(Simd4<f32>.load(b, at: i), acc)
            i += 4 }
        var total: f32 = acc.reduceAdd()
        while i < count invariant i <= count limit 4 { total = Math.fma32(a[i], b[i], total)
            i += 1 }
        total
    }
    pub @target(scalar) static fun dotF32(_ a: Span<f32>, _ b: Span<f32>, count: usize) -> f32 spec { effects no_alloc, no_recursion; requires count <= a.count && count <= b.count && count <= 1_000_000_000 } {
        var total: f32 = 0.0
        for i in 0..count { total = Math.fma32(a[i], b[i], total) }
        total
    }
}

/// Arrow-aligned contiguous `i64` column with elidable LSB validity bitmap (`0 B` when `nullCount == 0`).
pub linear struct Int64Column: Releasable, CustomStringConvertible {
    var values: Array<i64>
    var validity: Array<u64>
    var nullTotal: usize
    pub init() { Int64Column(values: Array<i64>(), validity: Array<u64>(), nullTotal: 0) }
    pub init(capacity: usize) { Int64Column(values: Array<i64>(capacity: capacity), validity: Array<u64>(), nullTotal: 0) }
    pub var count: usize { self.values.count }
    pub var nullCount: usize { self.nullTotal }
    pub var hasNulls: bool { self.nullTotal > 0 }
    pub fun isNull(at row: usize) -> bool { !ValidityOps.isValid(self.validity, nullCount: self.nullTotal, row: row) }
    pub fun get(at row: usize) -> i64 { row < self.values.count ? self.values.get(row) : 0 }
    pub fun asSpan() -> Span<i64> { let raw: Span<u8> = self.values.asSpan()
        unsafe { Span(raw.rawPtr as *i64, count: self.values.count) } }
    pub mutating fun append(_ value: i64) {
        let idx: usize = self.values.count
        self.values.append(value)
        if self.nullTotal > 0 { ValidityOps.appendBit(&self.validity, row: idx, valid: true) }
    }
    pub mutating fun appendNull() {
        let idx: usize = self.values.count
        if self.nullTotal == 0 { ValidityOps.materializeOnes(&self.validity, prevLen: idx) }
        self.values.append(0)
        ValidityOps.appendBit(&self.validity, row: idx, valid: false)
        self.nullTotal +%= 1
    }
    pub fun sumChecked() -> CheckedSumI64 {
        var acc = Span<i64>(stack: 1)
        var validCnt: usize = 0
        for i in 0..self.values.count {
            if self.isNull(at: i) { continue }
            if !ValidityOps.checkedAddI64(acc[0], self.values.get(i), &acc) { return CheckedSumI64(value: 0, validCount: validCnt, overflowed: true) }
            validCnt +%= 1
        }
        CheckedSumI64(value: acc[0], validCount: validCnt, overflowed: false)
    }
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
    pub fun writeSummary(to out: inout some TextOutputStream) -> bool {
        TextStreamFmt.writeText(to: &out, b"Int64Column(count=") && TextStreamFmt.writeU64(to: &out, self.values.count as u64)
            && TextStreamFmt.writeText(to: &out, b", nulls=") && TextStreamFmt.writeU64(to: &out, self.nullTotal as u64) && TextStreamFmt.writeByte(to: &out, ')')
    }
    pub fun summaryString() -> String { var s = String(capacity: 48)
        _ = self.writeSummary(to: &s)
        s }
    pub consuming fun release() { self.values.release()
        self.validity.release() }
}

/// Arrow-aligned contiguous IEEE-754 `f64` column (`Array<u64>` bit-exact storage, zero-copy `Span<f64>`, elidable validity).
pub linear struct Float64Column: Releasable, CustomStringConvertible {
    var bits: Array<u64>
    var validity: Array<u64>
    var nullTotal: usize
    pub init() { Float64Column(bits: Array<u64>(), validity: Array<u64>(), nullTotal: 0) }
    pub init(capacity: usize) { Float64Column(bits: Array<u64>(capacity: capacity), validity: Array<u64>(), nullTotal: 0) }
    pub var count: usize { self.bits.count }
    pub var nullCount: usize { self.nullTotal }
    pub var hasNulls: bool { self.nullTotal > 0 }
    pub fun isNull(at row: usize) -> bool { !ValidityOps.isValid(self.validity, nullCount: self.nullTotal, row: row) }
    pub fun get(at row: usize) -> f64 { row < self.bits.count ? Math.bitsToF64(self.bits.get(row)) : 0.0 }
    pub fun asSpan() -> Span<f64> { let raw: Span<u8> = self.bits.asSpan()
        unsafe { Span(raw.rawPtr as *f64, count: self.bits.count) } }
    pub mutating fun append(_ value: f64) {
        let idx: usize = self.bits.count
        self.bits.append(Math.f64ToBits(value))
        if self.nullTotal > 0 { ValidityOps.appendBit(&self.validity, row: idx, valid: true) }
    }
    pub mutating fun appendNull() {
        let idx: usize = self.bits.count
        if self.nullTotal == 0 { ValidityOps.materializeOnes(&self.validity, prevLen: idx) }
        self.bits.append(0)
        ValidityOps.appendBit(&self.validity, row: idx, valid: false)
        self.nullTotal +%= 1
    }
    pub fun sumSimd() -> f64 {
        if self.nullTotal == 0 { let sp: Span<f64> = self.asSpan()
            return ColumnSimd.sumF64(sp, count: sp.count) }
        var total: f64 = 0.0
        for i in 0..self.bits.count {
            if !self.isNull(at: i) { let v: f64 = Math.bitsToF64(self.bits.get(i))
                if Stats.isFinite(v) { total += v } }
        }
        total
    }
    pub fun minSimd() -> f64 {
        if self.nullTotal == 0 { let sp: Span<f64> = self.asSpan()
            return ColumnSimd.minF64(sp, count: sp.count) }
        var best: f64 = 1.0 / 0.0
        for i in 0..self.bits.count {
            if !self.isNull(at: i) { let v: f64 = Math.bitsToF64(self.bits.get(i))
                if Stats.isFinite(v) && v < best { best = v } }
        }
        Stats.isFinite(best) ? best : 0.0
    }
    pub fun maxSimd() -> f64 {
        if self.nullTotal == 0 { let sp: Span<f64> = self.asSpan()
            return ColumnSimd.maxF64(sp, count: sp.count) }
        var best: f64 = -1.0 / 0.0
        for i in 0..self.bits.count {
            if !self.isNull(at: i) { let v: f64 = Math.bitsToF64(self.bits.get(i))
                if Stats.isFinite(v) && v > best { best = v } }
        }
        Stats.isFinite(best) ? best : 0.0
    }
    pub fun welford(policy: NanPolicy = .skipNonFinite) -> WelfordState {
        if self.nullTotal == 0 { let sp: Span<f64> = self.asSpan()
            return Stats.welford(sp, count: sp.count, policy: policy) }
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
    pub fun mean(policy: NanPolicy = .skipNonFinite) -> f64 { self.welford(policy: policy).mean }
    pub fun summarize(policy: NanPolicy = .skipNonFinite) -> StatsSummary {
        if self.nullTotal == 0 { let sp: Span<f64> = self.asSpan()
            return Stats.summarize(sp, count: sp.count, policy: policy) }
        let n: usize = self.bits.count
        if n == 0 { return Stats.summarize(self.asSpan(), count: 0, policy: policy) }
        var dense = Span<f64>(heap: n)
        defer { dense.deallocate() }
        var k: usize = 0
        for i in 0..n { if !self.isNull(at: i) { dense[k] = Math.bitsToF64(self.bits.get(i))
            k +%= 1 } }
        Stats.summarize(dense, count: k, policy: policy)
    }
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
    pub fun writeSummary(to out: inout some TextOutputStream) -> bool {
        TextStreamFmt.writeText(to: &out, b"Float64Column(count=") && TextStreamFmt.writeU64(to: &out, self.bits.count as u64)
            && TextStreamFmt.writeText(to: &out, b", nulls=") && TextStreamFmt.writeU64(to: &out, self.nullTotal as u64) && TextStreamFmt.writeByte(to: &out, ')')
    }
    pub fun summaryString() -> String { var s = String(capacity: 48)
        _ = self.writeSummary(to: &s)
        s }
    pub consuming fun release() { self.bits.release()
        self.validity.release() }
}

/// Arrow-style flat UTF-8 string column (`offsets: Array<u64>` + packed `bytes: String` + elidable validity bitmap).
pub linear struct StringColumn: Releasable, CustomStringConvertible {
    var offsets: Array<u64>
    var bytes: String
    var validity: Array<u64>
    var nullTotal: usize
    pub init() { StringColumn(offsets: Array<u64>(), bytes: String(), validity: Array<u64>(), nullTotal: 0) }
    pub init(capacity: usize) {
        StringColumn(offsets: Array<u64>(capacity: capacity +% 1), bytes: String(capacity: capacity *% 8), validity: Array<u64>(), nullTotal: 0)
    }
    pub var count: usize { self.offsets.count > 0 ? (self.offsets.count -% 1) : 0 }
    pub var nullCount: usize { self.nullTotal }
    pub var hasNulls: bool { self.nullTotal > 0 }
    pub fun isNull(at row: usize) -> bool { !ValidityOps.isValid(self.validity, nullCount: self.nullTotal, row: row) }
    pub mutating fun appendBytes(_ s: Span<u8>) {
        if self.offsets.count == 0 { self.offsets.append(0) }
        let idx: usize = self.offsets.count -% 1
        self.bytes.appendBytes(s)
        let _p: Span<u8> = self.bytes.asSpan()
        self.offsets.append(self.bytes.count as u64)
        if self.nullTotal > 0 { ValidityOps.appendBit(&self.validity, row: idx, valid: true) }
    }
    pub mutating fun appendNull() {
        if self.offsets.count == 0 { self.offsets.append(0) }
        let idx: usize = self.offsets.count -% 1
        if self.nullTotal == 0 { ValidityOps.materializeOnes(&self.validity, prevLen: idx) }
        self.offsets.append(self.bytes.count as u64)
        ValidityOps.appendBit(&self.validity, row: idx, valid: false)
        self.nullTotal +%= 1
    }
    pub fun sliceAt(_ row: usize) -> Span<u8> {
        if row +% 1 >= self.offsets.count || self.isNull(at: row) { return b"" }
        let lo = self.offsets.get(row) as usize
        let hi = self.offsets.get(row +% 1) as usize
        let sub = self.bytes.asSubstring()
        if sub.address == 0 || lo >= hi || hi > sub.count { return b"" }
        unsafe { Span((sub.address +% (lo as u64)) as *u8, count: hi -% lo) }
    }
    pub fun equalsRow(_ row: usize, _ other: Span<u8>) -> bool {
        if self.isNull(at: row) { return false }
        let s: Span<u8> = self.sliceAt(row)
        if s.count != other.count { return false }
        for i in 0..s.count { if s[i] != other[i] { return false } }
        true
    }
    pub fun hashRow(k0: u64, k1: u64, row: usize) -> u64 {
        let s: Span<u8> = self.sliceAt(row)
        SipHash.hash13(k0: k0, k1: k1, s, len: s.count)
    }
    pub fun description() -> String {
        var sb = String(capacity: 48)
        sb.appendBytes(b"StringColumn(count=")
        sb.appendI64(self.count as i64)
        sb.appendBytes(b", nulls=")
        sb.appendI64(self.nullTotal as i64)
        sb.append(')')
        sb
    }
    pub fun writeSummary(to out: inout some TextOutputStream) -> bool {
        TextStreamFmt.writeText(to: &out, b"StringColumn(count=") && TextStreamFmt.writeU64(to: &out, self.count as u64)
            && TextStreamFmt.writeText(to: &out, b", nulls=") && TextStreamFmt.writeU64(to: &out, self.nullTotal as u64)
            && TextStreamFmt.writeText(to: &out, b", bytes=") && TextStreamFmt.writeU64(to: &out, self.bytes.count as u64) && TextStreamFmt.writeByte(to: &out, ')')
    }
    pub fun summaryString() -> String { var s = String(capacity: 64)
        _ = self.writeSummary(to: &s)
        s }
    pub consuming fun release() { self.offsets.release()
        self.bytes.release()
        self.validity.release() }
}

suite "al.std.data.column — Arrow-Aligned Columns, Single-Proxy SIMD Reductions & Parity" {
    test "Int64Column, Float64Column, StringColumn & ColumnSimd parity across odd lengths (0,1,3,5,7,15,17,33) + NaN" {
        var ic = Int64Column()
        ic.append(10)
        ic.append(20)
        expect(!ic.hasNulls && ic.validity.count == 0 && !ic.sumChecked().overflowed && ic.sumChecked().value == 30)
        ic.appendNull()
        ic.append(9_223_372_036_854_775_807)
        expect(ic.hasNulls && ic.nullCount == 1 && ic.isNull(at: 2) && ic.sumChecked().overflowed)
        ic.release()
        var fc = Float64Column()
        fc.append(1_000_000_004.0)
        fc.append(1_000_000_007.0)
        fc.appendNull()
        fc.append(1_000_000_013.0)
        fc.append(1_000_000_016.0)
        let fs: StatsSummary = fc.summarize()
        expect(fs.valid && fs.count == 4 && Math.abs64(fs.stddev * fs.stddev - 30.0) < 1e-8 && fc.minSimd() == 1_000_000_004.0 && fc.maxSimd() == 1_000_000_016.0)
        fc.release()
        let lens: Span<usize> = [0, 1, 3, 5, 7, 15, 17, 33]
        var a64 = Span<f64>(stack: 34)
        var b64 = Span<f64>(stack: 34)
        var o64 = Span<f64>(stack: 34)
        var a32 = Span<f32>(stack: 34)
        var b32 = Span<f32>(stack: 34)
        for li in 0..lens.count {
            let n: usize = lens[li]
            var refSum64: f64 = 0.0
            var refDot64: f64 = 0.0
            var refSum32: f32 = 0.0
            var refDot32: f32 = 0.0
            for k in 0..n {
                let v: f64 = ((k as f64) - 8.0) * 0.5
                let w: f64 = ((k +% 1) as f64) * 0.25
                a64[k] = v
                b64[k] = w
                a32[k] = v as f32
                b32[k] = w as f32
                refSum64 += v
                refDot64 += v * w
                refSum32 += v as f32
                refDot32 += (v as f32) * (w as f32)
            }
            expect(Math.abs64(ColumnSimd.sumF64(a64, count: n) - refSum64) < 1e-9 && Math.abs64(ColumnSimd.dotF64(a64, b64, count: n) - refDot64) < 1e-9)
            expect(Math.abs32(ColumnSimd.sumF32(a32, count: n) - refSum32) < 1e-4 && Math.abs32(ColumnSimd.dotF32(a32, b32, count: n) - refDot32) < 1e-4)
            ColumnSimd.addF64(a64, b64, count: n, &o64)
            ColumnSimd.scaleF64(&o64, factor: 2.0, count: n)
            for k in 0..n { expect(Math.abs64(o64[k] - 2.0 * (a64[k] + b64[k])) < 1e-12) }
            if n > 0 {
                expect(ColumnSimd.minF64(a64, count: n) == a64[0] && ColumnSimd.maxF64(a64, count: n) == a64[n - 1])
                a64[n / 2] = 0.0 / 0.0
                expect(Stats.isFinite(ColumnSimd.sumF64(a64, count: n)) && Stats.isFinite(ColumnSimd.minF64(a64, count: n)) && Stats.isFinite(ColumnSimd.maxF64(a64, count: n)))
            }
        }
        var sc = StringColumn()
        sc.appendBytes(b"us-east")
        sc.appendNull()
        sc.appendBytes(b"eu-west")
        expect(sc.count == 3 && sc.equalsRow(0, b"us-east") && sc.isNull(at: 1) && sc.hashRow(k0: 1, k1: 2, row: 0) != sc.hashRow(k0: 1, k1: 2, row: 2))
        sc.release()
    }
}
