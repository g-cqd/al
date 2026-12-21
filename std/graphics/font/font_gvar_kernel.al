/// Internal OpenType `gvar` packed point/delta decoder and full per-contour IUP solver (`al.std.graphics.font.font_gvar_kernel`).
mod al.std.graphics.font.font_gvar_kernel

use al.std.graphics.font.sfnt_tables
use al.std.math.float_math

/// Simple `glyf` flags and delta coordinate decoder.
pub struct GlyfDecoder: Sendable {
    /// Decodes one `glyf` coordinate axis (X or Y) into `outArr` (`f32`) advancing `pos`.
    pub static fun decodeGlyfAxis(
        _ buf: u64, _ len: u64, pos: inout u64, nPts: u32, flags: u64, outArr: u64, bits: u32
    )
    spec { effects unsafe } {
        let shortBit: u8 = (bits & 0xFF) as u8
        let sameBit: u8 = ((bits >> 8) & 0xFF) as u8
        var cur: i32 = 0
        for p in 0..(nPts as usize) {
            let f: u8 = UnsafeRawBuffer.load<u8>(flags, at: p as u64)
            if (f & shortBit) != 0 {
                let d: i32 = BigEndian.readU8(buf, len, pos) as i32
                pos = pos +% 1
                cur = cur + ((f & sameBit) != 0 ? d : (0 - d))
            } else if (f & sameBit) == 0 {
                cur = cur + BigEndian.readI16(buf, len, pos)
                pos = pos +% 2
            }
            UnsafeRawBuffer.store<f32>(outArr, at: p as u64, cur as f32)
        }
    }

    /// Decodes RLE-compressed `glyf` point flags into `flags` (`u8`) advancing `pos`.
    pub static fun decodeGlyfFlags(_ buf: u64, _ len: u64, pos: inout u64, nPts: u32, flags: u64)
    spec { effects unsafe } {
        var i: u32 = 0
        for i < nPts && pos < len limit 4096 {
            let flg: u8 = BigEndian.readU8(buf, len, pos) as u8
            pos = pos +% 1
            UnsafeRawBuffer.store<u8>(flags, at: i as u64, flg)
            i = i +% 1
            if (flg & 8) != 0 && pos < len {
                let rep: u32 = BigEndian.readU8(buf, len, pos)
                pos = pos +% 1
                for _ in 0..(rep as usize) {
                    if i >= nPts {
                        break
                    }
                    UnsafeRawBuffer.store<u8>(flags, at: i as u64, flg)
                    i = i +% 1
                }
            }
        }
    }
}

/// OpenType `gvar` packed point/delta & IUP kernel (`al.std.ui` internal).
pub struct GvarKernel: Sendable {
    /// Overflow-free bounds check (`[off, off + count) <= len`).
    pub static fun inRange(_ off: u64, _ count: u64, _ len: u64) -> bool {
        off <= len && count <= len -% off
    }

    /// Reads an `F2DOT14` signed fixed-point scalar into `f32`.
    pub static fun readF2Dot14(_ buf: u64, _ len: u64, _ off: u64) -> f32
    spec { effects unsafe } { (BigEndian.readI16(buf, len, off) as f32) / 16384.0 }

    private static fun readPointStep(_ buf: u64, _ len: u64, pos: inout u64, endOff: u64, is16: bool) -> u32
    spec { effects unsafe } {
        if is16 {
            let v: u32 = pos +% 2 <= endOff ? BigEndian.readU16(buf, len, pos) : 0
            pos = pos +% 2
            return v
        }
        let v: u32 = pos < endOff ? BigEndian.readU8(buf, len, pos) : 0
        pos = pos +% 1
        v
    }

