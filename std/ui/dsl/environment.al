/// Strongly-typed SwiftUI/OpenSwiftUI/Loom `UIEnvironment` & `UIStyleEnv` (`al.std.ui.dsl.environment` — `BSOTA-57`).
///
/// Unifies AppKit/UIKit/NSKit display traits with OpenSwiftUI `BorderedButtonSpecs` (`ControlSize`),
/// context-aware `ButtonStyle` / `ToggleStyle` / `ButtonRole`, Loom's non-greying `.busy(bool)`,
/// `.system` live Dark/Light + `NSColor.controlAccentColor`, `TitlebarSafeArea`, and `WindowMaterialMode`.
///
/// ```al
/// let env = UIEnvironment.desktopSystem().controlSize(ControlSize.small).buttonStyle(ButtonStyle.borderedProminent).busy(true)
/// env.styleEnv.controlSize.height == 22.0 && env.styleEnv.isBusy && !env.styleEnv.acceptsInput
/// ```
proven mod al.std.ui.dsl.environment

use al.std.math.float_math
use al.std.ui.core.theme
use al.std.ui.window.platform_kit
use al.std.ui.window.titlebar_probe
use al.std.ui.window.window_backdrop

/// OpenSwiftUI `BorderedButtonSpecs` macOS control size tiers (`.regular` = exact macOS `28 pt` height / `13 pt` font).
pub enum ControlSize: u8, Equatable, Sendable {
    case mini = 0
    case small = 1
    case regular = 2
    case large = 3

    /// Decodes a raw `u8` tag safely (defaults to `.regular`).
    pub static fun fromRaw(_ raw: u8) -> ControlSize spec { effects no_alloc, no_recursion } {
        switch raw {
            case 0 { ControlSize.mini }
            case 1 { ControlSize.small }
            case 3 { ControlSize.large }
            default { ControlSize.regular }
        }
    }

    /// Raw `u8` tag (`0..3`) for compact slab packing.
    pub var rawTag: u8 spec { effects no_alloc, no_recursion } {
        switch self { case .mini { 0 } case .small { 1 } case .regular { 2 } case .large { 3 } }
    }

    /// Standard control height in points (`18` / `22` / `28` / `36`).
    pub var height: f32 spec { effects no_alloc, no_recursion } {
        switch self { case .mini { 18.0 } case .small { 22.0 } case .regular { 28.0 } case .large { 36.0 } }
    }

    /// Horizontal inner padding in points (`8` / `10` / `12` / `20`).
    pub var padX: f32 spec { effects no_alloc, no_recursion } {
        switch self { case .mini { 8.0 } case .small { 10.0 } case .regular { 12.0 } case .large { 20.0 } }
    }

    /// Vertical inner padding in points (`3` / `5` / `7` / `11`).
    pub var padY: f32 spec { effects no_alloc, no_recursion } {
        switch self { case .mini { 3.0 } case .small { 5.0 } case .regular { 7.0 } case .large { 11.0 } }
    }

    /// Label font size in points (`10` / `11` / `13` / `15`).
    pub var fontSize: f32 spec { effects no_alloc, no_recursion } {
        switch self { case .mini { 10.0 } case .small { 11.0 } case .regular { 13.0 } case .large { 15.0 } }
    }

    /// Control corner radius in points (`4` / `5` / `6` / `9`).
    pub var cornerRadius: f32 spec { effects no_alloc, no_recursion } {
        switch self { case .mini { 4.0 } case .small { 5.0 } case .regular { 6.0 } case .large { 9.0 } }
    }

    /// Apple sliding-thumb switch track width (`30` / `34` / `40` / `48`).
    pub var switchWidth: f32 spec { effects no_alloc, no_recursion } {
        switch self { case .mini { 30.0 } case .small { 34.0 } case .regular { 40.0 } case .large { 48.0 } }
    }

    /// Apple sliding-thumb switch track height (`16` / `19` / `22` / `26`).
    pub var switchHeight: f32 spec { effects no_alloc, no_recursion } {
        switch self { case .mini { 16.0 } case .small { 19.0 } case .regular { 22.0 } case .large { 26.0 } }
    }
}

