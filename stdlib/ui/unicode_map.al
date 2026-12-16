/// Full-Unicode `cmap` coverage & 256-bucket Unicode minimap (`UnicodeCoverage`)
/// plus Retina-snapped multi-slot TrueType text & glyph rendering (`FontDraw`).
mod al.std.ui.unicode_map

use al.std.ui.float_math
use al.std.ui.font
use al.std.ui.font_discovery
use al.std.ui.font_io
use al.std.ui.font_raster
use al.std.ui.geometry
use al.std.ui.render
use al.std.ui.text_layout

/// Complete Unicode character coverage & 256-bucket Unicode minimap for any `FontFace`.
pub linear struct UnicodeCoverage {
    let codePoints: u64
    let buckets: u64
    let bucketFirstIdx: u64
    let meta: u64

    /// Maps any Unicode scalar value `U+0000..U+10FFFF` to a minimap bucket `0..255`
    /// (`0..191` = BMP `U+0000..U+FFFF` at 342 cps/bucket; `192..255` = Supplementary `U+10000..U+10FFFF`).
    pub fun bucketForCodePoint(_ cp: u32) -> u32 {
        if cp < 0x1_0000 {
            let b: u32 = (cp *% 192) / 65_536
            return b < 192 ? b : 191
        }
        if cp >= 0x10_FFFF { return 255 }
        let sup: u32 = cp -% 0x1_0000
        let b: u32 = 192 +% ((sup *% 64) / 1_048_576)
        b < 256 ? b : 255
    }

    private fun blockNameHigh(_ cp: u32) -> Str {
        if cp < 0x2200 { return "Letterlike & Arrows" }
        if cp < 0x2400 { return "Math & Technical" }
        if cp < 0x2700 { return "Box & Geometric" }
        if cp < 0x3000 { return "Dingbats & Symbols" }
        if cp < 0xE000 { return "CJK & Hangul" }
        cp < 0x1_0000 ? "PUA & Presentation" : "Supplementary Plane"
    }

    /// Human-readable Unicode block name for live inspector display.
    pub fun blockName(_ cp: u32) -> Str {
        if cp >= 0x2100 { return UnicodeCoverage.blockNameHigh(cp) }
        if cp < 0x0080 { return "Basic Latin" }
        if cp < 0x0100 { return "Latin-1 Supplement" }
        if cp < 0x0250 { return "Latin Extended" }
        if cp < 0x0400 { return "IPA & Greek" }
        if cp < 0x0530 { return "Cyrillic" }
        if cp < 0x0700 { return "Hebrew & Arabic" }
        cp < 0x2000 ? "World Scripts" : "Punctuation & Currency"
    }

    private fun scanRange(_ face: FontFace, startCP: u32, endCP: u32, cps: u64, bkts: u64, firsts: u64, state: u64) {
        var total: u32 = UnsafeRawBuffer.load<u32>(state, at: 0)
        var maxD: u32 = UnsafeRawBuffer.load<u32>(state, at: 1)
        var c: u32 = startCP
        for c < endCP limit 65_536 {
            if (c < 0xD800 || c > 0xDFFF) && face.glyphIndex(c) != 0 && total < 65_536 {
                UnsafeRawBuffer.store<u32>(cps, at: total as u64, c)
                let b: u32 = UnicodeCoverage.bucketForCodePoint(c)
                let nextD: u32 = UnsafeRawBuffer.load<u32>(bkts, at: b as u64) +% 1
                UnsafeRawBuffer.store<u32>(bkts, at: b as u64, nextD)
                if nextD > maxD { maxD = nextD }
                if UnsafeRawBuffer.load<u32>(firsts, at: b as u64) == 0xFFFF_FFFF {
                    UnsafeRawBuffer.store<u32>(firsts, at: b as u64, total)
                }
                total = total +% 1
            }
            c = c +% 1
        }
        UnsafeRawBuffer.store<u32>(state, at: 0, total)
        UnsafeRawBuffer.store<u32>(state, at: 1, maxD)
    }

    /// Allocates reusable buffers for Unicode coverage & 256-bucket minimap (zero realloc on font switch).
    pub fun empty() -> UnicodeCoverage {
        let m: u64 = allocateZeroed(4, stride: 4)
        UnsafeRawBuffer.store<u32>(m, at: 1, 1)
        UnicodeCoverage(
            codePoints: allocateZeroed(65_536, stride: 4),
            buckets: allocateZeroed(256, stride: 4),
            bucketFirstIdx: allocateZeroed(256, stride: 4),
            meta: m
        )
    }

    /// Recomputes complete sorted Unicode coverage & 256-bucket density minimap in-place from `face`.
    pub fun reload(self, _ face: FontFace) {
        if self.codePoints == 0 || self.buckets == 0 || self.bucketFirstIdx == 0 || self.meta == 0 { return }
        for i in 0..256 {
            UnsafeRawBuffer.store<u32>(self.buckets, at: i as u64, 0)
            UnsafeRawBuffer.store<u32>(self.bucketFirstIdx, at: i as u64, 0xFFFF_FFFF)
        }
        UnsafeRawBuffer.store<u32>(self.meta, at: 0, 0)
        UnsafeRawBuffer.store<u32>(self.meta, at: 1, 1)
        UnicodeCoverage.scanRange(face, startCP: 32, endCP: 65_536, cps: self.codePoints, bkts: self.buckets, firsts: self.bucketFirstIdx, state: self.meta)
        UnicodeCoverage.scanRange(face, startCP: 0x1_0000, endCP: 0x2_0000, cps: self.codePoints, bkts: self.buckets, firsts: self.bucketFirstIdx, state: self.meta)
        var lastValid: u32 = 0
        for i in 0..256 {
            let v: u32 = UnsafeRawBuffer.load<u32>(self.bucketFirstIdx, at: i as u64)
            if v != 0xFFFF_FFFF { lastValid = v } else { UnsafeRawBuffer.store<u32>(self.bucketFirstIdx, at: i as u64, lastValid) }
        }
    }

    /// Builds complete sorted Unicode coverage & 256-bucket density minimap directly from `face`.
    pub fun build(_ face: FontFace) -> UnicodeCoverage {
        let cov: UnicodeCoverage = UnicodeCoverage.empty()
        cov.reload(face)
        cov
    }

    /// Releases coverage and minimap buffers cleanly.
    pub fun release(move self) {
        if self.codePoints != 0 { UnsafeRawBuffer.free(self.codePoints) }
        if self.buckets != 0 { UnsafeRawBuffer.free(self.buckets) }
        if self.bucketFirstIdx != 0 { UnsafeRawBuffer.free(self.bucketFirstIdx) }
        if self.meta != 0 { UnsafeRawBuffer.free(self.meta) }
    }

    /// Total number of mapped Unicode scalar values in the active font.
    pub fun count(self) -> u32 { self.meta == 0 ? 0 : UnsafeRawBuffer.load<u32>(self.meta, at: 0) }

    /// Maximum mapped character density across all 256 minimap buckets (`>= 1`).
    pub fun maxBucketDensity(self) -> u32 { self.meta == 0 ? 1 : UnsafeRawBuffer.load<u32>(self.meta, at: 1) }

    /// Returns the `index`-th compatible Unicode scalar value (`0` if out of bounds).
    pub fun codePointAt(self, _ index: u32) -> u32 {
        index >= self.count() ? 0 : UnsafeRawBuffer.load<u32>(self.codePoints, at: index as u64)
    }

    /// Returns the mapped glyph count inside minimap bucket `0..255`.
    pub fun bucketDensity(self, _ bucket: u32) -> u32 {
        bucket >= 256 ? 0 : UnsafeRawBuffer.load<u32>(self.buckets, at: bucket as u64)
    }

    /// Returns the first character index at or before minimap bucket `0..255` (for click/drag scrubbing).
    pub fun jumpIndexForBucket(self, _ bucket: u32) -> u32 {
        bucket >= 256 ? 0 : UnsafeRawBuffer.load<u32>(self.bucketFirstIdx, at: bucket as u64)
    }
}

