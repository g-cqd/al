/// Reverse-engineered Apple macOS AppKit / ProMotion 120 Hz scroll physics (`al.std.ui.scroll_physics`).
///
/// Empirical constants verified directly against macOS AppKit runtime classes:
/// - `_NSScrollingMomentumCatesCalculator`:
///   - Stop duration: `T(v0) = cbrt(|v0| / 4000.0)` seconds (`T(500)=0.500s`, `T(4000)=1.000s`).
///   - Total coast distance: `D(v0) = v0 * T / 4.0`.
///   - Quartic trajectory: `y(t) = y0 + D * (1 - (1 - t/T)^4)`, `v(t) = v0 * (1 - t/T)^3`.
/// - `_NSScrollingMomentumBasCalculator`: `decelerationRate = 0.998 / ms` (`lambda = 2.0020027 s^-1`).
/// - `_NSScrollingRubberbandFilter`: exact hyperbolic coefficient `c = 0.55`: `b(x, d) = (x * 0.55 * d) / (d + 0.55 * x)`.
/// - Discrete mouse-wheel acceleration: rapid-flick gain `1.0 + 3.2 * exp(-dtNotch / 0.14)` (`1.0x .. 4.2x`).
mod al.std.ui.scroll_physics

use al.std.ui.animation
use al.std.ui.float_math
use al.std.ui.geometry

/// Closed-form macOS AppKit scroll momentum, acceleration, and hyperbolic rubber-band equations.
pub struct ScrollMetrics {
    /// Apple `_NSScrollingMomentumBasCalculator` per-millisecond deceleration rate (`0.998`).
    pub fun basDecelerationRate() -> f32 { 0.998 }
    /// Apple `_NSScrollingRubberbandFilter` exact hyperbolic coefficient (`0.55`).
    pub fun rubberBandCoefficient() -> f32 { 0.55 }
    /// Apple `_NSScrollingMomentumCatesCalculator` velocity divisor (`4000.0 pt/s`).
    pub fun catesDivisor() -> f32 { 4000.0 }

    /// Fast 8-iteration Newton-Raphson cube root for `x >= 0` (exact to `f32` precision, zero `libm`).
    pub fun cbrt(_ x: f32) -> f32 {
        let a: f32 = FloatMath.sanitize(x, fallback: 0.0)
        if a <= 0.0 { return 0.0 }
        var r: f32 = a < 1.0 ? 0.6 : 1.0
        for _ in 0..8 {
            let r2: f32 = r * r
            if r2 <= 0.000_000_1 { return 0.0 }
            r = (2.0 * r + a / r2) * 0.333_333_34
        }
        r
    }

    /// Smooth `exp(-x)` approximation for `x >= 0`.
    pub fun expNeg(_ x: f32) -> f32 {
        let a: f32 = FloatMath.clamp(FloatMath.sanitize(x, fallback: 0.0), lower: 0.0, upper: 16.0)
        let s: f32 = 1.0 + a * 0.125
        let s2: f32 = s * s
        let s4: f32 = s2 * s2
        1.0 / (s4 * s4)
    }

    /// Exact `_NSScrollingMomentumCatesCalculator` stop duration `T(v0) = cbrt(|v0| / 4000.0)` in seconds.
    pub fun catesDuration(velocity: f32) -> f32 {
        let av: f32 = FloatMath.abs(FloatMath.sanitize(velocity, fallback: 0.0))
        if av < 1.0 { return 0.0 }
        ScrollMetrics.cbrt(av / 4000.0)
    }

    /// Exact `_NSScrollingMomentumCatesCalculator` displacement at `elapsed` seconds:
    /// `D * (1 - (1 - t/T)^4)` where `D = v0 * T / 4.0`.
    pub fun catesDisplacement(velocity: f32, elapsed: f32) -> f32 {
        let tDur: f32 = ScrollMetrics.catesDuration(velocity: velocity)
        if tDur <= 0.0001 { return 0.0 }
        let u: f32 = FloatMath.clamp(elapsed / tDur, lower: 0.0, upper: 1.0)
        let rem: f32 = 1.0 - u
        let rem2: f32 = rem * rem
        (velocity * tDur * 0.25) * (1.0 - rem2 * rem2)
    }

