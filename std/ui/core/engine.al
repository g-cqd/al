/// Iterative O(N) 2-pass layout, `AutoScroll` & live-resize `ResponsiveGrid` engine for `UIScene` (`al.std.ui.core.engine`).
///
/// ```al
/// UISceneLayout.clampExtent(-5.0) == 0.0 && UISceneLayout.clampExtent(42.0) == 42.0
/// ```
proven mod al.std.ui.core.engine

use al.std.graphics.font.font_raster
use al.std.graphics.font.text_layout
use al.std.math.float_math
use al.std.math.geometry
use al.std.text.utf8_decoder
use al.std.ui.core.arena
use al.std.ui.core.concentric
use al.std.ui.core.text_render

/// Bounded iterative layout, `AutoScroll`, `ResponsiveGrid`, and clip-intersection engine for `UIScene`.
pub struct UISceneLayout: Sendable {
    /// Clamps any float extent to finite `[0.0, 1_000_000.0]`.
    pub static fun clampExtent(_ v: f32) -> f32 { FloatMath.clamp(FloatMath.sanitize(v, fallback: 0.0), lower: 0.0, upper: 1_000_000.0) }
    /// Returns `true` when node `idx` is hidden (`flags & 16`).
    pub static fun isHidden(_ header: u64, _ idx: u32) -> bool spec { effects unsafe } { (UISceneStore.loadU32(header, idx, UIColumn.flags) & 16) != 0 }
    /// Returns `true` when node `idx` is an `AutoScroll` viewport (`UINodeKind.autoScroll` or `autoScrollFlag`).
    pub static fun isAutoScroll(_ header: u64, _ idx: u32) -> bool spec { effects unsafe } {
        UISceneStore.loadU32(header, idx, UIColumn.kind) == UINodeKind.autoScroll || (UISceneStore.loadU32(header, idx, UIColumn.flags) & UIColumn.autoScrollFlag) != 0
    }
    /// Computes leading/center/trailing offset within `room` for `item`.
    pub static fun alignOffset(_ room: f32, _ item: f32, align: u32) -> f32 {
        let slack: f32 = FloatMath.max(room - item, 0.0)
        align == 1 ? (slack * 0.5) : (align == 2 ? slack : 0.0)
    }
    /// Computes responsive column count `clamp(floor((availW + gap) / (minColW + gap)), 1, childCount)`.
    pub static fun gridColumns(availW: f32, minColW: f32, gap: f32, childCount: u32) -> u32 {
        if childCount <= 1 { return 1 }
        let raw = FloatMath.floor((UISceneLayout.clampExtent(availW) + UISceneLayout.clampExtent(gap)) / (FloatMath.max(UISceneLayout.clampExtent(minColW), 1.0) + UISceneLayout.clampExtent(gap))) as i32
        let clamped: u32 = raw < 1 ? 1 : (raw as u32)
        clamped > childCount ? childCount : clamped
    }
    /// Counts visible direct children of container `idx`.
    pub static fun countVisibleChildren(_ header: u64, _ idx: u32) -> u32 spec { effects unsafe } {
        var visible: u32 = 0
        var c: u32 = UISceneStore.loadU32(header, idx, UIColumn.firstChild)
        while c != 0xFFFF_FFFF limit 65_536 {
            if !UISceneLayout.isHidden(header, c) { visible += 1 }
            c = UISceneLayout.nextChild(header, c)
        }
        visible
    }
    /// Returns the next sibling node ID (or `0xFFFF_FFFF` at end/cycle).
    pub static fun nextChild(_ header: u64, _ c: u32) -> u32 spec { effects unsafe } {
        let next: u32 = UISceneStore.loadU32(header, c, UIColumn.nextSibling)
        (next <= c && next != 0xFFFF_FFFF) ? 0xFFFF_FFFF : next
    }
    private static fun measureTextSize(_ header: u64, _ idx: u32) -> Size spec { effects unsafe } {
        let len: u32 = UISceneStore.loadU32(header, idx, UIColumn.textLength)
        if len == 0 { return Size(width: 0.0, height: 0.0) }
        let hdr: *u64 = header
        let hf: *f32 = header
        let sc: f32 = FloatMath.max(UISceneStore.loadF32(header, idx, UIColumn.fontScale), 0.5)
        let hasPt: bool = (UISceneStore.loadU32(header, idx, UIColumn.flags) & 8) != 0
        let atlasHdr: u64 = hdr[14]
        if atlasHdr == 0 {
            let bmpSc: f32 = hasPt ? FloatMath.max(sc / 9.0, 0.5) : sc
            return Size(width: ((len as f32) * 6.0 - 1.0) * bmpSc, height: 7.0 * bmpSc)
        }
        let pt: f32 = hasPt ? sc : (sc * 9.0)
        let bScale: f32 = FloatMath.max(hf[30], 1.0)
        let pxSize = FloatMath.clamp(FloatMath.floor(pt * bScale + 0.5), lower: 8.0, upper: 256.0) as u32
        let track: f32 = UISceneStore.loadF32(header, idx, UIColumn.tracking)
        let off: u32 = UISceneStore.loadU32(header, idx, UIColumn.textOffset)
        let lim: u32 = off + len <= (hdr[5] as u32) ? (off + len) : (hdr[5] as u32)
        var cur: u32 = off
        var prevCP: u32 = 0
        var advSum: f32 = 0.0
        while cur < lim limit 256 {
            let dec: UTF8Scalar = UTF8Decoder.nextRaw(hdr[2], cur, lim)
            if dec.byteLength == 0 { break }
            if prevCP != 0 { advSum = advSum + FontAtlasStore.kerningPoints(atlasHdr, leftCP: prevCP, rightCP: dec.codePoint, fontSize: pt) + track }
            advSum = advSum + FontAtlasStore.ensure(atlasHdr, dec.codePoint, pixelSize: pxSize).advance / bScale
            prevCP = dec.codePoint
            cur += dec.byteLength
        }
        let lineH: f32 = FloatMath.max(pt * FloatMath.max(hf[33], 1.0) + UISceneStore.loadF32(header, idx, UIColumn.lineSpacing), pt)
        let isMulti: bool = (UISceneStore.loadU32(header, idx, UIColumn.flags) & 128) != 0
        let fixedW: f32 = UISceneStore.loadF32(header, idx, UIColumn.fixedWidth)
        let lineCnt: u32 = isMulti ? UITextRenderer.countWrappedLines(header, idx, maxW: fixedW > 8.0 ? fixedW : 360.0) : 1
        Size(width: FloatMath.max(advSum, 0.0), height: lineH * (lineCnt as f32))
    }
    private static fun measureGrid(_ header: u64, _ idx: u32, availW: f32) -> Size spec { effects unsafe } {
        let visible: u32 = UISceneLayout.countVisibleChildren(header, idx)
        if visible == 0 { return Size(width: 0.0, height: 0.0) }
        let gap: f32 = UISceneLayout.clampExtent(UISceneStore.loadF32(header, idx, UIColumn.spacing))
        let rawMin: f32 = UISceneStore.loadF32(header, idx, UIColumn.fixedWidth)
        let minColW: f32 = rawMin > 0.0 ? UISceneLayout.clampExtent(rawMin) : 200.0
        let useW: f32 = availW > 0.0 ? availW : minColW
        let cols: u32 = UISceneLayout.gridColumns(availW: useW, minColW: minColW, gap: gap, childCount: visible)
        var totalH: f32 = 0.0
        var rowH: f32 = 0.0
        var colIdx: u32 = 0
        var rowIdx: u32 = 0
        var c: u32 = UISceneStore.loadU32(header, idx, UIColumn.firstChild)
        while c != 0xFFFF_FFFF limit 65_536 {
            if !UISceneLayout.isHidden(header, c) {
                rowH = FloatMath.max(rowH, UISceneLayout.clampExtent(UISceneStore.loadF32(header, c, UIColumn.measuredHeight)))
                colIdx += 1
                if colIdx >= cols {
                    totalH = UISceneLayout.clampExtent(totalH + rowH + (rowIdx > 0 ? gap : 0.0))
                    rowIdx += 1
                    colIdx = 0
                    rowH = 0.0
                }
            }
            c = UISceneLayout.nextChild(header, c)
        }
        if colIdx > 0 { totalH = UISceneLayout.clampExtent(totalH + rowH + (rowIdx > 0 ? gap : 0.0)) }
        Size(width: useW, height: totalH)
    }
    private static fun measureNode(_ header: u64, _ idx: u32) spec { effects unsafe } {
        if UISceneLayout.isHidden(header, idx) {
            UISceneStore.storeF32(header, idx, UIColumn.measuredWidth, 0.0)
            UISceneStore.storeF32(header, idx, UIColumn.measuredHeight, 0.0)
            return
        }
        let kind: u32 = UISceneStore.loadU32(header, idx, UIColumn.kind)
        let padH: f32 = UISceneLayout.clampExtent(UISceneStore.loadF32(header, idx, UIColumn.padH))
        let padV: f32 = UISceneLayout.clampExtent(UISceneStore.loadF32(header, idx, UIColumn.padV))
        var res = Size(width: 0.0, height: 0.0)
        if kind == UINodeKind.text || kind == UINodeKind.button { res = UISceneLayout.measureTextSize(header, idx) }
        else if kind == UINodeKind.grid { res = UISceneLayout.measureGrid(header, idx, availW: FloatMath.max(UISceneStore.loadF32(header, idx, UIColumn.frameWidth) - 2.0 * padH, 0.0)) }
        else if kind <= UINodeKind.card || kind == UINodeKind.scrollView || kind == UINodeKind.autoScroll { res = UISceneLayout.measureChildren(header, idx, kind: kind) }
        let fw: f32 = kind == UINodeKind.grid ? -1.0 : UISceneStore.loadF32(header, idx, UIColumn.fixedWidth)
        let fh: f32 = UISceneStore.loadF32(header, idx, UIColumn.fixedHeight)
        UISceneStore.storeF32(header, idx, UIColumn.measuredWidth, fw >= 0.0 ? UISceneLayout.clampExtent(fw) : UISceneLayout.clampExtent(res.width + 2.0 * padH))
        UISceneStore.storeF32(header, idx, UIColumn.measuredHeight, fh >= 0.0 ? UISceneLayout.clampExtent(fh) : UISceneLayout.clampExtent(res.height + 2.0 * padV))
    }
    private static fun measureChildren(_ header: u64, _ idx: u32, kind: u32) -> Size spec { effects unsafe } {
        let sp: f32 = UISceneLayout.clampExtent(UISceneStore.loadF32(header, idx, UIColumn.spacing))
        var sumMain: f32 = 0.0
        var maxCross: f32 = 0.0
        var maxW: f32 = 0.0
        var maxH: f32 = 0.0
        var visible: u32 = 0
        var child: u32 = UISceneStore.loadU32(header, idx, UIColumn.firstChild)
        while child != 0xFFFF_FFFF limit 65_536 {
            if !UISceneLayout.isHidden(header, child) {
                let cw: f32 = UISceneLayout.clampExtent(UISceneStore.loadF32(header, child, UIColumn.measuredWidth))
                let ch: f32 = UISceneLayout.clampExtent(UISceneStore.loadF32(header, child, UIColumn.measuredHeight))
                sumMain = UISceneLayout.clampExtent(sumMain + (kind == UINodeKind.hStack ? cw : ch) + (visible > 0 ? sp : 0.0))
                maxCross = FloatMath.max(maxCross, kind == UINodeKind.hStack ? ch : cw)
                maxW = FloatMath.max(maxW, cw)
                maxH = FloatMath.max(maxH, ch)
                visible += 1
            }
            child = UISceneLayout.nextChild(header, child)
        }
        if kind == UINodeKind.vStack || kind == UINodeKind.card || kind == UINodeKind.scrollView || kind == UINodeKind.autoScroll { return Size(width: maxCross, height: sumMain) }
        kind == UINodeKind.hStack ? Size(width: sumMain, height: maxCross) : Size(width: maxW, height: maxH)
    }
    private static fun stackTotals(_ header: u64, _ idx: u32, sp: f32, horizontal: bool) -> Size spec { effects unsafe } {
        var fixedSum: f32 = 0.0
        var totalFlex: f32 = 0.0
        var vis: u32 = 0
        var c: u32 = UISceneStore.loadU32(header, idx, UIColumn.firstChild)
        while c != 0xFFFF_FFFF limit 65_536 {
            if !UISceneLayout.isHidden(header, c) {
                let fw: f32 = UISceneLayout.clampExtent(UISceneStore.loadF32(header, c, UIColumn.flexWeight))
                let m: f32 = UISceneLayout.clampExtent(UISceneStore.loadF32(header, c, horizontal ? UIColumn.measuredWidth : UIColumn.measuredHeight))
                if fw > 0.0 { totalFlex = FloatMath.min(totalFlex + fw, 1_000_000.0) }
                fixedSum = UISceneLayout.clampExtent(fixedSum + m + (vis > 0 ? sp : 0.0))
                vis += 1
            }
            c = UISceneLayout.nextChild(header, c)
        }
        Size(width: fixedSum, height: totalFlex)
    }
    private static fun computeCrossExtent(_ header: u64, _ child: u32, crossRoom: f32, align: u32, horizontal: bool) -> f32 spec { effects unsafe } {
        let baseC: f32 = UISceneLayout.clampExtent(UISceneStore.loadF32(header, child, horizontal ? UIColumn.measuredHeight : UIColumn.measuredWidth))
        let kind: u32 = UISceneStore.loadU32(header, child, UIColumn.kind)
        let crossFixed: f32 = (!horizontal && kind == UINodeKind.grid) ? -1.0 : UISceneStore.loadF32(header, child, horizontal ? UIColumn.fixedHeight : UIColumn.fixedWidth)
        (align == 3 && kind != UINodeKind.spacer && crossFixed < 0.0) ? crossRoom : FloatMath.min(baseC, crossRoom)
    }
    private static fun placeChild(_ header: u64, _ child: u32, inner: Rect, cursor: f32, params: Rect, align: u32, horizontal: bool) -> f32 spec { effects unsafe } {
        let fw: f32 = UISceneLayout.clampExtent(UISceneStore.loadF32(header, child, UIColumn.flexWeight))
        let share: f32 = (fw > 0.0 && params.height > 0.0) ? (params.width * (fw / params.height)) : 0.0
        let baseM: f32 = UISceneLayout.clampExtent(UISceneStore.loadF32(header, child, horizontal ? UIColumn.measuredWidth : UIColumn.measuredHeight))
        let mainExt: f32 = FloatMath.clamp(baseM + share, lower: 0.0, upper: FloatMath.max(params.x - cursor, 0.0))
        let crossExt: f32 = UISceneLayout.computeCrossExtent(header, child, crossRoom: params.y, align: align, horizontal: horizontal)
        let crossOff: f32 = UISceneLayout.alignOffset(params.y, crossExt, align: align)
        UISceneStore.storeF32(header, child, UIColumn.frameX, horizontal ? inner.x + cursor : inner.x + crossOff)
        UISceneStore.storeF32(header, child, UIColumn.frameY, horizontal ? inner.y + crossOff : inner.y + cursor)
        UISceneStore.storeF32(header, child, UIColumn.frameWidth, horizontal ? mainExt : crossExt)
        UISceneStore.storeF32(header, child, UIColumn.frameHeight, horizontal ? crossExt : mainExt)
        mainExt
    }
    /// Places children of a `VStack` or `HStack` with flex distribution.
    pub static fun placeStack(_ header: u64, _ idx: u32, inner: Rect, horizontal: bool) spec { effects unsafe } {
        let sp: f32 = UISceneLayout.clampExtent(UISceneStore.loadF32(header, idx, UIColumn.spacing))
        let align: u32 = UISceneStore.loadU32(header, idx, UIColumn.alignment)
        let room: f32 = horizontal ? inner.width : inner.height
        let totals: Size = UISceneLayout.stackTotals(header, idx, sp: sp, horizontal: horizontal)
        let params = Rect(x: room, y: horizontal ? inner.height : inner.width, width: FloatMath.max(room - totals.width, 0.0), height: totals.height)
        var cursor: f32 = 0.0
        var c: u32 = UISceneStore.loadU32(header, idx, UIColumn.firstChild)
        while c != 0xFFFF_FFFF limit 65_536 {
            if !UISceneLayout.isHidden(header, c) {
                cursor = UISceneLayout.clampExtent(cursor + UISceneLayout.placeChild(header, c, inner: inner, cursor: cursor, params: params, align: align, horizontal: horizontal) + sp)
            }
            c = UISceneLayout.nextChild(header, c)
        }
    }
    /// Places children of an overlay (`ZStack`, `Root`).
    pub static fun placeOverlay(_ header: u64, _ idx: u32, inner: Rect) spec { effects unsafe } {
        let align: u32 = UISceneStore.loadU32(header, idx, UIColumn.alignment)
        var c: u32 = UISceneStore.loadU32(header, idx, UIColumn.firstChild)
        while c != 0xFFFF_FFFF limit 65_536 {
            if !UISceneLayout.isHidden(header, c) {
                let fw: f32 = UISceneStore.loadU32(header, c, UIColumn.kind) == UINodeKind.grid ? -1.0 : UISceneStore.loadF32(header, c, UIColumn.fixedWidth)
                let fh: f32 = UISceneStore.loadF32(header, c, UIColumn.fixedHeight)
                let w: f32 = (align == 3 && fw < 0.0) ? inner.width : FloatMath.min(UISceneLayout.clampExtent(UISceneStore.loadF32(header, c, UIColumn.measuredWidth)), inner.width)
                let h: f32 = (align == 3 && fh < 0.0) ? inner.height : FloatMath.min(UISceneLayout.clampExtent(UISceneStore.loadF32(header, c, UIColumn.measuredHeight)), inner.height)
                UISceneStore.storeF32(header, c, UIColumn.frameX, inner.x + UISceneLayout.alignOffset(inner.width, w, align: align))
                UISceneStore.storeF32(header, c, UIColumn.frameY, inner.y + UISceneLayout.alignOffset(inner.height, h, align: align))
                UISceneStore.storeF32(header, c, UIColumn.frameWidth, w)
                UISceneStore.storeF32(header, c, UIColumn.frameHeight, h)
            }
            c = UISceneLayout.nextChild(header, c)
        }
    }
    private static fun computeNodeClip(_ header: u64, _ idx: u32, rootW: f32, rootH: f32) spec { effects unsafe } {
        var cHi: *f32 = (header as *u64)[1]
        let parent: u32 = UISceneStore.loadU32(header, idx, UIColumn.parent)
        var x0: f32 = 0.0
        var y0: f32 = 0.0
        var x1: f32 = rootW
        var y1: f32 = rootH
        if parent != 0xFFFF_FFFF && parent < idx {
            let pFlags: u32 = UISceneStore.loadU32(header, parent, UIColumn.flags) & 18
            if pFlags != 0 { UISceneStore.storeU32(header, idx, UIColumn.flags, UISceneStore.loadU32(header, idx, UIColumn.flags) | pFlags) }
            UISceneStore.storeF32(header, idx, UIColumn.opacity, FloatMath.clamp(UISceneStore.loadF32(header, parent, UIColumn.opacity) * UISceneStore.loadF32(header, idx, UIColumn.opacity), lower: 0.0, upper: 1.0))
            x0 = UISceneStore.loadF32(header, parent, UIColumn.clipX)
            y0 = UISceneStore.loadF32(header, parent, UIColumn.clipY)
            x1 = cHi[(parent as u64) * 2]
            y1 = cHi[(parent as u64) * 2 + 1]
        }
        if (UISceneStore.loadU32(header, idx, UIColumn.flags) & 1) != 0 || UISceneLayout.isAutoScroll(header, idx) {
            let fx: f32 = UISceneStore.loadF32(header, idx, UIColumn.frameX)
            let fy: f32 = UISceneStore.loadF32(header, idx, UIColumn.frameY)
            x0 = FloatMath.max(x0, fx)
            y0 = FloatMath.max(y0, fy)
            x1 = FloatMath.min(x1, fx + UISceneStore.loadF32(header, idx, UIColumn.frameWidth))
            y1 = FloatMath.min(y1, fy + UISceneStore.loadF32(header, idx, UIColumn.frameHeight))
        }
        UISceneStore.storeF32(header, idx, UIColumn.clipX, x0)
        UISceneStore.storeF32(header, idx, UIColumn.clipY, y0)
        cHi[(idx as u64) * 2] = x1
        cHi[(idx as u64) * 2 + 1] = y1
    }
    private static fun setRootFrame(_ header: u64, rw: f32, rh: f32) spec { effects unsafe } {
        UISceneStore.storeF32(header, 0, UIColumn.frameX, 0.0)
        UISceneStore.storeF32(header, 0, UIColumn.frameY, 0.0)
        UISceneStore.storeF32(header, 0, UIColumn.frameWidth, rw)
        UISceneStore.storeF32(header, 0, UIColumn.frameHeight, rh)
    }
    private static fun runPlacePass(_ header: u64, count: usize, rw: f32, rh: f32) -> bool spec { effects unsafe } {
        UISceneLayout.setRootFrame(header, rw: rw, rh: rh)
        var needReflow = false
        for idx in 0..count {
            let i = idx as u32
            UISceneLayout.computeNodeClip(header, i, rootW: rw, rootH: rh)
            if !UISceneLayout.isHidden(header, i) && UIScenePlacer.dispatch(header, i) { needReflow = true }
        }
        needReflow
    }
    /// Runs bounded 2-pass `O(N)` layout (reflowing `ResponsiveGrid` into enclosing `AutoScroll` on the same frame).
    pub static fun layout(_ scene: UIScene, size: Size) -> u32 {
        let header: u64 = unsafe { scene.headerAddress() }
        let count = scene.nodeCount() as usize
        if header == 0 || count == 0 { return 0 }
        let rw: f32 = UISceneLayout.clampExtent(size.width)
        let rh: f32 = UISceneLayout.clampExtent(size.height)
        for pass in 0..2 {
            for rev in 0..count { unsafe { UISceneLayout.measureNode(header, (count - 1 - rev) as u32) } }
            let reflowed: bool = unsafe { UISceneLayout.runPlacePass(header, count: count, rw: rw, rh: rh) }
            if !reflowed || pass == 1 { break }
        }
        unsafe { ConcentricField.propagateScene(header, count: count, rootW: rw, rootH: rh) }
        count as u32
    }
    /// Word count (`64 x u64` = `512 B`) for `layoutDirty` node dirty-bitsets.
    pub static var dirtyWordCount: usize spec { effects no_alloc, no_recursion; ensures result == 64 } { 64 }
    /// Marks node `idx` dirty in the caller-owned `dirtyBits` bitset.
    pub static fun markDirty(dirtyBits: inout Span<u64>, at idx: u32) spec { effects no_alloc, no_recursion } {
        let w = (idx >> 6) as usize
        if w < dirtyBits.count { dirtyBits[w] = dirtyBits[w] | ((1 as u64) << ((idx & 63) as u64)) }
    }
    /// Returns `true` iff node `idx` is marked dirty in `dirtyBits`.
    pub static fun isDirty(_ dirtyBits: Span<u64>, at idx: u32) -> bool spec { effects no_alloc, no_recursion } {
        let w = (idx >> 6) as usize
        w >= dirtyBits.count ? true : ((dirtyBits[w] >> ((idx & 63) as u64)) & 1) != 0
    }
    /// Clears all dirty bits in `dirtyBits`.
    pub static fun clearDirty(dirtyBits: inout Span<u64>) spec { effects no_alloc, no_recursion } {
        for w in 0..dirtyBits.count { dirtyBits[w] = 0 }
    }
    private static fun markChildrenDirty(_ header: u64, _ idx: u32, dirtyBits: inout Span<u64>) spec { effects unsafe } {
        var c: u32 = UISceneStore.loadU32(header, idx, UIColumn.firstChild)
        while c != 0xFFFF_FFFF limit 65_536 {
            UISceneLayout.markDirty(&dirtyBits, at: c)
            c = UISceneLayout.nextChild(header, c)
        }
    }
    private static fun measureDirtyBottomUp(_ header: u64, count: usize, dirtyBits: inout Span<u64>) spec { effects unsafe } {
        for rev in 0..count {
            let i = (count - 1 - rev) as u32
            if !UISceneLayout.isDirty(dirtyBits, at: i) { continue }
            let oldW: f32 = UISceneStore.loadF32(header, i, UIColumn.measuredWidth)
            let oldH: f32 = UISceneStore.loadF32(header, i, UIColumn.measuredHeight)
            UISceneLayout.measureNode(header, i)
            if UISceneStore.loadF32(header, i, UIColumn.measuredWidth) != oldW || UISceneStore.loadF32(header, i, UIColumn.measuredHeight) != oldH {
                let p: u32 = UISceneStore.loadU32(header, i, UIColumn.parent)
                if p != 0xFFFF_FFFF && p < i { UISceneLayout.markDirty(&dirtyBits, at: p) }
            }
        }
    }
    /// Incremental dirty-bitset layout with size-equality early-cutoff (`AL-BUG-35`).
    pub static fun layoutDirty(_ scene: UIScene, size: Size, dirtyBits: inout Span<u64>) -> u32 {
        let header: u64 = unsafe { scene.headerAddress() }
        let count = scene.nodeCount() as usize
        if header == 0 || count == 0 { return 0 }
        let rw: f32 = UISceneLayout.clampExtent(size.width)
        let rh: f32 = UISceneLayout.clampExtent(size.height)
        if unsafe { UISceneStore.loadF32(header, 0, UIColumn.frameWidth) } != rw || unsafe { UISceneStore.loadF32(header, 0, UIColumn.frameHeight) } != rh {
            UISceneLayout.markDirty(&dirtyBits, at: 0)
        }
        unsafe { UISceneLayout.measureDirtyBottomUp(header, count: count, &dirtyBits) }
        if UISceneLayout.isDirty(dirtyBits, at: 0) { unsafe { UISceneLayout.setRootFrame(header, rw: rw, rh: rh) } }
        var laidOut: u32 = 0
        for idx in 0..count {
            let i = idx as u32
            if !UISceneLayout.isDirty(dirtyBits, at: i) { continue }
            laidOut +%= 1
            unsafe { UISceneLayout.computeNodeClip(header, i, rootW: rw, rootH: rh) }
            if !unsafe { UISceneLayout.isHidden(header, i) } {
                let _rf: bool = unsafe { UIScenePlacer.dispatch(header, i) }
                unsafe { UISceneLayout.markChildrenDirty(header, i, &dirtyBits) }
            }
        }
        if laidOut > 0 { unsafe { ConcentricField.propagateScene(header, count: count, rootW: rw, rootH: rh) } }
        UISceneLayout.clearDirty(&dirtyBits)
        laidOut
    }
}
/// Internal child-placement dispatcher (`AutoScroll`, `ResponsiveGrid`, `VStack`, `HStack`, `ZStack`).
pub struct UIScenePlacer: Sendable {
    private static fun takePendingScroll(_ header: u64, key: u32) -> f32 spec { effects unsafe } {
        var hu: *u32 = header
        var hf: *f32 = header
        if hu[41] != key { return 0.0 }
        let dy: f32 = hf[38]
        hu[41] = 0
        hf[38] = 0.0
        dy
    }
    /// Places children of `ScrollView` / `AutoScroll`, updating `ScrollStateTable` & clamping `[0, maxScroll]` on resize.
    pub static fun placeScroll(_ header: u64, _ idx: u32, inner: Rect) spec { effects unsafe } {
        let sp: f32 = UISceneLayout.clampExtent(UISceneStore.loadF32(header, idx, UIColumn.spacing))
        var off: f32 = UISceneLayout.clampExtent(UISceneStore.loadF32(header, idx, UIColumn.scrollOffset))
        if UISceneLayout.isAutoScroll(header, idx) {
            let rawHid: u32 = UISceneStore.loadU32(header, idx, UIColumn.hitID)
            let key: u32 = rawHid != 0 ? rawHid : (idx +% 1)
            if rawHid == 0 { UISceneStore.storeU32(header, idx, UIColumn.hitID, key) }
            let padV: f32 = UISceneLayout.clampExtent(UISceneStore.loadF32(header, idx, UIColumn.padV))
            let contentH: f32 = FloatMath.max(UISceneLayout.clampExtent(UISceneStore.loadF32(header, idx, UIColumn.measuredHeight)) - 2.0 * padV, 0.0)
            off = ScrollStateTable.update(header, key: key, contentH: contentH, viewportH: inner.height, deltaY: UIScenePlacer.takePendingScroll(header, key: key))
            UISceneStore.storeF32(header, idx, UIColumn.scrollOffset, off)
        }
        var cursor: f32 = 0.0 - off
        var c: u32 = UISceneStore.loadU32(header, idx, UIColumn.firstChild)
        while c != 0xFFFF_FFFF limit 65_536 {
            if !UISceneLayout.isHidden(header, c) {
                let ch: f32 = UISceneLayout.clampExtent(UISceneStore.loadF32(header, c, UIColumn.measuredHeight))
                UISceneStore.storeF32(header, c, UIColumn.frameX, inner.x)
                UISceneStore.storeF32(header, c, UIColumn.frameY, inner.y + cursor)
                UISceneStore.storeF32(header, c, UIColumn.frameWidth, inner.width)
                UISceneStore.storeF32(header, c, UIColumn.frameHeight, ch)
                cursor = cursor + ch + sp
            }
            c = UISceneLayout.nextChild(header, c)
        }
    }
    private static fun placeGridRow(_ header: u64, rowStart: u32, cols: u32, colW: f32, gap: f32, innerX: f32, rowY: f32) -> f32 spec { effects unsafe } {
        var rowH: f32 = 0.0
        var c: u32 = rowStart
        var seen: u32 = 0
        while c != 0xFFFF_FFFF && seen < cols limit 256 {
            if !UISceneLayout.isHidden(header, c) { rowH = FloatMath.max(rowH, UISceneLayout.clampExtent(UISceneStore.loadF32(header, c, UIColumn.measuredHeight)))
                seen += 1 }
            c = UISceneLayout.nextChild(header, c)
        }
        c = rowStart
        var col: u32 = 0
        while c != 0xFFFF_FFFF && col < cols limit 256 {
            if !UISceneLayout.isHidden(header, c) {
                UISceneStore.storeF32(header, c, UIColumn.frameX, innerX + (col as f32) * (colW + gap))
                UISceneStore.storeF32(header, c, UIColumn.frameY, rowY)
                UISceneStore.storeF32(header, c, UIColumn.frameWidth, colW)
                UISceneStore.storeF32(header, c, UIColumn.frameHeight, rowH)
                col += 1
            }
            c = UISceneLayout.nextChild(header, c)
        }
        rowH
    }
    private static fun advanceSiblings(_ header: u64, start: u32, skipVisible: u32) -> u32 spec { effects unsafe } {
        var c: u32 = start
        var adv: u32 = 0
        while c != 0xFFFF_FFFF && adv < skipVisible limit 256 {
            if !UISceneLayout.isHidden(header, c) { adv += 1 }
            let next: u32 = UISceneStore.loadU32(header, c, UIColumn.nextSibling)
            if next <= c && next != 0xFFFF_FFFF { return 0xFFFF_FFFF }
            c = next
        }
        c
    }
    /// Places children of `ResponsiveGrid` (`cols = clamp(floor((W+gap)/(minColW+gap)), 1, childCount)`).
    pub static fun placeGrid(_ header: u64, _ idx: u32, inner: Rect) -> bool spec { effects unsafe } {
        let visible: u32 = UISceneLayout.countVisibleChildren(header, idx)
        if visible == 0 { return false }
        let gap: f32 = UISceneLayout.clampExtent(UISceneStore.loadF32(header, idx, UIColumn.spacing))
        let rawMin: f32 = UISceneStore.loadF32(header, idx, UIColumn.fixedWidth)
        let cols: u32 = UISceneLayout.gridColumns(availW: inner.width, minColW: rawMin > 0.0 ? UISceneLayout.clampExtent(rawMin) : 200.0, gap: gap, childCount: visible)
        let colW: f32 = FloatMath.max((inner.width - ((cols - 1) as f32) * gap) / (cols as f32), 0.0)
        var y: f32 = inner.y
        var rows: u32 = 0
        var c: u32 = UISceneStore.loadU32(header, idx, UIColumn.firstChild)
        while c != 0xFFFF_FFFF limit 65_536 {
            let rowH: f32 = UIScenePlacer.placeGridRow(header, rowStart: c, cols: cols, colW: colW, gap: gap, innerX: inner.x, rowY: y)
            y = y + rowH + gap
            rows += 1
            c = UIScenePlacer.advanceSiblings(header, start: c, skipVisible: cols)
        }
        let padV: f32 = UISceneLayout.clampExtent(UISceneStore.loadF32(header, idx, UIColumn.padV))
        let totalH: f32 = UISceneLayout.clampExtent((rows > 0 ? (y - inner.y - gap) : 0.0) + 2.0 * padV)
        let prevM: f32 = UISceneStore.loadF32(header, idx, UIColumn.measuredHeight)
        UISceneStore.storeF32(header, idx, UIColumn.measuredHeight, totalH)
        UISceneStore.storeF32(header, idx, UIColumn.frameHeight, totalH)
        FloatMath.abs(totalH - prevM) > 0.5
    }
    /// Places children of node `i` according to its container kind; returns `true` if a `grid` height reflowed.
    pub static fun dispatch(_ header: u64, _ i: u32) -> bool spec { effects unsafe } {
        let ph: f32 = UISceneLayout.clampExtent(UISceneStore.loadF32(header, i, UIColumn.padH))
        let pv: f32 = UISceneLayout.clampExtent(UISceneStore.loadF32(header, i, UIColumn.padV))
        let inner = Rect(x: UISceneStore.loadF32(header, i, UIColumn.frameX) + ph, y: UISceneStore.loadF32(header, i, UIColumn.frameY) + pv, width: FloatMath.max(UISceneStore.loadF32(header, i, UIColumn.frameWidth) - 2.0 * ph, 0.0), height: FloatMath.max(UISceneStore.loadF32(header, i, UIColumn.frameHeight) - 2.0 * pv, 0.0))
        let kind: u32 = UISceneStore.loadU32(header, i, UIColumn.kind)
        if kind == UINodeKind.grid { return UIScenePlacer.placeGrid(header, i, inner: inner) }
        if kind == UINodeKind.scrollView || kind == UINodeKind.autoScroll || UISceneLayout.isAutoScroll(header, i) { UIScenePlacer.placeScroll(header, i, inner: inner) }
        else if kind == UINodeKind.vStack || kind == UINodeKind.card { UISceneLayout.placeStack(header, i, inner: inner, horizontal: false) }
        else if kind == UINodeKind.hStack { UISceneLayout.placeStack(header, i, inner: inner, horizontal: true) }
        else { UISceneLayout.placeOverlay(header, i, inner: inner) }
        false
    }
}

