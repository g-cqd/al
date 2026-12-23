/// Ultra-Fast 100% Pure-CPU Optical Material & TrueType Glyph Rasterizer (`al.std.graphics.render.cpu_backdrop`) —
/// 3-zone spatial fast-path (scanline-hoisted fixed-point bilinear interior with zero SDF/float clamps,
/// analytical straight-edge rim normals, and single-eval Apple Continuous corner SDF with radial normal).
///
/// ```al
/// let fb = Framebuffer(width: 32, height: 32)
/// fb.clear(0x2040_80FF)
/// CPUMaterialRenderer.paintMaterialSurface(fb, rect: Rect(x: 4.0, y: 4.0, width: 24.0, height: 24.0), cornerRadius: 6.0, material: SurfaceMaterial.clearGlass(), scale: 1.0)
/// fb.get(1, 1) == 0x2040_80FF
/// ```
proven mod al.std.graphics.render.cpu_backdrop

use al.std.graphics.font.font_raster
use al.std.graphics.render.cpu_blur
use al.std.graphics.render.glass_style
use al.std.graphics.render.material
use al.std.graphics.render.raster
use al.std.graphics.render.render
use al.std.graphics.sdf.sdf
use al.std.graphics.sdf.signed_distance
use al.std.math.float_math
use al.std.math.geometry
use al.std.text.utf8_decoder

private struct SurfacePass {
    let blurBuf: u64
    let fbPix: u64
    let fbW: u64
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
    let stepX256: u32
    let cornerInset: f32
    let rimInset: f32
}

/// Fast pure-CPU optical material compositor & TrueType `FontAtlas` blitter over `Framebuffer`.
pub struct CPUMaterialRenderer: Sendable {
    private static fun sampleBilinearFast(_ buf: u64, w: u32, h: u32, x: f32, y: f32) -> u32 spec { effects unsafe } {
        if w == 0 || h == 0 {
            return 0
        }
        let fx: f32 = FloatMath.clamp(FloatMath.sanitize(x, fallback: 0.0), lower: 0.0, upper: FloatMath.max((w as f32) - 1.001, 0.0))
        let fy: f32 = FloatMath.clamp(FloatMath.sanitize(y, fallback: 0.0), lower: 0.0, upper: FloatMath.max((h as f32) - 1.001, 0.0))
        let x0 = fx as u32
        let y0 = fy as u32
        let x1: u32 = x0 + 1 < w ? x0 + 1 : x0
        let y1: u32 = y0 + 1 < h ? y0 + 1 : y0
        let tx = FloatMath.clamp((fx - (x0 as f32)) * 256.0, lower: 0.0, upper: 256.0) as u32
        let ty = FloatMath.clamp((fy - (y0 as f32)) * 256.0, lower: 0.0, upper: 256.0) as u32
        let bp: *u32 = buf
        let r0: u64 = (y0 as u64) * (w as u64)
        let r1: u64 = (y1 as u64) * (w as u64)
        let c0: u32 = CPUBlur.fastMix(bp[r0 +% (x0 as u64)], bp[r0 +% (x1 as u64)], tx)
        let c1: u32 = CPUBlur.fastMix(bp[r1 +% (x0 as u64)], bp[r1 +% (x1 as u64)], tx)
        CPUBlur.fastMix(c0, c1, ty)
    }

    private static fun addRimLight(_ rgb: u32, rimL: f32) -> u32 {
        if rimL <= 0.002 {
            return rgb
        }
        let add: u32 = CPUBlur.clampU8(rimL * 255.0)
        let r: u32 = ((rgb >> 24) & 255) +% add
        let g: u32 = ((rgb >> 16) & 255) +% add
        let b: u32 = ((rgb >> 8) & 255) +% add
        ((r > 255 ? 255 : r) << 24) | ((g > 255 ? 255 : g) << 16) | ((b > 255 ? 255 : b) << 8) | 255
    }

    private static fun evalCorner(_ px: f32, _ py: f32, hw: f32, hh: f32, r: f32, curve: u32) -> f32 {
        curve == 1 ? CornerSDF.circular(px, py, hw, hh, r) : CornerSDF.appleContinuous(px, py, hw, hh, r)
    }

    private static fun safePixelCoord(_ v: f32, maxV: u32) -> u32 {
        FloatMath.clamp(FloatMath.sanitize(v, fallback: 0.0), lower: 0.0, upper: maxV as f32) as u32
    }

