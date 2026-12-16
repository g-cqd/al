/// Clip-aware Z-order hit-testing and DisplayList painting for `al.std.ui.arena`'s `UIScene`.
///
/// Features CoreGraphics / Zed GPUI 4-bin horizontal subpixel glyph quantization for body sizes
/// (`<= 36px`), hierarchical `.opacity()` alpha modulation, and scroll-container hit-testing.
mod al.std.ui.paint

use al.std.ui.arena
use al.std.ui.engine
use al.std.ui.float_math
use al.std.ui.font_raster
use al.std.ui.geometry
use al.std.ui.interaction
use al.std.ui.render
use al.std.ui.text_layout

/// Clip-aware Z-order hit-tester and `DisplayList` emitter for `UIScene`.
pub struct UISceneEngine {
    /// Runs bounded iterative layout on `scene` inside `size` (`O(N)`).
    pub fun layout(_ scene: UIScene, size: Size) -> u32 {
        UISceneLayout.layout(scene, size: size)
    }

    private fun hitTestNode(_ header: u64, _ idx: u32, x: f32, y: f32, scrollOnly: bool) -> u32
    spec { effects unsafe } {
        let hid: u32 = UISceneStore.loadU32(header, idx, UIColumn.hitID())
        if hid == 0 || (UISceneStore.loadU32(header, idx, UIColumn.flags()) & 18) != 0 { return 0 }
        let isScroll: bool = UISceneStore.loadU32(header, idx, UIColumn.kind()) == UINodeKind.scrollView()
        if scrollOnly != isScroll { return 0 }
        let cHi: u64 = UnsafeRawBuffer.load<u64>(header, at: 1)
        let cx0: f32 = UISceneStore.loadF32(header, idx, UIColumn.clipX())
        let cy0: f32 = UISceneStore.loadF32(header, idx, UIColumn.clipY())
        let cx1: f32 = UnsafeRawBuffer.load<f32>(cHi, at: (idx as u64) * 2)
        let cy1: f32 = UnsafeRawBuffer.load<f32>(cHi, at: (idx as u64) * 2 + 1)
        if x < cx0 || x >= cx1 || y < cy0 || y >= cy1 { return 0 }
        let rect: Rect = Rect(
            x: UISceneStore.loadF32(header, idx, UIColumn.frameX()),
            y: UISceneStore.loadF32(header, idx, UIColumn.frameY()),
            width: UISceneStore.loadF32(header, idx, UIColumn.frameWidth()),
            height: UISceneStore.loadF32(header, idx, UIColumn.frameHeight())
        )
        rect.contains(x: x, y: y) ? hid : 0
    }

    /// Clip-aware Z-order hit-test: returns the topmost enabled interactive `hitID` at `(x, y)` (or `0`).
    pub fun hitTest(_ scene: UIScene, x: f32, y: f32) -> u32 {
        let header: u64 = scene.headerAddress()
        let count: usize = scene.nodeCount() as usize
        if header == 0 || count == 0 || !FloatMath.isFinite(x) || !FloatMath.isFinite(y) { return 0 }
        for rev in 0..count {
            let hid: u32 = UISceneEngine.hitTestNode(header, (count - 1 - rev) as u32, x: x, y: y, scrollOnly: false)
            if hid != 0 { return hid }
        }
        0
    }

    /// Clip-aware Z-order scroll hit-test: returns the topmost `ScrollView` `hitID` at `(x, y)` (or `0`).
    pub fun hitTestScroll(_ scene: UIScene, x: f32, y: f32) -> u32 {
        let header: u64 = scene.headerAddress()
        let count: usize = scene.nodeCount() as usize
        if header == 0 || count == 0 || !FloatMath.isFinite(x) || !FloatMath.isFinite(y) { return 0 }
        for rev in 0..count {
            let hid: u32 = UISceneEngine.hitTestNode(header, (count - 1 - rev) as u32, x: x, y: y, scrollOnly: true)
            if hid != 0 { return hid }
        }
        0
    }

    private fun snapPixel(_ value: f32, scale: f32) -> f32 {
        FloatMath.floor(value * scale + 0.5) / scale
    }

