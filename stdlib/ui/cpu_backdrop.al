/// 100% Pure-CPU Fast Downsampled Optical Material & TrueType Glyph Rasterizer (`al.std.ui.cpu_backdrop`) —
/// sidesteps slow full-res multi-pass blur via 1/4-scale (1/16 pixel count!) separable box blur + smooth
/// bilinear upsampling, circular-arc rim refraction pull, directional specular rim light, and crisp `R8` glyphs.
mod al.std.ui.cpu_backdrop

use al.std.ui.float_math
use al.std.ui.font_raster
use al.std.ui.geometry
use al.std.ui.material
use al.std.ui.raster
use al.std.ui.render
use al.std.ui.sdf
use al.std.ui.text_layout

private struct SurfacePass {
    let blurBuf: u64
    let bw: u32
    let bh: u32
    let rx0: u32
    let ry0: u32
    let rw: u32
    let rh: u32
    let cx: f32
    let cy: f32
    let hw: f32
    let hh: f32
    let rad: f32
    let scale: f32
    let curve: u32
    let invDown: f32
}

/// Fast pure-CPU optical material compositor & TrueType `FontAtlas` blitter over `Framebuffer`.
pub struct CPUMaterialRenderer {
    private fun clampU8(_ v: f32) -> u32 {
        let i: i32 = FloatMath.roundToInt32(FloatMath.clamp(v, lower: 0.0, upper: 255.0))
        (i < 0 ? 0 : (i > 255 ? 255 : i)) as u32
    }

    private fun boxBlurH(_ src: u64, _ dst: u64, w: u32, h: u32, rad: i32) spec { effects unsafe } {
        let invSpan: f32 = 1.0 / ((rad * 2 + 1) as f32)
        let maxX: i32 = (w as i32) - 1
        for y in 0..(h as usize) {
            let rowOff: u64 = (y as u64) * (w as u64)
            var sR: i32 = 0
            var sG: i32 = 0
            var sB: i32 = 0
            var k: i32 = 0 - rad
            for k <= rad limit 64 {
                let p: u32 = UnsafeRawBuffer.load<u32>(src, at: rowOff +% ((k < 0 ? 0 : (k > maxX ? maxX : k)) as u64))
                sR = sR +% (((p >> 24) & 255) as i32)
                sG = sG +% (((p >> 16) & 255) as i32)
                sB = sB +% (((p >> 8) & 255) as i32)
                k = k +% 1
            }
            for x in 0..(w as usize) {
                let out: u32 = ((CPUMaterialRenderer.clampU8((sR as f32) * invSpan)) << 24)
                    | ((CPUMaterialRenderer.clampU8((sG as f32) * invSpan)) << 16)
                    | ((CPUMaterialRenderer.clampU8((sB as f32) * invSpan)) << 8) | 255
                UnsafeRawBuffer.store<u32>(dst, at: rowOff +% (x as u64), out)
                let pRem: u32 = UnsafeRawBuffer.load<u32>(src, at: rowOff +% (((x as i32) - rad < 0 ? 0 : (x as i32) - rad) as u64))
                let addX: i32 = (x as i32) + rad + 1
                let pAdd: u32 = UnsafeRawBuffer.load<u32>(src, at: rowOff +% ((addX > maxX ? maxX : addX) as u64))
                sR = sR +% (((pAdd >> 24) & 255) as i32) -% (((pRem >> 24) & 255) as i32)
                sG = sG +% (((pAdd >> 16) & 255) as i32) -% (((pRem >> 16) & 255) as i32)
                sB = sB +% (((pAdd >> 8) & 255) as i32) -% (((pRem >> 8) & 255) as i32)
            }
        }
    }

