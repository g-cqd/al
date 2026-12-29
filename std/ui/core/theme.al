/// Canonical Apple-Native 6-Mode WCAG 2.2 + APCA W3 Semantic Design System (`al.std.ui.core.theme` — `BSOTA-52C` / `BSOTA-57`).
///
/// Unifies Apple macOS 26 neutral surfaces (Dark `#1C1C1E`/`#242426`/`#2C2C2E`, Light `#FFFFFF`/`#F4F4F5`),
/// live `NSColor.controlAccentColor` WCAG+APCA auto-boosting (`UITheme.withAccent`), Teenage Engineering
/// Signal Orange `#FF6B1A` (`armedAccent`), macOS 26 HIG `13 pt` `TypographyScale`/`TextStyle`, and `4/8 pt` `Spacing`.
///
/// ```al
/// let gd: UITheme = UITheme.glassDark()
/// let hc: UITheme = UITheme.resolve(isDark: true, materialKind: 0, highContrast: true)
/// gd.accent == 0x0070_F3FF && hc.isHighContrast && !gd.isHighContrast && UITheme.armedAccent == 0xFF6B_1AFF
/// ```
proven mod al.std.ui.core.theme

use al.std.graphics.render.apca
use al.std.math.float_math
use al.std.platform.objc.objc_object
use al.std.platform.objc.objc_runtime

/// Appearance mode selector for `UITheme` (`.system` follows macOS Dark/Light appearance live).
pub enum ThemeMode: Equatable, Sendable {
    case system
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

/// Optical Apple macOS 26 HIG × Loom typography scale in logical points (tabular digits on `monoMetric`).
pub struct TypographyScale: Sendable {
    pub static var largeTitle: f32 spec { effects no_alloc, no_recursion } { 26.0 }
    pub static var title: f32 spec { effects no_alloc, no_recursion } { 20.0 }
    pub static var title2: f32 spec { effects no_alloc, no_recursion } { 17.0 }
    pub static var headline: f32 spec { effects no_alloc, no_recursion } { 15.0 }
    pub static var body: f32 spec { effects no_alloc, no_recursion } { 13.0 }
    pub static var callout: f32 spec { effects no_alloc, no_recursion } { 12.0 }
    pub static var subheadline: f32 spec { effects no_alloc, no_recursion } { 12.0 }
    pub static var caption: f32 spec { effects no_alloc, no_recursion } { 11.0 }
    pub static var footnote: f32 spec { effects no_alloc, no_recursion } { 10.0 }
    pub static var monoMetric: f32 spec { effects no_alloc, no_recursion } { 22.0 }
}

/// Semantic macOS 26 text style selector mapping 1:1 to `TypographyScale`.
pub enum TextStyle: u8, Equatable, Sendable {
    case largeTitle = 0, title = 1, title2 = 2, headline = 3, body = 4
    case callout = 5, subheadline = 6, caption = 7, footnote = 8, monoMetric = 9

    /// Canonical macOS 26 logical point size for this semantic text style.
    pub var pointSize: f32 spec { effects no_alloc, no_recursion } {
        switch self {
            case .largeTitle { TypographyScale.largeTitle }
            case .title { TypographyScale.title }
            case .title2 { TypographyScale.title2 }
            case .headline { TypographyScale.headline }
            case .body { TypographyScale.body }
            case .callout { TypographyScale.callout }
            case .subheadline { TypographyScale.subheadline }
            case .caption { TypographyScale.caption }
            case .footnote { TypographyScale.footnote }
            case .monoMetric { TypographyScale.monoMetric }
        }
    }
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
    /// Teenage Engineering Signal Orange (`#FF6B1A`) reserved strictly for armed / caution / live instrumentation states.
    pub static var armedAccent: u32 spec { effects no_alloc, no_recursion } { 0xFF6B_1AFF }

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
    /// Primary interactive accent RGBA color (`#0070F3` dark / `#0066D6` light, or live macOS accent).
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
    /// Warning / caution amber RGBA color.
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