    private static fun cornerDistAndNormal(_ p: SurfacePass, px: f32, py: f32) -> Point2D {
        let afx: f32 = FloatMath.abs(px)
        let afy: f32 = FloatMath.abs(py)
        let qx: f32 = FloatMath.max(afx - (p.hw - p.rad), 0.001)
        let qy: f32 = FloatMath.max(afy - (p.hh - p.rad), 0.001)
        let invQ: f32 = 1.0 / FloatMath.sqrt(qx * qx + qy * qy)
        Point2D(x: (px >= 0.0 ? qx : (0.0 - qx)) * invQ, y: (py >= 0.0 ? qy : (0.0 - qy)) * invQ)
    }

    private static fun writeRimOutput(_ p: SurfacePass, x: usize, y: usize, dist: f32, nx: f32, ny: f32, off: u64, mat: SurfaceMaterial, cg: ClearGlassStyle) spec { effects unsafe } {
        if dist > 2.0 * p.scale {
            return
        }
        var dst: *u32 = p.fbPix
        let dstPx: u32 = dst[off]
        if dist > 0.5 {
            if mat.outlineStrength > 0.01 {
                let ringCov: f32 = FloatMath.clamp(1.0 - (dist - 0.5) / (1.3 * p.scale), lower: 0.0, upper: 1.0) * mat.outlineStrength
                dst[off] = SignedDistance.blend(0x0000_00FF, ringCov, dstPx)
            }
            return
        }
        let depthPt: f32 = FloatMath.max(0.0 - dist, 0.0) / p.scale
        let pullPx: f32 = cg.rimPull(depth: depthPt) * p.scale * 0.35
        let bg: u32 = CPUMaterialRenderer.sampleBilinearFast(p.blurBuf, w: p.bw, h: p.bh, x: ((x as f32) - nx * pullPx) * p.invDown, y: ((y as f32) - ny * pullPx) * p.invDown)
        let luma: f32 = ((((bg >> 24) & 255) as f32) * 0.21 + (((bg >> 16) & 255) as f32) * 0.72 + (((bg >> 8) & 255) as f32) * 0.07) * 0.003_921_6
        let shaded: u32 = CPUMaterialRenderer.addRimLight(bg, rimL: cg.rimLight(depth: depthPt, normalY: ny, backdropLuma: luma))
        let cov: f32 = FloatMath.clamp(0.5 - dist, lower: 0.0, upper: 1.0)
        dst[off] = cov >= 0.995 ? shaded : SignedDistance.blend(shaded, cov, dstPx)
    }

    private static fun shadeRimPixel(_ p: SurfacePass, x: usize, y: usize, px: f32, py: f32, off: u64, mat: SurfaceMaterial, cg: ClearGlassStyle) spec { effects unsafe } {
        let afx: f32 = FloatMath.abs(px)
        let afy: f32 = FloatMath.abs(py)
        let inStraightH: bool = afx <= p.hw - p.cornerInset
        let inStraightV: bool = afy <= p.hh - p.cornerInset
        if inStraightH && !inStraightV {
            CPUMaterialRenderer.writeRimOutput(p, x: x, y: y, dist: afy - p.hh, nx: 0.0, ny: py >= 0.0 ? 1.0 : -1.0, off: off, mat: mat, cg: cg)
            return
        }
        if inStraightV && !inStraightH {
            CPUMaterialRenderer.writeRimOutput(p, x: x, y: y, dist: afx - p.hw, nx: px >= 0.0 ? 1.0 : -1.0, ny: 0.0, off: off, mat: mat, cg: cg)
            return
        }
        let dist: f32 = CPUMaterialRenderer.evalCorner(px, py, hw: p.hw, hh: p.hh, r: p.rad, curve: p.curve)
        let nrm: Point2D = CPUMaterialRenderer.cornerDistAndNormal(p, px: px, py: py)
        CPUMaterialRenderer.writeRimOutput(p, x: x, y: y, dist: dist, nx: nrm.x, ny: nrm.y, off: off, mat: mat, cg: cg)
    }

