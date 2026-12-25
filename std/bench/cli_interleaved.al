/// Thermal-drift-immune N-way interleaved matrix runner, ASCII bar chart, CSV/JSON/MD file exporter,
/// and statistical CI regression gate (`--interleaved`, `--sort`, `--chart`, `--csv`, `--prepare`,
/// `--export-json`, `--export-md`, `--export-csv`, `--fail-regression`) for `al-bench`.
///
/// ```al
/// var order = Span<usize>(stack: 3)
/// let vals: Span<f64> = [30.0, 10.0, 20.0]
/// AlBenchInterleaved.sortByWall(vals, count: 3, &order)
/// order[0] == 1 && order[1] == 2 && order[2] == 0
/// ```
proven mod al.std.bench.cli_interleaved

use al.std.bench.baseline
use al.std.bench.cli_format
use al.std.bench.clock
use al.std.bench.cmd_runner
use al.std.bench.stats_compare
use al.std.cli.args
use al.std.io.stdio
use al.std.text.string_builder
use al.std.text.substring

/// Extended options for `al-bench matrix` / `al-bench cmd`.
pub struct MatrixExtraOpts: Sendable {
    /// `true` to interleave rounds across all commands (`0..N-1` per round) eliminating thermal drift.
    pub let interleaved: bool
    /// `true` to sort output fastest-first by median wall time.
    pub let sortFastest: bool
    /// `true` to append an ASCII horizontal bar chart below the report.
    pub let showChart: bool
    /// `0=text, 1=json, 2=md, 3=csv`.
    pub let fmtMode: u64
    /// Optional `--prepare` argv index (`0` = none).
    pub let prepareIdx: u64
    /// Optional `--export-json` argv index (`0` = none).
    pub let exportJsonIdx: u64
    /// Optional `--export-md` argv index (`0` = none).
    pub let exportMdIdx: u64
    /// Optional `--export-csv` argv index (`0` = none).
    pub let exportCsvIdx: u64
    /// Optional `--fail-regression` percent threshold (`0` = disabled; `> 0` fails with exit `3` if CI95 low > `1 + pct/100`).
    pub let failRegressPct: u64
    /// Optional operations count (`--ops`) for `ns/op` & `nJ/op`.
    pub let ops: u64
    /// Optional bytes count (`--bytes`) for `MiB/s`.
    pub let bytes: u64
}

/// N-way interleaved subprocess benchmarker, paired CI analyzer, sorter, chart renderer, and file exporter.
pub struct AlBenchInterleaved: Sendable {
    /// Fills `order[0..count)` with indices sorted ascending by `walls[idx]`.
    pub static fun sortByWall(_ walls: Span<f64>, count: usize, order: inout Span<usize>)
    spec { effects no_alloc, no_recursion } {
        let n: usize = count <= walls.count && count <= order.count ? count : 0
        for i in 0..n { order[i] = i }
        for i in 1..n {
            let key: usize = order[i]
            let kv: f64 = walls[key]
            var j: usize = i
            for j > 0 && walls[order[j -% 1]] > kv limit 64 {
                order[j] = order[j -% 1]
                j -%= 1
            }
            order[j] = key
        }
    }

    private static fun parseLabelAndCmd(
        _ raw: Str, defaultIdx: usize, labelOut: inout Span<u8>, labelLen: inout Span<usize>
    ) -> Str {
        let sub: Substring = Substring.fromCString(raw)
        let n: usize = sub.count
        let colonPos: usize = sub.firstIndex(of: 58)
        var ok = colonPos > 0 && colonPos +% 1 < n
        if ok && colonPos +% 2 < n && sub.byteAt(colonPos +% 1) == 47 && sub.byteAt(colonPos +% 2) == 47 {
            ok = false
        }
        if ok {
            for i in 0..colonPos {
                let b: u8 = sub.byteAt(i)
                if b == 61 || b == 47 || b == 37 {
                    ok = false
                    break
                }
            }
        }
        if ok {
            labelLen[0] = sub.slice(from: 0, to: colonPos).copyInto(&labelOut, at: 0)
            return unsafe { UnsafeRawBuffer.u64ToPointer((raw as u64) +% (colonPos as u64) +% 1) }
        }
        var sb = StringBuilder(capacity: 32)
        sb += "cmd_\(defaultIdx as u64)"
        labelLen[0] = sb.copyInto(&labelOut, at: 0)
        raw
    }