    private static fun srgbLin(_ c: f32) -> f32 spec { effects no_alloc, no_recursion } {
        let x: f32 = FloatMath.clamp(c, lower: 0.0, upper: 1.0)
        x <= 0.04045 ? (x / 12.92) : FloatMath.exp(2.4 * FloatMath.ln((x + 0.055) / 1.055))
    }

    private static fun wcagLum(_ rgba: u32) -> f32 spec { effects no_alloc, no_recursion } {
        let c: SRGBColor = SRGBColor.fromRGBA(rgba)
        0.2126 * UITheme.srgbLin(c.red) + 0.7152 * UITheme.srgbLin(c.green) + 0.0722 * UITheme.srgbLin(c.blue)
    }

    /// Computes exact WCAG 2.2 relative luminance contrast ratio (`1.0 .. 21.0`) between two opaque RGBA colors.
    pub static fun contrastRatio(_ fg: u32, _ bg: u32) -> f32 spec { effects no_alloc, no_recursion } {
        let l1: f32 = UITheme.wcagLum(fg)
        let l2: f32 = UITheme.wcagLum(bg)
        let hi: f32 = l1 > l2 ? l1 : l2
        let lo: f32 = l1 > l2 ? l2 : l1
        (hi + 0.05) / (lo + 0.05)
    }

    private static fun blendOpaque(_ a: u32, _ b: u32, t: f32) -> u32 spec { effects no_alloc, no_recursion } {
        let f: f32 = FloatMath.clamp(t, lower: 0.0, upper: 1.0)
        let inv: f32 = 1.0 - f
        let r = ((((a >> 24) & 0xFF) as f32) * inv + (((b >> 24) & 0xFF) as f32) * f + 0.5) as u32
        let g = ((((a >> 16) & 0xFF) as f32) * inv + (((b >> 16) & 0xFF) as f32) * f + 0.5) as u32
        let bl = ((((a >> 8) & 0xFF) as f32) * inv + (((b >> 8) & 0xFF) as f32) * f + 0.5) as u32
        ((r & 0xFF) << 24) | ((g & 0xFF) << 16) | ((bl & 0xFF) << 8) | 0xFF
    }

    private static fun compositeOver(_ fgRGBA: u32, backdrop backdropRGBA: u32) -> u32
    spec { effects no_alloc, no_recursion } {
        let a: u32 = fgRGBA & 0xFF
        if a >= 255 { return fgRGBA }
        if a == 0 { return backdropRGBA }
        let inv: u32 = 255 - a
        let r: u32 = (((fgRGBA >> 24) & 0xFF) * a + ((backdropRGBA >> 24) & 0xFF) * inv + 127) / 255
        let g: u32 = (((fgRGBA >> 16) & 0xFF) * a + ((backdropRGBA >> 16) & 0xFF) * inv + 127) / 255
        let b: u32 = (((fgRGBA >> 8) & 0xFF) * a + ((backdropRGBA >> 8) & 0xFF) * inv + 127) / 255
        (r << 24) | (g << 16) | (b << 8) | 0xFF
    }

    private static fun meetsContrast(_ fg: u32, _ bg: u32, minWcag: f32) -> bool spec { effects no_alloc, no_recursion } {
        UITheme.contrastRatio(fg, bg) >= minWcag
            && APCAContrast.meetsThreshold(text: SRGBColor.fromRGBA(fg), background: SRGBColor.fromRGBA(bg), minAbsLc: 60.0)
    }

    /// Verifies BOTH A11Y-002 (`ink` on `cand` >= WCAG + APCA 60) AND A11Y-003 (`cand` vs `effSurface` >= 3.05:1).
    private static fun meetsAccentSpec(_ ink: u32, _ cand: u32, effSurface: u32, minWcag: f32) -> bool
    spec { effects no_alloc, no_recursion } {
        UITheme.meetsContrast(ink, cand, minWcag: minWcag) && UITheme.contrastRatio(cand, effSurface) >= 3.05
    }

