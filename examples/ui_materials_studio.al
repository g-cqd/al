/// 100% Pure-CPU macOS Materials & Window Blur Studio (`examples/ui_materials_studio.al`) —
/// ZERO Metal / ZERO GPU! Demonstrates `CPUWindow` + Sunset `WindowBackdropHost` (NSVisualEffectView
/// ultraThin..ultraThick, macOS 26 NSGlassEffectView Liquid Glass regular/clear, AemiFX CABackdropLayer
/// custom window blur 0..72pt) + AemiFX pure-CPU optical component materials (ClearGlass, LiquidGlass,
/// Frosted, Acrylic, UltraThin, Regular) rendered over a Sunset wallpaper card.
mod examples.ui_materials_studio

use al.std.ui.concentric
use al.std.ui.cpu_backdrop
use al.std.ui.cpu_window
use al.std.ui.float_math
use al.std.ui.font
use al.std.ui.font_io
use al.std.ui.font_raster
use al.std.ui.geometry
use al.std.ui.input
use al.std.ui.material
use al.std.ui.raster
use al.std.ui.render

private struct StudioState {
    var winPreset: u32
    var blurPreset: u32
    var hoverX: f32
    var hoverY: f32
}

private fun blurValue(_ idx: u32) -> f32 {
    if idx == 1 { return 12.0 }
    if idx == 2 { return 28.0 }
    if idx == 3 { return 48.0 }
    idx == 4 ? 72.0 : 0.0
}

private fun makeWindowStyle(_ preset: u32, blurIdx: u32) -> WindowStyle {
    let b: f32 = blurValue(blurIdx)
    if preset == 0 { return WindowStyle.liquidGlass(clear: false, tintRGBA: 0x1216_2238, blurRadius: b) }
    if preset == 1 { return WindowStyle.liquidGlass(clear: true, tintRGBA: 0x1014_2022, blurRadius: b) }
    if preset == 2 { return WindowStyle.material(MaterialThickness.ultraThin(), tintRGBA: 0x1013_1C24, blurRadius: b) }
    if preset == 3 { return WindowStyle.material(MaterialThickness.thin(), tintRGBA: 0x1013_1C28, blurRadius: b) }
    if preset == 4 { return WindowStyle.material(MaterialThickness.regular(), tintRGBA: 0x1013_1C28, blurRadius: b) }
    if preset == 5 { return WindowStyle.material(MaterialThickness.thick(), tintRGBA: 0x1013_1C28, blurRadius: b) }
    if preset == 6 { return WindowStyle.material(MaterialThickness.ultraThick(), tintRGBA: 0x1013_1C28, blurRadius: b) }
    if preset == 7 { return WindowStyle.translucentColor(tintRGBA: 0x1012_1C58, blurRadius: b > 0.5 ? b : 32.0, saturation: 1.35) }
    WindowStyle.opaque(rgba: 0x1112_18FF)
}

private fun presetLabel(_ i: u32) -> Str {
    if i == 0 { return "Liquid Glass" }
    if i == 1 { return "Clear Glass" }
    if i == 2 { return "UltraThin" }
    if i == 3 { return "Thin" }
    if i == 4 { return "Regular" }
    if i == 5 { return "Thick" }
    if i == 6 { return "UltraThick" }
    i == 7 ? "Custom Blur" : "Opaque"
}

private fun blurLabel(_ i: u32) -> Str {
    if i == 0 { return "0 pt" }
    if i == 1 { return "12 pt" }
    if i == 2 { return "28 pt" }
    i == 3 ? "48 pt" : "72 pt"
}

private fun pillRect(_ i: u32) -> Rect {
    let x: f32 = 22.0 + (i as f32) * 102.0
    Rect(x: x, y: 54.0, width: 94.0, height: 28.0)
}

private fun blurPillRect(_ i: u32) -> Rect {
    Rect(x: 136.0 + (i as f32) * 68.0, y: 94.0, width: 60.0, height: 24.0)
}

