/// Desktop Navigation, Hierarchy, Rich Text & Vector Canvas (`al.std.ui.controls.tree_tabs` — `BSOTA-57` / UI Track T3).
///
/// Zero-allocation Apple macOS 26 x Dieter Rams x TE workspace primitives:
/// `TabView` (segmented/underline tabs + `Left`/`Right`), `TreeView` (`depth * 16pt` indent, `▸`/`▾`
/// disclosure, `ax_level`, expand/collapse), `SplitPane` (`1px` divider, clamped ratio), `Breadcrumbs`
/// (`›`-separated path), `RichText` (styled + clickable runs), and `CanvasView` (clipped `DisplayList` shapes).
///
/// ```al
/// var sp: SplitPaneState = SplitPaneState.make(ratio: 0.3, minRatio: 0.15, maxRatio: 0.75)
/// sp.dragBy(deltaPt: 100.0, totalExtentPt: 1000.0)
/// sp.ratio > 0.39 && sp.ratio < 0.41
/// ```
proven mod al.std.ui.controls.tree_tabs

use al.std.core.protocols
use al.std.graphics.render.render
use al.std.math.float_math
use al.std.math.geometry
use al.std.ui.a11y.a11y_tree
use al.std.ui.core.arena
use al.std.ui.core.input
use al.std.ui.core.theme
use al.std.ui.dsl.dsl
use al.std.ui.dsl.view

/// State for macOS segmented / underline `TabView`.
pub struct TabViewState: Equatable, Sendable {
    pub var activeTab: u32
    pub var tabCount: u32
    pub var segmented: bool

    pub static fun make(tabCount: u32, activeTab: u32 = 0, segmented: bool = true) -> TabViewState spec { effects no_alloc, no_recursion } {
        TabViewState(activeTab: tabCount == 0 ? 0 : (activeTab < tabCount ? activeTab : (tabCount -% 1)), tabCount: tabCount, segmented: segmented)
    }
    pub mutating fun select(_ idx: u32) spec { effects no_alloc, no_recursion } { if self.tabCount > 0 && idx < self.tabCount { self.activeTab = idx } }
    pub mutating fun handleKey(keyCode: u32) -> bool spec { effects no_alloc, no_recursion } {
        if self.tabCount <= 1 { return false }
        if keyCode == KeyCode.arrowRight { self.activeTab = (self.activeTab +% 1) % self.tabCount
            return true }
        if keyCode == KeyCode.arrowLeft { self.activeTab = self.activeTab > 0 ? (self.activeTab -% 1) : (self.tabCount -% 1)
            return true }
        false
    }
}

/// Declarative macOS `TabView` supporting segmented pill and underline tab bar styles.
pub struct TabView: Sendable {
    private static fun buildTabButton(_ title: Str, idx: u32, sel: bool, state: inout TabViewState, theme: UITheme, id: u32) {
        let seg: bool = state.segmented
        let fg: u32 = sel ? (seg && theme.isHighContrast ? theme.accentText : theme.primaryText) : theme.secondaryText
        let bg: u32 = sel && seg ? (theme.isHighContrast ? theme.accent : theme.elevated) : 0x0000_0000
        _ = VStack(spacing: 2.0, alignment: .fill) {
            Button(title, scale: 1.8, id: id) { state.select(idx) }.font(size: TypographyScale.callout).foregroundColor(fg).background(bg, cornerRadius: 5.0).frame(height: 24.0)
            if !seg { Spacer().frame(height: 2.0).background(sel ? theme.accent : 0x0000_0000, cornerRadius: 1.0) }
        }.flex(seg ? 1.0 : 0.0)
    }

