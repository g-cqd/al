/// Fast Deterministic Non-Cryptographic PRNG (`SplitMix64` + `FastRandom` `Xoshiro256PlusPlus`, `proven mod`, `t883`).
///
/// **SECURITY NOTICE (CWE-338):** `FastRandom` and `SplitMix64` are **NON-CRYPTOGRAPHIC** simulation/testing PRNGs.
/// NEVER use them for keys, nonces, tokens, salts, or secrets — use `al.std.crypto.csprng.CSPRNG` instead
/// (enforced at compile time by linter rule `W0214` `insecure_prng_in_crypto_context`).
///
/// ```al
/// var r1 = FastRandom(seed: 42)
/// var r2 = FastRandom(seed: 42)
/// expect(r1.nextU64() == r2.nextU64())
/// let u: f64 = r1.nextF64()
/// expect(u >= 0.0 && u < 1.0)
/// ```
proven mod al.std.math.random

use al.std.core.protocols
use al.std.crypto.csprng
use al.std.math.float64_math
use al.std.text.string
use al.std.text.text_stream

/// Canonical deterministic 64-bit SplitMix64 seed expander & property-testing generator (`no_alloc`, `no_recursion`).
/// Used to seed `FastRandom` and for compact 64-bit reproducible test streams.
pub struct SplitMix64: TextOutputStreamable, Sendable {
    var state: u64

    /// Always `true` because `SplitMix64` is strictly seed-reproducible.
    pub static var isDeterministic: bool spec { effects no_alloc, no_recursion; ensures result == true } { true }

    /// Advances a SplitMix64 state by one golden-ratio Weyl increment (`0x9E37_79B9_7F4A_7C15`).
    @inline(always)
    pub static fun step(_ state: u64) -> u64
    spec { effects no_alloc, no_recursion; ensures result == (state +% 0x9E37_79B9_7F4A_7C15) } {
        state +% 0x9E37_79B9_7F4A_7C15
    }

    /// Finalizes a SplitMix64 state into a uniformly avalanched `u64` sample.
    @inline(always)
    pub static fun mix(_ state: u64) -> u64
    spec { effects no_alloc, no_recursion } {
        let z1: u64 = (state ^ (state >> 30)) *% 0xBF58_476D_1CE4_E5B9
        let z2: u64 = (z1 ^ (z1 >> 27)) *% 0x94D0_49BB_1331_11EB
        z2 ^ (z2 >> 31)
    }

    /// Projects `raw` into `[lo, lo + mask]` via branchless bit masking (`FormalSAT`-proven range).
    pub static fun sampleMasked(_ raw: u32, lo: u32, mask: u32) -> u32
    spec {
        effects no_alloc, no_recursion
        requires lo <= 0xFFFF_FFFF - mask
        ensures result >= lo && result <= lo + mask
    } {
        lo + (raw & mask)
    }

    /// Creates a seeded `SplitMix64` generator.
    pub init(seed: u64) spec { effects no_alloc, no_recursion; ensures result.state == seed } {
        SplitMix64(state: seed)
    }

    /// Advances internal state in place and returns the next avalanched `u64`.
    @inline(always)
    pub mutating fun next() -> u64
    spec { effects no_alloc, no_recursion } {
        self.state = SplitMix64.step(self.state)
        SplitMix64.mix(self.state)
    }

    /// Generates a uniform `bool` (`50%` true / `50%` false).
    @inline(always)
    pub mutating fun nextBool() -> bool
    spec { effects no_alloc, no_recursion } {
        (self.next() >> 63) != 0
    }

    /// Generates a uniform 53-bit `f64` in `[0.0, 1.0)`.
    @inline(always)
    pub mutating fun nextUnitF64() -> f64
    spec { effects no_alloc, no_recursion } {
        ((self.next() >> 11) as f64) * 1.1102230246251565e-16
    }

    /// Generates an unbiased uniform integer in `[0, upperBound)` (`0` when `upperBound <= 1`).
    pub mutating fun nextU64(inUpperBound upperBound: u64) -> u64
    spec { effects no_alloc, no_recursion } {
        if upperBound <= 1 { return 0 }
        let threshold: u64 = (0 -% upperBound) % upperBound
        var draw: u64 = self.next()
        while draw < threshold limit 128 { draw = self.next() }
        draw % upperBound
    }

    /// `TextOutputStreamable`: streams `"SplitMix64(state=0x<hex>)"` (`0` allocs on `TextSpanSink`).
    pub fun write(to out: inout some TextOutputStream) -> bool {
        TextStreamFmt.writeText(to: &out, b"SplitMix64(state=0x")
            && TextStreamFmt.writeHex(to: &out, self.state)
            && TextStreamFmt.writeByte(to: &out, ')')
    }

    /// Formats this generator's non-secret deterministic state summary into an owned `String`.
    pub fun toString() -> String {
        var s = String(capacity: 40)
        _ = self.write(to: &s)
        s
    }
}