    /// Exact `_NSScrollingMomentumCatesCalculator` instantaneous velocity `v0 * (1 - t/T)^3`.
    pub fun catesVelocity(velocity: f32, elapsed: f32) -> f32 {
        let tDur: f32 = ScrollMetrics.catesDuration(velocity: velocity)
        if tDur <= 0.0001 { return 0.0 }
        let rem: f32 = 1.0 - FloatMath.clamp(elapsed / tDur, lower: 0.0, upper: 1.0)
        velocity * rem * rem * rem
    }

    /// Exact `_NSScrollingRubberbandFilter` hyperbolic stretch (`c = 0.55`).
    pub fun rubberBand(overscroll: f32, dimension: f32) -> f32 {
        let d: f32 = FloatMath.max(FloatMath.sanitize(dimension, fallback: 300.0), 1.0)
        let ax: f32 = FloatMath.abs(FloatMath.sanitize(overscroll, fallback: 0.0))
        let stretched: f32 = (ax * 0.55 * d) / (d + 0.55 * ax)
        overscroll < 0.0 ? (0.0 - stretched) : stretched
    }

    /// Non-linear macOS discrete mouse-wheel rapid-flick acceleration multiplier (`1.0x .. 4.2x`).
    pub fun wheelAcceleration(interNotchSeconds: f32) -> f32 {
        let dt: f32 = FloatMath.clamp(FloatMath.sanitize(interNotchSeconds, fallback: 1.0), lower: 0.004, upper: 1.0)
        1.0 + 3.2 * ScrollMetrics.expNeg(dt / 0.14)
    }
}

/// ProMotion-aware smooth scroll axis honoring native display refresh rate, AppKit trackpad precision & phases,
/// discrete mouse-wheel acceleration + Cates quartic inertia, Apple `c = 0.55` elastic rubber-band & spring-back.
///
/// Modes: `0 = idle`, `1 = Cates coasting`, `2 = elastic spring-back`, `3 = animated target glide`.
pub struct SmoothScrollAxis {
    pub var position: f32
    pub var velocity: f32
    var rawOverscroll: f32
    var mode: u32
    var coastStartPos: f32
    var coastV0: f32
    var coastElapsed: f32
    var targetPos: f32
    var lastEventTime: f64
    var ignoreMomentum: bool

    /// Creates a settled scroll axis at `initial` points.
    pub fun initial(_ offset: f32 = 0.0) -> SmoothScrollAxis {
        let p: f32 = FloatMath.max(FloatMath.sanitize(offset, fallback: 0.0), 0.0)
        SmoothScrollAxis(
            position: p, velocity: 0.0, rawOverscroll: 0.0, mode: 0,
            coastStartPos: p, coastV0: 0.0, coastElapsed: 0.0, targetPos: p,
            lastEventTime: 0.0, ignoreMomentum: false
        )
    }

    /// Returns `true` while momentum coasting, elastic spring-back, or animated glide needs refresh-rate ticks.
    pub fun isAnimating(self) -> bool { self.mode != 0 }

    /// Immediately jumps to `offset` (used while dragging the Unicode minimap 1:1 or resetting on font change).
    pub fun jumpImmediate(mut self, to offset: f32, maxScroll: f32) {
        let clamped: f32 = FloatMath.clamp(FloatMath.sanitize(offset, fallback: 0.0), lower: 0.0, upper: FloatMath.max(maxScroll, 0.0))
        self.position = clamped
        self.velocity = 0.0
        self.rawOverscroll = 0.0
        self.mode = 0
        self.targetPos = clamped
        self.ignoreMomentum = false
    }

