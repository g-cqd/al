/// Perceptual OKLab / OKLCH animated color transitions & accessibility-aware WCAG contrast
/// adaptation (`al.std.ui.motion.color_transition`) — primary type `ColorMorph`.
///
/// Built on `al.std.graphics.render.color_science` (`ColorMix`, `ColorContrast`) and analytical
/// `Spring` physics so UI color changes interpolate without muddy sRGB midpoints, support
/// velocity-preserving mid-flight interruption, adapt cleanly under `UIEnvironment.increaseContrast`,
/// and settle automatically to `0.0%` idle CPU.
proven mod al.std.ui.motion.color_transition

use al.std.graphics.render.color_science
use al.std.graphics.render.oklab
use al.std.math.float_math
use al.std.ui.motion.animation

/// WCAG 2.1 contrast adaptation helpers powered by perceptual OKLCH lightness stepping.
pub struct ContrastAdaptiveColor: Sendable {
    /// Exact WCAG 2.1 relative-luminance crossover where pure black (`0.0`) and pure white (`1.0`)
    /// yield identical contrast (`sqrt(1.05 * 0.05) - 0.05 ≈ 0.17912878`, contrast `~4.58:1`).
    private static let wcagEqualCrossover: f32 = 0.17912878

    private static fun searchDirection(
        baseLCH: OKLCH, alpha: f32, bg: ColorRGB, target: f32, goLighter: bool, fallbackRGBA: u32
    ) -> u32 {
        var bestRGBA: u32 = fallbackRGBA
        var bestRatio: f32 = ColorContrast.wcagRatio(ColorRGB.fromRGBA8(fallbackRGBA), bg)
        for step in 1..17 {
            let frac: f32 = (step as f32) / 16.0
            let nextL: f32 = goLighter
            ? (baseLCH.l + (1.0 - baseLCH.l) * frac)
            : (baseLCH.l * (1.0 - frac))
            let nextC: f32 = (step == 16) ? (0.0 as f32) : (baseLCH.c * (1.0 - frac * 0.35))
            let candRGBA: u32 = OKLCH(l: nextL, c: nextC, h: baseLCH.h)
                .gamutMappedRGB(alpha: alpha)
                .toRGBA8()
            let ratio: f32 = ColorContrast.wcagRatio(ColorRGB.fromRGBA8(candRGBA), bg)
            if ratio > bestRatio {
                bestRGBA = candRGBA
                bestRatio = ratio
            }
            if ratio >= target {
                return candRGBA
            }
        }
        bestRGBA
    }

    /// Adjusts `foregroundRGBA` in OKLCH lightness (preserving perceptual hue & alpha) until its
    /// WCAG 2.1 contrast ratio against `backgroundRGBA` reaches at least `minRatio` (`4.5` AA, `7.0` AAA).
    ///
    /// Guarantees WCAG AA (`>= 4.5:1`) for every opaque sRGB background by selecting the exact
    /// WCAG luminance crossover (`0.17912878`) and falling back to the opposite direction if needed.
    ///
    /// ```al
    /// let lowContrast: u32 = 0x5555_66FF
    /// let darkBg: u32 = 0x1214_1CFF
    /// let boosted: u32 = ContrastAdaptiveColor.ensureWCAG(
    ///     foregroundRGBA: lowContrast, backgroundRGBA: darkBg, minRatio: 4.5
    /// )
    /// ColorContrast.wcagRatio(ColorRGB.fromRGBA8(boosted), ColorRGB.fromRGBA8(darkBg)) >= 4.5
    /// ```
    pub static fun ensureWCAG(foregroundRGBA: u32, backgroundRGBA: u32, minRatio: f32 = 4.5) -> u32 {
        let fg = ColorRGB.fromRGBA8(foregroundRGBA)
        let bg = ColorRGB.fromRGBA8(backgroundRGBA)
        let target: f32 = FloatMath.clamp(FloatMath.sanitize(minRatio, fallback: 4.5), lower: 1.0, upper: 21.0)
        if ColorContrast.wcagRatio(fg, bg) >= target {
            return foregroundRGBA
        }

        let goLighter: bool = bg.relativeLuminance() < ContrastAdaptiveColor.wcagEqualCrossover
        let baseLCH: OKLCH = OKLab.fromRGB(fg).toOKLCH()
        let primaryRGBA: u32 = ContrastAdaptiveColor.searchDirection(
            baseLCH: baseLCH, alpha: fg.a, bg: bg, target: target,
            goLighter: goLighter, fallbackRGBA: foregroundRGBA
        )
        let primaryRatio: f32 = ColorContrast.wcagRatio(ColorRGB.fromRGBA8(primaryRGBA), bg)
        if primaryRatio >= target {
            return primaryRGBA
        }

        let altRGBA: u32 = ContrastAdaptiveColor.searchDirection(
            baseLCH: baseLCH, alpha: fg.a, bg: bg, target: target,
            goLighter: !goLighter, fallbackRGBA: primaryRGBA
        )
        let altRatio: f32 = ColorContrast.wcagRatio(ColorRGB.fromRGBA8(altRGBA), bg)
        altRatio > primaryRatio ? altRGBA : primaryRGBA
    }

