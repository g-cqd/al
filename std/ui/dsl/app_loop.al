/// Internal event-dispatch, focus/scroll routing, live `UIContext`/`TitlebarSafeArea` sync, and
/// `dirtyLayout` vs `dirtyPaint` frame loops for `al.std.ui.dsl.app` (`BSOTA-53 W69-B`).
///
/// ```al
/// let scene = UIScene(capacity: 16)
/// var hovered: u32 = 0
/// var pressed: u32 = 0
/// var triggered: u32 = 0
/// var dirty = false
/// let ev = UIEvent(kind: EventKind.pointerMoved, x: 10.0, y: 10.0, deltaY: 0.0, keyCode: 0, modifiers: 0)
/// UIAppLoop.dispatchPointer(event: ev, scene: scene, &hovered, &pressed, &triggered, &dirty)
/// scene.release()
/// hovered == 0 && triggered == 0
/// ```
proven mod al.std.ui.dsl.app_loop

use al.std.graphics.font.font_raster
use al.std.graphics.render.metal_renderer
use al.std.graphics.render.render
use al.std.math.geometry
use al.std.platform.objc.objc_object
use al.std.platform.objc.objc_runtime
use al.std.ui.core.arena
use al.std.ui.core.input
use al.std.ui.core.interaction
use al.std.ui.core.paint
use al.std.ui.dsl.commands
use al.std.ui.dsl.dsl
use al.std.ui.dsl.environment
use al.std.ui.dsl.ui_builder
use al.std.ui.motion.frame_pacer
use al.std.ui.window.render_backend
use al.std.ui.window.titlebar_probe
use al.std.ui.window.window_backdrop

/// Event dispatch, focus/wheel routing, live `TitlebarSafeArea` sync, and `dirtyLayout` vs `dirtyPaint` frame loops.
pub struct UIAppLoop: Sendable {
    private static fun probeLiveTitlebarSafeArea() -> TitlebarSafeArea {
        switch Target.os {
            case .macOS {
                let _pool: AutoreleaseScope = unsafe { AutoreleaseScope.push() }
                let app: ObjCObject = unsafe { ObjCRuntime.lookupClass("NSApplication", image: .appKit).send0("sharedApplication") }
                if app.isNull { return TitlebarSafeArea.standard(isMacOS26: WindowBackdropHost.hasNativeLiquidGlass()) }
                let keyWin: ObjCObject = unsafe { app.send0("keyWindow") }
                let win: ObjCObject = keyWin.isValid ? keyWin : unsafe { app.send0("mainWindow") }
                win.isValid ? TitlebarProbe.measure(nsWindow: unsafe { win.rawAddress }) : TitlebarSafeArea.standard(isMacOS26: WindowBackdropHost.hasNativeLiquidGlass())
            }
            default { TitlebarSafeArea.standard(isMacOS26: false) }
        }
    }

    private static fun buildLiveContext(size: Size, scale: f32) -> UIContext {
        let cur: UIContext = UIContext.current()
        let sa: TitlebarSafeArea = UIAppLoop.probeLiveTitlebarSafeArea()
        let reduceTr: bool = WindowBackdropHost.isReduceTransparencyEnabled()
        let env: UIEnvironment = cur.env
            .withDisplay(scale: scale, refreshRateHz: cur.env.refreshRateHz)
            .withAccessibility(
                reducedMotion: cur.env.reducedMotion, reduceTransparency: reduceTr,
                increaseContrast: cur.env.increaseContrast, differentiateWithoutColor: cur.env.differentiateWithoutColor
            )
            .withTitlebarSafeArea(sa)
        UIContext.fromEnvironment(env, windowSize: size, hasLiquidGlass: WindowBackdropHost.hasNativeLiquidGlass())
    }

    /// Routes pointer hover (sets `dirtyPaint` ONLY, skipping layout!), click/focus, and scroll-wheel (`dirtyLayout`).
    pub static fun dispatchPointerSplit(
        event: UIEvent, scene: UIScene,
        hoveredID: inout u32, pressedID: inout u32, triggeredID: inout u32,
        dirtyLayout: inout bool, dirtyPaint: inout bool
    ) {
        if event.kind == EventKind.pointerMoved {
            let nextHover: u32 = UISceneEngine.hitTest(scene, x: event.x, y: event.y)
            if nextHover != hoveredID {
                hoveredID = nextHover
                dirtyPaint = true
            }
        } else if event.kind == EventKind.pointerDown {
            let hit: u32 = UISceneEngine.hitTest(scene, x: event.x, y: event.y)
            pressedID = hit
            hoveredID = hit
            UISceneInput.setFocused(scene, id: hit)
            dirtyPaint = true
        } else if event.kind == EventKind.pointerUp {
            let upHit: u32 = UISceneEngine.hitTest(scene, x: event.x, y: event.y)
            if pressedID != 0 && upHit == pressedID {
                triggeredID = pressedID
                dirtyLayout = true
            }
            pressedID = 0
            hoveredID = upHit
            dirtyPaint = true
        } else if event.kind == EventKind.scroll {
            let scrollHit: u32 = UISceneEngine.hitTestScroll(scene, x: event.x, y: event.y)
            if scrollHit != 0 {
                UISceneInput.setPendingScroll(scene, targetHitID: scrollHit, deltaY: event.deltaY)
                dirtyLayout = true
                dirtyPaint = true
            }
        }
    }

