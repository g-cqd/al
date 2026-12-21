/// Standalone 100% pure-`al` scientific benchmarking CLI (`al-bench`), usable for `al` and external projects.
///
/// Subcommands:
/// - `al-bench self [--rounds N] [--min-ms M] [--cluster p|e] [--compare-clusters] [--json|--md] [--save-baseline F]`
/// - `al-bench cmd  [--warmup W] [--rounds N] [--json] -- <cmdA> [cmdB]`
/// - `al-bench http --port <P> [-n <N>] [-q <QPS>] [--latency-correction] [--chart] [--json]`
/// - `al-bench compare <baseline.json> <current.json> [--max-time-pct N] [--max-instr-pct N] [--max-alloc-pct N]`
mod al.std.bench.cli

use al.std.bench.baseline
use al.std.bench.charts
use al.std.bench.cli_format
use al.std.bench.clock
use al.std.bench.cmd_runner
use al.std.bench.http_load
use al.std.bench.report
use al.std.bench.runner
use al.std.bench.stats_compare

native fun write(_ fd: i32, _ buf: Span<u8>, _ len: usize) -> i64

/// Pure-`al` CLI driver for `al-bench` (`self`, `cmd`, `http`, `compare`).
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

    private static fun printUsage() {
        AlBenchCLI.println("al-bench — scientific pure-al benchmarker (time, instr, IPC, allocs, RSS, energy, +-MoE)")
        AlBenchCLI.println("Usage:")
        AlBenchCLI.println("  al-bench self [--rounds N] [--min-ms M] [--cluster p|e] [--compare-clusters] [--json|--md] [--save-baseline F]")
        AlBenchCLI.println("  al-bench cmd  [--warmup W] [--rounds N] [--json] -- <cmdA> [cmdB]")
        AlBenchCLI.println("  al-bench http --port P [-n N] [-q QPS] [--latency-correction] [--chart] [--json]")
        AlBenchCLI.println("  al-bench compare <baseline.json> <current.json> [--max-time-pct N] [--max-instr-pct N]")
    }

    private static fun printSelfRow(buf: inout Span<u8>, name: Span<u8>, _ res: BenchResult, fmtMode: u64) {
        if fmtMode == 2 {
            AlBenchCLI.writeOut(buf, len: BenchCharts.writeMarkdownRow(&buf, pos: 0, name: name, res))
            return
        }
        let n: usize = fmtMode == 1
            ? BenchReport.formatJson(&buf, pos: 0, name: name, res)
            : BenchReport.formatSummaryLine(&buf, pos: 0, name: name, res)
        AlBenchCLI.writeOut(buf, len: n)
        AlBenchCLI.println("")
    }

    private static fun parseSelfFlag(argv: Str, i: i32, opts: inout Span<u64>) -> i32 {
        let arg: Str = unsafe { UnsafeRawBuffer.argvAt(argv, at: i as u64) }
        if AlBenchCliFormat.strEq(arg, "--json") {
            opts[3] = 1
            return i +% 1
        }
        if AlBenchCliFormat.strEq(arg, "--md") {
            opts[3] = 2
            return i +% 1
        }
        if AlBenchCliFormat.strEq(arg, "--compare-clusters") {
            opts[4] = 1
            return i +% 1
        }
        0
    }

    private static fun parseSelfOne(argc: i32, argv: Str, i: i32, opts: inout Span<u64>) -> i32 {
        let flagNext: i32 = AlBenchCLI.parseSelfFlag(argv: argv, i: i, &opts)
        if flagNext > 0 { return flagNext }
        let arg: Str = unsafe { UnsafeRawBuffer.argvAt(argv, at: i as u64) }
        if i +% 1 >= argc { return i +% 1 }
        if AlBenchCliFormat.strEq(arg, "--rounds") {
            let v: u64 = AlBenchCliFormat.parseArgU64(argv, at: i +% 1, fallback: 11)
            opts[0] = v > 0 ? v : 11
            return i +% 2
        }
        if AlBenchCliFormat.strEq(arg, "--min-ms") {
            opts[1] = AlBenchCliFormat.parseArgU64(argv, at: i +% 1, fallback: 20)
            return i +% 2
        }
        if AlBenchCliFormat.strEq(arg, "--cluster") {
            let cv: Str = unsafe { UnsafeRawBuffer.argvAt(argv, at: (i +% 1) as u64) }
            opts[2] = AlBenchCliFormat.strEq(cv, "e") ? 2 : 1
            return i +% 2
        }
        if AlBenchCliFormat.strEq(arg, "--save-baseline") {
            opts[5] = (i +% 1) as u64
            return i +% 2
        }
        i +% 1
    }

    private static fun parseSelfArgs(argc: i32, argv: Str, opts: inout Span<u64>) {
        opts[0] = 11
        opts[1] = 20
        opts[2] = 1
        opts[3] = 0
        opts[4] = 0
        opts[5] = 0
        var i: i32 = 2
        while i < argc limit 64 {
            i = AlBenchCLI.parseSelfOne(argc: argc, argv: argv, i: i, &opts)
        }
    }

    private static fun runSelfClusters(rounds: usize, minMs: u64, fmtMode: u64) -> i32 {
        let pCfg = BenchConfig(
            warmupRounds: 2, measureRounds: rounds, minRoundNs: minMs *% 1_000_000,
            bootstrapResamples: 1000, seed: 0xB34C400020260001, cluster: CpuCluster.performance
        )
        let eCfg = BenchConfig(
            warmupRounds: 2, measureRounds: rounds, minRoundNs: minMs *% 1_000_000,
            bootstrapResamples: 1000, seed: 0xB34C400020260001, cluster: CpuCluster.efficiency
        )
        let rP: BenchResult = BenchRunner.runKernel(pCfg, kernelId: 0)
        let rE: BenchResult = BenchRunner.runKernel(eCfg, kernelId: 0)
        var buf = Span<u8>(capacity: 1024)
        if fmtMode == 2 {
            AlBenchCLI.writeOut(buf, len: BenchCharts.writeMarkdownHeader(&buf, pos: 0))
        }
        AlBenchCLI.printSelfRow(&buf, name: "lcg_512[P-core]", rP, fmtMode: fmtMode)
        AlBenchCLI.printSelfRow(&buf, name: "lcg_512[E-core]", rE, fmtMode: fmtMode)
        0
    }

    private static fun runSelf(argc: i32, argv: Str) -> i32 {
        var opts = Span<u64>(stack: 6)
        AlBenchCLI.parseSelfArgs(argc: argc, argv: argv, &opts)
        if opts[4] == 1 {
            return AlBenchCLI.runSelfClusters(rounds: opts[0] as usize, minMs: opts[1], fmtMode: opts[3])
        }
        let cluster: CpuCluster = opts[2] == 2 ? CpuCluster.efficiency : CpuCluster.performance
        let fmtMode: u64 = opts[3]
        let cfg = BenchConfig(
            warmupRounds: 2, measureRounds: opts[0] as usize, minRoundNs: opts[1] *% 1_000_000,
            bootstrapResamples: 1000, seed: 0xB34C400020260001, cluster: cluster
        )
        let rA: BenchResult = BenchRunner.runKernel(cfg, kernelId: 0)
        let rB: BenchResult = BenchRunner.runKernel(cfg, kernelId: 1)
        let rAlloc: BenchResult = BenchRunner.runKernel(cfg, kernelId: 2)
        var buf = Span<u8>(capacity: 1024)
        if opts[5] > 0 {
            let savePath: Str = unsafe { UnsafeRawBuffer.argvAt(argv, at: opts[5]) }
            let jLen: usize = BenchReport.formatJson(&buf, pos: 0, name: "lcg_512", rA)
            let _ok: bool = BenchBaseline.writeFile(savePath, buf, len: jLen)
        }
        if fmtMode == 2 {
            AlBenchCLI.writeOut(buf, len: BenchCharts.writeMarkdownHeader(&buf, pos: 0))
        }
        AlBenchCLI.printSelfRow(&buf, name: "lcg_512", rA, fmtMode: fmtMode)
        AlBenchCLI.printSelfRow(&buf, name: "lcg_128", rB, fmtMode: fmtMode)
        AlBenchCLI.printSelfRow(&buf, name: "alloc_256B", rAlloc, fmtMode: fmtMode)
        if fmtMode == 0 {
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
        opts[0] = 2
        opts[1] = 9
        opts[2] = 0
        opts[3] = -1
        opts[4] = -1
        var afterDash = false
        var i: i32 = 2
        while i < argc limit 64 {
            let arg: Str = unsafe { UnsafeRawBuffer.argvAt(argv, at: i as u64) }
            if !afterDash {
                if AlBenchCliFormat.strEq(arg, "--") {
                    afterDash = true
                    i = i +% 1
                    continue
                }
                if AlBenchCliFormat.strEq(arg, "--json") {
                    opts[2] = 1
                    i = i +% 1
                    continue
                }
                if AlBenchCliFormat.strEq(arg, "--warmup") && i +% 1 < argc {
                    opts[0] = AlBenchCliFormat.parseArgU64(argv, at: i +% 1, fallback: 2) as i64
                    i = i +% 2
                    continue
                }
                if AlBenchCliFormat.strEq(arg, "--rounds") && i +% 1 < argc {
                    opts[1] = AlBenchCliFormat.parseArgU64(argv, at: i +% 1, fallback: 9) as i64
                    i = i +% 2
                    continue
                }
            }
            if opts[3] < 0 { opts[3] = i as i64 } else if opts[4] < 0 { opts[4] = i as i64 }
            i = i +% 1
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
            ? AlBenchCliFormat.formatCmdJson(&buf, label: "cmd_A", resA)
            : AlBenchCliFormat.formatCmdLine(&buf, label: "cmd_A", resA)
        AlBenchCLI.writeOut(buf, len: nA)
        AlBenchCLI.println("")
        if opts[4] < 0 { return resA.allSucceeded ? 0 : 1 }
        let cmdB: Str = unsafe { UnsafeRawBuffer.argvAt(argv, at: opts[4] as u64) }
        let resB: CmdBenchResult = CmdBenchRunner.run(cfg, cmdB)
        let nB: usize = jsonOut
            ? AlBenchCliFormat.formatCmdJson(&buf, label: "cmd_B", resB)
            : AlBenchCliFormat.formatCmdLine(&buf, label: "cmd_B", resB)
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

    private static fun parseHttpArgs(argc: i32, argv: Str, opts: inout Span<u64>) {
        opts[0] = 8080
        opts[1] = 50
        opts[2] = 0
        opts[3] = 0
        opts[4] = 0
        opts[5] = 0
        var i: i32 = 2
        while i < argc limit 64 {
            let arg: Str = unsafe { UnsafeRawBuffer.argvAt(argv, at: i as u64) }
            if AlBenchCliFormat.strEq(arg, "--latency-correction") {
                opts[3] = 1
                i = i +% 1
            } else if AlBenchCliFormat.strEq(arg, "--chart") {
                opts[4] = 1
                i = i +% 1
            } else if AlBenchCliFormat.strEq(arg, "--json") {
                opts[5] = 1
                i = i +% 1
            } else if i +% 1 < argc && AlBenchCliFormat.strEq(arg, "--port") {
                opts[0] = AlBenchCliFormat.parseArgU64(argv, at: i +% 1, fallback: 8080)
                i = i +% 2
            } else if i +% 1 < argc && AlBenchCliFormat.strEq(arg, "-n") {
                opts[1] = AlBenchCliFormat.parseArgU64(argv, at: i +% 1, fallback: 50)
                i = i +% 2
            } else if i +% 1 < argc && AlBenchCliFormat.strEq(arg, "-q") {
                opts[2] = AlBenchCliFormat.parseArgU64(argv, at: i +% 1, fallback: 0)
                i = i +% 2
            } else {
                i = i +% 1
            }
        }
    }

    private static fun runHttp(argc: i32, argv: Str) -> i32 {
        var opts = Span<u64>(stack: 6)
        AlBenchCLI.parseHttpArgs(argc: argc, argv: argv, &opts)
        let cfg = HttpLoadConfig(
            port: opts[0] as u16, totalRequests: opts[1] as usize,
            targetQps: opts[2], latencyCorrection: opts[3] == 1, seed: 42
        )
        let req: Span<u8> = "GET / HTTP/1.1\r\nHost: localhost\r\nConnection: close\r\n\r\n"
        var buckets = Span<u64>(capacity: 512)
        let res: HttpLoadResult = HttpLoadBench.runLoopbackInto(cfg, rawRequest: req, &buckets)
        var buf = Span<u8>(capacity: 2048)
        if opts[5] == 1 {
            AlBenchCLI.writeOut(buf, len: AlBenchCliFormat.formatHttpJson(&buf, res))
            AlBenchCLI.println("")
            return res.errorCount == 0 ? 0 : 1
        }
        AlBenchCLI.writeOut(buf, len: AlBenchCliFormat.formatHttpLine(&buf, res))
        AlBenchCLI.println("")
        if opts[4] == 1 {
            AlBenchCLI.println("HDR Latency Distribution (us):")
            AlBenchCLI.writeOut(buf, len: BenchCharts.writeHdrBarChart(&buf, pos: 0, buckets, barWidth: 32, maxRows: 16))
        }
        res.errorCount == 0 ? 0 : 1
    }

    private static fun parseCompareThresholds(argc: i32, argv: Str, outThr: inout Span<f64>) {
        outThr[0] = 5.0
        outThr[1] = 2.0
        outThr[2] = 0.0
        outThr[3] = 10.0
        var i: i32 = 4
        while i +% 1 < argc limit 32 {
            let arg: Str = unsafe { UnsafeRawBuffer.argvAt(argv, at: i as u64) }
            if AlBenchCliFormat.strEq(arg, "--max-time-pct") {
                outThr[0] = AlBenchCliFormat.parseArgU64(argv, at: i +% 1, fallback: 5) as f64
                i = i +% 2
            } else if AlBenchCliFormat.strEq(arg, "--max-instr-pct") {
                outThr[1] = AlBenchCliFormat.parseArgU64(argv, at: i +% 1, fallback: 2) as f64
                i = i +% 2
            } else if AlBenchCliFormat.strEq(arg, "--max-alloc-pct") {
                outThr[2] = AlBenchCliFormat.parseArgU64(argv, at: i +% 1, fallback: 0) as f64
                i = i +% 2
            } else if AlBenchCliFormat.strEq(arg, "--max-energy-pct") {
                outThr[3] = AlBenchCliFormat.parseArgU64(argv, at: i +% 1, fallback: 10) as f64
                i = i +% 2
            } else {
                i = i +% 1
            }
        }
    }

    private static fun runCompare(argc: i32, argv: Str) -> i32 {
        if argc < 4 {
            AlBenchCLI.printUsage()
            return 2
        }
        let basePath: Str = unsafe { UnsafeRawBuffer.argvAt(argv, at: 2) }
        let currPath: Str = unsafe { UnsafeRawBuffer.argvAt(argv, at: 3) }
        var thrBuf = Span<f64>(stack: 4)
        AlBenchCLI.parseCompareThresholds(argc: argc, argv: argv, &thrBuf)
        var bBuf = Span<u8>(capacity: 4096)
        var cBuf = Span<u8>(capacity: 4096)
        let bRec: BaselineRecord = BenchBaseline.parseRecord(bBuf, len: BenchBaseline.readFile(basePath, &bBuf))
        let cRec: BaselineRecord = BenchBaseline.parseRecord(cBuf, len: BenchBaseline.readFile(currPath, &cBuf))
        if !bRec.valid || !cRec.valid {
            AlBenchCLI.println("al-bench compare: invalid or unreadable baseline JSON")
            return 2
        }
        let thr = RegressionThresholds(
            maxTimePct: thrBuf[0], maxInstrPct: thrBuf[1], maxAllocPct: thrBuf[2], maxEnergyPct: thrBuf[3]
        )
        let diff: BaselineDiff = BenchBaseline.evaluate(baseline: bRec, candidate: cRec, thresholds: thr)
        var out = Span<u8>(capacity: 512)
        AlBenchCLI.writeOut(out, len: BenchBaseline.formatDiffLine(&out, pos: 0, diff))
        AlBenchCLI.println("")
        diff.passed ? 0 : 1
    }

    /// Dispatches `al-bench` CLI subcommands (`self`, `cmd`, `http`, `compare`, `help`).
    pub static fun run(argc: i32, argv: Str) -> i32 {
        if argc < 2 {
            AlBenchCLI.printUsage()
            return 0
        }
        let sub: Str = unsafe { UnsafeRawBuffer.argvAt(argv, at: 1) }
        if AlBenchCliFormat.strEq(sub, "self") { return AlBenchCLI.runSelf(argc: argc, argv: argv) }
        if AlBenchCliFormat.strEq(sub, "cmd") { return AlBenchCLI.runCmd(argc: argc, argv: argv) }
        if AlBenchCliFormat.strEq(sub, "http") { return AlBenchCLI.runHttp(argc: argc, argv: argv) }
        if AlBenchCliFormat.strEq(sub, "compare") { return AlBenchCLI.runCompare(argc: argc, argv: argv) }
        AlBenchCLI.printUsage()
        0
    }
}

/// Standalone `al-bench` executable entry point.
pub fun main(argc: i32, argv: Str) -> i32 {
    AlBenchCLI.run(argc: argc, argv: argv)
}
