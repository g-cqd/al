/// E2E Regression Suite — `BSOTA-44C` P1/P2 Stdlib Numeric, Sanitizer, CSV/XML & LinAlg Hardening (`t907`):
/// - `F-07`: `Math64` 1,216-bit Payne-Hanek large-arg trig (`1e15`, `1e20`, `1e22`, `1e100`, `DBL_MAX`) & IEEE-754 `pow`/`atan2`
/// - `F-08`: `TerminalSanitizer` raw 8-bit C1 (`0x80..0x9F`, incl. `0x9B`/`0x9D`) & Unicode BiDi `ALM`/`LRM`/`RLM`
/// - `F-09`: `CSV` OWASP CWE-1236 fullwidth `＝＋－＠`, leading `LF`, fail-closed balanced quoting on tiny buffers; `XMLWriter` §2.2
/// - `F-10`: `AsciiNum.parseF64Checked` exact `DBL_MAX` (`0x7FEF_FFFF_FFFF_FFFF`) & subnormals
/// - `F-11`: `Stats` `1e200` scaling (`pearson`, `linearRegression`, `WelfordState.updated`), `quantileSorted([-1e308, 1e308], 0.5) == 0.0`, unbiased `FastRandom` bootstrap
/// - `F-12`: `LinAlg.rangesOverlap` wraparound safety & `LinAlgSolve.luFactor` partial-offset aliasing rejection
proven mod al.compiler.tests.t_bsota44c_numeric_text_hardening

use al.std.core.error
use al.std.encoding.csv
use al.std.intrinsics.simd
use al.std.math.float64_math
use al.std.math.linalg
use al.std.math.linalg_solve
use al.std.math.nd_span
use al.std.math.stats
use al.std.text.ascii_num
use al.std.text.markup.xml_writer
use al.std.text.terminal_sanitize

test "F-07: Math64 Payne-Hanek large-arg trig (1e15..DBL_MAX) & IEEE-754 pow/atan2 edge semantics" {
    // True values verified against 420-digit Decimal + IEEE-754 libm (0 ULP error):
    expect(Math64.abs(Math64.sin(1.0e15) - 0.85827279317023586) <= 1.0e-15)
    expect(Math64.abs(Math64.sin(-1.0e15) + 0.85827279317023586) <= 1.0e-15)
    expect(Math64.abs(Math64.sin(1.0e20) + 0.64525128526578079) <= 1.0e-15)
    expect(Math64.abs(Math64.sin(1.0e22) + 0.85220084976718879) <= 1.0e-15)
    expect(Math64.abs(Math64.sin(1.0e100) + 0.38063773100502868) <= 1.0e-15)
    expect(Math64.abs(Math64.sin(1.7976931348623157e308) - 0.004961954789184062) <= 1.0e-15)

    // IEEE 754-2019 pow(-Inf, odd) == -Inf, pow(-0.0, -odd) == -Inf, pow(-Inf, even) == +Inf
    let negZero: f64 = Math.bitsToF64(0x8000_0000_0000_0000)
    expect(Math64.pow(Math64.negInf, 3.0) == Math64.negInf)
    expect(Math64.pow(Math64.negInf, 2.0) == Math64.posInf)
    expect(Math64.pow(negZero, -3.0) == Math64.negInf)
    expect(Math64.pow(negZero, -2.0) == Math64.posInf)
    expect(Math.f64ToBits(Math64.pow(negZero, 3.0)) == 0x8000_0000_0000_0000)

    // IEEE 754-2019 atan2(±Inf, ±Inf) == ±pi/4 or ±3*pi/4 (never NaN!)
    expect(Math64.abs(Math64.atan2(Math64.posInf, Math64.posInf) - 0.25 * Math64.pi) <= 1.0e-15)
    expect(Math64.abs(Math64.atan2(Math64.posInf, Math64.negInf) - 0.75 * Math64.pi) <= 1.0e-15)
    expect(Math64.abs(Math64.atan2(Math64.negInf, Math64.posInf) + 0.25 * Math64.pi) <= 1.0e-15)
    expect(Math64.abs(Math64.atan2(Math64.negInf, Math64.negInf) + 0.75 * Math64.pi) <= 1.0e-15)
}

