/// Multi-line word-wrapping, 4-bin subpixel TrueType rendering, and underline decoration
/// (`al.std.ui.core.text_render`) for `al.std.ui.core.paint` and `al.std.ui.core.engine`.
///
/// ```al
/// let scene = UIScene(capacity: 8, textCapacity: 64)
/// let h: u64 = unsafe { scene.headerAddress() }
/// let idx: u32 = unsafe { UISceneStore.pushNode(h, kind: UINodeKind.text) }
/// unsafe { UISceneStore.storeText(h, idx, "hi") }
/// let lines: u32 = unsafe { UITextRenderer.countWrappedLines(h, idx, maxW: 120.0) }
/// lines == 1
/// ```
proven mod al.std.ui.core.text_render

use al.std.graphics.font.font_raster
use al.std.graphics.font.text_layout
use al.std.graphics.render.render
use al.std.math.float_math
use al.std.math.geometry
use al.std.text.utf8_decoder
use al.std.ui.core.arena
use al.std.ui.core.interaction
use al.std.ui.core.pixel_grid

/// Value-type resolved TrueType run style for `UITextWrap` and `UITextRenderer`.
struct TextRunStyle {
    let atlasHdr: u64
    let tBuf: u64
    let pt: f32
    let bScale: f32
    let invScale: f32
    let track: f32
    let pxSize: u32
    let fg: u32
    let underline: bool
}

/// `al` UTF-8 TrueType run measurement and greedy word-wrapping helpers.
pub struct UITextWrap: Sendable {
    /// Measures a single UTF-8 slice `tBuf[off..endLim]` in points (GPOS kerning + tracking).
    pub static fun measureRun(_ style: TextRunStyle, off: u32, endLim: u32) -> f32
    spec { effects unsafe } {
        var cur: u32 = off
        var prevCP: u32 = 0
        var textW: f32 = 0.0
        while cur < endLim limit 256 {
            let dec: UTF8Scalar = UTF8Decoder.nextRaw(style.tBuf, cur, endLim)
            if dec.byteLength == 0 {
                break
            }
            if prevCP != 0 {
                let k: f32 = FontAtlasStore.kerningPoints(
                    style.atlasHdr, leftCP: prevCP, rightCP: dec.codePoint, fontSize: style.pt
                )
                textW = textW + k + style.track
            }
            let adv: f32 = FontAtlasStore.ensure(style.atlasHdr, dec.codePoint, pixelSize: style.pxSize).advance
            textW = textW + adv * style.invScale
            prevCP = dec.codePoint
            cur += dec.byteLength
        }
        textW
    }

    /// Finds the next greedy word-wrapped line end in `tBuf[start..endLim]` fitting within `maxW`.
    /// Returns `(lineEnd << 32) | nextStart`.
    pub static fun nextWrapBreak(_ style: TextRunStyle, start: u32, endLim: u32, maxW: f32) -> u64
    spec { effects unsafe } {
        var cur: u32 = start
        var prevCP: u32 = 0
        var penW: f32 = 0.0
        var lastSpaceEnd: u32 = 0xFFFF_FFFF
        var lastSpaceNext: u32 = 0xFFFF_FFFF
        while cur < endLim limit 256 {
            let dec: UTF8Scalar = UTF8Decoder.nextRaw(style.tBuf, cur, endLim)
            if dec.byteLength == 0 {
                break
            }
            if dec.codePoint == ('\n' as u32) {
                return ((cur as u64) << 32) | ((cur +% dec.byteLength) as u64)
            }
            let kern: f32 = prevCP != 0
            ? FontAtlasStore.kerningPoints(style.atlasHdr, leftCP: prevCP, rightCP: dec.codePoint, fontSize: style.pt)
            : 0.0
            let k: f32 = prevCP != 0 ? (kern + style.track) : 0.0
            let gAdv: f32 = FontAtlasStore.ensure(style.atlasHdr, dec.codePoint, pixelSize: style.pxSize).advance
            let adv: f32 = gAdv * style.invScale
            if cur > start && maxW > 8.0 && (penW + k + adv) > maxW {
                if lastSpaceEnd != 0xFFFF_FFFF {
                    return ((lastSpaceEnd as u64) << 32) | (lastSpaceNext as u64)
                }
                return ((cur as u64) << 32) | (cur as u64)
            }
            penW = penW + k + adv
            if dec.codePoint == (' ' as u32) {
                lastSpaceEnd = cur
                lastSpaceNext = cur +% dec.byteLength
            }
            prevCP = dec.codePoint
            cur += dec.byteLength
        }
        ((endLim as u64) << 32) | (endLim as u64)
    }
}

