/// Canonical 6-Mode WCAG 2.2 + APCA W3 Semantic Design System (`al.std.ui.core.theme` — `BSOTA-52C`).
///
/// Unifies Apple macOS 26 Liquid Glass, Standard Material, and High-Contrast AAA (`>= 7.75:1`)
/// palettes with Dieter Rams × Apple × Teenage Engineering craft, optical `TypographyScale`,
/// and 4pt/8pt `Spacing` rhythm. Zero alias types; 100% compatible with `UITheme.dark()`/`.light()`.
///
/// ```al
/// let gd: UITheme = UITheme.glassDark()
/// let hc: UITheme = UITheme.resolve(isDark: true, materialKind: 0, highContrast: true)
/// gd.accent == 0x0070_F3FF && hc.isHighContrast && !gd.isHighContrast
/// ```
proven mod al.std.ui.core.theme

/// Appearance mode selector for `UITheme`.
pub enum ThemeMode: Equatable, Sendable {
    case dark
    case light
}

/// Window material mode constants for `UITheme.resolve(isDark:materialKind:highContrast:)`.
pub struct ThemeMaterialKind: Sendable {
    /// Translucent Apple macOS 26 Liquid Glass (`0`).
    pub static var glass: u32 spec { effects no_alloc, no_recursion; ensures result == 0 } { 0 }
    /// Frosted Standard Material (`NSVisualEffectView` / solid opaque fallback, `1`).
    pub static var material: u32 spec { effects no_alloc, no_recursion; ensures result == 1 } { 1 }
    /// Explicit solid opaque surface (`2`, identical contrast guarantees to `material`).
    pub static var solid: u32 spec { effects no_alloc, no_recursion; ensures result == 2 } { 2 }
}

/// Optical Apple HIG × Rams typography scale in logical points (tabular digits on `monoMetric`).
pub struct TypographyScale: Sendable {
    pub static var largeTitle: f32 spec { effects no_alloc, no_recursion } { 26.0 }
    pub static var title: f32 spec { effects no_alloc, no_recursion } { 20.0 }
    pub static var headline: f32 spec { effects no_alloc, no_recursion } { 15.0 }
    pub static var body: f32 spec { effects no_alloc, no_recursion } { 13.5 }
    pub static var callout: f32 spec { effects no_alloc, no_recursion } { 13.0 }
    pub static var subheadline: f32 spec { effects no_alloc, no_recursion } { 12.0 }
    pub static var footnote: f32 spec { effects no_alloc, no_recursion } { 11.5 }
    pub static var caption: f32 spec { effects no_alloc, no_recursion } { 11.0 }
    pub static var monoMetric: f32 spec { effects no_alloc, no_recursion } { 22.0 }
}

/// Strict 4pt / 8pt desktop spatial rhythm tokens in logical points.
pub struct Spacing: Sendable {
    pub static var xxs: f32 spec { effects no_alloc, no_recursion } { 2.0 }
    pub static var xs: f32 spec { effects no_alloc, no_recursion } { 4.0 }
    pub static var sm: f32 spec { effects no_alloc, no_recursion } { 8.0 }
    pub static var md: f32 spec { effects no_alloc, no_recursion } { 12.0 }
    pub static var lg: f32 spec { effects no_alloc, no_recursion } { 16.0 }
    pub static var xl: f32 spec { effects no_alloc, no_recursion } { 24.0 }
    pub static var xxl: f32 spec { effects no_alloc, no_recursion } { 32.0 }
}

