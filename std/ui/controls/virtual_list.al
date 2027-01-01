/// Virtualized O(visible) Desktop List (`al.std.ui.controls.virtual_list` — `BSOTA-57` / UI Track T3).
///
/// Backed directly by `VirtualWindow.visibleRangePoints`: scales to `100,000+` rows in `O(visible)`
/// nodes (`15-40` materialized rows, `0` per-row heap allocations), with macOS keyboard navigation
/// (`Up`/`Down`/`Home`/`End`/`PageUp`/`PageDown`), scroll-to-selected clamping, and proved bounds.
///
/// ```al
/// var st: VirtualListState = VirtualListState.make(totalRows: 100_000, rowHeightPt: 28.0, viewportHeightPt: 360.0)
/// let r: VisibleRange = st.visibleRange()
/// r.first == 0 && r.end <= 20 && r.end <= st.totalRows
/// ```
proven mod al.std.ui.controls.virtual_list

use al.std.core.protocols
use al.std.math.float_math
use al.std.ui.core.arena
use al.std.ui.core.input
use al.std.ui.core.theme
use al.std.ui.core.virtual_window
use al.std.ui.dsl.dsl
use al.std.ui.dsl.view

/// Extended navigation keycodes complementing `KeyCode` (`Home`, `End`, `PageUp`, `PageDown`).
pub struct ListNavKey: Sendable {
    pub static let home: u32 = 115
    pub static let pageUp: u32 = 116
    pub static let endKey: u32 = 119
    pub static let pageDown: u32 = 121
}

/// Zero-allocation retained state for `VirtualList` (`<= 1_000_000_000` uniform-height rows).
pub struct VirtualListState: Equatable, Sendable {
    /// Total logical row count (`0..1_000_000_000`).
    pub var totalRows: u32
    /// Uniform logical row height in points (clamped `>= 12.0`).
    pub var rowHeightPt: f32
    /// Viewport height in points (clamped `>= 0.0`).
    pub var viewportHeightPt: f32
    /// Current vertical scroll offset in points (`[0.0, maxScrollPt()]`).
    pub var scrollOffsetPt: f32
    /// Currently selected row index (`0xFFFF_FFFF` when empty/unselected).
    pub var selectedRow: u32
    /// Overscan rows above & below the visible viewport (`0..64`).
    pub var overscan: u32

    /// No-selection sentinel (`0xFFFF_FFFF`).
    pub static let noSelection: u32 = 0xFFFF_FFFF

    /// Constructs a sanitized `VirtualListState` with valid row/viewport/overscan invariants.
    pub static fun make(
        totalRows: u32,
        rowHeightPt: f32 = 28.0,
        viewportHeightPt: f32 = 360.0,
        overscan: u32 = 2
    ) -> VirtualListState
    spec { effects no_alloc, no_recursion } {
        let rows: u32 = totalRows > 1_000_000_000 ? 1_000_000_000 : totalRows
        let rh: f32 = FloatMath.clamp(FloatMath.sanitize(rowHeightPt, fallback: 28.0), lower: 12.0, upper: 1024.0)
        let vp: f32 = FloatMath.clamp(FloatMath.sanitize(viewportHeightPt, fallback: 360.0), lower: 0.0, upper: 100_000.0)
        let os: u32 = overscan > 64 ? 64 : overscan
        VirtualListState(
            totalRows: rows,
            rowHeightPt: rh,
            viewportHeightPt: vp,
            scrollOffsetPt: 0.0,
            selectedRow: rows > 0 ? 0 : VirtualListState.noSelection,
            overscan: os
        )
    }

    /// Computes the maximum valid vertical scroll offset in logical points.
    pub fun maxScrollPt() -> f32
    spec { effects no_alloc, no_recursion } {
        let rh: f32 = FloatMath.clamp(FloatMath.sanitize(self.rowHeightPt, fallback: 28.0), lower: 12.0, upper: 1024.0)
        let vp: f32 = FloatMath.clamp(FloatMath.sanitize(self.viewportHeightPt, fallback: 0.0), lower: 0.0, upper: 100_000.0)
        let content: f32 = (self.totalRows as f32) * rh
        content > vp ? (content - vp) : 0.0
    }