/// 1:1 Retina pixel-snapped TrueType text & glyph renderer for `DisplayList` supporting dual `FontAtlas` slots.
pub struct FontDraw {
    private fun snap(_ v: f32, scale: f32) -> f32 { FloatMath.floor(v * scale + 0.5) / scale }

    private fun pxSize(_ fontSize: f32, scale: f32) -> u32 {
        FloatMath.clamp(FloatMath.floor(fontSize * scale + 0.5), lower: 8.0, upper: 256.0) as u32
    }

    /// Draws a single Unicode scalar `cp` centered inside `box` using `fontSlot` (`0` UI chrome, `1` preview font).
    pub fun drawCodePointCentered(
        _ dl: DisplayList, _ atlas: FontAtlas, cp: u32, box: Rect, fontSize: f32,
        rgba: u32, scale: f32 = 2.0, fontSlot: u32 = 1
    ) {
        let px: u32 = FontDraw.pxSize(fontSize, scale: scale)
        let invS: f32 = 1.0 / FloatMath.max(scale, 1.0)
        let g: BakedGlyph = atlas.glyph(codePoint: cp, pixelSize: px, fontSlot: fontSlot)
        if g.pixelWidth == 0 || g.pixelHeight == 0 { return }
        let gw: f32 = (g.pixelWidth as f32) * invS
        let gh: f32 = (g.pixelHeight as f32) * invS
        let gx: f32 = FontDraw.snap(box.x + (box.width - gw) * 0.5, scale: scale)
        let gy: f32 = FontDraw.snap(box.y + (box.height - gh) * 0.5, scale: scale)
        let _ok: bool = dl.glyph(
            Rect(x: gx, y: gy, width: gw, height: gh), color: rgba,
            atlasX: g.atlasX, atlasY: g.atlasY, sourceWidth: g.pixelWidth, sourceHeight: g.pixelHeight
        )
    }

