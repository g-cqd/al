/// Native macOS System Font Book & Interactive Unicode Minimap Explorer (`examples/ui_font_book.al`).
///
/// Honors native display refresh rate (`NSScreen.maximumFramesPerSecond`, 120 Hz ProMotion / 60 Hz)
/// with reverse-engineered AppKit scroll physics (Cates quartic inertia, rapid-flick wheel acceleration,
/// `c = 0.55` hyperbolic rubber-band, analytical ProMotion spring-back & spring-animated tab indicator)
/// and L1-resident concentric corner propagation across descendants and stacked layers.
mod examples.ui_font_book

use al.std.ui.animation
use al.std.ui.concentric
use al.std.ui.float_math
use al.std.ui.font
use al.std.ui.font_discovery
use al.std.ui.font_io
use al.std.ui.font_raster
use al.std.ui.geometry
use al.std.ui.input
use al.std.ui.metal_renderer
use al.std.ui.render
use al.std.ui.scroll_physics
use al.std.ui.unicode_map
use al.std.ui.window
use examples.font_book_views

private struct ScrollRig {
    var sidebar: SmoothScrollAxis
    var sample: SmoothScrollAxis
    var grid: SmoothScrollAxis
    var tabSpringPos: f32
    var tabSpringVel: f32
    var tabAnimating: bool
}

private fun isArial(_ buf: Span<u8>, len: usize) -> bool {
    len == 5 && buf[0] == 65 && buf[1] == 114 && buf[2] == 105 && buf[3] == 97 && buf[4] == 108
}
private fun isRegular(_ buf: Span<u8>, len: usize) -> bool {
    len == 7 && buf[0] == 82 && buf[1] == 101 && buf[2] == 103 && buf[3] == 117 && buf[4] == 108 && buf[5] == 97 && buf[6] == 114
}
private fun pickDefaultFamily(_ idx: SystemFontIndex) -> u32 {
    let n: u32 = idx.familyCount()
    var nameBuf = Span<u8>(capacity: 64)
    for i in 0..(n as usize) {
        if isArial(nameBuf, len: idx.familyName(i as u32, mut nameBuf)) { return i as u32 }
    }
    for i in 0..(n as usize) {
        if idx.faceCount(familyIdx: i as u32) >= 3 { return i as u32 }
    }
    0
}
private fun pickDefaultFace(_ idx: SystemFontIndex, familyIdx: u32) -> u32 {
    let fc: u32 = idx.faceCount(familyIdx: familyIdx)
    var buf = Span<u8>(capacity: 48)
    for i in 0..(fc as usize) {
        if isRegular(buf, len: idx.faceStyleName(familyIdx: familyIdx, faceIdx: i as u32, mut buf)) { return i as u32 }
    }
    0
}

private fun reloadSelectedFace(_ idx: SystemFontIndex, _ atlas: FontAtlas, _ cov: UnicodeCoverage, mut st: FontBookState, mut rig: ScrollRig) {
    let data: FontData = do {
        try idx.loadFontData(familyIdx: st.familyIdx, faceIdx: st.faceIdx)
    } catch _ {
        do { try FontCatalog.load(.system) } catch _ { return }
    }
    let face: FontFace = do { try FontFace.parse(move data) } catch _ { return }
    st.faceUpem = face.unitsPerEm
    st.faceAsc = face.ascender
    st.faceDesc = face.descender
    st.faceCap = face.capHeight
    st.faceGlyphs = face.glyphCount
    cov.reload(face)
    atlas.setPreviewFace(move face)
    rig.grid.jumpImmediate(to: 0.0, maxScroll: 0.0)
    rig.sample.jumpImmediate(to: 0.0, maxScroll: 0.0)
    st.gridScroll = 0.0
    st.sampleScroll = 0.0
    st.selectedCharIdx = 0
}

private fun scrubMinimap(_ cov: UnicodeCoverage, mut st: FontBookState, mut rig: ScrollRig, y: f32, w: f32, h: f32, animated: bool) {
    let mm: Rect = FontBookLayout.minimapRect(w, h)
    let grid: Rect = FontBookLayout.gridRect(w, h)
    let innerTop: f32 = mm.y + 8.0
    let innerH: f32 = FloatMath.max(mm.height - 16.0, 1.0)
    let frac: f32 = FloatMath.clamp((y - innerTop) / innerH, lower: 0.0, upper: 0.999)
    let targetIdx: u32 = cov.jumpIndexForBucket(FloatMath.floor(frac * 256.0) as u32)
    let cols: u32 = FontBookLayout.gridCols(grid.width)
    let row: u32 = cols == 0 ? 0 : (targetIdx / cols)
    let maxG: f32 = FontBookLayout.maxGridScroll(cov, cols: cols, gridH: grid.height)
    let targetY: f32 = (row as f32) * FontBookLayout.cellPitch()
    if animated {
        rig.grid.animateTo(target: targetY, maxScroll: maxG)
    } else {
        rig.grid.jumpImmediate(to: targetY, maxScroll: maxG)
        st.gridScroll = rig.grid.position
    }
    st.selectedCharIdx = targetIdx < cov.count() ? targetIdx : 0
}

