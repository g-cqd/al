/// Standalone N-way command matrix & live-process energy profiler (`al-bench cmd`, `al-bench matrix`, `al-bench watch`).
///
/// Extracted from `std/bench/cli.al` to keep every module compact (`<= 500` lines) and cleanly modular.
proven mod al.std.bench.cli_matrix

use al.std.bench.cli_format
use al.std.bench.cli_interleaved
use al.std.bench.clock
use al.std.bench.cmd_runner
use al.std.bench.process_watch
use al.std.bench.report
use al.std.bench.stats_compare
use al.std.cli.args
use al.std.cli.command
use al.std.io.stdio
use al.std.text.string
use al.std.text.substring
use al.std.text.text_stream

/// Executes N-way subprocess matrices (`--cmd "Label:command"`, positional commands, `--md`/`--json`,
/// `--ops`/`--bytes`, `--cluster P|E`, `--compare-clusters`) and live PID energy watching (`watch`).
pub struct AlBenchCliMatrix: Sendable {
    private static fun isLabelPrefix(_ sub: Substring, colonPos: usize) -> bool {
        let n: usize = sub.count
        if colonPos == 0 || colonPos +% 1 >= n {
            return false
        }
        // Reject URL schemes (`http://`, `https://`)
        if colonPos +% 2 < n && sub.byteAt(colonPos +% 1) == 47 && sub.byteAt(colonPos +% 2) == 47 {
            return false
        }
        // Reject env-var assignments (`PATH=...:...`) or file paths (`/...:...`)
        for i in 0..colonPos {
            let b: u8 = sub.byteAt(i)
            if b == 61 || b == 47 || b == 37 {
                return false
            }
        }
        true
    }

    private static fun parseSpecLabelAndCmd(
        _ raw: Str, defaultIdx: usize, labelOut: inout Span<u8>, labelLen: inout Span<usize>
    ) -> Str {
        let sub: Substring = Substring.fromCString(raw)
        let colonPos: usize = sub.firstIndex(of: 58)
        if AlBenchCliMatrix.isLabelPrefix(sub, colonPos: colonPos) {
            let lbl: Substring = sub.slice(from: 0, to: colonPos)
            labelLen[0] = lbl.copyInto(&labelOut, at: 0)
            return unsafe { (((raw as u64) +% (colonPos as u64) +% 1) as *u8) as Str }
        }
        var sb = String(capacity: 32)
        sb += "cmd_\(defaultIdx as u64)"
        labelLen[0] = sb.copyInto(&labelOut, at: 0)
        raw
    }

    private static fun parseNumericOpt(cur: inout ArgCursor, opts: inout Span<u64>) -> bool {
        var tmp = Span<u64>(stack: 1)
        if cur.matchU64Option("--warmup", short: "-w", fallback: 2, &tmp) {
            opts[0] = tmp[0]
            return true
        }
        if cur.matchU64Option("--rounds", short: "-r", fallback: 9, &tmp) {
            opts[1] = tmp[0]
            return true
        }
        if cur.matchU64Option("--ops", short: "", fallback: 0, &tmp) {
            opts[4] = tmp[0]
            return true
        }
        if cur.matchU64Option("--bytes", short: "", fallback: 0, &tmp) {
            opts[5] = tmp[0]
            return true
        }
        false
    }

    private static fun parseClusterOpt(cur: inout ArgCursor, opts: inout Span<u64>) -> bool {
        var hit = Span<u8>(stack: 1)
        let cVal: Substring = cur.matchOption("--cluster", short: "", &hit)
        if hit[0] == 0 {
            return false
        }
        let isE: bool = cVal == "e" || cVal == "E"
        let isP: bool = cVal == "p" || cVal == "P"
        opts[6] = isE ? 2 : (isP ? 1 : 0)
        true
    }

    private static fun parseModeFlags(cur: inout ArgCursor, opts: inout Span<u64>) -> bool {
        if cur.consumeTerminator() { return true }
        if cur.matchFlag("--json", short: "") {
            opts[2] = 1
            return true
        }
        if cur.matchFlag("--md", short: "") {
            opts[2] = 2
            return true
        }
        if cur.matchFlag("--csv", short: "") {
            opts[2] = 3
            return true
        }
        if cur.matchFlag("--compare-clusters", short: "") {
            opts[7] = 1
            return true
        }
        if cur.matchFlag("--interleaved", short: "-i") {
            opts[8] = 1
            return true
        }
        if cur.matchFlag("--sort", short: "") {
            opts[9] = 1
            return true
        }
        if cur.matchFlag("--chart", short: "") {
            opts[10] = 1
            return true
        }
        var tmp = Span<u64>(stack: 1)
        if cur.matchU64Option("--fail-regression", short: "", fallback: 0, &tmp) {
            opts[15] = tmp[0]
            return true
        }
        AlBenchCliMatrix.parseNumericOpt(&cur, &opts) || AlBenchCliMatrix.parseClusterOpt(&cur, &opts)
    }