    /// Computes the formally bounded visible row range `[first, end)` via `VirtualWindow.visibleRangePoints`.
    pub fun visibleRange() -> VisibleRange
    spec {
        effects no_alloc, no_recursion
        requires self.totalRows <= 1_000_000_000 && self.overscan <= 64
        ensures result.first <= result.end && result.end <= self.totalRows
    } {
        VirtualWindow.visibleRangePoints(
            scrollOffset: self.scrollOffsetPt,
            viewportHeight: self.viewportHeightPt,
            rowHeight: self.rowHeightPt,
            itemCount: self.totalRows,
            overscan: self.overscan
        )
    }

    /// Scrolls by `deltaPt` logical points, clamping strictly to `[0.0, maxScrollPt()]`.
    pub mutating fun scrollBy(deltaPt: f32)
    spec { effects no_alloc, no_recursion } {
        let next: f32 = FloatMath.sanitize(self.scrollOffsetPt, fallback: 0.0) + FloatMath.sanitize(deltaPt, fallback: 0.0)
        self.scrollOffsetPt = FloatMath.clamp(next, lower: 0.0, upper: self.maxScrollPt())
    }

    /// Minimally adjusts `scrollOffsetPt` so `selectedRow` is completely visible inside the viewport.
    pub mutating fun ensureSelectedVisible()
    spec { effects no_alloc, no_recursion } {
        if self.totalRows == 0 || self.selectedRow >= self.totalRows { return }
        let rh: f32 = FloatMath.clamp(FloatMath.sanitize(self.rowHeightPt, fallback: 28.0), lower: 12.0, upper: 1024.0)
        let vp: f32 = FloatMath.clamp(FloatMath.sanitize(self.viewportHeightPt, fallback: 0.0), lower: 0.0, upper: 100_000.0)
        let rowTop: f32 = (self.selectedRow as f32) * rh
        let rowBot: f32 = rowTop + rh
        let maxS: f32 = self.maxScrollPt()
        var off: f32 = FloatMath.clamp(FloatMath.sanitize(self.scrollOffsetPt, fallback: 0.0), lower: 0.0, upper: maxS)
        if rowTop < off { off = rowTop }
        else if vp >= rh && rowBot > off + vp { off = rowBot - vp }
        self.scrollOffsetPt = FloatMath.clamp(off, lower: 0.0, upper: maxS)
    }

    /// Selects `row` (clamped to `[0, totalRows - 1]`) and scrolls it into view.
    pub mutating fun selectRow(_ row: u32)
    spec { effects no_alloc, no_recursion } {
        if self.totalRows == 0 {
            self.selectedRow = VirtualListState.noSelection
            return
        }
        self.selectedRow = row < self.totalRows ? row : (self.totalRows -% 1)
        self.ensureSelectedVisible()
    }

    private fun pageStepRows() -> u32
    spec { effects no_alloc, no_recursion } {
        let rh: f32 = FloatMath.clamp(FloatMath.sanitize(self.rowHeightPt, fallback: 28.0), lower: 12.0, upper: 1024.0)
        let vp: f32 = FloatMath.clamp(FloatMath.sanitize(self.viewportHeightPt, fallback: 28.0), lower: rh, upper: 100_000.0)
        let n = FloatMath.roundToInt32(vp / rh)
        n > 1 ? (n as u32) : 1
    }

    private fun nextRowForKey(keyCode: u32, cur: u32, last: u32, step: u32) -> u32
    spec { effects no_alloc, no_recursion } {
        if keyCode == KeyCode.arrowDown { return cur < last ? (cur +% 1) : last }
        if keyCode == KeyCode.arrowUp { return cur > 0 ? (cur -% 1) : 0 }
        if keyCode == ListNavKey.home { return 0 }
        if keyCode == ListNavKey.endKey { return last }
        if keyCode == ListNavKey.pageDown { return cur +% step <= last ? (cur +% step) : last }
        keyCode == ListNavKey.pageUp ? (cur > step ? (cur -% step) : 0) : VirtualListState.noSelection
    }

    /// Handles `Up`/`Down`/`Home`/`End`/`PageUp`/`PageDown` navigation and clamps selection + scroll.
    pub mutating fun handleKey(keyCode: u32) -> bool
    spec { effects no_alloc, no_recursion } {
        if self.totalRows == 0 { return false }
        let cur: u32 = self.selectedRow < self.totalRows ? self.selectedRow : 0
        let target: u32 = self.nextRowForKey(keyCode: keyCode, cur: cur, last: self.totalRows -% 1, step: self.pageStepRows())
        if target == VirtualListState.noSelection { return false }
        self.selectRow(target)
        true
    }
}

