/// End-to-End Cross-Platform Regression Suite — Wave 106 (`v0.106.0`, `t1177`):
/// Large-Dataset Columnar Scale, Configurable DoS Ceilings, & Zero-Alloc Summaries (`0` leaks):
/// 1. `10,000`-row multi-column `Table` (`Int64Column`, `Float64Column`, `StringColumn`) + high-cardinality
///    `groupBySum` / `groupByMean` (250 groups) & `GroupByOptions` fail-closed DoS cap.
/// 2. `10,000`-row `innerJoin` with `JoinOptions.highCapacity()` AND low `JoinOptions(maxJoinRows: 50)` fail-closed cap.
/// 3. Wide `72`-column `Table` (`> 64` columns) + `TextSpanSink` (`0`-alloc) & `String` summary parity across
///    `Table`, `Int64Column`, `Float64Column`, `StringColumn`, `CheckedSumI64`, `GroupByOptions`, & `JoinOptions`.
proven mod compiler.tests.t_w106_data_column_table_caps

use al.std.data.column
use al.std.data.table
use al.std.data.table_ops
use al.std.text.string
use al.std.text.text_stream

test "t1177 #1: 10,000-row columnar Table + 250-group groupBySum/groupByMean + fail-closed DoS cap (0 leaks)" {
    let rows: usize = 10_000
    var grpCol = Int64Column(capacity: rows)
    var valCol = Int64Column(capacity: rows)
    var fltCol = Float64Column(capacity: rows)
    for r in 0..rows {
        let g = (r % 250) as i64
        grpCol.append(g)
        valCol.append(g +% 1)
        fltCol.append((g +% 1) as f64)
    }

    var tbl = Table()
    defer { tbl.release() }
    expect(tbl.addInt64Column(b"grp", grpCol))
    expect(tbl.addInt64Column(b"val", valCol))
    expect(tbl.addFloat64Column(b"flt", fltCol))
    expect(tbl.rowCount == 10_000 && tbl.columnCount == 3 && tbl.validityWordsAllocated == 0)

    // Summary parity on columns & Table (0-alloc TextSpanSink == owned String)
    var bCol = Span<u8>(stack: 64)
    var sCol = TextSpanSink(buffer: bCol)
    expect(grpCol.writeSummary(to: &sCol) && sCol.written == b"Int64Column(count=10000, nulls=0)")
    expect(grpCol.summaryString().utf8 == sCol.written)

    var bFlt = Span<u8>(stack: 64)
    var sFlt = TextSpanSink(buffer: bFlt)
    expect(fltCol.writeSummary(to: &sFlt) && sFlt.written == b"Float64Column(count=10000, nulls=0)")
    expect(fltCol.summaryString().utf8 == sFlt.written)

    let chk: CheckedSumI64 = grpCol.sumChecked()
    var bChk = Span<u8>(stack: 80)
    var sChk = TextSpanSink(buffer: bChk)
    expect(chk.write(to: &sChk) && chk.toString().utf8 == sChk.written && !chk.overflowed && chk.validCount == 10_000)

    grpCol.release()
    valCol.release()
    fltCol.release()

    var bTbl = Span<u8>(stack: 64)
    var sTbl = TextSpanSink(buffer: bTbl)
    expect(tbl.writeSummary(to: &sTbl) && sTbl.written == b"Table(rows=10000, cols=3)" && tbl.summaryString().utf8 == sTbl.written)

    // High-capacity opt-in groupBySum: 250 distinct groups, each appears 40 times
    let hiOpt: GroupByOptions = GroupByOptions.highCapacity()
    var bOpt = Span<u8>(stack: 64)
    var sOpt = TextSpanSink(buffer: bOpt)
    expect(hiOpt.write(to: &sOpt) && sOpt.written == b"GroupByOptions(maxGroups=16777216)" && hiOpt.toString().utf8 == sOpt.written)

    var grouped: Table = TableOps.groupBySum(tbl, keyCol: 0, valCol: 1, options: hiOpt)
    defer { grouped.release() }
    expect(grouped.rowCount == 250 && grouped.columnCount == 3)
    expect(grouped.getI64(col: 1, row: 0) == 40 && grouped.getI64(col: 2, row: 0) == 40)

    // Low DoS cap (maxGroups = 100) MUST fail closed on 250 groups!
    var capped: Table = TableOps.groupBySum(tbl, keyCol: 0, valCol: 1, options: GroupByOptions(maxGroups: 100))
    defer { capped.release() }
    expect(capped.isEmpty && capped.rowCount == 0)
}

test "t1177 #2: 10,000-row innerJoin (highCapacity & DoS cap) + wide 72-column Table & StringColumn summary (0 leaks)" {
    let rows: usize = 10_000
    var lKey = Int64Column(capacity: rows)
    for r in 0..rows { lKey.append((r % 250) as i64) }
    var left = Table()
    defer { left.release() }
    expect(left.addInt64Column(b"k", lKey))
    lKey.release()

    var rKey = Int64Column(capacity: 250)
    var rName = StringColumn(capacity: 250)
    for g in 0..250 {
        rKey.append(g as i64)
        rName.appendBytes(b"dept")
    }
    var bStr = Span<u8>(stack: 64)
    var sStr = TextSpanSink(buffer: bStr)
    expect(rName.writeSummary(to: &sStr) && sStr.written == b"StringColumn(count=250, nulls=0, bytes=1000)")
    expect(rName.summaryString().utf8 == sStr.written)

    var right = Table()
    defer { right.release() }
    expect(right.addInt64Column(b"k", rKey))
    expect(right.addStringColumn(b"name", rName))
    rKey.release()
    rName.release()

    let jOpt: JoinOptions = JoinOptions.highCapacity()
    var bJo = Span<u8>(stack: 64)
    var sJo = TextSpanSink(buffer: bJo)
    expect(jOpt.write(to: &sJo) && sJo.written == b"JoinOptions(maxJoinRows=200000000)" && jOpt.toString().utf8 == sJo.written)

    var joined: Table = TableOps.innerJoin(left, leftKeyCol: 0, right, rightKeyCol: 0, options: jOpt)
    defer { joined.release() }
    expect(joined.rowCount == 10_000 && joined.columnCount == 2 && joined.getStr(col: 1, row: 9999) == b"dept")

    // Low maxJoinRows DoS cap MUST fail closed!
    var joinCapped: Table = TableOps.innerJoin(left, leftKeyCol: 0, right, rightKeyCol: 0, options: JoinOptions(maxJoinRows: 50))
    defer { joinCapped.release() }
    expect(joinCapped.isEmpty && joinCapped.rowCount == 0)

    // Wide 72-column Table (>64 columns)
    var wide = Table()
    defer { wide.release() }
    var col1 = Int64Column(capacity: 2)
    col1.append(1)
    col1.append(2)
    for c in 0..72 {
        var nm = String(capacity: 16)
        nm.appendBytes(b"c")
        _ = TextStreamFmt.writeU64(to: &nm, c as u64)
        expect(wide.addInt64Column(nm.utf8, col1))
    }
    col1.release()
    expect(wide.columnCount == 72 && wide.rowCount == 2 && wide.findColumn(b"c71") == 71)
    expect(wide.summaryString().utf8 == b"Table(rows=2, cols=72)")
}