    private static fun fillInteriorSpan(_ p: SurfacePass, rowBase: u64, xStart: usize, xEnd: usize, r0: u64, r1: u64, ty: u32) spec { effects unsafe } {
        let blur: *u32 = p.blurBuf
        var dst: *u32 = p.fbPix
        let maxBX: u32 = p.bw > 1 ? (p.bw - 1) : 0
        var fx256: u32 = (xStart as u32) *% p.stepX256
        for x in xStart..xEnd {
            let x0: u32 = fx256 >> 8
            let cx0: u32 = x0 < maxBX ? x0 : maxBX
            let cx1: u32 = cx0 < maxBX ? (cx0 +% 1) : maxBX
            let tx: u32 = fx256 & 255
            let c0: u32 = CPUBlur.fastMix(blur[r0 +% (cx0 as u64)], blur[r0 +% (cx1 as u64)], tx)
            let c1: u32 = CPUBlur.fastMix(blur[r1 +% (cx0 as u64)], blur[r1 +% (cx1 as u64)], tx)
            dst[rowBase +% ((p.rx0 +% (x as u32)) as u64)] = CPUBlur.fastMix(c0, c1, ty)
            fx256 +%= p.stepX256
        }
    }

    private static fun compositeSurfaceRow(_ p: SurfacePass, y: usize, mat: SurfaceMaterial, cg: ClearGlassStyle) spec { effects unsafe } {
        let gy: u32 = p.ry0 +% (y as u32)
        let py: f32 = (gy as f32) + 0.5 - p.cy
        let rowBase: u64 = (gy as u64) *% p.fbW
        let inCoreY: bool = FloatMath.abs(py) < p.hh - p.rimInset
        if !inCoreY || p.hw <= p.rimInset {
            for x in 0..(p.rw as usize) {
                let gx: u32 = p.rx0 +% (x as u32)
                CPUMaterialRenderer.shadeRimPixel(p, x: x, y: y, px: (gx as f32) + 0.5 - p.cx, py: py, off: rowBase +% (gx as u64), mat: mat, cg: cg)
            }
            return
        }
        let leftEndF: f32 = (p.cx - (p.hw - p.rimInset)) - (p.rx0 as f32)
        let rightStartF: f32 = (p.cx + (p.hw - p.rimInset)) - (p.rx0 as f32)
        let xCore0 = FloatMath.clamp(FloatMath.ceil(leftEndF), lower: 0.0, upper: p.rw as f32) as usize
        let xCore1 = FloatMath.clamp(FloatMath.floor(rightStartF), lower: xCore0 as f32, upper: p.rw as f32) as usize
        for x in 0..xCore0 {
            let gx: u32 = p.rx0 +% (x as u32)
            CPUMaterialRenderer.shadeRimPixel(p, x: x, y: y, px: (gx as f32) + 0.5 - p.cx, py: py, off: rowBase +% (gx as u64), mat: mat, cg: cg)
        }
        let fy: f32 = FloatMath.clamp((y as f32) * p.invDown, lower: 0.0, upper: FloatMath.max((p.bh as f32) - 1.001, 0.0))
        let y0 = fy as u32
        let y1: u32 = y0 + 1 < p.bh ? (y0 + 1) : y0
        let ty = FloatMath.clamp((fy - (y0 as f32)) * 256.0, lower: 0.0, upper: 256.0) as u32
        CPUMaterialRenderer.fillInteriorSpan(p, rowBase: rowBase, xStart: xCore0, xEnd: xCore1, r0: (y0 as u64) * (p.bw as u64), r1: (y1 as u64) * (p.bw as u64), ty: ty)
        for x in xCore1..(p.rw as usize) {
            let gx: u32 = p.rx0 +% (x as u32)
            CPUMaterialRenderer.shadeRimPixel(p, x: x, y: y, px: (gx as f32) + 0.5 - p.cx, py: py, off: rowBase +% (gx as u64), mat: mat, cg: cg)
        }
    }

    private static fun downsampleRegion(_ fb: Framebuffer, aBuf: u64, rx0: u32, ry0: u32, bw: u32, bh: u32, down: u32) spec { effects unsafe } {
        let fbPix: *u32 = fb.rawPixels()
        var dst: *u32 = aBuf
        let fbW = fb.width as u64
        for y in 0..(bh as usize) {
            let sy: u32 = ry0 +% (y as u32) *% down
            let cy: u32 = sy < fb.height ? sy : (fb.height - 1)
            let srcRow: u64 = (cy as u64) *% fbW
            let dstRow: u64 = (y as u64) *% (bw as u64)
            for x in 0..(bw as usize) {
                let sx: u32 = rx0 +% (x as u32) *% down
                let cx: u32 = sx < fb.width ? sx : (fb.width - 1)
                dst[dstRow +% (x as u64)] = fbPix[srcRow +% (cx as u64)]
            }
        }
    }