    /// Resolves `foregroundRGBA`, automatically boosting to WCAG AA (`4.5:1`) or AAA (`7.0:1`)
    /// when `increaseContrast` is enabled in `UIEnvironment`.
    pub static fun resolveForEnvironment(
        foregroundRGBA: u32, backgroundRGBA: u32, increaseContrast: bool, aaa: bool = false
    ) -> u32 {
        if !increaseContrast {
            return foregroundRGBA
        }
        ContrastAdaptiveColor.ensureWCAG(
            foregroundRGBA: foregroundRGBA,
            backgroundRGBA: backgroundRGBA,
            minRatio: aaa ? 7.0 : 4.5
        )
    }
}

/// Spring-driven perceptual OKLab / OKLCH color transition (`0.0%` idle CPU on settle).
pub struct ColorMorph {
    /// Starting packed `0xRRGGBBAA` color at `progress == 0.0`.
    pub let fromRGBA: u32
    /// Target packed `0xRRGGBBAA` color at `progress == 1.0`.
    pub let toRGBA: u32
    /// Interpolation color space (`ColorSpace.oklab` default, or `ColorSpace.oklch` / `srgbLinear` / `srgb`).
    pub let space: u32
    /// Cylindrical hue path for `ColorSpace.oklch` (`HueMethod.shorter` default).
    pub let hueMethod: u32
    /// Accessibility Reduce Motion toggle (critically damped, zero overshoot).
    pub let reducedMotion: bool
    /// Analytical spring driving interpolation fraction in `[0.0, 1.0]`.
    pub var spring: Spring
    /// `true` while animating; becomes `false` on settle so the host loop drops to `0%` CPU.
    pub var active: bool

    /// Creates a perceptual color transition from `fromRGBA` to `toRGBA`.
    pub init(
        from fromRGBA: u32,
        to toRGBA: u32,
        space: u32 = ColorSpace.oklab,
        hueMethod: u32 = HueMethod.shorter,
        reducedMotion: bool = false,
        response: f32 = 0.28,
        dampingFraction: f32 = 0.88
    ) {
        let damp: f32 = reducedMotion ? (1.0 as f32) : dampingFraction
        let params = SpringParameters.response(response, dampingFraction: damp)
        Self(
            fromRGBA: fromRGBA,
            toRGBA: toRGBA,
            space: space,
            hueMethod: hueMethod,
            reducedMotion: reducedMotion,
            spring: Spring(params, from: 0.0, to: 1.0),
            active: fromRGBA != toRGBA
        )
    }

    /// Returns `0.0` seconds under macOS Reduce Motion (instant target snap), else `normalDuration`.
    pub static fun resolvedDuration(normalDuration: f32, reduceMotion: bool) -> f32
    spec { effects no_alloc, no_recursion } {
        reduceMotion ? 0.0 : FloatMath.max(FloatMath.sanitize(normalDuration, fallback: 0.28), 0.0)
    }

    /// Advances the transition by `dt` seconds; under macOS `reduceMotion: true`, snaps cleanly to
    /// the target color in one step with zero intermediate flicker and drops to `0.0%` idle CPU.
    pub mutating fun stepResolved(dt: f32, reduceMotion: bool) -> bool {
        if !self.active { return false }
        if reduceMotion || self.reducedMotion {
            self.spring = Spring.instant(to: self.spring.target)
            self.active = false
            return false
        }
        self.step(deltaTime: dt)
    }

    /// Advances the spring by `deltaTime` seconds; returns `false` once settled (`0%` idle CPU).
    pub mutating fun step(deltaTime: f32) -> bool {
        if !self.active {
            return false
        }
        let _v: f32 = self.spring.step(deltaTime: deltaTime)
        if self.spring.isSettled(tolerance: 0.001) {
            self.active = false
        }
        self.active
    }