private fun paintVibrantBackdrop(_ dl: DisplayList, stage: Rect) {
    let _base: bool = dl.gradient(stage, topColor: 0x1A10_38FF, bottomColor: 0x0B1F_3AFF, radius: 18.0)
    // Vibrant sunset orbs + crisp grid lines so optical refraction & Gaussian blur are unmistakable!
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

private fun renderFrame(_ win: CPUWindow, _ dl: DisplayList, _ atlas: FontAtlas, _ cf: ConcentricField, st: StudioState) {
    let sz: Size = win.contentSize()
    let scale: f32 = win.backingScale()
    let pw: u32 = FloatMath.clamp(sz.width * scale + 0.5, lower: 32.0, upper: 4096.0) as u32
    let ph: u32 = FloatMath.clamp(sz.height * scale + 0.5, lower: 32.0, upper: 4096.0) as u32
    let fb: Framebuffer = Framebuffer(width: pw, height: ph)
    defer { fb.release() }
    // Transparent canvas (alpha 0) when window uses translucency/blur/glass so real desktop shines through!
    let ws: WindowStyle = makeWindowStyle(st.winPreset, blurIdx: st.blurPreset)
    fb.clear(ws.isOpaque() ? 0x1112_18FF : 0x0000_0000)

    cf.reset()
    let _wSlot: u32 = cf.publishUniform(frame: Rect(x: 0.0, y: 0.0, width: sz.width, height: sz.height), radius: 14.0, layer: 0)
    dl.reset(width: sz.width, height: sz.height)
    // Header pills + blur selector pills
    for i in 0..9 {
        let pr: Rect = pillRect(i as u32)
        let sel: bool = (i as u32) == st.winPreset
        let hov: bool = !sel && pr.contains(x: st.hoverX, y: st.hoverY)
        let bg: u32 = sel ? 0x0A84_FFFF : (hov ? 0x2B30_40CC : 0x181B_24AA)
        let _p: bool = dl.squircle(pr, color: bg, radius: 8.0)
        let _b: bool = dl.border(pr, color: sel ? 0x60A5_FAFF : 0xFFFF_FF2E, radius: 8.0, width: 1.0)
    }
    for i in 0..5 {
        let br: Rect = blurPillRect(i as u32)
        let sel: bool = (i as u32) == st.blurPreset
        let _p: bool = dl.squircle(br, color: sel ? 0x38BD_F8EE : 0x181B_24AA, radius: 7.0)
        let _b: bool = dl.border(br, color: 0xFFFF_FF2A, radius: 7.0, width: 1.0)
    }
    let stage: Rect = Rect(x: 22.0, y: 136.0, width: FloatMath.max(sz.width - 44.0, 200.0), height: FloatMath.max(sz.height - 160.0, 200.0))
    let _stSlot: u32 = cf.publishUniform(frame: stage, radius: 18.0, layer: 1)
    paintVibrantBackdrop(dl, stage: stage)
    let _shaded: u64 = fb.draw(dl, damage: IntegerRect(x: 0, y: 0, width: pw as i32, height: ph as i32), scale: scale)

    // Pure-CPU optical component material cards (AemiFX ClearGlass, LiquidGlass, Sunset UltraThin..Acrylic)
    let colW: f32 = (stage.width - 64.0) / 3.0
    let rowH: f32 = (stage.height - 54.0) * 0.5
    let x0: f32 = stage.x + 16.0
    let y0: f32 = stage.y + 18.0
    paintMaterialCard(fb, atlas, cf, card: Rect(x: x0, y: y0, width: colW, height: rowH), title: "ClearGlass (AemiFX)", subtitle: "Arc refraction + directional rim", mat: SurfaceMaterial.clearGlass(), scale: scale)
    paintMaterialCard(fb, atlas, cf, card: Rect(x: x0 + colW + 16.0, y: y0, width: colW, height: rowH), title: "LiquidGlass (macOS 26)", subtitle: "Refraction + diffused halo", mat: SurfaceMaterial.liquidGlass(), scale: scale)
    paintMaterialCard(fb, atlas, cf, card: Rect(x: x0 + (colW + 16.0) * 2.0, y: y0, width: colW, height: rowH), title: "UltraThin Material", subtitle: "Light frosted translucency", mat: SurfaceMaterial.ultraThin(), scale: scale)
    paintMaterialCard(fb, atlas, cf, card: Rect(x: x0, y: y0 + rowH + 18.0, width: colW, height: rowH), title: "Regular Material", subtitle: "Balanced Sunset chrome", mat: SurfaceMaterial.regular(), scale: scale)
    paintMaterialCard(fb, atlas, cf, card: Rect(x: x0 + colW + 16.0, y: y0 + rowH + 18.0, width: colW, height: rowH), title: "Frosted Glass", subtitle: "Wide Gaussian milk veil", mat: SurfaceMaterial.frosted(blurRadius: 22.0), scale: scale)
    paintMaterialCard(fb, atlas, cf, card: Rect(x: x0 + (colW + 16.0) * 2.0, y: y0 + rowH + 18.0, width: colW, height: rowH), title: "Acrylic Vibrancy", subtitle: "1.65x chroma saturation boost", mat: SurfaceMaterial.acrylic(), scale: scale)

    // Crisp CPU SF Pro labels for header & pills
    let _h1: f32 = CPUMaterialRenderer.drawText(fb, atlas, "al Materials Studio — 100% Pure-CPU Renderer (Zero Metal / Zero GPU)", x: 22.0, baselineY: 34.0, fontSize: 16.5, rgba: 0xFFFF_FFFF, scale: scale)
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
    let _ok: bool = win.presentFramebuffer(fb)
}

private fun handleClick(mut st: StudioState, x: f32, y: f32) -> bool {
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

/// Runs the 100% pure-CPU live macOS Materials & Window Blur Studio.
pub fun main() -> i32
spec { effects io<window> } {
    let sfData: FontData = do { try FontCatalog.load(.system) } catch _ { return 1 }
    let sfFace: FontFace = do { try FontFace.parse(move sfData) } catch _ { return 1 }
    let atlas: FontAtlas = FontAtlas(move sfFace, width: 1024, height: 1024)
    defer { atlas.release() }

    var st: StudioState = StudioState(winPreset: 0, blurPreset: 0, hoverX: -1.0, hoverY: -1.0)
    let win: CPUWindow = CPUWindow.open(
        title: "al Materials Studio — 100% CPU (Sunset + AemiFX)", width: 960.0, height: 640.0,
        style: makeWindowStyle(st.winPreset, blurIdx: st.blurPreset)
    )
    let dl: DisplayList = DisplayList(capacity: 2048)
    let cf: ConcentricField = ConcentricField(capacity: 32)
    defer {
        cf.release()
        dl.release()
        win.close()
    }
    if !win.isValid() { return 1 }

    var running: bool = true
    var needsDraw: bool = true
    for running && win.isOpen() limit 3_600_000 {
        let ev: UIEvent = win.waitEventLive(timeoutSeconds: 0.25) {
            renderFrame(win, dl, atlas, cf, st: st)
        }
        if ev.kind == EventKind.windowClosed() || (ev.kind == EventKind.keyDown() && ev.keyCode == KeyCode.escape()) {
            running = false
        } else if ev.kind == EventKind.pointerMoved() {
            st.hoverX = ev.x
            st.hoverY = ev.y
        } else if ev.kind == EventKind.pointerDown() {
            if handleClick(mut st, x: ev.x, y: ev.y) {
                win.setWindowStyle(makeWindowStyle(st.winPreset, blurIdx: st.blurPreset))
                needsDraw = true
            }
        }
        if needsDraw {
            renderFrame(win, dl, atlas, cf, st: st)
            needsDraw = false
        }
    }
    0
}
