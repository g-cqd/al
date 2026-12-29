/// Symbol-aware layered animation transitions (`Replace`, `MagicReplace`, `DrawOn`, `DrawOff`),
/// reduced-motion collapse, velocity-preserving interruption, and automatic `0%` CPU settle
/// (`al.std.ui.motion.symbol_transition`) — primary type `SymbolTransition`.
proven mod al.std.ui.motion.symbol_transition

use al.std.math.float_math
use al.std.math.geometry
use al.std.ui.motion.animation
use al.std.ui.motion.transition_shape

/// Symbol transition effect kinds matching Apple SF Symbols 5/6/7 semantics.
pub struct SymbolEffectKind: Sendable {
    /// Standard symbol replacement (`downUp`, `upUp`, or `offUp`).
    pub static let replace: u32 = 0
    /// Layer-matched morph (`MagicReplace`) keeping shared layers and animating diffs with fallback.
    pub static let magicReplace: u32 = 1
    /// Progressive stroke centreline reveal (`DrawOn`, whole symbol or staggered by motion group).
    pub static let drawOn: u32 = 2
    /// Progressive stroke centreline erase (`DrawOff`, whole symbol or staggered by motion group).
    pub static let drawOff: u32 = 3
}

/// Direction presets for `Replace` and `MagicReplace` fallback (`ReplaceSymbolEffect`).
pub struct SymbolReplaceStyle: Sendable {
    /// Outgoing layer scales down, incoming layer scales up (`0`).
    pub static fun downUp() -> u32 { 0 }
    /// Outgoing layer scales up and fades out, incoming layer scales up from below (`1`).
    pub static fun upUp() -> u32 { 1 }
    /// Outgoing layer disappears quickly before incoming layer scales up (`2`).
    pub static fun offUp() -> u32 { 2 }
}

/// Scope controlling whether layers animate individually or as a single rigid symbol.
pub struct SymbolTransitionScope: Sendable {
    /// Animate each semantic layer / motion group with stagger (`0`).
    pub static fun byLayer() -> u32 { 0 }
    /// Animate the entire symbol uniformly (`1`).
    pub static fun wholeSymbol() -> u32 { 1 }
}

/// Lightweight per-layer descriptor fed by SF Symbols, SVG, or Variable Font layered outlines.
pub struct SymbolLayerRef: Sendable {
    /// Stable semantic layer identity hash (`0` if anonymous).
    pub let layerId: u64
    /// Motion group index for staggered `DrawOn`/`DrawOff` or `byLayer` choreography.
    pub let motionGroup: u32
    /// Layer bounding box in symbol points.
    pub let bounds: Rect
    /// Scale/morph anchor X coordinate (typically layer centroid).
    pub let centroidX: f32
    /// Scale/morph anchor Y coordinate (typically layer centroid).
    pub let centroidY: f32
    /// Total authored centreline stroke length (`0.0` if filled silhouette only).
    pub let strokeLength: f32
}

/// Evaluated per-layer animated pose for one frame (overshoot-safe and ready for CPU/Metal draw).
pub struct LayerTransitionPose: Sendable {
    /// Horizontal translation offset in points.
    pub let offsetX: f32
    /// Vertical translation offset in points.
    pub let offsetY: f32
    /// Uniform layer scale around `(centroidX, centroidY)` (always `>= 0.0`).
    pub let scale: f32
    /// Effective layer opacity clamped to `[0.0, 1.0]`.
    pub let opacity: f32
    /// Stroke trim start fraction in `[0.0, 1.0]` (`DrawOn`/`DrawOff`).
    pub let drawStart: f32
    /// Stroke trim end fraction in `[0.0, 1.0]` (`DrawOn`/`DrawOff`).
    pub let drawEnd: f32
    /// Geometry/SDF morph blend weight in `[0.0, 1.0]` for `MagicReplace` matched layers.
    pub let morphWeight: f32
    /// `true` when this layer is transitioning as an exiting outgoing layer.
    pub let isExiting: bool
}

/// Stateful symbol-aware transition driver supporting `Replace`, `MagicReplace`, `DrawOn`, `DrawOff`,
/// reduced motion, velocity-preserving interruption, glyph-SDF transition gating, and `0%` CPU settle.
pub struct SymbolTransition {
    /// Effect discriminator (`SymbolEffectKind`).
    pub let effect: u32
    /// Replace fallback direction (`SymbolReplaceStyle`: `downUp`, `upUp`, `offUp`).
    pub let replaceStyle: u32
    /// Animation scope (`SymbolTransitionScope`: `byLayer` or `wholeSymbol`).
    pub let scope: u32
    /// Accessibility Reduce Motion toggle (collapses spatial motion into crossfade).
    pub let reducedMotion: bool
    /// Per-layer / per-motion-group stagger delay as fraction of `[0.0, 0.5]`.
    pub let staggerFraction: f32
    /// Analytical spring driving overall transition progress `[0.0 -> 1.0]`.
    pub var spring: Spring
    /// `true` while animating; becomes `false` automatically when settled (`0%` idle CPU).
    pub var active: bool

