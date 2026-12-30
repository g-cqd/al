/// Formal-to-PBT Counterexample Witness Bridge (`proven mod`, `t654`).
///
/// Converts formal verifier counterexample assignments `(varHash -> concrete i64)` into
/// deterministic `PbtTape` Conjecture choice-stream replay words (`std/testing/pbt_tape.al`),
/// enabling zero-effort regression replay and automatic `ddmin` shrinking of formal
/// counterexamples in property-based tests (`no_alloc`, `no_recursion`, C11-seed-safe).
proven mod compiler.verify.witness_pbt

use compiler.ast.tok_hash

/// Pure, zero-allocation formal-counterexample to `PbtTape` choice-stream bridge.
pub struct WitnessPbt {
    /// Computes the canonical 64-bit FNV-1a variable hash matching verifier witness tables.
    pub static fun hashVarName(_ name: Span<u8>) -> u64
    spec { effects no_alloc, no_recursion } { TokHash.fnv64Slice(name, off: 0, len: name.count) }

    /// Encodes a single concrete signed `val` into a `PbtTape` choice-stream delta in `[0 .. hi - lo]`.
    /// Clamps `val` safely into `[lo, hi]` with zero signed-overflow UB.
    pub static fun encodeChoice(val: i64, lo: i64, hi: i64) -> u64
    spec { effects no_alloc, no_recursion } {
        let effHi: i64 = hi >= lo ? hi : lo
        let clamped: i64 = val < lo ? lo : (val > effHi ? effHi : val)
        (clamped as u64) -% (lo as u64)
    }

    /// Decodes a `PbtTape` choice-stream word back to a concrete signed `i64` in `[lo, hi]`
    /// (exact mirror of `PbtTape.drawReplay` modulo clamping semantics).
    pub static fun decodeChoice(raw: u64, lo: i64, hi: i64) -> i64
    spec { effects no_alloc, no_recursion } {
        let effHi: i64 = hi >= lo ? hi : lo
        let span: u64 = (effHi as u64) -% (lo as u64)
        let delta: u64 = span == 0xFFFF_FFFF_FFFF_FFFF ? raw : (raw <= span ? raw : (raw % (span +% 1)))
        ((lo as u64) +% delta) as i64
    }

    private static fun findWitnessVal(_ wHashes: Span<u64>, _ wVals: Span<i64>, wCount: usize, wantHash: u64, found: inout Span<u8>) -> i64
    spec { effects no_alloc, no_recursion } {
        found[0] = 0
        let lim: usize = wCount <= wHashes.count ? (wCount <= wVals.count ? wCount : wVals.count) : wHashes.count
        for i in 0..lim {
            if wHashes[i] == wantHash {
                found[0] = 1
                return wVals[i]
            }
        }
        0
    }

    /// Converts verifier counterexample pairs `(wHashes[0..wCount), wVals[0..wCount))` into an
    /// ordered `PbtTape` choice stream for parameters `(pHashes, pLo, pHi)` (`pCount` slots).
    /// Writes `outMeta[0] = writtenCount`, `outMeta[1] = 0` (ready for `PbtTape.drawReplay`),
    /// and returns the number of parameters matched from the formal witness.
    pub static fun encodeWitnessToTape(
        _ wHashes: Span<u64>, _ wVals: Span<i64>, wCount: usize,
        _ pHashes: Span<u64>, _ pLo: Span<i64>, _ pHi: Span<i64>, pCount: usize,
        outTape: inout Span<u64>, outMeta: inout Span<usize>
    ) -> usize spec { effects no_alloc, no_recursion } {
        let lim0: usize = pCount <= pHashes.count ? pCount : pHashes.count
        let lim1: usize = lim0 <= pLo.count ? lim0 : pLo.count
        let lim2: usize = lim1 <= pHi.count ? lim1 : pHi.count
        let n: usize = lim2 <= outTape.count ? lim2 : outTape.count
        var matched: usize = 0
        var fnd = Span<u8>(stack: 1)
        for i in 0..n {
            let v: i64 = WitnessPbt.findWitnessVal(wHashes, wVals, wCount: wCount, wantHash: pHashes[i], &fnd)
            if fnd[0] != 0 {
                outTape[i] = WitnessPbt.encodeChoice(val: v, lo: pLo[i], hi: pHi[i])
                matched +%= 1
            } else {
                outTape[i] = 0
            }
        }
        if outMeta.count >= 2 {
            outMeta[0] = n
            outMeta[1] = 0
        }
        matched
    }