/// `al` 4-bin subpixel TrueType line & paragraph painter with underline & ellipsis (`…`) truncation support.
pub struct UITextRenderer: Sendable {
    private static fun snapPixel(_ value: f32, scale: f32) -> f32 {
        PixelGrid.snap(value, scale: scale)
    }

    private static fun alignOffset(_ room: f32, _ item: f32, align: u32) -> f32 {
        let slack: f32 = FloatMath.max(room - item, 0.0)
        align == 1 ? (slack * 0.5) : (align == 2 ? slack : 0.0)
    }

    private static fun clampPad(_ v: f32) -> f32 {
        FloatMath.clamp(FloatMath.sanitize(v, fallback: 0.0), lower: 0.0, upper: 1_000_000.0)
    }

    /// Computes a crisp physical-pixel-snapped vertical baseline Y for centered single-line labels and buttons.
    pub static fun snapBaselineY(
        rectY: f32, rectH: f32, padV: f32, ascender: f32, lineHeight: f32, capHeight: f32, isButton: bool, scale: f32
    ) -> f32
    spec { effects no_alloc, no_recursion } {
        let innerH: f32 = FloatMath.max(rectH - 2.0 * padV, 0.0)
        let rawY: f32 = isButton
            ? (rectY + padV + (innerH + capHeight) * 0.5)
            : (rectY + padV + FloatMath.max((innerH - lineHeight) * 0.5, 0.0) + ascender)
        PixelGrid.snap(rawY, scale: scale)
    }

    private static fun utf8CharLen(_ lead: u8) -> usize
    spec { effects no_alloc, no_recursion } {
        if lead < 0x80 { return 1 }
        if (lead & 0xE0) == 0xC0 { return 2 }
        if (lead & 0xF0) == 0xE0 { return 3 }
        (lead & 0xF8) == 0xF0 ? 4 : 1
    }

    /// Measures how many UTF-8 bytes of `text` fit within `maxWidthPx` using fixed `charAdvancePx`
    /// (`returns text.count` if full text fits; otherwise returns the longest UTF-8 code-point prefix
    /// whose width + `ellipsisWidthPx <= maxWidthPx`, never splitting a multi-byte UTF-8 character).
    pub static fun measureTruncatedFit(
        _ text: Span<u8>, maxWidthPx: f32, charAdvancePx: f32, ellipsisWidthPx: f32
    ) -> usize
    spec { effects no_alloc, no_recursion } {
        let n: usize = text.count
        if n == 0 || maxWidthPx <= 0.0 || charAdvancePx <= 0.0 { return 0 }
        var totalW: f32 = 0.0
        var i: usize = 0
        while i < n limit 4096 {
            let step: usize = UITextRenderer.utf8CharLen(text[i])
            let nxt: usize = i +% step <= n ? (i +% step) : n
            totalW += charAdvancePx
            i = nxt
        }
        if totalW <= maxWidthPx { return n }
        let budget: f32 = FloatMath.max(maxWidthPx - FloatMath.max(ellipsisWidthPx, 0.0), 0.0)
        var accW: f32 = 0.0
        var fit: usize = 0
        while fit < n limit 4096 {
            if accW + charAdvancePx > budget { break }
            let step: usize = UITextRenderer.utf8CharLen(text[fit])
            if fit +% step > n { break }
            accW += charAdvancePx
            fit +%= step
        }
        fit
    }

    /// Writes `text` into `out` truncated to `maxWidthPx` with UTF-8 `…` (`0xE2 0x80 0xA6`) or ASCII `...`
    /// when `text` overflows `maxWidthPx`; returns the written byte count (`no_alloc`).
    pub static fun truncateWithEllipsis(
        _ text: Span<u8>, maxWidthPx: f32, charAdvancePx: f32, useUtf8Ellipsis: bool, out: inout Span<u8>
    ) -> usize
    spec { effects no_alloc, no_recursion } {
        let ellW: f32 = useUtf8Ellipsis ? charAdvancePx : (charAdvancePx * 3.0)
        let fit: usize = UITextRenderer.measureTruncatedFit(text, maxWidthPx: maxWidthPx, charAdvancePx: charAdvancePx, ellipsisWidthPx: ellW)
        if fit == text.count {
            let lim: usize = text.count <= out.count ? text.count : out.count
            for k in 0..lim { out[k] = text[k] }
            return lim
        }
        let copyLim: usize = fit <= out.count ? fit : out.count
        for k in 0..copyLim { out[k] = text[k] }
        if copyLim +% 3 > out.count { return copyLim }
        if useUtf8Ellipsis {
            out[copyLim] = 0xE2
            out[copyLim +% 1] = 0x80
            out[copyLim +% 2] = 0xA6
        } else {
            out[copyLim] = '.'
            out[copyLim +% 1] = '.'
            out[copyLim +% 2] = '.'
        }
        copyLim +% 3
    }

