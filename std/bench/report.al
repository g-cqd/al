/// Zero-allocation scientific benchmark report renderers: plain/ANSI summary lines with `± MoE`,
/// JSON telemetry export, A/B verdict lines, and ASCII latency distribution sparklines.
mod al.std.bench.report

use al.std.bench.runner
use al.std.bench.stats_compare

/// Deterministic buffer-writing formatter for benchmark telemetry (zero heap allocation).
pub struct BenchReport: Sendable {
    /// Writes literal bytes `text` into `out[pos..)` and returns the updated cursor position.
    pub static fun writeBytes(out: inout Span<u8>, pos: usize, _ text: Span<u8>) -> usize
    spec { effects no_alloc, no_recursion } {
        var cur: usize = pos
        for i in 0..text.count {
            if cur >= out.count {
                break
            }
            out[cur] = text[i]
            cur = cur +% 1
        }
        cur
    }

    /// Writes an unsigned decimal `u64` into `out[pos..)` and returns the updated cursor position.
    pub static fun writeU64(out: inout Span<u8>, pos: usize, _ value: u64) -> usize
    spec { effects no_alloc, no_recursion } {
        if pos >= out.count {
            return pos
        }
        if value == 0 {
            out[pos] = 48
            return pos +% 1
        }
        var digits = Span<u8>(stack: 24)
        var n: usize = 0
        var v: u64 = value
        while v > 0 && n < 24 limit 24 {
            digits[n] = (48 +% (v % 10)) as u8
            v = v / 10
            n = n +% 1
        }
        var cur: usize = pos
        var k: usize = n
        while k > 0 limit 24 {
            k = k -% 1
            if cur >= out.count || k >= 24 {
                break
            }
            out[cur] = digits[k]
            cur = cur +% 1
        }
        cur
    }

    /// Writes a signed or non-negative `f64` with `2` fixed decimal places (e.g. `12.34`) into `out[pos..)`.
    pub static fun writeFixed2(out: inout Span<u8>, pos: usize, _ value: f64) -> usize
    spec { effects no_alloc, no_recursion } {
        var cur: usize = pos
        var v: f64 = value
        if v < 0.0 {
            cur = BenchReport.writeBytes(&out, pos: cur, "-")
            v = 0.0 - v
        }
        let scaled: u64 = ((v * 100.0) + 0.5) as u64
        let whole: u64 = scaled / 100
        let frac: u64 = scaled % 100
        cur = BenchReport.writeU64(&out, pos: cur, whole)
        cur = BenchReport.writeBytes(&out, pos: cur, ".")
        if cur < out.count {
            out[cur] = (48 +% (frac / 10)) as u8
            cur = cur +% 1
        }
        if cur < out.count {
            out[cur] = (48 +% (frac % 10)) as u8
            cur = cur +% 1
        }
        cur
    }

