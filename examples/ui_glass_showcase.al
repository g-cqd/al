/// Dieter Rams × Apple × Teenage Engineering Chromeless Glass Showcase (`examples/ui_glass_showcase.al`, `t994`).
///
/// Integrates every Wave 68 `BSOTA-52` capability in one clean, zero-leak Metal application:
/// - Chromeless `NativeWindow.openChromeless` + `window.presentTransparent` + 3-way Glass / Material / Solid switcher
/// - Live `window.titlebarSafeArea()` traffic-light & macOS "Being Shared" capsule banner + `window.beginWindowDrag()`
/// - 6-mode WCAG 2.2 + APCA W3 `UITheme` (`Dark`/`Light`/`High-Contrast`) + `1px` Retina `dl.glassRim`
/// - Retina Metal SF Symbols (`SFSymbolDraw.draw`) + `CraftKit` + `FontDraw.drawBytesTruncated`
/// - Full `A11yTree` + `DarwinA11yBridge` + `FocusEngine` + `A11yPrefsObserver` + `A11yAuditor` (`--headless-smoke`)
proven mod examples.ui_glass_showcase

use al.std.graphics.font.font
use al.std.graphics.font.font_draw
use al.std.graphics.font.font_io
use al.std.graphics.font.font_raster
use al.std.graphics.render.render
use al.std.graphics.vector.sf_symbol_draw
use al.std.io.stdio
use al.std.math.float_math
use al.std.math.geometry
use al.std.platform.objc.objc_object
use al.std.ui.a11y.a11y_tree
use al.std.ui.a11y.audit
use al.std.ui.a11y.darwin_bridge
use al.std.ui.a11y.focus_engine
use al.std.ui.a11y.sys_prefs
use al.std.ui.controls.craft_kit
use al.std.ui.core.concentric
use al.std.ui.core.input
use al.std.ui.core.theme
use al.std.ui.window.titlebar_probe
use al.std.ui.window.window
use al.std.ui.window.window_backdrop

/// Interactive state for the chromeless Glass / Material / Solid Rams × Apple × TE showcase.
pub struct ShowcaseState: Sendable {
    pub var materialIdx: u32
    pub var isDark: bool
    pub var highContrast: bool
    pub var activeRow: u32
    pub var armed: bool
    pub var diffNoColor: bool
    pub var toggleProg: f32
    pub var tabProg: f32
    pub var hoverTag: u32

    pub static fun initial() -> ShowcaseState spec { effects no_alloc, no_recursion } {
        ShowcaseState(materialIdx: 0, isDark: true, highContrast: false, activeRow: 0, armed: false, diffNoColor: false, toggleProg: 0.0, tabProg: 0.0, hoverTag: 0)
    }
    pub fun activeTheme(reduceTransparency: bool = false) -> UITheme spec { effects no_alloc, no_recursion } {
        let matKind: u32 = (reduceTransparency || self.materialIdx == 2) ? ThemeMaterialKind.solid : (self.materialIdx == 1 ? ThemeMaterialKind.material : ThemeMaterialKind.glass)
        UITheme.resolve(isDark: self.isDark, materialKind: matKind, highContrast: self.highContrast)
    }
    pub fun windowMaterial() -> WindowMaterialMode spec { effects no_alloc, no_recursion } {
        self.materialIdx == 0 ? WindowMaterialMode.liquidGlass : (self.materialIdx == 1 ? WindowMaterialMode.appleMaterial : WindowMaterialMode.opaque)
    }
    pub mutating fun applyAction(_ tag: u32) -> bool spec { effects no_alloc, no_recursion } {
        if tag >= 10 && tag <= 12 { self.activeRow = tag -% 10
            return true }
        if tag >= 20 && tag <= 22 { self.materialIdx = tag -% 20
            return true }
        if tag == 30 { self.isDark = !self.isDark
            return true }
        if tag == 31 { self.highContrast = !self.highContrast
            return true }
        if tag == 32 { self.armed = !self.armed
            return true }
        if tag == 33 { self.diffNoColor = !self.diffNoColor
            return true }
        false
    }
}

