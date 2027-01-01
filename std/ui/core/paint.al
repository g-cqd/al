/// Clip-aware Z-order hit-testing and DisplayList painting for `al.std.ui.core.arena`'s `UIScene`.
///
/// Features CoreGraphics / Zed GPUI 4-bin horizontal subpixel glyph quantization, multi-line
/// word-wrapping & underline decoration (via `UITextRenderer`), analytical SDF circular progress
/// gauges (`UINodeKind.gauge`), hierarchical `.opacity()`, and scroll-container hit-testing.
///
/// ```al
/// let scene = UIScene(capacity: 16, textCapacity: 64)
/// let n: u32 = UISceneEngine.layout(scene, size: Size(width: 200.0, height: 100.0))
/// n == 0
/// ```
proven mod al.std.ui.core.paint

use al.std.core.protocols
use al.std.graphics.render.render
use al.std.math.float_math
use al.std.math.geometry
use al.std.text.string
use al.std.text.text_stream
use al.std.ui.core.arena
use al.std.ui.core.engine
use al.std.ui.core.interaction
use al.std.ui.core.pixel_grid
use al.std.ui.core.text_render

/// Structured paint pass telemetry returned by `UISceneEngine.paintWithStats` (`no_alloc`, `TextOutputStreamable`).
pub struct PaintStats: Equatable, TextOutputStreamable, Sendable {
    /// Total UI scene nodes inspected in this paint pass.
    pub let nodeCount: u32
    /// Number of visible surfaces / scrollbars drawn.
    pub let drawnSurfaces: u32
    /// Total GPU `DisplayList` commands emitted.
    pub let commandCount: u32

    /// `TextOutputStreamable`: streams `"PaintStats(nodes=<n>, drawn=<d>, commands=<c>)"` (`0` allocs on `TextSpanSink`).
    pub fun write(to out: inout some TextOutputStream) -> bool {
        TextStreamFmt.writeText(to: &out, b"PaintStats(nodes=")
            && TextStreamFmt.writeU64(to: &out, self.nodeCount as u64)
            && TextStreamFmt.writeText(to: &out, b", drawn=")
            && TextStreamFmt.writeU64(to: &out, self.drawnSurfaces as u64)
            && TextStreamFmt.writeText(to: &out, b", commands=")
            && TextStreamFmt.writeU64(to: &out, self.commandCount as u64)
            && TextStreamFmt.writeByte(to: &out, ')')
    }

    /// Formats this paint telemetry snapshot into an owned `String`.
    pub fun toString() -> String {
        var s = String(capacity: 64)
        _ = self.write(to: &s)
        s
    }
}

/// Clip-aware Z-order hit-tester and `DisplayList` emitter for `UIScene`.
pub struct UISceneEngine: Sendable {
    /// Runs bounded iterative layout on `scene` inside `size` (`O(N)`).
    pub static fun layout(_ scene: UIScene, size: Size) -> u32 {
        UISceneLayout.layout(scene, size: size)
    }

    private static fun hitTestNode(_ header: u64, _ idx: u32, x: f32, y: f32, scrollOnly: bool) -> u32
    spec { effects unsafe } {
        let hid: u32 = UISceneStore.loadU32(header, idx, UIColumn.hitID)
        if hid == 0 || (UISceneStore.loadU32(header, idx, UIColumn.flags) & 18) != 0 {
            return 0
        }
        let kind: u32 = UISceneStore.loadU32(header, idx, UIColumn.kind)
        let isScroll: bool = kind == UINodeKind.scrollView || kind == UINodeKind.autoScroll || UISceneLayout.isAutoScroll(header, idx)
        if scrollOnly != isScroll {
            return 0
        }
        let cHi: *f32 = (header as *u64)[1]
        let cx0: f32 = UISceneStore.loadF32(header, idx, UIColumn.clipX)
        let cy0: f32 = UISceneStore.loadF32(header, idx, UIColumn.clipY)
        let cx1: f32 = cHi[(idx as u64) * 2]
        let cy1: f32 = cHi[(idx as u64) * 2 + 1]
        if x < cx0 || x >= cx1 || y < cy0 || y >= cy1 {
            return 0
        }
        let rect = Rect(
            x: UISceneStore.loadF32(header, idx, UIColumn.frameX),
            y: UISceneStore.loadF32(header, idx, UIColumn.frameY),
            width: UISceneStore.loadF32(header, idx, UIColumn.frameWidth),
            height: UISceneStore.loadF32(header, idx, UIColumn.frameHeight)
        )
        rect.contains(x: x, y: y) ? hid : 0
    }

