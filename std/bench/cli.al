/// Standalone 100% pure-`al` scientific benchmarking CLI (`al-bench`), usable for `al` and external projects.
///
/// Subcommands:
/// - `al-bench self [--rounds N] [--min-ms M] [--cluster p|e] [--json]`
///   Live hardware benchmark (`lcg_512`, `lcg_128`, `alloc_256B`) reporting median ± MoE95, 95% CI,
///   retired instructions, IPC, live `@__al_bench_alloc_stat` allocs/bytes, peak RSS, CPU%, energy (`zE`), and A/B.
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
        BenchReport.writeFixed2(&out, pos: c, res.minorFaultsMedian)
    }

    private static fun formatCmdJson(out: inout Span<u8>, label: Span<u8>, _ res: CmdBenchResult) -> usize {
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
        BenchReport.writeBytes(&out, pos: c, "}")
    }

    private static fun printSelfRow(
        buf: inout Span<u8>,
        name: Span<u8>,
        _ res: BenchResult,
        jsonOut: bool
    ) {
        let n: usize = jsonOut
            ? BenchReport.formatJson(&buf, pos: 0, name: name, res)
            : BenchReport.formatSummaryLine(&buf, pos: 0, name: name, res)
        AlBenchCLI.writeOut(buf, len: n)
        AlBenchCLI.println("")
    }

    private static fun parseSelfArgs(argc: i32, argv: Str, opts: inout Span<u64>) {
        // opts: [0]=rounds, [1]=minMs, [2]=cluster(1=P,2=E), [3]=json(0/1)
        opts[0] = 11
        opts[1] = 20
        opts[2] = 1
        opts[3] = 0
        var i: i32 = 2
        while i < argc limit 64 {
            let arg: Str = unsafe { UnsafeRawBuffer.argvAt(argv, at: i as u64) }
            if AlBenchCLI.strEq(arg, "--json") {
                opts[3] = 1
                i = i +% 1
            } else if AlBenchCLI.strEq(arg, "--rounds") && i +% 1 < argc {
                let v: u64 = AlBenchCLI.parseArgU64(argv, at: i +% 1, fallback: 11)
                opts[0] = v > 0 ? v : 11
                i = i +% 2
            } else if AlBenchCLI.strEq(arg, "--min-ms") && i +% 1 < argc {
                opts[1] = AlBenchCLI.parseArgU64(argv, at: i +% 1, fallback: 20)
                i = i +% 2
            } else if AlBenchCLI.strEq(arg, "--cluster") && i +% 1 < argc {
                let cv: Str = unsafe { UnsafeRawBuffer.argvAt(argv, at: (i +% 1) as u64) }
                opts[2] = AlBenchCLI.strEq(cv, "e") ? 2 : 1
                i = i +% 2
            } else {
                i = i +% 1
            }
        }
    }

    private static fun runSelf(argc: i32, argv: Str) -> i32 {
        var opts = Span<u64>(stack: 4)
        AlBenchCLI.parseSelfArgs(argc: argc, argv: argv, &opts)
        let cluster: CpuCluster = opts[2] == 2 ? CpuCluster.efficiency : CpuCluster.performance
        let jsonOut: bool = opts[3] == 1
        let cfg = BenchConfig(
            warmupRounds: 2, measureRounds: opts[0] as usize, minRoundNs: opts[1] *% 1_000_000,
            bootstrapResamples: 1000, seed: 0xB34C400020260001, cluster: cluster
        )
        let rA: BenchResult = BenchRunner.runKernel(cfg, kernelId: 0)
        let rB: BenchResult = BenchRunner.runKernel(cfg, kernelId: 1)
        let rAlloc: BenchResult = BenchRunner.runKernel(cfg, kernelId: 2)
        var buf = Span<u8>(capacity: 1024)
        AlBenchCLI.printSelfRow(&buf, name: "lcg_512", rA, jsonOut: jsonOut)
        AlBenchCLI.printSelfRow(&buf, name: "lcg_128", rB, jsonOut: jsonOut)
        AlBenchCLI.printSelfRow(&buf, name: "alloc_256B", rAlloc, jsonOut: jsonOut)
        if !jsonOut {
            let cT: PairedComparison = BenchRunner.compareKernelsMetric(
                cfg, baseKernel: 0, candKernel: 1, itA: rA.iterationsPerRound, itB: rB.iterationsPerRound, metricIndex: 0
            )
            let cI: PairedComparison = BenchRunner.compareKernelsMetric(
                cfg, baseKernel: 0, candKernel: 1, itA: rA.iterationsPerRound, itB: rB.iterationsPerRound, metricIndex: 1
            )
            let cE: PairedComparison = BenchRunner.compareKernelsMetric(
                cfg, baseKernel: 0, candKernel: 1, itA: rA.iterationsPerRound, itB: rB.iterationsPerRound, metricIndex: 2
            )
            AlBenchCLI.writeOut(buf, len: BenchReport.formatCompareLine(&buf, pos: 0, label: "time_B/A", cT))
            AlBenchCLI.println("")
            AlBenchCLI.writeOut(buf, len: BenchReport.formatCompareLine(&buf, pos: 0, label: "instr_B/A", cI))
            AlBenchCLI.println("")
            AlBenchCLI.writeOut(buf, len: BenchReport.formatCompareLine(&buf, pos: 0, label: "energy_B/A", cE))
            AlBenchCLI.println("")
        }
        0
    }

    private static fun parseCmdArgs(argc: i32, argv: Str, opts: inout Span<i64>) {
        // opts: [0]=warmup, [1]=rounds, [2]=json, [3]=idxA, [4]=idxB
        opts[0] = 2
        opts[1] = 9
        opts[2] = 0
        opts[3] = -1
        opts[4] = -1
        var afterDash: bool = false
        var i: i32 = 2
        while i < argc limit 64 {
            let arg: Str = unsafe { UnsafeRawBuffer.argvAt(argv, at: i as u64) }
            if !afterDash {
                if AlBenchCLI.strEq(arg, "--") {
                    afterDash = true
                    i = i +% 1
                    continue
                }
                if AlBenchCLI.strEq(arg, "--json") {
                    opts[2] = 1
                    i = i +% 1
                    continue
                }
                if AlBenchCLI.strEq(arg, "--warmup") && i +% 1 < argc {
                    opts[0] = AlBenchCLI.parseArgU64(argv, at: i +% 1, fallback: 2) as i64
                    i = i +% 2
                    continue
                }
                if AlBenchCLI.strEq(arg, "--rounds") && i +% 1 < argc {
                    opts[1] = AlBenchCLI.parseArgU64(argv, at: i +% 1, fallback: 9) as i64
                    i = i +% 2
                    continue
                }
            }
            if opts[3] < 0 {
                opts[3] = i as i64
            } else if opts[4] < 0 {
                opts[4] = i as i64
            }
            i = i +% 1
        }
    }

    private static fun parseHttpArgs(argc: i32, argv: Str, opts: inout Span<u64>) {
        // opts: [0]=port, [1]=reqs, [2]=qps, [3]=latencyCorrection
        opts[0] = 8080
        opts[1] = 50
        opts[2] = 0
        opts[3] = 0
        var i: i32 = 2
        while i < argc limit 64 {
            let arg: Str = unsafe { UnsafeRawBuffer.argvAt(argv, at: i as u64) }
            if AlBenchCLI.strEq(arg, "--port") && i +% 1 < argc {
                opts[0] = AlBenchCLI.parseArgU64(argv, at: i +% 1, fallback: 8080)
                i = i +% 2
            } else if AlBenchCLI.strEq(arg, "-n") && i +% 1 < argc {
                opts[1] = AlBenchCLI.parseArgU64(argv, at: i +% 1, fallback: 50)
                i = i +% 2
            } else if AlBenchCLI.strEq(arg, "-q") && i +% 1 < argc {
                opts[2] = AlBenchCLI.parseArgU64(argv, at: i +% 1, fallback: 0)
                i = i +% 2
            } else if AlBenchCLI.strEq(arg, "--latency-correction") {
                opts[3] = 1
                i = i +% 1
            } else {
                i = i +% 1
            }
        }
    }

    private static fun runCmd(argc: i32, argv: Str) -> i32 {
        var opts = Span<i64>(stack: 5)
        AlBenchCLI.parseCmdArgs(argc: argc, argv: argv, &opts)
        if opts[3] < 0 {
            AlBenchCLI.printUsage()
            return 2
        }
        let jsonOut: bool = opts[2] == 1
        let cmdA: Str = unsafe { UnsafeRawBuffer.argvAt(argv, at: opts[3] as u64) }
        let cfg = CmdBenchConfig(
            warmupRuns: opts[0] as usize, measureRuns: opts[1] as usize,
            bootstrapResamples: 1000, seed: 0xC3DB34C40001
        )
        var buf = Span<u8>(capacity: 1024)
        let resA: CmdBenchResult = CmdBenchRunner.run(cfg, cmdA)
        let nA: usize = jsonOut
            ? AlBenchCLI.formatCmdJson(&buf, label: "cmd_A", resA)
            : AlBenchCLI.formatCmdLine(&buf, label: "cmd_A", resA)
        AlBenchCLI.writeOut(buf, len: nA)
        AlBenchCLI.println("")
        if opts[4] < 0 {
            return resA.allSucceeded ? 0 : 1
        }
        let cmdB: Str = unsafe { UnsafeRawBuffer.argvAt(argv, at: opts[4] as u64) }
        let resB: CmdBenchResult = CmdBenchRunner.run(cfg, cmdB)
        let nB: usize = jsonOut
            ? AlBenchCLI.formatCmdJson(&buf, label: "cmd_B", resB)
            : AlBenchCLI.formatCmdLine(&buf, label: "cmd_B", resB)
        AlBenchCLI.writeOut(buf, len: nB)
        AlBenchCLI.println("")
        if !jsonOut {
            let cmpW: PairedComparison = CmdBenchRunner.comparePaired(cfg, baselineCmd: cmdA, candidateCmd: cmdB, useCpu: false)
            let cmpC: PairedComparison = CmdBenchRunner.comparePaired(cfg, baselineCmd: cmdA, candidateCmd: cmdB, useCpu: true)
            AlBenchCLI.writeOut(buf, len: BenchReport.formatCompareLine(&buf, pos: 0, label: "wall_B/A", cmpW))
            AlBenchCLI.println("")
            AlBenchCLI.writeOut(buf, len: BenchReport.formatCompareLine(&buf, pos: 0, label: "cpu_B/A", cmpC))
            AlBenchCLI.println("")
        }
        (resA.allSucceeded && resB.allSucceeded) ? 0 : 1
    }

    private static fun runHttp(argc: i32, argv: Str) -> i32 {
        var opts = Span<u64>(stack: 4)
        AlBenchCLI.parseHttpArgs(argc: argc, argv: argv, &opts)
        let cfg = HttpLoadConfig(
            port: opts[0] as u16, totalRequests: opts[1] as usize,
            targetQps: opts[2], latencyCorrection: opts[3] == 1, seed: 42
        )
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
        c = BenchReport.writeFixed2(&buf, pos: c, res.latencyMedianUs)
        c = BenchReport.writeBytes(&buf, pos: c, " +- ")
        c = BenchReport.writeFixed2(&buf, pos: c, res.latencyMoE95Us)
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