/// SwiftUI / OpenSwiftUI button visual style selector.
pub enum ButtonStyle: u8, Equatable, Sendable {
    case automatic = 0
    case bordered = 1
    case borderedProminent = 2
    case borderless = 3
    case plain = 4
    case glass = 5

    /// Decodes a raw `u8` tag safely (defaults to `.automatic`).
    pub static fun fromRaw(_ raw: u8) -> ButtonStyle spec { effects no_alloc, no_recursion } {
        switch raw {
            case 1 { ButtonStyle.bordered }
            case 2 { ButtonStyle.borderedProminent }
            case 3 { ButtonStyle.borderless }
            case 4 { ButtonStyle.plain }
            case 5 { ButtonStyle.glass }
            default { ButtonStyle.automatic }
        }
    }
    /// Raw `u8` tag (`0..5`) for compact slab packing.
    pub var rawTag: u8 spec { effects no_alloc, no_recursion } {
        switch self { case .automatic { 0 } case .bordered { 1 } case .borderedProminent { 2 } case .borderless { 3 } case .plain { 4 } case .glass { 5 } }
    }
}

/// SwiftUI toggle visual style selector (`.switch` sliding capsule vs `.checkbox`).
pub enum ToggleStyle: u8, Equatable, Sendable {
    case automatic = 0
    case switch = 1
    case checkbox = 2

    /// Decodes a raw `u8` tag safely (defaults to `.automatic`).
    pub static fun fromRaw(_ raw: u8) -> ToggleStyle spec { effects no_alloc, no_recursion } {
        switch raw {
            case 1 { ToggleStyle.switch }
            case 2 { ToggleStyle.checkbox }
            default { ToggleStyle.automatic }
        }
    }

    /// Raw `u8` tag (`0..2`) for compact slab packing.
    pub var rawTag: u8 spec { effects no_alloc, no_recursion } {
        switch self { case .automatic { 0 } case .switch { 1 } case .checkbox { 2 } }
    }
}

/// Semantic role of a `Button` (`.armed` uses Teenage Engineering Signal Orange `#FF6B1A`).
pub enum ButtonRole: u8, Equatable, Sendable {
    case standard = 0
    case cancel = 1
    case destructive = 2
    case armed = 3

    /// Decodes a raw `u8` tag safely (defaults to `.standard`).
    pub static fun fromRaw(_ raw: u8) -> ButtonRole spec { effects no_alloc, no_recursion } {
        switch raw {
            case 1 { ButtonRole.cancel }
            case 2 { ButtonRole.destructive }
            case 3 { ButtonRole.armed }
            default { ButtonRole.standard }
        }
    }
}

/// Compact stack-copied OpenSwiftUI/Loom control style environment (`<= 48 B`, `0` heap allocs).
pub struct UIStyleEnv: Equatable, Sendable {
    pub let controlSize: ControlSize
    pub let buttonStyle: ButtonStyle
    pub let toggleStyle: ToggleStyle
    pub let tint: u32
    pub let isEnabled: bool
    pub let inToolbar: bool
    pub let inForm: bool
    pub let isBusy: bool

    /// macOS desktop defaults (`.regular`, `.automatic`, enabled, not busy).
    pub static fun defaults() -> UIStyleEnv spec { effects no_alloc, no_recursion } {
        UIStyleEnv(
            controlSize: ControlSize.regular, buttonStyle: ButtonStyle.automatic, toggleStyle: ToggleStyle.automatic,
            tint: 0, isEnabled: true, inToolbar: false, inForm: false, isBusy: false
        )
    }

    /// `true` iff controls may process pointer/keyboard activation (blocked when disabled OR Loom `.busy(true)`).
    pub var acceptsInput: bool spec { effects no_alloc, no_recursion } { self.isEnabled && !self.isBusy }

    /// Context-aware OpenSwiftUI button style resolution (`.automatic` -> `.borderless` in toolbars, `.bordered` in forms/cards).
    pub fun effectiveButtonStyle() -> ButtonStyle spec { effects no_alloc, no_recursion } {
        if self.buttonStyle != ButtonStyle.automatic { return self.buttonStyle }
        self.inToolbar ? ButtonStyle.borderless : ButtonStyle.bordered
    }

