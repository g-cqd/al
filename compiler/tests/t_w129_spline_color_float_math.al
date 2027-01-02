/// Wave 129 (`t1334` — `W129-C`) Verification Suite:
/// - `al.std.math.spline` (`PchipSpline` Fritsch–Carlson monotone cubic Hermite + radius-3 clamp + LUT bake)
/// - `al.std.math.color` (sRGB/Display-P3/Rec.2020 <-> CIE XYZ <-> OKLab + CIE Bradford CAT & CCT/tint)
/// - `al.std.math.float_math` (`exp2`, `log2`, `cbrt`, `sqrt`, `pow` accuracy & special values)
proven mod compiler.tests.t_w129_spline_color_float_math

use al.std.math.color
use al.std.math.float_math
use al.std.math.spline

/// Exported tone-curve + Display-P3->OKLab->Bradford pipeline verifying cross-target compilation (`x86_64`, `wasm32`).
pub fun runToneCurveAndBradford(
    _ p3Encoded: Color3,
    cctKelvin: f32,
    tint: f32,
    lutOut: inout Span<f32>
) -> Color3
spec { effects no_alloc, no_recursion; requires lutOut.count >= 256 } {
    let xs: Span<f32> = [0.0, 0.25, 0.5, 0.75, 1.0]
    let ys: Span<f32> = [0.0, 0.12, 0.55, 0.92, 1.0]
    PchipSpline.bakeLut(xs, ys, count: 5, &lutOut)
    let lin: Color3 = ColorSpace.srgbToLinear(p3Encoded)
    let xyz: Color3 = ColorSpace.displayP3LinearToXyz(lin)
    var cat = Span<f32>(stack: 9)
    let dstW: Color3 = BradfordCat.cctTintToWhiteXyz(cctKelvin: cctKelvin, tint: tint)
    BradfordCat.adaptationMatrix(srcWhiteXyz: Color3.whiteD65(), dstWhiteXyz: dstW, &cat)
    ColorSpace.xyzToOklab(xyz.transform3x3(cat))
}

test "W129-C: PchipSpline strict monotonicity (0 overshoot on step curves), exact knots & 256/1024 LUT bake" {
    // Steep S/step tone curve that causes classic Runge overshoot under natural cubic splines
    let xs: Span<f32> = [0.0, 0.15, 0.30, 0.35, 0.50, 0.80, 1.0]
    let ys: Span<f32> = [0.0, 0.0, 0.02, 0.98, 1.0, 1.0, 1.0]
    var m = Span<f32>(stack: 7)
    PchipSpline.computeTangents(xs, ys, count: 7, &m)

    // Exact knot interpolation
    for i in 0..7 {
        let v: f32 = PchipSpline.eval(xs, ys, m, count: 7, x: xs[i])
        expect(FloatMath.abs(v - ys[i]) < 1e-6)
    }
    // Endpoint clamping outside [0, 1]
    expect(PchipSpline.eval(xs, ys, m, count: 7, x: -0.5) == 0.0)
    expect(PchipSpline.eval(xs, ys, m, count: 7, x: 1.5) == 1.0)

    // 1024-entry LUT strict monotonicity & zero overshoot in [0, 1]
    var lut1024 = Span<f32>(stack: 1024)
    PchipSpline.bakeLut(xs, ys, count: 7, &lut1024)
    var prev: f32 = lut1024[0]
    for i in 1..1024 {
        expect(lut1024[i] >= prev - 1e-6 && lut1024[i] >= -1e-6 && lut1024[i] <= 1.0 + 1e-6)
        prev = lut1024[i]
    }
}