    /// Constructs a symbol transition driver starting in flight (`0.0 -> 1.0`).
    pub init(
        effect: u32 = SymbolEffectKind.magicReplace,
        replaceStyle: u32 = SymbolReplaceStyle.downUp(),
        scope: u32 = SymbolTransitionScope.byLayer(),
        reducedMotion: bool = false,
        staggerFraction: f32 = 0.12,
        response: f32 = 0.30,
        dampingFraction: f32 = 0.84
    ) {
        let damp: f32 = reducedMotion ? (1.0 as f32) : dampingFraction
        let params = SpringParameters.response(response, dampingFraction: damp)
        let safeStagger: f32 = FloatMath.clamp(FloatMath.sanitize(staggerFraction, fallback: 0.12), lower: 0.0, upper: 0.4)
        Self(
            effect: effect,
            replaceStyle: replaceStyle,
            scope: scope,
            reducedMotion: reducedMotion,
            staggerFraction: safeStagger,
            spring: Spring(params, from: 0.0, to: 1.0),
            active: true
        )
    }

    /// Resolves this transition for macOS Accessibility Reduce Motion: downgrades spatial bounce/scale/stagger
    /// effects (`MagicReplace`/`DrawOn`/`DrawOff`) to a crisp critically-damped whole-symbol cross-dissolve.
    pub fun resolvedForAccessibility(reduceMotion: bool) -> SymbolTransition {
        if !reduceMotion { return self }
        SymbolTransition(
            effect: SymbolEffectKind.replace,
            replaceStyle: SymbolReplaceStyle.downUp(),
            scope: SymbolTransitionScope.wholeSymbol(),
            reducedMotion: true,
            staggerFraction: 0.0,
            response: 0.12,
            dampingFraction: 1.0
        )
    }

    /// Advances the transition spring by `deltaTime` seconds; returns `false` once settled (`0%` CPU).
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

    /// Retargets mid-flight (`0.0` reverses, `1.0` completes) while preserving instantaneous velocity.
    pub mutating fun interrupt(to targetProgress: f32) {
        self.spring.retarget(to: FloatMath.clamp(targetProgress, lower: 0.0, upper: 1.0))
        self.active = true
    }

    /// Returns `true` only while actively transitioning so text/symbols at rest keep the 1:1 coverage atlas.
    pub fun shouldUseGlyphSDF() -> bool { self.active }

    /// Computes local progress for `groupIndex` out of `groupCount`, honoring `scope` and stagger.
    pub fun localProgress(groupIndex: u32, groupCount: u32) -> f32 {
        let raw: f32 = self.active ? self.spring.value() : self.spring.target
        let base: f32 = self.reducedMotion ? FloatMath.clamp(raw, lower: 0.0, upper: 1.0) : raw
        if self.scope == SymbolTransitionScope.wholeSymbol() || groupCount <= 1 || self.staggerFraction <= 0.0001 {
            return base
        }
        let maxIndex: u32 = groupCount - 1
        let clampedIdx: u32 = groupIndex > maxIndex ? maxIndex : groupIndex
        let totalStagger: f32 = FloatMath.min((maxIndex as f32) * self.staggerFraction, 0.55)
        let delay: f32 = ((clampedIdx as f32) / (maxIndex as f32)) * totalStagger
        let span: f32 = FloatMath.max(1.0 - totalStagger, 0.2)
        (base - delay) / span
    }

