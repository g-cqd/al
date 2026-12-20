/// Native macOS Metal-rendered Calculator written in 100% pure `al`:
/// - SwiftUI-ergonomic declarative UI DSL (`VStack`, `HStack`, `Text`, `TextBytes`, `Button`, `Spacer`).
/// - Pure-`al` CoreFont / TrueType engine (`mmap` zero-copy `SFNS.ttf`, exact 1:1 Retina pixel R8
///   dynamic glyph cache, OpenType `GPOS` kerning, perceptual gamma stem contrast, optical cap-height
///   button centering, and real math Unicode `±`, `÷`, `×`, `−`).
/// - Instantaneous 120 Hz live window resize via AppKit `NSWindowDelegate` (`windowDidResize:`).
///
/// Build and run:
///   `al run examples/ui_calculator.al`
mod examples.ui_calculator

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
use al.std.ui.motion.animation
use al.std.ui.window.window
use examples.calc_engine

private fun opSymbol(_ op: u32) -> Str {
    if op == 1 {
        return "+"
    }
    if op == 2 {
        return "−"
    }
    if op == 3 {
        return "×"
    }
    if op == 4 {
        return "÷"
    }
    ""
}

private fun digitButton(_ label: Str, action: i32, flex: f32, engine: inout CalcEngine) {
    let btn: View = Button(label) { engine.press(action) }
        .font(size: 26.0)
        .frame(width: 0.0)
        .flex(flex)
        .interactiveBackground(base: 0x2A2E_3BFF, hover: 0x383D_4EFF, press: 0x4E55_6BFF, cornerRadius: 18.0)
    let _b: View = btn.border(btn.isHovered() ? 0xFFFF_FF44 : 0xFFFF_FF18, width: 1.0)
}

private fun utilButton(_ label: Str, size: f32, action: i32, engine: inout CalcEngine) {
    let btn: View = Button(label) { engine.press(action) }
        .font(size: size)
        .frame(width: 0.0)
        .flex(1.0)
        .interactiveBackground(base: 0x5054_62FF, hover: 0x666B_7DFF, press: 0x848A_9EFF, cornerRadius: 18.0)
    let _b: View = btn.border(btn.isHovered() ? 0xFFFF_FF44 : 0xFFFF_FF18, width: 1.0)
}

private fun opButton(_ label: Str, opCode: u32, action: i32, engine: inout CalcEngine, pulse: inout Spring) {
    let active: bool = opCode != 0 && engine.pendingOp == opCode && !engine.entering
    let btn: View = Button(label) {
        engine.press(action)
        if action == 15 {
            pulse = Spring(SpringParameters.response(0.28, dampingFraction: 0.85), from: 1.0, to: 0.0)
        }
    }
        .font(size: 28.0)
        .frame(width: 0.0)
        .flex(1.0)
    let styled: View = active
    ? btn.background(0xFFFF_FFFF, cornerRadius: 18.0).foregroundColor(0xFF9F_0AFF)
    : btn.interactiveBackground(base: 0xFF9F_0AFF, hover: 0xFFB3_40FF, press: 0xFFD0_80FF, cornerRadius: 18.0)
    let _b: View = styled.border(btn.isHovered() ? 0xFFFF_FF55 : 0xFFFF_FF20, width: 1.0)
}

private fun displayBezel(engine: CalcEngine, glow: f32) {
    var subBuf = Span<u8>(capacity: 24)
    let subN: usize = CalcFormat.format(engine.accumulator, forceDot: false, minFrac: 0, inout subBuf)
    var valBuf = Span<u8>(capacity: 24)
    let valN: usize = engine.hasError
    ? CalcFormat.format(0.0 / 0.0, forceDot: false, minFrac: 0, inout valBuf)
    : CalcFormat.format(
        engine.value,
        forceDot: engine.entering && engine.hasDot,
        minFrac: engine.entering ? engine.fracDigits : 0,
        inout valBuf
    )
    let valPt: f32 = valN <= 8 ? 50.0 : (valN <= 11 ? 38.0 : 28.0)

    VStack(spacing: 4.0) {
        HStack(spacing: 6.0) {
            if engine.pendingOp != 0 {
                Spacer()
                TextBytes(subBuf, count: subN).font(size: 18.0).foregroundColor(0x8E99_B8FF)
                Text(opSymbol(engine.pendingOp)).font(size: 18.0).foregroundColor(0xFF9F_0AFF)
            } else {
                Text("al Calculator — SF Pro").font(size: 13.0).tracking(0.2).foregroundColor(0x6C77_96FF)
                Spacer()
            }
        }.frame(height: 24.0)
        Spacer()
        TextBytes(valBuf, count: valN)
            .font(size: valPt)
            .tracking(-0.8)
            .alignment(.trailing)
            .foregroundColor(engine.hasError ? 0xFF45_3AFF : 0xFFFF_FFFF)
    }
        .padding(horizontal: 18.0, vertical: 14.0)
        .frame(height: 142.0)
        .gradientBackground(top: 0x1619_24FF, bottom: 0x1013_1BFF, cornerRadius: 22.0)
        .border(glow > 0.15 ? 0xFF9F_0A88 : 0xFFFF_FF22, width: 1.25)
        .shadow(radius: 16.0)
}

