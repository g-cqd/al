/// 2-Pass Metal Kawase Dual-Filter Backdrop Blur & Liquid Glass Rim Refraction Pipeline
/// (`al.std.graphics.render.metal_glass`) — primary types `GlassParams` and `MetalGlassPipeline`.
///
/// Provides RUP-certified parameter clamping, half-resolution downsample dimension proofs
/// (`>= 1` for all positive viewports), compute threadgroup grid sizing, 64-byte uniform packing,
/// and complete Apple Metal Shading Language (MSL 3.0) compute & fragment shaders:
/// - `kawaseDownsampleMsl()`: 5-tap half-res dual-filter Kawase downsample compute kernel.
/// - `kawaseUpsampleMsl()`: 8-tap dual-filter Kawase upsample compute kernel.
/// - `liquidGlassFragmentMsl()`: BloodKit + macOS 26 Liquid Glass SDF normal-gradient rim lens
///   refraction (`bend = pow(saturate(1.0 + d / 20.0), 2.5)`), directional top-left specular rim,
///   and 1-op screen-space dithering (`(hash(px) - 0.5) / 255.0`).
///
/// ```al
/// let dims: (u32, u32) = MetalGlassPipeline.computeDownsampleDims(width: 1920, height: 1080)
/// let g: GlassParams = GlassParams.clear(scale: 2.0)
/// dims.0 == 960 && dims.1 == 540 && g.blurRadiusPx <= 64.0
/// ```
proven mod al.std.graphics.render.metal_glass

use al.std.math.float_math

/// Sanitized optical parameters for the 2-pass Kawase + Liquid Glass Metal shader pipeline.
pub struct GlassParams: Sendable {
    /// Backdrop blur radius in logical points (`[0.0, 64.0]`).
    pub let blurRadiusPx: f32
    /// Rim lens refraction displacement strength in physical pixels (`[0.0, 48.0]`).
    pub let refractStrength: f32
    /// Directional top-left specular rim intensity multiplier (`[0.0, 2.0]`).
    pub let rimIntensity: f32
    /// Glass interior tint color packed as `0xRRGGBBAA`.
    pub let tintRgba: u32
    /// Screen-space dither amplitude in 8-bit LSB units (`[0.0, 4.0]`, default `1.0`).
    pub let ditherAmp: f32
    /// Display backing scale factor (`[1.0, 4.0]`).
    pub let scale: f32

    /// Constructs sanitized, range-clamped `GlassParams` (`no_alloc`, `no_recursion`).
    pub static fun make(
        blurRadiusPx: f32,
        refractStrength: f32,
        rimIntensity: f32,
        tintRgba: u32,
        ditherAmp: f32 = 1.0,
        scale: f32 = 2.0
    ) -> GlassParams
    spec { effects no_alloc, no_recursion } {
        GlassParams(
            blurRadiusPx: MetalGlassPipeline.clampBlurRadius(blurRadiusPx),
            refractStrength: FloatMath.clamp(FloatMath.sanitize(refractStrength, fallback: 0.0), lower: 0.0, upper: 48.0),
            rimIntensity: FloatMath.clamp(FloatMath.sanitize(rimIntensity, fallback: 0.0), lower: 0.0, upper: 2.0),
            tintRgba: tintRgba,
            ditherAmp: FloatMath.clamp(FloatMath.sanitize(ditherAmp, fallback: 1.0), lower: 0.0, upper: 4.0),
            scale: FloatMath.clamp(FloatMath.sanitize(scale, fallback: 1.0), lower: 1.0, upper: 4.0)
        )
    }

    /// macOS 26 Clear Liquid Glass optical preset (crisp rim refraction, subtle light veil).
    pub static fun clear(scale: f32 = 2.0) -> GlassParams
    spec { effects no_alloc, no_recursion } {
        GlassParams.make(
            blurRadiusPx: 6.0,
            refractStrength: 18.0,
            rimIntensity: 0.85,
            tintRgba: 0xFFFF_FF20,
            ditherAmp: 1.0,
            scale: scale
        )
    }

    /// Frosted Liquid Glass optical preset (deeper Kawase diffusion, balanced specular edge).
    pub static fun frosted(scale: f32 = 2.0) -> GlassParams
    spec { effects no_alloc, no_recursion } {
        GlassParams.make(
            blurRadiusPx: 18.0,
            refractStrength: 12.0,
            rimIntensity: 0.65,
            tintRgba: 0xF5F7_FA38,
            ditherAmp: 1.0,
            scale: scale
        )
    }

