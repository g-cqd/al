/// Apple macOS 26 Declarative Showcase built with ZERO imperative window/event/GPU code (`BSOTA-57`).
///
/// Powered by `UIApp.run` (`al` SF Pro Retina + OpenType GPOS kerning + tear-free 120 Hz live resize +
/// `0.0%` idle CPU), live `.system` Dark/Light appearance (`UITheme.system(...)`), interactive `ControlSize`
/// (`.small`/`.regular`/`.large`), Telegram Loom `.busy(bool)` mode wired into `UIStyleEnv`,
/// `AppleButton`, `Toggle`, `Slider`, `SegmentedControl`, `SearchField`, `Section`, `ProgressBar`, and `Sheet`.
///
/// Build and run:
///   `al run examples/ui_declarative_app.al`
proven mod examples.ui_declarative_app

use al.std.ui.controls.components
use al.std.ui.controls.controls
use al.std.ui.controls.text_field
use al.std.ui.core.theme
use al.std.ui.dsl.app
use al.std.ui.dsl.dsl
use al.std.ui.dsl.environment
use al.std.ui.dsl.view

private fun sizeForIndex(_ idx: u32) -> ControlSize spec { effects no_alloc, no_recursion } {
    idx == 0 ? ControlSize.small : (idx == 2 ? ControlSize.large : ControlSize.regular)
}

private fun overviewTab(
    theme: UITheme,
    styleEnv: UIStyleEnv,
    searchBuf: TextBuffer,
    tasksDone: inout i64,
    load: inout f32,
    isBusy: inout bool,
    showAbout: inout bool
) {
    VStack(spacing: 12.0) {
        SearchField("Filter workload...", searchBuf, id: 600, clearId: 601, theme: theme, styleEnv: styleEnv)
        HStack(spacing: 10.0) {
            StatCard("TASKS", value: tasksDone, tint: theme.accent, theme: theme).flex(1.0)
            StatCard("TARGET", value: 20, tint: theme.success, theme: theme).flex(1.0)
        }.frame(height: 88.0)

        Section("WORKLOAD", footer: isBusy ? "Loom .busy(true): actions paused at full contrast" : "Apple macOS 26 UIStyleEnv live controls", theme: theme) {
            StepperRow("Completed Tasks", &tasksDone, min: 0, max: 20, theme: theme)
            Divider(color: theme.separator)
            VStack(spacing: 4.0) {
                HStack(spacing: 8.0, alignment: .center) {
                    Text("GPU Utilization").font(size: 13.0).foregroundColor(theme.primaryText)
                    Spacer()
                    TextPercent(load, size: 12.0).foregroundColor(theme.secondaryText)
                }.frame(height: 20.0)
                Slider(&load, min: 0.0, max: 1.0, step: 0.1, theme: theme, baseId: 500, styleEnv: styleEnv)
            }
            Divider(color: theme.separator)
            Toggle("Loom Busy Mode", &isBusy, theme: theme, id: 520, styleEnv: styleEnv.withBusy(false))
            HStack(spacing: 10.0) {
                AppleButton("About Sheet", style: .borderedProminent, theme: theme, styleEnv: styleEnv) { showAbout = true }.flex(1.0)
                AppleButton("Reset All", style: .borderedProminent, role: .destructive, theme: theme, styleEnv: styleEnv) {
                    tasksDone = 0
                    load = 0.2
                }.flex(1.0)
            }
        }
    }
}

private fun settingsTab(
    theme: UITheme,
    styleEnv: UIStyleEnv,
    useSystem: inout bool,
    darkOverride: inout bool,
    vsync: inout bool
) {
    Section("APPEARANCE & ENGINE", theme: theme) {
        Toggle("Follow System Theme", &useSystem, theme: theme, styleEnv: styleEnv)
        Divider(color: theme.separator)
        Toggle("Dark Appearance (Override)", &darkOverride, theme: theme, styleEnv: styleEnv.withEnabled(!useSystem))
        Divider(color: theme.separator)
        Toggle("120 Hz ProMotion VSync", &vsync, theme: theme, styleEnv: styleEnv)
    }
}

pub fun main() -> i32
spec { effects io.window } {
    let searchBuf = TextBuffer(capacity: 64)
    defer { searchBuf.release() }
    var useSystem = true
    var darkOverride = true
    var vsync = true
    var isBusy = false
    var activeTab: u32 = 0
    var sizeIdx: u32 = 1
    var tasksDone: i64 = 7
    var load: f32 = 0.6
    var showAbout = false
    let tabs: Span<Str> = ["Overview", "Settings"]
    let sizes: Span<Str> = ["Small", "Regular", "Large"]

    UIApp.run(title: "al Declarative Studio", width: 540.0, height: 560.0) {
        let theme: UITheme = useSystem
            ? UITheme.system(materialKind: ThemeMaterialKind.material, highContrast: false)
            : UITheme.resolve(isDark: darkOverride, materialKind: ThemeMaterialKind.material, highContrast: false)
        let styleEnv: UIStyleEnv = UIStyleEnv.defaults()
            .withControlSize(sizeForIndex(sizeIdx))
            .withBusy(isBusy)
        ZStack {
            VStack(spacing: 12.0) {
                HStack(spacing: 10.0, alignment: .center) {
                    Text("al Studio").font(size: 22.0).tracking(-0.3).foregroundColor(theme.primaryText)
                    Badge("Metal", tint: theme.accent, textColor: theme.accentText)
                    Spacer()
                    Badge(isBusy ? "Busy" : (theme.isDark ? "Dark" : "Light"), tint: isBusy ? theme.warning : theme.success, textColor: theme.statusText)
                }.frame(height: 32.0)

                HStack(spacing: 8.0, alignment: .center) {
                    SegmentedControl(&activeTab, tabs, theme: theme, baseId: 400).flex(1.0)
                    SegmentedControl(&sizeIdx, sizes, theme: theme, baseId: 410).flex(1.0)
                }

                if activeTab == 0 {
                    overviewTab(theme: theme, styleEnv: styleEnv, searchBuf: searchBuf, &tasksDone, &load, &isBusy, &showAbout)
                } else {
                    settingsTab(theme: theme, styleEnv: styleEnv, &useSystem, &darkOverride, &vsync)
                }
                Spacer()
            }
                .padding(18.0)
                .gradientBackground(top: theme.canvasTop, bottom: theme.canvasBottom)

            Sheet(isPresented: showAbout, title: "al.std.ui", theme: theme, onDismiss: { showAbout = false }) {
                Text("Apple macOS 26 Native GPU UI").font(size: 13.0).foregroundColor(theme.secondaryText)
                Text("UIStyleEnv ControlSize + Loom .busy + 0% idle CPU").font(size: 13.0).foregroundColor(theme.secondaryText)
                ProgressBar(1.0, tint: theme.success, track: theme.track, height: 6.0)
            }
        }
    }
}
