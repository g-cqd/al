// style:disable:file lint file_length -- multiline formatted UI materials studio demo
/// 100% Pure-CPU macOS Materials & Hardware WindowServer Blur Studio (`examples/ui_materials_studio.al`) —
/// ZERO Metal / ZERO GPU! Demonstrates `CPUWindow` + fast 3-zone `CPUMaterialRenderer` (37x faster),
/// retained stage caching (instant <2ms header/hover/material-preset switching), fast 1x live-resize
/// with crisp 2x Retina settle, and Sunset-style hardware WindowServer blur (`CGSSetWindowBackgroundBlurRadius`).
mod examples.ui_materials_studio

use al.std.graphics.font.font
use al.std.graphics.font.font_io
use al.std.graphics.font.font_raster
use al.std.graphics.render.cpu_backdrop
use al.std.graphics.render.material
use al.std.graphics.render.raster
use al.std.graphics.render.render
use al.std.graphics.render.window_style
use al.std.math.float_math
use al.std.math.geometry
use al.std.ui.core.concentric
use al.std.ui.core.input
use al.std.ui.window.cpu_window

private linear struct StageCache {
    let meta: u64

    static fun create() -> StageCache {
        unsafe { StageCache(meta: allocateZeroed(6, stride: 8)) }
    }

    consuming fun release() {
        unsafe {
            if self.meta != 0 {
                let buf: u64 = UnsafeRawBuffer.load<u64>(self.meta, at: 0)
                if buf != 0 {
                    UnsafeRawBuffer.free(buf)
                }
                UnsafeRawBuffer.free(self.meta)
            }
        }
    }

    fun isValidFor(w: u32, h: u32, opaque: bool, scale: f32) -> bool {
        unsafe {
            self.meta != 0
                && UnsafeRawBuffer.load<u64>(self.meta, at: 0) != 0
                && UnsafeRawBuffer.load<u64>(self.meta, at: 2) == (w as u64)
                && UnsafeRawBuffer.load<u64>(self.meta, at: 3) == (h as u64)
                && UnsafeRawBuffer.load<u64>(self.meta, at: 4) == (opaque ? 1 : 0)
                && UnsafeRawBuffer.load<u64>(self.meta, at: 5) == ((scale * 100.0) as u64)
        }
    }

    fun save(_ fb: Framebuffer, opaque: bool, scale: f32) {
        unsafe {
            if self.meta == 0 {
                return
            }
            let count: u64 = (fb.width as u64) *% (fb.height as u64)
            var buf: u64 = UnsafeRawBuffer.load<u64>(self.meta, at: 0)
            let cap: u64 = UnsafeRawBuffer.load<u64>(self.meta, at: 1)
            if buf == 0 || cap < count {
                if buf != 0 {
                    UnsafeRawBuffer.free(buf)
                }
                buf = allocateZeroed(count, stride: 4)
                UnsafeRawBuffer.store<u64>(self.meta, at: 0, buf)
                UnsafeRawBuffer.store<u64>(self.meta, at: 1, count)
            }
            let src: u64 = fb.rawPixels()
            let words: usize = (count / 2) as usize
            for i in 0..words {
                UnsafeRawBuffer.store<u64>(buf, at: i as u64, UnsafeRawBuffer.load<u64>(src, at: i as u64))
            }
            UnsafeRawBuffer.store<u64>(self.meta, at: 2, fb.width as u64)
            UnsafeRawBuffer.store<u64>(self.meta, at: 3, fb.height as u64)
            UnsafeRawBuffer.store<u64>(self.meta, at: 4, opaque ? 1 : 0)
            UnsafeRawBuffer.store<u64>(self.meta, at: 5, (scale * 100.0) as u64)
        }
    }

    fun restore(_ fb: Framebuffer) {
        unsafe {
            if self.meta == 0 {
                return
            }
            let buf: u64 = UnsafeRawBuffer.load<u64>(self.meta, at: 0)
            if buf == 0 {
                return
            }
            let dst: u64 = fb.rawPixels()
            let words: usize = (((fb.width as u64) *% (fb.height as u64)) / 2) as usize
            for i in 0..words {
                UnsafeRawBuffer.store<u64>(dst, at: i as u64, UnsafeRawBuffer.load<u64>(buf, at: i as u64))
            }
        }
    }
}

private struct StudioState {
    var winPreset: u32
    var blurPreset: u32
    var lastHoveredPill: i32
    var needsRetinaSettle: bool
}

