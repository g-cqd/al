/// Apple macOS 26 Animated Command & Telemetry Studio (`examples/ui_command_studio.al`, `BSOTA-57`).
///
/// Demonstrates the full declarative `al.std.ui` pipeline:
/// - Live `.system` Dark/Light appearance (`UITheme.system(...)`) + `UIStyleEnv` (`ControlSize` & Loom `.busy`)
/// - One-line `MenuBar.standardMacOS(includeCommandPalette: true)` routing `⌘K`, `⌘Z`, `⇧⌘Z`, `⌘Q`, `⌘W`
/// - `UIAnimator` analytical 120 Hz springs (`0.0%` idle CPU) + hardware SDF `CircularGauge` rings
/// - `SearchField` command filter, `Popover` live telemetry, `CommandPalette`, `DisclosureGroup`, `Toast`
///
/// Build and run:
///   `al run examples/ui_command_studio.al`
proven mod examples.ui_command_studio

use al.std.observation.undo_history
use al.std.ui.controls.components
use al.std.ui.controls.controls
use al.std.ui.controls.text_field
use al.std.ui.controls.widgets
use al.std.ui.core.theme
use al.std.ui.dsl.app
use al.std.ui.dsl.dsl
use al.std.ui.dsl.environment
use al.std.ui.dsl.menu_dsl
use al.std.ui.dsl.view
use al.std.ui.motion.reactive

private fun gaugesRow(theme: UITheme, cpuAnim: f32, gpuAnim: f32, memAnim: f32) {
    HStack(spacing: 12.0) {
        VStack(spacing: 4.0, alignment: .center) {
            CircularGauge(cpuAnim, label: "CPU Idle", tint: theme.success, theme: theme, size: 84.0)
        }.padding(10.0).background(theme.surface, cornerRadius: 14.0).border(theme.cardBorder, width: 1.0).flex(1.0)
        VStack(spacing: 4.0, alignment: .center) {
            CircularGauge(gpuAnim, label: "Metal GPU", tint: theme.accent, theme: theme, size: 84.0)
        }.padding(10.0).background(theme.surface, cornerRadius: 14.0).border(theme.cardBorder, width: 1.0).flex(1.0)
        VStack(spacing: 4.0, alignment: .center) {
            CircularGauge(memAnim, label: "Atlas Cache", tint: theme.warning, theme: theme, size: 84.0)
        }.padding(10.0).background(theme.surface, cornerRadius: 14.0).border(theme.cardBorder, width: 1.0).flex(1.0)
    }.frame(height: 136.0)
}

private fun studioHeader(
    theme: UITheme,
    styleEnv: UIStyleEnv,
    isBusy: bool,
    showInfo: inout bool,
    showPalette: inout bool
) {
    Toolbar("al Command Studio", subtitle: "Apple macOS 26 springs, MenuBar shortcuts & Cmd+K", theme: theme) {
        AppleButton("Info", style: .bordered, theme: theme, styleEnv: styleEnv) { showInfo = !showInfo }
        AppleButton("Cmd+K Palette", style: .borderedProminent, theme: theme, styleEnv: styleEnv) { showPalette = true }
        Badge(isBusy ? "Busy" : (theme.isDark ? "Dark" : "Light"), tint: isBusy ? theme.warning : theme.success, textColor: theme.statusText)
    }
}

private fun presetBar(
    theme: UITheme,
    styleEnv: UIStyleEnv,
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
        AppleButton("Undo", style: .bordered, theme: theme, styleEnv: styleEnv.withEnabled(history.canUndo())) {
            preset = history.undo(fallback: preset) as i32
            toastOn = true
        }
        AppleButton("Redo", style: .bordered, theme: theme, styleEnv: styleEnv.withEnabled(history.canRedo())) {
            preset = history.redo(fallback: preset) as i32
            toastOn = true
        }
    }
}

private fun architectureNotes(theme: UITheme) {
    Text("al Metal + CoreFont 4-Bin Subpixel Engine").font(size: 14.0).underline().foregroundColor(theme.accent)
    Text("Every circular SDF gauge, spring transition, and wrapped paragraph renders in one Metal draw call.")
        .font(size: 13.0).lineSpacing(3.0).multiline().frame(width: 480.0).foregroundColor(theme.secondaryText)
    Text("Press Cmd+K for the Command Palette, Cmd+Z / Shift+Cmd+Z to undo/redo presets, or toggle Loom Busy.")
        .font(size: 13.0).lineSpacing(3.0).multiline().frame(width: 480.0).foregroundColor(theme.mutedText)
}

private fun detailSection(
    theme: UITheme,
    styleEnv: UIStyleEnv,
    viewMode: i32,
    gpuVal: f32,
    expanded: inout bool,
    useSystem: inout bool,
    compactSize: inout bool,
    isBusy: inout bool
) {
    if viewMode == 0 {
        DisclosureGroup("Architecture Notes (Multiline Word-Wrap)", &expanded, theme: theme) {
            architectureNotes(theme: theme)
        }
    } else if viewMode == 1 {
        Section("SUBSYSTEM BUDGETS & STYLE ENV", theme: theme) {
            MetricBar("Layout + Paint", fraction: 0.18, detail: "0.09 ms", tint: theme.success, theme: theme)
            MetricBar("Metal Draw", fraction: gpuVal, detail: "1 instanced call", tint: theme.accent, theme: theme)
            Divider(color: theme.separator)
            Toggle("Follow System Appearance", &useSystem, theme: theme, styleEnv: styleEnv.withBusy(false))
            Toggle("Compact ControlSize (.small)", &compactSize, theme: theme, styleEnv: styleEnv.withBusy(false))
            Toggle("Loom Busy Mode", &isBusy, theme: theme, styleEnv: styleEnv.withBusy(false))
        }
    } else {
        CodeBlock(
            "ui_command_studio.al",
            "let menu = MenuBar.standardMacOS(includeCommandPalette: true)",
            "let env = UIStyleEnv.defaults().withControlSize(.regular).withBusy(isBusy)",
            "CircularGauge(v, label: \"Metal GPU\", tint: theme.accent)",
            theme: theme
        )
    }
}