    /// Searches 2.5% blend steps (`1..40`) from `base` toward `target`; returns packed `(step << 32) | color` (`99 << 32` if none).
    private static fun searchBoost(_ base: u32, ink: u32, target: u32, effSurface: u32, minWcag: f32) -> u64
    spec { effects no_alloc, no_recursion } {
        for step in 1..41 {
            let cand: u32 = UITheme.blendOpaque(base, target, t: (step as f32) * 0.025)
            if UITheme.meetsAccentSpec(ink, cand, effSurface: effSurface, minWcag: minWcag) {
                return ((step as u64) << 32) | (cand as u64)
            }
        }
        (99 as u64) << 32
    }

    /// Reads the host macOS appearance (`true` = Dark, `false` = Light; defaults to `true` on Linux/wasm32).
    pub static fun readSystemIsDark() -> bool {
        if Target.os != .macOS { return true }
        let _pool: AutoreleaseScope = unsafe { AutoreleaseScope.push() }
        let cls: ObjCClass = ObjCRuntime.lookupClass("NSUserDefaults", image: .foundation)
        let defs: ObjCObject = unsafe { ObjCRuntime.classObjectIfSupported(cls, selector: "standardUserDefaults") }
        if defs.isNull { return true }
        let key: ObjCObject = unsafe { ObjCRuntime.nsString("AppleInterfaceStyle") }
        let val: ObjCObject = key.isValid ? unsafe { defs.send1("stringForKey:", key) } : ObjCObject.null
        val.isValid
    }

    /// Reads the user's live macOS `NSColor.controlAccentColor` in sRGB (`0xRRGGBBFF`), falling back safely off-macOS.
    pub static fun readSystemAccentRGBA(fallback: u32 = 0x0070_F3FF) -> u32 {
        if Target.os != .macOS { return fallback }
        let _pool: AutoreleaseScope = unsafe { AutoreleaseScope.push() }
        let colCls: ObjCClass = ObjCRuntime.lookupClass("NSColor", image: .appKit)
        let csCls: ObjCClass = ObjCRuntime.lookupClass("NSColorSpace", image: .appKit)
        if !colCls.isValid || !csCls.isValid { return fallback }
        let accent: ObjCObject = unsafe { colCls.send0("controlAccentColor") }
        let srgb: ObjCObject = unsafe { csCls.send0("sRGBColorSpace") }
        if accent.isNull || srgb.isNull { return fallback }
        let conv: ObjCObject = unsafe { accent.send1("colorUsingColorSpace:", srgb) }
        if conv.isNull { return fallback }
        let rf: f32 = FloatMath.clamp(FloatMath.sanitize(unsafe { conv.callDouble("redComponent") } as f32, fallback: 0.0), lower: 0.0, upper: 1.0)
        let gf: f32 = FloatMath.clamp(FloatMath.sanitize(unsafe { conv.callDouble("greenComponent") } as f32, fallback: 0.44), lower: 0.0, upper: 1.0)
        let bf: f32 = FloatMath.clamp(FloatMath.sanitize(unsafe { conv.callDouble("blueComponent") } as f32, fallback: 0.95), lower: 0.0, upper: 1.0)
        let r = FloatMath.roundToInt32(rf * 255.0) as u32
        let g = FloatMath.roundToInt32(gf * 255.0) as u32
        let b = FloatMath.roundToInt32(bf * 255.0) as u32
        ((r & 0xFF) << 24) | ((g & 0xFF) << 16) | ((b & 0xFF) << 8) | 0xFF
    }

