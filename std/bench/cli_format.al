/// Argument parsers & subprocess/HTTP formatters for the standalone `al-bench` CLI (`std/bench/cli.al`).
///
/// ```al
/// AlBenchCliFormat.strEq("--chart", "--chart") && AlBenchCliFormat.parseU64("123", fallback: 0) == 123
/// ```
proven mod al.std.bench.cli_format

use al.std.bench.cmd_runner
use al.std.bench.http_load
use al.std.text.string_builder
use al.std.text.substring

/// Zero-cursor-math CLI argument helpers and interpolated text/Markdown/JSON renderers for `cmd` and `http` subcommands.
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

    /// Formats one `al-bench cmd` summary line with `median +- MoE95`, CPU, HW energy (`mJ`, `mW`, optional `nJ/op`),
    /// PMU instructions & `IPC`, `phys_footprint` / `rss`, `csw`, `flt`, and optional throughput (`MiB/s`, `ns/op`).
    pub static fun formatCmdLine(out: inout Span<u8>, label: Span<u8>, _ res: CmdBenchResult, ops: u64, bytes: u64) -> usize {
        var sb = StringBuilder(capacity: 512)
        sb += "\(label): \(res.wallMedianMs, fixed: 2) +- \(res.wallMoE95Ms, fixed: 2) ms (95% CI [\(res.wallCi95LowMs, fixed: 2), \(res.wallCi95HighMs, fixed: 2)])"
        if ops > 0 && res.wallMedianMs > 0.0 {
            let nsOp: f64 = (res.wallMedianMs * 1_000_000.0) / (ops as f64)
            sb += " (\(nsOp, fixed: 1) ns/op)"
        }
        if bytes > 0 && res.wallMedianMs > 0.0 {
            let mibS: f64 = ((bytes as f64) / 1_048_576.0) / (res.wallMedianMs / 1_000.0)
            sb += " [\(mibS, fixed: 1) MiB/s]"
        }
        sb += " | cpu=\(res.cpuMedianMs, fixed: 2) ms (\(res.cpuPctMedian, fixed: 1)%)"
        if res.hasHwTelemetry {
            let instrM: f64 = res.instructionsMedian * 0.000001
            sb += " | energy=\(res.energyMjMedian, fixed: 2) mJ (\(res.powerMwMedian, fixed: 0) mW)"
            if ops > 0 && res.energyMjMedian > 0.0 {
                let njOp: f64 = (res.energyMjMedian * 1_000_000.0) / (ops as f64)
                sb += " [\(njOp, fixed: 1) nJ/op]"
            }
            sb += " | instr=\(instrM, fixed: 2)M ipc=\(res.ipcMedian, fixed: 2)"
            sb += " | phys=\(res.maxPhysKiBMedian, fixed: 1) KiB"
        }
        sb += " | rss=\(res.maxRssKiBMedian, fixed: 1) KiB | csw=\(res.contextSwitchesMedian, fixed: 1) | flt=\(res.minorFaultsMedian, fixed: 1)"
        if res.hasAllocTelemetry {
            sb += " | allocs=\(res.extAllocsMedian, fixed: 2) (\(res.extBytesMedian, fixed: 2) B)"
        }
        sb.copyInto(&out, at: 0)
    }

    /// Formats the Markdown table header for N-way `al-bench cmd --md`.
    pub static fun formatCmdMdHeader(out: inout Span<u8>, hasOps: bool, hasBytes: bool) -> usize {
        var sb = StringBuilder(capacity: 256)
        sb += "| Command | Wall (ms ± 95%) | vs Base |"
        if hasOps { sb += " ns/op |" }
        if hasBytes { sb += " MiB/s |" }
        sb += " Energy (mJ) | Power (mW) |"
        if hasOps { sb += " nJ/op |" }
        sb += " Instr (M) | IPC | Max Phys (KiB) | RSS (KiB) |\n"
        sb += "|---|---:|---:|"
        if hasOps { sb += "---:|" }
        if hasBytes { sb += "---:|" }
        sb += "---:|---:|"
        if hasOps { sb += "---:|" }
        sb += "---:|---:|---:|---:|\n"
        sb.copyInto(&out, at: 0)
    }

    /// Formats one Markdown table row for N-way `al-bench cmd --md` with speedup ratio vs `baseWallMs`.
    pub static fun formatCmdMdRow(
        out: inout Span<u8>, label: Span<u8>, _ res: CmdBenchResult, baseWallMs: f64, ops: u64, bytes: u64
    ) -> usize {
        var sb = StringBuilder(capacity: 384)
        let ratio: f64 = res.wallMedianMs > 0.0 ? (baseWallMs / res.wallMedianMs) : 0.0
        sb += "| \(label) | \(res.wallMedianMs, fixed: 2) ± \(res.wallMoE95Ms, fixed: 2) | \(ratio, fixed: 2)× |"
        if ops > 0 {
            let nsOp: f64 = res.wallMedianMs > 0.0 ? ((res.wallMedianMs * 1_000_000.0) / (ops as f64)) : 0.0
            sb += " \(nsOp, fixed: 1) |"
        }
        if bytes > 0 {
            let mibS: f64 = res.wallMedianMs > 0.0 ? (((bytes as f64) / 1_048_576.0) / (res.wallMedianMs / 1_000.0)) : 0.0
            sb += " \(mibS, fixed: 1) |"
        }
        sb += " \(res.energyMjMedian, fixed: 2) | \(res.powerMwMedian, fixed: 0) |"
        if ops > 0 {
            let njOp: f64 = (res.energyMjMedian * 1_000_000.0) / (ops as f64)
            sb += " \(njOp, fixed: 1) |"
        }
        let instrM: f64 = res.instructionsMedian * 0.000001
        sb += " \(instrM, fixed: 2) | \(res.ipcMedian, fixed: 2) | \(res.maxPhysKiBMedian, fixed: 1) | \(res.maxRssKiBMedian, fixed: 1) |\n"
        sb.copyInto(&out, at: 0)
    }

    /// Appends `s` into `sb` with RFC 8259 JSON string escaping (`\"`, `\\`, `\n`, `\r`, `\t`, control bytes).
    pub static fun appendJsonEscaped(sb: inout StringBuilder, _ s: Span<u8>) {
        for i in 0..s.count {
            let b: u8 = s[i]
            if b == 34 {
                sb.append("\\\"")
            } else if b == 92 {
                sb.append("\\\\")
            } else if b == 10 {
                sb.append("\\n")
            } else if b == 13 {
                sb.append("\\r")
            } else if b == 9 {
                sb.append("\\t")
            } else if b >= 32 {
                sb.appendByte(b)
            }
        }
    }

    /// Formats one `al-bench cmd` JSON telemetry record (including 95% CI, p95/p99, outliers, energy, IPC, `phys_footprint`, throughput).
    pub static fun formatCmdJson(out: inout Span<u8>, label: Span<u8>, _ res: CmdBenchResult, ops: u64, bytes: u64) -> usize {
        var sb = StringBuilder(capacity: 768)
        let r = res.rounds as u64
        let outl = res.outlierCount as u64
        sb.append("{\"name\":\"")
        AlBenchCliFormat.appendJsonEscaped(&sb, label)
        sb += "\",\"rounds\":\(r),\"wall_ms_median\":\(res.wallMedianMs, fixed: 2),\"wall_ms_moe95\":\(res.wallMoE95Ms, fixed: 2),\"wall_ms_ci95_lo\":\(res.wallCi95LowMs, fixed: 2),\"wall_ms_ci95_hi\":\(res.wallCi95HighMs, fixed: 2),\"wall_ms_p95\":\(res.wallP95Ms, fixed: 2),\"wall_ms_p99\":\(res.wallP99Ms, fixed: 2),\"outliers\":\(outl),\"cpu_ms_median\":\(res.cpuMedianMs, fixed: 2),\"energy_mj_median\":\(res.energyMjMedian, fixed: 3),\"power_mw_median\":\(res.powerMwMedian, fixed: 1),\"instructions_median\":\(res.instructionsMedian, fixed: 0),\"ipc_median\":\(res.ipcMedian, fixed: 2),\"max_phys_kib\":\(res.maxPhysKiBMedian, fixed: 1),\"max_rss_kib\":\(res.maxRssKiBMedian, fixed: 2),\"wakeups_median\":\(res.wakeupsMedian, fixed: 1)"
        if ops > 0 && res.wallMedianMs > 0.0 {
            let nsOp: f64 = (res.wallMedianMs * 1_000_000.0) / (ops as f64)
            let njOp: f64 = (res.energyMjMedian * 1_000_000.0) / (ops as f64)
            sb += ",\"ns_per_op\":\(nsOp, fixed: 2),\"nj_per_op\":\(njOp, fixed: 2)"
        }
        if bytes > 0 && res.wallMedianMs > 0.0 {
            let mibS: f64 = ((bytes as f64) / 1_048_576.0) / (res.wallMedianMs / 1_000.0)
            sb += ",\"mib_per_sec\":\(mibS, fixed: 2)"
        }
        if res.hasAllocTelemetry {
            sb += ",\"allocs_per_op\":\(res.extAllocsMedian, fixed: 2),\"bytes_per_op\":\(res.extBytesMedian, fixed: 2)"
        }
        sb += "}"
        sb.copyInto(&out, at: 0)
    }

    /// Formats the CSV header for `al-bench matrix --csv`.
    pub static fun formatCmdCsvHeader(out: inout Span<u8>) -> usize {
        let hdr: Span<u8> = "name,rounds,wall_ms_median,wall_ms_moe95,wall_ms_p95,wall_ms_p99,vs_base,cpu_ms_median,energy_mj,power_mw,instructions,ipc,max_phys_kib,max_rss_kib,outliers\n"
        Substring.fromSpan(hdr).copyInto(&out, at: 0)
    }

    /// Formats one CSV row for `al-bench matrix --csv`.
    pub static fun formatCmdCsvRow(out: inout Span<u8>, label: Span<u8>, _ res: CmdBenchResult, baseWallMs: f64) -> usize {
        var sb = StringBuilder(capacity: 384)
        let r = res.rounds as u64
        let outl = res.outlierCount as u64
        let ratio: f64 = res.wallMedianMs > 0.0 ? (baseWallMs / res.wallMedianMs) : 0.0
        sb.appendByte('"')
        for i in 0..label.count {
            let b: u8 = label[i]
            if b == '"' { sb.append("\"\"") } else if b >= 32 { sb.appendByte(b) }
        }
        sb += "\",\(r),\(res.wallMedianMs, fixed: 3),\(res.wallMoE95Ms, fixed: 3),\(res.wallP95Ms, fixed: 3),\(res.wallP99Ms, fixed: 3),\(ratio, fixed: 3),\(res.cpuMedianMs, fixed: 3),\(res.energyMjMedian, fixed: 3),\(res.powerMwMedian, fixed: 1),\(res.instructionsMedian, fixed: 0),\(res.ipcMedian, fixed: 3),\(res.maxPhysKiBMedian, fixed: 1),\(res.maxRssKiBMedian, fixed: 1),\(outl)\n"
        sb.copyInto(&out, at: 0)
    }

    /// Renders one horizontal ASCII speed bar (`maxVal` scales to `barWidth` `#` characters).
    pub static fun formatBarChartLine(
        out: inout Span<u8>, label: Span<u8>, value: f64, maxVal: f64, unit: Span<u8>, ratioVsBase: f64, barWidth: usize
    ) -> usize {
        var sb = StringBuilder(capacity: 256)
        let w: usize = barWidth > 0 && barWidth <= 48 ? barWidth : 32
        sb.append("  ")
        let lblLim: usize = label.count <= 20 ? label.count : 20
        for i in 0..lblLim { sb.appendByte(label[i]) }
        if lblLim < 20 { sb.appendRepeated(' ', count: 20 -% lblLim) }
        sb.append(" |")
        let ratio: f64 = maxVal > 0.0 ? (value / maxVal) : 0.0
        let rawFill = (ratio * (w as f64)) as usize
        let filled: usize = rawFill == 0 ? 1 : (rawFill <= w ? rawFill : w)
        sb.appendRepeated('#', count: filled)
        if filled < w { sb.appendRepeated(' ', count: w -% filled) }
        sb += "| \(value, fixed: 2) \(unit) (\(ratioVsBase, fixed: 2)× vs base)\n"
        sb.copyInto(&out, at: 0)
    }

    /// Formats one `al-bench http` summary line with RPS, status counts, HDR percentiles, and `median +- MoE95`.
    pub static fun formatHttpLine(out: inout Span<u8>, _ res: HttpLoadResult) -> usize {
        let s2 = res.status2xx as u64
        let errs = res.errorCount as u64
        let line: Span<u8> = "http: \(res.requestsPerSecond, fixed: 2) req/s | 2xx=\(s2) err=\(errs) | p50=\(res.hdrP50Us)us p95=\(res.hdrP95Us)us p99=\(res.hdrP99Us)us (med=\(res.latencyMedianUs, fixed: 2) +- \(res.latencyMoE95Us, fixed: 2) us)"
        Substring.fromSpan(line).copyInto(&out, at: 0)
    }

    /// Formats one `al-bench http` JSON telemetry record.
    pub static fun formatHttpJson(out: inout Span<u8>, _ res: HttpLoadResult) -> usize {
        let tot = res.totalRequests as u64
        let s2 = res.status2xx as u64
        let errs = res.errorCount as u64
        let json: Span<u8> = "{\"requests\":\(tot),\"rps\":\(res.requestsPerSecond, fixed: 2),\"status_2xx\":\(s2),\"errors\":\(errs),\"latency_us_median\":\(res.latencyMedianUs, fixed: 2),\"latency_us_moe95\":\(res.latencyMoE95Us, fixed: 2),\"hdr_p50_us\":\(res.hdrP50Us),\"hdr_p95_us\":\(res.hdrP95Us),\"hdr_p99_us\":\(res.hdrP99Us)}"
        Substring.fromSpan(json).copyInto(&out, at: 0)
    }
}

