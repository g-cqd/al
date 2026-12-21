/// Zero-allocation live renderer wiring `VectorOutline` (SVG, Variable Fonts, SF Symbols),
/// `SymbolOutlineBridge` (`Replace`, `MagicReplace`, `DrawOn`/`DrawOff`), and `ShapeMorph`
/// (parametric SDF morph, field blend, `smoothMin` liquid merge/split) directly onto `Framebuffer`
/// (`al.std.ui.motion.symbol_renderer`) — primary type `SymbolRenderer`.
mod al.std.ui.motion.symbol_renderer

use al.std.graphics.font.font_scratch
use al.std.graphics.render.raster
use al.std.graphics.render.render
use al.std.graphics.vector.svg
use al.std.graphics.vector.vector_outline
use al.std.graphics.vector.vector_raster
use al.std.graphics.vector.vector_types
use al.std.math.float_math
use al.std.math.geometry
use al.std.ui.motion.symbol_outline_bridge
use al.std.ui.motion.symbol_transition
use al.std.ui.motion.transition_shape

private struct TileTransform {
    let scale: f32
    let ox: f32
    let oy: f32
    let tileW: u32
    let tileH: u32
    let dstX: i32
    let dstY: i32
    let effColor: u32
}

/// Linear reusable rasterizer painting animated `VectorOutline` symbols & `ShapeMorph` SDFs
/// directly onto `Framebuffer` with zero per-frame heap allocations.
pub linear struct SymbolRenderer {
    let scratch: GlyphRasterScratch
    let tileBuf: u64
    /// Maximum square tile width/height in pixels (`32..512`, default `256`).
    pub let maxTileSize: u32

    invariant {
        self.maxTileSize >= 32 && self.maxTileSize <= 512
    }

    /// Allocates reusable scratch edges and an `R8` coverage tile (`maxTileSize x maxTileSize`).
    pub init(maxTileSize: u32 = 256) {
        let clamped: u32 = maxTileSize < 32 ? 32 : (maxTileSize > 512 ? 512 : maxTileSize)
        Self(
            scratch: GlyphRasterScratch(maxPoints: 2048, maxEdges: 8192, maxWidth: clamped),
            tileBuf: unsafe { allocateZeroed((clamped as u64) * (clamped as u64), stride: 1) },
            maxTileSize: clamped
        )
    }

    /// Releases the reusable scratch buffers and `R8` coverage tile cleanly.
    pub consuming fun release() {
        self.scratch.release()
        if self.tileBuf != 0 {
            unsafe { UnsafeRawBuffer.free(self.tileBuf) }
        }
    }

    /// Returns `true` when the internal coverage tile allocated cleanly.
    pub fun isValid() -> bool { self.tileBuf != 0 }

    private static fun resolveLayerColor(_ layer: VectorLayer, fallbackRGBA: u32, opacityScale: f32) -> u32 {
        let base: u32 = (layer.tintRole == VectorTintRole.customRGBA && (layer.colorRGBA & 255) > 0)
        ? layer.colorRGBA : fallbackRGBA
        let op: f32 = FloatMath.clamp(FloatMath.sanitize(opacityScale, fallback: 1.0), lower: 0.0, upper: 1.0)
        * FloatMath.clamp(FloatMath.sanitize(layer.opacity, fallback: 1.0), lower: 0.0, upper: 1.0)
        let alpha: u32 = FloatMath.roundToInt32(FloatMath.clamp(((base & 255) as f32) * op, lower: 0.0, upper: 255.0)) as u32
        (base & 0xFFFF_FF00) | (alpha & 255)
    }

    private static fun blendOver(_ dst: u32, src: u32, cov: u32) -> u32 {
        let c: u32 = cov & 255
        let srcA: u32 = ((src & 255) * c + 127) / 255
        if srcA == 0 {
            return dst
        }
        if srcA >= 255 {
            return (src & 0xFFFF_FF00) | 255
        }
        let outRed: u32 = Color8.blend(source: (src >> 24) & 255, destination: (dst >> 24) & 255, alpha: srcA)
        let outGreen: u32 = Color8.blend(source: (src >> 16) & 255, destination: (dst >> 16) & 255, alpha: srcA)
        let outBlue: u32 = Color8.blend(source: (src >> 8) & 255, destination: (dst >> 8) & 255, alpha: srcA)
        let outAlpha: u32 = srcA + (((dst & 255) * (255 - srcA) + 127) / 255)
        Color8.pack(red: outRed, green: outGreen, blue: outBlue, alpha: outAlpha > 255 ? 255 : outAlpha)
    }

    private fun clearTile(width: u32, height: u32) spec { effects unsafe } {
        let total: u64 = (width as u64) * (height as u64)
        for i in 0..(total as usize) {
            UnsafeRawBuffer.store<u8>(self.tileBuf, at: i as u64, 0)
        }
    }

    private fun compositeTile(
        tileW: u32, tileH: u32, dstX: i32, dstY: i32, colorRGBA: u32, into fb: Framebuffer
    ) -> u64 spec { effects unsafe } {
        if (colorRGBA & 255) == 0 {
            return 0
        }
        var shaded: u64 = 0
        for row in 0..(tileH as usize) {
            let py: i32 = dstY + (row as i32)
            if py >= 0 && (py as u32) < fb.height {
                let rowOff: u64 = (row as u64) * (tileW as u64)
                for col in 0..(tileW as usize) {
                    let px: i32 = dstX + (col as i32)
                    if px >= 0 && (px as u32) < fb.width {
                        let cov: u32 = UnsafeRawBuffer.load<u8>(self.tileBuf, at: rowOff + (col as u64)) as u32
                        if cov > 0 {
                            let cur: u32 = fb.get(px as u32, py as u32)
                            fb.set(px as u32, py as u32, SymbolRenderer.blendOver(cur, src: colorRGBA, cov: cov))
                            shaded += 1
                        }
                    }
                }
            }
        }
        shaded
    }

    private static fun computeOutlineScale(_ outline: VectorOutline, _ destRect: Rect) -> f32 {
        let m: VectorMetrics = outline.metrics()
        let srcW: f32 = FloatMath.max(m.maxX - m.minX, m.unitsPerEm)
        let srcH: f32 = FloatMath.max(m.maxY - m.minY, m.unitsPerEm)
        FloatMath.max(FloatMath.min(destRect.width, destRect.height), 1.0) / FloatMath.max(FloatMath.max(srcW, srcH), 1.0)
    }

    private fun rasterAndCompositeTrimmed(
        _ outline: VectorOutline, _ layer: VectorLayer, pose: LayerTransitionPose,
        tx: TileTransform, into fb: Framebuffer
    ) -> u64 spec { effects unsafe } {
        let first: u32 = layer.centerlineCount > 0 ? layer.centerlineFirst : layer.firstContour
        let cnt: u32 = layer.centerlineCount > 0 ? layer.centerlineCount : layer.contourCount
        let sw: f32 = layer.strokeWidth > 0.01 ? layer.strokeWidth : 2.0
        var shaded: u64 = 0
        for k in 0..(cnt as usize) {
            let edges: u32 = VectorFlattener.flattenTrimmedCenterline(
                outline, self.scratch, contourIdx: first +% (k as u32),
                trimStart: pose.drawStart, trimEnd: pose.drawEnd, strokeWidth: sw,
                scale: tx.scale, ox: tx.ox, oy: tx.oy
            )
            if edges > 0 {
                self.clearTile(width: tx.tileW, height: tx.tileH)
                VectorRasterizer.rasterizeR8(
                    self.scratch, edgeCount: edges, dstPtr: self.tileBuf,
                    width: tx.tileW, height: tx.tileH, fillRule: VectorFillRule.nonZero
                )
                shaded = shaded +% self.compositeTile(
                    tileW: tx.tileW, tileH: tx.tileH, dstX: tx.dstX, dstY: tx.dstY,
                    colorRGBA: tx.effColor, into: fb
                )
            }
        }
        shaded
    }

    /// Rasterizes one `VectorOutline` layer with an animated `LayerTransitionPose` into `fb`.
    /// Returns the number of pixels shaded.
    pub fun drawLayer(
        _ outline: VectorOutline, layerIdx: u32, pose: LayerTransitionPose,
        destRect: Rect, colorRGBA: u32, into fb: Framebuffer
    ) -> u64 {
        if self.tileBuf == 0 || layerIdx >= outline.layerCount() {
            return 0
        }
        if pose.opacity <= 0.001 || pose.scale <= 0.001 {
            return 0
        }
        let tileW: u32 = FloatMath.clamp(FloatMath.ceil(destRect.width) + 2.0, lower: 1.0, upper: self.maxTileSize as f32) as u32
        let tileH: u32 = FloatMath.clamp(FloatMath.ceil(destRect.height) + 2.0, lower: 1.0, upper: self.maxTileSize as f32) as u32
        let effScale: f32 = SymbolRenderer.computeOutlineScale(outline, destRect) * pose.scale
        let m: VectorMetrics = outline.metrics()
        let srcCX: f32 = (m.minX + m.maxX) * 0.5
        let srcCY: f32 = (m.minY + m.maxY) * 0.5
        let ox: f32 = (tileW as f32) * 0.5 - srcCX * effScale + pose.offsetX
        let oy: f32 = m.yUp
        ? ((tileH as f32) * 0.5 + srcCY * effScale + pose.offsetY)
        : ((tileH as f32) * 0.5 - srcCY * effScale + pose.offsetY)
        let layer: VectorLayer = outline.layer(layerIdx)
        let tx: TileTransform = TileTransform(
            scale: effScale, ox: ox, oy: oy, tileW: tileW, tileH: tileH,
            dstX: FloatMath.roundToInt32(destRect.x) - 1, dstY: FloatMath.roundToInt32(destRect.y) - 1,
            effColor: SymbolRenderer.resolveLayerColor(layer, fallbackRGBA: colorRGBA, opacityScale: pose.opacity)
        )
        let trimmed: bool = pose.drawStart > 0.0001 || pose.drawEnd < 0.9999
        let useStroke: bool = layer.renderRole == VectorRenderRole.stroke
            || layer.renderRole == VectorRenderRole.drawOnCenterline
            || (trimmed && layer.centerlineCount > 0)
        if useStroke {
            return unsafe { self.rasterAndCompositeTrimmed(outline, layer, pose: pose, tx: tx, into: fb) }
        }
        let edges: u32 = unsafe { VectorFlattener.flattenLayer(outline, self.scratch, layerIdx: layerIdx, scale: tx.scale, ox: tx.ox, oy: tx.oy) }
        if edges == 0 {
            return 0
        }
        unsafe { self.clearTile(width: tx.tileW, height: tx.tileH) }
        unsafe { VectorRasterizer.rasterizeR8(
                self.scratch, edgeCount: edges, dstPtr: self.tileBuf,
                width: tx.tileW, height: tx.tileH, fillRule: layer.fillRule
            ) }
        unsafe { self.compositeTile(tileW: tx.tileW, tileH: tx.tileH, dstX: tx.dstX, dstY: tx.dstY, colorRGBA: tx.effColor, into: fb) }
    }

    /// Rasterizes every layer of a static or morphed `VectorOutline` into `fb`.
    pub fun drawOutline(
        _ outline: VectorOutline, destRect: Rect, colorRGBA: u32, opacity: f32 = 1.0, into fb: Framebuffer
    ) -> u64 {
        let restPose: LayerTransitionPose = LayerTransitionPose(
            offsetX: 0.0, offsetY: 0.0, scale: 1.0,
            opacity: FloatMath.clamp(FloatMath.sanitize(opacity, fallback: 1.0), lower: 0.0, upper: 1.0),
            drawStart: 0.0, drawEnd: 1.0, morphWeight: 1.0, isExiting: false
        )
        var shaded: u64 = 0
        for i in 0..(outline.layerCount() as usize) {
            shaded = shaded +% self.drawLayer(
                outline, layerIdx: i as u32, pose: restPose, destRect: destRect, colorRGBA: colorRGBA, into: fb
            )
        }
        shaded
    }

    /// Paints an animated `SymbolTransition` (`Replace`, `MagicReplace`, `DrawOn`, `DrawOff`) between
    /// `fromOutline` and `toOutline` straight onto `fb` with zero heap allocations.
    ///
    /// ```al
    /// let fromO: VectorOutline = VectorOutline(maxPoints: 64, maxContours: 8, maxLayers: 4)
    /// let toO: VectorOutline = VectorOutline(maxPoints: 64, maxContours: 8, maxLayers: 4)
    /// let renderer: SymbolRenderer = SymbolRenderer(maxTileSize: 64)
    /// let fb: Framebuffer = Framebuffer(width: 64, height: 64)
    /// let ok1: bool = SVGImporter.parseString("<svg viewBox=\"0 0 24 24\"><circle id=\"a\" cx=\"12\" cy=\"12\" r=\"8\"/></svg>", into: fromO)
    /// let ok2: bool = SVGImporter.parseString("<svg viewBox=\"0 0 24 24\"><rect id=\"a\" x=\"4\" y=\"4\" width=\"16\" height=\"16\"/></svg>", into: toO)
    /// var tr: SymbolTransition = SymbolTransition(effect: SymbolEffectKind.magicReplace)
    /// let _a: bool = tr.step(deltaTime: 0.12)
    /// let px: u64 = renderer.drawTransition(transition: tr, from: fromO, to: toO, destRect: Rect(x: 8.0, y: 8.0, width: 48.0, height: 48.0), colorRGBA: 0x0A84_FFFF, into: fb)
    /// ok1 && ok2 && px > 50
    /// ```
    pub fun drawTransition(
        transition: SymbolTransition, from fromOutline: VectorOutline, to toOutline: VectorOutline,
        destRect: Rect, colorRGBA: u32, into fb: Framebuffer
    ) -> u64 {
        var shaded: u64 = 0
        if transition.effect == SymbolEffectKind.replace || transition.effect == SymbolEffectKind.magicReplace {
            let fromGroups: u32 = SymbolOutlineBridge.motionGroupCount(fromOutline)
            for i in 0..(fromOutline.layerCount() as usize) {
                let layer: VectorLayer = fromOutline.layer(i as u32)
                let matched: bool = transition.effect == SymbolEffectKind.magicReplace
                    && layer.idHash != 0 && toOutline.findLayerByHash(layer.idHash) != 0xFFFF_FFFF
                if !matched {
                    let exitPose: LayerTransitionPose = transition.evaluateReplaceLayer(
                        groupIndex: layer.motionGroup as u32, groupCount: fromGroups, isExiting: true
                    )
                    shaded = shaded +% self.drawLayer(
                        fromOutline, layerIdx: i as u32, pose: exitPose,
                        destRect: destRect, colorRGBA: colorRGBA, into: fb
                    )
                }
            }
        }
        for j in 0..(toOutline.layerCount() as usize) {
            let inPose: LayerTransitionPose = SymbolOutlineBridge.evaluateIncomingLayer(
                transition: transition, from: fromOutline, to: toOutline, toLayerIdx: j as u32
            )
            shaded = shaded +% self.drawLayer(
                toOutline, layerIdx: j as u32, pose: inPose,
                destRect: destRect, colorRGBA: colorRGBA, into: fb
            )
        }
        shaded
    }

    private static fun clampCoord(_ val: f32, upper: u32) -> u32 {
        FloatMath.clamp(FloatMath.sanitize(val, fallback: 0.0), lower: 0.0, upper: upper as f32) as u32
    }

    /// Rasterizes a live `ShapeMorph` (same-family SDF morph, cross-family field blend, or `smoothMin`
    /// liquid merge/split) directly onto `fb` with analytical `1 px` antialiasing and optional border.
    pub static fun drawShapeMorph(
        _ morph: ShapeMorph, fillRGBA: u32, borderRGBA: u32 = 0, borderWidth: f32 = 0.0,
        pad: f32 = 24.0, into fb: Framebuffer
    ) -> u64 {
        let safePad: f32 = FloatMath.clamp(FloatMath.sanitize(pad, fallback: 24.0), lower: 2.0, upper: 128.0)
        let minX: u32 = SymbolRenderer.clampCoord(FloatMath.min(morph.from.frame.x, morph.to.frame.x) - safePad, upper: fb.width)
        let minY: u32 = SymbolRenderer.clampCoord(FloatMath.min(morph.from.frame.y, morph.to.frame.y) - safePad, upper: fb.height)
        let maxX: u32 = SymbolRenderer.clampCoord(FloatMath.max(morph.from.frame.maxX(), morph.to.frame.maxX()) + safePad, upper: fb.width)
        let maxY: u32 = SymbolRenderer.clampCoord(FloatMath.max(morph.from.frame.maxY(), morph.to.frame.maxY()) + safePad, upper: fb.height)
        let safeBW: f32 = FloatMath.clamp(FloatMath.sanitize(borderWidth, fallback: 0.0), lower: 0.0, upper: 16.0)
        var shaded: u64 = 0
        for y in (minY as usize)..(maxY as usize) {
            let py: f32 = (y as f32) + 0.5
            for x in (minX as usize)..(maxX as usize) {
                let d: f32 = morph.signedDistance(px: (x as f32) + 0.5, py: py)
                if d < 0.75 {
                    let fillCov: u32 = FloatMath.roundToInt32(FloatMath.clamp((0.5 - d) * 255.0, lower: 0.0, upper: 255.0)) as u32
                    if fillCov > 0 {
                        var px: u32 = SymbolRenderer.blendOver(fb.get(x as u32, y as u32), src: fillRGBA, cov: fillCov)
                        if safeBW > 0.05 && (borderRGBA & 255) > 0 && d > (0.0 - safeBW - 0.75) {
                            let inner: f32 = FloatMath.clamp((d + safeBW + 0.5) * 255.0, lower: 0.0, upper: 255.0)
                            let bCov: u32 = ((FloatMath.roundToInt32(inner) as u32) * fillCov + 127) / 255
                            px = SymbolRenderer.blendOver(px, src: borderRGBA, cov: bCov)
                        }
                        fb.set(x as u32, y as u32, px)
                        shaded += 1
                    }
                }
            }
        }
        shaded
    }
}

