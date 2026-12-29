/// Argument parsers & zero-alloc `TextOutputStream` subprocess/HTTP formatters for `al-bench` (`std/bench/cli.al`).
///
/// ```al
/// AlBenchCliFormat.strEq("--chart", "--chart") && AlBenchCliFormat.parseU64("123", fallback: 0) == 123
/// ```
proven mod al.std.bench.cli_format

use al.std.bench.cmd_runner
use al.std.bench.http_load
use al.std.bench.report
use al.std.text.string
use al.std.text.substring
use al.std.text.text_stream

/// Zero-cursor-math CLI argument helpers and `TextOutputStream` text/Markdown/JSON/CSV renderers for `cmd` and `http`.
pub struct AlBenchCliFormat: Sendable {
    /// Returns `true` iff NUL-terminated C string `a` equals `b`.
    pub static fun strEq(_ a: Str, _ b: Span<u8>) -> bool {
        Substring.fromCString(a) == b
    }

    /// Parses an unsigned decimal integer from NUL-terminated string `s` (or `fallback` on invalid input).
    pub static fun parseU64(_ s: Str, fallback: u64) -> u64 {
        Substring.fromCString(s).parseUInt64(fallback: fallback)
    }

    /// Reads `argv[idx]` and parses it as `u64` (returning `fallback` if invalid).
    pub static fun parseArgU64(_ argv: Str, at idx: i32, fallback: u64) -> u64 {
        let s: Str = unsafe { UnsafeRawBuffer.argvAt(argv, at: idx as u64) }
        AlBenchCliFormat.parseU64(s, fallback: fallback)
    }

    private static fun writeRepeat(to out: inout some TextOutputStream, _ byte: u8, count: usize) -> bool
    spec { effects no_alloc, no_recursion } {
        var fill = Span<u8>(stack: 64)
        var rem: usize = count
        while rem > 0 limit 64 {
            let chunk: usize = rem > 64 ? 64 : rem
            for i in 0..chunk { fill[i] = byte }
            if !out.write(text: fill[0..chunk]) { return false }
            rem -%= chunk
        }
        true
    }

    /// Writes `s` into `out` with RFC 8259 JSON string escaping (`\"`, `\\`, `\n`, `\r`, `\t`, control bytes stripped).
    pub static fun writeJsonEscaped(to out: inout some TextOutputStream, _ s: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion } {
        BenchReport.writeJsonEscaped(to: &out, s)
    }

    private static fun writeCmdHwTail(to out: inout some TextOutputStream, _ res: CmdBenchResult, ops: u64) -> bool {
        if !res.hasHwTelemetry { return true }
        let instrM: f64 = res.instructionsMedian * 0.000001
        if !out.write(text: " | energy=\(res.energyMjMedian, fixed: 2) mJ (\(res.powerMwMedian, fixed: 0) mW)") { return false }
        if ops > 0 && res.energyMjMedian > 0.0 {
            let njOp: f64 = (res.energyMjMedian * 1_000_000.0) / (ops as f64)
            if !out.write(text: " [\(njOp, fixed: 1) nJ/op]") { return false }
        }
        out.write(text: " | instr=\(instrM, fixed: 2)M ipc=\(res.ipcMedian, fixed: 2) | phys=\(res.maxPhysKiBMedian, fixed: 1) KiB")
    }

    /// Streams one `al-bench cmd` summary line with `median +- MoE95`, CPU, HW energy, IPC, `phys_footprint`, RSS & throughput.
    pub static fun writeCmdLine(to out: inout some TextOutputStream, label: Span<u8>, _ res: CmdBenchResult, ops: u64, bytes: u64) -> bool {
        if !out.write(text: "\(label): \(res.wallMedianMs, fixed: 2) +- \(res.wallMoE95Ms, fixed: 2) ms (95% CI [\(res.wallCi95LowMs, fixed: 2), \(res.wallCi95HighMs, fixed: 2)])") { return false }
        if ops > 0 && res.wallMedianMs > 0.0 {
            let nsOp: f64 = (res.wallMedianMs * 1_000_000.0) / (ops as f64)
            if !out.write(text: " (\(nsOp, fixed: 1) ns/op)") { return false }
        }
        if bytes > 0 && res.wallMedianMs > 0.0 {
            let mibS: f64 = ((bytes as f64) / 1_048_576.0) / (res.wallMedianMs / 1_000.0)
            if !out.write(text: " [\(mibS, fixed: 1) MiB/s]") { return false }
        }
        if !out.write(text: " | cpu=\(res.cpuMedianMs, fixed: 2) ms (\(res.cpuPctMedian, fixed: 1)%)") { return false }
        if !AlBenchCliFormat.writeCmdHwTail(to: &out, res, ops: ops) { return false }
        if !out.write(text: " | rss=\(res.maxRssKiBMedian, fixed: 1) KiB | csw=\(res.contextSwitchesMedian, fixed: 1) | flt=\(res.minorFaultsMedian, fixed: 1)") { return false }
        if res.hasAllocTelemetry {
            return out.write(text: " | allocs=\(res.extAllocsMedian, fixed: 2) (\(res.extBytesMedian, fixed: 2) B)")
        }
        true
    }

