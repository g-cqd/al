/// Standalone 100% `al` scientific benchmarking CLI (`al-bench`), dogfooding `std/io/stdio` (`Console`),
/// `std/text/substring` (`Substring`), and `std/cli` (`ArgCursor`, `CommandConfiguration`, `CommandHelp`,
/// `CLIDiagnostics`) — zero raw `native fun write`, zero `UnsafeRawBuffer.stringByte`, zero `argvAt`!
///
/// ```al
/// var argv: Span<u64> = ["al-bench" as u64, "--version" as u64]
/// AlBenchCLI.run(argc: 2, argv: argv.rawPtr as Str) == 0
/// ```
proven mod al.std.bench.cli

use al.std.bench.baseline
use al.std.bench.charts
use al.std.bench.cli_format
use al.std.bench.cli_matrix
use al.std.bench.clock
use al.std.bench.cmd_runner
use al.std.bench.http_load
use al.std.bench.report
use al.std.bench.runner
use al.std.bench.stats_compare
use al.std.cli.args
use al.std.cli.command
use al.std.io.stdio
use al.std.text.substring
use al.std.text.text_stream

/// `al` CLI driver for `al-bench` (`self`, `cmd`, `matrix`, `watch`, `http`, `compare`, `--version`, `--generate-completion`).
pub struct AlBenchCLI: Sendable {
    private static fun config() -> CommandConfiguration {
        CommandConfiguration(
            commandName: "al-bench",
            abstract: "Scientific al benchmarker (N-way matrix, time +- MoE, HW energy mJ/mW, instr, IPC, phys_footprint, live app watch)",
            version: "0.4.0",
            usage: "al-bench <subcommand> [options]"
        )
    }

    private static fun printHelp()
    spec { effects io.stdio } {
        CommandHelp.printHeader(AlBenchCLI.config())
        CommandHelp.printSection("SUBCOMMANDS")
        CommandHelp.printRow("self", help: "Run live Apple Silicon microbenchmark showcase (time, instr, IPC, allocs, energy)")
        CommandHelp.printRow("cmd", help: "Benchmark 1..32 commands (--cmd 'Name:cmd', -i/--interleaved, --sort, --chart, --prepare, --md/--json/--csv, --export-*, --fail-regression)")
        CommandHelp.printRow("matrix", help: "Alias for N-way ranked multi-command matrix (paired 95% CI, HW energy + IPC + phys_footprint)")
        CommandHelp.printRow("watch", help: "Profile live running apps/daemons (--duration S --pid PID:Name --md|--json: mW, wakeups/s, phys_footprint)")
        CommandHelp.printRow("http", help: "Run oha-style HTTP/1.1 load benchmark with HDR percentiles & --chart")
        CommandHelp.printRow("compare", help: "Evaluate saved JSON baselines against CI regression thresholds")
        CommandHelp.printSection("OPTIONS")
        CommandHelp.printRow("-h, --help", help: "Show this help message")
        CommandHelp.printRow("--version", help: "Show al-bench version")
        CommandHelp.printRow("--generate-completion", help: "Emit zsh or bash completion script (`zsh` | `bash`)")
    }

    private static fun printSelfRow(buf: inout Span<u8>, name: Span<u8>, _ res: BenchResult, fmtMode: u64)
    spec { effects io.stdio } {
        if fmtMode == 2 {
            let _w: bool = IO.writeStdout(buf, len: BenchCharts.writeMarkdownRow(&buf, pos: 0, name: name, res))
            return
        }
        var sink = TextSpanSink(buffer: buf)
        if fmtMode == 1 { _ = BenchReport.writeJson(to: &sink, name: name, res) }
        else { _ = BenchReport.writeSummaryLine(to: &sink, name: name, res) }
        let _w: bool = IO.writeStdout(buf, len: sink.count)
        IO.println("")
    }