/// Bundled per-frame render parameters keeping helper signatures compact (`<= 8` params).
struct FrameCtx: Sendable {
    let theme: UITheme
    let sa: TitlebarSafeArea
    let winNode: u32
    let winSlot: u32
    let focusedId: u64
    let width: f32
    let height: f32
    let scale: f32
}

/// Core layout, Metal `DisplayList` paint, SF Symbols, `CraftKit`, and `A11yTree` builder.
pub struct GlassShowcase: Sendable {
    private static fun rowName(_ idx: u32) -> Str spec { effects no_alloc, no_recursion } { idx == 0 ? "Overview" : (idx == 1 ? "Telemetry" : "Accessibility") }
    private static fun rowSymbol(_ idx: u32) -> Str spec { effects no_alloc, no_recursion } { idx == 0 ? "sparkles" : (idx == 1 ? "cpu" : "accessibility") }
    private static fun pushA11y(_ tree: A11yTree, _ ctx: FrameCtx, parent: u32, id: u64, role: A11yRole, tag: u32, bounds: Rect, label: Str, selected: bool) {
        var st: A11yState = selected ? A11yState.selected : A11yState.none
        if ctx.focusedId == id { st = st.union(A11yState.focused) }
        let _n: u32 = tree.pushNode(nodeId: id, parentIdx: parent, role: role, state: st, actionTag: tag, bounds: bounds, label: label)
    }

    private static fun paintHeader(_ dl: DisplayList, _ atlas: FontAtlas, _ cf: ConcentricField, _ tree: A11yTree, _ st: ShowcaseState, _ ctx: FrameCtx) {
        let topH: f32 = FloatMath.max(ctx.sa.topHeight, 38.0)
        let leadX: f32 = FloatMath.max(ctx.sa.leadingInset, 96.0)
        let pillW: f32 = ctx.sa.isBeingShared ? 196.0 : 148.0
        let pillR = Rect(x: leadX, y: 7.0, width: pillW, height: 24.0)
        let _sd: bool = CraftKit.statusDot(dl, pillR, label: ctx.sa.isBeingShared ? "SHARING CAPSULE" : "SAFE CLEARANCE", dotColor: ctx.sa.isBeingShared ? ctx.theme.warning : ctx.theme.success, theme: ctx.theme, backingScale: ctx.scale)
        let _s0: bool = SFSymbolDraw.draw(dl, atlas, name: "shield.lefthalf.filled", x: pillR.maxX + 10.0, y: 11.0, pointSize: 15.0, color: ctx.theme.accent, backingScale: ctx.scale)
        let segW: f32 = 228.0
        let segRect = Rect(x: FloatMath.max(ctx.width - segW - Spacing.lg, pillR.maxX + 36.0), y: 5.0, width: segW, height: 28.0)
        let _sg: bool = CraftKit.segmentedTabs(dl, cf, segRect, segmentCount: 3, activePos: st.tabProg, theme: ctx.theme, backingScale: ctx.scale)
        let tgNode: u32 = tree.pushNode(nodeId: 200, parentIdx: ctx.winNode, role: .tabGroup, state: A11yState.none, actionTag: 0, bounds: segRect, label: "Window Material")
        let segCell: f32 = segRect.width / 3.0
        for i in 0..3 {
            let iu = i as u32
            let cell = Rect(x: segRect.x + (i as f32) * segCell, y: segRect.y, width: segCell, height: segRect.height)
            let lbl: Str = iu == 0 ? "Glass" : (iu == 1 ? "Material" : "Solid")
            let ink: u32 = (st.materialIdx == iu && ctx.theme.isHighContrast) ? ctx.theme.accentText : ctx.theme.primaryText
            let _tx: f32 = FontDraw.drawText(dl, atlas, lbl, x: cell.x + 14.0, y: cell.y + 18.0, fontSize: TypographyScale.subheadline, rgba: ink, scale: ctx.scale)
            GlassShowcase.pushA11y(tree, ctx, parent: tgNode, id: 20 +% (i as u64), role: .tab, tag: 20 +% iu, bounds: cell, label: lbl, selected: st.materialIdx == iu)
        }
        let _div: bool = dl.rect(Rect(x: 0.0, y: topH, width: ctx.width, height: 1.0 / FloatMath.max(ctx.scale, 1.0)), color: ctx.theme.separator)
    }