    /// Clip-aware Z-order hit-test: returns the topmost enabled interactive `hitID` at `(x, y)` (or `0`).
    pub static fun hitTest(_ scene: UIScene, x: f32, y: f32) -> u32 {
        let header: u64 = unsafe { scene.headerAddress() }
        let count = scene.nodeCount() as usize
        if header == 0 || count == 0 || !FloatMath.isFinite(x) || !FloatMath.isFinite(y) {
            return 0
        }
        for rev in 0..count {
            let hid: u32 = unsafe { UISceneEngine.hitTestNode(header, (count - 1 - rev) as u32, x: x, y: y, scrollOnly: false) }
            if hid != 0 {
                return hid
            }
        }
        0
    }

    /// Clip-aware Z-order scroll hit-test: returns the topmost `ScrollView` `hitID` at `(x, y)` (or `0`).
    pub static fun hitTestScroll(_ scene: UIScene, x: f32, y: f32) -> u32 {
        let header: u64 = unsafe { scene.headerAddress() }
        let count = scene.nodeCount() as usize
        if header == 0 || count == 0 || !FloatMath.isFinite(x) || !FloatMath.isFinite(y) {
            return 0
        }
        for rev in 0..count {
            let hid: u32 = unsafe { UISceneEngine.hitTestNode(header, (count - 1 - rev) as u32, x: x, y: y, scrollOnly: true) }
            if hid != 0 {
                return hid
            }
        }
        0
    }

    private static fun paintText(_ header: u64, _ idx: u32, _ dl: DisplayList, rect: Rect, opacity: f32)
    spec { effects unsafe } {
        let len: u32 = UISceneStore.loadU32(header, idx, UIColumn.textLength)
        if len == 0 {
            return
        }
        let hdr: *u64 = header
        let atlasHdr: u64 = hdr[14]
        if atlasHdr != 0 {
            UITextRenderer.paintTrueType(header, idx, dl, rect: rect, atlasHdr: atlasHdr, len: len, opacity: opacity)
            return
        }
        let off: u32 = UISceneStore.loadU32(header, idx, UIColumn.textOffset)
        let tCap = hdr[5] as u32
        let tBuf: *u8 = hdr[2]
        let rawSc: f32 = FloatMath.max(UISceneStore.loadF32(header, idx, UIColumn.fontScale), 0.5)
        let hasPt: bool = (UISceneStore.loadU32(header, idx, UIColumn.flags) & 8) != 0
        let sc: f32 = hasPt ? FloatMath.max(rawSc / 9.0, 0.5) : rawSc
        let rawFg: u32 = UISceneStore.loadU32(header, idx, UIColumn.foregroundColor)
        let fg: u32 = UISceneInput.modulateAlpha(rawFg, opacity: opacity)
        let align: u32 = UISceneStore.loadU32(header, idx, UIColumn.alignment)
        let padH: f32 = UISceneLayout.clampExtent(UISceneStore.loadF32(header, idx, UIColumn.padH))
        let padV: f32 = UISceneLayout.clampExtent(UISceneStore.loadF32(header, idx, UIColumn.padV))
        let textW: f32 = ((len as f32) * 6.0 - 1.0) * sc
        let innerW: f32 = FloatMath.max(rect.width - 2.0 * padH, 0.0)
        let innerH: f32 = FloatMath.max(rect.height - 2.0 * padV, 0.0)
        let baseX: f32 = rect.x + padH + UISceneLayout.alignOffset(innerW, textW, align: align == 3 ? 1 : align)
        let baseY: f32 = rect.y + padV + FloatMath.max((innerH - 7.0 * sc) * 0.5, 0.0)
        let lim: usize = len <= 256 ? (len as usize) : 256
        for k in 0..lim {
            let pos: u32 = off + (k as u32)
            if pos >= tCap {
                break
            }
            let byte: u8 = tBuf[pos as u64]
            if byte > ' ' && byte < 0x7F {
                let _ok: bool = dl.glyph(
                    Rect(x: baseX + (k as f32) * 6.0 * sc, y: baseY, width: 5.0 * sc, height: 7.0 * sc),
                    color: fg,
                    atlasX: ((byte as u32) & 15) * 8,
                    atlasY: ((byte as u32) >> 4) * 8,
                    sourceWidth: 5,
                    sourceHeight: 7
                )
            }
        }
    }

