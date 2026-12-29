/// Wave 77 (`t1029` / `BSOTA-57 W77-A`): Apple-Native `.system` `UITheme`, Live `NSColor.controlAccentColor`
/// WCAG 2.2 + APCA W3 Auto-Boosting, TE Signal Orange `#FF6B1A`, Exact macOS 26 `13 pt` `TypographyScale` /
/// OpenSwiftUI `BorderedButtonSpecs` `ControlSize`, `ButtonStyle`/`ToggleStyle`/`ButtonRole`, `UIStyleEnv`,
/// and Telegram Loom `.busy(bool)` propagation with `0` leaks.
proven mod compiler.tests.t_bsota57_apple_style_env

use al.std.graphics.render.apca
use al.std.math.geometry
use al.std.ui.a11y.a11y_tree
use al.std.ui.a11y.audit
use al.std.ui.core.arena
use al.std.ui.core.theme
use al.std.ui.dsl.environment
use al.std.ui.dsl.ui_builder
use al.std.ui.dsl.view
use al.std.ui.window.platform_kit

private fun accentMeetsSpec(_ th: UITheme, minWcag: f32) -> bool
spec { effects no_alloc, no_recursion } {
    UITheme.contrastRatio(th.accentText, th.accent) >= minWcag
        && APCAContrast.meetsThreshold(
            text: SRGBColor.fromRGBA(th.accentText),
            background: SRGBColor.fromRGBA(th.accent),
            minAbsLc: 60.0
        )
}