private fun hitStylePill(_ idx: SystemFontIndex, st: FontBookState, x: f32, y: f32, w: f32) -> i32 {
    if y < 50.0 || y > 74.0 { return -1 }
    let fc: u32 = idx.faceCount(familyIdx: st.familyIdx)
    var px: f32 = FontBookLayout.sidebarW() + 58.0
    var styBuf = Span<u8>(capacity: 48)
    for i in 0..(fc <= 10 ? (fc as usize) : 10) {
        let sl: usize = idx.faceStyleName(familyIdx: st.familyIdx, faceIdx: i as u32, mut styBuf)
        let pillW: f32 = FloatMath.clamp((sl as f32) * 7.2 + 22.0, lower: 58.0, upper: 150.0)
        if px + pillW > w - 120.0 { break }
        if x >= px && x <= px + pillW { return i as i32 }
        px = px + pillW + 8.0
    }
    -1
}

private fun handleCharactersClick(_ cov: UnicodeCoverage, mut st: FontBookState, mut rig: ScrollRig, x: f32, y: f32, w: f32, h: f32) {
    let mm: Rect = FontBookLayout.minimapRect(w, h)
    if mm.contains(x: x, y: y) {
        st.draggingMinimap = true
        scrubMinimap(cov, mut st, mut rig, y: y, w: w, h: h, animated: true)
        return
    }
    let grid: Rect = FontBookLayout.gridRect(w, h)
    if !grid.contains(x: x, y: y) { return }
    let pitch: f32 = FontBookLayout.cellPitch()
    let cols: u32 = FontBookLayout.gridCols(grid.width)
    let col: u32 = FloatMath.max(FloatMath.floor((x - grid.x) / pitch), 0.0) as u32
    let row: u32 = FloatMath.max(FloatMath.floor((y - grid.y + st.gridScroll) / pitch), 0.0) as u32
    let ci: u32 = row *% cols +% col
    if col < cols && ci < cov.count() { st.selectedCharIdx = ci }
}

private fun handleClick(
    _ idx: SystemFontIndex, _ cov: UnicodeCoverage, mut st: FontBookState, mut rig: ScrollRig, x: f32, y: f32, w: f32, h: f32
) -> bool {
    if x < FontBookLayout.sidebarW() && y >= 44.0 {
        let row: i32 = FloatMath.floor((y - 44.0 + st.sidebarScroll) / FontBookLayout.rowH()) as i32
        if row >= 0 && (row as u32) < idx.familyCount() && (row as u32) != st.familyIdx {
            st.familyIdx = row as u32
            st.faceIdx = pickDefaultFace(idx, familyIdx: row as u32)
            return true
        }
        return false
    }
    let seg: Rect = FontBookLayout.segRect(w)
    if seg.contains(x: x, y: y) {
        let nextTab: u32 = x < (seg.x + seg.width * 0.5) ? 0 : 1
        if nextTab != st.activeTab {
            st.activeTab = nextTab
            rig.tabAnimating = true
        }
        return false
    }
    let pill: i32 = hitStylePill(idx, st: st, x: x, y: y, w: w)
    if pill >= 0 && (pill as u32) != st.faceIdx {
        st.faceIdx = pill as u32
        return true
    }
    if st.activeTab == 1 { handleCharactersClick(cov, mut st, mut rig, x: x, y: y, w: w, h: h) }
    false
}

