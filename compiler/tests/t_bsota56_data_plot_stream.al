/// Wave 86 (`t1077` / `BSOTA-56 W86-C`): `TextOutputStream` & Markdown/CSV Streaming for
/// `Plot` (`std/data/plot.al`), `CsvTable` (`std/data/csv_table.al`), and `Table` (`std/data/table.al`) (`proven mod`, `0` leaks).
proven mod compiler.tests.t_bsota56_data_plot_stream

use al.std.data.column
use al.std.data.csv_table
use al.std.data.plot
use al.std.data.table
use al.std.encoding.csv
use al.std.text.string
use al.std.text.terminal_sanitize
use al.std.text.text_stream

private fun buildDemoTable() -> Table {
    var t = Table()
    var names = StringColumn()
    names.appendBytes(b"us|east")
    names.appendBytes(b"=CMD()|evil\nline")
    var qty = Int64Column()
    qty.append(10)
    qty.append(-5)
    var price = Float64Column()
    price.append(12.5)
    price.appendNull()
    let _c0: bool = t.addStringColumn(b"region", names)
    let _c1: bool = t.addInt64Column(b"qty", qty)
    let _c2: bool = t.addFloat64Column(b"price", price)
    names.release()
    qty.release()
    price.release()
    t
}

suite "BSOTA-56 W86-C — Plot, CsvTable & Table TextOutputStream Parity" {
    test "Plot.writeSparkline & writeBarChartTty match sparklineTty/barChartTty byte-for-byte on TextSpanSink & String" {
        let vals: Span<f64> = [1.0, 4.0, 2.0, 8.0, 5.0]
        var refSpark: String = Plot.sparklineTty(vals)
        defer { refSpark.release() }

        var sb = Span<u8>(stack: 64)
        var sink = TextSpanSink(buffer: sb)
        expect(Plot.writeSparkline(to: &sink, values: vals) && sink.written == refSpark.utf8)

        var strSpark = String(capacity: 32)
        defer { strSpark.release() }
        expect(Plot.writeSparkline(to: &strSpark, values: vals) && strSpark.utf8 == refSpark.utf8)

        var labels = StringColumn()
        defer { labels.release() }
        labels.appendBytes(b"api")
        labels.appendBytes([0x64, 0x62, 0x1B, 0x5B, 0x33, 0x31, 0x6D])
        let barVals: Span<f64> = [25.0, 100.0]
        var refBar: String = Plot.barChartTty(title: b"Latency", labels: labels, values: barVals, barWidth: 16)
        defer { refBar.release() }

        var bb = Span<u8>(stack: 256)
        var barSink = TextSpanSink(buffer: bb)
        expect(Plot.writeBarChartTty(to: &barSink, title: b"Latency", labels: labels, values: barVals, barWidth: 16))
        expect(barSink.written == refBar.utf8 && TerminalSanitizer.isClean(barSink.written, allowNewlineTab: true))

        var barStr = String(capacity: 256)
        defer { barStr.release() }
        expect(Plot.writeBarChartTty(to: &barStr, title: b"Latency", labels: labels, values: barVals, barWidth: 16))
        expect(barStr.utf8 == refBar.utf8)
    }

    test "CsvTable.writeCsvSafe matches toCsvSafe byte-for-byte with CWE-1236 neutralization on TextSpanSink & String" {
        var t: Table = buildDemoTable()
        defer { t.release() }

        var refCsv: String = CsvTable.toCsvSafe(t, options: CsvWriteOptions.safe())
        defer { refCsv.release() }
        expect(refCsv.count > 20)

        var cb = Span<u8>(stack: 256)
        var csvSink = TextSpanSink(buffer: cb)
        expect(CsvTable.writeCsvSafe(to: &csvSink, t, options: CsvWriteOptions.safe()))
        expect(csvSink.written == refCsv.utf8)

        var csvStr = String(capacity: 256)
        defer { csvStr.release() }
        expect(CsvTable.writeCsvSafe(to: &csvStr, t, options: CsvWriteOptions.safe()))
        expect(csvStr.utf8 == refCsv.utf8)
    }

    test "Table.writeMarkdown & toMarkdown escape pipes & newlines identically on TextSpanSink & String" {
        var t: Table = buildDemoTable()
        defer { t.release() }

        var mdStr: String = t.toMarkdown(maxRows: 10)
        defer { mdStr.release() }

        var mb = Span<u8>(stack: 256)
        var mdSink = TextSpanSink(buffer: mb)
        expect(t.writeMarkdown(to: &mdSink, maxRows: 10) && mdSink.written == mdStr.utf8)

        var mdStrSink = String(capacity: 256)
        defer { mdStrSink.release() }
        expect(t.writeMarkdown(to: &mdStrSink, maxRows: 10) && mdStrSink.utf8 == mdStr.utf8)

        let want: Span<u8> = b"| region | qty | price |\n|---|---|---|\n| us\\|east | 10 | 12.5000 |\n| =CMD()\\|evil line | -5 | null |\n"
        expect(mdStr.utf8 == want && TerminalSanitizer.isClean(mdStr.utf8, allowNewlineTab: true))
    }
}
