/// Retina-snapped multi-slot TrueType text, ellipsis truncation & glyph rendering (`al.std.graphics.font.font_draw`) —
/// primary type `FontDraw` (100% zero per-frame heap allocations).
///
/// ```al
/// var out = Span<u8>(stack: 12)
/// let n: usize = FontDraw.formatCodePoint(0x0041, &out)
/// n == 6 && out[0] == 'U' && out[5] == '1'
/// ```
proven mod al.std.graphics.font.font_draw

use al.std.graphics.font.font_raster
use al.std.graphics.render.render
use al.std.math.float_math
use al.std.math.geometry
use al.std.text.utf8_decoder

/// 1:1 Retina pixel-snapped TrueType text & glyph renderer for `DisplayList` supporting dual `FontAtlas` slots.
pub struct FontDraw: Sendable {
    private static fun snap(_ v: f32, scale: f32) -> f32 {
        FloatMath.floor(v * scale + 0.5) / scale
    }

    private static fun pxSize(_ fontSize: f32, scale: f32) -> u32 {
        FloatMath.clamp(FloatMath.floor(fontSize * scale + 0.5), lower: 8.0, upper: 256.0) as u32
    }

    private static fun emitBakedQuad(
        _ dl: DisplayList, _ g: BakedGlyph, penX: f32, base: f32, invS: f32, scale: f32, rgba: u32
    ) {
        if g.pixelWidth == 0 || g.pixelHeight == 0 {
            return
        }
        let gx: f32 = FontDraw.snap(penX + g.bearingX * invS, scale: scale)
        let gy: f32 = FontDraw.snap(base - g.bearingY * invS, scale: scale)
        let _ok: bool = dl.glyph(
            Rect(x: gx, y: gy, width: (g.pixelWidth as f32) * invS, height: (g.pixelHeight as f32) * invS),
            color: rgba, atlasX: g.atlasX, atlasY: g.atlasY,
            sourceWidth: g.pixelWidth, sourceHeight: g.pixelHeight
        )
    }

    /// Draws a single Unicode scalar `cp` centered inside `box` using `fontSlot` (`0` UI chrome, `1` preview font).
    pub static fun drawCodePointCentered(
        _ dl: DisplayList, _ atlas: FontAtlas, cp: u32, box: Rect, fontSize: f32,
        rgba: u32, scale: f32 = 2.0, fontSlot: u32 = 1
    ) {
        let px: u32 = FontDraw.pxSize(fontSize, scale: scale)
        let invS: f32 = 1.0 / FloatMath.max(scale, 1.0)
        let g: BakedGlyph = atlas.glyph(codePoint: cp, pixelSize: px, fontSlot: fontSlot)
        if g.pixelWidth == 0 || g.pixelHeight == 0 {
            return
        }
        let gw: f32 = (g.pixelWidth as f32) * invS
        let gh: f32 = (g.pixelHeight as f32) * invS
        let gx: f32 = FontDraw.snap(box.x + (box.width - gw) * 0.5, scale: scale)
        let gy: f32 = FontDraw.snap(box.y + (box.height - gh) * 0.5, scale: scale)
        let _ok: bool = dl.glyph(
            Rect(x: gx, y: gy, width: gw, height: gh), color: rgba,
            atlasX: g.atlasX, atlasY: g.atlasY, sourceWidth: g.pixelWidth, sourceHeight: g.pixelHeight
        )
    }

    /// Measures exact advance width of UTF-8 byte span `bytes[0..count]` in logical points (zero heap alloc).
    pub static fun measureBytes(
        _ atlas: FontAtlas, _ bytes: Span<u8>, count: usize,
        fontSize: f32, scale: f32 = 2.0, fontSlot: u32 = 0
    ) -> f32 {
        let px: u32 = FontDraw.pxSize(fontSize, scale: scale)
        let invS: f32 = 1.0 / FloatMath.max(scale, 1.0)
        let hdr: u64 = unsafe { atlas.headerAddress() }
        let lim: usize = count <= bytes.count ? count : bytes.count
        var pos: usize = 0
        var prevCP: u32 = 0
        var width: f32 = 0.0
        while pos < lim limit 512 {
            let sc: UTF8Scalar = UTF8Decoder.nextSpan(bytes, at: pos)
            if sc.byteLength == 0 {
                break
            }
            if prevCP != 0 {
                width += unsafe { FontAtlasStore.kerningPoints(hdr, leftCP: prevCP, rightCP: sc.codePoint, fontSize: fontSize, fontSlot: fontSlot) }
            }
            let g: BakedGlyph = atlas.glyph(codePoint: sc.codePoint, pixelSize: px, fontSlot: fontSlot)
            width += g.advance * invS
            prevCP = sc.codePoint
            pos += sc.byteLength as usize
        }
        width
    }