    /// Packs `self` plus viewport/card geometry into a 16-float (`64`-byte) MSL `GlassUniforms` buffer.
    pub fun packUniforms(
        viewportW: f32, viewportH: f32,
        rectX: f32, rectY: f32, rectW: f32, rectH: f32,
        cornerRadius: f32,
        out: inout Span<f32>
    )
    spec {
        effects no_alloc, no_recursion
        requires out.count >= 16
    } {
        let r: f32 = (((self.tintRgba >> 24) & 0xFF) as f32) / 255.0
        let g: f32 = (((self.tintRgba >> 16) & 0xFF) as f32) / 255.0
        let b: f32 = (((self.tintRgba >> 8) & 0xFF) as f32) / 255.0
        let a: f32 = ((self.tintRgba & 0xFF) as f32) / 255.0
        out[0] = FloatMath.clamp(FloatMath.sanitize(viewportW, fallback: 1.0), lower: 1.0, upper: 16_384.0)
        out[1] = FloatMath.clamp(FloatMath.sanitize(viewportH, fallback: 1.0), lower: 1.0, upper: 16_384.0)
        out[2] = FloatMath.sanitize(rectX, fallback: 0.0)
        out[3] = FloatMath.sanitize(rectY, fallback: 0.0)
        out[4] = FloatMath.clamp(FloatMath.sanitize(rectW, fallback: 0.0), lower: 0.0, upper: 16_384.0)
        out[5] = FloatMath.clamp(FloatMath.sanitize(rectH, fallback: 0.0), lower: 0.0, upper: 16_384.0)
        out[6] = FloatMath.clamp(FloatMath.sanitize(cornerRadius, fallback: 0.0), lower: 0.0, upper: 4096.0)
        out[7] = self.blurRadiusPx
        out[8] = self.refractStrength
        out[9] = self.rimIntensity
        out[10] = self.ditherAmp
        out[11] = self.scale
        out[12] = r
        out[13] = g
        out[14] = b
        out[15] = a
    }
}

/// 2-pass Kawase Dual-Filter + Liquid Glass MSL 3.0 shader pipeline and RUP-verified geometry contracts.
pub struct MetalGlassPipeline: Sendable {
    /// Maximum supported backdrop blur radius in logical points (`64`).
    pub static let maxBlurRadiusPx: u32 = 64
    /// Maximum supported framebuffer dimension in physical pixels (`16_384`).
    pub static let maxTextureDim: u32 = 16_384
    /// Compute kernel threadgroup edge length (`16 x 16 = 256` threads/group).
    pub static let computeTileSize: u32 = 16
    /// Metal compute entry point for the 5-tap Kawase downsample pass.
    pub static let downsampleEntry: Str = "kawase_downsample"
    /// Metal compute entry point for the 8-tap Kawase upsample pass.
    pub static let upsampleEntry: Str = "kawase_upsample"
    /// Metal render vertex entry point for the Liquid Glass quad.
    pub static let vertexEntry: Str = "glass_vertex"
    /// Metal render fragment entry point for the Liquid Glass rim refraction shader.
    pub static let fragmentEntry: Str = "liquid_glass_fragment"

    /// Sanitizes and clamps a floating-point blur radius strictly into `[0.0, 64.0]`.
    pub static fun clampBlurRadius(_ radiusPx: f32) -> f32
    spec { effects no_alloc, no_recursion } {
        FloatMath.clamp(FloatMath.sanitize(radiusPx, fallback: 0.0), lower: 0.0, upper: 64.0)
    }

    /// RUP-certified integer blur-radius clamp strictly within `[0, 64]`.
    pub static fun clampBlurRadiusPx(_ radiusPx: u32) -> u32
    spec {
        effects no_alloc, no_recursion
        ensures result <= 64
    } {
        radiusPx > 64 ? 64 : radiusPx
    }

    /// Computes one half-resolution Kawase downsample dimension, proven `>= 1` and `<= dim`.
    pub static fun computeDownsampleDim(_ dim: u32) -> u32
    spec {
        effects no_alloc, no_recursion
        requires dim >= 1 && dim <= 16_384
        ensures result >= 1 && result <= dim
    } {
        let half: u32 = dim / 2
        half < 1 ? 1 : half
    }

