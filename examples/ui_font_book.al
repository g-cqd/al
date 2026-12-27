/// Native macOS System Font Book & Interactive Unicode Minimap Explorer (`examples/ui_font_book.al`).
///
/// Honors native display refresh rate (`NSScreen.maximumFramesPerSecond`, 120 Hz ProMotion / 60 Hz)
/// with reverse-engineered AppKit scroll physics, SwiftUI `ScrollConfig` (`ScrollBounceBehavior`,
/// `ScrollTargetBehavior`), direct 1:1 pointer & trackpad dragging, and L1-resident concentric corners.
proven mod examples.ui_font_book

use al.std.graphics.font.font
use al.std.graphics.font.font_discovery
use al.std.graphics.font.font_io
use al.std.graphics.font.font_raster
use al.std.graphics.font.unicode_map
use al.std.graphics.render.metal_renderer
use al.std.graphics.render.render
use al.std.math.float_math
use al.std.math.geometry
use al.std.ui.core.concentric
use al.std.ui.core.input
use al.std.ui.window.window
use examples.font_book_input
use examples.font_book_views

private struct EventTick {
    let w: f32
    let h: f32
    let now: f64
    let dt: f32
}

private fun drawFrame(
    _ window: NativeWindow, _ dl: DisplayList, _ atlas: FontAtlas, _ cf: ConcentricField,
    _ idx: SystemFontIndex, _ cov: UnicodeCoverage, _ st: FontBookState, lastHash: inout u64, synchronous: bool = false
) {
    let size: Size = window.contentSize
    let scale: f32 = window.backingScale
    atlas.beginFrame()
    cf.reset()
    let _winSurf: u32 = cf.publishUniform(frame: Rect(x: 0.0, y: 0.0, width: size.width, height: size.height), radius: 14.0, layer: 0)
    dl.reset(width: size.width, height: size.height)
    let _bg: bool = dl.rect(Rect(x: 0.0, y: 0.0, width: size.width, height: size.height), color: FontBookViews.rgba(16, 16, 21, 255))
    FontBookViews.paintSidebar(dl, atlas, cf, idx, st, h: size.height, scale: scale)
    FontBookViews.paintHeader(dl, atlas, cf, idx, cov, st, w: size.width, scale: scale)
    if st.activeTab == 0 {
        FontBookViews.paintSampleTab(dl, atlas, cov, st, w: size.width, h: size.height, scale: scale)
    } else {
        FontBookViews.paintCharactersTab(dl, atlas, cf, cov, st, w: size.width, h: size.height, scale: scale)
    }
    let hsh: u64 = dl.contentHash()
    if !synchronous && hsh == lastHash {
        return
    }
    lastHash = hsh
    window.syncFontAtlas(atlas)
    let _ok: bool = window.present(dl, clearRed: 0.06, clearGreen: 0.06, clearBlue: 0.08, synchronous: synchronous)
}

private fun gridHoverID(_ st: FontBookState, x: f32, y: f32, w: f32, h: f32) -> u32 {
    let mm: Rect = FontBookLayout.minimapRect(w, h)
    if mm.contains(x: x, y: y) { return 300 }
    let gr: Rect = FontBookLayout.gridRect(w, h)
    if !gr.contains(x: x, y: y) { return 0 }
    let cols: u32 = FontBookLayout.gridCols(gr.width)
    let gx: f32 = x - (gr.x + 16.0)
    let gy: f32 = y - (gr.y + 12.0) + st.gridScroll
    if gx < 0.0 || gy < 0.0 { return 0 }
    let col = FloatMath.floor(gx / FontBookLayout.cellPitch()) as u32
    let row = FloatMath.floor(gy / FontBookLayout.cellPitch()) as u32
    col < cols ? (10_000 +% (row *% cols +% col)) : 0
}

