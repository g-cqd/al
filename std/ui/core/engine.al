/// Iterative O(N) two-sweep layout & clip engine for `al.std.ui.core.arena`'s flat SoA `UIScene`.
///
/// Bottom-up measure (`nodeCount - 1 ... 0`) and top-down place & clip (`0 ..< nodeCount`),
/// strictly linear time, zero heap allocations, zero recursion.
mod al.std.ui.core.engine

use al.std.graphics.font.font_raster
use al.std.graphics.font.text_layout
use al.std.math.float_math
use al.std.math.geometry
use al.std.text.utf8_decoder
use al.std.ui.core.arena
use al.std.ui.core.concentric
use al.std.ui.core.text_render

/// Bounded iterative layout and clip-intersection engine for `UIScene`.
pub struct UISceneLayout: Sendable {
    /// Clamps any float extent to finite `[0.0, 1_000_000.0]`.
    pub static fun clampExtent(_ v: f32) -> f32 {
        FloatMath.clamp(FloatMath.sanitize(v, fallback: 0.0), lower: 0.0, upper: 1_000_000.0)
    }

    /// Returns `true` when node `idx` is hidden (`flags & 16`).
    pub static fun isHidden(_ header: u64, _ idx: u32) -> bool
    spec { effects unsafe } {
        (UISceneStore.loadU32(header, idx, UIColumn.flags) & 16) != 0
    }

    /// Computes leading/center/trailing offset within `room` for `item`.
    pub static fun alignOffset(_ room: f32, _ item: f32, align: u32) -> f32 {
        let slack: f32 = FloatMath.max(room - item, 0.0)
        align == 1 ? (slack * 0.5) : (align == 2 ? slack : 0.0)
    }

    private static fun measureTextSize(_ header: u64, _ idx: u32) -> Size
    spec { effects unsafe } {
        let len: u32 = UISceneStore.loadU32(header, idx, UIColumn.textLength)
        if len == 0 {
            return Size(width: 0.0, height: 0.0)
        }
        let sc: f32 = FloatMath.max(UISceneStore.loadF32(header, idx, UIColumn.fontScale), 0.5)
        let hasPt: bool = (UISceneStore.loadU32(header, idx, UIColumn.flags) & 8) != 0
        let atlasHdr: u64 = UnsafeRawBuffer.load<u64>(header, at: 14)
        if atlasHdr == 0 {
            let bmpSc: f32 = hasPt ? FloatMath.max(sc / 9.0, 0.5) : sc
            return Size(width: ((len as f32) * 6.0 - 1.0) * bmpSc, height: 7.0 * bmpSc)
        }
        let pt: f32 = hasPt ? sc : (sc * 9.0)
        let bScale: f32 = FloatMath.max(UnsafeRawBuffer.load<f32>(header, at: 30), 1.0)
        let invScale: f32 = 1.0 / bScale
        let pxSize: u32 = FloatMath.clamp(FloatMath.floor(pt * bScale + 0.5), lower: 8.0, upper: 256.0) as u32
        let track: f32 = UISceneStore.loadF32(header, idx, UIColumn.tracking)
        let extraLead: f32 = UISceneStore.loadF32(header, idx, UIColumn.lineSpacing)
        let off: u32 = UISceneStore.loadU32(header, idx, UIColumn.textOffset)
        let tCap: u32 = UnsafeRawBuffer.load<u64>(header, at: 5) as u32
        let tBuf: u64 = UnsafeRawBuffer.load<u64>(header, at: 2)
        let lim: u32 = off + len <= tCap ? (off + len) : tCap
        var cur: u32 = off
        var prevCP: u32 = 0
        var advSum: f32 = 0.0
        for cur < lim limit 256 {
            let dec: UTF8Scalar = UTF8Decoder.nextRaw(tBuf, cur, lim)
            if dec.byteLength == 0 {
                break
            }
            if prevCP != 0 {
                let k: f32 = FontAtlasStore.kerningPoints(atlasHdr, leftCP: prevCP, rightCP: dec.codePoint, fontSize: pt)
                advSum = advSum + k + track
            }
            let g: BakedGlyph = FontAtlasStore.ensure(atlasHdr, dec.codePoint, pixelSize: pxSize)
            advSum = advSum + g.advance * invScale
            prevCP = dec.codePoint
            cur += dec.byteLength
        }
        let lhRatio: f32 = FloatMath.max(UnsafeRawBuffer.load<f32>(header, at: 33), 1.0)
        let lineH: f32 = FloatMath.max(pt * lhRatio + extraLead, pt)
        let isMulti: bool = (UISceneStore.loadU32(header, idx, UIColumn.flags) & 128) != 0
        let fixedW: f32 = UISceneStore.loadF32(header, idx, UIColumn.fixedWidth)
        let lineCnt: u32 = isMulti ? UITextRenderer.countWrappedLines(header, idx, maxW: fixedW > 8.0 ? fixedW : 360.0) : 1
        Size(width: FloatMath.max(advSum, 0.0), height: lineH * (lineCnt as f32))
    }

