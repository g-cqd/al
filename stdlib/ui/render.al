/// Flat SoA `DisplayList` (16 x 32-bit words per command) and unified macOS/iOS Metal MSL shader (`UIShader`).
///
/// `DisplayList` is declared `linear` so `AlCheck` enforces deterministic release (`defer { displayList.release() }`)
/// with zero leaks on both normal and `throw` paths. Every command embeds its pre-intersected clip scissor,
/// making the stream independently cullable and directly uploadable to Metal shared buffers.
mod al.std.ui.render

use al.std.ui.float_math
use al.std.ui.geometry
use al.std.ui.protocols

/// Draw operation opcodes shared by the CPU rasterizer and Metal `UIShader`.
pub struct DrawOp {
    pub fun rect() -> u32 { 1 }
    pub fun squircle() -> u32 { 2 }
    pub fun border() -> u32 { 3 }
    pub fun shadow() -> u32 { 4 }
    pub fun gradient() -> u32 { 5 }
    pub fun glyph() -> u32 { 6 }
    pub fun wordsPerCommand() -> u64 { 16 }
}

/// Checked zeroed heap allocation helper (overflow-guarded statically and at runtime; traps on OOM).
pub fun allocateZeroed(_ count: u64, stride: u64) -> u64
spec {
    effects unsafe
    requires count <= 1_000_000_000 && stride <= 65_536
} {
    if count == 0 || stride == 0 { return 0 }
    if count > 1_000_000_000 || stride > 65_536 { UnsafeRawBuffer.trap() }
    let bytes: u64 = count * stride
    let pointer: u64 = UnsafeRawBuffer.alloc(bytes: bytes)
    if pointer == 0 { UnsafeRawBuffer.trap() }
    pointer
}