    private static fun paintSidebar(_ dl: DisplayList, _ atlas: FontAtlas, _ cf: ConcentricField, _ tree: A11yTree, _ st: ShowcaseState, _ ctx: FrameCtx) {
        let topY: f32 = FloatMath.max(ctx.sa.topHeight, 38.0)
        let sbRect = Rect(x: Spacing.md, y: topY + Spacing.md, width: 208.0, height: FloatMath.max(ctx.height - topY - Spacing.xl, 120.0))
        let sbSlot: u32 = CraftKit.glassCard(dl, cf, sbRect, theme: ctx.theme, elevated: false, layer: 1, parentSlot: ctx.winSlot, backingScale: ctx.scale)
        let listNode: u32 = tree.pushNode(nodeId: 100, parentIdx: ctx.winNode, role: .list, state: A11yState.none, actionTag: 0, bounds: sbRect, label: "Sections")
        for i in 0..3 {
            let iu = i as u32
            let rr = Rect(x: sbRect.x + Spacing.sm, y: sbRect.y + Spacing.sm + (i as f32) * 34.0, width: sbRect.width - Spacing.lg, height: 28.0)
            let act: bool = st.activeRow == iu
            let _row: bool = CraftKit.sidebarRow(dl, cf, rr, label: GlassShowcase.rowName(iu), active: act, hovered: st.hoverTag == 10 +% iu, theme: ctx.theme, parentSlot: sbSlot, hasIconBox: false, badgeCount: iu == 1 ? 6 : -1, backingScale: ctx.scale)
            let symCol: u32 = act ? (ctx.theme.isHighContrast ? ctx.theme.accentText : ctx.theme.accent) : ctx.theme.mutedText
            let _ic: bool = SFSymbolDraw.draw(dl, atlas, name: GlassShowcase.rowSymbol(iu), x: rr.x + 12.0, y: rr.y + 6.0, pointSize: 13.0, color: symCol, backingScale: ctx.scale)
            GlassShowcase.pushA11y(tree, ctx, parent: listNode, id: 10 +% (i as u64), role: .row, tag: 10 +% iu, bounds: rr, label: GlassShowcase.rowName(iu), selected: act)
        }
    }

