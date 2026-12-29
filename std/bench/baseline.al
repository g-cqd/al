/// JSON baseline persistence, parsing, and CI regression gating for `al-bench compare`.
/// Parses JSONL records emitted by `BenchReport.formatJson` and evaluates percentage thresholds
/// across wall time, retired instructions, heap allocations, and hardware energy.
///
/// ```al
/// let j: Span<u8> = #"{"name":"k","iters":100,"time_ns_median":100.00,"time_ns_moe95":1.50,"instr_median":500.00,"allocs_per_op":0.00,"energy_nj_median":200.00,"peak_footprint_bytes":4096}"#
/// let rec: BaselineRecord = BenchBaseline.parseRecord(j, len: j.count)
/// rec.valid && rec.timeMedian == 100.0
/// ```
proven mod al.std.bench.baseline

use al.std.bench.report
use al.std.bench.runner
use al.std.io.stdio
use al.std.text.substring
use al.std.text.text_stream

@target(posix)
extern "C" {
    fun open(_ path: Str, _ oflag: i32, _ mode: i32) -> i32
    fun creat(_ path: Str, _ mode: i32) -> i32
    fun close(_ fd: i32) -> i32
}

/// Parsed numeric metrics extracted from one JSON benchmark record.
pub struct BaselineRecord: Sendable {
    /// `true` iff a valid JSON record was parsed.
    pub let valid: bool
    /// Median wall-clock time (`time_ns_median` or `wall_ms_median`).
    pub let timeMedian: f64
    /// 95% half-width margin of error (`time_ns_moe95` or `wall_ms_moe95`).
    pub let timeMoE95: f64
    /// Median retired instructions per op (`instr_median`).
    pub let instrMedian: f64
    /// Median allocations per op (`allocs_per_op`).
    pub let allocsPerOp: f64
    /// Median hardware energy per op (`energy_nj_median`).
    pub let energyMedian: f64
    /// Peak physical memory footprint in bytes (`peak_footprint_bytes`).
    pub let peakBytes: f64
}

/// Regression thresholds (in percent) for CI gating (`< 0.0` disables a check).
pub struct RegressionThresholds: Sendable {
    /// Maximum tolerated wall-time regression percentage (default `5.0%`).
    pub let maxTimePct: f64
    /// Maximum tolerated retired-instruction regression percentage (default `2.0%`).
    pub let maxInstrPct: f64
    /// Maximum tolerated allocation count regression percentage (default `0.0%` = zero new allocs).
    pub let maxAllocPct: f64
    /// Maximum tolerated hardware energy regression percentage (default `10.0%`).
    pub let maxEnergyPct: f64

    /// Strict CI defaults (`time <= +5%`, `instr <= +2%`, `allocs <= +0%`, `energy <= +10%`).
    pub static var strict: RegressionThresholds {
        RegressionThresholds(maxTimePct: 5.0, maxInstrPct: 2.0, maxAllocPct: 0.0, maxEnergyPct: 10.0)
    }
}

/// Result of comparing a candidate [[BaselineRecord]] against a saved baseline.
pub struct BaselineDiff: Sendable {
    /// Percentage delta in median wall time (`(cand - base) / base * 100`).
    pub let timeDeltaPct: f64
    /// Percentage delta in median retired instructions.
    pub let instrDeltaPct: f64
    /// Percentage delta in median heap allocations per op.
    pub let allocDeltaPct: f64
    /// Percentage delta in median hardware energy.
    pub let energyDeltaPct: f64
    /// Bitmask of breached gates: `1=time, 2=instr, 4=alloc, 8=energy`.
    pub let failureMask: u32

    /// `true` iff all enabled regression gates passed.
    pub var passed: bool { self.failureMask == 0 }
}

/// File I/O, JSON field extractor, and CI regression gate evaluator for benchmark baselines.
pub struct BenchBaseline: Sendable {
    private static fun parseFracAt(_ data: Span<u8>, len: usize, start: usize) -> f64
    spec { effects no_alloc, no_recursion } {
        var i: usize = start
        var frac: f64 = 0.0
        var scale: f64 = 0.1
        while i < len && data[i] >= '0' && data[i] <= '9' limit 16 {
            frac = frac + ((data[i] -% '0') as f64) * scale
            scale *= 0.1
            i +%= 1
        }
        frac
    }

    private static fun parseNumberAt(_ data: Span<u8>, len: usize, start: usize) -> f64
    spec { effects no_alloc, no_recursion } {
        var i: usize = start
        while i < len && (data[i] == ' ' || data[i] == ':' || data[i] == '\t') limit 32 {
            i +%= 1
        }
        var neg: bool = false
        if i < len && data[i] == '-' {
            neg = true
            i +%= 1
        }
        var whole: f64 = 0.0
        while i < len && data[i] >= '0' && data[i] <= '9' limit 32 {
            whole = whole * 10.0 + ((data[i] -% '0') as f64)
            i +%= 1
        }
        let frac: f64 = (i < len && data[i] == '.')
            ? BenchBaseline.parseFracAt(data, len: len, start: i +% 1)
            : 0.0
        let val: f64 = whole + frac
        neg ? (0.0 - val) : val
    }

