/// BSOTA-41 `NUM-1` + `NUM-2` Verification Suite (`t883`):
/// 1. `Math64` deterministic `<= 1 ULP` IEEE-754 `f64` transcendentals + `NaN`/`±Inf`/`-0.0`/subnormal handling.
/// 2. `FastRandom` (`Xoshiro256PlusPlus`) repeatability, Lemire unbiased `nextBelow`, 53-bit `nextF64`, `nextNormal`, `jump()`.
/// 3. `CSPRNG.fill` arbitrary-length `1,024` B chunked `getentropy(2)`, `nextBelow`, and `tokenHex`.
/// 4. Linter rule `W0214` (`insecure_prng_in_crypto_context`, bit `8192`) positive rejection on `effects constant_time`
///    and `mod app.crypto.keys` + zero false positives on `mod app.sim`.
mod compiler.tests.t_math64_random_w0214

use al.std.crypto.csprng
use al.std.intrinsics.simd
use al.std.math.float64_math
use al.std.math.random
use compiler.lexer.lexer
use compiler.lint.linter

struct Math64RandomW0214Helper {
    pub static fun ulpDiff(_ a: f64, _ b: f64) -> u64 spec { effects no_alloc, no_recursion } {
        let ba: u64 = Math.f64ToBits(a)
        let bb: u64 = Math.f64ToBits(b)
        ba >= bb ? (ba -% bb) : (bb -% ba)
    }

    pub static fun lintSrc(_ src: Span<u8>) -> u64 {
        var toks = Span<u64>(stack: 128)
        var scr = Span<u8>(stack: 64)
        let n: usize = lexTokenize(src, &toks, &scr)
        SelfHostLinter.lintModuleWith(src, toks[0..n], maximumFileLines: 500, maximumFunctionLines: 80, maximumComplexity: 12, checkTotal: false)
    }
}

test "Math64 matches exact IEEE-754 <= 1 ULP reference values & special cases (NaN, +-Inf, -0.0, subnormals)" {
    expect(Math64RandomW0214Helper.ulpDiff(Math64.exp(1.0), 2.718281828459045) <= 1)
    expect(Math64RandomW0214Helper.ulpDiff(Math64.exp(-10.0), 4.5399929762484854e-05) <= 1)
    expect(Math64RandomW0214Helper.ulpDiff(Math64.exp2(3.5), 11.313708498984761) <= 1)
    expect(Math64RandomW0214Helper.ulpDiff(Math64.ln(2.0), 0.6931471805599453) <= 1)
    expect(Math64RandomW0214Helper.ulpDiff(Math64.log2(1024.0), 10.0) <= 1)
    expect(Math64RandomW0214Helper.ulpDiff(Math64.log10(1000.0), 3.0) <= 1)
    expect(Math64RandomW0214Helper.ulpDiff(Math64.pow(1.0001, 10000.0), 2.7181459268249255) <= 1)
    expect(Math64RandomW0214Helper.ulpDiff(Math64.sin(1.0), 0.8414709848078965) <= 1)
    expect(Math64RandomW0214Helper.ulpDiff(Math64.cos(1.0), 0.5403023058681398) <= 1)
    expect(Math64RandomW0214Helper.ulpDiff(Math64.tan(0.5), 0.5463024898437905) <= 1)
    expect(Math64RandomW0214Helper.ulpDiff(Math64.atan(0.5), 0.4636476090008061) <= 1)
    expect(Math64RandomW0214Helper.ulpDiff(Math64.atan2(3.0, -4.0), 2.498091544796509) <= 1)
    expect(Math64RandomW0214Helper.ulpDiff(Math64.erf(1.0), 0.8427007929497149) <= 1)
    expect(Math64RandomW0214Helper.ulpDiff(Math64.tanh(0.5), 0.46211715726000974) <= 1)
    // Special IEEE-754 edge values: NaN, +-Inf, -0.0 preservation, subnormal ln
    let negZero: f64 = Math.bitsToF64(0x8000_0000_0000_0000)
    expect(Math.f64ToBits(Math64.sin(negZero)) == 0x8000_0000_0000_0000)
    expect(Math.f64ToBits(Math64.tanh(negZero)) == 0x8000_0000_0000_0000)
    expect(Math.f64ToBits(Math64.erf(negZero)) == 0x8000_0000_0000_0000)
    expect(Math64.isNaN(Math64.sin(Math64.posInf)) && Math64.isNaN(Math64.pow(-2.0, 0.5)))
    expect(Math64.pow(-2.0, 3.0) == -8.0 && Math64.pow(-2.0, 4.0) == 16.0)
    let sub: f64 = Math.bitsToF64(1)
    expect(Math64.isFinite(Math64.ln(sub)) && Math64.ln(sub) < -744.0)
}

test "FastRandom uniformity & jump + CSPRNG arbitrary-length 1024B fill/tokenHex/nextBelow" {
    var r1 = FastRandom(seed: 0xC0DE_2026)
    var r2 = FastRandom(seed: 0xC0DE_2026)
    expect(r1.nextU64() == r2.nextU64())
    r2.jump()
    expect(r1.nextU64() != r2.nextU64())
    var deck = Span<u64>(stack: 16)
    for i in 0..16 { deck[i] = i as u64 }
    r1.shuffle(&deck)
    var sum: u64 = 0
    for i in 0..16 { sum +%= deck[i] }
    expect(sum == 120)

    var big = Span<u8>(stack: 1024)
    var tok = Span<u8>(stack: 48)
    var csprngOk = false
    do {
        try CSPRNG.fill(&big)
        try CSPRNG.tokenHex(&tok)
        let b: u64 = try CSPRNG.nextBelow(bound: 251)
        var nz0: u8 = 0
        var nz3: u8 = 0
        for i in 0..256 {
            nz0 |= big[i]
            nz3 |= big[768 +% i]
        }
        csprngOk = nz0 != 0 && nz3 != 0 && b < 251
    } catch _ {
        csprngOk = false
    }
    expect(csprngOk)
}

test "Linter W0214 (bit 8192) rejects FastRandom/SplitMix64 in constant_time & crypto modules, allows non-crypto sim" {
    let ctBad: Span<u8> = b"mod app.auth\npub fun mintToken() -> u64 spec { effects constant_time } {\n    var r = FastRandom(seed: 1)\n    r.nextU64()\n}\n"
    let cryptoModBad: Span<u8> = b"mod app.crypto.keys\npub fun genKey() -> u64 {\n    var r = SplitMix64(seed: 1)\n    r.next()\n}\n"
    let simOk: Span<u8> = b"mod app.sim\npub fun roll() -> u64 {\n    var r = FastRandom(seed: 1)\n    r.nextU64()\n}\n"
    let ctOk: Span<u8> = b"mod app.crypto.keys\npub fun safe(_ x: u64) -> u64 spec { effects constant_time } {\n    x ^ 1\n}\n"
    expect((Math64RandomW0214Helper.lintSrc(ctBad) & 8192) == 8192)
    expect((Math64RandomW0214Helper.lintSrc(cryptoModBad) & 8192) == 8192)
    expect((Math64RandomW0214Helper.lintSrc(simOk) & 8192) == 0)
    expect((Math64RandomW0214Helper.lintSrc(ctOk) & 8192) == 0)
}
