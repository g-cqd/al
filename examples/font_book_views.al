/// Layout & Metal `DisplayList` view renderers for `examples/ui_font_book.al`.
proven mod examples.font_book_views

use al.std.graphics.font.font_discovery
use al.std.graphics.font.font_draw
use al.std.graphics.font.font_raster
use al.std.graphics.font.unicode_map
use al.std.graphics.render.render
use al.std.math.float_math
use al.std.math.geometry
use al.std.ui.core.concentric

/// Complete UI & scroll state for the System Font Book & Unicode Minimap Explorer.
pub struct FontBookState {
    pub var familyIdx: u32
    pub var faceIdx: u32
    pub var activeTab: u32
    pub var tabSlide: f32
    pub var sidebarScroll: f32
    pub var sampleScroll: f32
    pub var gridScroll: f32
    pub var hoverX: f32
    pub var hoverY: f32
    pub var selectedCharIdx: u32
    pub var draggingMinimap: bool
    pub var draggingContent: u32
    pub var dragLastY: f32
    pub var dragMoved: bool
    pub var faceUpem: u32
    pub var faceAsc: i32
    pub var faceDesc: i32
    pub var faceCap: i32
    pub var faceGlyphs: u32
}

/// Shared layout geometry constants and scroll-bound calculations (full-bleed clips, internal padding).
pub struct FontBookLayout {
    /// Sidebar width in logical points.
    pub static fun sidebarW() -> f32 { 248.0 }
    /// Top toolbar height in logical points.
    pub static fun headerH() -> f32 { 86.0 }
    /// Bottom Unicode inspector bar height in logical points.
    pub static fun footerH() -> f32 { 36.0 }
    /// Sidebar row height in logical points.
    pub static fun rowH() -> f32 { 29.0 }
    /// Character cell pitch (width and height) in logical points.
    pub static fun cellPitch() -> f32 { 72.0 }
    /// Segmented control outer bounds inside the top toolbar.
    pub static fun segRect(_ w: f32) -> Rect {
        Rect(x: FloatMath.max(w - 246.0, 264.0), y: 12.0, width: 230.0, height: 30.0)
    }
    /// Right-edge Unicode minimap bounds (`x`, `y`, `width`, `height`) in Characters mode.
    pub static fun minimapRect(_ w: f32, _ h: f32) -> Rect {
        Rect(x: FloatMath.max(w - 104.0, 320.0), y: FontBookLayout.headerH() + 12.0, width: 92.0, height: FloatMath.max(h - FontBookLayout.headerH() - FontBookLayout.footerH() - 24.0, 120.0))
    }
    /// Full-bleed character grid clip viewport (zero edge clipping of cell borders!).
    pub static fun gridRect(_ w: f32, _ h: f32) -> Rect {
        let sx: f32 = FontBookLayout.sidebarW()
        let gw: f32 = FloatMath.max(w - sx - 112.0, 160.0)
        Rect(x: sx, y: FontBookLayout.headerH(), width: gw, height: FloatMath.max(h - FontBookLayout.headerH() - FontBookLayout.footerH(), 100.0))
    }
    /// Number of character columns fitting cleanly inside `gridW` with `16pt` left/right inner padding.
    pub static fun gridCols(_ gridW: f32) -> u32 {
        let usable: f32 = FloatMath.max(gridW - 32.0, 64.0)
        let raw = FloatMath.floor((usable + 8.0) / FontBookLayout.cellPitch()) as i32
        (raw < 4 ? 4 : (raw > 20 ? 20 : raw)) as u32
    }
    /// Maximum valid vertical scroll offset for the Typeface sidebar.
    pub static fun maxSidebarScroll(_ idx: SystemFontIndex, _ h: f32) -> f32 {
        FloatMath.max((idx.familyCount() as f32) * FontBookLayout.rowH() + 20.0 - (h - 43.0), 0.0)
    }
    /// Maximum valid vertical scroll offset for the virtualized character grid.
    pub static fun maxGridScroll(_ cov: UnicodeCoverage, cols: u32, gridH: f32) -> f32 {
        let n: u32 = cov.count()
        let rows: u32 = cols == 0 ? 0 : ((n +% cols -% 1) / cols)
        FloatMath.max((rows as f32) * FontBookLayout.cellPitch() + 24.0 - gridH, 0.0)
    }
}

