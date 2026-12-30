/// Unified flat SoA layered vector outline model (`al.std.graphics.vector.vector_outline`) shared by all three
/// symbol sources — OpenType Variable Fonts (`font_var`), SVG (`svg`), and Darwin SF Symbols
/// (`sf_symbols`) — as the zero-allocation interface for symbol- and shape-aware transitions.
///
/// ```al
/// let out = VectorOutline(maxPoints: 16, maxContours: 4, maxLayers: 2, sourceKind: VectorSourceKind.svg)
/// let _p0: u32 = out.pushPoint(x: 0.0, y: 0.0, tag: VectorPointTag.onCurve)
/// let _p1: u32 = out.pushPoint(x: 10.0, y: 10.0, tag: VectorPointTag.onCurve)
/// out.pointCount() == 2
/// ```
proven mod al.std.graphics.vector.vector_outline

use al.std.core.protocols
use al.std.graphics.render.render
use al.std.graphics.vector.vector_types
use al.std.math.float_math
use al.std.math.geometry
use al.std.text.string
use al.std.text.text_stream

/// Linear flat SoA layered vector outline shared across Variable Fonts, SVGs, and SF Symbols.
pub linear struct VectorOutline {
    let header: u64

    /// Allocates a new empty `VectorOutline` with bounded capacities (`points <= 262144`, `contours <= 16384`, `layers <= 16384`).
    pub init(maxPoints: u32 = 2048, maxContours: u32 = 128, maxLayers: u32 = 32, sourceKind: u32 = 0) {
        let mp: u32 = maxPoints < 32 ? 32 : (maxPoints > 262_144 ? 262_144 : maxPoints)
        let mc: u32 = maxContours < 8 ? 8 : (maxContours > 16_384 ? 16_384 : maxContours)
        let ml: u32 = maxLayers < 4 ? 4 : (maxLayers > 16_384 ? 16_384 : maxLayers)
        let hdrAddr: u64 = unsafe { allocateZeroed(16, stride: 8) }
        if hdrAddr == 0 {
            return Self(header: 0)
        }
        unsafe {
            var hdr: *u64 = hdrAddr
            hdr[0] = allocateZeroed(mp as u64, stride: 4)
            hdr[1] = allocateZeroed(mp as u64, stride: 4)
            hdr[2] = allocateZeroed(mp as u64, stride: 1)
            hdr[3] = allocateZeroed((mc as u64) * 4, stride: 4)
            hdr[4] = allocateZeroed((ml as u64) * 12, stride: 4)
            var ok = true
            for s in 0..5 {
                if hdr[s] == 0 {
                    ok = false
                }
            }
            if !ok {
                for s in 0..5 {
                    if hdr[s] != 0 {
                        UnsafeRawBuffer.free(hdr[s])
                    }
                }
                UnsafeRawBuffer.free(hdrAddr)
                return Self(header: 0)
            }
            hdr[5] = mp as u64
            hdr[6] = mc as u64
            hdr[7] = ml as u64
            hdr[11] = sourceKind as u64
        }
        Self(header: hdrAddr)
    }

    /// Deterministically releases all SoA point, contour, and layer buffers.
    pub consuming fun release() {
        if self.header == 0 {
            return
        }
        unsafe {
            let hdr: *u64 = self.header
            for slot in 0..5 {
                if hdr[slot] != 0 {
                    UnsafeRawBuffer.free(hdr[slot])
                }
            }
            UnsafeRawBuffer.free(self.header)
        }
    }

    /// Resets point, contour, and layer counts to `0` for zero-allocation reuse across frames.
    pub fun clear() {
        if self.header == 0 {
            return
        }
        unsafe {
            var hdr: *u64 = self.header
            hdr[8] = 0
            hdr[9] = 0
            hdr[10] = 0
        }
    }

    /// Number of stored points.
    pub fun pointCount() -> u32 {
        self.header == 0 ? 0 : (unsafe { (self.header as *u64)[8] } as u32)
    }
    /// Number of stored contours.
    pub fun contourCount() -> u32 {
        self.header == 0 ? 0 : (unsafe { (self.header as *u64)[9] } as u32)
    }
    /// Number of stored layers.
    pub fun layerCount() -> u32 {
        self.header == 0 ? 0 : (unsafe { (self.header as *u64)[10] } as u32)
    }
    /// Provenance tag (`VectorSourceKind`).
    pub fun sourceKind() -> u32 {
        self.header == 0 ? 0 : (unsafe { (self.header as *u64)[11] } as u32)
    }

    /// Stores outline bounds and typographic metrics.
    pub fun setMetrics(_ m: VectorMetrics) {
        if self.header == 0 {
            return
        }
        unsafe {
            var mf: *f32 = self.header
            mf[24] = FloatMath.sanitize(m.minX, fallback: 0.0)
            mf[25] = FloatMath.sanitize(m.minY, fallback: 0.0)
            mf[26] = FloatMath.sanitize(m.maxX, fallback: 0.0)
            mf[27] = FloatMath.sanitize(m.maxY, fallback: 0.0)
            mf[28] = FloatMath.max(FloatMath.sanitize(m.unitsPerEm, fallback: 100.0), 1.0)
            mf[29] = FloatMath.sanitize(m.advanceWidth, fallback: 0.0)
            mf[30] = FloatMath.sanitize(m.baselineY, fallback: 0.0)
            mf[31] = m.yUp ? 1.0 : 0.0
        }
    }

    /// Reads outline bounds and typographic metrics.
    pub fun metrics() -> VectorMetrics {
        if self.header == 0 {
            return VectorMetrics.empty
        }
        unsafe {
            let mf: *f32 = self.header
            VectorMetrics(
                minX: mf[24], minY: mf[25], maxX: mf[26], maxY: mf[27],
                unitsPerEm: mf[28], advanceWidth: mf[29], baselineY: mf[30], yUp: mf[31] > 0.5
            )
        }
    }

    /// Appends one point `(x, y, tag)` and returns its index (`0xFFFF_FFFF` if full).
    pub fun pushPoint(x: f32, y: f32, tag: u8) -> u32 {
        if self.header == 0 {
            return 0xFFFF_FFFF
        }
        unsafe {
            var hdr: *u64 = self.header
            let n: u64 = hdr[8]
            if n >= hdr[5] {
                return 0xFFFF_FFFF
            }
            var xs: *f32 = hdr[0]
            var ys: *f32 = hdr[1]
            var tags: *u8 = hdr[2]
            xs[n] = FloatMath.sanitize(x, fallback: 0.0)
            ys[n] = FloatMath.sanitize(y, fallback: 0.0)
            tags[n] = tag
            hdr[8] = n +% 1
            n as u32
        }
    }

    /// Reads X coordinate of point `index` (`0.0` if out of bounds).
    pub fun pointX(_ index: u32) -> f32 {
        if self.header == 0 {
            return 0.0
        }
        unsafe {
            let hdr: *u64 = self.header
            (index as u64) >= hdr[8] ? 0.0 : (hdr[0] as *f32)[index as u64]
        }
    }

    /// Reads Y coordinate of point `index` (`0.0` if out of bounds).
    pub fun pointY(_ index: u32) -> f32 {
        if self.header == 0 {
            return 0.0
        }
        unsafe {
            let hdr: *u64 = self.header
            (index as u64) >= hdr[8] ? 0.0 : (hdr[1] as *f32)[index as u64]
        }
    }

    /// Reads curve tag (`VectorPointTag`) of point `index` (`0` if out of bounds).
    pub fun pointTag(_ index: u32) -> u8 {
        if self.header == 0 {
            return 0
        }
        unsafe {
            let hdr: *u64 = self.header
            (index as u64) >= hdr[8] ? 0 : (hdr[2] as *u8)[index as u64]
        }
    }

    /// Appends one contour slice (`firstPoint..firstPoint+pointCount`), computing its chordal arc length.
    pub fun pushContour(firstPoint: u32, pointCount: u32, isClosed: bool) -> u32 {
        if self.header == 0 || pointCount == 0 {
            return 0xFFFF_FFFF
        }
        unsafe {
            var hdr: *u64 = self.header
            let n: u64 = hdr[9]
            if n >= hdr[6] {
                return 0xFFFF_FFFF
            }
            let totalPts = hdr[8] as u32
            if firstPoint >= totalPts || pointCount > totalPts -% firstPoint {
                return 0xFFFF_FFFF
            }
            let xs: *f32 = hdr[0]
            let ys: *f32 = hdr[1]
            var arcLen: f32 = 0.0
            for i in 1..(pointCount as usize) {
                let p0 = (firstPoint +% ((i - 1) as u32)) as u64
                let p1 = (firstPoint +% (i as u32)) as u64
                let dx: f32 = xs[p1] - xs[p0]
                let dy: f32 = ys[p1] - ys[p0]
                arcLen += FloatMath.sqrt(dx * dx + dy * dy)
            }
            var cbU: *u32 = hdr[3]
            var cbF: *f32 = hdr[3]
            let base: u64 = n *% 4
            cbU[base] = firstPoint
            cbU[base +% 1] = pointCount
            cbU[base +% 2] = isClosed ? 1 : 0
            cbF[base +% 3] = arcLen
            hdr[9] = n +% 1
            n as u32
        }
    }

    /// Reads contour `index` (empty sentinel if out of bounds).
    pub fun contour(_ index: u32) -> VectorContour {
        if self.header == 0 {
            return VectorContour(firstPoint: 0, pointCount: 0, isClosed: false, arcLength: 0.0)
        }
        unsafe {
            let hdr: *u64 = self.header
            if (index as u64) >= hdr[9] {
                return VectorContour(firstPoint: 0, pointCount: 0, isClosed: false, arcLength: 0.0)
            }
            let cbU: *u32 = hdr[3]
            let cbF: *f32 = hdr[3]
            let base: u64 = (index as u64) *% 4
            VectorContour(
                firstPoint: cbU[base],
                pointCount: cbU[base +% 1],
                isClosed: cbU[base +% 2] != 0,
                arcLength: cbF[base +% 3]
            )
        }
    }

    /// Appends one `VectorLayer` record and returns its layer index (`0xFFFF_FFFF` if full).
    pub fun pushLayer(_ layer: VectorLayer) -> u32 {
        if self.header == 0 {
            return 0xFFFF_FFFF
        }
        unsafe {
            var hdr: *u64 = self.header
            let n: u64 = hdr[10]
            if n >= hdr[7] {
                return 0xFFFF_FFFF
            }
            var lbU: *u32 = hdr[4]
            var lbF: *f32 = hdr[4]
            let base: u64 = n *% 12
            let roles: u32 = ((layer.motionGroup as u32) << 16)
                | (((layer.tintRole as u32) & 0xF) << 8)
                | (((layer.fillRule as u32) & 0xF) << 4)
                | ((layer.renderRole as u32) & 0xF)
            lbU[base] = (layer.idHash & 0xFFFF_FFFF) as u32
            lbU[base +% 1] = (layer.idHash >> 32) as u32
            lbU[base +% 2] = layer.firstContour
            lbU[base +% 3] = layer.contourCount
            lbU[base +% 4] = layer.centerlineFirst
            lbU[base +% 5] = layer.centerlineCount
            lbU[base +% 6] = roles
            lbU[base +% 7] = layer.colorRGBA
            lbF[base +% 8] = FloatMath.max(FloatMath.sanitize(layer.strokeWidth, fallback: 0.0), 0.0)
            lbF[base +% 9] = FloatMath.clamp(FloatMath.sanitize(layer.opacity, fallback: 1.0), lower: 0.0, upper: 1.0)
            hdr[10] = n +% 1
            n as u32
        }
    }

    /// Reads layer `index` (empty sentinel if out of bounds).
    pub fun layer(_ index: u32) -> VectorLayer {
        if self.header == 0 {
            return VectorLayer(
                idHash: 0, firstContour: 0, contourCount: 0, centerlineFirst: 0, centerlineCount: 0,
                motionGroup: 0, tintRole: 0, fillRule: 0, renderRole: 0, colorRGBA: 0, strokeWidth: 0.0, opacity: 0.0
            )
        }
        unsafe {
            let hdr: *u64 = self.header
            if (index as u64) >= hdr[10] {
                return VectorLayer(
                    idHash: 0, firstContour: 0, contourCount: 0, centerlineFirst: 0, centerlineCount: 0,
                    motionGroup: 0, tintRole: 0, fillRule: 0, renderRole: 0, colorRGBA: 0, strokeWidth: 0.0, opacity: 0.0
                )
            }
            let lbU: *u32 = hdr[4]
            let lbF: *f32 = hdr[4]
            let base: u64 = (index as u64) *% 12
            let roles: u32 = lbU[base +% 6]
            VectorLayer(
                idHash: (lbU[base] as u64) | ((lbU[base +% 1] as u64) << 32),
                firstContour: lbU[base +% 2],
                contourCount: lbU[base +% 3],
                centerlineFirst: lbU[base +% 4],
                centerlineCount: lbU[base +% 5],
                motionGroup: ((roles >> 16) & 0xFFFF) as u16,
                tintRole: ((roles >> 8) & 0xF) as u8,
                fillRule: ((roles >> 4) & 0xF) as u8,
                renderRole: (roles & 0xF) as u8,
                colorRGBA: lbU[base +% 7],
                strokeWidth: lbF[base +% 8],
                opacity: lbF[base +% 9]
            )
        }
    }

    /// Finds the index of the first layer whose `idHash` matches `idHash` (`0xFFFF_FFFF` if absent).
    pub fun findLayerByHash(_ idHash: u64) -> u32 {
        let count = self.layerCount() as usize
        for i in 0..count {
            if self.layer(i as u32).idHash == idHash {
                return i as u32
            }
        }
        0xFFFF_FFFF
    }

    /// Recomputes tight `(minX, minY, maxX, maxY)` bounds from all stored points.
    pub fun recomputeBounds() {
        let n = self.pointCount() as usize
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

    /// Streams a non-consuming summary `"VectorOutline(points=<p>, contours=<c>, layers=<l>, source=<s>)"` (`0` allocs on `TextSpanSink`).
    pub fun writeSummary(to out: inout some TextOutputStream) -> bool {
        TextStreamFmt.writeText(to: &out, b"VectorOutline(points=")
            && TextStreamFmt.writeU64(to: &out, self.pointCount() as u64)
            && TextStreamFmt.writeText(to: &out, b", contours=")
            && TextStreamFmt.writeU64(to: &out, self.contourCount() as u64)
            && TextStreamFmt.writeText(to: &out, b", layers=")
            && TextStreamFmt.writeU64(to: &out, self.layerCount() as u64)
            && TextStreamFmt.writeText(to: &out, b", source=")
            && TextStreamFmt.writeU64(to: &out, self.sourceKind() as u64)
            && TextStreamFmt.writeByte(to: &out, ')')
    }

    /// Formats this outline's point, contour, layer, and source summary into an owned `String` without consuming `self`.
    pub fun summaryString() -> String {
        var s = String(capacity: 96)
        _ = self.writeSummary(to: &s)
        s
    }
}

suite "al.std.graphics.vector.vector_outline flat SoA storage and layer lookup" {
    test "stores points, contours, layers, and finds layers by FNV-1a idHash" {
        let sk: u32 = VectorSourceKind.svg
        let outline = VectorOutline(maxPoints: 32, maxContours: 8, maxLayers: 4, sourceKind: sk)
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