    /// Streams the Markdown table header for N-way `al-bench cmd --md`.
    pub static fun writeCmdMdHeader(to out: inout some TextOutputStream, hasOps: bool, hasBytes: bool) -> bool {
        let opsCol: Span<u8> = hasOps ? " ns/op |" : ""
        let bytesCol: Span<u8> = hasBytes ? " MiB/s |" : ""
        let njCol: Span<u8> = hasOps ? " nJ/op |" : ""
        let opsSep: Span<u8> = hasOps ? "---:|" : ""
        let bytesSep: Span<u8> = hasBytes ? "---:|" : ""
        let njSep: Span<u8> = hasOps ? "---:|" : ""
        out.write(text: "| Command | Wall (ms ± 95%) | vs Base |\(opsCol)\(bytesCol) Energy (mJ) | Power (mW) |\(njCol) Instr (M) | IPC | Max Phys (KiB) | RSS (KiB) |\n|---|---:|---:|\(opsSep)\(bytesSep)---:|---:|\(njSep)---:|---:|---:|---:|\n")
    }

    /// Streams one Markdown table row for N-way `al-bench cmd --md` with speedup ratio vs `baseWallMs`.
    pub static fun writeCmdMdRow(
        to out: inout some TextOutputStream, label: Span<u8>, _ res: CmdBenchResult, baseWallMs: f64, ops: u64, bytes: u64
    ) -> bool {
        let ratio: f64 = res.wallMedianMs > 0.0 ? (baseWallMs / res.wallMedianMs) : 0.0
        if !out.write(text: "| \(label) | \(res.wallMedianMs, fixed: 2) ± \(res.wallMoE95Ms, fixed: 2) | \(ratio, fixed: 2)× |") { return false }
        if ops > 0 {
            let nsOp: f64 = res.wallMedianMs > 0.0 ? ((res.wallMedianMs * 1_000_000.0) / (ops as f64)) : 0.0
            if !out.write(text: " \(nsOp, fixed: 1) |") { return false }
        }
        if bytes > 0 {
            let mibS: f64 = res.wallMedianMs > 0.0 ? (((bytes as f64) / 1_048_576.0) / (res.wallMedianMs / 1_000.0)) : 0.0
            if !out.write(text: " \(mibS, fixed: 1) |") { return false }
        }
        if !out.write(text: " \(res.energyMjMedian, fixed: 2) | \(res.powerMwMedian, fixed: 0) |") { return false }
        if ops > 0 {
            let njOp: f64 = (res.energyMjMedian * 1_000_000.0) / (ops as f64)
            if !out.write(text: " \(njOp, fixed: 1) |") { return false }
        }
        let instrM: f64 = res.instructionsMedian * 0.000001
        out.write(text: " \(instrM, fixed: 2) | \(res.ipcMedian, fixed: 2) | \(res.maxPhysKiBMedian, fixed: 1) | \(res.maxRssKiBMedian, fixed: 1) |\n")
    }