test "W129-C: Display-P3, Rec.2020 & sRGB <-> CIE XYZ <-> OKLab round-trips (< 1e-4)" {
    let samples: Span<Color3> = [
        Color3.make(0.0, 0.0, 0.0),
        Color3.make(1.0, 1.0, 1.0),
        Color3.make(0.85, 0.30, 0.15),
        Color3.make(0.12, 0.78, 0.64),
        Color3.make(0.45, 0.20, 0.92)
    ]
    for i in 0..5 {
        let c: Color3 = samples[i]
        // sRGB <-> XYZ <-> OKLab
        let sBack: Color3 = ColorSpace.linearToSrgb(ColorSpace.xyzToSrgbLinear(ColorSpace.oklabToXyz(ColorSpace.xyzToOklab(ColorSpace.srgbLinearToXyz(ColorSpace.srgbToLinear(c))))))
        expect(FloatMath.abs(sBack.c0 - c.c0) < 1e-4 && FloatMath.abs(sBack.c1 - c.c1) < 1e-4 && FloatMath.abs(sBack.c2 - c.c2) < 1e-4)

        // Display-P3 <-> XYZ <-> OKLab
        let pBack: Color3 = ColorSpace.oklabToDisplayP3(ColorSpace.displayP3ToOklab(c))
        expect(FloatMath.abs(pBack.c0 - c.c0) < 1e-4 && FloatMath.abs(pBack.c1 - c.c1) < 1e-4 && FloatMath.abs(pBack.c2 - c.c2) < 1e-4)

        // Rec.2020 linear + EOTF/OETF <-> XYZ <-> OKLab
        let rLin: Color3 = Color3.make(
            ColorSpace.rec2020ChannelToLinear(c.c0),
            ColorSpace.rec2020ChannelToLinear(c.c1),
            ColorSpace.rec2020ChannelToLinear(c.c2)
        )
        let rLinBack: Color3 = ColorSpace.xyzToRec2020Linear(ColorSpace.oklabToXyz(ColorSpace.xyzToOklab(ColorSpace.rec2020LinearToXyz(rLin))))
        let rBack: Color3 = Color3.make(
            ColorSpace.linearChannelToRec2020(rLinBack.c0),
            ColorSpace.linearChannelToRec2020(rLinBack.c1),
            ColorSpace.linearChannelToRec2020(rLinBack.c2)
        )
        expect(FloatMath.abs(rBack.c0 - c.c0) < 1e-4 && FloatMath.abs(rBack.c1 - c.c1) < 1e-4 && FloatMath.abs(rBack.c2 - c.c2) < 1e-4)
    }

    // D65 white maps to OKLab (1, ~0, ~0)
    let okW: Color3 = ColorSpace.xyzToOklab(Color3.whiteD65())
    expect(FloatMath.abs(okW.c0 - 1.0) < 2e-4 && FloatMath.abs(okW.c1) < 2e-4 && FloatMath.abs(okW.c2) < 2e-4)
}

