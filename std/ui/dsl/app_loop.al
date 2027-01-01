/// Internal event-dispatch, auto-wired `A11yTree`/`FocusEngine`/`SystemA11yPrefs`, frame-counter
/// telemetry (`framesDrawn` / `idleFramesSkipped`), and `dirtyLayout`/`dirtyPaint` frame loops (`t1318`).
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
use al.std.ui.a11y.a11y_tree
use al.std.ui.a11y.darwin_bridge
use al.std.ui.a11y.focus_engine
use al.std.ui.a11y.sys_prefs
use al.std.ui.core.arena
use al.std.ui.core.input
use al.std.ui.core.interaction
use al.std.ui.core.paint
use al.std.ui.core.reactive_scene
use al.std.ui.core.theme
use al.std.ui.dsl.commands
use al.std.ui.dsl.dsl
use al.std.ui.dsl.environment
use al.std.ui.dsl.ui_builder
use al.std.ui.motion.frame_pacer
use al.std.ui.window.render_backend
use al.std.ui.window.titlebar_probe
use al.std.ui.window.window_backdrop

/// Per-loop frame & idle-skip telemetry (`framesDrawn`, `idleFramesSkipped`, `layoutPasses`).
pub struct LoopFrameMetrics: Equatable, Sendable {
    pub var framesDrawn: u64
    pub var idleFramesSkipped: u64
    pub var layoutPasses: u64
    pub static fun zero() -> LoopFrameMetrics spec { effects no_alloc, no_recursion } { LoopFrameMetrics(framesDrawn: 0, idleFramesSkipped: 0, layoutPasses: 0) }
}

/// Mutable per-window interaction, dirty-flag, focus, preference, and telemetry state bundle.
pub struct LoopRunState: Sendable {
    pub var hoveredID: u32
    pub var pressedID: u32
    pub var triggeredID: u32
    pub var lastHash: u64
    pub var dirtyLayout: bool
    pub var dirtyPaint: bool
    pub var lastW: f32
    pub var lastH: f32
    pub var focus: FocusEngine
    pub var prefs: SystemA11yPrefs
    pub var metrics: LoopFrameMetrics

    pub static fun initial(_ prefs: SystemA11yPrefs) -> LoopRunState {
        LoopRunState(
            hoveredID: 0, pressedID: 0, triggeredID: 0, lastHash: 0,
            dirtyLayout: true, dirtyPaint: true, lastW: 0.0, lastH: 0.0,
            focus: FocusEngine(), prefs: prefs, metrics: LoopFrameMetrics.zero()
        )
    }
}

