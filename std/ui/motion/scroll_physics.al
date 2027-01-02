/// ProMotion 120 Hz smooth scroll controller honoring native display refresh rate, AppKit trackpad & wheel physics,
/// direct pointer dragging, and SwiftUI `ScrollBounceBehavior` / `ScrollTargetBehavior` (`al.std.ui.motion.scroll_physics`).
///
/// ```al
/// var axis = SmoothScrollAxis.initial(100.0)
/// axis.dragBy(delta: 20.0, dt: 0.016, maxScroll: 800.0, viewportExtent: 500.0)
/// axis.offset >= 0.0
/// ```
proven mod al.std.ui.motion.scroll_physics

use al.std.math.float_math
use al.std.math.geometry
use al.std.ui.motion.animation
use al.std.ui.motion.scroll_metrics

/// ProMotion-aware smooth scroll axis honoring native display refresh rate, SwiftUI `ScrollConfig`,
/// direct 1:1 trackpad & pointer dragging, Cates quartic inertia, Apple `c = 0.55` rubber-band & spring-back.
///
/// Modes: `0 = idle`, `1 = Cates coasting`, `2 = elastic spring-back`, `3 = animated target glide`.
pub struct SmoothScrollAxis {
    /// Current scroll offset in logical points (may overscroll elastically past bounds).
    pub var position: f32
    /// Current instantaneous scroll velocity in points per second.
    pub var velocity: f32
    /// Active SwiftUI-parity scroll bounce, target, and indicator configuration.
    pub var config: ScrollConfig
    var rawOverscroll: f32
    var mode: u32
    var coastStartPos: f32
    var coastV0: f32
    var coastElapsed: f32
    var targetPos: f32
    var lastEventTime: f64
    var ignoreMomentum: bool

    /// Creates a settled scroll axis at `initial` points with optional SwiftUI `ScrollConfig`.
    pub static fun initial(_ offset: f32 = 0.0, config: ScrollConfig = ScrollConfig.standard()) -> SmoothScrollAxis {
        let p: f32 = FloatMath.max(FloatMath.sanitize(offset, fallback: 0.0), 0.0)
        SmoothScrollAxis(
            position: p, velocity: 0.0, config: config, rawOverscroll: 0.0, mode: 0,
            coastStartPos: p, coastV0: 0.0, coastElapsed: 0.0, targetPos: p,
            lastEventTime: 0.0, ignoreMomentum: false
        )
    }

    /// Computes non-negative maximum scroll extent `max(contentLen - viewportLen, 0)` (`contentLen <= viewportLen ==> result == 0`).
    pub static fun maxScrollExtent(contentLen: i64, viewportLen: i64) -> i64
    spec {
        effects no_alloc, no_recursion
        requires contentLen >= 0 && contentLen <= 1_000_000_000 && viewportLen >= 0 && viewportLen <= 1_000_000_000
        ensures result >= 0 && result <= contentLen && result <= 1_000_000_000 && (contentLen <= viewportLen ==> result == 0)
    } {
        contentLen <= viewportLen ? 0 : (contentLen - viewportLen)
    }

    /// Clamps any integer/fixed-point scroll offset strictly into `[0, maxScroll]`.
    pub static fun clampScrollOffset(offset: i64, maxScroll: i64) -> i64
    spec {
        effects no_alloc, no_recursion
        requires maxScroll >= 0 && maxScroll <= 1_000_000_000 && offset >= -1_000_000_000 && offset <= 2_000_000_000
        ensures result >= 0 && result <= maxScroll && result <= 1_000_000_000
    } {
        offset < 0 ? 0 : (offset > maxScroll ? maxScroll : offset)
    }

    /// Exact Apple `c = 0.55` fixed-point rubber-band displacement (`(55 * x * d) / (55 * x + 100 * d)`):
    /// proven non-negative, non-divergent (`<= overscroll`), and bounded strictly by viewport `dimension`.
    pub static fun rubberBandFixed(overscroll: i64, dimension: i64) -> i64
    spec {
        effects no_alloc, no_recursion
        requires overscroll >= 0 && overscroll <= 100_000 && dimension >= 1 && dimension <= 100_000
        ensures result >= 0 && result <= overscroll && result <= dimension && result <= 100_000
    } {
        let num: i64 = 55 * overscroll * dimension
        let den: i64 = 55 * overscroll + 100 * dimension
        let raw: i64 = num / den
        let cap: i64 = overscroll < dimension ? overscroll : dimension
        raw < 0 ? 0 : (raw > cap ? cap : raw)
    }