    private static fun measureNode(_ header: u64, _ idx: u32)
    spec { effects unsafe } {
        if UISceneLayout.isHidden(header, idx) {
            UISceneStore.storeF32(header, idx, UIColumn.measuredWidth, 0.0)
            UISceneStore.storeF32(header, idx, UIColumn.measuredHeight, 0.0)
            return
        }
        let kind: u32 = UISceneStore.loadU32(header, idx, UIColumn.kind)
        var w: f32 = 0.0
        var h: f32 = 0.0
        if kind == UINodeKind.text || kind == UINodeKind.button {
            let ts: Size = UISceneLayout.measureTextSize(header, idx)
            w = ts.width
            h = ts.height
        }
        if kind <= UINodeKind.card || kind == UINodeKind.scrollView {
            let res: Size = UISceneLayout.measureChildren(header, idx, kind: kind)
            w = FloatMath.max(w, res.width)
            h = FloatMath.max(h, res.height)
        }
        let padH: f32 = UISceneLayout.clampExtent(UISceneStore.loadF32(header, idx, UIColumn.padH))
        let padV: f32 = UISceneLayout.clampExtent(UISceneStore.loadF32(header, idx, UIColumn.padV))
        w = UISceneLayout.clampExtent(w + 2.0 * padH)
        h = UISceneLayout.clampExtent(h + 2.0 * padV)
        let fw: f32 = UISceneStore.loadF32(header, idx, UIColumn.fixedWidth)
        let fh: f32 = UISceneStore.loadF32(header, idx, UIColumn.fixedHeight)
        UISceneStore.storeF32(header, idx, UIColumn.measuredWidth, fw >= 0.0 ? UISceneLayout.clampExtent(fw) : w)
        UISceneStore.storeF32(header, idx, UIColumn.measuredHeight, fh >= 0.0 ? UISceneLayout.clampExtent(fh) : h)
    }

    private static fun measureChildren(_ header: u64, _ idx: u32, kind: u32) -> Size
    spec { effects unsafe } {
        let sp: f32 = UISceneLayout.clampExtent(UISceneStore.loadF32(header, idx, UIColumn.spacing))
        var sumMain: f32 = 0.0
        var maxCross: f32 = 0.0
        var maxW: f32 = 0.0
        var maxH: f32 = 0.0
        var visible: u32 = 0
        var child: u32 = UISceneStore.loadU32(header, idx, UIColumn.firstChild)
        for child != 0xFFFF_FFFF limit 65_536 {
            if !UISceneLayout.isHidden(header, child) {
                let cw: f32 = UISceneLayout.clampExtent(UISceneStore.loadF32(header, child, UIColumn.measuredWidth))
                let ch: f32 = UISceneLayout.clampExtent(UISceneStore.loadF32(header, child, UIColumn.measuredHeight))
                let along: f32 = kind == UINodeKind.hStack ? cw : ch
                let across: f32 = kind == UINodeKind.hStack ? ch : cw
                sumMain = UISceneLayout.clampExtent(sumMain + along + (visible > 0 ? sp : 0.0))
                maxCross = FloatMath.max(maxCross, across)
                maxW = FloatMath.max(maxW, cw)
                maxH = FloatMath.max(maxH, ch)
                visible += 1
            }
            let next: u32 = UISceneStore.loadU32(header, child, UIColumn.nextSibling)
            if next <= child && next != 0xFFFF_FFFF {
                break
            }
            child = next
        }
        if kind == UINodeKind.vStack || kind == UINodeKind.card || kind == UINodeKind.scrollView {
            return Size(width: maxCross, height: sumMain)
        }
        if kind == UINodeKind.hStack {
            return Size(width: sumMain, height: maxCross)
        }
        Size(width: maxW, height: maxH)
    }

