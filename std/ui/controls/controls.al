/// Apple macOS 26 & Loom Workspace Controls (`al.std.ui.controls.controls` — `BSOTA-57 W77-B`).
///
/// Zero per-frame heap allocations across `SegmentedControl`, `Label(title, systemImage:)`,
/// `Form`, `LabeledContent`, `SearchField`, `ScrollView`, `NavigationSplitView`, `SidebarItem`,
/// `Toolbar`, `ListRow`, `Banner`, `EmptyState`, and `AlertDialog`.
///
/// ```al
/// let scene = UIScene(capacity: 64)
/// defer { scene.release() }
/// let theme = UITheme.dark()
/// let n: u32 = renderScene(scene) { SidebarItem("Inbox", count: 3, selected: true, theme: theme) { return } }
/// n >= 1
/// ```
proven mod al.std.ui.controls.controls

use al.std.graphics.render.render
use al.std.graphics.vector.sf_symbol_draw
use al.std.math.float_math
use al.std.math.geometry
use al.std.ui.controls.components
use al.std.ui.controls.text_field
use al.std.ui.core.arena
use al.std.ui.core.interaction
use al.std.ui.core.paint
use al.std.ui.core.theme
use al.std.ui.dsl.dsl
use al.std.ui.dsl.environment
use al.std.ui.dsl.ui_builder
use al.std.ui.dsl.view

/// Apple-native `Label(title, systemImage:)` — proportional vector SF Symbol badge (`SFSymbolDraw`-compatible
/// via `ViewFlags.sfSymbol`) + `6pt` gap + crisp `13pt` label.
@discardableResult
pub fun Label(
    _ title: Str,
    systemImage: Str,
    tint: u32 = 0,
    theme: UITheme = UITheme.dark(),
    size: f32 = 13.0
) -> View {
    let iconCol: u32 = tint != 0 ? tint : theme.accent
    let hasSym: bool = unsafe { *(systemImage as *u8) } != 0
    let rowH: f32 = FloatMath.max(size + 8.0, 22.0)
    HStack(spacing: 6.0, alignment: .center) {
        if hasSym {
            SFSymbolBadge(systemImage, size: FloatMath.max(size, 13.0), tint: iconCol, ink: theme.accentText, withPill: true)
        }
        Text(title).font(size: size).foregroundColor(theme.primaryText)
    }.frame(height: rowH)
}

/// Computes the `SFSymbolDraw` Retina `FontAtlas` cache key for a `Label` / `SidebarItem` SF Symbol (`no_alloc`).
pub fun labelSymbolCacheKey(_ systemImage: Str, pointSize: f32 = 14.0) -> u32
spec { effects no_alloc, no_recursion } {
    SFSymbolDraw.cacheKey(systemImage, pointSize: pointSize, weight: 0.0, symbolScale: 2, backingScale: 2.0)
}

