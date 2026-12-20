// style:disable:file lint file_length -- multiline formatted
/// Dynamic on-demand Retina `R8` `FontAtlas` & persistent scratch glyph cache (`al.std.graphics.font.font_raster`).
mod al.std.graphics.font.font_raster

use al.std.graphics.font.font
use al.std.graphics.font.font_gpos
use al.std.graphics.font.font_io
use al.std.graphics.font.font_outline
use al.std.graphics.font.font_scanline
use al.std.graphics.font.font_scratch
use al.std.graphics.font.sfnt_tables
use al.std.graphics.render.render
use al.std.math.float_math
use al.std.math.geometry

native fun munmap(_ addr: u64, _ len: usize) -> i32

/// Baked glyph entry inside a `FontAtlas` (in exact physical pixels at the requested `pixelSize`).
pub struct BakedGlyph: Sendable {
    /// X origin of the glyph bitmap inside the atlas texture in texels.
    pub let atlasX: u32
    /// Y origin of the glyph bitmap inside the atlas texture in texels.
    pub let atlasY: u32
    /// Baked bitmap width in physical pixels.
    pub let pixelWidth: u32
    /// Baked bitmap height in physical pixels.
    pub let pixelHeight: u32
    /// Horizontal bearing offset from pen X to bitmap left edge in physical pixels.
    pub let bearingX: f32
    /// Vertical bearing offset from baseline to bitmap top edge in physical pixels.
    pub let bearingY: f32
    /// Horizontal pen advance in physical pixels.
    pub let advance: f32
}

/// Dynamic on-demand exact-Retina-pixel `R8` glyph atlas & 2048-slot cache (`al.std.ui` internal).
pub struct FontAtlasStore: Sendable {
    private static fun packKey(_ codePoint: u32, pixelSize: u32, subpixelBin: u32, fontSlot: u32) -> u32 {
        let px: u32 = pixelSize < 8 ? 8 : (pixelSize > 256 ? 256 : pixelSize)
        let bin: u32 = px <= 36 ? (subpixelBin & 3) : 0
        ((codePoint & 0x001F_FFFF) << 11) | (((px - 8) & 0xFF) << 3) | (bin << 1) | (fontSlot & 1)
    }

    private static fun probeSlot(_ table: u64, key: u32, insert: bool) -> u32 spec { effects unsafe } {
        var slot: u32 = ((key *% 2_654_435_761) >> 21) & 2047
        for _ in 0..2048 {
            let k: u32 = UnsafeRawBuffer.load<u32>(table, at: (slot as u64) * 8)
            if k == key {
                return slot
            }
            if k == 0 {
                if insert {
                    UnsafeRawBuffer.store<u32>(table, at: (slot as u64) * 8, key)
                }
                return insert ? slot : 0xFFFF_FFFF
            }
            slot = (slot + 1) & 2047
        }
        0xFFFF_FFFF
    }

    /// Reads a `BakedGlyph` from slot `slot` in `header`.
    pub static fun readSlot(_ header: u64, _ slot: u32) -> BakedGlyph spec { effects unsafe } {
        if header == 0 || slot >= 2048 {
            return BakedGlyph(atlasX: 0, atlasY: 0, pixelWidth: 0, pixelHeight: 0, bearingX: 0.0, bearingY: 0.0, advance: 0.0)
        }
        let t: u64 = UnsafeRawBuffer.load<u64>(header, at: 1)
        let b: u64 = (slot as u64) * 8
        BakedGlyph(
            atlasX: UnsafeRawBuffer.load<u32>(t, at: b + 1), atlasY: UnsafeRawBuffer.load<u32>(t, at: b + 2),
            pixelWidth: UnsafeRawBuffer.load<u32>(t, at: b + 3), pixelHeight: UnsafeRawBuffer.load<u32>(t, at: b + 4),
            bearingX: UnsafeRawBuffer.load<f32>(t, at: b + 5), bearingY: UnsafeRawBuffer.load<f32>(t, at: b + 6),
            advance: UnsafeRawBuffer.load<f32>(t, at: b + 7)
        )
    }