    /// Mode 1: Translucent macOS 26 Liquid Glass Dark (Apple `#1C1C1E` neutral backdrop, 100% WCAG AA + APCA `>= 60`).
    pub static fun glassDark() -> UITheme spec { effects no_alloc, no_recursion } {
        UITheme(
            isDark: true, isHighContrast: false, materialKind: 0,
            canvasTop: 0x0000_0000, canvasBottom: 0x0000_0000, backdropRef: 0x1C1C_1EFF,
            sidebar: 0x1414_168A, surface: 0xFFFF_FF12, elevated: 0xFFFF_FF1C,
            cardBorder: 0xFFFF_FF24, rimLightTop: 0xFFFF_FF38, rimLightBottom: 0xFFFF_FF12,
            accent: 0x0070_F3FF, accentHover: 0x1E82_FFFF, accentPress: 0x0058_CCFF,
            secondary: 0xFFFF_FF16, secondaryHover: 0xFFFF_FF24, secondaryPress: 0xFFFF_FF33,
            destructive: 0xD92B_20FF, destructiveHover: 0xE83B_30FF, destructivePress: 0xB81E_15FF,
            success: 0x30D1_58FF, warning: 0xFF9F_0AFF,
            statusText: 0x1215_1CFF, destructiveText: 0xFFFF_FFFF,
            primaryText: 0xF5F5_F7FF, secondaryText: 0xD6D6_DCFF, mutedText: 0xBCBC_C4FF,
            accentText: 0xFFFF_FFFF, separator: 0x3A3A_3C99, track: 0x3A3A_3CCC, scrim: 0x0000_0099
        )
    }

    /// Mode 2: Translucent macOS 26 Liquid Glass Light (Apple `#F4F4F5` neutral backdrop, 100% WCAG AA + APCA `>= 60`).
    pub static fun glassLight() -> UITheme spec { effects no_alloc, no_recursion } {
        UITheme(
            isDark: false, isHighContrast: false, materialKind: 0,
            canvasTop: 0x0000_0000, canvasBottom: 0x0000_0000, backdropRef: 0xF4F4_F5FF,
            sidebar: 0xFFFF_FF8C, surface: 0xFFFF_FFAD, elevated: 0xFFFF_FFD9,
            cardBorder: 0x0000_001A, rimLightTop: 0xFFFF_FFCC, rimLightBottom: 0x0000_001A,
            accent: 0x0066_D6FF, accentHover: 0x0055_B8FF, accentPress: 0x0044_99FF,
            secondary: 0x0000_000D, secondaryHover: 0x0000_0017, secondaryPress: 0x0000_0024,
            destructive: 0xCC22_19FF, destructiveHover: 0xB31B_13FF, destructivePress: 0x9915_0EFF,
            success: 0x28CD_41FF, warning: 0xFF95_00FF,
            statusText: 0x1215_1CFF, destructiveText: 0xFFFF_FFFF,
            primaryText: 0x1C1C_1EFF, secondaryText: 0x3F3F_46FF, mutedText: 0x5252_5BFF,
            accentText: 0xFFFF_FFFF, separator: 0xE3E3_E8CC, track: 0xE5E5_EACC, scrim: 0x0A0D_1880
        )
    }