    private fun measureRawRun(
        atlasHdr: u64,
        tBuf: u64,
        off: u32,
        endLim: u32,
        pt: f32,
        pxSize: u32,
        invScale: f32,
        track: f32
    ) -> f32
    spec { effects unsafe } {
        var cur: u32 = off
        var prevCP: u32 = 0
        var textW: f32 = 0.0
        for cur < endLim limit 256 {
            let dec: UTF8Scalar = UTF8Decoder.nextRaw(tBuf, cur, endLim)
            if dec.byteLength == 0 { break }
            if prevCP != 0 {
                let k: f32 = FontAtlasStore.kerningPoints(
                    atlasHdr, leftCP: prevCP, rightCP: dec.codePoint, fontSize: pt
                )
                textW = textW + k + track
            }
            textW = textW + FontAtlasStore.ensure(atlasHdr, dec.codePoint, pixelSize: pxSize).advance * invScale
            prevCP = dec.codePoint
            cur += dec.byteLength
        }
        textW
    }

    private fun paintTrueTypeText(
        _ header: u64,
        _ idx: u32,
        _ dl: DisplayList,
        rect: Rect,
        atlasHdr: u64,
        len: u32,
        opacity: f32
    )
    spec { effects unsafe } {
        let off: u32 = UISceneStore.loadU32(header, idx, UIColumn.textOffset())
        let tCap: u32 = UnsafeRawBuffer.load<u64>(header, at: 5) as u32
        let tBuf: u64 = UnsafeRawBuffer.load<u64>(header, at: 2)
        let endLim: u32 = off + len <= tCap ? (off + len) : tCap
        let sc: f32 = FloatMath.max(UISceneStore.loadF32(header, idx, UIColumn.fontScale()), 0.5)
        let pt: f32 = (UISceneStore.loadU32(header, idx, UIColumn.flags()) & 8) != 0 ? sc : (sc * 9.0)
        let bScale: f32 = FloatMath.max(UnsafeRawBuffer.load<f32>(header, at: 30), 1.0)
        let invScale: f32 = 1.0 / bScale
        let pxSize: u32 = FloatMath.clamp(FloatMath.floor(pt * bScale + 0.5), lower: 8.0, upper: 256.0) as u32
        let track: f32 = UISceneStore.loadF32(header, idx, UIColumn.tracking())
        let asc: f32 = UnsafeRawBuffer.load<f32>(header, at: 31) * pt
        let capH: f32 = UnsafeRawBuffer.load<f32>(header, at: 34) * pt
        let extraLS: f32 = UISceneStore.loadF32(header, idx, UIColumn.lineSpacing())
        let lh: f32 = UnsafeRawBuffer.load<f32>(header, at: 33) * pt + extraLS
        let fg: u32 = UISceneInput.modulateAlpha(UISceneStore.loadU32(header, idx, UIColumn.foregroundColor()), opacity: opacity)
        let align: u32 = UISceneStore.loadU32(header, idx, UIColumn.alignment())
        let padH: f32 = UISceneLayout.clampExtent(UISceneStore.loadF32(header, idx, UIColumn.padH()))
        let padV: f32 = UISceneLayout.clampExtent(UISceneStore.loadF32(header, idx, UIColumn.padV()))
        let textW: f32 = UISceneEngine.measureRawRun(
            atlasHdr: atlasHdr, tBuf: tBuf, off: off, endLim: endLim, pt: pt, pxSize: pxSize, invScale: invScale,
            track: track
        )
        let innerW: f32 = FloatMath.max(rect.width - 2.0 * padH, 0.0)
        let innerH: f32 = FloatMath.max(rect.height - 2.0 * padV, 0.0)
        var penX: f32 = rect.x + padH + UISceneLayout.alignOffset(innerW, textW, align: align == 3 ? 1 : align)
        let isBtn: bool = UISceneStore.loadU32(header, idx, UIColumn.kind()) == UINodeKind.button()
        let rawY: f32 = isBtn
        ? (rect.y + padV + (innerH + capH) * 0.5)
        : (rect.y + padV + FloatMath.max((innerH - lh) * 0.5, 0.0) + asc)
        let baselineY: f32 = UISceneEngine.snapPixel(rawY, scale: bScale)
        var cur: u32 = off
        var prevCP: u32 = 0
        for cur < endLim limit 256 {
            let dec: UTF8Scalar = UTF8Decoder.nextRaw(tBuf, cur, endLim)
            if dec.byteLength == 0 { break }
            if prevCP != 0 {
                let k: f32 = FontAtlasStore.kerningPoints(
                    atlasHdr, leftCP: prevCP, rightCP: dec.codePoint, fontSize: pt
                )
                penX = penX + k + track
            }
            let physX: f32 = penX * bScale
            let floorX: f32 = FloatMath.floor(physX)
            let bin: u32 = pxSize <= 36 ? ((FloatMath.floor((physX - floorX) * 4.0) as u32) & 3) : 0
            let g: BakedGlyph = FontAtlasStore.ensureSubpixel(atlasHdr, dec.codePoint, pixelSize: pxSize, subpixelBin: bin)
            if g.pixelWidth > 0 && g.pixelHeight > 0 {
                let gx: f32 = (floorX + g.bearingX) * invScale
                let gy: f32 = UISceneEngine.snapPixel(baselineY - g.bearingY * invScale, scale: bScale)
                let q: Rect = Rect(
                    x: gx, y: gy, width: (g.pixelWidth as f32) * invScale, height: (g.pixelHeight as f32) * invScale
                )
                let _ok: bool = dl.glyph(
                    q, color: fg, atlasX: g.atlasX, atlasY: g.atlasY,
                    sourceWidth: g.pixelWidth, sourceHeight: g.pixelHeight
                )
            }
            penX = penX + g.advance * invScale
            prevCP = dec.codePoint
            cur += dec.byteLength
        }
    }

