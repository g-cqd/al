/// Wave 58 (`t887`, `BSOTA-42` `W58-3` + `W58-4`) End-to-End & Adversarial Security Suite:
/// - Vectorized SIMD CSV -> Arrow-aligned `Table` -> `filter` -> `select` -> `sortBy` -> `groupBySum`/`groupByMean`
///   -> `innerJoin` -> `Stats` summarize -> CWE-1236-safe CSV export roundtrip (`0` leaks!)
/// - Hostile-input defenses: `maxGroups` & `maxJoinRows` DoS caps, `i64` sum overflow check, `NaN`/null validity
///   bitmap handling, OWASP CWE-79 SVG XSS escaping (`<script>alert(1)</script>`), and `OSC 52` TTY sanitization!
proven mod compiler.tests.t_data_table_and_plot

use al.std.data
use al.std.encoding.csv
use al.std.math.stats
use al.std.text.markup.xml_writer
use al.std.text.string
use al.std.text.terminal_sanitize

private fun containsBytes(_ hay: Span<u8>, _ needle: Span<u8>) -> bool
spec { effects no_alloc, no_recursion } {
    if needle.count == 0 || needle.count > hay.count { return false }
    let lim: usize = hay.count -% needle.count +% 1
    for i in 0..lim {
        var ok = true
        for j in 0..needle.count { if hay[i +% j] != needle[j] { ok = false
            break } }
        if ok { return true }
    }
    false
}

