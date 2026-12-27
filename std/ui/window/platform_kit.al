/// Strongly-typed AppKit, UIKit, and NSKit platform vocabulary (`al.std.ui.window.platform_kit`) —
/// primary type `PlatformKit`.
///
/// Replaces raw Objective-C integer constants (`NSWindowStyleMask`, `NSVisualEffectMaterial`,
/// `UIBlurEffectStyle`, `NSCursor`, `NSHapticFeedbackPattern`) with safe, exhaustive `al` enums
/// usable directly through the SwiftUI-like DSL.
///
/// ```al
/// PlatformKit.appKitStyleMask(.automatic, resizable: true) == 15 && PlatformKit.usesTransparentTitlebar(.hiddenTitleBar)
/// ```
proven mod al.std.ui.window.platform_kit

use al.std.graphics.render.window_style
use al.std.math.float_math
use al.std.ui.window.render_backend
use al.std.ui.window.window_backdrop

/// Underlying native UI toolkit targeted by a scene or view.
pub enum NativeToolkit {
    case appKit
    case uiKit
    case nsKit
    case wayland
    case headless
}

/// System or scene appearance color scheme (mirrors SwiftUI `ColorScheme`).
pub enum ColorScheme {
    case light
    case dark
}

/// Lifecycle phase of a scene/window (unifies AppKit active/occluded, UIKit `UIScene.ActivationState`, SwiftUI `ScenePhase`).
pub enum ScenePhase {
    case active
    case inactive
    case background
}

/// Display color gamut / dynamic range capability (`CGColorSpace` / `CAMetalLayer`).
pub enum ColorGamut {
    case sRGB
    case displayP3
    case extendedLinearSRGB
}

/// Renderer backend mode selectable from the SwiftUI-like `WindowGroup` DSL.
pub enum RendererMode {
    case metalGPU
    case cpuSoftware
    case hybridAdaptive
}

/// Dynamic Type text sizing scale matching Apple HIG point ratios.
pub enum DynamicTypeSize {
    case xSmall
    case small
    case medium
    case large
    case xLarge
    case xxLarge
    case xxxLarge
    case accessibility1
    case accessibility2
    case accessibility3
}

/// Strongly-typed pointer cursor unifying AppKit `NSCursor` and UIKit `UIPointerStyle`.
pub enum PointerCursor {
    case arrow
    case iBeam
    case pointingHand
    case openHand
    case closedHand
    case resizeHorizontal
    case resizeVertical
    case crosshair
    case notAllowed
}

/// Strongly-typed haptic feedback unifying AppKit `NSHapticFeedbackManager` and UIKit feedback generators.
pub enum HapticStyle {
    case selection
    case lightImpact
    case mediumImpact
    case heavyImpact
    case softImpact
    case rigidImpact
    case alignment
    case levelChange
    case success
    case warning
    case error
}

/// Strongly-typed system vibrancy material unifying SwiftUI `Material`, AppKit `NSVisualEffectView.Material`,
/// and UIKit `UIBlurEffect.Style`.
pub enum MaterialStyle {
    case none
    case ultraThin
    case thin
    case regular
    case thick
    case ultraThick
    case bar
    case sidebar
    case hud
    case popover
    case sheet
}

/// Strongly-typed Liquid Glass style unifying macOS 26 `NSGlassEffectView.Style`,
/// iOS 26 `UIGlassEffect.Style`, and SwiftUI `Glass`.
pub enum GlassStyle {
    case regular
    case clear
    case identity
}

/// Strongly-typed window chrome unifying SwiftUI `WindowStyle`, AppKit `NSWindow.StyleMask`,
/// and UIKit `UIWindowScene` presentation.
pub enum WindowChromeStyle {
    case automatic
    case titleBar
    case hiddenTitleBar
    case unifiedCompact
    case borderless
    case hudPanel
    /// Modern chromeless full-bleed window (`FullSizeContentView | Titled | Closable | Miniaturizable | Resizable`,
    /// transparent titlebar, hidden title, `NSTitlebarSeparatorStyleNone`, native traffic lights preserved).
    case chromeless
    /// Traditional opaque titlebar window (`Titled | Closable | Miniaturizable | Resizable`).
    case standard
}

/// Safe-area or layout edge insets in logical points (NaN-sanitized, non-negative).
pub struct EdgeInsets: Sendable {
    /// Top inset in points.
    pub let top: f32
    /// Leading inset in points.
    pub let leading: f32
    /// Bottom inset in points.
    pub let bottom: f32
    /// Trailing inset in points.
    pub let trailing: f32

    /// Zero insets on all four edges.
    pub static var zero: EdgeInsets {
        EdgeInsets(top: 0.0, leading: 0.0, bottom: 0.0, trailing: 0.0)
    }