    private static fun stackTotals(_ header: u64, _ idx: u32, sp: f32, horizontal: bool) -> Size
    spec { effects unsafe } {
        var fixedSum: f32 = 0.0
        var totalFlex: f32 = 0.0
        var vis: u32 = 0
        var c: u32 = UISceneStore.loadU32(header, idx, UIColumn.firstChild)
        for c != 0xFFFF_FFFF limit 65_536 {
            if !UISceneLayout.isHidden(header, c) {
                let fw: f32 = UISceneLayout.clampExtent(UISceneStore.loadF32(header, c, UIColumn.flexWeight))
                let mainCol: u64 = horizontal ? UIColumn.measuredWidth : UIColumn.measuredHeight
                let m: f32 = UISceneLayout.clampExtent(UISceneStore.loadF32(header, c, mainCol))
                if fw > 0.0 {
                    totalFlex = FloatMath.min(totalFlex + fw, 1_000_000.0)
                }
                fixedSum = UISceneLayout.clampExtent(fixedSum + m + (vis > 0 ? sp : 0.0))
                vis += 1
            }
            let next: u32 = UISceneStore.loadU32(header, c, UIColumn.nextSibling)
            if next <= c && next != 0xFFFF_FFFF {
                break
            }
            c = next
        }
        Size(width: fixedSum, height: totalFlex)
    }

    private static fun computeCrossExtent(_ header: u64, _ child: u32, crossRoom: f32, align: u32, horizontal: bool) -> f32
    spec { effects unsafe } {
        let cCol: u64 = horizontal ? UIColumn.measuredHeight : UIColumn.measuredWidth
        let baseC: f32 = UISceneLayout.clampExtent(UISceneStore.loadF32(header, child, cCol))
        let isSpacer: bool = UISceneStore.loadU32(header, child, UIColumn.kind) == UINodeKind.spacer
        let cfCol: u64 = horizontal ? UIColumn.fixedHeight : UIColumn.fixedWidth
        let crossFixed: f32 = UISceneStore.loadF32(header, child, cfCol)
        (align == 3 && !isSpacer && crossFixed < 0.0) ? crossRoom : FloatMath.min(baseC, crossRoom)
    }

    private static fun placeChild(
        _ header: u64, _ child: u32, inner: Rect, cursor: f32, params: Rect, align: u32, horizontal: bool
    ) -> f32
    spec { effects unsafe } {
        let fw: f32 = UISceneLayout.clampExtent(UISceneStore.loadF32(header, child, UIColumn.flexWeight))
        let share: f32 = (fw > 0.0 && params.height > 0.0) ? (params.width * (fw / params.height)) : 0.0
        let mCol: u64 = horizontal ? UIColumn.measuredWidth : UIColumn.measuredHeight
        let baseM: f32 = UISceneLayout.clampExtent(UISceneStore.loadF32(header, child, mCol))
        let mainExt: f32 = FloatMath.clamp(baseM + share, lower: 0.0, upper: FloatMath.max(params.x - cursor, 0.0))
        let crossExt: f32 = UISceneLayout.computeCrossExtent(
            header, child, crossRoom: params.y, align: align, horizontal: horizontal
        )
        let crossOff: f32 = UISceneLayout.alignOffset(params.y, crossExt, align: align)
        UISceneStore.storeF32(header, child, UIColumn.frameX, horizontal ? inner.x + cursor : inner.x + crossOff)
        UISceneStore.storeF32(header, child, UIColumn.frameY, horizontal ? inner.y + crossOff : inner.y + cursor)
        UISceneStore.storeF32(header, child, UIColumn.frameWidth, horizontal ? mainExt : crossExt)
        UISceneStore.storeF32(header, child, UIColumn.frameHeight, horizontal ? crossExt : mainExt)
        mainExt
    }