/// Apple-native sliding-pill `SegmentedControl` honoring `UIStyleEnv` (`ControlSize`, custom `tint`, Loom `.busy`).
@discardableResult
pub fun SegmentedControl(
    selection: inout u32,
    _ titles: Span<Str>,
    theme: UITheme = UITheme.dark(),
    baseId: u32 = 0,
    styleEnv: UIStyleEnv = UIStyleEnv.defaults()
) -> View {
    let cs: ControlSize = styleEnv.controlSize
    let n: usize = titles.count <= 8 ? titles.count : 8
    let accentCol: u32 = styleEnv.effectiveTint(theme)
    let selFill: u32 = (theme.isHighContrast || styleEnv.tint != 0) ? accentCol : theme.elevated
    let selInk: u32 = (theme.isHighContrast || styleEnv.tint != 0) ? theme.accentText : theme.primaryText
    let innerH: f32 = FloatMath.max(cs.height - 4.0, 14.0)
    let innerR: f32 = FloatMath.max(cs.cornerRadius - 1.0, 3.0)
    let canFire: bool = styleEnv.acceptsInput
    let v: View = HStack(spacing: 2.0, alignment: .center) {
        for i in 0..n {
            let iu = i as u32
            let isSel: bool = selection == iu
            let segId: u32 = baseId != 0 ? (baseId +% iu) : 0
            let btn: View = Button(titles[i], id: segId, disabled: !styleEnv.isEnabled) { if canFire { selection = iu } }
                .font(size: cs.fontSize)
                .frame(height: innerH)
                .flex(1.0)
            if isSel {
                _ = btn
                    .foregroundColor(selInk)
                    .background(selFill, cornerRadius: innerR)
                    .border(theme.isHighContrast ? theme.cardBorder : theme.rimLightTop, width: 0.75)
                    .shadow(radius: 2.0)
            } else {
                _ = btn
                    .foregroundColor(theme.secondaryText)
                    .interactiveBackground(base: 0x0000_0000, hover: theme.secondaryHover, press: theme.secondaryPress, cornerRadius: innerR)
            }
        }
    }
        .padding(2.0)
        .frame(height: cs.height)
        .background(theme.secondary, cornerRadius: cs.cornerRadius + 1.0)
        .border(theme.cardBorder, width: 1.0)
    styleEnv.isEnabled ? v : v.opacity(0.5)
}

/// Apple System Settings inset-grouped `Form` container (`10pt` radius, `16pt` horizontal padding, hairline border).
@discardableResult
pub fun Form(theme: UITheme = UITheme.dark(), spacing: f32 = 8.0, _ content: () -> void) -> View {
    VStack(spacing: spacing) { content() }
        .padding(horizontal: 16.0, vertical: 10.0)
        .background(theme.surface, cornerRadius: 10.0)
        .border(theme.cardBorder, width: 1.0)
}

/// Apple `0.5pt` inset hairline divider for separating rows inside `Form` / `Section`.
@discardableResult
pub fun FormDivider(theme: UITheme = UITheme.dark()) -> View {
    Divider(color: theme.separator, thickness: 0.5)
}

/// Apple System Settings aligned row (`13pt` leading label + trailing value, optional tabular monospaced tracking).
@discardableResult
pub fun LabeledContent(
    _ label: Str,
    value: Str,
    monospaced: bool = false,
    theme: UITheme = UITheme.dark()
) -> View {
    HStack(spacing: 8.0, alignment: .center) {
        Text(label).font(size: 13.0).foregroundColor(theme.primaryText)
        Spacer()
        let v: View = Text(value).font(size: 13.0).foregroundColor(theme.secondaryText)
        if monospaced { _ = v.tracking(0.4) }
    }.frame(height: 28.0)
}

/// Zero-allocation integer variant of `LabeledContent`.
@discardableResult
pub fun LabeledContentInt(_ label: Str, value: i64, theme: UITheme = UITheme.dark()) -> View {
    HStack(spacing: 8.0, alignment: .center) {
        Text(label).font(size: 13.0).foregroundColor(theme.primaryText)
        Spacer()
        TextInt(value, size: 13.0).tracking(0.4).foregroundColor(theme.secondaryText)
    }.frame(height: 28.0)
}

private fun applySearchFieldKey(_ buffer: TextBuffer, id: u32, focused: bool) {
    if !focused { return }
    let key: u64 = UISceneInput.takeKeyIfFocused(targetID: id)
    if key == 0xFFFF_FFFF_FFFF_FFFF { return }
    let code = (key & 0xFFFF_FFFF) as u32
    if code == 53 { buffer.clear() }
    else { _ = buffer.handleMacKey(keyCode: code, modifiers: (key >> 32) as u32) }
}

