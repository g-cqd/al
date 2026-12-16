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
pub struct UITheme {
    pub let isDark: bool
    pub let canvasTop: u32
    pub let canvasBottom: u32
    pub let surface: u32
    pub let elevated: u32
    pub let cardBorder: u32
    pub let accent: u32
    pub let accentHover: u32
    pub let accentPress: u32
    pub let secondary: u32
    pub let secondaryHover: u32
    pub let secondaryPress: u32
    pub let destructive: u32
    pub let destructiveHover: u32
    pub let destructivePress: u32
    pub let success: u32
    pub let warning: u32
    pub let primaryText: u32
    pub let secondaryText: u32
    pub let mutedText: u32
    pub let accentText: u32
    pub let separator: u32
    pub let track: u32
    pub let scrim: u32

    /// macOS dark appearance semantic palette.
    pub fun dark() -> UITheme {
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
    pub fun light() -> UITheme {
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

    /// Returns the semantic palette for `mode`.
    pub fun forMode(_ mode: ThemeMode) -> UITheme {
        switch mode {
            case .dark { UITheme.dark() }
            case .light { UITheme.light() }
        }
    }
}

suite "al.std.ui.core.theme semantic dark and light palettes" {
    test "dark and light palettes expose distinct high-contrast surfaces and text tokens" {
        let d: UITheme = UITheme.forMode(.dark)
        let l: UITheme = UITheme.forMode(.light)
        d.isDark && !l.isDark && d.surface != l.surface && d.primaryText != l.primaryText && d.accent != 0
    }
}
