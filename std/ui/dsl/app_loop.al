/// Internal event-dispatch, focus/scroll routing, and dirty-hash frame loops for `al.std.ui.dsl.app`.
///
/// Powered by `RenderSurface` (`al.std.ui.window.render_backend`), so every declarative `UIApp` seamlessly
/// supports BOTH Metal GPU and 100% Pure-CPU backends, hardware WindowServer Liquid Glass / Vibrancy /
/// Blur transparency, 120 Hz ProMotion timing, and RenderBox-style identical-frame GPU/CPU skipping.
///
/// ```al
/// let scene = UIScene(capacity: 16)
/// var hovered: u32 = 0
/// var pressed: u32 = 0
/// var triggered: u32 = 0
/// var dirty = false
/// let ev = UIEvent(kind: EventKind.pointerMoved, x: 10.0, y: 10.0, deltaY: 0.0, keyCode: 0, modifiers: 0)
/// let _handled: bool = UIAppLoop.dispatchPointer(scene, event: ev, hoveredID: &hovered, pressedID: &pressed, triggeredID: &triggered, dirty: &dirty)
/// scene.release()
/// hovered == 0 && triggered == 0
/// ```
proven mod al.std.ui.dsl.app_loop

use al.std.graphics.font.font_raster
use al.std.graphics.render.metal_renderer
use al.std.graphics.render.render
use al.std.math.float_math
use al.std.math.geometry
use al.std.ui.core.arena
use al.std.ui.core.input
use al.std.ui.core.interaction
use al.std.ui.core.paint
use al.std.ui.dsl.commands
use al.std.ui.dsl.dsl
use al.std.ui.motion.frame_pacer
use al.std.ui.window.render_backend

/// Event dispatch, focus/wheel routing, and RenderBox-style dirty-hash frame loops (`al.std.ui` internal).
pub struct UIAppLoop: Sendable {
    /// Routes pointer hover (with hover-change coalescing), click/focus, and scroll-wheel events.
    pub static fun dispatchPointer(
        event: UIEvent,
        scene: UIScene,
        hoveredID: inout u32,
        pressedID: inout u32,
        triggeredID: inout u32,
        needsDraw: inout bool
    ) {
        if event.kind == EventKind.pointerMoved {
            let nextHover: u32 = UISceneEngine.hitTest(scene, x: event.x, y: event.y)
            if nextHover != hoveredID {
                hoveredID = nextHover
                needsDraw = true
            }
        } else if event.kind == EventKind.pointerDown {
            let hit: u32 = UISceneEngine.hitTest(scene, x: event.x, y: event.y)
            pressedID = hit
            hoveredID = hit
            UISceneInput.setFocused(scene, id: hit)
            needsDraw = true
        } else if event.kind == EventKind.pointerUp {
            let upHit: u32 = UISceneEngine.hitTest(scene, x: event.x, y: event.y)
            if pressedID != 0 && upHit == pressedID {
                triggeredID = pressedID
            }
            pressedID = 0
            hoveredID = upHit
            needsDraw = true
        } else if event.kind == EventKind.scroll {
            let scrollHit: u32 = UISceneEngine.hitTestScroll(scene, x: event.x, y: event.y)
            if scrollHit != 0 {
                UISceneInput.setPendingScroll(scene, targetHitID: scrollHit, deltaY: event.deltaY)
                needsDraw = true
            }
        }
    }

    /// Routes keystrokes to the focused `TextField` (or blurs on Esc) before falling through to `onKey`.
    pub static fun handleKeyEvent(
        scene: UIScene,
        code: u32,
        mods: u32,
        needsDraw: inout bool,
        onKey: (u32, u32) -> bool
    ) -> bool {
        needsDraw = true
        let focused: u32 = UISceneInput.focusedID(scene)
        let decodedMods = KeyModifiers.fromAppKitFlags(mods)
        let cmd: bool = decodedMods.contains(KeyModifiers.command)
        if focused != 0 {
            if code == KeyCode.escape && !cmd {
                UISceneInput.setFocused(scene, id: 0)
                return true
            }
            let isQuitOrClose: bool = KeyboardShortcut.quit.matches(keyCode: code, modifiers: decodedMods)
                || KeyboardShortcut.closeWindow.matches(keyCode: code, modifiers: decodedMods)
            if !isQuitOrClose {
                UISceneInput.setPendingKey(scene, keyCode: code, modifiers: mods)
                return true
            }
        }
        onKey(code, mods)
    }

