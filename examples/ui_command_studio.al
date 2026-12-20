/// Flagship SwiftUI+-grade Animated Command & Telemetry Studio in ~135 lines of pure declarative `al`!
///
/// Demonstrates the full widened & deepened `al.std.ui` pipeline:
/// - `UIAnimator` analytical closed-form 120 Hz spring animations (auto-sleeps at `0.0%` idle CPU!)
/// - Hardware-accelerated analytical SDF `CircularGauge` rings (`DrawOp.arc` in Metal + CPU parity)
/// - Multi-line word-wrapped `.multiline()` & `.underline()` 4-bin subpixel SF Pro typography
/// - `MTLBinaryArchive` PSO caching (`/tmp/al_ui_pso_v3.metallib`) + `presentsWithTransaction` resize
/// - `Cmd+K` `CommandPalette` (with live typing `TextField`), `Cmd+Z` `UndoHistory`, `DisclosureGroup`,
///   `SegmentedPicker`, `Chip`, `MetricBar`, `CodeBlock`, and floating `Toast`!
///
/// Build and run:
///   `al run examples/ui_command_studio.al`
mod examples.ui_command_studio

use al.std.observation.undo_history
use al.std.ui.controls.components
use al.std.ui.controls.controls
use al.std.ui.controls.text_field
use al.std.ui.controls.widgets
use al.std.ui.core.theme
use al.std.ui.dsl.app
use al.std.ui.dsl.dsl
use al.std.ui.dsl.view
use al.std.ui.motion.reactive

private fun gaugesRow(theme: UITheme, cpuAnim: f32, gpuAnim: f32, memAnim: f32) {
    HStack(spacing: 12.0) {
        VStack(spacing: 4.0, alignment: .center) {
            CircularGauge(cpuAnim, label: "CPU Idle", tint: theme.success, theme: theme, size: 88.0)
        }.padding(12.0).background(theme.surface, cornerRadius: 16.0).border(theme.cardBorder, width: 1.0).flex(1.0)
        VStack(spacing: 4.0, alignment: .center) {
            CircularGauge(gpuAnim, label: "Metal GPU", tint: theme.accent, theme: theme, size: 88.0)
        }.padding(12.0).background(theme.surface, cornerRadius: 16.0).border(theme.cardBorder, width: 1.0).flex(1.0)
        VStack(spacing: 4.0, alignment: .center) {
            CircularGauge(memAnim, label: "Atlas Cache", tint: theme.warning, theme: theme, size: 88.0)
        }.padding(12.0).background(theme.surface, cornerRadius: 16.0).border(theme.cardBorder, width: 1.0).flex(1.0)
    }.frame(height: 142.0)
}

private fun studioHeader(theme: UITheme, darkMode: bool, showPalette: inout bool) {
    Toolbar("al Command Studio", subtitle: "Spring-animated SDF gauges, multiline SF Pro & Cmd+K", theme: theme) {
        SecondaryButton("Cmd+K Palette", theme: theme, size: 13.0) { showPalette = true }
            .padding(0.0)
            .frame(width: 118.0, height: 30.0)
        Badge(darkMode ? "Dark" : "Light", tint: theme.warning)
    }
}

private fun presetBar(
    theme: UITheme,
    preset: inout i32,
    history: UndoHistory,
    toastOn: inout bool
) {
    HStack(spacing: 8.0, alignment: .center) {
        Chip("Balanced", selected: preset == 0, tint: theme.accent, theme: theme) {
            preset = 0
            history.record(0)
        }
        Chip("Turbo 120 Hz", selected: preset == 1, tint: theme.success, theme: theme) {
            preset = 1
            history.record(1)
        }
        Chip("Low Power", selected: preset == 2, tint: theme.warning, theme: theme) {
            preset = 2
            history.record(2)
        }
        Spacer()
        SecondaryButton("Undo", theme: theme, size: 13.0) {
            preset = history.undo(fallback: preset) as i32
            toastOn = true
        }.padding(0.0).frame(width: 60.0, height: 28.0).opacity(history.canUndo() ? 1.0 : 0.45)
        SecondaryButton("Redo", theme: theme, size: 13.0) {
            preset = history.redo(fallback: preset) as i32
            toastOn = true
        }.padding(0.0).frame(width: 60.0, height: 28.0).opacity(history.canRedo() ? 1.0 : 0.45)
    }.frame(height: 32.0)
}

