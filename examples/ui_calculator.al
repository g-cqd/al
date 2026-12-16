/// Native macOS Metal-rendered Calculator written in 100% pure `al` using the SwiftUI-ergonomic
/// declarative UI DSL (`al.std.ui.dsl` — `VStack`, `HStack`, `Text`, `TextBytes`, `Button`, `Spacer`,
/// fluent `.padding` / `.flex` / `.frame` / `.background` / `.border` / `.shadow`, ZERO manual pixel math!).
///
/// Build and run:
///   `al run examples/ui_calculator.al`
///
/// Supports mouse (hover + press + release-inside-button click) AND full keyboard:
///   `0-9`, `.`, `+`, `-`, `*`/`x`, `/`, `Enter`/`=`, `Backspace`, `C`/`Esc` (AC), `Cmd+Q`/`Cmd+W` (Quit).
mod examples.ui_calculator

use al.std.ui.animation
use al.std.ui.arena
use al.std.ui.dsl
use al.std.ui.geometry
use al.std.ui.input
use al.std.ui.paint
use al.std.ui.render
use al.std.ui.view
use al.std.ui.window
use examples.calc_engine

private fun opSymbol(_ op: u32) -> Str {
    if op == 1 { return "+" }
    if op == 2 { return "-" }
    if op == 3 { return "X" }
    if op == 4 { return "/" }
    ""
}

private fun digitButton(_ label: Str, action: i32, flex: f32, mut engine: CalcEngine) {
    let btn: View = Button(label, scale: 2.8) { engine.press(action) }
        .frame(width: 0.0)
        .flex(flex)
        .interactiveBackground(base: 0x2A2E_3BFF, hover: 0x383D_4EFF, press: 0x4E55_6BFF, cornerRadius: 18.0)
    let _b: View = btn.border(btn.isHovered() ? 0xFFFF_FF44 : 0xFFFF_FF18, width: 1.0)
}

private fun utilButton(_ label: Str, scale: f32, action: i32, mut engine: CalcEngine) {
    let btn: View = Button(label, scale: scale) { engine.press(action) }
        .frame(width: 0.0)
        .flex(1.0)
        .interactiveBackground(base: 0x5054_62FF, hover: 0x666B_7DFF, press: 0x848A_9EFF, cornerRadius: 18.0)
    let _b: View = btn.border(btn.isHovered() ? 0xFFFF_FF44 : 0xFFFF_FF18, width: 1.0)
}

private fun opButton(_ label: Str, opCode: u32, action: i32, mut engine: CalcEngine, mut pulse: Spring) {
    let active: bool = opCode != 0 && engine.pendingOp == opCode && !engine.entering
    let btn: View = Button(label, scale: 2.8) {
        engine.press(action)
        if action == 15 { pulse = Spring(SpringParameters.response(0.28, dampingFraction: 0.85), from: 1.0, to: 0.0) }
    }
        .frame(width: 0.0)
        .flex(1.0)
    let styled: View = active
    ? btn.background(0xFFFF_FFFF, cornerRadius: 18.0).foregroundColor(0xFF9F_0AFF)
    : btn.interactiveBackground(base: 0xFF9F_0AFF, hover: 0xFFB3_40FF, press: 0xFFD0_80FF, cornerRadius: 18.0)
    let _b: View = styled.border(btn.isHovered() ? 0xFFFF_FF55 : 0xFFFF_FF20, width: 1.0)
}

private fun displayBezel(engine: CalcEngine, glow: f32) {
    var subBuf = Span<u8>(capacity: 24)
    let subN: usize = CalcFormat.format(engine.accumulator, forceDot: false, minFrac: 0, mut subBuf)
    var valBuf = Span<u8>(capacity: 24)
    let valN: usize = engine.hasError
    ? CalcFormat.format(0.0 / 0.0, forceDot: false, minFrac: 0, mut valBuf)
    : CalcFormat.format(
        engine.value,
        forceDot: engine.entering && engine.hasDot,
        minFrac: engine.entering ? engine.fracDigits : 0,
        mut valBuf
    )
    let valScale: f32 = valN <= 8 ? 5.0 : (valN <= 11 ? 3.8 : 2.9)

    VStack(spacing: 6.0) {
        HStack(spacing: 6.0) {
            if engine.pendingOp != 0 {
                Spacer()
                TextBytes(subBuf, count: subN, scale: 2.0).foregroundColor(0x8E99_B8FF)
                Text(opSymbol(engine.pendingOp), scale: 2.0).foregroundColor(0xFF9F_0AFF)
            } else {
                Text("AL CALCULATOR", scale: 1.5).foregroundColor(0x5A64_80FF)
                Spacer()
            }
        }.frame(height: 22.0)
        Spacer()
        TextBytes(valBuf, count: valN, scale: valScale)
            .alignment(.trailing)
            .foregroundColor(engine.hasError ? 0xFF45_3AFF : 0xFFFF_FFFF)
    }
        .padding(horizontal: 16.0, vertical: 14.0)
        .frame(height: 138.0)
        .gradientBackground(top: 0x1619_24FF, bottom: 0x1013_1BFF, cornerRadius: 22.0)
        .border(glow > 0.15 ? 0xFF9F_0A88 : 0xFFFF_FF22, width: 1.25)
        .shadow(radius: 16.0)
}