private fun handleScroll(
    _ ev: UIEvent, _ idx: SystemFontIndex, _ cov: UnicodeCoverage, mut st: FontBookState, mut rig: ScrollRig, w: f32, h: f32, now: f64
) {
    let precise: bool = ev.isPreciseScroll()
    let ph: u32 = ev.scrollPhase()
    let mph: u32 = ev.scrollMomentumPhase()
    if ev.x < FontBookLayout.sidebarW() {
        rig.sidebar.onScrollEvent(deltaY: ev.deltaY, precise: precise, phase: ph, momentumPhase: mph, nowSeconds: now, maxScroll: FontBookLayout.maxSidebarScroll(idx, h), viewportExtent: FloatMath.max(h - 46.0, 120.0))
        st.sidebarScroll = rig.sidebar.position
        return
    }
    if st.activeTab == 0 {
        let viewH: f32 = FloatMath.max(h - FontBookLayout.headerH(), 120.0)
        let maxSamp: f32 = FloatMath.max(FontBookViews.sampleContentHeight(st) - viewH, 0.0)
        rig.sample.onScrollEvent(deltaY: ev.deltaY, precise: precise, phase: ph, momentumPhase: mph, nowSeconds: now, maxScroll: maxSamp, viewportExtent: viewH)
        st.sampleScroll = rig.sample.position
        return
    }
    let grid: Rect = FontBookLayout.gridRect(w, h)
    let maxG: f32 = FontBookLayout.maxGridScroll(cov, cols: FontBookLayout.gridCols(grid.width), gridH: grid.height)
    rig.grid.onScrollEvent(deltaY: ev.deltaY, precise: precise, phase: ph, momentumPhase: mph, nowSeconds: now, maxScroll: maxG, viewportExtent: grid.height)
    st.gridScroll = rig.grid.position
}

private fun stepAnimations(_ idx: SystemFontIndex, _ cov: UnicodeCoverage, mut st: FontBookState, mut rig: ScrollRig, w: f32, h: f32, dt: f32) -> bool {
    var moved: bool = false
    if rig.sidebar.tick(dt: dt, maxScroll: FontBookLayout.maxSidebarScroll(idx, h), viewportExtent: FloatMath.max(h - 46.0, 120.0)) {
        st.sidebarScroll = rig.sidebar.position
        moved = true
    }
    let viewH: f32 = FloatMath.max(h - FontBookLayout.headerH(), 120.0)
    if rig.sample.tick(dt: dt, maxScroll: FloatMath.max(FontBookViews.sampleContentHeight(st) - viewH, 0.0), viewportExtent: viewH) {
        st.sampleScroll = rig.sample.position
        moved = true
    }
    let grid: Rect = FontBookLayout.gridRect(w, h)
    let maxG: f32 = FontBookLayout.maxGridScroll(cov, cols: FontBookLayout.gridCols(grid.width), gridH: grid.height)
    if rig.grid.tick(dt: dt, maxScroll: maxG, viewportExtent: grid.height) {
        st.gridScroll = rig.grid.position
        moved = true
    }
    if rig.tabAnimating {
        let tgt: f32 = st.activeTab == 1 ? 1.0 : 0.0
        let ev: Point2D = SpringSolver.evaluate(SpringParameters.response(0.24, dampingFraction: 0.92), displacement: rig.tabSpringPos - tgt, velocity: rig.tabSpringVel, elapsed: dt)
        rig.tabSpringPos = tgt + ev.x
        rig.tabSpringVel = ev.y
        if FloatMath.abs(ev.x) < 0.002 && FloatMath.abs(ev.y) < 0.01 {
            rig.tabSpringPos = tgt
            rig.tabSpringVel = 0.0
            rig.tabAnimating = false
        }
        st.tabSlide = rig.tabSpringPos
        moved = true
    }
    moved
}

private fun isAnyAnimating(_ rig: ScrollRig) -> bool {
    rig.sidebar.isAnimating() || rig.sample.isAnimating() || rig.grid.isAnimating() || rig.tabAnimating
}

private fun drawFrame(
    _ window: NativeWindow, _ dl: DisplayList, _ atlas: FontAtlas, _ cf: ConcentricField,
    _ idx: SystemFontIndex, _ cov: UnicodeCoverage, _ st: FontBookState,
    mut lastHash: u64, synchronous: bool = false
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
    if !synchronous && hsh == lastHash { return }
    lastHash = hsh
    window.syncFontAtlas(atlas)
    let _ok: bool = window.present(dl, clearRed: 0.06, clearGreen: 0.06, clearBlue: 0.08, synchronous: synchronous)
}

private fun isQuitEvent(_ ev: UIEvent) -> bool {
    ev.kind == EventKind.windowClosed() || (ev.kind == EventKind.keyDown() && ev.keyCode == KeyCode.escape())
}