    /// Draws UTF-8 byte span `bytes[0..count]` starting at `(x, baselineY)` with O(1) kerning & Retina snapping.
    pub static fun drawBytes(
        _ dl: DisplayList, _ atlas: FontAtlas, _ bytes: Span<u8>, count: usize,
        x: f32, baselineY: f32, fontSize: f32, rgba: u32,
        scale: f32 = 2.0, fontSlot: u32 = 0, maxWidth: f32 = 100_000.0
    ) -> f32 {
        let px: u32 = FontDraw.pxSize(fontSize, scale: scale)
        let invS: f32 = 1.0 / FloatMath.max(scale, 1.0)
        let base: f32 = FontDraw.snap(baselineY, scale: scale)
        let hdr: u64 = unsafe { atlas.headerAddress() }
        let lim: usize = count <= bytes.count ? count : bytes.count
        var pos: usize = 0
        var prevCP: u32 = 0
        var penX: f32 = x
        while pos < lim limit 512 {
            let sc: UTF8Scalar = UTF8Decoder.nextSpan(bytes, at: pos)
            if sc.byteLength == 0 {
                break
            }
            let kern: f32 = prevCP != 0
                ? unsafe { FontAtlasStore.kerningPoints(hdr, leftCP: prevCP, rightCP: sc.codePoint, fontSize: fontSize, fontSlot: fontSlot) }
                : 0.0
            let g: BakedGlyph = atlas.glyph(codePoint: sc.codePoint, pixelSize: px, fontSlot: fontSlot)
            if (penX - x) + kern + g.advance * invS > maxWidth {
                break
            }
            penX += kern
            FontDraw.emitBakedQuad(dl, g, penX: penX, base: base, invS: invS, scale: scale, rgba: rgba)
            penX += g.advance * invS
            prevCP = sc.codePoint
            pos += sc.byteLength as usize
        }
        penX - x
    }

    private static fun emitEllipsis(
        _ dl: DisplayList, _ atlas: FontAtlas, px: u32, penX: f32, base: f32,
        invS: f32, scale: f32, rgba: u32, fontSlot: u32
    ) -> f32 {
        let ell: BakedGlyph = atlas.glyph(codePoint: 0x2026, pixelSize: px, fontSlot: fontSlot)
        if ell.advance > 0.0 && ell.pixelWidth > 0 {
            FontDraw.emitBakedQuad(dl, ell, penX: penX, base: base, invS: invS, scale: scale, rgba: rgba)
            return ell.advance * invS
        }
        let dot: BakedGlyph = atlas.glyph(codePoint: 46, pixelSize: px, fontSlot: fontSlot)
        let dAdv: f32 = dot.advance * invS
        var pxCur: f32 = penX
        for _ in 0..3 {
            FontDraw.emitBakedQuad(dl, dot, penX: pxCur, base: base, invS: invS, scale: scale, rgba: rgba)
            pxCur += dAdv
        }
        pxCur - penX
    }

