/// Pure-`al` TrueType (`glyf`) quadratic Bézier outline decoder (`al.std.graphics.font.font_outline`) —
/// primary type `TrueTypeOutline`.
mod al.std.graphics.font.font_outline

use al.std.graphics.font.font
use al.std.graphics.font.font_contour
use al.std.graphics.font.font_io
use al.std.graphics.font.font_scratch
use al.std.graphics.font.sfnt_tables
use al.std.math.float_math

/// TrueType `glyf` simple + composite outline decoder.
pub struct TrueTypeOutline: Sendable {
    private static fun decodeAxis(
        buf: u64,
        len: u64,
        startOffset: u64,
        flagsBuf: u64,
        outCoords: u64,
        nPts: u32,
        shortMask: u32,
        sameMask: u32
    ) -> u64
    spec { effects unsafe } {
        var off: u64 = startOffset
        var acc: i32 = 0
        for idx in 0..(nPts as usize) {
            let f: u32 = UnsafeRawBuffer.load<u8>(flagsBuf, at: idx as u64) as u32
            if (f & shortMask) != 0 {
                let d: i32 = BigEndian.readU8(buf, len, off) as i32
                off = off +% 1
                acc = (f & sameMask) != 0 ? (acc +% d) : (acc -% d)
            } else if (f & sameMask) == 0 {
                acc = acc +% BigEndian.readI16(buf, len, off)
                off = off +% 2
            }
            UnsafeRawBuffer.store<f32>(outCoords, at: idx as u64, acc as f32)
        }
        off
    }

    private static fun decodeFlags(buf: u64, len: u64, startOffset: u64, flBuf: u64, nPts: u32) -> u64
    spec { effects unsafe } {
        var off: u64 = startOffset
        var pIdx: u32 = 0
        for pIdx < nPts limit 16_384 {
            let flag: u32 = BigEndian.readU8(buf, len, off)
            off = off +% 1
            UnsafeRawBuffer.store<u8>(flBuf, at: pIdx as u64, flag as u8)
            pIdx += 1
            if (flag & 8) != 0 {
                let rep: u32 = BigEndian.readU8(buf, len, off)
                off = off +% 1
                var r: u32 = 0
                for r < rep && pIdx < nPts limit 256 {
                    UnsafeRawBuffer.store<u8>(flBuf, at: pIdx as u64, flag as u8)
                    pIdx += 1
                    r += 1
                }
            }
        }
        off
    }

    private static fun readEndPts(_ buf: u64, _ flen: u64, at: u64, nContours: usize, epBuf: u64, maxPts: u32) -> u32
    spec { effects unsafe } {
        var off: u64 = at +% 10
        var lastPt: u32 = 0
        for c in 0..nContours {
            let ep: u32 = BigEndian.readU16(buf, flen, off)
            off = off +% 2
            if ep >= maxPts || (c > 0 && ep < lastPt) {
                return 0
            }
            UnsafeRawBuffer.store<u16>(epBuf, at: c as u64, ep as u16)
            lastPt = ep
        }
        lastPt +% 1
    }