    /// Monotonic fixed-point momentum velocity decay (`vel * keepPerMille / 1000`): proven non-negative & `<= vel`.
    pub static fun decayVelocityFixed(vel: i64, keepPerMille: i64) -> i64
    spec {
        effects no_alloc, no_recursion
        requires vel >= 0 && vel <= 1_000_000 && keepPerMille >= 0 && keepPerMille <= 999
        ensures result >= 0 && result <= vel && result <= 1_000_000
    } {
        let next: i64 = (vel * keepPerMille) / 1000
        next > vel ? vel : (next < 0 ? 0 : next)
    }

    /// Applies a bounded scroll step `delta` to `pos`, clamping the resulting position into `[0, maxScroll]`.
    pub static fun stepPositionBounded(pos: i64, delta: i64, maxScroll: i64) -> i64
    spec {
        effects no_alloc, no_recursion
        requires maxScroll >= 0 && maxScroll <= 1_000_000_000 && pos >= 0 && pos <= maxScroll && delta >= -1_000_000 && delta <= 1_000_000
        ensures result >= 0 && result <= maxScroll && result <= 1_000_000_000
    } {
        let next: i64 = pos + delta
        next < 0 ? 0 : (next > maxScroll ? maxScroll : next)
    }

    /// Returns `true` while momentum coasting, elastic spring-back, or animated glide needs refresh-rate ticks.
    pub var isAnimating: bool { self.mode != 0 }

    /// Immediately jumps to `offset` (used while dragging a scrollbar/minimap 1:1 or resetting on content change).
    pub mutating fun jumpImmediate(to offset: f32, maxScroll: f32) {
        let clamped: f32 = FloatMath.clamp(FloatMath.sanitize(offset, fallback: 0.0), lower: 0.0, upper: FloatMath.max(maxScroll, 0.0))
        self.position = clamped
        self.velocity = 0.0
        self.rawOverscroll = 0.0
        self.mode = 0
        self.targetPos = clamped
        self.ignoreMomentum = false
    }

    /// Smoothly glides to `offset` via critically-damped analytical spring (e.g. clicking a Unicode minimap block).
    pub mutating fun animateTo(target offset: f32, maxScroll: f32) {
        self.targetPos = FloatMath.clamp(FloatMath.sanitize(offset, fallback: 0.0), lower: 0.0, upper: FloatMath.max(maxScroll, 0.0))
        self.rawOverscroll = 0.0
        self.ignoreMomentum = false
        self.mode = 3
    }

    private mutating fun beginElasticSnapBack(edge: f32, carryVelocity: f32) {
        self.targetPos = edge
        self.velocity = FloatMath.clamp(carryVelocity, lower: -1800.0, upper: 1800.0)
        self.rawOverscroll = 0.0
        self.ignoreMomentum = true
        self.mode = 2
    }

    private mutating fun applyDirectDragDelta(delta: f32, hi: f32, viewportExtent: f32) {
        let canBounce: bool = self.config.allowsBounce(maxScroll: hi)
        if self.rawOverscroll != 0.0 {
            let edge: f32 = self.rawOverscroll < 0.0 ? 0.0 as f32 : hi
            let nextEx: f32 = self.rawOverscroll + delta
            if (edge == 0.0 && nextEx >= 0.0) || (edge == hi && nextEx <= 0.0) {
                self.rawOverscroll = 0.0
                self.position = FloatMath.clamp(edge + nextEx, lower: 0.0, upper: hi)
                return
            }
            self.rawOverscroll = nextEx
            self.position = edge + ScrollMetrics.rubberBand(overscroll: nextEx, dimension: viewportExtent)
            return
        }
        let nextP: f32 = self.position + delta
        if nextP >= 0.0 && nextP <= hi {
            self.position = nextP
            return
        }
        let edge: f32 = nextP < 0.0 ? 0.0 as f32 : hi
        if !canBounce {
            self.position = edge
            return
        }
        self.rawOverscroll = nextP - edge
        self.position = edge + ScrollMetrics.rubberBand(overscroll: self.rawOverscroll, dimension: viewportExtent)
    }

