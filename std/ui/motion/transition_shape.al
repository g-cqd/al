/// Overshoot-safe shape interpolation, analytic SDF parameter/field-blend morphing, and
/// smooth-minimum liquid merge/split (`al.std.ui.motion.transition_shape`) — primary type `ShapeMorph`.
mod al.std.ui.motion.transition_shape

use al.std.ui.motion.animation
use al.std.math.float_math
use al.std.math.geometry
use al.std.graphics.sdf.sdf

/// Protocol for types that can interpolate smoothly across arbitrary spring progress `t`
/// (including underdamped spring overshoot outside `[0.0, 1.0]`).
pub protocol Interpolatable {
    /// Returns the interpolated value between `self` (`t == 0`) and `target` (`t == 1`).
    fun interpolated(to target: Self, progress: f32) -> Self
}

/// Overshoot-safe interpolation helpers separating linear spatial bounce from positive-domain invariants.
pub struct MorphMath: Sendable {
    /// Linearly interpolates spatial values while preserving organic spring overshoot outside `[0, 1]`.
    pub static fun lerpUnclamped(_ from: f32, _ to: f32, _ t: f32) -> f32 {
        let a: f32 = FloatMath.sanitize(from, fallback: 0.0)
        let b: f32 = FloatMath.sanitize(to, fallback: a)
        let safeT: f32 = FloatMath.clamp(FloatMath.sanitize(t, fallback: 0.0), lower: -0.5, upper: 1.5)
        a + (b - a) * safeT
    }

    /// Interpolates non-negative geometric extents (width, height, radius), never going below `minValue`.
    pub static fun lerpPositive(_ from: f32, _ to: f32, _ t: f32, minValue: f32 = 0.0) -> f32 {
        let raw: f32 = MorphMath.lerpUnclamped(from, to, t)
        FloatMath.max(raw, FloatMath.max(FloatMath.sanitize(minValue, fallback: 0.0), 0.0))
    }

    /// Interpolates bounded unit-interval quantities (`opacity`, SDF blend weight) clamped to `[0.0, 1.0]`.
    pub static fun lerpUnit(_ from: f32, _ to: f32, _ t: f32) -> f32 {
        let w: f32 = FloatMath.clamp(FloatMath.sanitize(t, fallback: 0.0), lower: 0.0, upper: 1.0)
        let a: f32 = FloatMath.clamp(FloatMath.sanitize(from, fallback: 0.0), lower: 0.0, upper: 1.0)
        let b: f32 = FloatMath.clamp(FloatMath.sanitize(to, fallback: a), lower: 0.0, upper: 1.0)
        FloatMath.clamp(a + (b - a) * w, lower: 0.0, upper: 1.0)
    }

    /// Polynomial smooth-minimum (`smin`) for organic liquid shape merge & split (`k == 0` is exact `min`).
    pub static fun smoothMin(_ dA: f32, _ dB: f32, k: f32) -> f32 {
        let safeK: f32 = FloatMath.max(FloatMath.sanitize(k, fallback: 0.0), 0.0)
        if safeK <= 0.0001 { return FloatMath.min(dA, dB) }
        let h: f32 = FloatMath.max(safeK - FloatMath.abs(dA - dB), 0.0) / safeK
        FloatMath.min(dA, dB) - h * h * safeK * 0.25
    }

    /// Bell-shaped liquid bridge radius that vanishes cleanly at both `t <= 0` and `t >= 1`.
    pub static fun liquidBridgeRadius(progress: f32, maxRadius: f32) -> f32 {
        let w: f32 = FloatMath.clamp(FloatMath.sanitize(progress, fallback: 0.0), lower: 0.0, upper: 1.0)
        let safeMax: f32 = FloatMath.max(FloatMath.sanitize(maxRadius, fallback: 0.0), 0.0)
        4.0 * w * (1.0 - w) * safeMax
    }
}

/// Parametric SDF shape descriptor supporting rounded boxes, circles, capsules, superellipses, and diamonds.
pub struct ShapeDescriptor: Interpolatable, Sendable {
    /// `0` = roundedRect, `1` = circle, `2` = capsule, `3` = superellipse, `4` = diamond.
    pub let kind: u32
    /// Bounding rectangle in window points.
    pub let frame: Rect
    /// Requested corner radius in points.
    pub let cornerRadius: f32
    /// Corner curve family (`AppleContinuous`, `Circular`, `Superellipse`).
    pub let cornerCurve: CornerCurve

    /// Constructs a rounded-rectangle shape descriptor.
    pub static fun roundedRect(_ frame: Rect, radius: f32, curve: CornerCurve = CornerCurve.appleContinuous()) -> ShapeDescriptor {
        ShapeDescriptor(kind: 0, frame: frame, cornerRadius: FloatMath.max(radius, 0.0), cornerCurve: curve)
    }