    /// Draws UTF-8 byte span `bytes[0..count]` starting at `(x, baselineY)` with GPOS kerning & Retina snapping.
    pub fun drawBytes(
        _ dl: DisplayList, _ atlas: FontAtlas, _ bytes: Span<u8>, count: usize,
        x: f32, baselineY: f32, fontSize: f32, rgba: u32,
        scale: f32 = 2.0, fontSlot: u32 = 0, maxWidth: f32 = 100_000.0
    ) -> f32 {
        let px: u32 = FontDraw.pxSize(fontSize, scale: scale)
        let invS: f32 = 1.0 / FloatMath.max(scale, 1.0)
        let base: f32 = FontDraw.snap(baselineY, scale: scale)
        let hdr: u64 = atlas.headerAddress()
        let lim: usize = count <= bytes.count ? count : bytes.count
        var pos: usize = 0
        var prevCP: u32 = 0
        var penX: f32 = x
        for pos < lim limit 512 {
            let sc: UTF8Scalar = UTF8Decoder.nextSpan(bytes, at: pos)
            if sc.byteLength == 0 { break }
            if prevCP != 0 {
                penX = penX + FontAtlasStore.kerningPoints(hdr, leftCP: prevCP, rightCP: sc.codePoint, fontSize: fontSize, fontSlot: fontSlot)
            }
            let g: BakedGlyph = atlas.glyph(codePoint: sc.codePoint, pixelSize: px, fontSlot: fontSlot)
            if (penX - x) + g.advance * invS > maxWidth { break }
            if g.pixelWidth > 0 && g.pixelHeight > 0 {
                let gx: f32 = FontDraw.snap(penX + g.bearingX * invS, scale: scale)
                let gy: f32 = FontDraw.snap(base - g.bearingY * invS, scale: scale)
                let _ok: bool = dl.glyph(
                    Rect(x: gx, y: gy, width: (g.pixelWidth as f32) * invS, height: (g.pixelHeight as f32) * invS),
                    color: rgba, atlasX: g.atlasX, atlasY: g.atlasY,
                    sourceWidth: g.pixelWidth, sourceHeight: g.pixelHeight
                )
            }
            penX = penX + g.advance * invS
            prevCP = sc.codePoint
            pos += sc.byteLength as usize
        }
        penX - x
    }

