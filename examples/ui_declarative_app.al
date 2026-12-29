/// Rich SwiftUI-grade declarative native macOS app built with ZERO imperative window/event/GPU code.
///
/// Automatically powered by `UIApp.run` (`al` SF Pro Retina + OpenType GPOS kerning +
/// tear-free `presentsWithTransaction` 120 Hz live resize + `0.0%` idle CPU), live Dark/Light
/// `UITheme` toggling, `SegmentedControl`, `Section`, `Toggle`, `StepperRow`, `Slider`,
/// `ProgressBar`, `StatCard`, `Badge`, `Divider`, and deterministic `Sheet`.
///
/// Build and run:
///   `al run examples/ui_declarative_app.al`
proven mod examples.ui_declarative_app

use al.std.ui.controls.components
use al.std.ui.controls.controls
use al.std.ui.core.theme
use al.std.ui.dsl.app
use al.std.ui.dsl.dsl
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
            StepperRow("Completed Tasks", &tasksDone, min: 0, max: 20, theme: theme)
            Divider(color: theme.separator)
            VStack(spacing: 4.0) {
                HStack(spacing: 8.0, alignment: .center) {
                    Text("GPU Utilization").font(size: 13.0).foregroundColor(theme.primaryText)
                    Spacer()
                    TextPercent(load, size: 12.0).foregroundColor(theme.secondaryText)
                }.frame(height: 20.0)
                Slider(&load, min: 0.0, max: 1.0, step: 0.1, theme: theme, baseId: 500)
            }
            HStack(spacing: 10.0) {
                AppleButton("About Sheet", style: .borderedProminent, theme: theme) { showAbout = true }.flex(1.0)
                AppleButton("Reset All", style: .borderedProminent, role: .destructive, theme: theme) {
                    tasksDone = 0
                    load = 0.2
                }.flex(1.0)
            }.frame(height: 36.0)
        }
    }
}

private fun settingsTab(theme: UITheme, darkMode: inout bool, vsync: inout bool, dense: inout bool) {
    Section("APPEARANCE & ENGINE", theme: theme) {
        Toggle("Dark Appearance", &darkMode, theme: theme)
        Divider(color: theme.separator)
        Toggle("120 Hz ProMotion VSync", &vsync, theme: theme)
        Divider(color: theme.separator)
        Toggle("Compact Spacing", &dense, theme: theme)
    }
}

pub fun main() -> i32
spec { effects io.window } {
    var darkMode = true
    var vsync = true
    var dense = false
    var activeTab: u32 = 0
    var tasksDone: i64 = 7
    var load: f32 = 0.6
    var showAbout = false
    let tabs: Span<Str> = ["Overview", "Settings"]

    UIApp.run(title: "al Declarative Studio", width: 520.0, height: 500.0) {
        let theme: UITheme = darkMode ? .darkPalette : .lightPalette
        let pad: f32 = dense ? 12.0 : 18.0
        ZStack {
            VStack(spacing: dense ? 8.0 : 14.0) {
                HStack(spacing: 10.0, alignment: .center) {
                    Text("al Studio").font(size: 22.0).tracking(-0.3).foregroundColor(theme.primaryText)
                    Badge("Metal", tint: theme.accent)
                    Spacer()
                    Badge(darkMode ? "Dark" : "Light", tint: theme.warning)
                }.frame(height: 34.0)

                SegmentedControl(&activeTab, tabs, theme: theme, baseId: 400)

                if activeTab == 0 {
                    overviewTab(theme: theme, &tasksDone, &load, &showAbout)
                } else {
                    settingsTab(theme: theme, &darkMode, &vsync, &dense)
                }
                Spacer()
            }
                .padding(pad)
                .gradientBackground(top: theme.canvasTop, bottom: theme.canvasBottom)

            Sheet(isPresented: showAbout, title: "al.std.ui", theme: theme, onDismiss: { showAbout = false }) {
                Text("100% al declarative GPU UI").font(size: 14.0).foregroundColor(theme.secondaryText)
                Text("SF Pro Retina + 0% idle CPU").font(size: 14.0).foregroundColor(theme.secondaryText)
                ProgressBar(1.0, tint: theme.success, track: theme.track, height: 8.0)
            }
        }
    }
}