    /// Constructs sanitized non-negative edge insets.
    pub init(top: f32 = 0.0, leading: f32 = 0.0, bottom: f32 = 0.0, trailing: f32 = 0.0) {
        EdgeInsets(
            top: FloatMath.max(FloatMath.sanitize(top, fallback: 0.0), 0.0),
            leading: FloatMath.max(FloatMath.sanitize(leading, fallback: 0.0), 0.0),
            bottom: FloatMath.max(FloatMath.sanitize(bottom, fallback: 0.0), 0.0),
            trailing: FloatMath.max(FloatMath.sanitize(trailing, fallback: 0.0), 0.0)
        )
    }
}

/// Strongly-typed bridge translating high-level SwiftUI-like tokens to AppKit, UIKit, and NSKit constants.
pub struct PlatformKit: Sendable {
    /// Compile-time constant: `true` on Apple Darwin platforms (`.macOS` and `.iOS`).
    pub static let isApple: bool = Target.os != .linux
    /// Compile-time constant: `true` on macOS (AppKit host).
    pub static let isMacOS: bool = Target.os == .macOS
    /// Compile-time constant: `true` on iOS / iPadOS (UIKit host).
    pub static let isIOS: bool = Target.os == .iOS
    /// Compile-time constant: `true` on Linux (Wayland / headless host).
    pub static let isLinux: bool = Target.os == .linux

    /// Returns the compile-time default `NativeToolkit` for the active `Target.os`.
    pub static fun defaultToolkit() -> NativeToolkit {
        switch Target.os {
            case .macOS { .appKit }
            case .iOS { .uiKit }
            default { .wayland }
        }
    }

    /// Returns the HIG typography scale multiplier for `size` (`1.0` at `.large`).
    pub static fun dynamicTypeScale(_ size: DynamicTypeSize) -> f32 {
        switch size {
            case .xSmall { 0.82 }
            case .small { 0.88 }
            case .medium { 0.94 }
            case .large { 1.0 }
            case .xLarge { 1.12 }
            case .xxLarge { 1.24 }
            case .xxxLarge { 1.35 }
            case .accessibility1 { 1.65 }
            case .accessibility2 { 1.95 }
            case .accessibility3 { 2.35 }
        }
    }

    /// Maps `RendererMode` to the low-level `RenderBackend` discriminator.
    pub static fun renderBackendCode(_ mode: RendererMode) -> u32 {
        switch mode {
            case .metalGPU { RenderBackend.metalGPU }
            case .cpuSoftware { RenderBackend.cpuSoftware }
            case .hybridAdaptive { RenderBackend.hybridAdaptive }
        }
    }

    /// Maps `MaterialStyle` to the exact AppKit `NSVisualEffectView.Material` raw value.
    pub static fun appKitVisualEffectMaterial(_ style: MaterialStyle) -> u32 {
        switch style {
            case .none { 0 }
            case .ultraThin { MaterialThickness.ultraThin }
            case .thin { MaterialThickness.thin }
            case .regular { MaterialThickness.regular }
            case .thick { MaterialThickness.thick }
            case .ultraThick { MaterialThickness.ultraThick }
            case .bar { 3 }
            case .sidebar { 7 }
            case .hud { 13 }
            case .popover { 6 }
            case .sheet { 11 }
        }
    }

    /// Maps `MaterialStyle` to the exact UIKit `UIBlurEffect.Style` raw value (iOS 13+).
    pub static fun uiKitBlurEffectStyle(_ style: MaterialStyle) -> u32
    spec {
        effects no_alloc, no_recursion
        ensures result <= 15
    } {
        switch style {
            case .none { 0 }
            case .ultraThin { 11 }
            case .thin { 12 }
            case .regular { 13 }
            case .thick { 14 }
            case .ultraThick { 14 }
            case .bar { 15 }
            case .sidebar { 13 }
            case .hud { 14 }
            case .popover { 12 }
            case .sheet { 13 }
        }
    }

    /// Compiles strongly-typed `WindowChromeStyle` + `resizable` into an exact AppKit `NSWindow.StyleMask`.
    pub static fun appKitStyleMask(_ chrome: WindowChromeStyle, resizable: bool = true) -> u64
    spec {
        effects no_alloc, no_recursion
        ensures result <= 65_535
    } {
        let resBit: u64 = resizable ? 8 : 0
        switch chrome {
            case .automatic, .titleBar, .standard { 1 | 2 | 4 | resBit }
            case .hiddenTitleBar, .unifiedCompact, .chromeless { 1 | 2 | 4 | resBit | 32_768 }
            case .borderless { resBit }
            case .hudPanel { 1 | 2 | resBit | 8_192 | 32_768 }
        }
    }

    /// Returns `true` when `chrome` requests a transparent titlebar merged into the content view.
    pub static fun usesTransparentTitlebar(_ chrome: WindowChromeStyle) -> bool {
        switch chrome {
            case .chromeless, .hiddenTitleBar, .unifiedCompact, .hudPanel { true }
            default { false }
        }
    }

