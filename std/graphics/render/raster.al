/// Deterministic headless CPU SDF rasterizer (`al.std.graphics.render.raster`) —
/// primary type `Framebuffer` with FNV-1a snapshot hashing and fast circle/interior paths.
///
/// ```al
/// let dl = DisplayList(capacity: 8)
/// let fb = Framebuffer(width: 32, height: 32)
/// dl.reset(width: 32.0, height: 32.0)
/// let _ok: bool = dl.squircle(Rect(x: 4.0, y: 4.0, width: 24.0, height: 24.0), color: 0x0A84_FFFF, radius: 6.0)
/// fb.clear(0x1C1C_1EFF)
/// fb.draw(dl, damage: IntegerRect(x: 0, y: 0, width: 32, height: 32), scale: 1.0) > 0 && fb.get(16, 16) == 0x0A84_FFFF
/// ```
proven mod al.std.graphics.render.raster

use al.std.core.protocols
use al.std.graphics.render.glyph
use al.std.graphics.render.render
use al.std.graphics.sdf.sdf
use al.std.graphics.sdf.signed_distance
use al.std.math.float_math
use al.std.math.geometry
use al.std.text.string
use al.std.text.text_stream

private struct ShadeShape {
    let op: u32
    let x: f32
    let y: f32
    let w: f32
    let h: f32
    let halfW: f32
    let halfH: f32
    let c0: u32
    let c1: u32
    let radius: f32
    let param: f32
    let cornerMode: u32
    let cornerExp: f32
    let innerHW: f32
    let innerHH: f32
    let solidFill: bool
}