    /// Context-aware toggle style resolution (`.automatic` -> `.switch` on macOS 26 / Loom).
    pub fun effectiveToggleStyle() -> ToggleStyle spec { effects no_alloc, no_recursion } {
        self.toggleStyle == ToggleStyle.automatic ? ToggleStyle.switch : self.toggleStyle
    }

    /// Resolves active tint RGBA (`self.tint` when set, otherwise `theme.accent`).
    pub fun effectiveTint(_ theme: UITheme) -> u32 spec { effects no_alloc, no_recursion } {
        self.tint != 0 ? self.tint : theme.accent
    }

    /// Packs enum & boolean style fields into one `u32` word for zero-alloc `UIContext` slab propagation.
    pub fun packU32() -> u32 spec { effects no_alloc, no_recursion } {
        (self.controlSize.rawTag as u32)
            | ((self.buttonStyle.rawTag as u32) << 4)
            | ((self.toggleStyle.rawTag as u32) << 8)
            | (self.isEnabled ? 4096 : 0)
            | (self.inToolbar ? 8192 : 0)
            | (self.inForm ? 16384 : 0)
            | (self.isBusy ? 32768 : 0)
    }

    /// Unpacks a `UIStyleEnv` from `packU32()` bits and `tint` RGBA.
    pub static fun unpackU32(bits: u32, tint: u32) -> UIStyleEnv spec { effects no_alloc, no_recursion } {
        UIStyleEnv(
            controlSize: ControlSize.fromRaw((bits & 0xF) as u8),
            buttonStyle: ButtonStyle.fromRaw(((bits >> 4) & 0xF) as u8),
            toggleStyle: ToggleStyle.fromRaw(((bits >> 8) & 0xF) as u8),
            tint: tint,
            isEnabled: (bits & 4096) != 0,
            inToolbar: (bits & 8192) != 0,
            inForm: (bits & 16384) != 0,
            isBusy: (bits & 32768) != 0
        )
    }

    pub fun withControlSize(_ size: ControlSize) -> UIStyleEnv spec { effects no_alloc, no_recursion } { UIStyleEnv(controlSize: size, buttonStyle: self.buttonStyle, toggleStyle: self.toggleStyle, tint: self.tint, isEnabled: self.isEnabled, inToolbar: self.inToolbar, inForm: self.inForm, isBusy: self.isBusy) }
    pub fun withButtonStyle(_ style: ButtonStyle) -> UIStyleEnv spec { effects no_alloc, no_recursion } { UIStyleEnv(controlSize: self.controlSize, buttonStyle: style, toggleStyle: self.toggleStyle, tint: self.tint, isEnabled: self.isEnabled, inToolbar: self.inToolbar, inForm: self.inForm, isBusy: self.isBusy) }
    pub fun withToggleStyle(_ style: ToggleStyle) -> UIStyleEnv spec { effects no_alloc, no_recursion } { UIStyleEnv(controlSize: self.controlSize, buttonStyle: self.buttonStyle, toggleStyle: style, tint: self.tint, isEnabled: self.isEnabled, inToolbar: self.inToolbar, inForm: self.inForm, isBusy: self.isBusy) }
    pub fun withTint(_ rgba: u32) -> UIStyleEnv spec { effects no_alloc, no_recursion } { UIStyleEnv(controlSize: self.controlSize, buttonStyle: self.buttonStyle, toggleStyle: self.toggleStyle, tint: rgba, isEnabled: self.isEnabled, inToolbar: self.inToolbar, inForm: self.inForm, isBusy: self.isBusy) }
    pub fun withEnabled(_ enabled: bool) -> UIStyleEnv spec { effects no_alloc, no_recursion } { UIStyleEnv(controlSize: self.controlSize, buttonStyle: self.buttonStyle, toggleStyle: self.toggleStyle, tint: self.tint, isEnabled: enabled, inToolbar: self.inToolbar, inForm: self.inForm, isBusy: self.isBusy) }
    pub fun withToolbar(_ flag: bool) -> UIStyleEnv spec { effects no_alloc, no_recursion } { UIStyleEnv(controlSize: self.controlSize, buttonStyle: self.buttonStyle, toggleStyle: self.toggleStyle, tint: self.tint, isEnabled: self.isEnabled, inToolbar: flag, inForm: self.inForm, isBusy: self.isBusy) }
    pub fun withForm(_ flag: bool) -> UIStyleEnv spec { effects no_alloc, no_recursion } { UIStyleEnv(controlSize: self.controlSize, buttonStyle: self.buttonStyle, toggleStyle: self.toggleStyle, tint: self.tint, isEnabled: self.isEnabled, inToolbar: self.inToolbar, inForm: flag, isBusy: self.isBusy) }
    pub fun withBusy(_ active: bool) -> UIStyleEnv spec { effects no_alloc, no_recursion } { UIStyleEnv(controlSize: self.controlSize, buttonStyle: self.buttonStyle, toggleStyle: self.toggleStyle, tint: self.tint, isEnabled: self.isEnabled, inToolbar: self.inToolbar, inForm: self.inForm, isBusy: active) }
}