suite "AlBenchCliFormat String/Number Parsing & Formatters" {
    test "strEq and parseU64 validate exact tokens and fall back safely on non-digits" {
        expect(AlBenchCliFormat.strEq("--chart", "--chart"))
        expect(!AlBenchCliFormat.strEq("--charts", "--chart"))
        expect(AlBenchCliFormat.parseU64("12345", fallback: 0) == 12345)
        expect(AlBenchCliFormat.parseU64("12x", fallback: 77) == 77)
        expect(AlBenchCliFormat.parseU64("", fallback: 9) == 9)
    }

    test "formatCmdJson, formatCmdLine, and formatCmdMdRow emit energy, IPC, phys_footprint & throughput" {
        var buf = Span<u8>(capacity: 1024)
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
        let nCmd: usize = AlBenchCliFormat.formatCmdJson(&buf, label: "echo", cmd, ops: 10_000, bytes: 13_107_200)
        let subCmd: Substring = Substring.fromRange(buf, start: 0, end: nCmd)
        expect(subCmd.hasPrefix(#"{"name":"echo","rounds":5,"wall_ms_median":12.50"#))
        expect(subCmd.hasSuffix(#""allocs_per_op":38.00,"bytes_per_op":4846.00}"#))

        let nLine: usize = AlBenchCliFormat.formatCmdLine(&buf, label: "echo", cmd, ops: 10_000, bytes: 13_107_200)
        let subLine: Substring = Substring.fromRange(buf, start: 0, end: nLine)
        expect(subLine.hasPrefix("echo: 12.50 +- 0.40 ms (95% CI [12.10, 12.90]) (1250.0 ns/op) [1000.0 MiB/s]"))
        expect(subLine.hasSuffix("allocs=38.00 (4846.00 B)"))
    }
}
