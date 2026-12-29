/// Apple iOS 26 / macOS 26 Concentric Corner Geometry (`al.std.ui.core.concentric`) —
/// L1-cache-resident, zero-per-frame-allocation concentric corner propagation across BOTH
/// hierarchical view descendants AND distinct spatial layers (`ZStack`, overlays, sheets, tracks).
///
/// ```al
/// let field = ConcentricField(capacity: 16)
/// let winSlot: u32 = field.publishUniform(frame: Rect(x: 0.0, y: 0.0, width: 400.0, height: 300.0), radius: 20.0, layer: 0)
/// field.resolveUniform(inner: Rect(x: 8.0, y: 8.0, width: 200.0, height: 150.0), layer: 1, parentSlot: winSlot, minRadius: 2.0) == 12.0
/// ```
proven mod al.std.ui.core.concentric

use al.std.graphics.render.render
use al.std.math.float_math
use al.std.math.geometry
use al.std.ui.core.arena

/// Exact 4-corner concentric radii (`topLeft`, `topRight`, `bottomRight`, `bottomLeft`).
pub struct ConcentricRadii: Sendable {
    /// Top-left corner radius in logical points.
    pub let topLeft: f32
    /// Top-right corner radius in logical points.
    pub let topRight: f32
    /// Bottom-right corner radius in logical points.
    pub let bottomRight: f32
    /// Bottom-left corner radius in logical points.
    pub let bottomLeft: f32

    /// Creates uniform radii with all four corners equal to `radius`.
    pub static fun uniform(_ radius: f32) -> ConcentricRadii {
        let r: f32 = FloatMath.max(FloatMath.sanitize(radius, fallback: 0.0), 0.0)
        ConcentricRadii(topLeft: r, topRight: r, bottomRight: r, bottomLeft: r)
    }

    /// Maximum resolved corner radius across all four corners.
    pub fun maxCorner() -> f32 {
        FloatMath.max(FloatMath.max(self.topLeft, self.topRight), FloatMath.max(self.bottomRight, self.bottomLeft))
    }

    /// Minimum resolved corner radius across all four corners.
    pub fun minCorner() -> f32 {
        FloatMath.min(FloatMath.min(self.topLeft, self.topRight), FloatMath.min(self.bottomRight, self.bottomLeft))
    }
}

/// Pure mathematical concentric corner-radius laws preserving shared superellipse arc centers.
pub struct ConcentricMath: Sendable {
    /// Clamps `radius` to `[0, min(rect.width, rect.height) * 0.5]`.
    pub static fun clampForRect(_ radius: f32, _ rect: Rect) -> f32 {
        let cap: f32 = FloatMath.min(FloatMath.max(rect.width, 0.0), FloatMath.max(rect.height, 0.0)) * 0.5
        FloatMath.clamp(FloatMath.sanitize(radius, fallback: 0.0), lower: 0.0, upper: cap)
    }

    /// Returns `true` iff `outer` geometrically encloses `inner` (within `0.5pt` Retina tolerance).
    pub static fun encloses(outer: Rect, inner: Rect) -> bool {
        inner.width > 0.0 && inner.height > 0.0
            && inner.x >= outer.x - 0.5
            && inner.y >= outer.y - 0.5
            && inner.maxX <= outer.maxX + 0.5
            && inner.maxY <= outer.maxY + 0.5
    }

    /// Computes exact 4-corner concentric radii (`R_inner = max(minRadius, R_outer - max(dx, dy))`)
    /// so every nested corner shares the exact center of curvature with `outer`.
    pub static fun cornerRadii(outer: Rect, outerRadii: ConcentricRadii, inner: Rect, minRadius: f32 = 0.0) -> ConcentricRadii {
        let dL: f32 = FloatMath.max(inner.x - outer.x, 0.0)
        let dT: f32 = FloatMath.max(inner.y - outer.y, 0.0)
        let dR: f32 = FloatMath.max(outer.maxX - inner.maxX, 0.0)
        let dB: f32 = FloatMath.max(outer.maxY - inner.maxY, 0.0)
        let floorR: f32 = FloatMath.max(FloatMath.sanitize(minRadius, fallback: 0.0), 0.0)
        ConcentricRadii(
            topLeft: ConcentricMath.clampForRect(FloatMath.max(outerRadii.topLeft - FloatMath.max(dL, dT), floorR), inner),
            topRight: ConcentricMath.clampForRect(FloatMath.max(outerRadii.topRight - FloatMath.max(dR, dT), floorR), inner),
            bottomRight: ConcentricMath.clampForRect(FloatMath.max(outerRadii.bottomRight - FloatMath.max(dR, dB), floorR), inner),
            bottomLeft: ConcentricMath.clampForRect(FloatMath.max(outerRadii.bottomLeft - FloatMath.max(dL, dB), floorR), inner)
        )
    }