    @discardableResult
    pub static fun build(titles: Span<Str>, state: inout TabViewState, theme: UITheme = UITheme.dark(), baseId: u32 = 4000, _ renderBody: (u32) -> void) -> View {
        state.tabCount = titles.count as u32
        let act: u32 = state.activeTab < state.tabCount ? state.activeTab : 0
        let seg: bool = state.segmented
        VStack(spacing: 8.0, alignment: .fill) {
            HStack(spacing: seg ? 2.0 : 12.0, alignment: .center) {
                for i in 0..titles.count { TabView.buildTabButton(titles[i], idx: i as u32, sel: (i as u32) == act, &state, theme: theme, id: baseId +% (i as u32)) }
            }.padding(seg ? 2.0 : 0.0).background(seg ? theme.surface : 0x0000_0000, cornerRadius: 7.0).border(seg ? theme.cardBorder : 0x0000_0000, width: seg ? 1.0 : 0.0)
            renderBody(act)
        }
    }
}

/// Hierarchical node entry for `TreeView`.
pub struct TreeNodeSpec: Equatable, Sendable {
    pub let id: u32
    pub let label: Str
    pub let depth: u32
    pub let hasChildren: bool
    pub var expanded: bool
    pub var visible: bool

    pub static fun make(_ id: u32, _ label: Str, depth: u32 = 0, hasChildren: bool = false, expanded: bool = true) -> TreeNodeSpec spec { effects no_alloc, no_recursion } {
        TreeNodeSpec(id: id, label: label, depth: depth > 16 ? 16 : depth, hasChildren: hasChildren, expanded: expanded, visible: true)
    }
}

/// Retained selection state for `TreeView`.
pub struct TreeViewState: Equatable, Sendable {
    pub var selectedIndex: u32
    pub static fun make(selectedIndex: u32 = 0) -> TreeViewState spec { effects no_alloc, no_recursion } { TreeViewState(selectedIndex: selectedIndex) }
}

