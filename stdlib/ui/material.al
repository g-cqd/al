/// Unified macOS Window & Component Material Styles (`al.std.ui.material`) —
/// inspired by Sunset (`WindowLook`, `MaterialThickness`, `SurfaceStyle`) and AemiFX
/// (`BlurRecipe`, `ClearGlassConfiguration`, `LiquidGlassConfiguration`).
mod al.std.ui.material

use al.std.ui.float_math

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
    /// Transparent window tinted with RGBA color + optional custom desktop blur (`0..100pt`).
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

    /// Translucent colored window with optional custom desktop blur (`0..100pt`, Sunset `WindowBlur` / AemiFX).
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

/// Backdrop blur & color-filter recipe matching AemiFX `BlurRecipe` (ADR-0009).
pub struct BlurRecipe {
    pub let radius: f32
    pub let saturation: f32
    pub let brightness: f32
    pub let captureScale: f32

    /// Exact AemiFX macOS 27.2 adaptive capture scale (`radius <= 8 -> 1.0`, else `clamp(4 / radius, 0.125, 1.0)`).
    pub fun adaptiveCaptureScale(radius: f32) -> f32 {
        let r: f32 = FloatMath.sanitize(radius, fallback: 0.0)
        if r <= 8.0 { return 1.0 }
        FloatMath.clamp(4.0 / r, lower: 0.125, upper: 1.0)
    }

    /// Creates a uniform blur recipe with adaptive capture scaling.
    pub fun uniform(radius: f32, saturation: f32 = 1.0, brightness: f32 = 0.0) -> BlurRecipe {
        let r: f32 = FloatMath.clamp(FloatMath.sanitize(radius, fallback: 0.0), lower: 0.0, upper: 100.0)
        BlurRecipe(
            radius: r,
            saturation: FloatMath.clamp(FloatMath.sanitize(saturation, fallback: 1.0), lower: 0.0, upper: 3.0),
            brightness: FloatMath.clamp(FloatMath.sanitize(brightness, fallback: 0.0), lower: -1.0, upper: 1.0),
            captureScale: BlurRecipe.adaptiveCaptureScale(radius: r)
        )
    }
}

/// Measured AemiFX `ClearGlassConfiguration` optical model (ADR-0008):
/// circular-arc rim refraction pull, directional rim specular light, neutral veil with luma falloff, and outer ring.
pub struct ClearGlassStyle {
    pub let blurRadius: f32
    pub let rimDepth: f32
    pub let rimHeight: f32
    pub let lift: f32
    pub let liftFalloff: f32
    pub let rimEdgeStrength: f32
    pub let rimEdgeFalloff: f32
    pub let rimTailStrength: f32
    pub let rimTailFalloff: f32
    pub let rimBackdropGain: f32
    pub let outlineStrength: f32
    pub let outlineReach: f32

    /// Exact AemiFX native clear glass preset (measured on iOS/macOS 26–27 Liquid Glass clear).
    pub fun nativeClear() -> ClearGlassStyle {
        ClearGlassStyle(
            blurRadius: 2.0, rimDepth: 42.0, rimHeight: 18.0,
            lift: 0.1255, liftFalloff: 0.83,
            rimEdgeStrength: 0.365, rimEdgeFalloff: 0.85,
            rimTailStrength: 0.142, rimTailFalloff: 2.6, rimBackdropGain: 1.43,
            outlineStrength: 0.3785, outlineReach: 1.1
        )
    }

    /// Rich frosted Liquid Glass preset with stronger interior diffusion and luminous specular rim.
    pub fun liquidRegular() -> ClearGlassStyle {
        ClearGlassStyle(
            blurRadius: 10.0, rimDepth: 28.0, rimHeight: 16.0,
            lift: 0.19, liftFalloff: 0.65,
            rimEdgeStrength: 0.42, rimEdgeFalloff: 1.1,
            rimTailStrength: 0.18, rimTailFalloff: 3.4, rimBackdropGain: 1.20,
            outlineStrength: 0.32, outlineReach: 1.2
        )
    }

    /// Exact circular-arc inward backdrop refraction pull at `depth` points inside the edge:
    /// `rimDepth * (1 - sqrt(t * (2 - t)))` where `t = clamp(depth / rimHeight, 0, 1)`.
    pub fun rimPull(self, depth: f32) -> f32 {
        if self.rimDepth <= 0.0 || self.rimHeight <= 0.001 || depth >= self.rimHeight { return 0.0 }
        let t: f32 = FloatMath.clamp(depth / self.rimHeight, lower: 0.0, upper: 1.0)
        self.rimDepth * (1.0 - FloatMath.sqrt(t * (2.0 - t)))
    }

