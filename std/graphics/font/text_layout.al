/// `al` CoreText-equivalent UTF-8 text shaper, line measurement, caret hit-testing,
/// and greedy word-wrapping engine (`al.std.graphics.font.text_layout`) — primary type `TextLayout` + support `TextLine`.
///
/// ```al
/// let ok: bool = do {
///     let data: FontData = try FontCatalog.load(.system)
///     let face: FontFace = try FontFace.parse(consume data)
///     let atlas = FontAtlas(consume face, width: 256, height: 256)
///     let w: f32 = TextLayout.measureWidth(atlas, "Hello".utf8, fontSize: 18.0)
///     atlas.release()
///     w > 20.0
/// } catch _ { Target.os != .macOS }
/// ok
/// ```
proven mod al.std.graphics.font.text_layout

use al.std.core.protocols
use al.std.graphics.font.font
use al.std.graphics.font.font_io
use al.std.graphics.font.font_raster
use al.std.math.float_math
use al.std.text.string
use al.std.text.string_fmt
use al.std.text.text_stream
use al.std.text.utf8_decoder

/// Measured wrapped line range `[byteStart ..< byteEnd)` (CoreText `CTLine` equivalent).
pub struct TextLine: Equatable, TextOutputStreamable, Sendable {
    /// Starting UTF-8 byte offset of this line in the source text.
    pub let byteStart: usize
    /// Exclusive ending UTF-8 byte offset of visible text on this line.
    pub let byteEnd: usize
    /// Starting UTF-8 byte offset of the following line (past break whitespace/newline).
    pub let nextLineStart: usize
    /// Measured line width in logical points.
    pub let width: f32
    /// Number of shaped glyphs on this line.
    pub let glyphCount: u32

    /// Visible UTF-8 byte span length of this line (`byteEnd - byteStart`).
    pub var byteCount: usize
    spec { effects no_alloc, no_recursion } {
        self.byteEnd >= self.byteStart ? (self.byteEnd -% self.byteStart) : 0
    }

    /// `TextOutputStreamable`: streams `"TextLine(range=<s>..<e>, width=<w>, glyphs=<g>)"` (`0` allocs on `TextSpanSink`).
    pub fun write(to out: inout some TextOutputStream) -> bool {
        var wBuf = Span<u8>(stack: 32)
        let wLen: usize = StringFmt.formatFixed(FloatMath.sanitize(self.width, fallback: 0.0) as f64, decimals: 2, &wBuf)
        TextStreamFmt.writeText(to: &out, b"TextLine(range=")
            && TextStreamFmt.writeU64(to: &out, self.byteStart as u64)
            && TextStreamFmt.writeText(to: &out, b"..")
            && TextStreamFmt.writeU64(to: &out, self.byteEnd as u64)
            && TextStreamFmt.writeText(to: &out, b", width=")
            && TextStreamFmt.writeText(to: &out, wBuf[0..wLen])
            && TextStreamFmt.writeText(to: &out, b", glyphs=")
            && TextStreamFmt.writeU64(to: &out, self.glyphCount as u64)
            && TextStreamFmt.writeByte(to: &out, ')')
    }

    /// Formats this wrapped line measurement into an owned `String`.
    pub fun toString() -> String {
        var s = String(capacity: 80)
        _ = self.write(to: &s)
        s
    }
}

/// CoreText `CTLine` / `CTTypesetter` / `CTFramesetter` equivalent over dynamic `FontAtlas` & OpenType `GPOS`.
pub struct TextLayout: Sendable {
    private static fun pxForPt(_ fontSize: f32, backingScale: f32) -> u32 {
        FloatMath.clamp(FloatMath.floor(fontSize * backingScale + 0.5), lower: 8.0, upper: 256.0) as u32
    }

    /// Measures proportional UTF-8 string width in points (including OpenType `GPOS`/`kern` + `tracking`).
    pub static fun measureWidth(
        _ atlas: FontAtlas,
        _ bytes: Span<u8>,
        fontSize: f32,
        tracking: f32 = 0.0,
        backingScale: f32 = 2.0
    ) -> f32 {
        let px: u32 = TextLayout.pxForPt(fontSize, backingScale: backingScale)
        let invS: f32 = 1.0 / FloatMath.max(backingScale, 1.0)
        let hdr: u64 = unsafe { atlas.headerAddress() }
        var pos: usize = 0
        var prevCP: u32 = 0
        var width: f32 = 0.0
        while pos < bytes.count limit 4096 {
            let sc: UTF8Scalar = UTF8Decoder.nextSpan(bytes, at: pos)
            if sc.byteLength == 0 {
                break
            }
            if prevCP != 0 {
                let k: f32 = unsafe { FontAtlasStore.kerningPoints(
                        hdr, leftCP: prevCP, rightCP: sc.codePoint, fontSize: fontSize
                    ) }
                width = width + k + tracking
            }
            width = width + atlas.glyph(codePoint: sc.codePoint, pixelSize: px).advance * invS
            prevCP = sc.codePoint
            pos += sc.byteLength as usize
        }
        width
    }

