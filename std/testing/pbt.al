/// `al` **Deterministic Property-Based Testing, Shrinking, Replay Tokens & Resource Budgets**
/// (`std/testing/pbt.al`).
///
/// Built on `al.std.testing.property.SplitMix64` (`proven mod`, `no_alloc`, `no_recursion`):
///   - `PbtGen`: deterministic edge-biased generators (`0`, `±1`, `lo`, `hi`, `i64.min/max`, uniform).
///   - `PbtShrink`: deterministic binary-search & delta shrinkers for `u64`, `i64`, and `(u64, u64)` pairs.
///   - `PbtReplay`: compact 64-bit replay token packing `(seed32, trial16, shrinkSteps16)` for exact
///     `--seed` / `--replay` counterexample reproduction.
///   - `PbtBudget`: deterministic allocation & step budget verifier (`@budget(max_heap_allocs: 0)` parity).
///
/// ```al
/// var rng = SplitMix64(seed: 42)
/// let x: u64 = PbtGen.u64InRange(&rng, trial: 0, lo: 10, hi: 100)
/// let tok: u64 = PbtReplay.encode(seed32: 42, trial: 0, shrinks: 3)
/// expect(x == 10 && PbtReplay.seedOf(tok) == 42 && PbtReplay.shrinksOf(tok) == 3)
/// ```
proven mod al.std.testing.pbt

use al.std.testing.property
use al.std.text.string
use al.std.text.text_stream

/// Edge-biased deterministic property-test input generators backed by [[SplitMix64]].
pub struct PbtGen: Sendable {
    /// Generates a deterministic `u64` in `[lo, hi]` (inclusive), biasing early trials toward `lo`, `hi`, `lo+1`, `hi-1`.
    pub static fun u64InRange(rng: inout SplitMix64, trial: u32, lo: u64, hi: u64) -> u64
    spec {
        effects no_alloc, no_recursion
        requires lo <= hi
        ensures result >= lo && result <= hi
    } {
        if lo == hi {
            return lo
        }
        if trial == 0 {
            return lo
        }
        if trial == 1 {
            return hi
        }
        if trial == 2 {
            return lo +% 1
        }
        if trial == 3 {
            return hi -% 1
        }
        let span: u64 = hi -% lo
        let raw: u64 = rng.next()
        if span == 0xFFFF_FFFF_FFFF_FFFF {
            return raw
        }
        lo +% (raw % (span +% 1))
    }

    private static fun clampI64(_ v: i64, lo: i64, hi: i64) -> i64
    spec { effects no_alloc, no_recursion } {
        v < lo ? lo : (v > hi ? hi : v)
    }

    /// Generates a deterministic signed `i64` in `[lo, hi]` (inclusive), biasing early trials toward
    /// boundary values (`lo`, `hi`, `0`, `-1`, `1` when in range).
    pub static fun i64InRange(rng: inout SplitMix64, trial: u32, lo: i64, hi: i64) -> i64
    spec {
        effects no_alloc, no_recursion
        requires lo <= hi
    } {
        if lo == hi || trial == 0 {
            return lo
        }
        if trial == 1 {
            return hi
        }
        if trial == 2 {
            return PbtGen.clampI64(0, lo: lo, hi: hi)
        }
        if trial == 3 {
            return PbtGen.clampI64(-1, lo: lo, hi: hi)
        }
        if trial == 4 {
            return PbtGen.clampI64(1, lo: lo, hi: hi)
        }
        let uLo: u64 = (lo as u64) ^ 0x8000_0000_0000_0000
        let uHi: u64 = (hi as u64) ^ 0x8000_0000_0000_0000
        let span: u64 = uHi -% uLo
        let raw: u64 = rng.next()
        let picked: u64 = span == 0xFFFF_FFFF_FFFF_FFFF ? raw : (uLo +% (raw % (span +% 1)))
        (picked ^ 0x8000_0000_0000_0000) as i64
    }

    /// Generates a deterministic boolean (`50%` true / `50%` false, with trials `0`/`1` covering both).
    pub static fun boolVal(rng: inout SplitMix64, trial: u32) -> bool
    spec { effects no_alloc, no_recursion } {
        if trial == 0 {
            return false
        }
        if trial == 1 {
            return true
        }
        (rng.next() & 1) != 0
    }
}