    /// Searches `data[0..len)` for `"key":<number>` and returns its parsed `f64` (or `fallback`).
    pub static fun extractJsonNumber(_ data: Span<u8>, len: usize, key: Span<u8>, fallback: f64) -> f64
    spec { effects no_alloc, no_recursion } {
        let lim: usize = len <= data.count ? len : data.count
        if key.count == 0 || lim < key.count +% 3 {
            return fallback
        }
        let stop: usize = lim -% key.count -% 2
        var i: usize = 0
        while i <= stop limit 16384 {
            if data[i] == '"' && data[i +% key.count +% 1] == '"' {
                var matched: bool = true
                for k in 0..key.count {
                    if data[i +% 1 +% k] != key[k] {
                        matched = false
                        break
                    }
                }
                if matched {
                    return BenchBaseline.parseNumberAt(data, len: lim, start: i +% key.count +% 2)
                }
            }
            i +%= 1
        }
        fallback
    }

    /// Parses one JSON benchmark record emitted by `BenchReport.formatJson` or `AlBenchCLI.formatCmdJson`.
    pub static fun parseRecord(_ data: Span<u8>, len: usize) -> BaselineRecord {
        let tNs: f64 = BenchBaseline.extractJsonNumber(data, len: len, key: "time_ns_median", fallback: -1.0)
        let tMs: f64 = tNs >= 0.0
            ? tNs
            : BenchBaseline.extractJsonNumber(data, len: len, key: "wall_ms_median", fallback: -1.0)
        if tMs < 0.0 {
            return BaselineRecord(
                valid: false, timeMedian: 0.0, timeMoE95: 0.0,
                instrMedian: 0.0, allocsPerOp: 0.0, energyMedian: 0.0, peakBytes: 0.0
            )
        }
        let moeNs: f64 = BenchBaseline.extractJsonNumber(data, len: len, key: "time_ns_moe95", fallback: -1.0)
        let moe: f64 = moeNs >= 0.0
            ? moeNs
            : BenchBaseline.extractJsonNumber(data, len: len, key: "wall_ms_moe95", fallback: 0.0)
        BaselineRecord(
            valid: true,
            timeMedian: tMs,
            timeMoE95: moe,
            instrMedian: BenchBaseline.extractJsonNumber(data, len: len, key: "instr_median", fallback: 0.0),
            allocsPerOp: BenchBaseline.extractJsonNumber(data, len: len, key: "allocs_per_op", fallback: 0.0),
            energyMedian: BenchBaseline.extractJsonNumber(data, len: len, key: "energy_nj_median", fallback: 0.0),
            peakBytes: BenchBaseline.extractJsonNumber(data, len: len, key: "peak_footprint_bytes", fallback: 0.0)
        )
    }

    private static fun pctDelta(base: f64, cand: f64) -> f64
    spec { effects no_alloc, no_recursion } {
        if base <= 0.0 {
            return cand > 0.0 ? 100.0 : 0.0
        }
        ((cand - base) / base) * 100.0
    }

    /// Evaluates candidate `cand` against `base` under `thresholds`, returning signed % deltas & breach mask (`<= 15`).
    pub static fun evaluate(
        baseline base: BaselineRecord,
        candidate cand: BaselineRecord,
        thresholds: RegressionThresholds
    ) -> BaselineDiff
    spec {
        effects no_alloc, no_recursion
        ensures result.failureMask <= 15
    } {
        let dt: f64 = BenchBaseline.pctDelta(base: base.timeMedian, cand: cand.timeMedian)
        let di: f64 = BenchBaseline.pctDelta(base: base.instrMedian, cand: cand.instrMedian)
        let da: f64 = BenchBaseline.pctDelta(base: base.allocsPerOp, cand: cand.allocsPerOp)
        let de: f64 = BenchBaseline.pctDelta(base: base.energyMedian, cand: cand.energyMedian)
        var mask: u32 = 0
        if thresholds.maxTimePct >= 0.0 && dt > thresholds.maxTimePct {
            mask = mask | 1
        }
        if thresholds.maxInstrPct >= 0.0 && di > thresholds.maxInstrPct {
            mask = mask | 2
        }
        if thresholds.maxAllocPct >= 0.0 && da > thresholds.maxAllocPct {
            mask = mask | 4
        }
        if thresholds.maxEnergyPct >= 0.0 && de > thresholds.maxEnergyPct {
            mask = mask | 8
        }
        BaselineDiff(
            timeDeltaPct: dt,
            instrDeltaPct: di,
            allocDeltaPct: da,
            energyDeltaPct: de,
            failureMask: mask
        )
    }