    /// Backward-compatible pointer dispatch setting unified `needsDraw`.
    pub static fun dispatchPointer(
        event: UIEvent, scene: UIScene,
        hoveredID: inout u32, pressedID: inout u32, triggeredID: inout u32, needsDraw: inout bool
    ) {
        var dl = false
        var dp = false
        UIAppLoop.dispatchPointerSplit(event: event, scene: scene, &hoveredID, &pressedID, &triggeredID, &dl, &dp)
        if dl || dp { needsDraw = true }
    }

    /// Routes keystrokes to the focused `TextField` (or blurs on Esc) before falling through to `onKey`.
    pub static fun handleKeyEvent(
        scene: UIScene, code: u32, mods: u32, needsDraw: inout bool, onKey: (u32, u32) -> bool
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

    /// Drains up to 32 queued OS events per tick, tracking `dirtyLayout` vs `dirtyPaint` separately.
    pub static fun drainEventsSplit(
        _ surface: RenderSurface, _ scene: UIScene, firstEvent: UIEvent,
        hoveredID: inout u32, pressedID: inout u32, triggeredID: inout u32,
        dirtyLayout: inout bool, dirtyPaint: inout bool, onKey: (u32, u32) -> bool
    ) -> bool {
        var event: UIEvent = firstEvent
        for _ in 0..32 {
            if event.kind == EventKind.none { return true }
            if event.kind == EventKind.windowClosed { return false }
            if event.kind == EventKind.keyDown {
                var keyDraw = false
                let keep: bool = UIAppLoop.handleKeyEvent(scene: scene, code: event.keyCode, mods: event.modifiers, &keyDraw, onKey: onKey)
                if keyDraw { dirtyLayout = true
                    dirtyPaint = true }
                if !keep { return false }
            } else {
                UIAppLoop.dispatchPointerSplit(event: event, scene: scene, &hoveredID, &pressedID, &triggeredID, &dirtyLayout, &dirtyPaint)
            }
            event = surface.pollEvent()
        }
        true
    }

    /// Backward-compatible event drain setting unified `needsDraw`.
    pub static fun drainEvents(
        _ surface: RenderSurface, _ scene: UIScene, firstEvent: UIEvent,
        hoveredID: inout u32, pressedID: inout u32, triggeredID: inout u32, needsDraw: inout bool,
        onKey: (u32, u32) -> bool
    ) -> bool {
        var dl = false
        var dp = false
        let keep: bool = UIAppLoop.drainEventsSplit(surface, scene, firstEvent: firstEvent, &hoveredID, &pressedID, &triggeredID, &dl, &dp, onKey: onKey)
        if dl || dp { needsDraw = true }
        keep
    }

    private static fun renderAndLayoutIfNeeded(
        _ scene: UIScene, size: Size, hoveredID: u32, pressedID: u32, triggeredID: inout u32,
        dirtyLayout: bool, _ ctx: UIContext, _ body: () -> void
    ) {
        scene.setInteraction(hoveredID: hoveredID, pressedID: pressedID, triggeredID: triggeredID)
        if !dirtyLayout && triggeredID == 0 && scene.nodeCount() > 0 { return }
        let _n1: u32 = UIContext.renderSceneWithContext(scene, ctx, body)
        if triggeredID != 0 {
            triggeredID = 0
            scene.setInteraction(hoveredID: hoveredID, pressedID: pressedID, triggeredID: 0)
            let _n2: u32 = UIContext.renderSceneWithContext(scene, ctx, body)
        }
        let _laid: u32 = UISceneEngine.layout(scene, size: size)
    }

    /// Evaluates/lays out (skipping layout on hover-only `dirtyPaint` frames!), paints, syncs `atlas`, and presents.
    pub static fun renderFrameWithAtlas(
        _ surface: RenderSurface, _ scene: UIScene, _ dl: DisplayList, _ atlas: FontAtlas,
        clearRGBA: u32, hoveredID: u32, pressedID: u32, triggeredID: inout u32, lastHash: inout u64,
        synchronous: bool, _ body: () -> void, dirtyLayout: bool = true
    ) {
        let size: Size = surface.contentSize
        let prevVer: u64 = atlas.version()
        atlas.beginFrame()
        scene.setFontAtlas(atlas, backingScale: surface.backingScale)
        let ctx: UIContext = UIAppLoop.buildLiveContext(size: size, scale: surface.backingScale)
        let needL: bool = dirtyLayout || synchronous || triggeredID != 0 || scene.nodeCount() == 0
        UIAppLoop.renderAndLayoutIfNeeded(scene, size: size, hoveredID: hoveredID, pressedID: pressedID, &triggeredID, dirtyLayout: needL, ctx, body)
        let _drawn: u32 = UISceneEngine.paint(scene, dl, size: size)
        surface.syncFontAtlas(atlas)
        let fp: u64 = dl.contentHash() ^ ((size.width as u64) << 32) ^ (size.height as u64)
        if synchronous || atlas.version() != prevVer || fp != lastHash {
            lastHash = fp
            let _ok: bool = surface.presentDisplayList(dl, clearRGBA: clearRGBA, synchronous: synchronous)
        }
    }

    /// Evaluates/lays out (skipping layout on hover-only frames!), paints, and presents using bitmap fallback.
    pub static fun renderFrameBitmap(
        _ surface: RenderSurface, _ scene: UIScene, _ dl: DisplayList,
        clearRGBA: u32, hoveredID: u32, pressedID: u32, triggeredID: inout u32, lastHash: inout u64,
        synchronous: bool, _ body: () -> void, dirtyLayout: bool = true
    ) {
        let size: Size = surface.contentSize
        let ctx: UIContext = UIAppLoop.buildLiveContext(size: size, scale: surface.backingScale)
        let needL: bool = dirtyLayout || synchronous || triggeredID != 0 || scene.nodeCount() == 0
        UIAppLoop.renderAndLayoutIfNeeded(scene, size: size, hoveredID: hoveredID, pressedID: pressedID, &triggeredID, dirtyLayout: needL, ctx, body)
        let _drawn: u32 = UISceneEngine.paint(scene, dl, size: size)
        let fp: u64 = dl.contentHash() ^ ((size.width as u64) << 32) ^ (size.height as u64)
        if synchronous || fp != lastHash {
            lastHash = fp
            let _ok: bool = surface.presentDisplayList(dl, clearRGBA: clearRGBA, synchronous: synchronous)
        }
    }

    /// Main event + tear-free live-resize loop backed by dual-slot `FontAtlas`, `TitlebarSafeArea`, and `dirtyLayout`/`dirtyPaint` split.
    pub static fun runWithAtlas(
        _ surface: RenderSurface, _ scene: UIScene, _ dl: DisplayList, _ atlas: FontAtlas,
        clearRGBA: u32, onKey: (u32, u32) -> bool, onTick: (f32) -> bool, _ body: () -> void
    ) -> i32
    spec { effects io.window, io.clock } {
        var hoveredID: u32 = 0
        var pressedID: u32 = 0
        var triggeredID: u32 = 0
        var lastHash: u64 = 0
        let nativeHz: f32 = surface.frameInterval > 0.001 ? ((1.0 / surface.frameInterval) as f32) : 60.0
        var pacer = FramePacer(maxRefreshRateHz: nativeHz, cadence: .proMotion)
        var running = true
        var animating = false
        var dirtyLayout = true
        var dirtyPaint = true
        var lastW: f32 = 0.0
        var lastH: f32 = 0.0
        while running && surface.isOpen limit 3_600_000 {
            let waitSec: f64 = pacer.waitSeconds(now: MetalUIRenderer.uptimeSeconds(), animating: animating)
            let first: UIEvent = surface.waitEventLive(timeoutSeconds: waitSec) {
                UIAppLoop.renderFrameWithAtlas(surface, scene, dl, atlas, clearRGBA: clearRGBA, hoveredID: hoveredID, pressedID: pressedID, &triggeredID, &lastHash, synchronous: true, body, dirtyLayout: true)
            }
            running = UIAppLoop.drainEventsSplit(surface, scene, firstEvent: first, &hoveredID, &pressedID, &triggeredID, &dirtyLayout, &dirtyPaint, onKey: onKey)
            let sz: Size = surface.contentSize
            if sz.width != lastW || sz.height != lastH { lastW = sz.width
                lastH = sz.height
                dirtyLayout = true
                dirtyPaint = true }
            if running && (animating || dirtyLayout || dirtyPaint) {
                let dt: f32 = pacer.beginFrame(now: MetalUIRenderer.uptimeSeconds(), animating: animating)
                animating = onTick(dt)
                if animating { dirtyLayout = true } else { pacer.enterIdle() }
                UIAppLoop.renderFrameWithAtlas(surface, scene, dl, atlas, clearRGBA: clearRGBA, hoveredID: hoveredID, pressedID: pressedID, &triggeredID, &lastHash, synchronous: false, body, dirtyLayout: dirtyLayout)
                dirtyLayout = false
                dirtyPaint = false
            }
        }
        0
    }

    /// Main event + tear-free live-resize loop when using the built-in bitmap glyph fallback (or CPU mode).
    pub static fun runBitmap(
        _ surface: RenderSurface, _ scene: UIScene, _ dl: DisplayList,
        clearRGBA: u32, onKey: (u32, u32) -> bool, onTick: (f32) -> bool, _ body: () -> void
    ) -> i32
    spec { effects io.window, io.clock } {
        var hoveredID: u32 = 0
        var pressedID: u32 = 0
        var triggeredID: u32 = 0
        var lastHash: u64 = 0
        let nativeHz: f32 = surface.frameInterval > 0.001 ? ((1.0 / surface.frameInterval) as f32) : 60.0
        var pacer = FramePacer(maxRefreshRateHz: nativeHz, cadence: .proMotion)
        var running = true
        var animating = false
        var dirtyLayout = true
        var dirtyPaint = true
        var lastW: f32 = 0.0
        var lastH: f32 = 0.0
        while running && surface.isOpen limit 3_600_000 {
            let waitSec: f64 = pacer.waitSeconds(now: MetalUIRenderer.uptimeSeconds(), animating: animating)
            let first: UIEvent = surface.waitEventLive(timeoutSeconds: waitSec) {
                UIAppLoop.renderFrameBitmap(surface, scene, dl, clearRGBA: clearRGBA, hoveredID: hoveredID, pressedID: pressedID, &triggeredID, &lastHash, synchronous: true, body, dirtyLayout: true)
            }
            running = UIAppLoop.drainEventsSplit(surface, scene, firstEvent: first, &hoveredID, &pressedID, &triggeredID, &dirtyLayout, &dirtyPaint, onKey: onKey)
            let sz: Size = surface.contentSize
            if sz.width != lastW || sz.height != lastH { lastW = sz.width
                lastH = sz.height
                dirtyLayout = true
                dirtyPaint = true }
            if running && (animating || dirtyLayout || dirtyPaint) {
                let dt: f32 = pacer.beginFrame(now: MetalUIRenderer.uptimeSeconds(), animating: animating)
                animating = onTick(dt)
                if animating { dirtyLayout = true } else { pacer.enterIdle() }
                UIAppLoop.renderFrameBitmap(surface, scene, dl, clearRGBA: clearRGBA, hoveredID: hoveredID, pressedID: pressedID, &triggeredID, &lastHash, synchronous: false, body, dirtyLayout: dirtyLayout)
                dirtyLayout = false
                dirtyPaint = false
            }
        }
        0
    }
}

suite "UIAppLoop headless pointer dispatch & dirtyLayout vs dirtyPaint split" {
    test "hover-only motion sets dirtyPaint without dirtyLayout; click & scroll set dirtyLayout" {
        let scene = UIScene(capacity: 32)
        defer { scene.release() }
        let _n: u32 = renderScene(scene) {
            let _b: View = Button("Hit", id: 10) { return }.frame(width: 100.0, height: 40.0)
        }
        let _l: u32 = UISceneEngine.layout(scene, size: Size(width: 200.0, height: 100.0))
        var hovered: u32 = 0
        var pressed: u32 = 0
        var triggered: u32 = 0
        var dirtyL = false
        var dirtyP = false
        let moveEv = UIEvent(kind: EventKind.pointerMoved, x: 20.0, y: 20.0, deltaY: 0.0, keyCode: 0, modifiers: 0)
        UIAppLoop.dispatchPointerSplit(event: moveEv, scene: scene, &hovered, &pressed, &triggered, &dirtyL, &dirtyP)
        expect(hovered == 10 && dirtyP && !dirtyL)
        let downEv = UIEvent(kind: EventKind.pointerDown, x: 20.0, y: 20.0, deltaY: 0.0, keyCode: 0, modifiers: 0)
        let upEv = UIEvent(kind: EventKind.pointerUp, x: 20.0, y: 20.0, deltaY: 0.0, keyCode: 0, modifiers: 0)
        UIAppLoop.dispatchPointerSplit(event: downEv, scene: scene, &hovered, &pressed, &triggered, &dirtyL, &dirtyP)
        UIAppLoop.dispatchPointerSplit(event: upEv, scene: scene, &hovered, &pressed, &triggered, &dirtyL, &dirtyP)
        expect(triggered == 10 && dirtyL && dirtyP && pressed == 0)
    }
}
