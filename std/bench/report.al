/// Zero-allocation scientific benchmark report renderers: plain/ANSI summary lines with `± MoE`,
/// JSON telemetry export, A/B verdict lines, and ASCII latency distribution sparklines.
///
/// ```al
/// var buf = Span<u8>(stack: 64)
/// let n: usize = BenchReport.writeU64(&buf, pos: 0, 42)
/// n == 2 && buf[0] == '4' && buf[1] == '2'
/// ```
proven mod al.std.bench.report

use al.std.bench.runner
use al.std.bench.stats_compare
use al.std.text.substring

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
            cur +%= 1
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
            n +%= 1
        }
        var cur: usize = pos
        var k: usize = n
        while k > 0 limit 24 {
            k -%= 1
            if cur >= out.count || k >= 24 {
                break
            }
            out[cur] = digits[k]
            cur +%= 1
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
        let scaled = ((v * 100.0) + 0.5) as u64
        let whole: u64 = scaled / 100
        let frac: u64 = scaled % 100
        cur = BenchReport.writeU64(&out, pos: cur, whole)
        cur = BenchReport.writeBytes(&out, pos: cur, ".")
        if cur < out.count {
            out[cur] = '0' +% ((frac / 10) as u8)
            cur +%= 1
        }
        if cur < out.count {
            out[cur] = '0' +% ((frac % 10) as u8)
            cur +%= 1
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
        let peakKB: u64 = res.peakFootprintBytes / 1024
        let zE = res.zeroEnergyRounds as u64
        let line: Span<u8> = "\(name): \(res.timeMedianNs, fixed: 2) +- \(res.timeMoE95Ns, fixed: 2) ns/op (95% CI [\(res.timeCi95LowNs, fixed: 2), \(res.timeCi95HighNs, fixed: 2)]) | instr=\(res.instrMedian, fixed: 2) | IPC=\(res.medianIpc, fixed: 2) | allocs=\(res.allocsPerOp, fixed: 2) (\(res.bytesPerOp, fixed: 2) B) | peakKB=\(peakKB) | cpu=\(res.cpuPctMedian, fixed: 2)% | energy=\(res.energyNjMedian, fixed: 2) nJ/op (zE=\(zE))"
        Substring.fromSpan(line).copyInto(&out, at: pos)
    }

    /// Writes a JSON benchmark record into `out[pos..)`.
    pub static fun formatJson(
        out: inout Span<u8>,
        pos: usize,
        name: Span<u8>,
        _ res: BenchResult
    ) -> usize {
        let zE = res.zeroEnergyRounds as u64
        let json: Span<u8> = "{\"name\":\"\(name)\",\"iters\":\(res.iterationsPerRound),\"time_ns_median\":\(res.timeMedianNs, fixed: 2),\"time_ns_moe95\":\(res.timeMoE95Ns, fixed: 2),\"time_ns_p99\":\(res.timeP99Ns, fixed: 2),\"instr_median\":\(res.instrMedian, fixed: 2),\"ipc\":\(res.medianIpc, fixed: 2),\"allocs_per_op\":\(res.allocsPerOp, fixed: 2),\"bytes_per_op\":\(res.bytesPerOp, fixed: 2),\"peak_footprint_bytes\":\(res.peakFootprintBytes),\"cpu_pct\":\(res.cpuPctMedian, fixed: 2),\"energy_nj_median\":\(res.energyNjMedian, fixed: 2),\"zero_energy_rounds\":\(zE)}"
        Substring.fromSpan(json).copyInto(&out, at: pos)
    }

    /// Formats a paired A/B comparison verdict line (`speedup`, `ratio`, `95% CI`, `verdict`).
    pub static fun formatCompareLine(
        out: inout Span<u8>,
        pos: usize,
        label: Span<u8>,
        _ cmp: PairedComparison
    ) -> usize {
        let verdict: Span<u8> = switch cmp.verdict {
            case .faster { "FASTER" }
            case .slower { "SLOWER" }
            default { "NO_CHANGE" }
        }
        let line: Span<u8> = "\(label): ratio=\(cmp.ratioMedian, fixed: 2) [\(cmp.ci95Low, fixed: 2), \(cmp.ci95High, fixed: 2)] (\(cmp.speedup, fixed: 2)x) -> \(verdict)"
        Substring.fromSpan(line).copyInto(&out, at: pos)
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
            c +%= 1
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

        let cmpFast = PairedComparison(
            rounds: 5, ratioMedian: 0.50,
            ci95Low: 0.45, ci95High: 0.55, ci99Low: 0.40, ci99High: 0.60,
            verdict: .faster
        )
        var cmpBuf = Span<u8>(stack: 128)
        let nCmp: usize = BenchReport.formatCompareLine(&cmpBuf, pos: 0, label: "time", cmpFast)
        expect(Substring.fromRange(cmpBuf, from: 0, to: nCmp) == "time: ratio=0.50 [0.45, 0.55] (2.00x) -> FASTER")

        let bins: Span<u64> = [0, 1, 2, 4, 8, 4, 2, 0]
        var spark = Span<u8>(stack: 16)
        let nSpark: usize = BenchReport.formatSparkline(&spark, pos: 0, bins, bins: 8)
        expect(nSpark == 8)
        expect(spark[0] == '_' && spark[4] == '#')
    }
}