    /// Resolves a uniform concentric squircle radius for `inner` inside `outer`:
    /// - Uses exact corner concentricity when anchored near a corner (`max(dH, dV)`).
    /// - Preserves smooth edge-parallel concentricity for sliding elements inside tracks/rails/sidebars
    ///   (`R_inner = max(minRadius, R_outer - edgeInset)` when inset closely along the constrained axis).
    pub static fun uniformRadius(outer: Rect, outerRadius: f32, inner: Rect, minRadius: f32 = 0.0) -> f32 {
        let oR: f32 = FloatMath.max(FloatMath.sanitize(outerRadius, fallback: 0.0), 0.0)
        let floorR: f32 = FloatMath.max(FloatMath.sanitize(minRadius, fallback: 0.0), 0.0)
        if oR <= 0.0 {
            return ConcentricMath.clampForRect(floorR, inner)
        }
        let dL: f32 = FloatMath.max(inner.x - outer.x, 0.0)
        let dT: f32 = FloatMath.max(inner.y - outer.y, 0.0)
        let dR: f32 = FloatMath.max(outer.maxX - inner.maxX, 0.0)
        let dB: f32 = FloatMath.max(outer.maxY - inner.maxY, 0.0)
        let dH: f32 = FloatMath.min(dL, dR)
        let dV: f32 = FloatMath.min(dT, dB)
        let nearCorner: bool = dH <= oR && dV <= oR
        let inset: f32 = nearCorner ? FloatMath.max(dH, dV) : FloatMath.min(dH, dV)
        ConcentricMath.clampForRect(FloatMath.max(oR - inset, floorR), inner)
    }

    /// Exact concentric inner radius `max(minRadius, outerRadius - inset)` with NaN/negative sanitization.
    pub static fun nestedRadius(outerRadius: f32, inset: f32, minRadius: f32 = 0.0) -> f32
    spec { effects no_alloc, no_recursion } {
        let oR: f32 = FloatMath.max(FloatMath.sanitize(outerRadius, fallback: 0.0), 0.0)
        let pad: f32 = FloatMath.max(FloatMath.sanitize(inset, fallback: 0.0), 0.0)
        let floorR: f32 = FloatMath.max(FloatMath.sanitize(minRadius, fallback: 0.0), 0.0)
        FloatMath.max(oR - pad, floorR)
    }
}

/// Apple macOS 26 / iOS 26 Concentric Surface Radius Presets (`outerRadius`, `inset`, `innerRadius`).
/// Guarantees `innerRadius = max(minRadius, outerRadius - inset)` with zero corner pinching.
pub struct ConcentricSpec: Equatable, Sendable {
    /// Enclosing container corner radius in logical points.
    pub let outerRadius: f32
    /// Uniform padding/inset between enclosing container and inner element in logical points.
    pub let inset: f32
    /// Exact concentric inner corner radius (`max(minRadius, outerRadius - inset)`).
    pub let innerRadius: f32

    /// Constructs a concentric pairing guaranteeing `innerRadius = max(minRadius, outerRadius - inset)`.
    pub static fun pair(outerRadius: f32, inset: f32, minRadius: f32 = 0.0) -> ConcentricSpec
    spec { effects no_alloc, no_recursion } {
        let oR: f32 = FloatMath.max(FloatMath.sanitize(outerRadius, fallback: 0.0), 0.0)
        let pad: f32 = FloatMath.max(FloatMath.sanitize(inset, fallback: 0.0), 0.0)
        ConcentricSpec(outerRadius: oR, inset: pad, innerRadius: ConcentricMath.nestedRadius(outerRadius: oR, inset: pad, minRadius: minRadius))
    }

