/// Analytical exact-pixel-area scanline glyph rasterizer (`al.std.ui.font_raster`)
/// and dynamic on-demand Retina `R8` `FontAtlas` (`FontAtlas`, `FontAtlasStore`).
mod al.std.ui.font_raster

use al.std.ui.float_math
use al.std.ui.font
use al.std.ui.font_gpos
use al.std.ui.font_io
use al.std.ui.font_outline
use al.std.ui.geometry
use al.std.ui.render

/// Analytical non-zero winding scanline area-coverage rasterizer (outputs crisp `R8` coverage bytes).
pub struct TrueTypeRasterizer {
    private fun addPixelArea(_ scanBuf: u64, col: u64, area: f32, signedDy: f32)
    spec { effects unsafe } {
        let a0: f32 = UnsafeRawBuffer.load<f32>(scanBuf, at: col * 2)
        let a1: f32 = UnsafeRawBuffer.load<f32>(scanBuf, at: col * 2 + 1)
        UnsafeRawBuffer.store<f32>(scanBuf, at: col * 2, a0 + area)
        UnsafeRawBuffer.store<f32>(scanBuf, at: col * 2 + 1, a1 + (signedDy - area))
    }

    private fun accumulateSpan(_ scanBuf: u64, ix0: i32, ix1: i32, xLeft: f32, xRight: f32, signedDy: f32)
    spec { effects unsafe } {
        if ix0 == ix1 {
            let rf: f32 = FloatMath.clamp(((ix0 as f32) + 1.0) - (xLeft + xRight) * 0.5, lower: 0.0, upper: 1.0)
            TrueTypeRasterizer.addPixelArea(scanBuf, col: ix0 as u64, area: signedDy * rf, signedDy: signedDy)
            return
        }
        let xSpan: f32 = xRight - xLeft
        var col: i32 = ix0
        for col <= ix1 limit 512 {
            let pL: f32 = FloatMath.max(xLeft, col as f32)
            let pR: f32 = FloatMath.min(xRight, (col as f32) + 1.0)
            if pR > pL {
                let sdy: f32 = signedDy * ((pR - pL) / xSpan)
                let rf: f32 = FloatMath.clamp(((col as f32) + 1.0) - (pL + pR) * 0.5, lower: 0.0, upper: 1.0)
                TrueTypeRasterizer.addPixelArea(scanBuf, col: col as u64, area: sdy * rf, signedDy: sdy)
            }
            col += 1
        }
    }

    private fun accumulateRow(_ scanBuf: u64, width: u32, x0: f32, y0: f32, x1: f32, y1: f32, rowY: f32)
    spec { effects unsafe } {
        var dir: f32 = 1.0
        var sy0: f32 = y0
        var sy1: f32 = y1
        var sx0: f32 = x0
        var sx1: f32 = x1
        if y1 < y0 {
            dir = -1.0
            sy0 = y1
            sy1 = y0
            sx0 = x1
            sx1 = x0
        }
        if sy1 <= rowY || sy0 >= rowY + 1.0 { return }
        let cy0: f32 = FloatMath.max(sy0, rowY)
        let cy1: f32 = FloatMath.min(sy1, rowY + 1.0)
        let dy: f32 = cy1 - cy0
        if dy <= 0.00001 { return }
        let invSpan: f32 = 1.0 / (sy1 - sy0)
        let rx0: f32 = sx0 + (sx1 - sx0) * ((cy0 - sy0) * invSpan)
        let rx1: f32 = sx0 + (sx1 - sx0) * ((cy1 - sy0) * invSpan)
        let xLeft: f32 = FloatMath.min(rx0, rx1)
        let xRight: f32 = FloatMath.max(rx0, rx1)
        if xRight <= 0.0 {
            UnsafeRawBuffer.store<f32>(scanBuf, at: 0, UnsafeRawBuffer.load<f32>(scanBuf, at: 0) + dir * dy)
            return
        }
        if xLeft >= (width as f32) { return }
        let maxCol: i32 = (width as i32) - 1
        let ix0: i32 = FixedPoint.clamp(FloatMath.roundToInt32(FloatMath.floor(xLeft)), lower: 0, upper: maxCol)
        let ix1: i32 = FixedPoint.clamp(FloatMath.roundToInt32(FloatMath.floor(xRight)), lower: 0, upper: maxCol)
        TrueTypeRasterizer.accumulateSpan(
            scanBuf, ix0: ix0, ix1: ix1, xLeft: xLeft, xRight: xRight, signedDy: dir * dy
        )
    }