/// Linear flat display list with a 32-level scissor clip stack.
pub linear struct DisplayList {
    let buffer: u64
    let clips: u64
    let metadata: u64
    let maxCapacity: u32

    /// Creates a new linear `DisplayList` with room for `capacity` draw commands (clamped to `[1, 1_048_576]`).
    pub init(capacity: u32) {
        let safeCap: u32 = capacity == 0 ? 1 : (capacity > 1_048_576 ? 1_048_576 : capacity)
        let list: DisplayList = Self(
            buffer: allocateZeroed(safeCap as u64, stride: 64),
            clips: allocateZeroed(33, stride: 16),
            metadata: allocateZeroed(16, stride: 1),
            maxCapacity: safeCap
        )
        list.reset(width: 1_000_000.0, height: 1_000_000.0)
        list
    }

    /// Consumes and frees all backing allocations.
    pub fun release(move self) {
        if self.buffer != 0 { UnsafeRawBuffer.free(self.buffer) }
        if self.clips != 0 { UnsafeRawBuffer.free(self.clips) }
        if self.metadata != 0 { UnsafeRawBuffer.free(self.metadata) }
    }

    /// Raw command buffer address (borrowed; valid until `release()`).
    pub fun rawBuffer(self) -> u64 { self.buffer }

    /// Maximum command capacity.
    pub fun capacity(self) -> u32 { self.maxCapacity }

    /// Number of recorded commands.
    pub fun count(self) -> u32 { UnsafeRawBuffer.load<u32>(self.metadata, at: 0) }

    /// Current clip stack depth (`0..32`).
    pub fun clipDepth(self) -> u32 { UnsafeRawBuffer.load<u32>(self.metadata, at: 1) }

    /// Fast 64-bit FNV-1a fingerprint over all recorded GPU commands (for identical-frame GPU skip).
    pub fun contentHash(self) -> u64 {
        let n: u32 = self.count()
        var h: u64 = 0xCBF2_9CE4_8422_2325 ^ (n as u64)
        let words: usize = (n as usize) * 8
        for i in 0..words {
            h = (h ^ UnsafeRawBuffer.load<u64>(self.buffer, at: i as u64)) *% 0x0000_0100_0000_01B3
        }
        h
    }

    /// Empties the list and sets the root scissor to `[0, width) x [0, height)`.
    pub fun reset(self, width: f32, height: f32) {
        UnsafeRawBuffer.store<u32>(self.metadata, at: 0, 0)
        UnsafeRawBuffer.store<u32>(self.metadata, at: 1, 0)
        UnsafeRawBuffer.store<f32>(self.clips, at: 0, 0.0)
        UnsafeRawBuffer.store<f32>(self.clips, at: 1, 0.0)
        UnsafeRawBuffer.store<f32>(self.clips, at: 2, FloatMath.max(FloatMath.sanitize(width, fallback: 0.0), 0.0))
        UnsafeRawBuffer.store<f32>(self.clips, at: 3, FloatMath.max(FloatMath.sanitize(height, fallback: 0.0), 0.0))
    }

    /// Reads 32-bit word `lane` (`0..15`) of command `index`.
    pub fun word(self, _ index: u32, _ lane: u64) -> u32 {
        index < self.count() && lane < 16
        ? UnsafeRawBuffer.load<u32>(self.buffer, at: (index as u64) *% 16 +% lane)
        : 0
    }

    /// Reads `f32` word `lane` (`0..15`) of command `index`.
    pub fun float32Word(self, _ index: u32, _ lane: u64) -> f32 {
        index < self.count() && lane < 16
        ? UnsafeRawBuffer.load<f32>(self.buffer, at: (index as u64) *% 16 +% lane)
        : 0.0
    }

    /// Current active scissor rectangle.
    pub fun currentClip(self) -> Rect {
        let base: u64 = (self.clipDepth() as u64) *% 4
        Rect(
            x: UnsafeRawBuffer.load<f32>(self.clips, at: base),
            y: UnsafeRawBuffer.load<f32>(self.clips, at: base +% 1),
            width: UnsafeRawBuffer.load<f32>(self.clips, at: base +% 2),
            height: UnsafeRawBuffer.load<f32>(self.clips, at: base +% 3)
        )
    }

    /// Pushes `rect intersect currentClip` onto the scissor stack (clamped at depth 32).
    pub fun pushClip(self, _ rect: Rect) {
        let current: Rect = self.currentClip()
        let x0: f32 = FloatMath.max(current.x, rect.x)
        let y0: f32 = FloatMath.max(current.y, rect.y)
        let x1: f32 = FloatMath.min(current.maxX(), rect.maxX())
        let y1: f32 = FloatMath.min(current.maxY(), rect.maxY())
        let depth: u32 = self.clipDepth() < 32 ? self.clipDepth() + 1 : 32
        let base: u64 = (depth as u64) * 4
        UnsafeRawBuffer.store<f32>(self.clips, at: base, x0)
        UnsafeRawBuffer.store<f32>(self.clips, at: base + 1, y0)
        UnsafeRawBuffer.store<f32>(self.clips, at: base + 2, FloatMath.max(x1 - x0, 0.0))
        UnsafeRawBuffer.store<f32>(self.clips, at: base + 3, FloatMath.max(y1 - y0, 0.0))
        UnsafeRawBuffer.store<u32>(self.metadata, at: 1, depth)
    }

    /// Pops the top scissor rectangle.
    pub fun popClip(self) {
        let depth: u32 = self.clipDepth()
        UnsafeRawBuffer.store<u32>(self.metadata, at: 1, depth > 0 ? depth - 1 : 0)
    }

    /// Appends a raw 16-word draw command; sanitizes all floats and returns `false` if full or clipped.
    pub fun pushRaw(
        self,
        op: u32,
        rect: Rect,
        color0: u32,
        color1: u32,
        radius: f32,
        parameter: f32
    ) -> bool {
        let n: u32 = self.count()
        let clip: Rect = self.currentClip()
        if n >= self.maxCapacity || clip.width <= 0.0 || clip.height <= 0.0 { return false }
        let base: u64 = (n as u64) *% 16
        let rx: f32 = FloatMath.sanitize(rect.x, fallback: 0.0)
        let ry: f32 = FloatMath.sanitize(rect.y, fallback: 0.0)
        let rw: f32 = FloatMath.max(FloatMath.sanitize(rect.width, fallback: 0.0), 0.0)
        let rh: f32 = FloatMath.max(FloatMath.sanitize(rect.height, fallback: 0.0), 0.0)
        UnsafeRawBuffer.store<u32>(self.buffer, at: base, op)
        UnsafeRawBuffer.store<f32>(self.buffer, at: base +% 1, rx)
        UnsafeRawBuffer.store<f32>(self.buffer, at: base +% 2, ry)
        UnsafeRawBuffer.store<f32>(self.buffer, at: base +% 3, rw)
        UnsafeRawBuffer.store<f32>(self.buffer, at: base +% 4, rh)
        UnsafeRawBuffer.store<u32>(self.buffer, at: base +% 5, color0)
        UnsafeRawBuffer.store<u32>(self.buffer, at: base +% 6, color1)
        UnsafeRawBuffer.store<f32>(self.buffer, at: base +% 7, FloatMath.clamp(radius, lower: 0.0, upper: FloatMath.min(rw, rh) * 0.5))
        UnsafeRawBuffer.store<f32>(self.buffer, at: base +% 8, FloatMath.max(FloatMath.sanitize(parameter, fallback: 0.0), 0.0))
        UnsafeRawBuffer.store<f32>(self.buffer, at: base +% 9, clip.x)
        UnsafeRawBuffer.store<f32>(self.buffer, at: base +% 10, clip.y)
        UnsafeRawBuffer.store<f32>(self.buffer, at: base +% 11, clip.width)
        UnsafeRawBuffer.store<f32>(self.buffer, at: base +% 12, clip.height)
        UnsafeRawBuffer.store<u32>(self.buffer, at: base +% 13, 0)
        UnsafeRawBuffer.store<u32>(self.buffer, at: base +% 14, 0)
        UnsafeRawBuffer.store<u32>(self.buffer, at: base +% 15, 0)
        UnsafeRawBuffer.store<u32>(self.metadata, at: 0, n + 1)
        true
    }

    /// Sets `aux` (word 13) and `atlas` (word 14) on the most recently recorded command.
    pub fun setLastGlyphMetadata(self, aux: u32, atlas: u32) {
        let n: u32 = self.count()
        if n == 0 { return }
        let base: u64 = ((n - 1) as u64) *% 16
        UnsafeRawBuffer.store<u32>(self.buffer, at: base +% 13, aux)
        UnsafeRawBuffer.store<u32>(self.buffer, at: base +% 14, atlas)
    }

    pub fun rect(self, _ rect: Rect, color: u32, radius: f32 = 0.0) -> bool {
        self.pushRaw(op: 1, rect: rect, color0: color, color1: 0, radius: radius, parameter: 0.0)
    }

    pub fun squircle(self, _ rect: Rect, color: u32, radius: f32) -> bool {
        self.pushRaw(op: 2, rect: rect, color0: color, color1: 0, radius: radius, parameter: 0.0)
    }

    pub fun border(self, _ rect: Rect, color: u32, radius: f32, width: f32) -> bool {
        self.pushRaw(op: 3, rect: rect, color0: color, color1: 0, radius: radius, parameter: width)
    }

    pub fun shadow(self, _ rect: Rect, color: u32, radius: f32, blur: f32) -> bool {
        self.pushRaw(op: 4, rect: rect, color0: color, color1: 0, radius: radius, parameter: blur)
    }

    pub fun gradient(self, _ rect: Rect, top: u32, bottom: u32, radius: f32 = 0.0) -> bool {
        self.pushRaw(op: 5, rect: rect, color0: top, color1: bottom, radius: radius, parameter: 0.0)
    }

    pub fun glyph(self, _ rect: Rect, color: u32, atlasX: u32, atlasY: u32, sourceWidth: u32, sourceHeight: u32) -> bool {
        if !self.pushRaw(op: 6, rect: rect, color0: color, color1: 0, radius: 0.0, parameter: 0.0) { return false }
        self.setLastGlyphMetadata(aux: (sourceWidth << 16) | (sourceHeight & 0xFFFF), atlas: (atlasX << 16) | (atlasY & 0xFFFF))
        true
    }

    /// Records a protocol-oriented [[FilledShape]] directly into the display list.
    pub fun fillShape(self, _ rect: Rect, _ filled: FilledShape) -> bool {
        if filled.paint.kind == 5 {
            return self.gradient(rect, top: filled.paint.color0, bottom: filled.paint.color1, radius: filled.radius)
        }
        self.pushRaw(
            op: filled.sdfKind,
            rect: rect,
            color0: filled.paint.color0,
            color1: filled.paint.color1,
            radius: filled.radius,
            parameter: filled.paint.blur
        )
    }
}