    /// Fast smooth exponential falloff helper `exp(-x)` for optical lighting envelopes.
    private fun expDecay(_ x: f32) -> f32 {
        let a: f32 = FloatMath.clamp(FloatMath.sanitize(x, fallback: 0.0), lower: 0.0, upper: 14.0)
        let s: f32 = 1.0 + a * 0.125
        let s2: f32 = s * s
        let s4: f32 = s2 * s2
        1.0 / (s4 * s4)
    }

    /// Directional rim specular light at `depth` points inside the edge for outward normal `normalY` and backdrop `luma`.
    pub fun rimLight(self, depth: f32, normalY: f32, backdropLuma: f32) -> f32 {
        if self.rimEdgeStrength <= 0.0 && self.rimTailStrength <= 0.0 { return 0.0 }
        let ny: f32 = FloatMath.clamp(FloatMath.abs(normalY), lower: 0.0, upper: 1.0)
        let ny2: f32 = ny * ny
        let edgeDir: f32 = 0.25 + 0.75 * ny * FloatMath.sqrt(ny)
        let tailDir: f32 = ny2 * ny2 * ny2
        let edgePart: f32 = self.rimEdgeStrength * ClearGlassStyle.expDecay(depth / FloatMath.max(self.rimEdgeFalloff, 0.01)) * edgeDir
        let tailPart: f32 = self.rimTailStrength * ClearGlassStyle.expDecay(depth / FloatMath.max(self.rimTailFalloff, 0.01)) * tailDir
        (edgePart + tailPart) * (1.0 + self.rimBackdropGain * FloatMath.clamp(backdropLuma, lower: 0.0, upper: 1.0))
    }
}

/// Declarative component surface material style usable across CPU (`Framebuffer` / `CPUWindow`) & GPU views.
///
/// Kinds: `0 = none`, `1 = ultraThin`, `2 = thin`, `3 = regular`, `4 = thick`, `5 = ultraThick`,
/// `6 = clearGlass (AemiFX)`, `7 = liquidGlass`, `8 = frosted`, `9 = acrylic`.
pub struct SurfaceMaterial {
    pub let kind: u32
    pub let tintRGBA: u32
    pub let borderRGBA: u32
    pub let blurRadius: f32
    pub let saturation: f32
    pub let rimDepth: f32
    pub let rimHeight: f32
    pub let rimLightStrength: f32
    pub let veilLift: f32
    pub let outlineStrength: f32

    /// Ultra-thin translucent material (lightest diffusion, high backdrop clarity).
    pub fun ultraThin(tintRGBA: u32 = 0x1E22_2E48) -> SurfaceMaterial {
        SurfaceMaterial(kind: 1, tintRGBA: tintRGBA, borderRGBA: 0xFFFF_FF30, blurRadius: 8.0, saturation: 1.25, rimDepth: 0.0, rimHeight: 1.0, rimLightStrength: 0.14, veilLift: 0.06, outlineStrength: 0.18)
    }

    /// Thin translucent material (popover / floating HUD weight).
    pub fun thin(tintRGBA: u32 = 0x1B1F_2A72) -> SurfaceMaterial {
        SurfaceMaterial(kind: 2, tintRGBA: tintRGBA, borderRGBA: 0xFFFF_FF34, blurRadius: 12.0, saturation: 1.30, rimDepth: 0.0, rimHeight: 1.0, rimLightStrength: 0.16, veilLift: 0.08, outlineStrength: 0.22)
    }

    /// Regular system material (standard card / sidebar frosted depth).
    pub fun regular(tintRGBA: u32 = 0x191D_279C) -> SurfaceMaterial {
        SurfaceMaterial(kind: 3, tintRGBA: tintRGBA, borderRGBA: 0xFFFF_FF38, blurRadius: 16.0, saturation: 1.35, rimDepth: 0.0, rimHeight: 1.0, rimLightStrength: 0.14, veilLift: 0.10, outlineStrength: 0.25)
    }

    /// Thick translucent material (elevated chrome / inspector panels).
    pub fun thick(tintRGBA: u32 = 0x171B_24C2) -> SurfaceMaterial {
        SurfaceMaterial(kind: 4, tintRGBA: tintRGBA, borderRGBA: 0xFFFF_FF3C, blurRadius: 20.0, saturation: 1.25, rimDepth: 0.0, rimHeight: 1.0, rimLightStrength: 0.12, veilLift: 0.11, outlineStrength: 0.26)
    }