    /// Interrupts mid-flight toward `targetProgress` (`0.0` reverses, `1.0` completes) preserving velocity.
    pub mutating fun interrupt(to targetProgress: f32) {
        self.spring.retarget(to: FloatMath.clamp(FloatMath.sanitize(targetProgress, fallback: 1.0), lower: 0.0, upper: 1.0))
        self.active = true
    }

    /// Evaluates the current perceptual color as packed `0xRRGGBBAA` (overshoot-safe clamped to `[0, 1]`).
    pub fun currentRGBA() -> u32 {
        let raw: f32 = self.active ? self.spring.value() : self.spring.target
        let t: f32 = FloatMath.clamp(FloatMath.sanitize(raw, fallback: 1.0), lower: 0.0, upper: 1.0)
        if t <= 0.0005 {
            return self.fromRGBA
        }
        if t >= 0.9995 {
            return self.toRGBA
        }
        let p2: f32 = t * 100.0
        ColorMix.mix(
            space: self.space,
            hue: self.hueMethod,
            first: ColorRGB.fromRGBA8(self.fromRGBA), firstPercent: 100.0 - p2,
            second: ColorRGB.fromRGBA8(self.toRGBA), secondPercent: p2
        ).toRGBA8()
    }
}

suite "al.std.ui.motion.color_transition perceptual OKLab/OKLCH morphs & WCAG contrast boost" {
    test "OKLab color morph interpolates cleanly, preserves interruption velocity, settles & boosts contrast" {
        var morph = ColorMorph(from: 0x0A84_FFFF, to: 0xFF45_3AFF, space: ColorSpace.oklab)
        let startRGBA: u32 = morph.currentRGBA()
        let _a1: bool = morph.step(deltaTime: 0.08)
        let midRGBA: u32 = morph.currentRGBA()
        let vBefore: f32 = morph.spring.velocity()
        morph.interrupt(to: 0.0)
        let vAfter: f32 = morph.spring.velocity()
        for _ in 0..150 {
            let _k: bool = morph.step(deltaTime: 0.016)
        }
        let endRGBA: u32 = morph.currentRGBA()

        let boostedDark: u32 = ContrastAdaptiveColor.resolveForEnvironment(
            foregroundRGBA: 0x4A4E_69FF, backgroundRGBA: 0x1013_1CFF, increaseContrast: true
        )
        let boostedLight: u32 = ContrastAdaptiveColor.resolveForEnvironment(
            foregroundRGBA: 0xB8BE_CCFF, backgroundRGBA: 0xF5F7_FAFF, increaseContrast: true
        )
        let boostedMidGray: u32 = ContrastAdaptiveColor.ensureWCAG(
            foregroundRGBA: 0x8080_80FF, backgroundRGBA: 0x8080_80FF, minRatio: 4.5
        )
        let boostedCrossoverLo: u32 = ContrastAdaptiveColor.ensureWCAG(
            foregroundRGBA: 0x7575_75FF, backgroundRGBA: 0x7575_75FF, minRatio: 4.5
        )
        let boostedCrossoverHi: u32 = ContrastAdaptiveColor.ensureWCAG(
            foregroundRGBA: 0x7676_76FF, backgroundRGBA: 0x7676_76FF, minRatio: 4.5
        )
        let ratioDark: f32 = ColorContrast.wcagRatio(ColorRGB.fromRGBA8(boostedDark), ColorRGB.fromRGBA8(0x1013_1CFF))
        let ratioLight: f32 = ColorContrast.wcagRatio(ColorRGB.fromRGBA8(boostedLight), ColorRGB.fromRGBA8(0xF5F7_FAFF))
        let ratioMid: f32 = ColorContrast.wcagRatio(ColorRGB.fromRGBA8(boostedMidGray), ColorRGB.fromRGBA8(0x8080_80FF))
        let ratioLo: f32 = ColorContrast.wcagRatio(ColorRGB.fromRGBA8(boostedCrossoverLo), ColorRGB.fromRGBA8(0x7575_75FF))
        let ratioHi: f32 = ColorContrast.wcagRatio(ColorRGB.fromRGBA8(boostedCrossoverHi), ColorRGB.fromRGBA8(0x7676_76FF))

        expect(startRGBA == 0x0A84_FFFF)
        expect(midRGBA != startRGBA)
        expect(midRGBA != 0xFF45_3AFF)
        expect(FloatMath.isApproximatelyEqual(vBefore, vAfter, tolerance: 0.01))
        expect(!morph.active)
        expect(endRGBA == 0x0A84_FFFF)
        expect(ratioDark >= 4.5)
        expect(ratioLight >= 4.5)
        expect(ratioMid >= 4.5)
        expect(ratioLo >= 4.5)
        expect(ratioHi >= 4.5)
    }
}