    private fun boxBlurV(_ src: u64, _ dst: u64, w: u32, h: u32, rad: i32) spec { effects unsafe } {
        let invSpan: f32 = 1.0 / ((rad * 2 + 1) as f32)
        let maxY: i32 = (h as i32) - 1
        for x in 0..(w as usize) {
            var sR: i32 = 0
            var sG: i32 = 0
            var sB: i32 = 0
            var k: i32 = 0 - rad
            for k <= rad limit 64 {
                let cy: i32 = k < 0 ? 0 : (k > maxY ? maxY : k)
                let p: u32 = UnsafeRawBuffer.load<u32>(src, at: (cy as u64) * (w as u64) +% (x as u64))
                sR = sR +% (((p >> 24) & 255) as i32)
                sG = sG +% (((p >> 16) & 255) as i32)
                sB = sB +% (((p >> 8) & 255) as i32)
                k = k +% 1
            }
            for y in 0..(h as usize) {
                let out: u32 = ((CPUMaterialRenderer.clampU8((sR as f32) * invSpan)) << 24)
                    | ((CPUMaterialRenderer.clampU8((sG as f32) * invSpan)) << 16)
                    | ((CPUMaterialRenderer.clampU8((sB as f32) * invSpan)) << 8) | 255
                UnsafeRawBuffer.store<u32>(dst, at: (y as u64) * (w as u64) +% (x as u64), out)
                let pRem: u32 = UnsafeRawBuffer.load<u32>(src, at: (((y as i32) - rad < 0 ? 0 : (y as i32) - rad) as u64) * (w as u64) +% (x as u64))
                let addY: i32 = (y as i32) + rad + 1
                let pAdd: u32 = UnsafeRawBuffer.load<u32>(src, at: ((addY > maxY ? maxY : addY) as u64) * (w as u64) +% (x as u64))
                sR = sR +% (((pAdd >> 24) & 255) as i32) -% (((pRem >> 24) & 255) as i32)
                sG = sG +% (((pAdd >> 16) & 255) as i32) -% (((pRem >> 16) & 255) as i32)
                sB = sB +% (((pAdd >> 8) & 255) as i32) -% (((pRem >> 8) & 255) as i32)
            }
        }
    }

    private fun sampleBilinear(_ buf: u64, w: u32, h: u32, x: f32, y: f32) -> u32 spec { effects unsafe } {
        let fx: f32 = FloatMath.clamp(x, lower: 0.0, upper: (w as f32) - 1.001)
        let fy: f32 = FloatMath.clamp(y, lower: 0.0, upper: (h as f32) - 1.001)
        let x0: u32 = FloatMath.floor(fx) as u32
        let y0: u32 = FloatMath.floor(fy) as u32
        let x1: u32 = x0 + 1 < w ? x0 + 1 : x0
        let y1: u32 = y0 + 1 < h ? y0 + 1 : y0
        let tx: f32 = fx - (x0 as f32)
        let ty: f32 = fy - (y0 as f32)
        let r0: u64 = (y0 as u64) * (w as u64)
        let r1: u64 = (y1 as u64) * (w as u64)
        let c0: u32 = SignedDistance.mixColor(UnsafeRawBuffer.load<u32>(buf, at: r0 +% (x0 as u64)), UnsafeRawBuffer.load<u32>(buf, at: r0 +% (x1 as u64)), tx)
        let c1: u32 = SignedDistance.mixColor(UnsafeRawBuffer.load<u32>(buf, at: r1 +% (x0 as u64)), UnsafeRawBuffer.load<u32>(buf, at: r1 +% (x1 as u64)), tx)
        SignedDistance.mixColor(c0, c1, ty)
    }

