/// Pure-`al` **Zero-Alloc Conjecture Choice-Stream Property-Testing Tape (`std/testing/pbt_tape.al`)**.
///
/// Implements the Hypothesis Conjecture IR paradigm (MacIver & Donaldson, ECOOP 2020) inside a
/// fixed stack-backed `Span<u64>` (`proven mod`, `effects no_alloc, no_recursion`):
///   - Generators read normalized choices from `PbtTape` instead of calling an RNG directly.
///   - Any composite structure (graphs, intervals, LRAT steps, sorted arrays) is automatically
///     shrunk by generic tape passes (`ddmin` chunk deletion, block zeroing, and binary minimization)
///     with **zero per-type shrinker code** and **100% preservation of generator invariants**.
///
/// ```al
/// var rng = SplitMix64(seed: 42)
/// var tape = Span<u64>(stack: 32)
/// var meta: Span<usize> = [0, 0]
/// let x: u64 = PbtTape.drawRecord(&rng, lo: 10, hi: 100, &tape, &meta)
/// expect(x >= 10 && x <= 100 && meta[0] == 1)
/// ```
proven mod al.std.testing.pbt_tape

use al.std.testing.property

/// Zero-allocation Conjecture choice-stream recorder, replayer, and generic tape shrinker.
pub struct PbtTape: Sendable {
    /// Records one deterministic choice in `[lo, hi]` from `rng` into `tape[meta[0]]`, advancing `meta[0]`.
    pub static fun drawRecord(
        rng: inout SplitMix64,
        lo: u64,
        hi: u64,
        tape: inout Span<u64>,
        meta: inout Span<usize>
    ) -> u64
    spec {
        effects no_alloc, no_recursion
        requires lo <= hi && meta.count >= 2
        ensures result >= lo && result <= hi
    } {
        let span: u64 = hi -% lo
        let raw: u64 = rng.next()
        let delta: u64 = span == 0xFFFF_FFFF_FFFF_FFFF ? raw : (raw % (span +% 1))
        let pos: usize = meta[0]
        if pos < tape.count {
            tape[pos] = delta
            meta[0] = pos +% 1
        }
        lo +% delta
    }

    /// Replays one choice in `[lo, hi]` from `tape[meta[1]]` (`meta[0]` = tapeLen, `meta[1]` = cursor).
    /// Clamps any mutated tape slot safely into `[lo, hi]` and sets `outExhausted[0] = 1` on EOF.
    pub static fun drawReplay(
        _ tape: Span<u64>,
        lo: u64,
        hi: u64,
        meta: inout Span<usize>,
        outExhausted: inout Span<u8>
    ) -> u64
    spec {
        effects no_alloc, no_recursion
        requires lo <= hi && meta.count >= 2 && outExhausted.count >= 1
        ensures result >= lo && result <= hi
    } {
        let len: usize = meta[0]
        let pos: usize = meta[1]
        if pos >= len || pos >= tape.count {
            outExhausted[0] = 1
            return lo
        }
        meta[1] = pos +% 1
        let span: u64 = hi -% lo
        let raw: u64 = tape[pos]
        let delta: u64 = span == 0xFFFF_FFFF_FFFF_FFFF ? raw : (raw <= span ? raw : (raw % (span +% 1)))
        lo +% delta
    }

    /// Copies `src[0..len)` into `dst[0..len)` deleting the slice `[delStart..delStart+delCount)` (`ddmin` step).
    /// Returns the new tape length (`len - delCount`).
    pub static fun deleteChunk(
        _ src: Span<u64>,
        len: usize,
        delStart: usize,
        delCount: usize,
        dst: inout Span<u64>
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires len <= src.count && len <= dst.count
    } {
        if delCount == 0 || delStart >= len {
            for i in 0..len {
                dst[i] = src[i]
            }
            return len
        }
        let delEnd: usize = (delStart +% delCount) <= len ? (delStart +% delCount) : len
        var outPos: usize = 0
        for i in 0..delStart {
            dst[outPos] = src[i]
            outPos +%= 1
        }
        for i in delEnd..len {
            dst[outPos] = src[i]
            outPos +%= 1
        }
        outPos
    }

    /// Copies `src[0..len)` into `dst[0..len)` zeroing the contiguous block `[zeroStart..zeroStart+zeroCount)`.
    pub static fun zeroChunk(
        _ src: Span<u64>,
        len: usize,
        zeroStart: usize,
        zeroCount: usize,
        dst: inout Span<u64>
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires len <= src.count && len <= dst.count
    } {
        for i in 0..len {
            let inZero: bool = i >= zeroStart && i < zeroStart +% zeroCount
            dst[i] = inZero ? 0 : src[i]
        }
        len
    }

