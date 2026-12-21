/// Standalone pure-`al` scientific benchmarking CLI (`al-bench`), usable for `al` and any external project.
///
/// Subcommands:
/// - `al-bench self [--rounds N] [--cluster p|e] [--json]`
///   Runs a live built-in microbenchmark showcase reporting median ± MoE95, 95% CI, retired instructions,
///   IPC, allocs, peak RSS, CPU%, hardware energy (`ri_energy_nj`), `zE`, and A/B speedup.
/// - `al-bench cmd [--warmup W] [--rounds N] [--json] -- <cmdA> [cmdB]`
///   Scientifically benchmarks one or two external commands via `posix_spawn` + `wait4(2)` with paired CIs.
/// - `al-bench http --port <P> [-n <N>] [-q <QPS>] [--latency-correction]`
///   `oha`-style HTTP/1.1 loopback load benchmark with HDR tail latencies (`p50..p99.9`) & status breakdown.
mod al.std.bench.cli

use al.std.bench.clock
use al.std.bench.cmd_runner
use al.std.bench.http_load
use al.std.bench.report
use al.std.bench.runner
use al.std.bench.stats
use al.std.bench.stats_compare

native fun write(_ fd: i32, _ buf: Span<u8>, _ len: usize) -> i64

/// Pure-`al` CLI driver for `al-bench` (`self`, `cmd`, `http`).
pub struct AlBenchCLI: Sendable {
    private static fun writeOut(_ data: Span<u8>, len: usize) {
        if len > 0 {
            let _w: i64 = write(1, data, len <= data.count ? len : data.count)
        }
    }

    private static fun println(_ text: Span<u8>) {
        AlBenchCLI.writeOut(text, len: text.count)
        let nl: Span<u8> = "\n"
        AlBenchCLI.writeOut(nl, len: 1)
    }

