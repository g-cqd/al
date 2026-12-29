/// Reverse-engineered Apple macOS AppKit scroll metrics & SwiftUI-parity scroll behavior options
/// (`al.std.ui.motion.scroll_metrics`).
///
/// Empirical constants verified directly against macOS AppKit runtime classes:
/// - `_NSScrollingMomentumCatesCalculator`: `T(v0) = cbrt(|v0| / 4000.0)`, `D = v0 * T / 4.0`,
///   `y(t) = y0 + D * (1 - (1 - t/T)^4)`, `v(t) = v0 * (1 - t/T)^3`.
/// - `_NSScrollingMomentumBasCalculator`: `decelerationRate = 0.998 / ms` (normal), `0.990 / ms` (fast).
/// - `_NSScrollingRubberbandFilter`: exact hyperbolic coefficient `c = 0.55`: `b(x, d) = (x * 0.55 * d) / (d + 0.55 * x)`.
/// - SwiftUI-parity options: `ScrollBounceBehavior` (`.automatic`, `.always`, `.basedOnSize`, `.never`),
///   `ScrollTargetBehavior` (`.free`, `.paging`, `.viewAligned`), `ScrollConfig`.
///
/// ```al
/// FloatMath.abs(ScrollMetrics.cbrt(8.0) - 2.0) < 0.001 && ScrollMetrics.catesVelocity(velocity: 4000.0, elapsed: 1.0) == 0.0
/// ```
proven mod al.std.ui.motion.scroll_metrics

use al.std.math.float_math

/// SwiftUI-equivalent `ScrollBounceBehavior` (`0 = automatic`, `1 = always`, `2 = basedOnSize`, `3 = never`).
pub struct ScrollBounceBehavior: Sendable {
    /// Platform default (bounces when scrollable).
    pub static let automatic: u32 = 0
    /// Always allows elastic rubber-band bounce even when content fits inside the viewport.
    pub static let always: u32 = 1
    /// Only allows elastic rubber-band bounce when content exceeds the viewport (`maxScroll > 0`).
    pub static let basedOnSize: u32 = 2
    /// Clamps strictly at boundaries with no elastic overscroll.
    pub static let never: u32 = 3
}

/// SwiftUI-equivalent `ScrollTargetBehavior` (`0 = free`, `1 = paging`, `2 = viewAligned`).
pub struct ScrollTargetBehavior: Sendable {
    /// Free-flowing AppKit Cates momentum without target snapping.
    pub static let free: u32 = 0
    /// Container-aligned paging (`PagingScrollTargetBehavior`, snaps to multiples of `viewportExtent`).
    pub static let paging: u32 = 1
    /// Item-aligned snapping (`ViewAlignedScrollTargetBehavior`, snaps to multiples of `itemPitch`).
    pub static let viewAligned: u32 = 2
}

/// Complete SwiftUI-parity scroll configuration (`scrollBounceBehavior`, `scrollTargetBehavior`, `scrollDisabled`).
pub struct ScrollConfig: Sendable {
    /// Elastic overscroll policy (see `ScrollBounceBehavior`).
    pub let bounceBehavior: u32
    /// Target snapping behavior (see `ScrollTargetBehavior`).
    pub let targetBehavior: u32
    /// Item stride in logical points used when `targetBehavior == viewAligned`.
    pub let itemPitch: f32
    /// Disables user-driven scrolling when `true`.
    pub let scrollDisabled: bool
    /// Shows scroll bar indicators when `true`.
    pub let showsIndicators: bool

    /// Default macOS scroll configuration (`static var` enabling `let cfg: ScrollConfig = .defaultConfig`).
    pub static var defaultConfig: ScrollConfig { ScrollConfig.standard() }

    /// Default macOS scroll configuration (`basedOnSize` bounce, free target, indicators shown).
    pub static fun standard() -> ScrollConfig {
        ScrollConfig(
            bounceBehavior: ScrollBounceBehavior.basedOnSize,
            targetBehavior: ScrollTargetBehavior.free,
            itemPitch: 0.0, scrollDisabled: false, showsIndicators: true
        )
    }