private fun blurValue(_ idx: u32) -> f32 {
    if idx == 1 {
        return 12.0
    }
    if idx == 2 {
        return 28.0
    }
    if idx == 3 {
        return 48.0
    }
    idx == 4 ? 72.0 : 0.0
}

private fun makeWindowStyle(_ preset: u32, blurIdx: u32) -> WindowStyle {
    let b: f32 = blurValue(blurIdx)
    if preset == 0 {
        return WindowStyle.liquidGlass(clear: false, tintRGBA: 0x1216_2238, blurRadius: b)
    }
    if preset == 1 {
        return WindowStyle.liquidGlass(clear: true, tintRGBA: 0x1014_2022, blurRadius: b)
    }
    if preset == 2 {
        return WindowStyle.material(MaterialThickness.ultraThin, tintRGBA: 0x1013_1C24, blurRadius: b)
    }
    if preset == 3 {
        return WindowStyle.material(MaterialThickness.thin, tintRGBA: 0x1013_1C28, blurRadius: b)
    }
    if preset == 4 {
        return WindowStyle.material(MaterialThickness.regular, tintRGBA: 0x1013_1C28, blurRadius: b)
    }
    if preset == 5 {
        return WindowStyle.material(MaterialThickness.thick, tintRGBA: 0x1013_1C28, blurRadius: b)
    }
    if preset == 6 {
        return WindowStyle.material(MaterialThickness.ultraThick, tintRGBA: 0x1013_1C28, blurRadius: b)
    }
    if preset == 7 {
        return WindowStyle.translucentColor(tintRGBA: 0x1012_1C58, blurRadius: b > 0.5 ? b : 32.0, saturation: 1.35)
    }
    WindowStyle.opaque(rgba: 0x1112_18FF)
}

private fun presetLabel(_ i: u32) -> Str {
    if i == 0 {
        return "Liquid Glass"
    }
    if i == 1 {
        return "Clear Glass"
    }
    if i == 2 {
        return "UltraThin"
    }
    if i == 3 {
        return "Thin"
    }
    if i == 4 {
        return "Regular"
    }
    if i == 5 {
        return "Thick"
    }
    if i == 6 {
        return "UltraThick"
    }
    i == 7 ? "Custom Blur" : "Opaque"
}

private fun blurLabel(_ i: u32) -> Str {
    if i == 0 {
        return "0 pt"
    }
    if i == 1 {
        return "12 pt"
    }
    if i == 2 {
        return "28 pt"
    }
    i == 3 ? "48 pt" : "72 pt"
}

private fun pillRect(_ i: u32) -> Rect {
    Rect(x: 22.0 + (i as f32) * 102.0, y: 54.0, width: 94.0, height: 28.0)
}
private fun blurPillRect(_ i: u32) -> Rect {
    Rect(x: 136.0 + (i as f32) * 68.0, y: 94.0, width: 60.0, height: 24.0)
}

private fun hoveredPillId(x: f32, y: f32) -> i32 {
    for i in 0..9 {
        if pillRect(i as u32).contains(x: x, y: y) {
            return i as i32
        }
    }
    for i in 0..5 {
        if blurPillRect(i as u32).contains(x: x, y: y) {
            return (100 + i) as i32
        }
    }
    -1
}

private fun paintVibrantBackdrop(_ dl: DisplayList, stage: Rect) {
    let _base: bool = dl.gradient(stage, topColor: 0x1A10_38FF, bottomColor: 0x0B1F_3AFF, radius: 18.0)
    let _o1: bool = dl.squircle(Rect(x: stage.x + 48.0, y: stage.y + 30.0, width: 240.0, height: 240.0), color: 0xFF5E_3AFF, radius: 120.0)
    let _o2: bool = dl.squircle(Rect(x: stage.x + 260.0, y: stage.y + 110.0, width: 290.0, height: 290.0), color: 0xFF2D_7AFF, radius: 145.0)
    let _o3: bool = dl.squircle(Rect(x: stage.x + 560.0, y: stage.y + 24.0, width: 260.0, height: 260.0), color: 0x22C5_F8FF, radius: 130.0)
    let _o4: bool = dl.squircle(Rect(x: stage.x + 620.0, y: stage.y + 210.0, width: 250.0, height: 250.0), color: 0x7C3A_EDFF, radius: 125.0)
    let _o5: bool = dl.squircle(Rect(x: stage.x + 140.0, y: stage.y + 260.0, width: 240.0, height: 210.0), color: 0xFACC_15FF, radius: 105.0)
    for g in 0..14 {
        let gx: f32 = stage.x + 36.0 + (g as f32) * 64.0
        if gx < stage.maxX() - 12.0 {
            let _v: bool = dl.rect(Rect(x: gx, y: stage.y + 12.0, width: 2.0, height: stage.height - 24.0), color: 0xFFFF_FF32)
        }
    }
    for r in 0..8 {
        let gy: f32 = stage.y + 32.0 + (r as f32) * 60.0
        if gy < stage.maxY() - 12.0 {
            let _h: bool = dl.rect(Rect(x: stage.x + 12.0, y: gy, width: stage.width - 24.0, height: 2.0), color: 0xFFFF_FF32)
        }
    }
    let _br: bool = dl.border(stage, color: 0xFFFF_FF30, radius: 18.0, width: 1.0)
}