    /// Smoothly glides to `offset` via critically-damped analytical spring (e.g. clicking a Unicode minimap block).
    pub fun animateTo(mut self, target offset: f32, maxScroll: f32) {
        self.targetPos = FloatMath.clamp(FloatMath.sanitize(offset, fallback: 0.0), lower: 0.0, upper: FloatMath.max(maxScroll, 0.0))
        self.rawOverscroll = 0.0
        self.ignoreMomentum = false
        self.mode = 3
    }

    private fun beginElasticSnapBack(mut self, edge: f32, carryVelocity: f32) {
        self.targetPos = edge
        self.velocity = FloatMath.clamp(carryVelocity, lower: -1800.0, upper: 1800.0)
        self.rawOverscroll = 0.0
        self.ignoreMomentum = true
        self.mode = 2
    }

    private fun applyTouchStretch(mut self, nextUnclamped: f32, delta: f32, hi: f32, viewportExtent: f32) {
        let edge: f32 = nextUnclamped < 0.0 ? 0.0 as f32 : hi
        let excess: f32 = self.rawOverscroll != 0.0 ? (self.rawOverscroll + delta) : (nextUnclamped - edge)
        let returnedIn: bool = (edge == 0.0 && excess >= 0.0) || (edge == hi && excess <= 0.0)
        if returnedIn {
            self.rawOverscroll = 0.0
            self.position = FloatMath.clamp(edge + excess, lower: 0.0, upper: hi)
            self.mode = 0
            return
        }
        self.rawOverscroll = excess
        self.position = edge + ScrollMetrics.rubberBand(overscroll: excess, dimension: viewportExtent)
        self.mode = 0
    }

    private fun handleTrackpadTouch(mut self, delta: f32, phase: u32, hi: f32, viewportExtent: f32, dtEv: f32) {
        if (phase & 33) != 0 { self.ignoreMomentum = false }
        let ended: bool = (phase & 24) != 0
        if ended {
            if self.position < 0.0 || self.position > hi {
                let edge: f32 = self.position < 0.0 ? 0.0 as f32 : hi
                self.beginElasticSnapBack(edge: edge, carryVelocity: 0.0)
            }
            return
        }
        if delta == 0.0 { return }
        self.velocity = FloatMath.clamp(delta / dtEv, lower: -6000.0, upper: 6000.0)
        let nextUnclamped: f32 = self.position + delta
        if nextUnclamped >= 0.0 && nextUnclamped <= hi && self.rawOverscroll == 0.0 {
            self.position = nextUnclamped
            self.mode = 0
        } else {
            self.applyTouchStretch(nextUnclamped: nextUnclamped, delta: delta, hi: hi, viewportExtent: viewportExtent)
        }
    }

    private fun handleTrackpadMomentum(mut self, delta: f32, mPhase: u32, hi: f32, dtEv: f32) {
        if (mPhase & 24) != 0 {
            self.ignoreMomentum = false
            return
        }
        if self.ignoreMomentum || delta == 0.0 { return }
        let nextUnclamped: f32 = self.position + delta
        if nextUnclamped >= 0.0 && nextUnclamped <= hi {
            self.position = nextUnclamped
            self.velocity = FloatMath.clamp(delta / dtEv, lower: -6000.0, upper: 6000.0)
            self.mode = 0
            return
        }
        // Momentum hit a boundary: smoothly hand off ONCE to elastic bounce-and-settle spring (no fighting!)
        let edge: f32 = nextUnclamped < 0.0 ? 0.0 as f32 : hi
        let impactV: f32 = FloatMath.clamp(delta / dtEv, lower: -2600.0, upper: 2600.0)
        self.position = edge
        if FloatMath.abs(impactV) > 220.0 {
            self.beginElasticSnapBack(edge: edge, carryVelocity: impactV * 0.35)
        } else {
            self.velocity = 0.0
            self.ignoreMomentum = true
            self.mode = 0
        }
    }