    /// Computes half-resolution Kawase downsample dimensions `(w/2, h/2)`, proven `>= 1` for positive viewports.
    pub static fun computeDownsampleDims(width: u32, height: u32) -> (u32, u32)
    spec {
        effects no_alloc, no_recursion
        requires width >= 1 && width <= 16_384 && height >= 1 && height <= 16_384
        ensures result.0 >= 1 && result.0 <= width && result.1 >= 1 && result.1 <= height
    } {
        let dw: u32 = MetalGlassPipeline.computeDownsampleDim(width)
        let dh: u32 = MetalGlassPipeline.computeDownsampleDim(height)
        (dw, dh)
    }

    /// Computes the number of dual-filter Kawase pyramid levels (`1..4`) for a clamped blur radius.
    pub static fun kawasePassCount(blurRadiusPx: u32) -> u32
    spec {
        effects no_alloc, no_recursion
        requires blurRadiusPx <= 64
        ensures result >= 1 && result <= 4
    } {
        if blurRadiusPx <= 4 { return 1 }
        if blurRadiusPx <= 16 { return 2 }
        if blurRadiusPx <= 36 { return 3 }
        4
    }

    /// Computes the exact Metal compute threadgroup count `ceil(dim / tileSize)`, proven `>= 1`.
    pub static fun threadgroupCount(_ dim: u32, tileSize: u32 = 16) -> u32
    spec {
        effects no_alloc, no_recursion
        requires dim >= 1 && dim <= 16_384 && tileSize >= 1 && tileSize <= 64
        ensures result >= 1
    } {
        ((dim - 1) / tileSize) + 1
    }

    /// Returns the per-pass Kawase texel offset for a given logical `blurRadiusPx`, backing `scale`, and `passIndex`.
    pub static fun kawaseTexelOffset(blurRadiusPx: f32, scale: f32, passIndex: u32) -> f32
    spec { effects no_alloc, no_recursion } {
        let r: f32 = MetalGlassPipeline.clampBlurRadius(blurRadiusPx)
        let s: f32 = FloatMath.clamp(FloatMath.sanitize(scale, fallback: 1.0), lower: 1.0, upper: 4.0)
        let p: u32 = passIndex > 3 ? 3 : passIndex
        let base: f32 = (r * s) * 0.125 + 0.5
        FloatMath.clamp(base + (p as f32) * 0.5, lower: 0.5, upper: 12.0)
    }

    /// Returns Apple Metal MSL 3.0 source for the 5-tap half-res Dual-Filter Kawase downsample compute kernel.
    // style:ignore:next -- Metal Shading Language 3.0 compute shader source
    pub static fun kawaseDownsampleMsl() -> Str spec { effects no_alloc, no_recursion } {
        "#include <metal_stdlib>\nusing namespace metal;\nstruct KawaseParams { float2 invDstSize; float offset; float pad; };\nkernel void kawase_downsample(\n    texture2d<float, access::sample> src [[texture(0)]],\n    texture2d<float, access::write> dst [[texture(1)]],\n    constant KawaseParams& p [[buffer(0)]],\n    uint2 gid [[thread_position_in_grid]]) {\n    if (gid.x >= dst.get_width() || gid.y >= dst.get_height()) { return; }\n    constexpr sampler smp(coord::normalized, filter::linear, address::clamp_to_edge);\n    float2 uv = (float2(gid) + 0.5f) * p.invDstSize;\n    float2 hp = 0.5f * p.invDstSize * max(p.offset, 0.5f);\n    float4 acc = src.sample(smp, uv) * 4.0f;\n    acc += src.sample(smp, uv + float2(-hp.x, -hp.y));\n    acc += src.sample(smp, uv + float2( hp.x, -hp.y));\n    acc += src.sample(smp, uv + float2(-hp.x,  hp.y));\n    acc += src.sample(smp, uv + float2( hp.x,  hp.y));\n    dst.write(acc * 0.125f, gid);\n}\n"
    }