/// Immutable environment snapshot mirroring SwiftUI `EnvironmentValues` + OpenSwiftUI/Loom `UIStyleEnv`.
pub struct UIEnvironment: Sendable {
    pub let toolkit: NativeToolkit
    pub let colorScheme: ColorScheme
    pub let themeModePreference: ThemeMode
    pub let scenePhase: ScenePhase
    pub let displayScale: f32
    pub let refreshRateHz: f32
    pub let colorGamut: ColorGamut
    pub let dynamicTypeSize: DynamicTypeSize
    pub let reducedMotion: bool
    pub let reduceTransparency: bool
    pub let increaseContrast: bool
    pub let differentiateWithoutColor: bool
    pub let safeAreaInsets: EdgeInsets
    pub let accentColor: u32
    pub let backgroundMaterial: MaterialStyle
    pub let titlebarSafeArea: TitlebarSafeArea
    pub let materialMode: WindowMaterialMode
    pub let styleEnv: UIStyleEnv

    /// Apple-native `.system` desktop environment reading live macOS Dark/Light appearance & `NSColor.controlAccentColor`.
    pub static fun desktopSystem() -> UIEnvironment {
        let isDark: bool = UITheme.readSystemIsDark()
        let fallbackAcc: u32 = isDark ? 0x0070_F3FF : 0x0066_D6FF
        let liveAccent: u32 = UITheme.readSystemAccentRGBA(fallback: fallbackAcc)
        UIEnvironment(
            toolkit: .appKit, colorScheme: isDark ? ColorScheme.dark : ColorScheme.light, themeModePreference: ThemeMode.system,
            scenePhase: .active, displayScale: 2.0, refreshRateHz: 60.0, colorGamut: .displayP3,
            dynamicTypeSize: DynamicTypeSize.large, reducedMotion: false, reduceTransparency: false,
            increaseContrast: false, differentiateWithoutColor: false, safeAreaInsets: EdgeInsets.zero,
            accentColor: liveAccent, backgroundMaterial: MaterialStyle.none,
            titlebarSafeArea: TitlebarSafeArea.standard(isMacOS26: false),
            materialMode: WindowMaterialMode.automatic, styleEnv: UIStyleEnv.defaults()
        )
    }

    /// Default macOS dark desktop environment (`2x` Retina, `60 Hz`, Display P3, `.large` Dynamic Type).
    pub static fun desktopDark() -> UIEnvironment {
        UIEnvironment(
            toolkit: .appKit, colorScheme: ColorScheme.dark, themeModePreference: ThemeMode.dark,
            scenePhase: .active, displayScale: 2.0, refreshRateHz: 60.0, colorGamut: .displayP3,
            dynamicTypeSize: DynamicTypeSize.large, reducedMotion: false, reduceTransparency: false,
            increaseContrast: false, differentiateWithoutColor: false, safeAreaInsets: EdgeInsets.zero,
            accentColor: 0x0070_F3FF, backgroundMaterial: MaterialStyle.none,
            titlebarSafeArea: TitlebarSafeArea.standard(isMacOS26: false),
            materialMode: WindowMaterialMode.automatic, styleEnv: UIStyleEnv.defaults()
        )
    }

    /// Default macOS light desktop environment.
    pub static fun desktopLight() -> UIEnvironment { UIEnvironment.desktopDark().withColorScheme(ColorScheme.light) }

