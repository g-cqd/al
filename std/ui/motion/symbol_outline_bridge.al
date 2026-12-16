/// Bridge connecting layered `VectorOutline` sources (OpenType variable fonts, SVG 1.1, and
/// SF Symbols templates) directly into `SymbolTransition` (`Replace`, `MagicReplace`, `DrawOn`/`DrawOff`)
/// and zero-alloc `VectorMorph` (`al.std.ui.motion.symbol_outline_bridge`).
mod al.std.ui.motion.symbol_outline_bridge

use al.std.graphics.vector.svg
use al.std.graphics.vector.vector_morph
use al.std.graphics.vector.vector_outline
use al.std.graphics.vector.vector_types
use al.std.math.float_math
use al.std.math.geometry
use al.std.ui.motion.symbol_transition

/// Evaluates `SymbolTransition` poses and zero-alloc `VectorMorph` blends directly over `VectorOutline`.
pub struct SymbolOutlineBridge {
    /// Computes total authored centerline stroke length for `layerIdx` in `outline` (`0.0` if fill-only).
    pub fun layerStrokeLength(_ outline: VectorOutline, layerIdx: u32) -> f32 {
        if layerIdx >= outline.layerCount() { return 0.0 }
        let layer: VectorLayer = outline.layer(layerIdx)
        let first: u32 = layer.centerlineCount > 0 ? layer.centerlineFirst : layer.firstContour
        let count: u32 = layer.centerlineCount > 0 ? layer.centerlineCount : layer.contourCount
        if layer.renderRole == VectorRenderRole.fill && layer.centerlineCount == 0 { return 0.0 }
        var total: f32 = 0.0
        for i in 0..(count as usize) {
            let c: VectorContour = outline.contour(first +% (i as u32))
            total = total + FloatMath.max(FloatMath.sanitize(c.arcLength, fallback: 0.0), 0.0)
        }
        total
    }

    /// Extracts a `SymbolLayerRef` descriptor for `layerIdx` in `outline` (bounds, centroid, `idHash`,
    /// `motionGroup`, and stroke arc length).
    pub fun layerRef(_ outline: VectorOutline, layerIdx: u32) -> SymbolLayerRef {
        if layerIdx >= outline.layerCount() {
            return SymbolLayerRef(
                layerId: 0, motionGroup: 0, bounds: Rect(x: 0.0, y: 0.0, width: 0.0, height: 0.0),
                centroidX: 0.0, centroidY: 0.0, strokeLength: 0.0
            )
        }
        let layer: VectorLayer = outline.layer(layerIdx)
        let b: Rect = VectorMorph.layerBounds(outline, layerIdx)
        let c: Point2D = VectorMorph.layerCentroid(outline, layerIdx)
        SymbolLayerRef(
            layerId: layer.idHash,
            motionGroup: layer.motionGroup as u32,
            bounds: b,
            centroidX: c.x,
            centroidY: c.y,
            strokeLength: SymbolOutlineBridge.layerStrokeLength(outline, layerIdx: layerIdx)
        )
    }

    /// Returns the number of distinct motion groups (`>= 1`) referenced across all layers of `outline`.
    pub fun motionGroupCount(_ outline: VectorOutline) -> u32 {
        let lc: usize = outline.layerCount() as usize
        var maxGrp: u32 = 0
        for i in 0..lc {
            let grp: u32 = outline.layer(i as u32).motionGroup as u32
            if grp > maxGrp { maxGrp = grp }
        }
        maxGrp +% 1
    }