private fun calculatorBody(engine: inout CalcEngine, pulse: inout Spring, glow: f32) {
    VStack(spacing: 10.0) {
        displayBezel(engine: engine, glow: glow)

        HStack(spacing: 10.0) {
            utilButton(engine.entering ? "C" : "AC", size: 22.0, action: 16, inout engine)
            utilButton("±", size: 24.0, action: 17, inout engine)
            utilButton("%", size: 22.0, action: 18, inout engine)
            opButton("÷", opCode: 4, action: 14, inout engine, inout pulse)
        }.flex(1.0)

        HStack(spacing: 10.0) {
            digitButton("7", action: 7, flex: 1.0, inout engine)
            digitButton("8", action: 8, flex: 1.0, inout engine)
            digitButton("9", action: 9, flex: 1.0, inout engine)
            opButton("×", opCode: 3, action: 13, inout engine, inout pulse)
        }.flex(1.0)

        HStack(spacing: 10.0) {
            digitButton("4", action: 4, flex: 1.0, inout engine)
            digitButton("5", action: 5, flex: 1.0, inout engine)
            digitButton("6", action: 6, flex: 1.0, inout engine)
            opButton("−", opCode: 2, action: 12, inout engine, inout pulse)
        }.flex(1.0)

        HStack(spacing: 10.0) {
            digitButton("1", action: 1, flex: 1.0, inout engine)
            digitButton("2", action: 2, flex: 1.0, inout engine)
            digitButton("3", action: 3, flex: 1.0, inout engine)
            opButton("+", opCode: 1, action: 11, inout engine, inout pulse)
        }.flex(1.0)

        HStack(spacing: 10.0) {
            digitButton("0", action: 0, flex: 2.14, inout engine)
            digitButton(".", action: 10, flex: 1.0, inout engine)
            opButton("=", opCode: 0, action: 15, inout engine, inout pulse)
        }.flex(1.0)
    }
        .padding(16.0)
        .gradientBackground(top: 0x1417_22FF, bottom: 0x0C0E_16FF)
}

/// Maps macOS virtual keycodes + modifier flags to calculator actions (`-2` = quit, `-1` = none).
pub fun mapKeyToAction(_ code: u32, modifiers: u32) -> i32 {
    let shift: bool = (modifiers & 0x2_0000) != 0
    let cmd: bool = (modifiers & 0x10_0000) != 0
    if cmd && (code == 12 || code == 13) {
        return -2
    }
    if code == 24 {
        return shift ? 11 : 15
    }
    if code == 28 && shift {
        return 13
    }
    let table: Span<i32> = [
        -1, -1, -1, -1, -1, -1, -1, 13, 16, -1, -1, -1, -1, -1, -1, -1,
        -1, -1, 1, 2, 3, 4, 6, 5, -1, 9, 7, 12, 8, 0, -1, -1,
        -1, -1, -1, -1, 15, -1, -1, -1, -1, -1, -1, -1, 14, -1, -1, 10,
        -1, -1, -1, 19, -1, 16, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1,
        -1, 10, -1, 13, -1, 11, -1, 16, -1, -1, -1, 14, 15, -1, 12, -1,
        -1, -1, 0, 1, 2, 3, 4, 5, 6, 7, -1, 8, 9
    ]
    (code as usize) < table.count ? table[code as usize] : -1
}