    /// Replays `outTape[0..meta[0])` through `(pLo, pHi)` into `outVals[0..n)`, returning replayed count.
    pub static fun replayTapeToVals(
        _ tape: Span<u64>, _ pLo: Span<i64>, _ pHi: Span<i64>,
        meta: inout Span<usize>, outVals: inout Span<i64>
    ) -> usize spec { effects no_alloc, no_recursion } {
        if meta.count < 2 { return 0 }
        let len: usize = meta[0] <= tape.count ? meta[0] : tape.count
        var n: usize = 0
        for _ in 0..len {
            let pos: usize = meta[1]
            if pos >= len || pos >= pLo.count || pos >= pHi.count || pos >= outVals.count { break }
            meta[1] = pos +% 1
            outVals[pos] = WitnessPbt.decodeChoice(raw: tape[pos], lo: pLo[pos], hi: pHi[pos])
            n +%= 1
        }
        n
    }

    /// Computes a deterministic 64-bit FNV-1a replay digest over `tape[0..len)` matching `PbtTape.digest`.
    pub static fun tapeDigest(_ tape: Span<u64>, len: usize) -> u64
    spec { effects no_alloc, no_recursion } {
        var h: u64 = 14_695_981_039_346_656_037
        let lim: usize = len <= tape.count ? len : tape.count
        for i in 0..lim {
            h = (h ^ tape[i]) *% 1_099_511_628_211
        }
        h
    }

    /// Returns `true` iff concrete value `v` lies inside the interval `[lo, hi]` respecting unbounded flags `ub` (`bit0=loInf, bit1=hiInf`).
    pub static fun isValInInterval(v: i64, lo: i64, hi: i64, ub: u64) -> bool
    spec { effects no_alloc, no_recursion } {
        ((ub & 1) != 0 || v >= lo) && ((ub & 2) != 0 || v <= hi)
    }

    private static fun pushUniqueCand(v: i64, lo: i64, hi: i64, ub: u64, out: inout Span<i64>, cnt: inout Span<usize>)
    spec { effects no_alloc, no_recursion; requires cnt.count >= 1 } {
        if cnt[0] >= out.count || !WitnessPbt.isValInInterval(v: v, lo: lo, hi: hi, ub: ub) { return }
        for i in 0..cnt[0] { if out[i] == v { return } }
        out[cnt[0]] = v
        cnt[0] +%= 1
    }

    /// Generates up to `8` distinct concrete witness candidates strictly inside `[lo, hi]` (respecting `ub`).
    /// Returns `0` when `[lo, hi]` is empty (`lo > hi` with both bounds finite).
    pub static fun pickBoundedCandidates(lo: i64, hi: i64, ub: u64, out: inout Span<i64>) -> usize
    spec { effects no_alloc, no_recursion } {
        if (ub & 3) == 0 && lo > hi { return 0 }
        var cnt = Span<usize>(stack: 1)
        if (ub & 1) == 0 {
            WitnessPbt.pushUniqueCand(v: lo, lo: lo, hi: hi, ub: ub, &out, &cnt)
            if lo < 9_223_372_036_854_775_807 { WitnessPbt.pushUniqueCand(v: lo +% 1, lo: lo, hi: hi, ub: ub, &out, &cnt) }
        }
        if (ub & 2) == 0 {
            WitnessPbt.pushUniqueCand(v: hi, lo: lo, hi: hi, ub: ub, &out, &cnt)
            if hi > (-9_223_372_036_854_775_807 -% 1) { WitnessPbt.pushUniqueCand(v: hi -% 1, lo: lo, hi: hi, ub: ub, &out, &cnt) }
        }
        WitnessPbt.pushUniqueCand(v: 0, lo: lo, hi: hi, ub: ub, &out, &cnt)
        WitnessPbt.pushUniqueCand(v: 1, lo: lo, hi: hi, ub: ub, &out, &cnt)
        WitnessPbt.pushUniqueCand(v: 11, lo: lo, hi: hi, ub: ub, &out, &cnt)
        WitnessPbt.pushUniqueCand(v: 100, lo: lo, hi: hi, ub: ub, &out, &cnt)
        WitnessPbt.pushUniqueCand(v: -1, lo: lo, hi: hi, ub: ub, &out, &cnt)
        WitnessPbt.pushUniqueCand(v: -100, lo: lo, hi: hi, ub: ub, &out, &cnt)
        if (ub & 3) == 0 && hi > lo +% 1 { WitnessPbt.pushUniqueCand(v: lo +% ((hi -% lo) / 2), lo: lo, hi: hi, ub: ub, &out, &cnt) }
        cnt[0]
    }

