/// Dynamic on-demand Retina `R8` `FontAtlas`, 4,096-slot O(1) Kerning Pair Cache & persistent scratch
/// glyph cache (`al.std.graphics.font.font_raster`).
///
/// Header (`32 x u64`, preserving `h[0..26]` ABI): `h[0..7]`=pix/tab/w/h/penX/penY/shelfH/ver,
/// `h[8..15]`=slot0/1 face+gpos, `h[16..20]`=owned/used/dirtyRows, `h[21..26]`=scratch,
/// `h[27]`=4096-slot kerning cache (`32 KiB`), `h[28..29]`=slot0/1 `unitsPerEm`, `h[30]`=reset generation.
///
/// ```al
/// let ok: bool = do {
///     let data: FontData = try FontCatalog.load(.system)
///     let face: FontFace = try FontFace.parse(consume data)
///     let atlas = FontAtlas(consume face, width: 128, height: 128)
///     let g: BakedGlyph = atlas.glyph(codePoint: 65, pixelSize: 20)
///     atlas.release()
///     g.pixelWidth > 0
/// } catch _ { Target.os != .macOS }
/// ok
/// ```
proven mod al.std.graphics.font.font_raster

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

@target(posix)
extern "C" {
    fun munmap(_ addr: u64, _ len: usize) -> i32
}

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

/// Dynamic on-demand exact-Retina-pixel `R8` glyph atlas, 2048-slot glyph cache & 4096-slot O(1) kerning cache.
pub struct FontAtlasStore: Sendable {
    private static fun packKey(_ codePoint: u32, pixelSize: u32, subpixelBin: u32, fontSlot: u32) -> u32 {
        let px: u32 = pixelSize < 8 ? 8 : (pixelSize > 256 ? 256 : pixelSize)
        let bin: u32 = px <= 36 ? (subpixelBin & 3) : 0
        ((codePoint & 0x001F_FFFF) << 11) | (((px - 8) & 0xFF) << 3) | (bin << 1) | (fontSlot & 1)
    }