/// Apple macOS 26 `SearchField` honoring `UIStyleEnv` (`ControlSize`, custom `tint` focus ring, Loom `.busy` suppression).
@discardableResult
pub fun SearchField(
    _ placeholder: Str,
    _ buffer: TextBuffer,
    id: u32,
    clearId: u32 = 0,
    theme: UITheme = UITheme.dark(),
    styleEnv: UIStyleEnv = UIStyleEnv.defaults()
) -> View {
    let cs: ControlSize = styleEnv.controlSize
    let canEdit: bool = styleEnv.acceptsInput
    let focused: bool = canEdit && id != 0 && UISceneInput.activeFocusedID() == id
    applySearchFieldKey(buffer, id: id, focused: focused)
    let hasText: bool = buffer.length > 0
    var viewBuf = Span<u8>(stack: 260)
    let count: usize = buffer.renderBytes(&viewBuf, showCaret: focused)
    let ring: u32 = focused ? styleEnv.effectiveTint(theme) : theme.cardBorder
    let cid: u32 = clearId != 0 ? clearId : (id != 0 ? (id +% 1) : 0)
    let v: View = ZStack {
        Button("", id: id, disabled: !styleEnv.isEnabled) {}
            .frame(height: cs.height)
            .background(theme.elevated, cornerRadius: cs.cornerRadius + 1.0)
            .border(ring, width: focused ? 2.0 : 1.0)
        HStack(spacing: 6.0, alignment: .center) {
            Text("Q").font(size: FloatMath.max(cs.fontSize - 2.0, 9.0)).foregroundColor(theme.mutedText)
            if hasText || focused {
                TextBytes(viewBuf, count: count).font(size: cs.fontSize).foregroundColor(theme.primaryText).flex(1.0)
            } else {
                Text(placeholder).font(size: cs.fontSize).foregroundColor(theme.mutedText).flex(1.0)
            }
            if hasText {
                Button("x", id: cid, disabled: !styleEnv.isEnabled) { if canEdit { buffer.clear() } }
                    .font(size: 10.0)
                    .frame(width: 16.0, height: 16.0)
                    .foregroundColor(theme.primaryText)
                    .background(theme.track, cornerRadius: 8.0)
            }
        }.padding(horizontal: 8.0, vertical: 0.0)
    }.frame(height: cs.height).clipped(true)
    styleEnv.isEnabled ? v : v.opacity(0.5)
}

/// GPU-clipped vertical scroll viewport with automatic wheel routing and macOS overlay scrollbar thumb.
@discardableResult
pub fun ScrollView(
    offset: inout f32,
    contentHeight: f32,
    viewportHeight: f32 = 300.0,
    spacing: f32 = 8.0,
    id: u32 = 900,
    theme: UITheme = UITheme.dark(),
    _ content: () -> void
) -> View {
    let viewH: f32 = FloatMath.clamp(FloatMath.sanitize(viewportHeight, fallback: 300.0), lower: 40.0, upper: 8192.0)
    let contH: f32 = FloatMath.clamp(FloatMath.sanitize(contentHeight, fallback: 0.0), lower: 0.0, upper: 100_000.0)
    let maxScroll: f32 = FloatMath.max(contH - viewH, 0.0)
    let deltaY: f32 = UISceneInput.takeScrollDelta(scrollHitID: id)
    offset = FloatMath.clamp(FloatMath.sanitize(offset, fallback: 0.0) - deltaY * 14.0, lower: 0.0, upper: maxScroll)
    let scrollable: bool = maxScroll > 1.0
    let thumbFrac: f32 = scrollable ? FloatMath.clamp(viewH / contH, lower: 0.12, upper: 0.9) : 1.0
    let scrollFrac: f32 = scrollable ? (offset / maxScroll) : 0.0
    let topWeight: f32 = scrollFrac * (1.0 - thumbFrac)
    let botWeight: f32 = (1.0 - scrollFrac) * (1.0 - thumbFrac)
    ZStack {
        ScrollContainer(scrollOffset: offset, spacing: spacing, id: id) { content() }.padding(horizontal: 2.0, vertical: 2.0)
        if scrollable {
            HStack(spacing: 0.0) {
                Spacer()
                VStack(spacing: 0.0) {
                    if topWeight > 0.002 { Spacer().flex(topWeight) }
                    HStack(spacing: 0.0) {}.flex(thumbFrac).background(theme.mutedText, cornerRadius: 3.0).opacity(0.55)
                    if botWeight > 0.002 { Spacer().flex(botWeight) }
                }.padding(horizontal: 3.0, vertical: 6.0).frame(width: 11.0)
            }
        }
    }
}