suite "BSOTA-57 W77-A: Apple-Native UITheme, ControlSize, UIStyleEnv & Loom .busy(bool)" {
    test "OpenSwiftUI BorderedButtonSpecs ControlSize geometry (all 4 tiers) & macOS 26 13pt TypographyScale" {
        let mini: ControlSize = ControlSize.mini
        let small: ControlSize = ControlSize.small
        let reg: ControlSize = ControlSize.regular
        let large: ControlSize = ControlSize.large

        expect(mini.height == 18.0 && mini.padX == 8.0 && mini.padY == 3.0 && mini.fontSize == 10.0 && mini.cornerRadius == 4.0)
        expect(small.height == 22.0 && small.padX == 10.0 && small.padY == 5.0 && small.fontSize == 11.0 && small.cornerRadius == 5.0)
        expect(reg.height == 28.0 && reg.padX == 12.0 && reg.padY == 7.0 && reg.fontSize == 13.0 && reg.cornerRadius == 6.0)
        expect(large.height == 36.0 && large.padX == 20.0 && large.padY == 11.0 && large.fontSize == 15.0 && large.cornerRadius == 9.0)
        expect(reg.switchWidth == 40.0 && reg.switchHeight == 22.0 && small.switchWidth == 34.0 && large.switchWidth == 48.0)

        expect(TypographyScale.largeTitle == 26.0 && TypographyScale.title == 20.0 && TypographyScale.title2 == 17.0)
        expect(TypographyScale.headline == 15.0 && TypographyScale.body == 13.0 && TypographyScale.callout == 12.0)
        expect(TypographyScale.subheadline == 12.0 && TypographyScale.caption == 11.0 && TypographyScale.footnote == 10.0)
        expect(TypographyScale.monoMetric == 22.0 && TextStyle.body.pointSize == 13.0 && TextStyle.title2.pointSize == 17.0)
        expect(UITheme.armedAccent == 0xFF6B_1AFF)
    }

    test "UITheme.withAccent auto-boosts live macOS & TE accents to pass WCAG AA/AAA + APCA >= 60 & .system resolves" {
        let stdDark: UITheme = UITheme.materialDark()
        let stdLight: UITheme = UITheme.materialLight()
        let hcDark: UITheme = UITheme.highContrastDark()
        let hcLight: UITheme = UITheme.highContrastLight()

        // Verify authentic Apple macOS 26 neutral surfaces
        expect(stdDark.canvasTop == 0x1C1C_1EFF && stdDark.surface == 0x2424_26FF && stdDark.elevated == 0x2C2C_2EFF && stdDark.separator == 0x3A3A_3CFF)
        expect(stdLight.surface == 0xFFFF_FFFF && stdLight.elevated == 0xF4F4_F5FF && stdLight.separator == 0xE3E3_E8FF)

        let accents: Span<u32> = [0x007A_FFFF, 0xFF6B_1AFF, 0xFFD6_0AFF, 0xAF52_DEFF, 0xFF2D_55FF, 0x8E8E_93FF, 0x34C7_59FF, 0x0010_40FF]
        for i in 0..accents.count {
            let a: u32 = accents[i]
            let dT: UITheme = stdDark.withAccent(a)
            let lT: UITheme = stdLight.withAccent(a)
            let hdT: UITheme = hcDark.withAccent(a)
            let hlT: UITheme = hcLight.withAccent(a)
            expect(accentMeetsSpec(dT, minWcag: 4.5) && A11yAuditor.auditTheme(dT, increaseContrast: false, differentiateWithoutColor: false).passed)
            expect(accentMeetsSpec(lT, minWcag: 4.5) && A11yAuditor.auditTheme(lT, increaseContrast: false, differentiateWithoutColor: false).passed)
            expect(accentMeetsSpec(hdT, minWcag: 7.75) && A11yAuditor.auditTheme(hdT, increaseContrast: true, differentiateWithoutColor: true).passed)
            expect(accentMeetsSpec(hlT, minWcag: 7.75) && A11yAuditor.auditTheme(hlT, increaseContrast: true, differentiateWithoutColor: true).passed)
        }

        // Live .system resolution follows host macOS appearance + controlAccentColor with WCAG+APCA + A11Y-003 guarantee
        let sysTheme: UITheme = UITheme.system(materialKind: ThemeMaterialKind.glass, highContrast: false)
        let sysMode: UITheme = UITheme.forMode(ThemeMode.system)
        expect(accentMeetsSpec(sysTheme, minWcag: 4.5) && A11yAuditor.auditTheme(sysTheme, increaseContrast: false, differentiateWithoutColor: false).passed)
        expect(accentMeetsSpec(sysMode, minWcag: 4.5) && A11yAuditor.auditTheme(sysMode, increaseContrast: false, differentiateWithoutColor: false).passed)
        expect(UIEnvironment.desktopSystem().themeModePreference == ThemeMode.system)
    }

    test "UIStyleEnv pack/unpack, context-aware ButtonStyle/ToggleStyle/ButtonRole, scoped UIContext.withStyle & Loom .busy(bool)" {
        let baseStyle: UIStyleEnv = UIStyleEnv.defaults()
        expect(baseStyle.controlSize == ControlSize.regular && baseStyle.effectiveButtonStyle() == ButtonStyle.bordered)
        expect(baseStyle.effectiveToggleStyle() == ToggleStyle.switch && baseStyle.acceptsInput && !baseStyle.isBusy)

        // OpenSwiftUI context-aware .automatic resolution in Toolbar vs Form
        let tbStyle: UIStyleEnv = baseStyle.withToolbar(true)
        let fmStyle: UIStyleEnv = baseStyle.withForm(true).withControlSize(ControlSize.small).withToggleStyle(ToggleStyle.checkbox)
        expect(tbStyle.effectiveButtonStyle() == ButtonStyle.borderless && fmStyle.effectiveButtonStyle() == ButtonStyle.bordered)
        expect(fmStyle.effectiveToggleStyle() == ToggleStyle.checkbox && ButtonRole.fromRaw(3) == ButtonRole.armed)

        // Exact slab pack/unpack round-trip across all fields
        let packed: UIStyleEnv = fmStyle.withButtonStyle(ButtonStyle.glass).withTint(UITheme.armedAccent).withBusy(true)
        let unpacked: UIStyleEnv = UIStyleEnv.unpackU32(bits: packed.packU32(), tint: packed.tint)
        expect(unpacked == packed && unpacked.isBusy && unpacked.isEnabled && !unpacked.acceptsInput)

        // Nested UIContext.withContext & UIContext.withStyle propagation & restoration (0 heap allocs)
        let rootCtx: UIContext = UIContext.defaultSystem(width: 1120.0, height: 740.0, hasLiquidGlass: true)
            .controlSize(ControlSize.regular)
            .inForm(true)
        var innerToolbarOk = false
        var innerBusyOk = false
        var outerRestoredOk = false
        UIContext.withContext(rootCtx) {
            UIContext.withStyle(UIContext.activeStyle().withToolbar(true).withControlSize(ControlSize.small).withButtonStyle(ButtonStyle.glass)) {
                let s1: UIStyleEnv = UIContext.activeStyle()
                innerToolbarOk = s1.inToolbar && s1.controlSize == ControlSize.small && s1.effectiveButtonStyle() == ButtonStyle.glass
                UIContext.withStyle(s1.withBusy(true).withTint(UITheme.armedAccent)) {
                    let s2: UIStyleEnv = UIContext.activeStyle()
                    innerBusyOk = s2.isBusy && !s2.acceptsInput && s2.tint == UITheme.armedAccent && accentMeetsSpec(UIContext.activeTheme(), minWcag: 4.5)
                }
            }
            let back: UIStyleEnv = UIContext.activeStyle()
            outerRestoredOk = back.inForm && !back.inToolbar && !back.isBusy && back.controlSize == ControlSize.regular
        }
        expect(innerToolbarOk && innerBusyOk && outerRestoredOk)

        // Loom .busy(true) inside renderAndFlushA11y: marks VoiceOver livePolite, drops actionTag, does NOT mark disabled!
        let sc = UIScene(capacity: 128)
        let a11y = A11yTree(capacity: 32)
        defer { sc.release() }
        defer { a11y.release() }
        let busyCtx: UIContext = rootCtx.busy(true)
        let built: u32 = UIContext.renderAndFlushA11y(sc, a11y, busyCtx) {
            let _row: View = ActionRow("Scan Disk", metric: "", actionLabel: "Scan", tone: .signal, checked: false, id: 91) { return }
        }
        expect(built >= 4 && a11y.nodeCount >= 2)
        let btnNode: A11yNode = a11y.nodeAt(1)
        expect(btnNode.state.contains(A11yState.livePolite) && !btnNode.state.contains(A11yState.disabled) && btnNode.actionTag == 0)
    }
}