    /// Returns `true` when `chrome` hides the 1pt AppKit titlebar hairline (`NSTitlebarSeparatorStyleNone = 1`).
    pub static fun usesNoTitlebarSeparator(_ chrome: WindowChromeStyle) -> bool {
        PlatformKit.usesTransparentTitlebar(chrome)
    }

    /// Resolves `mode` against host capabilities (`hasLiquidGlass` on macOS 26+) and live `reduceTransparency`.
    pub static fun resolveMaterialMode(_ mode: WindowMaterialMode, hasLiquidGlass: bool, reduceTransparency: bool) -> WindowMaterialMode
    spec { effects no_alloc, no_recursion } {
        mode.resolved(hasLiquidGlass: hasLiquidGlass, reduceTransparency: reduceTransparency)
    }

    /// Builds a `WindowStyle` for `mode` respecting macOS 26 Glass availability and live Reduce Transparency.
    pub static fun windowStyleForMaterialMode(
        _ mode: WindowMaterialMode, hasLiquidGlass: bool, reduceTransparency: bool,
        clearGlass: bool = false, tintRGBA: u32 = 0, opaqueRGBA: u32 = 0x1013_1CFF
    ) -> WindowStyle {
        mode.toWindowStyle(
            hasLiquidGlass: hasLiquidGlass, reduceTransparency: reduceTransparency,
            clearGlass: clearGlass, tintRGBA: tintRGBA, opaqueRGBA: opaqueRGBA
        )
    }

    /// Translates strongly-typed `MaterialStyle` into a hardware `WindowStyle` backdrop recipe.
    pub static fun windowStyleFromMaterial(_ style: MaterialStyle, tintRGBA: u32 = 0) -> WindowStyle {
        switch style {
            case .none { WindowStyle.opaque(rgba: tintRGBA == 0 ? 0x1013_1CFF : tintRGBA) }
            default {
                WindowStyle.material(PlatformKit.appKitVisualEffectMaterial(style), tintRGBA: tintRGBA)
            }
        }
    }

    /// Translates strongly-typed `GlassStyle` (macOS 26 / iOS 26 Liquid Glass) into a hardware `WindowStyle`.
    pub static fun windowStyleFromGlass(_ style: GlassStyle, tintRGBA: u32 = 0) -> WindowStyle {
        switch style {
            case .regular { WindowStyle.liquidGlass(clear: false, tintRGBA: tintRGBA) }
            case .clear { WindowStyle.liquidGlass(clear: true, tintRGBA: tintRGBA) }
            case .identity { WindowStyle.opaque(rgba: tintRGBA == 0 ? 0x1013_1CFF : tintRGBA) }
        }
    }
}

suite "al.std.ui.window.platform_kit typed AppKit/UIKit/NSKit vocabulary" {
    test "chrome masks, material modes, glass styles and dynamic type ratios match Apple SDK" {
        let stdMask: u64 = PlatformKit.appKitStyleMask(.standard, resizable: true)
        let chrMask: u64 = PlatformKit.appKitStyleMask(.chromeless, resizable: true)
        let wsMat: WindowStyle = PlatformKit.windowStyleFromMaterial(.ultraThin)
        let wsGlass: WindowStyle = PlatformKit.windowStyleFromGlass(.clear)
        expect(stdMask == 15 && chrMask == 32_783 && PlatformKit.usesTransparentTitlebar(.chromeless) && PlatformKit.usesNoTitlebarSeparator(.chromeless) && !PlatformKit.usesTransparentTitlebar(.standard))
        expect(PlatformKit.resolveMaterialMode(WindowMaterialMode.automatic, hasLiquidGlass: true, reduceTransparency: false) == WindowMaterialMode.liquidGlass)
        expect(PlatformKit.resolveMaterialMode(WindowMaterialMode.automatic, hasLiquidGlass: false, reduceTransparency: false) == WindowMaterialMode.appleMaterial)
        expect(PlatformKit.resolveMaterialMode(WindowMaterialMode.liquidGlass, hasLiquidGlass: true, reduceTransparency: true) == WindowMaterialMode.opaque)
        expect(PlatformKit.resolveMaterialMode(WindowMaterialMode.appleMaterial, hasLiquidGlass: true, reduceTransparency: false) == WindowMaterialMode.appleMaterial)
        expect(wsMat.kind == WindowMaterialKind.systemMaterial && wsGlass.kind == WindowMaterialKind.liquidGlass)
        expect(PlatformKit.uiKitBlurEffectStyle(.ultraThin) == 11 && FloatMath.isApproximatelyEqual(PlatformKit.dynamicTypeScale(.large), 1.0, tolerance: 0.001) && PlatformKit.dynamicTypeScale(.accessibility3) > 2.0)
    }
}
