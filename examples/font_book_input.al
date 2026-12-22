/// Input, direct drag-to-scroll, SwiftUI `ScrollConfig`, and 120 Hz spring animation controller
/// for `examples/ui_font_book.al`.
proven mod examples.font_book_input

use al.std.graphics.font.font
use al.std.graphics.font.font_discovery
use al.std.graphics.font.font_io
use al.std.graphics.font.font_raster
use al.std.graphics.font.unicode_map
use al.std.math.float_math
use al.std.math.geometry
use al.std.ui.core.input
use al.std.ui.motion.animation
use al.std.ui.motion.scroll_metrics
use al.std.ui.motion.scroll_physics
use examples.font_book_views

/// Sidebar + sample-specimen scroll axes (`30` scalar slots `<= 32`).
pub struct ScrollPair {
    pub var sidebar: SmoothScrollAxis
    pub var sample: SmoothScrollAxis

    /// Creates both scroll axes with SwiftUI `.basedOnSize` bounce behavior.
    pub static fun initial() -> ScrollPair {
        let cfg = ScrollConfig.custom(bounce: ScrollBounceBehavior.basedOnSize)
        ScrollPair(
            sidebar: SmoothScrollAxis.initial(0.0, config: cfg),
            sample: SmoothScrollAxis.initial(0.0, config: cfg)
        )
    }
}

/// Character-grid scroll axis + tab-switch spring animation state (`18` scalar slots `<= 32`).
pub struct GridTabRig {
    pub var axis: SmoothScrollAxis
    pub var pos: f32
    pub var vel: f32
    pub var animating: bool

    /// Creates a settled character-grid axis and tab spring aligned to tab `1`.
    pub static fun initial() -> GridTabRig {
        let cfg = ScrollConfig.custom(bounce: ScrollBounceBehavior.basedOnSize)
        GridTabRig(axis: SmoothScrollAxis.initial(0.0, config: cfg), pos: 1.0, vel: 0.0, animating: false)
    }
}

/// Interactive input, font-selection, drag-to-scroll, and animation helpers for Font Book.
pub struct FontBookInput {
    private static fun isArial(_ buf: Span<u8>, len: usize) -> bool {
        len == 5 && buf[0] == 'A' && buf[1] == 'r' && buf[2] == 'i' && buf[3] == 'a' && buf[4] == 'l'
    }

    private static fun isRegular(_ buf: Span<u8>, len: usize) -> bool {
        len == 7 && buf[0] == 'R' && buf[1] == 'e' && buf[2] == 'g' && buf[3] == 'u' && buf[4] == 'l' && buf[5] == 'a' && buf[6] == 'r'
    }

    /// Picks a rich multi-style default Typeface family (`Arial` or first family with `>= 3` faces).
    pub static fun pickDefaultFamily(_ idx: SystemFontIndex) -> u32 {
        let n: u32 = idx.familyCount()
        var nameBuf = Span<u8>(capacity: 64)
        for i in 0..(n as usize) {
            if FontBookInput.isArial(nameBuf, len: idx.familyName(i as u32, &nameBuf)) {
                return i as u32
            }
        }
        for i in 0..(n as usize) {
            if idx.faceCount(familyIdx: i as u32) >= 3 {
                return i as u32
            }
        }
        0
    }

    /// Picks the `"Regular"` face inside `familyIdx`, falling back to face `0`.
    pub static fun pickDefaultFace(_ idx: SystemFontIndex, familyIdx: u32) -> u32 {
        let fc: u32 = idx.faceCount(familyIdx: familyIdx)
        var buf = Span<u8>(capacity: 48)
        for i in 0..(fc as usize) {
            if FontBookInput.isRegular(buf, len: idx.faceStyleName(familyIdx: familyIdx, faceIdx: i as u32, &buf)) {
                return i as u32
            }
        }
        0
    }

    /// Memory-maps the selected font face, rebuilds Unicode coverage, and binds it into `atlas` slot `1`.
    pub static fun reloadSelectedFace(
        _ idx: SystemFontIndex, _ atlas: FontAtlas, _ cov: UnicodeCoverage,
        st: inout FontBookState, panes: inout ScrollPair, gridRig: inout GridTabRig
    ) {
        let data: FontData = do {
            try idx.loadFontData(familyIdx: st.familyIdx, faceIdx: st.faceIdx)
        } catch _ {
            do { try FontCatalog.load(.system) } catch _ { return }
        }
        let face: FontFace = do { try FontFace.parse(consume data) } catch _ { return }
        st.faceUpem = face.unitsPerEm
        st.faceAsc = face.ascender
        st.faceDesc = face.descender
        st.faceCap = face.capHeight
        st.faceGlyphs = face.glyphCount
        cov.reload(face)
        atlas.setPreviewFace(consume face)
        gridRig.axis.jumpImmediate(to: 0.0, maxScroll: 0.0)
        panes.sample.jumpImmediate(to: 0.0, maxScroll: 0.0)
        st.gridScroll = 0.0
        st.sampleScroll = 0.0
        st.selectedCharIdx = 0
    }