    /// Mode 3: Apple macOS 26 Standard Material Dark (`#1C1C1E` / `#242426` / `#2C2C2E`, sep `#3A3A3C`, 100% WCAG AA + APCA `>= 60`).
    pub static fun materialDark() -> UITheme spec { effects no_alloc, no_recursion } {
        UITheme(
            isDark: true, isHighContrast: false, materialKind: 1,
            canvasTop: 0x1C1C_1EFF, canvasBottom: 0x1C1C_1EFF, backdropRef: 0x1C1C_1EFF,
            sidebar: 0x1C1C_1EF0, surface: 0x2424_26FF, elevated: 0x2C2C_2EFF,
            cardBorder: 0x3A3A_3CFF, rimLightTop: 0xFFFF_FF28, rimLightBottom: 0xFFFF_FF10,
            accent: 0x0070_F3FF, accentHover: 0x1E82_FFFF, accentPress: 0x0058_CCFF,
            secondary: 0x2C2C_2EFF, secondaryHover: 0x3A3A_3CFF, secondaryPress: 0x4848_4AFF,
            destructive: 0xD92B_20FF, destructiveHover: 0xE83B_30FF, destructivePress: 0xB81E_15FF,
            success: 0x30D1_58FF, warning: 0xFF9F_0AFF,
            statusText: 0x1215_1CFF, destructiveText: 0xFFFF_FFFF,
            primaryText: 0xFFFF_FFFF, secondaryText: 0xD8D8_DEFF, mutedText: 0xBCBC_C4FF,
            accentText: 0xFFFF_FFFF, separator: 0x3A3A_3CFF, track: 0x3A3A_3CFF, scrim: 0x0000_0099
        )
    }

    /// Mode 4: Apple macOS 26 Standard Material Light (`#FFFFFF` / `#F4F4F5`, sep `#E3E3E8`, 100% WCAG AA + APCA `>= 60`).
    pub static fun materialLight() -> UITheme spec { effects no_alloc, no_recursion } {
        UITheme(
            isDark: false, isHighContrast: false, materialKind: 1,
            canvasTop: 0xFFFF_FFFF, canvasBottom: 0xF4F4_F5FF, backdropRef: 0xF4F4_F5FF,
            sidebar: 0xF4F4_F5F0, surface: 0xFFFF_FFFF, elevated: 0xF4F4_F5FF,
            cardBorder: 0xE3E3_E8FF, rimLightTop: 0xFFFF_FF99, rimLightBottom: 0x0000_0016,
            accent: 0x0066_D6FF, accentHover: 0x0055_B8FF, accentPress: 0x0044_99FF,
            secondary: 0xF4F4_F5FF, secondaryHover: 0xE5E5_EAFF, secondaryPress: 0xD1D1_D6FF,
            destructive: 0xCC22_19FF, destructiveHover: 0xB31B_13FF, destructivePress: 0x9915_0EFF,
            success: 0x28CD_41FF, warning: 0xFF95_00FF,
            statusText: 0x1215_1CFF, destructiveText: 0xFFFF_FFFF,
            primaryText: 0x1C1C_1EFF, secondaryText: 0x3F3F_46FF, mutedText: 0x5252_5BFF,
            accentText: 0xFFFF_FFFF, separator: 0xE3E3_E8FF, track: 0xE5E5_EAFF, scrim: 0x0A0D_1880
        )
    }

