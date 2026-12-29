/// Zero-allocation scientific benchmark report renderers over `TextOutputStream`:
/// plain/ANSI summary lines with `± MoE`, RFC 8259 JSON telemetry export, A/B verdict lines,
/// fixed-point decimals, and ASCII latency distribution sparklines (`BSOTA-56`, `proven mod`).
///
/// ```al
/// var buf = Span<u8>(stack: 64)
/// var sink = TextSpanSink(buffer: buf)
/// expect(BenchReport.writeFixed2(to: &sink, 42.5) && sink.count == 5 && sink.written[0] == '4')
/// ```
proven mod al.std.bench.report

use al.std.bench.runner
use al.std.bench.stats_compare
use al.std.text.string
use al.std.text.substring
use al.std.text.text_stream

/// Deterministic `TextOutputStream` formatter for benchmark telemetry (0 heap allocs on `TextSpanSink`, zero-copy into `String`).
pub struct BenchReport: Sendable {
    /// Writes a signed or non-negative `f64` with `2` fixed decimal places (e.g. `12.34`) into `out`.
    pub static fun writeFixed2(to out: inout some TextOutputStream, _ value: f64) -> bool
    spec { effects no_alloc, no_recursion } {
        var v: f64 = value
        if v < 0.0 {
            if !TextStreamFmt.writeByte(to: &out, '-') { return false }
            v = 0.0 - v
        }
        let scaled = ((v * 100.0) + 0.5) as u64
        let whole: u64 = scaled / 100
        let frac: u64 = scaled % 100
        var dec = Span<u8>(stack: 3)
        dec[0] = '.'
        dec[1] = '0' +% ((frac / 10) as u8)
        dec[2] = '0' +% ((frac % 10) as u8)
        TextStreamFmt.writeU64(to: &out, whole) && out.write(text: dec)
    }

    private static fun jsonEscapeSeq(_ b: u8) -> Span<u8>
    spec { effects no_alloc, no_recursion } {
        switch b {
            case 34 { b"\\\"" }
            case 92 { b"\\\\" }
            case 10 { b"\\n" }
            case 13 { b"\\r" }
            case 9 { b"\\t" }
            default { b"" }
        }
    }

    /// Writes `text` into `out` with RFC 8259 JSON string escaping (`\"`, `\\`, `\n`, `\r`, `\t`, control bytes stripped).
    pub static fun writeJsonEscaped(to out: inout some TextOutputStream, _ text: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion } {
        for i in 0..text.count {
            let b: u8 = text[i]
            let esc: Span<u8> = BenchReport.jsonEscapeSeq(b)
            if esc.count > 0 {
                if !out.write(text: esc) { return false }
            } else if b >= 32 {
                if !TextStreamFmt.writeByte(to: &out, b) { return false }
            }
        }
        true
    }

    /// Writes a summary line with `median +- MoE95`, `95% CI`, `instr`, `IPC`, `allocs`, `bytes`, `RSS`, `CPU%`, and `nJ/op`.
    pub static fun writeSummaryLine(
        to out: inout some TextOutputStream,
        name: Span<u8>,
        _ res: BenchResult
    ) -> bool {
        let peakKB: u64 = res.peakFootprintBytes / 1024
        let zE = res.zeroEnergyRounds as u64
        let line: Span<u8> = "\(name): \(res.timeMedianNs, fixed: 2) +- \(res.timeMoE95Ns, fixed: 2) ns/op (95% CI [\(res.timeCi95LowNs, fixed: 2), \(res.timeCi95HighNs, fixed: 2)]) | instr=\(res.instrMedian, fixed: 2) | IPC=\(res.medianIpc, fixed: 2) | allocs=\(res.allocsPerOp, fixed: 2) (\(res.bytesPerOp, fixed: 2) B) | peakKB=\(peakKB) | cpu=\(res.cpuPctMedian, fixed: 2)% | energy=\(res.energyNjMedian, fixed: 2) nJ/op (zE=\(zE))"
        out.write(text: line)
    }

