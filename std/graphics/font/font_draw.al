/// Retina-snapped multi-slot TrueType text & glyph rendering helper (`al.std.graphics.font.font_draw`) —
/// primary type `FontDraw`.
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

    /// Draws UTF-8 byte span `bytes[0..count]` starting at `(x, baselineY)` with GPOS kerning & Retina snapping.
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
            if prevCP != 0 {
                penX += unsafe { FontAtlasStore.kerningPoints(hdr, leftCP: prevCP, rightCP: sc.codePoint, fontSize: fontSize, fontSlot: fontSlot) }
            }
            let g: BakedGlyph = atlas.glyph(codePoint: sc.codePoint, pixelSize: px, fontSlot: fontSlot)
            if (penX - x) + g.advance * invS > maxWidth {
                break
            }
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
    pub static fun drawText(
        _ dl: DisplayList, _ atlas: FontAtlas, _ text: Str,
        x: f32, baselineY: f32, fontSize: f32, rgba: u32,
        scale: f32 = 2.0, fontSlot: u32 = 0, maxWidth: f32 = 100_000.0
    ) -> f32 {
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
        FontDraw.drawBytes(dl, atlas, buf, count: n, x: x, baselineY: baselineY, fontSize: fontSize, rgba: rgba, scale: scale, fontSlot: fontSlot, maxWidth: maxWidth)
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

    /// Formats an unsigned integer `value` into decimal ASCII inside `out`; returns byte count.
    pub static fun formatU32(_ value: u32, out: inout Span<u8>) -> usize {
        if out.count == 0 {
            return 0
        }
        if value == 0 {
            out[0] = 48
            return 1
        }
        var rev = Span<u8>(capacity: 12)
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

suite "FontDraw CodePoint & Unsigned Decimal Formatting" {
    test "formatCodePoint formats BMP and SMP scalars and formatU32 formats decimal ASCII" {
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
