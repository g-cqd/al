/// Full SwiftUI+-grade macOS Workspace app built 100% declaratively in pure `al`!
///
/// Showcases every finding from our 4-pass UI pipeline study running live:
/// - `UIApp.runSpec(WindowSpec.desktop(...))` — zero imperative window, event, or GPU code
/// - Pure-`al` SF Pro Retina with CoreGraphics/GPUI 4-bin horizontal subpixel glyph quantization
/// - Tear-free `CAMetalLayer.presentsWithTransaction` synchronous 120 Hz live resize
/// - RenderBox-style `DisplayList.contentHash()` identical-frame GPU skip + hover coalescing
/// - `NavigationSplitView`, `Toolbar`, `SidebarItem`, live-filtering `TextField`, GPU-clipped
///   trackpad-scrollable `ScrollView`, `ListRow`, `KeyValueRow`, `Banner`, `.opacity()`, `AlertDialog`
///
/// Build and run:
///   `al run examples/ui_workspace_app.al`
mod examples.ui_workspace_app

use al.std.ui.controls.components
use al.std.ui.controls.controls
use al.std.ui.controls.text_field
use al.std.ui.core.theme
use al.std.ui.dsl.app
use al.std.ui.dsl.dsl
use al.std.ui.dsl.view
use al.std.ui.window.platform

private fun noteTitle(_ i: i32) -> Str {
    if i == 0 {
        return "macOS Metal + CoreAnimation Pipeline"
    }
    if i == 1 {
        return "4-Bin Subpixel Glyph Quantization"
    }
    if i == 2 {
        return "OpenType GPOS Kerning Engine"
    }
    if i == 3 {
        return "Linux Wayland + Vulkan Surface Contract"
    }
    if i == 4 {
        return "Zed GPUI 3-Phase Layout & Prepaint"
    }
    if i == 5 {
        return "Coffee / Iced Declarative Architecture"
    }
    if i == 6 {
        return "Zero-Alloc Flat SoA Scene Arena"
    }
    "Deterministic Linear Resource Teardown"
}

private fun noteSubtitle(_ i: i32) -> Str {
    if i == 0 {
        return "presentsWithTransaction synchronous live resize"
    }
    if i == 1 {
        return "0.00 / 0.25 / 0.50 / 0.75px CoreGraphics rhythm"
    }
    if i == 2 {
        return "LookupType 2 & 9 PairPos Format 1 & 2"
    }
    if i == 3 {
        return "xdg-shell + wp_fractional_scale_v1 + DisplayList"
    }
    if i == 4 {
        return "6 instanced SDF primitives + ContentMask scissor"
    }
    if i == 5 {
        return "One-call UIApp.runSpec + zero boilerplate"
    }
    if i == 6 {
        return "O(N) iterative layout, 0 heap allocs/frame"
    }
    "Compile-time proven defer release on all paths"
}

private fun noteMatches(_ query: TextBuffer, _ idx: i32) -> bool {
    query.matchesText(noteTitle(idx)) || query.matchesText(noteSubtitle(idx))
}

private fun notesScrollList(theme: UITheme, query: TextBuffer, selected: inout i32, scrollY: inout f32) {
    var matches: i64 = 0
    for i in 0..8 {
        if noteMatches(query, i as i32) {
            matches += 1
        }
    }
    if matches == 0 {
        EmptyState(
            "No Matching Notes",
            subtitle: "Clear the search field or press Cmd+Backspace",
            theme: theme
        ).frame(height: 230.0)
        return
    }
    let contentH: f32 = (matches as f32) * 62.0
    ScrollView(inout scrollY, contentHeight: contentH, viewportHeight: 230.0, id: 900, theme: theme) {
        for i in 0..8 {
            let idx: i32 = i as i32
            if noteMatches(query, idx) {
                ListRow(
                    noteTitle(idx),
                    subtitle: noteSubtitle(idx),
                    selected: selected == idx,
                    theme: theme
                ) { selected = idx }
            }
        }
    }.frame(height: 230.0)
}