    private static fun matchPathSlot(cur: inout ArgCursor, _ flag: Span<u8>, opts: inout Span<u64>, slot: usize) -> bool {
        if !cur.matchFlag(flag, short: "") || cur.isAtEnd { return false }
        opts[slot] = cur.index as u64
        let _v: Substring = cur.next()
        true
    }

    private static fun parsePathOpt(cur: inout ArgCursor, opts: inout Span<u64>) -> bool {
        AlBenchCliMatrix.matchPathSlot(&cur, "--alloc-interpose", &opts, slot: 3)
            || AlBenchCliMatrix.matchPathSlot(&cur, "--prepare", &opts, slot: 11)
            || AlBenchCliMatrix.matchPathSlot(&cur, "--export-json", &opts, slot: 12)
            || AlBenchCliMatrix.matchPathSlot(&cur, "--export-md", &opts, slot: 13)
            || AlBenchCliMatrix.matchPathSlot(&cur, "--export-csv", &opts, slot: 14)
    }

    private static fun parseCmdArgs(cur: inout ArgCursor, opts: inout Span<u64>, cmdIdxs: inout Span<u64>) -> usize {
        opts[0] = 2
        opts[1] = 9
        for k in 2..16 { opts[k] = 0 }
        var count: usize = 0
        while !cur.isAtEnd limit 128 {
            if AlBenchCliMatrix.parseModeFlags(&cur, &opts) || AlBenchCliMatrix.parsePathOpt(&cur, &opts) {
                continue
            }
            if cur.matchFlag("--cmd", short: "-c") && !cur.isAtEnd {
                if count < cmdIdxs.count {
                    cmdIdxs[count] = cur.index as u64
                    count +%= 1
                }
                let _v: Substring = cur.next()
                continue
            }
            if count < cmdIdxs.count {
                cmdIdxs[count] = cur.index as u64
                count +%= 1
            }
            let _pos: Substring = cur.next()
        }
        count
    }

    private static fun runOneMatrixSlot(
        cfg: CmdBenchConfig, hasInterpose: bool, libPath: Str, cmdStr: Str,
        label: Span<u8>, fmtMode: u64, baseWallMs: f64, ops: u64, bytes: u64, out: inout Span<u8>
    ) -> CmdBenchResult
    spec { effects io.fs, io.stdio, io.process } {
        let res: CmdBenchResult = hasInterpose
        ? CmdBenchRunner.runWithInterpose(cfg, cmdStr, interposeLib: libPath)
        : CmdBenchRunner.run(cfg, cmdStr)
        let effBase: f64 = baseWallMs > 0.0 ? baseWallMs : res.wallMedianMs
        var sink = TextSpanSink(buffer: out)
        if fmtMode == 2 {
            _ = AlBenchCliFormat.writeCmdMdRow(to: &sink, label: label, res, baseWallMs: effBase, ops: ops, bytes: bytes)
            let _wm: bool = IO.writeStdout(out, len: sink.count)
            return res
        }
        if fmtMode == 1 { _ = AlBenchCliFormat.writeCmdJson(to: &sink, label: label, res, ops: ops, bytes: bytes) }
        else { _ = AlBenchCliFormat.writeCmdLine(to: &sink, label: label, res, ops: ops, bytes: bytes) }
        let _w: bool = IO.writeStdout(out, len: sink.count)
        IO.println("")
        res
    }

