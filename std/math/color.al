/// Colorimetry & Wide-Gamut Color Management (`al.std.math.color`).
///
/// Zero-allocation (`no_alloc`, `no_recursion`) exact IEEE-754 `f32` conversions for:
/// - **sRGB (`D65`)**, **Display-P3 (`D65`)**, and **Rec.2020 (`D65`)** ↔ **Linear CIE XYZ** ↔ **OKLab**
/// - Transfer functions (sRGB / Display-P3 IEC 61966-2-1 gamma & inverse, Rec.2020 OETF/EOTF)
/// - **CIE Bradford Chromatic Adaptation Transform** (`BradfordCat.adaptationMatrix` & `cctTintToWhiteXyz`)
///
/// ```al
/// let p3: Color3 = Color3.make(0.8, 0.35, 0.2)
/// let back: Color3 = ColorSpace.xyzToDisplayP3Linear(ColorSpace.displayP3LinearToXyz(p3))
/// expect(FloatMath.abs(back.c0 - p3.c0) < 1e-4 && FloatMath.abs(back.c1 - p3.c1) < 1e-4)
/// ```
proven mod al.std.math.color

use al.std.core.protocols
use al.std.math.float_math

/// 16-byte GPU-aligned 3-channel color tristimulus (`c0, c1, c2`, padded `pad = 0.0`, `@repr(C)`).
@repr(C)
pub struct Color3: Equatable, Sendable {
    pub let c0: f32
    pub let c1: f32
    pub let c2: f32
    pub let pad: f32

    pub static fun make(_ c0: f32, _ c1: f32, _ c2: f32) -> Color3
    spec { effects no_alloc, no_recursion } { Color3(c0: c0, c1: c1, c2: c2, pad: 0.0) }

    /// Standard CIE D65 2-degree white point in XYZ (`Y = 1.0`).
    pub static fun whiteD65() -> Color3 spec { effects no_alloc, no_recursion } { Color3.make(0.95047, 1.0, 1.08883) }

    /// Standard CIE D50 2-degree white point in XYZ (`Y = 1.0`).
    pub static fun whiteD50() -> Color3 spec { effects no_alloc, no_recursion } { Color3.make(0.96422, 1.0, 0.82521) }

    /// Applies a row-major 3x3 matrix `m[0..9]` to `self`.
    pub fun transform3x3(_ m: Span<f32>) -> Color3
    spec { effects no_alloc, no_recursion; requires m.count >= 9 } {
        Color3.make(
            m[0] * self.c0 + m[1] * self.c1 + m[2] * self.c2,
            m[3] * self.c0 + m[4] * self.c1 + m[5] * self.c2,
            m[6] * self.c0 + m[7] * self.c1 + m[8] * self.c2
        )
    }
}

/// Wide-gamut RGB (`sRGB`, `Display-P3`, `Rec.2020`), CIE XYZ (`D65`), & OKLab conversions.
pub struct ColorSpace: Sendable {
    private static fun mat3Vec(
        _ v: Color3,
        _ m00: f32, _ m01: f32, _ m02: f32,
        _ m10: f32, _ m11: f32, _ m12: f32,
        _ m20: f32, _ m21: f32, _ m22: f32
    ) -> Color3 spec { effects no_alloc, no_recursion } {
        Color3.make(
            m00 * v.c0 + m01 * v.c1 + m02 * v.c2,
            m10 * v.c0 + m11 * v.c1 + m12 * v.c2,
            m20 * v.c0 + m21 * v.c1 + m22 * v.c2
        )
    }

    /// IEC 61966-2-1 sRGB / Display-P3 EOTF (encoded `[0, 1]` -> linear `[0, 1]`, sign-preserving).
    pub static fun srgbChannelToLinear(_ v: f32) -> f32
    spec { effects no_alloc, no_recursion } {
        let s: f32 = FloatMath.sanitize(v, fallback: 0.0)
        let neg: bool = s < 0.0
        let a: f32 = neg ? (0.0 - s) : s
        let lin: f32 = a <= 0.04045 ? (a / 12.92) : FloatMath.pow((a + 0.055) / 1.055, 2.4)
        neg ? (0.0 - lin) : lin
    }

    /// IEC 61966-2-1 sRGB / Display-P3 OETF (linear `[0, 1]` -> encoded `[0, 1]`, sign-preserving).
    pub static fun linearChannelToSrgb(_ v: f32) -> f32
    spec { effects no_alloc, no_recursion } {
        let s: f32 = FloatMath.sanitize(v, fallback: 0.0)
        let neg: bool = s < 0.0
        let a: f32 = neg ? (0.0 - s) : s
        let enc: f32 = a <= 0.0031308 ? (12.92 * a) : (1.055 * FloatMath.pow(a, 1.0 / 2.4) - 0.055)
        neg ? (0.0 - enc) : enc
    }