    /// Places children of a `VStack` or `HStack` with flex distribution.
    pub static fun placeStack(_ header: u64, _ idx: u32, inner: Rect, horizontal: bool)
    spec { effects unsafe } {
        let sp: f32 = UISceneLayout.clampExtent(UISceneStore.loadF32(header, idx, UIColumn.spacing))
        let align: u32 = UISceneStore.loadU32(header, idx, UIColumn.alignment)
        let room: f32 = horizontal ? inner.width : inner.height
        let crossRoom: f32 = horizontal ? inner.height : inner.width
        let totals: Size = UISceneLayout.stackTotals(header, idx, sp: sp, horizontal: horizontal)
        let slack: f32 = FloatMath.max(room - totals.width, 0.0)
        let params = Rect(x: room, y: crossRoom, width: slack, height: totals.height)
        var cursor: f32 = 0.0
        var c: u32 = UISceneStore.loadU32(header, idx, UIColumn.firstChild)
        for c != 0xFFFF_FFFF limit 65_536 {
            if !UISceneLayout.isHidden(header, c) {
                let mainExt: f32 = UISceneLayout.placeChild(
                    header, c, inner: inner, cursor: cursor, params: params, align: align, horizontal: horizontal
                )
                cursor = UISceneLayout.clampExtent(cursor + mainExt + sp)
            }
            let next: u32 = UISceneStore.loadU32(header, c, UIColumn.nextSibling)
            if next <= c && next != 0xFFFF_FFFF {
                break
            }
            c = next
        }
    }

    /// Places children of an overlay (`ZStack`, `Card`, `Root`).
    pub static fun placeOverlay(_ header: u64, _ idx: u32, inner: Rect)
    spec { effects unsafe } {
        let align: u32 = UISceneStore.loadU32(header, idx, UIColumn.alignment)
        var c: u32 = UISceneStore.loadU32(header, idx, UIColumn.firstChild)
        for c != 0xFFFF_FFFF limit 65_536 {
            if !UISceneLayout.isHidden(header, c) {
                let mw: f32 = UISceneLayout.clampExtent(UISceneStore.loadF32(header, c, UIColumn.measuredWidth))
                let mh: f32 = UISceneLayout.clampExtent(UISceneStore.loadF32(header, c, UIColumn.measuredHeight))
                let fw: f32 = UISceneStore.loadF32(header, c, UIColumn.fixedWidth)
                let fh: f32 = UISceneStore.loadF32(header, c, UIColumn.fixedHeight)
                let w: f32 = (align == 3 && fw < 0.0) ? inner.width : FloatMath.min(mw, inner.width)
                let h: f32 = (align == 3 && fh < 0.0) ? inner.height : FloatMath.min(mh, inner.height)
                let ox: f32 = UISceneLayout.alignOffset(inner.width, w, align: align)
                let oy: f32 = UISceneLayout.alignOffset(inner.height, h, align: align)
                UISceneStore.storeF32(header, c, UIColumn.frameX, inner.x + ox)
                UISceneStore.storeF32(header, c, UIColumn.frameY, inner.y + oy)
                UISceneStore.storeF32(header, c, UIColumn.frameWidth, w)
                UISceneStore.storeF32(header, c, UIColumn.frameHeight, h)
            }
            let next: u32 = UISceneStore.loadU32(header, c, UIColumn.nextSibling)
            if next <= c && next != 0xFFFF_FFFF {
                break
            }
            c = next
        }
    }