suite "al.std.ui.motion.symbol_renderer live VectorOutline + ShapeMorph Framebuffer rasterization" {
    test "renders SVG MagicReplace, DrawOn trim progression, and ShapeMorph liquid smin onto Framebuffer" {
        let fromO: VectorOutline = VectorOutline(maxPoints: 64, maxContours: 8, maxLayers: 4)
        let toO: VectorOutline = VectorOutline(maxPoints: 64, maxContours: 8, maxLayers: 4)
        let drawO: VectorOutline = VectorOutline(maxPoints: 64, maxContours: 8, maxLayers: 4)
        let renderer: SymbolRenderer = SymbolRenderer(maxTileSize: 96)
        let fb: Framebuffer = Framebuffer(width: 120, height: 120)
        fb.clear(0x1013_1CFF)
        let ok1: bool = SVGImporter.parseString(
            "<svg viewBox=\"0 0 24 24\"><circle id=\"badge\" cx=\"12\" cy=\"12\" r=\"9\"/></svg>", into: fromO
        )
        let ok2: bool = SVGImporter.parseString(
            "<svg viewBox=\"0 0 24 24\"><rect id=\"badge\" x=\"3\" y=\"3\" width=\"18\" height=\"18\" rx=\"4\"/></svg>", into: toO
        )
        let ok3: bool = SVGImporter.parseString(
            "<svg viewBox=\"0 0 24 24\"><path id=\"stroke\" d=\"M 2 12 L 22 12\" stroke=\"#ffffff\" stroke-width=\"3\" fill=\"none\"/></svg>",
            into: drawO
        )
        var tr: SymbolTransition = SymbolTransition(effect: SymbolEffectKind.magicReplace)
        let _s1: bool = tr.step(deltaTime: 0.14)
        let magicPx: u64 = renderer.drawTransition(
            transition: tr, from: fromO, to: toO,
            destRect: Rect(x: 10.0, y: 10.0, width: 64.0, height: 64.0), colorRGBA: 0x0A84_FFFF, into: fb
        )
        var drawTr: SymbolTransition = SymbolTransition(effect: SymbolEffectKind.drawOn)
        let _d1: bool = drawTr.step(deltaTime: 0.04)
        let earlyDrawPx: u64 = renderer.drawTransition(
            transition: drawTr, from: drawO, to: drawO,
            destRect: Rect(x: 10.0, y: 50.0, width: 80.0, height: 40.0), colorRGBA: 0x30D1_58FF, into: fb
        )
        let _d2: bool = drawTr.step(deltaTime: 0.25)
        let lateDrawPx: u64 = renderer.drawTransition(
            transition: drawTr, from: drawO, to: drawO,
            destRect: Rect(x: 10.0, y: 50.0, width: 80.0, height: 40.0), colorRGBA: 0x30D1_58FF, into: fb
        )
        let a: ShapeDescriptor = ShapeDescriptor.circle(Rect(x: 12.0, y: 20.0, width: 36.0, height: 36.0))
        let b: ShapeDescriptor = ShapeDescriptor.roundedRect(Rect(x: 56.0, y: 20.0, width: 44.0, height: 36.0), radius: 10.0)
        var morph: ShapeMorph = ShapeMorph(from: a, to: b, mode: 2, liquidRadius: 18.0)
        let _m1: bool = morph.step(deltaTime: 0.14)
        let morphPx: u64 = SymbolRenderer.drawShapeMorph(
            morph, fillRGBA: 0x5E5C_E6FF, borderRGBA: 0xFFFF_FF66, borderWidth: 1.5, into: fb
        )
        expect(ok1)
        expect(ok2)
        expect(ok3)
        expect(renderer.isValid())
        expect(magicPx > 400)
        expect(lateDrawPx > earlyDrawPx)
        expect(earlyDrawPx > 0)
        expect(morphPx > 600)
    }
}