    private static fun paintActionRow(_ dl: DisplayList, _ tree: A11yTree, _ st: ShowcaseState, _ ctx: FrameCtx, cardX: f32, by: f32, cardW: f32) {
        let b0 = Rect(x: cardX + Spacing.lg, y: by, width: 118.0, height: 32.0)
        let b1 = Rect(x: b0.maxX + Spacing.sm, y: by, width: 126.0, height: 32.0)
        let b2 = Rect(x: b1.maxX + Spacing.sm, y: by, width: 118.0, height: 32.0)
        let b3 = Rect(x: b2.maxX + Spacing.sm, y: by, width: 118.0, height: 32.0)
        let _ab0: bool = CraftKit.actionButton(dl, b0, label: st.isDark ? "Light" : "Dark", role: .primary, state: CraftControlState(hovered: st.hoverTag == 30, pressed: false, focused: ctx.focusedId == 30, disabled: false), theme: ctx.theme, backingScale: ctx.scale)
        let _ab1: bool = CraftKit.actionButton(dl, b1, label: st.highContrast ? "Standard" : "Hi-Contrast", role: .secondary, state: CraftControlState(hovered: st.hoverTag == 31, pressed: false, focused: ctx.focusedId == 31, disabled: false), theme: ctx.theme, backingScale: ctx.scale)
        let _ab2: bool = CraftKit.actionButton(dl, b2, label: st.armed ? "ARMED" : "Arm TE", role: .armedWarning, state: CraftControlState(hovered: st.hoverTag == 32, pressed: false, focused: ctx.focusedId == 32, disabled: false), theme: ctx.theme, backingScale: ctx.scale)
        let _ab3: bool = CraftKit.actionButton(dl, b3, label: "CVD Glyphs", role: .destructive, state: CraftControlState(hovered: st.hoverTag == 33, pressed: false, focused: ctx.focusedId == 33, disabled: false), theme: ctx.theme, backingScale: ctx.scale)
        GlassShowcase.pushA11y(tree, ctx, parent: ctx.winNode, id: 30, role: .button, tag: 30, bounds: b0, label: "Toggle Appearance", selected: false)
        GlassShowcase.pushA11y(tree, ctx, parent: ctx.winNode, id: 31, role: .button, tag: 31, bounds: b1, label: "Toggle High Contrast", selected: st.highContrast)
        GlassShowcase.pushA11y(tree, ctx, parent: ctx.winNode, id: 32, role: .button, tag: 32, bounds: b2, label: "Toggle Armed Signal", selected: st.armed)
        GlassShowcase.pushA11y(tree, ctx, parent: ctx.winNode, id: 33, role: .button, tag: 33, bounds: b3, label: "Toggle Differentiate Without Color", selected: st.diffNoColor)
        let togRect = Rect(x: cardX + Spacing.lg, y: by + 50.0, width: 42.0, height: 24.0)
        let _tg: bool = CraftKit.togglePill(dl, togRect, progress: st.toggleProg, focused: ctx.focusedId == 34, differentiateWithoutColor: st.diffNoColor, theme: ctx.theme, backingScale: ctx.scale)
        GlassShowcase.pushA11y(tree, ctx, parent: ctx.winNode, id: 34, role: .switchControl, tag: 32, bounds: togRect, label: "Armed Switch", selected: st.armed)
        let _pb: bool = CraftKit.progressBar(dl, Rect(x: togRect.maxX + Spacing.lg, y: by + 54.0, width: FloatMath.max(cardW - 104.0, 120.0), height: 16.0), fraction: st.armed ? 0.94 : 0.68, theme: ctx.theme, showPercent: true, tint: st.armed ? ctx.theme.warning : ctx.theme.accent)
    }

    private static fun paintDetailCard(_ dl: DisplayList, _ atlas: FontAtlas, _ cf: ConcentricField, _ tree: A11yTree, _ st: ShowcaseState, _ ctx: FrameCtx) {
        let topY: f32 = FloatMath.max(ctx.sa.topHeight, 38.0)
        let cardX: f32 = 236.0
        let cardW: f32 = FloatMath.max(ctx.width - cardX - Spacing.md, 260.0)
        let cardH: f32 = FloatMath.max(ctx.height - topY - Spacing.xl, 220.0)
        let cardRect = Rect(x: cardX, y: topY + Spacing.md, width: cardW, height: cardH)
        let _cs: u32 = CraftKit.glassCard(dl, cf, cardRect, theme: ctx.theme, elevated: true, layer: 1, parentSlot: ctx.winSlot, backingScale: ctx.scale)
        let headX: f32 = cardRect.x + Spacing.lg + ctx.sa.detailHeaderLeadingOffset(sidebarWidth: 236.0)
        let titleBytes: Span<u8> = b"Rams x Apple x TE Chromeless Surface - 120Hz Metal Retina Showcase"
        let _tw: f32 = FontDraw.drawBytesTruncated(dl, atlas, titleBytes, count: titleBytes.count, x: headX, baselineY: cardRect.y + 34.0, fontSize: TypographyScale.title, rgba: ctx.theme.primaryText, scale: ctx.scale, fontSlot: 0, maxWidth: FloatMath.max(cardW - 64.0, 120.0))
        let _ic1: bool = SFSymbolDraw.draw(dl, atlas, name: "memorychip", x: cardRect.x + Spacing.lg, y: cardRect.y + 52.0, pointSize: 15.0, color: ctx.theme.secondaryText, backingScale: ctx.scale)
        let _ic2: bool = SFSymbolDraw.draw(dl, atlas, name: "sun.max", x: cardRect.x + Spacing.lg + 26.0, y: cardRect.y + 52.0, pointSize: 15.0, color: ctx.theme.warning, backingScale: ctx.scale)
        let subBytes: Span<u8> = b"6-Mode WCAG 2.2 + APCA W3 | 1px Specular Glass Rim | Live A11y & VoiceOver"
        let _sw: f32 = FontDraw.drawBytesTruncated(dl, atlas, subBytes, count: subBytes.count, x: cardRect.x + Spacing.lg + 54.0, baselineY: cardRect.y + 64.0, fontSize: TypographyScale.callout, rgba: ctx.theme.secondaryText, scale: ctx.scale, fontSlot: 0, maxWidth: FloatMath.max(cardW - 92.0, 100.0))
        GlassShowcase.paintActionRow(dl, tree, st, ctx, cardX: cardX, by: cardRect.y + 92.0, cardW: cardW)
    }

