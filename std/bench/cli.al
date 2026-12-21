/// Standalone 100% pure-`al` scientific benchmarking CLI (`al-bench`), usable for `al` and external projects.
///
/// Subcommands:
/// - `al-bench self [--rounds N] [--min-ms M] [--cluster p|e] [--compare-clusters] [--json|--md] [--save-baseline PATH]`
/// - `al-bench cmd  [--warmup W] [--rounds N] [--json] -- <cmdA> [cmdB]`
/// - `al-bench http --port <P> [-n <N>] [-q <QPS>] [--latency-correction]`
/// - `al-bench compare <baseline.json> <current.json> [--max-time-pct N] [--max-instr-pct N] [--max-alloc-pct N]`
mod al.std.bench.cli

use al.std.bench.baseline
use al.std.bench.charts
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

    private static fun strEq(_ a: Str, _ b: Span<u8>) -> bool {
        var i: usize = 0
        while i < b.count limit 256 {
            let ch: u8 = unsafe { UnsafeRawBuffer.stringByte(a, at: i as u64) }
            if ch != b[i] { return false }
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
            if ch == 0 { break }
            if ch < 48 || ch > 57 { return fallback }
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
        AlBenchCLI.println("  al-bench self [--rounds N] [--min-ms M] [--cluster p|e] [--compare-clusters] [--json|--md] [--save-baseline F]")
        AlBenchCLI.println("  al-bench cmd  [--warmup W] [--rounds N] [--json] -- <cmdA> [cmdB]")
        AlBenchCLI.println("  al-bench http --port P [-n N] [-q QPS] [--latency-correction]")
        AlBenchCLI.println("  al-bench compare <baseline.json> <current.json> [--max-time-pct N] [--max-instr-pct N]")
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

    private static fun printSelfRow(buf: inout Span<u8>, name: Span<u8>, _ res: BenchResult, fmtMode: u64) {
        if fmtMode == 2 {
            let n: usize = BenchCharts.writeMarkdownRow(&buf, pos: 0, name: name, res)
            AlBenchCLI.writeOut(buf, len: n)
            return
        }
        let n: usize = fmtMode == 1
            ? BenchReport.formatJson(&buf, pos: 0, name: name, res)
            : BenchReport.formatSummaryLine(&buf, pos: 0, name: name, res)
        AlBenchCLI.writeOut(buf, len: n)
        AlBenchCLI.println("")
    }

    private static fun parseSelfFlag(argc: i32, argv: Str, i: i32, opts: inout Span<u64>) -> i32 {
        let arg: Str = unsafe { UnsafeRawBuffer.argvAt(argv, at: i as u64) }
        if AlBenchCLI.strEq(arg, "--json") {
            opts[3] = 1
            return i +% 1
        }
        if AlBenchCLI.strEq(arg, "--md") {
            opts[3] = 2
            return i +% 1
        }
        if AlBenchCLI.strEq(arg, "--compare-clusters") {
            opts[4] = 1
            return i +% 1
        }
        0
    }

    private static fun parseSelfOne(argc: i32, argv: Str, i: i32, opts: inout Span<u64>) -> i32 {
        let flagNext: i32 = AlBenchCLI.parseSelfFlag(argc: argc, argv: argv, i: i, &opts)
        if flagNext > 0 { return flagNext }
        let arg: Str = unsafe { UnsafeRawBuffer.argvAt(argv, at: i as u64) }
        if i +% 1 >= argc { return i +% 1 }
        if AlBenchCLI.strEq(arg, "--rounds") {
            let v: u64 = AlBenchCLI.parseArgU64(argv, at: i +% 1, fallback: 11)
            opts[0] = v > 0 ? v : 11
            return i +% 2
        }
        if AlBenchCLI.strEq(arg, "--min-ms") {
            opts[1] = AlBenchCLI.parseArgU64(argv, at: i +% 1, fallback: 20)
            return i +% 2
        }
        if AlBenchCLI.strEq(arg, "--cluster") {
            let cv: Str = unsafe { UnsafeRawBuffer.argvAt(argv, at: (i +% 1) as u64) }
            opts[2] = AlBenchCLI.strEq(cv, "e") ? 2 : 1
            return i +% 2
        }
        if AlBenchCLI.strEq(arg, "--save-baseline") {
            opts[5] = (i +% 1) as u64
            return i +% 2
        }
        i +% 1
    }

    private static fun parseSelfArgs(argc: i32, argv: Str, opts: inout Span<u64>) {
        // opts: [0]=rounds, [1]=minMs, [2]=cluster(1=P,2=E), [3]=fmt(0=txt,1=json,2=md), [4]=cmpClusters, [5]=saveIdx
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
            ? AlBenchCLI.formatCmdJson(&buf, label: "cmd_A", resA)
            : AlBenchCLI.formatCmdLine(&buf, label: "cmd_A", resA)
        AlBenchCLI.writeOut(buf, len: nA)
        AlBenchCLI.println("")
        if opts[4] < 0 { return resA.allSucceeded ? 0 : 1 }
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

    private static fun parseHttpArgs(argc: i32, argv: Str, opts: inout Span<u64>) {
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
            }
            else if AlBenchCLI.strEq(arg, "-n") && i +% 1 < argc {
                opts[1] = AlBenchCLI.parseArgU64(argv, at: i +% 1, fallback: 50)
                i = i +% 2
            }
            else if AlBenchCLI.strEq(arg, "-q") && i +% 1 < argc {
                opts[2] = AlBenchCLI.parseArgU64(argv, at: i +% 1, fallback: 0)
                i = i +% 2
            }
            else if AlBenchCLI.strEq(arg, "--latency-correction") {
                opts[3] = 1
                i = i +% 1
            }
            else { i = i +% 1 }
        }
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

    private static fun parseCompareThresholds(argc: i32, argv: Str, outThr: inout Span<f64>) {
        outThr[0] = 5.0
        outThr[1] = 2.0
        outThr[2] = 0.0
        outThr[3] = 10.0
        var i: i32 = 4
        while i +% 1 < argc limit 32 {
            let arg: Str = unsafe { UnsafeRawBuffer.argvAt(argv, at: i as u64) }
            if AlBenchCLI.strEq(arg, "--max-time-pct") {
                outThr[0] = AlBenchCLI.parseArgU64(argv, at: i +% 1, fallback: 5) as f64
                i = i +% 2
            } else if AlBenchCLI.strEq(arg, "--max-instr-pct") {
                outThr[1] = AlBenchCLI.parseArgU64(argv, at: i +% 1, fallback: 2) as f64
                i = i +% 2
            } else if AlBenchCLI.strEq(arg, "--max-alloc-pct") {
                outThr[2] = AlBenchCLI.parseArgU64(argv, at: i +% 1, fallback: 0) as f64
                i = i +% 2
            } else if AlBenchCLI.strEq(arg, "--max-energy-pct") {
                outThr[3] = AlBenchCLI.parseArgU64(argv, at: i +% 1, fallback: 10) as f64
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
        let bLen: usize = BenchBaseline.readFile(basePath, &bBuf)
        let cLen: usize = BenchBaseline.readFile(currPath, &cBuf)
        let bRec: BaselineRecord = BenchBaseline.parseRecord(bBuf, len: bLen)
        let cRec: BaselineRecord = BenchBaseline.parseRecord(cBuf, len: cLen)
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
        if AlBenchCLI.strEq(sub, "self") { return AlBenchCLI.runSelf(argc: argc, argv: argv) }
        if AlBenchCLI.strEq(sub, "cmd") { return AlBenchCLI.runCmd(argc: argc, argv: argv) }
        if AlBenchCLI.strEq(sub, "http") { return AlBenchCLI.runHttp(argc: argc, argv: argv) }
        if AlBenchCLI.strEq(sub, "compare") { return AlBenchCLI.runCompare(argc: argc, argv: argv) }
        AlBenchCLI.printUsage()
        0
    }
}

/// Standalone `al-bench` executable entry point.
pub fun main(argc: i32, argv: Str) -> i32 {
    AlBenchCLI.run(argc: argc, argv: argv)
}