suite "Wave 58 BSOTA-42: Arrow Columnar Table, Vectorized CSV/GroupBy/Join & XSS/ANSI-Proof Plot" {
    test "end-to-end CSV -> Table -> filter -> select -> sortBy -> Stats -> CWE-1236 CSV export" {
        var csvBuf = Span<u8>(stack: 160)
        csvBuf[0] = 0xEF
        csvBuf[1] = 0xBB
        csvBuf[2] = 0xBF
        let body: Span<u8> = b"region,qty,price,note\r\nus,2,10.5,ok\r\neu,3,20.0,NA\r\nus,5,30.5,=CMD|'calc'!A0\r\nap,1,-4.5,neg\r\n"
        for i in 0..body.count { csvBuf[3 +% i] = body[i] }

        var t: Table = CsvTable.fromCsv(csvBuf[0..(3 +% body.count)])
        expect(t.rowCount == 4 && t.columnCount == 4)
        expect(t.findColumn(b"region") == 0 && t.findColumn(b"qty") == 1 && t.findColumn(b"price") == 2 && t.findColumn(b"note") == 3)
        expect(t.columnKind(0) == .utf8 && t.columnKind(1) == .int64 && t.columnKind(2) == .float64 && t.columnKind(3) == .utf8)
        expect(t.isNull(col: 3, row: 1) && t.columnNullCount(3) == 1 && t.columnNullCount(1) == 0)
        expect(t.sumI64Checked(1).value == 11 && !t.sumI64Checked(1).overflowed)

        var pos: Table = TableOps.filterF64(t, col: 2, minInclusive: 0.0, maxInclusive: 100.0)
        expect(pos.rowCount == 3 && pos.sumI64Checked(1).value == 10)
        let stats: StatsSummary = pos.summarizeF64(2)
        expect(stats.valid && stats.count == 3 && stats.median == 20.0)

        let selCols: Span<usize> = [0, 2]
        var proj: Table = TableOps.select(pos, colIndices: selCols)
        expect(proj.rowCount == 3 && proj.columnCount == 2 && proj.findColumn(b"price") == 1)
        proj.release()

        var sorted: Table = TableOps.sortByF64(pos, col: 2, ascending: true)
        expect(sorted.rowCount == 3 && sorted.getF64(col: 2, row: 0) == 10.5 && sorted.getF64(col: 2, row: 2) == 30.5)
        sorted.release()
        pos.release()

        var exported: String = CsvTable.toCsvSafe(t)
        let expSpan: Span<u8> = exported.asSpan()
        expect(containsBytes(expSpan, b"\"'=CMD|'calc'!A0\""))
        expect(containsBytes(expSpan, b",-4.500000,"))
        exported.release()
        t.release()
    }

    test "CSPRNG SipHash-1-3 groupBySum, 1-pass Welford groupByMean & innerJoin with zero leaks" {
        let body: Span<u8> = b"region,qty,price\nus,2,10.5\neu,3,20.0\nus,5,30.5\n"
        var pos: Table = CsvTable.fromCsv(body)
        var gSum: Table = TableOps.groupBySum(pos, keyCol: 0, valCol: 1)
        expect(gSum.rowCount == 2 && gSum.columnCount == 3)
        expect(gSum.getI64(col: 1, row: 0) == 2 && gSum.getI64(col: 2, row: 0) == 7)
        expect(gSum.getI64(col: 1, row: 1) == 1 && gSum.getI64(col: 2, row: 1) == 3)

        var gMean: Table = TableOps.groupByMean(pos, keyCol: 0, valCol: 2)
        expect(gMean.rowCount == 2 && Math.abs64(gMean.getF64(col: 2, row: 0) - 20.5) < 1e-12)
        gMean.release()
        pos.release()

        var dim = Table()
        var dReg = StringColumn()
        var dTax = Float64Column()
        dReg.appendBytes(b"us")
        dReg.appendBytes(b"eu")
        dTax.append(0.08)
        dTax.append(0.20)
        let _d0: bool = dim.addStringColumn(b"region", dReg)
        let _d1: bool = dim.addFloat64Column(b"tax", dTax)
        dReg.release()
        dTax.release()

        var joined: Table = TableOps.innerJoin(gSum, leftKeyCol: 0, dim, rightKeyCol: 0)
        expect(joined.rowCount == 2 && joined.columnCount == 4 && joined.findColumn(b"tax") == 3)
        expect(Math.abs64(joined.getF64(col: 3, row: 0) - 0.08) < 1e-12 && Math.abs64(joined.getF64(col: 3, row: 1) - 0.20) < 1e-12)
        joined.release()
        dim.release()
        gSum.release()
    }

    test "hostile inputs: maxGroups/maxJoinRows DoS caps, i64 overflow, NaN/null validity, and CSV DoS rejection" {
        var t = Table()
        defer { t.release() }
        var k = Int64Column()
        var v = Int64Column()
        k.append(1)
        k.append(2)
        k.append(3)
        v.append(9_223_372_036_854_775_800)
        v.append(100)
        v.appendNull()
        let _a: bool = t.addInt64Column(b"k", k)
        let _b: bool = t.addInt64Column(b"v", v)
        k.release()
        v.release()

        // Overflow-checked i64 sum MUST fail closed (`overflowed == true`) instead of wrapping!
        expect(t.sumI64Checked(1).overflowed)

        // `maxGroups = 2` DoS cap MUST fail closed on 3 distinct groups!
        var capped: Table = TableOps.groupBySum(t, keyCol: 0, valCol: 1, options: GroupByOptions(maxGroups: 2))
        defer { capped.release() }
        expect(capped.isEmpty)

        // Cartesian-explosion `maxJoinRows = 4` DoS cap on 3x3 duplicate keys (9 output rows > 4) MUST fail closed!
        var dup = Table()
        defer { dup.release() }
        var dk = Int64Column()
        dk.append(7)
        dk.append(7)
        dk.append(7)
        let _dk: bool = dup.addInt64Column(b"k", dk)
        dk.release()
        var bomb: Table = TableOps.innerJoin(dup, leftKeyCol: 0, dup, rightKeyCol: 0, options: JoinOptions(maxJoinRows: 4))
        defer { bomb.release() }
        expect(bomb.isEmpty)

        // Reject hostile CSV exceeding maxRows or containing NUL byte
        var badCsv: Table = CsvTable.fromCsv(b"a\n1\n2\n3\n", maxRows: 2)
        defer { badCsv.release() }
        expect(badCsv.isEmpty)
        let nulCsv: Span<u8> = [0x61, 0x0A, 0x31, 0x00, 0x32, 0x0A]
        var badNul: Table = CsvTable.fromCsv(nulCsv)
        defer { badNul.release() }
        expect(badNul.isEmpty)
    }

    test "Plot SVG blocks XSS & XML C0 control bytes; Plot TTY blocks OSC 52, CSI, BiDi & NaN" {
        var labels = StringColumn()
        defer { labels.release() }
        labels.appendBytes(b"\"<script>alert(1)</script>")
        labels.appendBytes([0x6F, 0x6B, 0x1B, 0x5D, 0x35, 0x32, 0x3B, 0x63, 0x3B, 0x5A, 0x07, 0x21])
        let vals: Span<f64> = [42.0, 0.0 / 0.0]

        var svgBar: String = Plot.barChartSvg(title: b"Title <svg/onload=alert(1)>", labels: labels, values: vals, color: .blue)
        defer { svgBar.release() }
        let barSp: Span<u8> = svgBar.asSpan()
        expect(barSp.count > 100)
        expect(!containsBytes(barSp, b"<script"))
        expect(!containsBytes(barSp, b"<svg/onload"))
        expect(containsBytes(barSp, b"&lt;script&gt;alert(1)&lt;/script&gt;"))
        for i in 0..barSp.count { expect(XMLWriter.isValidXml10Byte(barSp[i])) }

        let xs: Span<f64> = [0.0, 1.0, 0.0 / 0.0, 2.0]
        let ys: Span<f64> = [1.0, 3.0, 5.0, 2.0]
        var svgLine: String = Plot.lineChartSvg(title: b"Trend", xs: xs, ys: ys, color: .teal)
        var svgScat: String = Plot.scatterChartSvg(title: b"Points", xs: xs, ys: ys, color: .coral)
        defer { svgLine.release() }
        defer { svgScat.release() }
        expect(containsBytes(svgLine.asSpan(), b"<polyline") && containsBytes(svgScat.asSpan(), b"<circle"))

        var ttyBar: String = Plot.barChartTty(title: b"Report", labels: labels, values: vals, barWidth: 16)
        var ttySpark: String = Plot.sparklineTty(ys)
        defer { ttyBar.release() }
        defer { ttySpark.release() }
        expect(TerminalSanitizer.isClean(ttyBar.asSpan(), allowNewlineTab: true))
        expect(TerminalSanitizer.isClean(ttySpark.asSpan()))
        expect(containsBytes(ttyBar.asSpan(), b"ok! |"))
    }
}
