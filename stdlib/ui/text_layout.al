/// Pure-`al` CoreText-equivalent UTF-8 text shaper, line measurement, caret hit-testing,
/// and greedy word-wrapping engine (`al.std.ui.text_layout`, zero CoreText / zero allocation).
mod al.std.ui.text_layout

use al.std.ui.float_math
use al.std.ui.font
use al.std.ui.font_io
use al.std.ui.font_raster

/// Decoded Unicode scalar value plus byte advance (`1..4`).
pub struct UTF8Scalar {
    pub let codePoint: u32
    pub let byteLength: u32
}

/// Zero-allocation UTF-8 scalar decoder over raw memory or `Span<u8>`.
pub struct UTF8Decoder {
    private fun isCont(_ b: u32) -> bool { (b & 0xC0) == 0x80 }

    private fun isValid3(_ cp: u32) -> bool { cp >= 0x0800 && (cp < 0xD800 || cp > 0xDFFF) }

    private fun decode3(_ b0: u32, _ b1: u32, _ b2: u32) -> UTF8Scalar {
        if !UTF8Decoder.isCont(b1) || !UTF8Decoder.isCont(b2) { return UTF8Scalar(codePoint: 0xFFFD, byteLength: 1) }
        let cp: u32 = ((b0 & 0x0F) << 12) | ((b1 & 0x3F) << 6) | (b2 & 0x3F)
        UTF8Decoder.isValid3(cp) ? UTF8Scalar(codePoint: cp, byteLength: 3) : UTF8Scalar(codePoint: 0xFFFD, byteLength: 1)
    }

    private fun decode3Or4(_ b0: u32, _ b1: u32, _ b2: u32, _ b3: u32, avail: u32) -> UTF8Scalar {
        if avail >= 3 && b0 >= 0xE0 && b0 <= 0xEF { return UTF8Decoder.decode3(b0, b1, b2) }
        if avail >= 4 && b0 >= 0xF0 && b0 <= 0xF4 && UTF8Decoder.isCont(b1) && UTF8Decoder.isCont(b2) && UTF8Decoder.isCont(b3) {
            let cp: u32 = ((b0 & 0x07) << 18) | ((b1 & 0x3F) << 12) | ((b2 & 0x3F) << 6) | (b3 & 0x3F)
            if cp >= 0x1_0000 && cp <= 0x10_FFFF { return UTF8Scalar(codePoint: cp, byteLength: 4) }
        }
        UTF8Scalar(codePoint: 0xFFFD, byteLength: 1)
    }

    private fun decode4(_ b0: u32, _ b1: u32, _ b2: u32, _ b3: u32, avail: u32) -> UTF8Scalar {
        if b0 < 0x80 { return UTF8Scalar(codePoint: b0, byteLength: 1) }
        if b0 >= 0xC2 && b0 <= 0xDF && avail >= 2 && (b1 & 0xC0) == 0x80 {
            return UTF8Scalar(codePoint: ((b0 & 0x1F) << 6) | (b1 & 0x3F), byteLength: 2)
        }
        UTF8Decoder.decode3Or4(b0, b1, b2, b3, avail: avail)
    }

    /// Decodes one UTF-8 scalar from raw buffer `buf[offset..limit]`; invalid bytes yield `U+FFFD`.
    pub fun nextRaw(_ buf: u64, _ offset: u32, _ limit: u32) -> UTF8Scalar
    spec { effects unsafe } {
        if buf == 0 || offset >= limit { return UTF8Scalar(codePoint: 0, byteLength: 0) }
        let avail: u32 = limit - offset
        let b0: u32 = UnsafeRawBuffer.load<u8>(buf, at: offset as u64) as u32
        let b1: u32 = avail >= 2 ? (UnsafeRawBuffer.load<u8>(buf, at: (offset + 1) as u64) as u32) : 0
        let b2: u32 = avail >= 3 ? (UnsafeRawBuffer.load<u8>(buf, at: (offset + 2) as u64) as u32) : 0
        let b3: u32 = avail >= 4 ? (UnsafeRawBuffer.load<u8>(buf, at: (offset + 3) as u64) as u32) : 0
        UTF8Decoder.decode4(b0, b1, b2, b3, avail: avail)
    }

    /// Decodes one UTF-8 scalar from a safe `Span<u8>` at `offset`.
    pub fun nextSpan(_ bytes: Span<u8>, at offset: usize) -> UTF8Scalar {
        if offset >= bytes.count { return UTF8Scalar(codePoint: 0, byteLength: 0) }
        let avail: usize = bytes.count - offset
        let b0: u32 = bytes[offset] as u32
        let b1: u32 = avail >= 2 ? (bytes[offset + 1] as u32) : 0
        let b2: u32 = avail >= 3 ? (bytes[offset + 2] as u32) : 0
        let b3: u32 = avail >= 4 ? (bytes[offset + 3] as u32) : 0
        UTF8Decoder.decode4(b0, b1, b2, b3, avail: avail > 4 ? 4 : (avail as u32))
    }
}

