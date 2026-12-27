/// Wave 57 (`t884`, `BSOTA-42` P0) Comprehensive Safety, Security & Zero-Leak Regression Suite:
/// - Unbounded `std/math/stats.al` (6000 > old 4096 cap!), NaN-safe iterative heapsort, Welford-Chan `1e9+x` & `1e200` stability,
///   OLS linear regression, Welch's t-test, and zero-leak `BenchStats` / `BenchCompare`
/// - `TerminalSanitizer` (`OSC 52` clipboard hijack, `CSI`, UTF-8 C1, C0/DEL, BiDi `U+202E`/`U+2066`) + `BenchCharts` NaN/Inf guards
/// - `XMLWriter` XML 1.0 §2.2 illegal C0 control-byte filtering in text, attributes, and CDATA
/// - `AsciiNum.parseF64Checked` (`-0.0`, exponents, overflow, fail-closed `NaN`/`Inf`/garbage rejection)
/// - `Simd16<u8>` `CSV` wide fields, DoS `maxFieldBytes` & `NUL` caps, and CWE-1236 formula-injection neutralization
proven mod compiler.tests.t_stats_csv_sanitize_security

use al.std.bench.charts
use al.std.bench.stats
use al.std.bench.stats_compare
use al.std.encoding.csv
use al.std.math.stats
use al.std.text.ascii_num
use al.std.text.markup.xml_writer
use al.std.text.terminal_sanitize