    /// Writes an RFC 8259 JSON benchmark record (with JSON-escaped `name`) into `out`.
    pub static fun writeJson(
        to out: inout some TextOutputStream,
        name: Span<u8>,
        _ res: BenchResult
    ) -> bool {
        let zE = res.zeroEnergyRounds as u64
        let tail: Span<u8> = "\",\"iters\":\(res.iterationsPerRound),\"time_ns_median\":\(res.timeMedianNs, fixed: 2),\"time_ns_moe95\":\(res.timeMoE95Ns, fixed: 2),\"time_ns_p99\":\(res.timeP99Ns, fixed: 2),\"instr_median\":\(res.instrMedian, fixed: 2),\"ipc\":\(res.medianIpc, fixed: 2),\"allocs_per_op\":\(res.allocsPerOp, fixed: 2),\"bytes_per_op\":\(res.bytesPerOp, fixed: 2),\"peak_footprint_bytes\":\(res.peakFootprintBytes),\"cpu_pct\":\(res.cpuPctMedian, fixed: 2),\"energy_nj_median\":\(res.energyNjMedian, fixed: 2),\"zero_energy_rounds\":\(zE)}"
        out.write(text: b"{\"name\":\"")
            && BenchReport.writeJsonEscaped(to: &out, name)
            && out.write(text: tail)
    }

    /// Writes a paired A/B comparison verdict line (`speedup`, `ratio`, `95% CI`, `verdict`) into `out`.
    pub static fun writeCompareLine(
        to out: inout some TextOutputStream,
        label: Span<u8>,
        _ cmp: PairedComparison
    ) -> bool {
        let verdict: Span<u8> = switch cmp.verdict {
            case .faster { "FASTER" }
            case .slower { "SLOWER" }
            default { "NO_CHANGE" }
        }
        let line: Span<u8> = "\(label): ratio=\(cmp.ratioMedian, fixed: 2) [\(cmp.ci95Low, fixed: 2), \(cmp.ci95High, fixed: 2)] (\(cmp.speedup, fixed: 2)x) -> \(verdict)"
        out.write(text: line)
    }

    /// Renders an 8-level ASCII sparkline bar (`_.-:=+*#`) for `counts[0..bins)` into `out` (`no_alloc`).
    pub static fun writeSparkline(to out: inout some TextOutputStream, _ counts: Span<u64>, bins: usize) -> bool
    spec { effects no_alloc, no_recursion } {
        let glyphs: Span<u8> = "_.-:=+*#"
        let n: usize = bins <= counts.count ? bins : counts.count
        var maxVal: u64 = 0
        for i in 0..n {
            if counts[i] > maxVal { maxVal = counts[i] }
        }
        for i in 0..n {
            let level: usize = maxVal > 0 ? (((counts[i] *% 7) / maxVal) as usize) : 0
            if !TextStreamFmt.writeByte(to: &out, glyphs[level < 8 ? level : 7]) { return false }
        }
        true
    }
}

suite "BenchReport TextOutputStream Formatting & Sparklines" {
    test "writes summary line, JSON record, paired comparison, and ASCII sparkline to both TextSpanSink and String" {
        let cfg: BenchConfig = .fast()
        let res: BenchResult = BenchRunner.runKernel(cfg, kernelId: 1)

        var lineBuf = Span<u8>(stack: 512)
        var lineSink = TextSpanSink(buffer: lineBuf)
        expect(BenchReport.writeSummaryLine(to: &lineSink, name: "lcg128", res) && lineSink.count > 80 && lineSink.count < 512)

        var jsonStr = String(capacity: 512)
        expect(BenchReport.writeJson(to: &jsonStr, name: "lcg128", res) && jsonStr.count > 80)
        expect(jsonStr.asSpan()[0] == '{' && jsonStr.asSpan()[jsonStr.count -% 1] == '}')

        let cmpFast = PairedComparison(
            rounds: 5, ratioMedian: 0.50,
            ci95Low: 0.45, ci95High: 0.55, ci99Low: 0.40, ci99High: 0.60,
            verdict: .faster
        )
        var cmpBuf = Span<u8>(stack: 128)
        var cmpSink = TextSpanSink(buffer: cmpBuf)
        expect(BenchReport.writeCompareLine(to: &cmpSink, label: "time", cmpFast))
        expect(Substring(cmpSink.written) == "time: ratio=0.50 [0.45, 0.55] (2.00x) -> FASTER")

        let bins: Span<u64> = [0, 1, 2, 4, 8, 4, 2, 0]
        var sparkBuf = Span<u8>(stack: 16)
        var sparkSink = TextSpanSink(buffer: sparkBuf)
        expect(BenchReport.writeSparkline(to: &sparkSink, bins, bins: 8))
        expect(sparkSink.count == 8 && sparkSink.written[0] == '_' && sparkSink.written[4] == '#')
    }
}
