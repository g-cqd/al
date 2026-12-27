/// Deterministic property-testing randomness (`RandomSource`, canonical `SplitMix64` from `std/math/random.al`,
/// and `FixedRandom`) with `FormalSAT`-proven range bounds (`t883`).
///
/// ```al
/// var r1 = SplitMix64(seed: 1337)
/// var r2 = SplitMix64(seed: 1337)
/// expect(r1.next() == r2.next())
/// ```
proven mod al.std.testing.property

use al.std.math.random

/// Protocol seam for randomness ([[SplitMix64]] for seeded property testing,
/// [[FixedRandom]] for deterministic boundary-case test doubles).
pub protocol RandomSource {
    static var isDeterministic: bool { get }
    static fun sampleMasked(_ raw: u32, lo: u32, mask: u32) -> u32
    spec {
        requires lo <= 0xFFFF_FFFF - mask
        ensures result >= lo && result <= lo + mask
    }
}

/// Deterministic constant-value test double implementing [[RandomSource]] for exact boundary tests.
pub struct FixedRandom: RandomSource {
    let fixedValue: u64
    var draws: u32

    /// Always returns `true` because [[FixedRandom]] yields a constant fixed sequence.
    pub static var isDeterministic: bool
    spec { ensures result == true } { true }

    /// Creates a [[FixedRandom]] double that returns `value` on every `draw()`.
    pub init(_ value: u64)
    spec {
        ensures result.fixedValue == value
        ensures result.draws == 0
    } {
        FixedRandom(fixedValue: value, draws: 0)
    }

    /// Increments the draw counter and returns `fixedValue`.
    pub mutating fun draw() -> u64
    spec { ensures result == self.fixedValue } {
        self.draws +%= 1
        self.fixedValue
    }

    /// Projects `raw` into `[lo, lo + mask]` satisfying the [[RandomSource]] law.
    pub static fun sampleMasked(_ raw: u32, lo: u32, mask: u32) -> u32
    spec {
        requires lo <= 0xFFFF_FFFF - mask
        ensures result >= lo && result <= lo + mask
    } {
        lo + (raw & mask)
    }
}

suite "RandomSource, SplitMix64 & FixedRandom" {
    test "SplitMix64 is seed-reproducible and stays in masked bounds" for seed in [1, 42, 1337] {
        var rng1 = SplitMix64(seed: seed as u64)
        var rng2 = SplitMix64(seed: seed as u64)
        let r1: u64 = rng1.next()
        let r2: u64 = rng2.next()
        let bounded: u32 = SplitMix64.sampleMasked(r1 as u32, lo: 10, mask: 15)
        expect(SplitMix64.isDeterministic)
        expect(r1 == r2)
        expect(bounded >= 10 && bounded <= 25)
    }

    test "FixedRandom returns exact constant values and tracks draw counts" {
        var fixed = FixedRandom(0xCAFE_BABE)
        let first: u64 = fixed.draw()
        let second: u64 = fixed.draw()
        let projected: u32 = FixedRandom.sampleMasked(first as u32, lo: 100, mask: 7)
        expect(FixedRandom.isDeterministic)
        expect(first == 0xCAFE_BABE && second == 0xCAFE_BABE && fixed.draws == 2)
        expect(projected >= 100 && projected <= 107)
    }
}