    private static fun runClusterCompare(
        _ opts: Span<u64>, _ cmdStr: Str, _ label: Span<u8>, hasInterpose: bool, libPath: Str
    ) -> i32
    spec { effects io.fs, io.stdio, io.process } {
        let pCfg = CmdBenchConfig(warmupRuns: opts[0] as usize, measureRuns: opts[1] as usize, bootstrapResamples: 1000, seed: 0xC3DB34C40001, cluster: .performance)
        let eCfg = CmdBenchConfig(warmupRuns: opts[0] as usize, measureRuns: opts[1] as usize, bootstrapResamples: 1000, seed: 0xC3DB34C40001, cluster: .efficiency)
        var out = Span<u8>(capacity: 1024)
        var pBuf = Span<u8>(stack: 128)
        var pLbl = String(capacity: 96)
        pLbl += "\(label)[P-core]"
        let pLen: usize = pLbl.copyInto(&pBuf, at: 0)
        var eBuf = Span<u8>(stack: 128)
        var eLbl = String(capacity: 96)
        eLbl += "\(label)[E-core]"
        let eLen: usize = eLbl.copyInto(&eBuf, at: 0)
        if opts[2] == 2 {
            var hSink = TextSpanSink(buffer: out)
            _ = AlBenchCliFormat.writeCmdMdHeader(to: &hSink, hasOps: opts[4] > 0, hasBytes: opts[5] > 0)
            let _h: bool = IO.writeStdout(out, len: hSink.count)
        }
        let rP: CmdBenchResult = AlBenchCliMatrix.runOneMatrixSlot(pCfg, hasInterpose: hasInterpose, libPath: libPath, cmdStr: cmdStr, label: pBuf[0..pLen], fmtMode: opts[2], baseWallMs: 0.0, ops: opts[4], bytes: opts[5], &out)
        let rE: CmdBenchResult = AlBenchCliMatrix.runOneMatrixSlot(eCfg, hasInterpose: hasInterpose, libPath: libPath, cmdStr: cmdStr, label: eBuf[0..eLen], fmtMode: opts[2], baseWallMs: rP.wallMedianMs, ops: opts[4], bytes: opts[5], &out)
        (rP.allSucceeded && rE.allSucceeded) ? 0 : 1
    }

    private static fun emitPairSummary(cfg: CmdBenchConfig, firstCmd: Str, secondCmd: Str, out: inout Span<u8>)
    spec { effects io.stdio, io.process } {
        let cmpW: PairedComparison = CmdBenchRunner.comparePaired(cfg, baselineCmd: firstCmd, candidateCmd: secondCmd, useCpu: false)
        let cmpC: PairedComparison = CmdBenchRunner.comparePaired(cfg, baselineCmd: firstCmd, candidateCmd: secondCmd, useCpu: true)
        var sW = TextSpanSink(buffer: out)
        _ = BenchReport.writeCompareLine(to: &sW, label: "wall_B/A", cmpW)
        let _ww: bool = IO.writeStdout(out, len: sW.count)
        IO.println("")
        var sC = TextSpanSink(buffer: out)
        _ = BenchReport.writeCompareLine(to: &sC, label: "cpu_B/A", cmpC)
        let _wc: bool = IO.writeStdout(out, len: sC.count)
        IO.println("")
    }

    private static fun runMatrixLoop(
        cur: ArgCursor, cfg: CmdBenchConfig, _ opts: Span<u64>, _ cmdIdxs: Span<u64>, cnt: usize,
        hasInterpose: bool, libPath: Str
    ) -> i32
    spec { effects io.fs, io.stdio, io.process } {
        var out = Span<u8>(capacity: 1024)
        var lblBuf = Span<u8>(stack: 128)
        var lblLen = Span<usize>(stack: 1)
        if opts[2] == 2 {
            var hSink = TextSpanSink(buffer: out)
            _ = AlBenchCliFormat.writeCmdMdHeader(to: &hSink, hasOps: opts[4] > 0, hasBytes: opts[5] > 0)
            let _h: bool = IO.writeStdout(out, len: hSink.count)
        }
        var baseWallMs: f64 = 0.0
        var allOk = true
        var firstCmd: Str = ""
        var secondCmd: Str = ""
        for i in 0..cnt {
            let cmdStr: Str = AlBenchCliMatrix.parseSpecLabelAndCmd(cur.rawAt(cmdIdxs[i] as i32), defaultIdx: i, &lblBuf, &lblLen)
            if i == 0 { firstCmd = cmdStr }
            if i == 1 { secondCmd = cmdStr }
            let res: CmdBenchResult = AlBenchCliMatrix.runOneMatrixSlot(cfg, hasInterpose: hasInterpose, libPath: libPath, cmdStr: cmdStr, label: lblBuf[0..lblLen[0]], fmtMode: opts[2], baseWallMs: baseWallMs, ops: opts[4], bytes: opts[5], &out)
            if i == 0 { baseWallMs = res.wallMedianMs }
            if !res.allSucceeded { allOk = false }
        }
        if cnt == 2 && opts[2] == 0 {
            AlBenchCliMatrix.emitPairSummary(cfg, firstCmd: firstCmd, secondCmd: secondCmd, &out)
        }
        allOk ? 0 : 1
    }