private fun handleEvent(
    event: UIEvent,
    scene: UIScene,
    engine: inout CalcEngine,
    pulse: inout Spring,
    hoveredID: inout u32,
    pressedID: inout u32,
    triggeredID: inout u32
) -> bool {
    if event.kind == EventKind.windowClosed {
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
    } else if event.kind == EventKind.keyDown {
        let act: i32 = mapKeyToAction(event.keyCode, modifiers: event.modifiers)
        if act == -2 {
            return false
        }
        if act >= 0 {
            engine.press(act)
            if act == 15 {
                pulse = Spring(SpringParameters.response(0.28, dampingFraction: 0.85), from: 1.0, to: 0.0)
            }
        }
    }
    true
}

private fun drawFrame(
    _ window: NativeWindow,
    _ scene: UIScene,
    _ displayList: DisplayList,
    _ fontAtlas: FontAtlas,
    engine: inout CalcEngine,
    pulse: inout Spring,
    hoveredID: u32,
    pressedID: u32,
    triggeredID: inout u32,
    glow: f32
) {
    let size: Size = window.contentSize()
    scene.setFontAtlas(fontAtlas, backingScale: window.backingScale())
    scene.setInteraction(hoveredID: hoveredID, pressedID: pressedID, triggeredID: triggeredID)
    let _n1: u32 = renderScene(scene) { calculatorBody(inout engine, inout pulse, glow: glow) }
    if triggeredID != 0 {
        triggeredID = 0
        scene.setInteraction(hoveredID: hoveredID, pressedID: pressedID, triggeredID: 0)
        let _n2: u32 = renderScene(scene) { calculatorBody(inout engine, inout pulse, glow: glow) }
    }
    let _laid: u32 = UISceneEngine.layout(scene, size: size)
    let _drawn: u32 = UISceneEngine.paint(scene, displayList, size: size)
    window.syncFontAtlas(fontAtlas)
    let _ok: bool = window.present(displayList)
}

pub fun main() -> i32
spec { effects io<window> } {
    let window: NativeWindow = NativeWindow.open(title: "al Calculator", width: 340.0, height: 540.0)
    let scene: UIScene = UIScene(capacity: 256)
    let displayList: DisplayList = DisplayList(capacity: 1024)
    defer {
        displayList.release()
        scene.release()
        window.close()
    }
    if !window.isValid() {
        return 1
    }

    let fontData: FontData = do { try FontCatalog.load(.system) } catch _ { return 1 }
    let fontFace: FontFace = do { try FontFace.parse(consume fontData) } catch _ { return 1 }
    let fontAtlas: FontAtlas = FontAtlas(consume fontFace, width: 1024, height: 1024)
    defer {
        fontAtlas.release()
    }
    let _fontReady: bool = window.setFontAtlas(fontAtlas)
    scene.setFontAtlas(fontAtlas, backingScale: window.backingScale())

    var engine: CalcEngine = CalcEngine()
    var pulse: Spring = Spring(SpringParameters.response(0.28, dampingFraction: 0.85), from: 0.0, to: 0.0)
    var hoveredID: u32 = 0
    var pressedID: u32 = 0
    var triggeredID: u32 = 0
    var running: bool = true
    var needsDraw: bool = true

    for running && window.isOpen() limit 3_600_000 {
        let animating: bool = !pulse.isSettled(tolerance: 0.002)
        var event: UIEvent = window.waitEventLive(timeoutSeconds: animating ? 0.008 : 0.25) {
            drawFrame(
                window, scene, displayList, fontAtlas,
                inout engine, inout pulse, hoveredID: hoveredID, pressedID: pressedID, inout triggeredID, glow: 0.0
            )
        }
        for _ in 0..32 {
            if event.kind == EventKind.none {
                break
            }
            needsDraw = true
            running = handleEvent(
                event: event, scene: scene, inout engine, inout pulse, inout hoveredID, inout pressedID, inout triggeredID
            )
            if !running {
                break
            }
            event = window.pollEvent()
        }
        if animating || needsDraw {
            let glow: f32 = pulse.step(deltaTime: 0.016)
            drawFrame(
                window, scene, displayList, fontAtlas,
                inout engine, inout pulse, hoveredID: hoveredID, pressedID: pressedID, inout triggeredID, glow: glow
            )
            needsDraw = false
        }
    }
    0
}