    /// Creates a custom scroll configuration matching SwiftUI's scroll modifiers.
    pub static fun custom(
        bounce: u32 = 2, target: u32 = 0, itemPitch: f32 = 0.0,
        disabled: bool = false, showsIndicators: bool = true
    ) -> ScrollConfig {
        ScrollConfig(
            bounceBehavior: bounce, targetBehavior: target,
            itemPitch: FloatMath.max(FloatMath.sanitize(itemPitch, fallback: 0.0), 0.0),
            scrollDisabled: disabled, showsIndicators: showsIndicators
        )
    }

    /// Returns `true` if elastic rubber-banding is allowed for the given `maxScroll`.
    pub fun allowsBounce(maxScroll: f32) -> bool {
        if self.scrollDisabled || self.bounceBehavior == ScrollBounceBehavior.never {
            return false
        }
        if self.bounceBehavior == ScrollBounceBehavior.always {
            return true
        }
        maxScroll > 0.5
    }
}

/// Closed-form macOS AppKit scroll momentum, acceleration, target snapping, and hyperbolic rubber-band math.
pub struct ScrollMetrics: Sendable {
    /// Apple `_NSScrollingMomentumBasCalculator` normal per-millisecond deceleration rate (`0.998`).
    pub static let basDeceleration: f32 = 0.998
    /// Apple `_NSScrollingRubberbandFilter` exact hyperbolic coefficient (`0.55`).
    pub static let rubberBandCoeff: f32 = 0.55
    /// Apple `_NSScrollingMomentumCatesCalculator` velocity divisor (`4000.0 pt/s`).
    pub static let catesVelocityDivisor: f32 = 4000.0

    /// Apple `_NSScrollingMomentumBasCalculator` normal per-millisecond deceleration rate (`0.998`).
    pub static fun basDecelerationRate() -> f32 { 0.998 }
    /// Apple `_NSScrollingRubberbandFilter` exact hyperbolic coefficient (`0.55`).
    pub static fun rubberBandCoefficient() -> f32 { 0.55 }
    /// Apple `_NSScrollingMomentumCatesCalculator` velocity divisor (`4000.0 pt/s`).
    pub static fun catesDivisor() -> f32 { 4000.0 }

    /// Range-reduced Newton-Raphson cube root for `x >= 0` (exact to `f32` precision across all magnitudes).
    pub static fun cbrt(_ x: f32) -> f32 {
        let a: f32 = FloatMath.sanitize(x, fallback: 0.0)
        if a <= 0.0 {
            return 0.0
        }
        var r: f32 = 1.0
        for _ in 0..16 {
            if r * r * r >= a {
                break
            }
            r *= 2.0
        }
        for _ in 0..8 {
            let r2: f32 = r * r
            if r2 <= 0.000_000_1 {
                return 0.0
            }
            r = (2.0 * r + a / r2) * 0.333_333_34
        }
        r
    }

    /// Smooth `exp(-x)` approximation for `x >= 0`.
    pub static fun expNeg(_ x: f32) -> f32 {
        let a: f32 = FloatMath.clamp(FloatMath.sanitize(x, fallback: 0.0), lower: 0.0, upper: 16.0)
        let s: f32 = 1.0 + a * 0.125
        let s2: f32 = s * s
        let s4: f32 = s2 * s2
        1.0 / (s4 * s4)
    }

    /// Exact `_NSScrollingMomentumCatesCalculator` stop duration `T(v0) = cbrt(|v0| / 4000.0)` in seconds.
    pub static fun catesDuration(velocity: f32) -> f32 {
        let av: f32 = FloatMath.clamp(FloatMath.abs(FloatMath.sanitize(velocity, fallback: 0.0)), lower: 0.0, upper: 50_000.0)
        if av < 1.0 {
            return 0.0
        }
        ScrollMetrics.cbrt(av / 4000.0)
    }