/// High-DPI Retina Metal views for Sidebar, Header, Sample Text, Character Grid & Unicode Minimap.
pub struct FontBookViews {
    /// Packs `RGBA8888` channels into a `u32`.
    pub static fun rgba(_ r: u32, _ g: u32, _ b: u32, _ a: u32) -> u32 {
        ((r & 255) << 24) | ((g & 255) << 16) | ((b & 255) << 8) | (a & 255)
    }
    private static fun paintSidebarRow(
        _ dl: DisplayList, _ atlas: FontAtlas, _ cf: ConcentricField, _ idx: SystemFontIndex, _ st: FontBookState,
        fi: u32, ry: f32, sw: f32, scale: f32
    ) {
        let rh: f32 = FontBookLayout.rowH()
        let selected: bool = fi == st.familyIdx
        let hovered: bool = !selected && st.hoverX >= 6.0 && st.hoverX < sw - 8.0 && st.hoverY >= ry && st.hoverY < ry + rh
        if selected || hovered {
            let pillR = Rect(x: 8.0, y: ry + 2.0, width: sw - 22.0, height: rh - 4.0)
            let cr: f32 = cf.resolveUniform(inner: pillR, layer: 2, minRadius: 6.0, fallback: 7.0, propagate: false)
            let _r: bool = dl.squircle(pillR, color: selected ? FontBookViews.rgba(10, 132, 255, 255) : FontBookViews.rgba(38, 40, 49, 255), radius: cr)
        }
        var nameBuf = Span<u8>(capacity: 64)
        let nLen: usize = idx.familyName(fi, &nameBuf)
        let txtCol: u32 = selected ? FontBookViews.rgba(255, 255, 255, 255) : FontBookViews.rgba(222, 226, 236, 255)
        let _nt: f32 = FontDraw.drawBytes(dl, atlas, nameBuf, count: nLen, x: 16.0, baselineY: ry + 19.0, fontSize: 12.5, rgba: txtCol, scale: scale, fontSlot: 0, maxWidth: sw - 62.0)
        let fc: u32 = idx.faceCount(familyIdx: fi)
        if fc > 1 {
            var fcBuf = Span<u8>(capacity: 8)
            let fl: usize = FontDraw.formatU32(fc, &fcBuf)
            let fCol: u32 = selected ? FontBookViews.rgba(218, 238, 255, 255) : FontBookViews.rgba(128, 134, 152, 255)
            let _ft: f32 = FontDraw.drawBytes(dl, atlas, fcBuf, count: fl, x: sw - 34.0, baselineY: ry + 18.5, fontSize: 10.5, rgba: fCol, scale: scale, fontSlot: 0)
        }
    }

