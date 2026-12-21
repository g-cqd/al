/// Unified flat SoA layered vector outline model (`al.std.graphics.vector.vector_outline`) shared by all three
/// symbol sources — OpenType Variable Fonts (`font_var`), SVG (`svg`), and Darwin SF Symbols
/// (`sf_symbols`) — as the zero-allocation interface for symbol- and shape-aware transitions.
mod al.std.graphics.vector.vector_outline

use al.std.graphics.render.render
use al.std.graphics.vector.vector_types
use al.std.math.float_math
use al.std.math.geometry

/// Linear flat SoA layered vector outline shared across Variable Fonts, SVGs, and SF Symbols.
pub linear struct VectorOutline {
    let header: u64

    /// Allocates a new empty `VectorOutline` with bounded capacities (`points <= 65536`, `layers <= 4096`).
    pub init(maxPoints: u32 = 2048, maxContours: u32 = 128, maxLayers: u32 = 32, sourceKind: u32 = 0) {
        let mp: u32 = maxPoints < 32 ? 32 : (maxPoints > 65_536 ? 65_536 : maxPoints)
        let mc: u32 = maxContours < 8 ? 8 : (maxContours > 4096 ? 4096 : maxContours)
        let ml: u32 = maxLayers < 4 ? 4 : (maxLayers > 4096 ? 4096 : maxLayers)
        let hdr: u64 = unsafe { allocateZeroed(16, stride: 8) }
        if hdr == 0 {
            return Self(header: 0)
        }
        unsafe { UnsafeRawBuffer.store<u64>(hdr, at: 0, unsafe { allocateZeroed(mp as u64, stride: 4) }) }
        unsafe { UnsafeRawBuffer.store<u64>(hdr, at: 1, unsafe { allocateZeroed(mp as u64, stride: 4) }) }
        unsafe { UnsafeRawBuffer.store<u64>(hdr, at: 2, unsafe { allocateZeroed(mp as u64, stride: 1) }) }
        unsafe { UnsafeRawBuffer.store<u64>(hdr, at: 3, unsafe { allocateZeroed((mc as u64) * 4, stride: 4) }) }
        unsafe { UnsafeRawBuffer.store<u64>(hdr, at: 4, unsafe { allocateZeroed((ml as u64) * 12, stride: 4) }) }
        var ok: bool = true
        for s in 0..5 {
            if unsafe { UnsafeRawBuffer.load<u64>(hdr, at: s as u64) } == 0 {
                ok = false
            }
        }
        if !ok {
            for s in 0..5 {
                let p: u64 = unsafe { UnsafeRawBuffer.load<u64>(hdr, at: s as u64) }
                if p != 0 {
                    unsafe { UnsafeRawBuffer.free(p) }
                }
            }
            unsafe { UnsafeRawBuffer.free(hdr) }
            return Self(header: 0)
        }
        unsafe { UnsafeRawBuffer.store<u64>(hdr, at: 5, mp as u64) }
        unsafe { UnsafeRawBuffer.store<u64>(hdr, at: 6, mc as u64) }
        unsafe { UnsafeRawBuffer.store<u64>(hdr, at: 7, ml as u64) }
        unsafe { UnsafeRawBuffer.store<u64>(hdr, at: 11, sourceKind as u64) }
        Self(header: hdr)
    }

    /// Deterministically releases all SoA point, contour, and layer buffers.
    pub consuming fun release() {
        if self.header == 0 {
            return
        }
        for slot in 0..5 {
            let p: u64 = unsafe { UnsafeRawBuffer.load<u64>(self.header, at: slot as u64) }
            if p != 0 {
                unsafe { UnsafeRawBuffer.free(p) }
            }
        }
        unsafe { UnsafeRawBuffer.free(self.header) }
    }

    /// Resets point, contour, and layer counts to `0` for zero-allocation reuse across frames.
    pub fun clear() {
        if self.header == 0 {
            return
        }
        unsafe { UnsafeRawBuffer.store<u64>(self.header, at: 8, 0) }
        unsafe { UnsafeRawBuffer.store<u64>(self.header, at: 9, 0) }
        unsafe { UnsafeRawBuffer.store<u64>(self.header, at: 10, 0) }
    }

    /// Number of stored points.
    pub fun pointCount() -> u32 {
        self.header == 0 ? 0 : (unsafe { UnsafeRawBuffer.load<u64>(self.header, at: 8) } as u32)
    }
    /// Number of stored contours.
    pub fun contourCount() -> u32 {
        self.header == 0 ? 0 : (unsafe { UnsafeRawBuffer.load<u64>(self.header, at: 9) } as u32)
    }
    /// Number of stored layers.
    pub fun layerCount() -> u32 {
        self.header == 0 ? 0 : (unsafe { UnsafeRawBuffer.load<u64>(self.header, at: 10) } as u32)
    }
    /// Provenance tag (`VectorSourceKind`).
    pub fun sourceKind() -> u32 {
        self.header == 0 ? 0 : (unsafe { UnsafeRawBuffer.load<u64>(self.header, at: 11) } as u32)
    }

    /// Stores outline bounds and typographic metrics.
    pub fun setMetrics(_ m: VectorMetrics) {
        if self.header == 0 {
            return
        }
        unsafe { UnsafeRawBuffer.store<f32>(self.header, at: 24, FloatMath.sanitize(m.minX, fallback: 0.0)) }
        unsafe { UnsafeRawBuffer.store<f32>(self.header, at: 25, FloatMath.sanitize(m.minY, fallback: 0.0)) }
        unsafe { UnsafeRawBuffer.store<f32>(self.header, at: 26, FloatMath.sanitize(m.maxX, fallback: 0.0)) }
        unsafe { UnsafeRawBuffer.store<f32>(self.header, at: 27, FloatMath.sanitize(m.maxY, fallback: 0.0)) }
        let upem: f32 = FloatMath.max(FloatMath.sanitize(m.unitsPerEm, fallback: 100.0), 1.0)
        unsafe { UnsafeRawBuffer.store<f32>(self.header, at: 28, upem) }
        unsafe { UnsafeRawBuffer.store<f32>(self.header, at: 29, FloatMath.sanitize(m.advanceWidth, fallback: 0.0)) }
        unsafe { UnsafeRawBuffer.store<f32>(self.header, at: 30, FloatMath.sanitize(m.baselineY, fallback: 0.0)) }
        unsafe { UnsafeRawBuffer.store<f32>(self.header, at: 31, m.yUp ? 1.0 : 0.0) }
    }

    /// Reads outline bounds and typographic metrics.
    pub fun metrics() -> VectorMetrics {
        if self.header == 0 {
            return VectorMetrics.empty()
        }
        VectorMetrics(
            minX: unsafe { UnsafeRawBuffer.load<f32>(self.header, at: 24) },
            minY: unsafe { UnsafeRawBuffer.load<f32>(self.header, at: 25) },
            maxX: unsafe { UnsafeRawBuffer.load<f32>(self.header, at: 26) },
            maxY: unsafe { UnsafeRawBuffer.load<f32>(self.header, at: 27) },
            unitsPerEm: unsafe { UnsafeRawBuffer.load<f32>(self.header, at: 28) },
            advanceWidth: unsafe { UnsafeRawBuffer.load<f32>(self.header, at: 29) },
            baselineY: unsafe { UnsafeRawBuffer.load<f32>(self.header, at: 30) },
            yUp: unsafe { UnsafeRawBuffer.load<f32>(self.header, at: 31) } > 0.5
        )
    }

    /// Appends one point `(x, y, tag)` and returns its index (`0xFFFF_FFFF` if full).
    pub fun pushPoint(x: f32, y: f32, tag: u8) -> u32 {
        if self.header == 0 {
            return 0xFFFF_FFFF
        }
        let n: u64 = unsafe { UnsafeRawBuffer.load<u64>(self.header, at: 8) }
        if n >= unsafe { UnsafeRawBuffer.load<u64>(self.header, at: 5) } {
            return 0xFFFF_FFFF
        }
        let px: f32 = FloatMath.sanitize(x, fallback: 0.0)
        let py: f32 = FloatMath.sanitize(y, fallback: 0.0)
        unsafe { UnsafeRawBuffer.store<f32>(unsafe { UnsafeRawBuffer.load<u64>(self.header, at: 0) }, at: n, px) }
        unsafe { UnsafeRawBuffer.store<f32>(unsafe { UnsafeRawBuffer.load<u64>(self.header, at: 1) }, at: n, py) }
        unsafe { UnsafeRawBuffer.store<u8>(unsafe { UnsafeRawBuffer.load<u64>(self.header, at: 2) }, at: n, tag) }
        unsafe { UnsafeRawBuffer.store<u64>(self.header, at: 8, n +% 1) }
        n as u32
    }

    /// Reads X coordinate of point `index` (`0.0` if out of bounds).
    pub fun pointX(_ index: u32) -> f32 {
        if self.header == 0 || (index as u64) >= unsafe { UnsafeRawBuffer.load<u64>(self.header, at: 8) } {
            return 0.0
        }
        unsafe { UnsafeRawBuffer.load<f32>(UnsafeRawBuffer.load<u64>(self.header, at: 0), at: index as u64) }
    }

    /// Reads Y coordinate of point `index` (`0.0` if out of bounds).
    pub fun pointY(_ index: u32) -> f32 {
        if self.header == 0 || (index as u64) >= unsafe { UnsafeRawBuffer.load<u64>(self.header, at: 8) } {
            return 0.0
        }
        unsafe { UnsafeRawBuffer.load<f32>(UnsafeRawBuffer.load<u64>(self.header, at: 1), at: index as u64) }
    }

    /// Reads curve tag (`VectorPointTag`) of point `index` (`0` if out of bounds).
    pub fun pointTag(_ index: u32) -> u8 {
        if self.header == 0 || (index as u64) >= unsafe { UnsafeRawBuffer.load<u64>(self.header, at: 8) } {
            return 0
        }
        unsafe { UnsafeRawBuffer.load<u8>(UnsafeRawBuffer.load<u64>(self.header, at: 2), at: index as u64) }
    }

    /// Appends one contour slice (`firstPoint..firstPoint+pointCount`), computing its chordal arc length.
    pub fun pushContour(firstPoint: u32, pointCount: u32, isClosed: bool) -> u32 {
        if self.header == 0 || pointCount == 0 {
            return 0xFFFF_FFFF
        }
        let n: u64 = unsafe { UnsafeRawBuffer.load<u64>(self.header, at: 9) }
        if n >= unsafe { UnsafeRawBuffer.load<u64>(self.header, at: 6) } {
            return 0xFFFF_FFFF
        }
        let totalPts: u32 = self.pointCount()
        if firstPoint >= totalPts || pointCount > totalPts -% firstPoint {
            return 0xFFFF_FFFF
        }
        var arcLen: f32 = 0.0
        for i in 1..(pointCount as usize) {
            let p0: u32 = firstPoint +% ((i - 1) as u32)
            let p1: u32 = firstPoint +% (i as u32)
            let dx: f32 = self.pointX(p1) - self.pointX(p0)
            let dy: f32 = self.pointY(p1) - self.pointY(p0)
            arcLen = arcLen + FloatMath.sqrt(dx * dx + dy * dy)
        }
        let cb: u64 = unsafe { UnsafeRawBuffer.load<u64>(self.header, at: 3) }
        let base: u64 = n *% 4
        unsafe { UnsafeRawBuffer.store<u32>(cb, at: base, firstPoint) }
        unsafe { UnsafeRawBuffer.store<u32>(cb, at: base +% 1, pointCount) }
        unsafe { UnsafeRawBuffer.store<u32>(cb, at: base +% 2, isClosed ? 1 : 0) }
        unsafe { UnsafeRawBuffer.store<f32>(cb, at: base +% 3, arcLen) }
        unsafe { UnsafeRawBuffer.store<u64>(self.header, at: 9, n +% 1) }
        n as u32
    }

    /// Reads contour `index` (empty sentinel if out of bounds).
    pub fun contour(_ index: u32) -> VectorContour {
        if self.header == 0 || (index as u64) >= unsafe { UnsafeRawBuffer.load<u64>(self.header, at: 9) } {
            return VectorContour(firstPoint: 0, pointCount: 0, isClosed: false, arcLength: 0.0)
        }
        let cb: u64 = unsafe { UnsafeRawBuffer.load<u64>(self.header, at: 3) }
        let base: u64 = (index as u64) *% 4
        VectorContour(
            firstPoint: unsafe { UnsafeRawBuffer.load<u32>(cb, at: base) },
            pointCount: unsafe { UnsafeRawBuffer.load<u32>(cb, at: base +% 1) },
            isClosed: unsafe { UnsafeRawBuffer.load<u32>(cb, at: base +% 2) } != 0,
            arcLength: unsafe { UnsafeRawBuffer.load<f32>(cb, at: base +% 3) }
        )
    }

    /// Appends one `VectorLayer` record and returns its layer index (`0xFFFF_FFFF` if full).
    pub fun pushLayer(_ layer: VectorLayer) -> u32 {
        if self.header == 0 {
            return 0xFFFF_FFFF
        }
        let n: u64 = unsafe { UnsafeRawBuffer.load<u64>(self.header, at: 10) }
        if n >= unsafe { UnsafeRawBuffer.load<u64>(self.header, at: 7) } {
            return 0xFFFF_FFFF
        }
        let lb: u64 = unsafe { UnsafeRawBuffer.load<u64>(self.header, at: 4) }
        let base: u64 = n *% 12
        let roles: u32 = ((layer.motionGroup as u32) << 16)
        | (((layer.tintRole as u32) & 0xF) << 8)
        | (((layer.fillRule as u32) & 0xF) << 4)
        | ((layer.renderRole as u32) & 0xF)
        let sw: f32 = FloatMath.max(FloatMath.sanitize(layer.strokeWidth, fallback: 0.0), 0.0)
        let op: f32 = FloatMath.clamp(FloatMath.sanitize(layer.opacity, fallback: 1.0), lower: 0.0, upper: 1.0)
        unsafe { UnsafeRawBuffer.store<u32>(lb, at: base, (layer.idHash & 0xFFFF_FFFF) as u32) }
        unsafe { UnsafeRawBuffer.store<u32>(lb, at: base +% 1, (layer.idHash >> 32) as u32) }
        unsafe { UnsafeRawBuffer.store<u32>(lb, at: base +% 2, layer.firstContour) }
        unsafe { UnsafeRawBuffer.store<u32>(lb, at: base +% 3, layer.contourCount) }
        unsafe { UnsafeRawBuffer.store<u32>(lb, at: base +% 4, layer.centerlineFirst) }
        unsafe { UnsafeRawBuffer.store<u32>(lb, at: base +% 5, layer.centerlineCount) }
        unsafe { UnsafeRawBuffer.store<u32>(lb, at: base +% 6, roles) }
        unsafe { UnsafeRawBuffer.store<u32>(lb, at: base +% 7, layer.colorRGBA) }
        unsafe { UnsafeRawBuffer.store<f32>(lb, at: base +% 8, sw) }
        unsafe { UnsafeRawBuffer.store<f32>(lb, at: base +% 9, op) }
        unsafe { UnsafeRawBuffer.store<u64>(self.header, at: 10, n +% 1) }
        n as u32
    }

    /// Reads layer `index` (empty sentinel if out of bounds).
    pub fun layer(_ index: u32) -> VectorLayer {
        if self.header == 0 || (index as u64) >= unsafe { UnsafeRawBuffer.load<u64>(self.header, at: 10) } {
            return VectorLayer(
                idHash: 0, firstContour: 0, contourCount: 0, centerlineFirst: 0, centerlineCount: 0,
                motionGroup: 0, tintRole: 0, fillRule: 0, renderRole: 0, colorRGBA: 0, strokeWidth: 0.0, opacity: 0.0
            )
        }
        let lb: u64 = unsafe { UnsafeRawBuffer.load<u64>(self.header, at: 4) }
        let base: u64 = (index as u64) *% 12
        let lo: u64 = unsafe { UnsafeRawBuffer.load<u32>(lb, at: base) } as u64
        let hi: u64 = unsafe { UnsafeRawBuffer.load<u32>(lb, at: base +% 1) } as u64
        let roles: u32 = unsafe { UnsafeRawBuffer.load<u32>(lb, at: base +% 6) }
        VectorLayer(
            idHash: lo | (hi << 32),
            firstContour: unsafe { UnsafeRawBuffer.load<u32>(lb, at: base +% 2) },
            contourCount: unsafe { UnsafeRawBuffer.load<u32>(lb, at: base +% 3) },
            centerlineFirst: unsafe { UnsafeRawBuffer.load<u32>(lb, at: base +% 4) },
            centerlineCount: unsafe { UnsafeRawBuffer.load<u32>(lb, at: base +% 5) },
            motionGroup: ((roles >> 16) & 0xFFFF) as u16,
            tintRole: ((roles >> 8) & 0xF) as u8,
            fillRule: ((roles >> 4) & 0xF) as u8,
            renderRole: (roles & 0xF) as u8,
            colorRGBA: unsafe { UnsafeRawBuffer.load<u32>(lb, at: base +% 7) },
            strokeWidth: unsafe { UnsafeRawBuffer.load<f32>(lb, at: base +% 8) },
            opacity: unsafe { UnsafeRawBuffer.load<f32>(lb, at: base +% 9) }
        )
    }

    /// Finds the index of the first layer whose `idHash` matches `idHash` (`0xFFFF_FFFF` if absent).
    pub fun findLayerByHash(_ idHash: u64) -> u32 {
        let count: usize = self.layerCount() as usize
        for i in 0..count {
            if self.layer(i as u32).idHash == idHash {
                return i as u32
            }
        }
        0xFFFF_FFFF
    }

    /// Recomputes tight `(minX, minY, maxX, maxY)` bounds from all stored points.
    pub fun recomputeBounds() {
        let n: usize = self.pointCount() as usize
        if n == 0 {
            return
        }
        var minX: f32 = self.pointX(0)
        var maxX: f32 = minX
        var minY: f32 = self.pointY(0)
        var maxY: f32 = minY
        for i in 1..n {
            let x: f32 = self.pointX(i as u32)
            let y: f32 = self.pointY(i as u32)
            minX = FloatMath.min(minX, x)
            maxX = FloatMath.max(maxX, x)
            minY = FloatMath.min(minY, y)
            maxY = FloatMath.max(maxY, y)
        }
        let cur: VectorMetrics = self.metrics()
        self.setMetrics(VectorMetrics(
                minX: minX, minY: minY, maxX: maxX, maxY: maxY,
                unitsPerEm: cur.unitsPerEm, advanceWidth: cur.advanceWidth, baselineY: cur.baselineY, yUp: cur.yUp
        ))
    }
}