    private fun shadeGlassPixel(bg: u32, mat: SurfaceMaterial, cg: ClearGlassStyle, depth: f32, ny: f32) -> u32 {
        var r: f32 = (((bg >> 24) & 255) as f32) / 255.0
        var g: f32 = (((bg >> 16) & 255) as f32) / 255.0
        var b: f32 = (((bg >> 8) & 255) as f32) / 255.0
        let luma: f32 = 0.2126 * r + 0.7152 * g + 0.0722 * b
        r = FloatMath.clamp(luma + (r - luma) * mat.saturation, lower: 0.0, upper: 1.0)
        g = FloatMath.clamp(luma + (g - luma) * mat.saturation, lower: 0.0, upper: 1.0)
        b = FloatMath.clamp(luma + (b - luma) * mat.saturation, lower: 0.0, upper: 1.0)
        let veil: f32 = mat.veilLift * (1.0 - 0.72 * luma)
        r = FloatMath.clamp(r + veil, lower: 0.0, upper: 1.0)
        g = FloatMath.clamp(g + veil, lower: 0.0, upper: 1.0)
        b = FloatMath.clamp(b + veil, lower: 0.0, upper: 1.0)
        let ta: f32 = ((mat.tintRGBA & 255) as f32) / 255.0
        if ta > 0.001 {
            r = r * (1.0 - ta) + ((((mat.tintRGBA >> 24) & 255) as f32) / 255.0) * ta
            g = g * (1.0 - ta) + ((((mat.tintRGBA >> 16) & 255) as f32) / 255.0) * ta
            b = b * (1.0 - ta) + ((((mat.tintRGBA >> 8) & 255) as f32) / 255.0) * ta
        }
        let rimL: f32 = cg.rimLight(depth: depth, normalY: ny, backdropLuma: luma)
        ((CPUMaterialRenderer.clampU8((r + rimL) * 255.0)) << 24)
            | ((CPUMaterialRenderer.clampU8((g + rimL) * 255.0)) << 16)
            | ((CPUMaterialRenderer.clampU8((b + rimL) * 255.0)) << 8) | 255
    }

    private fun evalCorner(_ px: f32, _ py: f32, hw: f32, hh: f32, r: f32, curve: u32) -> f32 {
        curve == 1 ? CornerSDF.circular(px, py, hw, hh, r) : CornerSDF.appleContinuous(px, py, hw, hh, r)
    }

    private fun clampCoord(_ v: i32, maxV: i32) -> u32 { (v < 0 ? 0 : (v > maxV ? maxV : v)) as u32 }

    private fun compositeSurfaceRow(_ fb: Framebuffer, _ p: SurfacePass, y: usize, mat: SurfaceMaterial, cg: ClearGlassStyle) spec { effects unsafe } {
        let gy: u32 = p.ry0 +% (y as u32)
        let py: f32 = (gy as f32) + 0.5 - p.cy
        for x in 0..(p.rw as usize) {
            let gx: u32 = p.rx0 +% (x as u32)
            let px: f32 = (gx as f32) + 0.5 - p.cx
            let dist: f32 = CPUMaterialRenderer.evalCorner(px, py, hw: p.hw, hh: p.hh, r: p.rad, curve: p.curve)
            if dist > 2.2 * p.scale { continue }
            let dstPx: u32 = fb.get(gx, gy)
            if dist > 0.5 {
                if mat.outlineStrength > 0.01 {
                    let ringCov: f32 = FloatMath.clamp(1.0 - (dist - 0.5) / (1.3 * p.scale), lower: 0.0, upper: 1.0) * mat.outlineStrength
                    fb.set(gx, gy, SignedDistance.blend(0x0000_00FF, ringCov, dstPx))
                }
                continue
            }
            let depthPt: f32 = FloatMath.max(0.0 - dist, 0.0) / p.scale
            let dX: f32 = CPUMaterialRenderer.evalCorner(px + 1.0, py, hw: p.hw, hh: p.hh, r: p.rad, curve: p.curve) - dist
            let dY: f32 = CPUMaterialRenderer.evalCorner(px, py + 1.0, hw: p.hw, hh: p.hh, r: p.rad, curve: p.curve) - dist
            let nLen: f32 = FloatMath.max(FloatMath.sqrt(dX * dX + dY * dY), 0.001)
            let pullPx: f32 = cg.rimPull(depth: depthPt) * p.scale * 0.35
            let sx: f32 = ((x as f32) - (dX / nLen) * pullPx) * p.invDown
            let sy: f32 = ((y as f32) - (dY / nLen) * pullPx) * p.invDown
            let bg: u32 = CPUMaterialRenderer.sampleBilinear(p.blurBuf, w: p.bw, h: p.bh, x: sx, y: sy)
            let shaded: u32 = CPUMaterialRenderer.shadeGlassPixel(bg: bg, mat: mat, cg: cg, depth: depthPt, ny: dY / nLen)
            fb.set(gx, gy, SignedDistance.blend(shaded, FloatMath.clamp(0.5 - dist, lower: 0.0, upper: 1.0), dstPx))
        }
    }

