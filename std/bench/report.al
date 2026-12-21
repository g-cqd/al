/// Zero-allocation scientific benchmark report renderers: plain/ANSI summary lines with `± MoE`,
/// JSON telemetry export, A/B verdict lines, and ASCII latency distribution sparklines.
mod al.std.bench.report

use al.std.bench.runner
use al.std.bench.stats_compare
use al.std.text.string_builder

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
            out[pos] = '0'
            return pos +% 1
        }
        var digits = Span<u8>(stack: 24)
        var n: usize = 0
        var v: u64 = value
        while v > 0 && n < 24 limit 24 {
            digits[n] = '0' +% ((v % 10) as u8)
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
            out[cur] = '0' +% ((frac / 10) as u8)
            cur = cur +% 1
        }
        if cur < out.count {
            out[cur] = '0' +% ((frac % 10) as u8)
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
    ) -> usize {
        var sb = StringBuilder(capacity: 384)
        sb.append(name)
        sb.append(": ")
        sb.appendFixed2(res.timeMedianNs)
        sb.append(" +- ")
        sb.appendFixed2(res.timeMoE95Ns)
        sb.append(" ns/op (95% CI [")
        sb.appendFixed2(res.timeCi95LowNs)
        sb.append(", ")
        sb.appendFixed2(res.timeCi95HighNs)
        sb.append("]) | instr=")
        sb.appendFixed2(res.instrMedian)
        sb.append(" | IPC=")
        sb.appendFixed2(res.medianIpc)
        sb.append(" | allocs=")
        sb.appendFixed2(res.allocsPerOp)
        sb.append(" (")
        sb.appendFixed2(res.bytesPerOp)
        sb.append(" B) | peakKB=")
        sb.appendU64(res.peakFootprintBytes / 1024)
        sb.append(" | cpu=")
        sb.appendFixed2(res.cpuPctMedian)
        sb.append("% | energy=")
        sb.appendFixed2(res.energyNjMedian)
        sb.append(" nJ/op (zE=")
        sb.appendU64(res.zeroEnergyRounds as u64)
        sb.append(")")
        sb.copyInto(&out, at: pos)
    }

    /// Writes a JSON benchmark record into `out[pos..)` using zero-cursor-math `StringBuilder`.
    pub static fun formatJson(
        out: inout Span<u8>,
        pos: usize,
        name: Span<u8>,
        _ res: BenchResult
    ) -> usize {
        var sb = StringBuilder(capacity: 512)
        sb.append(#"{"name":""#)
        sb.append(name)
        sb.append(#"","iters":"#)
        sb.appendU64(res.iterationsPerRound)
        sb.append(#","time_ns_median":"#)
        sb.appendFixed2(res.timeMedianNs)
        sb.append(#","time_ns_moe95":"#)
        sb.appendFixed2(res.timeMoE95Ns)
        sb.append(#","time_ns_p99":"#)
        sb.appendFixed2(res.timeP99Ns)
        sb.append(#","instr_median":"#)
        sb.appendFixed2(res.instrMedian)
        sb.append(#","ipc":"#)
        sb.appendFixed2(res.medianIpc)
        sb.append(#","allocs_per_op":"#)
        sb.appendFixed2(res.allocsPerOp)
        sb.append(#","bytes_per_op":"#)
        sb.appendFixed2(res.bytesPerOp)
        sb.append(#","peak_footprint_bytes":"#)
        sb.appendU64(res.peakFootprintBytes)
        sb.append(#","cpu_pct":"#)
        sb.appendFixed2(res.cpuPctMedian)
        sb.append(#","energy_nj_median":"#)
        sb.appendFixed2(res.energyNjMedian)
        sb.append(#","zero_energy_rounds":"#)
        sb.appendU64(res.zeroEnergyRounds as u64)
        sb.append("}")
        sb.copyInto(&out, at: pos)
    }

    /// Formats a paired A/B comparison verdict line (`speedup`, `ratio`, `95% CI`, `verdict`).
    pub static fun formatCompareLine(
        out: inout Span<u8>,
        pos: usize,
        label: Span<u8>,
        _ cmp: PairedComparison
    ) -> usize {
        var sb = StringBuilder(capacity: 192)
        sb.append(label)
        sb.append(": ratio=")
        sb.appendFixed2(cmp.ratioMedian)
        sb.append(" [")
        sb.appendFixed2(cmp.ci95Low)
        sb.append(", ")
        sb.appendFixed2(cmp.ci95High)
        sb.append("] (")
        sb.appendFixed2(cmp.speedup)
        sb.append("x) -> ")
        if cmp.verdict == CompareVerdict.faster {
            sb.append("FASTER")
        } else if cmp.verdict == CompareVerdict.slower {
            sb.append("SLOWER")
        } else {
            sb.append("NO_CHANGE")
        }
        sb.copyInto(&out, at: pos)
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
        expect(nJson > 80 && json[0] == '{' && json[nJson -% 1] == '}')

        let bins: Span<u64> = [0, 1, 2, 4, 8, 4, 2, 0]
        var spark = Span<u8>(capacity: 16)
        let nSpark: usize = BenchReport.formatSparkline(&spark, pos: 0, bins, bins: 8)
        expect(nSpark == 8)
        expect(spark[0] == '_' && spark[4] == '#')
    }
}
