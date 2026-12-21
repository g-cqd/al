/// Markdown table & `oha`-style ASCII HDR latency distribution bar-chart renderers for `std/bench`.
mod al.std.bench.charts

use al.std.bench.hdr_histogram
use al.std.bench.report
use al.std.bench.runner

/// Zero-allocation Markdown tables and ASCII horizontal bar charts for benchmark reports.
pub struct BenchCharts: Sendable {
    /// Writes a GitHub-Flavored Markdown table header for scientific benchmark summaries into `out[pos..)`.
    pub static fun writeMarkdownHeader(out: inout Span<u8>, pos: usize) -> usize
    spec { effects no_alloc, no_recursion } {
        var c: usize = pos
        c = BenchReport.writeBytes(
            &out, pos: c,
            "| Benchmark | Median ± MoE95 (ns/op) | 95% CI | p99 | Instr/op | IPC | Allocs/op | Energy (nJ/op) | zE |\n"
        )
        BenchReport.writeBytes(
            &out, pos: c,
            "|---|---:|---:|---:|---:|---:|---:|---:|---:|\n"
        )
    }

    /// Writes one Markdown table row for `res` into `out[pos..)`.
    pub static fun writeMarkdownRow(
        out: inout Span<u8>,
        pos: usize,
        name: Span<u8>,
        _ res: BenchResult
    ) -> usize
    spec { effects no_alloc, no_recursion } {
        var c: usize = pos
        c = BenchReport.writeBytes(&out, pos: c, "| `")
        c = BenchReport.writeBytes(&out, pos: c, name)
        c = BenchReport.writeBytes(&out, pos: c, "` | ")
        c = BenchReport.writeFixed2(&out, pos: c, res.timeMedianNs)
        c = BenchReport.writeBytes(&out, pos: c, " ± ")
        c = BenchReport.writeFixed2(&out, pos: c, res.timeMoE95Ns)
        c = BenchReport.writeBytes(&out, pos: c, " | [")
        c = BenchReport.writeFixed2(&out, pos: c, res.timeCi95LowNs)
        c = BenchReport.writeBytes(&out, pos: c, ", ")
        c = BenchReport.writeFixed2(&out, pos: c, res.timeCi95HighNs)
        c = BenchReport.writeBytes(&out, pos: c, "] | ")
        c = BenchReport.writeFixed2(&out, pos: c, res.timeP99Ns)
        c = BenchReport.writeBytes(&out, pos: c, " | ")
        c = BenchReport.writeFixed2(&out, pos: c, res.instrMedian)
        c = BenchReport.writeBytes(&out, pos: c, " | ")
        c = BenchReport.writeFixed2(&out, pos: c, res.medianIpc)
        c = BenchReport.writeBytes(&out, pos: c, " | ")
        c = BenchReport.writeFixed2(&out, pos: c, res.allocsPerOp)
        c = BenchReport.writeBytes(&out, pos: c, " | ")
        c = BenchReport.writeFixed2(&out, pos: c, res.energyNjMedian)
        c = BenchReport.writeBytes(&out, pos: c, " | ")
        c = BenchReport.writeU64(&out, pos: c, res.zeroEnergyRounds as u64)
        BenchReport.writeBytes(&out, pos: c, " |\n")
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
    spec {
        effects no_alloc, no_recursion
        requires buckets.count >= 512
    } {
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
        var c: usize = pos
        var rows: usize = 0
        for i in 0..512 {
            let cnt: u64 = buckets[i]
            if cnt == 0 {
                continue
            }
            if rows >= maxRows {
                break
            }
            let ub: u64 = HdrHistogram.bucketUpperBound(i)
            c = BenchReport.writeBytes(&out, pos: c, "  <= ")
            c = BenchReport.writeU64(&out, pos: c, ub)
            c = BenchReport.writeBytes(&out, pos: c, " [")
            c = BenchReport.writeU64(&out, pos: c, cnt)
            c = BenchReport.writeBytes(&out, pos: c, "] |")
            let filled: usize = ((cnt *% (width as u64)) / peak) as usize
            let stars: usize = filled == 0 ? 1 : (filled <= width ? filled : width)
            for _ in 0..stars {
                c = BenchReport.writeBytes(&out, pos: c, "#")
            }
            c = BenchReport.writeBytes(&out, pos: c, "\n")
            rows = rows +% 1
        }
        c
    }
}

suite "BenchCharts Markdown Tables & HDR Bar Charts" {
    test "renders valid Markdown table rows and non-empty HDR horizontal bar charts" {
        let cfg: BenchConfig = .fast()
        let res: BenchResult = BenchRunner.runKernel(cfg, kernelId: 1)
        var md = Span<u8>(capacity: 1024)
        var pos: usize = BenchCharts.writeMarkdownHeader(&md, pos: 0)
        pos = BenchCharts.writeMarkdownRow(&md, pos: pos, name: "lcg_128", res)
        expect(pos > 160 && md[0] == 124)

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