    /// Renders a fast 1/4-scale downsampled optical material surface directly into CPU `fb` (16x faster blur, ZERO GPU!).
    pub fun paintMaterialSurface(
        _ fb: Framebuffer, rect: Rect, cornerRadius: f32, material: SurfaceMaterial,
        scale: f32 = 1.0, cornerCurve: u32 = 0
    ) {
        let s: f32 = FloatMath.max(scale, 1.0)
        let rx0: u32 = CPUMaterialRenderer.clampCoord(FloatMath.floor((rect.x - 3.0) * s) as i32, maxV: (fb.width as i32) - 1)
        let ry0: u32 = CPUMaterialRenderer.clampCoord(FloatMath.floor((rect.y - 3.0) * s) as i32, maxV: (fb.height as i32) - 1)
        let rx1: u32 = CPUMaterialRenderer.clampCoord(FloatMath.ceil((rect.maxX() + 3.0) * s) as i32, maxV: fb.width as i32)
        let ry1: u32 = CPUMaterialRenderer.clampCoord(FloatMath.ceil((rect.maxY() + 3.0) * s) as i32, maxV: fb.height as i32)
        if rx1 <= rx0 + 2 || ry1 <= ry0 + 2 { return }
        let rw: u32 = rx1 - rx0
        let rh: u32 = ry1 - ry0
        let down: u32 = material.blurRadius >= 6.0 ? 4 : (material.blurRadius >= 2.0 ? 2 : 1)
        let bw: u32 = (rw +% down -% 1) / down
        let bh: u32 = (rh +% down -% 1) / down
        let aBuf: u64 = allocateZeroed((bw as u64) * (bh as u64), stride: 4)
        let bBuf: u64 = allocateZeroed((bw as u64) * (bh as u64), stride: 4)
        defer {
            UnsafeRawBuffer.free(aBuf)
            UnsafeRawBuffer.free(bBuf)
        }
        for y in 0..(bh as usize) {
            let sy: u32 = ry0 +% (y as u32) *% down
            let cy: u32 = sy < fb.height ? sy : (fb.height - 1)
            for x in 0..(bw as usize) {
                let sx: u32 = rx0 +% (x as u32) *% down
                let cx: u32 = sx < fb.width ? sx : (fb.width - 1)
                UnsafeRawBuffer.store<u32>(aBuf, at: (y as u64) * (bw as u64) +% (x as u64), fb.get(cx, cy))
            }
        }
        let radDown: i32 = FloatMath.roundToInt32(FloatMath.clamp((material.blurRadius * s * 0.5) / (down as f32), lower: 0.0, upper: 12.0))
        if radDown >= 1 {
            CPUMaterialRenderer.boxBlurH(aBuf, bBuf, w: bw, h: bh, rad: radDown)
            CPUMaterialRenderer.boxBlurV(bBuf, aBuf, w: bw, h: bh, rad: radDown)
        }
        let cg: ClearGlassStyle = ClearGlassStyle(
            blurRadius: material.blurRadius, rimDepth: material.rimDepth, rimHeight: material.rimHeight,
            lift: material.veilLift, liftFalloff: 0.83, rimEdgeStrength: material.rimLightStrength,
            rimEdgeFalloff: 1.2, rimTailStrength: material.rimLightStrength * 0.42, rimTailFalloff: 3.4,
            rimBackdropGain: 1.35, outlineStrength: material.outlineStrength, outlineReach: 1.2
        )
        let pass: SurfacePass = SurfacePass(
            blurBuf: aBuf, bw: bw, bh: bh, rx0: rx0, ry0: ry0, rw: rw, rh: rh,
            cx: (rect.x + rect.width * 0.5) * s, cy: (rect.y + rect.height * 0.5) * s,
            hw: rect.width * 0.5 * s, hh: rect.height * 0.5 * s, rad: cornerRadius * s,
            scale: s, curve: cornerCurve, invDown: 1.0 / (down as f32)
        )
        for y in 0..(rh as usize) { CPUMaterialRenderer.compositeSurfaceRow(fb, pass, y: y, mat: material, cg: cg) }
    }