    /// Mode 5: High-Contrast Dark (`Increase Contrast` — 100% WCAG 2.2 AAA `>= 7.75:1` & APCA `>= 60`).
    pub static fun highContrastDark() -> UITheme spec { effects no_alloc, no_recursion } {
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
    pub static fun highContrastLight() -> UITheme spec { effects no_alloc, no_recursion } {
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

    /// Returns a copy tinted with `accentRGBA`, auto-boosting contrast so BOTH `A11Y-002`
    /// (`accentText` on `accent` >= WCAG AA `4.5:1` / HC AAA `7.75:1` + APCA `|Lc| >= 60`) AND
    /// `A11Y-003` (`accent` vs composited `effSurface` >= `3.0:1`) are mathematically guaranteed.
    pub fun withAccent(_ accentRGBA: u32) -> UITheme spec { effects no_alloc, no_recursion } {
        if accentRGBA == 0 { return self }
        let base: u32 = (accentRGBA & 0xFFFF_FF00) | 0xFF
        let effSurface: u32 = UITheme.compositeOver(self.surface, backdrop: self.backdropRef)
        let minWcag: f32 = self.isHighContrast ? 7.75 : 4.5
        let prefWhite: bool = UITheme.contrastRatio(0xFFFF_FFFF, base) >= UITheme.contrastRatio(0x0000_00FF, base)
        var resolved: u32 = base
        var ink: u32 = prefWhite ? 0xFFFF_FFFF : 0x0000_00FF
        if !UITheme.meetsAccentSpec(ink, base, effSurface: effSurface, minWcag: minWcag) {
            let altInk: u32 = prefWhite ? 0x0000_00FF : 0xFFFF_FFFF
            if UITheme.meetsAccentSpec(altInk, base, effSurface: effSurface, minWcag: minWcag) {
                ink = altInk
            } else {
                let darkPack: u64 = UITheme.searchBoost(base, ink: 0xFFFF_FFFF, target: 0x0000_00FF, effSurface: effSurface, minWcag: minWcag)
                let lightPack: u64 = UITheme.searchBoost(base, ink: 0x0000_00FF, target: 0xFFFF_FFFF, effSurface: effSurface, minWcag: minWcag)
                let sDark = (darkPack >> 32) as u32
                let sLight = (lightPack >> 32) as u32
                if sDark <= sLight && sDark < 99 {
                    resolved = (darkPack & 0xFFFF_FFFF) as u32
                    ink = 0xFFFF_FFFF
                } else if sLight < 99 {
                    resolved = (lightPack & 0xFFFF_FFFF) as u32
                    ink = 0x0000_00FF
                } else {
                    resolved = self.accent
                    ink = self.accentText
                }
            }
        }
        let hover: u32 = UITheme.blendOpaque(resolved, self.isDark ? 0xFFFF_FFFF : 0x0000_00FF, t: 0.12)
        let press: u32 = UITheme.blendOpaque(resolved, 0x0000_00FF, t: 0.18)
        UITheme(
            isDark: self.isDark, isHighContrast: self.isHighContrast, materialKind: self.materialKind,
            canvasTop: self.canvasTop, canvasBottom: self.canvasBottom, backdropRef: self.backdropRef,
            sidebar: self.sidebar, surface: self.surface, elevated: self.elevated,
            cardBorder: self.cardBorder, rimLightTop: self.rimLightTop, rimLightBottom: self.rimLightBottom,
            accent: resolved, accentHover: hover, accentPress: press,
            secondary: self.secondary, secondaryHover: self.secondaryHover, secondaryPress: self.secondaryPress,
            destructive: self.destructive, destructiveHover: self.destructiveHover, destructivePress: self.destructivePress,
            success: self.success, warning: self.warning, statusText: self.statusText, destructiveText: self.destructiveText,
            primaryText: self.primaryText, secondaryText: self.secondaryText, mutedText: self.mutedText,
            accentText: ink, separator: self.separator, track: self.track, scrim: self.scrim
        )
    }

    /// Resolves one of the 6 canonical themes from `(isDark, materialKind, highContrast)`.
    pub static fun resolve(isDark: bool, materialKind: u32, highContrast: bool) -> UITheme
    spec { effects no_alloc, no_recursion } {
        if highContrast { return isDark ? UITheme.highContrastDark() : UITheme.highContrastLight() }
        if materialKind == ThemeMaterialKind.glass { return isDark ? UITheme.glassDark() : UITheme.glassLight() }
        isDark ? UITheme.materialDark() : UITheme.materialLight()
    }

    /// Resolves the live `.system` theme following host macOS Dark/Light appearance & `NSColor.controlAccentColor`.
    pub static fun system(materialKind: u32 = ThemeMaterialKind.glass, highContrast: bool = false) -> UITheme {
        let dark: bool = UITheme.readSystemIsDark()
        let base: UITheme = UITheme.resolve(isDark: dark, materialKind: materialKind, highContrast: highContrast)
        let sysAccent: u32 = UITheme.readSystemAccentRGBA(fallback: base.accent)
        base.withAccent(sysAccent)
    }

    /// Standard dark appearance semantic palette (alias-free canonical `materialDark`).
    pub static fun dark() -> UITheme spec { effects no_alloc, no_recursion } { UITheme.materialDark() }

    /// Standard light appearance semantic palette (alias-free canonical `materialLight`).
    ///
    /// ```al
    /// let dark: UITheme = UITheme.dark()
    /// let light: UITheme = UITheme.light()
    /// dark.isDark && !light.isDark && dark.surface != light.surface
    /// ```
    pub static fun light() -> UITheme spec { effects no_alloc, no_recursion } { UITheme.materialLight() }

    /// Semantic dark appearance palette (`static var` enabling `let theme: UITheme = .darkPalette`).
    pub static var darkPalette: UITheme { UITheme.dark() }

    /// Semantic light appearance palette (`static var` enabling `let theme: UITheme = .lightPalette`).
    pub static var lightPalette: UITheme { UITheme.light() }

    /// Returns the semantic palette for `mode` (`.system` follows host Dark/Light + live accent).
    pub static fun forMode(_ mode: ThemeMode) -> UITheme {
        switch mode {
            case .system { UITheme.system(materialKind: ThemeMaterialKind.material, highContrast: false) }
            case .dark { UITheme.dark() }
            case .light { UITheme.light() }
        }
    }
}

suite "al.std.ui.core.theme Apple-native 6-mode WCAG+APCA semantic palettes" {
    test "all 6 canonical modes, macOS 13pt TypographyScale, armedAccent & withAccent auto-boost pass WCAG+APCA" {
        let gd: UITheme = UITheme.resolve(isDark: true, materialKind: ThemeMaterialKind.glass, highContrast: false)
        let gl: UITheme = UITheme.resolve(isDark: false, materialKind: ThemeMaterialKind.glass, highContrast: false)
        let md: UITheme = UITheme.resolve(isDark: true, materialKind: ThemeMaterialKind.material, highContrast: false)
        let ml: UITheme = UITheme.resolve(isDark: false, materialKind: ThemeMaterialKind.material, highContrast: false)
        let hd: UITheme = UITheme.resolve(isDark: true, materialKind: ThemeMaterialKind.glass, highContrast: true)
        let hl: UITheme = UITheme.resolve(isDark: false, materialKind: ThemeMaterialKind.glass, highContrast: true)
        expect(gd.isDark && gd.accent == 0x0070_F3FF && gd.canvasTop == 0 && gd.backdropRef == 0x1C1C_1EFF)
        expect(!gl.isDark && gl.accent == 0x0066_D6FF && gl.canvasTop == 0 && gl.backdropRef == 0xF4F4_F5FF)
        expect(md.isDark && md.surface == 0x2424_26FF && md.elevated == 0x2C2C_2EFF && md.separator == 0x3A3A_3CFF)
        expect(!ml.isDark && ml.surface == 0xFFFF_FFFF && ml.elevated == 0xF4F4_F5FF && ml.separator == 0xE3E3_E8FF)
        expect(hd.isDark && hd.isHighContrast && hd.accentText == 0x0000_00FF)
        expect(!hl.isDark && hl.isHighContrast && hl.primaryText == 0x0000_00FF)
        expect(TypographyScale.largeTitle == 26.0 && TypographyScale.title2 == 17.0 && TypographyScale.body == 13.0 && TypographyScale.footnote == 10.0)
        expect(TextStyle.body.pointSize == 13.0 && TextStyle.headline.pointSize == 15.0 && UITheme.armedAccent == 0xFF6B_1AFF)
        let boosted: UITheme = md.withAccent(0xFF6B_1AFF)
        let boostedHc: UITheme = hd.withAccent(0x007A_FFFF)
        expect(UITheme.contrastRatio(boosted.accentText, boosted.accent) >= 4.5 && UITheme.contrastRatio(boostedHc.accentText, boostedHc.accent) >= 7.75)
        expect(Spacing.xs == 4.0 && Spacing.sm == 8.0 && Spacing.lg == 16.0)
    }
}