    /// Returns Apple Metal MSL 3.0 source for the 8-tap Dual-Filter Kawase upsample compute kernel.
    // style:ignore:next -- Metal Shading Language 3.0 compute shader source
    pub static fun kawaseUpsampleMsl() -> Str spec { effects no_alloc, no_recursion } {
        "#include <metal_stdlib>\nusing namespace metal;\nstruct KawaseParams { float2 invDstSize; float offset; float pad; };\nkernel void kawase_upsample(\n    texture2d<float, access::sample> src [[texture(0)]],\n    texture2d<float, access::write> dst [[texture(1)]],\n    constant KawaseParams& p [[buffer(0)]],\n    uint2 gid [[thread_position_in_grid]]) {\n    if (gid.x >= dst.get_width() || gid.y >= dst.get_height()) { return; }\n    constexpr sampler smp(coord::normalized, filter::linear, address::clamp_to_edge);\n    float2 uv = (float2(gid) + 0.5f) * p.invDstSize;\n    float2 hp = p.invDstSize * max(p.offset, 0.5f);\n    float4 acc = src.sample(smp, uv + float2(-hp.x * 2.0f, 0.0f));\n    acc += src.sample(smp, uv + float2( hp.x * 2.0f, 0.0f));\n    acc += src.sample(smp, uv + float2(0.0f, -hp.y * 2.0f));\n    acc += src.sample(smp, uv + float2(0.0f,  hp.y * 2.0f));\n    acc += src.sample(smp, uv + float2(-hp.x, -hp.y)) * 2.0f;\n    acc += src.sample(smp, uv + float2( hp.x, -hp.y)) * 2.0f;\n    acc += src.sample(smp, uv + float2(-hp.x,  hp.y)) * 2.0f;\n    acc += src.sample(smp, uv + float2( hp.x,  hp.y)) * 2.0f;\n    dst.write(acc * (1.0f / 12.0f), gid);\n}\n"
    }

    /// Returns Apple Metal MSL 3.0 source for the Liquid Glass SDF rim-refraction, specular-rim, and dithered fragment shader.
    // style:ignore:next -- Metal Shading Language 3.0 render shader source
    pub static fun liquidGlassFragmentMsl() -> Str spec { effects no_alloc, no_recursion } {
        "#include <metal_stdlib>\nusing namespace metal;\nstruct GlassUniforms { float2 viewportSize; float2 rectOrigin; float2 rectSize; float cornerRadius; float blurRadiusPx; float refractStrength; float rimIntensity; float ditherAmp; float scale; float4 tintRgba; };\nstruct GlassVOut { float4 position [[position]]; float2 px; };\nstatic float glass_sd_round_rect(float2 p, float2 halfSize, float r) {\n    float cr = clamp(r, 0.0f, min(halfSize.x, halfSize.y));\n    float2 q = abs(p) - halfSize + cr;\n    return length(max(q, float2(0.0f))) + min(max(q.x, q.y), 0.0f) - cr;\n}\nstatic float2 glass_sd_normal(float2 p, float2 halfSize, float r) {\n    const float eps = 0.5f;\n    float dx = glass_sd_round_rect(p + float2(eps, 0.0f), halfSize, r) - glass_sd_round_rect(p - float2(eps, 0.0f), halfSize, r);\n    float dy = glass_sd_round_rect(p + float2(0.0f, eps), halfSize, r) - glass_sd_round_rect(p - float2(0.0f, eps), halfSize, r);\n    float2 g = float2(dx, dy);\n    float len = length(g);\n    return len > 1e-5f ? (g / len) : float2(0.0f, -1.0f);\n}\nstatic float glass_dither(float2 px, float amp) {\n    float h = fract(sin(dot(px, float2(12.9898f, 78.233f))) * 43758.5453f);\n    return ((h - 0.5f) / 255.0f) * amp;\n}\nvertex GlassVOut glass_vertex(uint vid [[vertex_id]], constant GlassUniforms& u [[buffer(0)]]) {\n    uint corner = vid < 3u ? vid : (vid == 3u ? 2u : (vid == 4u ? 1u : 3u));\n    float2 lo = u.rectOrigin * u.scale - float2(1.0f);\n    float2 hi = (u.rectOrigin + u.rectSize) * u.scale + float2(1.0f);\n    float2 p = mix(lo, hi, float2(float(corner & 1u), float(corner >> 1u)));\n    GlassVOut o;\n    o.position = float4((p / max(u.viewportSize, float2(1.0f))) * float2(2.0f, -2.0f) + float2(-1.0f, 1.0f), 0.0f, 1.0f);\n    o.px = p;\n    return o;\n}\nfragment float4 liquid_glass_fragment(GlassVOut in [[stage_in]], constant GlassUniforms& u [[buffer(0)]], texture2d<float, access::sample> backdrop [[texture(0)]]) {\n    float2 halfSize = max(u.rectSize * u.scale * 0.5f, float2(0.5f));\n    float2 center = u.rectOrigin * u.scale + halfSize;\n    float2 local = in.px - center;\n    float r = u.cornerRadius * u.scale;\n    float d = glass_sd_round_rect(local, halfSize, r);\n    float cov = saturate(0.5f - d);\n    if (cov <= 0.001f) { discard_fragment(); }\n    float2 n = glass_sd_normal(local, halfSize, r);\n    float bend = pow(saturate(1.0f + d / 20.0f), 2.5f);\n    float2 invVp = 1.0f / max(u.viewportSize, float2(1.0f));\n    float2 uv = clamp((in.px - n * (bend * u.refractStrength)) * invVp, float2(0.001f), float2(0.999f));\n    constexpr sampler smp(coord::normalized, filter::linear, address::clamp_to_edge);\n    float3 bg = backdrop.sample(smp, uv).rgb;\n    float luma = dot(bg, float3(0.2126f, 0.7152f, 0.0722f));\n    float2 lightDir = normalize(float2(-0.6f, -0.8f));\n    float rimDot = saturate(dot(n, lightDir) * 0.65f + 0.35f);\n    float edgeBand = exp(-max(-d, 0.0f) / max(1.25f * u.scale, 1.0f));\n    float tailBand = exp(-max(-d, 0.0f) / max(6.0f * u.scale, 1.0f));\n    float spec = (edgeBand * 0.55f + tailBand * 0.22f) * rimDot * u.rimIntensity * (0.75f + 0.5f * luma);\n    float3 rgb = mix(bg, u.tintRgba.rgb, u.tintRgba.a) + float3(spec);\n    rgb = saturate(rgb + float3(glass_dither(floor(in.px), u.ditherAmp)));\n    return float4(rgb * cov, cov);\n}\n"
    }
}

