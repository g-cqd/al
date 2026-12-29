/// Wave 78 (`t1037` — `BSOTA-56 W78-C`) Verification Suite: `std/bench/` `TextOutputStream` Modernization.
///
/// Proves that `BenchReport`, `AlBenchCliFormat`, `ProcessWatch`, and `BenchBaseline` stream cleanly
/// to BOTH zero-allocation stack `TextSpanSink` AND heap/SSO `String` with identical byte-for-byte
/// output, strict RFC 8259 JSON escaping, and `0` leaks under `--sanitize=all --check-leaks`!
proven mod compiler.tests.t_bsota56_bench_text_stream

use al.std.bench.baseline
use al.std.bench.cli_format
use al.std.bench.cmd_runner
use al.std.bench.http_load
use al.std.bench.process_watch
use al.std.bench.report
use al.std.bench.runner
use al.std.bench.stats_compare
use al.std.core.bytes
use al.std.text.string
use al.std.text.substring
use al.std.text.text_stream

suite "Wave 78 t1037 (BSOTA-56 W78-C): std/bench TextOutputStream Formatters" {
    test "BenchReport & BenchBaseline produce identical output on TextSpanSink (0-alloc) and String" {
        var fBuf = Span<u8>(stack: 32)
        var fSink = TextSpanSink(buffer: fBuf)
        var fStr = String()
        expect(BenchReport.writeFixed2(to: &fSink, -12.345) && BenchReport.writeFixed2(to: &fStr, -12.345))
        expect(fSink.count == 6 && Bytes.equals(fSink.written, at: 0, len: 6, b"-12.35") && fStr.equalsString("-12.35", count: 6) && fStr.capacity == 16)

        let bins: Span<u64> = [0, 2, 4, 8, 4, 2, 1, 0]
        var spBuf = Span<u8>(stack: 16)
        var spSink = TextSpanSink(buffer: spBuf)
        var spStr = String()
        expect(BenchReport.writeSparkline(to: &spSink, bins, bins: 8) && BenchReport.writeSparkline(to: &spStr, bins, bins: 8))
        expect(spSink.count == 8 && Bytes.equals(spSink.written, at: 0, len: 8, spStr.asSpan()) && spSink.written[3] == '#')

        let cmp = PairedComparison(
            rounds: 7, ratioMedian: 0.50,
            ci95Low: 0.45, ci95High: 0.55, ci99Low: 0.40, ci99High: 0.60,
            verdict: .faster
        )
        var cBuf = Span<u8>(stack: 128)
        var cSink = TextSpanSink(buffer: cBuf)
        var cStr = String(capacity: 128)
        expect(BenchReport.writeCompareLine(to: &cSink, label: "time", cmp) && BenchReport.writeCompareLine(to: &cStr, label: "time", cmp))
        expect(cSink.count == cStr.count && Bytes.equals(cSink.written, at: 0, len: cSink.count, cStr.asSpan()))

        let cfg: BenchConfig = .fast()
        let res: BenchResult = BenchRunner.runKernel(cfg, kernelId: 1)
        var sBuf = Span<u8>(stack: 512)
        var sSink = TextSpanSink(buffer: sBuf)
        var sStr = String(capacity: 512)
        expect(BenchReport.writeSummaryLine(to: &sSink, name: "lcg", res) && BenchReport.writeSummaryLine(to: &sStr, name: "lcg", res))
        expect(sSink.count == sStr.count && Bytes.equals(sSink.written, at: 0, len: sSink.count, sStr.asSpan()))

        var jBuf = Span<u8>(stack: 512)
        var jSink = TextSpanSink(buffer: jBuf)
        var jStr = String(capacity: 512)
        expect(BenchReport.writeJson(to: &jSink, name: "bad\"q\\x", res) && BenchReport.writeJson(to: &jStr, name: "bad\"q\\x", res))
        expect(jSink.count == jStr.count && Substring(jSink.written).hasPrefix(#"{"name":"bad\"q\\x","iters":"#))

        let diff = BaselineDiff(timeDeltaPct: 1.25, instrDeltaPct: 0.50, allocDeltaPct: 0.00, energyDeltaPct: 2.00, failureMask: 0)
        var dBuf = Span<u8>(stack: 128)
        var dSink = TextSpanSink(buffer: dBuf)
        var dStr = String(capacity: 128)
        expect(BenchBaseline.writeDiffLine(to: &dSink, diff) && BenchBaseline.writeDiffLine(to: &dStr, diff))
        expect(dSink.count == dStr.count && Bytes.equals(dSink.written, at: 0, len: dSink.count, dStr.asSpan()))
    }

    test "AlBenchCliFormat & ProcessWatch stream human, Markdown, JSON (escaped), CSV & bars to TextSpanSink and String" {
        let cmd = CmdBenchResult(
            rounds: 5, failedRounds: 0,
            wallMedianMs: 12.50, wallCi95LowMs: 12.10, wallCi95HighMs: 12.90,
            wallP95Ms: 12.95, wallP99Ms: 13.00,
            cpuMedianMs: 10.00, cpuPctMedian: 80.00, maxRssKiBMedian: 2048.00,
            maxPhysKiBMedian: 1136.4, energyMjMedian: 50.0, instructionsMedian: 200_000_000.0,
            ipcMedian: 2.25, wakeupsMedian: 0.0,
            contextSwitchesMedian: 3.00, minorFaultsMedian: 42.00, outlierCount: 0,
            extAllocsMedian: 38.00, extBytesMedian: 4846.00
        )
        var buf = Span<u8>(stack: 1024)
        var jSink = TextSpanSink(buffer: buf)
        var jStr = String(capacity: 1024)
        expect(AlBenchCliFormat.writeCmdJson(to: &jSink, label: "bad\"quote\\x", cmd, ops: 10_000, bytes: 13_107_200))
        expect(AlBenchCliFormat.writeCmdJson(to: &jStr, label: "bad\"quote\\x", cmd, ops: 10_000, bytes: 13_107_200))
        expect(jSink.count == jStr.count && Bytes.equals(jSink.written, at: 0, len: jSink.count, jStr.asSpan()))
        expect(Substring(jSink.written).hasPrefix(#"{"name":"bad\"quote\\x","rounds":5"#))

        var mSink = TextSpanSink(buffer: buf)
        var mStr = String(capacity: 512)
        expect(AlBenchCliFormat.writeCmdMdHeader(to: &mSink, hasOps: true, hasBytes: true) && AlBenchCliFormat.writeCmdMdRow(to: &mSink, label: "fast", cmd, baseWallMs: 25.0, ops: 10_000, bytes: 13_107_200))
        expect(AlBenchCliFormat.writeCmdMdHeader(to: &mStr, hasOps: true, hasBytes: true) && AlBenchCliFormat.writeCmdMdRow(to: &mStr, label: "fast", cmd, baseWallMs: 25.0, ops: 10_000, bytes: 13_107_200))
        expect(mSink.count == mStr.count && Bytes.equals(mSink.written, at: 0, len: mSink.count, mStr.asSpan()))

        var csvSink = TextSpanSink(buffer: buf)
        var csvStr = String(capacity: 512)
        expect(AlBenchCliFormat.writeCmdCsvHeader(to: &csvSink) && AlBenchCliFormat.writeCmdCsvRow(to: &csvSink, label: "a\"b", cmd, baseWallMs: 25.0))
        expect(AlBenchCliFormat.writeCmdCsvHeader(to: &csvStr) && AlBenchCliFormat.writeCmdCsvRow(to: &csvStr, label: "a\"b", cmd, baseWallMs: 25.0))
        expect(csvSink.count == csvStr.count && Bytes.equals(csvSink.written, at: 0, len: csvSink.count, csvStr.asSpan()))

        var barSink = TextSpanSink(buffer: buf)
        var barStr = String(capacity: 256)
        expect(AlBenchCliFormat.writeBarChartLine(to: &barSink, label: "al", value: 12.5, maxVal: 25.0, unit: b"ms", ratioVsBase: 2.0, barWidth: 16))
        expect(AlBenchCliFormat.writeBarChartLine(to: &barStr, label: "al", value: 12.5, maxVal: 25.0, unit: b"ms", ratioVsBase: 2.0, barWidth: 16))
        expect(barSink.count == barStr.count && Bytes.equals(barSink.written, at: 0, len: barSink.count, barStr.asSpan()))

        let http = HttpLoadResult(
            totalRequests: 100, status2xx: 100, status3xx: 0, status4xx: 0, status5xx: 0,
            errorCount: 0, totalBytesReceived: 12_800, totalWallNs: 10_000_000,
            latencyMedianUs: 80.0, latencyCi95LowUs: 77.5, latencyCi95HighUs: 82.5,
            hdrP50Us: 80, hdrP90Us: 110, hdrP95Us: 120, hdrP99Us: 150, hdrP999Us: 190,
            hdrSampleCount: 100
        )
        var hSink = TextSpanSink(buffer: buf)
        var hStr = String(capacity: 256)
        expect(AlBenchCliFormat.writeHttpLine(to: &hSink, http) && AlBenchCliFormat.writeHttpLine(to: &hStr, http))
        expect(hSink.count == hStr.count && Bytes.equals(hSink.written, at: 0, len: hSink.count, hStr.asSpan()))
        var hjSink = TextSpanSink(buffer: buf)
        expect(AlBenchCliFormat.writeHttpJson(to: &hjSink, http) && Substring(hjSink.written).hasPrefix(#"{"requests":100"#))

        let ws = WatchSample(
            pid: 4242, elapsedMs: 1000.0, powerMw: 15.5, energyMj: 15.5, cpuMsPerSec: 12.0,
            idleWakeupsPerSec: 3.5, intrWakeupsPerSec: 1.0, instructions: 1_000_000, ipc: 2.1,
            physMiB: 18.25, maxPhysMiB: 20.5, valid: true
        )
        var wSink = TextSpanSink(buffer: buf)
        var wStr = String(capacity: 256)
        expect(ProcessWatch.writeWatchLine(to: &wSink, label: "agent", ws) && ProcessWatch.writeWatchLine(to: &wStr, label: "agent", ws))
        expect(wSink.count == wStr.count && Bytes.equals(wSink.written, at: 0, len: wSink.count, wStr.asSpan()))
        var wjSink = TextSpanSink(buffer: buf)
        expect(ProcessWatch.writeWatchJson(to: &wjSink, label: "a\"b\\c", ws) && Substring(wjSink.written).hasPrefix(#"{"name":"a\"b\\c","pid":4242"#))
        var wmSink = TextSpanSink(buffer: buf)
        expect(ProcessWatch.writeWatchMdRow(to: &wmSink, label: "agent", ws) && Substring(wmSink.written).hasPrefix("| agent | 4242 |"))
    }
}
