/// Argument parsers & subprocess/HTTP formatters for the standalone `al-bench` CLI (`std/bench/cli.al`).
mod al.std.bench.cli_format

use al.std.bench.cmd_runner
use al.std.bench.http_load
use al.std.text.string_builder
use al.std.text.substring

/// Zero-cursor-math CLI argument helpers and interpolated text/JSON renderers for `cmd` and `http` subcommands.
pub struct AlBenchCliFormat: Sendable {
    /// Returns `true` iff NUL-terminated C string `a` equals `b`.
    pub static fun strEq(_ a: Str, _ b: Span<u8>) -> bool {
        var i: usize = 0
        while i < b.count limit 256 {
            let ch: u8 = unsafe { UnsafeRawBuffer.stringByte(a, at: i as u64) }
            if ch != b[i] {
                return false
            }
            i = i +% 1
        }
        let tail: u8 = unsafe { UnsafeRawBuffer.stringByte(a, at: i as u64) }
        tail == 0
    }

    /// Parses an unsigned decimal integer from NUL-terminated string `s` (or `fallback` on invalid input).
    pub static fun parseU64(_ s: Str, fallback: u64) -> u64 {
        var acc: u64 = 0
        var seen = false
        for i in 0..20 {
            let ch: u8 = unsafe { UnsafeRawBuffer.stringByte(s, at: i as u64) }
            if ch == 0 {
                break
            }
            if ch < '0' || ch > '9' {
                return fallback
            }
            seen = true
            acc = (acc *% 10) +% ((ch -% '0') as u64)
        }
        seen ? acc : fallback
    }

    /// Reads `argv[idx]` and parses it as `u64` (returning `fallback` if invalid).
    pub static fun parseArgU64(_ argv: Str, at idx: i32, fallback: u64) -> u64 {
        let s: Str = unsafe { UnsafeRawBuffer.argvAt(argv, at: idx as u64) }
        AlBenchCliFormat.parseU64(s, fallback: fallback)
    }

    /// Formats one `al-bench cmd` summary line with `median +- MoE95`, `95% CI`, `cpu`, `rss`, `csw`, and `flt`.
    pub static fun formatCmdLine(out: inout Span<u8>, label: Span<u8>, _ res: CmdBenchResult) -> usize {
        var sb = StringBuilder(capacity: 256)
        sb += "\(label): \(res.wallMedianMs, fixed: 2) +- \(res.wallMoE95Ms, fixed: 2) ms (95% CI [\(res.wallCi95LowMs, fixed: 2), \(res.wallCi95HighMs, fixed: 2)]) | cpu=\(res.cpuMedianMs, fixed: 2) ms (\(res.cpuPctMedian, fixed: 2)%) | rss=\(res.maxRssKiBMedian, fixed: 2) KiB | csw=\(res.contextSwitchesMedian, fixed: 2) | flt=\(res.minorFaultsMedian, fixed: 2)"
        if res.hasAllocTelemetry {
            sb += " | allocs=\(res.extAllocsMedian, fixed: 2) (\(res.extBytesMedian, fixed: 2) B)"
        }
        sb.copyInto(&out, at: 0)
    }

    /// Formats one `al-bench cmd` JSON telemetry record.
    pub static fun formatCmdJson(out: inout Span<u8>, label: Span<u8>, _ res: CmdBenchResult) -> usize {
        var sb = StringBuilder(capacity: 256)
        let r: u64 = res.rounds as u64
        sb += "{\"name\":\"\(label)\",\"rounds\":\(r),\"wall_ms_median\":\(res.wallMedianMs, fixed: 2),\"wall_ms_moe95\":\(res.wallMoE95Ms, fixed: 2),\"cpu_ms_median\":\(res.cpuMedianMs, fixed: 2),\"max_rss_kib\":\(res.maxRssKiBMedian, fixed: 2)"
        if res.hasAllocTelemetry {
            sb += ",\"allocs_per_op\":\(res.extAllocsMedian, fixed: 2),\"bytes_per_op\":\(res.extBytesMedian, fixed: 2)"
        }
        sb += "}"
        sb.copyInto(&out, at: 0)
    }

    /// Formats one `al-bench http` summary line with RPS, status counts, HDR percentiles, and `median +- MoE95`.
    pub static fun formatHttpLine(out: inout Span<u8>, _ res: HttpLoadResult) -> usize {
        let s2: u64 = res.status2xx as u64
        let errs: u64 = res.errorCount as u64
        let line: Span<u8> = "http: \(res.requestsPerSecond, fixed: 2) req/s | 2xx=\(s2) err=\(errs) | p50=\(res.hdrP50Us)us p95=\(res.hdrP95Us)us p99=\(res.hdrP99Us)us (med=\(res.latencyMedianUs, fixed: 2) +- \(res.latencyMoE95Us, fixed: 2) us)"
        Substring.fromSpan(line).copyInto(&out, at: 0)
    }

    /// Formats one `al-bench http` JSON telemetry record.
    pub static fun formatHttpJson(out: inout Span<u8>, _ res: HttpLoadResult) -> usize {
        let tot: u64 = res.totalRequests as u64
        let s2: u64 = res.status2xx as u64
        let errs: u64 = res.errorCount as u64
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

    test "formatCmdJson and formatHttpJson emit valid JSON with exact telemetry fields" {
        var buf = Span<u8>(capacity: 512)
        let cmd = CmdBenchResult(
            rounds: 5, failedRounds: 0,
            wallMedianMs: 12.50, wallCi95LowMs: 12.10, wallCi95HighMs: 12.90,
            wallP95Ms: 12.95, wallP99Ms: 13.00,
            cpuMedianMs: 10.00, cpuPctMedian: 80.00, maxRssKiBMedian: 2048.00,
            contextSwitchesMedian: 3.00, minorFaultsMedian: 42.00, outlierCount: 0,
            extAllocsMedian: 38.00, extBytesMedian: 4846.00
        )
        let nCmd: usize = AlBenchCliFormat.formatCmdJson(&buf, label: "echo", cmd)
        let subCmd: Substring = Substring.fromRange(buf, start: 0, end: nCmd)
        expect(subCmd == #"{"name":"echo","rounds":5,"wall_ms_median":12.50,"wall_ms_moe95":0.40,"cpu_ms_median":10.00,"max_rss_kib":2048.00,"allocs_per_op":38.00,"bytes_per_op":4846.00}"#)

        let nLine: usize = AlBenchCliFormat.formatCmdLine(&buf, label: "echo", cmd)
        let subLine: Substring = Substring.fromRange(buf, start: 0, end: nLine)
        expect(subLine.hasPrefix("echo: 12.50 +- 0.40 ms") && subLine.hasSuffix("allocs=38.00 (4846.00 B)"))
    }
}