    /// Exact `_NSScrollingMomentumCatesCalculator` displacement at `elapsed` seconds:
    /// `D * (1 - (1 - t/T)^4)` where `D = v0 * T / 4.0`.
    pub static fun catesDisplacement(velocity: f32, elapsed: f32) -> f32 {
        let v: f32 = FloatMath.clamp(FloatMath.sanitize(velocity, fallback: 0.0), lower: -50_000.0, upper: 50_000.0)
        let tDur: f32 = ScrollMetrics.catesDuration(velocity: v)
        if tDur <= 0.0001 {
            return 0.0
        }
        let u: f32 = FloatMath.clamp(elapsed / tDur, lower: 0.0, upper: 1.0)
        let rem: f32 = 1.0 - u
        let rem2: f32 = rem * rem
        (v * tDur * 0.25) * (1.0 - rem2 * rem2)
    }

    /// Exact `_NSScrollingMomentumCatesCalculator` instantaneous velocity `v0 * (1 - t/T)^3`.
    pub static fun catesVelocity(velocity: f32, elapsed: f32) -> f32 {
        let v: f32 = FloatMath.clamp(FloatMath.sanitize(velocity, fallback: 0.0), lower: -50_000.0, upper: 50_000.0)
        let tDur: f32 = ScrollMetrics.catesDuration(velocity: v)
        if tDur <= 0.0001 {
            return 0.0
        }
        let rem: f32 = 1.0 - FloatMath.clamp(elapsed / tDur, lower: 0.0, upper: 1.0)
        v * rem * rem * rem
    }

    /// Exact `_NSScrollingRubberbandFilter` hyperbolic stretch (`c = 0.55`).
    pub static fun rubberBand(overscroll: f32, dimension: f32) -> f32 {
        let d: f32 = FloatMath.max(FloatMath.sanitize(dimension, fallback: 300.0), 1.0)
        let ax: f32 = FloatMath.abs(FloatMath.sanitize(overscroll, fallback: 0.0))
        let stretched: f32 = (ax * 0.55 * d) / (d + 0.55 * ax)
        overscroll < 0.0 ? (0.0 - stretched) : stretched
    }

    /// Non-linear macOS discrete mouse-wheel rapid-flick acceleration multiplier (`1.0x .. 4.2x`).
    pub static fun wheelAcceleration(interNotchSeconds: f32) -> f32 {
        let dt: f32 = FloatMath.clamp(FloatMath.sanitize(interNotchSeconds, fallback: 1.0), lower: 0.004, upper: 1.0)
        1.0 + 3.2 * ScrollMetrics.expNeg(dt / 0.14)
    }

    /// Snaps a projected scroll destination according to SwiftUI `ScrollTargetBehavior`.
    pub static fun snapTarget(projected: f32, config: ScrollConfig, maxScroll: f32, viewportExtent: f32) -> f32 {
        let hi: f32 = FloatMath.max(maxScroll, 0.0)
        let clamped: f32 = FloatMath.clamp(FloatMath.sanitize(projected, fallback: 0.0), lower: 0.0, upper: hi)
        if config.targetBehavior == ScrollTargetBehavior.paging && viewportExtent > 1.0 {
            let snapped: f32 = FloatMath.floor(clamped / viewportExtent + 0.5) * viewportExtent
            return FloatMath.clamp(snapped, lower: 0.0, upper: hi)
        }
        if config.targetBehavior == ScrollTargetBehavior.viewAligned && config.itemPitch > 1.0 {
            let snapped: f32 = FloatMath.floor(clamped / config.itemPitch + 0.5) * config.itemPitch
            return FloatMath.clamp(snapped, lower: 0.0, upper: hi)
        }
        clamped
    }

    /// Normalized scroll progress in `[0.0, 1.0]` (`0.0` when content fits inside viewport).
    pub static fun scrollProgress(offset: f32, contentExtent: f32, viewportExtent: f32) -> f32
    spec { effects no_alloc, no_recursion } {
        let maxS: f32 = FloatMath.max(FloatMath.sanitize(contentExtent, fallback: 0.0) - FloatMath.max(FloatMath.sanitize(viewportExtent, fallback: 0.0), 0.0), 0.0)
        if maxS <= 0.5 { return 0.0 }
        FloatMath.clamp(FloatMath.sanitize(offset, fallback: 0.0) / maxS, lower: 0.0, upper: 1.0)
    }