    /// Renders one complete showcase frame into `(dl, cf, tree)` and paints the post-pass `FocusEngine` halo.
    pub static fun renderFrame(
        _ dl: DisplayList, _ atlas: FontAtlas, _ cf: ConcentricField, _ tree: A11yTree,
        _ focus: FocusEngine, _ st: ShowcaseState, _ sa: TitlebarSafeArea,
        reduceTransparency: bool, size: Size, scale: f32
    ) -> UITheme {
        let theme: UITheme = st.activeTheme(reduceTransparency: reduceTransparency)
        atlas.beginFrame()
        cf.reset()
        dl.reset(width: size.width, height: size.height)
        tree.beginFrame()
        let winRect = Rect(x: 0.0, y: 0.0, width: size.width, height: size.height)
        let winSlot: u32 = cf.publishUniform(frame: winRect, radius: sa.cornerRadius, layer: 0)
        if theme.canvasTop != 0 { let _bg: bool = dl.gradient(winRect, top: theme.canvasTop, bottom: theme.canvasBottom, radius: sa.cornerRadius) }
        let winNode: u32 = tree.pushNode(nodeId: 1, parentIdx: A11yTree.noNode, role: .window, state: A11yState.none, actionTag: 0, bounds: winRect, label: "al Glass Showcase")
        let ctx = FrameCtx(theme: theme, sa: sa, winNode: winNode, winSlot: winSlot, focusedId: focus.focusedNodeId, width: size.width, height: size.height, scale: scale)
        GlassShowcase.paintHeader(dl, atlas, cf, tree, st, ctx)
        GlassShowcase.paintSidebar(dl, atlas, cf, tree, st, ctx)
        GlassShowcase.paintDetailCard(dl, atlas, cf, tree, st, ctx)
        let _diffs: u32 = tree.commitFrame()
        let _ring: bool = focus.paintFocusRing(dl, tree, accentRGBA: theme.accent, surfaceRGBA: theme.backdropRef, cornerRadius: 8.0, increaseContrast: theme.isHighContrast)
        theme
    }

    /// Runs headless verification across all 6 `UITheme` modes + normal & `"Being Shared"` safe areas (`0` violations).
    pub static fun runHeadlessSmoke() -> i32 spec { effects io.stdio } {
        let fData: FontData = do { try FontCatalog.load(.system) } catch _ { return 2 }
        let face: FontFace = do { try FontFace.parse(consume fData) } catch _ { return 3 }
        let atlas = FontAtlas(consume face, width: 1024, height: 1024)
        let dl = DisplayList(capacity: 2048)
        let cf = ConcentricField(capacity: 32)
        let tree = A11yTree(capacity: 64)
        defer { atlas.release()
            dl.release()
            cf.release()
            tree.release() }
        var focus = FocusEngine()
        var st = ShowcaseState.initial()
        var totalCmds: u64 = 0
        for m in 0..6 {
            st.isDark = (m % 2) == 0
            st.materialIdx = m < 2 ? 0 : (m < 4 ? 1 : 2)
            st.highContrast = m >= 4
            st.armed = (m & 1) != 0
            st.diffNoColor = st.highContrast
            st.toggleProg = st.armed ? 1.0 : 0.0
            st.tabProg = st.materialIdx as f32
            let sa: TitlebarSafeArea = m == 1 ? TitlebarProbe.computeSafeArea(windowWidth: 960.0, windowHeight: 620.0, layoutRectHeight: 584.0, leftMaxX: 172.0, rightMinX: 960.0, maxWidgetBottom: 28.0, isRightToLeft: false, isFullScreen: false, hasSharingSession: true, isMacOS26: true) : TitlebarSafeArea.standard(isMacOS26: true)
            let theme: UITheme = GlassShowcase.renderFrame(dl, atlas, cf, tree, focus, st, sa, reduceTransparency: st.highContrast, size: Size(width: 960.0, height: 620.0), scale: 2.0)
            let rep: A11yAuditReport = A11yAuditor.audit(tree, theme, increaseContrast: theme.isHighContrast, differentiateWithoutColor: st.diffNoColor)
            if !rep.passed || dl.count < 20 { return 10 +% (m as i32) }
            totalCmds +%= dl.count as u64
        }
        if focus.handleKey(tree, keyCode: KeyCode.tab, modifiers: 0).kind != .focusMoved { return 20 }
        IO.println("ui_glass_showcase: PASS 6/6 modes (a11y=0 violations, totalCmds=\(totalCmds))")
        0
    }

