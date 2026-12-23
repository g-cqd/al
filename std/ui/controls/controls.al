/// Advanced SwiftUI+ declarative workspace controls (`al.std.ui.controls.controls`).
///
/// Built purely on `al.std.ui.{dsl,view,interaction,theme,components}` with zero imperative boilerplate:
/// - `ScrollView`: GPU-clipped mouse-wheel/trackpad scrollable viewport with macOS overlay scrollbar
/// - `NavigationSplitView`: macOS Sidebar + hairline divider + flexible Detail workspace
/// - `SidebarItem`, `Toolbar`, `ListRow`, `KeyValueRow`, `Banner`, `EmptyState`, `AlertDialog`
///
/// ```al
/// let scene = UIScene(capacity: 64)
/// let theme = UITheme.dark()
/// let n: u32 = renderScene(scene) { SidebarItem("Inbox", count: 3, selected: true, theme: theme) { return } }
/// n >= 1
/// ```
proven mod al.std.ui.controls.controls

use al.std.graphics.render.render
use al.std.math.float_math
use al.std.math.geometry
use al.std.ui.controls.components
use al.std.ui.core.arena
use al.std.ui.core.interaction
use al.std.ui.core.paint
use al.std.ui.core.theme
use al.std.ui.dsl.dsl
use al.std.ui.dsl.view

/// GPU-clipped vertical scroll viewport with automatic wheel routing and macOS overlay scrollbar thumb.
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
    let nextOff: f32 = FloatMath.sanitize(offset, fallback: 0.0) - deltaY * 14.0
    offset = FloatMath.clamp(nextOff, lower: 0.0, upper: maxScroll)
    let scrollable: bool = maxScroll > 1.0
    let thumbFrac: f32 = scrollable ? FloatMath.clamp(viewH / contH, lower: 0.12, upper: 0.9) : 1.0
    let scrollFrac: f32 = scrollable ? (offset / maxScroll) : 0.0
    let topWeight: f32 = scrollFrac * (1.0 - thumbFrac)
    let botWeight: f32 = (1.0 - scrollFrac) * (1.0 - thumbFrac)

    ZStack {
        ScrollContainer(scrollOffset: offset, spacing: spacing, id: id) {
            content()
        }.padding(horizontal: 2.0, vertical: 2.0)
        if scrollable {
            HStack(spacing: 0.0) {
                Spacer()
                VStack(spacing: 0.0) {
                    if topWeight > 0.002 {
                        Spacer().flex(topWeight)
                    }
                    HStack(spacing: 0.0) {}
                        .flex(thumbFrac)
                        .background(theme.mutedText, cornerRadius: 3.0)
                        .opacity(0.55)
                    if botWeight > 0.002 {
                        Spacer().flex(botWeight)
                    }
                }
                    .padding(horizontal: 3.0, vertical: 6.0)
                    .frame(width: 11.0)
            }
        }
    }
}

/// Native macOS two-column split workspace (`Sidebar` + hairline divider + flexible `Detail` pane).
pub fun NavigationSplitView(
    sidebarWidth: f32 = 210.0,
    theme: UITheme = UITheme.dark(),
    sidebar: () -> void,
    detail: () -> void
) -> View {
    let sbW: f32 = FloatMath.clamp(FloatMath.sanitize(sidebarWidth, fallback: 210.0), lower: 120.0, upper: 480.0)
    HStack(spacing: 0.0) {
        VStack(spacing: 10.0) {
            sidebar()
        }
            .padding(12.0)
            .frame(width: sbW)
            .background(theme.surface)
        HStack(spacing: 0.0) {}.frame(width: 1.0).background(theme.separator)
        VStack(spacing: 0.0) {
            detail()
        }
            .frame(width: 0.0)
            .flex(1.0)
            .gradientBackground(top: theme.canvasTop, bottom: theme.canvasBottom)
    }
}