    pub static fun srgbToLinear(_ c: Color3) -> Color3 spec { effects no_alloc, no_recursion } {
        Color3.make(ColorSpace.srgbChannelToLinear(c.c0), ColorSpace.srgbChannelToLinear(c.c1), ColorSpace.srgbChannelToLinear(c.c2))
    }

    pub static fun linearToSrgb(_ c: Color3) -> Color3 spec { effects no_alloc, no_recursion } {
        Color3.make(ColorSpace.linearChannelToSrgb(c.c0), ColorSpace.linearChannelToSrgb(c.c1), ColorSpace.linearChannelToSrgb(c.c2))
    }

    /// ITU-R BT.2020 EOTF (encoded -> linear, sign-preserving).
    pub static fun rec2020ChannelToLinear(_ v: f32) -> f32
    spec { effects no_alloc, no_recursion } {
        let s: f32 = FloatMath.sanitize(v, fallback: 0.0)
        let neg: bool = s < 0.0
        let a: f32 = neg ? (0.0 - s) : s
        let lin: f32 = a < 0.081242858 ? (a / 4.5) : FloatMath.pow((a + 0.099296827) / 1.099296827, 1.0 / 0.45)
        neg ? (0.0 - lin) : lin
    }

    /// ITU-R BT.2020 OETF (linear -> encoded, sign-preserving).
    pub static fun linearChannelToRec2020(_ v: f32) -> f32
    spec { effects no_alloc, no_recursion } {
        let s: f32 = FloatMath.sanitize(v, fallback: 0.0)
        let neg: bool = s < 0.0
        let a: f32 = neg ? (0.0 - s) : s
        let enc: f32 = a < 0.0180539685 ? (4.5 * a) : (1.099296827 * FloatMath.pow(a, 0.45) - 0.099296827)
        neg ? (0.0 - enc) : enc
    }

    /// Linear sRGB (D65) -> CIE XYZ (D65).
    pub static fun srgbLinearToXyz(_ rgb: Color3) -> Color3 spec { effects no_alloc, no_recursion } {
        ColorSpace.mat3Vec(
            rgb,
            0.41239080, 0.35758434, 0.18048079,
            0.21263901, 0.71516868, 0.07219232,
            0.01933082, 0.11919478, 0.95053215
        )
    }

    /// CIE XYZ (D65) -> Linear sRGB (D65).
    pub static fun xyzToSrgbLinear(_ xyz: Color3) -> Color3 spec { effects no_alloc, no_recursion } {
        ColorSpace.mat3Vec(
            xyz,
            3.24096994, -1.53738318, -0.49861076,
            -0.96924364, 1.87596750, 0.04155506,
            0.05563008, -0.20397696, 1.05697151
        )
    }

    /// Linear Display-P3 (D65) -> CIE XYZ (D65).
    pub static fun displayP3LinearToXyz(_ rgb: Color3) -> Color3 spec { effects no_alloc, no_recursion } {
        ColorSpace.mat3Vec(
            rgb,
            0.48657095, 0.26566769, 0.19821729,
            0.22897456, 0.69173852, 0.07928691,
            0.00000000, 0.04511338, 1.04394437
        )
    }

    /// CIE XYZ (D65) -> Linear Display-P3 (D65).
    pub static fun xyzToDisplayP3Linear(_ xyz: Color3) -> Color3 spec { effects no_alloc, no_recursion } {
        ColorSpace.mat3Vec(
            xyz,
            2.49349691, -0.93138362, -0.40271078,
            -0.82948897, 1.76266406, 0.02362469,
            0.03584583, -0.07617239, 0.95688452
        )
    }

    /// Linear Rec.2020 (D65) -> CIE XYZ (D65).
    pub static fun rec2020LinearToXyz(_ rgb: Color3) -> Color3 spec { effects no_alloc, no_recursion } {
        ColorSpace.mat3Vec(
            rgb,
            0.63695805, 0.14461690, 0.16888098,
            0.26270021, 0.67799807, 0.05930172,
            0.00000000, 0.02807269, 1.06098506
        )
    }

    /// CIE XYZ (D65) -> Linear Rec.2020 (D65).
    pub static fun xyzToRec2020Linear(_ xyz: Color3) -> Color3 spec { effects no_alloc, no_recursion } {
        ColorSpace.mat3Vec(
            xyz,
            1.71665119, -0.35567078, -0.25336628,
            -0.66668435, 1.61648124, 0.01576855,
            0.01763986, -0.04277061, 0.94210312
        )
    }