    /// Paints the scrollable left Typeface sidebar + concentric active selection + elastic scrollbar thumb.
    pub static fun paintSidebar(
        _ dl: DisplayList, _ atlas: FontAtlas, _ cf: ConcentricField, _ idx: SystemFontIndex, _ st: FontBookState, h: f32, scale: f32
    ) {
        let sw: f32 = FontBookLayout.sidebarW()
        let sbRect = Rect(x: 0.0, y: 0.0, width: sw, height: h)
        let _sbSlot: u32 = cf.publishUniform(frame: sbRect, radius: 14.0, layer: 1)
        let _bg: bool = dl.rect(sbRect, color: FontBookViews.rgba(21, 21, 26, 255))
        let _div: bool = dl.rect(Rect(x: sw - 1.0, y: 0.0, width: 1.0, height: h), color: FontBookViews.rgba(46, 46, 56, 255))
        let _hdiv: bool = dl.rect(Rect(x: 0.0, y: 42.0, width: sw - 1.0, height: 1.0), color: FontBookViews.rgba(38, 40, 48, 255))
        let _hdr: f32 = FontDraw.drawText(dl, atlas, "TYPEFACES", x: 14.0, baselineY: 26.0, fontSize: 11.5, rgba: FontBookViews.rgba(148, 152, 168, 255), scale: scale, fontSlot: 0)
        var cntBuf = Span<u8>(capacity: 12)
        let cntLen: usize = FontDraw.formatU32(idx.familyCount(), &cntBuf)
        let cntRect = Rect(x: sw - 54.0, y: 12.0, width: 40.0, height: 20.0)
        let _pill: bool = dl.squircle(cntRect, color: FontBookViews.rgba(38, 40, 50, 255), radius: cf.resolveUniform(inner: cntRect, layer: 2, minRadius: 8.0, fallback: 9.0, propagate: false))
        let _ct: f32 = FontDraw.drawBytes(dl, atlas, cntBuf, count: cntLen, x: sw - 43.0, baselineY: 26.0, fontSize: 11.0, rgba: FontBookViews.rgba(195, 200, 216, 255), scale: scale, fontSlot: 0)
        let listTop: f32 = 43.0
        let listH: f32 = FloatMath.max(h - listTop, 20.0)
        let _cl: bool = dl.pushClip(Rect(x: 0.0, y: listTop, width: sw - 1.0, height: listH))
        let rh: f32 = FontBookLayout.rowH()
        let first = FloatMath.max(FloatMath.floor((st.sidebarScroll - 6.0) / rh), 0.0) as u32
        let visRows: u32 = (FloatMath.ceil(listH / rh) as u32) + 3
        let total: u32 = idx.familyCount()
        for off in 0..(visRows as usize) {
            let fi: u32 = first +% (off as u32)
            if fi >= total {
                break
            }
            FontBookViews.paintSidebarRow(dl, atlas, cf, idx, st, fi: fi, ry: listTop + 6.0 + (fi as f32) * rh - st.sidebarScroll, sw: sw, scale: scale)
        }
        let maxS: f32 = FontBookLayout.maxSidebarScroll(idx, h)
        if maxS > 1.0 {
            let trackH: f32 = FloatMath.max(listH - 12.0, 24.0)
            let clampedS: f32 = FloatMath.clamp(st.sidebarScroll, lower: 0.0, upper: maxS)
            let over: f32 = FloatMath.abs(st.sidebarScroll - clampedS)
            let baseH: f32 = FloatMath.clamp((trackH / (trackH + maxS)) * trackH, lower: 26.0, upper: trackH)
            let thumbH: f32 = FloatMath.max(baseH - over * 0.4, 16.0)
            let thumbY: f32 = listTop + 6.0 + (clampedS / maxS) * (trackH - thumbH)
            let _sb: bool = dl.squircle(Rect(x: sw - 7.0, y: thumbY, width: 4.0, height: thumbH), color: FontBookViews.rgba(110, 114, 132, 160), radius: 2.0)
        }
        dl.popClip()
    }
    private static fun paintStylePills(_ dl: DisplayList, _ atlas: FontAtlas, _ idx: SystemFontIndex, _ st: FontBookState, sx: f32, w: f32, scale: f32) {
        let fc: u32 = idx.faceCount(familyIdx: st.familyIdx)
        var px: f32 = sx + 18.0
        var styBuf = Span<u8>(capacity: 48)
        let _lbl: f32 = FontDraw.drawText(dl, atlas, "Font:", x: px, baselineY: 66.0, fontSize: 12.0, rgba: FontBookViews.rgba(142, 148, 166, 255), scale: scale, fontSlot: 0)
        px += 40.0
        for i in 0..(fc <= 10 ? (fc as usize) : 10) {
            let sl: usize = idx.faceStyleName(familyIdx: st.familyIdx, faceIdx: i as u32, &styBuf)
            let pillW: f32 = FloatMath.clamp((sl as f32) * 7.2 + 22.0, lower: 58.0, upper: 150.0)
            if px + pillW > w - 120.0 {
                break
            }
            let isSel: bool = (i as u32) == st.faceIdx
            let _p: bool = dl.squircle(Rect(x: px, y: 50.0, width: pillW, height: 24.0), color: isSel ? FontBookViews.rgba(10, 132, 255, 255) : FontBookViews.rgba(38, 40, 48, 255), radius: 7.0)
            let _pt: f32 = FontDraw.drawBytes(dl, atlas, styBuf, count: sl, x: px + 10.0, baselineY: 66.0, fontSize: 11.5, rgba: isSel ? FontBookViews.rgba(255, 255, 255, 255) : FontBookViews.rgba(212, 216, 228, 255), scale: scale, fontSlot: 0, maxWidth: pillW - 14.0)
            px = px + pillW + 8.0
        }
    }
    /// Paints the top toolbar: Typeface title, concentric spring-animated Segmented Control, and Font pills.
    pub static fun paintHeader(
        _ dl: DisplayList, _ atlas: FontAtlas, _ cf: ConcentricField, _ idx: SystemFontIndex, _ cov: UnicodeCoverage, _ st: FontBookState, w: f32, scale: f32
    ) {
        let sx: f32 = FontBookLayout.sidebarW()
        let hh: f32 = FontBookLayout.headerH()
        let _bg: bool = dl.rect(Rect(x: sx, y: 0.0, width: w - sx, height: hh), color: FontBookViews.rgba(25, 25, 31, 255))
        let _ln: bool = dl.rect(Rect(x: sx, y: hh - 1.0, width: w - sx, height: 1.0), color: FontBookViews.rgba(46, 46, 56, 255))
        var famBuf = Span<u8>(capacity: 64)
        let famLen: usize = idx.familyName(st.familyIdx, &famBuf)
        let _tt: f32 = FontDraw.drawBytes(dl, atlas, famBuf, count: famLen, x: sx + 18.0, baselineY: 32.0, fontSize: 18.0, rgba: FontBookViews.rgba(246, 248, 252, 255), scale: scale, fontSlot: 0, maxWidth: FloatMath.max(w - sx - 280.0, 120.0))
        let seg: Rect = FontBookLayout.segRect(w)
        let _segSlot: u32 = cf.publishUniform(frame: seg, radius: 9.0, layer: 1)
        let _sb: bool = dl.squircle(seg, color: FontBookViews.rgba(16, 16, 20, 255), radius: 9.0)
        let _sbr: bool = dl.border(seg, color: FontBookViews.rgba(52, 54, 66, 255), radius: 9.0, width: 1.0)
        let halfW: f32 = seg.width * 0.5
        let thumbRect = Rect(x: seg.x + st.tabSlide * halfW + 2.0, y: seg.y + 2.0, width: halfW - 4.0, height: seg.height - 4.0)
        let thumbR: f32 = cf.resolveUniform(inner: thumbRect, layer: 2, minRadius: 4.0, fallback: 7.0, propagate: false)
        let _act: bool = dl.squircle(thumbRect, color: FontBookViews.rgba(56, 58, 70, 255), radius: thumbR)
        let c0: u32 = st.activeTab == 0 ? FontBookViews.rgba(255, 255, 255, 255) : FontBookViews.rgba(156, 162, 178, 255)
        let c1: u32 = st.activeTab == 1 ? FontBookViews.rgba(255, 255, 255, 255) : FontBookViews.rgba(156, 162, 178, 255)
        let _t0: f32 = FontDraw.drawText(dl, atlas, "Sample Text", x: seg.x + 22.0, baselineY: seg.y + 19.5, fontSize: 12.5, rgba: c0, scale: scale, fontSlot: 0)
        let _t1: f32 = FontDraw.drawText(dl, atlas, "Characters", x: seg.x + halfW + 26.0, baselineY: seg.y + 19.5, fontSize: 12.5, rgba: c1, scale: scale, fontSlot: 0)
        FontBookViews.paintStylePills(dl, atlas, idx, st, sx: sx, w: w, scale: scale)
        var chBuf = Span<u8>(capacity: 12)
        let chL: usize = FontDraw.formatU32(cov.count(), &chBuf)
        let numX: f32 = w - 62.0 - (chL as f32) * 7.2
        let numW: f32 = FontDraw.drawBytes(dl, atlas, chBuf, count: chL, x: numX, baselineY: 66.0, fontSize: 11.5, rgba: FontBookViews.rgba(130, 198, 255, 255), scale: scale, fontSlot: 0)
        let _cl: f32 = FontDraw.drawText(dl, atlas, "chars", x: numX + numW + 5.0, baselineY: 66.0, fontSize: 11.5, rgba: FontBookViews.rgba(142, 148, 166, 255), scale: scale, fontSlot: 0)
    }
    private static fun drawSpecimenRow(_ dl: DisplayList, _ atlas: FontAtlas, label: Str, sample: Str, x: f32, y: f32, size: f32, ascR: f32, descR: f32, maxW: f32, scale: f32) -> f32 {
        let _l: f32 = FontDraw.drawText(dl, atlas, label, x: x, baselineY: y, fontSize: 10.5, rgba: FontBookViews.rgba(126, 132, 150, 255), scale: scale, fontSlot: 0)
        let baseY: f32 = y + 10.0 + size * ascR
        let _s: f32 = FontDraw.drawText(dl, atlas, sample, x: x, baselineY: baseY, fontSize: size, rgba: FontBookViews.rgba(244, 246, 252, 255), scale: scale, fontSlot: 1, maxWidth: maxW)
        baseY + size * descR + 28.0
    }
    /// Computes total content height of the Sample Text tab for the active font's real OpenType metrics.
    pub static fun sampleContentHeight(_ st: FontBookState) -> f32 {
        let invU: f32 = 1.0 / FloatMath.max(st.faceUpem as f32, 1.0)
        let ascR: f32 = FloatMath.clamp((st.faceAsc as f32) * invU, lower: 0.85, upper: 2.4)
        let descR: f32 = FloatMath.clamp((0.0 - (st.faceDesc as f32)) * invU, lower: 0.25, upper: 1.5)
        28.0 + (52.0 + 32.0 + 22.0 + 18.0 + 16.0 + 13.0) * (ascR + descR) + 6.0 * 38.0 + 120.0
    }
    /// Paints Tab 0 (`Sample Text`): scrollable multi-size specimen using real font ascent/descent metrics.
    pub static fun paintSampleTab(_ dl: DisplayList, _ atlas: FontAtlas, _ cov: UnicodeCoverage, _ st: FontBookState, w: f32, h: f32, scale: f32) {
        let sx: f32 = FontBookLayout.sidebarW()
        let hh: f32 = FontBookLayout.headerH()
        let viewW: f32 = FloatMath.max(w - sx, 120.0)
        let viewH: f32 = FloatMath.max(h - hh, 100.0)
        let _cl: bool = dl.pushClip(Rect(x: sx, y: hh, width: viewW, height: viewH))
        let x0: f32 = sx + 28.0
        let maxW: f32 = FloatMath.max(viewW - 56.0, 120.0)
        let invU: f32 = 1.0 / FloatMath.max(st.faceUpem as f32, 1.0)
        let ascR: f32 = FloatMath.clamp((st.faceAsc as f32) * invU, lower: 0.85, upper: 2.4)
        let descR: f32 = FloatMath.clamp((0.0 - (st.faceDesc as f32)) * invU, lower: 0.25, upper: 1.5)
        var y: f32 = hh + 24.0 - st.sampleScroll
        y = FontBookViews.drawSpecimenRow(dl, atlas, label: "52 pt Display", sample: "Aa Bb Gg Rr 0123456789", x: x0, y: y, size: 52.0, ascR: ascR, descR: descR, maxW: maxW, scale: scale)
        y = FontBookViews.drawSpecimenRow(dl, atlas, label: "32 pt Headline", sample: "The quick brown fox jumps over a lazy dog.", x: x0, y: y, size: 32.0, ascR: ascR, descR: descR, maxW: maxW, scale: scale)
        y = FontBookViews.drawSpecimenRow(dl, atlas, label: "22 pt Uppercase & Punctuation", sample: "PACK MY BOX WITH FIVE DOZEN LIQUOR JUGS — &?!@#", x: x0, y: y, size: 22.0, ascR: ascR, descR: descR, maxW: maxW, scale: scale)
        y = FontBookViews.drawSpecimenRow(dl, atlas, label: "18 pt OpenType GPOS Kerning Pairs", sample: "AVATAR  To  Tr  Wa  We  Yo  Wave  Typography", x: x0, y: y, size: 18.0, ascR: ascR, descR: descR, maxW: maxW, scale: scale)
        y = FontBookViews.drawSpecimenRow(dl, atlas, label: "16 pt Unicode Accents & Math", sample: "café résumé naïve über  •  ± × ÷ ≠ ≤ ≥ → ←  •  € £ ¥ § ©", x: x0, y: y, size: 16.0, ascR: ascR, descR: descR, maxW: maxW, scale: scale)
        y = FontBookViews.drawSpecimenRow(dl, atlas, label: "13 pt Body Copy", sample: "Pure-al CoreFont zero-copy mmap SFNT + OpenType GPOS kerning + analytical R8 scanline rasterizer.", x: x0, y: y, size: 13.0, ascR: ascR, descR: descR, maxW: maxW, scale: scale)
        let card = Rect(x: x0, y: y, width: FloatMath.min(maxW, 560.0), height: 74.0)
        let _card: bool = dl.squircle(card, color: FontBookViews.rgba(26, 27, 34, 255), radius: 12.0)
        let _cbrd: bool = dl.border(card, color: FontBookViews.rgba(48, 50, 62, 255), radius: 12.0, width: 1.0)
        let _mt: f32 = FontDraw.drawText(dl, atlas, "CoreFont OpenType Metrics", x: x0 + 16.0, baselineY: y + 24.0, fontSize: 12.0, rgba: FontBookViews.rgba(148, 154, 174, 255), scale: scale, fontSlot: 0)
        var nb = Span<u8>(capacity: 12)
        let _m1: f32 = FontDraw.drawText(dl, atlas, "UPEM:", x: x0 + 16.0, baselineY: y + 52.0, fontSize: 12.0, rgba: FontBookViews.rgba(130, 136, 154, 255), scale: scale, fontSlot: 0)
        let _v1: f32 = FontDraw.drawBytes(dl, atlas, nb, count: FontDraw.formatU32(st.faceUpem, &nb), x: x0 + 58.0, baselineY: y + 52.0, fontSize: 12.5, rgba: FontBookViews.rgba(240, 244, 252, 255), scale: scale, fontSlot: 0)
        let _m2: f32 = FontDraw.drawText(dl, atlas, "Glyphs:", x: x0 + 130.0, baselineY: y + 52.0, fontSize: 12.0, rgba: FontBookViews.rgba(130, 136, 154, 255), scale: scale, fontSlot: 0)
        let _v2: f32 = FontDraw.drawBytes(dl, atlas, nb, count: FontDraw.formatU32(st.faceGlyphs, &nb), x: x0 + 180.0, baselineY: y + 52.0, fontSize: 12.5, rgba: FontBookViews.rgba(240, 244, 252, 255), scale: scale, fontSlot: 0)
        let _m3: f32 = FontDraw.drawText(dl, atlas, "Unicode Mapped:", x: x0 + 258.0, baselineY: y + 52.0, fontSize: 12.0, rgba: FontBookViews.rgba(130, 136, 154, 255), scale: scale, fontSlot: 0)
        let _v3: f32 = FontDraw.drawBytes(dl, atlas, nb, count: FontDraw.formatU32(cov.count(), &nb), x: x0 + 368.0, baselineY: y + 52.0, fontSize: 12.5, rgba: FontBookViews.rgba(56, 189, 248, 255), scale: scale, fontSlot: 0)
        dl.popClip()
    }
    private static fun paintMinimapTick(_ dl: DisplayList, _ atlas: FontAtlas, mm: Rect, innerTop: f32, rowH: f32, bIdx: f32, lbl: Str, scale: f32) {
        let ty: f32 = innerTop + bIdx * rowH
        let _tk: bool = dl.rect(Rect(x: mm.x + 6.0, y: ty, width: mm.width - 12.0, height: 1.0), color: FontBookViews.rgba(255, 255, 255, 22))
        let _lt: f32 = FontDraw.drawText(dl, atlas, lbl, x: mm.x + 9.0, baselineY: ty + 9.5, fontSize: 8.5, rgba: FontBookViews.rgba(146, 154, 176, 255), scale: scale, fontSlot: 0)
    }
    private static fun paintMinimap(_ dl: DisplayList, _ atlas: FontAtlas, _ cf: ConcentricField, _ cov: UnicodeCoverage, mm: Rect, firstVisIdx: u32, lastVisIdx: u32, scale: f32) {
        let mmR: f32 = 12.0
        let _mmSlot: u32 = cf.publishUniform(frame: mm, radius: mmR, layer: 1)
        let _bg: bool = dl.squircle(mm, color: FontBookViews.rgba(19, 20, 26, 255), radius: mmR)
        let _bd: bool = dl.border(mm, color: FontBookViews.rgba(46, 48, 60, 255), radius: mmR, width: 1.0)
        let _cl: bool = dl.pushClip(Rect(x: mm.x + 1.0, y: mm.y + 1.0, width: mm.width - 2.0, height: mm.height - 2.0))
        let innerTop: f32 = mm.y + 12.0
        let innerH: f32 = FloatMath.max(mm.height - 24.0, 32.0)
        let barX: f32 = mm.x + 44.0
        let maxBarW: f32 = FloatMath.max(mm.width - 52.0, 12.0)
        let invMax: f32 = 1.0 / FloatMath.max(cov.maxBucketDensity() as f32, 1.0)
        let rowH: f32 = innerH / 256.0
        for b in 0..256 {
            let d: u32 = cov.bucketDensity(b as u32)
            if d == 0 {
                continue
            }
            let frac: f32 = FloatMath.clamp((d as f32) * invMax, lower: 0.16, upper: 1.0)
            let _bar: bool = dl.rect(Rect(x: barX, y: innerTop + (b as f32) * rowH, width: FloatMath.max(frac * maxBarW, 4.0), height: FloatMath.max(rowH + 0.7, 1.8)), color: FontBookViews.rgba(56, (120.0 + frac * 95.0) as u32, (165.0 + frac * 90.0) as u32, 235))
        }
        FontBookViews.paintMinimapTick(dl, atlas, mm: mm, innerTop: innerTop, rowH: rowH, bIdx: 0.0, lbl: "0000", scale: scale)
        FontBookViews.paintMinimapTick(dl, atlas, mm: mm, innerTop: innerTop, rowH: rowH, bIdx: 24.0, lbl: "2000", scale: scale)
        FontBookViews.paintMinimapTick(dl, atlas, mm: mm, innerTop: innerTop, rowH: rowH, bIdx: 48.0, lbl: "4000", scale: scale)
        FontBookViews.paintMinimapTick(dl, atlas, mm: mm, innerTop: innerTop, rowH: rowH, bIdx: 96.0, lbl: "8000", scale: scale)
        FontBookViews.paintMinimapTick(dl, atlas, mm: mm, innerTop: innerTop, rowH: rowH, bIdx: 144.0, lbl: "C000", scale: scale)
        FontBookViews.paintMinimapTick(dl, atlas, mm: mm, innerTop: innerTop, rowH: rowH, bIdx: 168.0, lbl: "E000", scale: scale)
        FontBookViews.paintMinimapTick(dl, atlas, mm: mm, innerTop: innerTop, rowH: rowH, bIdx: 192.0, lbl: "10000", scale: scale)
        let n: u32 = cov.count()
        if n > 0 {
            let b0: u32 = UnicodeCoverage.bucketForCodePoint(cov.codePointAt(firstVisIdx < n ? firstVisIdx : (n - 1)))
            let b1: u32 = UnicodeCoverage.bucketForCodePoint(cov.codePointAt(lastVisIdx < n ? lastVisIdx : (n - 1)))
            let vh: f32 = FloatMath.clamp(((b1 >= b0 ? (b1 - b0 + 1) : 1) as f32) * rowH, lower: 14.0, upper: mm.height - 8.0)
            let vy: f32 = FloatMath.clamp(innerTop + (b0 as f32) * rowH - 2.0, lower: mm.y + 4.0, upper: mm.maxY() - vh - 4.0)
            let vp = Rect(x: mm.x + 4.0, y: vy, width: mm.width - 8.0, height: vh)
            let vpR: f32 = cf.resolveUniform(inner: vp, layer: 2, minRadius: 4.0, fallback: 8.0, propagate: false)
            let _vf: bool = dl.squircle(vp, color: FontBookViews.rgba(255, 255, 255, 36), radius: vpR)
            let _vb: bool = dl.border(vp, color: FontBookViews.rgba(255, 255, 255, 225), radius: vpR, width: 1.4)
        }
        dl.popClip()
    }
    private static fun paintGlyphCell(_ dl: DisplayList, _ atlas: FontAtlas, _ st: FontBookState, idx: u32, cp: u32, cx: f32, cy: f32, scale: f32) {
        let cell = Rect(x: cx, y: cy, width: 64.0, height: 64.0)
        let isSel: bool = idx == st.selectedCharIdx
        let isHov: bool = !isSel && cell.contains(x: st.hoverX, y: st.hoverY)
        let bg: u32 = isSel ? FontBookViews.rgba(20, 56, 98, 255) : (isHov ? FontBookViews.rgba(38, 41, 52, 255) : FontBookViews.rgba(25, 26, 33, 255))
        let _tile: bool = dl.squircle(cell, color: bg, radius: 9.0)
        if isSel || isHov {
            let brCol: u32 = isSel ? FontBookViews.rgba(10, 132, 255, 255) : FontBookViews.rgba(86, 92, 114, 255)
            let _br: bool = dl.border(cell, color: brCol, radius: 9.0, width: 1.2)
        }
        FontDraw.drawCodePointCentered(dl, atlas, cp: cp, box: Rect(x: cx, y: cy + 4.0, width: 64.0, height: 42.0), fontSize: 26.0, rgba: FontBookViews.rgba(244, 246, 252, 255), scale: scale, fontSlot: 1)
        var hexBuf = Span<u8>(capacity: 12)
        let hl: usize = FontDraw.formatCodePoint(cp, &hexBuf)
        let _hx: f32 = FontDraw.drawBytes(dl, atlas, hexBuf, count: hl, x: cx + (hl > 6 ? 10.0 : 14.0), baselineY: cy + 57.5, fontSize: 9.5, rgba: FontBookViews.rgba(146, 154, 174, 255), scale: scale, fontSlot: 0)
    }