    /// Evaluates the animated `LayerTransitionPose` for target layer `toLayerIdx` in `toOutline`
    /// transitioning from `fromOutline`:
    /// - `DrawOn` / `DrawOff`: computes staggered stroke trim `[drawStart, drawEnd]` by `motionGroup`.
    /// - `MagicReplace`: pairs shared layers via `fromOutline.findLayerByHash(toLayer.idHash)` and
    ///   interpolates centroids/scale smoothly; falls back to `Replace` for newly appearing layers.
    /// - `Replace`: evaluates incoming layer spring pose with `motionGroup` stagger.
    ///
    /// ```al
    /// let fromO: VectorOutline = VectorOutline(maxPoints: 64, maxContours: 8, maxLayers: 4)
    /// let toO: VectorOutline = VectorOutline(maxPoints: 64, maxContours: 8, maxLayers: 4)
    /// defer {
    ///     toO.release()
    ///     fromO.release()
    /// }
    /// let ok1: bool = SVGImporter.parseString(
    ///     "<svg viewBox=\"0 0 24 24\"><circle id=\"dot\" cx=\"6\" cy=\"12\" r=\"4\"/></svg>",
    ///     into: fromO
    /// )
    /// let ok2: bool = SVGImporter.parseString(
    ///     "<svg viewBox=\"0 0 24 24\"><circle id=\"dot\" cx=\"18\" cy=\"12\" r=\"4\"/></svg>",
    ///     into: toO
    /// )
    /// var tr: SymbolTransition = SymbolTransition(effect: SymbolEffectKind.magicReplace)
    /// let _stepped: bool = tr.step(deltaTime: 0.1)
    /// let pose: LayerTransitionPose = SymbolOutlineBridge.evaluateIncomingLayer(
    ///     transition: tr, from: fromO, to: toO, toLayerIdx: 0
    /// )
    /// ok1 && ok2 && pose.opacity == 1.0 && !pose.isExiting
    /// ```
    pub fun evaluateIncomingLayer(
        transition: SymbolTransition, from fromOutline: VectorOutline, to toOutline: VectorOutline, toLayerIdx: u32
    ) -> LayerTransitionPose {
        let toRef: SymbolLayerRef = SymbolOutlineBridge.layerRef(toOutline, layerIdx: toLayerIdx)
        let groups: u32 = SymbolOutlineBridge.motionGroupCount(toOutline)
        if transition.effect == SymbolEffectKind.drawOn || transition.effect == SymbolEffectKind.drawOff {
            return transition.evaluateDrawLayer(layer: toRef, groupCount: groups)
        }
        if transition.effect == SymbolEffectKind.magicReplace && toRef.layerId != 0 {
            let matchIdx: u32 = fromOutline.findLayerByHash(toRef.layerId)
            if matchIdx != 0xFFFF_FFFF {
                let fromRef: SymbolLayerRef = SymbolOutlineBridge.layerRef(fromOutline, layerIdx: matchIdx)
                return transition.evaluateMagicMatchedLayer(
                    from: fromRef, to: toRef, groupIndex: toRef.motionGroup, groupCount: groups
                )
            }
        }
        transition.evaluateReplaceLayer(groupIndex: toRef.motionGroup, groupCount: groups, isExiting: false)
    }

    /// Interpolates two topology-compatible outlines (e.g., variable-font weight masters or matched SVG
    /// paths) at `transition.localProgress(0, 1)` into pre-allocated `dest` with zero heap allocations.
    pub fun morphAt(
        transition: SymbolTransition, from a: VectorOutline, to b: VectorOutline, into dest: VectorOutline
    ) -> bool {
        let p: f32 = transition.localProgress(groupIndex: 0, groupCount: 1)
        VectorMorph.interpolate(from: a, to: b, progress: p, into: dest)
    }
}

suite "al.std.ui.motion.symbol_outline_bridge VectorOutline -> SymbolTransition end-to-end" {
    test "MagicReplace matches SVG layers by idHash and DrawOn trims stroke centerline by motionGroup" {
        let fromO: VectorOutline = VectorOutline(maxPoints: 128, maxContours: 16, maxLayers: 8)
        let toO: VectorOutline = VectorOutline(maxPoints: 128, maxContours: 16, maxLayers: 8)
        let morphed: VectorOutline = VectorOutline(maxPoints: 128, maxContours: 16, maxLayers: 8)
        defer {
            morphed.release()
            toO.release()
            fromO.release()
        }
        let sA: Str = "<svg><circle id='b' cx='8' cy='12' r='4'/></svg>"
        let sB: Str = "<svg><circle id='b' cx='16' cy='12' r='6'/><line fill='none' stroke='red' x2='9' y2='9'/></svg>"
        let okA: bool = SVGImporter.parseString(sA, into: fromO)
        let okB: bool = SVGImporter.parseString(sB, into: toO)
        var trMagic: SymbolTransition = SymbolTransition(effect: SymbolEffectKind.magicReplace)
        let _s1: bool = trMagic.step(deltaTime: 0.08)
        let matchedPose: LayerTransitionPose = SymbolOutlineBridge.evaluateIncomingLayer(
            transition: trMagic, from: fromO, to: toO, toLayerIdx: 0
        )
        let newLayerPose: LayerTransitionPose = SymbolOutlineBridge.evaluateIncomingLayer(
            transition: trMagic, from: fromO, to: toO, toLayerIdx: 1
        )
        var trDraw: SymbolTransition = SymbolTransition(effect: SymbolEffectKind.drawOn)
        let _s2: bool = trDraw.step(deltaTime: 0.14)
        let drawPose: LayerTransitionPose = SymbolOutlineBridge.evaluateIncomingLayer(
            transition: trDraw, from: fromO, to: toO, toLayerIdx: 1
        )
        okA && okB
            && matchedPose.opacity == 1.0 && matchedPose.offsetX < 0.0
            && newLayerPose.opacity < 1.0
            && drawPose.drawStart == 0.0 && drawPose.drawEnd > 0.0 && drawPose.drawEnd <= 1.0
    }
}