/// Native macOS two-column split workspace (`Sidebar` + hairline divider + flexible `Detail` pane).
@discardableResult
pub fun NavigationSplitView(sidebarWidth: f32 = 210.0, theme: UITheme = UITheme.dark(), sidebar: () -> void, detail: () -> void) -> View {
    let sbW: f32 = FloatMath.clamp(FloatMath.sanitize(sidebarWidth, fallback: 210.0), lower: 120.0, upper: 480.0)
    HStack(spacing: 0.0) {
        VStack(spacing: 6.0) { sidebar() }.padding(10.0).frame(width: sbW).background(theme.sidebar)
        HStack(spacing: 0.0) {}.frame(width: 1.0).background(theme.separator)
        VStack(spacing: 0.0) { detail() }.frame(width: 0.0).flex(1.0).gradientBackground(top: theme.canvasTop, bottom: theme.canvasBottom)
    }
}

/// macOS Finder/Settings-style sidebar row (`28pt` height, optional leading SF Symbol, `7pt` pill selection & count).
@discardableResult
pub fun SidebarItem(
    _ title: Str,
    count: i64 = -1,
    selected: bool,
    systemImage: Str = "",
    theme: UITheme = UITheme.dark(),
    id: u32 = 0,
    _ action: () -> void
) -> View {
    let base: u32 = selected ? theme.accent : 0x0000_0000
    let hover: u32 = selected ? theme.accentHover : theme.elevated
    let press: u32 = selected ? theme.accentPress : theme.secondaryPress
    let fg: u32 = selected ? theme.accentText : theme.primaryText
    let hasSym: bool = unsafe { *(systemImage as *u8) } != 0
    ZStack {
        Button("", id: id) { action() }.frame(height: 28.0).interactiveBackground(base: base, hover: hover, press: press, cornerRadius: 7.0)
        HStack(spacing: 6.0, alignment: .center) {
            if hasSym {
                SFSymbolBadge(systemImage, size: 12.0, tint: selected ? 0xFFFF_FF33 : theme.track, ink: fg, withPill: true)
            }
            Text(title).font(size: 13.0).foregroundColor(fg)
            Spacer()
            if count >= 0 { TextInt(count, size: 11.5).foregroundColor(selected ? theme.accentText : theme.mutedText) }
        }.padding(horizontal: 9.0, vertical: 0.0)
    }.frame(height: 28.0)
}

/// Unified macOS window toolbar header bar with title, optional subtitle, and trailing actions.
@discardableResult
pub fun Toolbar(_ title: Str, subtitle: Str = "", theme: UITheme = UITheme.dark(), _ trailing: () -> void) -> View {
    VStack(spacing: 0.0) {
        HStack(spacing: 10.0, alignment: .center) {
            VStack(spacing: 2.0) {
                Text(title).font(size: 15.0).tracking(-0.2).foregroundColor(theme.primaryText)
                if unsafe { *(subtitle as *u8) } != 0 { Text(subtitle).font(size: 11.5).foregroundColor(theme.mutedText) }
            }
            Spacer()
            HStack(spacing: 8.0, alignment: .center) { trailing() }
        }.padding(horizontal: 14.0, vertical: 8.0).frame(height: 48.0).background(theme.surface)
        Divider(color: theme.separator)
    }
}

