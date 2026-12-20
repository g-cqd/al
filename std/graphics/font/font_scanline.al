/// Analytical non-zero winding scanline area-coverage rasterizer (`al.std.graphics.font.font_scanline`).
mod al.std.graphics.font.font_scanline

use al.std.graphics.font.font_scratch
use al.std.math.float_math
use al.std.math.geometry

/// Analytical non-zero winding scanline area-coverage rasterizer (outputs crisp `R8` coverage bytes).
pub struct TrueTypeRasterizer: Sendable {
    private static fun addPixelArea(_ scanBuf: u64, col: u64, area: f32, signedDy: f32) spec { effects unsafe } {
        let base: u64 = col << 1
        UnsafeRawBuffer.store<f32>(scanBuf, at: base, UnsafeRawBuffer.load<f32>(scanBuf, at: base) + area)
        UnsafeRawBuffer.store<f32>(
            scanBuf, at: base +% 1, UnsafeRawBuffer.load<f32>(scanBuf, at: base +% 1) + (signedDy - area)
        )
    }

    private static fun accumulateSpan(_ scanBuf: u64, ix0: i32, ix1: i32, xLeft: f32, xRight: f32, signedDy: f32) spec { effects unsafe } {
        if ix0 == ix1 {
            let rf: f32 = FloatMath.clamp(((ix0 as f32) + 1.0) - (xLeft + xRight) * 0.5, lower: 0.0, upper: 1.0)
            TrueTypeRasterizer.addPixelArea(scanBuf, col: ix0 as u64, area: signedDy * rf, signedDy: signedDy)
            return
        }
        let invSpan: f32 = signedDy / (xRight - xLeft)
        var col: i32 = ix0
        for col <= ix1 limit 512 {
            let cf: f32 = col as f32
            let pL: f32 = FloatMath.max(xLeft, cf)
            let pR: f32 = FloatMath.min(xRight, cf + 1.0)
            if pR > pL {
                let sdy: f32 = (pR - pL) * invSpan
                let rf: f32 = FloatMath.clamp((cf + 1.0) - (pL + pR) * 0.5, lower: 0.0, upper: 1.0)
                TrueTypeRasterizer.addPixelArea(scanBuf, col: col as u64, area: sdy * rf, signedDy: sdy)
            }
            col = col +% 1
        }
    }

    private static fun accumulateRow(_ scanBuf: u64, width: u32, x0: f32, y0: f32, x1: f32, y1: f32, rowY: f32) spec { effects unsafe } {
        // Keeps `FixedPoint.clamp`'s `lower <= upper` true locally (`maxCol = width - 1`), not only via the caller.
        if width == 0 {
            return
        }
        let inv: bool = y1 < y0
        let sy0: f32 = inv ? y1 : y0
        let sy1: f32 = inv ? y0 : y1
        if sy1 <= rowY || sy0 >= rowY + 1.0 {
            return
        }
        let cy0: f32 = FloatMath.max(sy0, rowY)
        let dy: f32 = FloatMath.min(sy1, rowY + 1.0) - cy0
        if dy <= 0.00001 {
            return
        }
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
        if xLeft >= (width as f32) {
            return
        }
        let maxCol: i32 = (width as i32) -% 1
        TrueTypeRasterizer.accumulateSpan(
            scanBuf,
            ix0: FixedPoint.clamp(FloatMath.roundToInt32(FloatMath.floor(xLeft)), lower: 0, upper: maxCol),
            ix1: FixedPoint.clamp(FloatMath.roundToInt32(FloatMath.floor(xRight)), lower: 0, upper: maxCol),
            xLeft: xLeft, xRight: xRight, signedDy: sdy
        )
    }

    private static fun validRasterBounds(
        atlasPtr: u64, edgeCount: u32, maxWidth: u32, atlasWidth: u32, dstX: u32, dstY: u32, width: u32, height: u32, atlasHeight: u32
    ) -> bool {
        let nonEmpty: bool = atlasPtr != 0 && edgeCount != 0 && width != 0 && height != 0 && width <= maxWidth
        nonEmpty && dstX <= atlasWidth && width <= atlasWidth -% dstX && dstY <= atlasHeight && height <= atlasHeight -% dstY
    }

    /// Rasterizes `edgeCount` flattened edges into an `R8` (`1` byte/pixel) atlas at `(dstX, dstY)`.
    pub static fun rasterizeR8(
        _ scratch: GlyphRasterScratch, edgeCount: u32, atlasPtr: u64, atlasWidth: u32,
        dstX: u32, dstY: u32, width: u32, height: u32, atlasHeight: u32 = 2048
    ) spec { effects unsafe } {
        if !TrueTypeRasterizer.validRasterBounds(
            atlasPtr: atlasPtr, edgeCount: edgeCount, maxWidth: scratch.maxWidth,
            atlasWidth: atlasWidth, dstX: dstX, dstY: dstY, width: width, height: height, atlasHeight: atlasHeight
        ) { return }
        let eb: u64 = scratch.rawEdges()
        let sb: u64 = scratch.rawScan()
        let w2: usize = (width as usize) << 1
        let aw64: u64 = atlasWidth as u64
        let dx64: u64 = dstX as u64
        let dy64: u64 = dstY as u64
        for row in 0..(height as usize) {
            for c in 0..w2 {
                UnsafeRawBuffer.store<f32>(sb, at: c as u64, 0.0)
            }
            let rowY: f32 = row as f32
            for e in 0..(edgeCount as usize) {
                let b: u64 = (e as u64) << 2
                TrueTypeRasterizer.accumulateRow(
                    sb, width: width,
                    x0: UnsafeRawBuffer.load<f32>(eb, at: b),
                    y0: UnsafeRawBuffer.load<f32>(eb, at: b +% 1),
                    x1: UnsafeRawBuffer.load<f32>(eb, at: b +% 2),
                    y1: UnsafeRawBuffer.load<f32>(eb, at: b +% 3),
                    rowY: rowY
                )
            }
            var winding: f32 = 0.0
            let rowBase: u64 = (dy64 +% (row as u64)) *% aw64 +% dx64
            for col in 0..(width as usize) {
                let cb: u64 = (col as u64) << 1
                let cov: f32 = winding + UnsafeRawBuffer.load<f32>(sb, at: cb)
                winding = cov + UnsafeRawBuffer.load<f32>(sb, at: cb +% 1)
                let px: u8 = (FloatMath.clamp(FloatMath.abs(cov), lower: 0.0, upper: 1.0) * 255.0 + 0.5) as u8
                UnsafeRawBuffer.store<u8>(atlasPtr, at: rowBase +% (col as u64), px)
            }
        }
    }
}