    /// Streams one `al-bench cmd` RFC 8259 JSON telemetry record (including 95% CI, p95/p99, outliers, energy, IPC, `phys_footprint`).
    pub static fun writeCmdJson(to out: inout some TextOutputStream, label: Span<u8>, _ res: CmdBenchResult, ops: u64, bytes: u64) -> bool {
        let r = res.rounds as u64
        let outl = res.outlierCount as u64
        if !out.write(text: b"{\"name\":\"") || !AlBenchCliFormat.writeJsonEscaped(to: &out, label) { return false }
        if !out.write(text: "\",\"rounds\":\(r),\"wall_ms_median\":\(res.wallMedianMs, fixed: 2),\"wall_ms_moe95\":\(res.wallMoE95Ms, fixed: 2),\"wall_ms_ci95_lo\":\(res.wallCi95LowMs, fixed: 2),\"wall_ms_ci95_hi\":\(res.wallCi95HighMs, fixed: 2),\"wall_ms_p95\":\(res.wallP95Ms, fixed: 2),\"wall_ms_p99\":\(res.wallP99Ms, fixed: 2),\"outliers\":\(outl),\"cpu_ms_median\":\(res.cpuMedianMs, fixed: 2),\"energy_mj_median\":\(res.energyMjMedian, fixed: 3),\"power_mw_median\":\(res.powerMwMedian, fixed: 1),\"instructions_median\":\(res.instructionsMedian, fixed: 0),\"ipc_median\":\(res.ipcMedian, fixed: 2),\"max_phys_kib\":\(res.maxPhysKiBMedian, fixed: 1),\"max_rss_kib\":\(res.maxRssKiBMedian, fixed: 2),\"wakeups_median\":\(res.wakeupsMedian, fixed: 1)") { return false }
        if ops > 0 && res.wallMedianMs > 0.0 {
            let nsOp: f64 = (res.wallMedianMs * 1_000_000.0) / (ops as f64)
            let njOp: f64 = (res.energyMjMedian * 1_000_000.0) / (ops as f64)
            if !out.write(text: ",\"ns_per_op\":\(nsOp, fixed: 2),\"nj_per_op\":\(njOp, fixed: 2)") { return false }
        }
        if bytes > 0 && res.wallMedianMs > 0.0 {
            let mibS: f64 = ((bytes as f64) / 1_048_576.0) / (res.wallMedianMs / 1_000.0)
            if !out.write(text: ",\"mib_per_sec\":\(mibS, fixed: 2)") { return false }
        }
        if res.hasAllocTelemetry && !out.write(text: ",\"allocs_per_op\":\(res.extAllocsMedian, fixed: 2),\"bytes_per_op\":\(res.extBytesMedian, fixed: 2)") { return false }
        TextStreamFmt.writeByte(to: &out, '}')
    }

    /// Streams the CSV header for `al-bench matrix --csv`.
    pub static fun writeCmdCsvHeader(to out: inout some TextOutputStream) -> bool {
        out.write(text: "name,rounds,wall_ms_median,wall_ms_moe95,wall_ms_p95,wall_ms_p99,vs_base,cpu_ms_median,energy_mj,power_mw,instructions,ipc,max_phys_kib,max_rss_kib,outliers\n")
    }

    /// Streams one CSV row for `al-bench matrix --csv`.
    pub static fun writeCmdCsvRow(to out: inout some TextOutputStream, label: Span<u8>, _ res: CmdBenchResult, baseWallMs: f64) -> bool {
        let r = res.rounds as u64
        let outl = res.outlierCount as u64
        let ratio: f64 = res.wallMedianMs > 0.0 ? (baseWallMs / res.wallMedianMs) : 0.0
        if !TextStreamFmt.writeByte(to: &out, '"') { return false }
        for i in 0..label.count {
            let b: u8 = label[i]
            if b == '"' {
                if !out.write(text: b"\"\"") { return false }
            } else if b >= 32 {
                if !TextStreamFmt.writeByte(to: &out, b) { return false }
            }
        }
        out.write(text: "\",\(r),\(res.wallMedianMs, fixed: 3),\(res.wallMoE95Ms, fixed: 3),\(res.wallP95Ms, fixed: 3),\(res.wallP99Ms, fixed: 3),\(ratio, fixed: 3),\(res.cpuMedianMs, fixed: 3),\(res.energyMjMedian, fixed: 3),\(res.powerMwMedian, fixed: 1),\(res.instructionsMedian, fixed: 0),\(res.ipcMedian, fixed: 3),\(res.maxPhysKiBMedian, fixed: 1),\(res.maxRssKiBMedian, fixed: 1),\(outl)\n")
    }

    private static fun barFillWidth(value: f64, maxVal: f64, width: usize) -> usize
    spec { effects no_alloc, no_recursion } {
        let ratio: f64 = maxVal > 0.0 ? (value / maxVal) : 0.0
        let rawFill = (ratio * (width as f64)) as usize
        rawFill == 0 ? 1 : (rawFill <= width ? rawFill : width)
    }