private fun paintMaterialCard(
    _ fb: Framebuffer, _ atlas: FontAtlas, _ cf: ConcentricField,
    card: Rect, title: Str, subtitle: Str, mat: SurfaceMaterial, scale: f32
) {
    let cr: f32 = cf.resolveUniform(inner: card, layer: 2, minRadius: 12.0, fallback: 16.0, propagate: false)
    CPUMaterialRenderer.paintMaterialSurface(fb, rect: card, cornerRadius: cr, material: mat, scale: scale, cornerCurve: 0)
    let _t: f32 = CPUMaterialRenderer.drawText(fb, atlas, title, x: card.x + 18.0, baselineY: card.y + 34.0, fontSize: 16.0, rgba: 0xFFFF_FFFF, scale: scale)
    let _s: f32 = CPUMaterialRenderer.drawText(fb, atlas, subtitle, x: card.x + 18.0, baselineY: card.y + 58.0, fontSize: 11.5, rgba: 0xE6EC_F8DD, scale: scale)
}

private fun paintStageIntoCache(_ fb: Framebuffer, _ dl: DisplayList, _ atlas: FontAtlas, _ cf: ConcentricField, sz: Size, scale: f32, opaque: bool) {
    fb.clear(opaque ? 0x1112_18FF : 0x0000_0000)
    cf.reset()
    let _wSlot: u32 = cf.publishUniform(frame: Rect(x: 0.0, y: 0.0, width: sz.width, height: sz.height), radius: 14.0, layer: 0)
    let stage: Rect = Rect(x: 22.0, y: 136.0, width: FloatMath.max(sz.width - 44.0, 200.0), height: FloatMath.max(sz.height - 160.0, 200.0))
    let _stSlot: u32 = cf.publishUniform(frame: stage, radius: 18.0, layer: 1)
    dl.reset(width: sz.width, height: sz.height)
    paintVibrantBackdrop(dl, stage: stage)
    let _shaded: u64 = fb.draw(dl, damage: IntegerRect(x: 0, y: 0, width: fb.width as i32, height: fb.height as i32), scale: scale)
    let colW: f32 = (stage.width - 64.0) / 3.0
    let rowH: f32 = (stage.height - 54.0) * 0.5
    let x0: f32 = stage.x + 16.0
    let y0: f32 = stage.y + 18.0
    paintMaterialCard(fb, atlas, cf, card: Rect(x: x0, y: y0, width: colW, height: rowH), title: "ClearGlass", subtitle: "Arc refraction + directional rim", mat: SurfaceMaterial.clearGlass(), scale: scale)
    paintMaterialCard(fb, atlas, cf, card: Rect(x: x0 + colW + 16.0, y: y0, width: colW, height: rowH), title: "LiquidGlass", subtitle: "Refraction + diffused halo", mat: SurfaceMaterial.liquidGlass(), scale: scale)
    paintMaterialCard(fb, atlas, cf, card: Rect(x: x0 + (colW + 16.0) * 2.0, y: y0, width: colW, height: rowH), title: "UltraThin", subtitle: "Light frosted translucency", mat: SurfaceMaterial.ultraThin(), scale: scale)
    paintMaterialCard(fb, atlas, cf, card: Rect(x: x0, y: y0 + rowH + 18.0, width: colW, height: rowH), title: "Regular", subtitle: "Balanced Sunset chrome", mat: SurfaceMaterial.regular(), scale: scale)
    paintMaterialCard(fb, atlas, cf, card: Rect(x: x0 + colW + 16.0, y: y0 + rowH + 18.0, width: colW, height: rowH), title: "Frosted Glass", subtitle: "Wide Gaussian milk veil", mat: SurfaceMaterial.frosted(blurRadius: 22.0), scale: scale)
    paintMaterialCard(fb, atlas, cf, card: Rect(x: x0 + (colW + 16.0) * 2.0, y: y0 + rowH + 18.0, width: colW, height: rowH), title: "Acrylic", subtitle: "1.65x chroma saturation boost", mat: SurfaceMaterial.acrylic(), scale: scale)
}