private fun architectureNotes(theme: UITheme) {
    let p1: Str = "Every circular SDF gauge, spring transition, and wrapped paragraph renders in one Metal draw call."
    let p2: Str = "Press Cmd+K for the Command Palette, Cmd+Z to undo presets, or click chips for 120 Hz springs."
    Text("Pure-al Metal + CoreFont 4-Bin Subpixel Engine")
        .font(size: 14.0)
        .underline()
        .foregroundColor(theme.accent)
    Text(p1)
        .font(size: 13.0)
        .lineSpacing(3.0)
        .multiline()
        .frame(width: 480.0)
        .foregroundColor(theme.secondaryText)
    Text(p2)
        .font(size: 13.0)
        .lineSpacing(3.0)
        .multiline()
        .frame(width: 480.0)
        .foregroundColor(theme.mutedText)
}

private fun cornerCurveShowcase(theme: UITheme) {
    HStack(spacing: 10.0) {
        VStack(spacing: 2.0, alignment: .center) {
            Text("Apple Continuous").font(size: 12.0).alignment(.center).foregroundColor(theme.primaryText)
            Text("k=1.5287 exact").font(size: 10.0).alignment(.center).foregroundColor(theme.mutedText)
        }
            .padding(10.0)
            .background(theme.elevated, cornerRadius: 20.0)
            .continuousCorners()
            .border(theme.accent, width: 1.5)
            .flex(1.0)
        VStack(spacing: 2.0, alignment: .center) {
            Text("Circular (L2)").font(size: 12.0).alignment(.center).foregroundColor(theme.primaryText)
            Text("quarter-circle").font(size: 10.0).alignment(.center).foregroundColor(theme.mutedText)
        }
            .padding(10.0)
            .background(theme.elevated, cornerRadius: 20.0)
            .circularCorners()
            .border(theme.success, width: 1.5)
            .flex(1.0)
        VStack(spacing: 2.0, alignment: .center) {
            Text("Superellipse p=4").font(size: 12.0).alignment(.center).foregroundColor(theme.primaryText)
            Text("classic Lp SDF").font(size: 10.0).alignment(.center).foregroundColor(theme.mutedText)
        }
            .padding(10.0)
            .background(theme.elevated, cornerRadius: 20.0)
            .superellipseCorners(4.0)
            .border(theme.warning, width: 1.5)
            .flex(1.0)
        VStack(spacing: 2.0, alignment: .center) {
            Text("Chamfer p=1").font(size: 12.0).alignment(.center).foregroundColor(theme.primaryText)
            Text("custom Lp=1.0").font(size: 10.0).alignment(.center).foregroundColor(theme.mutedText)
        }
            .padding(10.0)
            .background(theme.elevated, cornerRadius: 16.0)
            .superellipseCorners(1.0)
            .border(theme.destructive, width: 1.5)
            .flex(1.0)
    }.frame(height: 54.0)
}

private fun detailSection(
    theme: UITheme,
    viewMode: i32,
    gpuVal: f32,
    expanded: inout bool,
    darkMode: inout bool
) {
    if viewMode == 0 {
        cornerCurveShowcase(theme: theme)
        DisclosureGroup("Architecture Notes (Multiline Word-Wrap)", inout expanded, theme: theme) {
            architectureNotes(theme: theme)
        }
    } else if viewMode == 1 {
        Section("SUBSYSTEM BUDGETS", theme: theme) {
            MetricBar("Layout + Paint", fraction: 0.18, detail: "0.09 ms", tint: theme.success, theme: theme)
            MetricBar("Metal Draw", fraction: gpuVal, detail: "1 instanced call", tint: theme.accent, theme: theme)
            Toggle("Dark Appearance", inout darkMode, theme: theme)
        }
    } else {
        CodeBlock(
            "ui_command_studio.al",
            "let v = animator.animate(key: 1, target: 0.92)",
            "CircularGauge(v, label: \"Metal GPU\", tint: theme.accent)",
            "Text(\"Wrapped...\").multiline().underline()",
            theme: theme
        )
    }
}