    private static fun extractSimple(
        _ face: FontFace, _ scratch: GlyphRasterScratch, glyphID: u32, edgeCount: u32,
        scale: f32, ox: f32, oy: f32
    ) -> u32
    spec { effects unsafe } {
        let range: u64 = face.glyphByteRange(glyphID)
        if (range & 0xFFFF_FFFF) < 10 {
            return edgeCount
        }
        let at: u64 = range >> 32
        let buf: u64 = face.rawBuffer()
        let flen: u64 = face.length
        let nContours: i32 = BigEndian.readI16(buf, flen, at)
        if nContours <= 0 || nContours > 256 {
            return edgeCount
        }
        let epBuf: u64 = scratch.rawEndPts()
        let nPts: u32 = TrueTypeOutline.readEndPts(buf, flen, at: at, nContours: nContours as usize, epBuf: epBuf, maxPts: scratch.maxPoints)
        if nPts == 0 {
            return edgeCount
        }
        var off: u64 = at +% 10 +% ((nContours as u64) *% 2)
        off = off +% 2 +% (BigEndian.readU16(buf, flen, off) as u64)
        let flBuf: u64 = scratch.rawFlags()
        off = TrueTypeOutline.decodeFlags(buf: buf, len: flen, startOffset: off, flBuf: flBuf, nPts: nPts)
        off = TrueTypeOutline.decodeAxis(
            buf: buf, len: flen, startOffset: off, flagsBuf: flBuf,
            outCoords: scratch.rawPtX(), nPts: nPts, shortMask: 2, sameMask: 16
        )
        let _end: u64 = TrueTypeOutline.decodeAxis(
            buf: buf, len: flen, startOffset: off, flagsBuf: flBuf,
            outCoords: scratch.rawPtY(), nPts: nPts, shortMask: 4, sameMask: 32
        )
        var count: u32 = edgeCount
        var first: u32 = 0
        for c in 0..(nContours as usize) {
            let last: u32 = UnsafeRawBuffer.load<u16>(epBuf, at: c as u64) as u32
            count = ContourFlattener.emitContour(scratch, edgeCount: count, first: first, last: last, scale: scale, ox: ox, oy: oy)
            first = last +% 1
        }
        count
    }

    private static fun readSignedByte(_ buf: u64, _ len: u64, _ off: u64) -> f32
    spec { effects unsafe } {
        let b: u32 = BigEndian.readU8(buf, len, off)
        (b >= 128 ? ((b as i32) - 256) : (b as i32)) as f32
    }

    private static fun extractComposite(
        _ face: FontFace,
        _ scratch: GlyphRasterScratch,
        startOffset: u64,
        scale: f32,
        ox: f32,
        oy: f32
    ) -> u32
    spec { effects unsafe } {
        let buf: u64 = face.rawBuffer()
        let flen: u64 = face.length
        var off: u64 = startOffset
        var count: u32 = 0
        for _ in 0..32 {
            if !BigEndian.fits(off, 4, flen) {
                break
            }
            let flags: u32 = BigEndian.readU16(buf, flen, off)
            let compGlyph: u32 = BigEndian.readU16(buf, flen, off +% 2)
            off = off +% 4
            let words: bool = (flags & 1) != 0
            let dx: f32 = words
            ? (BigEndian.readI16(buf, flen, off) as f32)
            : TrueTypeOutline.readSignedByte(buf, flen, off)
            let dy: f32 = words
            ? (BigEndian.readI16(buf, flen, off +% 2) as f32)
            : TrueTypeOutline.readSignedByte(buf, flen, off +% 1)
            off = off +% (words ? 4 : 2)
            let extra: u64 = (flags & 8) != 0 ? 2 : ((flags & 64) != 0 ? 4 : ((flags & 128) != 0 ? 8 : 0))
            off = off +% extra
            let useXY: bool = (flags & 2) != 0
            count = TrueTypeOutline.extractSimple(
                face,
                scratch,
                glyphID: compGlyph,
                edgeCount: count,
                scale: scale,
                ox: useXY ? (ox + dx * scale) : ox,
                oy: useXY ? (oy - dy * scale) : oy
            )
            if (flags & 32) == 0 {
                break
            }
        }
        count
    }

    /// Extracts flattened pixel-space edges for a simple or composite TrueType glyph.
    pub static fun extractEdges(_ face: FontFace, _ scratch: GlyphRasterScratch, glyphID: u32, scale: f32, ox: f32, oy: f32) -> u32
    spec { effects unsafe } {
        let range: u64 = face.glyphByteRange(glyphID)
        if (range & 0xFFFF_FFFF) < 10 {
            return 0
        }
        let at: u64 = range >> 32
        if BigEndian.readI16(face.rawBuffer(), face.length, at) >= 0 {
            return TrueTypeOutline.extractSimple(face, scratch, glyphID: glyphID, edgeCount: 0, scale: scale, ox: ox, oy: oy)
        }
        TrueTypeOutline.extractComposite(face, scratch, startOffset: at +% 10, scale: scale, ox: ox, oy: oy)
    }
}
