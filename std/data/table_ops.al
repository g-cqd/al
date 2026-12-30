/// Vectorized `Table` relational & analytical operators (`al.std.data.table_ops`, `proven mod`, zero leaks):
/// `select`, `takeRows`, `filterMask`/`filterI64`/`filterF64`, NaN/null-safe `sortByI64`/`sortByF64`,
/// CSPRNG-seeded `SipHash-1-3` SwissTable `groupBySum` / `groupByMean` (with `maxGroups` DoS cap),
/// and `innerJoin` (with `maxJoinRows` cartesian-explosion DoS cap).
///
/// ```al
/// var t = Table()
/// var k = StringColumn()
/// k.appendBytes(b"a")
/// k.appendBytes(b"b")
/// k.appendBytes(b"a")
/// var v = Float64Column()
/// v.append(10.0)
/// v.append(5.0)
/// v.append(20.0)
/// let _a: bool = t.addStringColumn(b"k", k)
/// let _b: bool = t.addFloat64Column(b"v", v)
/// var g: Table = TableOps.groupByMean(t, keyCol: 0, valCol: 1)
/// expect(g.rowCount == 2 && g.getF64(col: 2, row: 0) == 15.0)
/// g.release()
/// k.release()
/// v.release()
/// t.release()
/// ```
proven mod al.std.data.table_ops
use al.std.collections.array
use al.std.collections.dictionary
use al.std.collections.swiss_layout
use al.std.core.protocols
use al.std.crypto.constant_time
use al.std.data.column
use al.std.data.table
use al.std.math.stats
use al.std.text.string
use al.std.text.text_stream
/// DoS budget options for `TableOps.groupBySum` / `groupByMean`.
pub struct GroupByOptions: Equatable, TextOutputStreamable, Sendable {
    pub let maxGroups: usize
    pub static fun defaults() -> GroupByOptions spec { effects no_alloc, no_recursion } { GroupByOptions(maxGroups: 4_194_304) }
    pub static fun highCapacity() -> GroupByOptions spec { effects no_alloc, no_recursion } { GroupByOptions(maxGroups: 16_777_216) }
    pub fun write(to out: inout some TextOutputStream) -> bool {
        TextStreamFmt.writeText(to: &out, b"GroupByOptions(maxGroups=") && TextStreamFmt.writeU64(to: &out, self.maxGroups as u64) && TextStreamFmt.writeByte(to: &out, ')')
    }
    pub fun toString() -> String { var s = String(capacity: 48)
        _ = self.write(to: &s)
        s }
}
/// DoS budget options for `TableOps.innerJoin`.
pub struct JoinOptions: Equatable, TextOutputStreamable, Sendable {
    pub let maxJoinRows: usize
    pub static fun defaults() -> JoinOptions spec { effects no_alloc, no_recursion } { JoinOptions(maxJoinRows: 50_000_000) }
    pub static fun highCapacity() -> JoinOptions spec { effects no_alloc, no_recursion } { JoinOptions(maxJoinRows: 200_000_000) }
    pub fun write(to out: inout some TextOutputStream) -> bool {
        TextStreamFmt.writeText(to: &out, b"JoinOptions(maxJoinRows=") && TextStreamFmt.writeU64(to: &out, self.maxJoinRows as u64) && TextStreamFmt.writeByte(to: &out, ')')
    }
    pub fun toString() -> String { var s = String(capacity: 48)
        _ = self.write(to: &s)
        s }
}
/// Vectorized columnar operators over `Table` (`proven mod`, HashDoS-resistant, zero leaks).
pub struct TableOps: Sendable {
    private static fun gatherOneCol(_ src: Table, col: usize, _ rows: Span<usize>, count: usize, dst: inout Table) {
        let kind: ColumnKind = src.columnKind(col)
        let name: Span<u8> = src.columnName(col)
        if kind == .int64 { var c = Int64Column(capacity: count)
            for i in 0..count { if src.isNull(col: col, row: rows[i]) { c.appendNull() } else { c.append(src.getI64(col: col, row: rows[i])) } }
            let _ok: bool = dst.addInt64Column(name, c)
            c.release() }
        else if kind == .float64 { var c = Float64Column(capacity: count)
            for i in 0..count { if src.isNull(col: col, row: rows[i]) { c.appendNull() } else { c.append(src.getF64(col: col, row: rows[i])) } }
            let _ok: bool = dst.addFloat64Column(name, c)
            c.release() }
        else { var c = StringColumn(capacity: count)
            for i in 0..count { if src.isNull(col: col, row: rows[i]) { c.appendNull() } else { c.appendBytes(src.getStr(col: col, row: rows[i])) } }
            let _ok: bool = dst.addStringColumn(name, c)
            c.release() }
    }
    /// Projects the columns listed in `colIndices` into a new `Table` (preserving row order and nulls).
    pub static fun select(_ table: Table, colIndices: Span<usize>) -> Table {
        var out = Table()
        let n: usize = table.rowCount
        var allRows = Span<usize>(heap: n > 0 ? n : 1)
        defer { allRows.deallocate() }
        for r in 0..n { allRows[r] = r }
        for i in 0..colIndices.count { let c: usize = colIndices[i]
            if c < table.columnCount { TableOps.gatherOneCol(table, col: c, allRows, count: n, &out) } }
        out
    }
    /// Materializes a new `Table` containing rows `rowIndices[0..count)` across all columns.
    pub static fun takeRows(_ table: Table, rowIndices: Span<usize>, count: usize) -> Table {
        var out = Table()
        let lim: usize = count <= rowIndices.count ? count : rowIndices.count
        for c in 0..table.columnCount { TableOps.gatherOneCol(table, col: c, rowIndices, count: lim, &out) }
        out
    }
    private @target(simd) static fun collectMaskIndices(_ keep: Span<u8>, count: usize, outIdx: inout Span<usize>) -> usize
    spec { effects no_alloc, no_recursion; requires count <= keep.count && count <= outIdx.count && count <= 1_000_000_000 } {
        let vZero = Simd16<u8>.zero()
        var k: usize = 0
        var r: usize = 0
        while r + 64 <= count invariant r <= count && k <= r limit count - r {
            let m0 = Simd16<u8>.load(keep, at: r).eqMask(vZero)
            let m1 = Simd16<u8>.load(keep, at: r +% 16).eqMask(vZero)
            let m2 = Simd16<u8>.load(keep, at: r +% 32).eqMask(vZero)
            let m3 = Simd16<u8>.load(keep, at: r +% 48).eqMask(vZero)
            var bits64: u64 = m0.movemask64(m1, m2, m3) ^ 0xFFFF_FFFF_FFFF_FFFF
            while bits64 != 0 limit 64 { outIdx[k] = r +% (Bits.trailingZeros64(bits64) as usize)
                k +%= 1
                bits64 &= bits64 -% 1 }
            r += 64
        }
        while r + 16 <= count invariant r <= count && k <= r limit 4 {
            var bits: u32 = (Simd16<u8>.load(keep, at: r).eqMask(vZero).movemask() ^ 0xFFFF) & 0xFFFF
            while bits != 0 limit 16 { outIdx[k] = r +% (Bits.trailingZeros32(bits) as usize)
                k +%= 1
                bits &= bits -% 1 }
            r += 16
        }
        while r < count invariant r <= count && k <= r limit 16 { if keep[r] != 0 { outIdx[k] = r
            k +%= 1 }
            r += 1 }
        k
    }
    private @target(scalar) static fun collectMaskIndices(_ keep: Span<u8>, count: usize, outIdx: inout Span<usize>) -> usize
    spec { effects no_alloc, no_recursion; requires count <= keep.count && count <= outIdx.count && count <= 1_000_000_000 } {
        var k: usize = 0
        for r in 0..count { if keep[r] != 0 { outIdx[k] = r
            k +%= 1 } }
        k
    }
    /// Filters `table` keeping every row `r` where `keep[r] != 0` via single-proxy `@target(simd|scalar)` `Simd16<u8>`.
    pub static fun filterMask(_ table: Table, keep: Span<u8>) -> Table {
        let n: usize = table.rowCount < keep.count ? table.rowCount : keep.count
        if n == 0 { return Table() }
        var idx = Span<usize>(heap: n)
        defer { idx.deallocate() }
        TableOps.takeRows(table, rowIndices: idx, count: TableOps.collectMaskIndices(keep, count: n, &idx))
    }
    private static fun filterI64Mask(_ table: Table, col: usize, minInclusive: i64, maxInclusive: i64, keep: inout Span<u8>) {
        for r in 0..table.rowCount {
            if !table.isNull(col: col, row: r) { let v: i64 = table.getI64(col: col, row: r)
                if v >= minInclusive && v <= maxInclusive { keep[r] = 1 } }
        }
    }
    /// Filters `table` keeping non-null rows where `minInclusive <= col[r] <= maxInclusive` (int64).
    pub static fun filterI64(_ table: Table, col: usize, minInclusive: i64, maxInclusive: i64) -> Table {
        let n: usize = table.rowCount
        if n == 0 || col >= table.columnCount || table.columnKind(col) != .int64 { return Table() }
        var keep = Span<u8>(heap: n)
        defer { keep.deallocate() }
        TableOps.filterI64Mask(table, col: col, minInclusive: minInclusive, maxInclusive: maxInclusive, &keep)
        TableOps.filterMask(table, keep: keep)
    }
    /// Filters `table` keeping finite non-null rows where `minInclusive <= col[r] <= maxInclusive` (float64).
    pub static fun filterF64(_ table: Table, col: usize, minInclusive: f64, maxInclusive: f64) -> Table {
        let n: usize = table.rowCount
        if n == 0 || col >= table.columnCount || table.columnKind(col) != .float64 { return Table() }
        var idx = Span<usize>(heap: n)
        defer { idx.deallocate() }
        var k: usize = 0
        for r in 0..n { if !table.isNull(col: col, row: r) { let v: f64 = table.getF64(col: col, row: r)
            if Stats.isFinite(v) && v >= minInclusive && v <= maxInclusive { idx[k] = r
                k +%= 1 } } }
        TableOps.takeRows(table, rowIndices: idx, count: k)
    }
    private static fun lessRow(_ table: Table, col: usize, isF64: bool, asc: bool, a: usize, b: usize) -> bool {
        let na: bool = table.isNull(col: col, row: a)
        let nb: bool = table.isNull(col: col, row: b)
        if na || nb { return !na && nb }
        if !isF64 {
            let va: i64 = table.getI64(col: col, row: a)
            let vb: i64 = table.getI64(col: col, row: b)
            return asc ? (va < vb) : (va > vb)
        }
        let fa: f64 = table.getF64(col: col, row: a)
        let fb: f64 = table.getF64(col: col, row: b)
        if fa != fa || fb != fb { return !(fa != fa) && (fb != fb) }
        asc ? (fa < fb) : (fa > fb)
    }
    private static fun siftDownRows(_ table: Table, col: usize, isF64: bool, asc: bool, idx: inout Span<usize>, start: usize, end: usize) {
        var root: usize = start
        while root *% 2 +% 1 < end limit 64 {
            let left: usize = root *% 2 +% 1
            let right: usize = left +% 1
            var best: usize = root
            if TableOps.lessRow(table, col: col, isF64: isF64, asc: asc, a: idx[best], b: idx[left]) { best = left }
            if right < end && TableOps.lessRow(table, col: col, isF64: isF64, asc: asc, a: idx[best], b: idx[right]) { best = right }
            if best == root { return }
            let tmp: usize = idx[root]
            idx[root] = idx[best]
            idx[best] = tmp
            root = best
        }
    }
    private static fun sortByNumeric(_ table: Table, col: usize, isF64: bool, ascending: bool) -> Table {
        let n: usize = table.rowCount
        if n == 0 || col >= table.columnCount { return Table() }
        var idx = Span<usize>(heap: n)
        defer { idx.deallocate() }
        for r in 0..n { idx[r] = r }
        var start: usize = n / 2
        while start > 0 limit 268_435_456 { start -%= 1
            TableOps.siftDownRows(table, col: col, isF64: isF64, asc: ascending, &idx, start: start, end: n) }
        var end: usize = n
        while end > 1 limit 268_435_456 { end -%= 1
            let tmp: usize = idx[0]
            idx[0] = idx[end]
            idx[end] = tmp
            TableOps.siftDownRows(table, col: col, isF64: isF64, asc: ascending, &idx, start: 0, end: end) }
        TableOps.takeRows(table, rowIndices: idx, count: n)
    }
    pub static fun sortByI64(_ table: Table, col: usize, ascending: bool = true) -> Table { (col < table.columnCount && table.columnKind(col) == .int64) ? TableOps.sortByNumeric(table, col: col, isF64: false, ascending: ascending) : Table() }
    pub static fun sortByF64(_ table: Table, col: usize, ascending: bool = true) -> Table { (col < table.columnCount && table.columnKind(col) == .float64) ? TableOps.sortByNumeric(table, col: col, isF64: true, ascending: ascending) : Table() }
    private static fun makeSipKeys(seedOut: inout Span<u64>)
    spec { effects io.rng } {
        var raw = Span<u8>(stack: 16)
        SwissLayout.fillRandomSeed(&raw, fallbackAddr: seedOut.rawPtr as u64)
        seedOut[0] = SwissLayout.seedLo(raw)
        seedOut[1] = SwissLayout.seedHi(raw)
        ConstantTime.wipe(&raw)
    }
    private static fun lookupOrInsertGroup(
        _ table: Table, keyCol: usize, row: usize, hash: u64, maxGroups: usize,
        headByHash: inout Dictionary<u64, usize>, groupNext: inout Array<usize>, groupRepRow: inout Array<usize>
    ) -> i64
    spec { effects io.rng } {
        let head1: usize = headByHash.getOr(hash, fallback: 0)
        var cur1: usize = head1
        while cur1 != 0 limit 262_144 {
            let gid: usize = cur1 -% 1
            if table.cellEquals(keyCol, rowA: groupRepRow.get(gid), table, colB: keyCol, rowB: row) {
                return gid as i64
            }
            cur1 = groupNext.get(gid)
        }
        let nextId: usize = groupRepRow.count
        if nextId >= maxGroups { return -1 }
        groupRepRow.append(row)
        groupNext.append(head1)
        headByHash.set(hash, nextId +% 1)
        nextId as i64
    }
    private static fun accumGroupSum(
        _ table: Table, valCol: usize, vk: ColumnKind, row: usize, gid: usize,
        counts: inout Array<i64>, sumsI64: inout Array<i64>, ovfI64: inout Array<u64>, sumsF64: inout Array<u64>
    ) {
        if table.isNull(col: valCol, row: row) { return }
        if vk == .int64 {
            let prevCnt: i64 = counts.get(gid)
            counts.set(gid, prevCnt +% 1)
            if ovfI64.get(gid) == 0 {
                var sBox = Span<i64>(stack: 1)
                let prevSum: i64 = sumsI64.get(gid)
                if ValidityOps.checkedAddI64(prevSum, table.getI64(col: valCol, row: row), &sBox) {
                    sumsI64.set(gid, sBox[0])
                } else { ovfI64.set(gid, 1) }
            }
            return
        }
        let v: f64 = table.getF64(col: valCol, row: row)
        if Stats.isFinite(v) {
            let prevCnt: i64 = counts.get(gid)
            let prevF: f64 = Math.bitsToF64(sumsF64.get(gid))
            counts.set(gid, prevCnt +% 1)
            sumsF64.set(gid, Math.f64ToBits(prevF + v))
        }
    }
    private static fun buildGroupSumTable(
        _ table: Table, keyCol: usize, vk: ColumnKind, _ groupRepRow: Array<usize>,
        _ counts: Array<i64>, _ sumsI64: Array<i64>, _ ovfI64: Array<u64>, _ sumsF64: Array<u64>
    ) -> Table {
        let gCnt: usize = groupRepRow.count
        var repSpan = Span<usize>(heap: gCnt > 0 ? gCnt : 1)
        defer { repSpan.deallocate() }
        for g in 0..gCnt { repSpan[g] = groupRepRow.get(g) }
        var out = Table()
        TableOps.gatherOneCol(table, col: keyCol, repSpan, count: gCnt, &out)
        var cntCol = Int64Column(capacity: gCnt)
        for g in 0..gCnt { cntCol.append(counts.get(g)) }
        let _cOk: bool = out.addInt64Column(b"count", cntCol)
        cntCol.release()
        if vk == .int64 {
            var sCol = Int64Column(capacity: gCnt)
            for g in 0..gCnt {
                if ovfI64.get(g) != 0 { sCol.appendNull() } else { sCol.append(sumsI64.get(g)) }
            }
            let _sOk: bool = out.addInt64Column(b"sum", sCol)
            sCol.release()
        } else {
            var sCol = Float64Column(capacity: gCnt)
            for g in 0..gCnt { sCol.append(Math.bitsToF64(sumsF64.get(g))) }
            let _sOk: bool = out.addFloat64Column(b"sum", sCol)
            sCol.release()
        }
        out
    }
    /// Groups `table` by `keyCol` (CSPRNG `SipHash-1-3` SwissTable + `maxGroups` DoS cap) and sums `valCol`.
    /// Returns `[keyCol, "count": i64, "sum": i64|f64]` (empty `Table` if `maxGroups` exceeded or bad columns).
    pub static fun groupBySum(
        _ table: Table, keyCol: usize, valCol: usize, options: GroupByOptions = GroupByOptions.defaults()
    ) -> Table
    spec { effects io.rng } {
        let n: usize = table.rowCount
        if n == 0 || keyCol >= table.columnCount || valCol >= table.columnCount { return Table() }
        let vk: ColumnKind = table.columnKind(valCol)
        if vk == .utf8 { return Table() }
        var keys = Span<u64>(stack: 2)
        TableOps.makeSipKeys(&keys)
        var headByHash = Dictionary<u64, usize>()
        var groupNext = Array<usize>()
        var groupRepRow = Array<usize>()
        var counts = Array<i64>()
        var sumsI64 = Array<i64>()
        var ovfI64 = Array<u64>()
        var sumsF64 = Array<u64>()
        defer { headByHash.release()
            groupNext.release()
            groupRepRow.release()
            counts.release()
            sumsI64.release()
            ovfI64.release()
            sumsF64.release() }
        for r in 0..n {
            let h: u64 = table.hashCell(k0: keys[0], k1: keys[1], col: keyCol, row: r)
            let gidS: i64 = TableOps.lookupOrInsertGroup(table, keyCol: keyCol, row: r, hash: h, maxGroups: options.maxGroups, &headByHash, &groupNext, &groupRepRow)
            if gidS < 0 { return Table() }
            let gid = gidS as usize
            if gid >= counts.count { counts.append(0)
                sumsI64.append(0)
                ovfI64.append(0)
                sumsF64.append(0) }
            TableOps.accumGroupSum(table, valCol: valCol, vk: vk, row: r, gid: gid, &counts, &sumsI64, &ovfI64, &sumsF64)
        }
        TableOps.buildGroupSumTable(table, keyCol: keyCol, vk: vk, groupRepRow, counts, sumsI64, ovfI64, sumsF64)
    }
    private static fun accumGroupMean(
        _ table: Table, valCol: usize, vk: ColumnKind, row: usize, gid: usize,
        counts: inout Array<i64>, means: inout Array<u64>, m2s: inout Array<u64>, scales: inout Array<u64>
    ) {
        if table.isNull(col: valCol, row: row) { return }
        let x: f64 = vk == .int64 ? (table.getI64(col: valCol, row: row) as f64) : table.getF64(col: valCol, row: row)
        if !Stats.isFinite(x) { return }
        let w = WelfordState(count: counts.get(gid) as usize, mean: Math.bitsToF64(means.get(gid)), m2: Math.bitsToF64(m2s.get(gid)), scale: Math.bitsToF64(scales.get(gid)), valid: true).updated(x)
        counts.set(gid, w.count as i64)
        means.set(gid, Math.f64ToBits(w.mean))
        m2s.set(gid, Math.f64ToBits(w.m2))
        scales.set(gid, Math.f64ToBits(w.scale))
    }
    private static fun buildGroupMeanTable(
        _ table: Table, keyCol: usize, _ groupRepRow: Array<usize>,
        _ counts: Array<i64>, _ means: Array<u64>, _ m2s: Array<u64>, _ scales: Array<u64>
    ) -> Table {
        let gCnt: usize = groupRepRow.count
        var repSpan = Span<usize>(heap: gCnt > 0 ? gCnt : 1)
        defer { repSpan.deallocate() }
        for g in 0..gCnt { repSpan[g] = groupRepRow.get(g) }
        var out = Table()
        TableOps.gatherOneCol(table, col: keyCol, repSpan, count: gCnt, &out)
        var cntCol = Int64Column(capacity: gCnt)
        var meanCol = Float64Column(capacity: gCnt)
        var sdCol = Float64Column(capacity: gCnt)
        for g in 0..gCnt {
            let c: i64 = counts.get(g)
            cntCol.append(c)
            meanCol.append(Math.bitsToF64(means.get(g)))
            let m2: f64 = Math.bitsToF64(m2s.get(g))
            let sc: f64 = Math.bitsToF64(scales.get(g))
            sdCol.append((c > 1 && m2 > 0.0) ? (Math.sqrt64(m2 / ((c -% 1) as f64)) * sc) : 0.0)
        }
        let _cOk: bool = out.addInt64Column(b"count", cntCol)
        let _mOk: bool = out.addFloat64Column(b"mean", meanCol)
        let _sOk: bool = out.addFloat64Column(b"stddev", sdCol)
        cntCol.release()
        meanCol.release()
        sdCol.release()
        out
    }
    /// Groups `table` by `keyCol` (CSPRNG `SipHash-1-3` SwissTable + `maxGroups` DoS cap) and computes overflow-safe scaled 1-pass Welford
    /// `count`, `mean`, and `stddev` over `valCol` (`int64` or `float64`, `F-10`).
    pub static fun groupByMean(
        _ table: Table, keyCol: usize, valCol: usize, options: GroupByOptions = GroupByOptions.defaults()
    ) -> Table
    spec { effects io.rng } {
        let n: usize = table.rowCount
        if n == 0 || keyCol >= table.columnCount || valCol >= table.columnCount || table.columnKind(valCol) == .utf8 { return Table() }
        let vk: ColumnKind = table.columnKind(valCol)
        var keys = Span<u64>(stack: 2)
        TableOps.makeSipKeys(&keys)
        var headByHash = Dictionary<u64, usize>()
        var groupNext = Array<usize>()
        var groupRepRow = Array<usize>()
        var counts = Array<i64>()
        var means = Array<u64>()
        var m2s = Array<u64>()
        var scales = Array<u64>()
        defer { headByHash.release()
            groupNext.release()
            groupRepRow.release()
            counts.release()
            means.release()
            m2s.release()
            scales.release() }
        for r in 0..n {
            let h: u64 = table.hashCell(k0: keys[0], k1: keys[1], col: keyCol, row: r)
            let gidS: i64 = TableOps.lookupOrInsertGroup(table, keyCol: keyCol, row: r, hash: h, maxGroups: options.maxGroups, &headByHash, &groupNext, &groupRepRow)
            if gidS < 0 { return Table() }
            let gid = gidS as usize
            if gid >= counts.count { counts.append(0)
                means.append(0)
                m2s.append(0)
                scales.append(Math.f64ToBits(1.0)) }
            TableOps.accumGroupMean(table, valCol: valCol, vk: vk, row: r, gid: gid, &counts, &means, &m2s, &scales)
        }
        TableOps.buildGroupMeanTable(table, keyCol: keyCol, groupRepRow, counts, means, m2s, scales)
    }
    private static fun buildRightIndex(_ right: Table, rightKeyCol: usize, k0: u64, k1: u64, headByHash: inout Dictionary<u64, usize>, rightNext: inout Array<usize>)
    spec { effects io.rng } {
        for rr in 0..right.rowCount {
            if right.isNull(col: rightKeyCol, row: rr) { rightNext.append(0)
                continue }
            let h: u64 = right.hashCell(k0: k0, k1: k1, col: rightKeyCol, row: rr)
            rightNext.append(headByHash.getOr(h, fallback: 0))
            headByHash.set(h, rr +% 1)
        }
    }
    private static fun materializeJoin(_ left: Table, _ right: Table, rightKeyCol: usize, _ matchL: Array<usize>, _ matchR: Array<usize>) -> Table {
        let mCnt: usize = matchL.count
        if mCnt == 0 { return Table() }
        var lSpan = Span<usize>(heap: mCnt)
        var rSpan = Span<usize>(heap: mCnt)
        defer { lSpan.deallocate() }
        defer { rSpan.deallocate() }
        for i in 0..mCnt { lSpan[i] = matchL.get(i)
            rSpan[i] = matchR.get(i) }
        var out = Table()
        for lc in 0..left.columnCount { TableOps.gatherOneCol(left, col: lc, lSpan, count: mCnt, &out) }
        for rc in 0..right.columnCount { if rc != rightKeyCol { TableOps.gatherOneCol(right, col: rc, rSpan, count: mCnt, &out) } }
        out
    }
    /// Equi-joins `left` and `right` on `(leftKeyCol == rightKeyCol)` using CSPRNG `SipHash-1-3` SwissTable (`maxJoinRows` DoS cap).
    pub static fun innerJoin(_ left: Table, leftKeyCol: usize, _ right: Table, rightKeyCol: usize, options: JoinOptions = JoinOptions.defaults()) -> Table
    spec { effects io.rng } {
        if left.isEmpty || right.isEmpty || leftKeyCol >= left.columnCount || rightKeyCol >= right.columnCount || left.columnKind(leftKeyCol) != right.columnKind(rightKeyCol) { return Table() }
        var keys = Span<u64>(stack: 2)
        TableOps.makeSipKeys(&keys)
        var headByHash = Dictionary<u64, usize>()
        var rightNext = Array<usize>()
        var matchL = Array<usize>()
        var matchR = Array<usize>()
        defer { headByHash.release()
            rightNext.release()
            matchL.release()
            matchR.release() }
        TableOps.buildRightIndex(right, rightKeyCol: rightKeyCol, k0: keys[0], k1: keys[1], &headByHash, &rightNext)
        for lr in 0..left.rowCount {
            if left.isNull(col: leftKeyCol, row: lr) { continue }
            var cur1: usize = headByHash.getOr(left.hashCell(k0: keys[0], k1: keys[1], col: leftKeyCol, row: lr), fallback: 0)
            while cur1 != 0 limit 4_194_304 {
                let rr: usize = cur1 -% 1
                if left.cellEquals(leftKeyCol, rowA: lr, right, colB: rightKeyCol, rowB: rr) {
                    if matchL.count >= options.maxJoinRows { return Table() }
                    matchL.append(lr)
                    matchR.append(rr)
                }
                cur1 = rightNext.get(rr)
            }
        }
        TableOps.materializeJoin(left, right, rightKeyCol: rightKeyCol, matchL, matchR)
    }
}