    /// Clears all cached glyphs and pixels in `header` (called between frames or on preview font switch).
    pub static fun resetCache(_ header: u64) spec { effects unsafe } {
        if header == 0 {
            return
        }
        let pix: u64 = UnsafeRawBuffer.load<u64>(header, at: 0)
        let tab: u64 = UnsafeRawBuffer.load<u64>(header, at: 1)
        let ah: u64 = UnsafeRawBuffer.load<u64>(header, at: 3)
        let words: usize = ((UnsafeRawBuffer.load<u64>(header, at: 2) * ah) / 8) as usize
        for i in 0..words {
            UnsafeRawBuffer.store<u64>(pix, at: i as u64, 0)
        }
        for i in 0..(2048 * 4) {
            UnsafeRawBuffer.store<u64>(tab, at: i as u64, 0)
        }
        UnsafeRawBuffer.store<u64>(header, at: 4, 2)
        UnsafeRawBuffer.store<u64>(header, at: 5, 2)
        UnsafeRawBuffer.store<u64>(header, at: 6, 0)
        UnsafeRawBuffer.store<u64>(header, at: 18, 0)
        UnsafeRawBuffer.store<u64>(header, at: 19, 0)
        UnsafeRawBuffer.store<u64>(header, at: 20, ah)
        UnsafeRawBuffer.store<u64>(header, at: 7, UnsafeRawBuffer.load<u64>(header, at: 7) +% 1)
    }

    /// Ensures `(codePoint, pixelSize)` for `fontSlot` (`0` primary, `1` preview) is cached in `header`.
    pub static fun ensure(_ header: u64, _ codePoint: u32, pixelSize: u32, fontSlot: u32 = 0) -> BakedGlyph spec { effects unsafe } {
        FontAtlasStore.ensureSubpixel(header, codePoint, pixelSize: pixelSize, subpixelBin: 0, fontSlot: fontSlot)
    }

    /// Ensures `(codePoint, pixelSize, subpixelBin, fontSlot)` (`0..3` = `0.00..0.75px` phase) is cached.
    pub static fun ensureSubpixel(_ header: u64, _ codePoint: u32, pixelSize: u32, subpixelBin: u32, fontSlot: u32 = 0) -> BakedGlyph spec { effects unsafe } {
        if header == 0 || codePoint == 0 {
            return FontAtlasStore.readSlot(0, 0xFFFF_FFFF)
        }
        let px: u32 = pixelSize < 8 ? 8 : (pixelSize > 256 ? 256 : pixelSize)
        let bin: u32 = px <= 36 ? (subpixelBin & 3) : 0
        let key: u32 = FontAtlasStore.packKey(codePoint, pixelSize: px, subpixelBin: bin, fontSlot: fontSlot)
        let hit: u32 = FontAtlasStore.probeSlot(UnsafeRawBuffer.load<u64>(header, at: 1), key: key, insert: false)
        if hit != 0xFFFF_FFFF {
            return FontAtlasStore.readSlot(header, hit)
        }
        FontAtlasStore.readSlot(header, FontAtlasStore.rasterizeAndInsert(header, codePoint: codePoint, pixelSize: px, subBin: bin, fontSlot: fontSlot))
    }

    /// Computes horizontal OpenType `GPOS`/`kern` adjustment in points between `(leftCP, rightCP)`.
    pub static fun kerningPoints(_ header: u64, leftCP: u32, rightCP: u32, fontSize: f32, fontSlot: u32 = 0) -> f32 spec { effects unsafe } {
        if header == 0 || leftCP == 0 || rightCP == 0 {
            return 0.0
        }
        let baseSlot: u64 = fontSlot == 1 ? 13 : 8
        let faceBuf: u64 = UnsafeRawBuffer.load<u64>(header, at: baseSlot)
        let faceLen: u64 = UnsafeRawBuffer.load<u64>(header, at: baseSlot + 1)
        if faceBuf == 0 || faceLen < 12 {
            return 0.0
        }
        let gposOff: u64 = UnsafeRawBuffer.load<u64>(header, at: fontSlot == 1 ? 15 : 12)
        let face: FontFace = do { try FontFace.parseRaw(faceBuf, length: faceLen, owned: false) } catch _ { return 0.0 }
        let lg: u32 = face.glyphIndex(leftCP)
        let rg: u32 = face.glyphIndex(rightCP)
        if lg == 0 || rg == 0 {
            return 0.0
        }
        let gAdj: i32 = gposOff != 0 ? OpenTypeGPOS.kerning(faceBuf, faceLen, gposOffset: gposOff, left: lg, right: rg) : 0
        (((gAdj != 0 ? gAdj : face.kerning(left: lg, right: rg)) as f32) * fontSize) / (face.unitsPerEm as f32)
    }