private fun paletteOverlay(
    theme: UITheme,
    cmdQuery: TextBuffer,
    history: UndoHistory,
    useSystem: inout bool,
    preset: inout i32,
    showPalette: inout bool
) {
    CommandPalette(isPresented: showPalette, query: cmdQuery, theme: theme, onDismiss: { showPalette = false }) {
        if cmdQuery.matchesText("Toggle System / Dark Appearance") {
            ListRow("Toggle System / Dark Appearance", subtitle: "Switch live macOS system theme tracking", theme: theme) {
                useSystem = !useSystem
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
    menu: MenuBar,
    code: u32,
    mods: u32,
    history: UndoHistory,
    preset: inout i32,
    showPalette: inout bool,
    showInfo: inout bool,
    toastOn: inout bool
) -> bool {
    if code == 53 && (showPalette || showInfo) {
        showPalette = false
        showInfo = false
        return true
    }
    let act: u32 = menu.matchAppKitKey(keyCode: code, flags: mods)
    if act == MenuAction.commandPalette {
        showPalette = !showPalette
        return true
    }
    if act == MenuAction.undo || act == MenuAction.redo {
        preset = (act == MenuAction.redo ? history.redo(fallback: preset) : history.undo(fallback: preset)) as i32
        toastOn = true
        return true
    }
    if act == MenuAction.quit || act == MenuAction.closeWindow { return false }
    !UIApp.isQuitKey(keyCode: code, modifiers: mods)
}

pub fun main() -> i32
spec { effects io.window } {
    let animator = UIAnimator()
    let history = UndoHistory(initial: 0)
    let cmdQuery = TextBuffer(capacity: 96)
    let quickFilter = TextBuffer(capacity: 64)
    let menu = MenuBar.standardMacOS(includeCommandPalette: true)
    defer {
        menu.release()
        quickFilter.release()
        cmdQuery.release()
        history.release()
        animator.release()
    }
    var useSystem = true
    var compactSize = false
    var isBusy = false
    var preset: i32 = 0
    var viewMode: i32 = 0
    var expanded = true
    var showInfo = false
    var showPalette = false
    var toastOn = false

    UIApp.runInteractive(
        title: "al Command Studio",
        width: 740.0,
        height: 640.0,
        nodeCapacity: 1024,
        commandCapacity: 4096,
        onKey: { code, mods in
            handleStudioKey(
                menu: menu, code: code as u32, mods: mods as u32, history: history,
                &preset, &showPalette, &showInfo, &toastOn
            )
        },
        onTick: { _dt in animator.step(deltaTime: 0.016) }
    ) {
        let theme: UITheme = useSystem
            ? UITheme.system(materialKind: ThemeMaterialKind.material, highContrast: false)
            : UITheme.materialDark()
        let styleEnv: UIStyleEnv = UIStyleEnv.defaults()
            .withControlSize(compactSize ? ControlSize.small : ControlSize.regular)
            .withBusy(isBusy)
        let cpuVal: f32 = animator.animate(key: 1, target: preset == 0 ? 0.86 : (preset == 1 ? 0.98 : 0.42))
        let gpuVal: f32 = animator.animate(key: 2, target: preset == 0 ? 0.64 : (preset == 1 ? 0.92 : 0.25))
        let memVal: f32 = animator.animate(key: 3, target: preset == 0 ? 0.38 : (preset == 1 ? 0.74 : 0.18))
        ZStack {
            VStack(spacing: 0.0) {
                studioHeader(theme: theme, styleEnv: styleEnv, isBusy: isBusy, &showInfo, &showPalette)
                VStack(spacing: 12.0) {
                    SearchField("Quick filter commands...", quickFilter, id: 710, clearId: 711, theme: theme, styleEnv: styleEnv)
                    presetBar(theme: theme, styleEnv: styleEnv, &preset, history: history, &toastOn)
                    gaugesRow(theme: theme, cpuAnim: cpuVal, gpuAnim: gpuVal, memAnim: memVal)
                    SegmentedPicker("Overview", "Pipeline", "Code", &viewMode, theme: theme)
                    detailSection(theme: theme, styleEnv: styleEnv, viewMode: viewMode, gpuVal: gpuVal, &expanded, &useSystem, &compactSize, &isBusy)
                    Spacer()
                }.padding(16.0).flex(1.0)
            }.gradientBackground(top: theme.canvasTop, bottom: theme.canvasBottom)
            Popover(isPresented: showInfo, title: "Studio Telemetry", theme: theme, onDismiss: { showInfo = false }) {
                LabeledContent("Theme", value: useSystem ? "System Live" : "Material Dark", theme: theme)
                LabeledContent("Shortcuts", value: "Cmd+K / Cmd+Z / Cmd+Q", theme: theme)
            }
            Toast(isPresented: toastOn, message: "History state restored", tint: theme.success, theme: theme) { toastOn = false }
            paletteOverlay(theme: theme, cmdQuery: cmdQuery, history: history, &useSystem, &preset, &showPalette)
        }
    }
}