/// Interactive list row with title, optional muted subtitle, and selected/hover state.
@discardableResult
pub fun ListRow(_ title: Str, subtitle: Str = "", selected: bool = false, theme: UITheme = UITheme.dark(), id: u32 = 0, _ action: () -> void) -> View {
    let hasSub: bool = unsafe { *(subtitle as *u8) } != 0
    let rowH: f32 = hasSub ? 48.0 : 34.0
    ZStack {
        Button("", id: id) { action() }
            .frame(height: rowH)
            .interactiveBackground(base: selected ? theme.elevated : theme.surface, hover: theme.secondaryHover, press: theme.secondaryPress, cornerRadius: 8.0)
            .border(selected ? theme.accent : theme.cardBorder, width: selected ? 1.5 : 1.0)
        VStack(spacing: 2.0) {
            Text(title).font(size: 13.0).foregroundColor(theme.primaryText)
            if hasSub { Text(subtitle).font(size: 11.5).foregroundColor(theme.mutedText) }
        }.padding(horizontal: 12.0, vertical: 6.0)
    }.frame(height: rowH)
}

/// Inline tinted status callout banner (`Banner("Synced to GPU", tint: theme.success)`).
@discardableResult
pub fun Banner(_ message: Str, tint: u32 = 0x0070_F3FF, theme: UITheme = UITheme.dark()) -> View {
    HStack(spacing: 10.0, alignment: .center) {
        HStack(spacing: 0.0) {}.frame(width: 3.5, height: 20.0).background(tint, cornerRadius: 2.0)
        Text(message).font(size: 13.0).foregroundColor(theme.primaryText)
        Spacer()
    }.padding(horizontal: 12.0, vertical: 7.0).background(theme.elevated, cornerRadius: 8.0).border(tint, width: 1.0)
}

/// Centered placeholder view when a list or search query returns no results (`ContentUnavailableView`).
@discardableResult
pub fun EmptyState(_ title: Str, subtitle: Str, theme: UITheme = UITheme.dark()) -> View {
    VStack(spacing: 6.0, alignment: .center) {
        Spacer()
        Text(title).font(size: 15.0).alignment(.center).foregroundColor(theme.primaryText)
        Text(subtitle).font(size: 13.0).alignment(.center).foregroundColor(theme.mutedText)
        Spacer()
    }.padding(24.0).opacity(0.85)
}

/// Deterministic Z-ordered macOS confirmation alert modal (`AlertDialog`).
pub fun AlertDialog(
    isPresented: bool, title: Str, message: Str, confirmTitle: Str = "Confirm",
    destructive: bool = true, theme: UITheme = UITheme.dark(), onCancel: () -> void, onConfirm: () -> void
) {
    if !isPresented { return }
    ZStack(alignment: .center) {
        HStack(spacing: 0.0) {}.background(theme.scrim)
        VStack(spacing: 12.0) {
            Text(title).font(size: 16.0).foregroundColor(theme.primaryText)
            Text(message).font(size: 13.0).foregroundColor(theme.secondaryText)
            HStack(spacing: 8.0) {
                AppleButton("Cancel", style: .bordered, theme: theme) { onCancel() }.flex(1.0)
                AppleButton(confirmTitle, style: .borderedProminent, role: destructive ? .destructive : .standard, theme: theme) { onConfirm() }.flex(1.0)
            }.frame(height: 30.0)
        }.padding(18.0).frame(width: 320.0).background(theme.surface, cornerRadius: 14.0).border(theme.cardBorder, width: 1.0).shadow(radius: 24.0)
    }
}