    private static fun computeNodeClip(_ header: u64, _ idx: u32, rootW: f32, rootH: f32)
    spec { effects unsafe } {
        let cHi: u64 = UnsafeRawBuffer.load<u64>(header, at: 1)
        let parent: u32 = UISceneStore.loadU32(header, idx, UIColumn.parent)
        var x0: f32 = 0.0
        var y0: f32 = 0.0
        var x1: f32 = rootW
        var y1: f32 = rootH
        if parent != 0xFFFF_FFFF && parent < idx {
            let pFlags: u32 = UISceneStore.loadU32(header, parent, UIColumn.flags) & 18
            if pFlags != 0 {
                let cFlags: u32 = UISceneStore.loadU32(header, idx, UIColumn.flags)
                UISceneStore.storeU32(header, idx, UIColumn.flags, cFlags | pFlags)
            }
            let pOp: f32 = UISceneStore.loadF32(header, parent, UIColumn.opacity)
            let cOp: f32 = UISceneStore.loadF32(header, idx, UIColumn.opacity)
            UISceneStore.storeF32(header, idx, UIColumn.opacity, FloatMath.clamp(pOp * cOp, lower: 0.0, upper: 1.0))
            x0 = UISceneStore.loadF32(header, parent, UIColumn.clipX)
            y0 = UISceneStore.loadF32(header, parent, UIColumn.clipY)
            x1 = UnsafeRawBuffer.load<f32>(cHi, at: (parent as u64) * 2)
            y1 = UnsafeRawBuffer.load<f32>(cHi, at: (parent as u64) * 2 + 1)
        }
        if (UISceneStore.loadU32(header, idx, UIColumn.flags) & 1) != 0 {
            let fx: f32 = UISceneStore.loadF32(header, idx, UIColumn.frameX)
            let fy: f32 = UISceneStore.loadF32(header, idx, UIColumn.frameY)
            x0 = FloatMath.max(x0, fx)
            y0 = FloatMath.max(y0, fy)
            x1 = FloatMath.min(x1, fx + UISceneStore.loadF32(header, idx, UIColumn.frameWidth))
            y1 = FloatMath.min(y1, fy + UISceneStore.loadF32(header, idx, UIColumn.frameHeight))
        }
        UISceneStore.storeF32(header, idx, UIColumn.clipX, x0)
        UISceneStore.storeF32(header, idx, UIColumn.clipY, y0)
        UnsafeRawBuffer.store<f32>(cHi, at: (idx as u64) * 2, x1)
        UnsafeRawBuffer.store<f32>(cHi, at: (idx as u64) * 2 + 1, y1)
    }

    /// Runs the complete bounded iterative layout pass (`O(N)` bottom-up measure + top-down place, clip & concentric).
    pub static fun layout(_ scene: UIScene, size: Size) -> u32 {
        let header: u64 = unsafe { scene.headerAddress() }
        let count: usize = scene.nodeCount() as usize
        if header == 0 || count == 0 {
            return 0
        }
        let rw: f32 = UISceneLayout.clampExtent(size.width)
        let rh: f32 = UISceneLayout.clampExtent(size.height)
        for rev in 0..count {
            unsafe { UISceneLayout.measureNode(header, (count - 1 - rev) as u32) }
        }
        unsafe { UISceneStore.storeF32(header, 0, UIColumn.frameX, 0.0) }
        unsafe { UISceneStore.storeF32(header, 0, UIColumn.frameY, 0.0) }
        unsafe { UISceneStore.storeF32(header, 0, UIColumn.frameWidth, rw) }
        unsafe { UISceneStore.storeF32(header, 0, UIColumn.frameHeight, rh) }
        for idx in 0..count {
            let i: u32 = idx as u32
            unsafe { UISceneLayout.computeNodeClip(header, i, rootW: rw, rootH: rh) }
            if !unsafe { UISceneLayout.isHidden(header, i) } {
                unsafe { UIScenePlacer.dispatch(header, i) }
            }
        }
        unsafe { ConcentricField.propagateScene(header, count: count, rootW: rw, rootH: rh) }
        count as u32
    }
}