    /// Default iOS/iPadOS UIKit environment with standard status-bar & home-indicator safe areas.
    pub static fun mobileDefault(colorScheme: ColorScheme = ColorScheme.dark) -> UIEnvironment {
        let isLight: bool = switch colorScheme { case .light { true } case .dark { false } }
        UIEnvironment(
            toolkit: .uiKit, colorScheme: colorScheme, themeModePreference: isLight ? ThemeMode.light : ThemeMode.dark,
            scenePhase: .active, displayScale: 3.0, refreshRateHz: 120.0, colorGamut: .displayP3,
            dynamicTypeSize: DynamicTypeSize.large, reducedMotion: false, reduceTransparency: false,
            increaseContrast: false, differentiateWithoutColor: false,
            safeAreaInsets: EdgeInsets(top: 59.0, leading: 0.0, bottom: 34.0, trailing: 0.0),
            accentColor: isLight ? 0x0066_D6FF : 0x0070_F3FF, backgroundMaterial: MaterialStyle.none,
            titlebarSafeArea: TitlebarSafeArea.standard(isMacOS26: false),
            materialMode: WindowMaterialMode.automatic, styleEnv: UIStyleEnv.defaults()
        )
    }

    /// Returns a copy with updated `colorScheme` (and matching canonical default accent).
    pub fun withColorScheme(_ scheme: ColorScheme) -> UIEnvironment {
        let isLight: bool = switch scheme { case .light { true } case .dark { false } }
        UIEnvironment(
            toolkit: self.toolkit, colorScheme: scheme, themeModePreference: isLight ? ThemeMode.light : ThemeMode.dark,
            scenePhase: self.scenePhase, displayScale: self.displayScale, refreshRateHz: self.refreshRateHz,
            colorGamut: self.colorGamut, dynamicTypeSize: self.dynamicTypeSize,
            reducedMotion: self.reducedMotion, reduceTransparency: self.reduceTransparency,
            increaseContrast: self.increaseContrast, differentiateWithoutColor: self.differentiateWithoutColor,
            safeAreaInsets: self.safeAreaInsets, accentColor: isLight ? 0x0066_D6FF : 0x0070_F3FF,
            backgroundMaterial: self.backgroundMaterial, titlebarSafeArea: self.titlebarSafeArea,
            materialMode: self.materialMode, styleEnv: self.styleEnv
        )
    }

    /// Returns a copy with an explicit accent RGBA color (`0xRRGGBBFF`).
    pub fun withAccentColor(_ rgba: u32) -> UIEnvironment {
        UIEnvironment(
            toolkit: self.toolkit, colorScheme: self.colorScheme, themeModePreference: self.themeModePreference,
            scenePhase: self.scenePhase, displayScale: self.displayScale, refreshRateHz: self.refreshRateHz,
            colorGamut: self.colorGamut, dynamicTypeSize: self.dynamicTypeSize,
            reducedMotion: self.reducedMotion, reduceTransparency: self.reduceTransparency,
            increaseContrast: self.increaseContrast, differentiateWithoutColor: self.differentiateWithoutColor,
            safeAreaInsets: self.safeAreaInsets, accentColor: rgba,
            backgroundMaterial: self.backgroundMaterial, titlebarSafeArea: self.titlebarSafeArea,
            materialMode: self.materialMode, styleEnv: self.styleEnv
        )
    }

    /// Returns a copy with updated accessibility flags.
    pub fun withAccessibility(reducedMotion: bool, reduceTransparency: bool = false, increaseContrast: bool = false, differentiateWithoutColor: bool = false) -> UIEnvironment {
        UIEnvironment(
            toolkit: self.toolkit, colorScheme: self.colorScheme, themeModePreference: self.themeModePreference,
            scenePhase: self.scenePhase, displayScale: self.displayScale, refreshRateHz: self.refreshRateHz,
            colorGamut: self.colorGamut, dynamicTypeSize: self.dynamicTypeSize,
            reducedMotion: reducedMotion, reduceTransparency: reduceTransparency,
            increaseContrast: increaseContrast, differentiateWithoutColor: differentiateWithoutColor,
            safeAreaInsets: self.safeAreaInsets, accentColor: self.accentColor,
            backgroundMaterial: self.backgroundMaterial, titlebarSafeArea: self.titlebarSafeArea,
            materialMode: self.materialMode, styleEnv: self.styleEnv
        )
    }

