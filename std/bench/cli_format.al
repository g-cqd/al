/// Argument parsers & subprocess/HTTP formatters for the standalone `al-bench` CLI (`std/bench/cli.al`).
mod al.std.bench.cli_format

use al.std.bench.cmd_runner
use al.std.bench.http_load
use al.std.bench.report

/// Zero-allocation CLI argument helpers and text/JSON renderers for `cmd` and `http` subcommands.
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
            if ch < 48 || ch > 57 {
                return fallback
            }
            seen = true
            acc = (acc *% 10) +% ((ch -% 48) as u64)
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
        var c: usize = 0
        c = BenchReport.writeBytes(&out, pos: c, label)
        c = BenchReport.writeBytes(&out, pos: c, ": ")
        c = BenchReport.writeFixed2(&out, pos: c, res.wallMedianMs)
        c = BenchReport.writeBytes(&out, pos: c, " +- ")
        c = BenchReport.writeFixed2(&out, pos: c, res.wallMoE95Ms)
        c = BenchReport.writeBytes(&out, pos: c, " ms (95% CI [")
        c = BenchReport.writeFixed2(&out, pos: c, res.wallCi95LowMs)
        c = BenchReport.writeBytes(&out, pos: c, ", ")
        c = BenchReport.writeFixed2(&out, pos: c, res.wallCi95HighMs)
        c = BenchReport.writeBytes(&out, pos: c, "]) | cpu=")
        c = BenchReport.writeFixed2(&out, pos: c, res.cpuMedianMs)
        c = BenchReport.writeBytes(&out, pos: c, " ms (")
        c = BenchReport.writeFixed2(&out, pos: c, res.cpuPctMedian)
        c = BenchReport.writeBytes(&out, pos: c, "%) | rss=")
        c = BenchReport.writeFixed2(&out, pos: c, res.maxRssKiBMedian)
        c = BenchReport.writeBytes(&out, pos: c, " KiB | csw=")
        c = BenchReport.writeFixed2(&out, pos: c, res.contextSwitchesMedian)
        c = BenchReport.writeBytes(&out, pos: c, " | flt=")
        c = BenchReport.writeFixed2(&out, pos: c, res.minorFaultsMedian)
        if res.hasAllocTelemetry {
            c = BenchReport.writeBytes(&out, pos: c, " | allocs=")
            c = BenchReport.writeFixed2(&out, pos: c, res.extAllocsMedian)
            c = BenchReport.writeBytes(&out, pos: c, " (")
            c = BenchReport.writeFixed2(&out, pos: c, res.extBytesMedian)
            c = BenchReport.writeBytes(&out, pos: c, " B)")
        }
        c
    }

    /// Formats one `al-bench cmd` JSON telemetry record.
    pub static fun formatCmdJson(out: inout Span<u8>, label: Span<u8>, _ res: CmdBenchResult) -> usize {
        var c: usize = 0
        c = BenchReport.writeBytes(&out, pos: c, "{\"name\":\"")
        c = BenchReport.writeBytes(&out, pos: c, label)
        c = BenchReport.writeBytes(&out, pos: c, "\",\"rounds\":")
        c = BenchReport.writeU64(&out, pos: c, res.rounds as u64)
        c = BenchReport.writeBytes(&out, pos: c, ",\"wall_ms_median\":")
        c = BenchReport.writeFixed2(&out, pos: c, res.wallMedianMs)
        c = BenchReport.writeBytes(&out, pos: c, ",\"wall_ms_moe95\":")
        c = BenchReport.writeFixed2(&out, pos: c, res.wallMoE95Ms)
        c = BenchReport.writeBytes(&out, pos: c, ",\"cpu_ms_median\":")
        c = BenchReport.writeFixed2(&out, pos: c, res.cpuMedianMs)
        c = BenchReport.writeBytes(&out, pos: c, ",\"max_rss_kib\":")
        c = BenchReport.writeFixed2(&out, pos: c, res.maxRssKiBMedian)
        if res.hasAllocTelemetry {
            c = BenchReport.writeBytes(&out, pos: c, ",\"allocs_per_op\":")
            c = BenchReport.writeFixed2(&out, pos: c, res.extAllocsMedian)
            c = BenchReport.writeBytes(&out, pos: c, ",\"bytes_per_op\":")
            c = BenchReport.writeFixed2(&out, pos: c, res.extBytesMedian)
        }
        BenchReport.writeBytes(&out, pos: c, "}")
    }

    /// Formats one `al-bench http` summary line with RPS, status counts, HDR percentiles, and `median ± MoE95`.
    pub static fun formatHttpLine(out: inout Span<u8>, _ res: HttpLoadResult) -> usize {
        var c: usize = 0
        c = BenchReport.writeBytes(&out, pos: c, "http: ")
        c = BenchReport.writeFixed2(&out, pos: c, res.requestsPerSecond)
        c = BenchReport.writeBytes(&out, pos: c, " req/s | 2xx=")
        c = BenchReport.writeU64(&out, pos: c, res.status2xx as u64)
        c = BenchReport.writeBytes(&out, pos: c, " err=")
        c = BenchReport.writeU64(&out, pos: c, res.errorCount as u64)
        c = BenchReport.writeBytes(&out, pos: c, " | p50=")
        c = BenchReport.writeU64(&out, pos: c, res.hdrP50Us)
        c = BenchReport.writeBytes(&out, pos: c, "us p95=")
        c = BenchReport.writeU64(&out, pos: c, res.hdrP95Us)
        c = BenchReport.writeBytes(&out, pos: c, "us p99=")
        c = BenchReport.writeU64(&out, pos: c, res.hdrP99Us)
        c = BenchReport.writeBytes(&out, pos: c, "us (med=")
        c = BenchReport.writeFixed2(&out, pos: c, res.latencyMedianUs)
        c = BenchReport.writeBytes(&out, pos: c, " +- ")
        c = BenchReport.writeFixed2(&out, pos: c, res.latencyMoE95Us)
        BenchReport.writeBytes(&out, pos: c, " us)")
    }

    /// Formats one `al-bench http` JSON telemetry record.
    pub static fun formatHttpJson(out: inout Span<u8>, _ res: HttpLoadResult) -> usize {
        var c: usize = 0
        c = BenchReport.writeBytes(&out, pos: c, "{\"requests\":")
        c = BenchReport.writeU64(&out, pos: c, res.totalRequests as u64)
        c = BenchReport.writeBytes(&out, pos: c, ",\"rps\":")
        c = BenchReport.writeFixed2(&out, pos: c, res.requestsPerSecond)
        c = BenchReport.writeBytes(&out, pos: c, ",\"status_2xx\":")
        c = BenchReport.writeU64(&out, pos: c, res.status2xx as u64)
        c = BenchReport.writeBytes(&out, pos: c, ",\"errors\":")
        c = BenchReport.writeU64(&out, pos: c, res.errorCount as u64)
        c = BenchReport.writeBytes(&out, pos: c, ",\"latency_us_median\":")
        c = BenchReport.writeFixed2(&out, pos: c, res.latencyMedianUs)
        c = BenchReport.writeBytes(&out, pos: c, ",\"latency_us_moe95\":")
        c = BenchReport.writeFixed2(&out, pos: c, res.latencyMoE95Us)
        c = BenchReport.writeBytes(&out, pos: c, ",\"hdr_p50_us\":")
        c = BenchReport.writeU64(&out, pos: c, res.hdrP50Us)
        c = BenchReport.writeBytes(&out, pos: c, ",\"hdr_p95_us\":")
        c = BenchReport.writeU64(&out, pos: c, res.hdrP95Us)
        c = BenchReport.writeBytes(&out, pos: c, ",\"hdr_p99_us\":")
        c = BenchReport.writeU64(&out, pos: c, res.hdrP99Us)
        BenchReport.writeBytes(&out, pos: c, "}")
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
}