/// Linear RGBA8 CPU framebuffer (`0xRRGGBBAA` per pixel) for headless rendering and GPU parity tests.
pub linear struct Framebuffer {
    let pixels: u64
    /// Framebuffer width in physical pixels (`1..32768`).
    pub let width: u32
    /// Framebuffer height in physical pixels (`1..32768`).
    pub let height: u32

    invariant {
        self.width >= 1 && self.width <= 32_768 && self.height >= 1 && self.height <= 32_768
    }

    /// Allocates a zero-initialized `width x height` RGBA8 framebuffer.
    pub init(width: u32, height: u32) {
        let safeW: u32 = width > 0 && width <= 32_768 ? width : 1
        let safeH: u32 = height > 0 && height <= 32_768 ? height : 1
        Self(pixels: unsafe { allocateZeroed((safeW as u64) * (safeH as u64), stride: 4) }, width: safeW, height: safeH)
    }
    /// Releases the underlying RGBA8 pixel buffer cleanly.
    pub consuming fun release() {
        if self.pixels != 0 {
            unsafe { UnsafeRawBuffer.free(self.pixels) }
        }
    }
    /// Returns the raw backing pixel buffer address.
    pub var rawPixels: u64 { self.pixels }
    /// Returns the total pixel count (`width * height`).
    pub fun pixelCount() -> u64 { (self.width as u64) *% (self.height as u64) }
    /// Streams a non-consuming summary `"Framebuffer(<w>x<h>, pixels=<p>)"` (`0` allocs on `TextSpanSink`).
    pub fun writeSummary(to out: inout some TextOutputStream) -> bool {
        TextStreamFmt.writeText(to: &out, b"Framebuffer(")
            && TextStreamFmt.writeU64(to: &out, self.width as u64)
            && TextStreamFmt.writeByte(to: &out, 'x')
            && TextStreamFmt.writeU64(to: &out, self.height as u64)
            && TextStreamFmt.writeText(to: &out, b", pixels=")
            && TextStreamFmt.writeU64(to: &out, self.pixelCount())
            && TextStreamFmt.writeByte(to: &out, ')')
    }
    /// Formats this framebuffer's dimensions and pixel count into an owned `String` without consuming `self`.
    pub fun summaryString() -> String {
        var s = String(capacity: 64)
        _ = self.writeSummary(to: &s)
        s
    }
    /// Fills every pixel in the framebuffer with packed RGBA8 color `rgba`.
    pub fun clear(_ rgba: u32) {
        unsafe {
            var px: *u32 = self.pixels
            for index in 0..self.pixelCount() {
                px[index] = rgba
            }
        }
    }
    /// Reads the packed RGBA8 pixel at `(x, y)` (`0` if out of bounds).
    pub fun get(_ x: u32, _ y: u32) -> u32 {
        x < self.width && y < self.height ? unsafe { (self.pixels as *u32)[(y as u64) *% (self.width as u64) +% (x as u64)] } : 0
    }
    /// Writes packed RGBA8 color `rgba` at `(x, y)` (ignored if out of bounds).
    pub fun set(_ x: u32, _ y: u32, _ rgba: u32) {
        if x < self.width && y < self.height {
            unsafe {
                var px: *u32 = self.pixels
                px[(y as u64) *% (self.width as u64) +% (x as u64)] = rgba
            }
        }
    }
    /// 64-bit FNV-1a snapshot hash over all RGBA8 pixels.
    pub fun fnv1aHash() -> u64 {
        var hash: u64 = 0xCBF2_9CE4_8422_2325
        let px: *u32 = self.pixels
        for index in 0..self.pixelCount() {
            hash = (hash ^ (unsafe { px[index] } as u64)) *% 0x0000_0100_0000_01B3
        }
        hash
    }

    /// Draws all commands in `displayList` intersecting `damage` and each command's clip scissor.
    pub fun draw(_ displayList: DisplayList, damage: IntegerRect, scale: f32) -> u64 {
        if damage.isEmpty {
            return 0
        }
        let safeScale: f32 = FloatMath.max(FloatMath.sanitize(scale, fallback: 1.0), 0.25)
        let commandCount = displayList.count as usize
        var shaded: u64 = 0
        for index in 0..commandCount {
            shaded +%= self.drawCommand(displayList, index as u32, damage: damage, scale: safeScale)
        }
        shaded
    }

    private static fun clampI64ToI32(_ value: i64, lower: i64, upper: i64) -> i32 {
        let clamped: i64 = value < lower ? lower : (value > upper ? upper : value)
        clamped as i32
    }

    private static fun maxI64(_ a: i64, _ b: i64) -> i64 { a > b ? a : b }
    private static fun minI64(_ a: i64, _ b: i64) -> i64 { a < b ? a : b }

    private fun commandPixelBounds(_ displayList: DisplayList, _ index: u32, damage: IntegerRect, scale: f32) -> IntegerRect {
        let op: u32 = displayList.word(index, 0)
        let x: f32 = displayList.float32Word(index, 1) * scale
        let y: f32 = displayList.float32Word(index, 2) * scale
        let w: f32 = displayList.float32Word(index, 3) * scale
        let h: f32 = displayList.float32Word(index, 4) * scale
        let pad: f32 = op == 4 ? displayList.float32Word(index, 8) * scale * 2.0 + 1.0 : 1.0
        let clipX0 = FloatMath.roundToInt32(FloatMath.floor(displayList.float32Word(index, 9) * scale)) as i64
        let clipY0 = FloatMath.roundToInt32(FloatMath.floor(displayList.float32Word(index, 10) * scale)) as i64
        let clipX1 = FloatMath.roundToInt32(FloatMath.ceil((displayList.float32Word(index, 9) + displayList.float32Word(index, 11)) * scale)) as i64
        let clipY1 = FloatMath.roundToInt32(FloatMath.ceil((displayList.float32Word(index, 10) + displayList.float32Word(index, 12)) * scale)) as i64
        let fbW = self.width as i64
        let fbH = self.height as i64
        let loX: i64 = Framebuffer.maxI64(Framebuffer.maxI64(damage.x as i64, clipX0), 0)
        let loY: i64 = Framebuffer.maxI64(Framebuffer.maxI64(damage.y as i64, clipY0), 0)
        let dmgX1: i64 = Framebuffer.minI64(Framebuffer.maxI64((damage.x as i64) + (damage.width as i64), 0), fbW)
        let dmgY1: i64 = Framebuffer.minI64(Framebuffer.maxI64((damage.y as i64) + (damage.height as i64), 0), fbH)
        let hiX: i64 = Framebuffer.maxI64(Framebuffer.minI64(dmgX1, clipX1), 0)
        let hiY: i64 = Framebuffer.maxI64(Framebuffer.minI64(dmgY1, clipY1), 0)
        let x0: i32 = Framebuffer.clampI64ToI32(FloatMath.roundToInt32(FloatMath.floor(x - pad)) as i64, lower: loX, upper: fbW)
        let y0: i32 = Framebuffer.clampI64ToI32(FloatMath.roundToInt32(FloatMath.floor(y - pad)) as i64, lower: loY, upper: fbH)
        let x1: i32 = Framebuffer.clampI64ToI32(FloatMath.roundToInt32(FloatMath.ceil(x + w + pad)) as i64, lower: 0, upper: hiX)
        let y1: i32 = Framebuffer.clampI64ToI32(FloatMath.roundToInt32(FloatMath.ceil(y + h + pad)) as i64, lower: 0, upper: hiY)
        IntegerRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0)
    }

    private fun drawCommand(_ displayList: DisplayList, _ index: u32, damage: IntegerRect, scale: f32) -> u64 {
        let op: u32 = displayList.word(index, 0)
        if op == 0 {
            return 0
        }
        let bounds: IntegerRect = self.commandPixelBounds(displayList, index, damage: damage, scale: scale)
        if bounds.isEmpty {
            return 0
        }
        if op == 6 {
            return self.drawGlyphCommand(displayList, index, bounds: bounds, scale: scale)
        }
        if op == 7 {
            return self.drawArcCommand(displayList, index, bounds: bounds, scale: scale)
        }
        self.shadeSignedDistance(displayList, index, bounds: bounds, scale: scale)
    }

    private fun drawArcCommand(_ displayList: DisplayList, _ index: u32, bounds: IntegerRect, scale: f32) -> u64 {
        let cx: f32 = (displayList.float32Word(index, 1) + displayList.float32Word(index, 3) * 0.5) * scale
        let cy: f32 = (displayList.float32Word(index, 2) + displayList.float32Word(index, 4) * 0.5) * scale
        let th: f32 = FloatMath.max(displayList.float32Word(index, 7) * scale, 1.0)
        let minDim: f32 = FloatMath.min(displayList.float32Word(index, 3), displayList.float32Word(index, 4)) * scale
        let rad: f32 = FloatMath.max(minDim * 0.5 - th * 0.5, 1.0)
        let sweep: f32 = FloatMath.clamp(displayList.float32Word(index, 8), lower: 0.0, upper: 1.0) * 6.2831853
        let c0: u32 = displayList.word(index, 5)
        let c1: u32 = displayList.word(index, 6)
        let x1: i32 = bounds.x + bounds.width
        let y1: i32 = bounds.y + bounds.height
        var count: u64 = 0
        var py: i32 = bounds.y
        while py < y1 limit 32_768 {
            let dy: f32 = (py as f32) + 0.5 - cy
            var px: i32 = bounds.x
            while px < x1 limit 32_768 {
                let dx: f32 = (px as f32) + 0.5 - cx
                let dist: f32 = FloatMath.abs(FloatMath.sqrt(dx * dx + dy * dy) - rad) - th * 0.5
                let cov: f32 = FloatMath.clamp(0.5 - dist, lower: 0.0, upper: 1.0)
                if cov > 0.001 {
                    let ang: f32 = FloatMath.atan2(dx, 0.0 - dy)
                    let normAng: f32 = ang < 0.0 ? (ang + 6.2831853) : ang
                    let col: u32 = (sweep > 0.001 && normAng <= sweep) ? c0 : c1
                    self.set(px as u32, py as u32, SignedDistance.blend(col, cov, self.get(px as u32, py as u32)))
                    count +%= 1
                }
                px +%= 1
            }
            py +%= 1
        }
        count
    }

    private static fun writePixelFast(pix: inout *u32, off: u64, rowCol: u32, opaque: bool) spec { effects unsafe } {
        pix[off] = opaque ? rowCol : SignedDistance.blend(rowCol, 1.0, pix[off])
    }
    private fun shadeCircleFast(_ s: ShadeShape, bounds: IntegerRect) -> u64 {
        let r: f32 = FloatMath.min(s.radius, FloatMath.min(s.halfW, s.halfH))
        let capX: f32 = FloatMath.max(s.halfW - r, 0.0)
        let capY: f32 = FloatMath.max(s.halfH - r, 0.0)
        let rIn: f32 = FloatMath.max(r - 1.0, 0.0)
        let rIn2: f32 = rIn * rIn
        let rOut2: f32 = (r + 1.0) * (r + 1.0)
        let x1: i32 = bounds.x + bounds.width
        let y1: i32 = bounds.y + bounds.height
        var pix: *u32 = self.pixels
        let fbW = self.width as u64
        var count: u64 = 0
        var py: i32 = bounds.y
        while py < y1 limit 32_768 {
            let dy: f32 = FloatMath.max(FloatMath.abs((py as f32) + 0.5 - (s.y + s.halfH)) - capY, 0.0)
            let dy2: f32 = dy * dy
            let rowCol: u32 = s.op == 5 ? SignedDistance.mixColor(s.c0, s.c1, FloatMath.clamp(((py as f32) + 0.5 - s.y) / FloatMath.max(s.h, 1.0), lower: 0.0, upper: 1.0)) : s.c0
            let rowOpaque: bool = (rowCol & 255) == 255
            let rowBase: u64 = (py as u64) *% fbW
            var px: i32 = bounds.x
            while px < x1 limit 32_768 {
                let dx: f32 = FloatMath.max(FloatMath.abs((px as f32) + 0.5 - (s.x + s.halfW)) - capX, 0.0)
                let d2: f32 = dx * dx + dy2
                if d2 <= rIn2 {
                    unsafe { Framebuffer.writePixelFast(&pix, off: rowBase +% (px as u64), rowCol: rowCol, opaque: rowOpaque) }
                    count +%= 1
                } else if d2 <= rOut2 {
                    let cov: f32 = FloatMath.clamp(0.5 - (FloatMath.sqrt(d2) - r), lower: 0.0, upper: 1.0)
                    let off: u64 = rowBase +% (px as u64)
                    unsafe { pix[off] = SignedDistance.blend(rowCol, cov, pix[off]) }
                    count +%= 1
                }
                px +%= 1
            }
            py +%= 1
        }
        count
    }
    private static fun shadeRowPixels(pix: inout *u32, rowBase: u64, _ s: ShadeShape, x0: i32, x1: i32, fy: f32, rowCol: u32) -> u64 spec { effects unsafe } {
        let afy: f32 = FloatMath.abs(fy)
        let rowOpaque: bool = (rowCol & 255) == 255
        let edgeW: f32 = FloatMath.max(s.halfW - 1.0, 0.0)
        let edgeH: f32 = FloatMath.max(s.halfH - 1.0, 0.0)
        var count: u64 = 0
        var px: i32 = x0
        while px < x1 limit 32_768 {
            let fx: f32 = (px as f32) + 0.5 - (s.x + s.halfW)
            let afx: f32 = FloatMath.abs(fx)
            let off: u64 = rowBase +% (px as u64)
            if s.solidFill && ((afy <= s.innerHH && afx <= edgeW) || (afx <= s.innerHW && afy <= edgeH)) {
                Framebuffer.writePixelFast(&pix, off: off, rowCol: rowCol, opaque: rowOpaque)
            } else {
                let dist: f32 = (afy <= s.innerHH) ? (afx - s.halfW)
                : ((afx <= s.innerHW) ? (afy - s.halfH) : CornerSDF.evaluate(fx, fy, s.halfW, s.halfH, s.radius, mode: s.cornerMode, exponent: s.cornerExp))
                let cov: f32 = SignedDistance.coverage(s.op, dist, s.param)
                if cov > 0.001 {
                    pix[off] = SignedDistance.blend(rowCol, cov, pix[off])
                }
            }
            count +%= 1
            px +%= 1
        }
        count
    }
    private fun shadeSignedDistance(_ displayList: DisplayList, _ index: u32, bounds: IntegerRect, scale: f32) -> u64 {
        let op: u32 = displayList.word(index, 0)
        let w: f32 = displayList.float32Word(index, 3) * scale
        let h: f32 = displayList.float32Word(index, 4) * scale
        let radius: f32 = displayList.float32Word(index, 7) * scale
        let mode: u32 = displayList.word(index, 13)
        let inset: f32 = radius * (mode == 0 ? 1.53 : 1.0)
        let s = ShadeShape(
            op: op, x: displayList.float32Word(index, 1) * scale, y: displayList.float32Word(index, 2) * scale, w: w, h: h,
            halfW: w * 0.5, halfH: h * 0.5, c0: displayList.word(index, 5), c1: displayList.word(index, 6),
            radius: radius, param: displayList.float32Word(index, 8) * scale, cornerMode: mode, cornerExp: displayList.float32Word(index, 15),
            innerHW: FloatMath.max(w * 0.5 - inset - 1.0, 0.0), innerHH: FloatMath.max(h * 0.5 - inset - 1.0, 0.0), solidFill: op == 1 || op == 2 || op == 5
        )
        if s.solidFill && mode != 2 && radius >= FloatMath.min(s.halfW, s.halfH) - 0.5 && radius > 0.5 {
            return self.shadeCircleFast(s, bounds: bounds)
        }
        let x1: i32 = bounds.x + bounds.width
        let y1: i32 = bounds.y + bounds.height
        var pix: *u32 = self.pixels
        var count: u64 = 0
        var py: i32 = bounds.y
        while py < y1 limit 32_768 {
            let fy: f32 = (py as f32) + 0.5 - (s.y + s.halfH)
            let rowCol: u32 = op == 5 ? SignedDistance.mixColor(s.c0, s.c1, FloatMath.clamp(((py as f32) + 0.5 - s.y) / FloatMath.max(h, 1.0), lower: 0.0, upper: 1.0)) : s.c0
            count +%= unsafe { Framebuffer.shadeRowPixels(&pix, rowBase: (py as u64) *% (self.width as u64), s, x0: bounds.x, x1: x1, fy: fy, rowCol: rowCol) }
            py +%= 1
        }
        count
    }

    private static fun sampleGlyphBit(bits: u64, u: f32, v: f32, sourceW: u32, sourceH: u32) -> bool {
        if u < 0.0 || u >= 1.0 || v < 0.0 || v >= 1.0 {
            return false
        }
        let row = FloatMath.floor(v * (sourceH as f32)) as u32
        let col = FloatMath.floor(u * (sourceW as f32)) as u32
        if row >= 7 || col >= 5 {
            return false
        }
        ((bits >> (((6 - row) as u64) * 5 + ((4 - col) as u64))) & 1) != 0
    }

    private fun drawGlyphCommand(_ displayList: DisplayList, _ index: u32, bounds: IntegerRect, scale: f32) -> u64 {
        let x: f32 = displayList.float32Word(index, 1) * scale
        let y: f32 = displayList.float32Word(index, 2) * scale
        let w: f32 = displayList.float32Word(index, 3) * scale
        let h: f32 = displayList.float32Word(index, 4) * scale
        let color: u32 = displayList.word(index, 5)
        let aux: u32 = displayList.word(index, 13)
        let atlas: u32 = displayList.word(index, 14)
        let sourceW: u32 = aux >> 16
        let sourceH: u32 = aux & 0xFFFF
        if sourceW == 0 || sourceH == 0 || w <= 0.0 || h <= 0.0 {
            return 0
        }
        let bits: u64 = BuiltinFont5x7.bitmap(((((atlas & 0xFFFF) >> 3) << 4) | ((atlas >> 19) & 15)) as u8)
        if bits == 0 {
            return 0
        }
        let x1: i32 = bounds.x + bounds.width
        let y1: i32 = bounds.y + bounds.height
        var count: u64 = 0
        var py: i32 = bounds.y
        while py < y1 limit 32_768 {
            let v: f32 = ((py as f32) - y) / h
            var px: i32 = bounds.x
            while px < x1 limit 32_768 {
                let u: f32 = ((px as f32) - x) / w
                if Framebuffer.sampleGlyphBit(bits: bits, u: u, v: v, sourceW: sourceW, sourceH: sourceH) {
                    self.set(px as u32, py as u32, SignedDistance.blend(color, 1.0, self.get(px as u32, py as u32)))
                    count +%= 1
                }
                px +%= 1
            }
            py +%= 1
        }
        count
    }
}