    /// Hit-tests local `x` into a UTF-8 byte boundary caret index (`CTLineGetStringIndexForPosition`).
    pub static fun caretByteIndex(
        _ atlas: FontAtlas,
        _ bytes: Span<u8>,
        fontSize: f32,
        atX: f32,
        backingScale: f32 = 2.0
    ) -> usize {
        if atX <= 0.0 {
            return 0
        }
        let px: u32 = TextLayout.pxForPt(fontSize, backingScale: backingScale)
        let invS: f32 = 1.0 / FloatMath.max(backingScale, 1.0)
        let hdr: u64 = unsafe { atlas.headerAddress() }
        var pos: usize = 0
        var prevCP: u32 = 0
        var penX: f32 = 0.0
        while pos < bytes.count limit 4096 {
            let sc: UTF8Scalar = UTF8Decoder.nextSpan(bytes, at: pos)
            if sc.byteLength == 0 {
                break
            }
            let kern: f32 = prevCP != 0
            ? unsafe { FontAtlasStore.kerningPoints(hdr, leftCP: prevCP, rightCP: sc.codePoint, fontSize: fontSize) }
            : 0.0
            let adv: f32 = atlas.glyph(codePoint: sc.codePoint, pixelSize: px).advance * invS + kern
            if atX < penX + adv * 0.5 {
                return pos
            }
            penX += adv
            prevCP = sc.codePoint
            pos += sc.byteLength as usize
        }
        bytes.count
    }

    /// Returns the caret X offset in points for `byteIndex` (`CTLineGetOffsetForStringIndex`).
    pub static fun caretOffset(
        _ atlas: FontAtlas,
        _ bytes: Span<u8>,
        fontSize: f32,
        byteIndex: usize,
        backingScale: f32 = 2.0
    ) -> f32 {
        let px: u32 = TextLayout.pxForPt(fontSize, backingScale: backingScale)
        let invS: f32 = 1.0 / FloatMath.max(backingScale, 1.0)
        let hdr: u64 = unsafe { atlas.headerAddress() }
        let target: usize = byteIndex <= bytes.count ? byteIndex : bytes.count
        var pos: usize = 0
        var prevCP: u32 = 0
        var penX: f32 = 0.0
        while pos < target limit 4096 {
            let sc: UTF8Scalar = UTF8Decoder.nextSpan(bytes, at: pos)
            if sc.byteLength == 0 {
                break
            }
            if prevCP != 0 {
                let k: f32 = unsafe { FontAtlasStore.kerningPoints(
                        hdr, leftCP: prevCP, rightCP: sc.codePoint, fontSize: fontSize
                    ) }
                penX += k
            }
            penX = penX + atlas.glyph(codePoint: sc.codePoint, pixelSize: px).advance * invS
            prevCP = sc.codePoint
            pos += sc.byteLength as usize
        }
        penX
    }

    private static fun stepAdvance(
        _ atlas: FontAtlas,
        hdr: u64,
        prevCP: u32,
        cp: u32,
        fontSize: f32,
        px: u32,
        invS: f32
    ) -> f32 {
        let kern: f32 = prevCP != 0
        ? unsafe { FontAtlasStore.kerningPoints(hdr, leftCP: prevCP, rightCP: cp, fontSize: fontSize) }
        : 0.0
        atlas.glyph(codePoint: cp, pixelSize: px).advance * invS + kern
    }

    /// Computes the next greedy word-wrapped `TextLine` starting at `start` within `maxWidth`.
    pub static fun nextWrappedLine(
        _ atlas: FontAtlas,
        _ bytes: Span<u8>,
        from start: usize,
        maxWidth: f32,
        fontSize: f32,
        backingScale: f32 = 2.0
    ) -> TextLine {
        let px: u32 = TextLayout.pxForPt(fontSize, backingScale: backingScale)
        let invS: f32 = 1.0 / FloatMath.max(backingScale, 1.0)
        let hdr: u64 = unsafe { atlas.headerAddress() }
        let limW: f32 = FloatMath.max(FloatMath.sanitize(maxWidth, fallback: 1_000_000.0), 1.0)
        var pos: usize = start
        var prevCP: u32 = 0
        var width: f32 = 0.0
        var glyphs: u32 = 0
        var spEnd: usize = start
        var spNext: usize = start
        var spW: f32 = 0.0
        var spGlyphs: u32 = 0
        while pos < bytes.count limit 4096 {
            let sc: UTF8Scalar = UTF8Decoder.nextSpan(bytes, at: pos)
            if sc.byteLength == 0 {
                break
            }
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
            width += adv
            glyphs += 1
            prevCP = sc.codePoint
            pos += sc.byteLength as usize
        }
        TextLine(byteStart: start, byteEnd: pos, nextLineStart: pos, width: width, glyphCount: glyphs)
    }
}

suite "al CoreText TextLayout (UTF-8, OpenType GPOS Kerning, Caret Hit-Test & Wrapping)" {
    throws test "measures UTF-8 with GPOS kerning, computes caret offsets, and wraps multi-line paragraphs" {
        let data: FontData = do { try FontCatalog.load(.system) } catch _ { return }
        let face: FontFace = try FontFace.parse(consume data)
        let atlas = FontAtlas(consume face, width: 1024, height: 1024)
        let sample: Span<u8> = "al CoreFont — café & résumé → 42 × 7 ÷ 2"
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
        expect(gS.pixelHeight >= 18 && gB.pixelHeight >= 60 && atlas.version() == v0)
        expect(totalW > 300.0 && trackedW > totalW + 50.0)
        expect(midIdx > 5 && midIdx < sample.count)
        expect(FloatMath.abs(midX - totalW * 0.5) < 25.0)
        expect(line1.width <= 200.0 && line1.byteEnd < sample.count)
        expect(line2.byteStart == line1.nextLineStart && line2.glyphCount > 0)
    }
}