    /// Card or sidebar panel nested inside a macOS 26 chromeless window (`windowRadius = 20 pt` default).
    pub static fun windowCard(padding: f32 = 8.0, windowRadius: f32 = 20.0) -> ConcentricSpec
    spec { effects no_alloc, no_recursion } {
        ConcentricSpec.pair(outerRadius: windowRadius, inset: padding, minRadius: 8.0)
    }

    /// Button, field, or row control nested inside a rounded card (`cardRadius`, `padding`).
    pub static fun controlInCard(cardRadius: f32 = 14.0, padding: f32 = 8.0) -> ConcentricSpec
    spec { effects no_alloc, no_recursion } {
        ConcentricSpec.pair(outerRadius: cardRadius, inset: padding, minRadius: 4.0)
    }

    /// Sliding segmented control thumb nested inside its pill track (`trackRadius = 7 pt`, `inset = 2 pt`).
    pub static fun segmentedThumb(trackRadius: f32 = 7.0, inset: f32 = 2.0) -> ConcentricSpec
    spec { effects no_alloc, no_recursion } {
        ConcentricSpec.pair(outerRadius: trackRadius, inset: inset, minRadius: 3.0)
    }

    /// Nested child surface inset another `childPadding` inside `self.innerRadius`.
    pub fun nested(padding childPadding: f32, minRadius: f32 = 0.0) -> ConcentricSpec
    spec { effects no_alloc, no_recursion } {
        ConcentricSpec.pair(outerRadius: self.innerRadius, inset: childPadding, minRadius: minRadius)
    }
}