suite "al.std.data.table_ops — Single-Proxy SIMD Filter Mask & Relational Operators" {
    test "filterMask parity across empty & odd lengths (0,1,3,5,7,15,17,33) + filterF64 NaN guard" {
        let lens: Span<usize> = [0, 1, 3, 5, 7, 15, 17, 33]
        var mask = Span<u8>(stack: 34)
        for li in 0..lens.count {
            let n: usize = lens[li]
            var t = Table()
            var vc = Float64Column(capacity: n)
            var expectedKeep: usize = 0
            for r in 0..n {
                let keepByte: u8 = (r % 3 == 0) ? 1 : 0
                mask[r] = keepByte
                if keepByte != 0 { expectedKeep += 1 }
                vc.append((r == 2 && n > 2) ? (0.0 / 0.0) : (r as f64))
            }
            let _ok: bool = t.addFloat64Column(b"v", vc)
            vc.release()
            var f: Table = TableOps.filterMask(t, keep: mask[0..n])
            var fRange: Table = TableOps.filterF64(t, col: 0, minInclusive: 0.0, maxInclusive: 100.0)
            expect(f.rowCount == expectedKeep && fRange.rowCount == (n > 2 ? n - 1 : n))
            f.release()
            fRange.release()
            t.release()
        }
    }
}