    /// Returns the active Retina display scale from `scene` header `hf[30]` (defaults to `2.0` if unset).
    private static fun sceneBackingScale(_ header: u64) -> f32
    spec { effects unsafe } {
        let hf: *f32 = header
        let raw: f32 = hf[30]
        raw > 0.0 ? PixelGrid.sanitizeScale(raw) : 2.0
    }

    /// Computes relative luminance `0..255` from packed `0xRRGGBBAA` (`true` when opaque light surface `luma >= 140`).
    pub static fun isLightBackground(_ rgba: u32) -> bool
    spec { effects no_alloc, no_recursion } {
        let a: u32 = rgba & 0xFF
        if a < 0x80 { return false }
        let r: u32 = (rgba >> 24) & 0xFF
        let g: u32 = (rgba >> 16) & 0xFF
        let b: u32 = (rgba >> 8) & 0xFF
        ((r *% 54 +% g *% 183 +% b *% 19) >> 8) >= 140
    }

    /// Returns a theme-aware translucent scrollbar pill color: dark pill on Light surfaces, light pill on Dark/glass surfaces.
    pub static fun scrollbarColorForBackground(_ bgRgba: u32) -> u32
    spec { effects no_alloc, no_recursion } {
        UISceneEngine.isLightBackground(bgRgba) ? 0x0000_0058 : 0xFFFF_FF58
    }

    private static fun paintGlassRimIfElevated(
        _ dl: DisplayList, rect: Rect, bg: u32, blur: f32, radius: f32, op: f32, scale: f32
    ) {
        if bg == 0 || radius <= 0.0 { return }
        let isTranslucent: bool = (bg & 0xFF) < 0xF0
        if blur <= 0.0 && !isTranslucent { return }
        let isLight: bool = UISceneEngine.isLightBackground(bg)
        let topRim: u32 = UISceneInput.modulateAlpha(isLight ? 0xFFFF_FFCC : 0xFFFF_FF38, opacity: op)
        let botRim: u32 = UISceneInput.modulateAlpha(isLight ? 0x0000_001C : 0xFFFF_FF0C, opacity: op)
        let _rim: bool = dl.glassRim(rect, topColor: topRim, bottomColor: botRim, radius: radius, backingScale: scale)
    }