    /// Copies `src[0..len)` into `dst[0..len)` and halves slot `slotIdx` toward `0` (`v >> 1`, or `0` if `v == 1`).
    /// Returns `true` iff `dst[slotIdx] < src[slotIdx]`.
    pub static fun halveSlot(
        _ src: Span<u64>,
        len: usize,
        slotIdx: usize,
        dst: inout Span<u64>
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        requires len <= src.count && len <= dst.count
    } {
        if slotIdx >= len || src[slotIdx] == 0 {
            return false
        }
        for i in 0..len {
            dst[i] = src[i]
        }
        let v: u64 = src[slotIdx]
        dst[slotIdx] = v == 1 ? 0 : (v >> 1)
        true
    }

    /// Computes a deterministic 64-bit FNV-1a digest of `tape[0..len)` for compact replay logging.
    pub static fun digest(_ tape: Span<u64>, len: usize) -> u64
    spec {
        effects no_alloc, no_recursion
        requires len <= tape.count
    } {
        var h: u64 = 14695981039346656037
        for i in 0..len {
            h = (h ^ tape[i]) *% 1099511628211
        }
        h
    }
}

suite "std.testing.pbt_tape — Zero-Alloc Conjecture Choice-Stream Tape Shrinking" {
    test "generically shrinks a 10-edge graph tape to a minimal 1-edge negative self-loop" {
        // Record 30 choices (10 triples of (u in 0..3, v in 0..3, w_raw in 0..20 => w = w_raw - 10))
        // with a planted negative self-loop at triple #7 so the tape triggers a negative cycle.
        var rng = SplitMix64(seed: 2026)
        var tape = Span<u64>(stack: 64)
        var cand = Span<u64>(stack: 64)
        var meta: Span<usize> = [0, 0]
        for _t in 0..10 {
            let _u: u64 = PbtTape.drawRecord(&rng, lo: 0, hi: 3, &tape, &meta)
            let _v: u64 = PbtTape.drawRecord(&rng, lo: 0, hi: 3, &tape, &meta)
            let _w: u64 = PbtTape.drawRecord(&rng, lo: 0, hi: 20, &tape, &meta)
        }
        // Plant guaranteed negative self-loop (u=2, v=2, w_raw=4 => w=-6) at edge #7
        tape[21] = 2
        tape[22] = 2
        tape[23] = 4
        var curLen: usize = meta[0]
        expect(curLen == 30)
        // Helper predicate inline: does decoded tape contain a self-loop (u==v && w_raw < 10)?
        // Pass 1: generic ddmin chunk deletion (chunk size 3) shrinks 30 choices -> 3 choices!
        for _round in 0..12 {
            var shrunk: bool = false
            var pos: usize = 0
            for _step in 0..16 {
                if pos +% 3 > curLen {
                    break
                }
                let nLen: usize = PbtTape.deleteChunk(tape, len: curLen, delStart: pos, delCount: 3, &cand)
                var hasSelfNeg: bool = false
                var j: usize = 0
                for _e in 0..16 {
                    if j +% 3 > nLen {
                        break
                    }
                    if cand[j] == cand[j +% 1] && cand[j +% 2] < 10 {
                        hasSelfNeg = true
                        break
                    }
                    j +%= 3
                }
                if hasSelfNeg {
                    for k in 0..nLen {
                        tape[k] = cand[k]
                    }
                    curLen = nLen
                    shrunk = true
                } else {
                    pos +%= 3
                }
            }
            if !shrunk {
                break
            }
        }
        expect(curLen == 3)
        // Pass 2: generic slot halving shrinks (u=2, v=2, w_raw=4) -> (u=0, v=0, w_raw=0)!
        for slot in 0..3 {
            for _h in 0..8 {
                if !PbtTape.halveSlot(tape, len: curLen, slotIdx: slot, &cand) {
                    break
                }
                // Keep (u == v && w_raw < 10): slot 0/1 may temporarily differ unless both zeroed together
                if cand[0] == cand[1] && cand[2] < 10 {
                    for k in 0..curLen {
                        tape[k] = cand[k]
                    }
                } else {
                    break
                }
            }
        }
        // Pass 3: block zeroing of (u, v) shrinks (2, 2, 0) -> (0, 0, 0)!
        let _zl: usize = PbtTape.zeroChunk(tape, len: curLen, zeroStart: 0, zeroCount: 2, &cand)
        if cand[0] == cand[1] && cand[2] < 10 {
            for k in 0..curLen {
                tape[k] = cand[k]
            }
        }
        expect(tape[0] == 0 && tape[1] == 0 && tape[2] == 0)
        expect(PbtTape.digest(tape, len: curLen) != 0)
    }
}