    /// Rasterizes `edgeCount` flattened edges into an `R8` (`1` byte/pixel) atlas at `(dstX, dstY)`.
    pub fun rasterizeR8(
        _ scratch: GlyphRasterScratch, edgeCount: u32, atlasPtr: u64, atlasWidth: u32,
        dstX: u32, dstY: u32, width: u32, height: u32
    )
    spec { effects unsafe } {
        if atlasPtr == 0 || edgeCount == 0 || width == 0 || height == 0 || width > scratch.maxWidth { return }
        let eb: u64 = scratch.rawEdges()
        let sb: u64 = scratch.rawScan()
        for row in 0..(height as usize) {
            for c in 0..((width as usize) * 2) { UnsafeRawBuffer.store<f32>(sb, at: c as u64, 0.0) }
            let rowY: f32 = row as f32
            for e in 0..(edgeCount as usize) {
                let b: u64 = (e as u64) * 4
                TrueTypeRasterizer.accumulateRow(
                    sb, width: width, x0: UnsafeRawBuffer.load<f32>(eb, at: b),
                    y0: UnsafeRawBuffer.load<f32>(eb, at: b + 1), x1: UnsafeRawBuffer.load<f32>(eb, at: b + 2),
                    y1: UnsafeRawBuffer.load<f32>(eb, at: b + 3), rowY: rowY
                )
            }
            var winding: f32 = 0.0
            let rowBase: u64 = ((dstY + (row as u32)) as u64) * (atlasWidth as u64) + (dstX as u64)
            for col in 0..(width as usize) {
                let cov: f32 = winding + UnsafeRawBuffer.load<f32>(sb, at: (col as u64) * 2)
                winding = cov + UnsafeRawBuffer.load<f32>(sb, at: (col as u64) * 2 + 1)
                let a8: u8 = (FloatMath.clamp(FloatMath.abs(cov), lower: 0.0, upper: 1.0) * 255.0 + 0.5) as u8
                UnsafeRawBuffer.store<u8>(atlasPtr, at: rowBase + (col as u64), a8)
            }
        }
    }
}

/// Baked glyph entry inside a `FontAtlas` (in exact physical pixels at the requested `pixelSize`).
pub struct BakedGlyph {
    pub let atlasX: u32
    pub let atlasY: u32
    pub let pixelWidth: u32
    pub let pixelHeight: u32
    pub let bearingX: f32
    pub let bearingY: f32
    pub let advance: f32
}

/// Dynamic on-demand exact-Retina-pixel `R8` glyph atlas & 2048-slot cache (`al.std.ui` internal).
pub struct FontAtlasStore {
    private fun packKey(_ codePoint: u32, pixelSize: u32, subpixelBin: u32) -> u32 {
        let px: u32 = pixelSize < 8 ? 8 : (pixelSize > 256 ? 256 : pixelSize)
        let bin: u32 = px <= 36 ? (subpixelBin & 3) : 0
        0x8000_0000 | ((codePoint & 0x001F_FFFF) << 10) | (((px - 8) & 0xFF) << 2) | bin
    }

    private fun probeSlot(_ table: u64, key: u32, insert: bool) -> u32
    spec { effects unsafe } {
        var slot: u32 = ((key *% 2_654_435_761) >> 21) & 2047
        for _ in 0..2048 {
            let k: u32 = UnsafeRawBuffer.load<u32>(table, at: (slot as u64) * 8)
            if k == key { return slot }
            if k == 0 {
                if insert {
                    UnsafeRawBuffer.store<u32>(table, at: (slot as u64) * 8, key)
                    return slot
                }
                return 0xFFFF_FFFF
            }
            slot = (slot + 1) & 2047
        }
        0xFFFF_FFFF
    }