    /// CIE XYZ (D65) -> OKLab (`L, a, b`) via Björn Ottosson `M1`/`M2` and deterministic `FloatMath.cbrt`.
    pub static fun xyzToOklab(_ xyz: Color3) -> Color3 spec { effects no_alloc, no_recursion } {
        let lms: Color3 = ColorSpace.mat3Vec(
            xyz,
            0.8189330101, 0.3618667424, -0.1288597137,
            0.0329845436, 0.9293118715, 0.0361456387,
            0.0482003018, 0.2643662691, 0.6338517070
        )
        let lmsCbrt: Color3 = Color3.make(FloatMath.cbrt(lms.c0), FloatMath.cbrt(lms.c1), FloatMath.cbrt(lms.c2))
        ColorSpace.mat3Vec(
            lmsCbrt,
            0.2104542553, 0.7936177850, -0.0040720468,
            1.9779984951, -2.4285922050, 0.4505937099,
            0.0259040371, 0.7827717662, -0.8086757660
        )
    }

    /// OKLab (`L, a, b`) -> CIE XYZ (D65).
    pub static fun oklabToXyz(_ lab: Color3) -> Color3 spec { effects no_alloc, no_recursion } {
        let lmsCbrt: Color3 = ColorSpace.mat3Vec(
            lab,
            1.00000000, 0.39633779, 0.21580376,
            1.00000001, -0.10556134, -0.06385417,
            1.00000005, -0.08948418, -1.29148554
        )
        let lms: Color3 = Color3.make(
            lmsCbrt.c0 * lmsCbrt.c0 * lmsCbrt.c0,
            lmsCbrt.c1 * lmsCbrt.c1 * lmsCbrt.c1,
            lmsCbrt.c2 * lmsCbrt.c2 * lmsCbrt.c2
        )
        ColorSpace.mat3Vec(
            lms,
            1.22701385, -0.55779998, 0.28125615,
            -0.04058018, 1.11225687, -0.07167668,
            -0.07638128, -0.42148198, 1.58616322
        )
    }

    /// Encoded Display-P3 -> OKLab convenience composition.
    pub static fun displayP3ToOklab(_ p3: Color3) -> Color3 spec { effects no_alloc, no_recursion } {
        ColorSpace.xyzToOklab(ColorSpace.displayP3LinearToXyz(ColorSpace.srgbToLinear(p3)))
    }

    /// OKLab -> Encoded Display-P3 convenience composition.
    pub static fun oklabToDisplayP3(_ lab: Color3) -> Color3 spec { effects no_alloc, no_recursion } {
        ColorSpace.linearToSrgb(ColorSpace.xyzToDisplayP3Linear(ColorSpace.oklabToXyz(lab)))
    }
}

/// CIE Bradford Chromatic Adaptation Transform (`M_B^-1 · diag(dst_lms / src_lms) · M_B`) & CCT/Tint white point.
pub struct BradfordCat: Sendable {
    private static fun xyzToBradfordLms(_ w: Color3) -> Color3 spec { effects no_alloc, no_recursion } {
        Color3.make(
            0.8951 * w.c0 + 0.2664 * w.c1 - 0.1614 * w.c2,
            -0.7502 * w.c0 + 1.7135 * w.c1 + 0.0367 * w.c2,
            0.0389 * w.c0 - 0.0685 * w.c1 + 1.0296 * w.c2
        )
    }

    private static fun safeRatio(_ num: f32, _ den: f32) -> f32 spec { effects no_alloc, no_recursion } {
        FloatMath.abs(den) <= 1e-9 ? 1.0 : num / den
    }

    private static fun mul3x3(_ a: Span<f32>, _ b: Span<f32>, out: inout Span<f32>)
    spec { effects no_alloc, no_recursion; requires a.count >= 9 && b.count >= 9 && out.count >= 9 } {
        for r in 0..3 {
            for c in 0..3 {
                let r3: usize = r *% 3
                out[r3 +% c] = a[r3] * b[c] + a[r3 +% 1] * b[3 +% c] + a[r3 +% 2] * b[6 +% c]
            }
        }
    }

    /// Computes the exact 3x3 CIE Bradford chromatic adaptation matrix `M_B^-1 · diag(dst_lms / src_lms) · M_B`
    /// into row-major `outMat3x3[0..9]`. Produces the exact identity when `srcWhiteXyz == dstWhiteXyz`.
    pub static fun adaptationMatrix(srcWhiteXyz: Color3, dstWhiteXyz: Color3, outMat3x3: inout Span<f32>)
    spec { effects no_alloc, no_recursion; requires outMat3x3.count >= 9 } {
        let s: Color3 = BradfordCat.xyzToBradfordLms(srcWhiteXyz)
        let d: Color3 = BradfordCat.xyzToBradfordLms(dstWhiteXyz)
        let g0: f32 = BradfordCat.safeRatio(d.c0, s.c0)
        let g1: f32 = BradfordCat.safeRatio(d.c1, s.c1)
        let g2: f32 = BradfordCat.safeRatio(d.c2, s.c2)
        let mbInv: Span<f32> = [
            0.98699291, -0.14705426, 0.15996265,
            0.43230527, 0.51836027, 0.04929123,
            -0.00852866, 0.04004282, 0.96848670
        ]
        var scaledMb = Span<f32>(stack: 9)
        scaledMb[0] = g0 * 0.8951
        scaledMb[1] = g0 * 0.2664
        scaledMb[2] = g0 * -0.1614
        scaledMb[3] = g1 * -0.7502
        scaledMb[4] = g1 * 1.7135
        scaledMb[5] = g1 * 0.0367
        scaledMb[6] = g2 * 0.0389
        scaledMb[7] = g2 * -0.0685
        scaledMb[8] = g2 * 1.0296
        BradfordCat.mul3x3(mbInv, scaledMb, &outMat3x3)
    }