    private mutating fun finishDragOrSnap(hi: f32, viewportExtent: f32, carryVelocity: f32) {
        if self.position < 0.0 || self.position > hi {
            let edge: f32 = self.position < 0.0 ? 0.0 as f32 : hi
            self.beginElasticSnapBack(edge: edge, carryVelocity: 0.0)
            return
        }
        if self.config.targetBehavior != ScrollTargetBehavior.free {
            let proj: f32 = self.position + ScrollMetrics.catesDisplacement(velocity: carryVelocity, elapsed: ScrollMetrics.catesDuration(velocity: carryVelocity))
            let snapped: f32 = ScrollMetrics.snapTarget(projected: proj, config: self.config, maxScroll: hi, viewportExtent: viewportExtent)
            self.velocity = carryVelocity
            self.animateTo(target: snapped, maxScroll: hi)
        }
    }

    /// Directly drags content by `delta` points (pointer/touch drag) — scrolls 1:1 immediately whenever scroll is possible.
    pub mutating fun dragBy(delta: f32, dt: f32, maxScroll: f32, viewportExtent: f32) {
        if self.config.scrollDisabled {
            return
        }
        let hi: f32 = FloatMath.max(maxScroll, 0.0)
        self.mode = 0
        self.ignoreMomentum = false
        let safeDt: f32 = FloatMath.clamp(FloatMath.sanitize(dt, fallback: 0.016), lower: 0.004, upper: 0.25)
        self.velocity = FloatMath.clamp(delta / safeDt, lower: -6000.0, upper: 6000.0)
        self.applyDirectDragDelta(delta: delta, hi: hi, viewportExtent: viewportExtent)
    }

    /// Ends a direct pointer/touch drag gesture, triggering Cates momentum, target snap, or elastic spring-back.
    pub mutating fun endDrag(maxScroll: f32, viewportExtent: f32) {
        let hi: f32 = FloatMath.max(maxScroll, 0.0)
        if self.position < 0.0 || self.position > hi {
            self.finishDragOrSnap(hi: hi, viewportExtent: viewportExtent, carryVelocity: 0.0)
            return
        }
        if self.config.targetBehavior != ScrollTargetBehavior.free {
            let carryVel: f32 = self.velocity
            self.finishDragOrSnap(hi: hi, viewportExtent: viewportExtent, carryVelocity: carryVel)
            return
        }
        if FloatMath.abs(self.velocity) > 80.0 {
            self.coastStartPos = self.position
            self.coastV0 = self.velocity
            self.coastElapsed = 0.0
            self.mode = 1
        }
    }

    private mutating fun handleTrackpadTouch(delta: f32, phase: u32, hi: f32, viewportExtent: f32, dtEv: f32) {
        if (phase & 24) != 0 {
            let carryVel: f32 = self.velocity
            self.finishDragOrSnap(hi: hi, viewportExtent: viewportExtent, carryVelocity: carryVel)
            return
        }
        self.mode = 0
        self.ignoreMomentum = false
        if delta == 0.0 {
            return
        }
        self.velocity = FloatMath.clamp(delta / dtEv, lower: -6000.0, upper: 6000.0)
        self.applyDirectDragDelta(delta: delta, hi: hi, viewportExtent: viewportExtent)
    }

    private mutating fun handleTrackpadMomentum(delta: f32, mPhase: u32, hi: f32, dtEv: f32) {
        if (mPhase & 24) != 0 {
            self.ignoreMomentum = false
            return
        }
        if delta == 0.0 {
            return
        }
        let nextP: f32 = self.position + delta
        if self.ignoreMomentum {
            if nextP >= 0.0 && nextP <= hi && self.mode == 0 {
                self.ignoreMomentum = false
            } else {
                return
            }
        }
        if nextP >= 0.0 && nextP <= hi {
            self.position = nextP
            self.velocity = FloatMath.clamp(delta / dtEv, lower: -6000.0, upper: 6000.0)
            self.mode = 0
            return
        }
        let edge: f32 = nextP < 0.0 ? 0.0 as f32 : hi
        let impactV: f32 = FloatMath.clamp(delta / dtEv, lower: -2600.0, upper: 2600.0)
        self.position = edge
        if self.config.allowsBounce(maxScroll: hi) && FloatMath.abs(impactV) > 260.0 {
            self.beginElasticSnapBack(edge: edge, carryVelocity: impactV * 0.30)
        } else {
            self.velocity = 0.0
            self.ignoreMomentum = true
            self.mode = 0
        }
    }

