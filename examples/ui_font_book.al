/// Native macOS System Font Book & Interactive Unicode Minimap Explorer (`examples/ui_font_book.al`).
///
/// Honors native display refresh rate (`NSScreen.maximumFramesPerSecond`, 120 Hz ProMotion / 60 Hz)
/// with reverse-engineered AppKit scroll physics, SwiftUI `ScrollConfig` (`ScrollBounceBehavior`,
/// `ScrollTargetBehavior`), direct 1:1 pointer & trackpad dragging, and L1-resident concentric corners.
mod examples.ui_font_book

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

private fun drawFrame(
    _ window: NativeWindow, _ dl: DisplayList, _ atlas: FontAtlas, _ cf: ConcentricField,
    _ idx: SystemFontIndex, _ cov: UnicodeCoverage, _ st: FontBookState, lastHash: inout u64, synchronous: bool = false
) {
    let size: Size = window.contentSize()
    let scale: f32 = window.backingScale()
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

private fun processPointer(
    _ ev: UIEvent, _ sz: Size, _ idx: SystemFontIndex, _ atlas: FontAtlas, _ cov: UnicodeCoverage,
    st: inout FontBookState, rig: inout ScrollRig, dt: f32
) -> bool {
    if ev.kind == EventKind.pointerMoved {
        st.hoverX = ev.x
        st.hoverY = ev.y
        if st.draggingMinimap && st.activeTab == 1 {
            FontBookInput.scrubMinimap(cov, inout st, inout rig, y: ev.y, w: sz.width, h: sz.height)
        } else if st.draggingContent != 0 {
            FontBookInput.onDragMove(idx, cov, inout st, inout rig, y: ev.y, w: sz.width, h: sz.height, dt: dt)
        }
        return true
    }
    if ev.kind == EventKind.pointerUp {
        if FontBookInput.onPointerUp(idx, cov, inout st, inout rig, x: ev.x, y: ev.y, w: sz.width, h: sz.height) {
            FontBookInput.reloadSelectedFace(idx, atlas, cov, inout st, inout rig)
        }
        return true
    }
    if ev.kind == EventKind.pointerDown {
        if FontBookInput.onPointerDown(idx, cov, inout st, inout rig, x: ev.x, y: ev.y, w: sz.width, h: sz.height) {
            FontBookInput.reloadSelectedFace(idx, atlas, cov, inout st, inout rig)
        }
        return true
    }
    false
}

private fun processEvent(
    _ ev: UIEvent, _ sz: Size, _ idx: SystemFontIndex, _ atlas: FontAtlas, _ cov: UnicodeCoverage,
    st: inout FontBookState, rig: inout ScrollRig, running: inout bool, now: f64, dt: f32
) -> bool {
    if ev.kind == EventKind.windowClosed || (ev.kind == EventKind.keyDown && ev.keyCode == KeyCode.escape) {
        running = false
        return false
    }
    if ev.kind == EventKind.scroll {
        FontBookInput.onScroll(ev, idx, cov, inout st, inout rig, w: sz.width, h: sz.height, now: now)
        return true
    }
    if ev.kind == EventKind.keyDown && ev.keyCode == 48 {
        st.activeTab = st.activeTab == 0 ? 1 : 0
        rig.tabAnimating = true
        return true
    }
    processPointer(ev, sz, idx, atlas, cov, inout st, inout rig, dt: dt)
}

/// Runs the native macOS System Font Book & Interactive Unicode Minimap Explorer at native display refresh rate.
pub fun main() -> i32
spec { effects io<window> } {
    let idx: SystemFontIndex = SystemFontIndex.scanMacOS()
    defer {
        idx.release()
    }
    if idx.familyCount() == 0 {
        return 1
    }

    let uiData: FontData = do { try FontCatalog.load(.system) } catch _ { return 1 }
    let uiFace: FontFace = do { try FontFace.parse(consume uiData) } catch _ { return 1 }
    let atlas: FontAtlas = FontAtlas(consume uiFace, width: 2048, height: 2048)
    defer {
        atlas.release()
    }

    let window: NativeWindow = NativeWindow.open(title: "al Font Book — Typefaces & Unicode Minimap", width: 1120.0, height: 740.0, maxCommands: 8192)
    let dl: DisplayList = DisplayList(capacity: 8192)
    let cf: ConcentricField = ConcentricField(capacity: 64)
    let cov: UnicodeCoverage = UnicodeCoverage.empty()
    defer {
        cov.release()
        cf.release()
        dl.release()
        window.close()
    }
    if !window.isValid() {
        return 1
    }
    let _ready: bool = window.setFontAtlas(atlas)

    let defFam: u32 = FontBookInput.pickDefaultFamily(idx)
    var st: FontBookState = FontBookState(
        familyIdx: defFam, faceIdx: FontBookInput.pickDefaultFace(idx, familyIdx: defFam), activeTab: 1, tabSlide: 1.0,
        sidebarScroll: 0.0, sampleScroll: 0.0, gridScroll: 0.0, hoverX: -1.0, hoverY: -1.0, selectedCharIdx: 0,
        draggingMinimap: false, draggingContent: 0, dragLastY: 0.0, dragMoved: false,
        faceUpem: 2048, faceAsc: 1854, faceDesc: -434, faceCap: 1466, faceGlyphs: 0
    )
    var rig: ScrollRig = ScrollRig.create()
    FontBookInput.reloadSelectedFace(idx, atlas, cov, inout st, inout rig)
    rig.sidebar.jumpImmediate(to: (st.familyIdx as f32) * FontBookLayout.rowH() - 120.0, maxScroll: FontBookLayout.maxSidebarScroll(idx, 740.0))
    st.sidebarScroll = rig.sidebar.position

    var running: bool = true
    var needsDraw: bool = true
    var lastHash: u64 = 0
    var lastTick: f64 = MetalUIRenderer.uptimeSeconds()
    for running && window.isOpen() limit 3_600_000 {
        let ev: UIEvent = window.waitEventLive(timeoutSeconds: rig.isAnimating() ? window.frameInterval() : 0.25) {
            drawFrame(window, dl, atlas, cf, idx, cov, st, inout lastHash, synchronous: true)
        }
        let now: f64 = MetalUIRenderer.uptimeSeconds()
        let dt: f32 = FloatMath.clamp((now - lastTick) as f32, lower: 0.001, upper: 0.05)
        lastTick = now
        let sz: Size = window.contentSize()
        if processEvent(ev, sz, idx, atlas, cov, inout st, inout rig, inout running, now: now, dt: dt) {
            needsDraw = true
        }
        for _ in 0..32 {
            let queued: UIEvent = window.pollEvent()
            if queued.kind == EventKind.none {
                break
            }
            if processEvent(queued, sz, idx, atlas, cov, inout st, inout rig, inout running, now: now, dt: dt) {
                needsDraw = true
            }
        }
        if FontBookInput.stepAnimations(idx, cov, inout st, inout rig, w: sz.width, h: sz.height, dt: dt) {
            needsDraw = true
        }
        if needsDraw {
            drawFrame(window, dl, atlas, cf, idx, cov, st, inout lastHash)
            needsDraw = false
        }
    }
    0
}