/// Deterministic counterexample shrinkers converging toward `0` (or `target`) in `O(log N)` steps.
pub struct PbtShrink: Sendable {
    /// Produces the next smaller `u64` shrink candidate moving halfway from `cur` toward `target`.
    /// Returns `cur` unchanged when `cur == target`.
    pub static fun stepTowardU64(cur: u64, target: u64) -> u64
    spec {
        effects no_alloc, no_recursion
        requires cur >= target
        ensures result >= target && result <= cur
    } {
        if cur <= target {
            return target
        }
        let diff: u64 = cur -% target
        if diff == 1 {
            return target
        }
        target +% (diff >> 1)
    }

    /// Produces the next smaller `i64` shrink candidate moving halfway toward `0`.
    pub static fun stepTowardZeroI64(_ cur: i64) -> i64
    spec { effects no_alloc, no_recursion } {
        if cur == 0 {
            return 0
        }
        if cur == 1 || cur == -1 {
            return 0
        }
        cur / 2
    }

    /// Emits up to `maxOut` deterministic `u64` shrink candidates from `failing` down toward `lo`
    /// (`lo`, `lo+1`, binary halving steps, `failing-1`), returning the count written into `out`.
    pub static fun candidatesU64(failing: u64, lo: u64, out: inout Span<u64>, maxOut: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires failing >= lo && maxOut <= out.count
        ensures result <= maxOut
    } {
        if failing <= lo || maxOut == 0 {
            return 0
        }
        var n: usize = 0
        out[n] = lo
        n +%= 1
        var cur: u64 = failing
        for _step in 0..64 {
            if n >= maxOut || cur <= lo {
                break
            }
            let mid: u64 = PbtShrink.stepTowardU64(cur: cur, target: lo)
            if mid > lo && mid < failing {
                out[n] = mid
                n +%= 1
            }
            if mid == cur {
                break
            }
            cur = mid
        }
        if n < maxOut && failing -% 1 > lo {
            out[n] = failing -% 1
            n +%= 1
        }
        n
    }
}

/// Compact deterministic 64-bit replay token packing `(seed32 | trial16 | shrinks16)` for `--seed` / `--replay`.
pub struct PbtReplay: Sendable {
    /// Packs `seed32`, `trial` (`0..65535`), and `shrinks` (`0..65535`) into one 64-bit replay token.
    pub static fun encode(seed32: u32, trial: u16, shrinks: u16) -> u64
    spec { effects no_alloc, no_recursion } {
        ((seed32 as u64) << 32) | ((trial as u64) << 16) | (shrinks as u64)
    }

    /// Extracts the 32-bit PRNG seed from a packed replay token.
    pub static fun seedOf(_ token: u64) -> u32
    spec { effects no_alloc, no_recursion } {
        (token >> 32) as u32
    }

    /// Extracts the failing 16-bit trial index from a packed replay token.
    pub static fun trialOf(_ token: u64) -> u16
    spec { effects no_alloc, no_recursion } {
        ((token >> 16) & 0xFFFF) as u16
    }

    /// Extracts the 16-bit shrink step count from a packed replay token.
    pub static fun shrinksOf(_ token: u64) -> u16
    spec { effects no_alloc, no_recursion } {
        (token & 0xFFFF) as u16
    }

    /// Reconstructs the exact `SplitMix64` generator state at `trial` for a given 32-bit `seed`.
    pub static fun fastForward(seed32: u32, toTrial: u32, drawsPerTrial: u32) -> SplitMix64
    spec { effects no_alloc, no_recursion } {
        var rng = SplitMix64(seed: seed32 as u64)
        let skip: usize = (toTrial as usize) *% (drawsPerTrial as usize)
        for _i in 0..skip {
            let _unused: u64 = rng.next()
        }
        rng
    }

    /// Unpacks a 64-bit replay token into a `TextOutputStreamable` failing `PropertyResult`.
    pub static fun toResult(_ token: u64) -> PropertyResult
    spec { effects no_alloc, no_recursion } {
        PropertyResult.fail(
            atCase: PbtReplay.trialOf(token) as u32,
            seed: PbtReplay.seedOf(token) as u64,
            shrinkSteps: PbtReplay.shrinksOf(token) as u32
        )
    }