    private static fun runSelfClusters(rounds: usize, minMs: u64, fmtMode: u64) -> i32
    spec { effects io.stdio } {
        let pCfg = BenchConfig(
            warmupRounds: 2, measureRounds: rounds, minRoundNs: minMs *% 1_000_000,
            bootstrapResamples: 1000, seed: 0xB34C400020260001, cluster: .performance
        )
        let eCfg = BenchConfig(
            warmupRounds: 2, measureRounds: rounds, minRoundNs: minMs *% 1_000_000,
            bootstrapResamples: 1000, seed: 0xB34C400020260001, cluster: .efficiency
        )
        let rP: BenchResult = BenchRunner.runKernel(pCfg, kernelId: 0)
        let rE: BenchResult = BenchRunner.runKernel(eCfg, kernelId: 0)
        var buf = Span<u8>(capacity: 1024)
        if fmtMode == 2 {
            let _h: bool = IO.writeStdout(buf, len: BenchCharts.writeMarkdownHeader(&buf, pos: 0))
        }
        AlBenchCLI.printSelfRow(&buf, name: "lcg_512[P-core]", rP, fmtMode: fmtMode)
        AlBenchCLI.printSelfRow(&buf, name: "lcg_512[E-core]", rE, fmtMode: fmtMode)
        0
    }

    private static fun parseSelfCursor(cur: inout ArgCursor, opts: inout Span<u64>) {
        // opts: [0]=rounds, [1]=minMs, [2]=cluster(1=P,2=E), [3]=fmt(0=txt,1=json,2=md), [4]=cmpClusters, [5]=saveIdx
        opts[0] = 11
        opts[1] = 20
        opts[2] = 1
        opts[3] = 0
        opts[4] = 0
        opts[5] = 0
        var tmp = Span<u64>(stack: 1)
        var hit = Span<u8>(stack: 1)
        while !cur.isAtEnd limit 64 {
            if cur.matchFlag("--json", short: "") {
                opts[3] = 1
            } else if cur.matchFlag("--md", short: "") {
                opts[3] = 2
            } else if cur.matchFlag("--compare-clusters", short: "") {
                opts[4] = 1
            } else if cur.matchU64Option("--rounds", short: "-r", fallback: 11, &tmp) {
                opts[0] = tmp[0] > 0 ? tmp[0] : 11
            } else if cur.matchU64Option("--min-ms", short: "", fallback: 20, &tmp) {
                opts[1] = tmp[0]
            } else if cur.matchFlag("--save-baseline", short: "") {
                if !cur.isAtEnd {
                    opts[5] = cur.index as u64
                    let _v: Substring = cur.next()
                }
            } else {
                let cVal: Substring = cur.matchOption("--cluster", short: "", &hit)
                if hit[0] != 0 {
                    opts[2] = (cVal == "e" || cVal == "E") ? 2 : 1
                } else {
                    let _skip: Substring = cur.next()
                }
            }
        }
    }