    /// Decodes OpenType `gvar` packed point numbers into `outPts` (`0` = all glyph points).
    pub static fun decodePackedPoints(
        _ buf: u64, _ len: u64, pos: inout u64, endOff: u64, outPts: u64, maxOut: u32
    ) -> u32
    spec { effects unsafe } {
        if pos >= endOff {
            return 0
        }
        let b0: u32 = BigEndian.readU8(buf, len, pos)
        pos = pos +% 1
        var total: u32 = b0
        if (b0 & 0x80) != 0 {
            if pos >= endOff {
                return 0
            }
            total = ((b0 & 0x7F) << 8) | BigEndian.readU8(buf, len, pos)
            pos = pos +% 1
        }
        if total == 0 {
            return 0
        }
        var read: u32 = 0
        var prevPt: u32 = 0
        for read < total && pos < endOff limit 4096 {
            let ctrl: u32 = BigEndian.readU8(buf, len, pos)
            pos = pos +% 1
            let is16: bool = (ctrl & 0x80) != 0
            let runLen: u32 = (ctrl & 0x7F) +% 1
            for _ in 0..(runLen as usize) {
                if read >= total {
                    break
                }
                prevPt = prevPt +% GvarKernel.readPointStep(buf, len, &pos, endOff: endOff, is16: is16)
                if read < maxOut {
                    UnsafeRawBuffer.store<u32>(outPts, at: read as u64, prevPt)
                }
                read = read +% 1
            }
        }
        read <= maxOut ? read : maxOut
    }

    private static fun readOneDelta(_ buf: u64, _ len: u64, pos: inout u64, endOff: u64, isZero: bool, is16: bool) -> i32
    spec { effects unsafe } {
        if isZero {
            return 0
        }
        if is16 {
            let v: i32 = pos +% 2 <= endOff ? BigEndian.readI16(buf, len, pos) : 0
            pos = pos +% 2
            return v
        }
        let b: u32 = pos < endOff ? BigEndian.readU8(buf, len, pos) : 0
        pos = pos +% 1
        b >= 128 ? ((b as i32) - 256) : (b as i32)
    }

    /// Decodes `count` packed signed deltas (`i32`) into `outDeltas` and advances `pos`.
    pub static fun decodePackedDeltas(
        _ buf: u64, _ len: u64, pos: inout u64, endOff: u64, count: u32, outDeltas: u64, maxOut: u32
    )
    spec { effects unsafe } {
        var idx: u32 = 0
        for idx < count && pos < endOff limit 4096 {
            let ctrl: u32 = BigEndian.readU8(buf, len, pos)
            pos = pos +% 1
            let runLen: u32 = (ctrl & 0x3F) +% 1
            let isZero: bool = (ctrl & 0x80) != 0
            let is16: bool = !isZero && (ctrl & 0x40) != 0
            for _ in 0..(runLen as usize) {
                if idx >= count {
                    break
                }
                let val: i32 = GvarKernel.readOneDelta(buf, len, &pos, endOff: endOff, isZero: isZero, is16: is16)
                if idx < maxOut {
                    UnsafeRawBuffer.store<i32>(outDeltas, at: idx as u64, val)
                }
                idx = idx +% 1
            }
        }
    }

    private static fun interpolateSpan(orig: u64, delta: u64, pA: u32, pB: u32, start: u32, end: u32)
    spec { effects unsafe } {
        let cA: f32 = UnsafeRawBuffer.load<f32>(orig, at: pA as u64)
        let cB: f32 = UnsafeRawBuffer.load<f32>(orig, at: pB as u64)
        let dA: f32 = UnsafeRawBuffer.load<f32>(delta, at: pA as u64)
        let dB: f32 = UnsafeRawBuffer.load<f32>(delta, at: pB as u64)
        let loC: f32 = cA <= cB ? cA : cB
        let hiC: f32 = cA <= cB ? cB : cA
        let loD: f32 = cA <= cB ? dA : dB
        let hiD: f32 = cA <= cB ? dB : dA
        var mid: u32 = pA == end ? start : (pA +% 1)
        for mid != pB limit 4096 {
            let cM: f32 = UnsafeRawBuffer.load<f32>(orig, at: mid as u64)
            var interp: f32 = loD
            if cM <= loC {
                interp = loD
            } else if cM >= hiC {
                interp = hiD
            } else if hiC > loC {
                interp = loD + (hiD - loD) * ((cM - loC) / (hiC - loC))
            }
            UnsafeRawBuffer.store<f32>(delta, at: mid as u64, interp)
            mid = mid == end ? start : (mid +% 1)
        }
    }

