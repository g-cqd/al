/// Fast separable downsampled CPU box blur & material pre-shader (`al.std.graphics.render.cpu_blur`).
mod al.std.graphics.render.cpu_blur

use al.std.math.float_math
use al.std.graphics.render.material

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

    /// Separable horizontal O(W*H) running-sum box blur over `RGBA8` `src -> dst`.
    pub static fun boxBlurH(_ src: u64, _ dst: u64, w: u32, h: u32, rad: i32) spec { effects unsafe } {
        let invSpan: f32 = 1.0 / ((rad * 2 + 1) as f32)
        let maxX: i32 = (w as i32) - 1
        for y in 0..(h as usize) {
            let rowOff: u64 = (y as u64) * (w as u64)
            var sR: i32 = 0
            var sG: i32 = 0
            var sB: i32 = 0
            var k: i32 = 0 - rad
            for k <= rad limit 64 {
                let p: u32 = UnsafeRawBuffer.load<u32>(src, at: rowOff +% ((k < 0 ? 0 : (k > maxX ? maxX : k)) as u64))
                sR = sR +% (((p >> 24) & 255) as i32)
                sG = sG +% (((p >> 16) & 255) as i32)
                sB = sB +% (((p >> 8) & 255) as i32)
                k = k +% 1
            }
            for x in 0..(w as usize) {
                let out: u32 = ((CPUBlur.clampU8((sR as f32) * invSpan)) << 24)
                    | ((CPUBlur.clampU8((sG as f32) * invSpan)) << 16)
                    | ((CPUBlur.clampU8((sB as f32) * invSpan)) << 8) | 255
                UnsafeRawBuffer.store<u32>(dst, at: rowOff +% (x as u64), out)
                let pRem: u32 = UnsafeRawBuffer.load<u32>(src, at: rowOff +% (((x as i32) - rad < 0 ? 0 : (x as i32) - rad) as u64))
                let addX: i32 = (x as i32) + rad + 1
                let pAdd: u32 = UnsafeRawBuffer.load<u32>(src, at: rowOff +% ((addX > maxX ? maxX : addX) as u64))
                sR = sR +% (((pAdd >> 24) & 255) as i32) -% (((pRem >> 24) & 255) as i32)
                sG = sG +% (((pAdd >> 16) & 255) as i32) -% (((pRem >> 16) & 255) as i32)
                sB = sB +% (((pAdd >> 8) & 255) as i32) -% (((pRem >> 8) & 255) as i32)
            }
        }
    }

    /// Separable vertical O(W*H) running-sum box blur over `RGBA8` `src -> dst`.
    pub static fun boxBlurV(_ src: u64, _ dst: u64, w: u32, h: u32, rad: i32) spec { effects unsafe } {
        let invSpan: f32 = 1.0 / ((rad * 2 + 1) as f32)
        let maxY: i32 = (h as i32) - 1
        for x in 0..(w as usize) {
            var sR: i32 = 0
            var sG: i32 = 0
            var sB: i32 = 0
            var k: i32 = 0 - rad
            for k <= rad limit 64 {
                let cy: i32 = k < 0 ? 0 : (k > maxY ? maxY : k)
                let p: u32 = UnsafeRawBuffer.load<u32>(src, at: (cy as u64) * (w as u64) +% (x as u64))
                sR = sR +% (((p >> 24) & 255) as i32)
                sG = sG +% (((p >> 16) & 255) as i32)
                sB = sB +% (((p >> 8) & 255) as i32)
                k = k +% 1
            }
            for y in 0..(h as usize) {
                let out: u32 = ((CPUBlur.clampU8((sR as f32) * invSpan)) << 24)
                    | ((CPUBlur.clampU8((sG as f32) * invSpan)) << 16)
                    | ((CPUBlur.clampU8((sB as f32) * invSpan)) << 8) | 255
                UnsafeRawBuffer.store<u32>(dst, at: (y as u64) * (w as u64) +% (x as u64), out)
                let pRem: u32 = UnsafeRawBuffer.load<u32>(src, at: (((y as i32) - rad < 0 ? 0 : (y as i32) - rad) as u64) * (w as u64) +% (x as u64))
                let addY: i32 = (y as i32) + rad + 1
                let pAdd: u32 = UnsafeRawBuffer.load<u32>(src, at: ((addY > maxY ? maxY : addY) as u64) * (w as u64) +% (x as u64))
                sR = sR +% (((pAdd >> 24) & 255) as i32) -% (((pRem >> 24) & 255) as i32)
                sG = sG +% (((pAdd >> 16) & 255) as i32) -% (((pRem >> 16) & 255) as i32)
                sB = sB +% (((pAdd >> 8) & 255) as i32) -% (((pRem >> 8) & 255) as i32)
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