    /// Returns a copy with updated display scale, refresh rate, and color gamut.
    pub fun withDisplay(scale: f32, refreshRateHz: f32, gamut: ColorGamut = .displayP3) -> UIEnvironment {
        let safeScale: f32 = FloatMath.clamp(FloatMath.sanitize(scale, fallback: 2.0), lower: 1.0, upper: 4.0)
        let safeHz: f32 = FloatMath.clamp(FloatMath.sanitize(refreshRateHz, fallback: 60.0), lower: 24.0, upper: 240.0)
        UIEnvironment(
            toolkit: self.toolkit, colorScheme: self.colorScheme, themeModePreference: self.themeModePreference,
            scenePhase: self.scenePhase, displayScale: safeScale, refreshRateHz: safeHz, colorGamut: gamut,
            dynamicTypeSize: self.dynamicTypeSize, reducedMotion: self.reducedMotion,
            reduceTransparency: self.reduceTransparency, increaseContrast: self.increaseContrast,
            differentiateWithoutColor: self.differentiateWithoutColor, safeAreaInsets: self.safeAreaInsets,
            accentColor: self.accentColor, backgroundMaterial: self.backgroundMaterial,
            titlebarSafeArea: self.titlebarSafeArea, materialMode: self.materialMode, styleEnv: self.styleEnv
        )
    }

    /// Returns a copy with updated `dynamicTypeSize`.
    pub fun withDynamicType(_ size: DynamicTypeSize) -> UIEnvironment {
        UIEnvironment(
            toolkit: self.toolkit, colorScheme: self.colorScheme, themeModePreference: self.themeModePreference,
            scenePhase: self.scenePhase, displayScale: self.displayScale, refreshRateHz: self.refreshRateHz,
            colorGamut: self.colorGamut, dynamicTypeSize: size, reducedMotion: self.reducedMotion,
            reduceTransparency: self.reduceTransparency, increaseContrast: self.increaseContrast,
            differentiateWithoutColor: self.differentiateWithoutColor, safeAreaInsets: self.safeAreaInsets,
            accentColor: self.accentColor, backgroundMaterial: self.backgroundMaterial,
            titlebarSafeArea: self.titlebarSafeArea, materialMode: self.materialMode, styleEnv: self.styleEnv
        )
    }

    /// Returns a copy with updated `safeAreaInsets`.
    pub fun withSafeArea(_ insets: EdgeInsets) -> UIEnvironment {
        UIEnvironment(
            toolkit: self.toolkit, colorScheme: self.colorScheme, themeModePreference: self.themeModePreference,
            scenePhase: self.scenePhase, displayScale: self.displayScale, refreshRateHz: self.refreshRateHz,
            colorGamut: self.colorGamut, dynamicTypeSize: self.dynamicTypeSize, reducedMotion: self.reducedMotion,
            reduceTransparency: self.reduceTransparency, increaseContrast: self.increaseContrast,
            differentiateWithoutColor: self.differentiateWithoutColor, safeAreaInsets: insets,
            accentColor: self.accentColor, backgroundMaterial: self.backgroundMaterial,
            titlebarSafeArea: self.titlebarSafeArea, materialMode: self.materialMode, styleEnv: self.styleEnv
        )
    }

    /// Returns a copy with updated `titlebarSafeArea` (traffic lights + "Being Shared" capsule).
    pub fun withTitlebarSafeArea(_ area: TitlebarSafeArea) -> UIEnvironment {
        UIEnvironment(
            toolkit: self.toolkit, colorScheme: self.colorScheme, themeModePreference: self.themeModePreference,
            scenePhase: self.scenePhase, displayScale: self.displayScale, refreshRateHz: self.refreshRateHz,
            colorGamut: self.colorGamut, dynamicTypeSize: self.dynamicTypeSize, reducedMotion: self.reducedMotion,
            reduceTransparency: self.reduceTransparency, increaseContrast: self.increaseContrast,
            differentiateWithoutColor: self.differentiateWithoutColor, safeAreaInsets: self.safeAreaInsets,
            accentColor: self.accentColor, backgroundMaterial: self.backgroundMaterial,
            titlebarSafeArea: area, materialMode: self.materialMode, styleEnv: self.styleEnv
        )
    }

