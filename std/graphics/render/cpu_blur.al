/// Fast separable downsampled CPU box blur & material pre-shader (`al.std.graphics.render.cpu_blur`).
mod al.std.graphics.render.cpu_blur

use al.std.graphics.render.material
use al.std.math.float_math

/// Separable O(W*H) horizontal/vertical box blur & pre-shading helpers for `CPUMaterialRenderer`.
pub struct CPUBlur: Sendable {
    /// Clamps a float channel `[0..255]` to `u32`.
    pub static fun clampU8(_ v: f32) -> u32 {
        let i: i32 = FloatMath.roundToInt32(FloatMath.clamp(v, lower: 0.0, upper: 255.0))
        (i < 0 ? 0 : (i > 255 ? 255 : i)) as u32
    }

    /// Integer fixed-point `0..256` RGB color blend (`(a*(256-w) + b*w) >> 8`).
    pub static fun fastMix(_ a: u32, _ b: u32, w256: u32) -> u32 {
        let inv: u32 = 256 -% w256
        let r: u32 = (((a >> 24) & 255) *% inv +% ((b >> 24) & 255) *% w256) >> 8
        let g: u32 = (((a >> 16) & 255) *% inv +% ((b >> 16) & 255) *% w256) >> 8
        let bl: u32 = (((a >> 8) & 255) *% inv +% ((b >> 8) & 255) *% w256) >> 8
        (r << 24) | (g << 16) | (bl << 8) | 255
    }

    private static fun clampIndex(_ v: i32, maxVal: i32) -> u64 {
        (v < 0 ? 0 : (v > maxVal ? maxVal : v)) as u64
    }

    private static fun packRgbFixed(sR: u32, sG: u32, sB: u32, inv16: u32) -> u32 {
        let r: u32 = (sR *% inv16 +% 32_768) >> 16
        let g: u32 = (sG *% inv16 +% 32_768) >> 16
        let b: u32 = (sB *% inv16 +% 32_768) >> 16
        ((r > 255 ? 255 : r) << 24) | ((g > 255 ? 255 : g) << 16) | ((b > 255 ? 255 : b) << 8) | 255
    }

    /// Typed-pointer separable horizontal O(W*H) running-sum box blur over `RGBA8` `src -> dst`.
    pub static fun boxBlurHPixels(_ src: *u32, _ dst: *inout u32, w: u32, h: u32, rad: i32) spec { effects unsafe } {
        if w == 0 || h == 0 || rad < 0 {
            return
        }
        let span: u32 = ((rad *% 2) +% 1) as u32
        let inv16: u32 = (65_536 +% (span / 2)) / span
        let maxX: i32 = (w as i32) - 1
        for y in 0..(h as usize) {
            let rowOff: u64 = (y as u64) * (w as u64)
            var sR: u32 = 0
            var sG: u32 = 0
            var sB: u32 = 0
            var k: i32 = 0 - rad
            for k <= rad limit 64 {
                let p: u32 = src[rowOff +% CPUBlur.clampIndex(k, maxVal: maxX)]
                sR = sR +% ((p >> 24) & 255)
                sG = sG +% ((p >> 16) & 255)
                sB = sB +% ((p >> 8) & 255)
                k = k +% 1
            }
            for x in 0..(w as usize) {
                dst[rowOff +% (x as u64)] = CPUBlur.packRgbFixed(sR: sR, sG: sG, sB: sB, inv16: inv16)
                let pRem: u32 = src[rowOff +% CPUBlur.clampIndex((x as i32) - rad, maxVal: maxX)]
                let pAdd: u32 = src[rowOff +% CPUBlur.clampIndex((x as i32) + rad + 1, maxVal: maxX)]
                sR = sR +% ((pAdd >> 24) & 255) -% ((pRem >> 24) & 255)
                sG = sG +% ((pAdd >> 16) & 255) -% ((pRem >> 16) & 255)
                sB = sB +% ((pAdd >> 8) & 255) -% ((pRem >> 8) & 255)
            }
        }
    }

    /// Address-based wrapper for `boxBlurHPixels` (legacy `u64` buffer handles).
    pub static fun boxBlurH(_ src: u64, _ dst: u64, w: u32, h: u32, rad: i32) spec { effects unsafe } {
        let sPtr: *u32 = UnsafeRawBuffer.u64ToPointer(src) as *u32
        let dPtr: *inout u32 = UnsafeRawBuffer.u64ToPointer(dst) as *inout u32
        CPUBlur.boxBlurHPixels(sPtr, dPtr, w: w, h: h, rad: rad)
    }

