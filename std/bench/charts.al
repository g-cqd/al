/// Hardened Markdown table & ASCII horizontal bar-chart renderers for `std/bench` (`proven mod`, zero leaks).
///
/// Sanitizes all untrusted labels through `TerminalSanitizer.writeSafe` (blocking ANSI/CSI/`OSC 52`/C1/BiDi
/// injection) and guards bar ratios against `NaN`/`+-Inf`/`< 0`.
///
/// ```al
/// var md = Span<u8>(stack: 256)
/// let pos: usize = BenchCharts.writeMarkdownHeader(&md, pos: 0)
/// pos > 40 && md[0] == '|'
/// ```
proven mod al.std.bench.charts

use al.std.bench.hdr_histogram
use al.std.bench.runner
use al.std.core.bytes
use al.std.math.stats
use al.std.text.string
use al.std.text.substring
use al.std.text.terminal_sanitize

/// Markdown tables and ANSI-injection-proof ASCII horizontal bar charts for benchmark reports.
pub struct BenchCharts: Sendable {
    private static fun putBytes(out: inout Span<u8>, pos: usize, _ text: Span<u8>) -> usize
    spec { effects no_alloc, no_recursion } {
        var cur: usize = pos
        for i in 0..text.count {
            if cur >= out.count { break }
            out[cur] = text[i]
            cur +%= 1
        }
        cur
    }

    /// Writes a GitHub-Flavored Markdown table header for scientific benchmark summaries into `out[pos..)`.
    pub static fun writeMarkdownHeader(out: inout Span<u8>, pos: usize) -> usize
    spec { effects no_alloc, no_recursion } {
        let hdr: Span<u8> = """
            | Benchmark | Median ± MoE95 (ns/op) | 95% CI | p99 | Instr/op | IPC | Allocs/op | Energy (nJ/op) | zE |
            |---|---:|---:|---:|---:|---:|---:|---:|---:|
            """
        let c: usize = BenchCharts.putBytes(&out, pos: pos, hdr)
        BenchCharts.putBytes(&out, pos: c, "\n")
    }

    /// Writes one sanitized Markdown table row for `res` into `out[pos..)` (strips ANSI/C0/C1/BiDi/backticks/pipes).
    pub static fun writeMarkdownRow(
        out: inout Span<u8>,
        pos: usize,
        name: Span<u8>,
        _ res: BenchResult
    ) -> usize {
        var cleanBuf = Span<u8>(stack: 256)
        let nClean: usize = TerminalSanitizer.writeSafe(&cleanBuf, at: 0, name)
        for i in 0..nClean {
            if cleanBuf[i] == '|' || cleanBuf[i] == '`' { cleanBuf[i] = '_' }
        }
        let cleanName: Span<u8> = cleanBuf[0..nClean]
        let zE = res.zeroEnergyRounds as u64
        let row: Span<u8> = "| `\(cleanName)` | \(res.timeMedianNs, fixed: 2) ± \(res.timeMoE95Ns, fixed: 2) | [\(res.timeCi95LowNs, fixed: 2), \(res.timeCi95HighNs, fixed: 2)] | \(res.timeP99Ns, fixed: 2) | \(res.instrMedian, fixed: 2) | \(res.medianIpc, fixed: 2) | \(res.allocsPerOp, fixed: 2) | \(res.energyNjMedian, fixed: 2) | \(zE) |\n"
        Substring(row).copyInto(&out, at: pos)
    }

    /// Writes one sanitized, NaN/Inf/negative-safe horizontal ASCII bar (`label | ###\n`) into `out[pos..)`.
    pub static fun writeSafeBar(
        out: inout Span<u8>,
        pos: usize,
        label: Span<u8>,
        value: f64,
        maxValue: f64,
        barWidth: usize
    ) -> usize
    spec { effects no_alloc, no_recursion } {
        let width: usize = barWidth > 0 && barWidth <= 64 ? barWidth : 32
        var wp: usize = TerminalSanitizer.writeSafe(&out, at: pos, label)
        wp = BenchCharts.putBytes(&out, pos: wp, b" |")
        var stars: usize = 0
        if Stats.isFinite(value) && Stats.isFinite(maxValue) && value > 0.0 && maxValue > 0.0 {
            let ratio: f64 = value / maxValue
            let clamped: f64 = ratio > 1.0 ? 1.0 : ratio
            stars = (clamped * (width as f64)) as usize
            if stars == 0 { stars = 1 }
        }
        for _ in 0..stars {
            if wp < out.count { out[wp] = '#'
                wp +%= 1 }
        }
        if wp < out.count { out[wp] = '\n'
            wp +%= 1 }
        wp
    }