private fun inspectorPanel(theme: UITheme, selected: i32, darkMode: bool, showReset: inout bool) {
    VStack(spacing: 12.0) {
        Banner(noteSubtitle(selected), tint: theme.accent, theme: theme)
        Section("PIPELINE TELEMETRY", theme: theme, spacing: 6.0) {
            KeyValueRow("Selected Note", noteTitle(selected), theme: theme)
            Divider(color: theme.separator)
            KeyValueRow("Text Rasterizer", "Pure-al 4-Bin Subpixel R8", theme: theme)
            Divider(color: theme.separator)
            KeyValueRow("Resize Sync", "CAMetalLayer Transaction", theme: theme)
            Divider(color: theme.separator)
            KeyValueRow("Appearance", darkMode ? "Dark HIG" : "Light HIG", theme: theme)
        }
        HStack(spacing: 10.0) {
            SecondaryButton("Reset Workspace", theme: theme) { showReset = true }.flex(1.0)
            Badge("120 Hz Metal", tint: theme.success)
        }.frame(height: 36.0)
    }
}

pub fun main() -> i32
spec { effects io<window> } {
    let query: TextBuffer = TextBuffer(capacity: 128)
    defer {
        query.release()
    }
    var darkMode: bool = true
    var section: i32 = 0
    var selected: i32 = 0
    var scrollY: f32 = 0.0
    var showReset: bool = false

    let spec: WindowSpec = WindowSpec.desktop(width: 820.0, height: 610.0)
    UIApp.runSpec(title: "al Workspace", spec) {
        let theme: UITheme = UITheme.forMode(darkMode ? .dark : .light)
        ZStack {
            NavigationSplitView(sidebarWidth: 215.0, theme: theme, sidebar: {
                    Text("WORKSPACE").font(size: 11.0).tracking(0.8).foregroundColor(theme.mutedText)
                    SidebarItem("Architecture Notes", count: 8, selected: section == 0, theme: theme) { section = 0 }
                    SidebarItem("Pipeline Inspector", count: 4, selected: section == 1, theme: theme) { section = 1 }
                    Divider(color: theme.separator)
                    Text("LIVE SEARCH").font(size: 11.0).tracking(0.8).foregroundColor(theme.mutedText)
                    TextField("Type to filter...", query, id: 700, theme: theme)
                    Spacer()
                    Toggle("Dark Mode", inout darkMode, theme: theme)
                }, detail: {
                    Toolbar(
                        section == 0 ? "Architecture Notes" : "Pipeline Inspector",
                        subtitle: "100% pure-al declarative UI (SF Pro 4-Bin Subpixel)",
                        theme: theme
                    ) {
                        Badge(darkMode ? "Dark" : "Light", tint: theme.warning)
                        Badge("0% Idle CPU", tint: theme.success)
                    }
                    VStack(spacing: 12.0) {
                        if section == 0 {
                            notesScrollList(theme: theme, query: query, inout selected, inout scrollY)
                            inspectorPanel(theme: theme, selected: selected, darkMode: darkMode, inout showReset)
                        } else {
                            inspectorPanel(theme: theme, selected: selected, darkMode: darkMode, inout showReset)
                            EmptyState(
                                "Multi-Platform Ready",
                                subtitle: "macOS Metal live; Linux Wayland/Vulkan shares DisplayList",
                                theme: theme
                            )
                        }
                    }.padding(16.0).flex(1.0)
            })
            AlertDialog(
                isPresented: showReset,
                title: "Reset Workspace?",
                message: "Scroll position and search filter will be cleared.",
                confirmTitle: "Reset",
                destructive: true,
                theme: theme,
                onCancel: { showReset = false },
                onConfirm: {
                    scrollY = 0.0
                    query.clear()
                    showReset = false
                }
            )
        }
    }
}