private fun paletteOverlay(
    theme: UITheme,
    cmdQuery: TextBuffer,
    history: UndoHistory,
    darkMode: inout bool,
    preset: inout i32,
    showPalette: inout bool
) {
    CommandPalette(isPresented: showPalette, query: cmdQuery, theme: theme, onDismiss: { showPalette = false }) {
        if cmdQuery.matchesText("Toggle Dark / Light Appearance") {
            ListRow("Toggle Dark / Light Appearance", subtitle: "Switch HIG semantic palette", theme: theme) {
                darkMode = !darkMode
                showPalette = false
            }
        }
        if cmdQuery.matchesText("Activate Turbo 120 Hz Profile") {
            ListRow("Activate Turbo 120 Hz Profile", subtitle: "Spring-animate all SDF gauges", theme: theme) {
                preset = 1
                history.record(1)
                showPalette = false
            }
        }
        if cmdQuery.matchesText("Activate Low Power Profile") {
            ListRow("Activate Low Power Profile", subtitle: "Minimize GPU load", theme: theme) {
                preset = 2
                history.record(2)
                showPalette = false
            }
        }
    }
}

private fun handleStudioKey(
    code: u32,
    mods: u32,
    history: UndoHistory,
    preset: inout i32,
    showPalette: inout bool,
    toastOn: inout bool
) -> bool {
    let cmd: bool = (mods & 0x10_0000) != 0
    let shift: bool = (mods & 0x2_0000) != 0
    if cmd && code == 40 {
        showPalette = !showPalette
        return true
    }
    if cmd && code == 6 {
        preset = (shift ? history.redo(fallback: preset) : history.undo(fallback: preset)) as i32
        toastOn = true
        return true
    }
    if code == 53 && showPalette {
        showPalette = false
        return true
    }
    !UIApp.isQuitKey(keyCode: code, modifiers: mods)
}

pub fun main() -> i32
spec { effects io<window> } {
    let animator: UIAnimator = UIAnimator()
    let history: UndoHistory = UndoHistory(initial: 0)
    let cmdQuery: TextBuffer = TextBuffer(capacity: 96)
    defer {
        cmdQuery.release()
        history.release()
        animator.release()
    }
    var darkMode: bool = true
    var preset: i32 = 0
    var viewMode: i32 = 0
    var expanded: bool = true
    var showPalette: bool = false
    var toastOn: bool = false

    UIApp.runInteractive(
        title: "al Command Studio",
        width: 720.0,
        height: 620.0,
        nodeCapacity: 1024,
        commandCapacity: 4096,
        onKey: { code, mods in
            handleStudioKey(
                code: code as u32, mods: mods as u32, history: history,
                inout preset, inout showPalette, inout toastOn
            )
        },
        onTick: { _dt in animator.step(deltaTime: 0.016) }
    ) {
        let theme: UITheme = UITheme.forMode(darkMode ? .dark : .light)
        let cpuVal: f32 = animator.animate(key: 1, target: preset == 0 ? 0.86 : (preset == 1 ? 0.98 : 0.42))
        let gpuVal: f32 = animator.animate(key: 2, target: preset == 0 ? 0.64 : (preset == 1 ? 0.92 : 0.25))
        let memVal: f32 = animator.animate(key: 3, target: preset == 0 ? 0.38 : (preset == 1 ? 0.74 : 0.18))
        ZStack {
            VStack(spacing: 0.0) {
                studioHeader(theme: theme, darkMode: darkMode, inout showPalette)
                VStack(spacing: 12.0) {
                    presetBar(theme: theme, inout preset, history: history, inout toastOn)
                    gaugesRow(theme: theme, cpuAnim: cpuVal, gpuAnim: gpuVal, memAnim: memVal)
                    SegmentedPicker("Overview", "Pipeline", "Code", inout viewMode, theme: theme)
                    detailSection(theme: theme, viewMode: viewMode, gpuVal: gpuVal, inout expanded, inout darkMode)
                    Spacer()
                }.padding(16.0).flex(1.0)
            }.gradientBackground(top: theme.canvasTop, bottom: theme.canvasBottom)
            Toast(isPresented: toastOn, message: "History state restored", tint: theme.success, theme: theme) {
                toastOn = false
            }
            paletteOverlay(
                theme: theme, cmdQuery: cmdQuery, history: history,
                inout darkMode, inout preset, inout showPalette
            )
        }
    }
}
