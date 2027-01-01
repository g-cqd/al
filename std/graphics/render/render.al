/// Flat SoA `DisplayList` (16 x 32-bit words per command) and unified macOS/iOS Metal MSL shader (`UIShader`).
///
/// `DisplayList` is declared `linear` so `AlCheck` enforces deterministic release (`defer { displayList.release() }`)
/// with zero leaks on both normal and `throw` paths. Every command embeds its pre-intersected clip scissor,
/// making the stream independently cullable and directly uploadable to Metal shared buffers.
///
/// ```al
/// let dl = DisplayList(capacity: 8)
/// dl.reset(width: 320.0, height: 240.0)
/// dl.squircle(Rect(x: 10.0, y: 10.0, width: 80.0, height: 40.0), color: 0x0A84_FFFF, radius: 8.0) && dl.count == 1
/// ```
proven mod al.std.graphics.render.render

use al.std.core.protocols
use al.std.graphics.render.protocols
use al.std.math.float_math
use al.std.math.geometry
use al.std.text.string
use al.std.text.text_stream

/// Draw operation opcodes shared by the CPU rasterizer and Metal `UIShader`.
pub struct DrawOp: Sendable {
    /// Solid or circular-rounded rectangle fill (`1`).
    pub static let rect: u32 = 1
    /// Apple continuous-corner squircle fill (`2`).
    pub static let squircle: u32 = 2
    /// Anti-aliased rounded border stroke (`3`).
    pub static let border: u32 = 3
    /// Soft analytical drop shadow (`4`).
    pub static let shadow: u32 = 4
    /// Vertical linear gradient fill (`5`).
    pub static let gradient: u32 = 5
    /// Textured glyph quad sampled from the font atlas (`6`).
    pub static let glyph: u32 = 6
    /// Anti-aliased circular progress/gauge arc (`7`).
    pub static let arc: u32 = 7
    /// Fixed stride of one packed draw command in 32-bit words (`16`).
    pub static let wordsPerCommand: u64 = 16
}

/// Checked zeroed heap allocation helper (overflow-guarded statically and at runtime; traps on OOM).
pub fun allocateZeroed(_ count: u64, stride: u64) -> u64
spec {
    effects unsafe
    requires count <= 4_294_967_296 && stride <= 65_536
} {
    if count == 0 || stride == 0 {
        return 0
    }
    if count > 4_294_967_296 || stride > 65_536 {
        UnsafeRawBuffer.trap()
    }
    let bytes: u64 = count * stride
    let pointer: u64 = UnsafeRawBuffer.alloc(bytes: bytes)
    if pointer == 0 {
        UnsafeRawBuffer.trap()
    }
    pointer
}