/// Zero-prop-drilling context-auto `Label` pulling `theme` from `UIContext.current()`.
@discardableResult
pub fun AutoLabel(_ title: Str, systemImage: Str, tint: u32 = 0, size: f32 = 13.0) -> View {
    Label(title, systemImage: systemImage, tint: tint, theme: UIContext.current().theme, size: size)
}
/// Zero-prop-drilling context-auto `Form` container pulling `theme` from `UIContext.current()`.
@discardableResult
pub fun AutoForm(spacing: f32 = 8.0, _ content: () -> void) -> View {
    Form(theme: UIContext.current().theme, spacing: spacing, content)
}
/// Zero-prop-drilling context-auto `SearchField` pulling `theme` & `styleEnv` from `UIContext.current()`.
@discardableResult
pub fun AutoSearchField(_ placeholder: Str, _ buffer: TextBuffer, id: u32, clearId: u32 = 0) -> View {
    let ctx: UIContext = UIContext.current()
    SearchField(placeholder, buffer, id: id, clearId: clearId, theme: ctx.theme, styleEnv: ctx.styleEnv)
}
/// Zero-prop-drilling context-auto `SegmentedControl` pulling `theme` & `styleEnv` from `UIContext.current()`.
@discardableResult
pub fun AutoSegmentedControl(selection: inout u32, _ titles: Span<Str>, baseId: u32 = 0) -> View {
    let ctx: UIContext = UIContext.current()
    SegmentedControl(&selection, titles, theme: ctx.theme, baseId: baseId, styleEnv: ctx.styleEnv)
}
/// Zero-prop-drilling context-auto `LabeledContent` pulling `theme` from `UIContext.current()`.
@discardableResult
pub fun AutoLabeledContent(_ label: Str, value: Str, monospaced: bool = false) -> View {
    LabeledContent(label, value: value, monospaced: monospaced, theme: UIContext.current().theme)
}
/// Zero-prop-drilling context-auto `Banner` pulling `theme` & accent from `UIContext.current()`.
@discardableResult
pub fun AutoBanner(_ message: Str, tint: u32 = 0) -> View {
    let ctx: UIContext = UIContext.current()
    Banner(message, tint: tint != 0 ? tint : ctx.theme.accent, theme: ctx.theme)
}

suite "al.std.ui.controls.controls Apple macOS 26 workspace kit" {
    test "SegmentedControl, Label, Form, LabeledContent, SearchField, ScrollView & NavigationSplitView work cleanly" {
        let scene = UIScene(capacity: 256)
        let dl = DisplayList(capacity: 512)
        let qBuf = TextBuffer(capacity: 64)
        defer { scene.release()
            dl.release()
            qBuf.release() }
        let theme = UITheme.dark()
        var scrollY: f32 = 0.0
        var tab: u32 = 0
        var selected: i32 = 0
        let tabs: Span<Str> = ["Posture", "PF", "Net"]
        UISceneInput.setPendingScroll(scene, targetHitID: 900, deltaY: -4.0)
        UISceneInput.setFocused(scene, id: 700)
        UISceneInput.setPendingKey(scene, keyCode: 0, modifiers: 0)
        let n: u32 = renderScene(scene) {
            NavigationSplitView(sidebarWidth: 180.0, theme: theme, sidebar: {
                SidebarItem("Inbox", count: 4, selected: selected == 0, systemImage: "tray", theme: theme) { selected = 0 }
                SidebarItem("Security", selected: selected == 1, systemImage: "shield", theme: theme) { selected = 1 }
            }, detail: {
                Toolbar("Workspace", subtitle: "Apple macOS 26", theme: theme) {
                    SearchField("Filter...", qBuf, id: 700, clearId: 701, theme: theme).frame(width: 160.0)
                }
                SegmentedControl(&tab, tabs, theme: theme, baseId: 800)
                Form(theme: theme) {
                    Label("Smart Care", systemImage: "sparkles", theme: theme)
                    FormDivider(theme: theme)
                    LabeledContent("PF Anchor", value: "com.apple/260.Keystone", monospaced: true, theme: theme)
                }
                ScrollView(&scrollY, contentHeight: 600.0, viewportHeight: 200.0, id: 900, theme: theme) {
                    ListRow("First Note", subtitle: "Declarative GPU UI", selected: true, theme: theme) {}
                }.frame(height: 160.0)
            })
        }
        let laid: u32 = UISceneEngine.layout(scene, size: Size(width: 640.0, height: 420.0))
        let drawn: u32 = UISceneEngine.paint(scene, dl, size: Size(width: 640.0, height: 420.0))
        scene.setInteraction(hoveredID: 802, pressedID: 0, triggeredID: 802)
        _ = renderScene(scene) { SegmentedControl(&tab, tabs, theme: theme, baseId: 800) }
        expect(n > 20 && laid == n && drawn > 8 && scrollY > 50.0 && qBuf.length == 1 && tab == 2)
    }
}