    private static fun paintSurface(
        _ header: u64, _ i: u32, _ dl: DisplayList, rect: Rect, op: f32, cMode: u32, cExp: f32
    ) -> u32
    spec { effects unsafe } {
        let bScale: f32 = UISceneEngine.sceneBackingScale(header)
        let flags: u32 = UISceneStore.loadU32(header, i, UIColumn.flags)
        let radius: f32 = PixelGrid.clampCornerRadius(
            r: UISceneLayout.clampExtent(UISceneStore.loadF32(header, i, UIColumn.cornerRadius)),
            w: rect.width, h: rect.height
        )
        let bg: u32 = UISceneInput.modulateAlpha(UISceneStore.loadU32(header, i, UIColumn.backgroundColor), opacity: op)
        let blur: f32 = UISceneLayout.clampExtent(UISceneStore.loadF32(header, i, UIColumn.shadowBlur))
        var drawn: u32 = 0
        if blur > 0.0 && dl.shadow(
            Rect(x: rect.x, y: PixelGrid.snap(rect.y + 3.0, scale: bScale), width: rect.width, height: rect.height),
            color: UISceneInput.modulateAlpha(0x0000_0055, opacity: op), radius: radius, blur: blur
        ) {
            dl.setLastCornerCurve(mode: cMode, exponent: cExp)
        }
        if bg != 0 {
            let bot: u32 = UISceneInput.modulateAlpha(UISceneStore.loadU32(header, i, UIColumn.backgroundBottom), opacity: op)
            let ok: bool = (flags & 4) != 0
            ? dl.gradient(rect, top: bg, bottom: bot, radius: radius)
            : (radius > 0.0 ? dl.squircle(rect, color: bg, radius: radius) : dl.rect(rect, color: bg, radius: 0.0))
            if ok && radius > 0.0 {
                dl.setLastCornerCurve(mode: cMode, exponent: cExp)
            }
            drawn = 1
        }
        let bw: f32 = PixelGrid.snapBorderWidth(UISceneLayout.clampExtent(UISceneStore.loadF32(header, i, UIColumn.borderWidth)), scale: bScale)
        let bc: u32 = UISceneInput.modulateAlpha(UISceneStore.loadU32(header, i, UIColumn.borderColor), opacity: op)
        if bw > 0.0 && bc != 0 && dl.border(rect, color: bc, radius: radius, width: bw) {
            dl.setLastCornerCurve(mode: cMode, exponent: cExp)
        }
        UISceneEngine.paintGlassRimIfElevated(dl, rect: rect, bg: bg, blur: blur, radius: radius, op: op, scale: bScale)
        drawn
    }

    private static fun paintNode(_ header: u64, _ i: u32, _ dl: DisplayList, rect: Rect) -> u32
    spec { effects unsafe } {
        let op: f32 = UISceneStore.loadF32(header, i, UIColumn.opacity)
        if op <= 0.001 {
            return 0
        }
        if UISceneStore.loadU32(header, i, UIColumn.kind) == UINodeKind.gauge {
            let frac: f32 = UISceneStore.loadF32(header, i, UIColumn.spacing)
            let thick: f32 = UISceneStore.loadF32(header, i, UIColumn.borderWidth)
            let act: u32 = UISceneInput.modulateAlpha(
                UISceneStore.loadU32(header, i, UIColumn.foregroundColor), opacity: op
            )
            let trk: u32 = UISceneInput.modulateAlpha(
                UISceneStore.loadU32(header, i, UIColumn.backgroundColor), opacity: op
            )
            return dl.arc(rect, fraction: frac, thickness: thick, activeColor: act, trackColor: trk) ? 1 : 0
        }
        let flags: u32 = UISceneStore.loadU32(header, i, UIColumn.flags)
        let cMode: u32 = (flags & 256) != 0 ? 1 : ((flags & 512) != 0 ? 2 : 0)
        let cExp: f32 = UISceneStore.loadF32(header, i, UIColumn.cornerExponent)
        let drawn: u32 = UISceneEngine.paintSurface(header, i, dl, rect: rect, op: op, cMode: cMode, cExp: cExp)
        UISceneEngine.paintText(header, i, dl, rect: rect, opacity: op)
        drawn
    }

    private static fun isNodeVisible(fx: f32, fy: f32, fw: f32, fh: f32, cx0: f32, cy0: f32, cx1: f32, cy1: f32) -> bool {
        fw > 0.0 && fh > 0.0 && cx1 > cx0 && cy1 > cy0
            && fx + fw > cx0 && fx < cx1 && fy + fh > cy0 && fy < cy1
    }