suite "al.std.graphics.vector.vector_outline flat SoA storage and layer lookup" {
    test "stores points, contours, layers, and finds layers by FNV-1a idHash" {
        let sk: u32 = VectorSourceKind.svg
        let outline: VectorOutline = VectorOutline(maxPoints: 32, maxContours: 8, maxLayers: 4, sourceKind: sk)
        let h: u64 = VectorHash.str64("badge-dot")
        let _p0: u32 = outline.pushPoint(x: 2.0, y: 4.0, tag: VectorPointTag.onCurve)
        let _p1: u32 = outline.pushPoint(x: 12.0, y: 4.0, tag: VectorPointTag.onCurve)
        let _c0: u32 = outline.pushContour(firstPoint: 0, pointCount: 2, isClosed: false)
        let _l0: u32 = outline.pushLayer(VectorLayer(
                idHash: h, firstContour: 0, contourCount: 1, centerlineFirst: 0, centerlineCount: 1,
                motionGroup: 2, tintRole: VectorTintRole.secondary, fillRule: VectorFillRule.nonZero,
                renderRole: VectorRenderRole.drawOnCenterline, colorRGBA: 0x0A84_FFFF, strokeWidth: 2.0, opacity: 1.0
        ))
        outline.recomputeBounds()
        expect(outline.findLayerByHash(h) == 0)
        expect(outline.layer(0).motionGroup == 2)
        expect(FloatMath.isApproximatelyEqual(outline.contour(0).arcLength, 10.0, tolerance: 0.001))
    }
}