    private static fun findTruetypeFitEnd(_ style: TextRunStyle, off: u32, endLim: u32, budgetW: f32) -> u32
    spec { effects unsafe } {
        var cur: u32 = off
        var prevCP: u32 = 0
        var penW: f32 = 0.0
        while cur < endLim limit 256 {
            let dec: UTF8Scalar = UTF8Decoder.nextRaw(style.tBuf, cur, endLim)
            if dec.byteLength == 0 { break }
            let k: f32 = prevCP != 0
                ? (FontAtlasStore.kerningPoints(style.atlasHdr, leftCP: prevCP, rightCP: dec.codePoint, fontSize: style.pt) + style.track)
                : 0.0
            let adv: f32 = FontAtlasStore.ensure(style.atlasHdr, dec.codePoint, pixelSize: style.pxSize).advance * style.invScale
            if penW + k + adv > budgetW { break }
            penW = penW + k + adv
            prevCP = dec.codePoint
            cur += dec.byteLength
        }
        cur
    }

    private static fun paintEllipsisGlyph(_ dl: DisplayList, _ style: TextRunStyle, atX: f32, baselineY: f32)
    spec { effects unsafe } {
        let physX: f32 = atX * style.bScale
        let floorX: f32 = FloatMath.floor(physX)
        let bin: u32 = style.pxSize <= 36 ? ((FloatMath.floor((physX - floorX) * 4.0) as u32) & 3) : 0
        let g: BakedGlyph = FontAtlasStore.ensureSubpixel(style.atlasHdr, 0x2026, pixelSize: style.pxSize, subpixelBin: bin)
        if g.pixelWidth > 0 && g.pixelHeight > 0 {
            let gx: f32 = (floorX + g.bearingX) * style.invScale
            let gy: f32 = PixelGrid.snap(baselineY - g.bearingY * style.invScale, scale: style.bScale)
            let q = Rect(x: gx, y: gy, width: (g.pixelWidth as f32) * style.invScale, height: (g.pixelHeight as f32) * style.invScale)
            let _ok: bool = dl.glyph(q, color: style.fg, atlasX: g.atlasX, atlasY: g.atlasY, sourceWidth: g.pixelWidth, sourceHeight: g.pixelHeight)
        }
    }

    private static fun buildStyle(_ header: u64, _ idx: u32, atlasHdr: u64, opacity: f32) -> TextRunStyle
    spec { effects unsafe } {
        let hdr: *u64 = header
        let hf: *f32 = header
        let flags: u32 = UISceneStore.loadU32(header, idx, UIColumn.flags)
        let sc: f32 = FloatMath.max(UISceneStore.loadF32(header, idx, UIColumn.fontScale), 0.5)
        let pt: f32 = (flags & 8) != 0 ? sc : (sc * 9.0)
        let bScale: f32 = FloatMath.max(hf[30], 1.0)
        let pxSize = FloatMath.clamp(FloatMath.floor(pt * bScale + 0.5), lower: 8.0, upper: 256.0) as u32
        let rawFg: u32 = UISceneStore.loadU32(header, idx, UIColumn.foregroundColor)
        TextRunStyle(
            atlasHdr: atlasHdr,
            tBuf: hdr[2],
            pt: pt,
            bScale: bScale,
            invScale: 1.0 / bScale,
            track: UISceneStore.loadF32(header, idx, UIColumn.tracking),
            pxSize: pxSize,
            fg: UISceneInput.modulateAlpha(rawFg, opacity: opacity),
            underline: (flags & 64) != 0
        )
    }

    /// Counts wrapped line count for a multiline TrueType node constrained to `maxW`.
    pub static fun countWrappedLines(_ header: u64, _ idx: u32, maxW: f32) -> u32
    spec { effects unsafe } {
        let hdr: *u64 = header
        let len: u32 = UISceneStore.loadU32(header, idx, UIColumn.textLength)
        let atlasHdr: u64 = hdr[14]
        if len == 0 || atlasHdr == 0 {
            return 1
        }
        let off: u32 = UISceneStore.loadU32(header, idx, UIColumn.textOffset)
        let tCap = hdr[5] as u32
        let endLim: u32 = off + len <= tCap ? (off + len) : tCap
        let style: TextRunStyle = UITextRenderer.buildStyle(header, idx, atlasHdr: atlasHdr, opacity: 1.0)
        var pos: u32 = off
        var lines: u32 = 0
        while pos < endLim && lines < 32 limit 32 {
            let packed: u64 = UITextWrap.nextWrapBreak(style, start: pos, endLim: endLim, maxW: maxW)
            let nxt = (packed & 0xFFFF_FFFF) as u32
            lines += 1
            if nxt <= pos {
                break
            }
            pos = nxt
        }
        lines > 0 ? lines : 1
    }