/// High-speed non-cryptographic 256-bit `xoshiro256++` PRNG (Blackman & Vigna, ACM TOMS 2021).
/// Period `2^256 - 1`, passes BigCrush & PractRand 32 TB, supports `2^128`-step `jump()` for parallel streams.
/// **NON-CRYPTOGRAPHIC — NEVER USE FOR SECURITY TOKENS OR KEYS (use `CSPRNG`).**
pub struct FastRandom: RandomNumberGenerator, TextOutputStreamable, Sendable {
    var s0: u64
    var s1: u64
    var s2: u64
    var s3: u64

    /// Always `false` because `FastRandom` is a non-cryptographic simulation/testing PRNG (`CWE-338`).
    pub static var isCryptographic: bool spec { effects no_alloc, no_recursion; ensures result == false } { false }

    @inline(always)
    private static fun rotl(_ x: u64, by k: u64) -> u64
    spec { effects no_alloc, no_recursion; requires k > 0 && k < 64 } {
        (x << k) | (x >> (64 -% k))
    }

    /// Creates a deterministic `FastRandom` (`xoshiro256++`) seeded via 4 `SplitMix64` steps.
    pub init(seed: u64)
    spec { effects no_alloc, no_recursion } {
        var sm = SplitMix64(seed: seed)
        var a0: u64 = sm.next()
        let a1: u64 = sm.next()
        let a2: u64 = sm.next()
        let a3: u64 = sm.next()
        if (a0 | a1 | a2 | a3) == 0 { a0 = 0x9E37_79B9_7F4A_7C15 }
        FastRandom(s0: a0, s1: a1, s2: a2, s3: a3)
    }

    /// Seeds a `FastRandom` instance from 32 bytes of OS entropy (`CSPRNG`).
    pub static fun fromOS() throws(RandomError) -> FastRandom
    spec { effects io.rng, no_alloc, no_recursion } {
        var a0: u64 = try CSPRNG.nextU64()
        let a1: u64 = try CSPRNG.nextU64()
        let a2: u64 = try CSPRNG.nextU64()
        let a3: u64 = try CSPRNG.nextU64()
        if (a0 | a1 | a2 | a3) == 0 { a0 = 0x9E37_79B9_7F4A_7C15 }
        FastRandom(s0: a0, s1: a1, s2: a2, s3: a3)
    }

    /// Generates the next uniform 64-bit unsigned integer (`xoshiro256++`, `<= 1.0 ns/op`).
    @inline(always)
    pub mutating fun nextU64() -> u64
    spec { effects no_alloc, no_recursion } {
        let out: u64 = FastRandom.rotl(self.s0 +% self.s3, by: 23) +% self.s0
        let t: u64 = self.s1 << 17
        self.s2 ^= self.s0
        self.s3 ^= self.s1
        self.s1 ^= self.s2
        self.s0 ^= self.s3
        self.s2 ^= t
        self.s3 = FastRandom.rotl(self.s3, by: 45)
        out
    }

    /// Generates a uniform 53-bit `f64` in `[0.0, 1.0)` (`(nextU64() >> 11) * 2^-53`, Vigna recommendation).
    @inline(always)
    pub mutating fun nextF64() -> f64
    spec { effects no_alloc, no_recursion } {
        ((self.nextU64() >> 11) as f64) * 1.1102230246251565e-16
    }

    /// Generates a uniform 53-bit `f64` in `[0.0, 1.0)` (ergonomic unit-interval helper).
    @inline(always)
    pub mutating fun nextUnitF64() -> f64
    spec { effects no_alloc, no_recursion } {
        self.nextF64()
    }

    /// Generates an unbiased uniform integer in `[0, upperBound)` (`0` when `upperBound <= 1`).
    pub mutating fun nextU64(inUpperBound upperBound: u64) -> u64
    spec { effects no_alloc, no_recursion } {
        upperBound <= 1 ? 0 : self.nextBelow(bound: upperBound)
    }

    /// Generates a uniform `bool` (`50%` true / `50%` false).
    @inline(always)
    pub mutating fun nextBool() -> bool
    spec { effects no_alloc, no_recursion } {
        (self.nextU64() >> 63) != 0
    }

    /// Generates an unbiased uniform integer in `[0, bound)` via threshold rejection sampling (zero modulo bias).
    pub mutating fun nextBelow(bound: u64) -> u64
    spec {
        effects no_alloc, no_recursion
        requires bound > 0
        ensures result < bound
    } {
        if bound == 1 { return 0 }
        let threshold: u64 = (0 -% bound) % bound
        var draw: u64 = self.nextU64()
        while draw < threshold limit 128 {
            draw = self.nextU64()
        }
        draw % bound
    }

    /// Generates an unbiased uniform integer in `[lower, upper)` (`lower < upper`).
    pub mutating fun nextInRange(lower: u64, upper: u64) -> u64
    spec {
        effects no_alloc, no_recursion
        requires lower < upper
        ensures result >= lower && result < upper
    } {
        lower +% self.nextBelow(bound: upper -% lower)
    }