/// Event dispatch, auto-A11y/Focus sync, live `SystemA11yPrefs`/`TitlebarSafeArea`, and `dirtyLayout`/`dirtyPaint` loops.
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

    /// Builds a live `UIContext` incorporating `SystemA11yPrefs` and `TitlebarSafeArea`.
    pub static fun buildLiveContextWithPrefs(size: Size, scale: f32, _ prefs: SystemA11yPrefs) -> UIContext {
        let cur: UIContext = UIContext.current()
        let env: UIEnvironment = prefs.applyToEnvironment(cur.env)
            .withDisplay(scale: scale, refreshRateHz: cur.env.refreshRateHz)
            .withTitlebarSafeArea(UIAppLoop.probeLiveTitlebarSafeArea())
        UIContext.fromEnvironment(env, windowSize: size, hasLiquidGlass: WindowBackdropHost.hasNativeLiquidGlass())
    }

    private static fun buildLiveContext(size: Size, scale: f32) -> UIContext { UIAppLoop.buildLiveContextWithPrefs(size: size, scale: scale, SystemA11yPrefs.readLive()) }
    private static fun roleForSceneNode(kind: u32, hitID: u32) -> A11yRole spec { effects no_alloc, no_recursion } {
        if kind == UINodeKind.button { return A11yRole.button }
        if kind == UINodeKind.text { return A11yRole.staticText }
        if kind == UINodeKind.scrollView || kind == UINodeKind.autoScroll { return A11yRole.scrollArea }
        kind == UINodeKind.gauge ? A11yRole.progressIndicator : (hitID != 0 ? A11yRole.button : A11yRole.group)
    }
    private static fun copyNodeLabel(_ header: u64, _ idx: u32, out: inout Span<u8>) -> usize spec { effects unsafe } {
        let len: u32 = UISceneStore.loadU32(header, idx, UIColumn.textLength)
        if len == 0 { return 0 }
        let hdr: *u64 = header
        let off: u32 = UISceneStore.loadU32(header, idx, UIColumn.textOffset)
        let tCap = hdr[5] as u32
        let tBuf: *u8 = hdr[2]
        let lim: usize = (len as usize) < out.count -% 1 ? (len as usize) : (out.count -% 1)
        var w: usize = 0
        for k in 0..lim {
            let pos: u32 = off +% (k as u32)
            if pos >= tCap { break }
            out[w] = tBuf[pos as u64]
            w +%= 1
        }
        out[w] = 0
        w
    }
    private static fun fallbackA11yLabel(_ role: A11yRole) -> Str spec { effects no_alloc, no_recursion } { role == .scrollArea ? "Scroll View" : (role == .progressIndicator ? "Progress" : "Control") }
    private static fun isA11yEligible(flags: u32, kind: u32, hitID: u32, txtLen: u32) -> bool spec { effects no_alloc, no_recursion } { (flags & 16) == 0 && (kind == UINodeKind.text ? txtLen > 0 : (hitID != 0 || kind == UINodeKind.gauge)) }
    private static fun loadNodeRect(_ header: u64, _ idx: u32) -> Rect spec { effects unsafe } { Rect(x: UISceneStore.loadF32(header, idx, UIColumn.frameX), y: UISceneStore.loadF32(header, idx, UIColumn.frameY), width: UISceneStore.loadF32(header, idx, UIColumn.frameWidth), height: UISceneStore.loadF32(header, idx, UIColumn.frameHeight)) }

    private static fun pushSceneA11yNode(
        _ header: u64, _ idx: u32, _ tree: A11yTree, rootId: u64, rootIdx: u32, focusedNodeId: u64
    ) {
        let flags: u32 = unsafe { UISceneStore.loadU32(header, idx, UIColumn.flags) }
        let kind: u32 = unsafe { UISceneStore.loadU32(header, idx, UIColumn.kind) }
        let hitID: u32 = unsafe { UISceneStore.loadU32(header, idx, UIColumn.hitID) }
        let txtLen: u32 = unsafe { UISceneStore.loadU32(header, idx, UIColumn.textLength) }
        if !UIAppLoop.isA11yEligible(flags: flags, kind: kind, hitID: hitID, txtLen: txtLen) { return }
        let rect: Rect = unsafe { UIAppLoop.loadNodeRect(header, idx) }
        if rect.width <= 0.0 || rect.height <= 0.0 { return }
        let role: A11yRole = UIAppLoop.roleForSceneNode(kind: kind, hitID: hitID)
        let nid: u64 = (hitID != 0 && tree.findById(hitID as u64) == A11yTree.noNode)
            ? (hitID as u64)
            : A11yTree.deriveNodeId(parentId: rootId, role: role, ordinal: idx)
        var st: A11yState = (flags & 2) != 0 ? A11yState.disabled : A11yState.none
        if focusedNodeId != 0 && focusedNodeId == nid { st = st.union(A11yState.focused) }
        var lbuf = Span<u8>(stack: 128)
        let nBytes: usize = unsafe { UIAppLoop.copyNodeLabel(header, idx, &lbuf) }
        let lbl: Str = nBytes > 0 ? (lbuf.rawPtr as Str) : UIAppLoop.fallbackA11yLabel(role)
        let _pushed: u32 = tree.pushNode(nodeId: nid, parentIdx: rootIdx, role: role, state: st, actionTag: hitID, bounds: rect, label: lbl)
    }

    /// Automatically synchronizes every laid-out interactive & labeled node in `scene` into `tree` (`0` heap allocs).
    pub static fun syncA11yFromScene(_ scene: UIScene, _ tree: A11yTree, size: Size, focusedNodeId: u64 = 0) -> u32 {
        let header: u64 = unsafe { scene.headerAddress() }
        let count = scene.nodeCount() as usize
        tree.beginFrame()
        let rootId: u64 = A11yTree.deriveNodeId(parentId: 0, role: A11yRole.window, ordinal: 0)
        let rootIdx: u32 = tree.pushNode(
            nodeId: rootId, parentIdx: A11yTree.noNode, role: A11yRole.window, state: A11yState.none, actionTag: 0,
            bounds: Rect(x: 0.0, y: 0.0, width: size.width, height: size.height), label: "Window"
        )
        if header != 0 && count > 1 {
            for i in 1..count { UIAppLoop.pushSceneA11yNode(header, i as u32, tree, rootId: rootId, rootIdx: rootIdx, focusedNodeId: focusedNodeId) }
        }
        tree.commitFrame()
    }

    /// Routes pointer hover (sets `dirtyPaint` ONLY, skipping layout!), click/focus, and scroll-wheel (`dirtyLayout`).
    pub static fun dispatchPointerSplit(
        event: UIEvent, scene: UIScene,
        hoveredID: inout u32, pressedID: inout u32, triggeredID: inout u32,
        dirtyLayout: inout bool, dirtyPaint: inout bool
    ) {
        if event.kind == EventKind.pointerMoved {
            let nextHover: u32 = UISceneEngine.hitTest(scene, x: event.x, y: event.y)
            if nextHover != hoveredID { hoveredID = nextHover
                dirtyPaint = true }
        } else if event.kind == EventKind.pointerDown {
            let hit: u32 = UISceneEngine.hitTest(scene, x: event.x, y: event.y)
            pressedID = hit
            hoveredID = hit
            UISceneInput.setFocused(scene, id: hit)
            dirtyPaint = true
        } else if event.kind == EventKind.pointerUp {
            let upHit: u32 = UISceneEngine.hitTest(scene, x: event.x, y: event.y)
            if pressedID != 0 && upHit == pressedID { triggeredID = pressedID
                dirtyLayout = true }
            pressedID = 0
            hoveredID = upHit
            dirtyPaint = true
        } else if event.kind == EventKind.scroll {
            let scrollHit: u32 = UISceneEngine.hitTestScroll(scene, x: event.x, y: event.y)
            if scrollHit != 0 { UISceneInput.setPendingScroll(scene, targetHitID: scrollHit, deltaY: event.deltaY)
                dirtyLayout = true
                dirtyPaint = true }
        }
    }

    /// Exclusivity-clean single-`inout` pointer dispatch operating directly on `LoopRunState`.
    pub static fun dispatchPointerState(event: UIEvent, scene: UIScene, state: inout LoopRunState) {
        var hov: u32 = state.hoveredID
        var prs: u32 = state.pressedID
        var trg: u32 = state.triggeredID
        var dl: bool = state.dirtyLayout
        var dp: bool = state.dirtyPaint
        UIAppLoop.dispatchPointerSplit(event: event, scene: scene, &hov, &prs, &trg, &dl, &dp)
        state.hoveredID = hov
        state.pressedID = prs
        state.triggeredID = trg
        state.dirtyLayout = dl
        state.dirtyPaint = dp
    }

    /// Backward-compatible pointer dispatch setting unified `needsDraw`.
    pub static fun dispatchPointer(event: UIEvent, scene: UIScene, hoveredID: inout u32, pressedID: inout u32, triggeredID: inout u32, needsDraw: inout bool) {
        var dl = false
        var dp = false
        UIAppLoop.dispatchPointerSplit(event: event, scene: scene, &hoveredID, &pressedID, &triggeredID, &dl, &dp)
        if dl || dp { needsDraw = true }
    }
    /// Routes `Tab`/`Shift+Tab`/activation through `FocusEngine` + `A11yTree` before falling back to `handleKeyEvent`.
    pub static fun handleKeyWithFocus(scene: UIScene, tree: A11yTree, state: inout LoopRunState, code: u32, mods: u32, onKey: (u32, u32) -> bool) -> bool {
        if code == KeyCode.tab || (state.focus.showFocusRing && (code == KeyCode.space || code == KeyCode.returnKey)) {
            let out: FocusOutcome = state.focus.handleKey(tree, keyCode: code, modifiers: mods)
            if out.kind == .focusMoved { UISceneInput.setFocused(scene, id: out.actionTag)
                state.dirtyPaint = true
                return true }
            if out.kind == .activated && out.actionTag != 0 { state.triggeredID = out.actionTag
                state.dirtyLayout = true
                state.dirtyPaint = true
                return true }
        }
        var keyDraw = false
        let keep: bool = UIAppLoop.handleKeyEvent(scene: scene, code: code, mods: mods, &keyDraw, onKey: onKey)
        if keyDraw { state.dirtyLayout = true
            state.dirtyPaint = true }
        keep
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
            if code == KeyCode.escape && !cmd { UISceneInput.setFocused(scene, id: 0)
                return true }
            let isQuitOrClose: bool = KeyboardShortcut.quit.matches(keyCode: code, modifiers: decodedMods)
                || KeyboardShortcut.closeWindow.matches(keyCode: code, modifiers: decodedMods)
            if !isQuitOrClose { UISceneInput.setPendingKey(scene, keyCode: code, modifiers: mods)
                return true }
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
            } else { UIAppLoop.dispatchPointerSplit(event: event, scene: scene, &hoveredID, &pressedID, &triggeredID, &dirtyLayout, &dirtyPaint) }
            event = surface.pollEvent()
        }
        true
    }

    private static fun drainEventsAuto(
        _ surface: RenderSurface, _ scene: UIScene, _ tree: A11yTree,
        firstEvent: UIEvent, state: inout LoopRunState, onKey: (u32, u32) -> bool
    ) -> bool {
        var event: UIEvent = firstEvent
        for _ in 0..32 {
            if event.kind == EventKind.none { return true }
            if event.kind == EventKind.windowClosed { return false }
            if event.kind == EventKind.keyDown {
                if !UIAppLoop.handleKeyWithFocus(scene, tree, &state, code: event.keyCode, mods: event.modifiers, onKey: onKey) { return false }
            } else {
                if event.kind == EventKind.pointerDown {
                    let hit: u32 = UISceneEngine.hitTest(scene, x: event.x, y: event.y)
                    if hit != 0 { state.focus.setPointerFocus(tree, nodeId: hit as u64) }
                }
                UIAppLoop.dispatchPointerState(event: event, scene: scene, &state)
            }
            event = surface.pollEvent()
        }
        true
    }

    /// Backward-compatible event drain setting unified `needsDraw`.
    pub static fun drainEvents(_ surface: RenderSurface, _ scene: UIScene, firstEvent: UIEvent, hoveredID: inout u32, pressedID: inout u32, triggeredID: inout u32, needsDraw: inout bool, onKey: (u32, u32) -> bool) -> bool {
        var dl = false
        var dp = false
        let keep: bool = UIAppLoop.drainEventsSplit(surface, scene, firstEvent: firstEvent, &hoveredID, &pressedID, &triggeredID, &dl, &dp, onKey: onKey)
        if dl || dp { needsDraw = true }
        keep
    }

    private static fun renderAndLayoutIfNeeded(
        _ scene: UIScene, size: Size, hoveredID: u32, pressedID: u32, triggeredID: inout u32,
        dirtyLayout: bool, _ ctx: UIContext, _ body: () -> void
    ) -> bool {
        scene.setInteraction(hoveredID: hoveredID, pressedID: pressedID, triggeredID: triggeredID)
        if !dirtyLayout && triggeredID == 0 && scene.nodeCount() > 0 { return false }
        let _n1: u32 = UIContext.renderSceneWithContext(scene, ctx, body)
        if triggeredID != 0 {
            triggeredID = 0
            scene.setInteraction(hoveredID: hoveredID, pressedID: pressedID, triggeredID: 0)
            let _n2: u32 = UIContext.renderSceneWithContext(scene, ctx, body)
        }
        let _laid: u32 = UISceneEngine.layout(scene, size: size)
        true
    }

    /// Executes one headless or live frame pass (`render -> layout -> A11y sync -> paint -> FocusEngine ring`),
    /// updating `state.metrics.framesDrawn` / `layoutPasses` and returning the resolved `UITheme`.
    pub static fun renderFrameCore(
        _ scene: UIScene, _ dl: DisplayList, _ tree: A11yTree,
        size: Size, scale: f32, state: inout LoopRunState, forceLayout: bool, _ body: () -> void
    ) -> UITheme {
        let ctx: UIContext = UIAppLoop.buildLiveContextWithPrefs(size: size, scale: scale, state.prefs)
        let theme: UITheme = ctx.theme
        let needL: bool = forceLayout || state.dirtyLayout || state.triggeredID != 0 || scene.nodeCount() == 0
        var trig: u32 = state.triggeredID
        let didL: bool = UIAppLoop.renderAndLayoutIfNeeded(scene, size: size, hoveredID: state.hoveredID, pressedID: state.pressedID, &trig, dirtyLayout: needL, ctx, body)
        state.triggeredID = trig
        if didL {
            state.metrics.layoutPasses +%= 1
            let _diffs: u32 = UIAppLoop.syncA11yFromScene(scene, tree, size: size, focusedNodeId: state.focus.focusedNodeId)
        }
        let _drawn: u32 = UISceneEngine.paint(scene, dl, size: size)
        let _ring: bool = state.focus.paintFocusRing(dl, tree, accentRGBA: theme.accent, surfaceRGBA: theme.backdropRef, cornerRadius: 8.0, increaseContrast: theme.isHighContrast)
        state.metrics.framesDrawn +%= 1
        theme
    }

    /// Evaluates/lays out (skipping layout on hover-only `dirtyPaint` frames!), paints, syncs `atlas`, and presents.
    pub static fun renderFrameWithAtlas(_ surface: RenderSurface, _ scene: UIScene, _ dl: DisplayList, _ atlas: FontAtlas, clearRGBA: u32, hoveredID: u32, pressedID: u32, triggeredID: inout u32, lastHash: inout u64, synchronous: bool, _ body: () -> void, dirtyLayout: bool = true) {
        let size: Size = surface.contentSize
        let prevVer: u64 = atlas.version()
        atlas.beginFrame()
        scene.setFontAtlas(atlas, backingScale: surface.backingScale)
        let ctx: UIContext = UIAppLoop.buildLiveContext(size: size, scale: surface.backingScale)
        let needL: bool = dirtyLayout || synchronous || triggeredID != 0 || scene.nodeCount() == 0
        let _didL: bool = UIAppLoop.renderAndLayoutIfNeeded(scene, size: size, hoveredID: hoveredID, pressedID: pressedID, &triggeredID, dirtyLayout: needL, ctx, body)
        let _drawn: u32 = UISceneEngine.paint(scene, dl, size: size)
        surface.syncFontAtlas(atlas)
        let fp: u64 = dl.contentHash() ^ ((size.width as u64) << 32) ^ (size.height as u64)
        if synchronous || atlas.version() != prevVer || fp != lastHash { lastHash = fp
            let _ok: bool = surface.presentDisplayList(dl, clearRGBA: clearRGBA, synchronous: synchronous) }
    }
    /// Evaluates/lays out (skipping layout on hover-only frames!), paints, and presents using bitmap fallback.
    pub static fun renderFrameBitmap(_ surface: RenderSurface, _ scene: UIScene, _ dl: DisplayList, clearRGBA: u32, hoveredID: u32, pressedID: u32, triggeredID: inout u32, lastHash: inout u64, synchronous: bool, _ body: () -> void, dirtyLayout: bool = true) {
        let size: Size = surface.contentSize
        let ctx: UIContext = UIAppLoop.buildLiveContext(size: size, scale: surface.backingScale)
        let needL: bool = dirtyLayout || synchronous || triggeredID != 0 || scene.nodeCount() == 0
        let _didL: bool = UIAppLoop.renderAndLayoutIfNeeded(scene, size: size, hoveredID: hoveredID, pressedID: pressedID, &triggeredID, dirtyLayout: needL, ctx, body)
        let _drawn: u32 = UISceneEngine.paint(scene, dl, size: size)
        let fp: u64 = dl.contentHash() ^ ((size.width as u64) << 32) ^ (size.height as u64)
        if synchronous || fp != lastHash { lastHash = fp
            let _ok: bool = surface.presentDisplayList(dl, clearRGBA: clearRGBA, synchronous: synchronous) }
    }

    private static fun presentAtlasAuto(_ surface: RenderSurface, _ scene: UIScene, _ dl: DisplayList, _ atlas: FontAtlas, _ tree: A11yTree, clearRGBA: u32, synchronous: bool, state: inout LoopRunState, _ body: () -> void) {
        let size: Size = surface.contentSize
        let prevVer: u64 = atlas.version()
        atlas.beginFrame()
        scene.setFontAtlas(atlas, backingScale: surface.backingScale)
        let _th: UITheme = UIAppLoop.renderFrameCore(scene, dl, tree, size: size, scale: surface.backingScale, &state, forceLayout: synchronous, body)
        surface.syncFontAtlas(atlas)
        let fp: u64 = dl.contentHash() ^ ((size.width as u64) << 32) ^ (size.height as u64)
        if synchronous || atlas.version() != prevVer || fp != state.lastHash { state.lastHash = fp
            let _ok: bool = surface.presentDisplayList(dl, clearRGBA: clearRGBA, synchronous: synchronous) }
    }
    private static fun presentBitmapAuto(_ surface: RenderSurface, _ scene: UIScene, _ dl: DisplayList, _ tree: A11yTree, clearRGBA: u32, synchronous: bool, state: inout LoopRunState, _ body: () -> void) {
        let size: Size = surface.contentSize
        let _th: UITheme = UIAppLoop.renderFrameCore(scene, dl, tree, size: size, scale: surface.backingScale, &state, forceLayout: synchronous, body)
        let fp: u64 = dl.contentHash() ^ ((size.width as u64) << 32) ^ (size.height as u64)
        if synchronous || fp != state.lastHash { state.lastHash = fp
            let _ok: bool = surface.presentDisplayList(dl, clearRGBA: clearRGBA, synchronous: synchronous) }
    }

    private static fun syncResizeAndPrefs(_ surface: RenderSurface, _ obs: A11yPrefsObserver, state: inout LoopRunState) {
        if obs.consumeChanged() { state.prefs = SystemA11yPrefs.readLive()
            state.dirtyLayout = true
            state.dirtyPaint = true }
        let sz: Size = surface.contentSize
        if sz.width != state.lastW || sz.height != state.lastH { state.lastW = sz.width
            state.lastH = sz.height
            state.dirtyLayout = true
            state.dirtyPaint = true }
    }

    private static fun pollReactiveA11y(_ reactive: ReactiveScene, state: inout LoopRunState) {
        let act: A11yActionEvent = reactive.pollDarwinA11yAction()
        if act.kind == .press && act.actionTag != 0 { state.triggeredID = act.actionTag
            state.dirtyLayout = true
            state.dirtyPaint = true }
    }

    private static fun runLoopCommon(
        _ surface: RenderSurface, _ scene: UIScene, _ tree: A11yTree,
        onKey: (u32, u32) -> bool, onTick: (f32) -> bool, presentFn: (bool, inout LoopRunState) -> void
    ) -> i32 spec { effects io.window, io.clock } {
        let prefsObs = A11yPrefsObserver()
        var reactive = ReactiveScene(capacity: 256)
        defer { reactive.release()
            prefsObs.release() }
        var state = LoopRunState.initial(SystemA11yPrefs.readLive())
        var pacer = FramePacer(maxRefreshRateHz: surface.frameInterval > 0.001 ? ((1.0 / surface.frameInterval) as f32) : 60.0, cadence: .proMotion)
        var running = true
        var animating = false
        while running && surface.isOpen limit 3_600_000 {
            let first: UIEvent = surface.waitEventLive(timeoutSeconds: pacer.waitSeconds(now: MetalUIRenderer.uptimeSeconds(), animating: animating)) {
                presentFn(true, &state)
            }
            running = UIAppLoop.drainEventsAuto(surface, scene, tree, firstEvent: first, &state, onKey: onKey)
            UIAppLoop.pollReactiveA11y(reactive, &state)
            UIAppLoop.syncResizeAndPrefs(surface, prefsObs, &state)
            if running && (animating || state.dirtyLayout || state.dirtyPaint) {
                animating = onTick(pacer.beginFrame(now: MetalUIRenderer.uptimeSeconds(), animating: animating))
                if animating { state.dirtyLayout = true } else { pacer.enterIdle() }
                presentFn(false, &state)
                let _snaps: u32 = reactive.captureTransitions(scene)
                let _posted: u32 = reactive.syncDarwinA11y(tree)
                state.dirtyLayout = false
                state.dirtyPaint = false
            } else if running { state.metrics.idleFramesSkipped +%= 1 }
        }
        0
    }

    /// Main event + tear-free live-resize loop backed by dual-slot `FontAtlas`, auto-wired `A11yTree` + `FocusEngine`
    /// + `SystemA11yPrefs`, `TitlebarSafeArea`, `framesDrawn`/`idleFramesSkipped` metrics, and `dirtyLayout`/`dirtyPaint`.
    pub static fun runWithAtlas(
        _ surface: RenderSurface, _ scene: UIScene, _ dl: DisplayList, _ atlas: FontAtlas,
        clearRGBA: u32, onKey: (u32, u32) -> bool, onTick: (f32) -> bool, _ body: () -> void
    ) -> i32 spec { effects io.window, io.clock } {
        let tree = A11yTree(capacity: 256)
        defer { tree.release() }
        UIAppLoop.runLoopCommon(surface, scene, tree, onKey: onKey, onTick: onTick) { sync, st in
            UIAppLoop.presentAtlasAuto(surface, scene, dl, atlas, tree, clearRGBA: clearRGBA, synchronous: sync, &st, body)
        }
    }

    /// Main event + tear-free live-resize loop when using the built-in bitmap glyph fallback (or CPU mode).
    pub static fun runBitmap(
        _ surface: RenderSurface, _ scene: UIScene, _ dl: DisplayList,
        clearRGBA: u32, onKey: (u32, u32) -> bool, onTick: (f32) -> bool, _ body: () -> void
    ) -> i32 spec { effects io.window, io.clock } {
        let tree = A11yTree(capacity: 256)
        defer { tree.release() }
        UIAppLoop.runLoopCommon(surface, scene, tree, onKey: onKey, onTick: onTick) { sync, st in
            UIAppLoop.presentBitmapAuto(surface, scene, dl, tree, clearRGBA: clearRGBA, synchronous: sync, &st, body)
        }
    }
}