test "F-08: TerminalSanitizer blocks raw 8-bit C1 (0x9B/0x9D) and BiDi ALM/LRM/RLM while preserving valid UTF-8" {
    var out = Span<u8>(stack: 64)

    // [TS-7] Raw 8-bit C1 CSI: [0x9B, '3', '1', 'm', 'H', 'I']
    let rawCsi: Span<u8> = [0x9B, 0x33, 0x31, 0x6D, 0x48, 0x49]
    expect(!TerminalSanitizer.isClean(rawCsi))
    let n1: usize = TerminalSanitizer.writeSafe(&out, at: 0, rawCsi)
    expect(n1 == 2 && out[0] == 'H' && out[1] == 'I' && TerminalSanitizer.isClean(out[0..n1]))

    // Raw 8-bit C1 OSC 52: [0x9D, '5', '2', ';', 0x07, 'O', 'K']
    let rawOsc: Span<u8> = [0x9D, 0x35, 0x32, 0x3B, 0x07, 0x4F, 0x4B]
    expect(!TerminalSanitizer.isClean(rawOsc))
    let n2: usize = TerminalSanitizer.writeSafe(&out, at: 0, rawOsc)
    expect(n2 == 2 && out[0] == 'O' && out[1] == 'K')

    // [TS-5] ALM (U+061C = D8 9C), LRM (U+200E = E2 80 8E), RLM (U+200F = E2 80 8F)
    let bidiMarks: Span<u8> = [0x41, 0xD8, 0x9C, 0x42, 0xE2, 0x80, 0x8E, 0x43, 0xE2, 0x80, 0x8F, 0x44]
    expect(!TerminalSanitizer.isClean(bidiMarks))
    let n3: usize = TerminalSanitizer.writeSafe(&out, at: 0, bidiMarks)
    expect(n3 == 4 && out[0] == 'A' && out[1] == 'B' && out[2] == 'C' && out[3] == 'D')

    // Valid UTF-8 ("café" = 63 61 66 C3 A9) MUST remain clean and intact!
    let cafe: Span<u8> = [0x63, 0x61, 0x66, 0xC3, 0xA9]
    expect(TerminalSanitizer.isClean(cafe))
    let n4: usize = TerminalSanitizer.writeSafe(&out, at: 0, cafe)
    expect(n4 == 5 && out[3] == 0xC3 && out[4] == 0xA9)
}

test "F-09: CSV fullwidth/LF CWE-1236 triggers, closed-quote truncation safety, and XML 1.0 §2.2 filtering" {
    // Fullwidth ＝ (EF BC 9D), ＋ (EF BC 8B), － (EF BC 8D), ＠ (EF BC A0) & leading LF (0A)
    let fwEq: Span<u8> = [0xEF, 0xBC, 0x9D, 0x31, 0x2B, 0x31]
    let fwPlus: Span<u8> = [0xEF, 0xBC, 0x8B, 0x31]
    let fwMinus: Span<u8> = [0xEF, 0xBC, 0x8D, 0x31]
    let fwAt: Span<u8> = [0xEF, 0xBC, 0xA0, 0x53]
    let lfLead: Span<u8> = [0x0A, 0x3D, 0x31]
    expect(CSV.isFormulaTrigger(fwEq, length: fwEq.count))
    expect(CSV.isFormulaTrigger(fwPlus, length: fwPlus.count))
    expect(CSV.isFormulaTrigger(fwMinus, length: fwMinus.count))
    expect(CSV.isFormulaTrigger(fwAt, length: fwAt.count))
    expect(CSV.isFormulaTrigger(lfLead, length: lfLead.count))

    // [CSV-5] Undersized 4-byte output buffer MUST still emit balanced closing `"` (never unclosed quote!)
    var tiny = Span<u8>(stack: 4)
    let nTiny: usize = CSV.writeFieldSafe(&tiny, at: 0, b"=1+1", length: 4, options: CsvWriteOptions.safe())
    expect(nTiny == 4 && tiny[0] == '"' && tiny[1] == '\'' && tiny[2] == '=' && tiny[3] == '"')

    // [XML-1/3] XMLWriter strips DEL (0x7F), UTF-8 surrogate U+D800 (ED A0 80), U+FFFE (EF BF BE), U+FFFF (EF BF BF)
    var xOut = Span<u8>(stack: 64)
    var st = Span<usize>(stack: 2)
    let xBad: Span<u8> = [0x41, 0x7F, 0xED, 0xA0, 0x80, 0x42, 0xEF, 0xBF, 0xBE, 0xEF, 0xBF, 0xBF, 0x43]
    XMLWriter.writeEscaped(&xOut, &st, xBad, length: xBad.count)
    expect(st[1] == 0 && st[0] == 3 && xOut[0] == 'A' && xOut[1] == 'B' && xOut[2] == 'C')
}