    private static fun strEq(_ a: Str, _ b: Span<u8>) -> bool {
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

    private static fun parseU64(_ s: Str, fallback: u64) -> u64 {
        var acc: u64 = 0
        var seen: bool = false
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

    private static fun parseArgU64(_ argv: Str, at idx: i32, fallback: u64) -> u64 {
        let s: Str = unsafe { UnsafeRawBuffer.argvAt(argv, at: idx as u64) }
        AlBenchCLI.parseU64(s, fallback: fallback)
    }

    private static fun printUsage() {
        AlBenchCLI.println("al-bench — scientific pure-al benchmarker (time, instr, IPC, allocs, RSS, energy, +-MoE)")
        AlBenchCLI.println("Usage:")
        AlBenchCLI.println("  al-bench self [--rounds N] [--min-ms M] [--cluster p|e] [--json]")
        AlBenchCLI.println("  al-bench cmd  [--warmup W] [--rounds N] [--json] -- <cmdA> [cmdB]")
        AlBenchCLI.println("  al-bench http --port P [-n N] [-q QPS] [--latency-correction]")
    }

    private static fun formatCmdLine(out: inout Span<u8>, label: Span<u8>, _ res: CmdBenchResult) -> usize {
        var c: usize = 0
        c = BenchReport.writeBytes(&out, pos: c, label)
        c = BenchReport.writeBytes(&out, pos: c, ": ")
        c = BenchReport.writeFixed2(&out, pos: c, res.wallMs.median)
        c = BenchReport.writeBytes(&out, pos: c, " +- ")
        c = BenchReport.writeFixed2(&out, pos: c, res.wallMs.marginOfError95)
        c = BenchReport.writeBytes(&out, pos: c, " ms (95% CI [")
        c = BenchReport.writeFixed2(&out, pos: c, res.wallMs.ci95Low)
        c = BenchReport.writeBytes(&out, pos: c, ", ")
        c = BenchReport.writeFixed2(&out, pos: c, res.wallMs.ci95High)
        c = BenchReport.writeBytes(&out, pos: c, "]) | cpu=")
        c = BenchReport.writeFixed2(&out, pos: c, res.cpuMs.median)
        c = BenchReport.writeBytes(&out, pos: c, " ms (")
        c = BenchReport.writeFixed2(&out, pos: c, res.cpuPct.median)
        c = BenchReport.writeBytes(&out, pos: c, "%) | rss=")
        c = BenchReport.writeFixed2(&out, pos: c, res.maxRssKiB.median)
        c = BenchReport.writeBytes(&out, pos: c, " KiB | csw=")
        c = BenchReport.writeFixed2(&out, pos: c, res.contextSwitches.median)
        c = BenchReport.writeBytes(&out, pos: c, " | flt=")
        BenchReport.writeFixed2(&out, pos: c, res.minorFaults.median)
    }

    private static fun formatCmdJson(out: inout Span<u8>, label: Span<u8>, _ res: CmdBenchResult) -> usize {
        var c: usize = 0
        c = BenchReport.writeBytes(&out, pos: c, "{\"name\":\"")
        c = BenchReport.writeBytes(&out, pos: c, label)
        c = BenchReport.writeBytes(&out, pos: c, "\",\"rounds\":")
        c = BenchReport.writeU64(&out, pos: c, res.rounds as u64)
        c = BenchReport.writeBytes(&out, pos: c, ",\"wall_ms_median\":")
        c = BenchReport.writeFixed2(&out, pos: c, res.wallMs.median)
        c = BenchReport.writeBytes(&out, pos: c, ",\"wall_ms_moe95\":")
        c = BenchReport.writeFixed2(&out, pos: c, res.wallMs.marginOfError95)
        c = BenchReport.writeBytes(&out, pos: c, ",\"cpu_ms_median\":")
        c = BenchReport.writeFixed2(&out, pos: c, res.cpuMs.median)
        c = BenchReport.writeBytes(&out, pos: c, ",\"max_rss_kib\":")
        c = BenchReport.writeFixed2(&out, pos: c, res.maxRssKiB.median)
        BenchReport.writeBytes(&out, pos: c, "}")
    }

    private static fun runSelf(argc: i32, argv: Str) -> i32 {
        var rounds: usize = 11
        var minMs: u64 = 20
        var cluster: CpuCluster = CpuCluster.performance
        var jsonOut: bool = false
        var i: i32 = 2
        while i < argc limit 64 {
            let arg: Str = unsafe { UnsafeRawBuffer.argvAt(argv, at: i as u64) }
            if AlBenchCLI.strEq(arg, "--json") {
                jsonOut = true
                i = i +% 1
            } else if AlBenchCLI.strEq(arg, "--rounds") && i +% 1 < argc {
                let v: u64 = AlBenchCLI.parseArgU64(argv, at: i +% 1, fallback: 11)
                rounds = v > 0 ? (v as usize) : 11
                i = i +% 2
            } else if AlBenchCLI.strEq(arg, "--min-ms") && i +% 1 < argc {
                minMs = AlBenchCLI.parseArgU64(argv, at: i +% 1, fallback: 20)
                i = i +% 2
            } else if AlBenchCLI.strEq(arg, "--cluster") && i +% 1 < argc {
                let cv: Str = unsafe { UnsafeRawBuffer.argvAt(argv, at: (i +% 1) as u64) }
                cluster = AlBenchCLI.strEq(cv, "e") ? CpuCluster.efficiency : CpuCluster.performance
                i = i +% 2
            } else {
                i = i +% 1
            }
        }
        let cfg = BenchConfig(
            warmupRounds: 2,
            measureRounds: rounds,
            minRoundNs: minMs *% 1_000_000,
            bootstrapResamples: 1000,
            seed: 0xB34C400020260001,
            cluster: cluster
        )
        let ab: BenchABResult = BenchRunner.compareAB(
            cfg,
            baseline: {
                var x: u64 = 1
                for k in 0..512 {
                    x = (x *% 6364136223846793005) +% ((k as u64) | 1)
                }
                x
            },
            candidate: {
                var x: u64 = 1
                for k in 0..128 {
                    x = (x *% 6364136223846793005) +% ((k as u64) | 1)
                }
                x
            }
        )
        var buf = Span<u8>(capacity: 1024)
        if jsonOut {
            let nA: usize = BenchReport.formatJson(&buf, pos: 0, name: "lcg_512", ab.baseline)
            AlBenchCLI.writeOut(buf, len: nA)
            AlBenchCLI.println("")
            let nB: usize = BenchReport.formatJson(&buf, pos: 0, name: "lcg_128", ab.candidate)
            AlBenchCLI.writeOut(buf, len: nB)
            AlBenchCLI.println("")
            return 0
        }
        let nA: usize = BenchReport.formatSummaryLine(&buf, pos: 0, name: "lcg_512", ab.baseline)
        AlBenchCLI.writeOut(buf, len: nA)
        AlBenchCLI.println("")
        let nB: usize = BenchReport.formatSummaryLine(&buf, pos: 0, name: "lcg_128", ab.candidate)
        AlBenchCLI.writeOut(buf, len: nB)
        AlBenchCLI.println("")
        let nT: usize = BenchReport.formatCompareLine(&buf, pos: 0, label: "time_B/A", ab.timeCompare)
        AlBenchCLI.writeOut(buf, len: nT)
        AlBenchCLI.println("")
        let nI: usize = BenchReport.formatCompareLine(&buf, pos: 0, label: "instr_B/A", ab.instructionsCompare)
        AlBenchCLI.writeOut(buf, len: nI)
        AlBenchCLI.println("")
        let nE: usize = BenchReport.formatCompareLine(&buf, pos: 0, label: "energy_B/A", ab.energyCompare)
        AlBenchCLI.writeOut(buf, len: nE)
        AlBenchCLI.println("")
        0
    }

    private static fun runCmd(argc: i32, argv: Str) -> i32 {
        var warmup: usize = 2
        var rounds: usize = 9
        var jsonOut: bool = false
        var idxA: i32 = -1
        var idxB: i32 = -1
        var afterDash: bool = false
        var i: i32 = 2
        while i < argc limit 64 {
            let arg: Str = unsafe { UnsafeRawBuffer.argvAt(argv, at: i as u64) }
            if !afterDash && AlBenchCLI.strEq(arg, "--") {
                afterDash = true
                i = i +% 1
            } else if !afterDash && AlBenchCLI.strEq(arg, "--json") {
                jsonOut = true
                i = i +% 1
            } else if !afterDash && AlBenchCLI.strEq(arg, "--warmup") && i +% 1 < argc {
                warmup = AlBenchCLI.parseArgU64(argv, at: i +% 1, fallback: 2) as usize
                i = i +% 2
            } else if !afterDash && AlBenchCLI.strEq(arg, "--rounds") && i +% 1 < argc {
                rounds = AlBenchCLI.parseArgU64(argv, at: i +% 1, fallback: 9) as usize
                i = i +% 2
            } else if idxA < 0 {
                idxA = i
                i = i +% 1
            } else if idxB < 0 {
                idxB = i
                i = i +% 1
            } else {
                i = i +% 1
            }
        }
        if idxA < 0 {
            AlBenchCLI.printUsage()
            return 2
        }
        let cmdA: Str = unsafe { UnsafeRawBuffer.argvAt(argv, at: idxA as u64) }
        let cfg = CmdBenchConfig(
            warmupRuns: warmup, measureRuns: rounds, bootstrapResamples: 1000, seed: 0xC3DB34C40001
        )
        var buf = Span<u8>(capacity: 1024)
        if idxB < 0 {
            let res: CmdBenchResult = CmdBenchRunner.run(cfg, cmdA)
            let n: usize = jsonOut
                ? AlBenchCLI.formatCmdJson(&buf, label: "cmd_A", res)
                : AlBenchCLI.formatCmdLine(&buf, label: "cmd_A", res)
            AlBenchCLI.writeOut(buf, len: n)
            AlBenchCLI.println("")
            return res.allSucceeded ? 0 : 1
        }
        let cmdB: Str = unsafe { UnsafeRawBuffer.argvAt(argv, at: idxB as u64) }
        let ab: CmdBenchABResult = CmdBenchRunner.compareAB(cfg, baselineCmd: cmdA, candidateCmd: cmdB)
        let nA: usize = jsonOut
            ? AlBenchCLI.formatCmdJson(&buf, label: "cmd_A", ab.baseline)
            : AlBenchCLI.formatCmdLine(&buf, label: "cmd_A", ab.baseline)
        AlBenchCLI.writeOut(buf, len: nA)
        AlBenchCLI.println("")
        let nB: usize = jsonOut
            ? AlBenchCLI.formatCmdJson(&buf, label: "cmd_B", ab.candidate)
            : AlBenchCLI.formatCmdLine(&buf, label: "cmd_B", ab.candidate)
        AlBenchCLI.writeOut(buf, len: nB)
        AlBenchCLI.println("")
        if !jsonOut {
            let nW: usize = BenchReport.formatCompareLine(&buf, pos: 0, label: "wall_B/A", ab.wallCompare)
            AlBenchCLI.writeOut(buf, len: nW)
            AlBenchCLI.println("")
            let nC: usize = BenchReport.formatCompareLine(&buf, pos: 0, label: "cpu_B/A", ab.cpuCompare)
            AlBenchCLI.writeOut(buf, len: nC)
            AlBenchCLI.println("")
        }
        (ab.baseline.allSucceeded && ab.candidate.allSucceeded) ? 0 : 1
    }

    private static fun runHttp(argc: i32, argv: Str) -> i32 {
        var port: u16 = 8080
        var reqs: usize = 50
        var qps: u64 = 0
        var corr: bool = false
        var i: i32 = 2
        while i < argc limit 64 {
            let arg: Str = unsafe { UnsafeRawBuffer.argvAt(argv, at: i as u64) }
            if AlBenchCLI.strEq(arg, "--port") && i +% 1 < argc {
                port = AlBenchCLI.parseArgU64(argv, at: i +% 1, fallback: 8080) as u16
                i = i +% 2
            } else if AlBenchCLI.strEq(arg, "-n") && i +% 1 < argc {
                reqs = AlBenchCLI.parseArgU64(argv, at: i +% 1, fallback: 50) as usize
                i = i +% 2
            } else if AlBenchCLI.strEq(arg, "-q") && i +% 1 < argc {
                qps = AlBenchCLI.parseArgU64(argv, at: i +% 1, fallback: 0)
                i = i +% 2
            } else if AlBenchCLI.strEq(arg, "--latency-correction") {
                corr = true
                i = i +% 1
            } else {
                i = i +% 1
            }
        }
        let cfg = HttpLoadConfig(port: port, totalRequests: reqs, targetQps: qps, latencyCorrection: corr, seed: 42)
        let req: Span<u8> = "GET / HTTP/1.1\r\nHost: localhost\r\nConnection: close\r\n\r\n"
        let res: HttpLoadResult = HttpLoadBench.runLoopback(cfg, rawRequest: req)
        var buf = Span<u8>(capacity: 512)
        var c: usize = 0
        c = BenchReport.writeBytes(&buf, pos: c, "http: ")
        c = BenchReport.writeFixed2(&buf, pos: c, res.requestsPerSecond)
        c = BenchReport.writeBytes(&buf, pos: c, " req/s | 2xx=")
        c = BenchReport.writeU64(&buf, pos: c, res.status2xx as u64)
        c = BenchReport.writeBytes(&buf, pos: c, " err=")
        c = BenchReport.writeU64(&buf, pos: c, res.errorCount as u64)
        c = BenchReport.writeBytes(&buf, pos: c, " | p50=")
        c = BenchReport.writeU64(&buf, pos: c, res.hdrP50Us)
        c = BenchReport.writeBytes(&buf, pos: c, "us p95=")
        c = BenchReport.writeU64(&buf, pos: c, res.hdrP95Us)
        c = BenchReport.writeBytes(&buf, pos: c, "us p99=")
        c = BenchReport.writeU64(&buf, pos: c, res.hdrP99Us)
        c = BenchReport.writeBytes(&buf, pos: c, "us (med=")
        c = BenchReport.writeFixed2(&buf, pos: c, res.latencyUs.median)
        c = BenchReport.writeBytes(&buf, pos: c, " +- ")
        c = BenchReport.writeFixed2(&buf, pos: c, res.latencyUs.marginOfError95)
        c = BenchReport.writeBytes(&buf, pos: c, " us)")
        AlBenchCLI.writeOut(buf, len: c)
        AlBenchCLI.println("")
        res.errorCount == 0 ? 0 : 1
    }

    /// Dispatches `al-bench` CLI subcommands (`self`, `cmd`, `http`, `help`).
    pub static fun run(argc: i32, argv: Str) -> i32 {
        if argc < 2 {
            AlBenchCLI.printUsage()
            return 0
        }
        let sub: Str = unsafe { UnsafeRawBuffer.argvAt(argv, at: 1) }
        if AlBenchCLI.strEq(sub, "self") {
            return AlBenchCLI.runSelf(argc: argc, argv: argv)
        }
        if AlBenchCLI.strEq(sub, "cmd") {
            return AlBenchCLI.runCmd(argc: argc, argv: argv)
        }
        if AlBenchCLI.strEq(sub, "http") {
            return AlBenchCLI.runHttp(argc: argc, argv: argv)
        }
        AlBenchCLI.printUsage()
        0
    }
}

/// Standalone `al-bench` executable entry point.
pub fun main(argc: i32, argv: Str) -> i32 {
    AlBenchCLI.run(argc: argc, argv: argv)
}