suite "al.std.graphics.render.raster headless CPU SDF rasterizer" {
    test "draws squircle, enforces embedded clip scissor, and renders glyphs deterministically" {
        let displayList = DisplayList(capacity: 16)
        let framebuffer = Framebuffer(width: 64, height: 64)
        displayList.reset(width: 64.0, height: 64.0)
        displayList.pushClip(Rect(x: 8.0, y: 8.0, width: 32.0, height: 48.0))
        let _ok: bool = displayList.squircle(Rect(x: 8.0, y: 8.0, width: 48.0, height: 48.0), color: 0x0A84_FFFF, radius: 12.0)
        displayList.popClip()
        let _textW: f32 = GlyphAtlas.drawText(displayList, "A", x: 12.0, y: 12.0, scale: 2.0, color: 0xFFFF_FFFF)
        framebuffer.clear(0x1C1C_1EFF)
        let shaded: u64 = framebuffer.draw(displayList, damage: IntegerRect(x: 0, y: 0, width: 64, height: 64), scale: 1.0)
        expect(shaded > 0)
        expect(framebuffer.get(24, 32) == 0x0A84_FFFF)
        expect(framebuffer.get(50, 32) == 0x1C1C_1EFF)
        expect(framebuffer.fnv1aHash() != 0)
    }
}