    /// Scrubs the Unicode minimap to vertical pointer position `y` (1:1 immediate while dragging).
    pub static fun scrubMinimap(_ cov: UnicodeCoverage, st: inout FontBookState, gridRig: inout GridTabRig, y: f32, w: f32, h: f32) {
        let mm: Rect = FontBookLayout.minimapRect(w, h)
        let grid: Rect = FontBookLayout.gridRect(w, h)
        let innerTop: f32 = mm.y + 12.0
        let innerH: f32 = FloatMath.max(mm.height - 24.0, 1.0)
        let frac: f32 = FloatMath.clamp((y - innerTop) / innerH, lower: 0.0, upper: 0.999)
        let targetIdx: u32 = cov.jumpIndexForBucket(FloatMath.floor(frac * 256.0) as u32)
        let cols: u32 = FontBookLayout.gridCols(grid.width)
        let row: u32 = cols == 0 ? 0 : (targetIdx / cols)
        let maxG: f32 = FontBookLayout.maxGridScroll(cov, cols: cols, gridH: grid.height)
        gridRig.axis.jumpImmediate(to: (row as f32) * FontBookLayout.cellPitch(), maxScroll: maxG)
        st.gridScroll = gridRig.axis.position
        st.selectedCharIdx = targetIdx < cov.count() ? targetIdx : 0
    }

    private static fun hitStylePill(_ idx: SystemFontIndex, st: FontBookState, x: f32, y: f32, w: f32) -> i32 {
        if y < 50.0 || y > 74.0 {
            return -1
        }
        let fc: u32 = idx.faceCount(familyIdx: st.familyIdx)
        var px: f32 = FontBookLayout.sidebarW() + 58.0
        var styBuf = Span<u8>(capacity: 48)
        for i in 0..(fc <= 10 ? (fc as usize) : 10) {
            let sl: usize = idx.faceStyleName(familyIdx: st.familyIdx, faceIdx: i as u32, &styBuf)
            let pillW: f32 = FloatMath.clamp((sl as f32) * 7.2 + 22.0, lower: 58.0, upper: 150.0)
            if px + pillW > w - 120.0 {
                break
            }
            if x >= px && x <= px + pillW {
                return i as i32
            }
            px = px + pillW + 8.0
        }
        -1
    }

    private static fun startDrag(st: inout FontBookState, pane: u32, y: f32) {
        st.draggingContent = pane
        st.dragLastY = y
        st.dragMoved = false
    }

    private static fun handleTab1Down(_ cov: UnicodeCoverage, st: inout FontBookState, gridRig: inout GridTabRig, x: f32, y: f32, w: f32, h: f32) {
        if FontBookLayout.minimapRect(w, h).contains(x: x, y: y) {
            st.draggingMinimap = true
            FontBookInput.scrubMinimap(cov, &st, &gridRig, y: y, w: w, h: h)
            return
        }
        if FontBookLayout.gridRect(w, h).contains(x: x, y: y) {
            FontBookInput.startDrag(&st, pane: 3, y: y)
        }
    }

    /// Handles pointer press across sidebar, segmented control, style pills, minimap, and scrollable content.
    pub static fun onPointerDown(
        _ idx: SystemFontIndex, _ cov: UnicodeCoverage, st: inout FontBookState,
        gridRig: inout GridTabRig, x: f32, y: f32, w: f32, h: f32
    ) -> bool {
        if x < FontBookLayout.sidebarW() && y >= 43.0 {
            FontBookInput.startDrag(&st, pane: 1, y: y)
            return false
        }
        let seg: Rect = FontBookLayout.segRect(w)
        if seg.contains(x: x, y: y) {
            let nextTab: u32 = x < (seg.x + seg.width * 0.5) ? 0 : 1
            if nextTab != st.activeTab {
                st.activeTab = nextTab
                gridRig.animating = true
            }
            return false
        }
        let pill: i32 = FontBookInput.hitStylePill(idx, st: st, x: x, y: y, w: w)
        if pill >= 0 && (pill as u32) != st.faceIdx {
            st.faceIdx = pill as u32
            return true
        }
        if st.activeTab == 0 && y >= FontBookLayout.headerH() {
            FontBookInput.startDrag(&st, pane: 2, y: y)
        }
        else if st.activeTab == 1 {
            FontBookInput.handleTab1Down(cov, &st, &gridRig, x: x, y: y, w: w, h: h)
        }
        false
    }