    private static fun runPrepare(_ prepCmd: Str, hasPrep: bool) {
        if hasPrep {
            let _p: CmdRunSample = CmdBenchRunner.runOnce(prepCmd)
        }
    }

    private static fun collectSamples(
        cur: ArgCursor, cfg: CmdBenchConfig, _ cmdIdxs: Span<u64>, cnt: usize,
        interleaved: bool, prepCmd: Str, hasPrep: bool,
        allSamples: inout Span<CmdRunSample>, wallMatrix: inout Span<f64>
    ) {
        if cfg.cluster.isPinned {
            let _pin: i32 = BenchClock.pinCluster(cfg.cluster)
        }
        let r: usize = cfg.measureRuns > 0 ? cfg.measureRuns : 1
        var lblBuf = Span<u8>(stack: 128)
        var lblLen = Span<usize>(stack: 1)
        for _ in 0..cfg.warmupRuns {
            for c in 0..cnt {
                AlBenchInterleaved.runPrepare(prepCmd, hasPrep: hasPrep)
                let cmdStr: Str = AlBenchInterleaved.parseLabelAndCmd(cur.rawAt(cmdIdxs[c] as i32), defaultIdx: c, &lblBuf, &lblLen)
                let _w: CmdRunSample = CmdBenchRunner.runOnceOnCluster(cmdStr, cluster: cfg.cluster)
            }
        }
        if interleaved {
            for round in 0..r {
                let rot: usize = round % cnt
                for step in 0..cnt {
                    let c: usize = (rot +% step) % cnt
                    AlBenchInterleaved.runPrepare(prepCmd, hasPrep: hasPrep)
                    let cmdStr: Str = AlBenchInterleaved.parseLabelAndCmd(cur.rawAt(cmdIdxs[c] as i32), defaultIdx: c, &lblBuf, &lblLen)
                    let s: CmdRunSample = CmdBenchRunner.runOnceOnCluster(cmdStr, cluster: cfg.cluster)
                    allSamples[c *% r +% round] = s
                    wallMatrix[c *% r +% round] = (s.wallNs as f64) / 1_000_000.0
                }
            }
        } else {
            for c in 0..cnt {
                let cmdStr: Str = AlBenchInterleaved.parseLabelAndCmd(cur.rawAt(cmdIdxs[c] as i32), defaultIdx: c, &lblBuf, &lblLen)
                for round in 0..r {
                    AlBenchInterleaved.runPrepare(prepCmd, hasPrep: hasPrep)
                    let s: CmdRunSample = CmdBenchRunner.runOnceOnCluster(cmdStr, cluster: cfg.cluster)
                    allSamples[c *% r +% round] = s
                    wallMatrix[c *% r +% round] = (s.wallNs as f64) / 1_000_000.0
                }
            }
        }
    }

    private static fun verdictTag(_ v: CompareVerdict) -> Span<u8> {
        switch v {
            case .faster { b"faster" }
            case .slower { b"slower" }
            default { b"~same" }
        }
    }

    private static fun appendFormattedRow(
        fmt: u64, rowIdx: usize, _ label: Span<u8>, _ res: CmdBenchResult, _ cmp: PairedComparison,
        baseWallMs: f64, isBase: bool, extra: MatrixExtraOpts, sb: inout StringBuilder
    ) {
        var line = Span<u8>(stack: 1024)
        if fmt == 2 {
            let n: usize = AlBenchCliFormat.formatCmdMdRow(&line, label: label, res, baseWallMs: baseWallMs, ops: extra.ops, bytes: extra.bytes)
            sb.append(line[0..n])
        } else if fmt == 3 {
            let n: usize = AlBenchCliFormat.formatCmdCsvRow(&line, label: label, res, baseWallMs: baseWallMs)
            sb.append(line[0..n])
        } else if fmt == 1 {
            if rowIdx > 0 { sb.append(",\n") }
            let n: usize = AlBenchCliFormat.formatCmdJson(&line, label: label, res, ops: extra.ops, bytes: extra.bytes)
            sb.append(line[0..n])
        } else {
            let n: usize = AlBenchCliFormat.formatCmdLine(&line, label: label, res, ops: extra.ops, bytes: extra.bytes)
            sb.append(line[0..n])
            if !isBase && cmp.rounds > 0 {
                let tag: Span<u8> = AlBenchInterleaved.verdictTag(cmp.verdict)
                let tail: Span<u8> = " | vs_base=\(cmp.speedup, fixed: 2)× [\(cmp.ci95Low, fixed: 2)..\(cmp.ci95High, fixed: 2)] (\(tag))"
                sb.append(tail)
            }
            sb.appendByte('\n')
        }
    }