/// L1-cache-resident, zero-per-frame-allocation concentric surface field (`linear struct`, 64 surfaces).
///
/// Propagates concentric corner geometry across BOTH:
/// 1. **Descendant chains** (`parentSlot`), and
/// 2. **Cross-layer spatial surfaces** (`layer`: e.g. Layer 0 Window -> Layer 1 Sidebar / Track / Card ->
///    Layer 2 Active Thumb / Floating Viewport / Hover Pill -> Layer 3 Sheet / Popover).
///
/// SoA layout (`64 x 12 x 4B = 3 KiB`, 100% L1-resident):
/// `0:x, 1:y, 2:w, 3:h, 4:rTL, 5:rTR, 6:rBR, 7:rBL, 8:layer(u32), 9:parent(u32), 10:area, 11:flags(u32)`.
pub linear struct ConcentricField {
    let data: u64
    let meta: u64
    /// Maximum number of active rounded surfaces tracked in this field (`16..256`).
    pub let capacity: u32

    invariant { self.capacity >= 16 && self.capacity <= 256 }

    /// Allocates a reusable L1-resident concentric field (default `64` active rounded surfaces).
    pub init(capacity: u32 = 64) {
        let cap: u32 = capacity < 16 ? 16 : (capacity > 256 ? 256 : capacity)
        Self(data: unsafe { allocateZeroed((cap as u64) * 12, stride: 4) }, meta: unsafe { allocateZeroed(4, stride: 4) }, capacity: cap)
    }

    /// Releases the concentric field buffers cleanly.
    pub consuming fun release() {
        if self.data != 0 {
            unsafe { UnsafeRawBuffer.free(self.data) }
        }
        if self.meta != 0 {
            unsafe { UnsafeRawBuffer.free(self.meta) }
        }
    }

    /// Clears all published surfaces in `O(1)` at the start of a frame (zero heap allocations).
    pub fun reset() {
        if self.meta != 0 {
            unsafe {
                var mp: *u32 = self.meta
                mp[0] = 0
            }
        }
    }

    /// Number of currently published concentric surfaces across all layers.
    pub var count: u32 {
        self.meta == 0 ? 0 : unsafe { (self.meta as *u32)[0] }
    }

    /// Publishes an explicit rounded surface on `layer` into the field; returns its slot index.
    pub fun publish(
        frame: Rect, radii: ConcentricRadii, layer: u32 = 0, parentSlot: u32 = 0xFFFF_FFFF
    ) -> u32 {
        let n: u32 = self.count
        if self.data == 0 || n >= self.capacity || frame.width <= 0.0 || frame.height <= 0.0 {
            return 0xFFFF_FFFF
        }
        let b: u64 = (n as u64) * 12
        unsafe {
            var df: *f32 = self.data
            var du: *u32 = self.data
            var mp: *u32 = self.meta
            df[b] = frame.x
            df[b + 1] = frame.y
            df[b + 2] = frame.width
            df[b + 3] = frame.height
            df[b + 4] = radii.topLeft
            df[b + 5] = radii.topRight
            df[b + 6] = radii.bottomRight
            df[b + 7] = radii.bottomLeft
            du[b + 8] = layer
            du[b + 9] = parentSlot
            df[b + 10] = frame.width * frame.height
            du[b + 11] = 1
            mp[0] = n +% 1
        }
        n
    }

    /// Convenience helper publishing a uniform rounded surface on `layer`.
    pub fun publishUniform(frame: Rect, radius: f32, layer: u32 = 0, parentSlot: u32 = 0xFFFF_FFFF) -> u32 {
        self.publish(frame: frame, radii: ConcentricRadii.uniform(radius), layer: layer, parentSlot: parentSlot)
    }

    private fun findEnclosingSlot(inner: Rect, layer: u32, parentSlot: u32) -> u32 {
        let n: u32 = self.count
        if self.data == 0 || n == 0 {
            return 0xFFFF_FFFF
        }
        var bestSlot: u32 = 0xFFFF_FFFF
        var bestArea: f32 = 1_000_000_000_000.0
        var bestLayer: u32 = 0
        unsafe {
            let df: *f32 = self.data
            let du: *u32 = self.data
            for i in 0..(n as usize) {
                let b: u64 = (i as u64) * 12
                let sLayer: u32 = du[b + 8]
                let isParent: bool = (i as u32) == parentSlot
                if !isParent && sLayer > layer {
                    continue
                }
                let outer = Rect(x: df[b], y: df[b + 1], width: df[b + 2], height: df[b + 3])
                if !isParent && !ConcentricMath.encloses(outer: outer, inner: inner) {
                    continue
                }
                let area: f32 = df[b + 10]
                // Prefer tighter spatial enclosure, breaking ties in favor of higher underlying layer
                if bestSlot == 0xFFFF_FFFF || area < bestArea - 1.0 || (FloatMath.abs(area - bestArea) <= 1.0 && sLayer >= bestLayer) {
                    bestSlot = i as u32
                    bestArea = area
                    bestLayer = sLayer
                }
            }
        }
        bestSlot
    }

    /// Resolves exact 4-corner concentric radii for `inner` across BOTH ancestors (`parentSlot`) AND lower/equal `layer`s.
    pub fun resolveCornerRadii(
        inner: Rect, layer: u32 = 0, parentSlot: u32 = 0xFFFF_FFFF, minRadius: f32 = 0.0, fallback: f32 = 0.0
    ) -> ConcentricRadii {
        let slot: u32 = self.findEnclosingSlot(inner: inner, layer: layer, parentSlot: parentSlot)
        if slot == 0xFFFF_FFFF {
            return ConcentricRadii.uniform(ConcentricMath.clampForRect(fallback, inner))
        }
        let b: u64 = (slot as u64) * 12
        unsafe {
            let df: *f32 = self.data
            let outer = Rect(x: df[b], y: df[b + 1], width: df[b + 2], height: df[b + 3])
            let oRadii = ConcentricRadii(
                topLeft: df[b + 4], topRight: df[b + 5], bottomRight: df[b + 6], bottomLeft: df[b + 7]
            )
            ConcentricMath.cornerRadii(outer: outer, outerRadii: oRadii, inner: inner, minRadius: minRadius)
        }
    }

    /// Resolves a uniform concentric squircle radius across BOTH ancestors & stacked layers, AND optionally publishes
    /// this surface back into the field so its own descendants & higher overlay layers stay concentric transitively.
    pub fun resolveUniform(
        inner: Rect, layer: u32 = 0, parentSlot: u32 = 0xFFFF_FFFF,
        minRadius: f32 = 0.0, fallback: f32 = 0.0, propagate: bool = true
    ) -> f32 {
        let slot: u32 = self.findEnclosingSlot(inner: inner, layer: layer, parentSlot: parentSlot)
        var resolved: f32 = ConcentricMath.clampForRect(fallback, inner)
        if slot != 0xFFFF_FFFF {
            unsafe {
                let df: *f32 = self.data
                let b: u64 = (slot as u64) * 12
                resolved = ConcentricMath.uniformRadius(
                    outer: Rect(x: df[b], y: df[b + 1], width: df[b + 2], height: df[b + 3]),
                    outerRadius: df[b + 4],
                    inner: inner,
                    minRadius: minRadius
                )
            }
        }
        if propagate && resolved > 0.0 {
            let _s: u32 = self.publishUniform(frame: inner, radius: resolved, layer: layer, parentSlot: slot)
        }
        resolved
    }
    /// Runs one-pass O(N) concentric corner propagation over laid-out `UIScene` nodes (descendants + cross-layer).
    pub static fun propagateScene(_ header: u64, count: usize, rootW: f32, rootH: f32) spec { effects unsafe } {
        var anyConcentric = false
        for i in 0..count {
            if (UISceneStore.loadU32(header, i as u32, UIColumn.flags) & 32) != 0 {
                anyConcentric = true
                break
            }
        }
        if !anyConcentric {
            return
        }
        let field = ConcentricField(capacity: 64)
        let _w: u32 = field.publishUniform(frame: Rect(x: 0.0, y: 0.0, width: rootW, height: rootH), radius: 12.0, layer: 0)
        for i in 0..count {
            let idx = i as u32
            let fl: u32 = UISceneStore.loadU32(header, idx, UIColumn.flags)
            if (fl & 16) != 0 {
                continue
            }
            let rect = Rect(
                x: UISceneStore.loadF32(header, idx, UIColumn.frameX), y: UISceneStore.loadF32(header, idx, UIColumn.frameY),
                width: UISceneStore.loadF32(header, idx, UIColumn.frameWidth), height: UISceneStore.loadF32(header, idx, UIColumn.frameHeight)
            )
            let r: f32 = UISceneStore.loadF32(header, idx, UIColumn.cornerRadius)
            if (fl & 32) != 0 {
                let resolved: f32 = field.resolveUniform(inner: rect, layer: idx +% 1, minRadius: r, fallback: r, propagate: true)
                UISceneStore.storeF32(header, idx, UIColumn.cornerRadius, resolved)
            } else if r > 0.0 {
                let _s: u32 = field.publishUniform(frame: rect, radius: r, layer: idx +% 1)
            }
        }
    }
}