    /// Reads a `BakedGlyph` from slot `slot` in `header`.
    pub fun readSlot(_ header: u64, _ slot: u32) -> BakedGlyph
    spec { effects unsafe } {
        if header == 0 || slot >= 2048 {
            return BakedGlyph(
                atlasX: 0, atlasY: 0, pixelWidth: 0, pixelHeight: 0, bearingX: 0.0, bearingY: 0.0, advance: 0.0
            )
        }
        let table: u64 = UnsafeRawBuffer.load<u64>(header, at: 1)
        let b: u64 = (slot as u64) * 8
        BakedGlyph(
            atlasX: UnsafeRawBuffer.load<u32>(table, at: b + 1),
            atlasY: UnsafeRawBuffer.load<u32>(table, at: b + 2),
            pixelWidth: UnsafeRawBuffer.load<u32>(table, at: b + 3),
            pixelHeight: UnsafeRawBuffer.load<u32>(table, at: b + 4),
            bearingX: UnsafeRawBuffer.load<f32>(table, at: b + 5),
            bearingY: UnsafeRawBuffer.load<f32>(table, at: b + 6),
            advance: UnsafeRawBuffer.load<f32>(table, at: b + 7)
        )
    }

    /// Ensures `(codePoint, pixelSize)` is cached in `header` (subpixel bin `0`).
    pub fun ensure(_ header: u64, _ codePoint: u32, pixelSize: u32) -> BakedGlyph
    spec { effects unsafe } {
        FontAtlasStore.ensureSubpixel(header, codePoint, pixelSize: pixelSize, subpixelBin: 0)
    }

    /// Ensures `(codePoint, pixelSize, subpixelBin)` (`0..3` = `0.00..0.75px` phase) is cached in `header`.
    pub fun ensureSubpixel(_ header: u64, _ codePoint: u32, pixelSize: u32, subpixelBin: u32) -> BakedGlyph
    spec { effects unsafe } {
        if header == 0 || codePoint == 0 { return FontAtlasStore.readSlot(0, 0xFFFF_FFFF) }
        let px: u32 = pixelSize < 8 ? 8 : (pixelSize > 256 ? 256 : pixelSize)
        let bin: u32 = px <= 36 ? (subpixelBin & 3) : 0
        let key: u32 = FontAtlasStore.packKey(codePoint, pixelSize: px, subpixelBin: bin)
        let table: u64 = UnsafeRawBuffer.load<u64>(header, at: 1)
        let hit: u32 = FontAtlasStore.probeSlot(table, key: key, insert: false)
        if hit != 0xFFFF_FFFF { return FontAtlasStore.readSlot(header, hit) }
        let slot: u32 = FontAtlasStore.rasterizeAndInsert(header, codePoint: codePoint, pixelSize: px, subBin: bin)
        FontAtlasStore.readSlot(header, slot)
    }

    /// Computes horizontal OpenType `GPOS`/`kern` adjustment in points between `(leftCP, rightCP)`.
    pub fun kerningPoints(_ header: u64, leftCP: u32, rightCP: u32, fontSize: f32) -> f32
    spec { effects unsafe } {
        if header == 0 || leftCP == 0 || rightCP == 0 { return 0.0 }
        let faceBuf: u64 = UnsafeRawBuffer.load<u64>(header, at: 8)
        let faceLen: u64 = UnsafeRawBuffer.load<u64>(header, at: 9)
        if faceBuf == 0 || faceLen < 12 { return 0.0 }
        let gposOff: u64 = UnsafeRawBuffer.load<u64>(header, at: 12)
        let face: FontFace = do { try FontFace.parseRaw(faceBuf, length: faceLen) } catch _ { return 0.0 }
        let lg: u32 = face.glyphIndex(leftCP)
        let rg: u32 = face.glyphIndex(rightCP)
        if lg == 0 || rg == 0 { return 0.0 }
        let gAdj: i32 = gposOff != 0
        ? OpenTypeGPOS.kerning(faceBuf, faceLen, gposOffset: gposOff, left: lg, right: rg)
        : 0
        let adj: i32 = gAdj != 0 ? gAdj : face.kerning(left: lg, right: rg)
        ((adj as f32) * fontSize) / (face.unitsPerEm as f32)
    }

    private fun allocShelfRect(_ header: u64, gw: u32, gh: u32) -> u64
    spec { effects unsafe } {
        let aw: u32 = UnsafeRawBuffer.load<u64>(header, at: 2) as u32
        let ah: u32 = UnsafeRawBuffer.load<u64>(header, at: 3) as u32
        var penX: u32 = UnsafeRawBuffer.load<u64>(header, at: 4) as u32
        var penY: u32 = UnsafeRawBuffer.load<u64>(header, at: 5) as u32
        var shelfH: u32 = UnsafeRawBuffer.load<u64>(header, at: 6) as u32
        if penX + gw + 2 > aw {
            penX = 2
            penY = penY + shelfH + 2
            shelfH = 0
        }
        if penY + gh + 2 > ah { return 0xFFFF_FFFF_FFFF_FFFF }
        UnsafeRawBuffer.store<u64>(header, at: 4, (penX + gw + 2) as u64)
        UnsafeRawBuffer.store<u64>(header, at: 5, penY as u64)
        UnsafeRawBuffer.store<u64>(header, at: 6, (gh > shelfH ? gh : shelfH) as u64)
        ((penX as u64) << 32) | (penY as u64)
    }