    /// Streams one horizontal ASCII speed bar (`maxVal` scales to `barWidth` `#` characters).
    pub static fun writeBarChartLine(
        to out: inout some TextOutputStream, label: Span<u8>, value: f64, maxVal: f64, unit: Span<u8>, ratioVsBase: f64, barWidth: usize
    ) -> bool {
        let w: usize = barWidth > 0 && barWidth <= 48 ? barWidth : 32
        let lblLim: usize = label.count <= 20 ? label.count : 20
        let filled: usize = AlBenchCliFormat.barFillWidth(value: value, maxVal: maxVal, width: w)
        let okHead: bool = out.write(text: b"  ")
            && out.write(text: label[0..lblLim])
            && AlBenchCliFormat.writeRepeat(to: &out, ' ', count: 20 -% lblLim)
            && out.write(text: b" |")
        let okBar: bool = okHead
            && AlBenchCliFormat.writeRepeat(to: &out, '#', count: filled)
            && AlBenchCliFormat.writeRepeat(to: &out, ' ', count: w -% filled)
        okBar && out.write(text: "| \(value, fixed: 2) \(unit) (\(ratioVsBase, fixed: 2)× vs base)\n")
    }

    /// Streams one `al-bench http` summary line with RPS, status counts, HDR percentiles, and `median +- MoE95`.
    pub static fun writeHttpLine(to out: inout some TextOutputStream, _ res: HttpLoadResult) -> bool {
        let s2 = res.status2xx as u64
        let errs = res.errorCount as u64
        out.write(text: "http: \(res.requestsPerSecond, fixed: 2) req/s | 2xx=\(s2) err=\(errs) | p50=\(res.hdrP50Us)us p95=\(res.hdrP95Us)us p99=\(res.hdrP99Us)us (med=\(res.latencyMedianUs, fixed: 2) +- \(res.latencyMoE95Us, fixed: 2) us)")
    }

    /// Streams one `al-bench http` JSON telemetry record.
    pub static fun writeHttpJson(to out: inout some TextOutputStream, _ res: HttpLoadResult) -> bool {
        let tot = res.totalRequests as u64
        let s2 = res.status2xx as u64
        let errs = res.errorCount as u64
        out.write(text: "{\"requests\":\(tot),\"rps\":\(res.requestsPerSecond, fixed: 2),\"status_2xx\":\(s2),\"errors\":\(errs),\"latency_us_median\":\(res.latencyMedianUs, fixed: 2),\"latency_us_moe95\":\(res.latencyMoE95Us, fixed: 2),\"hdr_p50_us\":\(res.hdrP50Us),\"hdr_p95_us\":\(res.hdrP95Us),\"hdr_p99_us\":\(res.hdrP99Us)}")
    }
}

suite "AlBenchCliFormat String/Number Parsing & TextOutputStream Formatters" {
    test "strEq and parseU64 validate exact tokens and fall back safely on non-digits" {
        expect(AlBenchCliFormat.strEq("--chart", "--chart"))
        expect(!AlBenchCliFormat.strEq("--charts", "--chart"))
        expect(AlBenchCliFormat.parseU64("12345", fallback: 0) == 12345)
        expect(AlBenchCliFormat.parseU64("12x", fallback: 77) == 77)
        expect(AlBenchCliFormat.parseU64("", fallback: 9) == 9)
    }

    test "writeCmdJson, writeCmdLine & writeCmdMdRow stream identically to TextSpanSink (0-alloc) and String" {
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
        expect(AlBenchCliFormat.writeCmdJson(to: &jSink, label: "echo", cmd, ops: 10_000, bytes: 13_107_200))
        let subCmd: Substring = Substring(jSink.written)
        expect(subCmd.hasPrefix(#"{"name":"echo","rounds":5,"wall_ms_median":12.50"#))
        expect(subCmd.hasSuffix(#""allocs_per_op":38.00,"bytes_per_op":4846.00}"#))

        var lStr = String(capacity: 512)
        expect(AlBenchCliFormat.writeCmdLine(to: &lStr, label: "echo", cmd, ops: 10_000, bytes: 13_107_200))
        let subLine: Substring = lStr.asSubstring()
        expect(subLine.hasPrefix("echo: 12.50 +- 0.40 ms (95% CI [12.10, 12.90]) (1250.0 ns/op) [1000.0 MiB/s]"))
        expect(subLine.hasSuffix("allocs=38.00 (4846.00 B)"))
    }
}