    private static fun allocShelfRect(_ header: u64, gw: u32, gh: u32) -> u64 spec { effects unsafe } {
        let aw: u32 = UnsafeRawBuffer.load<u64>(header, at: 2) as u32
        let ah: u32 = UnsafeRawBuffer.load<u64>(header, at: 3) as u32
        if gw + 4 > aw || gh + 4 > ah {
            return 0xFFFF_FFFF_FFFF_FFFF
        }
        var penX: u32 = UnsafeRawBuffer.load<u64>(header, at: 4) as u32
        var penY: u32 = UnsafeRawBuffer.load<u64>(header, at: 5) as u32
        var shelfH: u32 = UnsafeRawBuffer.load<u64>(header, at: 6) as u32
        if penX + gw + 2 > aw {
            penX = 2
            penY = penY + shelfH + 2
            shelfH = 0
        }
        if penY + gh + 2 > ah {
            return 0xFFFF_FFFF_FFFF_FFFF
        }
        UnsafeRawBuffer.store<u64>(header, at: 4, (penX + gw + 2) as u64)
        UnsafeRawBuffer.store<u64>(header, at: 5, penY as u64)
        UnsafeRawBuffer.store<u64>(header, at: 6, (gh > shelfH ? gh : shelfH) as u64)
        ((penX as u64) << 32) | (penY as u64)
    }

    private static fun markDirtyRows(_ header: u64, penY: u32, gh: u32) spec { effects unsafe } {
        let r0: u64 = penY as u64
        let r1: u64 = (penY +% gh +% 2) as u64
        if r0 < UnsafeRawBuffer.load<u64>(header, at: 19) {
            UnsafeRawBuffer.store<u64>(header, at: 19, r0)
        }
        if r1 > UnsafeRawBuffer.load<u64>(header, at: 20) {
            UnsafeRawBuffer.store<u64>(header, at: 20, r1)
        }
    }

    private static fun rasterizeAndInsert(_ header: u64, codePoint: u32, pixelSize: u32, subBin: u32, fontSlot: u32) -> u32 spec { effects unsafe } {
        let baseSlot: u64 = fontSlot == 1 ? 13 : 8
        let faceBuf: u64 = UnsafeRawBuffer.load<u64>(header, at: baseSlot)
        let faceLen: u64 = UnsafeRawBuffer.load<u64>(header, at: baseSlot + 1)
        if faceBuf == 0 || faceLen < 12 {
            return 0xFFFF_FFFF
        }
        let face: FontFace = do { try FontFace.parseRaw(faceBuf, length: faceLen, owned: false) } catch _ { return 0xFFFF_FFFF }
        var gid: u32 = face.glyphIndex(codePoint)
        if gid == 0 && codePoint >= 32 && codePoint < 256 {
            gid = face.glyphIndex(0xF000 | codePoint)
        }
        if gid == 0 && codePoint != 32 {
            gid = face.glyphIndex(63)
        }
        let key: u32 = FontAtlasStore.packKey(codePoint, pixelSize: pixelSize, subpixelBin: subBin, fontSlot: fontSlot)
        let found: u32 = FontAtlasStore.probeSlot(UnsafeRawBuffer.load<u64>(header, at: 1), key: key, insert: true)
        if found == 0xFFFF_FFFF {
            return 0xFFFF_FFFF
        }
        UnsafeRawBuffer.store<u64>(header, at: 18, UnsafeRawBuffer.load<u64>(header, at: 18) +% 1)
        let scale: f32 = (pixelSize as f32) / (face.unitsPerEm as f32)
        let b: u64 = (found as u64) * 8
        UnsafeRawBuffer.store<f32>(UnsafeRawBuffer.load<u64>(header, at: 1), at: b + 7, (face.advance(gid) as f32) * scale)
        FontAtlasStore.renderSlot(header, face: face, gid: gid, slotBase: b, scale: scale, subShift: (subBin as f32) * 0.25)
        found
    }

