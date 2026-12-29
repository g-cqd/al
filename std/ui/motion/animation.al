/// Analytical closed-form damped harmonic spring physics (zero CoreAnimation dependency).
///
/// Solves `mass * x'' + damping * x' + stiffness * (x - target) = 0` exactly in closed form across
/// under-, critically, and over-damped regimes with velocity-preserving `retarget` and NaN-safe stepping.
proven mod al.std.ui.motion.animation

use al.std.math.float_math
use al.std.math.geometry

/// Physical spring parameters with SwiftUI-compatible `response` / `dampingFraction` construction.
pub struct SpringParameters: Sendable {
    /// Attached body mass (`> 0`).
    pub let mass: f32
    /// Spring stiffness coefficient `k` (`> 0`).
    pub let stiffness: f32
    /// Viscous damping coefficient `c` (`>= 0`).
    pub let damping: f32

    /// Constructs clamped, NaN-safe physical spring parameters.
    pub init(mass: f32, stiffness: f32, damping: f32) {
        Self(
            mass: FloatMath.max(FloatMath.sanitize(mass, fallback: 1.0), 0.0001),
            stiffness: FloatMath.max(FloatMath.sanitize(stiffness, fallback: 100.0), 0.0001),
            damping: FloatMath.max(FloatMath.sanitize(damping, fallback: 15.0), 0.0)
        )
    }

    /// SwiftUI-compatible `response` (undamped period in seconds) and `dampingFraction` (`1.0` = critical).
    pub static fun response(_ response: f32, dampingFraction: f32) -> SpringParameters {
        let period: f32 = FloatMath.max(FloatMath.sanitize(response, fallback: 0.35), 0.01)
        let fraction: f32 = FloatMath.max(FloatMath.sanitize(dampingFraction, fallback: 1.0), 0.0)
        let omega: f32 = 2.0 * FloatMath.pi() / period
        SpringParameters(mass: 1.0, stiffness: omega * omega, damping: 2.0 * fraction * omega)
    }

    /// Returns the undamped angular natural frequency `sqrt(stiffness / mass)`.
    pub fun naturalFrequency() -> f32 { FloatMath.sqrt(self.stiffness / self.mass) }

    /// Returns the dimensionless damping ratio `c / (2 * sqrt(k * m))`.
    pub fun dampingRatio() -> f32 {
        self.damping / (2.0 * FloatMath.sqrt(self.stiffness * self.mass))
    }

    /// 0 = underdamped, 1 = critically damped (`|ratio - 1| < 1e-4`), 2 = overdamped.
    pub fun regime() -> u32 {
        let ratio: f32 = self.dampingRatio()
        if FloatMath.abs(ratio - 1.0) < 0.0001 {
            return 1
        }
        ratio < 1.0 ? 0 : 2
    }

    /// SwiftUI/Loom crisp UI control preset (`response = 0.25 s`, `dampingFraction = 0.85` — toggles, thumbs, sheets).
    pub static fun snappy() -> SpringParameters { SpringParameters.response(0.25, dampingFraction: 0.85) }

    /// SwiftUI/Loom critically damped calm transition (`response = 0.35 s`, `dampingFraction = 1.0` — zero overshoot).
    pub static fun smooth() -> SpringParameters { SpringParameters.response(0.35, dampingFraction: 1.0) }

    /// SwiftUI/Loom expressive playful spring (`response = 0.40 s`, `dampingFraction = 0.68` — tactile popovers).
    pub static fun bouncy() -> SpringParameters { SpringParameters.response(0.40, dampingFraction: 0.68) }

    /// Instant critically damped snap (`response = 0.01 s`, `dampingFraction = 1.0` — settles in one frame, zero bounce).
    pub static fun instant() -> SpringParameters { SpringParameters.response(0.01, dampingFraction: 1.0) }

    /// Honors macOS Reduce Motion: snaps to `SpringParameters.instant()` (critically damped, zero bounce) when `reduceMotion` is `true`.
    pub fun resolvedForAccessibility(reduceMotion: bool) -> SpringParameters {
        reduceMotion ? SpringParameters.instant() : self
    }
}

/// Exact analytical solutions returning `Point2D(x: displacement, y: velocity)`.
pub struct SpringSolver: Sendable {
    /// Evaluates `(displacement, velocity)` at `elapsed` seconds across all damping regimes.
    pub static fun evaluate(_ parameters: SpringParameters, displacement: f32, velocity: f32, elapsed: f32) -> Point2D {
        let safeTime: f32 = FloatMath.max(FloatMath.sanitize(elapsed, fallback: 0.0), 0.0)
        let omega: f32 = parameters.naturalFrequency()
        let ratio: f32 = parameters.dampingRatio()
        let mode: u32 = parameters.regime()
        if mode == 0 {
            return SpringSolver.underdamped(omega, ratio, displacement, velocity, safeTime)
        }
        if mode == 1 {
            return SpringSolver.criticallyDamped(omega, displacement, velocity, safeTime)
        }
        SpringSolver.overdamped(omega, ratio, displacement, velocity, safeTime)
    }