    /// Typed-pointer separable vertical O(W*H) running-sum box blur over `RGBA8` `src -> dst` in row-major order.
    pub static fun boxBlurVPixels(_ src: *u32, _ dst: *inout u32, w: u32, h: u32, rad: i32) spec { effects unsafe } {
        if w == 0 || h == 0 || rad < 0 {
            return
        }
        let span: u32 = ((rad *% 2) +% 1) as u32
        let inv16: u32 = (65_536 +% (span / 2)) / span
        let maxY: i32 = (h as i32) - 1
        let wu: usize = w as usize
        let w64: u64 = w as u64
        var acc = Span<u32>.allocate(count: wu *% 3)
        defer {
            acc.deallocate()
        }
        var k: i32 = 0 - rad
        for k <= rad limit 64 {
            let rowOff: u64 = CPUBlur.clampIndex(k, maxVal: maxY) *% w64
            for x in 0..wu {
                let p: u32 = src[rowOff +% (x as u64)]
                let bx: usize = x *% 3
                acc[bx] = acc[bx] +% ((p >> 24) & 255)
                acc[bx +% 1] = acc[bx +% 1] +% ((p >> 16) & 255)
                acc[bx +% 2] = acc[bx +% 2] +% ((p >> 8) & 255)
            }
            k = k +% 1
        }
        for y in 0..(h as usize) {
            let dstRow: u64 = (y as u64) *% w64
            let remRow: u64 = CPUBlur.clampIndex((y as i32) - rad, maxVal: maxY) *% w64
            let addRow: u64 = CPUBlur.clampIndex((y as i32) + rad + 1, maxVal: maxY) *% w64
            for x in 0..wu {
                let bx: usize = x *% 3
                let sR: u32 = acc[bx]
                let sG: u32 = acc[bx +% 1]
                let sB: u32 = acc[bx +% 2]
                dst[dstRow +% (x as u64)] = CPUBlur.packRgbFixed(sR: sR, sG: sG, sB: sB, inv16: inv16)
                let pRem: u32 = src[remRow +% (x as u64)]
                let pAdd: u32 = src[addRow +% (x as u64)]
                acc[bx] = sR +% ((pAdd >> 24) & 255) -% ((pRem >> 24) & 255)
                acc[bx +% 1] = sG +% ((pAdd >> 16) & 255) -% ((pRem >> 16) & 255)
                acc[bx +% 2] = sB +% ((pAdd >> 8) & 255) -% ((pRem >> 8) & 255)
            }
        }
    }

    /// Address-based wrapper for `boxBlurVPixels` (legacy `u64` buffer handles).
    pub static fun boxBlurV(_ src: u64, _ dst: u64, w: u32, h: u32, rad: i32) spec { effects unsafe } {
        let sPtr: *u32 = UnsafeRawBuffer.u64ToPointer(src) as *u32
        let dPtr: *inout u32 = UnsafeRawBuffer.u64ToPointer(dst) as *inout u32
        CPUBlur.boxBlurVPixels(sPtr, dPtr, w: w, h: h, rad: rad)
    }

    /// Pre-shades a downsampled backdrop buffer in-place via typed `*inout u32` pointer.
    pub static fun preShadePixels(_ buf: *inout u32, count: usize, mat: SurfaceMaterial) spec { effects unsafe } {
        let ta: f32 = ((mat.tintRGBA & 255) as f32) / 255.0
        let tr: f32 = ((((mat.tintRGBA >> 24) & 255) as f32) / 255.0) * ta
        let tg: f32 = ((((mat.tintRGBA >> 16) & 255) as f32) / 255.0) * ta
        let tb: f32 = ((((mat.tintRGBA >> 8) & 255) as f32) / 255.0) * ta
        let invTa: f32 = 1.0 - ta
        for i in 0..count {
            let bg: u32 = buf[i]
            var r: f32 = (((bg >> 24) & 255) as f32) / 255.0
            var g: f32 = (((bg >> 16) & 255) as f32) / 255.0
            var b: f32 = (((bg >> 8) & 255) as f32) / 255.0
            let luma: f32 = 0.2126 * r + 0.7152 * g + 0.0722 * b
            let veil: f32 = mat.veilLift * (1.0 - 0.72 * luma)
            r = FloatMath.clamp(luma + (r - luma) * mat.saturation + veil, lower: 0.0, upper: 1.0) * invTa + tr
            g = FloatMath.clamp(luma + (g - luma) * mat.saturation + veil, lower: 0.0, upper: 1.0) * invTa + tg
            b = FloatMath.clamp(luma + (b - luma) * mat.saturation + veil, lower: 0.0, upper: 1.0) * invTa + tb
            buf[i] = ((CPUBlur.clampU8(r * 255.0)) << 24)
                | ((CPUBlur.clampU8(g * 255.0)) << 16)
                | ((CPUBlur.clampU8(b * 255.0)) << 8) | 255
        }
    }

    /// Address-based wrapper for `preShadePixels` (legacy `u64` buffer handle).
    pub static fun preShade(_ buf: u64, count: usize, mat: SurfaceMaterial) spec { effects unsafe } {
        let p: *inout u32 = UnsafeRawBuffer.u64ToPointer(buf) as *inout u32
        CPUBlur.preShadePixels(p, count: count, mat: mat)
    }
}

suite "CPUBlur Separable Box Blur & Pre-Shade" {
    test "boxBlurHPixels, boxBlurVPixels, and preShadePixels operate via *u32 / *inout u32 pointers" {
        var src = Span<u32>(capacity: 16)
        var dst = Span<u32>(capacity: 16)
        for i in 0..16 { src[i] = 0x4080_C0FF }
        unsafe {
            CPUBlur.boxBlurHPixels(src.rawPtr, dst.rawPtr, w: 4, h: 4, rad: 1)
            CPUBlur.boxBlurVPixels(dst.rawPtr, src.rawPtr, w: 4, h: 4, rad: 1)
            CPUBlur.preShadePixels(src.rawPtr, count: 16, mat: SurfaceMaterial.clearGlass())
        }
        expect(dst[0] == 0x4080_C0FF && dst[15] == 0x4080_C0FF)
        expect((src[0] & 0xFF) == 0xFF && (src[15] & 0xFF) == 0xFF)
    }
}