suite "al.std.graphics.render.metal_glass Kawase dual-filter and Liquid Glass MSL contracts" {
    test "computeDownsampleDims, clampBlurRadiusPx, kawasePassCount, and threadgroupCount" {
        let d1: (u32, u32) = MetalGlassPipeline.computeDownsampleDims(width: 1, height: 1)
        let d2: (u32, u32) = MetalGlassPipeline.computeDownsampleDims(width: 1920, height: 1080)
        let d3: (u32, u32) = MetalGlassPipeline.computeDownsampleDims(width: 3, height: 5)
        expect(d1.0 == 1 && d1.1 == 1)
        expect(d2.0 == 960 && d2.1 == 540)
        expect(d3.0 == 1 && d3.1 == 2)
        expect(MetalGlassPipeline.clampBlurRadiusPx(0) == 0)
        expect(MetalGlassPipeline.clampBlurRadiusPx(250) == 64)
        expect(MetalGlassPipeline.kawasePassCount(blurRadiusPx: 4) == 1)
        expect(MetalGlassPipeline.kawasePassCount(blurRadiusPx: 16) == 2)
        expect(MetalGlassPipeline.kawasePassCount(blurRadiusPx: 36) == 3)
        expect(MetalGlassPipeline.kawasePassCount(blurRadiusPx: 64) == 4)
        expect(MetalGlassPipeline.threadgroupCount(1920, tileSize: 16) == 120)
        expect(MetalGlassPipeline.threadgroupCount(1, tileSize: 16) == 1)
    }

    test "GlassParams presets sanitize inputs and pack 16-float uniform buffer" {
        let clearG: GlassParams = GlassParams.clear(scale: 2.0)
        let badG: GlassParams = GlassParams.make(blurRadiusPx: 999.0, refractStrength: -5.0, rimIntensity: 9.0, tintRgba: 0x8040_20FF, ditherAmp: -2.0, scale: 0.2)
        expect(clearG.blurRadiusPx == 6.0 && clearG.scale == 2.0)
        expect(badG.blurRadiusPx == 64.0 && badG.refractStrength == 0.0 && badG.rimIntensity == 2.0 && badG.ditherAmp == 0.0 && badG.scale == 1.0)
        var uni = Span<f32>(stack: 16)
        clearG.packUniforms(viewportW: 1920.0, viewportH: 1080.0, rectX: 100.0, rectY: 200.0, rectW: 320.0, rectH: 180.0, cornerRadius: 24.0, &uni)
        expect(uni[0] == 1920.0 && uni[1] == 1080.0 && uni[6] == 24.0 && uni[7] == 6.0 && uni[11] == 2.0)
        expect(MetalGlassPipeline.kawaseDownsampleMsl().count > 200)
        expect(MetalGlassPipeline.kawaseUpsampleMsl().count > 200)
        expect(MetalGlassPipeline.liquidGlassFragmentMsl().count > 500)
    }
}
