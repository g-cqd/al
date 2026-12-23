/// Declarative Component Surface Material Styles (`al.std.graphics.render.material`) —
/// primary type `SurfaceMaterial` usable across CPU (`CPUMaterialRenderer`) and GPU (`View.material`) views.
///
/// ```al
/// let sm = SurfaceMaterial.clearGlass()
/// let ws = WindowStyle.liquidGlass(clear: true)
/// sm.blurRadius > 0.0 && ws.clearGlass
/// ```
proven mod al.std.graphics.render.material

use al.std.graphics.render.glass_style
use al.std.graphics.render.window_style
use al.std.math.float_math

/// Declarative component surface material style usable across CPU (`Framebuffer` / `CPUWindow`) & GPU views.
///
/// Kinds: `0 = none`, `1 = ultraThin`, `2 = thin`, `3 = regular`, `4 = thick`, `5 = ultraThick`,
/// `6 = clearGlass`, `7 = liquidGlass`, `8 = frosted`, `9 = acrylic`.
pub struct SurfaceMaterial: Sendable {
    /// Material preset discriminator (`0..9`).
    pub let kind: u32
    /// Packed RGBA8 tint color composited atop the blurred backdrop.
    pub let tintRGBA: u32
    /// Packed RGBA8 hairline border color around the material surface.
    pub let borderRGBA: u32
    /// Backdrop blur radius in logical points.
    pub let blurRadius: f32
    /// Backdrop color saturation boost multiplier.
    pub let saturation: f32
    /// Maximum inward rim refraction pull in points (`0` for non-refractive materials).
    pub let rimDepth: f32
    /// Rim refraction band thickness in logical points.
    pub let rimHeight: f32
    /// Specular edge highlight intensity along the rim.
    pub let rimLightStrength: f32
    /// Neutral frosted veil lift blended over the backdrop.
    pub let veilLift: f32
    /// Outer anti-aliased hairline outline opacity strength.
    pub let outlineStrength: f32

    invariant { self.kind <= 9 }

    /// Ultra-thin translucent material (lightest diffusion, high backdrop clarity).
    pub static fun ultraThin(tintRGBA: u32 = 0x1E22_2E48) -> SurfaceMaterial {
        SurfaceMaterial(kind: 1, tintRGBA: tintRGBA, borderRGBA: 0xFFFF_FF30, blurRadius: 8.0, saturation: 1.25, rimDepth: 0.0, rimHeight: 1.0, rimLightStrength: 0.14, veilLift: 0.06, outlineStrength: 0.18)
    }

    /// Thin translucent material (popover / floating HUD weight).
    pub static fun thin(tintRGBA: u32 = 0x1B1F_2A72) -> SurfaceMaterial {
        SurfaceMaterial(kind: 2, tintRGBA: tintRGBA, borderRGBA: 0xFFFF_FF34, blurRadius: 12.0, saturation: 1.30, rimDepth: 0.0, rimHeight: 1.0, rimLightStrength: 0.16, veilLift: 0.08, outlineStrength: 0.22)
    }

    /// Regular system material (standard card / sidebar frosted depth).
    pub static fun regular(tintRGBA: u32 = 0x191D_279C) -> SurfaceMaterial {
        SurfaceMaterial(kind: 3, tintRGBA: tintRGBA, borderRGBA: 0xFFFF_FF38, blurRadius: 16.0, saturation: 1.35, rimDepth: 0.0, rimHeight: 1.0, rimLightStrength: 0.14, veilLift: 0.10, outlineStrength: 0.25)
    }

    /// Thick translucent material (elevated chrome / inspector panels).
    pub static fun thick(tintRGBA: u32 = 0x171B_24C2) -> SurfaceMaterial {
        SurfaceMaterial(kind: 4, tintRGBA: tintRGBA, borderRGBA: 0xFFFF_FF3C, blurRadius: 20.0, saturation: 1.25, rimDepth: 0.0, rimHeight: 1.0, rimLightStrength: 0.12, veilLift: 0.11, outlineStrength: 0.26)
    }

