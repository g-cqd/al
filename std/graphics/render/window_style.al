/// Declarative macOS Window Material & Blur Styles (`al.std.graphics.render.window_style`) —
/// primary type `WindowStyle` plus its support constants `MaterialThickness` and `WindowMaterialKind`.
///
/// ```al
/// let solid: WindowStyle = .solidOpaque
/// let clear: WindowStyle = .clearLiquidGlass
/// solid.opaqueSurface && !clear.opaqueSurface && clear.clearGlass
/// ```
proven mod al.std.graphics.render.window_style

use al.std.math.float_math

/// System material thickness constants matching Sunset `Configuration.MaterialThickness`
/// and macOS `NSVisualEffectView.Material` raw values.
pub struct MaterialThickness: Sendable {
    /// Ultra-thin translucent backdrop (`NSVisualEffectView.Material.hudWindow = 13`).
    pub static let ultraThin: u32 = 13
    /// Thin popover backdrop (`NSVisualEffectView.Material.popover = 6`).
    pub static let thin: u32 = 6
    /// Regular window backdrop (`NSVisualEffectView.Material.underWindowBackground = 21`).
    pub static let regular: u32 = 21
    /// Sidebar material (`NSVisualEffectView.Material.sidebar = 7`).
    pub static let sidebar: u32 = 7
    /// Thick header backdrop (`NSVisualEffectView.Material.headerView = 10`).
    pub static let thick: u32 = 10
    /// Ultra-thick window backdrop (`NSVisualEffectView.Material.windowBackground = 12`).
    pub static let ultraThick: u32 = 12
    /// Menu material (`NSVisualEffectView.Material.menu = 5`).
    pub static let menu: u32 = 5
    /// Sheet material (`NSVisualEffectView.Material.sheet = 11`).
    pub static let sheet: u32 = 11
}

/// Top-level window backdrop mode matching Sunset `WindowBackdrop`.
pub struct WindowMaterialKind: Sendable {
    /// Solid opaque window background (`NSWindow.isOpaque = true`).
    pub static let opaque: u32 = 0
    /// Transparent window tinted with RGBA color + optional hardware WindowServer blur (`0..100pt`).
    pub static let translucentColor: u32 = 1
    /// Native macOS `NSVisualEffectView` (`.behindWindow`, `ultraThin..ultraThick`) + optional tint/blur.
    pub static let systemMaterial: u32 = 2
    /// macOS 26 `NSGlassEffectView` Liquid Glass (`.regular` or `.clear`) + optional tint/blur.
    pub static let liquidGlass: u32 = 3
}

/// Complete declarative macOS window backdrop style (Sunset `WindowLook` parity).
pub struct WindowStyle: Sendable {
    /// Backdrop mode discriminator (see `WindowMaterialKind`).
    pub let kind: u32
    /// System vibrancy thickness preset (see `MaterialThickness`).
    pub let thickness: u32
    /// Uses macOS 26 Clear Glass variant when `true` and `kind == liquidGlass`.
    pub let clearGlass: bool
    /// Packed RGBA8 tint color blended over the window backdrop.
    pub let tintRGBA: u32
    /// Optional WindowServer blur radius in logical points (`0..100`).
    pub let blurRadius: f32
    /// Backdrop color saturation multiplier.
    pub let saturation: f32

    invariant { self.kind <= 3 }

    /// Solid opaque window (`rgba` background color).
    pub static fun opaque(rgba: u32 = 0x1010_15FF) -> WindowStyle {
        WindowStyle(kind: 0, thickness: MaterialThickness.regular, clearGlass: false, tintRGBA: rgba, blurRadius: 0.0, saturation: 1.0)
    }

    /// Translucent colored window with optional hardware WindowServer blur (`0..100pt`).
    pub static fun translucentColor(tintRGBA: u32 = 0x1012_1A88, blurRadius: f32 = 24.0, saturation: f32 = 1.25) -> WindowStyle {
        WindowStyle(
            kind: 1, thickness: MaterialThickness.regular, clearGlass: false,
            tintRGBA: tintRGBA, blurRadius: FloatMath.clamp(FloatMath.sanitize(blurRadius, fallback: 0.0), lower: 0.0, upper: 100.0),
            saturation: FloatMath.clamp(FloatMath.sanitize(saturation, fallback: 1.2), lower: 0.0, upper: 2.5)
        )
    }

    /// Native macOS behind-window `NSVisualEffectView` material (`MaterialThickness.ultraThin..ultraThick()`).
    pub static fun material(_ thickness: u32 = 21, tintRGBA: u32 = 0x0000_0000, blurRadius: f32 = 0.0) -> WindowStyle {
        WindowStyle(
            kind: 2, thickness: thickness, clearGlass: false,
            tintRGBA: tintRGBA, blurRadius: FloatMath.clamp(FloatMath.sanitize(blurRadius, fallback: 0.0), lower: 0.0, upper: 100.0),
            saturation: 1.0
        )
    }

    /// macOS 26 Liquid Glass (`NSGlassEffectView`, `.regular` or `.clear`) with optional tint and extra blur.
    pub static fun liquidGlass(clear: bool = false, tintRGBA: u32 = 0x1418_2438, blurRadius: f32 = 0.0) -> WindowStyle {
        WindowStyle(
            kind: 3, thickness: MaterialThickness.ultraThin, clearGlass: clear,
            tintRGBA: tintRGBA, blurRadius: FloatMath.clamp(FloatMath.sanitize(blurRadius, fallback: 0.0), lower: 0.0, upper: 100.0),
            saturation: 1.15
        )
    }

    /// Solid opaque preset (`static var` enabling `let s: WindowStyle = .solidOpaque`).
    pub static var solidOpaque: WindowStyle { WindowStyle.opaque() }

    /// Regular macOS 26 Liquid Glass preset (`static var` enabling `let s: WindowStyle = .regularGlass`).
    pub static var regularGlass: WindowStyle { WindowStyle.liquidGlass(clear: false) }

    /// Clear macOS 26 Liquid Glass preset (`static var` enabling `let s: WindowStyle = .clearLiquidGlass`).
    pub static var clearLiquidGlass: WindowStyle { WindowStyle.liquidGlass(clear: true) }

    /// `true` when nothing behind the window can show through (computed property).
    pub var opaqueSurface: bool {
        self.kind == WindowMaterialKind.opaque || (self.kind == WindowMaterialKind.translucentColor && (self.tintRGBA & 255) == 255)
    }

    /// Returns `true` when nothing behind the window can show through.
    pub fun isOpaque() -> bool {
        self.kind == WindowMaterialKind.opaque || (self.kind == WindowMaterialKind.translucentColor && (self.tintRGBA & 255) == 255)
    }
}

suite "WindowStyle Presets & Opacity Classification" {
    test "contextual static presets and opaqueSurface classify opaque vs glass styles cleanly" {
        let solid: WindowStyle = .solidOpaque
        let glass: WindowStyle = .regularGlass
        let clear: WindowStyle = .clearLiquidGlass
        expect(solid.opaqueSurface && solid.isOpaque())
        expect(!glass.opaqueSurface && !glass.clearGlass)
        expect(!clear.opaqueSurface && clear.clearGlass)
    }
}