    /// Streams a packed replay token as `"FAIL at case #<trial> (seed=0x<hex>, shrunk=<n>)"` into any `TextOutputStream` (`0` allocs).
    pub static fun writeToken(to out: inout some TextOutputStream, _ token: u64) -> bool
    spec { effects no_alloc, no_recursion } {
        var tb = Span<u8>(stack: 16)
        var sb = Span<u8>(stack: 16)
        var shb = Span<u8>(stack: 16)
        let tn: usize = TextFormatBuf.formatU64(PbtReplay.trialOf(token) as u64, into: &tb)
        let sn: usize = TextFormatBuf.formatHex(PbtReplay.seedOf(token) as u64, into: &sb)
        let shn: usize = TextFormatBuf.formatU64(PbtReplay.shrinksOf(token) as u64, into: &shb)
        out.write(text: b"FAIL at case #")
            && out.write(text: tb[0..tn])
            && out.write(text: b" (seed=0x")
            && out.write(text: sb[0..sn])
            && out.write(text: b", shrunk=")
            && out.write(text: shb[0..shn])
            && out.write(text: b")")
    }

    /// Formats a packed 64-bit replay token into an owned `String` (zero caller scratch).
    pub static fun formatToken(_ token: u64) -> String {
        var s = String(capacity: 64)
        _ = PbtReplay.writeToken(to: &s, token)
        s
    }
}

/// Typed `TextOutputStreamable` wrapper around a packed 64-bit PBT replay token (`0`-alloc formatting).
pub struct PbtReplayToken: Equatable, TextOutputStreamable, Sendable {
    /// Raw packed `(seed32 | trial16 | shrinks16)` token.
    pub let raw: u64

    /// Encodes `(seed32, trial, shrinks)` into a `PbtReplayToken`.
    pub static fun from(seed32: u32, trial: u16, shrinks: u16) -> PbtReplayToken
    spec { effects no_alloc, no_recursion } {
        PbtReplayToken(raw: PbtReplay.encode(seed32: seed32, trial: trial, shrinks: shrinks))
    }

    /// `TextOutputStreamable`: writes `"FAIL at case #<trial> (seed=0x<hex>, shrunk=<n>)"` straight into `out` (`0` allocs).
    pub fun write(to out: inout some TextOutputStream) -> bool
    spec { effects no_alloc, no_recursion } {
        PbtReplay.writeToken(to: &out, self.raw)
    }

    /// Formats this replay token into an owned `String`.
    pub fun toString() -> String { PbtReplay.formatToken(self.raw) }
}

/// Deterministic `@budget`-style resource budget tracker (`maxHeapAllocs`, `maxSteps`).
pub struct PbtBudget: TextOutputStreamable, Sendable {
    /// Maximum permitted heap allocations (`0` enforces strict zero-alloc execution).
    pub let maxHeapAllocs: u64
    /// Maximum permitted logical work steps (`0` disables step cap).
    pub let maxSteps: u64
    /// Observed heap allocations recorded during the test.
    pub var usedHeapAllocs: u64
    /// Observed logical work steps recorded during the test.
    pub var usedSteps: u64

    /// Creates a fresh zeroed resource budget with caps `(maxHeapAllocs, maxSteps)`.
    pub init(maxHeapAllocs: u64, maxSteps: u64)
    spec {
        effects no_alloc, no_recursion
        ensures result.usedHeapAllocs == 0 && result.usedSteps == 0
    } {
        PbtBudget(maxHeapAllocs: maxHeapAllocs, maxSteps: maxSteps, usedHeapAllocs: 0, usedSteps: 0)
    }

    /// Records `count` heap allocations.
    pub mutating fun recordAlloc(_ count: u64 = 1)
    spec { effects no_alloc, no_recursion } {
        self.usedHeapAllocs +%= count
    }

    /// Records `count` logical work steps.
    pub mutating fun recordSteps(_ count: u64 = 1)
    spec { effects no_alloc, no_recursion } {
        self.usedSteps +%= count
    }