    /// Ultra-thick translucent material (near-opaque soft backdrop tint).
    pub static fun ultraThick(tintRGBA: u32 = 0x1518_21DF) -> SurfaceMaterial {
        SurfaceMaterial(kind: 5, tintRGBA: tintRGBA, borderRGBA: 0xFFFF_FF40, blurRadius: 24.0, saturation: 1.15, rimDepth: 0.0, rimHeight: 1.0, rimLightStrength: 0.10, veilLift: 0.12, outlineStrength: 0.28)
    }

    /// Optical `ClearGlass` material (sharp core, circular-arc rim refraction pull, directional specular rim).
    pub static fun clearGlass(tintRGBA: u32 = 0xFFFF_FF14) -> SurfaceMaterial {
        SurfaceMaterial(kind: 6, tintRGBA: tintRGBA, borderRGBA: 0xFFFF_FF58, blurRadius: 2.0, saturation: 1.20, rimDepth: 36.0, rimHeight: 18.0, rimLightStrength: 0.365, veilLift: 0.11, outlineStrength: 0.36)
    }

    /// macOS 26 `LiquidGlass` optical lens material (refraction + medium diffusion + crisp rim light).
    pub static fun liquidGlass(clear: bool = false, tintRGBA: u32 = 0xD8EA_FF26) -> SurfaceMaterial {
        clear
        ? SurfaceMaterial.clearGlass(tintRGBA: tintRGBA)
        : SurfaceMaterial(kind: 7, tintRGBA: tintRGBA, borderRGBA: 0xFFFF_FF64, blurRadius: 9.0, saturation: 1.45, rimDepth: 28.0, rimHeight: 16.0, rimLightStrength: 0.42, veilLift: 0.16, outlineStrength: 0.32)
    }

    /// Wide frosted glass material (high-radius blur, neutral milk veil, subtle highlight rim).
    pub static fun frosted(blurRadius: f32 = 18.0, tintRGBA: u32 = 0xF0F4_FF2E) -> SurfaceMaterial {
        SurfaceMaterial(kind: 8, tintRGBA: tintRGBA, borderRGBA: 0xFFFF_FF4A, blurRadius: FloatMath.clamp(FloatMath.sanitize(blurRadius, fallback: 18.0), lower: 2.0, upper: 48.0), saturation: 1.30, rimDepth: 6.0, rimHeight: 10.0, rimLightStrength: 0.22, veilLift: 0.15, outlineStrength: 0.24)
    }

    /// Saturated acrylic material (rich vibrancy boost + soft tint + crisp edge highlight).
    pub static fun acrylic(tintRGBA: u32 = 0x1E26_3C88) -> SurfaceMaterial {
        SurfaceMaterial(kind: 9, tintRGBA: tintRGBA, borderRGBA: 0xFFFF_FF42, blurRadius: 16.0, saturation: 1.65, rimDepth: 0.0, rimHeight: 1.0, rimLightStrength: 0.18, veilLift: 0.09, outlineStrength: 0.24)
    }
}

suite "Window & Component Material Optical Math" {
    test "verifies adaptive capture scale, circular-arc rim pull, rim light, and material presets" {
        let s4: f32 = BlurRecipe.adaptiveCaptureScale(radius: 4.0)
        let s30: f32 = BlurRecipe.adaptiveCaptureScale(radius: 30.0)
        let cg = ClearGlassStyle.nativeClear()
        let p0: f32 = cg.rimPull(depth: 0.0)
        let pMid: f32 = cg.rimPull(depth: 5.0)
        let pFar: f32 = cg.rimPull(depth: 25.0)
        let lTop: f32 = cg.rimLight(depth: 0.0, normalY: 1.0, backdropLuma: 0.5)
        let lSide: f32 = cg.rimLight(depth: 0.0, normalY: 0.0, backdropLuma: 0.5)
        let ws = WindowStyle.liquidGlass(clear: true)
        let sm = SurfaceMaterial.clearGlass()
        expect(FloatMath.abs(s4 - 1.0) < 0.001)
        expect(FloatMath.abs(s30 - 0.1333) < 0.005)
        expect(FloatMath.abs(p0 - 42.0) < 0.01)
        expect(pMid > 5.0)
        expect(pMid < 25.0)
        expect(pFar == 0.0)
        expect(lTop > lSide * 2.0)
        expect(!ws.isOpaque())
        expect(sm.rimDepth > 20.0)
    }
}