    private static fun paintAutoScrollbar(_ header: u64, _ i: u32, _ dl: DisplayList, rect: Rect) -> u32
    spec { effects unsafe } {
        if !UISceneLayout.isAutoScroll(header, i) || rect.width < 12.0 || rect.height < 16.0 {
            return 0
        }
        let rawHid: u32 = UISceneStore.loadU32(header, i, UIColumn.hitID)
        let key: u32 = rawHid != 0 ? rawHid : (i +% 1)
        let st: ScrollSlotState = ScrollStateTable.read(header, key: key)
        if !st.isScrollable || st.measuredContentH <= 1.0 {
            return 0
        }
        let bScale: f32 = UISceneEngine.sceneBackingScale(header)
        let trackH: f32 = FloatMath.max(rect.height - 8.0, 12.0)
        let ratio: f32 = FloatMath.clamp(st.viewportH / st.measuredContentH, lower: 0.08, upper: 1.0)
        let thumbH: f32 = FloatMath.clamp(trackH * ratio, lower: 24.0, upper: trackH)
        let maxS: f32 = st.maxScroll
        let frac: f32 = maxS > 0.0 ? FloatMath.clamp(st.offset / maxS, lower: 0.0, upper: 1.0) : 0.0
        let thumbY: f32 = rect.y + 4.0 + (trackH - thumbH) * frac
        let thumbRect: Rect = PixelGrid.snapRectVal(Rect(x: rect.x + rect.width - 7.0, y: thumbY, width: 4.0, height: thumbH), scale: bScale)
        let nodeBg: u32 = UISceneStore.loadU32(header, i, UIColumn.backgroundColor)
        let refBg: u32 = (nodeBg & 0xFF) >= 0x80 ? nodeBg : UISceneStore.loadU32(header, 0, UIColumn.backgroundColor)
        let pillColor: u32 = UISceneEngine.scrollbarColorForBackground(refBg)
        dl.squircle(thumbRect, color: pillColor, radius: 2.0) ? 1 : 0
    }

    private static fun paintNodeClipped(_ header: u64, _ i: u32, _ dl: DisplayList) -> u32 spec { effects unsafe } {
        if UISceneLayout.isHidden(header, i) { return 0 }
        let cHi: *f32 = (header as *u64)[1]
        let fx: f32 = UISceneStore.loadF32(header, i, UIColumn.frameX)
        let fy: f32 = UISceneStore.loadF32(header, i, UIColumn.frameY)
        let fw: f32 = UISceneStore.loadF32(header, i, UIColumn.frameWidth)
        let fh: f32 = UISceneStore.loadF32(header, i, UIColumn.frameHeight)
        let cx0: f32 = UISceneStore.loadF32(header, i, UIColumn.clipX)
        let cy0: f32 = UISceneStore.loadF32(header, i, UIColumn.clipY)
        let cx1: f32 = cHi[(i as u64) * 2]
        let cy1: f32 = cHi[(i as u64) * 2 + 1]
        if !UISceneEngine.isNodeVisible(fx: fx, fy: fy, fw: fw, fh: fh, cx0: cx0, cy0: cy0, cx1: cx1, cy1: cy1) { return 0 }
        let bScale: f32 = UISceneEngine.sceneBackingScale(header)
        let snapped: Rect = PixelGrid.snapRectVal(Rect(x: fx, y: fy, width: fw, height: fh), scale: bScale)
        dl.pushClip(Rect(x: cx0, y: cy0, width: cx1 - cx0, height: cy1 - cy0))
        let n: u32 = UISceneEngine.paintNode(header, i, dl, rect: snapped)
        dl.popClip()
        n
    }

