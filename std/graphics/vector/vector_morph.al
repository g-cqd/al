/// Zero-allocation topology verification, per-layer bounds/centroid, and point-for-point
/// outline morphing (`al.std.graphics.vector.vector_morph`) over `VectorOutline`.
mod al.std.graphics.vector.vector_morph

use al.std.graphics.vector.vector_outline
use al.std.graphics.vector.vector_types
use al.std.math.float_math
use al.std.math.geometry

/// Topology compatibility, layer bounds/centroid anchors, and overshoot-safe point morphing.
pub struct VectorMorph {
    /// Computes the tight bounding rectangle of layer `layerIdx` (for `Replace` / `matchedGeometry` anchors).
    pub fun layerBounds(_ outline: VectorOutline, _ layerIdx: u32) -> Rect {
        let layer: VectorLayer = outline.layer(layerIdx)
        var hasAny: bool = false
        var minX: f32 = 0.0
        var maxX: f32 = 0.0
        var minY: f32 = 0.0
        var maxY: f32 = 0.0
        for ci in 0..(layer.contourCount as usize) {
            let c: VectorContour = outline.contour(layer.firstContour +% (ci as u32))
            for pi in 0..(c.pointCount as usize) {
                let idx: u32 = c.firstPoint +% (pi as u32)
                let x: f32 = outline.pointX(idx)
                let y: f32 = outline.pointY(idx)
                if !hasAny {
                    minX = x
                    maxX = x
                    minY = y
                    maxY = y
                    hasAny = true
                } else {
                    minX = FloatMath.min(minX, x)
                    maxX = FloatMath.max(maxX, x)
                    minY = FloatMath.min(minY, y)
                    maxY = FloatMath.max(maxY, y)
                }
            }
        }
        hasAny
        ? Rect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
        : Rect(x: 0.0, y: 0.0, width: 0.0, height: 0.0)
    }

    /// Computes the geometric center (`Point2D`) of layer `layerIdx` (anchor for scale/rotate/replace).
    pub fun layerCentroid(_ outline: VectorOutline, _ layerIdx: u32) -> Point2D {
        let r: Rect = VectorMorph.layerBounds(outline, layerIdx)
        Point2D(x: r.x + r.width * 0.5, y: r.y + r.height * 0.5)
    }

    /// Returns `true` when `a` and `b` share identical layer, contour, and point topology.
    pub fun isCompatible(_ a: VectorOutline, _ b: VectorOutline) -> bool {
        if a.pointCount() != b.pointCount() || a.contourCount() != b.contourCount()
            || a.layerCount() != b.layerCount() { return false }
        let cc: usize = a.contourCount() as usize
        for i in 0..cc {
            let ca: VectorContour = a.contour(i as u32)
            let cb: VectorContour = b.contour(i as u32)
            if ca.firstPoint != cb.firstPoint || ca.pointCount != cb.pointCount || ca.isClosed != cb.isClosed {
                return false
            }
        }
        true
    }

    /// Interpolates two topology-compatible outlines `from` -> `to` at `progress` (overshoot-safe)
    /// into pre-allocated `dest` with zero heap allocations.
    ///
    /// ```al
    /// let a: VectorOutline = VectorOutline(maxPoints: 32, maxContours: 8, maxLayers: 4)
    /// let b: VectorOutline = VectorOutline(maxPoints: 32, maxContours: 8, maxLayers: 4)
    /// let dst: VectorOutline = VectorOutline(maxPoints: 32, maxContours: 8, maxLayers: 4)
    /// defer {
    ///     dst.release()
    ///     b.release()
    ///     a.release()
    /// }
    /// let _p0: u32 = a.pushPoint(x: 0.0, y: 0.0, tag: VectorPointTag.onCurve)
    /// let _p1: u32 = b.pushPoint(x: 10.0, y: 20.0, tag: VectorPointTag.onCurve)
    /// VectorMorph.interpolate(from: a, to: b, progress: 0.5, into: dst) && dst.pointX(0) == 5.0
    /// ```
    pub fun interpolate(
        from a: VectorOutline, to b: VectorOutline, progress t: f32, into dest: VectorOutline
    ) -> bool {
        if !VectorMorph.isCompatible(a, b) { return false }
        let safeT: f32 = FloatMath.clamp(FloatMath.sanitize(t, fallback: 0.0), lower: -0.5, upper: 1.5)
        let u: f32 = 1.0 - safeT
        dest.clear()
        let pc: usize = a.pointCount() as usize
        for i in 0..pc {
            let idx: u32 = i as u32
            let x: f32 = a.pointX(idx) * u + b.pointX(idx) * safeT
            let y: f32 = a.pointY(idx) * u + b.pointY(idx) * safeT
            let _p: u32 = dest.pushPoint(x: x, y: y, tag: a.pointTag(idx))
        }
        let cc: usize = a.contourCount() as usize
        for i in 0..cc {
            let c: VectorContour = a.contour(i as u32)
            let _c: u32 = dest.pushContour(firstPoint: c.firstPoint, pointCount: c.pointCount, isClosed: c.isClosed)
        }
        let lc: usize = a.layerCount() as usize
        for i in 0..lc {
            let la: VectorLayer = a.layer(i as u32)
            let lb: VectorLayer = b.layer(i as u32)
            let _l: u32 = dest.pushLayer(VectorLayer(
                    idHash: la.idHash, firstContour: la.firstContour, contourCount: la.contourCount,
                    centerlineFirst: la.centerlineFirst, centerlineCount: la.centerlineCount,
                    motionGroup: la.motionGroup, tintRole: la.tintRole, fillRule: la.fillRule,
                    renderRole: la.renderRole, colorRGBA: la.colorRGBA,
                    strokeWidth: FloatMath.max(la.strokeWidth * u + lb.strokeWidth * safeT, 0.0),
                    opacity: FloatMath.clamp(la.opacity * u + lb.opacity * safeT, lower: 0.0, upper: 1.0)
            ))
        }
        dest.setMetrics(VectorMetrics.lerp(from: a.metrics(), to: b.metrics(), progress: safeT))
        true
    }
}

