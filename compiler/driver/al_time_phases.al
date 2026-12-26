/// `compiler.driver.al_time_phases` — Structured `--time-phases` Compiler Phase Profiler
/// (`proven mod`, `no_alloc`, `no_recursion`, strictly C11-seed-safe, closes `P2-SPD-11` / `IS-C11`).
///
/// Records nanosecond timestamps & durations for all 9 compiler pipeline phases
/// (`io`, `derive`, `parse`, `sema`, `check`, `verify`, `emit`, `codegen`, `link`) and formats
/// deterministic human-readable (`ms` + `%`) and JSON summaries into caller-provided `Span<u8>` buffers.
proven mod compiler.driver.al_time_phases

/// Structured `--time-phases` profiler (`io`, `derive`, `parse`, `sema`, `check`, `verify`, `emit`, `codegen`, `link`).
pub struct TimePhases {
    // State layout (`prof: Span<u64>`, 20 slots):
    // [0..8] accumulated ns | [9..17] active start timestamp | [18] pipeline startNs | [19] enabled (0/1)

    /// Required `Span<u64>` slot count (`20`) and tracked phase count (`9`).
    pub static fun stateSlots() -> usize spec { effects no_alloc, no_recursion; ensures result == 20 } { 20 }
    pub static fun phaseCount() -> usize spec { effects no_alloc, no_recursion; ensures result == 9 } { 9 }

    /// Canonical phase IDs (`0..8`).
    pub static fun phaseIo() -> usize spec { effects no_alloc, no_recursion; ensures result == 0 } { 0 }
    pub static fun phaseDerive() -> usize spec { effects no_alloc, no_recursion; ensures result == 1 } { 1 }
    pub static fun phaseParse() -> usize spec { effects no_alloc, no_recursion; ensures result == 2 } { 2 }
    pub static fun phaseSema() -> usize spec { effects no_alloc, no_recursion; ensures result == 3 } { 3 }
    pub static fun phaseCheck() -> usize spec { effects no_alloc, no_recursion; ensures result == 4 } { 4 }
    pub static fun phaseVerify() -> usize spec { effects no_alloc, no_recursion; ensures result == 5 } { 5 }
    pub static fun phaseEmit() -> usize spec { effects no_alloc, no_recursion; ensures result == 6 } { 6 }
    pub static fun phaseCodegen() -> usize spec { effects no_alloc, no_recursion; ensures result == 7 } { 7 }
    pub static fun phaseLink() -> usize spec { effects no_alloc, no_recursion; ensures result == 8 } { 8 }

    /// Initializes the phase profiler state with pipeline start timestamp `startNs`.
    pub static fun init(prof: inout Span<u64>, startNs: u64, enabled: bool)
    spec { effects no_alloc, no_recursion; requires prof.count >= 20 } {
        for i in 0..20 { prof[i] = 0 }
        prof[18] = startNs
        prof[19] = enabled ? 1 : 0
    }

    /// Marks the start timestamp `nowNs` of `phase` (`0..8`).
    pub static fun begin(prof: inout Span<u64>, phase: usize, nowNs: u64)
    spec { effects no_alloc, no_recursion; requires prof.count >= 20 && phase < 9 } {
        if prof[19] != 0 { prof[9 +% phase] = nowNs }
    }

    /// Ends `phase` (`0..8`) at `nowNs`, accumulating monotonic `nowNs - startNs` nanoseconds.
    pub static fun end(prof: inout Span<u64>, phase: usize, nowNs: u64)
    spec { effects no_alloc, no_recursion; requires prof.count >= 20 && phase < 9 } {
        if prof[19] == 0 { return }
        let s: u64 = prof[9 +% phase]
        if s != 0 && nowNs >= s { prof[phase] = prof[phase] +% (nowNs -% s) }
        prof[9 +% phase] = 0
    }

    /// Directly adds `durationNs` to `phase` (`0..8`) (for parallel worker phase aggregation).
    pub static fun record(prof: inout Span<u64>, phase: usize, durationNs: u64)
    spec { effects no_alloc, no_recursion; requires prof.count >= 20 && phase < 9 } {
        if prof[19] != 0 { prof[phase] = prof[phase] +% durationNs }
    }

    /// Returns accumulated nanoseconds for `phase` (`0..8`).
    pub static fun phaseNs(_ prof: Span<u64>, phase: usize) -> u64
    spec { effects no_alloc, no_recursion; requires prof.count >= 20 && phase < 9 } { prof[phase] }