suite "UISceneLayout Stack, Flex, AutoScroll & ResponsiveGrid Engine" {
    test "measures and places vStack children with spacing and dirty-bitset early cutoff" {
        let scene = UIScene(capacity: 16, textCapacity: 64)
        let h: u64 = unsafe { scene.headerAddress() }
        require(h != 0)
        let root: u32 = unsafe { UISceneStore.pushNode(h, kind: UINodeKind.vStack) }
        let c1: u32 = unsafe { UISceneStore.pushNode(h, kind: UINodeKind.card) }
        let c2: u32 = unsafe { UISceneStore.pushNode(h, kind: UINodeKind.card) }
        unsafe {
            UISceneStore.storeF32(h, root, UIColumn.spacing, 10.0)
            UISceneStore.storeU32(h, root, UIColumn.firstChild, c1)
            UISceneStore.storeU32(h, root, UIColumn.lastChild, c2)
            UISceneStore.storeU32(h, c1, UIColumn.parent, root)
            UISceneStore.storeU32(h, c1, UIColumn.nextSibling, c2)
            UISceneStore.storeU32(h, c2, UIColumn.parent, root)
            UISceneStore.storeF32(h, c1, UIColumn.fixedWidth, 100.0)
            UISceneStore.storeF32(h, c1, UIColumn.fixedHeight, 30.0)
            UISceneStore.storeF32(h, c2, UIColumn.fixedWidth, 100.0)
            UISceneStore.storeF32(h, c2, UIColumn.fixedHeight, 50.0)
        }
        expect(UISceneLayout.layout(scene, size: Size(width: 200.0, height: 200.0)) == 3 && unsafe { UISceneStore.loadF32(h, c2, UIColumn.frameY) } == 40.0)
        var dirty = Span<u64>(stack: 64)
        expect(UISceneLayout.layoutDirty(scene, size: Size(width: 200.0, height: 200.0), &dirty) == 0)
        UISceneLayout.markDirty(&dirty, at: c1)
        expect(UISceneLayout.layoutDirty(scene, size: Size(width: 200.0, height: 200.0), &dirty) == 1)
        unsafe { UISceneStore.storeF32(h, c1, UIColumn.fixedHeight, 60.0) }
        UISceneLayout.markDirty(&dirty, at: c1)
        expect(UISceneLayout.layoutDirty(scene, size: Size(width: 200.0, height: 200.0), &dirty) == 3 && unsafe { UISceneStore.loadF32(h, c2, UIColumn.frameY) } == 70.0)
        scene.release()
    }
}