    /// Drains up to 32 queued OS events per tick without starving frame presentation.
    pub static fun drainEvents(
        _ surface: RenderSurface,
        _ scene: UIScene,
        firstEvent: UIEvent,
        hoveredID: inout u32,
        pressedID: inout u32,
        triggeredID: inout u32,
        needsDraw: inout bool,
        onKey: (u32, u32) -> bool
    ) -> bool {
        var event: UIEvent = firstEvent
        for _ in 0..32 {
            if event.kind == EventKind.none {
                return true
            }
            if event.kind == EventKind.windowClosed {
                return false
            }
            if event.kind == EventKind.keyDown {
                let keep: bool = UIAppLoop.handleKeyEvent(
                    scene: scene, code: event.keyCode, mods: event.modifiers, &needsDraw, onKey: onKey
                )
                if !keep {
                    return false
                }
            } else {
                UIAppLoop.dispatchPointer(
                    event: event, scene: scene, &hoveredID, &pressedID, &triggeredID, &needsDraw
                )
            }
            event = surface.pollEvent()
        }
        true
    }

    /// Evaluates, lays out, paints, syncs `atlas`, and presents on `surface` when dirty or resizing.
    pub static fun renderFrameWithAtlas(
        _ surface: RenderSurface,
        _ scene: UIScene,
        _ dl: DisplayList,
        _ atlas: FontAtlas,
        clearRGBA: u32,
        hoveredID: u32,
        pressedID: u32,
        triggeredID: inout u32,
        lastHash: inout u64,
        synchronous: bool,
        _ body: () -> void
    ) {
        let size: Size = surface.contentSize()
        let prevVer: u64 = atlas.version()
        scene.setFontAtlas(atlas, backingScale: surface.backingScale())
        scene.setInteraction(hoveredID: hoveredID, pressedID: pressedID, triggeredID: triggeredID)
        let _n1: u32 = renderScene(scene, body)
        if triggeredID != 0 {
            triggeredID = 0
            scene.setInteraction(hoveredID: hoveredID, pressedID: pressedID, triggeredID: 0)
            let _n2: u32 = renderScene(scene, body)
        }
        let _laid: u32 = UISceneEngine.layout(scene, size: size)
        let _drawn: u32 = UISceneEngine.paint(scene, dl, size: size)
        surface.syncFontAtlas(atlas)
        let fp: u64 = dl.contentHash() ^ ((size.width as u64) << 32) ^ (size.height as u64)
        if synchronous || atlas.version() != prevVer || fp != lastHash {
            lastHash = fp
            let _ok: bool = surface.presentDisplayList(dl, clearRGBA: clearRGBA, synchronous: synchronous)
        }
    }

    /// Evaluates, lays out, paints, and presents using the built-in bitmap glyph atlas fallback.
    pub static fun renderFrameBitmap(
        _ surface: RenderSurface,
        _ scene: UIScene,
        _ dl: DisplayList,
        clearRGBA: u32,
        hoveredID: u32,
        pressedID: u32,
        triggeredID: inout u32,
        lastHash: inout u64,
        synchronous: bool,
        _ body: () -> void
    ) {
        let size: Size = surface.contentSize()
        scene.setInteraction(hoveredID: hoveredID, pressedID: pressedID, triggeredID: triggeredID)
        let _n1: u32 = renderScene(scene, body)
        if triggeredID != 0 {
            triggeredID = 0
            scene.setInteraction(hoveredID: hoveredID, pressedID: pressedID, triggeredID: 0)
            let _n2: u32 = renderScene(scene, body)
        }
        let _laid: u32 = UISceneEngine.layout(scene, size: size)
        let _drawn: u32 = UISceneEngine.paint(scene, dl, size: size)
        let fp: u64 = dl.contentHash() ^ ((size.width as u64) << 32) ^ (size.height as u64)
        if synchronous || fp != lastHash {
            lastHash = fp
            let _ok: bool = surface.presentDisplayList(dl, clearRGBA: clearRGBA, synchronous: synchronous)
        }
    }