    /// Returns the sum of all 9 recorded phase durations in nanoseconds.
    pub static fun totalNs(_ prof: Span<u64>) -> u64
    spec { effects no_alloc, no_recursion; requires prof.count >= 20 } {
        var sum: u64 = 0
        for i in 0..9 { sum = sum +% prof[i] }
        sum
    }

    /// Returns the canonical ASCII name of `phase` (`0..8`).
    pub static fun phaseName(_ phase: usize) -> Span<u8>
    spec { effects no_alloc, no_recursion } {
        switch phase {
            case 0 { b"io" }
            case 1 { b"derive" }
            case 2 { b"parse" }
            case 3 { b"sema" }
            case 4 { b"check" }
            case 5 { b"verify" }
            case 6 { b"emit" }
            case 7 { b"codegen" }
            case 8 { b"link" }
            default { b"unknown" }
        }
    }

    private static fun pushByte(out: inout Span<u8>, pos: usize, _ b: u8) -> usize
    spec { effects no_alloc, no_recursion } {
        if pos < out.count {
            out[pos] = b
            return pos +% 1
        }
        pos
    }

    private static fun pushBytes(out: inout Span<u8>, pos: usize, _ src: Span<u8>) -> usize
    spec { effects no_alloc, no_recursion } {
        var p: usize = pos
        for i in 0..src.count {
            if p < out.count {
                out[p] = src[i]
                p = p +% 1
            }
        }
        p
    }

    private static fun pushU64(out: inout Span<u8>, pos: usize, _ val: u64) -> usize
    spec { effects no_alloc, no_recursion } {
        var tmp = Span<u8>(stack: 24)
        var v: u64 = val
        var n: usize = 0
        if v == 0 {
            tmp[0] = 48
            n = 1
        } else {
            while v > 0 limit 24 {
                tmp[n] = (48 +% (v % 10)) as u8
                v = v / 10
                n = n +% 1
            }
        }
        var p: usize = pos
        for i in 0..n { p = TimePhases.pushByte(&out, p, tmp[n -% 1 -% i]) }
        p
    }

    private static fun pushMs2(out: inout Span<u8>, pos: usize, ns: u64) -> usize
    spec { effects no_alloc, no_recursion } {
        let hundredths: u64 = ns / 10_000
        let whole: u64 = hundredths / 100
        let frac: u64 = hundredths % 100
        var p: usize = TimePhases.pushU64(&out, pos, whole)
        p = TimePhases.pushByte(&out, p, 46)
        p = TimePhases.pushByte(&out, p, (48 +% (frac / 10)) as u8)
        TimePhases.pushByte(&out, p, (48 +% (frac % 10)) as u8)
    }

    private static fun pushPct1(out: inout Span<u8>, pos: usize, part: u64, total: u64) -> usize
    spec { effects no_alloc, no_recursion } {
        let tenths: u64 = total > 0 ? ((part *% 1000) / total) : 0
        var p: usize = TimePhases.pushU64(&out, pos, tenths / 10)
        p = TimePhases.pushByte(&out, p, 46)
        TimePhases.pushByte(&out, p, (48 +% (tenths % 10)) as u8)
    }

    /// Formats a deterministic human-readable `--time-phases` summary table (`ms` + `%` per phase + total).
    pub static fun formatHuman(_ prof: Span<u64>, out: inout Span<u8>) -> usize
    spec { effects no_alloc, no_recursion; requires prof.count >= 20; ensures result <= out.count } {
        let tot: u64 = TimePhases.totalNs(prof)
        var p: usize = TimePhases.pushBytes(&out, 0, b"al --time-phases:\n")
        for i in 0..9 {
            let name: Span<u8> = TimePhases.phaseName(i)
            p = TimePhases.pushBytes(&out, p, b"  ")
            p = TimePhases.pushBytes(&out, p, name)
            let pad: usize = name.count < 8 ? (8 -% name.count) : 1
            for _s in 0..pad { p = TimePhases.pushByte(&out, p, 32) }
            p = TimePhases.pushMs2(&out, p, ns: prof[i])
            p = TimePhases.pushBytes(&out, p, b" ms (")
            p = TimePhases.pushPct1(&out, p, part: prof[i], total: tot)
            p = TimePhases.pushBytes(&out, p, b"%)\n")
        }
        p = TimePhases.pushBytes(&out, p, b"  total   ")
        p = TimePhases.pushMs2(&out, p, ns: tot)
        TimePhases.pushBytes(&out, p, b" ms (100.0%)\n")
    }