/// Complete WCAG 2.2 AA/AAA + APCA W3 verified semantic color palette for `al.std.ui` apps.
pub struct UITheme: Sendable {
    /// `true` for dark appearance palettes, `false` for light palettes.
    pub let isDark: bool
    /// `true` when `Increase Contrast` AAA (`>= 7.75:1`) mode is active.
    pub let isHighContrast: bool
    /// Material mode (`ThemeMaterialKind.glass`, `.material`, or `.solid`).
    pub let materialKind: u32
    /// Top stop RGBA color of the window background (`0x0000_0000` for live Liquid Glass).
    pub let canvasTop: u32
    /// Bottom stop RGBA color of the window background.
    pub let canvasBottom: u32
    /// Reference opaque backdrop RGBA used for translucent contrast compositing verification.
    pub let backdropRef: u32
    /// Sidebar panel RGBA fill.
    pub let sidebar: u32
    /// Primary card and panel surface RGBA color.
    pub let surface: u32
    /// Elevated popover or nested card surface RGBA color.
    pub let elevated: u32
    /// Hairline border RGBA color around cards and containers.
    pub let cardBorder: u32
    /// Top-lit physical `1px` Retina specular rim highlight RGBA color.
    pub let rimLightTop: u32
    /// Bottom fade physical `1px` Retina specular rim RGBA color.
    pub let rimLightBottom: u32
    /// Primary interactive accent RGBA color (`#0070F3` dark / `#0066D6` light).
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
    /// Warning / Teenage Engineering armed-signal amber RGBA color.
    pub let warning: u32
    /// Foreground ink RGBA placed atop `warning` / `success` fills (`AAA >= 8:1`).
    pub let statusText: u32
    /// Foreground ink RGBA placed atop `destructive` fills (`AA/AAA`).
    pub let destructiveText: u32
    /// High-contrast primary body text RGBA color.
    pub let primaryText: u32
    /// Medium-contrast secondary label RGBA color.
    pub let secondaryText: u32
    /// Muted caption/metadata RGBA color (guaranteed `WCAG AA >= 4.5:1` & `APCA |Lc| >= 60`).
    pub let mutedText: u32
    /// Foreground text RGBA color placed atop `accent` fills.
    pub let accentText: u32
    /// Hairline divider RGBA color between sections or list rows.
    pub let separator: u32
    /// Unfilled slider, toggle, or progress-bar track RGBA color.
    pub let track: u32
    /// Modal backdrop dimming scrim RGBA color.
    pub let scrim: u32

    /// Mode 1: Translucent macOS 26 Liquid Glass Dark (`#0070F3` accent, 100% WCAG AA + APCA `>= 60`).
    pub static fun glassDark() -> UITheme
    spec { effects no_alloc, no_recursion } {
        UITheme(
            isDark: true, isHighContrast: false, materialKind: 0,
            canvasTop: 0x0000_0000, canvasBottom: 0x0000_0000, backdropRef: 0x1417_1FFF,
            sidebar: 0x0E10_177A, surface: 0xFFFF_FF12, elevated: 0xFFFF_FF1C,
            cardBorder: 0xFFFF_FF24, rimLightTop: 0xFFFF_FF38, rimLightBottom: 0xFFFF_FF12,
            accent: 0x0070_F3FF, accentHover: 0x1E82_FFFF, accentPress: 0x0058_CCFF,
            secondary: 0xFFFF_FF16, secondaryHover: 0xFFFF_FF24, secondaryPress: 0xFFFF_FF33,
            destructive: 0xD92B_20FF, destructiveHover: 0xE83B_30FF, destructivePress: 0xB81E_15FF,
            success: 0x30D1_58FF, warning: 0xFF9F_0AFF,
            statusText: 0x1215_1CFF, destructiveText: 0xFFFF_FFFF,
            primaryText: 0xF5F7_FAFF, secondaryText: 0xD4DB_E8FF, mutedText: 0xB2BC_CEFF,
            accentText: 0xFFFF_FFFF, separator: 0xFFFF_FF1C, track: 0xFFFF_FF22, scrim: 0x0000_0099
        )
    }

    /// Mode 2: Translucent macOS 26 Liquid Glass Light (`#0066D6` accent, 100% WCAG AA + APCA `>= 60`).
    pub static fun glassLight() -> UITheme
    spec { effects no_alloc, no_recursion } {
        UITheme(
            isDark: false, isHighContrast: false, materialKind: 0,
            canvasTop: 0x0000_0000, canvasBottom: 0x0000_0000, backdropRef: 0xEEF1_F6FF,
            sidebar: 0xFFFF_FF8C, surface: 0xFFFF_FFAD, elevated: 0xFFFF_FFD9,
            cardBorder: 0x0000_001A, rimLightTop: 0xFFFF_FFCC, rimLightBottom: 0x0000_001A,
            accent: 0x0066_D6FF, accentHover: 0x0055_B8FF, accentPress: 0x0044_99FF,
            secondary: 0x0000_000D, secondaryHover: 0x0000_0017, secondaryPress: 0x0000_0024,
            destructive: 0xCC22_19FF, destructiveHover: 0xB31B_13FF, destructivePress: 0x9915_0EFF,
            success: 0x28CD_41FF, warning: 0xFF95_00FF,
            statusText: 0x1215_1CFF, destructiveText: 0xFFFF_FFFF,
            primaryText: 0x1215_1CFF, secondaryText: 0x3F47_57FF, mutedText: 0x525B_6EFF,
            accentText: 0xFFFF_FFFF, separator: 0x0000_0016, track: 0x0000_001E, scrim: 0x0A0D_1880
        )
    }