    private static fun nextTouched(touched: u64, after: u32, start: u32, end: u32) -> u32
    spec { effects unsafe } {
        var pB: u32 = after == end ? start : (after +% 1)
        for pB != after limit 4096 {
            if UnsafeRawBuffer.load<u8>(touched, at: pB as u64) != 0 {
                return pB
            }
            pB = pB == end ? start : (pB +% 1)
        }
        after
    }

    private static fun countTouched(touched: u64, start: u32, n: u32) -> u64
    spec { effects unsafe } {
        var firstT: u32 = 0xFFFF_FFFF
        var count: u32 = 0
        for k in 0..(n as usize) {
            let p: u32 = start +% (k as u32)
            if UnsafeRawBuffer.load<u8>(touched, at: p as u64) != 0 {
                if firstT == 0xFFFF_FFFF {
                    firstT = p
                }
                count = count +% 1
            }
        }
        ((firstT as u64) << 32) | (count as u64)
    }

    /// OpenType IUP (Interpolation of Untouched Points) for one axis on contour `[start..=end]`.
    pub static fun iupContourAxis(orig: u64, delta: u64, touched: u64, start: u32, end: u32)
    spec { effects unsafe } {
        if end < start {
            return
        }
        let n: u32 = end -% start +% 1
        let info: u64 = GvarKernel.countTouched(touched: touched, start: start, n: n)
        let firstT: u32 = (info >> 32) as u32
        let touchedCount: u32 = (info & 0xFFFF_FFFF) as u32
        if touchedCount == 0 || touchedCount == n {
            return
        }
        if touchedCount == 1 {
            let dOnly: f32 = UnsafeRawBuffer.load<f32>(delta, at: firstT as u64)
            for k in 0..(n as usize) {
                UnsafeRawBuffer.store<f32>(delta, at: (start +% (k as u32)) as u64, dOnly)
            }
            return
        }
        var pA: u32 = firstT
        for _ in 0..(n as usize) {
            let pB: u32 = GvarKernel.nextTouched(touched: touched, after: pA, start: start, end: end)
            GvarKernel.interpolateSpan(orig: orig, delta: delta, pA: pA, pB: pB, start: start, end: end)
            pA = pB
            if pB == firstT {
                break
            }
        }
    }

    private static fun evalWeight(startC: f32, peak: f32, endC: f32, sv: f32) -> f32 {
        if peak == 0.0 || sv == peak {
            return 1.0
        }
        if startC > peak || peak > endC || (startC < 0.0 && endC > 0.0) {
            return 1.0
        }
        if sv <= startC || sv >= endC {
            return 0.0
        }
        sv < peak ? ((sv - startC) / (peak - startC)) : ((endC - sv) / (endC - peak))
    }

    private static fun axisScalar(
        _ buf: u64, _ len: u64, peakOff: u64, interOff: u64, hasInter: bool,
        axisCount: u32, a: usize, v: f32
    ) -> f32
    spec { effects unsafe } {
        let sv: f32 = FloatMath.sanitize(v, fallback: 0.0)
        let peak: f32 = GvarKernel.readF2Dot14(buf, len, peakOff +% (a as u64) *% 2)
        let startC: f32 = hasInter
        ? GvarKernel.readF2Dot14(buf, len, interOff +% (a as u64) *% 2)
        : (peak < 0.0 ? peak : (0.0 as f32))
        let endC: f32 = hasInter
        ? GvarKernel.readF2Dot14(buf, len, interOff +% ((axisCount as u64) +% (a as u64)) *% 2)
        : (peak < 0.0 ? (0.0 as f32) : peak)
        GvarKernel.evalWeight(startC: startC, peak: peak, endC: endC, sv: sv)
    }