    private static fun buildReport(
        fmt: u64, cur: ArgCursor, _ cmdIdxs: Span<u64>, _ order: Span<usize>, cnt: usize,
        _ results: Span<CmdBenchResult>, _ paired: Span<PairedComparison>, baseWallMs: f64, extra: MatrixExtraOpts,
        outSb: inout StringBuilder
    ) {
        var hdr = Span<u8>(stack: 512)
        if fmt == 2 {
            let n: usize = AlBenchCliFormat.formatCmdMdHeader(&hdr, hasOps: extra.ops > 0, hasBytes: extra.bytes > 0)
            outSb.append(hdr[0..n])
        } else if fmt == 3 {
            let n: usize = AlBenchCliFormat.formatCmdCsvHeader(&hdr)
            outSb.append(hdr[0..n])
        } else if fmt == 1 {
            outSb.append("[\n")
        }
        var lblBuf = Span<u8>(stack: 128)
        var lblLen = Span<usize>(stack: 1)
        for pos in 0..cnt {
            let idx: usize = order[pos]
            let _c: Str = AlBenchInterleaved.parseLabelAndCmd(cur.rawAt(cmdIdxs[idx] as i32), defaultIdx: idx, &lblBuf, &lblLen)
            AlBenchInterleaved.appendFormattedRow(
                fmt: fmt, rowIdx: pos, lblBuf[0..lblLen[0]], results[idx], paired[idx],
                baseWallMs: baseWallMs, isBase: idx == 0, extra: extra, &outSb
            )
        }
        if fmt == 1 { outSb.append("\n]\n") }
    }

    private static fun emitChart(
        cur: ArgCursor, _ cmdIdxs: Span<u64>, _ order: Span<usize>, cnt: usize,
        _ results: Span<CmdBenchResult>, baseWallMs: f64
    )
    spec { effects io.stdio } {
        var maxWall: f64 = 0.0
        for i in 0..cnt {
            if results[i].wallMedianMs > maxWall { maxWall = results[i].wallMedianMs }
        }
        IO.println("\nWall-Clock Comparison (shorter bar = faster):")
        var lblBuf = Span<u8>(stack: 128)
        var lblLen = Span<usize>(stack: 1)
        var line = Span<u8>(stack: 256)
        for pos in 0..cnt {
            let idx: usize = order[pos]
            let _c: Str = AlBenchInterleaved.parseLabelAndCmd(cur.rawAt(cmdIdxs[idx] as i32), defaultIdx: idx, &lblBuf, &lblLen)
            let w: f64 = results[idx].wallMedianMs
            let ratio: f64 = w > 0.0 ? (baseWallMs / w) : 0.0
            let n: usize = AlBenchCliFormat.formatBarChartLine(&line, label: lblBuf[0..lblLen[0]], value: w, maxVal: maxWall, unit: b"ms", ratioVsBase: ratio, barWidth: 32)
            let _wr: bool = IO.writeStdout(line, len: n)
        }
    }

    private static fun exportReportToFile(
        pathIdx: u64, fmt: u64, cur: ArgCursor, _ cmdIdxs: Span<u64>, _ order: Span<usize>, cnt: usize,
        _ results: Span<CmdBenchResult>, _ paired: Span<PairedComparison>, baseWallMs: f64, extra: MatrixExtraOpts
    )
    spec { effects io.fs, io.stdio } {
        if pathIdx == 0 { return }
        var sb = StringBuilder(capacity: 4096)
        AlBenchInterleaved.buildReport(fmt: fmt, cur, cmdIdxs, order, cnt: cnt, results, paired, baseWallMs: baseWallMs, extra: extra, &sb)
        var buf = Span<u8>(heap: sb.count +% 8)
        let n: usize = sb.copyInto(&buf, at: 0)
        let _ok: bool = BenchBaseline.writeFile(cur.rawAt(pathIdx as i32), buf, len: n)
    }