/// Hierarchical desktop `TreeView` with `depth * 16pt` indentation, `▸`/`▾` disclosure, `ax_level`, & keyboard expand/collapse.
pub struct TreeView: Sendable {
    /// Recomputes `visible` flags across a pre-order `nodes` array in `O(N)` (`0` heap allocations).
    pub static fun recomputeVisibility(nodes: inout Span<TreeNodeSpec>) spec { effects no_alloc, no_recursion } {
        var hiddenDepth: u32 = 0xFFFF_FFFF
        for i in 0..nodes.count {
            var nd: TreeNodeSpec = nodes[i]
            if nd.depth <= hiddenDepth { hiddenDepth = 0xFFFF_FFFF }
            nd.visible = hiddenDepth == 0xFFFF_FFFF
            if nd.visible && nd.hasChildren && !nd.expanded { hiddenDepth = nd.depth }
            nodes[i] = nd
        }
    }
    private static fun findNextVisible(_ nodes: Span<TreeNodeSpec>, from idx: usize, forward: bool) -> usize spec { effects no_alloc, no_recursion } {
        if forward { for j in (idx +% 1)..nodes.count { if nodes[j].visible { return j } }
            return idx }
        var j: usize = idx
        while j > 0 limit 4096 { j -%= 1
            if nodes[j].visible { return j } }
        idx
    }
    private static fun findParentIndex(_ nodes: Span<TreeNodeSpec>, of idx: usize) -> usize spec { effects no_alloc, no_recursion } {
        if idx == 0 || idx >= nodes.count || nodes[idx].depth == 0 { return idx }
        let d: u32 = nodes[idx].depth
        var j: usize = idx
        while j > 0 limit 4096 { j -%= 1
            if nodes[j].depth < d { return j } }
        idx
    }
    private static fun handleHorizKey(right: bool, cur: usize, nodes: inout Span<TreeNodeSpec>, state: inout TreeViewState) -> bool spec { effects no_alloc, no_recursion } {
        var nd: TreeNodeSpec = nodes[cur]
        if right {
            if !nd.hasChildren { return false }
            if !nd.expanded { nd.expanded = true
                nodes[cur] = nd
                TreeView.recomputeVisibility(&nodes) }
            else { state.selectedIndex = TreeView.findNextVisible(nodes, from: cur, forward: true) as u32 }
            return true
        }
        if nd.hasChildren && nd.expanded { nd.expanded = false
            nodes[cur] = nd
            TreeView.recomputeVisibility(&nodes) }
        else { state.selectedIndex = TreeView.findParentIndex(nodes, of: cur) as u32 }
        true
    }
    /// Handles `Up`/`Down` visible row movement and `Right`/`Left` expand/collapse/parent-jump.
    pub static fun handleKey(keyCode: u32, nodes: inout Span<TreeNodeSpec>, state: inout TreeViewState) -> bool spec { effects no_alloc, no_recursion } {
        if nodes.count == 0 { return false }
        let cur: usize = (state.selectedIndex as usize) < nodes.count ? (state.selectedIndex as usize) : 0
        if keyCode == KeyCode.arrowDown || keyCode == KeyCode.arrowUp { state.selectedIndex = TreeView.findNextVisible(nodes, from: cur, forward: keyCode == KeyCode.arrowDown) as u32
            return true }
        if keyCode == KeyCode.arrowRight || keyCode == KeyCode.arrowLeft { return TreeView.handleHorizKey(right: keyCode == KeyCode.arrowRight, cur: cur, &nodes, &state) }
        false
    }
    private static fun buildTreeRow(i: usize, nodes: inout Span<TreeNodeSpec>, state: inout TreeViewState, theme: UITheme, baseId: u32) {
        let nd: TreeNodeSpec = nodes[i]
        if !nd.visible { return }
        let ii = i as u32
        let sel: bool = ii == state.selectedIndex
        let indent: f32 = (nd.depth as f32) * 16.0
        _ = HStack(spacing: 6.0, alignment: .center) {
            if indent > 0.0 { Spacer().frame(width: indent, height: 1.0) }
            Button(nd.hasChildren ? (nd.expanded ? "▾" : "▸") : " ", scale: 1.6, id: baseId +% (ii *% 2), disabled: !nd.hasChildren) {
                var m: TreeNodeSpec = nodes[i]
                m.expanded = !m.expanded
                nodes[i] = m
                TreeView.recomputeVisibility(&nodes)
            }.frame(width: 14.0, height: 22.0).foregroundColor(sel ? theme.accentText : theme.mutedText)
            Button(nd.label, scale: 1.8, id: baseId +% (ii *% 2) +% 1) { state.selectedIndex = ii }.font(size: TypographyScale.body).foregroundColor(sel ? theme.accentText : theme.primaryText).flex(1.0)
        }.padding(horizontal: 8.0, vertical: 0.0).frame(height: 24.0).background(sel ? theme.accent : 0x0000_0000, cornerRadius: 5.0)
    }
    @discardableResult
    pub static fun build(nodes: inout Span<TreeNodeSpec>, state: inout TreeViewState, theme: UITheme = UITheme.dark(), baseId: u32 = 5000) -> View {
        TreeView.recomputeVisibility(&nodes)
        VStack(spacing: 2.0, alignment: .fill) {
            for i in 0..nodes.count { TreeView.buildTreeRow(i, &nodes, &state, theme: theme, baseId: baseId) }
        }.padding(4.0).background(theme.surface, cornerRadius: 8.0).border(theme.cardBorder, width: 1.0)
    }
    /// Publishes visible tree rows into `A11yTree` with `ax_level = depth + 1` and `expanded` state.
    pub static fun pushA11y(_ tree: A11yTree, parentIdx: u32, parentId: u64, nodes: Span<TreeNodeSpec>, selected: u32) {
        var rowY: f32 = 0.0
        for i in 0..nodes.count {
            let nd: TreeNodeSpec = nodes[i]
            if !nd.visible { continue }
            let ii = i as u32
            let lvl: u32 = nd.depth +% 1 <= 6 ? (nd.depth +% 1) : 6
            var st: A11yState = A11yState.none.withHeadingLevel(lvl)
            if ii == selected { st = st.union(A11yState.selected) }
            if nd.hasChildren && nd.expanded { st = st.union(A11yState.expanded) }
            _ = tree.pushNode(nodeId: A11yTree.deriveNodeId(parentId: parentId, role: .row, ordinal: nd.id), parentIdx: parentIdx, role: .row, state: st, actionTag: 5000 +% ii, bounds: Rect(x: 0.0, y: rowY, width: 240.0, height: 24.0), label: nd.label)
            rowY = rowY + 24.0
        }
    }
}