suite "UIAppLoop headless pointer dispatch, auto-A11y/Focus & dirtyLayout/dirtyPaint split" {
    test "hover-only motion sets dirtyPaint without dirtyLayout; click & Tab focus sync cleanly" {
        let scene = UIScene(capacity: 32)
        let tree = A11yTree(capacity: 32)
        let dl = DisplayList(capacity: 128)
        defer { dl.release()
            tree.release()
            scene.release() }
        var state = LoopRunState.initial(SystemA11yPrefs.standard(isDark: true))
        let _th: UITheme = UIAppLoop.renderFrameCore(scene, dl, tree, size: Size(width: 200.0, height: 100.0), scale: 2.0, &state, forceLayout: true) {
            let _b: View = Button("Hit", id: 10) { return }.frame(width: 100.0, height: 40.0)
        }
        expect(state.metrics.framesDrawn == 1 && state.metrics.layoutPasses == 1 && tree.nodeCount >= 2)
        state.dirtyLayout = false
        state.dirtyPaint = false
        UIAppLoop.dispatchPointerState(event: UIEvent(kind: EventKind.pointerMoved, x: 20.0, y: 20.0, deltaY: 0.0, keyCode: 0, modifiers: 0), scene: scene, &state)
        expect(state.hoveredID == 10 && state.dirtyPaint && !state.dirtyLayout)
        UIAppLoop.dispatchPointerState(event: UIEvent(kind: EventKind.pointerDown, x: 20.0, y: 20.0, deltaY: 0.0, keyCode: 0, modifiers: 0), scene: scene, &state)
        UIAppLoop.dispatchPointerState(event: UIEvent(kind: EventKind.pointerUp, x: 20.0, y: 20.0, deltaY: 0.0, keyCode: 0, modifiers: 0), scene: scene, &state)
        expect(state.triggeredID == 10 && state.dirtyLayout && state.dirtyPaint && state.pressedID == 0)
        let tabOk: bool = UIAppLoop.handleKeyWithFocus(scene, tree, &state, code: KeyCode.tab, mods: 0, onKey: { _c, _m in true })
        expect(tabOk && state.focus.focusedNodeId == 10)
    }
}