    /// Draws UTF-8 byte span `bytes[0..count]` with crisp tail ellipsis (`…`) if total width exceeds `maxWidth`.
    /// Guaranteed `returnedWidth <= maxWidth` (unless `maxWidth <= 0.0`) with ZERO heap allocations!
    pub static fun drawBytesTruncated(
        _ dl: DisplayList, _ atlas: FontAtlas, _ bytes: Span<u8>, count: usize,
        x: f32, baselineY: f32, fontSize: f32, rgba: u32,
        scale: f32 = 2.0, fontSlot: u32 = 0, maxWidth: f32 = 100_000.0
    ) -> f32 {
        let safeMax: f32 = FloatMath.max(FloatMath.sanitize(maxWidth, fallback: 0.0), 0.0)
        if safeMax <= 0.0 {
            return 0.0
        }
        let totalW: f32 = FontDraw.measureBytes(atlas, bytes, count: count, fontSize: fontSize, scale: scale, fontSlot: fontSlot)
        if totalW <= safeMax {
            return FontDraw.drawBytes(
                dl, atlas, bytes, count: count, x: x, baselineY: baselineY,
                fontSize: fontSize, rgba: rgba, scale: scale, fontSlot: fontSlot, maxWidth: safeMax + 1.0
            )
        }
        let px: u32 = FontDraw.pxSize(fontSize, scale: scale)
        let invS: f32 = 1.0 / FloatMath.max(scale, 1.0)
        let base: f32 = FontDraw.snap(baselineY, scale: scale)
        let ellG: BakedGlyph = atlas.glyph(codePoint: 0x2026, pixelSize: px, fontSlot: fontSlot)
        let dotG: BakedGlyph = atlas.glyph(codePoint: 46, pixelSize: px, fontSlot: fontSlot)
        let ellW: f32 = (ellG.advance > 0.0 && ellG.pixelWidth > 0) ? (ellG.advance * invS) : (dotG.advance * invS * 3.0)
        if ellW > safeMax {
            return 0.0
        }
        let bodyBudget: f32 = safeMax - ellW
        let bodyW: f32 = FontDraw.drawBytes(
            dl, atlas, bytes, count: count, x: x, baselineY: baselineY,
            fontSize: fontSize, rgba: rgba, scale: scale, fontSlot: fontSlot, maxWidth: bodyBudget
        )
        let drawnEll: f32 = FontDraw.emitEllipsis(dl, atlas, px: px, penX: x + bodyW, base: base, invS: invS, scale: scale, rgba: rgba, fontSlot: fontSlot)
        bodyW + drawnEll
    }

    /// Draws a UTF-8 `Str` literal starting at `(x, baselineY)` with O(1) kerning & Retina snapping (zero heap alloc).
    pub static fun drawText(
        _ dl: DisplayList, _ atlas: FontAtlas, _ text: Str,
        x: f32, baselineY: f32, fontSize: f32, rgba: u32,
        scale: f32 = 2.0, fontSlot: u32 = 0, maxWidth: f32 = 100_000.0
    ) -> f32 {
        let src = text as *u8
        var buf = Span<u8>(stack: 256)
        var n: usize = 0
        for i in 0..256 {
            let b: u8 = unsafe { src[i] }
            if b == 0 {
                break
            }
            buf[i] = b
            n = i + 1
        }
        FontDraw.drawBytes(dl, atlas, buf, count: n, x: x, baselineY: baselineY, fontSize: fontSize, rgba: rgba, scale: scale, fontSlot: fontSlot, maxWidth: maxWidth)
    }

    /// Draws `bytes[0..count]` with word-wrapping into `box` (`lineHeight` spacing, `<= maxLines`, zero heap alloc).
    /// Returns total logical height consumed in points (`lineCount * lineHeight`).
    pub static fun drawBytesWrapped(
        _ dl: DisplayList, _ atlas: FontAtlas, _ bytes: Span<u8>, count: usize,
        box: Rect, lineHeight: f32, fontSize: f32, rgba: u32,
        scale: f32 = 2.0, fontSlot: u32 = 0, maxLines: u32 = 16
    ) -> f32 {
        let lim: usize = count <= bytes.count ? count : bytes.count
        if lim == 0 || box.width <= 8.0 || maxLines == 0 { return 0.0 }
        let px: u32 = FontDraw.pxSize(fontSize, scale: scale)
        let invS: f32 = 1.0 / FloatMath.max(scale, 1.0)
        var start: usize = 0
        var line: u32 = 0
        while start < lim && line < maxLines limit 64 {
            start = FontDraw.skipSpaces(bytes, at: start, lim: lim)
            if start >= lim { break }
            let drawEnd: usize = FontDraw.wrapLineEnd(atlas, bytes, start: start, lim: lim, maxWidth: box.width, px: px, invS: invS, fontSlot: fontSlot)
            let by: f32 = box.y + (line as f32) * lineHeight
            let isLast: bool = (line +% 1) >= maxLines && drawEnd < lim
            let _w: f32 = isLast
                ? FontDraw.drawBytesTruncated(dl, atlas, bytes[start..lim], count: lim -% start, x: box.x, baselineY: by, fontSize: fontSize, rgba: rgba, scale: scale, fontSlot: fontSlot, maxWidth: box.width)
                : FontDraw.drawBytes(dl, atlas, bytes[start..drawEnd], count: drawEnd -% start, x: box.x, baselineY: by, fontSize: fontSize, rgba: rgba, scale: scale, fontSlot: fontSlot, maxWidth: box.width + 4.0)
            line +%= 1
            start = drawEnd
            if start < lim && (bytes[start] == 10 || bytes[start] == 32) { start +%= 1 }
        }
        (line as f32) * lineHeight
    }

