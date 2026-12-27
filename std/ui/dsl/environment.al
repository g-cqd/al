/// Strongly-typed SwiftUI-like `UIEnvironment` (`al.std.ui.dsl.environment`) —
/// primary type `UIEnvironment`.
///
/// Unifies AppKit (`NSAppearance`, `NSWorkspace` accessibility, `NSScreen`, `TitlebarSafeArea`,
/// `WindowMaterialMode`), UIKit (`UITraitCollection`, safe area insets, Dynamic Type), and NSKit
/// display traits into one immutable value propagated cleanly through declarative scenes and `UIContext`.
///
/// ```al
/// let env = UIEnvironment.desktopDark().withDynamicType(.xxLarge)
/// env.scaledFontSize(14.0) > 14.0
/// ```
proven mod al.std.ui.dsl.environment

use al.std.math.float_math
use al.std.ui.core.theme
use al.std.ui.window.platform_kit
use al.std.ui.window.titlebar_probe
use al.std.ui.window.window_backdrop

/// Immutable environment snapshot mirroring SwiftUI `EnvironmentValues`.
pub struct UIEnvironment: Sendable {
    /// Active underlying platform kit (`.appKit`, `.uiKit`, `.nsKit`, `.wayland`, `.headless`).
    pub let toolkit: NativeToolkit
    /// Current light or dark appearance.
    pub let colorScheme: ColorScheme
    /// Current scene activation lifecycle phase.
    pub let scenePhase: ScenePhase
    /// Backing pixel scale factor (`1.0`, `2.0`, `3.0`).
    pub let displayScale: f32
    /// Display refresh cadence in Hz (`60.0`, `120.0` ProMotion).
    pub let refreshRateHz: f32
    /// Display color gamut (`.sRGB`, `.displayP3`, `.extendedLinearSRGB`).
    pub let colorGamut: ColorGamut
    /// Active Dynamic Type text scaling tier.
    pub let dynamicTypeSize: DynamicTypeSize
    /// Accessibility: reduce spring bounce and spatial motion.
    pub let reducedMotion: bool
    /// Accessibility: replace translucent materials/glass with opaque surfaces.
    pub let reduceTransparency: bool
    /// Accessibility: boost hairline/border contrast.
    pub let increaseContrast: bool
    /// Accessibility: avoid conveying state by color alone.
    pub let differentiateWithoutColor: bool
    /// Window / display safe-area insets in points (notch, menu bar, home indicator).
    pub let safeAreaInsets: EdgeInsets
    /// System or app accent color (`0xRRGGBBAA`).
    pub let accentColor: u32
    /// Inherited background material underneath the current view hierarchy.
    pub let backgroundMaterial: MaterialStyle
    /// Live macOS titlebar safe area (traffic lights + expanded "Being Shared" capsule + RTL + fullscreen).
    pub let titlebarSafeArea: TitlebarSafeArea
    /// Active Apple window material mode (`.automatic`, `.liquidGlass`, `.appleMaterial`, `.opaque`).
    pub let materialMode: WindowMaterialMode

    /// Default macOS dark desktop environment (`2x` Retina, `60 Hz`, Display P3, `.large` Dynamic Type).
    pub static fun desktopDark() -> UIEnvironment {
        UIEnvironment(
            toolkit: .appKit,
            colorScheme: .dark,
            scenePhase: .active,
            displayScale: 2.0,
            refreshRateHz: 60.0,
            colorGamut: .displayP3,
            dynamicTypeSize: .large,
            reducedMotion: false,
            reduceTransparency: false,
            increaseContrast: false,
            differentiateWithoutColor: false,
            safeAreaInsets: EdgeInsets.zero,
            accentColor: 0x0A84_FFFF,
            backgroundMaterial: .none,
            titlebarSafeArea: TitlebarSafeArea.standard(isMacOS26: false),
            materialMode: WindowMaterialMode.automatic
        )
    }

    /// Default macOS light desktop environment.
    pub static fun desktopLight() -> UIEnvironment {
        UIEnvironment.desktopDark().withColorScheme(.light)
    }