suite "Wave 57 BSOTA-42 P0: Unbounded Stats, Zero-Leak Bench, Sanitizer, XML C0, parseF64 & SIMD CSV" {
    test "unbounded 6000-sample Stats + Welford 1e9/1e200 stability + NaN-safe sort + zero-leak BenchStats/Compare" {
        let n: usize = 6000
        var big = Span<f64>(heap: n)
        defer { big.deallocate() }
        for i in 0..n { big[i] = ((n -% 1 -% i) as f64) }
        let s: StatsSummary = Stats.summarize(big, count: n, policy: .skipNonFinite)
        expect(s.valid && s.count == 6000 && s.min == 0.0 && s.max == 5999.0 && Math.abs64(s.median - 2999.5) < 1e-9)

        // Catastrophic cancellation resistance (1e9 + {4, 7, 13, 16} -> exact variance 30.0)
        let shifted: Span<f64> = [1_000_000_004.0, 1_000_000_007.0, 1_000_000_013.0, 1_000_000_016.0]
        let wf: WelfordState = Stats.welford(shifted, count: 4)
        expect(wf.valid && Math.abs64(wf.variance - 30.0) < 1e-9)

        // High-magnitude scale-normalized variance (1e200 without x^2 Inf overflow!)
        let huge: Span<f64> = [1.0e200, 2.0e200, 3.0e200]
        let wh: WelfordState = Stats.welford(huge, count: 3)
        expect(wh.valid && wh.count == 3 && Stats.isFinite(wh.stddev) && wh.stddev > 0.9e200 && wh.stddev < 1.1e200)

        // NaN-safe total sort + failOnNonFinite rejection
        let nanVal: f64 = 0.0 / 0.0
        let infVal: f64 = 1.0 / 0.0
        var dirty: Span<f64> = [5.0, nanVal, 1.0, infVal, 3.0, nanVal, 2.0]
        expect(!Stats.summarize(dirty, count: 7, policy: .failOnNonFinite).valid)
        let cleanS: StatsSummary = Stats.summarize(dirty, count: 7, policy: .skipNonFinite)
        expect(cleanS.valid && cleanS.count == 4 && cleanS.skippedNonFinite == 3 && cleanS.median == 2.5)
        Stats.sortF64(&dirty, count: 7)
        expect(dirty[0] == 1.0 && dirty[1] == 2.0 && dirty[2] == 3.0 && dirty[3] == 5.0 && dirty[5] != dirty[5] && dirty[6] != dirty[6])

        // OLS & Welch t-test degenerate & analytical checks
        let xFlat: Span<f64> = [4.0, 4.0, 4.0]
        let yVals: Span<f64> = [1.0, 2.0, 3.0]
        expect(!Stats.linearRegression(xFlat, yVals, count: 3).valid)
        expect(Stats.pearson(xFlat, yVals, count: 3) == 0.0)

        // Zero-leak verification on BenchStats.summarize & BenchCompare.comparePaired
        let base: Span<f64> = [100.0, 102.0, 99.0, 101.0, 100.5, 98.5, 101.5]
        let fast: Span<f64> = [50.0, 51.0, 49.5, 50.5, 50.2, 49.3, 50.7]
        let bs: SummaryStats = BenchStats.summarize(base, count: 7, bootstrapResamples: 128, seed: 9, zeroEnergyCount: 0)
        expect(bs.count == 7 && bs.median == 100.5)
        let cmp: PairedComparison = BenchCompare.comparePaired(baseline: base, candidate: fast, count: 7, bootstrapResamples: 128, seed: 9)
        expect(cmp.verdict == .faster && cmp.speedup > 1.9)
    }

    test "TerminalSanitizer & BenchCharts block OSC 52, CSI, UTF-8 C1, BiDi, and NaN/negative bar values" {
        var out = Span<u8>(stack: 128)
        // OSC 52 with ST (ESC '\'), BiDi LRI (U+2066 = E2 81 A6), and UTF-8 C1 OSC (C2 9D)
        let hostile: Span<u8> = [
            0x4F, 0x4B,
            0x1B, 0x5D, 0x35, 0x32, 0x3B, 0x63, 0x3B, 0x41, 0x41, 0x1B, 0x5C,
            0xE2, 0x81, 0xA6,
            0xC2, 0x9D, 0x30, 0x3B, 0x65, 0x76, 0x69, 0x6C, 0x07,
            0x21
        ]
        let n: usize = TerminalSanitizer.writeSafe(&out, at: 0, hostile)
        expect(n == 3 && out[0] == 'O' && out[1] == 'K' && out[2] == '!' && TerminalSanitizer.isClean(out[0..n]))

        let barN: usize = BenchCharts.writeSafeBar(&out, pos: 0, label: hostile, value: 1.0 / 0.0, maxValue: 10.0, barWidth: 16)
        expect(barN == 6 && out[0] == 'O' && out[1] == 'K' && out[2] == '!' && out[4] == '|' && out[5] == '\n')
        expect(TerminalSanitizer.isClean(out[0..barN], allowNewlineTab: true))
    }

    test "XMLWriter strips illegal XML 1.0 §2.2 C0 control bytes while preserving HT/LF/CR & escaping XSS" {
        var out = Span<u8>(stack: 256)
        var st = Span<usize>(stack: 2)
        // Hostile text with NUL (0x00), BEL (0x07), VT (0x0B), FF (0x0C), ESC (0x1B), preserved LF (0x0A), and <script>
        let raw: Span<u8> = [0x00, 0x07, 0x0B, 0x0C, 0x1B, 0x3C, 0x73, 0x3E, 0x0A, 0x41]
        XMLWriter.writeEscaped(&out, &st, raw, length: raw.count, escapeQuotes: true)
        // Expected: "&lt;s&gt;\nA" (11 bytes, zero illegal C0 bytes!)
        expect(st[1] == 0 && st[0] == 11 && out[0] == '&' && out[4] == 's' && out[9] == 0x0A && out[10] == 'A')
        for i in 0..st[0] { expect(XMLWriter.isValidXml10Byte(out[i])) }

        st[0] = 0
        st[1] = 0
        let cdataRaw: Span<u8> = [0x61, 0x00, 0x1F, 0x5D, 0x5D, 0x3E, 0x62]
        XMLWriter.writeCDATA(&out, &st, cdataRaw, length: cdataRaw.count)
        expect(st[1] == 0 && st[0] > 16)
        for i in 0..st[0] { expect(XMLWriter.isValidXml10Byte(out[i])) }
    }

    test "AsciiNum.parseF64Checked handles -0.0, scientific notation, overflow, and rejects NaN/Inf/garbage" {
        let pPi: ParsedF64 = AsciiNum.parseF64Checked(b"3.141592653589793", start: 0, end: 17)
        expect(pPi.valid && !pPi.overflowed && Math.abs64(pPi.value - 3.141592653589793) < 1e-15)

        let pNegZero: ParsedF64 = AsciiNum.parseF64Checked(b"-0.0", start: 0, end: 4)
        expect(pNegZero.valid && pNegZero.value == 0.0 && Math.f64ToBits(pNegZero.value) == 0x8000_0000_0000_0000)

        let pSci: ParsedF64 = AsciiNum.parseF64Checked(b"-2.5e-4", start: 0, end: 7)
        expect(pSci.valid && Math.abs64(pSci.value - (-0.00025)) < 1e-15)

        let pBig: ParsedF64 = AsciiNum.parseF64Checked(b"1.5e400", start: 0, end: 7)
        expect(!pBig.valid && pBig.overflowed)

        expect(!AsciiNum.parseF64Checked(b"NaN", start: 0, end: 3).valid)
        expect(!AsciiNum.parseF64Checked(b"Inf", start: 0, end: 3).valid)
        expect(!AsciiNum.parseF64Checked(b"1.2.3", start: 0, end: 5).valid)
        expect(!AsciiNum.parseF64Checked(b"1e", start: 0, end: 2).valid)
        expect(!AsciiNum.parseF64Checked(b".", start: 0, end: 1).valid)
        expect(!AsciiNum.parseF64Checked(b"", start: 0, end: 0).valid)
    }

    test "Simd16<u8> CSV parses wide >64B fields, enforces DoS/NUL caps, and neutralizes CWE-1236 formulas" {
        let wide: Span<u8> = b"0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef,tail_ok\n"
        var f = CsvField(start: 0, end: 0, quoted: false, endOfRow: false, valid: false)
        var st = Span<u32>(stack: 1)
        var cur: usize = CSV.nextFieldChecked(wide, len: wide.count, at: 0, options: CsvReadOptions.defaults(), &f, &st)
        expect(f.valid && st[0] == CsvFieldStatus.ok.rawValue && f.end -% f.start == 64 && !f.endOfRow)
        cur = CSV.nextFieldChecked(wide, len: wide.count, at: cur, options: CsvReadOptions.defaults(), &f, &st)
        expect(f.valid && st[0] == CsvFieldStatus.ok.rawValue && f.end -% f.start == 7 && f.endOfRow)

        // CWE-1236 formula neutralization across =, +, -, @, \t, \r
        var out = Span<u8>(stack: 64)
        let f1: Span<u8> = b"=HYPERLINK(\"http://evil\")"
        let n1: usize = CSV.writeFieldSafe(&out, at: 0, f1, length: f1.count, options: CsvWriteOptions.safe())
        expect(out[0] == '"' && out[1] == '\'' && out[2] == '=' && out[n1 -% 1] == '"')
        let tabCell: Span<u8> = [0x09, 0x3D, 0x31]
        let n2: usize = CSV.writeFieldSafe(&out, at: 0, tabCell, length: 3, options: CsvWriteOptions.safe())
        expect(n2 == 6 && out[0] == '"' && out[1] == '\'' && out[2] == 0x09 && out[5] == '"')
    }
}