    private fun blitGlyphR8(_ fb: Framebuffer, atlasPix: u64, aw: u32, g: BakedGlyph, dx0: i32, dy0: i32, rgba: u32) spec { effects unsafe } {
        for row in 0..(g.pixelHeight as usize) {
            let fy: i32 = dy0 + (row as i32)
            if fy < 0 || fy >= (fb.height as i32) { continue }
            let srcRow: u64 = ((g.atlasY +% (row as u32)) as u64) * (aw as u64) +% (g.atlasX as u64)
            for col in 0..(g.pixelWidth as usize) {
                let fx: i32 = dx0 + (col as i32)
                if fx < 0 || fx >= (fb.width as i32) { continue }
                let a8: u32 = UnsafeRawBuffer.load<u8>(atlasPix, at: srcRow +% (col as u64)) as u32
                if a8 > 0 { fb.set(fx as u32, fy as u32, SignedDistance.blend(rgba, (a8 as f32) / 255.0, fb.get(fx as u32, fy as u32))) }
            }
        }
    }

    /// Blits crisp `FontAtlas` `R8` TrueType UTF-8 text directly into CPU `fb` (1:1 Retina, GPOS kerning, ZERO GPU!).
    pub fun drawText(
        _ fb: Framebuffer, _ atlas: FontAtlas, _ text: Str,
        x: f32, baselineY: f32, fontSize: f32, rgba: u32, scale: f32 = 2.0, fontSlot: u32 = 0
    ) -> f32 {
        let s: f32 = FloatMath.max(scale, 1.0)
        let px: u32 = FloatMath.clamp(FloatMath.floor(fontSize * s + 0.5), lower: 8.0, upper: 256.0) as u32
        let invS: f32 = 1.0 / s
        let hdr: u64 = atlas.headerAddress()
        let atlasPix: u64 = atlas.rawPixels()
        var buf = Span<u8>(capacity: 256)
        var n: usize = 0
        for i in 0..256 {
            let b: u8 = UnsafeRawBuffer.stringByte(text, at: i as u64)
            if b == 0 { break }
            buf[i] = b
            n = i + 1
        }
        var pos: usize = 0
        var prevCP: u32 = 0
        var penX: f32 = x
        for pos < n limit 256 {
            let sc: UTF8Scalar = UTF8Decoder.nextSpan(buf, at: pos)
            if sc.byteLength == 0 { break }
            if prevCP != 0 {
                penX = penX + FontAtlasStore.kerningPoints(hdr, leftCP: prevCP, rightCP: sc.codePoint, fontSize: fontSize, fontSlot: fontSlot)
            }
            let g: BakedGlyph = atlas.glyph(codePoint: sc.codePoint, pixelSize: px, fontSlot: fontSlot)
            if g.pixelWidth > 0 && g.pixelHeight > 0 {
                CPUMaterialRenderer.blitGlyphR8(
                    fb, atlasPix: atlasPix, aw: atlas.width, g: g,
                    dx0: FloatMath.roundToInt32(penX * s + g.bearingX),
                    dy0: FloatMath.roundToInt32(baselineY * s - g.bearingY), rgba: rgba
                )
            }
            penX = penX + g.advance * invS
            prevCP = sc.codePoint
            pos += sc.byteLength as usize
        }
        penX - x
    }
}
