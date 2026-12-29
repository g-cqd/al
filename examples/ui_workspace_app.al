/// Apple macOS 26 Declarative Workspace App (`examples/ui_workspace_app.al`, `BSOTA-57`).
///
/// Built 100% declaratively with zero imperative window, event, or GPU code:
/// - Live `.system` Dark/Light appearance (`UITheme.system(...)`) + live `UIStyleEnv` (`ControlSize` & Loom `.busy`)
/// - `NavigationSplitView`, `Toolbar`, `SidebarItem`, sidebar `SearchField` note filter (Escape & clear pill),
///   GPU-clipped trackpad-scrollable `ScrollView`, `ListRow`, `LabeledContent`, `Banner`, `AppleButton`, & `AlertDialog`
/// - `al` SF Pro Retina 4-bin subpixel typography + tear-free 120 Hz `presentsWithTransaction` + `0.0%` idle CPU
///
/// Build and run:
///   `al run examples/ui_workspace_app.al`
proven mod examples.ui_workspace_app

use al.std.ui.controls.components
use al.std.ui.controls.controls
use al.std.ui.controls.text_field
use al.std.ui.core.theme
use al.std.ui.dsl.app
use al.std.ui.dsl.dsl
use al.std.ui.dsl.environment
use al.std.ui.dsl.view
use al.std.ui.window.platform

private fun noteTitle(_ i: i32) -> Str spec { effects no_alloc, no_recursion } {
    switch i {
        case 0 { "macOS Metal + CoreAnimation Pipeline" }
        case 1 { "4-Bin Subpixel Glyph Quantization" }
        case 2 { "OpenType GPOS Kerning Engine" }
        case 3 { "Linux Wayland + Vulkan Surface Contract" }
        case 4 { "Zed GPUI 3-Phase Layout & Prepaint" }
        case 5 { "Apple macOS 26 UIStyleEnv Architecture" }
        case 6 { "Zero-Alloc Flat SoA Scene Arena" }
        default { "Deterministic Linear Resource Teardown" }
    }
}

private fun noteSubtitle(_ i: i32) -> Str spec { effects no_alloc, no_recursion } {
    switch i {
        case 0 { "presentsWithTransaction synchronous live resize" }
        case 1 { "0.00 / 0.25 / 0.50 / 0.75px CoreGraphics rhythm" }
        case 2 { "LookupType 2 & 9 PairPos Format 1 & 2" }
        case 3 { "xdg-shell + wp_fractional_scale_v1 + DisplayList" }
        case 4 { "6 instanced SDF primitives + ContentMask scissor" }
        case 5 { "ControlSize tiers + Loom non-greying .busy(bool)" }
        case 6 { "O(N) iterative layout, 0 heap allocs/frame" }
        default { "Compile-time proven defer release on all paths" }
    }
}

private fun noteMatches(_ query: TextBuffer, _ idx: i32) -> bool {
    query.matchesText(noteTitle(idx)) || query.matchesText(noteSubtitle(idx))
}

private fun notesScrollList(theme: UITheme, query: TextBuffer, selected: inout i32, scrollY: inout f32) {
    var matches: i64 = 0
    for i in 0..8 {
        if noteMatches(query, i as i32) { matches += 1 }
    }
    if matches == 0 {
        EmptyState("No Matching Notes", subtitle: "Clear the search field or press Escape", theme: theme).frame(height: 224.0)
        return
    }
    let contentH: f32 = (matches as f32) * 56.0
    ScrollView(&scrollY, contentHeight: contentH, viewportHeight: 224.0, id: 900, theme: theme) {
        for i in 0..8 {
            let idx = i as i32
            if noteMatches(query, idx) {
                ListRow(noteTitle(idx), subtitle: noteSubtitle(idx), selected: selected == idx, theme: theme) { selected = idx }
            }
        }
    }.frame(height: 224.0)
}