    /// Paints Tab 1 (`Characters`): full-bleed clipped glyph grid + concentric Unicode Minimap + Inspector bar.
    pub static fun paintCharactersTab(
        _ dl: DisplayList, _ atlas: FontAtlas, _ cf: ConcentricField, _ cov: UnicodeCoverage, _ st: FontBookState, w: f32, h: f32, scale: f32
    ) {
        let grid: Rect = FontBookLayout.gridRect(w, h)
        let mm: Rect = FontBookLayout.minimapRect(w, h)
        let cols: u32 = FontBookLayout.gridCols(grid.width)
        let pitch: f32 = FontBookLayout.cellPitch()
        let firstRow = FloatMath.max(FloatMath.floor((st.gridScroll - 14.0) / pitch), 0.0) as u32
        let visRows: u32 = (FloatMath.ceil(grid.height / pitch) as u32) + 3
        let n: u32 = cov.count()
        let _cl: bool = dl.pushClip(grid)
        for rOff in 0..(visRows as usize) {
            let row: u32 = firstRow +% (rOff as u32)
            let cy: f32 = grid.y + 14.0 + (row as f32) * pitch - st.gridScroll
            for c in 0..(cols as usize) {
                let idx: u32 = row *% cols +% (c as u32)
                if idx >= n {
                    break
                }
                FontBookViews.paintGlyphCell(dl, atlas, st, idx: idx, cp: cov.codePointAt(idx), cx: grid.x + 16.0 + (c as f32) * pitch, cy: cy, scale: scale)
            }
        }
        dl.popClip()
        FontBookViews.paintMinimap(dl, atlas, cf, cov, mm: mm, firstVisIdx: firstRow *% cols, lastVisIdx: (firstRow +% visRows) *% cols, scale: scale)
        let fy: f32 = h - FontBookLayout.footerH()
        let sx: f32 = FontBookLayout.sidebarW()
        let _fb: bool = dl.rect(Rect(x: sx, y: fy, width: w - sx, height: FontBookLayout.footerH()), color: FontBookViews.rgba(21, 22, 28, 255))
        let _fl: bool = dl.rect(Rect(x: sx, y: fy, width: w - sx, height: 1.0), color: FontBookViews.rgba(46, 46, 56, 255))
        if n > 0 {
            let inspIdx: u32 = FontBookViews.hoveredOrSelectedIdx(grid: grid, st: st, cols: cols, n: n)
            let selCP: u32 = cov.codePointAt(inspIdx)
            var hexBuf = Span<u8>(capacity: 12)
            let hl: usize = FontDraw.formatCodePoint(selCP, &hexBuf)
            let _h1: f32 = FontDraw.drawBytes(dl, atlas, hexBuf, count: hl, x: sx + 18.0, baselineY: fy + 23.0, fontSize: 13.0, rgba: FontBookViews.rgba(56, 189, 248, 255), scale: scale, fontSlot: 0)
            let _b1: f32 = FontDraw.drawText(dl, atlas, UnicodeCoverage.blockName(selCP), x: sx + 94.0, baselineY: fy + 23.0, fontSize: 12.5, rgba: FontBookViews.rgba(226, 230, 240, 255), scale: scale, fontSlot: 0)
            let _h2: f32 = FontDraw.drawText(dl, atlas, "Scroll or drag grid / Unicode minimap ->", x: FloatMath.max(w - 285.0, sx + 260.0), baselineY: fy + 23.0, fontSize: 11.5, rgba: FontBookViews.rgba(134, 142, 162, 255), scale: scale, fontSlot: 0)
        }
    }