private fun processEvent(
    _ ev: UIEvent, _ sz: Size, _ idx: SystemFontIndex, _ atlas: FontAtlas, _ cov: UnicodeCoverage,
    mut st: FontBookState, mut rig: ScrollRig, mut running: bool, now: f64
) -> bool {
    if isQuitEvent(ev) { running = false; return false }
    if ev.kind == EventKind.scroll() { handleScroll(ev, idx, cov, mut st, mut rig, w: sz.width, h: sz.height, now: now); return true }
    if ev.kind == EventKind.keyDown() && ev.keyCode == 48 {
        st.activeTab = st.activeTab == 0 ? 1 : 0
        rig.tabAnimating = true
        return true
    }
    if ev.kind == EventKind.pointerMoved() {
        st.hoverX = ev.x
        st.hoverY = ev.y
        if st.draggingMinimap && st.activeTab == 1 { scrubMinimap(cov, mut st, mut rig, y: ev.y, w: sz.width, h: sz.height, animated: false) }
        return true
    }
    if ev.kind == EventKind.pointerUp() { st.draggingMinimap = false; return false }
    if ev.kind == EventKind.pointerDown() {
        if handleClick(idx, cov, mut st, mut rig, x: ev.x, y: ev.y, w: sz.width, h: sz.height) {
            reloadSelectedFace(idx, atlas, cov, mut st, mut rig)
        }
        return true
    }
    false
}

/// Runs the native macOS System Font Book & Interactive Unicode Minimap Explorer at native display refresh rate.
pub fun main() -> i32
spec { effects io<window> } {
    let idx: SystemFontIndex = SystemFontIndex.scanMacOS()
    defer { idx.release() }
    if idx.familyCount() == 0 { return 1 }

    let uiData: FontData = do { try FontCatalog.load(.system) } catch _ { return 1 }
    let uiFace: FontFace = do { try FontFace.parse(move uiData) } catch _ { return 1 }
    let atlas: FontAtlas = FontAtlas(move uiFace, width: 2048, height: 2048)
    defer { atlas.release() }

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
    if !window.isValid() { return 1 }
    let _ready: bool = window.setFontAtlas(atlas)

    let defFam: u32 = pickDefaultFamily(idx)
    var st: FontBookState = FontBookState(
        familyIdx: defFam, faceIdx: pickDefaultFace(idx, familyIdx: defFam), activeTab: 1, tabSlide: 1.0,
        sidebarScroll: 0.0, sampleScroll: 0.0, gridScroll: 0.0,
        hoverX: -1.0, hoverY: -1.0, selectedCharIdx: 0, draggingMinimap: false,
        faceUpem: 2048, faceAsc: 1854, faceDesc: -434, faceCap: 1466, faceGlyphs: 0
    )
    var rig: ScrollRig = ScrollRig(
        sidebar: SmoothScrollAxis.initial(0.0), sample: SmoothScrollAxis.initial(0.0), grid: SmoothScrollAxis.initial(0.0),
        tabSpringPos: 1.0, tabSpringVel: 0.0, tabAnimating: false
    )
    reloadSelectedFace(idx, atlas, cov, mut st, mut rig)
    let initRowY: f32 = (st.familyIdx as f32) * FontBookLayout.rowH()
    rig.sidebar.jumpImmediate(to: initRowY - 120.0, maxScroll: FontBookLayout.maxSidebarScroll(idx, 740.0))
    st.sidebarScroll = rig.sidebar.position

    var running: bool = true
    var needsDraw: bool = true
    var lastHash: u64 = 0
    var lastTickTime: f64 = MetalUIRenderer.uptimeSeconds()
    for running && window.isOpen() limit 3_600_000 {
        let waitSec: f64 = isAnyAnimating(rig) ? window.frameInterval() : 0.25
        let ev: UIEvent = window.waitEventLive(timeoutSeconds: waitSec) {
            drawFrame(window, dl, atlas, cf, idx, cov, st, mut lastHash, synchronous: true)
        }
        let now: f64 = MetalUIRenderer.uptimeSeconds()
        let dt: f32 = FloatMath.clamp((now - lastTickTime) as f32, lower: 0.001, upper: 0.05)
        lastTickTime = now
        let sz: Size = window.contentSize()
        if processEvent(ev, sz, idx, atlas, cov, mut st, mut rig, mut running, now: now) { needsDraw = true }
        for _ in 0..32 {
            let queued: UIEvent = window.pollEvent()
            if queued.kind == EventKind.none() { break }
            if processEvent(queued, sz, idx, atlas, cov, mut st, mut rig, mut running, now: now) { needsDraw = true }
        }
        if stepAnimations(idx, cov, mut st, mut rig, w: sz.width, h: sz.height, dt: dt) { needsDraw = true }
        if needsDraw {
            drawFrame(window, dl, atlas, cf, idx, cov, st, mut lastHash)
            needsDraw = false
        }
    }
    0
}
