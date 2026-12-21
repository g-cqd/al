/// Markdown table & `oha`-style ASCII HDR latency distribution bar-chart renderers for `std/bench`.
mod al.std.bench.charts

use al.std.bench.hdr_histogram
use al.std.bench.report
use al.std.bench.runner
use al.std.text.string_builder

/// Markdown tables and ASCII horizontal bar charts for benchmark reports.
pub struct BenchCharts: Sendable {
    /// Writes a GitHub-Flavored Markdown table header for scientific benchmark summaries into `out[pos..)`.
    pub static fun writeMarkdownHeader(out: inout Span<u8>, pos: usize) -> usize
    spec { effects no_alloc, no_recursion } {
        let hdr: Span<u8> = """
            | Benchmark | Median ± MoE95 (ns/op) | 95% CI | p99 | Instr/op | IPC | Allocs/op | Energy (nJ/op) | zE |
            |---|---:|---:|---:|---:|---:|---:|---:|---:|
            """
        let c: usize = BenchReport.writeBytes(&out, pos: pos, hdr)
        BenchReport.writeBytes(&out, pos: c, "\n")
    }

    /// Writes one Markdown table row for `res` into `out[pos..)`.
    pub static fun writeMarkdownRow(
        out: inout Span<u8>,
        pos: usize,
        name: Span<u8>,
        _ res: BenchResult
    ) -> usize {
        var sb = StringBuilder(capacity: 256)
        sb.append("| `")
        sb.append(name)
        sb.append("` | ")
        sb.appendFixed2(res.timeMedianNs)
        sb.append(" ± ")
        sb.appendFixed2(res.timeMoE95Ns)
        sb.append(" | [")
        sb.appendFixed2(res.timeCi95LowNs)
        sb.append(", ")
        sb.appendFixed2(res.timeCi95HighNs)
        sb.append("] | ")
        sb.appendFixed2(res.timeP99Ns)
        sb.append(" | ")
        sb.appendFixed2(res.instrMedian)
        sb.append(" | ")
        sb.appendFixed2(res.medianIpc)
        sb.append(" | ")
        sb.appendFixed2(res.allocsPerOp)
        sb.append(" | ")
        sb.appendFixed2(res.energyNjMedian)
        sb.append(" | ")
        sb.appendU64(res.zeroEnergyRounds as u64)
        sb.appendLine(" |")
        sb.copyInto(&out, at: pos)
    }

    /// Renders an `oha`-style ASCII horizontal bar chart of non-empty HDR histogram buckets into `out[pos..)`.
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
            if buckets[i] > peak {
                peak = buckets[i]
            }
        }
        if peak == 0 {
            return BenchReport.writeBytes(&out, pos: pos, "(empty histogram)\n")
        }
        let width: usize = barWidth > 0 && barWidth <= 64 ? barWidth : 32
        var sb = StringBuilder(capacity: 1024)
        var rows: usize = 0
        for i in 0..512 {
            let cnt: u64 = buckets[i]
            if cnt == 0 {
                continue
            }
            if rows >= maxRows {
                break
            }
            sb.append("  <= ")
            sb.appendU64(HdrHistogram.bucketUpperBound(i))
            sb.append(" [")
            sb.appendU64(cnt)
            sb.append("] |")
            let filled: usize = ((cnt *% (width as u64)) / peak) as usize
            let stars: usize = filled == 0 ? 1 : (filled <= width ? filled : width)
            sb.appendRepeated('#', count: stars)
            sb.appendByte('\n')
            rows = rows +% 1
        }
        sb.copyInto(&out, at: pos)
    }
}

suite "BenchCharts Markdown Tables & HDR Bar Charts" {
    test "renders valid Markdown table rows and non-empty HDR horizontal bar charts" {
        let cfg: BenchConfig = .fast()
        let res: BenchResult = BenchRunner.runKernel(cfg, kernelId: 1)
        var md = Span<u8>(capacity: 1024)
        var pos: usize = BenchCharts.writeMarkdownHeader(&md, pos: 0)
        pos = BenchCharts.writeMarkdownRow(&md, pos: pos, name: "lcg_128", res)
        expect(pos > 160 && md[0] == '|')

        var buckets = Span<u64>(capacity: 512)
        var meta = Span<u64>(capacity: 4)
        HdrHistogram.reset(&buckets, &meta)
        for v in 1..200 {
            HdrHistogram.record(&buckets, &meta, value: (v *% 5) as u64)
        }
        var chart = Span<u8>(capacity: 2048)
        let nChart: usize = BenchCharts.writeHdrBarChart(&chart, pos: 0, buckets, barWidth: 24, maxRows: 12)
        expect(nChart > 60)
    }
}