    /// Returns a copy with updated `materialMode`.
    pub fun withMaterialMode(_ mode: WindowMaterialMode) -> UIEnvironment {
        UIEnvironment(
            toolkit: self.toolkit, colorScheme: self.colorScheme, themeModePreference: self.themeModePreference,
            scenePhase: self.scenePhase, displayScale: self.displayScale, refreshRateHz: self.refreshRateHz,
            colorGamut: self.colorGamut, dynamicTypeSize: self.dynamicTypeSize, reducedMotion: self.reducedMotion,
            reduceTransparency: self.reduceTransparency, increaseContrast: self.increaseContrast,
            differentiateWithoutColor: self.differentiateWithoutColor, safeAreaInsets: self.safeAreaInsets,
            accentColor: self.accentColor, backgroundMaterial: self.backgroundMaterial,
            titlebarSafeArea: self.titlebarSafeArea, materialMode: mode, styleEnv: self.styleEnv
        )
    }

    /// Returns a copy with updated `styleEnv`.
    pub fun withStyleEnv(_ style: UIStyleEnv) -> UIEnvironment {
        UIEnvironment(
            toolkit: self.toolkit, colorScheme: self.colorScheme, themeModePreference: self.themeModePreference,
            scenePhase: self.scenePhase, displayScale: self.displayScale, refreshRateHz: self.refreshRateHz,
            colorGamut: self.colorGamut, dynamicTypeSize: self.dynamicTypeSize, reducedMotion: self.reducedMotion,
            reduceTransparency: self.reduceTransparency, increaseContrast: self.increaseContrast,
            differentiateWithoutColor: self.differentiateWithoutColor, safeAreaInsets: self.safeAreaInsets,
            accentColor: self.accentColor, backgroundMaterial: self.backgroundMaterial,
            titlebarSafeArea: self.titlebarSafeArea, materialMode: self.materialMode, styleEnv: style
        )
    }

    /// Fluent OpenSwiftUI/Loom style environment modifiers (`0` heap allocs).
    pub fun controlSize(_ size: ControlSize) -> UIEnvironment { self.withStyleEnv(self.styleEnv.withControlSize(size)) }
    pub fun buttonStyle(_ style: ButtonStyle) -> UIEnvironment { self.withStyleEnv(self.styleEnv.withButtonStyle(style)) }
    pub fun toggleStyle(_ style: ToggleStyle) -> UIEnvironment { self.withStyleEnv(self.styleEnv.withToggleStyle(style)) }
    pub fun tint(_ rgba: u32) -> UIEnvironment { self.withStyleEnv(self.styleEnv.withTint(rgba)) }
    pub fun disabled(_ flag: bool) -> UIEnvironment { self.withStyleEnv(self.styleEnv.withEnabled(!flag)) }
    pub fun busy(_ active: bool) -> UIEnvironment { self.withStyleEnv(self.styleEnv.withBusy(active)) }
    pub fun inToolbar(_ flag: bool) -> UIEnvironment { self.withStyleEnv(self.styleEnv.withToolbar(flag)) }
    pub fun inForm(_ flag: bool) -> UIEnvironment { self.withStyleEnv(self.styleEnv.withForm(flag)) }

    /// Returns the `ThemeMode` corresponding to `self.colorScheme`.
    pub fun themeMode() -> ThemeMode {
        switch self.colorScheme { case ColorScheme.light { ThemeMode.light } case ColorScheme.dark { ThemeMode.dark } }
    }

    /// Resolves `self.materialMode` against `hasLiquidGlass` and live `self.reduceTransparency`.
    pub fun effectiveMaterialMode(hasLiquidGlass: bool) -> WindowMaterialMode {
        self.materialMode.resolved(hasLiquidGlass: hasLiquidGlass, reduceTransparency: self.reduceTransparency)
    }