    private static fun rawOpen(_ path: Str) -> i32
    spec { effects io.fs, no_alloc, no_recursion } {
        if Target.arch == .wasm32 { return -1 }
        switch Target.os { case .macOS, .iOS, .linux { open(path, 0, 0) } }
    }

    private static fun rawCreat(_ path: Str, mode: i32) -> i32
    spec { effects io.fs, no_alloc, no_recursion } {
        if Target.arch == .wasm32 { return -1 }
        switch Target.os { case .macOS, .iOS, .linux { creat(path, mode) } }
    }

    private static fun rawClose(_ fd: i32)
    spec { effects io.fs, no_alloc, no_recursion } {
        if Target.arch == .wasm32 { return }
        let _c: i32 = switch Target.os { case .macOS, .iOS, .linux { close(fd) } }
    }

    /// Reads up to `out.count` bytes from `path` into `out` via `EINTR`-safe `FDStream`; returns bytes read.
    pub static fun readFile(_ path: Str, out: inout Span<u8>) -> usize
    spec { effects io.fs, io.stdio } {
        let fd: i32 = BenchBaseline.rawOpen(path)
        if fd < 0 {
            return 0
        }
        let n: i64 = FDStream.readSome(fd: fd, &out, maxLen: out.count)
        BenchBaseline.rawClose(fd)
        n > 0 ? (n as usize) : 0
    }

    /// Writes `data[0..len)` to `path` (mode `0644`) via partial-write & `EINTR`-safe `FDStream`.
    pub static fun writeFile(_ path: Str, _ data: Span<u8>, len: usize) -> bool
    spec { effects io.fs, io.stdio } {
        let fd: i32 = BenchBaseline.rawCreat(path, mode: 420)
        if fd < 0 {
            return false
        }
        let ok: bool = FDStream.writeAll(fd: fd, data[0..len])
        BenchBaseline.rawClose(fd)
        ok
    }

    /// Streams a human-readable CI gate verdict line into `out` (`TextOutputStream`, 0 heap allocs on `TextSpanSink`).
    pub static fun writeDiffLine(to out: inout some TextOutputStream, _ diff: BaselineDiff) -> bool {
        let tag: Span<u8> = diff.passed ? "GATE PASS" : "GATE FAIL"
        out.write(text: "\(tag) | time=\(diff.timeDeltaPct, fixed: 2)% | instr=\(diff.instrDeltaPct, fixed: 2)% | allocs=\(diff.allocDeltaPct, fixed: 2)% | energy=\(diff.energyDeltaPct, fixed: 2)%")
    }
}

suite "BenchBaseline JSON Parsing & CI Regression Gates" {
    test "parses BenchReport JSON records and gates regressions across time, instr, allocs, and energy" {
        let baseJson: Span<u8> = #"{"name":"k","iters":100,"time_ns_median":100.00,"time_ns_moe95":1.50,"instr_median":500.00,"allocs_per_op":0.00,"energy_nj_median":200.00,"peak_footprint_bytes":4096}"#
        let okJson: Span<u8> = #"{"name":"k","iters":100,"time_ns_median":102.00,"time_ns_moe95":1.20,"instr_median":505.00,"allocs_per_op":0.00,"energy_nj_median":205.00,"peak_footprint_bytes":4096}"#
        let regJson: Span<u8> = #"{"name":"k","iters":100,"time_ns_median":120.00,"time_ns_moe95":2.00,"instr_median":550.00,"allocs_per_op":1.00,"energy_nj_median":260.00,"peak_footprint_bytes":8192}"#

        let b: BaselineRecord = BenchBaseline.parseRecord(baseJson, len: baseJson.count)
        let ok: BaselineRecord = BenchBaseline.parseRecord(okJson, len: okJson.count)
        let reg: BaselineRecord = BenchBaseline.parseRecord(regJson, len: regJson.count)
        require(b.valid && ok.valid && reg.valid)
        expect(b.timeMedian == 100.0 && b.instrMedian == 500.0 && b.energyMedian == 200.0)

        let strict: RegressionThresholds = .strict
        let dOk: BaselineDiff = BenchBaseline.evaluate(baseline: b, candidate: ok, thresholds: strict)
        expect(dOk.passed && dOk.failureMask == 0)

        let dReg: BaselineDiff = BenchBaseline.evaluate(baseline: b, candidate: reg, thresholds: strict)
        expect(!dReg.passed && dReg.failureMask == 15)

        var line = Span<u8>(stack: 256)
        var sink = TextSpanSink(buffer: line)
        expect(BenchBaseline.writeDiffLine(to: &sink, dOk) && sink.count > 40)
    }
}