    /// Handles live 1:1 pointer dragging across sidebar, sample specimen, or character grid.
    pub static fun onDragMove(
        _ idx: SystemFontIndex, _ cov: UnicodeCoverage, st: inout FontBookState,
        panes: inout ScrollPair, gridRig: inout GridTabRig, y: f32, w: f32, h: f32, dt: f32
    ) {
        let dy: f32 = st.dragLastY - y
        st.dragLastY = y
        if FloatMath.abs(dy) > 0.5 {
            st.dragMoved = true
        }
        if st.draggingContent == 1 {
            panes.sidebar.dragBy(delta: dy, dt: dt, maxScroll: FontBookLayout.maxSidebarScroll(idx, h), viewportExtent: FloatMath.max(h - 43.0, 120.0))
            st.sidebarScroll = panes.sidebar.position
        } else if st.draggingContent == 2 {
            let viewH: f32 = FloatMath.max(h - FontBookLayout.headerH(), 120.0)
            panes.sample.dragBy(delta: dy, dt: dt, maxScroll: FloatMath.max(FontBookViews.sampleContentHeight(st) - viewH, 0.0), viewportExtent: viewH)
            st.sampleScroll = panes.sample.position
        } else if st.draggingContent == 3 {
            let grid: Rect = FontBookLayout.gridRect(w, h)
            let maxG: f32 = FontBookLayout.maxGridScroll(cov, cols: FontBookLayout.gridCols(grid.width), gridH: grid.height)
            gridRig.axis.dragBy(delta: dy, dt: dt, maxScroll: maxG, viewportExtent: grid.height)
            st.gridScroll = gridRig.axis.position
        }
    }

    private static fun releaseSidebar(_ idx: SystemFontIndex, st: inout FontBookState, panes: inout ScrollPair, y: f32, h: f32, moved: bool) -> bool {
        if moved {
            panes.sidebar.endDrag(maxScroll: FontBookLayout.maxSidebarScroll(idx, h), viewportExtent: FloatMath.max(h - 43.0, 120.0))
            return false
        }
        let row = FloatMath.floor((y - 49.0 + st.sidebarScroll) / FontBookLayout.rowH()) as i32
        if row >= 0 && (row as u32) < idx.familyCount() && (row as u32) != st.familyIdx {
            st.familyIdx = row as u32
            st.faceIdx = FontBookInput.pickDefaultFace(idx, familyIdx: row as u32)
            return true
        }
        false
    }

    private static fun releaseGrid(_ cov: UnicodeCoverage, st: inout FontBookState, gridRig: inout GridTabRig, x: f32, y: f32, w: f32, h: f32, moved: bool) {
        let grid: Rect = FontBookLayout.gridRect(w, h)
        if moved {
            gridRig.axis.endDrag(maxScroll: FontBookLayout.maxGridScroll(cov, cols: FontBookLayout.gridCols(grid.width), gridH: grid.height), viewportExtent: grid.height)
            return
        }
        let pitch: f32 = FontBookLayout.cellPitch()
        let cols: u32 = FontBookLayout.gridCols(grid.width)
        let col = FloatMath.floor((x - grid.x - 16.0) / pitch) as i32
        let row = FloatMath.floor((y - grid.y - 14.0 + st.gridScroll) / pitch) as i32
        if col >= 0 && row >= 0 && (col as u32) < cols {
            let ci: u32 = (row as u32) *% cols +% (col as u32)
            if ci < cov.count() {
                st.selectedCharIdx = ci
            }
        }
    }

    /// Handles pointer release: completes selection click OR hands drag velocity off to Cates momentum / elastic snap.
    pub static fun onPointerUp(
        _ idx: SystemFontIndex, _ cov: UnicodeCoverage, st: inout FontBookState,
        panes: inout ScrollPair, gridRig: inout GridTabRig, x: f32, y: f32, w: f32, h: f32
    ) -> bool {
        let pane: u32 = st.draggingContent
        let moved: bool = st.dragMoved
        st.draggingMinimap = false
        st.draggingContent = 0
        st.dragMoved = false
        if pane == 1 {
            return FontBookInput.releaseSidebar(idx, &st, &panes, y: y, h: h, moved: moved)
        }
        if pane == 2 && moved {
            let viewH: f32 = FloatMath.max(h - FontBookLayout.headerH(), 120.0)
            panes.sample.endDrag(maxScroll: FloatMath.max(FontBookViews.sampleContentHeight(st) - viewH, 0.0), viewportExtent: viewH)
        } else if pane == 3 {
            FontBookInput.releaseGrid(cov, &st, &gridRig, x: x, y: y, w: w, h: h, moved: moved)
        }
        false
    }

