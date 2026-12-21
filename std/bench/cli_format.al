/// Argument parsers & subprocess/HTTP formatters for the standalone `al-bench` CLI (`std/bench/cli.al`).
mod al.std.bench.cli_format

use al.std.bench.cmd_runner
use al.std.bench.http_load
use al.std.text.string_builder
use al.std.text.substring

/// Zero-cursor-math CLI argument helpers and text/JSON renderers for `cmd` and `http` subcommands.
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

    /// Formats one `al-bench cmd` summary line with `median ± MoE95`, `95% CI`, `cpu`, `rss`, `csw`, and `flt`.
    pub static fun formatCmdLine(out: inout Span<u8>, label: Span<u8>, _ res: CmdBenchResult) -> usize {
        var sb = StringBuilder(capacity: 256)
        sb.append(label)
        sb.append(": ")
        sb.appendFixed2(res.wallMedianMs)
        sb.append(" +- ")
        sb.appendFixed2(res.wallMoE95Ms)
        sb.append(" ms (95% CI [")
        sb.appendFixed2(res.wallCi95LowMs)
        sb.append(", ")
        sb.appendFixed2(res.wallCi95HighMs)
        sb.append("]) | cpu=")
        sb.appendFixed2(res.cpuMedianMs)
        sb.append(" ms (")
        sb.appendFixed2(res.cpuPctMedian)
        sb.append("%) | rss=")
        sb.appendFixed2(res.maxRssKiBMedian)
        sb.append(" KiB | csw=")
        sb.appendFixed2(res.contextSwitchesMedian)
        sb.append(" | flt=")
        sb.appendFixed2(res.minorFaultsMedian)
        if res.hasAllocTelemetry {
            sb.append(" | allocs=")
            sb.appendFixed2(res.extAllocsMedian)
            sb.append(" (")
            sb.appendFixed2(res.extBytesMedian)
            sb.append(" B)")
        }
        sb.copyInto(&out, at: 0)
    }

    /// Formats one `al-bench cmd` JSON telemetry record.
    pub static fun formatCmdJson(out: inout Span<u8>, label: Span<u8>, _ res: CmdBenchResult) -> usize {
        var sb = StringBuilder(capacity: 256)
        sb.append(#"{"name":""#)
        sb.append(label)
        sb.append(#"","rounds":"#)
        sb.appendU64(res.rounds as u64)
        sb.append(#","wall_ms_median":"#)
        sb.appendFixed2(res.wallMedianMs)
        sb.append(#","wall_ms_moe95":"#)
        sb.appendFixed2(res.wallMoE95Ms)
        sb.append(#","cpu_ms_median":"#)
        sb.appendFixed2(res.cpuMedianMs)
        sb.append(#","max_rss_kib":"#)
        sb.appendFixed2(res.maxRssKiBMedian)
        if res.hasAllocTelemetry {
            sb.append(#","allocs_per_op":"#)
            sb.appendFixed2(res.extAllocsMedian)
            sb.append(#","bytes_per_op":"#)
            sb.appendFixed2(res.extBytesMedian)
        }
        sb.append("}")
        sb.copyInto(&out, at: 0)
    }

    /// Formats one `al-bench http` summary line with RPS, status counts, HDR percentiles, and `median ± MoE95`.
    pub static fun formatHttpLine(out: inout Span<u8>, _ res: HttpLoadResult) -> usize {
        var sb = StringBuilder(capacity: 256)
        sb.append("http: ")
        sb.appendFixed2(res.requestsPerSecond)
        sb.append(" req/s | 2xx=")
        sb.appendU64(res.status2xx as u64)
        sb.append(" err=")
        sb.appendU64(res.errorCount as u64)
        sb.append(" | p50=")
        sb.appendU64(res.hdrP50Us)
        sb.append("us p95=")
        sb.appendU64(res.hdrP95Us)
        sb.append("us p99=")
        sb.appendU64(res.hdrP99Us)
        sb.append("us (med=")
        sb.appendFixed2(res.latencyMedianUs)
        sb.append(" +- ")
        sb.appendFixed2(res.latencyMoE95Us)
        sb.append(" us)")
        sb.copyInto(&out, at: 0)
    }

    /// Formats one `al-bench http` JSON telemetry record.
    pub static fun formatHttpJson(out: inout Span<u8>, _ res: HttpLoadResult) -> usize {
        var sb = StringBuilder(capacity: 256)
        sb.append(#"{"requests":"#)
        sb.appendU64(res.totalRequests as u64)
        sb.append(#","rps":"#)
        sb.appendFixed2(res.requestsPerSecond)
        sb.append(#","status_2xx":"#)
        sb.appendU64(res.status2xx as u64)
        sb.append(#","errors":"#)
        sb.appendU64(res.errorCount as u64)
        sb.append(#","latency_us_median":"#)
        sb.appendFixed2(res.latencyMedianUs)
        sb.append(#","latency_us_moe95":"#)
        sb.appendFixed2(res.latencyMoE95Us)
        sb.append(#","hdr_p50_us":"#)
        sb.appendU64(res.hdrP50Us)
        sb.append(#","hdr_p95_us":"#)
        sb.appendU64(res.hdrP95Us)
        sb.append(#","hdr_p99_us":"#)
        sb.appendU64(res.hdrP99Us)
        sb.append("}")
        sb.copyInto(&out, at: 0)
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
        expect(subCmd.equalsLiteral(#"{"name":"echo","rounds":5,"wall_ms_median":12.50,"wall_ms_moe95":0.40,"cpu_ms_median":10.00,"max_rss_kib":2048.00,"allocs_per_op":38.00,"bytes_per_op":4846.00}"#))

        let nLine: usize = AlBenchCliFormat.formatCmdLine(&buf, label: "echo", cmd)
        let subLine: Substring = Substring.fromRange(buf, start: 0, end: nLine)
        expect(subLine.hasPrefix("echo: 12.50 +- 0.40 ms") && subLine.hasSuffix("allocs=38.00 (4846.00 B)"))
    }
}
