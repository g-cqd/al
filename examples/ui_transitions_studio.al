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
mod examples.ui_transitions_studio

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
    var symTr: SymbolTransition
    var shapeMorph: ShapeMorph
    var colorMorph: ColorMorph
    var reducedMotion: bool

    static fun initState(reducedMotion: bool) -> StudioState {
        let sA: ShapeDescriptor = ShapeDescriptor.circle(Rect(x: 110.0, y: 120.0, width: 120.0, height: 120.0))
        let sB: ShapeDescriptor = ShapeDescriptor.roundedRect(Rect(x: 270.0, y: 120.0, width: 170.0, height: 120.0), radius: 28.0)
        StudioState(
            effect: SymbolEffectKind.magicReplace,
            morphMode: 2,
            toggled: false,
            symTr: SymbolTransition(effect: SymbolEffectKind.magicReplace, reducedMotion: reducedMotion),
            shapeMorph: ShapeMorph(from: sA, to: sB, mode: 2, liquidRadius: 28.0, reducedMotion: reducedMotion),
            colorMorph: ColorMorph(from: 0x0A84_FFCC, to: 0xBF5A_F2CC, reducedMotion: reducedMotion),
            reducedMotion: reducedMotion
        )
    }

    mutating fun trigger() {
        self.toggled = !self.toggled
        let target: f32 = self.toggled ? 1.0 : 0.0
        self.symTr.interrupt(to: target)
        self.shapeMorph.interrupt(to: target)
        self.colorMorph.interrupt(to: target)
    }

    mutating fun setEffect(_ eff: u32) {
        self.effect = eff
        self.toggled = true
        self.symTr = SymbolTransition(effect: eff, reducedMotion: self.reducedMotion)
    }

    mutating fun cycleMorphMode() {
        self.morphMode = (self.morphMode +% 1) % 3
        let sA: ShapeDescriptor = ShapeDescriptor.roundedRect(Rect(x: 110.0, y: 120.0, width: 130.0, height: 120.0), radius: 24.0)
        let sB: ShapeDescriptor = self.morphMode == 1
        ? ShapeDescriptor.diamond(Rect(x: 270.0, y: 120.0, width: 140.0, height: 120.0))
        : ShapeDescriptor.circle(Rect(x: 280.0, y: 120.0, width: 120.0, height: 120.0))
        self.shapeMorph = ShapeMorph(
            from: sA, to: sB, mode: self.morphMode, liquidRadius: 30.0, reducedMotion: self.reducedMotion
        )
    }

    mutating fun step(deltaTime: f32) -> bool {
        var changed: bool = false
        if self.symTr.active {
            let _a: bool = self.symTr.step(deltaTime: deltaTime)
            changed = true
        }
        if self.shapeMorph.active {
            let _b: bool = self.shapeMorph.step(deltaTime: deltaTime)
            changed = true
        }
        if self.colorMorph.active {
            let _c: bool = self.colorMorph.step(deltaTime: deltaTime)
            changed = true
        }
        changed
    }

    fun isAnimating() -> bool {
        self.symTr.active || self.shapeMorph.active || self.colorMorph.active
    }
}

private fun parseStudioSVGs(bell: VectorOutline, bellSlash: VectorOutline, checkDraw: VectorOutline) {
    let _a: bool = SVGImporter.parseString(
        "<svg viewBox=\"0 0 24 24\"><circle id=\"body\" cx=\"12\" cy=\"11\" r=\"7\" fill=\"#0A84FFFF\"/><circle id=\"dot\" cx=\"12\" cy=\"20\" r=\"2\" fill=\"#FFD60AFF\"/></svg>",
        into: bell
    )
    let _b: bool = SVGImporter.parseString(
        "<svg viewBox=\"0 0 24 24\"><rect id=\"body\" x=\"5\" y=\"4\" width=\"14\" height=\"14\" rx=\"4\" fill=\"#5E5CE6FF\"/><path id=\"slash\" d=\"M 4 20 L 20 4\" stroke=\"#FF453AFF\" stroke-width=\"2.6\" fill=\"none\"/></svg>",
        into: bellSlash
    )
    let _c: bool = SVGImporter.parseString(
        "<svg viewBox=\"0 0 24 24\"><path id=\"check\" d=\"M 4 12 L 10 18 L 20 6\" stroke=\"#30D158FF\" stroke-width=\"3\" fill=\"none\"/></svg>",
        into: checkDraw
    )
}