/// Declarative SwiftUI-style calculator body: zero manual pixel coordinates!
private fun calculatorBody(mut engine: CalcEngine, mut pulse: Spring, glow: f32) {
    VStack(spacing: 10.0) {
        displayBezel(engine: engine, glow: glow)

        HStack(spacing: 10.0) {
            utilButton(engine.entering ? "C" : "AC", scale: 2.6, action: 16, mut engine)
            utilButton("+/-", scale: 2.0, action: 17, mut engine)
            utilButton("%", scale: 2.6, action: 18, mut engine)
            opButton("/", opCode: 4, action: 14, mut engine, mut pulse)
        }.flex(1.0)

        HStack(spacing: 10.0) {
            digitButton("7", action: 7, flex: 1.0, mut engine)
            digitButton("8", action: 8, flex: 1.0, mut engine)
            digitButton("9", action: 9, flex: 1.0, mut engine)
            opButton("X", opCode: 3, action: 13, mut engine, mut pulse)
        }.flex(1.0)

        HStack(spacing: 10.0) {
            digitButton("4", action: 4, flex: 1.0, mut engine)
            digitButton("5", action: 5, flex: 1.0, mut engine)
            digitButton("6", action: 6, flex: 1.0, mut engine)
            opButton("-", opCode: 2, action: 12, mut engine, mut pulse)
        }.flex(1.0)

        HStack(spacing: 10.0) {
            digitButton("1", action: 1, flex: 1.0, mut engine)
            digitButton("2", action: 2, flex: 1.0, mut engine)
            digitButton("3", action: 3, flex: 1.0, mut engine)
            opButton("+", opCode: 1, action: 11, mut engine, mut pulse)
        }.flex(1.0)

        HStack(spacing: 10.0) {
            digitButton("0", action: 0, flex: 2.14, mut engine)
            digitButton(".", action: 10, flex: 1.0, mut engine)
            opButton("=", opCode: 0, action: 15, mut engine, mut pulse)
        }.flex(1.0)
    }
        .padding(16.0)
        .gradientBackground(top: 0x1417_22FF, bottom: 0x0C0E_16FF)
}

/// Maps macOS virtual keycodes + modifier flags to calculator actions (`-2` = quit, `-1` = none).
pub fun mapKeyToAction(_ code: u32, modifiers: u32) -> i32 {
    let shift: bool = (modifiers & 0x2_0000) != 0
    let cmd: bool = (modifiers & 0x10_0000) != 0
    if cmd && (code == 12 || code == 13) { return -2 }
    if code == 24 { return shift ? 11 : 15 }
    if code == 28 && shift { return 13 }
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
    mut engine: CalcEngine,
    mut pulse: Spring,
    mut hoveredID: u32,
    mut pressedID: u32,
    mut triggeredID: u32
) -> bool {
    if event.kind == EventKind.windowClosed() { return false }
    if event.kind == EventKind.pointerMoved() {
        hoveredID = UISceneEngine.hitTest(scene, x: event.x, y: event.y)
    } else if event.kind == EventKind.pointerDown() {
        pressedID = UISceneEngine.hitTest(scene, x: event.x, y: event.y)
        hoveredID = pressedID
    } else if event.kind == EventKind.pointerUp() {
        let upHit: u32 = UISceneEngine.hitTest(scene, x: event.x, y: event.y)
        if pressedID != 0 && upHit == pressedID { triggeredID = pressedID }
        pressedID = 0
        hoveredID = upHit
    } else if event.kind == EventKind.keyDown() {
        let act: i32 = mapKeyToAction(event.keyCode, modifiers: event.modifiers)
        if act == -2 { return false }
        if act >= 0 {
            engine.press(act)
            if act == 15 { pulse = Spring(SpringParameters.response(0.28, dampingFraction: 0.85), from: 1.0, to: 0.0) }
        }
    }
    true
}

pub fun main() -> i32
spec { effects io<window> } {
    let window: NativeWindow = NativeWindow.open(title: "al Calculator", width: 340.0, height: 540.0)
    let scene: UIScene = UIScene(capacity: 256)
    let displayList: DisplayList = DisplayList(capacity: 512)
    defer {
        displayList.release()
        scene.release()
        window.close()
    }
    if !window.isValid() { return 1 }

    var engine: CalcEngine = CalcEngine()
    var pulse: Spring = Spring(SpringParameters.response(0.28, dampingFraction: 0.85), from: 0.0, to: 0.0)
    var hoveredID: u32 = 0
    var pressedID: u32 = 0
    var triggeredID: u32 = 0
    var running: bool = true
    var needsDraw: bool = true

    for running && window.isOpen() limit 3_600_000 {
        let animating: bool = !pulse.isSettled(tolerance: 0.002)
        var event: UIEvent = window.waitEvent(timeoutSeconds: animating ? 0.008 : 0.25)
        for _ in 0..32 {
            if event.kind == EventKind.none() { break }
            needsDraw = true
            running = handleEvent(
                event: event,
                scene: scene,
                mut engine,
                mut pulse,
                mut hoveredID,
                mut pressedID,
                mut triggeredID
            )
            if !running { break }
            event = window.pollEvent()
        }
        if animating || needsDraw {
            let glow: f32 = pulse.step(deltaTime: 0.016)
            let size: Size = window.contentSize()
            scene.setInteraction(hoveredID: hoveredID, pressedID: pressedID, triggeredID: triggeredID)
            let _n1: u32 = renderScene(scene) { calculatorBody(mut engine, mut pulse, glow: glow) }
            if triggeredID != 0 {
                triggeredID = 0
                scene.setInteraction(hoveredID: hoveredID, pressedID: pressedID, triggeredID: 0)
                let _n2: u32 = renderScene(scene) { calculatorBody(mut engine, mut pulse, glow: glow) }
            }
            let _laid: u32 = UISceneEngine.layout(scene, size: size)
            let _drawn: u32 = UISceneEngine.paint(scene, displayList, size: size)
            let _ok: bool = window.present(displayList)
            needsDraw = false
        }
    }
    0
}