/// macOS Finder/Notes-style sidebar navigation row with accent pill selection and optional count badge.
pub fun SidebarItem(
    _ title: Str,
    count: i64 = -1,
    selected: bool,
    theme: UITheme = UITheme.dark(),
    id: u32 = 0,
    _ action: () -> void
) -> View {
    let base: u32 = selected ? theme.accent : 0x0000_0000
    let hover: u32 = selected ? theme.accentHover : theme.elevated
    let press: u32 = selected ? theme.accentPress : theme.secondaryPress
    let fg: u32 = selected ? theme.accentText : theme.primaryText
    ZStack {
        Button("", id: id) { action() }
            .frame(height: 32.0)
            .interactiveBackground(base: base, hover: hover, press: press, cornerRadius: 8.0)
        HStack(spacing: 6.0, alignment: .center) {
            Text(title).font(size: 14.0).foregroundColor(fg)
            Spacer()
            if count >= 0 {
                TextInt(count, size: 12.0).foregroundColor(selected ? theme.accentText : theme.mutedText)
            }
        }.padding(horizontal: 10.0, vertical: 0.0)
    }.frame(height: 32.0)
}

/// Unified macOS window toolbar header bar with title, optional subtitle, and trailing actions.
pub fun Toolbar(
    _ title: Str,
    subtitle: Str = "",
    theme: UITheme = UITheme.dark(),
    _ trailing: () -> void
) -> View {
    VStack(spacing: 0.0) {
        HStack(spacing: 10.0, alignment: .center) {
            VStack(spacing: 2.0) {
                Text(title).font(size: 17.0).tracking(-0.2).foregroundColor(theme.primaryText)
                if unsafe { *(subtitle as *u8) } != 0 {
                    Text(subtitle).font(size: 12.0).foregroundColor(theme.mutedText)
                }
            }
            Spacer()
            HStack(spacing: 8.0, alignment: .center) {
                trailing()
            }
        }
            .padding(horizontal: 16.0, vertical: 10.0)
            .frame(height: 54.0)
            .background(theme.surface)
        Divider(color: theme.separator)
    }
}

/// Interactive list row with title, optional muted subtitle, and selected/hover state.
pub fun ListRow(
    _ title: Str,
    subtitle: Str = "",
    selected: bool = false,
    theme: UITheme = UITheme.dark(),
    id: u32 = 0,
    _ action: () -> void
) -> View {
    let hasSub: bool = unsafe { *(subtitle as *u8) } != 0
    let rowH: f32 = hasSub ? 54.0 : 38.0
    let bg: u32 = selected ? theme.elevated : theme.surface
    let borderCol: u32 = selected ? theme.accent : theme.cardBorder
    ZStack {
        Button("", id: id) { action() }
            .frame(height: rowH)
            .interactiveBackground(
            base: bg, hover: theme.secondaryHover, press: theme.secondaryPress, cornerRadius: 10.0
        )
            .border(borderCol, width: selected ? 1.5 : 1.0)
        VStack(spacing: 3.0) {
            Text(title).font(size: 14.0).foregroundColor(theme.primaryText)
            if hasSub {
                Text(subtitle).font(size: 12.0).foregroundColor(theme.mutedText)
            }
        }.padding(horizontal: 12.0, vertical: 8.0)
    }.frame(height: rowH)
}

/// Compact inspector key-value metadata row (`KeyValueRow("Backend", "Metal 120 Hz")`).
pub fun KeyValueRow(_ key: Str, _ value: Str, theme: UITheme = UITheme.dark()) -> View {
    HStack(spacing: 8.0, alignment: .center) {
        Text(key).font(size: 13.0).foregroundColor(theme.mutedText)
        Spacer()
        Text(value).font(size: 13.0).foregroundColor(theme.primaryText)
    }.frame(height: 24.0)
}

/// Inline tinted status callout banner (`Banner("Synced to GPU", tint: theme.success)`).
pub fun Banner(_ message: Str, tint: u32 = 0x0A84_FFFF, theme: UITheme = UITheme.dark()) -> View {
    HStack(spacing: 10.0, alignment: .center) {
        HStack(spacing: 0.0) {}.frame(width: 4.0, height: 22.0).background(tint, cornerRadius: 2.0)
        Text(message).font(size: 13.0).foregroundColor(theme.primaryText)
        Spacer()
    }
        .padding(horizontal: 12.0, vertical: 8.0)
        .background(theme.elevated, cornerRadius: 10.0)
        .border(tint, width: 1.0)
}