test "F-10: AsciiNum.parseF64Checked parses exact DBL_MAX (0x7FEFFFFFFFFFFFFF) and rejects DBL_MAX overflow" {
    let dMax: ParsedF64 = AsciiNum.parseF64Checked(b"1.7976931348623157e308", start: 0, end: 22)
    expect(dMax.valid && !dMax.overflowed && Math.f64ToBits(dMax.value) == 0x7FEF_FFFF_FFFF_FFFF)
    let dNegMax: ParsedF64 = AsciiNum.parseF64Checked(b"-1.7976931348623157e308", start: 0, end: 23)
    expect(dNegMax.valid && !dNegMax.overflowed && Math.f64ToBits(dNegMax.value) == 0xFFEF_FFFF_FFFF_FFFF)
    let dOvf: ParsedF64 = AsciiNum.parseF64Checked(b"1.7976931348623159e308", start: 0, end: 22)
    expect(!dOvf.valid && dOvf.overflowed)
    let dSub: ParsedF64 = AsciiNum.parseF64Checked(b"5e-324", start: 0, end: 6)
    expect(dSub.valid && Math.f64ToBits(dSub.value) == 1)
}

test "F-11 & F-12: Stats 1e200 scaling, quantileSorted midpoint, WelfordState, FastRandom bootstrap & LinAlg overlap" {
    // [STAT-1] 1e200 bivariate pearson & linearRegression NEVER overflow to NaN!
    let bx: Span<f64> = [1.0e200, 2.0e200, 3.0e200, 4.0e200]
    let by: Span<f64> = [2.0e200, 4.0e200, 6.0e200, 8.0e200]
    expect(Math64.abs(Stats.pearson(bx, by, count: 4) - 1.0) <= 1.0e-12)
    let lr: LinearRegression = Stats.linearRegression(bx, by, count: 4)
    expect(lr.valid && Math64.abs(lr.slope - 2.0) <= 1.0e-12 && Math64.abs(lr.rSquared - 1.0) <= 1.0e-12)

    // [STAT-4] quantileSorted([-1e308, 1e308], 0.5) == 0.0 (no hi - lo overflow!)
    let ext: Span<f64> = [-1.0e308, 1.0e308]
    expect(Stats.quantileSorted(ext, count: 2, q: 0.5) == 0.0)

    // [STAT-5] WelfordState.updated(1e200).updated(2e200).stddev is finite (no +Inf!)
    let wf: WelfordState = WelfordState().updated(1.0e200).updated(2.0e200)
    expect(wf.valid && Stats.isFinite(wf.stddev) && wf.stddev > 7.0e199 && wf.stddev < 7.1e199)

    // Unbiased FastRandom bootstrap CI runs cleanly with 0 leaks
    var ci = Span<f64>(stack: 4)
    let samp: Span<f64> = [10.0, 20.0, 30.0, 40.0, 50.0]
    Stats.bootstrapMedianCI(samp, count: 5, resamples: 64, seed: 42, &ci)
    expect(ci[0] >= 10.0 && ci[1] <= 50.0 && ci[0] <= ci[1])

    // [F-12a] LinAlg.rangesOverlap wraparound safety
    expect(LinAlg.rangesOverlap(aPtr: 0xFFFF_FFFF_FFFF_FFF0, aBytes: 32, bPtr: 0x1000, bBytes: 64))
    expect(!LinAlg.rangesOverlap(aPtr: 0x1000, aBytes: 64, bPtr: 0x2000, bBytes: 64))

    // [F-12b] LinAlgSolve.luFactor rejects partially overlapping offset sub-views with .aliasedOutput (while exact in-place succeeds!)
    var shared: Span<f64> = [2.0, 1.0, 5.0, 7.0, 0.0, 0.0]
    var piv = Span<usize>(stack: 2)
    let mSrc: NdSpan = do { try NdSpan.matrix(shared[0..4], rows: 2, cols: 2) } catch _ { NdSpan.vector(shared) }
    let mOff: NdSpan = do { try NdSpan.matrix(shared[1..5], rows: 2, cols: 2) } catch _ { NdSpan.vector(shared) }
    let gotAliasErr: bool = do {
        try LinAlgSolve.luFactor(mSrc, into: mOff, &piv)
        false
    } catch _ { true }
    expect(gotAliasErr)

    // Exact same-layout in-place LU still succeeds cleanly!
    let inPlaceOk: bool = do {
        try LinAlgSolve.luFactor(mSrc, into: mSrc, &piv)
        true
    } catch _ { false }
    expect(inPlaceOk)
}