/// Orientation for `SplitPane`.
pub enum SplitOrientation: u8, Equatable, Sendable {
    case horizontal = 0
    case vertical = 1
}

/// Clamped resizable `SplitPane` state (`ratio in [minRatio, maxRatio]`).
pub struct SplitPaneState: Equatable, Sendable {
    pub var ratio: f32
    pub let minRatio: f32
    pub let maxRatio: f32
    pub let dividerWidthPt: f32

    pub static fun make(ratio: f32 = 0.3, minRatio: f32 = 0.15, maxRatio: f32 = 0.85, dividerWidthPt: f32 = 1.0) -> SplitPaneState spec { effects no_alloc, no_recursion } {
        let lo: f32 = FloatMath.clamp(FloatMath.sanitize(minRatio, fallback: 0.15), lower: 0.05, upper: 0.9)
        let hi: f32 = FloatMath.clamp(FloatMath.sanitize(maxRatio, fallback: 0.85), lower: lo, upper: 0.95)
        SplitPaneState(ratio: FloatMath.clamp(FloatMath.sanitize(ratio, fallback: 0.3), lower: lo, upper: hi), minRatio: lo, maxRatio: hi, dividerWidthPt: FloatMath.clamp(FloatMath.sanitize(dividerWidthPt, fallback: 1.0), lower: 1.0, upper: 8.0))
    }
    pub mutating fun setRatio(_ r: f32) spec { effects no_alloc, no_recursion } { self.ratio = FloatMath.clamp(FloatMath.sanitize(r, fallback: self.ratio), lower: self.minRatio, upper: self.maxRatio) }
    pub mutating fun dragBy(deltaPt: f32, totalExtentPt: f32) spec { effects no_alloc, no_recursion } { let nxt: f32 = self.ratio + FloatMath.sanitize(deltaPt, fallback: 0.0) / FloatMath.max(FloatMath.sanitize(totalExtentPt, fallback: 1.0), 1.0)
        self.setRatio(nxt) }
    pub fun firstExtent(totalExtentPt: f32) -> f32 spec { effects no_alloc, no_recursion } { FloatMath.max(FloatMath.sanitize(totalExtentPt, fallback: 0.0) - self.dividerWidthPt, 0.0) * self.ratio }
    pub fun secondExtent(totalExtentPt: f32) -> f32 spec { effects no_alloc, no_recursion } { FloatMath.max(FloatMath.sanitize(totalExtentPt, fallback: 0.0) - self.dividerWidthPt, 0.0) * (1.0 - self.ratio) }
}

/// Horizontal/vertical `SplitPane` with clamped ratio and `1px` crisp `theme.separator` divider.
pub struct SplitPane: Sendable {
    @discardableResult
    pub static fun build(orientation: SplitOrientation, state: SplitPaneState, totalExtentPt: f32, theme: UITheme = UITheme.dark(), first: () -> void, second: () -> void) -> View {
        let e1: f32 = state.firstExtent(totalExtentPt: totalExtentPt)
        let e2: f32 = state.secondExtent(totalExtentPt: totalExtentPt)
        if orientation == SplitOrientation.horizontal {
            return HStack(spacing: 0.0, alignment: .fill) {
                VStack(spacing: 0.0) { first() }.frame(width: e1).clipped(true)
                Spacer().frame(width: state.dividerWidthPt).background(theme.separator, cornerRadius: 0.0)
                VStack(spacing: 0.0) { second() }.frame(width: e2).clipped(true)
            }
        }
        VStack(spacing: 0.0, alignment: .fill) {
            VStack(spacing: 0.0) { first() }.frame(height: e1).clipped(true)
            Spacer().frame(height: state.dividerWidthPt).background(theme.separator, cornerRadius: 0.0)
            VStack(spacing: 0.0) { second() }.frame(height: e2).clipped(true)
        }
    }
}