    /// Closed-form underdamped (`ratio < 1`) harmonic solution returning `(displacement, velocity)`.
    pub static fun underdamped(_ omega: f32, _ ratio: f32, _ x0: f32, _ v0: f32, _ elapsed: f32) -> Point2D {
        let dampedFreq: f32 = omega * FloatMath.sqrt(1.0 - ratio * ratio)
        let decay: f32 = ratio * omega
        let envelope: f32 = FloatMath.exp(0.0 - decay * elapsed)
        let cosine: f32 = FloatMath.cos(dampedFreq * elapsed)
        let sine: f32 = FloatMath.sin(dampedFreq * elapsed)
        let coeff: f32 = (v0 + decay * x0) / dampedFreq
        Point2D(
            x: envelope * (x0 * cosine + coeff * sine),
            y: envelope * ((coeff * dampedFreq - decay * x0) * cosine - (x0 * dampedFreq + decay * coeff) * sine)
        )
    }

    /// Closed-form critically damped (`ratio == 1`) solution returning `(displacement, velocity)`.
    pub static fun criticallyDamped(_ omega: f32, _ x0: f32, _ v0: f32, _ elapsed: f32) -> Point2D {
        let envelope: f32 = FloatMath.exp(0.0 - omega * elapsed)
        let coeff: f32 = v0 + omega * x0
        Point2D(x: (x0 + coeff * elapsed) * envelope, y: (v0 - omega * coeff * elapsed) * envelope)
    }

    /// Closed-form overdamped (`ratio > 1`) solution returning `(displacement, velocity)`.
    pub static fun overdamped(_ omega: f32, _ ratio: f32, _ x0: f32, _ v0: f32, _ elapsed: f32) -> Point2D {
        let spread: f32 = omega * FloatMath.sqrt(ratio * ratio - 1.0)
        let root1: f32 = 0.0 - ratio * omega + spread
        let root2: f32 = 0.0 - ratio * omega - spread
        let c1: f32 = (v0 - root2 * x0) / (root1 - root2)
        let c2: f32 = x0 - c1
        let e1: f32 = FloatMath.exp(root1 * elapsed)
        let e2: f32 = FloatMath.exp(root2 * elapsed)
        Point2D(x: c1 * e1 + c2 * e2, y: c1 * root1 * e1 + c2 * root2 * e2)
    }
}

/// Scalar spring animation with C1-continuous velocity-preserving retargeting.
pub struct Spring {
    /// Spring mass parameter (`> 0`).
    pub var mass: f32
    /// Spring stiffness parameter (`> 0`).
    pub var stiffness: f32
    /// Spring damping parameter (`>= 0`).
    pub var damping: f32
    /// Current target equilibrium value.
    pub var target: f32
    /// Initial displacement `start - target` at the last retarget point.
    pub var initialDisplacement: f32
    /// Initial velocity at the last retarget point.
    pub var initialVelocity: f32
    /// Elapsed simulation time in seconds since the last retarget.
    pub var elapsed: f32

    /// Initializes a spring animating from `start` toward `target` with optional initial `velocity`.
    pub init(_ parameters: SpringParameters, from start: f32, to target: f32, velocity: f32 = 0.0) {
        let safeStart: f32 = FloatMath.sanitize(start, fallback: 0.0)
        let safeTarget: f32 = FloatMath.sanitize(target, fallback: 0.0)
        let safeVelocity: f32 = FloatMath.sanitize(velocity, fallback: 0.0)
        Self(
            mass: parameters.mass,
            stiffness: parameters.stiffness,
            damping: parameters.damping,
            target: safeTarget,
            initialDisplacement: safeStart - safeTarget,
            initialVelocity: safeVelocity,
            elapsed: 0.0
        )
    }

    /// Convenience SwiftUI/Loom `Spring.snappy` constructor (`response = 0.25 s`, `damping = 0.85`).
    pub static fun snappy(from start: f32 = 0.0, to target: f32 = 1.0, reduceMotion: bool = false) -> Spring {
        Spring(SpringParameters.snappy().resolvedForAccessibility(reduceMotion: reduceMotion), from: start, to: target)
    }

    /// Convenience SwiftUI/Loom `Spring.smooth` constructor (`response = 0.35 s`, `damping = 1.0`, zero overshoot).
    pub static fun smooth(from start: f32 = 0.0, to target: f32 = 1.0, reduceMotion: bool = false) -> Spring {
        Spring(SpringParameters.smooth().resolvedForAccessibility(reduceMotion: reduceMotion), from: start, to: target)
    }