/// Computes the discrete hovered target ID for `pointerMoved` idle-CPU gating (0 = empty canvas).
private fun hoverTargetID(_ st: FontBookState, x: f32, y: f32, w: f32, h: f32) -> u32 {
    let sw: f32 = FontBookLayout.sidebarW()
    if x >= 6.0 && x < sw - 8.0 && y >= 46.0 && y < h {
        let row = FloatMath.floor((y - 46.0 + st.sidebarScroll) / FontBookLayout.rowH()) as i32
        return row >= 0 ? (1_000 +% (row as u32)) : 0
    }
    let seg: Rect = FontBookLayout.segRect(w)
    if seg.contains(x: x, y: y) {
        return x < seg.x + seg.width * 0.5 ? 201 : 202
    }
    st.activeTab == 1 ? gridHoverID(st, x: x, y: y, w: w, h: h) : 0
}

private fun processPointer(
    _ ev: UIEvent, _ tick: EventTick, _ idx: SystemFontIndex, _ atlas: FontAtlas, _ cov: UnicodeCoverage,
    st: inout FontBookState, panes: inout ScrollPair, gridRig: inout GridTabRig, hoveredID: inout u32
) -> bool {
    if ev.kind == EventKind.pointerMoved {
        st.hoverX = ev.x
        st.hoverY = ev.y
        if st.draggingMinimap && st.activeTab == 1 {
            FontBookInput.scrubMinimap(cov, &st, &gridRig, y: ev.y, w: tick.w, h: tick.h)
            return true
        }
        if st.draggingContent != 0 {
            FontBookInput.onDragMove(idx, cov, &st, &panes, &gridRig, y: ev.y, w: tick.w, h: tick.h, dt: tick.dt)
            return true
        }
        let nextHover: u32 = hoverTargetID(st, x: ev.x, y: ev.y, w: tick.w, h: tick.h)
        if nextHover != hoveredID {
            hoveredID = nextHover
            return true
        }
        return false
    }
    if ev.kind == EventKind.pointerUp {
        if FontBookInput.onPointerUp(idx, cov, &st, &panes, &gridRig, x: ev.x, y: ev.y, w: tick.w, h: tick.h) {
            FontBookInput.reloadSelectedFace(idx, atlas, cov, &st, &panes, &gridRig)
        }
        return true
    }
    if ev.kind == EventKind.pointerDown {
        if FontBookInput.onPointerDown(idx, cov, &st, &gridRig, x: ev.x, y: ev.y, w: tick.w, h: tick.h) {
            FontBookInput.reloadSelectedFace(idx, atlas, cov, &st, &panes, &gridRig)
        }
        return true
    }
    false
}

private fun processEvent(
    _ ev: UIEvent, _ tick: EventTick, _ idx: SystemFontIndex, _ atlas: FontAtlas, _ cov: UnicodeCoverage,
    st: inout FontBookState, panes: inout ScrollPair, gridRig: inout GridTabRig, hoveredID: inout u32, running: inout bool
) -> bool {
    if ev.kind == EventKind.windowClosed || (ev.kind == EventKind.keyDown && ev.keyCode == KeyCode.escape) {
        running = false
        return false
    }
    if ev.kind == EventKind.scroll {
        FontBookInput.onScroll(ev, idx, cov, &st, &panes, &gridRig, w: tick.w, h: tick.h, now: tick.now)
        return true
    }
    if ev.kind == EventKind.keyDown && ev.keyCode == 48 {
        st.activeTab = st.activeTab == 0 ? 1 : 0
        gridRig.animating = true
        return true
    }
    processPointer(ev, tick, idx, atlas, cov, &st, &panes, &gridRig, &hoveredID)
}

private fun isAnyAnimating(_ panes: ScrollPair, _ gridRig: GridTabRig) -> bool {
    panes.sidebar.isAnimating || panes.sample.isAnimating || gridRig.axis.isAnimating || gridRig.animating
}