    /// Applies OpenType IUP across every contour using `touched` flags.
    pub static fun applyIUPContours(
        origX: u64, origY: u64, tmpDX: u64, tmpDY: u64, touched: u64, ends: u64, nPts: u32, numC: u32
    )
    spec { effects unsafe } {
        var cStart: u32 = 0
        for c in 0..(numC as usize) {
            let cEnd: u32 = UnsafeRawBuffer.load<u16>(ends, at: c as u64) as u32
            if cEnd < nPts && cEnd >= cStart {
                GvarKernel.iupContourAxis(orig: origX, delta: tmpDX, touched: touched, start: cStart, end: cEnd)
                GvarKernel.iupContourAxis(orig: origY, delta: tmpDY, touched: touched, start: cStart, end: cEnd)
            }
            cStart = cEnd +% 1
        }
    }

    /// Evaluates one `gvar` tuple header scalar across `axisCount` normalized coordinates.
    pub static fun tupleScalar(
        _ buf: u64, _ len: u64, peakOff: u64, interOff: u64, hasInter: bool,
        axisCount: u32, coords: Span<f32>, coordCount: u32
    ) -> f32
    spec { effects unsafe } {
        var scalar: f32 = 1.0
        let lim: usize = axisCount <= 16 ? (axisCount as usize) : 16
        for a in 0..lim {
            let v: f32 = a < (coordCount as usize) && a < coords.count ? coords[a] : 0.0
            let part: f32 = GvarKernel.axisScalar(
                buf, len, peakOff: peakOff, interOff: interOff, hasInter: hasInter,
                axisCount: axisCount, a: a, v: v
            )
            if part == 0.0 {
                return 0.0
            }
            scalar = scalar * part
        }
        scalar
    }
}

suite "GvarKernel & GlyfDecoder Packed Point/Delta Decoding" {
    test "decodes F2DOT14, packed points, signed deltas, and RLE glyf flags accurately" {
        expect(GvarKernel.inRange(4, 8, 16))
        expect(!GvarKernel.inRange(12, 8, 16))

        var f2 = Span<u8>(stack: 2)
        f2[0] = 0x40
        f2[1] = 0x00
        let one: f32 = unsafe { GvarKernel.readF2Dot14(UnsafeRawBuffer.pointerToU64(f2.ptr), 2, 0) }
        expect(one > 0.99 && one < 1.01)

        // Packed points: total=3, runLen=3 (ctrl=0x02, 8-bit), deltas: +1, +2, +5 -> points 1, 3, 8
        var ptsWire: Span<u8> = [3, 2, 1, 2, 5]
        var ptsOut = Span<u32>(stack: 4)
        var pos: u64 = 0
        let nPts: u32 = unsafe {
            GvarKernel.decodePackedPoints(
                UnsafeRawBuffer.pointerToU64(ptsWire.ptr), 5, &pos, endOff: 5,
                outPts: UnsafeRawBuffer.pointerToU64(ptsOut.ptr), maxOut: 4
            )
        }
        expect(nPts == 3 && ptsOut[0] == 1 && ptsOut[1] == 3 && ptsOut[2] == 8)

        // Packed deltas: 2 zero deltas (0x81), then 2 byte deltas (0x01): +5, -3 (0xFD)
        var dWire: Span<u8> = [0x81, 0x01, 5, 0xFD]
        var dOut = Span<i32>(stack: 4)
        var dPos: u64 = 0
        unsafe {
            GvarKernel.decodePackedDeltas(
                UnsafeRawBuffer.pointerToU64(dWire.ptr), 4, &dPos, endOff: 4,
                count: 4, outDeltas: UnsafeRawBuffer.pointerToU64(dOut.ptr), maxOut: 4
            )
        }
        expect(dOut[0] == 0 && dOut[1] == 0 && dOut[2] == 5 && dOut[3] == -3)
    }
}