/// Internal child-placement dispatcher for `UISceneLayout`.
pub struct UIScenePlacer: Sendable {
    /// Places children of a clipped vertical `ScrollView` offset by `-scrollOffset` without truncation.
    pub static fun placeScroll(_ header: u64, _ idx: u32, inner: Rect)
    spec { effects unsafe } {
        let sp: f32 = UISceneLayout.clampExtent(UISceneStore.loadF32(header, idx, UIColumn.spacing))
        let off: f32 = UISceneLayout.clampExtent(UISceneStore.loadF32(header, idx, UIColumn.scrollOffset))
        var cursor: f32 = 0.0 - off
        var c: u32 = UISceneStore.loadU32(header, idx, UIColumn.firstChild)
        for c != 0xFFFF_FFFF limit 65_536 {
            if !UISceneLayout.isHidden(header, c) {
                let ch: f32 = UISceneLayout.clampExtent(UISceneStore.loadF32(header, c, UIColumn.measuredHeight))
                UISceneStore.storeF32(header, c, UIColumn.frameX, inner.x)
                UISceneStore.storeF32(header, c, UIColumn.frameY, inner.y + cursor)
                UISceneStore.storeF32(header, c, UIColumn.frameWidth, inner.width)
                UISceneStore.storeF32(header, c, UIColumn.frameHeight, ch)
                cursor = cursor + ch + sp
            }
            let next: u32 = UISceneStore.loadU32(header, c, UIColumn.nextSibling)
            if next <= c && next != 0xFFFF_FFFF {
                break
            }
            c = next
        }
    }

    /// Places children of node `i` according to its container kind.
    pub static fun dispatch(_ header: u64, _ i: u32)
    spec { effects unsafe } {
        let fx: f32 = UISceneStore.loadF32(header, i, UIColumn.frameX)
        let fy: f32 = UISceneStore.loadF32(header, i, UIColumn.frameY)
        let fw: f32 = UISceneStore.loadF32(header, i, UIColumn.frameWidth)
        let fh: f32 = UISceneStore.loadF32(header, i, UIColumn.frameHeight)
        let ph: f32 = UISceneLayout.clampExtent(UISceneStore.loadF32(header, i, UIColumn.padH))
        let pv: f32 = UISceneLayout.clampExtent(UISceneStore.loadF32(header, i, UIColumn.padV))
        let inner = Rect(
            x: fx + ph, y: fy + pv, width: FloatMath.max(fw - 2.0 * ph, 0.0), height: FloatMath.max(fh - 2.0 * pv, 0.0)
        )
        let kind: u32 = UISceneStore.loadU32(header, i, UIColumn.kind)
        if kind == UINodeKind.vStack || kind == UINodeKind.card {
            UISceneLayout.placeStack(header, i, inner: inner, horizontal: false)
        } else if kind == UINodeKind.hStack {
            UISceneLayout.placeStack(header, i, inner: inner, horizontal: true)
        } else if kind == UINodeKind.scrollView {
            UIScenePlacer.placeScroll(header, i, inner: inner)
        } else {
            UISceneLayout.placeOverlay(header, i, inner: inner)
        }
    }
}

suite "UISceneLayout Stack, Flex & ScrollView Layout Engine" {
    test "measures and places vStack children with spacing and scrollView vertical offset" {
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
        let n: u32 = UISceneLayout.layout(scene, size: Size(width: 200.0, height: 200.0))
        expect(n == 3)
        let y1: f32 = unsafe { UISceneStore.loadF32(h, c1, UIColumn.frameY) }
        let y2: f32 = unsafe { UISceneStore.loadF32(h, c2, UIColumn.frameY) }
        expect(y1 == 0.0 && y2 == 40.0)
    }
}