    private mutating fun applyDiscreteWheel(deltaLines: f32, dtEv: f32, hi: f32, viewportExtent: f32) {
        let impulseDist: f32 = deltaLines * 36.0 * ScrollMetrics.wheelAcceleration(interNotchSeconds: dtEv)
        let curV: f32 = self.mode == 1 ? ScrollMetrics.catesVelocity(velocity: self.coastV0, elapsed: self.coastElapsed) : 0.0
        let sameDir: bool = (curV >= 0.0 && impulseDist >= 0.0) || (curV <= 0.0 && impulseDist <= 0.0)
        let v0: f32 = FloatMath.clamp((sameDir ? curV : 0.0) + impulseDist * 5.8, lower: -14_000.0, upper: 14_000.0)
        if self.config.targetBehavior != ScrollTargetBehavior.free {
            let snapped: f32 = ScrollMetrics.snapTarget(projected: self.position + impulseDist, config: self.config, maxScroll: hi, viewportExtent: viewportExtent)
            self.animateTo(target: snapped, maxScroll: hi)
            return
        }
        self.coastStartPos = FloatMath.clamp(self.position, lower: 0.0, upper: hi)
        self.coastV0 = v0
        self.coastElapsed = 0.0
        self.velocity = v0
        self.rawOverscroll = 0.0
        self.mode = 1
    }

    /// Feeds an AppKit `EventKind.scroll` event (trackpad OR discrete mouse wheel) into this scroll axis.
    pub mutating fun onScrollEvent(
        deltaY: f32, precise: bool, phase: u32, momentumPhase: u32,
        nowSeconds: f64, maxScroll: f32, viewportExtent: f32
    ) {
        if self.config.scrollDisabled {
            return
        }
        let hi: f32 = FloatMath.max(maxScroll, 0.0)
        let dtEv: f32 = self.lastEventTime > 0.0
        ? FloatMath.clamp((nowSeconds - self.lastEventTime) as f32, lower: 0.004, upper: 1.0)
        : 0.016
        self.lastEventTime = nowSeconds
        let step: f32 = 0.0 - FloatMath.sanitize(deltaY, fallback: 0.0)
        if !precise {
            self.applyDiscreteWheel(deltaLines: step, dtEv: dtEv, hi: hi, viewportExtent: viewportExtent)
            return
        }
        if momentumPhase != 0 {
            self.handleTrackpadMomentum(delta: step, mPhase: momentumPhase, hi: hi, dtEv: dtEv)
        } else {
            self.handleTrackpadTouch(delta: step, phase: phase, hi: hi, viewportExtent: viewportExtent, dtEv: dtEv)
        }
    }