    /// Convenience SwiftUI/Loom `Spring.bouncy` constructor (`response = 0.40 s`, `damping = 0.68`).
    pub static fun bouncy(from start: f32 = 0.0, to target: f32 = 1.0, reduceMotion: bool = false) -> Spring {
        Spring(SpringParameters.bouncy().resolvedForAccessibility(reduceMotion: reduceMotion), from: start, to: target)
    }

    /// Convenience instant snap `Spring.instant` constructor (already settled at `target` with zero bounce).
    pub static fun instant(to target: f32 = 1.0) -> Spring {
        Spring(SpringParameters.instant(), from: target, to: target)
    }

    /// Returns an instant-settled copy at `self.target` when macOS Reduce Motion is enabled.
    pub fun resolvedForAccessibility(reduceMotion: bool) -> Spring {
        reduceMotion ? Spring.instant(to: self.target) : self
    }

    /// Reconstructs the `SpringParameters` bundle from this spring's physical constants.
    pub fun parameters() -> SpringParameters {
        SpringParameters(mass: self.mass, stiffness: self.stiffness, damping: self.damping)
    }

    /// Evaluates the spring's instantaneous position at `self.elapsed`.
    pub fun value() -> f32 {
        let state: Point2D = SpringSolver.evaluate(
            self.parameters(),
            displacement: self.initialDisplacement,
            velocity: self.initialVelocity,
            elapsed: self.elapsed
        )
        self.target + state.x
    }

    /// Evaluates the spring's instantaneous velocity at `self.elapsed`.
    pub fun velocity() -> f32 {
        SpringSolver.evaluate(
            self.parameters(),
            displacement: self.initialDisplacement,
            velocity: self.initialVelocity,
            elapsed: self.elapsed
        ).y
    }

    /// Advances elapsed time by `deltaTime` (clamped to `[0, 0.25]`) and returns the new position.
    pub mutating fun step(deltaTime: f32) -> f32 {
        let clampedDelta: f32 = FloatMath.clamp(deltaTime, lower: 0.0, upper: 0.25)
        self.elapsed += clampedDelta
        self.value()
    }

    /// Retargets mid-flight while preserving instantaneous `(value, velocity)`.
    ///
    /// ```al
    /// var spring: Spring = Spring(SpringParameters.response(0.3, dampingFraction: 0.85), from: 0.0, to: 100.0)
    /// let mid: f32 = spring.step(deltaTime: 0.1)
    /// spring.retarget(to: 20.0)
    /// let after: f32 = spring.step(deltaTime: 0.2)
    /// mid > 10.0 && after < mid
    /// ```
    pub mutating fun retarget(to newTarget: f32) {
        let current: Point2D = SpringSolver.evaluate(
            self.parameters(),
            displacement: self.initialDisplacement,
            velocity: self.initialVelocity,
            elapsed: self.elapsed
        )
        let currentPosition: f32 = self.target + current.x
        let safeTarget: f32 = FloatMath.sanitize(newTarget, fallback: currentPosition)
        self.target = safeTarget
        self.initialDisplacement = currentPosition - safeTarget
        self.initialVelocity = current.y
        self.elapsed = 0.0
    }

    /// Returns `true` when both displacement and velocity magnitude are within `tolerance`.
    pub fun isSettled(tolerance: f32 = 0.001) -> bool {
        let current: Point2D = SpringSolver.evaluate(
            self.parameters(),
            displacement: self.initialDisplacement,
            velocity: self.initialVelocity,
            elapsed: self.elapsed
        )
        FloatMath.abs(current.x) <= tolerance && FloatMath.abs(current.y) <= tolerance
    }
}

suite "al.std.ui.motion.animation analytical spring physics" {
    test "spring converges smoothly and preserves velocity across retarget" {
        let params = SpringParameters.response(0.3, dampingFraction: 0.85)
        var spring = Spring(params, from: 0.0, to: 100.0)
        let positionBefore: f32 = spring.step(deltaTime: 0.05)
        let velocityBefore: f32 = spring.velocity()
        spring.retarget(to: 200.0)
        let velocityAfter: f32 = spring.velocity()
        let positionAfter: f32 = spring.value()
        for _ in 0..80 {
            let _next: f32 = spring.step(deltaTime: 0.016)
        }
        expect(positionBefore > 10.0)
        expect(FloatMath.isApproximatelyEqual(velocityBefore, velocityAfter, tolerance: 0.01))
        expect(FloatMath.isApproximatelyEqual(positionBefore, positionAfter, tolerance: 0.01))
        expect(FloatMath.isApproximatelyEqual(spring.value(), 200.0, tolerance: 0.5))
    }
}
