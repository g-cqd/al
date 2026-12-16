/// Analytical non-zero winding scanline area-coverage rasterizer (`al.std.graphics.font.font_scanline`).
mod al.std.graphics.font.font_scanline

use al.std.math.float_math
use al.std.graphics.font.font_scratch
use al.std.math.geometry

/// Analytical non-zero winding scanline area-coverage rasterizer (outputs crisp `R8` coverage bytes).
pub struct TrueTypeRasterizer {
    private fun addPixelArea(_ scanBuf: u64, col: u64, area: f32, signedDy: f32) spec { effects unsafe } {
        UnsafeRawBuffer.store<f32>(scanBuf, at: col * 2, UnsafeRawBuffer.load<f32>(scanBuf, at: col * 2) + area)
        UnsafeRawBuffer.store<f32>(scanBuf, at: col * 2 + 1, UnsafeRawBuffer.load<f32>(scanBuf, at: col * 2 + 1) + (signedDy - area))
    }

    private fun accumulateSpan(_ scanBuf: u64, ix0: i32, ix1: i32, xLeft: f32, xRight: f32, signedDy: f32) spec { effects unsafe } {
        if ix0 == ix1 {
            let rf: f32 = FloatMath.clamp(((ix0 as f32) + 1.0) - (xLeft + xRight) * 0.5, lower: 0.0, upper: 1.0)
            TrueTypeRasterizer.addPixelArea(scanBuf, col: ix0 as u64, area: signedDy * rf, signedDy: signedDy)
            return
        }
        let xSpan: f32 = xRight - xLeft
        var col: i32 = ix0
        for col <= ix1 limit 512 {
            let pL: f32 = FloatMath.max(xLeft, col as f32)
            let pR: f32 = FloatMath.min(xRight, (col as f32) + 1.0)
            if pR > pL {
                let sdy: f32 = signedDy * ((pR - pL) / xSpan)
                let rf: f32 = FloatMath.clamp(((col as f32) + 1.0) - (pL + pR) * 0.5, lower: 0.0, upper: 1.0)
                TrueTypeRasterizer.addPixelArea(scanBuf, col: col as u64, area: sdy * rf, signedDy: sdy)
            }
            col += 1
        }
    }

    private fun accumulateRow(_ scanBuf: u64, width: u32, x0: f32, y0: f32, x1: f32, y1: f32, rowY: f32) spec { effects unsafe } {
        let inv: bool = y1 < y0
        let sy0: f32 = inv ? y1 : y0
        let sy1: f32 = inv ? y0 : y1
        if sy1 <= rowY || sy0 >= rowY + 1.0 { return }
        let cy0: f32 = FloatMath.max(sy0, rowY)
        let dy: f32 = FloatMath.min(sy1, rowY + 1.0) - cy0
        if dy <= 0.00001 { return }
        let sx0: f32 = inv ? x1 : x0
        let sx1: f32 = inv ? x0 : x1
        let invSpan: f32 = 1.0 / (sy1 - sy0)
        let rx0: f32 = sx0 + (sx1 - sx0) * ((cy0 - sy0) * invSpan)
        let rx1: f32 = sx0 + (sx1 - sx0) * ((cy0 + dy - sy0) * invSpan)
        let xLeft: f32 = FloatMath.min(rx0, rx1)
        let xRight: f32 = FloatMath.max(rx0, rx1)
        let sdy: f32 = (inv ? -1.0 : 1.0) * dy
        if xRight <= 0.0 {
            UnsafeRawBuffer.store<f32>(scanBuf, at: 0, UnsafeRawBuffer.load<f32>(scanBuf, at: 0) + sdy)
            return
        }
        if xLeft >= (width as f32) { return }
        let maxCol: i32 = (width as i32) - 1
        TrueTypeRasterizer.accumulateSpan(
            scanBuf,
            ix0: FixedPoint.clamp(FloatMath.roundToInt32(FloatMath.floor(xLeft)), lower: 0, upper: maxCol),
            ix1: FixedPoint.clamp(FloatMath.roundToInt32(FloatMath.floor(xRight)), lower: 0, upper: maxCol),
            xLeft: xLeft, xRight: xRight, signedDy: sdy
        )
    }

    /// Rasterizes `edgeCount` flattened edges into an `R8` (`1` byte/pixel) atlas at `(dstX, dstY)`.
    pub fun rasterizeR8(
        _ scratch: GlyphRasterScratch, edgeCount: u32, atlasPtr: u64, atlasWidth: u32,
        dstX: u32, dstY: u32, width: u32, height: u32, atlasHeight: u32 = 2048
    ) spec { effects unsafe } {
        if atlasPtr == 0 || edgeCount == 0 || width == 0 || height == 0 || width > scratch.maxWidth
            || dstX + width > atlasWidth || dstY + height > atlasHeight { return }
        let eb: u64 = scratch.rawEdges()
        let sb: u64 = scratch.rawScan()
        for row in 0..(height as usize) {
            for c in 0..((width as usize) * 2) { UnsafeRawBuffer.store<f32>(sb, at: c as u64, 0.0) }
            let rowY: f32 = row as f32
            for e in 0..(edgeCount as usize) {
                let b: u64 = (e as u64) * 4
                TrueTypeRasterizer.accumulateRow(
                    sb, width: width, x0: UnsafeRawBuffer.load<f32>(eb, at: b), y0: UnsafeRawBuffer.load<f32>(eb, at: b + 1),
                    x1: UnsafeRawBuffer.load<f32>(eb, at: b + 2), y1: UnsafeRawBuffer.load<f32>(eb, at: b + 3), rowY: rowY
                )
            }
            var winding: f32 = 0.0
            let rowBase: u64 = ((dstY + (row as u32)) as u64) * (atlasWidth as u64) + (dstX as u64)
            for col in 0..(width as usize) {
                let cov: f32 = winding + UnsafeRawBuffer.load<f32>(sb, at: (col as u64) * 2)
                winding = cov + UnsafeRawBuffer.load<f32>(sb, at: (col as u64) * 2 + 1)
                UnsafeRawBuffer.store<u8>(atlasPtr, at: rowBase + (col as u64), (FloatMath.clamp(FloatMath.abs(cov), lower: 0.0, upper: 1.0) * 255.0 + 0.5) as u8)
            }
        }
    }
}