    /// Generates a Gaussian `N(mean, standardDeviation^2)` sample via Box-Muller using `Math64`.
    pub mutating fun nextNormal(mean: f64 = 0.0, standardDeviation: f64 = 1.0) -> f64
    spec { effects no_alloc, no_recursion } {
        var u1: f64 = self.nextF64()
        if u1 < 1.0e-300 { u1 = 1.0e-300 }
        let u2: f64 = self.nextF64()
        let z: f64 = Math64.sqrt(-2.0 * Math64.ln(u1)) * Math64.cos(6.28318530717958647692 * u2)
        mean + standardDeviation * z
    }

    /// Advances the generator by `2^128` steps (Blackman & Vigna jump polynomial) to spawn disjoint parallel streams.
    pub mutating fun jump()
    spec { effects no_alloc, no_recursion } {
        let jc: Span<u64> = [0x180E_C6D3_3CFD_0ABA, 0xD5A6_1266_F0C9_392C, 0xA958_2618_E03F_C9AA, 0x39AB_DC45_29B1_661C]
        var t0: u64 = 0
        var t1: u64 = 0
        var t2: u64 = 0
        var t3: u64 = 0
        for i in 0..4 {
            let word: u64 = jc[i]
            for b in 0..64 {
                if ((word >> (b as u64)) & 1) != 0 {
                    t0 ^= self.s0
                    t1 ^= self.s1
                    t2 ^= self.s2
                    t3 ^= self.s3
                }
                let _skip: u64 = self.nextU64()
            }
        }
        self.s0 = t0
        self.s1 = t1
        self.s2 = t2
        self.s3 = t3
    }

    /// Unbiased in-place Fisher-Yates shuffle over `values`.
    pub mutating fun shuffle(values: inout Span<u64>)
    spec { effects no_alloc, no_recursion } {
        if values.count < 2 { return }
        var i: usize = values.count -% 1
        while i > 0 limit values.count {
            let j = self.nextBelow(bound: (i +% 1) as u64) as usize
            let tmp: u64 = values[i]
            values[i] = values[j]
            values[j] = tmp
            i -%= 1
        }
    }

    /// `TextOutputStreamable`: streams `"FastRandom(s0=0x<hex>, s1=0x<hex>)"` (`0` allocs on `TextSpanSink`).
    pub fun write(to out: inout some TextOutputStream) -> bool {
        TextStreamFmt.writeText(to: &out, b"FastRandom(s0=0x")
            && TextStreamFmt.writeHex(to: &out, self.s0)
            && TextStreamFmt.writeText(to: &out, b", s1=0x")
            && TextStreamFmt.writeHex(to: &out, self.s1)
            && TextStreamFmt.writeByte(to: &out, ')')
    }

    /// Formats this generator's non-secret deterministic state summary into an owned `String`.
    pub fun toString() -> String {
        var s = String(capacity: 64)
        _ = self.write(to: &s)
        s
    }
}

/// Zero-vtable generic random helpers over `inout some RandomNumberGenerator` (`FastRandom`, `CSPRNG`, etc.).
pub struct RandomOps: Sendable {
    /// Generates an unbiased uniform integer in `[0, upperBound)` via rejection sampling over any `RandomNumberGenerator`.
    /// Returns `0` when `upperBound <= 1`.
    pub static fun nextInRange(_ rng: inout some RandomNumberGenerator, upperBound: u64) -> u64
    spec { effects no_alloc, no_recursion } {
        if upperBound <= 1 { return 0 }
        let threshold: u64 = (0 -% upperBound) % upperBound
        var draw: u64 = rng.nextU64()
        while draw < threshold limit 128 {
            draw = rng.nextU64()
        }
        draw % upperBound
    }
}

test "FastRandom repeatability, 53-bit [0,1), unbiased nextBelow, Box-Muller Normal, 2^128 jump & RandomOps" {
    var a = FastRandom(seed: 1337)
    var b = FastRandom(seed: 1337)
    expect(a.nextU64() == b.nextU64() && a.nextU64() == b.nextU64())
    var c = FastRandom(seed: 1337)
    c.jump()
    expect(c.nextU64() != a.nextU64())
    var bins = Span<u32>(stack: 10)
    for _ in 0..2000 {
        let u: f64 = a.nextF64()
        expect(u >= 0.0 && u < 1.0)
        let bucket = a.nextBelow(bound: 10) as usize
        expect(bucket < 10)
        bins[bucket] +%= 1
    }
    for i in 0..10 { expect(bins[i] >= 120 && bins[i] <= 280) }
    let z: f64 = a.nextNormal(mean: 5.0, standardDeviation: 2.0)
    expect(Math64.isFinite(z))
    var cs = CSPRNG()
    expect(!FastRandom.isCryptographic && CSPRNG.isCryptographic)
    expect(RandomOps.nextInRange(&a, upperBound: 97) < 97 && RandomOps.nextInRange(&cs, upperBound: 97) < 97)
}