    /// Constructs a circle shape descriptor inscribed in `frame` (normalized to its centered square bounds).
    pub static fun circle(_ frame: Rect) -> ShapeDescriptor {
        let d: f32 = FloatMath.min(frame.width, frame.height)
        let sq: Rect = Rect(
            x: frame.x + (frame.width - d) * 0.5,
            y: frame.y + (frame.height - d) * 0.5,
            width: d,
            height: d
        )
        ShapeDescriptor(kind: 1, frame: sq, cornerRadius: d * 0.5, cornerCurve: CornerCurve.circular())
    }

    /// Constructs a capsule (pill) shape descriptor.
    pub static fun capsule(_ frame: Rect) -> ShapeDescriptor {
        let r: f32 = FloatMath.min(frame.width, frame.height) * 0.5
        ShapeDescriptor(kind: 2, frame: frame, cornerRadius: r, cornerCurve: CornerCurve.circular())
    }

    /// Constructs a chamfered diamond / rhombus shape descriptor (`superellipse(1.0)`).
    pub static fun diamond(_ frame: Rect) -> ShapeDescriptor {
        let r: f32 = FloatMath.min(frame.width, frame.height) * 0.5
        ShapeDescriptor(kind: 4, frame: frame, cornerRadius: r, cornerCurve: CornerCurve.chamfer())
    }

    /// Evaluates the exact signed distance at window point `(px, py)` (negative inside, positive outside).
    pub fun signedDistance(px: f32, py: f32) -> f32 {
        let hw: f32 = FloatMath.max(self.frame.width * 0.5, 0.001)
        let hh: f32 = FloatMath.max(self.frame.height * 0.5, 0.001)
        let lx: f32 = px - (self.frame.x + hw)
        let ly: f32 = py - (self.frame.y + hh)
        if self.kind == 1 {
            let r: f32 = FloatMath.min(hw, hh)
            return FloatMath.sqrt(lx * lx + ly * ly) - r
        }
        if self.kind == 2 {
            let r: f32 = FloatMath.min(hw, hh)
            return CornerSDF.circular(lx, ly, hw, hh, r)
        }
        if self.kind == 4 {
            let ax: f32 = FloatMath.abs(lx) / hw
            let ay: f32 = FloatMath.abs(ly) / hh
            return (ax + ay - 1.0) * FloatMath.min(hw, hh) * 0.707_106_8
        }
        let effR: f32 = FloatMath.clamp(self.cornerRadius, lower: 0.0, upper: FloatMath.min(hw, hh))
        CornerSDF.evaluate(lx, ly, hw, hh, effR, mode: self.cornerCurve.mode, exponent: self.cornerCurve.exponent)
    }

    /// Overshoot-safe parameter interpolation for `Animatable` conformance.
    ///
    /// ```al
    /// let rA: Rect = Rect(x: 0.0, y: 0.0, width: 40.0, height: 40.0)
    /// let rB: Rect = Rect(x: 20.0, y: 0.0, width: 80.0, height: 40.0)
    /// let a: ShapeDescriptor = ShapeDescriptor.roundedRect(rA, radius: 8.0)
    /// let b: ShapeDescriptor = ShapeDescriptor.roundedRect(rB, radius: 20.0)
    /// let mid: ShapeDescriptor = a.interpolated(to: b, progress: 0.5)
    /// mid.frame.width == 60.0 && mid.cornerRadius == 14.0
    /// ```
    pub fun interpolated(to target: ShapeDescriptor, progress: f32) -> ShapeDescriptor {
        let x: f32 = MorphMath.lerpUnclamped(self.frame.x, target.frame.x, progress)
        let y: f32 = MorphMath.lerpUnclamped(self.frame.y, target.frame.y, progress)
        let w: f32 = MorphMath.lerpPositive(self.frame.width, target.frame.width, progress, minValue: 0.0)
        let h: f32 = MorphMath.lerpPositive(self.frame.height, target.frame.height, progress, minValue: 0.0)
        let maxR: f32 = FloatMath.min(w, h) * 0.5
        let r: f32 = FloatMath.clamp(
            MorphMath.lerpPositive(self.cornerRadius, target.cornerRadius, progress, minValue: 0.0),
            lower: 0.0,
            upper: maxR
        )
        let exp: f32 = FloatMath.clamp(
            MorphMath.lerpPositive(self.cornerCurve.exponent, target.cornerCurve.exponent, progress, minValue: 1.0),
            lower: 1.0,
            upper: 32.0
        )
        let unifiedKind: u32 = (self.kind <= 2 && target.kind <= 2) ? 0 : (progress < 0.5 ? self.kind : target.kind)
        let mode: u32 = self.cornerCurve.mode == target.cornerCurve.mode ? self.cornerCurve.mode : 2
        ShapeDescriptor(
            kind: unifiedKind,
            frame: Rect(x: x, y: y, width: w, height: h),
            cornerRadius: r,
            cornerCurve: CornerCurve(mode: mode, exponent: exp)
        )
    }
}