private fun runEventLoop(
    _ window: NativeWindow, _ dl: DisplayList, _ atlas: FontAtlas, _ cf: ConcentricField,
    _ idx: SystemFontIndex, _ cov: UnicodeCoverage, st: inout FontBookState,
    panes: inout ScrollPair, gridRig: inout GridTabRig
)
spec { effects io.clock } {
    var running = true
    var needsDraw = true
    var hoveredID: u32 = 0
    var lastHash: u64 = 0
    var lastTick: f64 = MetalUIRenderer.uptimeSeconds()
    while running && window.isOpen limit 3_600_000 {
        let ev: UIEvent = window.waitEventLive(timeoutSeconds: isAnyAnimating(panes, gridRig) ? window.frameInterval : 0.25) {
            drawFrame(window, dl, atlas, cf, idx, cov, st, &lastHash, synchronous: true)
        }
        let now: f64 = MetalUIRenderer.uptimeSeconds()
        let dt: f32 = FloatMath.clamp((now - lastTick) as f32, lower: 0.001, upper: 0.05)
        lastTick = now
        let sz: Size = window.contentSize
        let tick = EventTick(w: sz.width, h: sz.height, now: now, dt: dt)
        if processEvent(ev, tick, idx, atlas, cov, &st, &panes, &gridRig, &hoveredID, &running) {
            needsDraw = true
        }
        for _ in 0..32 {
            let queued: UIEvent = window.pollEvent()
            if queued.kind == EventKind.none {
                break
            }
            if processEvent(queued, tick, idx, atlas, cov, &st, &panes, &gridRig, &hoveredID, &running) {
                needsDraw = true
            }
        }
        if FontBookInput.stepAnimations(idx, cov, &st, &panes, &gridRig, w: sz.width, h: sz.height, dt: dt) {
            needsDraw = true
        }
        if needsDraw {
            drawFrame(window, dl, atlas, cf, idx, cov, st, &lastHash)
            needsDraw = false
        }
    }
}

/// Runs the native macOS System Font Book & Interactive Unicode Minimap Explorer at native display refresh rate.
pub fun main() -> i32
spec { effects io.window, io.clock } {
    if Target.os != .macOS { return 0 }
    let idx = SystemFontIndex.scanMacOS()
    defer {
        idx.release()
    }
    if idx.familyCount() == 0 {
        return 1
    }

    let uiData: FontData = do { try FontCatalog.load(.system) } catch _ { return 1 }
    let uiFace: FontFace = do { try FontFace.parse(consume uiData) } catch _ { return 1 }
    let atlas = FontAtlas(consume uiFace, width: 2048, height: 2048)
    defer {
        atlas.release()
    }

    let window = NativeWindow.open(title: "al Font Book — Typefaces & Unicode Minimap", width: 1120.0, height: 740.0, maxCommands: 8192)
    let dl = DisplayList(capacity: 8192)
    let cf = ConcentricField(capacity: 64)
    let cov = UnicodeCoverage()
    defer {
        cov.release()
        cf.release()
        dl.release()
        window.close()
    }
    if !window.isValid {
        return 1
    }
    let _ready: bool = window.setFontAtlas(atlas)

    let defFam: u32 = FontBookInput.pickDefaultFamily(idx)
    var st = FontBookState(
        familyIdx: defFam, faceIdx: FontBookInput.pickDefaultFace(idx, familyIdx: defFam), activeTab: 1, tabSlide: 1.0,
        sidebarScroll: 0.0, sampleScroll: 0.0, gridScroll: 0.0, hoverX: -1.0, hoverY: -1.0, selectedCharIdx: 0,
        draggingMinimap: false, draggingContent: 0, dragLastY: 0.0, dragMoved: false,
        faceUpem: 2048, faceAsc: 1854, faceDesc: -434, faceCap: 1466, faceGlyphs: 0
    )
    var panes = ScrollPair.initial()
    var gridRig = GridTabRig.initial()
    FontBookInput.reloadSelectedFace(idx, atlas, cov, &st, &panes, &gridRig)
    panes.sidebar.jumpImmediate(to: (st.familyIdx as f32) * FontBookLayout.rowH() - 120.0, maxScroll: FontBookLayout.maxSidebarScroll(idx, 740.0))
    st.sidebarScroll = panes.sidebar.position
    runEventLoop(window, dl, atlas, cf, idx, cov, &st, &panes, &gridRig)
    0
}
