/// Virtualized Sortable Desktop `DataTable` (`al.std.ui.controls.data_table` — `BSOTA-57` / UI Track T3).
///
/// Crisp sticky column headers with sort chevrons (`▲`/`▼`), alternating zebra tint from `UITheme`,
/// O(visible) row virtualization via `VirtualWindow`, column resize clamping, and proved bounds.
///
/// ```al
/// var st: DataTableState = DataTableState.make(totalRows: 50_000, columnCount: 3, viewportHeightPt: 300.0)
/// st.clickHeader(column: 1, sortable: true)
/// st.sortColumn == 1 && st.sortDirection == SortDirection.ascending
/// ```
proven mod al.std.ui.controls.data_table

use al.std.core.protocols
use al.std.math.float_math
use al.std.ui.controls.components
use al.std.ui.controls.virtual_list
use al.std.ui.core.arena
use al.std.ui.core.input
use al.std.ui.core.theme
use al.std.ui.core.virtual_window
use al.std.ui.dsl.dsl
use al.std.ui.dsl.view

/// Column horizontal text alignment for `DataTable`.
pub enum ColumnAlign: u8, Equatable, Sendable {
    case leading = 0
    case center = 1
    case trailing = 2

    /// Converts to `al.std.ui.dsl.view.Alignment`.
    pub fun toViewAlignment() -> Alignment spec { effects no_alloc, no_recursion } {
        switch self {
            case .leading { Alignment.leading }
            case .center { Alignment.center }
            case .trailing { Alignment.trailing }
        }
    }
}

/// Active sort direction on a sortable `DataTable` column.
pub enum SortDirection: u8, Equatable, Sendable {
    case none = 0
    case ascending = 1
    case descending = 2

    /// Cycles sort state on repeated header clicks (`none -> ascending -> descending -> ascending`).
    pub fun toggled() -> SortDirection spec { effects no_alloc, no_recursion } {
        self == SortDirection.ascending ? SortDirection.descending : SortDirection.ascending
    }

    /// Unicode sort chevron glyph for table headers (`""`, `"▲"`, `"▼"`).
    pub fun chevron() -> Str spec { effects no_alloc, no_recursion } {
        switch self {
            case .none { "" }
            case .ascending { "▲" }
            case .descending { "▼" }
        }
    }
}

/// Column definition for `DataTable` with clamped width constraints.
pub struct TableColumn: Equatable, Sendable {
    /// Column header title.
    pub let title: Str
    /// Current logical column width in points (`[minWidthPt, maxWidthPt]`).
    pub var widthPt: f32
    /// Minimum allowed column width in points (`>= 24.0`).
    pub let minWidthPt: f32
    /// Maximum allowed column width in points (`>= minWidthPt`).
    pub let maxWidthPt: f32
    /// Horizontal cell alignment.
    pub let align: ColumnAlign
    /// Whether clicking the header toggles sort order.
    pub let sortable: bool

    /// Constructs a clamped `TableColumn`.
    pub static fun make(
        _ title: Str,
        widthPt: f32 = 120.0,
        align: ColumnAlign = .leading,
        sortable: bool = true,
        minWidthPt: f32 = 48.0,
        maxWidthPt: f32 = 640.0
    ) -> TableColumn
    spec { effects no_alloc, no_recursion } {
        let lo: f32 = FloatMath.clamp(FloatMath.sanitize(minWidthPt, fallback: 48.0), lower: 24.0, upper: 2048.0)
        let hiRaw: f32 = FloatMath.clamp(FloatMath.sanitize(maxWidthPt, fallback: 640.0), lower: lo, upper: 4096.0)
        let w: f32 = FloatMath.clamp(FloatMath.sanitize(widthPt, fallback: 120.0), lower: lo, upper: hiRaw)
        TableColumn(title: title, widthPt: w, minWidthPt: lo, maxWidthPt: hiRaw, align: align, sortable: sortable)
    }

    /// Resizes this column cleanly within `[minWidthPt, maxWidthPt]`.
    pub mutating fun resize(to newWidthPt: f32)
    spec { effects no_alloc, no_recursion } {
        self.widthPt = FloatMath.clamp(FloatMath.sanitize(newWidthPt, fallback: self.widthPt), lower: self.minWidthPt, upper: self.maxWidthPt)
    }
}

/// Zero-allocation retained state for `DataTable` (sorting, selection, and `VirtualWindow` scrolling).
pub struct DataTableState: Equatable, Sendable {
    pub var totalRows: u32
    pub var columnCount: u32
    pub var rowHeightPt: f32
    pub var headerHeightPt: f32
    pub var viewportHeightPt: f32
    pub var scrollOffsetPt: f32
    pub var selectedRow: u32
    pub var sortColumn: u32
    pub var sortDirection: SortDirection
    pub var overscan: u32

    pub static let noColumn: u32 = 0xFFFF_FFFF