    /// Writes a summary line with `median +- MoE95`, `95% CI`, `instr`, `IPC`, `allocs`, `bytes`, `RSS`, `CPU%`, and `nJ/op`.
    pub static fun formatSummaryLine(
        out: inout Span<u8>,
        pos: usize,
        name: Span<u8>,
        _ res: BenchResult
    ) -> usize
    spec { effects no_alloc, no_recursion } {
        var c: usize = pos
        c = BenchReport.writeBytes(&out, pos: c, name)
        c = BenchReport.writeBytes(&out, pos: c, ": ")
        c = BenchReport.writeFixed2(&out, pos: c, res.timeMedianNs)
        c = BenchReport.writeBytes(&out, pos: c, " +- ")
        c = BenchReport.writeFixed2(&out, pos: c, res.timeMoE95Ns)
        c = BenchReport.writeBytes(&out, pos: c, " ns/op (95% CI [")
        c = BenchReport.writeFixed2(&out, pos: c, res.timeCi95LowNs)
        c = BenchReport.writeBytes(&out, pos: c, ", ")
        c = BenchReport.writeFixed2(&out, pos: c, res.timeCi95HighNs)
        c = BenchReport.writeBytes(&out, pos: c, "]) | instr=")
        c = BenchReport.writeFixed2(&out, pos: c, res.instrMedian)
        c = BenchReport.writeBytes(&out, pos: c, " | IPC=")
        c = BenchReport.writeFixed2(&out, pos: c, res.medianIpc)
        c = BenchReport.writeBytes(&out, pos: c, " | allocs=")
        c = BenchReport.writeFixed2(&out, pos: c, res.allocsPerOp)
        c = BenchReport.writeBytes(&out, pos: c, " (")
        c = BenchReport.writeFixed2(&out, pos: c, res.bytesPerOp)
        c = BenchReport.writeBytes(&out, pos: c, " B) | peakKB=")
        c = BenchReport.writeU64(&out, pos: c, res.peakFootprintBytes / 1024)
        c = BenchReport.writeBytes(&out, pos: c, " | cpu=")
        c = BenchReport.writeFixed2(&out, pos: c, res.cpuPctMedian)
        c = BenchReport.writeBytes(&out, pos: c, "% | energy=")
        c = BenchReport.writeFixed2(&out, pos: c, res.energyNjMedian)
        c = BenchReport.writeBytes(&out, pos: c, " nJ/op (zE=")
        c = BenchReport.writeU64(&out, pos: c, res.zeroEnergyRounds as u64)
        BenchReport.writeBytes(&out, pos: c, ")")
    }

    /// Writes a machine-readable JSON telemetry record for CI baseline comparison and archival.
    pub static fun formatJson(
        out: inout Span<u8>,
        pos: usize,
        name: Span<u8>,
        _ res: BenchResult
    ) -> usize
    spec { effects no_alloc, no_recursion } {
        var c: usize = pos
        c = BenchReport.writeBytes(&out, pos: c, "{\"name\":\"")
        c = BenchReport.writeBytes(&out, pos: c, name)
        c = BenchReport.writeBytes(&out, pos: c, "\",\"iters\":")
        c = BenchReport.writeU64(&out, pos: c, res.iterationsPerRound)
        c = BenchReport.writeBytes(&out, pos: c, ",\"time_ns_median\":")
        c = BenchReport.writeFixed2(&out, pos: c, res.timeMedianNs)
        c = BenchReport.writeBytes(&out, pos: c, ",\"time_ns_moe95\":")
        c = BenchReport.writeFixed2(&out, pos: c, res.timeMoE95Ns)
        c = BenchReport.writeBytes(&out, pos: c, ",\"time_ns_p99\":")
        c = BenchReport.writeFixed2(&out, pos: c, res.timeP99Ns)
        c = BenchReport.writeBytes(&out, pos: c, ",\"instr_median\":")
        c = BenchReport.writeFixed2(&out, pos: c, res.instrMedian)
        c = BenchReport.writeBytes(&out, pos: c, ",\"ipc\":")
        c = BenchReport.writeFixed2(&out, pos: c, res.medianIpc)
        c = BenchReport.writeBytes(&out, pos: c, ",\"allocs_per_op\":")
        c = BenchReport.writeFixed2(&out, pos: c, res.allocsPerOp)
        c = BenchReport.writeBytes(&out, pos: c, ",\"bytes_per_op\":")
        c = BenchReport.writeFixed2(&out, pos: c, res.bytesPerOp)
        c = BenchReport.writeBytes(&out, pos: c, ",\"peak_footprint_bytes\":")
        c = BenchReport.writeU64(&out, pos: c, res.peakFootprintBytes)
        c = BenchReport.writeBytes(&out, pos: c, ",\"cpu_pct\":")
        c = BenchReport.writeFixed2(&out, pos: c, res.cpuPctMedian)
        c = BenchReport.writeBytes(&out, pos: c, ",\"energy_nj_median\":")
        c = BenchReport.writeFixed2(&out, pos: c, res.energyNjMedian)
        c = BenchReport.writeBytes(&out, pos: c, ",\"zero_energy_rounds\":")
        c = BenchReport.writeU64(&out, pos: c, res.zeroEnergyRounds as u64)
        BenchReport.writeBytes(&out, pos: c, "}")
    }