    /// Formats a deterministic single-line JSON summary (`{"total_ns":...,"total_ms":...,"phases":{...}}`).
    pub static fun formatJson(_ prof: Span<u64>, out: inout Span<u8>) -> usize
    spec { effects no_alloc, no_recursion; requires prof.count >= 20; ensures result <= out.count } {
        let tot: u64 = TimePhases.totalNs(prof)
        var p: usize = TimePhases.pushBytes(&out, 0, b"{\"total_ns\":")
        p = TimePhases.pushU64(&out, p, tot)
        p = TimePhases.pushBytes(&out, p, b",\"total_ms\":")
        p = TimePhases.pushMs2(&out, p, ns: tot)
        p = TimePhases.pushBytes(&out, p, b",\"phases\":{")
        for i in 0..9 {
            if i > 0 { p = TimePhases.pushByte(&out, p, 44) }
            p = TimePhases.pushByte(&out, p, 34)
            p = TimePhases.pushBytes(&out, p, TimePhases.phaseName(i))
            p = TimePhases.pushBytes(&out, p, b"\":{\"ns\":")
            p = TimePhases.pushU64(&out, p, prof[i])
            p = TimePhases.pushBytes(&out, p, b",\"ms\":")
            p = TimePhases.pushMs2(&out, p, ns: prof[i])
            p = TimePhases.pushBytes(&out, p, b",\"pct\":")
            p = TimePhases.pushPct1(&out, p, part: prof[i], total: tot)
            p = TimePhases.pushByte(&out, p, 125)
        }
        TimePhases.pushBytes(&out, p, b"}}\n")
    }
}

suite "compiler.driver.al_time_phases — --time-phases Compiler Phase Profiler (P2-SPD-11)" {
    test "records all 9 phases deterministically and formats human (ms + %) and JSON summaries" {
        var prof = Span<u64>(stack: 20)
        TimePhases.init(&prof, startNs: 1_000_000, enabled: true)
        TimePhases.begin(&prof, phase: TimePhases.phaseIo(), nowNs: 1_000_000)
        TimePhases.end(&prof, phase: TimePhases.phaseIo(), nowNs: 2_000_000)
        TimePhases.record(&prof, phase: TimePhases.phaseDerive(), durationNs: 500_000)
        TimePhases.record(&prof, phase: TimePhases.phaseParse(), durationNs: 1_500_000)
        TimePhases.record(&prof, phase: TimePhases.phaseSema(), durationNs: 1_000_000)
        TimePhases.record(&prof, phase: TimePhases.phaseCheck(), durationNs: 1_000_000)
        TimePhases.record(&prof, phase: TimePhases.phaseVerify(), durationNs: 1_000_000)
        TimePhases.record(&prof, phase: TimePhases.phaseEmit(), durationNs: 1_000_000)
        TimePhases.record(&prof, phase: TimePhases.phaseCodegen(), durationNs: 2_000_000)
        TimePhases.record(&prof, phase: TimePhases.phaseLink(), durationNs: 1_000_000)
        expect(TimePhases.totalNs(prof) == 10_000_000 && TimePhases.phaseNs(prof, phase: TimePhases.phaseCodegen()) == 2_000_000)

        var human = Span<u8>(stack: 512)
        let hLen: usize = TimePhases.formatHuman(prof, &human)
        expect(hLen > 120 && hLen < 512 && human[0] == 97 && human[1] == 108 && human[hLen -% 1] == 10)

        var js = Span<u8>(stack: 512)
        let jLen: usize = TimePhases.formatJson(prof, &js)
        expect(jLen > 180 && jLen < 512 && js[0] == 123 && js[jLen -% 2] == 125 && js[jLen -% 1] == 10)

        // Disabled profiler ignores recordings and still formats 0.00 ms / 0.0% safely.
        var offProf = Span<u64>(stack: 20)
        TimePhases.init(&offProf, startNs: 100, enabled: false)
        TimePhases.begin(&offProf, phase: TimePhases.phaseParse(), nowNs: 100)
        TimePhases.end(&offProf, phase: TimePhases.phaseParse(), nowNs: 500_000)
        expect(TimePhases.totalNs(offProf) == 0 && TimePhases.formatJson(offProf, &js) > 100 && js[0] == 123)
    }
}