    /// Mode 3: Standard Opaque/Frosted Material Dark (`#0070F3` accent, 100% WCAG AA + APCA `>= 60`).
    pub static fun materialDark() -> UITheme
    spec { effects no_alloc, no_recursion } {
        UITheme(
            isDark: true, isHighContrast: false, materialKind: 1,
            canvasTop: 0x1C1E_24FF, canvasBottom: 0x1416_1CFF, backdropRef: 0x1C1E_24FF,
            sidebar: 0x1618_1FF0, surface: 0x2528_30FF, elevated: 0x2E32_3DFF,
            cardBorder: 0xFFFF_FF20, rimLightTop: 0xFFFF_FF28, rimLightBottom: 0xFFFF_FF10,
            accent: 0x0070_F3FF, accentHover: 0x1E82_FFFF, accentPress: 0x0058_CCFF,
            secondary: 0x3237_44FF, secondaryHover: 0x3E44_54FF, secondaryPress: 0x4B52_66FF,
            destructive: 0xD92B_20FF, destructiveHover: 0xE83B_30FF, destructivePress: 0xB81E_15FF,
            success: 0x30D1_58FF, warning: 0xFF9F_0AFF,
            statusText: 0x1215_1CFF, destructiveText: 0xFFFF_FFFF,
            primaryText: 0xF5F7_FAFF, secondaryText: 0xD4DB_E8FF, mutedText: 0xB6C0_D2FF,
            accentText: 0xFFFF_FFFF, separator: 0xFFFF_FF1A, track: 0x363C_4DFF, scrim: 0x0000_0099
        )
    }

    /// Mode 4: Standard Opaque/Frosted Material Light (`#0066D6` accent, 100% WCAG AA + APCA `>= 60`).
    pub static fun materialLight() -> UITheme
    spec { effects no_alloc, no_recursion } {
        UITheme(
            isDark: false, isHighContrast: false, materialKind: 1,
            canvasTop: 0xF5F7_FCFF, canvasBottom: 0xE8EC_F5FF, backdropRef: 0xF2F4_F8FF,
            sidebar: 0xE8EC_F4F0, surface: 0xFFFF_FFFF, elevated: 0xF0F3_FAFF,
            cardBorder: 0x0000_001C, rimLightTop: 0xFFFF_FF99, rimLightBottom: 0x0000_0016,
            accent: 0x0066_D6FF, accentHover: 0x0055_B8FF, accentPress: 0x0044_99FF,
            secondary: 0xE4E8_F1FF, secondaryHover: 0xD7DD_EAFF, secondaryPress: 0xC7CF_E0FF,
            destructive: 0xCC22_19FF, destructiveHover: 0xB31B_13FF, destructivePress: 0x9915_0EFF,
            success: 0x28CD_41FF, warning: 0xFF95_00FF,
            statusText: 0x1215_1CFF, destructiveText: 0xFFFF_FFFF,
            primaryText: 0x1417_1FFF, secondaryText: 0x3F47_57FF, mutedText: 0x525B_6EFF,
            accentText: 0xFFFF_FFFF, separator: 0x0000_0014, track: 0xD4DA_E8FF, scrim: 0x0A0D_1880
        )
    }

    /// Mode 5: High-Contrast Dark (`Increase Contrast` — 100% WCAG 2.2 AAA `>= 7.75:1` & APCA `>= 60`).
    pub static fun highContrastDark() -> UITheme
    spec { effects no_alloc, no_recursion } {
        UITheme(
            isDark: true, isHighContrast: true, materialKind: 2,
            canvasTop: 0x0000_00FF, canvasBottom: 0x0000_00FF, backdropRef: 0x0000_00FF,
            sidebar: 0x0506_08FF, surface: 0x0A0C_12FF, elevated: 0x1418_24FF,
            cardBorder: 0xFFFF_FF88, rimLightTop: 0xFFFF_FFAA, rimLightBottom: 0xFFFF_FF66,
            accent: 0x6BB8_FFFF, accentHover: 0x8CC9_FFFF, accentPress: 0x4EA3_FFFF,
            secondary: 0x1C20_2AFF, secondaryHover: 0x2A30_40FF, secondaryPress: 0x3A42_56FF,
            destructive: 0xFF94_8AFF, destructiveHover: 0xFFAD_A6FF, destructivePress: 0xF576_6BFF,
            success: 0x62EC_84FF, warning: 0xFFCC_4DFF,
            statusText: 0x0000_00FF, destructiveText: 0x0000_00FF,
            primaryText: 0xFFFF_FFFF, secondaryText: 0xDCE4_F7FF, mutedText: 0xB3BF_DCFF,
            accentText: 0x0000_00FF, separator: 0xFFFF_FF66, track: 0x2A30_40FF, scrim: 0x0000_00CC
        )
    }