    /// Returns `true` iff every concrete value `vals[i]` satisfies its parameter interval `(lo[i], hi[i], ub[i])`.
    pub static fun validateModelInDomain(_ vals: Span<i64>, _ lo: Span<i64>, _ hi: Span<i64>, _ ub: Span<u64>, count: usize) -> bool
    spec { effects no_alloc, no_recursion } {
        for i in 0..count {
            if i >= vals.count || i >= lo.count || i >= hi.count || i >= ub.count { return false }
            if !WitnessPbt.isValInInterval(v: vals[i], lo: lo[i], hi: hi[i], ub: ub[i]) { return false }
        }
        true
    }
}

test "WitnessPbt bridges formal counterexample models and validates domain candidates" {
    let hX: u64 = WitnessPbt.hashVarName(b"x")
    let hY: u64 = WitnessPbt.hashVarName(b"y")
    let hZ: u64 = WitnessPbt.hashVarName(b"z")
    var wH = Span<u64>(stack: 3)
    var wV = Span<i64>(stack: 3)
    wH[0] = hY
    wV[0] = -42
    wH[1] = hX
    wV[1] = 1337
    wH[2] = hZ
    wV[2] = 9999
    var pH = Span<u64>(stack: 3)
    var pLo = Span<i64>(stack: 3)
    var pHi = Span<i64>(stack: 3)
    pH[0] = hX
    pLo[0] = 0
    pHi[0] = 4096
    pH[1] = hY
    pLo[1] = -100
    pHi[1] = 100
    pH[2] = hZ
    pLo[2] = 10
    pHi[2] = 100
    var tape = Span<u64>(stack: 8)
    var meta = Span<usize>(stack: 2)
    let matched: usize = WitnessPbt.encodeWitnessToTape(wH, wV, wCount: 3, pH, pLo, pHi, pCount: 3, &tape, &meta)
    expect(matched == 3 && meta[0] == 3 && meta[1] == 0)
    expect(tape[0] == 1337 && tape[1] == 58 && tape[2] == 90)
    var replayed = Span<i64>(stack: 3)
    let rn: usize = WitnessPbt.replayTapeToVals(tape, pLo, pHi, &meta, &replayed)
    expect(rn == 3 && replayed[0] == 1337 && replayed[1] == -42 && replayed[2] == 100)
    expect(WitnessPbt.tapeDigest(tape, len: 3) != 0)
    expect(WitnessPbt.decodeChoice(raw: WitnessPbt.encodeChoice(val: -128, lo: -128, hi: 127), lo: -128, hi: 127) == -128)
    var cands = Span<i64>(stack: 8)
    let cn: usize = WitnessPbt.pickBoundedCandidates(lo: 0, hi: 0, ub: 2, &cands)
    expect(cn >= 3 && cands[0] == 0 && cands[1] == 1)
    for k in 0..cn { expect(cands[k] >= 0) }
    expect(WitnessPbt.pickBoundedCandidates(lo: 11, hi: 4, ub: 0, &cands) == 0)
}
