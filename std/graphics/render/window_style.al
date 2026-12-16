/// Declarative macOS Window Material & Blur Styles (`al.std.graphics.render.window_style`) —
/// primary type `WindowStyle` plus its support constants `MaterialThickness` and `WindowMaterialKind`.
mod al.std.graphics.render.window_style

use al.std.math.float_math

/// System material thickness constants matching Sunset `Configuration.MaterialThickness`
/// and macOS `NSVisualEffectView.Material` raw values.
pub struct MaterialThickness {
    /// Ultra-thin translucent backdrop (`NSVisualEffectView.Material.hudWindow = 13`).
    pub fun ultraThin() -> u32 { 13 }
    /// Thin popover backdrop (`NSVisualEffectView.Material.popover = 6`).
    pub fun thin() -> u32 { 6 }
    /// Regular window backdrop (`NSVisualEffectView.Material.underWindowBackground = 21`).
    pub fun regular() -> u32 { 21 }
    /// Sidebar material (`NSVisualEffectView.Material.sidebar = 7`).
    pub fun sidebar() -> u32 { 7 }
    /// Thick header backdrop (`NSVisualEffectView.Material.headerView = 10`).
    pub fun thick() -> u32 { 10 }
    /// Ultra-thick window backdrop (`NSVisualEffectView.Material.windowBackground = 12`).
    pub fun ultraThick() -> u32 { 12 }
    /// Menu material (`NSVisualEffectView.Material.menu = 5`).
    pub fun menu() -> u32 { 5 }
    /// Sheet material (`NSVisualEffectView.Material.sheet = 11`).
    pub fun sheet() -> u32 { 11 }
}

/// Top-level window backdrop mode matching Sunset `WindowBackdrop`.
pub struct WindowMaterialKind {
    /// Solid opaque window background (`NSWindow.isOpaque = true`).
    pub fun opaque() -> u32 { 0 }
    /// Transparent window tinted with RGBA color + optional hardware WindowServer blur (`0..100pt`).
    pub fun translucentColor() -> u32 { 1 }
    /// Native macOS `NSVisualEffectView` (`.behindWindow`, `ultraThin..ultraThick`) + optional tint/blur.
    pub fun systemMaterial() -> u32 { 2 }
    /// macOS 26 `NSGlassEffectView` Liquid Glass (`.regular` or `.clear`) + optional tint/blur.
    pub fun liquidGlass() -> u32 { 3 }
}

/// Complete declarative macOS window backdrop style (Sunset `WindowLook` parity).
pub struct WindowStyle {
    pub let kind: u32
    pub let thickness: u32
    pub let clearGlass: bool
    pub let tintRGBA: u32
    pub let blurRadius: f32
    pub let saturation: f32

    /// Solid opaque window (`rgba` background color).
    pub fun opaque(rgba: u32 = 0x1010_15FF) -> WindowStyle {
        WindowStyle(kind: WindowMaterialKind.opaque(), thickness: MaterialThickness.regular(), clearGlass: false, tintRGBA: rgba, blurRadius: 0.0, saturation: 1.0)
    }

    /// Translucent colored window with optional hardware WindowServer blur (`0..100pt`).
    pub fun translucentColor(tintRGBA: u32 = 0x1012_1A88, blurRadius: f32 = 24.0, saturation: f32 = 1.25) -> WindowStyle {
        WindowStyle(
            kind: WindowMaterialKind.translucentColor(), thickness: MaterialThickness.regular(), clearGlass: false,
            tintRGBA: tintRGBA, blurRadius: FloatMath.clamp(FloatMath.sanitize(blurRadius, fallback: 0.0), lower: 0.0, upper: 100.0),
            saturation: FloatMath.clamp(FloatMath.sanitize(saturation, fallback: 1.2), lower: 0.0, upper: 2.5)
        )
    }

    /// Native macOS behind-window `NSVisualEffectView` material (`MaterialThickness.ultraThin()..ultraThick()`).
    pub fun material(_ thickness: u32 = 21, tintRGBA: u32 = 0x0000_0000, blurRadius: f32 = 0.0) -> WindowStyle {
        WindowStyle(
            kind: WindowMaterialKind.systemMaterial(), thickness: thickness, clearGlass: false,
            tintRGBA: tintRGBA, blurRadius: FloatMath.clamp(FloatMath.sanitize(blurRadius, fallback: 0.0), lower: 0.0, upper: 100.0),
            saturation: 1.0
        )
    }

    /// macOS 26 Liquid Glass (`NSGlassEffectView`, `.regular` or `.clear`) with optional tint and extra blur.
    pub fun liquidGlass(clear: bool = false, tintRGBA: u32 = 0x1418_2438, blurRadius: f32 = 0.0) -> WindowStyle {
        WindowStyle(
            kind: WindowMaterialKind.liquidGlass(), thickness: MaterialThickness.ultraThin(), clearGlass: clear,
            tintRGBA: tintRGBA, blurRadius: FloatMath.clamp(FloatMath.sanitize(blurRadius, fallback: 0.0), lower: 0.0, upper: 100.0),
            saturation: 1.15
        )
    }

    /// Returns `true` when nothing behind the window can show through.
    pub fun isOpaque(self) -> bool {
        self.kind == WindowMaterialKind.opaque() || (self.kind == WindowMaterialKind.translucentColor() && (self.tintRGBA & 255) == 255)
    }
}