    /// Mode 6: High-Contrast Light (`Increase Contrast` — 100% WCAG 2.2 AAA `>= 7.75:1` & APCA `>= 60`).
    pub static fun highContrastLight() -> UITheme
    spec { effects no_alloc, no_recursion } {
        UITheme(
            isDark: false, isHighContrast: true, materialKind: 2,
            canvasTop: 0xFFFF_FFFF, canvasBottom: 0xFFFF_FFFF, backdropRef: 0xFFFF_FFFF,
            sidebar: 0xEFEF_F5FF, surface: 0xFFFF_FFFF, elevated: 0xF2F4_F8FF,
            cardBorder: 0x0000_0088, rimLightTop: 0x0000_0088, rimLightBottom: 0x0000_0066,
            accent: 0x0045_ADFF, accentHover: 0x0036_8AFF, accentPress: 0x0028_66FF,
            secondary: 0xE2E6_F0FF, secondaryHover: 0xCED5_E5FF, secondaryPress: 0xB8C2_D8FF,
            destructive: 0xA306_18FF, destructiveHover: 0x8504_13FF, destructivePress: 0x6602_0DFF,
            success: 0x0B5E_20FF, warning: 0x7A41_00FF,
            statusText: 0xFFFF_FFFF, destructiveText: 0xFFFF_FFFF,
            primaryText: 0x0000_00FF, secondaryText: 0x2026_33FF, mutedText: 0x363E_52FF,
            accentText: 0xFFFF_FFFF, separator: 0x0000_0055, track: 0xC4CC_DCFF, scrim: 0x0000_00AA
        )
    }

    /// Resolves one of the 6 canonical themes from `(isDark, materialKind, highContrast)`.
    pub static fun resolve(isDark: bool, materialKind: u32, highContrast: bool) -> UITheme
    spec { effects no_alloc, no_recursion } {
        if highContrast { return isDark ? UITheme.highContrastDark() : UITheme.highContrastLight() }
        if materialKind == ThemeMaterialKind.glass { return isDark ? UITheme.glassDark() : UITheme.glassLight() }
        isDark ? UITheme.materialDark() : UITheme.materialLight()
    }

    /// Standard dark appearance semantic palette (alias-free canonical `materialDark`).
    pub static fun dark() -> UITheme
    spec { effects no_alloc, no_recursion } { UITheme.materialDark() }

    /// Standard light appearance semantic palette (alias-free canonical `materialLight`).
    ///
    /// ```al
    /// let dark: UITheme = UITheme.dark()
    /// let light: UITheme = UITheme.light()
    /// dark.isDark && !light.isDark && dark.surface != light.surface
    /// ```
    pub static fun light() -> UITheme
    spec { effects no_alloc, no_recursion } { UITheme.materialLight() }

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

suite "al.std.ui.core.theme 6-mode WCAG+APCA semantic palettes" {
    test "all 6 canonical modes resolve cleanly with distinct tokens and optical scale" {
        let gd: UITheme = UITheme.resolve(isDark: true, materialKind: ThemeMaterialKind.glass, highContrast: false)
        let gl: UITheme = UITheme.resolve(isDark: false, materialKind: ThemeMaterialKind.glass, highContrast: false)
        let md: UITheme = UITheme.resolve(isDark: true, materialKind: ThemeMaterialKind.material, highContrast: false)
        let ml: UITheme = UITheme.resolve(isDark: false, materialKind: ThemeMaterialKind.material, highContrast: false)
        let hd: UITheme = UITheme.resolve(isDark: true, materialKind: ThemeMaterialKind.glass, highContrast: true)
        let hl: UITheme = UITheme.resolve(isDark: false, materialKind: ThemeMaterialKind.glass, highContrast: true)
        expect(gd.isDark && gd.accent == 0x0070_F3FF && gd.canvasTop == 0)
        expect(!gl.isDark && gl.accent == 0x0066_D6FF && gl.canvasTop == 0)
        expect(md.isDark && md.surface != gd.surface && !md.isHighContrast)
        expect(!ml.isDark && ml.surface == 0xFFFF_FFFF && !ml.isHighContrast)
        expect(hd.isDark && hd.isHighContrast && hd.accentText == 0x0000_00FF)
        expect(!hl.isDark && hl.isHighContrast && hl.primaryText == 0x0000_00FF)
        expect(TypographyScale.largeTitle == 26.0 && TypographyScale.body == 13.5 && TypographyScale.monoMetric == 22.0)
        expect(Spacing.xs == 4.0 && Spacing.sm == 8.0 && Spacing.lg == 16.0)
    }
}