    /// Default iOS/iPadOS UIKit environment with standard status-bar & home-indicator safe areas.
    pub static fun mobileDefault(colorScheme: ColorScheme = .dark) -> UIEnvironment {
        UIEnvironment(
            toolkit: .uiKit,
            colorScheme: colorScheme,
            scenePhase: .active,
            displayScale: 3.0,
            refreshRateHz: 120.0,
            colorGamut: .displayP3,
            dynamicTypeSize: .large,
            reducedMotion: false,
            reduceTransparency: false,
            increaseContrast: false,
            differentiateWithoutColor: false,
            safeAreaInsets: EdgeInsets(top: 59.0, leading: 0.0, bottom: 34.0, trailing: 0.0),
            accentColor: 0x0A84_FFFF,
            backgroundMaterial: .none,
            titlebarSafeArea: TitlebarSafeArea.standard(isMacOS26: false),
            materialMode: WindowMaterialMode.automatic
        )
    }

    /// Returns a copy with updated `colorScheme`.
    pub fun withColorScheme(_ scheme: ColorScheme) -> UIEnvironment {
        let accent: u32 = switch scheme {
            case .light { 0x007A_FFFF }
            case .dark { 0x0A84_FFFF }
        }
        UIEnvironment(
            toolkit: self.toolkit, colorScheme: scheme, scenePhase: self.scenePhase,
            displayScale: self.displayScale, refreshRateHz: self.refreshRateHz,
            colorGamut: self.colorGamut, dynamicTypeSize: self.dynamicTypeSize,
            reducedMotion: self.reducedMotion, reduceTransparency: self.reduceTransparency,
            increaseContrast: self.increaseContrast,
            differentiateWithoutColor: self.differentiateWithoutColor,
            safeAreaInsets: self.safeAreaInsets, accentColor: accent,
            backgroundMaterial: self.backgroundMaterial,
            titlebarSafeArea: self.titlebarSafeArea, materialMode: self.materialMode
        )
    }

    /// Returns a copy with updated accessibility flags.
    pub fun withAccessibility(
        reducedMotion: bool,
        reduceTransparency: bool = false,
        increaseContrast: bool = false,
        differentiateWithoutColor: bool = false
    ) -> UIEnvironment {
        UIEnvironment(
            toolkit: self.toolkit, colorScheme: self.colorScheme, scenePhase: self.scenePhase,
            displayScale: self.displayScale, refreshRateHz: self.refreshRateHz,
            colorGamut: self.colorGamut, dynamicTypeSize: self.dynamicTypeSize,
            reducedMotion: reducedMotion, reduceTransparency: reduceTransparency,
            increaseContrast: increaseContrast,
            differentiateWithoutColor: differentiateWithoutColor,
            safeAreaInsets: self.safeAreaInsets, accentColor: self.accentColor,
            backgroundMaterial: self.backgroundMaterial,
            titlebarSafeArea: self.titlebarSafeArea, materialMode: self.materialMode
        )
    }

    /// Returns a copy with updated display scale, refresh rate, and color gamut.
    pub fun withDisplay(scale: f32, refreshRateHz: f32, gamut: ColorGamut = .displayP3) -> UIEnvironment {
        let safeScale: f32 = FloatMath.clamp(FloatMath.sanitize(scale, fallback: 2.0), lower: 1.0, upper: 4.0)
        let safeHz: f32 = FloatMath.clamp(FloatMath.sanitize(refreshRateHz, fallback: 60.0), lower: 24.0, upper: 240.0)
        UIEnvironment(
            toolkit: self.toolkit, colorScheme: self.colorScheme, scenePhase: self.scenePhase,
            displayScale: safeScale, refreshRateHz: safeHz, colorGamut: gamut,
            dynamicTypeSize: self.dynamicTypeSize, reducedMotion: self.reducedMotion,
            reduceTransparency: self.reduceTransparency, increaseContrast: self.increaseContrast,
            differentiateWithoutColor: self.differentiateWithoutColor,
            safeAreaInsets: self.safeAreaInsets, accentColor: self.accentColor,
            backgroundMaterial: self.backgroundMaterial,
            titlebarSafeArea: self.titlebarSafeArea, materialMode: self.materialMode
        )
    }