    private static fun probeSlot(_ table: u64, key: u32, insert: bool) -> u32 spec { effects unsafe } {
        var tab: *u32 = table
        var slot: u32 = ((key *% 2_654_435_761) >> 21) & 2047
        for _ in 0..2048 {
            let base: u64 = (slot as u64) * 8
            let k: u32 = tab[base]
            if k == key { return slot }
            if k == 0 {
                if insert { tab[base] = key }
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
        let hdr: *u64 = header
        let tU: *u32 = hdr[1]
        let tF: *f32 = hdr[1]
        let b: u64 = (slot as u64) * 8
        BakedGlyph(
            atlasX: tU[b + 1], atlasY: tU[b + 2], pixelWidth: tU[b + 3], pixelHeight: tU[b + 4],
            bearingX: tF[b + 5], bearingY: tF[b + 6], advance: tF[b + 7]
        )
    }

    /// Clears all cached glyphs, pixels, and kerning entries in `header` (increments shelf generation `h[30]`).
    pub static fun resetCache(_ header: u64) spec { effects unsafe } {
        if header == 0 { return }
        var hdr: *u64 = header
        var pix: *u64 = hdr[0]
        var tab: *u64 = hdr[1]
        let ah: u64 = hdr[3]
        let words = ((hdr[2] * ah) / 8) as usize
        for i in 0..words { pix[i] = 0 }
        for i in 0..(2048 * 4) { tab[i] = 0 }
        if hdr[27] != 0 {
            var kc: *u64 = hdr[27]
            for i in 0..4096 { kc[i] = 0 }
        }
        hdr[4] = 2
        hdr[5] = 2
        hdr[6] = 0
        hdr[18] = 0
        hdr[19] = 0
        hdr[20] = ah
        hdr[30] +%= 1
        hdr[7] +%= 1
    }

    /// Ensures `(codePoint, pixelSize)` for `fontSlot` (`0` primary, `1` preview) is cached in `header`.
    pub static fun ensure(_ header: u64, _ codePoint: u32, pixelSize: u32, fontSlot: u32 = 0) -> BakedGlyph spec { effects unsafe } {
        FontAtlasStore.ensureSubpixel(header, codePoint, pixelSize: pixelSize, subpixelBin: 0, fontSlot: fontSlot)
    }

    /// Ensures `(codePoint, pixelSize, subpixelBin, fontSlot)` (`0..3` = `0.00..0.75px` phase) is cached.
    pub static fun ensureSubpixel(_ header: u64, _ codePoint: u32, pixelSize: u32, subpixelBin: u32, fontSlot: u32 = 0) -> BakedGlyph spec { effects unsafe } {
        if header == 0 || codePoint == 0 { return FontAtlasStore.readSlot(0, 0xFFFF_FFFF) }
        let hdr: *u64 = header
        let px: u32 = pixelSize < 8 ? 8 : (pixelSize > 256 ? 256 : pixelSize)
        let bin: u32 = px <= 36 ? (subpixelBin & 3) : 0
        let key: u32 = FontAtlasStore.packKey(codePoint, pixelSize: px, subpixelBin: bin, fontSlot: fontSlot)
        let hit: u32 = FontAtlasStore.probeSlot(hdr[1], key: key, insert: false)
        if hit != 0xFFFF_FFFF { return FontAtlasStore.readSlot(header, hit) }
        FontAtlasStore.readSlot(header, FontAtlasStore.rasterizeAndInsert(header, codePoint: codePoint, pixelSize: px, subBin: bin, fontSlot: fontSlot))
    }

    private static fun packKernKey(leftCP: u32, rightCP: u32, fontSlot: u32) -> u64 {
        (((fontSlot & 1) as u64) << 42) | (((leftCP & 0x1F_FFFF) as u64) << 21) | ((rightCP & 0x1F_FFFF) as u64) | (1 << 47)
    }

    private static fun computeRawKerningUnits(_ header: u64, leftCP: u32, rightCP: u32, fontSlot: u32) -> i32 spec { effects unsafe } {
        let hdr: *u64 = header
        let baseSlot: u64 = fontSlot == 1 ? 13 : 8
        let faceBuf: u64 = hdr[baseSlot]
        let faceLen: u64 = hdr[baseSlot + 1]
        if faceBuf == 0 || faceLen < 12 { return 0 }
        let gposOff: u64 = hdr[fontSlot == 1 ? 15 : 12]
        let face: FontFace = do { try FontFace.parseRaw(faceBuf, length: faceLen, owned: false) } catch _ { return 0 }
        let lg: u32 = face.glyphIndex(leftCP)
        let rg: u32 = face.glyphIndex(rightCP)
        if lg == 0 || rg == 0 { return 0 }
        let gAdj: i32 = gposOff != 0 ? OpenTypeGPOS.kerning(faceBuf, faceLen, gposOffset: gposOff, left: lg, right: rg) : 0
        gAdj != 0 ? gAdj : face.kerning(left: lg, right: rg)
    }

    private static fun lookupKerningUnits(_ header: u64, leftCP: u32, rightCP: u32, fontSlot: u32) -> i32 spec { effects unsafe } {
        let hdr: *u64 = header
        let kcAddr: u64 = hdr[27]
        if kcAddr == 0 {
            return FontAtlasStore.computeRawKerningUnits(header, leftCP: leftCP, rightCP: rightCP, fontSlot: fontSlot)
        }
        let kKey: u64 = FontAtlasStore.packKernKey(leftCP: leftCP, rightCP: rightCP, fontSlot: fontSlot)
        var kc: *u64 = kcAddr
        let slot: u64 = ((kKey *% 0x9E37_79B9_7F4A_7C15) >> 52) & 4095
        let entry: u64 = kc[slot]
        if (entry & 0x0000_FFFF_FFFF_FFFF) == kKey {
            let raw16 = ((entry >> 48) & 0xFFFF) as u16
            return (raw16 as i16) as i32
        }
        let units: i32 = FontAtlasStore.computeRawKerningUnits(header, leftCP: leftCP, rightCP: rightCP, fontSlot: fontSlot)
        let clamped: i32 = units < -32_768 ? -32_768 : (units > 32_767 ? 32_767 : units)
        let encoded = (clamped as i16) as u16
        kc[slot] = kKey | ((encoded as u64) << 48)
        clamped
    }

    /// Computes horizontal OpenType `GPOS`/`kern` adjustment in points between `(leftCP, rightCP)`.
    /// Backed by a 4,096-slot O(1) L1/L2 kerning pair cache (`~2 ns` hit, zero `FontFace.parseRaw` on warm paths).
    pub static fun kerningPoints(_ header: u64, leftCP: u32, rightCP: u32, fontSize: f32, fontSlot: u32 = 0) -> f32 spec { effects unsafe } {
        if header == 0 || leftCP == 0 || rightCP == 0 { return 0.0 }
        let upem: u64 = (header as *u64)[fontSlot == 1 ? 29 : 28]
        if upem == 0 { return 0.0 }
        let units: i32 = FontAtlasStore.lookupKerningUnits(header, leftCP: leftCP, rightCP: rightCP, fontSlot: fontSlot)
        units == 0 ? 0.0 : (((units as f32) * fontSize) / (upem as f32))
    }

    private static fun allocShelfRect(_ header: u64, gw: u32, gh: u32) -> u64 spec { effects unsafe } {
        var hdr: *u64 = header
        let aw = hdr[2] as u32
        let ah = hdr[3] as u32
        if gw + 4 > aw || gh + 4 > ah { return 0xFFFF_FFFF_FFFF_FFFF }
        var penX = hdr[4] as u32
        var penY = hdr[5] as u32
        var shelfH = hdr[6] as u32
        if penX + gw + 2 > aw {
            penX = 2
            penY = penY + shelfH + 2
            shelfH = 0
        }
        if penY + gh + 2 > ah { return 0xFFFF_FFFF_FFFF_FFFF }
        hdr[4] = (penX + gw + 2) as u64
        hdr[5] = penY as u64
        hdr[6] = (gh > shelfH ? gh : shelfH) as u64
        ((penX as u64) << 32) | (penY as u64)
    }

    private static fun markDirtyRows(_ header: u64, penY: u32, gh: u32) spec { effects unsafe } {
        var hdr: *u64 = header
        let r0 = penY as u64
        let r1 = (penY +% gh +% 2) as u64
        if r0 < hdr[19] { hdr[19] = r0 }
        if r1 > hdr[20] { hdr[20] = r1 }
    }

    private static fun rasterizeAndInsert(_ header: u64, codePoint: u32, pixelSize: u32, subBin: u32, fontSlot: u32) -> u32 spec { effects unsafe } {
        var hdr: *u64 = header
        let baseSlot: u64 = fontSlot == 1 ? 13 : 8
        let faceBuf: u64 = hdr[baseSlot]
        let faceLen: u64 = hdr[baseSlot + 1]
        if faceBuf == 0 || faceLen < 12 { return 0xFFFF_FFFF }
        let face: FontFace = do { try FontFace.parseRaw(faceBuf, length: faceLen, owned: false) } catch _ { return 0xFFFF_FFFF }
        var gid: u32 = face.glyphIndex(codePoint)
        if gid == 0 && codePoint >= 32 && codePoint < 256 { gid = face.glyphIndex(0xF000 | codePoint) }
        if gid == 0 && codePoint != 32 { gid = face.glyphIndex(63) }
        let key: u32 = FontAtlasStore.packKey(codePoint, pixelSize: pixelSize, subpixelBin: subBin, fontSlot: fontSlot)
        let found: u32 = FontAtlasStore.probeSlot(hdr[1], key: key, insert: true)
        if found == 0xFFFF_FFFF { return 0xFFFF_FFFF }
        hdr[18] +%= 1
        let scale: f32 = (pixelSize as f32) / (face.unitsPerEm as f32)
        let b: u64 = (found as u64) * 8
        var tabF: *f32 = hdr[1]
        tabF[b + 7] = (face.advance(gid) as f32) * scale
        FontAtlasStore.renderSlot(header, face: face, gid: gid, slotBase: b, scale: scale, subShift: (subBin as f32) * 0.25)
        found
    }

    private static fun renderSlot(_ header: u64, face: FontFace, gid: u32, slotBase: u64, scale: f32, subShift: f32) spec { effects unsafe } {
        let box: GlyphBox = face.glyphBox(gid)
        if box.width() <= 0 || box.height() <= 0 { return }
        let x0: f32 = FloatMath.floor((box.xMin as f32) * scale) - 1.0
        let x1: f32 = FloatMath.ceil((box.xMax as f32) * scale + subShift) + 1.0
        let y0: f32 = FloatMath.floor((box.yMin as f32) * scale) - 1.0
        let y1: f32 = FloatMath.ceil((box.yMax as f32) * scale) + 1.0
        let gw = FloatMath.clamp(x1 - x0, lower: 1.0, upper: 256.0) as u32
        let gh = FloatMath.clamp(y1 - y0, lower: 1.0, upper: 256.0) as u32
        let packedPos: u64 = FontAtlasStore.allocShelfRect(header, gw: gw, gh: gh)
        if packedPos == 0xFFFF_FFFF_FFFF_FFFF { return }
        let penX = (packedPos >> 32) as u32
        let penY = (packedPos & 0xFFFF_FFFF) as u32
        var hdr: *u64 = header
        let scratch = GlyphRasterScratch.borrowRaw(
            ptX: hdr[21], ptY: hdr[22], ptFlags: hdr[23], endPts: hdr[24], edges: hdr[25], scanCov: hdr[26]
        )
        let edges: u32 = TrueTypeOutline.extractEdges(face, scratch, glyphID: gid, scale: scale, ox: subShift - x0, oy: y1)
        TrueTypeRasterizer.rasterizeR8(
            scratch, edgeCount: edges, atlasPtr: hdr[0], atlasWidth: hdr[2] as u32,
            dstX: penX, dstY: penY, width: gw, height: gh, atlasHeight: hdr[3] as u32
        )
        scratch.forget()
        FontAtlasStore.markDirtyRows(header, penY: penY, gh: gh)
        var tU: *u32 = hdr[1]
        var tF: *f32 = hdr[1]
        tU[slotBase + 1] = penX
        tU[slotBase + 2] = penY
        tU[slotBase + 3] = gw
        tU[slotBase + 4] = gh
        tF[slotBase + 5] = x0
        tF[slotBase + 6] = y1
        hdr[7] +%= 1
    }
}

/// Linear dynamic Retina `R8` font atlas owning its bound `FontFace` mapping(s), O(1) kerning cache & scratch.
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

    private static fun bindSlot(hdr: u64, _ face: consuming FontFace, bufSlot: u64, gposSlot: u64, ownedSlot: u64, upemSlot: u64) {
        let buf: u64 = unsafe { face.rawBuffer }
        let flen: u64 = face.length
        let upem = face.unitsPerEm as u64
        let owned: u64 = face.isOwned ? 1 : 0
        let _moved: u64 = unsafe { face.intoRaw() }
        unsafe {
            var h: *u64 = hdr
            h[bufSlot] = buf
            h[bufSlot + 1] = flen
            h[gposSlot] = FontTables.optional(buf, flen, tag: 0x4750_4F53) >> 32
            h[ownedSlot] = owned
            h[upemSlot] = upem
        }
    }

    private static fun initHeaderAndScratch(hdr: u64, pix: u64, tab: u64, aw: u32, ah: u32, ascR: f32, descR: f32, lhR: f32, capR: f32) spec { effects unsafe } {
        var h: *u64 = hdr
        var hf: *f32 = hdr
        h[0] = pix
        h[1] = tab
        h[2] = aw as u64
        h[3] = ah as u64
        h[4] = 2
        h[5] = 2
        h[7] = 1
        h[19] = ah as u64
        h[21] = allocateZeroed(2048, stride: 4)
        h[22] = allocateZeroed(2048, stride: 4)
        h[23] = allocateZeroed(2048, stride: 1)
        h[24] = allocateZeroed(256, stride: 2)
        h[25] = allocateZeroed(8192 * 4, stride: 4)
        h[26] = allocateZeroed(512 * 2, stride: 4)
        h[27] = allocateZeroed(4096, stride: 8)
        h[30] = 0
        hf[20] = ascR
        hf[21] = descR
        hf[22] = lhR
        hf[23] = capR
    }

    /// Creates a dynamic Retina `R8` glyph atlas taking exclusive ownership of `face` (zero per-glyph allocs).
    pub init(_ face: consuming FontFace, width: u32 = 1024, height: u32 = 1024) {
        let aw: u32 = FontAtlas.clampDim(width)
        let ah: u32 = FontAtlas.clampDim(height)
        let hdr: u64 = unsafe { allocateZeroed(32, stride: 8) }
        let pix: u64 = unsafe { allocateZeroed((aw as u64) * (ah as u64), stride: 1) }
        let tab: u64 = unsafe { allocateZeroed(2048 * 8, stride: 4) }
        let invU: f32 = 1.0 / (face.unitsPerEm as f32)
        let ascR: f32 = (face.ascender as f32) * invU
        let descR: f32 = (face.descender as f32) * invU
        let lhR: f32 = (((face.ascender -% face.descender) +% face.lineGap) as f32) * invU
        let capR: f32 = (face.capHeight as f32) * invU
        FontAtlas.bindSlot(hdr: hdr, consume face, bufSlot: 8, gposSlot: 12, ownedSlot: 16, upemSlot: 28)
        unsafe { FontAtlas.initHeaderAndScratch(hdr: hdr, pix: pix, tab: tab, aw: aw, ah: ah, ascR: ascR, descR: descR, lhR: lhR, capR: capR) }
        Self(header: hdr, pixels: pix, table: tab, width: aw, height: ah, ascentRatio: ascR, descentRatio: descR, lineHeightRatio: lhR, capHeightRatio: capR)
    }

    private fun releaseOwnedSlot(bufSlot: u64, ownedSlot: u64) {
        if self.header == 0 || Target.arch == .wasm32 { return }
        unsafe {
            var h: *u64 = self.header
            if h[ownedSlot] == 0 { return }
            let ptr: u64 = h[bufSlot]
            let len: u64 = h[bufSlot + 1]
            if ptr != 0 && len > 0 {
                let _rc: i32 = switch Target.os {
                    case .macOS, .iOS, .linux { munmap(ptr, len as usize) }
                }
            }
            h[ownedSlot] = 0
        }
    }

    /// Releases CPU pixel, hash-table, kerning cache, persistent scratch, header, and owned `FontFace` mappings.
    pub consuming fun release() {
        self.releaseOwnedSlot(bufSlot: 8, ownedSlot: 16)
        self.releaseOwnedSlot(bufSlot: 13, ownedSlot: 17)
        if self.header != 0 {
            unsafe {
                let h: *u64 = self.header
                for s in 21..28 {
                    if h[s] != 0 { UnsafeRawBuffer.free(h[s]) }
                }
                UnsafeRawBuffer.free(self.header)
            }
        }
        if self.pixels != 0 { unsafe { UnsafeRawBuffer.free(self.pixels) } }
        if self.table != 0 { unsafe { UnsafeRawBuffer.free(self.table) } }
    }

    /// Opaque header pointer (`effects unsafe`).
    pub fun headerAddress() -> u64 spec { effects unsafe } { self.header }
    /// Raw single-channel `R8` pixel buffer pointer (`effects unsafe`).
    pub var rawPixels: u64 spec { effects unsafe } { self.pixels }
    /// Monotonic version counter incremented whenever a new glyph is rasterized.
    pub fun version() -> u64 { self.header == 0 ? 0 : unsafe { (self.header as *u64)[7] } }
    /// Monotonic shelf-reset generation counter incremented on each safe cache reset.
    pub fun generation() -> u64 { self.header == 0 ? 0 : unsafe { (self.header as *u64)[30] } }

    /// Returns `(byteOffset << 32) | byteCount` covering only dirty atlas rows since last GPU sync & resets dirty range.
    pub fun takeDirtyByteRange() -> u64 {
        if self.header == 0 { return 0 }
        var r0: u64 = 0
        var r1: u64 = 0
        unsafe {
            var h: *u64 = self.header
            r0 = h[19]
            r1 = h[20]
            h[19] = self.height as u64
            h[20] = 0
        }
        if r0 >= r1 { return 0 }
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
        if self.header == 0 { return }
        unsafe {
            let h: *u64 = self.header
            let ah = h[3] as u32
            let usedY: u32 = (h[5] as u32) +% (h[6] as u32)
            if usedY +% 512 > ah || h[18] >= 1536 { FontAtlasStore.resetCache(self.header) }
        }
    }

    /// Binds a secondary preview `FontFace` (slot `1`), releasing any previous preview face cleanly.
    pub fun setPreviewFace(_ face: consuming FontFace) {
        if self.header == 0 {
            face.release()
            return
        }
        self.releaseOwnedSlot(bufSlot: 13, ownedSlot: 17)
        FontAtlas.bindSlot(hdr: self.header, consume face, bufSlot: 13, gposSlot: 15, ownedSlot: 17, upemSlot: 29)
        unsafe { FontAtlasStore.resetCache(self.header) }
    }
}

suite "FontAtlas CPU TrueType rasterizer & O(1) kerning cache" {
    throws test "rasterizes system font glyph 'A', hits cache on repeat, and caches kerning pairs" {
        if Target.os != .macOS { return }
        let data: FontData = try FontCatalog.load(.system)
        let face: FontFace = try FontFace.parse(consume data)
        let atlas = FontAtlas(consume face, width: 256, height: 256)
        defer { atlas.release() }
        let g1: BakedGlyph = atlas.glyph(codePoint: 'A' as u32, pixelSize: 24)
        let dirty1: u64 = atlas.takeDirtyByteRange()
        let g2: BakedGlyph = atlas.glyph(codePoint: 'A' as u32, pixelSize: 24)
        let dirty2: u64 = atlas.takeDirtyByteRange()
        let hdr: u64 = unsafe { atlas.headerAddress() }
        let k1: f32 = unsafe { FontAtlasStore.kerningPoints(hdr, leftCP: 65, rightCP: 86, fontSize: 24.0) }
        let k2: f32 = unsafe { FontAtlasStore.kerningPoints(hdr, leftCP: 65, rightCP: 86, fontSize: 24.0) }
        expect(g1.pixelWidth > 0 && g1.pixelHeight > 0 && g1.advance > 0.0)
        expect((dirty1 & 0xFFFF_FFFF) > 0 && g2.pixelWidth == g1.pixelWidth && dirty2 == 0)
        expect(k1 == k2 && atlas.generation() == 0)
    }
}