/// Centered placeholder view when a list or search query returns no results (`ContentUnavailableView`).
pub fun EmptyState(_ title: Str, subtitle: Str, theme: UITheme = UITheme.dark()) -> View {
    VStack(spacing: 6.0, alignment: .center) {
        Spacer()
        Text(title).font(size: 17.0).alignment(.center).foregroundColor(theme.primaryText)
        Text(subtitle).font(size: 13.0).alignment(.center).foregroundColor(theme.mutedText)
        Spacer()
    }.padding(24.0).opacity(0.85)
}

/// Deterministic Z-ordered macOS confirmation alert modal (`AlertDialog`).
pub fun AlertDialog(
    isPresented: bool,
    title: Str,
    message: Str,
    confirmTitle: Str = "Confirm",
    destructive: bool = true,
    theme: UITheme = UITheme.dark(),
    onCancel: () -> void,
    onConfirm: () -> void
) {
    if !isPresented {
        return
    }
    ZStack(alignment: .center) {
        HStack(spacing: 0.0) {}.background(theme.scrim)
        VStack(spacing: 14.0) {
            Text(title).font(size: 18.0).foregroundColor(theme.primaryText)
            Text(message).font(size: 14.0).foregroundColor(theme.secondaryText)
            HStack(spacing: 10.0) {
                SecondaryButton("Cancel", theme: theme) { onCancel() }.flex(1.0)
                if destructive {
                    DestructiveButton(confirmTitle, theme: theme) { onConfirm() }.flex(1.0)
                } else {
                    PrimaryButton(confirmTitle, theme: theme) { onConfirm() }.flex(1.0)
                }
            }.frame(height: 38.0)
        }
            .padding(20.0)
            .frame(width: 340.0)
            .background(theme.surface, cornerRadius: 18.0)
            .border(theme.cardBorder, width: 1.25)
            .shadow(radius: 26.0)
    }
}

suite "al.std.ui.controls.controls workspace components and ScrollView" {
    test "ScrollView consumes wheel delta, clamps offset, and NavigationSplitView + AlertDialog paint cleanly" {
        let scene = UIScene(capacity: 256)
        let dl = DisplayList(capacity: 512)
        let theme = UITheme.dark()
        var scrollY: f32 = 0.0
        var selected: i32 = 0
        var showAlert = true
        UISceneInput.setPendingScroll(scene, targetHitID: 900, deltaY: -4.0)
        let n: u32 = renderScene(scene) {
            ZStack {
                NavigationSplitView(sidebarWidth: 180.0, theme: theme, sidebar: {
                        SidebarItem("Inbox", count: 4, selected: selected == 0, theme: theme) { selected = 0 }
                        SidebarItem("Starred", count: 1, selected: selected == 1, theme: theme) { selected = 1 }
                    }, detail: {
                        Toolbar("Workspace", subtitle: "Pure-al Metal", theme: theme) {
                            Badge("120 Hz", tint: theme.success)
                        }
                        ScrollView(&scrollY, contentHeight: 600.0, viewportHeight: 200.0, id: 900, theme: theme) {
                            ListRow("First Note", subtitle: "Declarative GPU UI", selected: true, theme: theme) {}
                            ListRow("Second Note", subtitle: "4-bin subpixel SF Pro", theme: theme) {}
                        }.frame(height: 200.0)
                })
                AlertDialog(
                    isPresented: showAlert, title: "Delete?", message: "This removes the draft.",
                    theme: theme, onCancel: { showAlert = false }, onConfirm: { showAlert = false }
                )
            }
        }
        let laid: u32 = UISceneEngine.layout(scene, size: Size(width: 640.0, height: 400.0))
        let drawn: u32 = UISceneEngine.paint(scene, dl, size: Size(width: 640.0, height: 400.0))
        expect(n > 20)
        expect(laid == n)
        expect(drawn > 8)
        expect(scrollY > 50.0)
        expect(scrollY <= 400.0)
    }
}