    /// Routes trackpad & mouse-wheel scroll events into the hovered pane's `SmoothScrollAxis`.
    pub static fun onScroll(
        _ ev: UIEvent, _ idx: SystemFontIndex, _ cov: UnicodeCoverage, st: inout FontBookState,
        panes: inout ScrollPair, gridRig: inout GridTabRig, w: f32, h: f32, now: f64
    ) {
        let precise: bool = ev.isPreciseScroll()
        let ph: u32 = ev.scrollPhase()
        let mph: u32 = ev.scrollMomentumPhase()
        if ev.x < FontBookLayout.sidebarW() {
            panes.sidebar.onScrollEvent(deltaY: ev.deltaY, precise: precise, phase: ph, momentumPhase: mph, nowSeconds: now, maxScroll: FontBookLayout.maxSidebarScroll(idx, h), viewportExtent: FloatMath.max(h - 43.0, 120.0))
            st.sidebarScroll = panes.sidebar.position
            return
        }
        if st.activeTab == 0 {
            let viewH: f32 = FloatMath.max(h - FontBookLayout.headerH(), 120.0)
            panes.sample.onScrollEvent(deltaY: ev.deltaY, precise: precise, phase: ph, momentumPhase: mph, nowSeconds: now, maxScroll: FloatMath.max(FontBookViews.sampleContentHeight(st) - viewH, 0.0), viewportExtent: viewH)
            st.sampleScroll = panes.sample.position
            return
        }
        let grid: Rect = FontBookLayout.gridRect(w, h)
        gridRig.axis.onScrollEvent(deltaY: ev.deltaY, precise: precise, phase: ph, momentumPhase: mph, nowSeconds: now, maxScroll: FontBookLayout.maxGridScroll(cov, cols: FontBookLayout.gridCols(grid.width), gridH: grid.height), viewportExtent: grid.height)
        st.gridScroll = gridRig.axis.position
    }

    /// Advances all scroll momentum, elastic rubber-band spring-backs, and the segmented control spring by `dt`.
    pub static fun stepAnimations(
        _ idx: SystemFontIndex, _ cov: UnicodeCoverage, st: inout FontBookState,
        panes: inout ScrollPair, gridRig: inout GridTabRig, w: f32, h: f32, dt: f32
    ) -> bool {
        var moved = false
        if panes.sidebar.tick(dt: dt, maxScroll: FontBookLayout.maxSidebarScroll(idx, h), viewportExtent: FloatMath.max(h - 43.0, 120.0)) {
            st.sidebarScroll = panes.sidebar.position
            moved = true
        }
        let viewH: f32 = FloatMath.max(h - FontBookLayout.headerH(), 120.0)
        if panes.sample.tick(dt: dt, maxScroll: FloatMath.max(FontBookViews.sampleContentHeight(st) - viewH, 0.0), viewportExtent: viewH) {
            st.sampleScroll = panes.sample.position
            moved = true
        }
        let grid: Rect = FontBookLayout.gridRect(w, h)
        if gridRig.axis.tick(dt: dt, maxScroll: FontBookLayout.maxGridScroll(cov, cols: FontBookLayout.gridCols(grid.width), gridH: grid.height), viewportExtent: grid.height) {
            st.gridScroll = gridRig.axis.position
            moved = true
        }
        if gridRig.animating {
            let tgt: f32 = st.activeTab == 1 ? 1.0 : 0.0
            let ev: Point2D = SpringSolver.evaluate(SpringParameters.response(0.24, dampingFraction: 0.92), displacement: gridRig.pos - tgt, velocity: gridRig.vel, elapsed: dt)
            gridRig.pos = tgt + ev.x
            gridRig.vel = ev.y
            if FloatMath.abs(ev.x) < 0.002 && FloatMath.abs(ev.y) < 0.01 {
                gridRig.pos = tgt
                gridRig.vel = 0.0
                gridRig.animating = false
            }
            st.tabSlide = gridRig.pos
            moved = true
        }
        moved
    }
}

test "ScrollPair and GridTabRig initialize settled at origin/tab 1" {
    let panes: ScrollPair = ScrollPair.initial()
    let rig: GridTabRig = GridTabRig.initial()
    expect(panes.sidebar.position == 0.0 && panes.sample.position == 0.0)
    expect(!panes.sidebar.isAnimating() && !panes.sample.isAnimating())
    expect(rig.axis.position == 0.0 && rig.pos == 1.0 && !rig.animating)
}