    private fun rasterizeAndInsert(_ header: u64, codePoint: u32, pixelSize: u32, subBin: u32) -> u32
    spec { effects unsafe } {
        let faceBuf: u64 = UnsafeRawBuffer.load<u64>(header, at: 8)
        let faceLen: u64 = UnsafeRawBuffer.load<u64>(header, at: 9)
        if faceBuf == 0 || faceLen < 12 { return 0xFFFF_FFFF }
        let face: FontFace = do { try FontFace.parseRaw(faceBuf, length: faceLen) } catch _ { return 0xFFFF_FFFF }
        var gid: u32 = face.glyphIndex(codePoint)
        if gid == 0 && codePoint != 32 { gid = face.glyphIndex(63) }
        let table: u64 = UnsafeRawBuffer.load<u64>(header, at: 1)
        let key: u32 = FontAtlasStore.packKey(codePoint, pixelSize: pixelSize, subpixelBin: subBin)
        let found: u32 = FontAtlasStore.probeSlot(table, key: key, insert: true)
        if found == 0xFFFF_FFFF { return 0xFFFF_FFFF }
        let scale: f32 = (pixelSize as f32) / (face.unitsPerEm as f32)
        let b: u64 = (found as u64) * 8
        UnsafeRawBuffer.store<f32>(table, at: b + 7, (face.advance(gid) as f32) * scale)
        FontAtlasStore.renderSlot(header, face: face, gid: gid, slotBase: b, scale: scale, subShift: (subBin as f32) * 0.25)
        found
    }

    private fun renderSlot(_ header: u64, face: FontFace, gid: u32, slotBase: u64, scale: f32, subShift: f32)
    spec { effects unsafe } {
        let box: GlyphBox = face.glyphBox(gid)
        if box.width() <= 0 || box.height() <= 0 { return }
        let x0: f32 = FloatMath.floor((box.xMin as f32) * scale) - 1.0
        let x1: f32 = FloatMath.ceil((box.xMax as f32) * scale + subShift) + 1.0
        let y0: f32 = FloatMath.floor((box.yMin as f32) * scale) - 1.0
        let y1: f32 = FloatMath.ceil((box.yMax as f32) * scale) + 1.0
        let gw: u32 = FloatMath.clamp(x1 - x0, lower: 1.0, upper: 256.0) as u32
        let gh: u32 = FloatMath.clamp(y1 - y0, lower: 1.0, upper: 256.0) as u32
        let packedPos: u64 = FontAtlasStore.allocShelfRect(header, gw: gw, gh: gh)
        if packedPos == 0xFFFF_FFFF_FFFF_FFFF { return }
        let penX: u32 = (packedPos >> 32) as u32
        let penY: u32 = (packedPos & 0xFFFF_FFFF) as u32
        let scratch: GlyphRasterScratch = GlyphRasterScratch()
        defer { scratch.release() }
        let edges: u32 = TrueTypeOutline.extractEdges(face, scratch, glyphID: gid, scale: scale, ox: (0.0 - x0) + subShift, oy: y1)
        TrueTypeRasterizer.rasterizeR8(
            scratch, edgeCount: edges, atlasPtr: UnsafeRawBuffer.load<u64>(header, at: 0),
            atlasWidth: UnsafeRawBuffer.load<u64>(header, at: 2) as u32, dstX: penX, dstY: penY, width: gw, height: gh
        )
        let table: u64 = UnsafeRawBuffer.load<u64>(header, at: 1)
        UnsafeRawBuffer.store<u32>(table, at: slotBase + 1, penX)
        UnsafeRawBuffer.store<u32>(table, at: slotBase + 2, penY)
        UnsafeRawBuffer.store<u32>(table, at: slotBase + 3, gw)
        UnsafeRawBuffer.store<u32>(table, at: slotBase + 4, gh)
        UnsafeRawBuffer.store<f32>(table, at: slotBase + 5, x0)
        UnsafeRawBuffer.store<f32>(table, at: slotBase + 6, y1)
        UnsafeRawBuffer.store<u64>(header, at: 7, UnsafeRawBuffer.load<u64>(header, at: 7) +% 1)
    }
}

