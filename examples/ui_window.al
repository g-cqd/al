/// Live native macOS Metal-rendered `al.std.ui` interactive window.
///
/// Build and run:
///   `al run examples/ui_window.al`
///
/// Features:
/// - 100% pure-`al` AppKit `NSWindow` + `CAMetalLayer` + triple-buffered Metal SDF/Glyph pipeline
/// - Protocol-oriented `RoundedRectangle.fill` with `some ShapeStyle` (`ColorStyle` / `LinearGradientStyle`)
/// - Analytical closed-form `Spring` animation + event-driven Mach runloop wait (0.0% idle CPU when settled)
/// - Live interactive `- 1` / `+ 1` / `RESET` buttons + keyboard (`+`, `-`, `Esc`) + responsive resize
mod examples.ui_window

use al.std.graphics.render.glyph
use al.std.graphics.render.protocols
use al.std.graphics.render.render
use al.std.math.float_math
use al.std.math.geometry
use al.std.ui.core.input
use al.std.ui.motion.animation
use al.std.ui.window.window

pub fun drawButton(
    _ displayList: DisplayList,
    rect: Rect,
    label: Str,
    hovered: bool,
    accent: u32
) {
    let base: u32 = hovered ? accent : 0x2C2C_2EFF
    let shape: FilledShape = RoundedRectangle(radius: 14.0, continuous: true).fill(
        ColorStyle(rgba: base),
        darkMode: true
    )
    let _background: bool = displayList.fillShape(rect, shape)
    let _border: bool = displayList.border(rect, color: hovered ? 0xFFFF_FF66 : 0xFFFF_FF24, radius: 14.0, width: 1.25)
    let _label: f32 = GlyphAtlas.drawText(displayList, label, x: rect.x + 24.0, y: rect.y + 15.0, scale: 2.5, color: 0xFFFF_FFFF)
}

pub fun renderScene(
    _ displayList: DisplayList,
    size: Size,
    counter: i64,
    barFill: f32,
    hoverIndex: i32,
    frame: u64
) {
    let width: f32 = FloatMath.max(size.width, 320.0)
    let height: f32 = FloatMath.max(size.height, 240.0)
    displayList.reset(width: width, height: height)

    let backdrop: FilledShape = RoundedRectangle(radius: 0.0, continuous: false).fill(
        LinearGradientStyle(top: 0x1013_1CFF, bottom: 0x1C20_30FF),
        darkMode: true
    )
    let _bg: bool = displayList.fillShape(Rect(x: 0.0, y: 0.0, width: width, height: height), backdrop)

    let cardW: f32 = FloatMath.min(width - 64.0, 560.0)
    let cardH: f32 = 300.0
    let cardX: f32 = (width - cardW) * 0.5
    let cardY: f32 = (height - cardH) * 0.5
    let card: Rect = Rect(x: cardX, y: cardY, width: cardW, height: cardH)
    let _shadow: bool = displayList.shadow(
        Rect(x: cardX, y: cardY + 10.0, width: cardW, height: cardH),
        color: 0x0000_0088,
        radius: 26.0,
        blur: 22.0
    )
    let cardFill: FilledShape = RoundedRectangle(radius: 26.0, continuous: true).fill(
        LinearGradientStyle(top: 0x2429_3BFF, bottom: 0x1B1F_2EFF),
        darkMode: true
    )
    let _cardFill: bool = displayList.fillShape(card, cardFill)
    let _cardBorder: bool = displayList.border(card, color: 0xFFFF_FF30, radius: 26.0, width: 1.5)

    let _title: f32 = GlyphAtlas.drawText(displayList, "AL STD.UI METAL", x: cardX + 28.0, y: cardY + 28.0, scale: 3.0, color: 0xFFFF_FFFF)
    let _sub: f32 = GlyphAtlas.drawText(displayList, "PURE AL + METAL SDF", x: cardX + 28.0, y: cardY + 62.0, scale: 1.6, color: 0x8E99_B8FF)

    let trackW: f32 = cardW - 56.0
    let track: Rect = Rect(x: cardX + 28.0, y: cardY + 104.0, width: trackW, height: 18.0)
    let _track: bool = displayList.squircle(track, color: 0x1215_20FF, radius: 9.0)
    let fillW: f32 = FloatMath.clamp(barFill, lower: 0.04, upper: 1.0) * trackW
    let _fill: bool = displayList.gradient(
        Rect(x: cardX + 28.0, y: cardY + 104.0, width: fillW, height: 18.0),
        top: 0x38BD_F8FF,
        bottom: 0x0A84_FFFF,
        radius: 9.0
    )

    let _countLabel: f32 = GlyphAtlas.drawText(displayList, "COUNT:", x: cardX + 28.0, y: cardY + 148.0, scale: 2.5, color: 0xA8B3_D1FF)
    let _countValue: f32 = GlyphAtlas.drawInt(displayList, counter, x: cardX + 148.0, y: cardY + 146.0, scale: 3.0, color: 0x38BD_F8FF)

    let buttonY: f32 = cardY + 210.0
    drawButton(displayList, rect: Rect(x: cardX + 28.0, y: buttonY, width: 110.0, height: 48.0), label: "- 1", hovered: hoverIndex == 1, accent: 0xFF45_3AFF)
    drawButton(displayList, rect: Rect(x: cardX + 154.0, y: buttonY, width: 110.0, height: 48.0), label: "+ 1", hovered: hoverIndex == 2, accent: 0x30D1_58FF)
    drawButton(displayList, rect: Rect(x: cardX + 280.0, y: buttonY, width: 148.0, height: 48.0), label: "RESET", hovered: hoverIndex == 3, accent: 0x0A84_FFFF)

    let _footer: f32 = GlyphAtlas.drawText(displayList, "ESC TO CLOSE  FRAME:", x: cardX + 28.0, y: cardY + 274.0, scale: 1.3, color: 0x6B76_96FF)
    let _frameNo: f32 = GlyphAtlas.drawInt(displayList, frame as i64, x: cardX + 190.0, y: cardY + 274.0, scale: 1.3, color: 0x94A3_B8FF)
}