test "W129-C: CIE Bradford CAT (D65->D65 identity, D65->D50 Lindbloom match) & CCT/tint" {
    // 1. D65 -> D65 must be exact identity (< 1e-5)
    var id = Span<f32>(stack: 9)
    BradfordCat.adaptationMatrix(srcWhiteXyz: Color3.whiteD65(), dstWhiteXyz: Color3.whiteD65(), &id)
    for r in 0..3 {
        for c in 0..3 {
            let expected: f32 = r == c ? 1.0 : 0.0
            expect(FloatMath.abs(id[r *% 3 +% c] - expected) < 1e-5)
        }
    }

    // 2. D65 -> D50 official CIE/Lindbloom Bradford matrix match (< 1e-4) & maps D65 white -> D50 white
    var d65To50 = Span<f32>(stack: 9)
    BradfordCat.adaptationMatrix(srcWhiteXyz: Color3.whiteD65(), dstWhiteXyz: Color3.whiteD50(), &d65To50)
    let ref: Span<f32> = [
        1.04781124, 0.02288660, -0.05012698,
        0.02954240, 0.99048440, -0.01704910,
        -0.00923449, 0.01504362, 0.75213164
    ]
    for i in 0..9 { expect(FloatMath.abs(d65To50[i] - ref[i]) < 1e-4) }
    let adaptedW: Color3 = Color3.whiteD65().transform3x3(d65To50)
    let w50: Color3 = Color3.whiteD50()
    expect(FloatMath.abs(adaptedW.c0 - w50.c0) < 1e-4 && FloatMath.abs(adaptedW.c1 - w50.c1) < 1e-4 && FloatMath.abs(adaptedW.c2 - w50.c2) < 1e-4)

    // 3. CCT/tint white point: 6504K -> ~D65, warm 3200K has lower Z, +tint shifts green
    let w6504: Color3 = BradfordCat.cctTintToWhiteXyz(cctKelvin: 6504.0, tint: 0.0)
    let w3200: Color3 = BradfordCat.cctTintToWhiteXyz(cctKelvin: 3200.0, tint: 0.0)
    let wGreen: Color3 = BradfordCat.cctTintToWhiteXyz(cctKelvin: 6504.0, tint: 0.5)
    expect(FloatMath.abs(w6504.c0 - 0.95047) < 2e-3 && FloatMath.abs(w6504.c2 - 1.08883) < 2e-3)
    expect(w3200.c0 > w6504.c0 && w3200.c2 < w6504.c2 && wGreen.c0 < w6504.c0)

    // 4. End-to-end exported helper
    var lut = Span<f32>(stack: 256)
    let res: Color3 = runToneCurveAndBradford(Color3.make(0.5, 0.5, 0.5), cctKelvin: 5003.0, tint: 0.0, &lut)
    expect(res.c0 > 0.5 && res.c0 < 0.7 && lut[0] == 0.0 && lut[255] == 1.0)
}

test "W129-C: FloatMath exp2, log2, cbrt, sqrt & pow accuracy and special values" {
    let nan: f32 = 0.0 / 0.0
    // Exact integer / power-of-two checks
    expect(FloatMath.abs(FloatMath.exp2(0.0) - 1.0) < 1e-6)
    expect(FloatMath.abs(FloatMath.exp2(10.0) - 1024.0) < 1e-4)
    expect(FloatMath.abs(FloatMath.exp2(-3.0) - 0.125) < 1e-6)
    expect(FloatMath.abs(FloatMath.exp2(0.5) - 1.41421356) < 2e-5)

    expect(FloatMath.abs(FloatMath.log2(1.0)) < 1e-6)
    expect(FloatMath.abs(FloatMath.log2(64.0) - 6.0) < 1e-5)
    expect(FloatMath.abs(FloatMath.log2(0.125) + 3.0) < 1e-5)
    expect(FloatMath.abs(FloatMath.log2(FloatMath.exp2(2.75)) - 2.75) < 2e-5)

    // Cube root across positive, negative, zero, tiny, and non-finite inputs
    expect(FloatMath.cbrt(0.0) == 0.0 && FloatMath.cbrt(nan) == 0.0)
    expect(FloatMath.abs(FloatMath.cbrt(1.0) - 1.0) < 1e-6)
    expect(FloatMath.abs(FloatMath.cbrt(8.0) - 2.0) < 1e-6)
    expect(FloatMath.abs(FloatMath.cbrt(-27.0) + 3.0) < 1e-6)
    expect(FloatMath.abs(FloatMath.cbrt(0.001) - 0.1) < 1e-6)
    expect(FloatMath.abs(FloatMath.cbrt(1e-24) - 1e-8) < 1e-13)

    // pow & sqrt
    expect(FloatMath.abs(FloatMath.pow(3.0, 2.5) - 15.588457) < 2e-4)
    expect(FloatMath.abs(FloatMath.sqrt(9.0) - 3.0) < 1e-6)
    expect(FloatMath.exp2(nan) == 0.0 && FloatMath.log2(-1.0) == 0.0 && FloatMath.pow(nan, 2.0) == 0.0)
}