    private static fun hasHeadlessFlag(argc: i32, _ argv: Str) -> bool spec { effects unsafe, no_alloc, no_recursion } {
        let n = argc > 0 ? (argc as usize) : 0
        let flag: Span<u8> = b"--headless-smoke"
        for i in 1..n {
            let p = UnsafeRawBuffer.argvAt(argv, i) as *u8
            var ok = true
            for j in 0..flag.count { if p[j] != flag[j] { ok = false
                break } }
            if ok && p[flag.count] == 0 { return true }
        }
        false
    }

    private static fun handlePointerDown(_ ev: UIEvent, _ win: NativeWindow, _ tree: A11yTree, _ sa: TitlebarSafeArea, focus: inout FocusEngine, st: inout ShowcaseState) -> bool {
        let hitIdx: u32 = tree.hitTest(x: ev.x, y: ev.y)
        if hitIdx != A11yTree.noNode {
            let node: A11yNode = tree.nodeAt(hitIdx)
            if node.actionTag != 0 {
                focus.setPointerFocus(tree, nodeId: node.nodeId)
                return st.applyAction(node.actionTag)
            }
        }
        if ev.y < FloatMath.max(sa.topHeight, 38.0) && !sa.isPointInSystemControls(x: ev.x, y: ev.y, windowWidth: win.contentSize.width) {
            let _d: bool = win.beginWindowDrag()
        }
        false
    }

    private static fun processEvent(_ ev: UIEvent, _ win: NativeWindow, _ tree: A11yTree, _ sa: TitlebarSafeArea, focus: inout FocusEngine, st: inout ShowcaseState, quitOut: inout bool) -> bool {
        if ev.kind == EventKind.windowClosed { quitOut = true
            return false }
        if ev.kind == EventKind.keyDown {
            if ev.keyCode == KeyCode.escape { quitOut = true
                return false }
            let out: FocusOutcome = focus.handleKey(tree, keyCode: ev.keyCode, modifiers: ev.modifiers)
            return out.kind == .activated ? st.applyAction(out.actionTag) : (out.kind == .focusMoved)
        }
        if ev.kind == EventKind.pointerDown { return GlassShowcase.handlePointerDown(ev, win, tree, sa, &focus, &st) }
        if ev.kind == EventKind.pointerMoved {
            let hitIdx: u32 = tree.hitTest(x: ev.x, y: ev.y)
            let tag: u32 = hitIdx != A11yTree.noNode ? tree.nodeAt(hitIdx).actionTag : 0
            if tag != st.hoverTag { st.hoverTag = tag
                return true }
        }
        false
    }