/// Measured wrapped line range `[byteStart ..< byteEnd)` (CoreText `CTLine` equivalent).
pub struct TextLine {
    pub let byteStart: usize
    pub let byteEnd: usize
    pub let nextLineStart: usize
    pub let width: f32
    pub let glyphCount: u32
}

/// CoreText `CTLine` / `CTTypesetter` / `CTFramesetter` equivalent over dynamic `FontAtlas` & OpenType `GPOS`.
pub struct TextLayout {
    private fun pxForPt(_ fontSize: f32, backingScale: f32) -> u32 {
        FloatMath.clamp(FloatMath.floor(fontSize * backingScale + 0.5), lower: 8.0, upper: 256.0) as u32
    }

    /// Measures proportional UTF-8 string width in points (including OpenType `GPOS`/`kern` + `tracking`).
    pub fun measureWidth(
        _ atlas: FontAtlas,
        _ bytes: Span<u8>,
        fontSize: f32,
        tracking: f32 = 0.0,
        backingScale: f32 = 2.0
    ) -> f32 {
        let px: u32 = TextLayout.pxForPt(fontSize, backingScale: backingScale)
        let invS: f32 = 1.0 / FloatMath.max(backingScale, 1.0)
        let hdr: u64 = atlas.headerAddress()
        var pos: usize = 0
        var prevCP: u32 = 0
        var width: f32 = 0.0
        for pos < bytes.count limit 4096 {
            let sc: UTF8Scalar = UTF8Decoder.nextSpan(bytes, at: pos)
            if sc.byteLength == 0 { break }
            if prevCP != 0 {
                let k: f32 = FontAtlasStore.kerningPoints(
                    hdr, leftCP: prevCP, rightCP: sc.codePoint, fontSize: fontSize
                )
                width = width + k + tracking
            }
            width = width + atlas.glyph(codePoint: sc.codePoint, pixelSize: px).advance * invS
            prevCP = sc.codePoint
            pos += sc.byteLength as usize
        }
        width
    }

    /// Hit-tests local `x` into a UTF-8 byte boundary caret index (`CTLineGetStringIndexForPosition`).
    pub fun caretByteIndex(
        _ atlas: FontAtlas,
        _ bytes: Span<u8>,
        fontSize: f32,
        atX: f32,
        backingScale: f32 = 2.0
    ) -> usize {
        if atX <= 0.0 { return 0 }
        let px: u32 = TextLayout.pxForPt(fontSize, backingScale: backingScale)
        let invS: f32 = 1.0 / FloatMath.max(backingScale, 1.0)
        let hdr: u64 = atlas.headerAddress()
        var pos: usize = 0
        var prevCP: u32 = 0
        var penX: f32 = 0.0
        for pos < bytes.count limit 4096 {
            let sc: UTF8Scalar = UTF8Decoder.nextSpan(bytes, at: pos)
            if sc.byteLength == 0 { break }
            let kern: f32 = prevCP != 0
            ? FontAtlasStore.kerningPoints(hdr, leftCP: prevCP, rightCP: sc.codePoint, fontSize: fontSize)
            : 0.0
            let adv: f32 = atlas.glyph(codePoint: sc.codePoint, pixelSize: px).advance * invS + kern
            if atX < penX + adv * 0.5 { return pos }
            penX = penX + adv
            prevCP = sc.codePoint
            pos += sc.byteLength as usize
        }
        bytes.count
    }

    /// Returns the caret X offset in points for `byteIndex` (`CTLineGetOffsetForStringIndex`).
    pub fun caretOffset(
        _ atlas: FontAtlas,
        _ bytes: Span<u8>,
        fontSize: f32,
        byteIndex: usize,
        backingScale: f32 = 2.0
    ) -> f32 {
        let px: u32 = TextLayout.pxForPt(fontSize, backingScale: backingScale)
        let invS: f32 = 1.0 / FloatMath.max(backingScale, 1.0)
        let hdr: u64 = atlas.headerAddress()
        let target: usize = byteIndex <= bytes.count ? byteIndex : bytes.count
        var pos: usize = 0
        var prevCP: u32 = 0
        var penX: f32 = 0.0
        for pos < target limit 4096 {
            let sc: UTF8Scalar = UTF8Decoder.nextSpan(bytes, at: pos)
            if sc.byteLength == 0 { break }
            if prevCP != 0 {
                let k: f32 = FontAtlasStore.kerningPoints(
                    hdr, leftCP: prevCP, rightCP: sc.codePoint, fontSize: fontSize
                )
                penX = penX + k
            }
            penX = penX + atlas.glyph(codePoint: sc.codePoint, pixelSize: px).advance * invS
            prevCP = sc.codePoint
            pos += sc.byteLength as usize
        }
        penX
    }