    /// Evaluates one outgoing or incoming layer pose under `Replace` (`downUp`, `upUp`, `offUp`).
    pub fun evaluateReplaceLayer(
        groupIndex: u32,
        groupCount: u32,
        isExiting: bool
    ) -> LayerTransitionPose {
        let t: f32 = self.localProgress(groupIndex: groupIndex, groupCount: groupCount)
        let u: f32 = FloatMath.clamp(t, lower: 0.0, upper: 1.0)
        if self.reducedMotion {
            let op: f32 = isExiting ? (1.0 - u) : u
            return LayerTransitionPose(
                offsetX: 0.0, offsetY: 0.0, scale: 1.0, opacity: op,
                drawStart: 0.0, drawEnd: 1.0, morphWeight: u, isExiting: isExiting
            )
        }
        if isExiting {
            let exitOp: f32 = self.replaceStyle == SymbolReplaceStyle.offUp()
            ? FloatMath.clamp(1.0 - u * 2.2, lower: 0.0, upper: 1.0)
            : (1.0 - u)
            let exitTargetScale: f32 = self.replaceStyle == SymbolReplaceStyle.upUp() ? 1.25 : 0.72
            let scale: f32 = MorphMath.lerpPositive(1.0, exitTargetScale, t, minValue: 0.0)
            let dy: f32 = self.replaceStyle == SymbolReplaceStyle.upUp() ? (-4.0 * u) : (3.0 * u)
            return LayerTransitionPose(
                offsetX: 0.0, offsetY: dy, scale: scale, opacity: exitOp,
                drawStart: 0.0, drawEnd: 1.0, morphWeight: 1.0 - u, isExiting: true
            )
        }
        let enterStartScale: f32 = 0.72
        let delayedT: f32 = self.replaceStyle == SymbolReplaceStyle.offUp() ? ((t - 0.35) / 0.65) : t
        let enterOp: f32 = FloatMath.clamp(delayedT, lower: 0.0, upper: 1.0)
        let scale: f32 = MorphMath.lerpPositive(enterStartScale, 1.0, delayedT, minValue: 0.0)
        let dy: f32 = MorphMath.lerpUnclamped(3.5, 0.0, delayedT)
        LayerTransitionPose(
            offsetX: 0.0, offsetY: dy, scale: scale, opacity: enterOp,
            drawStart: 0.0, drawEnd: 1.0, morphWeight: enterOp, isExiting: false
        )
    }

    /// Evaluates a matched layer shared by both symbols under `MagicReplace` (interpolating centroids & scale).
    pub fun evaluateMagicMatchedLayer(
        from: SymbolLayerRef,
        to: SymbolLayerRef,
        groupIndex: u32,
        groupCount: u32
    ) -> LayerTransitionPose {
        let t: f32 = self.localProgress(groupIndex: groupIndex, groupCount: groupCount)
        let u: f32 = FloatMath.clamp(t, lower: 0.0, upper: 1.0)
        if self.reducedMotion {
            return LayerTransitionPose(
                offsetX: 0.0, offsetY: 0.0, scale: 1.0, opacity: 1.0,
                drawStart: 0.0, drawEnd: 1.0, morphWeight: u, isExiting: false
            )
        }
        let ox: f32 = MorphMath.lerpUnclamped(from.centroidX - to.centroidX, 0.0, t)
        let oy: f32 = MorphMath.lerpUnclamped(from.centroidY - to.centroidY, 0.0, t)
        let fromSpan: f32 = FloatMath.max(FloatMath.max(from.bounds.width, from.bounds.height), 0.001)
        let toSpan: f32 = FloatMath.max(FloatMath.max(to.bounds.width, to.bounds.height), 0.001)
        let startScale: f32 = FloatMath.clamp(fromSpan / toSpan, lower: 0.25, upper: 4.0)
        let scale: f32 = MorphMath.lerpPositive(startScale, 1.0, t, minValue: 0.01)
        LayerTransitionPose(
            offsetX: ox, offsetY: oy, scale: scale, opacity: 1.0,
            drawStart: 0.0, drawEnd: 1.0, morphWeight: u, isExiting: false
        )
    }

    /// Evaluates stroke trim ranges `[drawStart, drawEnd]` for `DrawOn` or `DrawOff` (whole or by motion group).
    ///
    /// ```al
    /// var tr: SymbolTransition = SymbolTransition(
    ///     effect: SymbolEffectKind.drawOn,
    ///     scope: SymbolTransitionScope.wholeSymbol()
    /// )
    /// let _running: bool = tr.step(deltaTime: 0.12)
    /// let layer: SymbolLayerRef = SymbolLayerRef(
    ///     layerId: 1, motionGroup: 0, bounds: Rect(x: 0.0, y: 0.0, width: 24.0, height: 24.0),
    ///     centroidX: 12.0, centroidY: 12.0, strokeLength: 40.0
    /// )
    /// let pose: LayerTransitionPose = tr.evaluateDrawLayer(layer: layer, groupCount: 1)
    /// expect(pose.drawStart == 0.0 && pose.drawEnd > 0.0)
    /// ```
    pub fun evaluateDrawLayer(layer: SymbolLayerRef, groupCount: u32) -> LayerTransitionPose {
        let t: f32 = self.localProgress(groupIndex: layer.motionGroup, groupCount: groupCount)
        let u: f32 = FloatMath.clamp(t, lower: 0.0, upper: 1.0)
        let isOff: bool = self.effect == SymbolEffectKind.drawOff
        if self.reducedMotion || layer.strokeLength <= 0.0001 {
            let op: f32 = isOff ? (1.0 - u) : u
            return LayerTransitionPose(
                offsetX: 0.0, offsetY: 0.0, scale: 1.0, opacity: op,
                drawStart: 0.0, drawEnd: 1.0, morphWeight: u, isExiting: isOff
            )
        }
        let start: f32 = isOff ? u : (0.0 as f32)
        let end: f32 = isOff ? (1.0 as f32) : u
        let op: f32 = isOff ? FloatMath.clamp((1.0 - u) * 4.0, lower: 0.0, upper: 1.0)
        : FloatMath.clamp(u * 4.0, lower: 0.0, upper: 1.0)
        LayerTransitionPose(
            offsetX: 0.0, offsetY: 0.0, scale: 1.0, opacity: op,
            drawStart: start, drawEnd: end, morphWeight: u, isExiting: isOff
        )
    }