    /// Resolves the canonical 6-mode `UITheme` tinted with active `styleEnv.tint` or live `accentColor` (WCAG+APCA boosted).
    pub fun resolvedTheme(hasLiquidGlass: bool = true) -> UITheme {
        let isDark: bool = switch self.colorScheme { case .light { false } case .dark { true } }
        let eff: WindowMaterialMode = self.effectiveMaterialMode(hasLiquidGlass: hasLiquidGlass)
        let matKind: u32 = eff == WindowMaterialMode.liquidGlass ? ThemeMaterialKind.glass : (eff == WindowMaterialMode.appleMaterial ? ThemeMaterialKind.material : ThemeMaterialKind.solid)
        let base: UITheme = UITheme.resolve(isDark: isDark, materialKind: matKind, highContrast: self.increaseContrast || self.reduceTransparency)
        let desiredAccent: u32 = self.styleEnv.tint != 0 ? self.styleEnv.tint : self.accentColor
        (desiredAccent != 0 && desiredAccent != base.accent) ? base.withAccent(desiredAccent) : base
    }

    /// Scales a base point font size by the active `dynamicTypeSize` ratio.
    pub fun scaledFontSize(_ basePoints: f32) -> f32 {
        let safeBase: f32 = FloatMath.max(FloatMath.sanitize(basePoints, fallback: 13.0), 6.0)
        safeBase * PlatformKit.dynamicTypeScale(self.dynamicTypeSize)
    }

    /// Resolves `requested` material, collapsing to `.none` (opaque) when `reduceTransparency` is enabled.
    pub fun effectiveMaterial(_ requested: MaterialStyle) -> MaterialStyle { self.reduceTransparency ? MaterialStyle.none : requested }

    /// Resolves `requested` Liquid Glass style, collapsing to `.identity` when `reduceTransparency` is enabled.
    pub fun effectiveGlass(_ requested: GlassStyle) -> GlassStyle { self.reduceTransparency ? GlassStyle.identity : requested }

    /// Returns the optimal frame interval in seconds (`1.0 / refreshRateHz`).
    pub fun frameInterval() -> f32 { 1.0 / FloatMath.max(self.refreshRateHz, 24.0) }
}

suite "al.std.ui.dsl.environment Apple styleEnv, ControlSize, Dynamic Type & MaterialMode" {
    test "reduceTransparency, Dynamic Type, TitlebarSafeArea & OpenSwiftUI/Loom UIStyleEnv propagate cleanly" {
        let shared = TitlebarSafeArea(topHeight: 38.0, leadingInset: 180.0, trailingInset: 0.0, cornerRadius: 20.0, isRightToLeft: false, isFullScreen: false, isBeingShared: true)
        let env0: UIEnvironment = UIEnvironment.desktopDark()
            .withDisplay(scale: 2.0, refreshRateHz: 120.0, gamut: .displayP3)
            .withDynamicType(DynamicTypeSize.xxLarge)
            .withTitlebarSafeArea(shared)
            .withMaterialMode(WindowMaterialMode.liquidGlass)
            .withAccessibility(reducedMotion: true, reduceTransparency: true, increaseContrast: true)
        let base: UIEnvironment = env0
            .controlSize(ControlSize.regular)
            .buttonStyle(ButtonStyle.automatic)
            .toggleStyle(ToggleStyle.checkbox)
            .inToolbar(true)
            .busy(true)
        let scaled: f32 = base.scaledFontSize(13.0)
        let matOpaque: bool = switch base.effectiveMaterial(MaterialStyle.ultraThin) { case MaterialStyle.none { true } default { false } }
        let glassId: bool = switch base.effectiveGlass(GlassStyle.regular) { case GlassStyle.identity { true } default { false } }
        expect(base.reducedMotion && matOpaque && glassId && scaled > 16.0)
        expect(base.titlebarSafeArea.isBeingShared && base.titlebarSafeArea.leadingInset == 180.0)
        expect(base.effectiveMaterialMode(hasLiquidGlass: true) == WindowMaterialMode.opaque)
        expect(base.resolvedTheme(hasLiquidGlass: true).isHighContrast)
        expect(base.styleEnv.controlSize.height == 28.0 && base.styleEnv.effectiveButtonStyle() == ButtonStyle.borderless && base.styleEnv.effectiveToggleStyle() == ToggleStyle.checkbox)
        expect(base.styleEnv.isBusy && !base.styleEnv.acceptsInput && UIEnvironment.desktopSystem().themeModePreference == ThemeMode.system)
        expect(FloatMath.isApproximatelyEqual(base.frameInterval(), 1.0 / 120.0, tolerance: 0.0005))
    }
}