    /// Draws a UTF-8 `Str` literal starting at `(x, baselineY)` with GPOS kerning & 1:1 Retina snapping.
    pub fun drawText(
        _ dl: DisplayList, _ atlas: FontAtlas, _ text: Str,
        x: f32, baselineY: f32, fontSize: f32, rgba: u32,
        scale: f32 = 2.0, fontSlot: u32 = 0, maxWidth: f32 = 100_000.0
    ) -> f32 {
        var buf = Span<u8>(capacity: 256)
        var n: usize = 0
        for i in 0..256 {
            let b: u8 = UnsafeRawBuffer.stringByte(text, at: i as u64)
            if b == 0 { break }
            buf[i] = b
            n = i + 1
        }
        FontDraw.drawBytes(dl, atlas, buf, count: n, x: x, baselineY: baselineY, fontSize: fontSize, rgba: rgba, scale: scale, fontSlot: fontSlot, maxWidth: maxWidth)
    }

    /// Formats a Unicode scalar value as `"U+XXXX"` (or `"U+XXXXX"`) into `out`; returns byte count.
    pub fun formatCodePoint(_ cp: u32, mut out: Span<u8>) -> usize {
        if out.count < 8 { return 0 }
        out[0] = 85
        out[1] = 43
        let digits: usize = cp > 0xFFFF ? 5 : 4
        for i in 0..digits {
            let shift: u32 = ((digits - 1 - i) as u32) * 4
            let nib: u32 = (cp >> shift) & 15
            out[2 + i] = (nib < 10 ? (48 + nib) : (55 + nib)) as u8
        }
        2 + digits
    }

    /// Formats an unsigned integer `value` into decimal ASCII inside `out`; returns byte count.
    pub fun formatU32(_ value: u32, mut out: Span<u8>) -> usize {
        if out.count == 0 { return 0 }
        if value == 0 { out[0] = 48; return 1 }
        var rev = Span<u8>(capacity: 12)
        var n: usize = 0
        var v: u32 = value
        for v > 0 limit 12 {
            rev[n] = (48 + (v % 10)) as u8
            v = v / 10
            n += 1
        }
        let lim: usize = n < out.count ? n : out.count
        for i in 0..lim { out[i] = rev[n - 1 - i] }
        lim
    }
}

suite "Pure-al System Font Discovery & Full-Unicode Minimap Coverage" {
    throws test "discovers macOS Typefaces & computes full-Unicode coverage + 256-bucket minimap" {
        let idx: SystemFontIndex = SystemFontIndex.scanMacOS()
        defer { idx.release() }
        let data: FontData = try idx.loadFontData(familyIdx: 0, faceIdx: 0)
        let face: FontFace = try FontFace.parse(move data)
        defer { face.release() }
        let cov: UnicodeCoverage = UnicodeCoverage.build(face)
        defer { cov.release() }
        var hex = Span<u8>(capacity: 12)
        let hl: usize = FontDraw.formatCodePoint(0x2192, mut hex)
        idx.familyCount() >= 20 && idx.fontCount() >= 30 && cov.count() >= 50
            && cov.maxBucketDensity() >= 1 && hl == 6 && hex[0] == 85 && hex[2] == 50
    }
}