    /// Returns `true` when two layers share a non-zero semantic identity eligible for `MagicReplace`.
    pub static fun canMagicMatch(_ from: SymbolLayerRef, _ to: SymbolLayerRef) -> bool
    spec {
        effects no_alloc, no_recursion
        ensures result == (from.layerId != 0 && from.layerId == to.layerId)
    } {
        from.layerId != 0 && from.layerId == to.layerId
    }
}

suite "al.std.ui.motion.symbol_transition Replace, MagicReplace, DrawOn/Off & reduced motion" {
    test "MagicReplace layer match, DrawOn motion-group stagger, interruption & 0% CPU settle" {
        let layerA = SymbolLayerRef(
            layerId: 0x5011, motionGroup: 0,
            bounds: Rect(x: 0.0, y: 0.0, width: 24.0, height: 24.0),
            centroidX: 12.0, centroidY: 12.0, strokeLength: 64.0
        )
        let layerB = SymbolLayerRef(
            layerId: 0x5011, motionGroup: 1,
            bounds: Rect(x: 4.0, y: 4.0, width: 24.0, height: 24.0),
            centroidX: 16.0, centroidY: 16.0, strokeLength: 64.0
        )

        var tr = SymbolTransition(
            effect: SymbolEffectKind.magicReplace,
            replaceStyle: SymbolReplaceStyle.downUp(),
            scope: SymbolTransitionScope.byLayer(),
            reducedMotion: false
        )
        let sdfDuring: bool = tr.shouldUseGlyphSDF()
        let _active: bool = tr.step(deltaTime: 0.08)
        let midPose: LayerTransitionPose = tr.evaluateMagicMatchedLayer(from: layerA, to: layerB, groupIndex: 0, groupCount: 2)
        let vBefore: f32 = tr.spring.velocity()
        tr.interrupt(to: 0.0)
        let vAfter: f32 = tr.spring.velocity()
        for _ in 0..150 {
            let _keep: bool = tr.step(deltaTime: 0.016)
        }
        let sdfAtRest: bool = tr.shouldUseGlyphSDF()

        var drawTr = SymbolTransition(
            effect: SymbolEffectKind.drawOn,
            scope: SymbolTransitionScope.byLayer(),
            reducedMotion: false,
            staggerFraction: 0.2
        )
        let _dAct: bool = drawTr.step(deltaTime: 0.07)
        let draw0: LayerTransitionPose = drawTr.evaluateDrawLayer(layer: layerA, groupCount: 2)
        let draw1: LayerTransitionPose = drawTr.evaluateDrawLayer(layer: layerB, groupCount: 2)

        var reduced = SymbolTransition(
            effect: SymbolEffectKind.replace,
            reducedMotion: true
        )
        let _rAct: bool = reduced.step(deltaTime: 0.08)
        let redPose: LayerTransitionPose = reduced.evaluateReplaceLayer(groupIndex: 0, groupCount: 2, isExiting: false)

        expect(SymbolTransition.canMagicMatch(layerA, layerB))
        expect(sdfDuring)
        expect(!sdfAtRest)
        expect(!tr.active)
        expect(FloatMath.isApproximatelyEqual(vBefore, vAfter, tolerance: 0.01))
        expect(midPose.opacity == 1.0)
        expect(midPose.scale > 0.0)
        expect(draw0.drawEnd > draw1.drawEnd)
        expect(FloatMath.isApproximatelyEqual(redPose.scale, 1.0, tolerance: 0.0001))
        expect(FloatMath.isApproximatelyEqual(redPose.offsetY, 0.0, tolerance: 0.0001))
    }
}