    /// Constructs a sanitized `DataTableState`.
    pub static fun make(
        totalRows: u32,
        columnCount: u32,
        viewportHeightPt: f32 = 320.0,
        rowHeightPt: f32 = 26.0,
        headerHeightPt: f32 = 28.0
    ) -> DataTableState
    spec { effects no_alloc, no_recursion } {
        let rows: u32 = totalRows > 1_000_000_000 ? 1_000_000_000 : totalRows
        let cols: u32 = columnCount > 64 ? 64 : columnCount
        let rh: f32 = FloatMath.clamp(FloatMath.sanitize(rowHeightPt, fallback: 26.0), lower: 16.0, upper: 256.0)
        let hh: f32 = FloatMath.clamp(FloatMath.sanitize(headerHeightPt, fallback: 28.0), lower: 20.0, upper: 128.0)
        let vp: f32 = FloatMath.clamp(FloatMath.sanitize(viewportHeightPt, fallback: 320.0), lower: hh, upper: 100_000.0)
        DataTableState(
            totalRows: rows,
            columnCount: cols,
            rowHeightPt: rh,
            headerHeightPt: hh,
            viewportHeightPt: vp,
            scrollOffsetPt: 0.0,
            selectedRow: rows > 0 ? 0 : VirtualListState.noSelection,
            sortColumn: DataTableState.noColumn,
            sortDirection: SortDirection.none,
            overscan: 2
        )
    }

    /// Computes the visible body viewport height excluding the sticky header row.
    pub fun bodyViewportPt() -> f32
    spec { effects no_alloc, no_recursion } {
        let body: f32 = FloatMath.sanitize(self.viewportHeightPt, fallback: 0.0) - FloatMath.sanitize(self.headerHeightPt, fallback: 28.0)
        body > 0.0 ? body : 0.0
    }

    /// Formally bounded visible row range `[first, end)` via `VirtualWindow.visibleRangePoints`.
    pub fun visibleRange() -> VisibleRange
    spec {
        effects no_alloc, no_recursion
        requires self.totalRows <= 1_000_000_000 && self.overscan <= 64
        ensures result.first <= result.end && result.end <= self.totalRows
    } {
        VirtualWindow.visibleRangePoints(
            scrollOffset: self.scrollOffsetPt,
            viewportHeight: self.bodyViewportPt(),
            rowHeight: self.rowHeightPt,
            itemCount: self.totalRows,
            overscan: self.overscan
        )
    }

    /// Updates `sortColumn` / `sortDirection` when the user clicks header `column`.
    pub mutating fun clickHeader(column: u32, sortable: bool)
    spec { effects no_alloc, no_recursion } {
        if !sortable || column >= self.columnCount { return }
        if self.sortColumn == column {
            self.sortDirection = self.sortDirection.toggled()
        } else {
            self.sortColumn = column
            self.sortDirection = SortDirection.ascending
        }
    }

    /// Delegates keyboard row selection (`Up`/`Down`/`Home`/`End`/`PageUp`/`PageDown`) via `VirtualListState`.
    pub mutating fun handleKey(keyCode: u32) -> bool
    spec { effects no_alloc, no_recursion } {
        var vl = VirtualListState(
            totalRows: self.totalRows,
            rowHeightPt: self.rowHeightPt,
            viewportHeightPt: self.bodyViewportPt(),
            scrollOffsetPt: self.scrollOffsetPt,
            selectedRow: self.selectedRow,
            overscan: self.overscan
        )
        let handled: bool = vl.handleKey(keyCode: keyCode)
        self.selectedRow = vl.selectedRow
        self.scrollOffsetPt = vl.scrollOffsetPt
        handled
    }
}

/// Declarative virtualized sortable `DataTable` (`0` per-row heap allocations).
pub struct DataTable: Sendable {
    /// Resizes `columns[index]` cleanly within its `[minWidthPt, maxWidthPt]` bounds.
    pub static fun resizeColumn(columns: inout Span<TableColumn>, index: usize, widthPt: f32) -> bool
    spec { effects no_alloc, no_recursion } {
        if index >= columns.count { return false }
        var col: TableColumn = columns[index]
        col.resize(to: widthPt)
        columns[index] = col
        true
    }

    /// Computes total logical width across all `columns`.
    pub static fun totalWidthPt(_ columns: Span<TableColumn>) -> f32
    spec { effects no_alloc, no_recursion } {
        var sum: f32 = 0.0
        for i in 0..columns.count { sum = sum + columns[i].widthPt }
        sum
    }