    private static fun paintLineGlyphs(
        _ dl: DisplayList,
        _ style: TextRunStyle,
        lineStart: u32,
        lineEnd: u32,
        startX: f32,
        baselineY: f32
    )
    spec { effects unsafe } {
        var penX: f32 = startX
        var cur: u32 = lineStart
        var prevCP: u32 = 0
        while cur < lineEnd limit 256 {
            let dec: UTF8Scalar = UTF8Decoder.nextRaw(style.tBuf, cur, lineEnd)
            if dec.byteLength == 0 {
                break
            }
            if prevCP != 0 {
                let k: f32 = FontAtlasStore.kerningPoints(
                    style.atlasHdr, leftCP: prevCP, rightCP: dec.codePoint, fontSize: style.pt
                )
                penX = penX + k + style.track
            }
            let physX: f32 = penX * style.bScale
            let floorX: f32 = FloatMath.floor(physX)
            let bin: u32 = style.pxSize <= 36 ? ((FloatMath.floor((physX - floorX) * 4.0) as u32) & 3) : 0
            let g: BakedGlyph = FontAtlasStore.ensureSubpixel(
                style.atlasHdr, dec.codePoint, pixelSize: style.pxSize, subpixelBin: bin
            )
            if g.pixelWidth > 0 && g.pixelHeight > 0 {
                let gx: f32 = (floorX + g.bearingX) * style.invScale
                let gy: f32 = UITextRenderer.snapPixel(baselineY - g.bearingY * style.invScale, scale: style.bScale)
                let q = Rect(
                    x: gx, y: gy,
                    width: (g.pixelWidth as f32) * style.invScale,
                    height: (g.pixelHeight as f32) * style.invScale
                )
                let _ok: bool = dl.glyph(
                    q, color: style.fg, atlasX: g.atlasX, atlasY: g.atlasY,
                    sourceWidth: g.pixelWidth, sourceHeight: g.pixelHeight
                )
            }
            penX = penX + g.advance * style.invScale
            prevCP = dec.codePoint
            cur += dec.byteLength
        }
        if style.underline && penX > startX {
            let uy: f32 = UITextRenderer.snapPixel(
                baselineY + FloatMath.max(style.pt * 0.14, 1.5), scale: style.bScale
            )
            let uh: f32 = FloatMath.max(style.pt * 0.075, 1.0)
            let _u: bool = dl.rect(Rect(x: startX, y: uy, width: penX - startX, height: uh), color: style.fg)
        }
    }

    private static fun paintSingleLineTrueType(
        _ dl: DisplayList,
        _ style: TextRunStyle,
        rect: Rect,
        padH: f32,
        innerW: f32,
        off: u32,
        endLim: u32,
        align: u32,
        baseY: f32
    )
    spec { effects unsafe } {
        let textW: f32 = UITextWrap.measureRun(style, off: off, endLim: endLim)
        if innerW > 4.0 && textW > innerW + 0.5 {
            let ellAdv: f32 = FontAtlasStore.ensure(style.atlasHdr, 0x2026, pixelSize: style.pxSize).advance * style.invScale
            let budget: f32 = FloatMath.max(innerW - ellAdv, 0.0)
            let fitEnd: u32 = UITextRenderer.findTruetypeFitEnd(style, off: off, endLim: endLim, budgetW: budget)
            let fitW: f32 = UITextWrap.measureRun(style, off: off, endLim: fitEnd)
            let sx: f32 = rect.x + padH + UITextRenderer.alignOffset(innerW, fitW + ellAdv, align: align == 3 ? 1 : align)
            UITextRenderer.paintLineGlyphs(dl, style, lineStart: off, lineEnd: fitEnd, startX: sx, baselineY: baseY)
            UITextRenderer.paintEllipsisGlyph(dl, style, atX: sx + fitW, baselineY: baseY)
            return
        }
        let sx: f32 = rect.x + padH + UITextRenderer.alignOffset(innerW, textW, align: align == 3 ? 1 : align)
        UITextRenderer.paintLineGlyphs(dl, style, lineStart: off, lineEnd: endLim, startX: sx, baselineY: baseY)
    }