suite "Apple iOS 26 / macOS 26 Concentric Corner Propagation (Descendants & Cross-Layer)" {
    test "propagates concentric radii transitively through both descendants and distinct Z-layers" {
        let field = ConcentricField(capacity: 32)
        // Layer 0: Window surface (R = 20)
        let winRect = Rect(x: 0.0, y: 0.0, width: 1000.0, height: 700.0)
        let winSlot: u32 = field.publishUniform(frame: winRect, radius: 20.0, layer: 0)
        // Layer 1 (Descendant): Card inset by 8pt -> R = 12pt
        let cardRect = Rect(x: 8.0, y: 8.0, width: 400.0, height: 300.0)
        let cardR: f32 = field.resolveUniform(inner: cardRect, layer: 1, parentSlot: winSlot, minRadius: 2.0)
        // Layer 2 (Sibling/Overlay layer, parentSlot = none): Floating thumb inset 3pt inside Card -> R = 9pt.
        let overlayRect = Rect(x: 11.0, y: 11.0, width: 120.0, height: 32.0)
        let overlayR: f32 = field.resolveUniform(inner: overlayRect, layer: 2, minRadius: 2.0)
        // Layer 3 (Another overlay on top of Layer 2 thumb, inset 2pt): R = 7pt.
        let badgeRect = Rect(x: 13.0, y: 13.0, width: 40.0, height: 28.0)
        let badgeR: f32 = field.resolveUniform(inner: badgeRect, layer: 3, minRadius: 2.0)
        // Track/Rail cross-layer sliding viewport: Rail (R=10), viewport inset 2pt horizontally at y+200 -> R = 8pt.
        let railRect = Rect(x: 880.0, y: 80.0, width: 82.0, height: 500.0)
        let _rail: u32 = field.publishUniform(frame: railRect, radius: 10.0, layer: 1)
        let vpRect = Rect(x: 882.0, y: 280.0, width: 78.0, height: 24.0)
        let vpR: f32 = field.resolveUniform(inner: vpRect, layer: 2, minRadius: 2.0)
        expect(FloatMath.abs(cardR - 12.0) < 0.01)
        expect(FloatMath.abs(overlayR - 9.0) < 0.01)
        expect(FloatMath.abs(badgeR - 7.0) < 0.01)
        expect(FloatMath.abs(vpR - 8.0) < 0.01)
    }
}