    private static fun hoveredOrSelectedIdx(grid: Rect, _ st: FontBookState, cols: u32, n: u32) -> u32 {
        if grid.contains(x: st.hoverX, y: st.hoverY) {
            let pitch: f32 = FontBookLayout.cellPitch()
            let col = FloatMath.floor((st.hoverX - grid.x - 16.0) / pitch) as i32
            let row = FloatMath.floor((st.hoverY - grid.y - 14.0 + st.gridScroll) / pitch) as i32
            if col >= 0 && row >= 0 && (col as u32) < cols {
                let ci: u32 = (row as u32) *% cols +% (col as u32)
                if ci < n {
                    return ci
                }
            }
        }
        st.selectedCharIdx < n ? st.selectedCharIdx : 0
    }
}

test "FontBookLayout computes bounded grid columns, rects, and RGBA8888 packing" {
    let seg: Rect = FontBookLayout.segRect(1120.0)
    let mm: Rect = FontBookLayout.minimapRect(1120.0, 740.0)
    let grid: Rect = FontBookLayout.gridRect(1120.0, 740.0)
    let cols: u32 = FontBookLayout.gridCols(grid.width)
    let colsNarrow: u32 = FontBookLayout.gridCols(120.0)
    let colsWide: u32 = FontBookLayout.gridCols(5000.0)
    let c: u32 = FontBookViews.rgba(0x12, 0x34, 0x56, 0xFF)
    expect(seg.width == 230.0 && mm.width == 92.0 && grid.x == 248.0)
    expect(cols >= 4 && cols <= 20 && colsNarrow == 4 && colsWide == 20)
    expect(c == 0x1234_56FF)
}