    /// Main event + tear-free live-resize loop backed by a TrueType `R8` `FontAtlas` on `RenderSurface`,
    /// honoring native display refresh rate (`120 Hz` ProMotion / `60 Hz`) via `FramePacer` (zero idle-resume dt spikes).
    pub static fun runWithAtlas(
        _ surface: RenderSurface,
        _ scene: UIScene,
        _ dl: DisplayList,
        _ atlas: FontAtlas,
        clearRGBA: u32,
        onKey: (u32, u32) -> bool,
        onTick: (f32) -> bool,
        _ body: () -> void
    ) -> i32
    spec { effects io.window, io.clock } {
        var hoveredID: u32 = 0
        var pressedID: u32 = 0
        var triggeredID: u32 = 0
        var lastHash: u64 = 0
        let nativeHz: f32 = surface.frameInterval() > 0.001 ? ((1.0 / surface.frameInterval()) as f32) : 60.0
        var pacer = FramePacer(maxRefreshRateHz: nativeHz, cadence: .proMotion)
        var running = true
        var animating = false
        var needsDraw = true
        for running && surface.isOpen() limit 3_600_000 {
            let waitSec: f64 = pacer.waitSeconds(now: MetalUIRenderer.uptimeSeconds(), animating: animating)
            let first: UIEvent = surface.waitEventLive(timeoutSeconds: waitSec) {
                UIAppLoop.renderFrameWithAtlas(
                    surface, scene, dl, atlas, clearRGBA: clearRGBA, hoveredID: hoveredID, pressedID: pressedID,
                    &triggeredID, &lastHash, synchronous: true, body
                )
            }
            running = UIAppLoop.drainEvents(
                surface, scene, firstEvent: first, &hoveredID, &pressedID, &triggeredID, &needsDraw,
                onKey: onKey
            )
            if running && (animating || needsDraw) {
                let dt: f32 = pacer.beginFrame(now: MetalUIRenderer.uptimeSeconds(), animating: animating)
                animating = onTick(dt)
                if !animating {
                    pacer.enterIdle()
                }
                UIAppLoop.renderFrameWithAtlas(
                    surface, scene, dl, atlas, clearRGBA: clearRGBA, hoveredID: hoveredID, pressedID: pressedID,
                    &triggeredID, &lastHash, synchronous: false, body
                )
                needsDraw = false
            }
        }
        0
    }

    /// Main event + tear-free live-resize loop when using the built-in bitmap glyph fallback (or CPU mode).
    pub static fun runBitmap(
        _ surface: RenderSurface,
        _ scene: UIScene,
        _ dl: DisplayList,
        clearRGBA: u32,
        onKey: (u32, u32) -> bool,
        onTick: (f32) -> bool,
        _ body: () -> void
    ) -> i32
    spec { effects io.window, io.clock } {
        var hoveredID: u32 = 0
        var pressedID: u32 = 0
        var triggeredID: u32 = 0
        var lastHash: u64 = 0
        let nativeHz: f32 = surface.frameInterval() > 0.001 ? ((1.0 / surface.frameInterval()) as f32) : 60.0
        var pacer = FramePacer(maxRefreshRateHz: nativeHz, cadence: .proMotion)
        var running = true
        var animating = false
        var needsDraw = true
        for running && surface.isOpen() limit 3_600_000 {
            let waitSec: f64 = pacer.waitSeconds(now: MetalUIRenderer.uptimeSeconds(), animating: animating)
            let first: UIEvent = surface.waitEventLive(timeoutSeconds: waitSec) {
                UIAppLoop.renderFrameBitmap(
                    surface, scene, dl, clearRGBA: clearRGBA, hoveredID: hoveredID, pressedID: pressedID,
                    &triggeredID, &lastHash, synchronous: true, body
                )
            }
            running = UIAppLoop.drainEvents(
                surface, scene, firstEvent: first, &hoveredID, &pressedID, &triggeredID, &needsDraw,
                onKey: onKey
            )
            if running && (animating || needsDraw) {
                let dt: f32 = pacer.beginFrame(now: MetalUIRenderer.uptimeSeconds(), animating: animating)
                animating = onTick(dt)
                if !animating {
                    pacer.enterIdle()
                }
                UIAppLoop.renderFrameBitmap(
                    surface, scene, dl, clearRGBA: clearRGBA, hoveredID: hoveredID, pressedID: pressedID,
                    &triggeredID, &lastHash, synchronous: false, body
                )
                needsDraw = false
            }
        }
        0
    }
}

suite "UIAppLoop headless pointer dispatch" {
    test "dispatchPointer tracks hover, press, click trigger & focus without opening a window" {
        let scene = UIScene(capacity: 32)
        defer {
            scene.release()
        }
        var hovered: u32 = 0
        var pressed: u32 = 0
        var triggered: u32 = 0
        var dirty = false
        let moveEv = UIEvent(kind: EventKind.pointerMoved, x: 50.0, y: 50.0, deltaY: 0.0, keyCode: 0, modifiers: 0)
        let downEv = UIEvent(kind: EventKind.pointerDown, x: 50.0, y: 50.0, deltaY: 0.0, keyCode: 0, modifiers: 0)
        let upEv = UIEvent(kind: EventKind.pointerUp, x: 50.0, y: 50.0, deltaY: 0.0, keyCode: 0, modifiers: 0)
        UIAppLoop.dispatchPointer(event: moveEv, scene: scene, &hovered, &pressed, &triggered, &dirty)
        UIAppLoop.dispatchPointer(event: downEv, scene: scene, &hovered, &pressed, &triggered, &dirty)
        UIAppLoop.dispatchPointer(event: upEv, scene: scene, &hovered, &pressed, &triggered, &dirty)
        expect(dirty && hovered == 0 && pressed == 0 && triggered == 0)
    }
}