pub fun hitButton(size: Size, x: f32, y: f32) -> i32 {
    let width: f32 = FloatMath.max(size.width, 320.0)
    let height: f32 = FloatMath.max(size.height, 240.0)
    let cardW: f32 = FloatMath.min(width - 64.0, 560.0)
    let cardX: f32 = (width - cardW) * 0.5
    let buttonY: f32 = (height - 300.0) * 0.5 + 210.0
    if Rect(x: cardX + 28.0, y: buttonY, width: 110.0, height: 48.0).contains(x: x, y: y) {
        return 1
    }
    if Rect(x: cardX + 154.0, y: buttonY, width: 110.0, height: 48.0).contains(x: x, y: y) {
        return 2
    }
    if Rect(x: cardX + 280.0, y: buttonY, width: 148.0, height: 48.0).contains(x: x, y: y) {
        return 3
    }
    0
}

pub fun applyCounterAction(action: i32, current: i64) -> i64 {
    if action == 1 && current > 0 {
        return current - 1
    }
    if action == 2 && current < 10 {
        return current + 1
    }
    if action == 3 {
        return 0
    }
    current
}

pub fun eventAction(event: UIEvent, size: Size) -> i32 {
    if event.kind == EventKind.pointerDown {
        return hitButton(size: size, x: event.x, y: event.y)
    }
    if event.kind == EventKind.keyDown {
        if event.keyCode == KeyCode.minus {
            return 1
        }
        if event.keyCode == KeyCode.equal {
            return 2
        }
    }
    0
}

pub fun isCloseEvent(event: UIEvent) -> bool {
    event.kind == EventKind.windowClosed
        || (event.kind == EventKind.keyDown && event.keyCode == KeyCode.escape)
}

pub fun springTargetFor(counter: i64) -> f32 {
    if counter == 0 {
        return 0.04
    }
    (counter as f32) * 0.1
}

pub fun main() -> i32
spec { effects io<window> } {
    let window: NativeWindow = NativeWindow.open(title: "al.std.ui - Pure-al Metal Window", width: 720.0, height: 460.0)
    let displayList: DisplayList = DisplayList(capacity: 512)
    defer {
        displayList.release()
        window.close()
    }
    if !window.isValid() {
        return 1
    }

    var counter: i64 = 4
    var barSpring: Spring = Spring(SpringParameters.response(0.32, dampingFraction: 0.78), from: 0.05, to: 0.4)
    var hoverIndex: i32 = 0
    var frame: u64 = 0
    var running: bool = true
    var needsDraw: bool = true

    for running && window.isOpen() limit 360_000 {
        let animating: bool = !barSpring.isSettled(tolerance: 0.0005)
        var event: UIEvent = window.waitEvent(timeoutSeconds: animating ? 0.008 : 0.25)
        for _ in 0..32 {
            if event.kind == EventKind.none {
                break
            }
            needsDraw = true
            if isCloseEvent(event: event) {
                running = false
                break
            }
            let size: Size = window.contentSize()
            if event.kind == EventKind.pointerMoved {
                hoverIndex = hitButton(size: size, x: event.x, y: event.y)
            } else {
                let next: i64 = applyCounterAction(action: eventAction(event: event, size: size), current: counter)
                if next != counter {
                    counter = next
                    barSpring.retarget(to: springTargetFor(counter: counter))
                }
            }
            event = window.pollEvent()
        }
        if animating || needsDraw {
            let barValue: f32 = barSpring.step(deltaTime: 0.016)
            renderScene(displayList, size: window.contentSize(), counter: counter, barFill: barValue, hoverIndex: hoverIndex, frame: frame)
            let _presented: bool = window.present(displayList)
            frame = frame +% 1
            needsDraw = false
        }
    }
    0
}