    private static fun buildHeader(
        state: inout DataTableState,
        columns: Span<TableColumn>,
        theme: UITheme,
        baseId: u32
    ) {
        let colCount: usize = columns.count <= 64 ? columns.count : 64
        HStack(spacing: 0.0, alignment: .center) {
            for c in 0..colCount {
                let col: TableColumn = columns[c]
                let active: bool = state.sortColumn == (c as u32)
                let chev: Str = active ? state.sortDirection.chevron() : ""
                let ci = c as u32
                let canSort: bool = col.sortable
                HStack(spacing: 4.0, alignment: .center) {
                    Button(col.title, scale: 1.8, id: baseId +% ci, disabled: !canSort) {
                        state.clickHeader(column: ci, sortable: canSort)
                    }
                        .font(size: TypographyScale.callout)
                        .foregroundColor(active ? theme.primaryText : theme.secondaryText)
                    if active && state.sortDirection != SortDirection.none {
                        Text(chev).font(size: TypographyScale.caption).foregroundColor(theme.accent)
                    }
                }
                    .padding(horizontal: 8.0, vertical: 0.0)
                    .frame(width: col.widthPt, height: state.headerHeightPt)
            }
        }
            .frame(height: state.headerHeightPt)
            .background(theme.elevated, cornerRadius: 0.0)
            .border(theme.separator, width: 1.0)
    }

    /// Builds a sticky sortable header + O(visible) zebra-tinted virtualized table body.
    @discardableResult
    pub static fun build(
        state: inout DataTableState,
        columns: Span<TableColumn>,
        theme: UITheme = UITheme.dark(),
        baseId: u32 = 2000,
        _ renderCell: (u32, u32, bool) -> void
    ) -> View {
        state.totalRows = state.totalRows <= 1_000_000_000 ? state.totalRows : 1_000_000_000
        state.overscan = state.overscan <= 64 ? state.overscan : 64
        let colCount: usize = columns.count <= 64 ? columns.count : 64
        state.columnCount = colCount as u32
        let range: VisibleRange = state.visibleRange()
        let visCnt: u32 = range.count <= 256 ? range.count : 256
        VStack(spacing: 0.0, alignment: .fill) {
            DataTable.buildHeader(&state, columns: columns, theme: theme, baseId: baseId)
            for k in 0..(visCnt as usize) {
                let row: u32 = range.first +% (k as u32)
                let sel: bool = row == state.selectedRow
                let rowBg: u32 = sel ? theme.accent : (((row & 1) == 0) ? theme.surface : theme.elevated)
                HStack(spacing: 0.0, alignment: .center) {
                    for c in 0..colCount {
                        let col: TableColumn = columns[c]
                        HStack(spacing: 0.0, alignment: col.align.toViewAlignment()) {
                            renderCell(row, c as u32, sel)
                        }
                            .padding(horizontal: 8.0, vertical: 0.0)
                            .frame(width: col.widthPt, height: state.rowHeightPt)
                    }
                }
                    .frame(height: state.rowHeightPt)
                    .background(rowBg, cornerRadius: 0.0)
            }
        }
            .frame(height: state.viewportHeightPt)
            .background(theme.surface, cornerRadius: 8.0)
            .border(theme.cardBorder, width: 1.0)
            .clipped(true)
    }
}

suite "DataTable Virtualized Sortable Grid & Column Resize Clamping" {
    test "sort cycling, column resize clamping, and 50,000-row O(visible) rendering" {
        var cols: Span<TableColumn> = [
            TableColumn.make("ID", widthPt: 80.0, align: .trailing, sortable: true),
            TableColumn.make("Name", widthPt: 180.0, align: .leading, sortable: true),
            TableColumn.make("Notes", widthPt: 160.0, align: .leading, sortable: false)
        ]
        var st: DataTableState = DataTableState.make(totalRows: 50_000, columnCount: 3, viewportHeightPt: 260.0, rowHeightPt: 26.0)
        st.clickHeader(column: 1, sortable: true)
        expect(st.sortColumn == 1 && st.sortDirection == SortDirection.ascending)
        st.clickHeader(column: 1, sortable: true)
        expect(st.sortDirection == SortDirection.descending)
        st.clickHeader(column: 2, sortable: false)
        expect(st.sortColumn == 1)

        expect(DataTable.resizeColumn(&cols, index: 0, widthPt: 10.0) && cols[0].widthPt == 48.0)
        expect(DataTable.resizeColumn(&cols, index: 0, widthPt: 9999.0) && cols[0].widthPt == 640.0)
        expect(DataTable.resizeColumn(&cols, index: 0, widthPt: 90.0) && cols[0].widthPt == 90.0)

        let scene = UIScene(capacity: 256, textCapacity: 4096)
        defer { scene.release() }
        let theme: UITheme = UITheme.light()
        let nodes: u32 = renderScene(scene) {
            _ = DataTable.build(&st, columns: cols, theme: theme) { row, col, sel in
                _ = TextInt((row +% col) as i64, size: TypographyScale.callout)
                    .foregroundColor(sel ? theme.accentText : theme.primaryText)
            }
        }
        expect(st.visibleRange().count <= 14 && nodes >= 20 && nodes < 180)
    }
}