    /// Paints single-line (with automatic `…` ellipsis truncation on overflow) or greedy-word-wrapped
    /// multi-line TrueType text with 4-bin subpixel quantization and pixel-snapped baselines.
    pub static fun paintTrueType(
        _ header: u64,
        _ idx: u32,
        _ dl: DisplayList,
        rect: Rect,
        atlasHdr: u64,
        len: u32,
        opacity: f32
    )
    spec { effects unsafe } {
        let hdr: *u64 = header
        let hf: *f32 = header
        let off: u32 = UISceneStore.loadU32(header, idx, UIColumn.textOffset)
        let tCap = hdr[5] as u32
        let endLim: u32 = off + len <= tCap ? (off + len) : tCap
        let flags: u32 = UISceneStore.loadU32(header, idx, UIColumn.flags)
        let style: TextRunStyle = UITextRenderer.buildStyle(header, idx, atlasHdr: atlasHdr, opacity: opacity)
        let asc: f32 = hf[31] * style.pt
        let capH: f32 = hf[34] * style.pt
        let extraLS: f32 = UISceneStore.loadF32(header, idx, UIColumn.lineSpacing)
        let lh: f32 = hf[33] * style.pt + extraLS
        let align: u32 = UISceneStore.loadU32(header, idx, UIColumn.alignment)
        let padH: f32 = UITextRenderer.clampPad(UISceneStore.loadF32(header, idx, UIColumn.padH))
        let padV: f32 = UITextRenderer.clampPad(UISceneStore.loadF32(header, idx, UIColumn.padV))
        let innerW: f32 = FloatMath.max(rect.width - 2.0 * padH, 0.0)
        if (flags & 128) == 0 {
            let isBtn: bool = UISceneStore.loadU32(header, idx, UIColumn.kind) == UINodeKind.button
            let baseY: f32 = UITextRenderer.snapBaselineY(
                rectY: rect.y, rectH: rect.height, padV: padV,
                ascender: asc, lineHeight: lh, capHeight: capH, isButton: isBtn, scale: style.bScale
            )
            UITextRenderer.paintSingleLineTrueType(
                dl, style, rect: rect, padH: padH, innerW: innerW, off: off, endLim: endLim, align: align, baseY: baseY
            )
            return
        }
        var pos: u32 = off
        var lineIdx: u32 = 0
        while pos < endLim && lineIdx < 32 limit 32 {
            let packed: u64 = UITextWrap.nextWrapBreak(style, start: pos, endLim: endLim, maxW: innerW)
            let lEnd = (packed >> 32) as u32
            let nxt = (packed & 0xFFFF_FFFF) as u32
            let lw: f32 = UITextWrap.measureRun(style, off: pos, endLim: lEnd)
            let sx: f32 = rect.x + padH + UITextRenderer.alignOffset(innerW, lw, align: align == 3 ? 0 : align)
            let baseY: f32 = UITextRenderer.snapPixel(
                rect.y + padV + asc + (lineIdx as f32) * lh, scale: style.bScale
            )
            UITextRenderer.paintLineGlyphs(dl, style, lineStart: pos, lineEnd: lEnd, startX: sx, baselineY: baseY)
            lineIdx += 1
            if nxt <= pos {
                break
            }
            pos = nxt
        }
    }
}

suite "UITextWrap & UITextRenderer Line Wrapping & Clamping" {
    test "splits lines on explicit newlines and clamps countWrappedLines safely without an atlas" {
        let scene = UIScene(capacity: 8, textCapacity: 64)
        let h: u64 = unsafe { scene.headerAddress() }
        require(h != 0)
        let idx: u32 = unsafe { UISceneStore.pushNode(h, kind: UINodeKind.text) }
        unsafe { UISceneStore.storeText(h, idx, "line1\nline2") }
        let lines: u32 = unsafe { UITextRenderer.countWrappedLines(h, idx, maxW: 120.0) }
        expect(lines == 1)

        let raw: Span<u8> = "a\nb"
        let style = TextRunStyle(
            atlasHdr: 0, tBuf: raw.rawPtr as u64,
            pt: 14.0, bScale: 2.0, invScale: 0.5, track: 0.0, pxSize: 28, fg: 0xFFFF_FFFF, underline: false
        )
        let brk: u64 = unsafe { UITextWrap.nextWrapBreak(style, start: 0, endLim: 3, maxW: 200.0) }
        expect((brk >> 32) == 1 && (brk & 0xFFFF_FFFF) == 2)
    }
}