/// Linear dynamic Retina `R8` font atlas backed by a live `FontData` + `FontFace` (`1 MiB` for `1024x1024`).
pub linear struct FontAtlas {
    let header: u64
    let pixels: u64
    let table: u64
    pub let width: u32
    pub let height: u32
    pub let ascentRatio: f32
    pub let descentRatio: f32
    pub let lineHeightRatio: f32
    pub let capHeightRatio: f32

    private fun clampDim(_ v: u32) -> u32 { v < 256 ? 256 : (v > 2048 ? 2048 : v) }

    /// Creates a dynamic exact-Retina-pixel `R8` glyph atlas bound to `face` (caller keeps `FontData` alive).
    pub init(_ face: FontFace, width: u32 = 1024, height: u32 = 1024) {
        let aw: u32 = FontAtlas.clampDim(width)
        let ah: u32 = FontAtlas.clampDim(height)
        let hdr: u64 = allocateZeroed(16, stride: 8)
        let pix: u64 = allocateZeroed((aw as u64) * (ah as u64), stride: 1)
        let tab: u64 = allocateZeroed(2048 * 8, stride: 4)
        let invUpem: f32 = 1.0 / (face.unitsPerEm as f32)
        let ascR: f32 = (face.ascender as f32) * invUpem
        let descR: f32 = (face.descender as f32) * invUpem
        let lhR: f32 = (((face.ascender -% face.descender) +% face.lineGap) as f32) * invUpem
        let capR: f32 = (face.capHeight as f32) * invUpem
        let gposOff: u64 = FontTables.optional(face.rawBuffer(), face.length, tag: 0x4750_4F53) >> 32
        UnsafeRawBuffer.store<u64>(hdr, at: 0, pix)
        UnsafeRawBuffer.store<u64>(hdr, at: 1, tab)
        UnsafeRawBuffer.store<u64>(hdr, at: 2, aw as u64)
        UnsafeRawBuffer.store<u64>(hdr, at: 3, ah as u64)
        UnsafeRawBuffer.store<u64>(hdr, at: 4, 2)
        UnsafeRawBuffer.store<u64>(hdr, at: 5, 2)
        UnsafeRawBuffer.store<u64>(hdr, at: 7, 1)
        UnsafeRawBuffer.store<u64>(hdr, at: 8, face.rawBuffer())
        UnsafeRawBuffer.store<u64>(hdr, at: 9, face.length)
        UnsafeRawBuffer.store<f32>(hdr, at: 20, ascR)
        UnsafeRawBuffer.store<f32>(hdr, at: 21, descR)
        UnsafeRawBuffer.store<f32>(hdr, at: 22, lhR)
        UnsafeRawBuffer.store<f32>(hdr, at: 23, capR)
        UnsafeRawBuffer.store<u64>(hdr, at: 12, gposOff)
        Self(
            header: hdr, pixels: pix, table: tab, width: aw, height: ah,
            ascentRatio: ascR, descentRatio: descR, lineHeightRatio: lhR, capHeightRatio: capR
        )
    }

    /// Releases CPU pixel, hash-table, and header buffers cleanly.
    pub fun release(move self) {
        if self.header != 0 { UnsafeRawBuffer.free(self.header) }
        if self.pixels != 0 { UnsafeRawBuffer.free(self.pixels) }
        if self.table != 0 { UnsafeRawBuffer.free(self.table) }
    }

    /// Opaque header pointer (`effects unsafe`).
    pub fun headerAddress(self) -> u64
    spec { effects unsafe } { self.header }

    /// Raw single-channel `R8` pixel buffer pointer (`effects unsafe`).
    pub fun rawPixels(self) -> u64
    spec { effects unsafe } { self.pixels }

    /// Monotonic version counter incremented whenever a new glyph is rasterized.
    pub fun version(self) -> u64 { self.header == 0 ? 0 : UnsafeRawBuffer.load<u64>(self.header, at: 7) }

    /// Ensures `(codePoint, pixelSize)` is cached in the atlas and returns its exact pixel metrics.
    pub fun glyph(self, codePoint: u32, pixelSize: u32) -> BakedGlyph {
        FontAtlasStore.ensure(self.header, codePoint, pixelSize: pixelSize)
    }
}
