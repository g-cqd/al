/// Native macOS Metal Typography Showcase rendered with 100% pure-`al` CoreFont & SOTA 2026 Retina
/// typography (`al.std.ui.{font_io,font,font_gpos,font_outline,font_raster,text_layout,dsl}`):
/// - Exact 1:1 physical Retina pixel dynamic `R8` glyph cache (`0` bilinear downsample blur!)
/// - Perceptual linear-light gamma stem-contrast correction matching Apple CoreGraphics
/// - Real OpenType `GPOS` PairPos (`LookupType 2/9`, Format 1 & 2) kerning on SF Pro & Inter
/// - Full Unicode UTF-8 (`—`, `→`, `×`, `÷`, `±`, `café résumé naïve`, `€ £ ¥`) + `.tracking()`
/// - Instantaneous 120 Hz live window resize (`windowDidResize:` synchronous redraw)
///
/// Build and run:
///   `al run examples/ui_font_showcase.al`
mod examples.ui_font_showcase

use al.std.graphics.font.font
use al.std.graphics.font.font_io
use al.std.graphics.font.font_raster
use al.std.graphics.render.render
use al.std.math.geometry
use al.std.ui.core.arena
use al.std.ui.core.input
use al.std.ui.core.paint
use al.std.ui.dsl.dsl
use al.std.ui.dsl.view
use al.std.ui.window.window

private fun fontTab(_ title: Str, index: i32, activeFont: inout i32, fontChanged: inout bool) {
    let selected: bool = activeFont == index
    let btn: View = Button(title) {
        if activeFont != index {
            activeFont = index
            fontChanged = true
        }
    }
        .font(size: 15.0)
        .frame(width: 0.0, height: 34.0)
        .flex(1.0)
    let styled: View = selected
    ? btn.background(0x0A84_FFFF, cornerRadius: 10.0).foregroundColor(0xFFFF_FFFF)
    : btn.interactiveBackground(base: 0x262B_3AFF, hover: 0x343B_50FF, press: 0x454E_69FF, cornerRadius: 10.0)
    let _b: View = styled.border(selected ? 0x5AC8_FA88 : 0xFFFF_FF18, width: 1.0)
}

private fun activeFontTitle(_ activeFont: i32) -> Str {
    if activeFont == 1 {
        return "SF PRO ROUNDED — 1:1 RETINA R8 + GPOS KERNING"
    }
    if activeFont == 2 {
        return "INTER VARIABLE — 1:1 RETINA R8 + GPOS KERNING"
    }
    "SF PRO (SFNS.TTF) — 1:1 RETINA R8 + GPOS KERNING"
}

private fun showcaseBody(activeFont: inout i32, fontChanged: inout bool) {
    VStack(spacing: 14.0) {
        HStack(spacing: 10.0) {
            fontTab("SF Pro", index: 0, inout activeFont, inout fontChanged)
            fontTab("SF Rounded", index: 1, inout activeFont, inout fontChanged)
            fontTab("Inter", index: 2, inout activeFont, inout fontChanged)
        }.frame(height: 36.0)

        Card(spacing: 8.0) {
            Text(activeFontTitle(activeFont)).font(size: 12.0).tracking(0.8).foregroundColor(0x64D2_FFFF)
            Text("Pure-al TrueType Engine").font(size: 38.0).tracking(-0.6).foregroundColor(0xFFFF_FFFF)
            Text("GPOS Kerning: AVATAR  To  Way  Type  LT  Va  Yo  TrueType")
                .font(size: 19.0)
                .foregroundColor(0xD8E0_F2FF)
            Text("Unicode: café résumé naïve — 42 × 7 ÷ 2 = 147 ± 0.5 → € £ ¥")
                .font(size: 17.0)
                .foregroundColor(0xA6B3_D0FF)
            Text("Exact 1:1 physical Retina rasterization + perceptual gamma stem contrast — zero CoreText.")
                .font(size: 13.0)
                .lineSpacing(3.0)
                .foregroundColor(0x8894_B0FF)
        }

        Card(spacing: 8.0) {
            Text("TYPE SCALE (44pt → 13pt) & LIVE 120 HZ RESIZE")
                .font(size: 12.0)
                .tracking(1.1)
                .foregroundColor(0xFF9F_0AFF)
            Text("Display 44pt — AaBbGg 089").font(size: 44.0).tracking(-0.8).foregroundColor(0xFFFF_FFFF)
            Text("Title 28pt — Crisp Quadratic Béziers").font(size: 28.0).tracking(-0.3).foregroundColor(0xE8EE_FCFF)
            Text("Body 18pt — Proportional hmtx + OpenType GPOS kerning")
                .font(size: 18.0)
                .foregroundColor(0xC2CC_E2FF)
            Text("Caption 13pt — Dynamic 1 MiB R8Unorm atlas (drag window edges for live resize!)")
                .font(size: 13.0)
                .tracking(0.15)
                .foregroundColor(0x909C_B8FF)
        }.flex(1.0)
    }
        .padding(18.0)
        .gradientBackground(top: 0x1316_20FF, bottom: 0x0B0D_14FF)
}

private fun bindSelectedAtlas(
    _ activeFont: i32,
    _ scene: UIScene,
    _ sf: FontAtlas,
    _ sfR: FontAtlas,
    _ inter: FontAtlas,
    bScale: f32
) {
    if activeFont == 1 {
        scene.setFontAtlas(sfR, backingScale: bScale)
    }
    else if activeFont == 2 {
        scene.setFontAtlas(inter, backingScale: bScale)
    }
    else {
        scene.setFontAtlas(sf, backingScale: bScale)
    }
}