    /// Renders a fast 3-zone optical material surface directly into CPU `fb` (ZERO GPU).
    pub static fun paintMaterialSurface(
        _ fb: Framebuffer, rect: Rect, cornerRadius: f32, material: SurfaceMaterial,
        scale: f32 = 1.0, cornerCurve: u32 = 0
    ) {
        if fb.width == 0 || fb.height == 0 || rect.width <= 0.0 || rect.height <= 0.0 {
            return
        }
        let s: f32 = FloatMath.clamp(FloatMath.sanitize(scale, fallback: 1.0), lower: 1.0, upper: 8.0)
        let rx0: u32 = CPUMaterialRenderer.safePixelCoord(FloatMath.floor((rect.x - 3.0) * s), maxV: fb.width - 1)
        let ry0: u32 = CPUMaterialRenderer.safePixelCoord(FloatMath.floor((rect.y - 3.0) * s), maxV: fb.height - 1)
        let rx1: u32 = CPUMaterialRenderer.safePixelCoord(FloatMath.ceil((rect.maxX() + 3.0) * s), maxV: fb.width)
        let ry1: u32 = CPUMaterialRenderer.safePixelCoord(FloatMath.ceil((rect.maxY() + 3.0) * s), maxV: fb.height)
        if rx1 <= rx0 + 2 || ry1 <= ry0 + 2 {
            return
        }
        let rw: u32 = rx1 - rx0
        let rh: u32 = ry1 - ry0
        let down: u32 = material.blurRadius >= 6.0 ? 4 : (material.blurRadius >= 2.0 ? 2 : 1)
        let bw: u32 = (rw +% down -% 1) / down
        let bh: u32 = (rh +% down -% 1) / down
        let aBuf: u64 = unsafe { allocateZeroed((bw as u64) * (bh as u64), stride: 4) }
        let bBuf: u64 = unsafe { allocateZeroed((bw as u64) * (bh as u64), stride: 4) }
        defer {
            unsafe { UnsafeRawBuffer.free(aBuf) }
            unsafe { UnsafeRawBuffer.free(bBuf) }
        }
        unsafe { CPUMaterialRenderer.downsampleRegion(fb, aBuf: aBuf, rx0: rx0, ry0: ry0, bw: bw, bh: bh, down: down) }
        let radDown: i32 = FloatMath.roundToInt32(FloatMath.clamp((material.blurRadius * s * 0.5) / (down as f32), lower: 0.0, upper: 12.0))
        if radDown >= 1 {
            unsafe {
                var aPtr: *u32 = aBuf
                var bPtr: *u32 = bBuf
                CPUBlur.boxBlurHPixels(aPtr, &bPtr, w: bw, h: bh, rad: radDown)
                CPUBlur.boxBlurVPixels(bPtr, &aPtr, w: bw, h: bh, rad: radDown)
            }
        }
        unsafe {
            var aPre: *u32 = aBuf
            CPUBlur.preShadePixels(&aPre, count: ((bw as u64) *% (bh as u64)) as usize, mat: material)
        }
        let cg = ClearGlassStyle(
            blurRadius: material.blurRadius, rimDepth: material.rimDepth, rimHeight: material.rimHeight,
            lift: material.veilLift, liftFalloff: 0.83, rimEdgeStrength: material.rimLightStrength,
            rimEdgeFalloff: 1.2, rimTailStrength: material.rimLightStrength * 0.42, rimTailFalloff: 3.4,
            rimBackdropGain: 1.35, outlineStrength: material.outlineStrength, outlineReach: 1.2
        )
        let cornerIn: f32 = cornerRadius * s * 1.53 + 2.0
        let pass = SurfacePass(
            blurBuf: aBuf, fbPix: fb.rawPixels(), fbW: fb.width as u64, bw: bw, bh: bh, rx0: rx0, ry0: ry0, rw: rw, rh: rh,
            cx: (rect.x + rect.width * 0.5) * s, cy: (rect.y + rect.height * 0.5) * s,
            hw: rect.width * 0.5 * s, hh: rect.height * 0.5 * s, rad: cornerRadius * s,
            scale: s, curve: cornerCurve, invDown: 1.0 / (down as f32), stepX256: 256 / down,
            cornerInset: cornerIn, rimInset: FloatMath.max(FloatMath.max(material.rimHeight, 12.0) * s + 1.0, cornerIn)
        )
        for y in 0..(rh as usize) {
            unsafe { CPUMaterialRenderer.compositeSurfaceRow(pass, y: y, mat: material, cg: cg) }
        }
    }