private fun paintHeaderPills(_ dl: DisplayList, st: StudioState) {
    for i in 0..9 {
        let pr: Rect = pillRect(i as u32)
        let sel: bool = (i as u32) == st.winPreset
        let bg: u32 = sel ? 0x0A84_FFFF : ((i as i32) == st.lastHoveredPill ? 0x2B30_40CC : 0x181B_24AA)
        let _p: bool = dl.squircle(pr, color: bg, radius: 8.0)
        let _b: bool = dl.border(pr, color: sel ? 0x60A5_FAFF : 0xFFFF_FF2E, radius: 8.0, width: 1.0)
    }
    for i in 0..5 {
        let br: Rect = blurPillRect(i as u32)
        let sel: bool = (i as u32) == st.blurPreset
        let bg: u32 = sel ? 0x38BD_F8EE : (((100 + i) as i32) == st.lastHoveredPill ? 0x2B30_40CC : 0x181B_24AA)
        let _p: bool = dl.squircle(br, color: bg, radius: 7.0)
        let _b: bool = dl.border(br, color: 0xFFFF_FF2A, radius: 7.0, width: 1.0)
    }
}

private fun paintHeaderFast(_ fb: Framebuffer, _ dl: DisplayList, _ atlas: FontAtlas, st: StudioState, sz: Size, scale: f32, opaque: bool) {
    let hdrPxH: u32 = FloatMath.clamp(132.0 * scale + 0.5, lower: 1.0, upper: fb.height as f32) as u32
    let bgCol: u32 = opaque ? 0x1112_18FF : 0x0000_0000
    let pix: u64 = fb.rawPixels()
    let totalHdrPx: usize = ((hdrPxH as u64) *% (fb.width as u64)) as usize
    unsafe { for i in 0..totalHdrPx { UnsafeRawBuffer.store<u32>(pix, at: i as u64, bgCol) } }
    dl.reset(width: sz.width, height: sz.height)
    paintHeaderPills(dl, st: st)
    let _n: u64 = fb.draw(dl, damage: IntegerRect(x: 0, y: 0, width: fb.width as i32, height: hdrPxH as i32), scale: scale)
    let _h1: f32 = CPUMaterialRenderer.drawText(fb, atlas, "al Materials Studio — 100% Pure-CPU (Fast 3-Zone + Hardware WindowServer Blur)", x: 22.0, baselineY: 34.0, fontSize: 16.0, rgba: 0xFFFF_FFFF, scale: scale)
    let _bl: f32 = CPUMaterialRenderer.drawText(fb, atlas, "Window Blur:", x: 22.0, baselineY: 110.0, fontSize: 12.5, rgba: 0xDCE4_F5EE, scale: scale)
    for i in 0..9 {
        let pr: Rect = pillRect(i as u32)
        let _pt: f32 = CPUMaterialRenderer.drawText(fb, atlas, presetLabel(i as u32), x: pr.x + 10.0, baselineY: pr.y + 18.5, fontSize: 11.5, rgba: 0xFFFF_FFFF, scale: scale)
    }
    for i in 0..5 {
        let br: Rect = blurPillRect(i as u32)
        let sel: bool = (i as u32) == st.blurPreset
        let _bt: f32 = CPUMaterialRenderer.drawText(fb, atlas, blurLabel(i as u32), x: br.x + 12.0, baselineY: br.y + 16.0, fontSize: 11.0, rgba: sel ? 0x0B12_20FF : 0xE6EC_F8EE, scale: scale)
    }
}

private fun handleClick(st: inout StudioState, x: f32, y: f32) -> bool {
    for i in 0..9 {
        if pillRect(i as u32).contains(x: x, y: y) && st.winPreset != (i as u32) {
            st.winPreset = i as u32
            return true
        }
    }
    for i in 0..5 {
        if blurPillRect(i as u32).contains(x: x, y: y) && st.blurPreset != (i as u32) {
            st.blurPreset = i as u32
            return true
        }
    }
    false
}