suite "al.std.graphics.vector.vector_morph layer bounds, centroids, and overshoot-safe morphing" {
    test "computes layer bounds/centroids and interpolates matching outlines with zero allocations" {
        let sk: u32 = VectorSourceKind.svg
        let a: VectorOutline = VectorOutline(maxPoints: 64, maxContours: 8, maxLayers: 4, sourceKind: sk)
        let b: VectorOutline = VectorOutline(maxPoints: 64, maxContours: 8, maxLayers: 4, sourceKind: sk)
        let mid: VectorOutline = VectorOutline(maxPoints: 64, maxContours: 8, maxLayers: 4, sourceKind: sk)
        defer {
            mid.release()
            b.release()
            a.release()
        }
        let hWifi: u64 = VectorHash.str64("wifi-arc-1")
        let _p0: u32 = a.pushPoint(x: 0.0, y: 0.0, tag: VectorPointTag.onCurve)
        let _p1: u32 = a.pushPoint(x: 10.0, y: 0.0, tag: VectorPointTag.onCurve)
        let _p2: u32 = a.pushPoint(x: 10.0, y: 10.0, tag: VectorPointTag.onCurve)
        let _c0: u32 = a.pushContour(firstPoint: 0, pointCount: 3, isClosed: true)
        let _l0: u32 = a.pushLayer(VectorLayer(
                idHash: hWifi, firstContour: 0, contourCount: 1, centerlineFirst: 0, centerlineCount: 0,
                motionGroup: 1, tintRole: VectorTintRole.primary, fillRule: VectorFillRule.nonZero,
                renderRole: VectorRenderRole.fill, colorRGBA: 0x0A84_FFFF, strokeWidth: 2.0, opacity: 1.0
        ))
        let _q0: u32 = b.pushPoint(x: 0.0, y: 0.0, tag: VectorPointTag.onCurve)
        let _q1: u32 = b.pushPoint(x: 20.0, y: 0.0, tag: VectorPointTag.onCurve)
        let _q2: u32 = b.pushPoint(x: 20.0, y: 20.0, tag: VectorPointTag.onCurve)
        let _d0: u32 = b.pushContour(firstPoint: 0, pointCount: 3, isClosed: true)
        let _m0: u32 = b.pushLayer(VectorLayer(
                idHash: hWifi, firstContour: 0, contourCount: 1, centerlineFirst: 0, centerlineCount: 0,
                motionGroup: 1, tintRole: VectorTintRole.primary, fillRule: VectorFillRule.nonZero,
                renderRole: VectorRenderRole.fill, colorRGBA: 0x0A84_FFFF, strokeWidth: 4.0, opacity: 1.0
        ))
        let ok: bool = VectorMorph.interpolate(from: a, to: b, progress: 0.5, into: mid)
        let ctr: Point2D = VectorMorph.layerCentroid(mid, 0)
        ok && mid.findLayerByHash(hWifi) == 0
            && FloatMath.isApproximatelyEqual(ctr.x, 7.5, tolerance: 0.001)
            && FloatMath.isApproximatelyEqual(mid.layer(0).strokeWidth, 3.0, tolerance: 0.001)
    }
}