    /// Ultra-thick translucent material (near-opaque soft backdrop tint).
    pub fun ultraThick(tintRGBA: u32 = 0x1518_21DF) -> SurfaceMaterial {
        SurfaceMaterial(kind: 5, tintRGBA: tintRGBA, borderRGBA: 0xFFFF_FF40, blurRadius: 24.0, saturation: 1.15, rimDepth: 0.0, rimHeight: 1.0, rimLightStrength: 0.10, veilLift: 0.12, outlineStrength: 0.28)
    }

    /// AemiFX `ClearGlass` optical material (sharp core, circular-arc rim refraction pull, directional specular rim).
    pub fun clearGlass(tintRGBA: u32 = 0xFFFF_FF14) -> SurfaceMaterial {
        SurfaceMaterial(kind: 6, tintRGBA: tintRGBA, borderRGBA: 0xFFFF_FF58, blurRadius: 2.0, saturation: 1.20, rimDepth: 36.0, rimHeight: 18.0, rimLightStrength: 0.365, veilLift: 0.11, outlineStrength: 0.36)
    }

    /// AemiFX / macOS 26 `LiquidGlass` optical lens material (refraction + medium diffusion + crisp rim light).
    pub fun liquidGlass(clear: bool = false, tintRGBA: u32 = 0xD8EA_FF26) -> SurfaceMaterial {
        clear
            ? SurfaceMaterial.clearGlass(tintRGBA: tintRGBA)
            : SurfaceMaterial(kind: 7, tintRGBA: tintRGBA, borderRGBA: 0xFFFF_FF64, blurRadius: 9.0, saturation: 1.45, rimDepth: 28.0, rimHeight: 16.0, rimLightStrength: 0.42, veilLift: 0.16, outlineStrength: 0.32)
    }

    /// Wide frosted glass material (high-radius blur, neutral milk veil, subtle highlight rim).
    pub fun frosted(blurRadius: f32 = 18.0, tintRGBA: u32 = 0xF0F4_FF2E) -> SurfaceMaterial {
        SurfaceMaterial(kind: 8, tintRGBA: tintRGBA, borderRGBA: 0xFFFF_FF4A, blurRadius: FloatMath.clamp(blurRadius, lower: 2.0, upper: 48.0), saturation: 1.30, rimDepth: 6.0, rimHeight: 10.0, rimLightStrength: 0.22, veilLift: 0.15, outlineStrength: 0.24)
    }

    /// Saturated acrylic material (rich vibrancy boost + soft tint + crisp edge highlight).
    pub fun acrylic(tintRGBA: u32 = 0x1E26_3C88) -> SurfaceMaterial {
        SurfaceMaterial(kind: 9, tintRGBA: tintRGBA, borderRGBA: 0xFFFF_FF42, blurRadius: 16.0, saturation: 1.65, rimDepth: 0.0, rimHeight: 1.0, rimLightStrength: 0.18, veilLift: 0.09, outlineStrength: 0.24)
    }
}

suite "Sunset & AemiFX Window & Component Material Optical Math" {
    test "verifies adaptive capture scale, circular-arc rim pull, rim light, and material presets" {
        let s4: f32 = BlurRecipe.adaptiveCaptureScale(radius: 4.0)
        let s30: f32 = BlurRecipe.adaptiveCaptureScale(radius: 30.0)
        let cg: ClearGlassStyle = ClearGlassStyle.nativeClear()
        let p0: f32 = cg.rimPull(depth: 0.0)
        let pMid: f32 = cg.rimPull(depth: 5.0)
        let pFar: f32 = cg.rimPull(depth: 25.0)
        let lTop: f32 = cg.rimLight(depth: 0.0, normalY: 1.0, backdropLuma: 0.5)
        let lSide: f32 = cg.rimLight(depth: 0.0, normalY: 0.0, backdropLuma: 0.5)
        let ws: WindowStyle = WindowStyle.liquidGlass(clear: true)
        let sm: SurfaceMaterial = SurfaceMaterial.clearGlass()
        FloatMath.abs(s4 - 1.0) < 0.001 && FloatMath.abs(s30 - 0.1333) < 0.005
            && FloatMath.abs(p0 - 42.0) < 0.01 && pMid > 5.0 && pMid < 25.0 && pFar == 0.0
            && lTop > lSide * 2.0 && !ws.isOpaque() && sm.rimDepth > 20.0
    }
}