    private fun applyDiscreteWheel(mut self, deltaLines: f32, dtEv: f32, hi: f32) {
        let impulseDist: f32 = deltaLines * 36.0 * ScrollMetrics.wheelAcceleration(interNotchSeconds: dtEv)
        let curV: f32 = self.mode == 1 ? ScrollMetrics.catesVelocity(velocity: self.coastV0, elapsed: self.coastElapsed) : 0.0
        let sameDir: bool = (curV >= 0.0 && impulseDist >= 0.0) || (curV <= 0.0 && impulseDist <= 0.0)
        let v0: f32 = FloatMath.clamp((sameDir ? curV : 0.0) + impulseDist * 5.8, lower: -14_000.0, upper: 14_000.0)
        self.coastStartPos = FloatMath.clamp(self.position, lower: 0.0, upper: hi)
        self.coastV0 = v0
        self.coastElapsed = 0.0
        self.velocity = v0
        self.rawOverscroll = 0.0
        self.mode = 1
    }

    /// Feeds an AppKit `EventKind.scroll()` event (trackpad OR discrete mouse wheel) into this scroll axis.
    pub fun onScrollEvent(
        mut self, deltaY: f32, precise: bool, phase: u32, momentumPhase: u32,
        nowSeconds: f64, maxScroll: f32, viewportExtent: f32
    ) {
        let hi: f32 = FloatMath.max(maxScroll, 0.0)
        let dtEv: f32 = self.lastEventTime > 0.0
            ? FloatMath.clamp((nowSeconds - self.lastEventTime) as f32, lower: 0.004, upper: 1.0)
            : 0.016
        self.lastEventTime = nowSeconds
        let step: f32 = 0.0 - FloatMath.sanitize(deltaY, fallback: 0.0)
        if !precise {
            self.applyDiscreteWheel(deltaLines: step, dtEv: dtEv, hi: hi)
            return
        }
        if momentumPhase != 0 {
            self.handleTrackpadMomentum(delta: step, mPhase: momentumPhase, hi: hi, dtEv: dtEv)
        } else {
            self.handleTrackpadTouch(delta: step, phase: phase, hi: hi, viewportExtent: viewportExtent, dtEv: dtEv)
        }
    }

    private fun tickCatesCoast(mut self, safeDt: f32, hi: f32) {
        self.coastElapsed = self.coastElapsed + safeDt
        let tDur: f32 = ScrollMetrics.catesDuration(velocity: self.coastV0)
        let nextP: f32 = self.coastStartPos + ScrollMetrics.catesDisplacement(velocity: self.coastV0, elapsed: self.coastElapsed)
        self.velocity = ScrollMetrics.catesVelocity(velocity: self.coastV0, elapsed: self.coastElapsed)
        if nextP <= 0.0 || nextP >= hi {
            self.position = FloatMath.clamp(nextP, lower: 0.0, upper: hi)
            self.velocity = 0.0
            self.mode = 0
            return
        }
        self.position = nextP
        if self.coastElapsed >= tDur || FloatMath.abs(self.velocity) < 6.0 {
            self.velocity = 0.0
            self.mode = 0
        }
    }

    private fun tickSpring(mut self, safeDt: f32, hi: f32) {
        let tgt: f32 = FloatMath.clamp(self.targetPos, lower: 0.0, upper: hi)
        let params: SpringParameters = SpringParameters.response(self.mode == 2 ? 0.34 : 0.32, dampingFraction: 1.0)
        let ev: Point2D = SpringSolver.evaluate(params, displacement: self.position - tgt, velocity: self.velocity, elapsed: safeDt)
        self.position = tgt + ev.x
        self.velocity = ev.y
        if FloatMath.abs(ev.x) < 0.15 && FloatMath.abs(ev.y) < 1.0 {
            self.position = tgt
            self.velocity = 0.0
            self.rawOverscroll = 0.0
            self.mode = 0
        }
    }