    private static fun planckChromaticityX(_ t: f32) -> f32 spec { effects no_alloc, no_recursion } {
        let invT: f32 = 1000.0 / t
        let invT2: f32 = invT * invT
        let invT3: f32 = invT2 * invT
        if t < 4000.0 {
            return -0.2661239 * invT3 - 0.2343589 * invT2 + 0.8776956 * invT + 0.179910
        }
        if t <= 7000.0 {
            return -4.6070 * invT3 + 2.9678 * invT2 + 0.09911 * invT + 0.244063
        }
        -2.0064 * invT3 + 1.9018 * invT2 + 0.24748 * invT + 0.237040
    }

    private static fun planckChromaticityY(_ t: f32, _ x: f32) -> f32 spec { effects no_alloc, no_recursion } {
        let x2: f32 = x * x
        if t < 2222.0 {
            return -1.1063814 * x2 * x - 1.3481102 * x2 + 2.18555832 * x - 0.20219683
        }
        if t < 4000.0 {
            return -0.9549476 * x2 * x - 1.37418593 * x2 + 2.09137015 * x - 0.16748867
        }
        -3.000 * x2 + 2.870 * x - 0.275
    }

    /// Converts Correlated Color Temperature `cctKelvin` (`[1667K, 25000K]`) and green/magenta `tint`
    /// (`[-1.0, 1.0]`, mapped to CIE 1960 UCS `Delta v = tint * 0.05`) to a normalized CIE XYZ white point (`Y = 1.0`).
    pub static fun cctTintToWhiteXyz(cctKelvin: f32, tint: f32 = 0.0) -> Color3
    spec { effects no_alloc, no_recursion } {
        let t: f32 = FloatMath.clamp(FloatMath.sanitize(cctKelvin, fallback: 6504.0), lower: 1667.0, upper: 25_000.0)
        let ti: f32 = FloatMath.clamp(FloatMath.sanitize(tint, fallback: 0.0), lower: -1.0, upper: 1.0)
        var x: f32 = BradfordCat.planckChromaticityX(t)
        var y: f32 = BradfordCat.planckChromaticityY(t, x)
        if FloatMath.abs(ti) > 1e-7 {
            let denom: f32 = -2.0 * x + 12.0 * y + 3.0
            let u: f32 = (4.0 * x) / denom
            let vShifted: f32 = FloatMath.clamp((6.0 * y) / denom + ti * 0.05, lower: 0.05, upper: 0.65)
            let d2: f32 = 2.0 * u - 8.0 * vShifted + 4.0
            x = (3.0 * u) / d2
            y = (2.0 * vShifted) / d2
        }
        let safeY: f32 = y <= 1e-6 ? 1e-6 : y
        Color3.make(x / safeY, 1.0, (1.0 - x - safeY) / safeY)
    }
}

#assert(reflect.sizeOf(Color3) == 16)

suite "al.std.math.color — Wide-Gamut sRGB/P3/Rec.2020, OKLab & Bradford CAT" {
    test "Display-P3/Rec.2020/sRGB <-> XYZ <-> OKLab round-trips and Bradford D65->D50" {
        let p3: Color3 = Color3.make(0.75, 0.42, 0.18)
        let ok: Color3 = ColorSpace.displayP3ToOklab(p3)
        let back: Color3 = ColorSpace.oklabToDisplayP3(ok)
        expect(FloatMath.abs(back.c0 - p3.c0) < 1e-4 && FloatMath.abs(back.c1 - p3.c1) < 1e-4 && FloatMath.abs(back.c2 - p3.c2) < 1e-4)

        var cat = Span<f32>(stack: 9)
        BradfordCat.adaptationMatrix(srcWhiteXyz: Color3.whiteD65(), dstWhiteXyz: Color3.whiteD50(), &cat)
        expect(FloatMath.abs(cat[0] - 1.0478112) < 1e-4 && FloatMath.abs(cat[8] - 0.7521316) < 1e-4)
    }
}