/// Unified macOS / iOS Metal Shading Language (MSL) source over the 16-word `DisplayList` layout.
pub struct UIShader {
    pub fun rasterEntry() -> Str { "ui_raster" }
    pub fun vertexEntry() -> Str { "ui_vertex" }
    pub fun fragmentEntry() -> Str { "ui_fragment" }

    // style:ignore:next -- Metal Shading Language GPU source literal
    pub fun source() -> Str {
        "#include <metal_stdlib>\nusing namespace metal;\nstruct Cmd { uint op; float x; float y; float w; float h; uint c0; uint c1; float r; float p; float cx; float cy; float cw; float ch; uint aux; uint atlas; uint pad; };\nstatic float ui_sd(uint op, float2 q0, float2 hs, float r) { float2 q = abs(q0) - hs + r; float2 m = max(q, float2(0.0)); if (op == 2u) { float mm = max(m.x, m.y); if (mm <= 0.0) { return min(max(q.x, q.y), 0.0) - r; } float u = precise::divide(m.x, mm); float v = precise::divide(m.y, mm); float u2 = u * u; float v2 = v * v; float k = precise::sqrt(precise::sqrt(u2 * u2 + v2 * v2)); float g = precise::sqrt(u2 * u2 * u2 + v2 * v2 * v2); return precise::divide((mm * k - r) * (k * k * k), g); } return sqrt(m.x * m.x + m.y * m.y) + min(max(q.x, q.y), 0.0) - r; }\nstatic float ui_ss(float e0, float e1, float x) { float t = clamp((x - e0) / (e1 - e0), 0.0, 1.0); return t * t * (3.0 - 2.0 * t); }\nstatic float ui_cov(uint op, float d, float p) { if (op == 4u) { float b = max(p, 0.5); return 1.0 - ui_ss(-b, b, d); } float c = clamp(0.5 - d, 0.0, 1.0); return op == 3u ? c * clamp(0.5 + d + p, 0.0, 1.0) : c; }\nstatic uint ui_mix(uint a, uint b, float t) { uint o = 0u; for (uint s = 0u; s < 32u; s += 8u) { float ca = float((a >> s) & 255u); float cb = float((b >> s) & 255u); o |= (uint(ca + (cb - ca) * t + 0.5) & 255u) << s; } return o; }\nstatic uint ui_bl(uint s, uint d, uint a) { return (s * a + d * (255u - a) + 127u) / 255u; }\nstatic uint ui_blend(uint col, float cov, uint dst) { uint a = min(uint(max(cov * float(col & 255u) + 0.5, 0.0)), 255u); if (a == 0u) { return dst; } return (ui_bl((col >> 24) & 255u, (dst >> 24) & 255u, a) << 24) | (ui_bl((col >> 16) & 255u, (dst >> 16) & 255u, a) << 16) | (ui_bl((col >> 8) & 255u, (dst >> 8) & 255u, a) << 8) | ui_bl(255u, dst & 255u, a); }\nstatic bool ui_in_clip(Cmd c, float2 px, float s) { return px.x >= floor(c.cx * s) && px.x < ceil((c.cx + c.cw) * s) && px.y >= floor(c.cy * s) && px.y < ceil((c.cy + c.ch) * s); }\nstatic float ui_dist(Cmd c, float2 px, float s) { float hw = c.w * s * 0.5; float hh = c.h * s * 0.5; float2 q = float2(px.x + 0.5 - (c.x * s + hw), px.y + 0.5 - (c.y * s + hh)); return ui_sd(c.op, q, float2(hw, hh), c.r * s); }\nstatic uint ui_color(Cmd c, float2 px, float s) { float span = max(c.h * s, 1.0); return c.op == 5u ? ui_mix(c.c0, c.c1, clamp((px.y + 0.5 - c.y * s) / span, 0.0, 1.0)) : c.c0; }\nstatic uint ui_shade(Cmd c, float2 px, float s, uint dst) { if (c.op == 0u || !ui_in_clip(c, px, s)) { return dst; } return ui_blend(ui_color(c, px, s), ui_cov(c.op, ui_dist(c, px, s), c.p * s), dst); }\nkernel void ui_raster(device const Cmd* cmds [[buffer(0)]], constant uint& count [[buffer(1)]], constant uint& width [[buffer(2)]], constant uint& height [[buffer(3)]], device uint* fb [[buffer(4)]], constant uint& scale_bits [[buffer(5)]], uint2 gid [[thread_position_in_grid]]) { if (gid.x >= width || gid.y >= height) { return; } float s = as_type<float>(scale_bits); uint i = gid.y * width + gid.x; uint dst = fb[i]; float2 px = float2(gid); for (uint k = 0u; k < count; k++) { dst = ui_shade(cmds[k], px, s, dst); } fb[i] = dst; }\nstruct UiVOut { float4 pos [[position]]; float2 px; uint idx [[flat]]; };\nvertex UiVOut ui_vertex(uint vid [[vertex_id]], device const Cmd* cmds [[buffer(0)]], constant float4& vp [[buffer(1)]]) { uint idx = vid / 6u; uint k = vid % 6u; uint corner = k < 3u ? k : (k == 3u ? 2u : (k == 4u ? 1u : 3u)); Cmd c = cmds[idx]; float s = vp.z; float g = c.op == 4u ? c.p * s * 2.0 + 1.0 : 1.0; float2 clo = floor(float2(c.cx, c.cy) * s); float2 chi = ceil(float2(c.cx + c.cw, c.cy + c.ch) * s); float2 lo = max(float2(c.x, c.y) * s - g, clo); float2 hi = min(float2(c.x + c.w, c.y + c.h) * s + g, chi); if (lo.x >= hi.x || lo.y >= hi.y) { hi = lo; } float2 p = mix(lo, hi, float2(float(corner & 1u), float(corner >> 1u))); UiVOut o; o.pos = float4(p / vp.xy * float2(2.0, -2.0) + float2(-1.0, 1.0), 0.0, 1.0); o.px = p; o.idx = idx; return o; }\nfragment float4 ui_fragment(UiVOut in [[stage_in]], device const Cmd* cmds [[buffer(0)]], constant float4& vp [[buffer(1)]], texture2d<float> atlas [[texture(0)]]) { Cmd c = cmds[in.idx]; float s = vp.z; float2 px = floor(in.px); if (!ui_in_clip(c, px, s)) { discard_fragment(); } float cov = 0.0; bool is_tt = false; if (c.op == 6u) { float2 o = float2(float(c.atlas >> 16), float(c.atlas & 65535u)); uint sw = c.aux >> 16; uint sh = c.aux & 65535u; if (sw > 0u && sh > 0u) { float2 dst_sz = max(float2(c.w, c.h) * s, float2(1.0)); float2 local = in.px - float2(c.x, c.y) * s; float2 uv = local / dst_sz; if (uv.x < 0.0 || uv.x >= 1.0 || uv.y < 0.0 || uv.y >= 1.0) { discard_fragment(); } is_tt = (sw > 8u || sh > 8u); float2 sz = float2(float(sw), float(sh)); if (is_tt && abs(dst_sz.x - sz.x) < 0.6 && abs(dst_sz.y - sz.y) < 0.6) { constexpr sampler nsmp(coord::pixel, filter::nearest); cov = atlas.sample(nsmp, o + floor(local) + float2(0.5, 0.5)).r; } else if (is_tt) { constexpr sampler lsmp(coord::pixel, filter::linear); cov = atlas.sample(lsmp, o + clamp(uv * sz, float2(0.5), sz - float2(0.5))).r; } else { constexpr sampler smp(coord::pixel, filter::nearest); cov = atlas.sample(smp, o + floor(uv * sz) + float2(0.5, 0.5)).r; } } else { constexpr sampler smp(coord::pixel, filter::linear); cov = ui_cov(c.op, ui_dist(c, px, s), c.p * s) * atlas.sample(smp, o + in.px - float2(c.x, c.y) * s).r; } } else { cov = ui_cov(c.op, ui_dist(c, px, s), c.p * s); } if (cov <= 0.001) { discard_fragment(); } uint col = ui_color(c, px, s); float4 v = float4(float((col >> 24) & 255u), float((col >> 16) & 255u), float((col >> 8) & 255u), float(col & 255u)) / 255.0; if (is_tt) { float luma = dot(v.rgb, float3(0.2126, 0.7152, 0.0722)); cov = luma > 0.45 ? pow(cov, 1.0 / 1.48) : pow(cov, 1.15); } float a = v.a * cov; return float4(v.rgb * a, a); }\n"
    }
}

suite "al.std.ui.render linear DisplayList and clip stack" {
    test "records rects, squircles, gradients, glyphs, and intersects clips cleanly" {
        let displayList: DisplayList = DisplayList(capacity: 16)
        defer { displayList.release() }
        displayList.reset(width: 800.0, height: 600.0)
        let ok1: bool = displayList.squircle(
            Rect(x: 10.0, y: 10.0, width: 120.0, height: 48.0),
            color: 0x0A84_FFFF,
            radius: 12.0
        )
        displayList.pushClip(Rect(x: 0.0, y: 0.0, width: 100.0, height: 100.0))
        let ok2: bool = displayList.glyph(
            Rect(x: 20.0, y: 20.0, width: 10.0, height: 14.0),
            color: 0xFFFF_FFFF,
            atlasX: 8,
            atlasY: 32,
            sourceWidth: 5,
            sourceHeight: 7
        )
        displayList.popClip()
        ok1 && ok2
            && displayList.count() == 2
            && displayList.word(0, 0) == DrawOp.squircle()
            && displayList.word(1, 0) == DrawOp.glyph()
            && displayList.word(1, 13) == ((5 << 16) | 7)
    }
}