private fun syncSelectedAtlas(
    _ activeFont: i32,
    _ window: NativeWindow,
    _ sf: FontAtlas,
    _ sfR: FontAtlas,
    _ inter: FontAtlas
) {
    if activeFont == 1 {
        window.syncFontAtlas(sfR)
    }
    else if activeFont == 2 {
        window.syncFontAtlas(inter)
    }
    else {
        window.syncFontAtlas(sf)
    }
}

private fun drawShowcase(
    _ window: NativeWindow,
    _ scene: UIScene,
    _ displayList: DisplayList,
    _ sf: FontAtlas,
    _ sfR: FontAtlas,
    _ inter: FontAtlas,
    activeFont: inout i32,
    fontChanged: inout bool,
    hoveredID: u32,
    pressedID: u32,
    triggeredID: inout u32
) {
    let size: Size = window.contentSize()
    let bScale: f32 = window.backingScale()
    bindSelectedAtlas(activeFont, scene, sf, sfR, inter, bScale: bScale)
    scene.setInteraction(hoveredID: hoveredID, pressedID: pressedID, triggeredID: triggeredID)
    let _n1: u32 = renderScene(scene) { showcaseBody(inout activeFont, inout fontChanged) }
    if triggeredID != 0 || fontChanged {
        triggeredID = 0
        fontChanged = false
        bindSelectedAtlas(activeFont, scene, sf, sfR, inter, bScale: bScale)
        scene.setInteraction(hoveredID: hoveredID, pressedID: pressedID, triggeredID: 0)
        let _n2: u32 = renderScene(scene) { showcaseBody(inout activeFont, inout fontChanged) }
    }
    let _laid: u32 = UISceneEngine.layout(scene, size: size)
    let _drawn: u32 = UISceneEngine.paint(scene, displayList, size: size)
    syncSelectedAtlas(activeFont, window, sf, sfR, inter)
    let _ok: bool = window.present(displayList)
}

private fun handleShowcaseEvent(
    event: UIEvent,
    scene: UIScene,
    hoveredID: inout u32,
    pressedID: inout u32,
    triggeredID: inout u32
) -> bool {
    if event.kind == EventKind.windowClosed {
        return false
    }
    if event.kind == EventKind.keyDown && event.keyCode == 53 {
        return false
    }
    if event.kind == EventKind.pointerMoved {
        hoveredID = UISceneEngine.hitTest(scene, x: event.x, y: event.y)
    } else if event.kind == EventKind.pointerDown {
        pressedID = UISceneEngine.hitTest(scene, x: event.x, y: event.y)
        hoveredID = pressedID
    } else if event.kind == EventKind.pointerUp {
        let upHit: u32 = UISceneEngine.hitTest(scene, x: event.x, y: event.y)
        if pressedID != 0 && upHit == pressedID {
            triggeredID = pressedID
        }
        pressedID = 0
        hoveredID = upHit
    }
    true
}

pub fun main() -> i32
spec { effects io<window> } {
    let window: NativeWindow = NativeWindow.open(
        title: "al CoreFont — SF Pro & Inter (SOTA Retina)", width: 720.0, height: 560.0
    )
    let scene: UIScene = UIScene(capacity: 256)
    let displayList: DisplayList = DisplayList(capacity: 2048)
    defer {
        displayList.release()
        scene.release()
        window.close()
    }
    if !window.isValid() {
        return 1
    }

    let sfData: FontData = do { try FontCatalog.load(.system) } catch _ { return 1 }
    let sfFace: FontFace = do { try FontFace.parse(consume sfData) } catch _ { return 1 }
    let sfAtlas: FontAtlas = FontAtlas(consume sfFace, width: 1024, height: 1024)
    defer {
        sfAtlas.release()
    }

    let sfRData: FontData = do { try FontCatalog.load(.rounded) } catch _ { return 1 }
    let sfRFace: FontFace = do { try FontFace.parse(consume sfRData) } catch _ { return 1 }
    let sfRounded: FontAtlas = FontAtlas(consume sfRFace, width: 1024, height: 1024)
    defer {
        sfRounded.release()
    }

    let interData: FontData = do { try FontCatalog.load(.inter) } catch _ { return 1 }
    let interFace: FontFace = do { try FontFace.parse(consume interData) } catch _ { return 1 }
    let interAtlas: FontAtlas = FontAtlas(consume interFace, width: 1024, height: 1024)
    defer {
        interAtlas.release()
    }

    var activeFont: i32 = 0
    var fontChanged: bool = false
    var hoveredID: u32 = 0
    var pressedID: u32 = 0
    var triggeredID: u32 = 0
    var running: bool = true
    var needsDraw: bool = true

    for running && window.isOpen() limit 3_600_000 {
        var event: UIEvent = window.waitEventLive(timeoutSeconds: 0.25) {
            drawShowcase(
                window, scene, displayList, sfAtlas, sfRounded, interAtlas,
                inout activeFont, inout fontChanged, hoveredID: hoveredID, pressedID: pressedID, inout triggeredID
            )
        }
        for _ in 0..32 {
            if event.kind == EventKind.none {
                break
            }
            needsDraw = true
            running = handleShowcaseEvent(
                event: event, scene: scene, inout hoveredID, inout pressedID, inout triggeredID
            )
            if !running {
                break
            }
            event = window.pollEvent()
        }
        if needsDraw {
            drawShowcase(
                window, scene, displayList, sfAtlas, sfRounded, interAtlas,
                inout activeFont, inout fontChanged, hoveredID: hoveredID, pressedID: pressedID, inout triggeredID
            )
            needsDraw = false
        }
    }
    0
}