    /// Returns `true` iff both `usedHeapAllocs <= maxHeapAllocs` and (`maxSteps == 0 || usedSteps <= maxSteps`).
    pub fun withinBudget() -> bool
    spec { effects no_alloc, no_recursion } {
        self.usedHeapAllocs <= self.maxHeapAllocs && (self.maxSteps == 0 || self.usedSteps <= self.maxSteps)
    }

    /// `TextOutputStreamable`: writes `"Budget(allocs=<u>/<m>, steps=<u>/<m>)"` straight into `out` (`0` allocs).
    pub fun write(to out: inout some TextOutputStream) -> bool
    spec { effects no_alloc, no_recursion } {
        var a1 = Span<u8>(stack: 24)
        var a2 = Span<u8>(stack: 24)
        var s1 = Span<u8>(stack: 24)
        var s2 = Span<u8>(stack: 24)
        let n1: usize = TextFormatBuf.formatU64(self.usedHeapAllocs, into: &a1)
        let n2: usize = TextFormatBuf.formatU64(self.maxHeapAllocs, into: &a2)
        let n3: usize = TextFormatBuf.formatU64(self.usedSteps, into: &s1)
        let n4: usize = TextFormatBuf.formatU64(self.maxSteps, into: &s2)
        out.write(text: b"Budget(allocs=") && out.write(text: a1[0..n1]) && out.write(text: b"/") && out.write(text: a2[0..n2])
            && out.write(text: b", steps=") && out.write(text: s1[0..n3]) && out.write(text: b"/") && out.write(text: s2[0..n4])
            && out.write(text: b")")
    }

    /// Formats this budget status into an owned `String`.
    pub fun toString() -> String {
        var s = String(capacity: 64)
        _ = self.write(to: &s)
        s
    }
}

suite "std.testing.pbt — Deterministic Property Testing, Shrinking, Replay & Budgets" {
    test "deterministic SplitMix64 generators, binary shrinking, replay token round-trip & zero-alloc budget" {
        var rng1 = SplitMix64(seed: 0xC0DE_2026)
        var rng2 = SplitMix64(seed: 0xC0DE_2026)
        var budget = PbtBudget(maxHeapAllocs: 0, maxSteps: 256)
        var firstFail: u64 = 0
        var failTrial: u16 = 0
        for t in 0..64 {
            let a: u64 = PbtGen.u64InRange(&rng1, trial: t as u32, lo: 10, hi: 1000)
            let b: u64 = PbtGen.u64InRange(&rng2, trial: t as u32, lo: 10, hi: 1000)
            expect(a == b && a >= 10 && a <= 1000)
            budget.recordSteps(1)
            if firstFail == 0 && a >= 500 {
                firstFail = a
                failTrial = t as u16
            }
        }
        expect(budget.withinBudget())
        expect(firstFail >= 500)
        // Shrink `firstFail` down to the minimal value still violating `< 500` (must converge to exactly 500)
        var cur: u64 = firstFail
        var shrinks: u16 = 0
        var cands = Span<u64>(stack: 16)
        for _round in 0..32 {
            let n: usize = PbtShrink.candidatesU64(failing: cur, lo: 10, &cands, maxOut: 16)
            var improved = false
            for j in 0..n {
                if cands[j] >= 500 && cands[j] < cur {
                    cur = cands[j]
                    shrinks +%= 1
                    improved = true
                    break
                }
            }
            if !improved {
                break
            }
        }
        expect(cur == 500)
        // Replay token round-trip
        let tok: u64 = PbtReplay.encode(seed32: 0x1234_5678, trial: failTrial, shrinks: shrinks)
        expect(PbtReplay.seedOf(tok) == 0x1234_5678)
        expect(PbtReplay.trialOf(tok) == failTrial)
        expect(PbtReplay.shrinksOf(tok) == shrinks)
        // Signed generator covers boundaries & budget rejects heap alloc when maxHeapAllocs == 0
        var rngS = SplitMix64(seed: 7)
        expect(PbtGen.i64InRange(&rngS, trial: 0, lo: -50, hi: 50) == -50)
        expect(PbtGen.i64InRange(&rngS, trial: 1, lo: -50, hi: 50) == 50)
        expect(PbtGen.i64InRange(&rngS, trial: 2, lo: -50, hi: 50) == 0)
        budget.recordAlloc(1)
        expect(!budget.withinBudget())
    }
}