private fun inspectorPanel(
    theme: UITheme,
    styleEnv: UIStyleEnv,
    selected: i32,
    useSystem: bool,
    showReset: inout bool
) {
    VStack(spacing: 10.0) {
        Banner(noteSubtitle(selected), tint: theme.accent, theme: theme)
        Section("PIPELINE TELEMETRY", theme: theme, spacing: 6.0) {
            LabeledContent("Selected Note", value: noteTitle(selected), theme: theme)
            Divider(color: theme.separator)
            LabeledContent("Text Rasterizer", value: "al 4-Bin Subpixel R8", theme: theme)
            Divider(color: theme.separator)
            LabeledContent("Control Size", value: styleEnv.controlSize == ControlSize.small ? "Small (22 pt)" : "Regular (28 pt)", theme: theme)
            Divider(color: theme.separator)
            LabeledContent("Appearance", value: useSystem ? (theme.isDark ? "System Dark" : "System Light") : (theme.isDark ? "Dark Override" : "Light Override"), theme: theme)
        }
        HStack(spacing: 10.0, alignment: .center) {
            AppleButton("Reset Workspace", style: .bordered, theme: theme, styleEnv: styleEnv) { showReset = true }.flex(1.0)
            Badge("120 Hz Metal", tint: theme.success, textColor: theme.statusText)
        }
    }
}

pub fun main() -> i32
spec { effects io.window } {
    let filterBuf = TextBuffer(capacity: 128)
    defer { filterBuf.release() }
    var useSystem = true
    var compactSize = false
    var isBusy = false
    var section: i32 = 0
    var selected: i32 = 0
    var scrollY: f32 = 0.0
    var showReset = false

    let spec = WindowSpec.desktop(width: 840.0, height: 620.0)
    UIApp.runSpec(title: "al Workspace", spec) {
        let theme: UITheme = useSystem
            ? UITheme.system(materialKind: ThemeMaterialKind.material, highContrast: false)
            : UITheme.materialDark()
        let styleEnv: UIStyleEnv = UIStyleEnv.defaults()
            .withControlSize(compactSize ? ControlSize.small : ControlSize.regular)
            .withBusy(isBusy)
        ZStack {
            NavigationSplitView(sidebarWidth: 224.0, theme: theme, sidebar: {
                Text("WORKSPACE").font(size: 11.0).tracking(0.8).foregroundColor(theme.mutedText)
                SidebarItem("Architecture Notes", count: 8, selected: section == 0, systemImage: "doc", theme: theme) { section = 0 }
                SidebarItem("Pipeline Inspector", count: 4, selected: section == 1, systemImage: "cpu", theme: theme) { section = 1 }
                Divider(color: theme.separator)
                Text("LIVE SEARCH").font(size: 11.0).tracking(0.8).foregroundColor(theme.mutedText)
                SearchField("Filter notes...", filterBuf, id: 700, clearId: 701, theme: theme, styleEnv: styleEnv)
                Spacer()
                Toggle("System Theme", &useSystem, theme: theme, styleEnv: styleEnv.withBusy(false))
                Toggle("Compact Density", &compactSize, theme: theme, styleEnv: styleEnv.withBusy(false))
                Toggle("Loom Busy", &isBusy, theme: theme, styleEnv: styleEnv.withBusy(false))
            }, detail: {
                Toolbar(
                    section == 0 ? "Architecture Notes" : "Pipeline Inspector",
                    subtitle: "Apple macOS 26 declarative UI (SF Pro 4-Bin Subpixel)",
                    theme: theme
                ) {
                    Badge(isBusy ? "Busy" : (theme.isDark ? "Dark" : "Light"), tint: isBusy ? theme.warning : theme.accent, textColor: isBusy ? theme.statusText : theme.accentText)
                    Badge("0% Idle CPU", tint: theme.success, textColor: theme.statusText)
                }
                VStack(spacing: 12.0) {
                    if section == 0 {
                        notesScrollList(theme: theme, query: filterBuf, &selected, &scrollY)
                        inspectorPanel(theme: theme, styleEnv: styleEnv, selected: selected, useSystem: useSystem, &showReset)
                    } else {
                        inspectorPanel(theme: theme, styleEnv: styleEnv, selected: selected, useSystem: useSystem, &showReset)
                        EmptyState("Multi-Platform Ready", subtitle: "macOS Metal live; Linux Wayland/Vulkan shares DisplayList", theme: theme)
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
                    filterBuf.clear()
                    showReset = false
                }
            )
        }
    }
}