private fun renderFrame(
    _ fb: Framebuffer, _ renderer: SymbolRenderer,
    bell: VectorOutline, bellSlash: VectorOutline, checkDraw: VectorOutline,
    state: StudioState
) {
    fb.clear(0x0D11_1ACC)
    let _sPx: u64 = SymbolRenderer.drawShapeMorph(
        state.shapeMorph, fillRGBA: state.colorMorph.currentRGBA(),
        borderRGBA: 0xFFFF_FF66, borderWidth: 2.0, pad: 36.0, into: fb
    )
    let isDraw: bool = state.effect == SymbolEffectKind.drawOn || state.effect == SymbolEffectKind.drawOff
    let symRect: Rect = Rect(x: 520.0, y: 100.0, width: 160.0, height: 160.0)
    let _vPx: u64 = isDraw
    ? renderer.drawTransition(transition: state.symTr, from: checkDraw, to: checkDraw, destRect: symRect, colorRGBA: 0x30D1_58FF, into: fb)
    : renderer.drawTransition(transition: state.symTr, from: bell, to: bellSlash, destRect: symRect, colorRGBA: 0x0A84_FFFF, into: fb)
}

private fun handleStudioEvent(_ ev: UIEvent, state: inout StudioState, running: inout bool) -> bool {
    if ev.kind == EventKind.windowClosed {
        running = false
        return false
    }
    if ev.kind == EventKind.pointerDown {
        state.trigger()
        return true
    }
    if ev.kind == EventKind.keyDown {
        if ev.keyCode == KeyCode.escape || KeyboardShortcut.quit.matchesAppKit(keyCode: ev.keyCode, flags: ev.modifiers) {
            running = false
            return false
        }
        if ev.keyCode == KeyCode.space {
            state.trigger()
        }
        if ev.keyCode == KeyCode.digit1 {
            state.setEffect(SymbolEffectKind.magicReplace)
        }
        if ev.keyCode == KeyCode.digit2 {
            state.setEffect(SymbolEffectKind.replace)
        }
        if ev.keyCode == KeyCode.digit3 {
            state.setEffect(SymbolEffectKind.drawOn)
        }
        if ev.keyCode == KeyCode.digit4 {
            state.setEffect(SymbolEffectKind.drawOff)
        }
        if ev.keyCode == KeyCode.keyM {
            state.cycleMorphMode()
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
    let win: CPUWindow = CPUWindow.open(title: "Al Transitions Studio (Pure CPU + Liquid Glass)", width: 760.0, height: 380.0, style: style)
    let bell: VectorOutline = VectorOutline(maxPoints: 128, maxContours: 16, maxLayers: 8)
    let bellSlash: VectorOutline = VectorOutline(maxPoints: 128, maxContours: 16, maxLayers: 8)
    let checkDraw: VectorOutline = VectorOutline(maxPoints: 128, maxContours: 16, maxLayers: 8)
    let renderer: SymbolRenderer = SymbolRenderer(maxTileSize: 256)
    let fb: Framebuffer = Framebuffer(width: 760, height: 380)
    defer {
        win.close()
    }
    if !win.isValid() {
        return 1
    }
    parseStudioSVGs(bell: bell, bellSlash: bellSlash, checkDraw: checkDraw)

    var state: StudioState = StudioState.initState(reducedMotion: env.reducedMotion)
    var running: bool = true
    var dirty: bool = true
    let dtStep: f32 = FloatMath.clamp(win.frameInterval() as f32, lower: 0.004, upper: 0.033)

    for running && win.isOpen() limit 3_600_000 {
        let timeout: f64 = state.isAnimating() ? win.frameInterval() : 0.25
        let ev: UIEvent = win.waitEventLive(timeoutSeconds: timeout) { return }
        if handleStudioEvent(ev, inout state, inout running) {
            dirty = true
        }
        if state.step(deltaTime: dtStep) {
            dirty = true
        }
        if dirty {
            renderFrame(fb, renderer, bell: bell, bellSlash: bellSlash, checkDraw: checkDraw, state: state)
            let _ok: bool = win.presentFramebuffer(fb)
            dirty = false
        }
    }
    0
}