    private static fun renderSlot(_ header: u64, face: FontFace, gid: u32, slotBase: u64, scale: f32, subShift: f32) spec { effects unsafe } {
        let box: GlyphBox = face.glyphBox(gid)
        if box.width() <= 0 || box.height() <= 0 {
            return
        }
        let x0: f32 = FloatMath.floor((box.xMin as f32) * scale) - 1.0
        let x1: f32 = FloatMath.ceil((box.xMax as f32) * scale + subShift) + 1.0
        let y0: f32 = FloatMath.floor((box.yMin as f32) * scale) - 1.0
        let y1: f32 = FloatMath.ceil((box.yMax as f32) * scale) + 1.0
        let gw: u32 = FloatMath.clamp(x1 - x0, lower: 1.0, upper: 256.0) as u32
        let gh: u32 = FloatMath.clamp(y1 - y0, lower: 1.0, upper: 256.0) as u32
        let packedPos: u64 = FontAtlasStore.allocShelfRect(header, gw: gw, gh: gh)
        if packedPos == 0xFFFF_FFFF_FFFF_FFFF {
            return
        }
        let penX: u32 = (packedPos >> 32) as u32
        let penY: u32 = (packedPos & 0xFFFF_FFFF) as u32
        let scratch: GlyphRasterScratch = GlyphRasterScratch.borrowRaw(
            ptX: UnsafeRawBuffer.load<u64>(header, at: 21), ptY: UnsafeRawBuffer.load<u64>(header, at: 22),
            ptFlags: UnsafeRawBuffer.load<u64>(header, at: 23), endPts: UnsafeRawBuffer.load<u64>(header, at: 24),
            edges: UnsafeRawBuffer.load<u64>(header, at: 25), scanCov: UnsafeRawBuffer.load<u64>(header, at: 26)
        )
        let edges: u32 = TrueTypeOutline.extractEdges(face, scratch, glyphID: gid, scale: scale, ox: subShift - x0, oy: y1)
        TrueTypeRasterizer.rasterizeR8(
            scratch, edgeCount: edges, atlasPtr: UnsafeRawBuffer.load<u64>(header, at: 0),
            atlasWidth: UnsafeRawBuffer.load<u64>(header, at: 2) as u32, dstX: penX, dstY: penY,
            width: gw, height: gh, atlasHeight: UnsafeRawBuffer.load<u64>(header, at: 3) as u32
        )
        scratch.forget()
        FontAtlasStore.markDirtyRows(header, penY: penY, gh: gh)
        let t: u64 = UnsafeRawBuffer.load<u64>(header, at: 1)
        UnsafeRawBuffer.store<u32>(t, at: slotBase + 1, penX)
        UnsafeRawBuffer.store<u32>(t, at: slotBase + 2, penY)
        UnsafeRawBuffer.store<u32>(t, at: slotBase + 3, gw)
        UnsafeRawBuffer.store<u32>(t, at: slotBase + 4, gh)
        UnsafeRawBuffer.store<f32>(t, at: slotBase + 5, x0)
        UnsafeRawBuffer.store<f32>(t, at: slotBase + 6, y1)
        UnsafeRawBuffer.store<u64>(header, at: 7, UnsafeRawBuffer.load<u64>(header, at: 7) +% 1)
    }
}

