/// Semantic design-system color tokens & Dark/Light mode palette (`al.std.ui.core.theme`).
///
/// Provides macOS HIG-aligned semantic colors so declarative views and components automatically
/// adapt between dark and light appearance without hardcoded RGBA hex literals.
mod al.std.ui.core.theme

/// Appearance mode selector for `UITheme`.
pub enum ThemeMode {
    case dark
    case light
}

/// Complete semantic color palette for declarative `al.std.ui` apps.
pub struct UITheme: Sendable {
    /// `true` for dark appearance palettes, `false` for light palettes.
    pub let isDark: bool
    /// Top stop RGBA color of the window background gradient.
    pub let canvasTop: u32
    /// Bottom stop RGBA color of the window background gradient.
    pub let canvasBottom: u32
    /// Primary card and panel surface RGBA color.
    pub let surface: u32
    /// Elevated popover or nested card surface RGBA color.
    pub let elevated: u32
    /// Hairline border RGBA color around cards and containers.
    pub let cardBorder: u32
    /// Primary interactive accent RGBA color.
    pub let accent: u32
    /// Hover state RGBA color for accent controls.
    pub let accentHover: u32
    /// Pressed state RGBA color for accent controls.
    pub let accentPress: u32
    /// Secondary neutral control fill RGBA color.
    pub let secondary: u32
    /// Hover state RGBA color for secondary controls.
    pub let secondaryHover: u32
    /// Pressed state RGBA color for secondary controls.
    pub let secondaryPress: u32
    /// Destructive action control fill RGBA color.
    pub let destructive: u32
    /// Hover state RGBA color for destructive controls.
    pub let destructiveHover: u32
    /// Pressed state RGBA color for destructive controls.
    pub let destructivePress: u32
    /// Positive status and confirmation RGBA color.
    pub let success: u32
    /// Warning status and caution RGBA color.
    pub let warning: u32
    /// High-contrast primary body text RGBA color.
    pub let primaryText: u32
    /// Medium-contrast secondary label RGBA color.
    pub let secondaryText: u32
    /// Low-emphasis muted caption RGBA color.
    pub let mutedText: u32
    /// Foreground text RGBA color placed atop accent fills.
    pub let accentText: u32
    /// Hairline divider RGBA color between sections or list rows.
    pub let separator: u32
    /// Unfilled slider, toggle, or progress-bar track RGBA color.
    pub let track: u32
    /// Modal backdrop dimming scrim RGBA color.
    pub let scrim: u32

    /// macOS dark appearance semantic palette.
    pub static fun dark() -> UITheme {
        UITheme(
            isDark: true,
            canvasTop: 0x1316_20FF,
            canvasBottom: 0x0B0D_14FF,
            surface: 0x191D_2AFF,
            elevated: 0x2227_38FF,
            cardBorder: 0xFFFF_FF1E,
            accent: 0x0A84_FFFF,
            accentHover: 0x3399_FFFF,
            accentPress: 0x0066_CCFF,
            secondary: 0x2C32_45FF,
            secondaryHover: 0x3A41_58FF,
            secondaryPress: 0x4A53_70FF,
            destructive: 0xFF45_3AFF,
            destructiveHover: 0xFF69_61FF,
            destructivePress: 0xD700_15FF,
            success: 0x30D1_58FF,
            warning: 0xFF9F_0AFF,
            primaryText: 0xFFFF_FFFF,
            secondaryText: 0xB8C2_DCFF,
            mutedText: 0x7A86_A6FF,
            accentText: 0xFFFF_FFFF,
            separator: 0xFFFF_FF1A,
            track: 0x2E34_48FF,
            scrim: 0x0000_0099
        )
    }

    /// macOS light appearance semantic palette.
    ///
    /// ```al
    /// let dark: UITheme = UITheme.dark()
    /// let light: UITheme = UITheme.light()
    /// dark.isDark && !light.isDark && dark.surface != light.surface
    /// ```
    pub static fun light() -> UITheme {
        UITheme(
            isDark: false,
            canvasTop: 0xF5F7_FCFF,
            canvasBottom: 0xE8EC_F5FF,
            surface: 0xFFFF_FFFF,
            elevated: 0xF0F3_FAFF,
            cardBorder: 0x0000_001C,
            accent: 0x007A_FFFF,
            accentHover: 0x2B92_FFFF,
            accentPress: 0x005E_C4FF,
            secondary: 0xE2E7_F2FF,
            secondaryHover: 0xD4DC_ECFF,
            secondaryPress: 0xC2CC_E2FF,
            destructive: 0xFF3B_30FF,
            destructiveHover: 0xFF62_59FF,
            destructivePress: 0xD700_15FF,
            success: 0x28CD_41FF,
            warning: 0xFF95_00FF,
            primaryText: 0x1619_22FF,
            secondaryText: 0x4B55_6EFF,
            mutedText: 0x7A84_9EFF,
            accentText: 0xFFFF_FFFF,
            separator: 0x0000_0018,
            track: 0xD4DA_E8FF,
            scrim: 0x0A0D_1880
        )
    }

    /// Semantic dark appearance palette (`static var` enabling `let theme: UITheme = .darkPalette`).
    pub static var darkPalette: UITheme { UITheme.dark() }

    /// Semantic light appearance palette (`static var` enabling `let theme: UITheme = .lightPalette`).
    pub static var lightPalette: UITheme { UITheme.light() }

    /// Returns the semantic palette for `mode`.
    pub static fun forMode(_ mode: ThemeMode) -> UITheme {
        switch mode {
            case .dark { UITheme.dark() }
            case .light { UITheme.light() }
        }
    }
}

suite "al.std.ui.core.theme semantic dark and light palettes" {
    test "dark and light palettes expose distinct high-contrast surfaces and text tokens" {
        let d: UITheme = UITheme.darkPalette
        let l: UITheme = UITheme.lightPalette
        let fromEnum: UITheme = UITheme.forMode(.dark)
        expect(d.isDark && fromEnum.isDark)
        expect(!l.isDark)
        expect(d.surface != l.surface)
        expect(d.primaryText != l.primaryText)
        expect(d.accent != 0)
    }
}