    /// Renders an `oha`-style ASCII horizontal bar chart of non-empty HDR histogram buckets into `out[pos..)` (`0` leaks).
    /// Each bar is scaled up to `barWidth` (`#` characters) relative to the peak bucket count.
    pub static fun writeHdrBarChart(
        out: inout Span<u8>,
        pos: usize,
        _ buckets: Span<u64>,
        barWidth: usize,
        maxRows: usize
    ) -> usize
    spec { requires buckets.count >= 512 } {
        var peak: u64 = 0
        for i in 0..512 {
            if buckets[i] > peak { peak = buckets[i] }
        }
        if peak == 0 {
            return BenchCharts.putBytes(&out, pos: pos, "(empty histogram)\n")
        }
        let width: usize = barWidth > 0 && barWidth <= 64 ? barWidth : 32
        var sb = String(capacity: 1024)
        defer { sb.release() }
        var rows: usize = 0
        for i in 0..512 {
            let cnt: u64 = buckets[i]
            if cnt == 0 { continue }
            if rows >= maxRows { break }
            let bound: u64 = HdrHistogram.bucketUpperBound(i)
            sb += "  <= \(bound) [\(cnt)] |"
            let filled = ((cnt *% (width as u64)) / peak) as usize
            let stars: usize = filled == 0 ? 1 : (filled <= width ? filled : width)
            sb.appendRepeated('#', count: stars)
            sb.append('\n')
            rows +%= 1
        }
        sb.copyInto(&out, at: pos)
    }
}

suite "BenchCharts Markdown Tables & HDR Bar Charts" {
    test "renders sanitized Markdown table rows, NaN-safe bars, and leak-free HDR charts" {
        let cfg: BenchConfig = .fast()
        let res: BenchResult = BenchRunner.runKernel(cfg, kernelId: 1)
        var md = Span<u8>(heap: 1024)
        defer { md.deallocate() }
        var pos: usize = BenchCharts.writeMarkdownHeader(&md, pos: 0)
        pos = BenchCharts.writeMarkdownRow(&md, pos: pos, name: "lcg_128", res)
        expect(pos > 160 && md[0] == '|' && TerminalSanitizer.isClean(md[0..pos], allowNewlineTab: true))

        var bar = Span<u8>(stack: 128)
        let badLbl: Span<u8> = [0x6F, 0x6B, 0x1B, 0x5B, 0x32, 0x4A]
        let bn1: usize = BenchCharts.writeSafeBar(&bar, pos: 0, label: badLbl, value: 0.0 / 0.0, maxValue: 10.0, barWidth: 16)
        expect(bn1 == 5 && bar[0] == 'o' && bar[1] == 'k' && bar[2] == ' ' && bar[3] == '|' && bar[4] == '\n')
        let bn2: usize = BenchCharts.writeSafeBar(&bar, pos: 0, label: b"x", value: -5.0, maxValue: 10.0, barWidth: 16)
        expect(bn2 == 4 && bar[0] == 'x' && bar[2] == '|' && bar[3] == '\n')
        let bn3: usize = BenchCharts.writeSafeBar(&bar, pos: 0, label: b"x", value: 5.0, maxValue: 10.0, barWidth: 10)
        expect(bn3 == 9 && bar[3] == '#' && bar[7] == '#' && bar[8] == '\n')

        var buckets = Span<u64>(heap: 512)
        defer { buckets.deallocate() }
        var meta = Span<u64>(stack: 4)
        HdrHistogram.reset(&buckets, &meta)
        for v in 1..200 {
            HdrHistogram.record(&buckets, &meta, value: (v *% 5) as u64)
        }
        var chart = Span<u8>(heap: 2048)
        defer { chart.deallocate() }
        let nChart: usize = BenchCharts.writeHdrBarChart(&chart, pos: 0, buckets, barWidth: 24, maxRows: 12)
        expect(nChart > 60)
    }
}