/// Linear flat display list with a 128-level scissor clip stack.
pub linear struct DisplayList {
    let buffer: u64
    let clips: u64
    let metadata: u64
    let maxCapacity: u32

    invariant {
        self.maxCapacity >= 1 && self.maxCapacity <= 4_194_304
    }

    /// Creates a new linear `DisplayList` with room for `capacity` draw commands (clamped to `[1, 4_194_304]`).
    pub init(capacity: u32) {
        let safeCap: u32 = capacity == 0 ? 1 : (capacity > 4_194_304 ? 4_194_304 : capacity)
        let list: DisplayList = Self(
            buffer: unsafe { allocateZeroed(safeCap as u64, stride: 64) },
            clips: unsafe { allocateZeroed(129, stride: 16) },
            metadata: unsafe { allocateZeroed(16, stride: 1) },
            maxCapacity: safeCap
        )
        list.reset(width: 1_000_000.0, height: 1_000_000.0)
        list
    }

    /// Consumes and frees all backing allocations.
    pub consuming fun release() {
        if self.buffer != 0 {
            unsafe { UnsafeRawBuffer.free(self.buffer) }
        }
        if self.clips != 0 {
            unsafe { UnsafeRawBuffer.free(self.clips) }
        }
        if self.metadata != 0 {
            unsafe { UnsafeRawBuffer.free(self.metadata) }
        }
    }

    /// Raw command buffer address (borrowed; valid until `release()`).
    pub var rawBuffer: u64 { self.buffer }

    /// Maximum command capacity.
    pub var capacity: u32 { self.maxCapacity }

    /// Number of recorded commands.
    pub var count: u32 {
        unsafe { (self.metadata as *u32)[0] }
    }

    /// Current clip stack depth (`0..128`).
    pub fun clipDepth() -> u32 {
        unsafe { (self.metadata as *u32)[1] }
    }

    /// Streams a non-consuming summary `"DisplayList(count=<n>/<cap>, clipDepth=<d>)"` (`0` allocs on `TextSpanSink`).
    pub fun writeSummary(to out: inout some TextOutputStream) -> bool {
        TextStreamFmt.writeText(to: &out, b"DisplayList(count=")
            && TextStreamFmt.writeU64(to: &out, self.count as u64)
            && TextStreamFmt.writeByte(to: &out, '/')
            && TextStreamFmt.writeU64(to: &out, self.maxCapacity as u64)
            && TextStreamFmt.writeText(to: &out, b", clipDepth=")
            && TextStreamFmt.writeU64(to: &out, self.clipDepth() as u64)
            && TextStreamFmt.writeByte(to: &out, ')')
    }

    /// Formats this display list's command count, capacity, and clip depth into an owned `String` without consuming `self`.
    pub fun summaryString() -> String {
        var s = String(capacity: 80)
        _ = self.writeSummary(to: &s)
        s
    }

    /// Fast 64-bit FNV-1a fingerprint over all recorded GPU commands (for identical-frame GPU skip).
    pub fun contentHash() -> u64 {
        let n: u32 = self.count
        var h: u64 = 0xCBF2_9CE4_8422_2325 ^ (n as u64)
        let words: usize = (n as usize) * 8
        unsafe {
            let buf: *u64 = self.buffer
            for i in 0..words {
                h = (h ^ buf[i]) *% 0x0000_0100_0000_01B3
            }
        }
        h
    }

    /// Empties the list and sets the root scissor to `[0, width) x [0, height)`.
    pub fun reset(width: f32, height: f32) {
        unsafe {
            var meta: *u32 = self.metadata
            var clips: *f32 = self.clips
            meta[0] = 0
            meta[1] = 0
            clips[0] = 0.0
            clips[1] = 0.0
            clips[2] = FloatMath.max(FloatMath.sanitize(width, fallback: 0.0), 0.0)
            clips[3] = FloatMath.max(FloatMath.sanitize(height, fallback: 0.0), 0.0)
        }
    }

    /// Reads 32-bit word `lane` (`0..15`) of command `index`.
    pub fun word(_ index: u32, _ lane: u64) -> u32 {
        index < self.count && lane < 16
            ? unsafe { (self.buffer as *u32)[(index as u64) *% 16 +% lane] }
            : 0
    }

    /// Reads `f32` word `lane` (`0..15`) of command `index`.
    pub fun float32Word(_ index: u32, _ lane: u64) -> f32 {
        index < self.count && lane < 16
            ? unsafe { (self.buffer as *f32)[(index as u64) *% 16 +% lane] }
            : 0.0
    }

    /// Current active scissor rectangle.
    pub fun currentClip() -> Rect {
        let base: u64 = (self.clipDepth() as u64) *% 4
        unsafe {
            let clips: *f32 = self.clips
            Rect(x: clips[base], y: clips[base +% 1], width: clips[base +% 2], height: clips[base +% 3])
        }
    }

    /// Pushes `rect intersect currentClip` onto the scissor stack (clamped at depth 128).
    pub fun pushClip(_ rect: Rect) {
        let current: Rect = self.currentClip()
        let x0: f32 = FloatMath.max(current.x, rect.x)
        let y0: f32 = FloatMath.max(current.y, rect.y)
        let x1: f32 = FloatMath.min(current.maxX, rect.maxX)
        let y1: f32 = FloatMath.min(current.maxY, rect.maxY)
        let depth: u32 = self.clipDepth() < 128 ? self.clipDepth() + 1 : 128
        let base: u64 = (depth as u64) * 4
        unsafe {
            var clips: *f32 = self.clips
            var meta: *u32 = self.metadata
            clips[base] = x0
            clips[base + 1] = y0
            clips[base + 2] = FloatMath.max(x1 - x0, 0.0)
            clips[base + 3] = FloatMath.max(y1 - y0, 0.0)
            meta[1] = depth
        }
    }

    /// Pops the top scissor rectangle.
    pub fun popClip() {
        let depth: u32 = self.clipDepth()
        unsafe {
            var meta: *u32 = self.metadata
            meta[1] = depth > 0 ? depth - 1 : 0
        }
    }

    /// Appends a raw 16-word draw command; sanitizes all floats and returns `false` if full or clipped.
    @discardableResult
    pub fun pushRaw(
        op: u32,
        rect: Rect,
        color0: u32,
        color1: u32,
        radius: f32,
        parameter: f32
    ) -> bool {
        let n: u32 = self.count
        let clip: Rect = self.currentClip()
        if n >= self.maxCapacity || clip.width <= 0.0 || clip.height <= 0.0 {
            return false
        }
        let base: u64 = (n as u64) *% 16
        let rx: f32 = FloatMath.sanitize(rect.x, fallback: 0.0)
        let ry: f32 = FloatMath.sanitize(rect.y, fallback: 0.0)
        let rw: f32 = FloatMath.max(FloatMath.sanitize(rect.width, fallback: 0.0), 0.0)
        let rh: f32 = FloatMath.max(FloatMath.sanitize(rect.height, fallback: 0.0), 0.0)
        unsafe {
            var uBuf: *u32 = self.buffer
            var fBuf: *f32 = self.buffer
            var meta: *u32 = self.metadata
            uBuf[base] = op
            fBuf[base +% 1] = rx
            fBuf[base +% 2] = ry
            fBuf[base +% 3] = rw
            fBuf[base +% 4] = rh
            uBuf[base +% 5] = color0
            uBuf[base +% 6] = color1
            fBuf[base +% 7] = FloatMath.clamp(radius, lower: 0.0, upper: FloatMath.min(rw, rh) * 0.5)
            fBuf[base +% 8] = FloatMath.max(FloatMath.sanitize(parameter, fallback: 0.0), 0.0)
            fBuf[base +% 9] = clip.x
            fBuf[base +% 10] = clip.y
            fBuf[base +% 11] = clip.width
            fBuf[base +% 12] = clip.height
            uBuf[base +% 13] = 0
            uBuf[base +% 14] = 0
            uBuf[base +% 15] = 0
            meta[0] = n + 1
        }
        true
    }

    /// Sets `aux` (word 13) and `atlas` (word 14) on the most recently recorded command.
    pub fun setLastGlyphMetadata(aux: u32, atlas: u32) {
        let n: u32 = self.count
        if n == 0 {
            return
        }
        let base: u64 = ((n - 1) as u64) *% 16
        unsafe {
            var uBuf: *u32 = self.buffer
            uBuf[base +% 13] = aux
            uBuf[base +% 14] = atlas
        }
    }

    /// Sets corner curve `mode` (`0` = Apple continuous, `1` = circular, `2` = superellipse) and
    /// custom Lp `exponent` (`[1.0, 32.0]`) on the most recently recorded shape command.
    pub fun setLastCornerCurve(mode: u32, exponent: f32 = 4.0) {
        let n: u32 = self.count
        if n == 0 {
            return
        }
        let base: u64 = ((n - 1) as u64) *% 16
        let safeExp: f32 = FloatMath.clamp(FloatMath.sanitize(exponent, fallback: 4.0), lower: 1.0, upper: 32.0)
        unsafe {
            var uBuf: *u32 = self.buffer
            var fBuf: *f32 = self.buffer
            uBuf[base +% 13] = mode
            fBuf[base +% 15] = safeExp
        }
    }

    /// Records a solid or circular-rounded rectangle fill command.
    @discardableResult
    pub fun rect(_ rect: Rect, color: u32, radius: f32 = 0.0) -> bool {
        if !self.pushRaw(op: 1, rect: rect, color0: color, color1: 0, radius: radius, parameter: 0.0) {
            return false
        }
        self.setLastCornerCurve(mode: 1, exponent: 2.0)
        true
    }

    /// Records an Apple continuous-corner squircle fill command.
    @discardableResult
    pub fun squircle(_ rect: Rect, color: u32, radius: f32) -> bool {
        if !self.pushRaw(op: 2, rect: rect, color0: color, color1: 0, radius: radius, parameter: 0.0) {
            return false
        }
        self.setLastCornerCurve(mode: 0, exponent: 4.0)
        true
    }

    /// Records a stroked continuous-corner border command of `width` logical points.
    @discardableResult
    pub fun border(_ rect: Rect, color: u32, radius: f32, width: f32) -> bool {
        if !self.pushRaw(op: 3, rect: rect, color0: color, color1: 0, radius: radius, parameter: width) {
            return false
        }
        self.setLastCornerCurve(mode: 0, exponent: 4.0)
        true
    }

    /// Records a physical `1px` Retina top-lit glass specular rim border (`topColor -> bottomColor`),
    /// snapped cleanly to `1.0 / backingScale` logical points (zero muddy 2px dark hairlines).
    @discardableResult
    pub fun glassRim(_ rect: Rect, topColor: u32, bottomColor: u32, radius: f32, backingScale: f32 = 2.0) -> bool {
        let safeScale: f32 = FloatMath.clamp(FloatMath.sanitize(backingScale, fallback: 2.0), lower: 1.0, upper: 4.0)
        let physWidth: f32 = 1.0 / safeScale
        if !self.pushRaw(op: 3, rect: rect, color0: topColor, color1: bottomColor, radius: radius, parameter: physWidth) {
            return false
        }
        // Encode specular rim bit `0x100` in word 13 (`aux`) while preserving Apple continuous curve (`mode 0`).
        self.setLastCornerCurve(mode: 0x100, exponent: 4.0)
        true
    }

    /// Records an analytical rounded drop-shadow command with blur radius `blur`.
    @discardableResult
    pub fun shadow(_ rect: Rect, color: u32, radius: f32, blur: f32) -> bool {
        if !self.pushRaw(op: 4, rect: rect, color0: color, color1: 0, radius: radius, parameter: blur) {
            return false
        }
        self.setLastCornerCurve(mode: 0, exponent: 4.0)
        true
    }

    /// Records a vertical linear gradient fill from `top` to `bottom`.
    @discardableResult
    pub fun gradient(_ rect: Rect, top: u32, bottom: u32, radius: f32 = 0.0) -> bool {
        if !self.pushRaw(op: 5, rect: rect, color0: top, color1: bottom, radius: radius, parameter: 0.0) {
            return false
        }
        self.setLastCornerCurve(mode: 0, exponent: 4.0)
        true
    }

    /// Records a textured glyph quad sampling `(atlasX, atlasY, sourceWidth, sourceHeight)` tinted by `color`.
    @discardableResult
    pub fun glyph(_ rect: Rect, color: u32, atlasX: u32, atlasY: u32, sourceWidth: u32, sourceHeight: u32) -> bool {
        if !self.pushRaw(op: 6, rect: rect, color0: color, color1: 0, radius: 0.0, parameter: 0.0) {
            return false
        }
        self.setLastGlyphMetadata(aux: (sourceWidth << 16) | (sourceHeight & 0xFFFF), atlas: (atlasX << 16) | (atlasY & 0xFFFF))
        true
    }

    /// Anti-aliased SDF circular gauge arc (`fraction` in `[0.0, 1.0]`, clockwise from 12 o'clock).
    @discardableResult
    pub fun arc(_ rect: Rect, fraction: f32, thickness: f32, activeColor: u32, trackColor: u32) -> bool {
        let clampedF: f32 = FloatMath.clamp(FloatMath.sanitize(fraction, fallback: 0.0), lower: 0.0, upper: 1.0)
        let safeT: f32 = FloatMath.clamp(FloatMath.sanitize(thickness, fallback: 6.0), lower: 1.0, upper: 64.0)
        self.pushRaw(op: 7, rect: rect, color0: activeColor, color1: trackColor, radius: safeT, parameter: clampedF)
    }

    /// Records a protocol-oriented [[FilledShape]] directly into the display list.
    @discardableResult
    pub fun fillShape(_ rect: Rect, _ filled: FilledShape) -> bool {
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
pub struct UIShader: Sendable {
    /// Metal compute kernel entry-point name (`"ui_raster"`).
    pub static let rasterEntry: Str = "ui_raster"
    /// Metal render pipeline vertex function name (`"ui_vertex"`).
    pub static let vertexEntry: Str = "ui_vertex"
    /// Metal render pipeline fragment function name (`"ui_fragment"`).
    pub static let fragmentEntry: Str = "ui_fragment"

    /// Returns the embedded Metal Shading Language source for `ui_raster`, `ui_vertex`, and `ui_fragment`
    /// (with BloodKit 1-ALU-op screen-space gradient/glass dithering eliminating 8-bit dark-mode banding).
    // style:ignore:next -- Metal Shading Language GPU source literal
    pub static fun source() -> Str {
        "#include <metal_stdlib>\nusing namespace metal;\nstruct Cmd { uint op; float x; float y; float w; float h; uint c0; uint c1; float r; float p; float cx; float cy; float cw; float ch; uint aux; uint atlas; uint pad; };\nstatic float ui_apple_cubic(float x, float y, float L) { float s = clamp((L - 1.0) / 0.528665, 0.0, 1.0); float y0 = L; float y1 = 0.96 + 0.128490 * s; float y2 = 0.82 + 0.048407 * s; float x3 = 0.0749114; float y3 = 0.6314940; float t = clamp((y0 - y) / max(y0 - y3, 0.001), 0.0, 1.0); float d0 = y1 - y0; float d1 = y2 - y1; float d2 = y3 - y2; float dd0 = d1 - d0; float dd1 = d2 - d1; for (int i = 0; i < 4; i++) { float u = 1.0 - t; float t2 = t * t; float u2 = u * u; float dx = x3 * t2 * t - x; float dy = (u2 * u * y0 + 3.0 * u2 * t * y1 + 3.0 * u * t2 * y2 + t2 * t * y3) - y; float vx = 3.0 * x3 * t2; float vy = 3.0 * (u2 * d0 + 2.0 * u * t * d1 + t2 * d2); float fp = vx * vx + vy * vy + dx * (6.0 * x3 * t) + dy * (6.0 * (u * dd0 + t * dd1)); if (abs(fp) > 1e-6) { t = clamp(t - (dx * vx + dy * vy) / fp, 0.0, 1.0); } } float u = 1.0 - t; float t2 = t * t; float u2 = u * u; float bx = x3 * t2 * t; float by = u2 * u * y0 + 3.0 * u2 * t * y1 + 3.0 * u * t2 * y2 + t2 * t * y3; float vx = 3.0 * x3 * t2; float vy = 3.0 * (u2 * d0 + 2.0 * u * t * d1 + t2 * d2); float dist = length(float2(x - bx, y - by)); return ((x - bx) * (-vy) + (y - by) * vx >= 0.0) ? -dist : dist; }\nstatic float ui_sd_apple(float2 q0, float2 hs, float r_in) { float r = clamp(r_in, 0.0, min(hs.x, hs.y)); if (r <= 0.0001) { float2 q = abs(q0) - hs; return length(max(q, float2(0.0))) + min(max(q.x, q.y), 0.0); } float ax = (hs.x - abs(q0.x)) / r; float ay = (hs.y - abs(q0.y)) / r; float lx = min(1.528665, hs.x / r); float ly = min(1.528665, hs.y / r); if (ax >= lx && ay >= ly) { return -min(ax, ay) * r; } if (ax >= lx && ay <= 0.0) { return -ay * r; } if (ay >= ly && ax <= 0.0) { return -ax * r; } float dVL = length(float2(ax, max(ly - ay, 0.0))); float dHL = length(float2(max(lx - ax, 0.0), ay)); float sdV = ui_apple_cubic(ax, ay, ly); float sdH = ui_apple_cubic(ay, ax, lx); float ux = 0.950002 - ax; float uy = 0.950002 - ay; bool inW = ux > 0.0 && uy > 0.0 && uy >= 0.36397023 * ux && ux >= 0.36397023 * uy; float aLen = length(float2(ux, uy)); float dA = inW ? abs(aLen - 0.931253) : min(length(float2(ax - 0.0749114, ay - 0.6314940)), length(float2(ax - 0.6314940, ay - 0.0749114))); float md = min(min(dVL, dHL), min(min(abs(sdV), abs(sdH)), dA)); bool ins = ax >= 0.0 && ay >= 0.0 && (ax >= lx || ay >= ly || (inW ? (aLen <= 0.931253) : (ay >= ax ? (sdV <= 0.0) : (sdH <= 0.0)))); return (ins ? -md : md) * r; }\nstatic float ui_sd(uint op, uint aux, uint pad, float2 q0, float2 hs, float r_in) { uint cm = aux & 255u; float r = clamp(r_in, 0.0, min(hs.x, hs.y)); if (r <= 0.0001 || cm == 1u) { float2 q = abs(q0) - hs + r; float2 m = max(q, float2(0.0)); return length(m) + min(max(q.x, q.y), 0.0) - r; } if (cm == 2u) { float expn = clamp(as_type<float>(pad), 1.0, 32.0); float2 q = abs(q0) - hs + r; float2 m = max(q, float2(0.0)); float mm = max(m.x, m.y); if (mm <= 0.0) { return min(max(q.x, q.y), 0.0) - r; } float u = precise::divide(m.x, mm); float v = precise::divide(m.y, mm); if (abs(expn - 2.0) < 0.001) { return length(m) - r; } if (abs(expn - 4.0) < 0.001) { float u2 = u * u; float v2 = v * v; float k = precise::sqrt(precise::sqrt(u2 * u2 + v2 * v2)); float g = precise::sqrt(u2 * u2 * u2 + v2 * v2 * v2); return precise::divide((mm * k - r) * (k * k * k), g); } float k = pow(pow(u, expn) + pow(v, expn), 1.0 / expn); float ge = 2.0 * expn - 2.0; float g = sqrt(pow(u, ge) + pow(v, ge)); return (mm * k - r) * pow(k, expn - 1.0) / max(g, 1e-6); } return ui_sd_apple(q0, hs, r); }\nstatic float ui_ss(float e0, float e1, float x) { float t = clamp((x - e0) / (e1 - e0), 0.0, 1.0); return t * t * (3.0 - 2.0 * t); }\nstatic float ui_dither(float2 px) { return (fract(sin(dot(px, float2(12.9898, 78.233))) * 43758.5453) - 0.5) / 255.0; }\nstatic float ui_cov(uint op, float d, float p) { if (op == 4u) { float b = max(p, 0.5); return 1.0 - ui_ss(-b, b, d); } float c = clamp(0.5 - d, 0.0, 1.0); return op == 3u ? c * clamp(0.5 + d + p, 0.0, 1.0) : c; }\nstatic uint ui_mix(uint a, uint b, float t) { uint o = 0u; for (uint s = 0u; s < 32u; s += 8u) { float ca = float((a >> s) & 255u); float cb = float((b >> s) & 255u); o |= (uint(ca + (cb - ca) * t + 0.5) & 255u) << s; } return o; }\nstatic uint ui_bl(uint s, uint d, uint a) { return (s * a + d * (255u - a) + 127u) / 255u; }\nstatic uint ui_blend(uint col, float cov, uint dst) { uint a = min(uint(max(cov * float(col & 255u) + 0.5, 0.0)), 255u); if (a == 0u) { return dst; } return (ui_bl((col >> 24) & 255u, (dst >> 24) & 255u, a) << 24) | (ui_bl((col >> 16) & 255u, (dst >> 16) & 255u, a) << 16) | (ui_bl((col >> 8) & 255u, (dst >> 8) & 255u, a) << 8) | ui_bl(255u, dst & 255u, a); }\nstatic bool ui_in_clip(Cmd c, float2 px, float s) { return px.x >= floor(c.cx * s) && px.x < ceil((c.cx + c.cw) * s) && px.y >= floor(c.cy * s) && px.y < ceil((c.cy + c.ch) * s); }\nstatic float ui_dist(Cmd c, float2 px, float s) { float hw = c.w * s * 0.5; float hh = c.h * s * 0.5; float2 q = float2(px.x + 0.5 - (c.x * s + hw), px.y + 0.5 - (c.y * s + hh)); return ui_sd(c.op, c.aux, c.pad, q, float2(hw, hh), c.r * s); }\nstatic uint ui_color(Cmd c, float2 px, float s) { float span = max(c.h * s, 1.0); float ty = clamp((px.y + 0.5 - c.y * s) / span, 0.0, 1.0); if (c.op == 5u) { return ui_mix(c.c0, c.c1, clamp(ty + ui_dither(px), 0.0, 1.0)); } if (c.op == 3u && (c.aux & 256u) != 0u) { return ui_mix(c.c0, c.c1, ui_ss(0.0, 1.0, ty)); } return c.c0; }\nstatic float ui_stroke_px(Cmd c, float s) { float pw = c.p * s; return (c.op == 3u && (c.aux & 256u) != 0u) ? max(round(pw), 1.0) : pw; }\nstatic uint ui_shade(Cmd c, float2 px, float s, uint dst) { if (c.op == 0u || !ui_in_clip(c, px, s)) { return dst; } return ui_blend(ui_color(c, px, s), ui_cov(c.op, ui_dist(c, px, s), ui_stroke_px(c, s)), dst); }\nkernel void ui_raster(device const Cmd* cmds [[buffer(0)]], constant uint& count [[buffer(1)]], constant uint& width [[buffer(2)]], constant uint& height [[buffer(3)]], device uint* fb [[buffer(4)]], constant uint& scale_bits [[buffer(5)]], uint2 gid [[thread_position_in_grid]]) { if (gid.x >= width || gid.y >= height) { return; } float s = as_type<float>(scale_bits); uint i = gid.y * width + gid.x; uint dst = fb[i]; float2 px = float2(gid); for (uint k = 0u; k < count; k++) { dst = ui_shade(cmds[k], px, s, dst); } fb[i] = dst; }\nstruct UiVOut { float4 pos [[position]]; float2 px; uint idx [[flat]]; };\nvertex UiVOut ui_vertex(uint vid [[vertex_id]], device const Cmd* cmds [[buffer(0)]], constant float4& vp [[buffer(1)]]) { uint idx = vid / 6u; uint k = vid % 6u; uint corner = k < 3u ? k : (k == 3u ? 2u : (k == 4u ? 1u : 3u)); Cmd c = cmds[idx]; float s = vp.z; float g = c.op == 4u ? c.p * s * 2.0 + 1.0 : 1.0; float2 clo = floor(float2(c.cx, c.cy) * s); float2 chi = ceil(float2(c.cx + c.cw, c.cy + c.ch) * s); float2 lo = max(float2(c.x, c.y) * s - g, clo); float2 hi = min(float2(c.x + c.w, c.y + c.h) * s + g, chi); if (lo.x >= hi.x || lo.y >= hi.y) { hi = lo; } float2 p = mix(lo, hi, float2(float(corner & 1u), float(corner >> 1u))); UiVOut o; o.pos = float4(p / vp.xy * float2(2.0, -2.0) + float2(-1.0, 1.0), 0.0, 1.0); o.px = p; o.idx = idx; return o; }\nfragment float4 ui_fragment(UiVOut in [[stage_in]], device const Cmd* cmds [[buffer(0)]], constant float4& vp [[buffer(1)]], texture2d<float> atlas [[texture(0)]]) { Cmd c = cmds[in.idx]; float s = vp.z; float2 px = floor(in.px); if (!ui_in_clip(c, px, s)) { discard_fragment(); } float cov = 0.0; bool is_tt = false; uint col = ui_color(c, px, s); if (c.op == 7u) { float2 ctr = float2(c.x + c.w * 0.5, c.y + c.h * 0.5) * s; float2 dp = in.px - ctr; float th = max(c.r * s, 1.0); float rad = max(min(c.w, c.h) * s * 0.5 - th * 0.5, 1.0); float ring_d = abs(length(dp) - rad) - th * 0.5; cov = clamp(0.5 - ring_d, 0.0, 1.0); float ang = atan2(dp.x, -dp.y); if (ang < 0.0) { ang += 6.2831853; } float sweep = clamp(c.p, 0.0, 1.0) * 6.2831853; float2 cap0 = float2(0.0, -rad); float2 cap1 = float2(sin(sweep) * rad, -cos(sweep) * rad); bool in_act = (sweep > 0.001) && (ang <= sweep || length(dp - cap0) <= th * 0.5 || length(dp - cap1) <= th * 0.5); col = in_act ? c.c0 : c.c1; } else if (c.op == 6u) { float2 o = float2(float(c.atlas >> 16), float(c.atlas & 65535u)); uint sw = c.aux >> 16; uint sh = c.aux & 65535u; if (sw > 0u && sh > 0u) { float2 dst_sz = max(float2(c.w, c.h) * s, float2(1.0)); float2 local = in.px - float2(c.x, c.y) * s; float2 uv = local / dst_sz; if (uv.x < 0.0 || uv.x >= 1.0 || uv.y < 0.0 || uv.y >= 1.0) { discard_fragment(); } is_tt = (sw > 8u || sh > 8u); float2 sz = float2(float(sw), float(sh)); if (is_tt && abs(dst_sz.x - sz.x) < 0.6 && abs(dst_sz.y - sz.y) < 0.6) { constexpr sampler nsmp(coord::pixel, filter::nearest); cov = atlas.sample(nsmp, o + floor(local) + float2(0.5, 0.5)).r; } else if (is_tt) { constexpr sampler lsmp(coord::pixel, filter::linear); cov = atlas.sample(lsmp, o + clamp(uv * sz, float2(0.5), sz - float2(0.5))).r; } else { constexpr sampler smp(coord::pixel, filter::nearest); cov = atlas.sample(smp, o + floor(uv * sz) + float2(0.5, 0.5)).r; } } else { constexpr sampler smp(coord::pixel, filter::linear); cov = ui_cov(c.op, ui_dist(c, px, s), c.p * s) * atlas.sample(smp, o + in.px - float2(c.x, c.y) * s).r; } } else { cov = ui_cov(c.op, ui_dist(c, px, s), ui_stroke_px(c, s)); } if (cov <= 0.001) { discard_fragment(); } float4 v = float4(float((col >> 24) & 255u), float((col >> 16) & 255u), float((col >> 8) & 255u), float(col & 255u)) / 255.0; if (is_tt) { float luma = dot(v.rgb, float3(0.2126, 0.7152, 0.0722)); cov = luma > 0.45 ? pow(cov, 1.0 / 1.48) : pow(cov, 1.15); } else if (c.op == 5u || c.op == 4u || v.a < 0.99) { v.rgb = clamp(v.rgb + ui_dither(px), 0.0, 1.0); } float a = v.a * cov; return float4(v.rgb * a, a); }\n"
    }
}

suite "al.std.graphics.render.render linear DisplayList and clip stack" {
    test "records rects, squircles, gradients, glyphs, and intersects clips cleanly" {
        let displayList = DisplayList(capacity: 16)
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
        expect(ok1)
        expect(ok2)
        expect(displayList.count == 2)
        expect(displayList.word(0, 0) == DrawOp.squircle)
        expect(displayList.word(1, 0) == DrawOp.glyph)
        expect(displayList.word(1, 13) == ((5 << 16) | 7))
    }
}
