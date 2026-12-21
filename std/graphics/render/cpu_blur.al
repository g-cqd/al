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

    /// Separable horizontal O(W*H) running-sum box blur over `RGBA8` `src -> dst` (integer fixed-point reciprocal).
    pub static fun boxBlurH(_ src: u64, _ dst: u64, w: u32, h: u32, rad: i32) spec { effects unsafe } {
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
                let p: u32 = UnsafeRawBuffer.load<u32>(src, at: rowOff +% ((k < 0 ? 0 : (k > maxX ? maxX : k)) as u64))
                sR = sR +% ((p >> 24) & 255)
                sG = sG +% ((p >> 16) & 255)
                sB = sB +% ((p >> 8) & 255)
                k = k +% 1
            }
            for x in 0..(w as usize) {
                let r: u32 = (sR *% inv16 +% 32_768) >> 16
                let g: u32 = (sG *% inv16 +% 32_768) >> 16
                let b: u32 = (sB *% inv16 +% 32_768) >> 16
                let out: u32 = ((r > 255 ? 255 : r) << 24) | ((g > 255 ? 255 : g) << 16) | ((b > 255 ? 255 : b) << 8) | 255
                UnsafeRawBuffer.store<u32>(dst, at: rowOff +% (x as u64), out)
                let remX: i32 = (x as i32) - rad
                let pRem: u32 = UnsafeRawBuffer.load<u32>(src, at: rowOff +% ((remX < 0 ? 0 : remX) as u64))
                let addX: i32 = (x as i32) + rad + 1
                let pAdd: u32 = UnsafeRawBuffer.load<u32>(src, at: rowOff +% ((addX > maxX ? maxX : addX) as u64))
                sR = sR +% ((pAdd >> 24) & 255) -% ((pRem >> 24) & 255)
                sG = sG +% ((pAdd >> 16) & 255) -% ((pRem >> 16) & 255)
                sB = sB +% ((pAdd >> 8) & 255) -% ((pRem >> 8) & 255)
            }
        }
    }

    /// Separable vertical O(W*H) running-sum box blur over `RGBA8` `src -> dst` in **row-major** L1-friendly order
    /// with integer fixed-point reciprocal (eliminates column-strided cache/TLB thrashing!).
    pub static fun boxBlurV(_ src: u64, _ dst: u64, w: u32, h: u32, rad: i32) spec { effects unsafe } {
        if w == 0 || h == 0 || rad < 0 {
            return
        }
        let span: u32 = ((rad *% 2) +% 1) as u32
        let inv16: u32 = (65_536 +% (span / 2)) / span
        let maxY: i32 = (h as i32) - 1
        let wu: usize = w as usize
        let w64: u64 = w as u64
        var acc: Span<u32> = Span<u32>.allocate(count: wu *% 3)
        defer {
            acc.deallocate()
        }
        var k: i32 = 0 - rad
        for k <= rad limit 64 {
            let cy: u64 = (k < 0 ? 0 : (k > maxY ? maxY : k)) as u64
            let rowOff: u64 = cy *% w64
            for x in 0..wu {
                let p: u32 = UnsafeRawBuffer.load<u32>(src, at: rowOff +% (x as u64))
                let bx: usize = x *% 3
                acc[bx] = acc[bx] +% ((p >> 24) & 255)
                acc[bx +% 1] = acc[bx +% 1] +% ((p >> 16) & 255)
                acc[bx +% 2] = acc[bx +% 2] +% ((p >> 8) & 255)
            }
            k = k +% 1
        }
        for y in 0..(h as usize) {
            let dstRow: u64 = (y as u64) *% w64
            let remY: i32 = (y as i32) - rad
            let addY: i32 = (y as i32) + rad + 1
            let remRow: u64 = ((remY < 0 ? 0 : remY) as u64) *% w64
            let addRow: u64 = ((addY > maxY ? maxY : addY) as u64) *% w64
            for x in 0..wu {
                let bx: usize = x *% 3
                let sR: u32 = acc[bx]
                let sG: u32 = acc[bx +% 1]
                let sB: u32 = acc[bx +% 2]
                let r: u32 = (sR *% inv16 +% 32_768) >> 16
                let g: u32 = (sG *% inv16 +% 32_768) >> 16
                let b: u32 = (sB *% inv16 +% 32_768) >> 16
                let out: u32 = ((r > 255 ? 255 : r) << 24) | ((g > 255 ? 255 : g) << 16) | ((b > 255 ? 255 : b) << 8) | 255
                UnsafeRawBuffer.store<u32>(dst, at: dstRow +% (x as u64), out)
                let pRem: u32 = UnsafeRawBuffer.load<u32>(src, at: remRow +% (x as u64))
                let pAdd: u32 = UnsafeRawBuffer.load<u32>(src, at: addRow +% (x as u64))
                acc[bx] = sR +% ((pAdd >> 24) & 255) -% ((pRem >> 24) & 255)
                acc[bx +% 1] = sG +% ((pAdd >> 16) & 255) -% ((pRem >> 16) & 255)
                acc[bx +% 2] = sB +% ((pAdd >> 8) & 255) -% ((pRem >> 8) & 255)
            }
        }
    }

    /// Pre-shades a downsampled backdrop buffer in-place (saturation boost + neutral optical veil + tint).
    pub static fun preShade(_ buf: u64, count: usize, mat: SurfaceMaterial) spec { effects unsafe } {
        let ta: f32 = ((mat.tintRGBA & 255) as f32) / 255.0
        let tr: f32 = ((((mat.tintRGBA >> 24) & 255) as f32) / 255.0) * ta
        let tg: f32 = ((((mat.tintRGBA >> 16) & 255) as f32) / 255.0) * ta
        let tb: f32 = ((((mat.tintRGBA >> 8) & 255) as f32) / 255.0) * ta
        let invTa: f32 = 1.0 - ta
        for i in 0..count {
            let bg: u32 = UnsafeRawBuffer.load<u32>(buf, at: i as u64)
            var r: f32 = (((bg >> 24) & 255) as f32) / 255.0
            var g: f32 = (((bg >> 16) & 255) as f32) / 255.0
            var b: f32 = (((bg >> 8) & 255) as f32) / 255.0
            let luma: f32 = 0.2126 * r + 0.7152 * g + 0.0722 * b
            let veil: f32 = mat.veilLift * (1.0 - 0.72 * luma)
            r = FloatMath.clamp(luma + (r - luma) * mat.saturation + veil, lower: 0.0, upper: 1.0) * invTa + tr
            g = FloatMath.clamp(luma + (g - luma) * mat.saturation + veil, lower: 0.0, upper: 1.0) * invTa + tg
            b = FloatMath.clamp(luma + (b - luma) * mat.saturation + veil, lower: 0.0, upper: 1.0) * invTa + tb
            let out: u32 = ((CPUBlur.clampU8(r * 255.0)) << 24)
            | ((CPUBlur.clampU8(g * 255.0)) << 16)
            | ((CPUBlur.clampU8(b * 255.0)) << 8) | 255
            UnsafeRawBuffer.store<u32>(buf, at: i as u64, out)
        }
    }
}
