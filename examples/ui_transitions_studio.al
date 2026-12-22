/// Interactive Pure-CPU Symbol & Shape Transitions Studio (`examples/ui_transitions_studio.al`) —
/// ZERO Metal linked! Demonstrates live `MagicReplace`, `Replace`, `DrawOn`, `DrawOff`, and
/// `ShapeMorph` (`smoothMin` liquid merge/split + cross-family SDF blend) rendered via `SymbolRenderer`
/// onto a macOS 26 Liquid Glass `CPUWindow`, settling automatically to `0.0%` CPU at rest.
///
/// Controls:
///   Space / Click  — Trigger or mid-flight interrupt transitions (velocity-preserving!)
///   1 / 2 / 3 / 4  — Switch Symbol effect (`MagicReplace` / `Replace` / `DrawOn` / `DrawOff`)
///   M              — Cycle `ShapeMorph` mode (Parametric / Field Blend / Liquid `smoothMin`)
///   Esc            — Quit cleanly
proven mod examples.ui_transitions_studio

use al.std.graphics.render.raster
use al.std.graphics.render.window_style
use al.std.graphics.vector.svg
use al.std.graphics.vector.vector_outline
use al.std.math.float_math
use al.std.math.geometry
use al.std.ui.core.input
use al.std.ui.dsl.commands
use al.std.ui.dsl.environment
use al.std.ui.dsl.kit_bridge
use al.std.ui.motion.color_transition
use al.std.ui.motion.symbol_renderer
use al.std.ui.motion.symbol_transition
use al.std.ui.motion.transition_shape
use al.std.ui.window.cpu_window
use al.std.ui.window.platform_kit

private struct StudioState {
    var effect: u32
    var morphMode: u32
    var toggled: bool
    var reducedMotion: bool
}

private fun makeInitialShapeMorph(reducedMotion: bool) -> ShapeMorph {
    let sA = ShapeDescriptor.circle(Rect(x: 110.0, y: 120.0, width: 120.0, height: 120.0))
    let sB = ShapeDescriptor.roundedRect(Rect(x: 270.0, y: 120.0, width: 170.0, height: 120.0), radius: 28.0)
    ShapeMorph(from: sA, to: sB, mode: 2, liquidRadius: 28.0, reducedMotion: reducedMotion)
}

private fun triggerTransitions(
    state: inout StudioState,
    symTr: inout SymbolTransition,
    shapeMorph: inout ShapeMorph,
    colorMorph: inout ColorMorph
) {
    state.toggled = !state.toggled
    let target: f32 = state.toggled ? 1.0 : 0.0
    symTr.interrupt(to: target)
    shapeMorph.interrupt(to: target)
    colorMorph.interrupt(to: target)
}

private fun cycleMorphMode(state: inout StudioState, shapeMorph: inout ShapeMorph) {
    state.morphMode = (state.morphMode +% 1) % 3
    let sA = ShapeDescriptor.roundedRect(Rect(x: 110.0, y: 120.0, width: 130.0, height: 120.0), radius: 24.0)
    let sB: ShapeDescriptor = state.morphMode == 1
    ? ShapeDescriptor.diamond(Rect(x: 270.0, y: 120.0, width: 140.0, height: 120.0))
    : ShapeDescriptor.circle(Rect(x: 280.0, y: 120.0, width: 120.0, height: 120.0))
    shapeMorph = ShapeMorph(
        from: sA, to: sB, mode: state.morphMode, liquidRadius: 30.0, reducedMotion: state.reducedMotion
    )
}

private fun stepTransitions(
    symTr: inout SymbolTransition,
    shapeMorph: inout ShapeMorph,
    colorMorph: inout ColorMorph,
    deltaTime: f32
) -> bool {
    var changed = false
    if symTr.active {
        let _a: bool = symTr.step(deltaTime: deltaTime)
        changed = true
    }
    if shapeMorph.active {
        let _b: bool = shapeMorph.step(deltaTime: deltaTime)
        changed = true
    }
    if colorMorph.active {
        let _c: bool = colorMorph.step(deltaTime: deltaTime)
        changed = true
    }
    changed
}

private fun parseStudioSVGs(bell: VectorOutline, bellSlash: VectorOutline, checkDraw: VectorOutline) {
    let _a: bool = SVGImporter.parseString(
        ##"<svg viewBox="0 0 24 24"><circle id="body" cx="12" cy="11" r="7" fill="#0A84FFFF"/><circle id="dot" cx="12" cy="20" r="2" fill="#FFD60AFF"/></svg>"##,
        into: bell
    )
    let _b: bool = SVGImporter.parseString(
        ##"<svg viewBox="0 0 24 24"><rect id="body" x="5" y="4" width="14" height="14" rx="4" fill="#5E5CE6FF"/><path id="slash" d="M 4 20 L 20 4" stroke="#FF453AFF" stroke-width="2.6" fill="none"/></svg>"##,
        into: bellSlash
    )
    let _c: bool = SVGImporter.parseString(
        ##"<svg viewBox="0 0 24 24"><path id="check" d="M 4 12 L 10 18 L 20 6" stroke="#30D158FF" stroke-width="3" fill="none"/></svg>"##,
        into: checkDraw
    )
}