    private static fun skipSpaces(_ bytes: Span<u8>, at: usize, lim: usize) -> usize {
        var i: usize = at
        while i < lim && bytes[i] == 32 limit 64 { i +%= 1 }
        i
    }

    private static fun wrapLineEnd(
        _ atlas: FontAtlas, _ bytes: Span<u8>, start: usize, lim: usize,
        maxWidth: f32, px: u32, invS: f32, fontSlot: u32
    ) -> usize {
        var end: usize = start
        var lastSpace: usize = 0
        var pen: f32 = 0.0
        while end < lim limit 512 {
            if bytes[end] == 10 { break }
            let sc: UTF8Scalar = UTF8Decoder.nextSpan(bytes, at: end)
            if sc.byteLength == 0 { break }
            let adv: f32 = atlas.glyph(codePoint: sc.codePoint, pixelSize: px, fontSlot: fontSlot).advance * invS
            if pen > 0.0 && pen + adv > maxWidth { break }
            if sc.codePoint == 32 { lastSpace = end }
            pen += adv
            end +%= sc.byteLength
        }
        var drawEnd: usize = (end < lim && bytes[end] != 10 && lastSpace > start) ? lastSpace : end
        if drawEnd == start {
            let sc0: UTF8Scalar = UTF8Decoder.nextSpan(bytes, at: start)
            drawEnd = start +% (sc0.byteLength > 0 ? sc0.byteLength : 1)
        }
        drawEnd
    }

    /// Formats a Unicode scalar value as `"U+XXXX"` (or `"U+XXXXX"`) into `out`; returns byte count.
    pub static fun formatCodePoint(_ cp: u32, out: inout Span<u8>) -> usize {
        if out.count < 8 {
            return 0
        }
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

    /// Formats an unsigned integer `value` into decimal ASCII inside `out`; returns byte count (zero heap alloc).
    pub static fun formatU32(_ value: u32, out: inout Span<u8>) -> usize {
        if out.count == 0 {
            return 0
        }
        if value == 0 {
            out[0] = 48
            return 1
        }
        var rev = Span<u8>(stack: 12)
        var n: usize = 0
        var v: u32 = value
        while v > 0 limit 12 {
            rev[n] = (48 + (v % 10)) as u8
            v = v / 10
            n += 1
        }
        let lim: usize = n < out.count ? n : out.count
        for i in 0..lim {
            out[i] = rev[n - 1 - i]
        }
        lim
    }
}

suite "FontDraw CodePoint, Unsigned Decimal Formatting & Truncation" {
    test "formatCodePoint formats BMP/SMP scalars and formatU32 formats decimal ASCII zero-alloc" {
        var out = Span<u8>(stack: 12)
        let n1: usize = FontDraw.formatCodePoint(0x0041, &out)
        expect(n1 == 6 && out[0] == 'U' && out[1] == '+' && out[4] == '4' && out[5] == '1')
        let n2: usize = FontDraw.formatCodePoint(0x1F600, &out)
        expect(n2 == 7 && out[2] == '1' && out[3] == 'F')
        let n3: usize = FontDraw.formatU32(420, &out)
        expect(n3 == 3 && out[0] == '4' && out[1] == '2' && out[2] == '0')
        let n0: usize = FontDraw.formatU32(0, &out)
        expect(n0 == 1 && out[0] == '0')
    }
}