    private fun stepAdvance(
        _ atlas: FontAtlas,
        hdr: u64,
        prevCP: u32,
        cp: u32,
        fontSize: f32,
        px: u32,
        invS: f32
    ) -> f32 {
        let kern: f32 = prevCP != 0
            ? FontAtlasStore.kerningPoints(hdr, leftCP: prevCP, rightCP: cp, fontSize: fontSize)
            : 0.0
        atlas.glyph(codePoint: cp, pixelSize: px).advance * invS + kern
    }

    /// Computes the next greedy word-wrapped `TextLine` starting at `start` within `maxWidth`.
    pub fun nextWrappedLine(
        _ atlas: FontAtlas,
        _ bytes: Span<u8>,
        from start: usize,
        maxWidth: f32,
        fontSize: f32,
        backingScale: f32 = 2.0
    ) -> TextLine {
        let px: u32 = TextLayout.pxForPt(fontSize, backingScale: backingScale)
        let invS: f32 = 1.0 / FloatMath.max(backingScale, 1.0)
        let hdr: u64 = atlas.headerAddress()
        let limW: f32 = FloatMath.max(FloatMath.sanitize(maxWidth, fallback: 1_000_000.0), 1.0)
        var pos: usize = start
        var prevCP: u32 = 0
        var width: f32 = 0.0
        var glyphs: u32 = 0
        var spEnd: usize = start
        var spNext: usize = start
        var spW: f32 = 0.0
        var spGlyphs: u32 = 0
        for pos < bytes.count limit 4096 {
            let sc: UTF8Scalar = UTF8Decoder.nextSpan(bytes, at: pos)
            if sc.byteLength == 0 { break }
            if sc.codePoint == 10 {
                return TextLine(byteStart: start, byteEnd: pos, nextLineStart: pos + 1, width: width, glyphCount: glyphs)
            }
            let adv: f32 = TextLayout.stepAdvance(
                atlas, hdr: hdr, prevCP: prevCP, cp: sc.codePoint, fontSize: fontSize, px: px, invS: invS
            )
            if glyphs > 0 && width + adv > limW {
                return spEnd > start
                    ? TextLine(byteStart: start, byteEnd: spEnd, nextLineStart: spNext, width: spW, glyphCount: spGlyphs)
                    : TextLine(byteStart: start, byteEnd: pos, nextLineStart: pos, width: width, glyphCount: glyphs)
            }
            if sc.codePoint == 32 {
                spEnd = pos
                spNext = pos + 1
                spW = width
                spGlyphs = glyphs
            }
            width = width + adv
            glyphs += 1
            prevCP = sc.codePoint
            pos += sc.byteLength as usize
        }
        TextLine(byteStart: start, byteEnd: pos, nextLineStart: pos, width: width, glyphCount: glyphs)
    }
}

suite "Pure-al CoreText TextLayout (UTF-8, OpenType GPOS Kerning, Caret Hit-Test & Wrapping)" {
    throws test "measures UTF-8 with GPOS kerning, computes caret offsets, and wraps multi-line paragraphs" {
        let data: FontData = try FontCatalog.load(.system)
        let face: FontFace = try FontFace.parse(move data)
        let atlas: FontAtlas = FontAtlas(move face, width: 1024, height: 1024)
        defer { atlas.release() }
        let sample: Span<u8> = "Pure-al CoreFont — café & résumé → 42 × 7 ÷ 2"
        let totalW: f32 = TextLayout.measureWidth(atlas, sample, fontSize: 20.0)
        let trackedW: f32 = TextLayout.measureWidth(atlas, sample, fontSize: 20.0, tracking: 2.0)
        let midIdx: usize = TextLayout.caretByteIndex(atlas, sample, fontSize: 20.0, atX: totalW * 0.5)
        let midX: f32 = TextLayout.caretOffset(atlas, sample, fontSize: 20.0, byteIndex: midIdx)
        let line1: TextLine = TextLayout.nextWrappedLine(atlas, sample, from: 0, maxWidth: 200.0, fontSize: 20.0)
        let line2: TextLine = TextLayout.nextWrappedLine(
            atlas, sample, from: line1.nextLineStart, maxWidth: 200.0, fontSize: 20.0
        )
        let gS: BakedGlyph = atlas.glyph(codePoint: 65, pixelSize: 26)
        let gB: BakedGlyph = atlas.glyph(codePoint: 65, pixelSize: 88)
        let v0: u64 = atlas.version()
        let _hit: BakedGlyph = atlas.glyph(codePoint: 65, pixelSize: 88)
        gS.pixelHeight >= 18 && gB.pixelHeight >= 60 && atlas.version() == v0
            && totalW > 300.0 && trackedW > totalW + 50.0 && midIdx > 5 && midIdx < sample.count
            && FloatMath.abs(midX - totalW * 0.5) < 25.0
            && line1.width <= 200.0 && line1.byteEnd < sample.count
            && line2.byteStart == line1.nextLineStart && line2.glyphCount > 0
    }
}