    private static fun applyLivePrefs(_ prefs: SystemA11yPrefs, st: inout ShowcaseState) { st.isDark = prefs.isDarkMode
        st.highContrast = prefs.increaseContrast
        st.diffNoColor = prefs.differentiateWithoutColor }
    private static fun runEventLoop(_ win: NativeWindow, _ atlas: FontAtlas, _ dl: DisplayList, _ cf: ConcentricField, _ tree: A11yTree, _ bridge: DarwinA11yBridge, _ prefsObs: A11yPrefsObserver) {
        var prefs: SystemA11yPrefs = SystemA11yPrefs.readLive()
        var focus = FocusEngine()
        var st = ShowcaseState.initial()
        GlassShowcase.applyLivePrefs(prefs, &st)
        var lastMat: u32 = 99
        var lastW: f32 = 0.0
        var lastH: f32 = 0.0
        var dirty = true
        var quit = false
        while win.isOpen && !quit limit 100_000_000 {
            if prefsObs.consumeChanged() { prefs = SystemA11yPrefs.readLive()
                GlassShowcase.applyLivePrefs(prefs, &st)
                dirty = true }
            let act: A11yActionEvent = bridge.pollAction()
            if act.kind == .press && st.applyAction(act.actionTag) { dirty = true }
            if st.materialIdx != lastMat { let _e: WindowMaterialMode = win.setMaterialMode(st.windowMaterial())
                lastMat = st.materialIdx
                dirty = true }
            let sz: Size = win.contentSize
            if sz.width != lastW || sz.height != lastH { lastW = sz.width
                lastH = sz.height
                dirty = true }
            let sa: TitlebarSafeArea = win.titlebarSafeArea()
            if dirty {
                st.toggleProg = st.armed ? 1.0 : 0.0
                st.tabProg = st.materialIdx as f32
                let _th: UITheme = GlassShowcase.renderFrame(dl, atlas, cf, tree, focus, st, sa, reduceTransparency: prefs.reduceTransparency, size: sz, scale: win.backingScale)
                let _n: u32 = bridge.syncAndPostNotifications(tree)
                win.syncFontAtlas(atlas)
                let _p: bool = win.presentTransparent(dl, synchronous: false)
                dirty = false
            }
            if GlassShowcase.processEvent(win.waitEvent(timeoutSeconds: 0.5), win, tree, sa, &focus, &st, &quit) { dirty = true }
        }
    }
    private static fun runInteractive() -> i32 {
        let fData: FontData = do { try FontCatalog.load(.system) } catch _ { return 2 }
        let face: FontFace = do { try FontFace.parse(consume fData) } catch _ { return 3 }
        let atlas = FontAtlas(consume face, width: 2048, height: 2048)
        let win: NativeWindow = NativeWindow.openChromeless(title: "al Glass Showcase", width: 960.0, height: 620.0, material: WindowMaterialMode.liquidGlass, maxCommands: 4096)
        if !win.isValid { win.close()
            atlas.release()
            return 1 }
        let _okA: bool = win.setFontAtlas(atlas)
        let dl = DisplayList(capacity: 4096)
        let cf = ConcentricField(capacity: 32)
        let tree = A11yTree(capacity: 128)
        let bridge = DarwinA11yBridge(capacity: 128)
        let prefsObs = A11yPrefsObserver()
        defer { atlas.release()
            win.close()
            dl.release()
            cf.release()
            tree.release()
            bridge.release()
            prefsObs.release() }
        if Target.os == .macOS {
            let rawView: u64 = unsafe { ObjCObject.fromRaw(win.rawNSWindow).send0("contentView").rawAddress }
            unsafe { bridge.attachToView(rawView) }
        }
        GlassShowcase.runEventLoop(win, atlas, dl, cf, tree, bridge, prefsObs)
        0
    }
    /// CLI entrypoint (`--headless-smoke` runs automated 6-mode A11y & render smoke test).
    pub static fun runCli(argc: i32, _ argv: Str) -> i32 spec { effects io.stdio, unsafe } {
        let isHeadless: bool = unsafe { GlassShowcase.hasHeadlessFlag(argc: argc, argv) }
        isHeadless ? GlassShowcase.runHeadlessSmoke() : GlassShowcase.runInteractive()
    }
}
/// Standalone entry point for `examples/ui_glass_showcase.al`.
pub fun main(_ argc: i32, _ argv: Str) -> i32 spec { effects io.stdio, unsafe } { GlassShowcase.runCli(argc: argc, argv) }