    private static fun runSelf(cur: inout ArgCursor) -> i32
    spec { effects io.fs, io.stdio } {
        var opts = Span<u64>(stack: 6)
        AlBenchCLI.parseSelfCursor(&cur, &opts)
        if opts[4] == 1 {
            return AlBenchCLI.runSelfClusters(rounds: opts[0] as usize, minMs: opts[1], fmtMode: opts[3])
        }
        let cluster: CpuCluster = opts[2] == 2 ? .efficiency : .performance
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
            var jSink = TextSpanSink(buffer: buf)
            _ = BenchReport.writeJson(to: &jSink, name: "lcg_512", rA)
            let _ok: bool = BenchBaseline.writeFile(cur.rawAt(opts[5] as i32), buf, len: jSink.count)
        }
        if fmtMode == 2 {
            let _h: bool = IO.writeStdout(buf, len: BenchCharts.writeMarkdownHeader(&buf, pos: 0))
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
            var sT = TextSpanSink(buffer: buf)
            _ = BenchReport.writeCompareLine(to: &sT, label: "time_B/A", cT)
            let _t: bool = IO.writeStdout(buf, len: sT.count)
            IO.println("")
            var sI = TextSpanSink(buffer: buf)
            _ = BenchReport.writeCompareLine(to: &sI, label: "instr_B/A", cI)
            let _i: bool = IO.writeStdout(buf, len: sI.count)
            IO.println("")
            var sE = TextSpanSink(buffer: buf)
            _ = BenchReport.writeCompareLine(to: &sE, label: "energy_B/A", cE)
            let _e: bool = IO.writeStdout(buf, len: sE.count)
            IO.println("")
        }
        0
    }

    private static fun runCmd(cur: inout ArgCursor) -> i32
    spec { effects io.fs, io.stdio, io.process } {
        AlBenchCliMatrix.runCmdOrMatrix(&cur)
    }

    private static fun parseHttpCursor(cur: inout ArgCursor, opts: inout Span<u64>) {
        opts[0] = 8080
        opts[1] = 50
        opts[2] = 0
        opts[3] = 0
        opts[4] = 0
        opts[5] = 0
        var tmp = Span<u64>(stack: 1)
        while !cur.isAtEnd limit 64 {
            if cur.matchFlag("--latency-correction", short: "") {
                opts[3] = 1
            } else if cur.matchFlag("--chart", short: "") {
                opts[4] = 1
            } else if cur.matchFlag("--json", short: "") {
                opts[5] = 1
            } else if cur.matchU64Option("--port", short: "-p", fallback: 8080, &tmp) {
                opts[0] = tmp[0]
            } else if cur.matchU64Option("--requests", short: "-n", fallback: 50, &tmp) {
                opts[1] = tmp[0]
            } else if cur.matchU64Option("--qps", short: "-q", fallback: 0, &tmp) {
                opts[2] = tmp[0]
            } else {
                let _skip: Substring = cur.next()
            }
        }
    }

    private static fun runHttp(cur: inout ArgCursor) -> i32
    spec { effects io.net, io.stdio } {
        var opts = Span<u64>(stack: 6)
        AlBenchCLI.parseHttpCursor(&cur, &opts)
        let cfg = HttpLoadConfig(
            port: opts[0] as u16, totalRequests: opts[1] as usize,
            targetQps: opts[2], latencyCorrection: opts[3] == 1, seed: 42
        )
        let req: Span<u8> = "GET / HTTP/1.1\r\nHost: localhost\r\nConnection: close\r\n\r\n"
        var buckets = Span<u64>(capacity: 512)
        let res: HttpLoadResult = HttpLoadBench.runLoopbackInto(cfg, rawRequest: req, &buckets)
        var buf = Span<u8>(capacity: 2048)
        var sink = TextSpanSink(buffer: buf)
        if opts[5] == 1 {
            _ = AlBenchCliFormat.writeHttpJson(to: &sink, res)
            let _wj: bool = IO.writeStdout(buf, len: sink.count)
            IO.println("")
            return res.errorCount == 0 ? 0 : 1
        }
        _ = AlBenchCliFormat.writeHttpLine(to: &sink, res)
        let _wl: bool = IO.writeStdout(buf, len: sink.count)
        IO.println("")
        if opts[4] == 1 {
            IO.println("HDR Latency Distribution (us):")
            let _wc: bool = IO.writeStdout(buf, len: BenchCharts.writeHdrBarChart(&buf, pos: 0, buckets, barWidth: 32, maxRows: 16))
        }
        res.errorCount == 0 ? 0 : 1
    }

    private static fun runCompare(cur: inout ArgCursor) -> i32
    spec { effects io.fs, io.stdio } {
        if cur.remainingCount < 2 {
            CLIDiagnostics.printError("compare requires <baseline.json> <current.json>")
            return 2
        }
        let baseIdx: i32 = cur.index
        let _b: Substring = cur.next()
        let currIdx: i32 = cur.index
        let _c: Substring = cur.next()
        var thrBuf: Span<f64> = [5.0, 2.0, 0.0, 10.0]
        var tmp = Span<u64>(stack: 1)
        while !cur.isAtEnd limit 32 {
            if cur.matchU64Option("--max-time-pct", short: "", fallback: 5, &tmp) {
                thrBuf[0] = tmp[0] as f64
            }
            else if cur.matchU64Option("--max-instr-pct", short: "", fallback: 2, &tmp) {
                thrBuf[1] = tmp[0] as f64
            }
            else if cur.matchU64Option("--max-alloc-pct", short: "", fallback: 0, &tmp) {
                thrBuf[2] = tmp[0] as f64
            }
            else if cur.matchU64Option("--max-energy-pct", short: "", fallback: 10, &tmp) {
                thrBuf[3] = tmp[0] as f64
            }
            else {
                let _skip: Substring = cur.next()
            }
        }
        var bBuf = Span<u8>(capacity: 4096)
        var cBuf = Span<u8>(capacity: 4096)
        let bRec: BaselineRecord = BenchBaseline.parseRecord(bBuf, len: BenchBaseline.readFile(cur.rawAt(baseIdx), &bBuf))
        let cRec: BaselineRecord = BenchBaseline.parseRecord(cBuf, len: BenchBaseline.readFile(cur.rawAt(currIdx), &cBuf))
        if !bRec.valid || !cRec.valid {
            CLIDiagnostics.printError("invalid or unreadable baseline JSON")
            return 2
        }
        let thr = RegressionThresholds(
            maxTimePct: thrBuf[0], maxInstrPct: thrBuf[1], maxAllocPct: thrBuf[2], maxEnergyPct: thrBuf[3]
        )
        let diff: BaselineDiff = BenchBaseline.evaluate(baseline: bRec, candidate: cRec, thresholds: thr)
        var out = Span<u8>(capacity: 512)
        var dSink = TextSpanSink(buffer: out)
        _ = BenchBaseline.writeDiffLine(to: &dSink, diff)
        let _wd: bool = IO.writeStdout(out, len: dSink.count)
        IO.println("")
        diff.passed ? 0 : 1
    }

    private static fun runCompletion(cur: inout ArgCursor) -> i32
    spec { effects io.stdio } {
        let shell: Substring = cur.next()
        var out = Span<u8>(capacity: 512)
        let n: usize = shell == "bash"
        ? CommandHelp.formatBashCompletion(&out, commandName: "al-bench", subcommands: "self cmd matrix watch http compare")
        : CommandHelp.formatZshCompletion(&out, commandName: "al-bench", subcommands: "self cmd matrix watch http compare")
        let _w: bool = IO.writeStdout(out, len: n)
        0
    }

    /// Dispatches `al-bench` CLI subcommands (`self`, `cmd`, `matrix`, `watch`, `http`, `compare`, `--help`, `--version`, `--generate-completion`).
    pub static fun run(argc: i32, argv: Str) -> i32
    spec { effects io.fs, io.net, io.stdio, io.process } {
        var cur = ArgCursor(argc: argc, argv: argv, startIndex: 1)
        if cur.isAtEnd || cur.matchFlag("--help", short: "-h") {
            AlBenchCLI.printHelp()
            return 0
        }
        if cur.matchFlag("--version", short: "-V") {
            CommandHelp.printVersion(AlBenchCLI.config())
            return 0
        }
        if cur.matchFlag("--generate-completion", short: "") {
            return AlBenchCLI.runCompletion(&cur)
        }
        let sub: Substring = cur.next()
        switch sub {
            case "self" { return AlBenchCLI.runSelf(&cur) }
            case "cmd" { return AlBenchCLI.runCmd(&cur) }
            case "matrix" { return AlBenchCLI.runCmd(&cur) }
            case "watch" { return AlBenchCliMatrix.runWatch(&cur) }
            case "energy" { return AlBenchCliMatrix.runWatch(&cur) }
            case "http" { return AlBenchCLI.runHttp(&cur) }
            case "compare" { return AlBenchCLI.runCompare(&cur) }
            default {}
        }
        CLIDiagnostics.printUnknownOption(sub, suggestion: "self")
        AlBenchCLI.printHelp()
        2
    }
}

/// Standalone `al-bench` executable entry point.
pub fun main(argc: i32, argv: Str) -> i32
spec { effects io.fs, io.net, io.stdio, io.process } {
    AlBenchCLI.run(argc: argc, argv: argv)
}

test "AlBenchCLI.run handles --help and --version cleanly" {
    var argvHelp: Span<u64> = ["al-bench" as u64, "--help" as u64]
    var argvVer: Span<u64> = ["al-bench" as u64, "--version" as u64]
    let rcHelp: i32 = AlBenchCLI.run(argc: 2, argv: argvHelp.rawPtr as Str)
    let rcVer: i32 = AlBenchCLI.run(argc: 2, argv: argvVer.rawPtr as Str)
    expect(rcHelp == 0 && rcVer == 0)
}