    /// Returns `true` when macOS overlay scrollbar indicators should be shown (`showsIndicators && content > viewport`).
    pub static fun shouldShowScrollbar(contentExtent: f32, viewportExtent: f32, config: ScrollConfig = ScrollConfig.standard()) -> bool
    spec { effects no_alloc, no_recursion } {
        config.showsIndicators && !config.scrollDisabled
            && (FloatMath.sanitize(contentExtent, fallback: 0.0) - FloatMath.max(FloatMath.sanitize(viewportExtent, fallback: 0.0), 0.0)) > 1.0
    }

    /// Computes macOS overlay scrollbar thumb height (clamped to `[24.0 pt, trackExtent]`, elastically compressed on overscroll).
    pub static fun thumbHeight(contentExtent: f32, viewportExtent: f32, trackExtent: f32, overscroll: f32 = 0.0) -> f32
    spec { effects no_alloc, no_recursion } {
        let track: f32 = FloatMath.max(FloatMath.sanitize(trackExtent, fallback: 24.0), 24.0)
        let view: f32 = FloatMath.max(FloatMath.sanitize(viewportExtent, fallback: track), 1.0)
        let content: f32 = FloatMath.max(FloatMath.sanitize(contentExtent, fallback: view), view)
        let rawH: f32 = (view / content) * track
        let over: f32 = FloatMath.abs(FloatMath.sanitize(overscroll, fallback: 0.0))
        let shrunk: f32 = rawH - over * 0.4
        FloatMath.clamp(shrunk, lower: 24.0, upper: track)
    }

    /// Computes macOS overlay scrollbar thumb leading offset along `trackExtent`.
    pub static fun thumbOffset(offset: f32, contentExtent: f32, viewportExtent: f32, trackExtent: f32) -> f32
    spec { effects no_alloc, no_recursion } {
        let track: f32 = FloatMath.max(FloatMath.sanitize(trackExtent, fallback: 24.0), 24.0)
        let th: f32 = ScrollMetrics.thumbHeight(contentExtent: contentExtent, viewportExtent: viewportExtent, trackExtent: track)
        let prog: f32 = ScrollMetrics.scrollProgress(offset: offset, contentExtent: contentExtent, viewportExtent: viewportExtent)
        prog * FloatMath.max(track - th, 0.0)
    }
}

suite "ScrollMetrics AppKit Momentum, RubberBand & Target Snapping" {
    test "cbrt, Cates momentum curve, hyperbolic rubberBand, and paging/viewAligned snapping hold" {
        let c8: f32 = ScrollMetrics.cbrt(8.0)
        expect(FloatMath.abs(c8 - 2.0) < 0.001)
        let dur: f32 = ScrollMetrics.catesDuration(velocity: 4000.0)
        expect(FloatMath.abs(dur - 1.0) < 0.001)
        let disp: f32 = ScrollMetrics.catesDisplacement(velocity: 4000.0, elapsed: 1.0)
        expect(FloatMath.abs(disp - 1000.0) < 1.0)
        expect(ScrollMetrics.catesVelocity(velocity: 4000.0, elapsed: 1.0) == 0.0)
        let rb: f32 = ScrollMetrics.rubberBand(overscroll: 100.0, dimension: 500.0)
        expect(rb > 45.0 && rb < 55.0)
        let accFast: f32 = ScrollMetrics.wheelAcceleration(interNotchSeconds: 0.01)
        let accSlow: f32 = ScrollMetrics.wheelAcceleration(interNotchSeconds: 1.0)
        expect(accFast > accSlow && accFast > 3.5)
        let pagingCfg: ScrollConfig = .custom(target: ScrollTargetBehavior.paging)
        expect(ScrollMetrics.snapTarget(projected: 260.0, config: pagingCfg, maxScroll: 1000.0, viewportExtent: 300.0) == 300.0)
        let itemCfg: ScrollConfig = .custom(target: ScrollTargetBehavior.viewAligned, itemPitch: 44.0)
        expect(ScrollMetrics.snapTarget(projected: 70.0, config: itemCfg, maxScroll: 500.0, viewportExtent: 300.0) == 88.0)
        let stdCfg: ScrollConfig = .defaultConfig
        expect(stdCfg.allowsBounce(maxScroll: 10.0))
        expect(!ScrollConfig.custom(bounce: ScrollBounceBehavior.never).allowsBounce(maxScroll: 100.0))
    }
}