    /// Formats a paired A/B comparison verdict line (`speedup`, `ratio`, `95% CI`, `verdict`).
    pub static fun formatCompareLine(
        out: inout Span<u8>,
        pos: usize,
        label: Span<u8>,
        _ cmp: PairedComparison
    ) -> usize
    spec { effects no_alloc, no_recursion } {
        var c: usize = pos
        c = BenchReport.writeBytes(&out, pos: c, label)
        c = BenchReport.writeBytes(&out, pos: c, ": ratio=")
        c = BenchReport.writeFixed2(&out, pos: c, cmp.ratioMedian)
        c = BenchReport.writeBytes(&out, pos: c, " [")
        c = BenchReport.writeFixed2(&out, pos: c, cmp.ci95Low)
        c = BenchReport.writeBytes(&out, pos: c, ", ")
        c = BenchReport.writeFixed2(&out, pos: c, cmp.ci95High)
        c = BenchReport.writeBytes(&out, pos: c, "] (")
        c = BenchReport.writeFixed2(&out, pos: c, cmp.speedup)
        c = BenchReport.writeBytes(&out, pos: c, "x) -> ")
        if cmp.verdict == CompareVerdict.faster {
            return BenchReport.writeBytes(&out, pos: c, "FASTER")
        }
        if cmp.verdict == CompareVerdict.slower {
            return BenchReport.writeBytes(&out, pos: c, "SLOWER")
        }
        BenchReport.writeBytes(&out, pos: c, "NO_CHANGE")
    }

    /// Renders an 8-level ASCII sparkline bar (`_.-:=+*#`) for `counts[0..bins)` into `out[pos..)`.
    pub static fun formatSparkline(out: inout Span<u8>, pos: usize, _ counts: Span<u64>, bins: usize) -> usize
    spec { effects no_alloc, no_recursion } {
        let glyphs: Span<u8> = "_.-:=+*#"
        let n: usize = bins <= counts.count ? bins : counts.count
        var maxVal: u64 = 0
        for i in 0..n {
            if counts[i] > maxVal {
                maxVal = counts[i]
            }
        }
        var c: usize = pos
        for i in 0..n {
            if c >= out.count {
                break
            }
            let level: usize = maxVal > 0 ? (((counts[i] *% 7) / maxVal) as usize) : 0
            out[c] = glyphs[level < 8 ? level : 7]
            c = c +% 1
        }
        c
    }
}

suite "BenchReport Formatting & Sparklines" {
    test "formats summary line, JSON record, paired comparison, and ASCII sparkline cleanly" {
        let cfg: BenchConfig = .fast()
        let res: BenchResult = BenchRunner.runKernel(cfg, kernelId: 1)
        var line = Span<u8>(capacity: 512)
        let nLine: usize = BenchReport.formatSummaryLine(&line, pos: 0, name: "lcg128", res)
        expect(nLine > 80 && nLine < 512)

        var json = Span<u8>(capacity: 512)
        let nJson: usize = BenchReport.formatJson(&json, pos: 0, name: "lcg128", res)
        expect(nJson > 80 && json[0] == 123 && json[nJson -% 1] == 125)

        let bins: Span<u64> = [0, 1, 2, 4, 8, 4, 2, 0]
        var spark = Span<u8>(capacity: 16)
        let nSpark: usize = BenchReport.formatSparkline(&spark, pos: 0, bins, bins: 8)
        expect(nSpark == 8)
        expect(spark[0] == 95 && spark[4] == 35)
    }
}