    private static fun hasEnhancedMatrixFlags(_ opts: Span<u64>) -> bool {
        var any: u64 = opts[2] == 3 ? 1 : 0
        for k in 8..16 { any |= opts[k] }
        any != 0
    }

    /// Runs 1..32 commands in `al-bench cmd` / `al-bench matrix` with Apple Silicon HW energy, PMU IPC,
    /// lifetime peak `phys_footprint`, `--interleaved`, `--sort`, `--chart`, `--prepare`, `--export-{json,md,csv}`,
    /// `--fail-regression`, `--ops`/`--bytes` throughput, `--cluster P|E`, `--md`, `--csv`, and `--json`.
    pub static fun runCmdOrMatrix(cur: inout ArgCursor) -> i32
    spec { effects io.fs, io.stdio, io.process } {
        var opts = Span<u64>(stack: 16)
        var cmdIdxs = Span<u64>(stack: 32)
        let cnt: usize = AlBenchCliMatrix.parseCmdArgs(&cur, &opts, &cmdIdxs)
        if cnt == 0 {
            CLIDiagnostics.printError("cmd/matrix requires at least one command: al-bench matrix -i --sort --chart --cmd 'Name:cmd' ...")
            return 2
        }
        let hasInterpose: bool = opts[3] > 0
        let libPath: Str = hasInterpose ? cur.rawAt(opts[3] as i32) : ""
        let cl: CpuCluster = opts[6] == 2 ? .efficiency : (opts[6] == 1 ? .performance : .defaultCluster)
        if opts[7] == 1 {
            var lblBuf = Span<u8>(stack: 128)
            var lblLen = Span<usize>(stack: 1)
            let cmd0: Str = AlBenchCliMatrix.parseSpecLabelAndCmd(cur.rawAt(cmdIdxs[0] as i32), defaultIdx: 0, &lblBuf, &lblLen)
            return AlBenchCliMatrix.runClusterCompare(opts, cmd0, lblBuf[0..lblLen[0]], hasInterpose: hasInterpose, libPath: libPath)
        }
        let cfg = CmdBenchConfig(warmupRuns: opts[0] as usize, measureRuns: opts[1] as usize, bootstrapResamples: 1000, seed: 0xC3DB34C40001, cluster: cl)
        if !hasInterpose && AlBenchCliMatrix.hasEnhancedMatrixFlags(opts) {
            let extra = MatrixExtraOpts(
                interleaved: opts[8] != 0, sortFastest: opts[9] != 0, showChart: opts[10] != 0,
                fmtMode: opts[2], prepareIdx: opts[11], exportJsonIdx: opts[12], exportMdIdx: opts[13],
                exportCsvIdx: opts[14], failRegressPct: opts[15], ops: opts[4], bytes: opts[5]
            )
            return AlBenchInterleaved.runMatrix(cur, cfg: cfg, cmdIdxs, cnt: cnt, extra: extra)
        }
        AlBenchCliMatrix.runMatrixLoop(cur, cfg: cfg, opts, cmdIdxs, cnt: cnt, hasInterpose: hasInterpose, libPath: libPath)
    }

    private static fun parsePidSpec(_ raw: Str, labelOut: inout Span<u8>, labelLen: inout Span<usize>) -> i32 {
        let sub: Substring = Substring.fromCString(raw)
        let n: usize = sub.count
        let colonPos: usize = sub.firstIndex(of: 58)
        let pidEnd: usize = colonPos < n ? colonPos : n
        let pidSub: Substring = sub.slice(from: 0, to: pidEnd)
        let pid = pidSub.parseUInt64(fallback: 0) as i32
        if colonPos +% 1 < n {
            let lbl: Substring = sub.slice(from: colonPos +% 1, to: n)
            labelLen[0] = lbl.copyInto(&labelOut, at: 0)
        } else {
            labelLen[0] = pidSub.copyInto(&labelOut, at: 0)
        }
        pid
    }

    private static fun parseWatchArgs(cur: inout ArgCursor, opts: inout Span<u64>, pidIdxs: inout Span<u64>) -> usize {
        // opts[0]=durMs, opts[1]=fmtMode
        opts[0] = 5_000
        opts[1] = 0
        var pidCnt: usize = 0
        var tmp = Span<u64>(stack: 1)
        while !cur.isAtEnd limit 128 {
            if cur.matchFlag("--json", short: "") {
                opts[1] = 1
            } else if cur.matchFlag("--md", short: "") {
                opts[1] = 2
            } else if cur.matchU64Option("--duration", short: "-d", fallback: 5, &tmp) {
                opts[0] = tmp[0] *% 1_000
            } else if cur.matchU64Option("--duration-ms", short: "", fallback: 5_000, &tmp) {
                opts[0] = tmp[0]
            } else {
                let _pFlag: bool = cur.matchFlag("--pid", short: "-p")
                if !cur.isAtEnd {
                    if pidCnt < 32 {
                        pidIdxs[pidCnt] = cur.index as u64
                        pidCnt +%= 1
                    }
                    let _v: Substring = cur.next()
                }
            }
        }
        pidCnt
    }