/// Liquid Glass container transition modes matching Apple `GlassEffectTransition` (macOS 26 / iOS 26).
pub struct GlassTransitionMode: Sendable {
    /// No geometry morph; immediate identity swap (`0`).
    pub static fun identity() -> u32 { 0 }
    /// Continuous SDF morph / liquid merge between matched shapes (`1`).
    pub static fun matchedGeometry() -> u32 { 1 }
    /// Materialize in place with soft scale + opacity settle (`2`).
    pub static fun materialize() -> u32 { 2 }
}

/// Shape-aware SDF transition evaluator supporting parameter morph, cross-family field blend,
/// and smooth-minimum liquid merge/split with spring interruption and `0%` CPU settle.
pub struct ShapeMorph {
    /// Source shape at `progress == 0`.
    pub let from: ShapeDescriptor
    /// Destination shape at `progress == 1`.
    pub let to: ShapeDescriptor
    /// `0` = auto (parameter morph if same family, else field blend), `1` = field blend, `2` = liquid merge/split.
    pub let mode: u32
    /// Maximum smooth-minimum merge radius in points (animates to `0` at rest).
    pub let liquidRadius: f32
    /// Reduced-motion accessibility toggle (collapses spatial bounce to clean crossfade/parameter blend).
    pub let reducedMotion: bool
    /// Analytical spring driving progress in `[0, 1]` with velocity-preserving retargeting.
    pub var spring: Spring
    /// `true` while animating; becomes `false` on settle so the host loop drops to `0%` CPU.
    pub var active: bool

    /// Creates a shape-aware transition from `from` to `to`.
    pub init(
        from: ShapeDescriptor,
        to: ShapeDescriptor,
        mode: u32 = 0,
        liquidRadius: f32 = 16.0,
        reducedMotion: bool = false,
        response: f32 = 0.32,
        dampingFraction: f32 = 0.82
    ) {
        let damp: f32 = reducedMotion ? (1.0 as f32) : dampingFraction
        let params: SpringParameters = SpringParameters.response(response, dampingFraction: damp)
        Self(
            from: from,
            to: to,
            mode: mode,
            liquidRadius: FloatMath.max(FloatMath.sanitize(liquidRadius, fallback: 0.0), 0.0),
            reducedMotion: reducedMotion,
            spring: Spring(params, from: 0.0, to: 1.0),
            active: true
        )
    }

    /// Advances the spring by `deltaTime` seconds and returns `true` while still animating (`false` => `0%` CPU).
    pub mutating fun step(deltaTime: f32) -> bool {
        if !self.active { return false }
        let _v: f32 = self.spring.step(deltaTime: deltaTime)
        if self.spring.isSettled(tolerance: 0.001) {
            self.active = false
        }
        self.active
    }

    /// Interrupts mid-flight toward `targetProgress` (`0.0` reverses, `1.0` completes) while preserving velocity.
    pub mutating fun interrupt(to targetProgress: f32) {
        self.spring.retarget(to: FloatMath.clamp(targetProgress, lower: 0.0, upper: 1.0))
        self.active = true
    }

    /// Returns current spring progress (`[0, 1]` when settled or reduced-motion; allows overshoot otherwise).
    pub fun progress() -> f32 {
        let raw: f32 = self.active ? self.spring.value() : self.spring.target
        self.reducedMotion ? FloatMath.clamp(raw, lower: 0.0, upper: 1.0) : raw
    }

    private static fun isSquare(_ frame: Rect) -> bool {
        FloatMath.isApproximatelyEqual(frame.width, frame.height, tolerance: 0.5)
    }

    /// Returns `true` when `from` and `to` share an exact parametric SDF family & corner curve (no pop).
    pub fun isSameFamily() -> bool {
        if self.from.cornerCurve.mode != self.to.cornerCurve.mode { return false }
        if self.from.kind == 1 && !ShapeMorph.isSquare(self.from.frame) { return false }
        if self.to.kind == 1 && !ShapeMorph.isSquare(self.to.frame) { return false }
        (self.from.kind == self.to.kind && self.from.kind != 4)
            || (self.from.kind <= 2 && self.to.kind <= 2)
    }