    private static fun blitGlyphR8(_ fb: Framebuffer, atlasPix: u64, aw: u32, g: BakedGlyph, dx0: i32, dy0: i32, rgba: u32) spec { effects unsafe } {
        var fbPix: *u32 = fb.rawPixels()
        let atlas: *u8 = atlasPix
        let fbW = fb.width as u64
        for row in 0..(g.pixelHeight as usize) {
            let fy: i32 = dy0 + (row as i32)
            if fy < 0 || fy >= (fb.height as i32) {
                continue
            }
            let srcRow: u64 = ((g.atlasY +% (row as u32)) as u64) * (aw as u64) +% (g.atlasX as u64)
            let dstRow: u64 = (fy as u64) *% fbW
            for col in 0..(g.pixelWidth as usize) {
                let fx: i32 = dx0 + (col as i32)
                if fx < 0 || fx >= (fb.width as i32) {
                    continue
                }
                let a8 = atlas[srcRow +% (col as u64)] as u32
                if a8 > 0 {
                    let off: u64 = dstRow +% (fx as u64)
                    fbPix[off] = SignedDistance.blend(rgba, (a8 as f32) / 255.0, fbPix[off])
                }
            }
        }
    }

    /// Blits crisp `FontAtlas` `R8` TrueType UTF-8 text directly into CPU `fb` (1:1 Retina, GPOS kerning, ZERO GPU).
    pub static fun drawText(
        _ fb: Framebuffer, _ atlas: FontAtlas, _ text: Str,
        x: f32, baselineY: f32, fontSize: f32, rgba: u32, scale: f32 = 2.0, fontSlot: u32 = 0
    ) -> f32 {
        let s: f32 = FloatMath.clamp(FloatMath.sanitize(scale, fallback: 1.0), lower: 1.0, upper: 8.0)
        let px = FloatMath.clamp(FloatMath.floor(fontSize * s + 0.5), lower: 8.0, upper: 256.0) as u32
        let invS: f32 = 1.0 / s
        let hdr: u64 = unsafe { atlas.headerAddress() }
        let atlasPix: u64 = unsafe { atlas.rawPixels() }
        let src = text as *u8
        var buf = Span<u8>(capacity: 256)
        var n: usize = 0
        for i in 0..256 {
            let b: u8 = unsafe { src[i] }
            if b == 0 {
                break
            }
            buf[i] = b
            n = i + 1
        }
        var pos: usize = 0
        var prevCP: u32 = 0
        var penX: f32 = x
        for pos < n limit 256 {
            let sc: UTF8Scalar = UTF8Decoder.nextSpan(buf, at: pos)
            if sc.byteLength == 0 {
                break
            }
            if prevCP != 0 {
                penX += unsafe { FontAtlasStore.kerningPoints(hdr, leftCP: prevCP, rightCP: sc.codePoint, fontSize: fontSize, fontSlot: fontSlot) }
            }
            let g: BakedGlyph = atlas.glyph(codePoint: sc.codePoint, pixelSize: px, fontSlot: fontSlot)
            if g.pixelWidth > 0 && g.pixelHeight > 0 {
                unsafe { CPUMaterialRenderer.blitGlyphR8(
                        fb, atlasPix: atlasPix, aw: atlas.width, g: g,
                        dx0: FloatMath.roundToInt32(penX * s + g.bearingX),
                        dy0: FloatMath.roundToInt32(baselineY * s - g.bearingY), rgba: rgba
                    ) }
            }
            penX = penX + g.advance * invS
            prevCP = sc.codePoint
            pos += sc.byteLength as usize
        }
        penX - x
    }
}

suite "CPUMaterialRenderer 3-Zone Optical Glass Compositing" {
    test "composites clearGlass material over solid backdrop without corrupting outside pixels" {
        let fb = Framebuffer(width: 48, height: 48)
        fb.clear(0x2040_80FF)
        CPUMaterialRenderer.paintMaterialSurface(
            fb,
            rect: Rect(x: 8.0, y: 8.0, width: 32.0, height: 32.0),
            cornerRadius: 8.0,
            material: SurfaceMaterial.clearGlass(),
            scale: 1.0
        )
        let outside: u32 = fb.get(1, 1)
        let center: u32 = fb.get(24, 24)
        expect(outside == 0x2040_80FF)
        expect(center != 0 && (center & 0xFF) == 0xFF)
    }
}