    private static fun emitWatchRow(fmtMode: u64, label: Span<u8>, _ sample: WatchSample, out: inout Span<u8>)
    spec { effects io.stdio } {
        var sink = TextSpanSink(buffer: out)
        if fmtMode == 2 {
            _ = ProcessWatch.writeWatchMdRow(to: &sink, label: label, sample)
            let _w: bool = IO.writeStdout(out, len: sink.count)
            return
        }
        if fmtMode == 1 { _ = ProcessWatch.writeWatchJson(to: &sink, label: label, sample) }
        else { _ = ProcessWatch.writeWatchLine(to: &sink, label: label, sample) }
        let _w: bool = IO.writeStdout(out, len: sink.count)
        IO.println("")
    }

    /// Runs `al-bench watch [--duration S] [--md|--json] --pid PID[:Name] ...` to profile live apps/daemons.
    pub static fun runWatch(cur: inout ArgCursor) -> i32
    spec { effects io.stdio } {
        var opts = Span<u64>(stack: 2)
        var pidIdxs = Span<u64>(stack: 32)
        let pidCnt: usize = AlBenchCliMatrix.parseWatchArgs(&cur, &opts, &pidIdxs)
        if pidCnt == 0 {
            CLIDiagnostics.printError("watch requires at least one --pid PID[:Name]: al-bench watch --duration 5 --pid 1234:MyApp")
            return 2
        }
        var pids = Span<i32>(stack: 32)
        var starts = Span<PidSnapshot>(capacity: pidCnt)
        var lblBuf = Span<u8>(stack: 128)
        var lblLen = Span<usize>(stack: 1)
        for i in 0..pidCnt {
            pids[i] = AlBenchCliMatrix.parsePidSpec(cur.rawAt(pidIdxs[i] as i32), &lblBuf, &lblLen)
            starts[i] = ProcessWatch.capturePid(pids[i])
        }
        ProcessWatch.sleepMs(opts[0])
        var out = Span<u8>(capacity: 512)
        if opts[1] == 2 {
            IO.println("| Process | PID | Power | CPU | Idle Wk | Intr Wk | Phys | Max Phys | IPC |")
            IO.println("|---|---:|---:|---:|---:|---:|---:|---:|---:|")
        }
        var anyValid = false
        for i in 0..pidCnt {
            let _p: i32 = AlBenchCliMatrix.parsePidSpec(cur.rawAt(pidIdxs[i] as i32), &lblBuf, &lblLen)
            let sample: WatchSample = ProcessWatch.computeDelta(from: starts[i], to: ProcessWatch.capturePid(pids[i]))
            if sample.valid { anyValid = true }
            AlBenchCliMatrix.emitWatchRow(fmtMode: opts[1], label: lblBuf[0..lblLen[0]], sample, &out)
        }
        anyValid ? 0 : 1
    }
}

suite "al.std.bench.cli_matrix — PID/Spec Parsing & Matrix Flag Detection" {
    test "parsePidSpec splits PID:Name, handles bare PID and invalid input, and detects enhanced flags" {
        var lbl = Span<u8>(stack: 64)
        var len = Span<usize>(stack: 1)
        let p1: i32 = AlBenchCliMatrix.parsePidSpec("1234:MyApp", &lbl, &len)
        expect(p1 == 1234 && len[0] == 5 && lbl[0] == 'M' && lbl[4] == 'p')

        let p2: i32 = AlBenchCliMatrix.parsePidSpec("42", &lbl, &len)
        expect(p2 == 42 && len[0] == 2 && lbl[0] == '4' && lbl[1] == '2')

        let p3: i32 = AlBenchCliMatrix.parsePidSpec("notapid:Bad", &lbl, &len)
        expect(p3 == 0 && len[0] == 3)

        var opts = Span<u64>(stack: 16)
        for i in 0..16 { opts[i] = 0 }
        expect(!AlBenchCliMatrix.hasEnhancedMatrixFlags(opts))
        opts[8] = 1
        expect(AlBenchCliMatrix.hasEnhancedMatrixFlags(opts))
    }
}