    /// Emits the entire laid-out `UIScene` into `displayList` with exact scissor & AABB viewport culling (`O(N)`).
    pub static fun paint(_ scene: UIScene, _ dl: DisplayList, size: Size) -> u32 {
        let header: u64 = unsafe { scene.headerAddress() }
        let count = scene.nodeCount() as usize
        let rw: f32 = UISceneLayout.clampExtent(size.width)
        let rh: f32 = UISceneLayout.clampExtent(size.height)
        dl.reset(width: rw, height: rh)
        if header == 0 || count == 0 {
            return 0
        }
        var drawn: u32 = 0
        for idx in 0..count {
            drawn +%= unsafe { UISceneEngine.paintNodeClipped(header, idx as u32, dl) }
        }
        for idx in 0..count {
            let i = idx as u32
            if !unsafe { UISceneLayout.isHidden(header, i) } && unsafe { UISceneLayout.isAutoScroll(header, i) } {
                let fx: f32 = unsafe { UISceneStore.loadF32(header, i, UIColumn.frameX) }
                let fy: f32 = unsafe { UISceneStore.loadF32(header, i, UIColumn.frameY) }
                let fw: f32 = unsafe { UISceneStore.loadF32(header, i, UIColumn.frameWidth) }
                let fh: f32 = unsafe { UISceneStore.loadF32(header, i, UIColumn.frameHeight) }
                dl.pushClip(Rect(x: fx, y: fy, width: fw, height: fh))
                drawn +%= unsafe { UISceneEngine.paintAutoScrollbar(header, i, dl, rect: Rect(x: fx, y: fy, width: fw, height: fh)) }
                dl.popClip()
            }
        }
        drawn
    }

    /// Paints `scene` into `dl` and returns a structured `PaintStats` telemetry snapshot.
    pub static fun paintWithStats(_ scene: UIScene, _ dl: DisplayList, size: Size) -> PaintStats {
        let drawn: u32 = UISceneEngine.paint(scene, dl, size: size)
        PaintStats(nodeCount: scene.nodeCount(), drawnSurfaces: drawn, commandCount: dl.count)
    }
}

suite "UISceneEngine Layout, Clip-Aware HitTest & DisplayList Painting" {
    test "lays out interactive card + label, hit-tests inside/outside bounds, and paints DisplayList" {
        let scene = UIScene(capacity: 16, textCapacity: 128)
        let h: u64 = unsafe { scene.headerAddress() }
        require(h != 0)
        let root: u32 = unsafe { UISceneStore.pushNode(h, kind: UINodeKind.vStack) }
        let btn: u32 = unsafe { UISceneStore.pushNode(h, kind: UINodeKind.text) }
        unsafe {
            UISceneStore.storeU32(h, root, UIColumn.firstChild, btn)
            UISceneStore.storeU32(h, root, UIColumn.lastChild, btn)
            UISceneStore.storeU32(h, btn, UIColumn.parent, root)
            UISceneStore.storeF32(h, btn, UIColumn.fixedWidth, 120.0)
            UISceneStore.storeF32(h, btn, UIColumn.fixedHeight, 40.0)
            UISceneStore.storeU32(h, btn, UIColumn.hitID, 77)
            UISceneStore.storeU32(h, btn, UIColumn.backgroundColor, 0x3366_CCFF)
            UISceneStore.storeU32(h, btn, UIColumn.foregroundColor, 0xFFFF_FFFF)
            UISceneStore.storeText(h, btn, "Run")
        }
        let sz = Size(width: 240.0, height: 120.0)
        let laid: u32 = UISceneEngine.layout(scene, size: sz)
        expect(laid >= 2)
        expect(UISceneEngine.hitTest(scene, x: 20.0, y: 20.0) == 77)
        expect(UISceneEngine.hitTest(scene, x: 230.0, y: 110.0) == 0)

        let dl = DisplayList(capacity: 64)
        let drawn: u32 = UISceneEngine.paint(scene, dl, size: sz)
        expect(drawn >= 1 && dl.count >= 2)
    }
}