    /// Evaluates the morphed signed distance at window point `(px, py)` for the current spring state.
    pub fun signedDistance(px: f32, py: f32) -> f32 {
        let t: f32 = self.progress()
        if self.mode == 2 {
            let dA: f32 = self.from.signedDistance(px: px, py: py)
            let dB: f32 = self.to.signedDistance(px: px, py: py)
            let k: f32 = MorphMath.liquidBridgeRadius(progress: t, maxRadius: self.liquidRadius)
            return MorphMath.smoothMin(dA, dB, k: k)
        }
        if self.mode == 0 && self.isSameFamily() {
            return self.from.interpolated(to: self.to, progress: t).signedDistance(px: px, py: py)
        }
        let dA: f32 = self.from.signedDistance(px: px, py: py)
        let dB: f32 = self.to.signedDistance(px: px, py: py)
        let w: f32 = FloatMath.clamp(t, lower: 0.0, upper: 1.0)
        dA + (dB - dA) * w
    }
}

suite "al.std.ui.motion.transition_shape SDF morphs, overshoot safety & settle" {
    test "same-family parameter morph, cross-family field blend, liquid smin & overshoot safety" {
        let boxA: ShapeDescriptor = ShapeDescriptor.roundedRect(
            Rect(x: 0.0, y: 0.0, width: 80.0, height: 40.0),
            radius: 8.0
        )
        let boxB: ShapeDescriptor = ShapeDescriptor.roundedRect(
            Rect(x: 20.0, y: 0.0, width: 120.0, height: 60.0),
            radius: 20.0
        )
        let over: ShapeDescriptor = boxA.interpolated(to: boxB, progress: 1.25)
        let under: ShapeDescriptor = boxA.interpolated(to: boxB, progress: -0.35)

        let diamond: ShapeDescriptor = ShapeDescriptor.diamond(
            Rect(x: 0.0, y: 0.0, width: 80.0, height: 80.0)
        )
        var crossMorph: ShapeMorph = ShapeMorph(from: boxA, to: diamond, mode: 0, response: 0.2, dampingFraction: 0.85)
        let _active1: bool = crossMorph.step(deltaTime: 0.08)
        let velBefore: f32 = crossMorph.spring.velocity()
        crossMorph.interrupt(to: 0.0)
        let velAfter: f32 = crossMorph.spring.velocity()
        for _ in 0..120 { let _keep: bool = crossMorph.step(deltaTime: 0.016) }

        let dMid: f32 = MorphMath.smoothMin(4.0, 4.0, k: 16.0)
        let kEnd: f32 = MorphMath.liquidBridgeRadius(progress: 1.0, maxRadius: 20.0)

        // Verify C0 continuity across t=0.5 for circular roundedRect -> circle (no pop).
        let circRect: ShapeDescriptor = ShapeDescriptor.roundedRect(
            Rect(x: 0.0, y: 0.0, width: 80.0, height: 80.0),
            radius: 10.0,
            curve: CornerCurve.circular()
        )
        let circTarget: ShapeDescriptor = ShapeDescriptor.circle(
            Rect(x: 0.0, y: 0.0, width: 80.0, height: 80.0)
        )
        let d49: f32 = circRect.interpolated(to: circTarget, progress: 0.49).signedDistance(px: 72.0, py: 72.0)
        let d51: f32 = circRect.interpolated(to: circTarget, progress: 0.51).signedDistance(px: 72.0, py: 72.0)
        let appleToCirc: ShapeMorph = ShapeMorph(from: boxA, to: circTarget, mode: 0)

        // RT-22 HIGH-2 regression: non-square circle -> capsule must have zero pop at t == 0.
        let circNonSq: ShapeDescriptor = ShapeDescriptor.circle(
            Rect(x: 0.0, y: 0.0, width: 100.0, height: 40.0)
        )
        let capTarget: ShapeDescriptor = ShapeDescriptor.capsule(
            Rect(x: 0.0, y: 0.0, width: 100.0, height: 40.0)
        )
        let morphNonSq: ShapeMorph = ShapeMorph(from: circNonSq, to: capTarget, mode: 0)
        let exactD0: f32 = circNonSq.signedDistance(px: 80.0, py: 20.0)
        let morphD0: f32 = morphNonSq.signedDistance(px: 80.0, py: 20.0)

        over.frame.width > 120.0
            && under.frame.width >= 0.0
            && under.cornerRadius >= 0.0
            && over.cornerRadius <= FloatMath.min(over.frame.width, over.frame.height) * 0.5
            && FloatMath.isApproximatelyEqual(velBefore, velAfter, tolerance: 0.01)
            && !crossMorph.active
            && dMid < 4.0
            && FloatMath.isApproximatelyEqual(kEnd, 0.0, tolerance: 0.0001)
            && FloatMath.abs(d49 - d51) < 1.0
            && !appleToCirc.isSameFamily()
            && FloatMath.abs(exactD0 - morphD0) < 0.001
    }
}