/// Declarative zero-allocation O(visible) virtualized list widget (`VirtualList`).
pub struct VirtualList: Sendable {
    /// Returns the exact number of visible rows that `VirtualList.build` will materialize (`O(1)`).
    pub static fun visibleRowCount(_ state: VirtualListState) -> u32
    spec { effects no_alloc, no_recursion; requires state.totalRows <= 1_000_000_000 && state.overscan <= 64 } {
        state.visibleRange().count
    }

    /// Emits a clipped vertical container containing ONLY the visible rows `[first, end)` from `VirtualWindow`.
    /// Calls `renderRow(rowIndex, isSelected)` for each materialized row (`0` per-row heap allocations).
    @discardableResult
    pub static fun build(
        state: inout VirtualListState,
        theme: UITheme = UITheme.dark(),
        baseId: u32 = 1000,
        _ renderRow: (u32, bool) -> void
    ) -> View {
        let safeRows: u32 = state.totalRows <= 1_000_000_000 ? state.totalRows : 1_000_000_000
        let safeOs: u32 = state.overscan <= 64 ? state.overscan : 64
        state.totalRows = safeRows
        state.overscan = safeOs
        let range: VisibleRange = state.visibleRange()
        let rh: f32 = FloatMath.clamp(FloatMath.sanitize(state.rowHeightPt, fallback: 28.0), lower: 12.0, upper: 1024.0)
        let vp: f32 = FloatMath.clamp(FloatMath.sanitize(state.viewportHeightPt, fallback: 360.0), lower: 24.0, upper: 100_000.0)
        let visCnt: u32 = range.count <= 256 ? range.count : 256
        VStack(spacing: 0.0, alignment: .fill) {
            for k in 0..(visCnt as usize) {
                let row: u32 = range.first +% (k as u32)
                let sel: bool = row == state.selectedRow
                let rowBg: u32 = sel ? theme.accent : (((row & 1) == 0) ? theme.surface : theme.elevated)
                HStack(spacing: 8.0, alignment: .center) {
                    renderRow(row, sel)
                }
                    .padding(horizontal: 10.0, vertical: 0.0)
                    .frame(height: rh)
                    .background(rowBg, cornerRadius: sel ? 6.0 : 0.0)
            }
        }
            .frame(height: vp)
            .background(theme.surface, cornerRadius: 8.0)
            .border(theme.cardBorder, width: 1.0)
            .clipped(true)
    }
}

suite "VirtualList O(visible) 100k-Row Virtualization & Keyboard Navigation" {
    test "100,000 rows materialize only O(viewport) nodes and handle Up/Down/Home/End/PageUp/PageDown" {
        var st: VirtualListState = VirtualListState.make(totalRows: 100_000, rowHeightPt: 28.0, viewportHeightPt: 360.0, overscan: 2)
        let r0: VisibleRange = st.visibleRange()
        expect(r0.first == 0 && r0.end == 15 && r0.count == 15)

        expect(st.handleKey(keyCode: KeyCode.arrowDown) && st.selectedRow == 1)
        expect(st.handleKey(keyCode: ListNavKey.pageDown) && st.selectedRow == 14)
        expect(st.handleKey(keyCode: ListNavKey.endKey) && st.selectedRow == 99_999)
        let rEnd: VisibleRange = st.visibleRange()
        expect(rEnd.first <= rEnd.end && rEnd.end == 100_000 && rEnd.count <= 20)
        expect(st.handleKey(keyCode: ListNavKey.home) && st.selectedRow == 0 && st.scrollOffsetPt == 0.0)

        let scene = UIScene(capacity: 128, textCapacity: 2048)
        defer { scene.release() }
        let theme: UITheme = UITheme.dark()
        let nodes: u32 = renderScene(scene) {
            _ = VirtualList.build(&st, theme: theme) { row, sel in
                _ = TextInt(row as i64, size: TypographyScale.body)
                    .foregroundColor(sel ? theme.accentText : theme.primaryText)
            }
        }
        expect(nodes >= 17 && nodes <= 40)
    }
}