/// Clickable `Breadcrumbs` path bar separated by `›`.
pub struct Breadcrumbs: Sendable {
    @discardableResult
    pub static fun build(segments: Span<Str>, selectedSegment: inout u32, theme: UITheme = UITheme.dark(), baseId: u32 = 5500) -> View {
        HStack(spacing: 6.0, alignment: .center) {
            for i in 0..segments.count {
                let ii = i as u32
                if i > 0 { Text("›").font(size: TypographyScale.callout).foregroundColor(theme.mutedText) }
                Button(segments[i], scale: 1.8, id: baseId +% ii) { selectedSegment = ii }.font(size: TypographyScale.callout).foregroundColor(i +% 1 == segments.count ? theme.primaryText : theme.secondaryText)
            }
        }.frame(height: 24.0)
    }
}

/// Inline styled text run for `RichText` (supports bold, mono, underline, custom tint, & clickable `spanId`).
pub struct RichTextRun: Equatable, Sendable {
    pub let text: Str
    pub let color: u32
    pub let fontSize: f32
    pub let bold: bool
    pub let mono: bool
    pub let underline: bool
    pub let spanId: u32

    pub static fun make(_ text: Str, color: u32 = 0, fontSize: f32 = 13.0, bold: bool = false, mono: bool = false, underline: bool = false, spanId: u32 = 0) -> RichTextRun spec { effects no_alloc, no_recursion } {
        RichTextRun(text: text, color: color, fontSize: fontSize, bold: bold, mono: mono, underline: underline, spanId: spanId)
    }
}

/// Inline multi-style `RichText` container (`0` heap allocations).
pub struct RichText: Sendable {
    @discardableResult
    pub static fun build(runs: Span<RichTextRun>, clickedSpanId: inout u32, theme: UITheme = UITheme.dark(), baseId: u32 = 5600) -> View {
        HStack(spacing: 3.0, alignment: .center) {
            for i in 0..runs.count {
                let r: RichTextRun = runs[i]
                let ink: u32 = r.color != 0 ? r.color : (r.spanId != 0 ? theme.accent : theme.primaryText)
                let sz: f32 = r.bold ? (r.fontSize + 0.5) : r.fontSize
                if r.spanId != 0 {
                    let sid: u32 = r.spanId
                    Button(r.text, scale: 1.8, id: baseId +% (i as u32)) { clickedSpanId = sid }.font(size: sz).foregroundColor(ink).underline(r.underline)
                } else {
                    Text(r.text).font(size: sz).tracking(r.mono ? 0.5 : 0.0).foregroundColor(ink).underline(r.underline)
                }
            }
        }
    }
}

/// Vector primitive kind for declarative `CanvasView`.
pub enum CanvasShapeKind: u8, Equatable, Sendable {
    case rect = 0, squircle = 1, border = 2, arc = 3, gradient = 4
}

/// Declarative 2D vector shape primitive rendered into a clipped `DisplayList`.
pub struct CanvasShape: Sendable {
    pub let kind: CanvasShapeKind
    pub let rect: Rect
    pub let color0: u32
    pub let color1: u32
    pub let radius: f32
    pub let param: f32

    pub static fun rect(_ r: Rect, color: u32, radius: f32 = 0.0) -> CanvasShape spec { effects no_alloc, no_recursion } { CanvasShape(kind: .rect, rect: r, color0: color, color1: 0, radius: radius, param: 0.0) }
    pub static fun squircle(_ r: Rect, color: u32, radius: f32 = 8.0) -> CanvasShape spec { effects no_alloc, no_recursion } { CanvasShape(kind: .squircle, rect: r, color0: color, color1: 0, radius: radius, param: 0.0) }
    pub static fun border(_ r: Rect, color: u32, radius: f32 = 0.0, width: f32 = 1.0) -> CanvasShape spec { effects no_alloc, no_recursion } { CanvasShape(kind: .border, rect: r, color0: color, color1: 0, radius: radius, param: width) }
    pub static fun arc(_ r: Rect, color: u32, strokeWidth: f32 = 2.0, progress: f32 = 1.0) -> CanvasShape spec { effects no_alloc, no_recursion } { CanvasShape(kind: .arc, rect: r, color0: color, color1: 0, radius: strokeWidth, param: progress) }
    pub static fun gradient(_ r: Rect, top: u32, bottom: u32, radius: f32 = 0.0) -> CanvasShape spec { effects no_alloc, no_recursion } { CanvasShape(kind: .gradient, rect: r, color0: top, color1: bottom, radius: radius, param: 0.0) }
}