    /// Returns a copy with updated `dynamicTypeSize`.
    pub fun withDynamicType(_ size: DynamicTypeSize) -> UIEnvironment {
        UIEnvironment(
            toolkit: self.toolkit, colorScheme: self.colorScheme, scenePhase: self.scenePhase,
            displayScale: self.displayScale, refreshRateHz: self.refreshRateHz,
            colorGamut: self.colorGamut, dynamicTypeSize: size,
            reducedMotion: self.reducedMotion, reduceTransparency: self.reduceTransparency,
            increaseContrast: self.increaseContrast,
            differentiateWithoutColor: self.differentiateWithoutColor,
            safeAreaInsets: self.safeAreaInsets, accentColor: self.accentColor,
            backgroundMaterial: self.backgroundMaterial,
            titlebarSafeArea: self.titlebarSafeArea, materialMode: self.materialMode
        )
    }

    /// Returns a copy with updated `safeAreaInsets`.
    pub fun withSafeArea(_ insets: EdgeInsets) -> UIEnvironment {
        UIEnvironment(
            toolkit: self.toolkit, colorScheme: self.colorScheme, scenePhase: self.scenePhase,
            displayScale: self.displayScale, refreshRateHz: self.refreshRateHz,
            colorGamut: self.colorGamut, dynamicTypeSize: self.dynamicTypeSize,
            reducedMotion: self.reducedMotion, reduceTransparency: self.reduceTransparency,
            increaseContrast: self.increaseContrast,
            differentiateWithoutColor: self.differentiateWithoutColor,
            safeAreaInsets: insets, accentColor: self.accentColor,
            backgroundMaterial: self.backgroundMaterial,
            titlebarSafeArea: self.titlebarSafeArea, materialMode: self.materialMode
        )
    }

    /// Returns a copy with updated `titlebarSafeArea` (traffic lights + "Being Shared" capsule).
    pub fun withTitlebarSafeArea(_ area: TitlebarSafeArea) -> UIEnvironment {
        UIEnvironment(
            toolkit: self.toolkit, colorScheme: self.colorScheme, scenePhase: self.scenePhase,
            displayScale: self.displayScale, refreshRateHz: self.refreshRateHz,
            colorGamut: self.colorGamut, dynamicTypeSize: self.dynamicTypeSize,
            reducedMotion: self.reducedMotion, reduceTransparency: self.reduceTransparency,
            increaseContrast: self.increaseContrast,
            differentiateWithoutColor: self.differentiateWithoutColor,
            safeAreaInsets: self.safeAreaInsets, accentColor: self.accentColor,
            backgroundMaterial: self.backgroundMaterial,
            titlebarSafeArea: area, materialMode: self.materialMode
        )
    }

    /// Returns a copy with updated `materialMode`.
    pub fun withMaterialMode(_ mode: WindowMaterialMode) -> UIEnvironment {
        UIEnvironment(
            toolkit: self.toolkit, colorScheme: self.colorScheme, scenePhase: self.scenePhase,
            displayScale: self.displayScale, refreshRateHz: self.refreshRateHz,
            colorGamut: self.colorGamut, dynamicTypeSize: self.dynamicTypeSize,
            reducedMotion: self.reducedMotion, reduceTransparency: self.reduceTransparency,
            increaseContrast: self.increaseContrast,
            differentiateWithoutColor: self.differentiateWithoutColor,
            safeAreaInsets: self.safeAreaInsets, accentColor: self.accentColor,
            backgroundMaterial: self.backgroundMaterial,
            titlebarSafeArea: self.titlebarSafeArea, materialMode: mode
        )
    }

    /// Returns the `ThemeMode` corresponding to `self.colorScheme`.
    pub fun themeMode() -> ThemeMode {
        switch self.colorScheme {
            case .light { .light }
            case .dark { .dark }
        }
    }