private fun renderFrame(
    _ fb: Framebuffer, _ renderer: SymbolRenderer,
    bell: VectorOutline, bellSlash: VectorOutline, checkDraw: VectorOutline,
    effect: u32, symTr: SymbolTransition, shapeMorph: ShapeMorph, colorMorph: ColorMorph
) {
    fb.clear(0x0D11_1ACC)
    let _sPx: u64 = SymbolRenderer.drawShapeMorph(
        shapeMorph, fillRGBA: colorMorph.currentRGBA(),
        borderRGBA: 0xFFFF_FF66, borderWidth: 2.0, pad: 36.0, into: fb
    )
    let isDraw: bool = effect == SymbolEffectKind.drawOn || effect == SymbolEffectKind.drawOff
    let symRect = Rect(x: 520.0, y: 100.0, width: 160.0, height: 160.0)
    let _vPx: u64 = isDraw
    ? renderer.drawTransition(transition: symTr, from: checkDraw, to: checkDraw, destRect: symRect, colorRGBA: 0x30D1_58FF, into: fb)
    : renderer.drawTransition(transition: symTr, from: bell, to: bellSlash, destRect: symRect, colorRGBA: 0x0A84_FFFF, into: fb)
}

private fun handleStudioEvent(
    _ ev: UIEvent,
    state: inout StudioState,
    symTr: inout SymbolTransition,
    shapeMorph: inout ShapeMorph,
    colorMorph: inout ColorMorph,
    running: inout bool
) -> bool {
    if ev.kind == EventKind.windowClosed {
        running = false
        return false
    }
    if ev.kind == EventKind.pointerDown {
        triggerTransitions(&state, &symTr, &shapeMorph, &colorMorph)
        return true
    }
    if ev.kind == EventKind.keyDown {
        if ev.keyCode == KeyCode.escape || KeyboardShortcut.quit.matchesAppKit(keyCode: ev.keyCode, flags: ev.modifiers) {
            running = false
            return false
        }
        if ev.keyCode == KeyCode.space {
            triggerTransitions(&state, &symTr, &shapeMorph, &colorMorph)
        }
        if ev.keyCode == KeyCode.digit1 {
            state.effect = SymbolEffectKind.magicReplace
            state.toggled = true
            symTr = SymbolTransition(effect: state.effect, reducedMotion: state.reducedMotion)
        }
        if ev.keyCode == KeyCode.digit2 {
            state.effect = SymbolEffectKind.replace
            state.toggled = true
            symTr = SymbolTransition(effect: state.effect, reducedMotion: state.reducedMotion)
        }
        if ev.keyCode == KeyCode.digit3 {
            state.effect = SymbolEffectKind.drawOn
            state.toggled = true
            symTr = SymbolTransition(effect: state.effect, reducedMotion: state.reducedMotion)
        }
        if ev.keyCode == KeyCode.digit4 {
            state.effect = SymbolEffectKind.drawOff
            state.toggled = true
            symTr = SymbolTransition(effect: state.effect, reducedMotion: state.reducedMotion)
        }
        if ev.keyCode == KeyCode.keyM {
            cycleMorphMode(&state, &shapeMorph)
        }
        return true
    }
    false
}

/// Launches the live Pure-CPU Symbol & Shape Transitions Studio window.
pub fun main() -> i32
spec { effects io<window> } {
    let env: UIEnvironment = NativeKit.readEnvironment(colorScheme: .dark)
    let style: WindowStyle = PlatformKit.windowStyleFromGlass(env.effectiveGlass(.regular), tintRGBA: 0x1014_2240)
    let win = CPUWindow.open(title: "Al Transitions Studio (Pure CPU + Liquid Glass)", width: 760.0, height: 380.0, style: style)
    let bell = VectorOutline(maxPoints: 128, maxContours: 16, maxLayers: 8)
    let bellSlash = VectorOutline(maxPoints: 128, maxContours: 16, maxLayers: 8)
    let checkDraw = VectorOutline(maxPoints: 128, maxContours: 16, maxLayers: 8)
    let renderer = SymbolRenderer(maxTileSize: 256)
    let fb = Framebuffer(width: 760, height: 380)
    defer {
        win.close()
    }
    if !win.isValid() {
        return 1
    }
    parseStudioSVGs(bell: bell, bellSlash: bellSlash, checkDraw: checkDraw)

    var state = StudioState(effect: SymbolEffectKind.magicReplace, morphMode: 2, toggled: false, reducedMotion: env.reducedMotion)
    var symTr = SymbolTransition(effect: SymbolEffectKind.magicReplace, reducedMotion: env.reducedMotion)
    var shapeMorph: ShapeMorph = makeInitialShapeMorph(reducedMotion: env.reducedMotion)
    var colorMorph = ColorMorph(from: 0x0A84_FFCC, to: 0xBF5A_F2CC, reducedMotion: env.reducedMotion)
    var running = true
    var dirty = true
    let dtStep: f32 = FloatMath.clamp(win.frameInterval() as f32, lower: 0.004, upper: 0.033)

    for running && win.isOpen() limit 3_600_000 {
        let animating: bool = symTr.active || shapeMorph.active || colorMorph.active
        let timeout: f64 = animating ? win.frameInterval() : 0.25
        let ev: UIEvent = win.waitEventLive(timeoutSeconds: timeout) { return }
        if handleStudioEvent(ev, &state, &symTr, &shapeMorph, &colorMorph, &running) {
            dirty = true
        }
        if stepTransitions(&symTr, &shapeMorph, &colorMorph, deltaTime: dtStep) {
            dirty = true
        }
        if dirty {
            renderFrame(
                fb, renderer, bell: bell, bellSlash: bellSlash, checkDraw: checkDraw,
                effect: state.effect, symTr: symTr, shapeMorph: shapeMorph, colorMorph: colorMorph
            )
            let _ok: bool = win.presentFramebuffer(fb)
            dirty = false
        }
    }
    0
}