/// Linear dynamic Retina `R8` font atlas owning its bound `FontFace` mapping(s) & persistent raster scratch.
pub linear struct FontAtlas {
    let header: u64
    let pixels: u64
    let table: u64
    /// Atlas texture width in texels (`256..2048`).
    pub let width: u32
    /// Atlas texture height in texels (`256..2048`).
    pub let height: u32
    /// Normalized ascender ratio (`ascender / unitsPerEm`).
    pub let ascentRatio: f32
    /// Normalized descender magnitude ratio (`|descender| / unitsPerEm`).
    pub let descentRatio: f32
    /// Normalized default line-height ratio relative to `fontSize`.
    pub let lineHeightRatio: f32
    /// Normalized capital-height ratio (`capHeight / unitsPerEm`).
    pub let capHeightRatio: f32

    private static fun clampDim(_ v: u32) -> u32 { v < 256 ? 256 : (v > 2048 ? 2048 : v) }

    private static fun bindSlot(hdr: u64, _ face: consuming FontFace, bufSlot: u64, gposSlot: u64, ownedSlot: u64) {
        let buf: u64 = unsafe { face.rawBuffer() }
        let flen: u64 = face.length
        let owned: u64 = face.isOwned() ? 1 : 0
        let _moved: u64 = unsafe { face.intoRaw() }
        unsafe { UnsafeRawBuffer.store<u64>(hdr, at: bufSlot, buf) }
        unsafe { UnsafeRawBuffer.store<u64>(hdr, at: bufSlot + 1, flen) }
        unsafe { UnsafeRawBuffer.store<u64>(hdr, at: gposSlot, FontTables.optional(buf, flen, tag: 0x4750_4F53) >> 32) }
        unsafe { UnsafeRawBuffer.store<u64>(hdr, at: ownedSlot, owned) }
    }

    private static fun initHeaderAndScratch(hdr: u64, pix: u64, tab: u64, aw: u32, ah: u32, ascR: f32, descR: f32, lhR: f32, capR: f32) spec { effects unsafe } {
        UnsafeRawBuffer.store<u64>(hdr, at: 0, pix)
        UnsafeRawBuffer.store<u64>(hdr, at: 1, tab)
        UnsafeRawBuffer.store<u64>(hdr, at: 2, aw as u64)
        UnsafeRawBuffer.store<u64>(hdr, at: 3, ah as u64)
        UnsafeRawBuffer.store<u64>(hdr, at: 4, 2)
        UnsafeRawBuffer.store<u64>(hdr, at: 5, 2)
        UnsafeRawBuffer.store<u64>(hdr, at: 7, 1)
        UnsafeRawBuffer.store<u64>(hdr, at: 19, ah as u64)
        UnsafeRawBuffer.store<u64>(hdr, at: 21, allocateZeroed(2048, stride: 4))
        UnsafeRawBuffer.store<u64>(hdr, at: 22, allocateZeroed(2048, stride: 4))
        UnsafeRawBuffer.store<u64>(hdr, at: 23, allocateZeroed(2048, stride: 1))
        UnsafeRawBuffer.store<u64>(hdr, at: 24, allocateZeroed(256, stride: 2))
        UnsafeRawBuffer.store<u64>(hdr, at: 25, allocateZeroed(8192 * 4, stride: 4))
        UnsafeRawBuffer.store<u64>(hdr, at: 26, allocateZeroed(512 * 2, stride: 4))
        UnsafeRawBuffer.store<f32>(hdr, at: 20, ascR)
        UnsafeRawBuffer.store<f32>(hdr, at: 21, descR)
        UnsafeRawBuffer.store<f32>(hdr, at: 22, lhR)
        UnsafeRawBuffer.store<f32>(hdr, at: 23, capR)
    }

    /// Creates a dynamic Retina `R8` glyph atlas taking exclusive ownership of `face` (zero per-glyph allocs).
    pub init(_ face: consuming FontFace, width: u32 = 1024, height: u32 = 1024) {
        let aw: u32 = FontAtlas.clampDim(width)
        let ah: u32 = FontAtlas.clampDim(height)
        let hdr: u64 = unsafe { allocateZeroed(28, stride: 8) }
        let pix: u64 = unsafe { allocateZeroed((aw as u64) * (ah as u64), stride: 1) }
        let tab: u64 = unsafe { allocateZeroed(2048 * 8, stride: 4) }
        let invU: f32 = 1.0 / (face.unitsPerEm as f32)
        let ascR: f32 = (face.ascender as f32) * invU
        let descR: f32 = (face.descender as f32) * invU
        let lhR: f32 = (((face.ascender -% face.descender) +% face.lineGap) as f32) * invU
        let capR: f32 = (face.capHeight as f32) * invU
        FontAtlas.bindSlot(hdr: hdr, consume face, bufSlot: 8, gposSlot: 12, ownedSlot: 16)
        unsafe { FontAtlas.initHeaderAndScratch(hdr: hdr, pix: pix, tab: tab, aw: aw, ah: ah, ascR: ascR, descR: descR, lhR: lhR, capR: capR) }
        Self(header: hdr, pixels: pix, table: tab, width: aw, height: ah, ascentRatio: ascR, descentRatio: descR, lineHeightRatio: lhR, capHeightRatio: capR)
    }

    private fun releaseOwnedSlot(bufSlot: u64, ownedSlot: u64) {
        if self.header == 0 || unsafe { UnsafeRawBuffer.load<u64>(self.header, at: ownedSlot) } == 0 {
            return
        }
        let ptr: u64 = unsafe { UnsafeRawBuffer.load<u64>(self.header, at: bufSlot) }
        let len: u64 = unsafe { UnsafeRawBuffer.load<u64>(self.header, at: bufSlot + 1) }
        if ptr != 0 && len > 0 {
            let _rc: i32 = munmap(ptr, len as usize)
        }
        unsafe { UnsafeRawBuffer.store<u64>(self.header, at: ownedSlot, 0) }
    }

    /// Releases CPU pixel, hash-table, persistent scratch, header, and any owned `FontFace` mappings cleanly.
    pub consuming fun release() {
        self.releaseOwnedSlot(bufSlot: 8, ownedSlot: 16)
        self.releaseOwnedSlot(bufSlot: 13, ownedSlot: 17)
        if self.header != 0 {
            for s in 21..27 {
                let p: u64 = unsafe { UnsafeRawBuffer.load<u64>(self.header, at: s as u64) }
                if p != 0 {
                    unsafe { UnsafeRawBuffer.free(p) }
                }
            }
            unsafe { UnsafeRawBuffer.free(self.header) }
        }
        if self.pixels != 0 {
            unsafe { UnsafeRawBuffer.free(self.pixels) }
        }
        if self.table != 0 {
            unsafe { UnsafeRawBuffer.free(self.table) }
        }
    }

    /// Opaque header pointer (`effects unsafe`).
    pub fun headerAddress() -> u64 spec { effects unsafe } { self.header }
    /// Raw single-channel `R8` pixel buffer pointer (`effects unsafe`).
    pub fun rawPixels() -> u64 spec { effects unsafe } { self.pixels }
    /// Monotonic version counter incremented whenever a new glyph is rasterized.
    pub fun version() -> u64 {
        self.header == 0 ? 0 : unsafe { UnsafeRawBuffer.load<u64>(self.header, at: 7) }
    }

    /// Returns `(byteOffset << 32) | byteCount` covering only dirty atlas rows since last GPU sync & resets dirty range.
    pub fun takeDirtyByteRange() -> u64 {
        if self.header == 0 {
            return 0
        }
        let r0: u64 = unsafe { UnsafeRawBuffer.load<u64>(self.header, at: 19) }
        let r1: u64 = unsafe { UnsafeRawBuffer.load<u64>(self.header, at: 20) }
        unsafe { UnsafeRawBuffer.store<u64>(self.header, at: 19, self.height as u64) }
        unsafe { UnsafeRawBuffer.store<u64>(self.header, at: 20, 0) }
        if r0 >= r1 {
            return 0
        }
        let endR: u64 = r1 <= (self.height as u64) ? r1 : (self.height as u64)
        let off: u64 = (r0 *% (self.width as u64)) & 0xFFFF_FFF8
        let endB: u64 = (endR *% (self.width as u64) +% 7) & 0xFFFF_FFF8
        let total: u64 = (self.width as u64) * (self.height as u64)
        let clampedEnd: u64 = endB <= total ? endB : total
        clampedEnd > off ? ((off << 32) | (clampedEnd -% off)) : 0
    }

    /// Ensures `(codePoint, pixelSize)` for `fontSlot` (`0` primary, `1` preview) is cached in the atlas.
    pub fun glyph(codePoint: u32, pixelSize: u32, fontSlot: u32 = 0) -> BakedGlyph {
        unsafe { FontAtlasStore.ensure(self.header, codePoint, pixelSize: pixelSize, fontSlot: fontSlot) }
    }

    /// Resets the atlas cleanly BEFORE a frame begins if shelf height or slot count is near capacity (never mid-frame).
    pub fun beginFrame() {
        if self.header == 0 {
            return
        }
        let ah: u32 = unsafe { UnsafeRawBuffer.load<u64>(self.header, at: 3) } as u32
        let usedY: u32 = (unsafe { UnsafeRawBuffer.load<u64>(self.header, at: 5) } as u32) +% (unsafe { UnsafeRawBuffer.load<u64>(self.header, at: 6) } as u32)
        if usedY +% 512 > ah || unsafe { UnsafeRawBuffer.load<u64>(self.header, at: 18) } >= 1536 {
            unsafe { FontAtlasStore.resetCache(self.header) }
        }
    }

    /// Binds a secondary preview `FontFace` (slot `1`), releasing any previous preview face cleanly.
    pub fun setPreviewFace(_ face: consuming FontFace) {
        if self.header == 0 {
            face.release()
            return
        }
        self.releaseOwnedSlot(bufSlot: 13, ownedSlot: 17)
        FontAtlas.bindSlot(hdr: self.header, consume face, bufSlot: 13, gposSlot: 15, ownedSlot: 17)
        unsafe { FontAtlasStore.resetCache(self.header) }
    }
}