    /// Resolves `self.materialMode` against `hasLiquidGlass` and live `self.reduceTransparency`.
    pub fun effectiveMaterialMode(hasLiquidGlass: bool) -> WindowMaterialMode {
        self.materialMode.resolved(hasLiquidGlass: hasLiquidGlass, reduceTransparency: self.reduceTransparency)
    }

    /// Resolves the canonical 6-mode `UITheme` (`glassDark`/`glassLight`/`material*`/`highContrast*`) from environment traits.
    pub fun resolvedTheme(hasLiquidGlass: bool = true) -> UITheme {
        let isDark: bool = switch self.colorScheme {
            case .light { false }
            case .dark { true }
        }
        let eff: WindowMaterialMode = self.effectiveMaterialMode(hasLiquidGlass: hasLiquidGlass)
        let matKind: u32 = eff == WindowMaterialMode.liquidGlass ? 2 : (eff == WindowMaterialMode.appleMaterial ? 1 : 0)
        UITheme.resolve(isDark: isDark, materialKind: matKind, highContrast: self.increaseContrast || self.reduceTransparency)
    }

    /// Scales a base point font size by the active `dynamicTypeSize` ratio.
    pub fun scaledFontSize(_ basePoints: f32) -> f32 {
        let safeBase: f32 = FloatMath.max(FloatMath.sanitize(basePoints, fallback: 13.0), 6.0)
        safeBase * PlatformKit.dynamicTypeScale(self.dynamicTypeSize)
    }

    /// Resolves `requested` material, collapsing to `.none` (opaque) when `reduceTransparency` is enabled.
    pub fun effectiveMaterial(_ requested: MaterialStyle) -> MaterialStyle {
        self.reduceTransparency ? .none : requested
    }

    /// Resolves `requested` Liquid Glass style, collapsing to `.identity` when `reduceTransparency` is enabled.
    pub fun effectiveGlass(_ requested: GlassStyle) -> GlassStyle {
        self.reduceTransparency ? .identity : requested
    }

    /// Returns the optimal frame interval in seconds (`1.0 / refreshRateHz`).
    pub fun frameInterval() -> f32 {
        1.0 / FloatMath.max(self.refreshRateHz, 24.0)
    }
}

suite "al.std.ui.dsl.environment accessibility, Dynamic Type, TitlebarSafeArea & MaterialMode" {
    test "reduceTransparency collapses materials/glass, Dynamic Type scales points & TitlebarSafeArea propagates" {
        let shared = TitlebarSafeArea(topHeight: 38.0, leadingInset: 180.0, trailingInset: 0.0, cornerRadius: 20.0, isRightToLeft: false, isFullScreen: false, isBeingShared: true)
        let base = UIEnvironment.desktopDark()
            .withDisplay(scale: 2.0, refreshRateHz: 120.0, gamut: .displayP3)
            .withDynamicType(.xxLarge)
            .withTitlebarSafeArea(shared)
            .withMaterialMode(WindowMaterialMode.liquidGlass)
            .withAccessibility(reducedMotion: true, reduceTransparency: true, increaseContrast: true)
        let scaled: f32 = base.scaledFontSize(14.0)
        let effMat: MaterialStyle = base.effectiveMaterial(.ultraThin)
        let effGlass: GlassStyle = base.effectiveGlass(.regular)
        let matOpaque: bool = switch effMat {
            case .none { true }
            default { false }
        }
        let glassId: bool = switch effGlass {
            case .identity { true }
            default { false }
        }
        expect(base.reducedMotion && matOpaque && glassId && scaled > 17.0)
        expect(base.titlebarSafeArea.isBeingShared && base.titlebarSafeArea.leadingInset == 180.0)
        expect(base.effectiveMaterialMode(hasLiquidGlass: true) == WindowMaterialMode.opaque)
        expect(base.resolvedTheme(hasLiquidGlass: true).isHighContrast)
        expect(FloatMath.isApproximatelyEqual(base.frameInterval(), 1.0 / 120.0, tolerance: 0.0005))
    }
}