    private mutating fun tickCatesCoast(safeDt: f32, hi: f32) {
        self.coastElapsed += safeDt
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

    private mutating fun tickSpring(safeDt: f32, hi: f32) {
        let tgt: f32 = FloatMath.clamp(self.targetPos, lower: 0.0, upper: hi)
        let params = SpringParameters.response(self.mode == 2 ? 0.34 : 0.30, dampingFraction: 1.0)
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
    pub mutating fun tick(dt: f32, maxScroll: f32, viewportExtent: f32) -> bool {
        if self.mode == 0 {
            return false
        }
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

/// Formally verified magnetic detent hysteresis, asymptotic rubber-band clamping, and velocity-projected detent selection.
pub struct DetentPhysics: Sendable {
    /// Smooth Apple `c = 0.55` asymptotic rubber-band clamping outside `[minVal, maxVal]` (identity inside `[minVal, maxVal]`).
    pub static fun rubberBandClamp(pos: f32, minVal: f32, maxVal: f32, dimension: f32) -> f32 spec { effects no_alloc, no_recursion } {
        let a: f32 = FloatMath.sanitize(minVal, fallback: 0.0)
        let b: f32 = FloatMath.sanitize(maxVal, fallback: a)
        let lo: f32 = a <= b ? a : b
        let hi: f32 = a <= b ? b : a
        let p: f32 = FloatMath.sanitize(pos, fallback: lo)
        if p < lo { return lo + ScrollMetrics.rubberBand(overscroll: p - lo, dimension: dimension) }
        p > hi ? (hi + ScrollMetrics.rubberBand(overscroll: p - hi, dimension: dimension)) : p
    }
    /// RUP-certified detent step (`startIdx + dir` clamped strictly to `[0, count - 1]`, or `-1` when `count == 0`).
    pub static fun stepDetentIndex(startIdx: i32, count: i32, dir: i32) -> i32
    spec {
        effects no_alloc, no_recursion
        requires count >= 0 && count <= 1024 && startIdx >= -1 && startIdx <= 1024 && dir >= -1 && dir <= 1
        ensures result >= -1 && result <= 1023 && (count == 0 ==> result == -1) && (count > 0 ==> (result >= 0 && result < count))
    } {
        if count == 0 { return -1 }
        let base: i32 = startIdx < 0 ? 0 : (startIdx >= count ? (count - 1) : startIdx)
        let next: i32 = base + dir
        next < 0 ? 0 : (next >= count ? (count - 1) : next)
    }
    /// Finds the index of the nearest detent in `detents[0..count)` (`-1` when `count == 0`, strictly `< count` otherwise).
    pub static fun nearestDetentIndex(target: f32, _ detents: Span<f32>, count: i32) -> i32
    spec {
        effects no_alloc, no_recursion
        requires count >= 0 && count <= 1024 && (count as usize) <= detents.count
        ensures result >= -1 && result <= 1023 && (count == 0 ==> result == -1) && (count > 0 ==> (result >= 0 && result < count))
    } {
        if count == 0 { return -1 }
        let t: f32 = FloatMath.sanitize(target, fallback: 0.0)
        var bestIdx: i32 = 0
        var bestDist: f32 = FloatMath.abs(t - FloatMath.sanitize(detents[0], fallback: 0.0))
        for i in 1..(count as usize) {
            let d: f32 = FloatMath.abs(t - FloatMath.sanitize(detents[i], fallback: 0.0))
            if d < bestDist {
                bestDist = d
                bestIdx = i as i32
            }
        }
        bestIdx < 0 ? 0 : (bestIdx >= count ? (count - 1) : bestIdx)
    }
    /// Hysteresis magnetic detent snap: stays locked while `|pos - detents[lockedIndex]| <= releaseRadius`,
    /// captures lock when `|pos - nearest| <= captureRadius` (`releaseRadius >= captureRadius`, zero boundary jitter).
    pub static fun magneticSnapHysteresis(
        pos: f32, _ detents: Span<f32>, count: i32, lockedIndex: i32, captureRadius: f32, releaseRadius: f32, outSnapped: inout Span<f32>
    ) -> i32
    spec {
        effects no_alloc, no_recursion
        requires count >= 0 && count <= 1024 && (count as usize) <= detents.count && outSnapped.count >= 1
        ensures result >= -1 && result <= 1023 && (count == 0 ==> result == -1) && (count > 0 ==> (result >= -1 && result < count))
    } {
        let p: f32 = FloatMath.sanitize(pos, fallback: 0.0)
        if count == 0 {
            outSnapped[0] = p
            return -1
        }
        let cap: f32 = FloatMath.max(FloatMath.sanitize(captureRadius, fallback: 0.0), 0.0)
        let rel: f32 = FloatMath.max(FloatMath.sanitize(releaseRadius, fallback: cap), cap)
        if lockedIndex >= 0 && lockedIndex < count {
            let safeLock: i32 = lockedIndex > 1023 ? 1023 : lockedIndex
            let lockVal: f32 = FloatMath.sanitize(detents[safeLock as usize], fallback: p)
            if FloatMath.abs(p - lockVal) <= rel {
                outSnapped[0] = lockVal
                return safeLock >= count ? -1 : safeLock
            }
        }
        let best: i32 = DetentPhysics.nearestDetentIndex(target: p, detents, count: count)
        if best >= 0 && best < count {
            let safeBest: i32 = best > 1023 ? 1023 : best
            let bestVal: f32 = FloatMath.sanitize(detents[safeBest as usize], fallback: p)
            if FloatMath.abs(p - bestVal) <= cap {
                outSnapped[0] = bestVal
                return safeBest >= count ? -1 : safeBest
            }
        }
        outSnapped[0] = p
        return -1
    }
    /// Projects resting position under constant deceleration `pos + (velocity * |velocity|) / (2 * decelRate)`.
    pub static fun projectRestPosition(pos: f32, velocity: f32, decelRate: f32) -> f32 spec { effects no_alloc, no_recursion } {
        let p: f32 = FloatMath.sanitize(pos, fallback: 0.0)
        let v: f32 = FloatMath.clamp(FloatMath.sanitize(velocity, fallback: 0.0), lower: -50_000.0, upper: 50_000.0)
        p + (v * FloatMath.abs(v)) / (2.0 * FloatMath.max(FloatMath.sanitize(decelRate, fallback: 2500.0), 1.0))
    }
    /// Selects target detent via velocity projection with directional single-step flick override when `|velocity| >= flickVelocityThreshold`.
    pub static fun projectedDetentIndex(
        pos: f32, velocity: f32, decelRate: f32, _ detents: Span<f32>, count: i32, startIdx: i32, flickVelocityThreshold: f32
    ) -> i32
    spec {
        effects no_alloc, no_recursion
        requires count >= 0 && count <= 1024 && (count as usize) <= detents.count && startIdx >= -1 && startIdx <= 1024
        ensures result >= -1 && result <= 1023 && (count == 0 ==> result == -1) && (count > 0 ==> (result >= 0 && result < count))
    } {
        if count == 0 { return -1 }
        let v: f32 = FloatMath.sanitize(velocity, fallback: 0.0)
        let thresh: f32 = FloatMath.max(FloatMath.sanitize(flickVelocityThreshold, fallback: 400.0), 1.0)
        let nearest: i32 = DetentPhysics.nearestDetentIndex(target: DetentPhysics.projectRestPosition(pos: pos, velocity: v, decelRate: decelRate), detents, count: count)
        if FloatMath.abs(v) >= thresh {
            let dir: i32 = v > 0.0 ? 1 : -1
            let stepIdx: i32 = DetentPhysics.stepDetentIndex(startIdx: startIdx, count: count, dir: dir)
            let chosen: i32 = dir > 0 ? (nearest > stepIdx ? nearest : stepIdx) : (nearest < stepIdx ? nearest : stepIdx)
            return chosen < 0 ? 0 : (chosen >= count ? (count - 1) : chosen)
        }
        nearest < 0 ? 0 : (nearest >= count ? (count - 1) : nearest)
    }
}

suite "Apple AppKit Scroll Physics & SwiftUI ScrollBehavior Options (RT-18 Hardened)" {
    test "matches Cates, Rubber-Band, huge-velocity cbrt, direct drag, and SwiftUI ScrollBounceBehavior/TargetBehavior" {
        let t2000: f32 = ScrollMetrics.catesDuration(velocity: 2000.0)
        let d2000: f32 = ScrollMetrics.catesDisplacement(velocity: 2000.0, elapsed: t2000)
        let tHuge: f32 = ScrollMetrics.catesDuration(velocity: 10_000_000.0)
        let cbrt2500: f32 = ScrollMetrics.cbrt(2500.0)
        var noOverflow = SmoothScrollAxis.initial(0.0, config: ScrollConfig.custom(bounce: ScrollBounceBehavior.basedOnSize))
        noOverflow.onScrollEvent(deltaY: 60.0, precise: true, phase: 4, momentumPhase: 0, nowSeconds: 1.0, maxScroll: 0.0, viewportExtent: 500.0)
        var alwaysBounce = SmoothScrollAxis.initial(0.0, config: ScrollConfig.custom(bounce: ScrollBounceBehavior.always))
        alwaysBounce.onScrollEvent(deltaY: 60.0, precise: true, phase: 4, momentumPhase: 0, nowSeconds: 1.0, maxScroll: 0.0, viewportExtent: 500.0)
        var drag = SmoothScrollAxis.initial(100.0)
        drag.dragBy(delta: 45.0, dt: 0.016, maxScroll: 800.0, viewportExtent: 500.0)
        let snapped: f32 = ScrollMetrics.snapTarget(projected: 150.0, config: ScrollConfig.custom(target: ScrollTargetBehavior.viewAligned, itemPitch: 72.0), maxScroll: 1000.0, viewportExtent: 500.0)
        expect(FloatMath.abs(t2000 - 0.7937) < 0.002)
        expect(FloatMath.abs(d2000 - 396.85) < 0.8)
        expect(tHuge > 2.2)
        expect(tHuge < 2.5)
        expect(FloatMath.abs(cbrt2500 - 13.572) < 0.01)
        expect(FloatMath.abs(noOverflow.position) < 0.01)
        expect(alwaysBounce.position < -25.0)
        expect(FloatMath.abs(drag.position - 145.0) < 0.01)
        expect(FloatMath.abs(snapped - 144.0) < 0.01)
    }
}