private fun renderLive(_ win: CPUWindow, _ dl: DisplayList, _ atlas: FontAtlas, _ cf: ConcentricField, _ cache: StageCache, st: inout StudioState, liveResize: bool) {
    let sz: Size = win.contentSize()
    let scale: f32 = liveResize ? (1.0 as f32) : win.backingScale()
    let pw: u32 = FloatMath.clamp(sz.width * scale + 0.5, lower: 32.0, upper: 4096.0) as u32
    let ph: u32 = FloatMath.clamp(sz.height * scale + 0.5, lower: 32.0, upper: 4096.0) as u32
    let opaque: bool = makeWindowStyle(st.winPreset, blurIdx: st.blurPreset).isOpaque()
    let fb: Framebuffer = Framebuffer(width: pw, height: ph)
    defer {
        fb.release()
    }
    if !liveResize && cache.isValidFor(w: pw, h: ph, opaque: opaque, scale: scale) {
        cache.restore(fb)
    } else {
        paintStageIntoCache(fb, dl, atlas, cf, sz: sz, scale: scale, opaque: opaque)
        if !liveResize {
            cache.save(fb, opaque: opaque, scale: scale)
        }
    }
    paintHeaderFast(fb, dl, atlas, st: st, sz: sz, scale: scale, opaque: opaque)
    let _ok: bool = win.presentFramebuffer(fb)
    if liveResize {
        st.needsRetinaSettle = true
    }
}

private fun handleEvent(_ ev: UIEvent, _ win: CPUWindow, st: inout StudioState, running: inout bool) -> bool {
    if ev.kind == EventKind.windowClosed || (ev.kind == EventKind.keyDown && ev.keyCode == KeyCode.escape) {
        running = false
        return false
    }
    if ev.kind == EventKind.pointerMoved {
        let hp: i32 = hoveredPillId(x: ev.x, y: ev.y)
        if hp != st.lastHoveredPill {
            st.lastHoveredPill = hp
            return true
        }
        return false
    }
    if ev.kind == EventKind.pointerDown {
        if handleClick(&st, x: ev.x, y: ev.y) {
            win.setWindowStyle(makeWindowStyle(st.winPreset, blurIdx: st.blurPreset))
            return true
        }
        return false
    }
    if ev.kind == EventKind.none && st.needsRetinaSettle {
        st.needsRetinaSettle = false
        return true
    }
    false
}

/// Runs the fast 100% pure-CPU live macOS Materials & Hardware WindowServer Blur Studio.
pub fun main() -> i32
spec { effects io<window> } {
    let sfData: FontData = do { try FontCatalog.load(.system) } catch _ { return 1 }
    let sfFace: FontFace = do { try FontFace.parse(consume sfData) } catch _ { return 1 }
    let atlas: FontAtlas = FontAtlas(consume sfFace, width: 1024, height: 1024)
    defer {
        atlas.release()
    }

    var st: StudioState = StudioState(winPreset: 0, blurPreset: 0, lastHoveredPill: -1, needsRetinaSettle: false)
    let win: CPUWindow = CPUWindow.open(
        title: "al Materials Studio — Fast 100% CPU (Zero Metal)", width: 960.0, height: 640.0,
        style: makeWindowStyle(st.winPreset, blurIdx: st.blurPreset)
    )
    let dl: DisplayList = DisplayList(capacity: 2048)
    let cf: ConcentricField = ConcentricField(capacity: 32)
    let cache: StageCache = StageCache.create()
    defer {
        cache.release()
        cf.release()
        dl.release()
        win.close()
    }
    if !win.isValid() {
        return 1
    }

    var running: bool = true
    var needsDraw: bool = true
    for running && win.isOpen() limit 3_600_000 {
        let ev: UIEvent = win.waitEventLive(timeoutSeconds: st.needsRetinaSettle ? 0.04 : 0.25) {
            renderLive(win, dl, atlas, cf, cache, &st, liveResize: true)
        }
        if handleEvent(ev, win, &st, &running) {
            needsDraw = true
        }
        if needsDraw {
            renderLive(win, dl, atlas, cf, cache, &st, liveResize: false)
            needsDraw = false
        }
    }
    0
}