/// Declarative 2D vector `CanvasView` emitting `DisplayList` primitives strictly clipped to `bounds`.
pub struct CanvasView: Sendable {
    /// Emits `shapes` translated into `bounds` and strictly scissor-clipped via `pushClip(bounds)` / `popClip()`.
    pub static fun draw(_ dl: DisplayList, bounds: Rect, shapes: Span<CanvasShape>) -> u32 {
        let before: u32 = dl.count
        dl.pushClip(bounds)
        for i in 0..shapes.count {
            let s: CanvasShape = shapes[i]
            let r = Rect(x: bounds.x + s.rect.x, y: bounds.y + s.rect.y, width: s.rect.width, height: s.rect.height)
            let op: u32 = switch s.kind {
                case .rect { DrawOp.rect }
                case .squircle { DrawOp.squircle }
                case .border { DrawOp.border }
                case .arc { DrawOp.arc }
                case .gradient { DrawOp.gradient }
            }
            _ = dl.pushRaw(op: op, rect: r, color0: s.color0, color1: s.color1, radius: s.radius, parameter: s.param)
        }
        dl.popClip()
        dl.count >= before ? (dl.count -% before) : 0
    }

    @discardableResult
    pub static fun build(width: f32, height: f32, theme: UITheme = UITheme.dark()) -> View {
        Spacer().frame(width: width, height: height).background(theme.surface, cornerRadius: 8.0).border(theme.cardBorder, width: 1.0).clipped(true)
    }
}

suite "TabView, TreeView, SplitPane, Breadcrumbs, RichText & CanvasView" {
    test "TabView keys, TreeView expand/collapse + ax_level, SplitPane clamp & clipped CanvasView" {
        var tv: TabViewState = TabViewState.make(tabCount: 3, activeTab: 0)
        expect(tv.handleKey(keyCode: KeyCode.arrowRight) && tv.activeTab == 1 && tv.handleKey(keyCode: KeyCode.arrowLeft) && tv.activeTab == 0 && tv.handleKey(keyCode: KeyCode.arrowLeft) && tv.activeTab == 2)
        var nodes: Span<TreeNodeSpec> = [TreeNodeSpec.make(1, "src", depth: 0, hasChildren: true, expanded: true), TreeNodeSpec.make(2, "main.al", depth: 1, hasChildren: false, expanded: false)]
        var ts: TreeViewState = TreeViewState.make(selectedIndex: 0)
        expect(TreeView.handleKey(keyCode: KeyCode.arrowLeft, &nodes, &ts) && !nodes[0].expanded && !nodes[1].visible && TreeView.handleKey(keyCode: KeyCode.arrowRight, &nodes, &ts) && nodes[0].expanded && nodes[1].visible)
        var sp: SplitPaneState = SplitPaneState.make(ratio: 0.3, minRatio: 0.2, maxRatio: 0.8)
        sp.dragBy(deltaPt: 900.0, totalExtentPt: 1000.0)
        expect(sp.ratio == 0.8 && sp.firstExtent(totalExtentPt: 1001.0) == 800.0)
        let dl = DisplayList(capacity: 16)
        defer { dl.release() }
        dl.reset(width: 400.0, height: 300.0)
        let shapes: Span<CanvasShape> = [CanvasShape.squircle(Rect(x: 4.0, y: 4.0, width: 50.0, height: 30.0), color: 0x0070_F3FF, radius: 6.0)]
        expect(CanvasView.draw(dl, bounds: Rect(x: 20.0, y: 20.0, width: 120.0, height: 80.0), shapes: shapes) == 1 && dl.clipDepth() == 0 && dl.float32Word(0, 9) == 20.0 && dl.float32Word(0, 11) == 120.0)
    }
}