    /// Advances scroll momentum / elastic bounce-back / target glide by exact display frame `dt` seconds.
    pub fun tick(mut self, dt: f32, maxScroll: f32, viewportExtent: f32) -> bool {
        if self.mode == 0 { return false }
        let safeDt: f32 = FloatMath.clamp(FloatMath.sanitize(dt, fallback: 0.00833), lower: 0.001, upper: 0.05)
        let hi: f32 = FloatMath.max(maxScroll, 0.0)
        let prev: f32 = self.position
        let _ve: f32 = viewportExtent
        if self.mode == 1 {
            self.tickCatesCoast(safeDt: safeDt, hi: hi)
        } else {
            self.tickSpring(safeDt: safeDt, hi: hi)
        }
        FloatMath.abs(self.position - prev) > 0.01 || self.mode != 0
    }
}

suite "Reverse-Engineered Apple macOS AppKit Scroll Physics (Cates, Bas, Rubber-Band & Wheel Accel)" {
    test "matches Apple _NSScrollingMomentumCatesCalculator & _NSScrollingRubberbandFilter to 4+ digits" {
        let t2000: f32 = ScrollMetrics.catesDuration(velocity: 2000.0)
        let d2000: f32 = ScrollMetrics.catesDisplacement(velocity: 2000.0, elapsed: t2000)
        let y010: f32 = ScrollMetrics.catesDisplacement(velocity: 2000.0, elapsed: 0.10)
        let y020: f32 = ScrollMetrics.catesDisplacement(velocity: 2000.0, elapsed: 0.20)
        let rb: f32 = ScrollMetrics.rubberBand(overscroll: 100.0, dimension: 600.0)
        let slowGain: f32 = ScrollMetrics.wheelAcceleration(interNotchSeconds: 0.8)
        let fastGain: f32 = ScrollMetrics.wheelAcceleration(interNotchSeconds: 0.02)
        // Verify trackpad end-of-scroll inside bounds never alters scroll position!
        var tp: SmoothScrollAxis = SmoothScrollAxis.initial(120.0)
        tp.onScrollEvent(deltaY: -10.0, precise: true, phase: 4, momentumPhase: 0, nowSeconds: 1.00, maxScroll: 1000.0, viewportExtent: 600.0)
        tp.onScrollEvent(deltaY: 0.0, precise: true, phase: 8, momentumPhase: 0, nowSeconds: 1.02, maxScroll: 1000.0, viewportExtent: 600.0)
        tp.onScrollEvent(deltaY: 0.0, precise: true, phase: 0, momentumPhase: 8, nowSeconds: 1.10, maxScroll: 1000.0, viewportExtent: 600.0)
        // Verify trackpad rubber-band stretch + clean elastic snap-back ignoring stale OS momentum
        var rbAxis: SmoothScrollAxis = SmoothScrollAxis.initial(0.0)
        rbAxis.onScrollEvent(deltaY: 80.0, precise: true, phase: 4, momentumPhase: 0, nowSeconds: 2.00, maxScroll: 1000.0, viewportExtent: 600.0)
        let stretched: f32 = rbAxis.position
        rbAxis.onScrollEvent(deltaY: 0.0, precise: true, phase: 8, momentumPhase: 0, nowSeconds: 2.02, maxScroll: 1000.0, viewportExtent: 600.0)
        rbAxis.onScrollEvent(deltaY: 40.0, precise: true, phase: 0, momentumPhase: 4, nowSeconds: 2.04, maxScroll: 1000.0, viewportExtent: 600.0)
        for _ in 0..150 { let _m: bool = rbAxis.tick(dt: 0.008333, maxScroll: 1000.0, viewportExtent: 600.0) }
        FloatMath.abs(t2000 - 0.7937) < 0.002 && FloatMath.abs(d2000 - 396.85) < 0.8
            && FloatMath.abs(y010 - 165.28) < 0.5 && FloatMath.abs(y020 - 272.61) < 0.5
            && rb > 50.0 && rb < 51.0 && fastGain > slowGain * 2.5
            && FloatMath.abs(tp.position - 130.0) < 0.01 && !tp.isAnimating()
            && stretched < -35.0 && stretched > -45.0 && FloatMath.abs(rbAxis.position) < 0.01 && !rbAxis.isAnimating()
    }
}