    private static fun summarizeAllSlots(
        cfg: CmdBenchConfig, _ allSamples: Span<CmdRunSample>, _ wallMatrix: Span<f64>, cnt: usize, r: usize,
        failRegressPct: u64, results: inout Span<CmdBenchResult>, walls: inout Span<f64>, paired: inout Span<PairedComparison>
    ) -> u32 {
        var flags: u32 = 0
        let baseWalls: Span<f64> = wallMatrix[0..r]
        for c in 0..cnt {
            results[c] = CmdBenchRunner.summarizeSamplesAt(allSamples, offset: c *% r, count: r, cfg)
            walls[c] = results[c].wallMedianMs
            if !results[c].allSucceeded { flags |= 1 }
            let cWalls: Span<f64> = wallMatrix[(c *% r)..((c +% 1) *% r)]
            paired[c] = BenchCompare.comparePaired(baseline: baseWalls, candidate: cWalls, count: r, bootstrapResamples: cfg.bootstrapResamples, seed: cfg.seed +% (c as u64))
            if c > 0 && failRegressPct > 0 && BenchCompare.failsRegressionGate(paired[c], maxRegressionPct: failRegressPct as f64) {
                flags |= 2
            }
        }
        flags
    }

    /// Runs the upgraded N-way matrix engine (`--interleaved`, `--sort`, `--chart`, `--csv`, `--prepare`, `--export-*`, `--fail-regression`).
    pub static fun runMatrix(
        cur: ArgCursor, cfg: CmdBenchConfig, _ cmdIdxs: Span<u64>, cnt: usize, extra: MatrixExtraOpts
    ) -> i32
    spec { effects io.fs, io.stdio, io.process } {
        let r: usize = cfg.measureRuns > 0 ? cfg.measureRuns : 1
        var allSamples = Span<CmdRunSample>(capacity: cnt *% r)
        var wallMatrix = Span<f64>(capacity: cnt *% r)
        let hasPrep: bool = extra.prepareIdx > 0
        let prepCmd: Str = hasPrep ? cur.rawAt(extra.prepareIdx as i32) : ""
        AlBenchInterleaved.collectSamples(cur, cfg: cfg, cmdIdxs, cnt: cnt, interleaved: extra.interleaved, prepCmd: prepCmd, hasPrep: hasPrep, &allSamples, &wallMatrix)

        var results = Span<CmdBenchResult>(capacity: cnt)
        var walls = Span<f64>(capacity: cnt)
        var paired = Span<PairedComparison>(capacity: cnt)
        let flags: u32 = AlBenchInterleaved.summarizeAllSlots(cfg: cfg, allSamples, wallMatrix, cnt: cnt, r: r, failRegressPct: extra.failRegressPct, &results, &walls, &paired)
        var order = Span<usize>(stack: 32)
        if extra.sortFastest { AlBenchInterleaved.sortByWall(walls, count: cnt, &order) }
        else { for i in 0..cnt { order[i] = i } }

        let baseWallMs: f64 = results[0].wallMedianMs
        var outSb = StringBuilder(capacity: 4096)
        AlBenchInterleaved.buildReport(fmt: extra.fmtMode, cur, cmdIdxs, order, cnt: cnt, results, paired, baseWallMs: baseWallMs, extra: extra, &outSb)
        var outBuf = Span<u8>(heap: outSb.count +% 8)
        let outLen: usize = outSb.copyInto(&outBuf, at: 0)
        let _w: bool = IO.writeStdout(outBuf, len: outLen)
        if extra.showChart && extra.fmtMode != 1 && extra.fmtMode != 3 {
            AlBenchInterleaved.emitChart(cur, cmdIdxs, order, cnt: cnt, results, baseWallMs: baseWallMs)
        }
        AlBenchInterleaved.exportReportToFile(pathIdx: extra.exportJsonIdx, fmt: 1, cur, cmdIdxs, order, cnt: cnt, results, paired, baseWallMs: baseWallMs, extra: extra)
        AlBenchInterleaved.exportReportToFile(pathIdx: extra.exportMdIdx, fmt: 2, cur, cmdIdxs, order, cnt: cnt, results, paired, baseWallMs: baseWallMs, extra: extra)
        AlBenchInterleaved.exportReportToFile(pathIdx: extra.exportCsvIdx, fmt: 3, cur, cmdIdxs, order, cnt: cnt, results, paired, baseWallMs: baseWallMs, extra: extra)
        if (flags & 2) != 0 { return 3 }
        (flags & 1) == 0 ? 0 : 1
    }
}

suite "AlBenchInterleaved Ranking & N-way Interleaved Matrix" {
    test "sorts indices fastest-first and preserves exact order on ties" {
        let walls: Span<f64> = [45.0, 12.5, 22.0, 12.5]
        var order = Span<usize>(stack: 4)
        AlBenchInterleaved.sortByWall(walls, count: 4, &order)
        expect(order[0] == 1 && order[1] == 3 && order[2] == 2 && order[3] == 0)
    }
}