    private fun paintText(_ header: u64, _ idx: u32, _ dl: DisplayList, rect: Rect, opacity: f32)
    spec { effects unsafe } {
        let len: u32 = UISceneStore.loadU32(header, idx, UIColumn.textLength())
        if len == 0 { return }
        let atlasHdr: u64 = UnsafeRawBuffer.load<u64>(header, at: 14)
        if atlasHdr != 0 {
            UISceneEngine.paintTrueTypeText(header, idx, dl, rect: rect, atlasHdr: atlasHdr, len: len, opacity: opacity)
            return
        }
        let off: u32 = UISceneStore.loadU32(header, idx, UIColumn.textOffset())
        let tCap: u32 = UnsafeRawBuffer.load<u64>(header, at: 5) as u32
        let tBuf: u64 = UnsafeRawBuffer.load<u64>(header, at: 2)
        let rawSc: f32 = FloatMath.max(UISceneStore.loadF32(header, idx, UIColumn.fontScale()), 0.5)
        let hasPt: bool = (UISceneStore.loadU32(header, idx, UIColumn.flags()) & 8) != 0
        let sc: f32 = hasPt ? FloatMath.max(rawSc / 9.0, 0.5) : rawSc
        let fg: u32 = UISceneInput.modulateAlpha(UISceneStore.loadU32(header, idx, UIColumn.foregroundColor()), opacity: opacity)
        let align: u32 = UISceneStore.loadU32(header, idx, UIColumn.alignment())
        let padH: f32 = UISceneLayout.clampExtent(UISceneStore.loadF32(header, idx, UIColumn.padH()))
        let padV: f32 = UISceneLayout.clampExtent(UISceneStore.loadF32(header, idx, UIColumn.padV()))
        let textW: f32 = ((len as f32) * 6.0 - 1.0) * sc
        let innerW: f32 = FloatMath.max(rect.width - 2.0 * padH, 0.0)
        let innerH: f32 = FloatMath.max(rect.height - 2.0 * padV, 0.0)
        let baseX: f32 = rect.x + padH + UISceneLayout.alignOffset(innerW, textW, align: align == 3 ? 1 : align)
        let baseY: f32 = rect.y + padV + FloatMath.max((innerH - 7.0 * sc) * 0.5, 0.0)
        let lim: usize = len <= 256 ? (len as usize) : 256
        for k in 0..lim {
            let pos: u32 = off + (k as u32)
            if pos >= tCap { break }
            let byte: u8 = UnsafeRawBuffer.load<u8>(tBuf, at: pos as u64)
            if byte > 32 && byte < 127 {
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

    private fun paintNode(_ header: u64, _ i: u32, _ dl: DisplayList, rect: Rect) -> u32
    spec { effects unsafe } {
        let op: f32 = UISceneStore.loadF32(header, i, UIColumn.opacity())
        if op <= 0.001 { return 0 }
        let flags: u32 = UISceneStore.loadU32(header, i, UIColumn.flags())
        let radius: f32 = UISceneLayout.clampExtent(UISceneStore.loadF32(header, i, UIColumn.cornerRadius()))
        let bg: u32 = UISceneInput.modulateAlpha(UISceneStore.loadU32(header, i, UIColumn.backgroundColor()), opacity: op)
        let blur: f32 = UISceneLayout.clampExtent(UISceneStore.loadF32(header, i, UIColumn.shadowBlur()))
        var drawn: u32 = 0
        if blur > 0.0 {
            let _s: bool = dl.shadow(
                Rect(x: rect.x, y: rect.y + 3.0, width: rect.width, height: rect.height),
                color: UISceneInput.modulateAlpha(0x0000_0055, opacity: op), radius: radius, blur: blur
            )
        }
        if bg != 0 {
            if (flags & 4) != 0 {
                let rawBot: u32 = UISceneStore.loadU32(header, i, UIColumn.backgroundBottom())
                let bot: u32 = UISceneInput.modulateAlpha(rawBot, opacity: op)
                let _g: bool = dl.gradient(rect, top: bg, bottom: bot, radius: radius)
            } else {
                let _r: bool = radius > 0.0
                ? dl.squircle(rect, color: bg, radius: radius)
                : dl.rect(rect, color: bg, radius: 0.0)
            }
            drawn = 1
        }
        let bw: f32 = UISceneLayout.clampExtent(UISceneStore.loadF32(header, i, UIColumn.borderWidth()))
        let bc: u32 = UISceneInput.modulateAlpha(UISceneStore.loadU32(header, i, UIColumn.borderColor()), opacity: op)
        if bw > 0.0 && bc != 0 { let _bd: bool = dl.border(rect, color: bc, radius: radius, width: bw) }
        UISceneEngine.paintText(header, i, dl, rect: rect, opacity: op)
        drawn
    }

    /// Emits the entire laid-out `UIScene` into `displayList` with exact scissor clipping (`O(N)`).
    pub fun paint(_ scene: UIScene, _ dl: DisplayList, size: Size) -> u32 {
        let header: u64 = scene.headerAddress()
        let count: usize = scene.nodeCount() as usize
        let rw: f32 = UISceneLayout.clampExtent(size.width)
        let rh: f32 = UISceneLayout.clampExtent(size.height)
        dl.reset(width: rw, height: rh)
        if header == 0 || count == 0 { return 0 }
        let cHi: u64 = UnsafeRawBuffer.load<u64>(header, at: 1)
        var drawn: u32 = 0
        for idx in 0..count {
            let i: u32 = idx as u32
            if UISceneLayout.isHidden(header, i) { continue }
            let fx: f32 = UISceneStore.loadF32(header, i, UIColumn.frameX())
            let fy: f32 = UISceneStore.loadF32(header, i, UIColumn.frameY())
            let fw: f32 = UISceneStore.loadF32(header, i, UIColumn.frameWidth())
            let fh: f32 = UISceneStore.loadF32(header, i, UIColumn.frameHeight())
            let cx0: f32 = UISceneStore.loadF32(header, i, UIColumn.clipX())
            let cy0: f32 = UISceneStore.loadF32(header, i, UIColumn.clipY())
            let cx1: f32 = UnsafeRawBuffer.load<f32>(cHi, at: (i as u64) * 2)
            let cy1: f32 = UnsafeRawBuffer.load<f32>(cHi, at: (i as u64) * 2 + 1)
            if fw <= 0.0 || fh <= 0.0 || cx1 <= cx0 || cy1 <= cy0 { continue }
            dl.pushClip(Rect(x: cx0, y: cy0, width: cx1 - cx0, height: cy1 - cy0))
            drawn = drawn +% UISceneEngine.paintNode(header, i, dl, rect: Rect(x: fx, y: fy, width: fw, height: fh))
            dl.popClip()
        }
        drawn
    }
}
