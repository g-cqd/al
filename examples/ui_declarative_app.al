/// Rich SwiftUI-grade declarative native macOS app built with ZERO imperative window/event/GPU code!
///
/// Automatically powered by `UIApp.run` (pure-`al` SF Pro Retina + OpenType GPOS kerning +
/// tear-free `presentsWithTransaction` 120 Hz live resize + `0.0%` idle CPU), live Dark/Light
/// `UITheme` toggling, `TabButton`, `Section`, `Toggle`, `StepperRow`, `SliderBar`, `ProgressBar`,
/// `StatCard`, `Badge`, `Divider`, and deterministic `Sheet`.
///
/// Build and run:
///   `al run examples/ui_declarative_app.al`
mod examples.ui_declarative_app

use al.std.ui.dsl.app
use al.std.ui.controls.components
use al.std.ui.dsl.dsl
use al.std.ui.core.theme
use al.std.ui.dsl.view

private fun overviewTab(
    theme: UITheme,
    tasksDone: inout i64,
    load: inout f32,
    showAbout: inout bool
) {
    VStack(spacing: 12.0) {
        HStack(spacing: 10.0) {
            StatCard("TASKS", value: tasksDone, tint: theme.accent, theme: theme).flex(1.0)
            StatCard("TARGET", value: 20, tint: theme.success, theme: theme).flex(1.0)
        }.frame(height: 92.0)

        Section("WORKLOAD", theme: theme) {
            StepperRow("Completed Tasks", inout tasksDone, min: 0, max: 20, theme: theme)
            Divider(color: theme.separator)
            SliderBar("GPU Utilization", inout load, step: 0.1, theme: theme)
            HStack(spacing: 10.0) {
                PrimaryButton("About Sheet", theme: theme) { showAbout = true }.flex(1.0)
                DestructiveButton("Reset All", theme: theme) {
                    tasksDone = 0
                    load = 0.2
                }.flex(1.0)
            }.frame(height: 40.0)
        }
    }
}

private fun settingsTab(theme: UITheme, darkMode: inout bool, vsync: inout bool, dense: inout bool) {
    Section("APPEARANCE & ENGINE", theme: theme) {
        Toggle("Dark Appearance", inout darkMode, theme: theme)
        Divider(color: theme.separator)
        Toggle("120 Hz ProMotion VSync", inout vsync, theme: theme)
        Divider(color: theme.separator)
        Toggle("Compact Spacing", inout dense, theme: theme)
    }
}

pub fun main() -> i32
spec { effects io<window> } {
    var darkMode: bool = true
    var vsync: bool = true
    var dense: bool = false
    var activeTab: i32 = 0
    var tasksDone: i64 = 7
    var load: f32 = 0.6
    var showAbout: bool = false

    UIApp.run(title: "al Declarative Studio", width: 520.0, height: 500.0) {
        let theme: UITheme = UITheme.forMode(darkMode ? .dark : .light)
        let pad: f32 = dense ? 12.0 : 18.0
        ZStack {
            VStack(spacing: dense ? 8.0 : 14.0) {
                HStack(spacing: 10.0, alignment: .center) {
                    Text("al Studio").font(size: 22.0).tracking(-0.3).foregroundColor(theme.primaryText)
                    Badge("Metal", tint: theme.accent)
                    Spacer()
                    Badge(darkMode ? "Dark" : "Light", tint: theme.warning)
                }.frame(height: 34.0)

                HStack(spacing: 8.0) {
                    TabButton("Overview", selected: activeTab == 0, theme: theme) { activeTab = 0 }
                    TabButton("Settings", selected: activeTab == 1, theme: theme) { activeTab = 1 }
                }.frame(height: 36.0)

                if activeTab == 0 {
                    overviewTab(theme: theme, inout tasksDone, inout load, inout showAbout)
                } else {
                    settingsTab(theme: theme, inout darkMode, inout vsync, inout dense)
                }
                Spacer()
            }
                .padding(pad)
                .gradientBackground(top: theme.canvasTop, bottom: theme.canvasBottom)

            Sheet(isPresented: showAbout, title: "al.std.ui", theme: theme, onDismiss: { showAbout = false }) {
                Text("100% pure-al declarative GPU UI").font(size: 14.0).foregroundColor(theme.secondaryText)
                Text("SF Pro Retina + 0% idle CPU").font(size: 14.0).foregroundColor(theme.secondaryText)
                ProgressBar(1.0, tint: theme.success, track: theme.track, height: 8.0)
            }
        }
    }
}
