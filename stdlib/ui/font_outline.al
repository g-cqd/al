/// Pure-`al` TrueType (`glyf`) quadratic Bézier outline decoder (`al.std.ui.font_outline`, zero CoreText).
///
/// Decodes both simple (`numberOfContours >= 0`) and composite (`numberOfContours < 0`) TrueType
/// glyphs into a pre-allocated reusable `GlyphRasterScratch` edge buffer with adaptive quadratic
/// Bézier flattening (zero per-glyph heap allocations).
mod al.std.ui.font_outline

use al.std.ui.float_math
use al.std.ui.font
use al.std.ui.font_io
use al.std.ui.render

/// Reusable linear scratch arena for outline decoding, edge flattening, and scanline coverage.
pub linear struct GlyphRasterScratch {
    let ptX: u64
    let ptY: u64
    let ptFlags: u64
    let endPts: u64
    let edges: u64
    let scanCov: u64
    pub let maxPoints: u32
    pub let maxEdges: u32
    pub let maxWidth: u32

    /// Allocates reusable scratch memory for outline decoding and analytical rasterization.
    pub init(maxPoints: u32 = 2048, maxEdges: u32 = 8192, maxWidth: u32 = 512) {
        let mp: u32 = maxPoints < 256 ? 256 : (maxPoints > 16_384 ? 16_384 : maxPoints)
        let me: u32 = maxEdges < 512 ? 512 : (maxEdges > 65_536 ? 65_536 : maxEdges)
        let mw: u32 = maxWidth < 64 ? 64 : (maxWidth > 2048 ? 2048 : maxWidth)
        Self(
            ptX: allocateZeroed(mp as u64, stride: 4), ptY: allocateZeroed(mp as u64, stride: 4),
            ptFlags: allocateZeroed(mp as u64, stride: 1), endPts: allocateZeroed(256, stride: 2),
            edges: allocateZeroed((me as u64) * 4, stride: 4), scanCov: allocateZeroed((mw as u64) * 2, stride: 4),
            maxPoints: mp, maxEdges: me, maxWidth: mw
        )
    }

    /// Releases all scratch allocations cleanly.
    pub fun release(move self) {
        if self.ptX != 0 { UnsafeRawBuffer.free(self.ptX) }
        if self.ptY != 0 { UnsafeRawBuffer.free(self.ptY) }
        if self.ptFlags != 0 { UnsafeRawBuffer.free(self.ptFlags) }
        if self.endPts != 0 { UnsafeRawBuffer.free(self.endPts) }
        if self.edges != 0 { UnsafeRawBuffer.free(self.edges) }
        if self.scanCov != 0 { UnsafeRawBuffer.free(self.scanCov) }
    }

    /// Borrows pre-allocated persistent scratch buffers (`effects unsafe`, paired with `forget`).
    pub fun borrowRaw(ptX: u64, ptY: u64, ptFlags: u64, endPts: u64, edges: u64, scanCov: u64) -> GlyphRasterScratch spec { effects unsafe } {
        GlyphRasterScratch(ptX: ptX, ptY: ptY, ptFlags: ptFlags, endPts: endPts, edges: edges, scanCov: scanCov, maxPoints: 2048, maxEdges: 8192, maxWidth: 512)
    }
    /// Consumes a borrowed `GlyphRasterScratch` without freeing (`effects unsafe`).
    pub fun forget(move self) spec { effects unsafe } { let _p: u64 = self.ptX }
    /// Internal raw pointer accessors (`effects unsafe`).
    pub fun rawPtX(self) -> u64 spec { effects unsafe } { self.ptX }
    /// Internal raw pointer accessor (`effects unsafe`).
    pub fun rawPtY(self) -> u64 spec { effects unsafe } { self.ptY }
    /// Internal raw pointer accessor (`effects unsafe`).
    pub fun rawFlags(self) -> u64 spec { effects unsafe } { self.ptFlags }
    /// Internal raw pointer accessor (`effects unsafe`).
    pub fun rawEndPts(self) -> u64 spec { effects unsafe } { self.endPts }
    /// Internal raw pointer accessor (`effects unsafe`).
    pub fun rawEdges(self) -> u64 spec { effects unsafe } { self.edges }
    /// Internal raw pointer accessor (`effects unsafe`).
    pub fun rawScan(self) -> u64 spec { effects unsafe } { self.scanCov }
}

/// Adaptive quadratic Bézier contour flattener writing edges into `GlyphRasterScratch`.
pub struct ContourFlattener {
    /// Appends a single non-horizontal pixel-space line segment into `scratch`.
    pub fun pushEdge(_ scratch: GlyphRasterScratch, count: u32, x0: f32, y0: f32, x1: f32, y1: f32) -> u32
    spec { effects unsafe } {
        if count >= scratch.maxEdges || y0 == y1 { return count }
        let base: u64 = (count as u64) * 4
        let eb: u64 = scratch.rawEdges()
        UnsafeRawBuffer.store<f32>(eb, at: base, x0)
        UnsafeRawBuffer.store<f32>(eb, at: base + 1, y0)
        UnsafeRawBuffer.store<f32>(eb, at: base + 2, x1)
        UnsafeRawBuffer.store<f32>(eb, at: base + 3, y1)
        count + 1
    }

    /// Flattens quadratic Bézier `(p0 -> ctrl -> p1)` adaptively into line segments.
    pub fun flattenQuad(
        _ scratch: GlyphRasterScratch,
        edgeCount: u32,
        p0x: f32,
        p0y: f32,
        cx: f32,
        cy: f32,
        p1x: f32,
        p1y: f32
    ) -> u32
    spec { effects unsafe } {
        let flat: f32 = FloatMath.abs(p0x + p1x - 2.0 * cx) + FloatMath.abs(p0y + p1y - 2.0 * cy)
        let steps: usize = flat <= 0.15 ? 1 : (flat <= 0.6 ? 2 : (flat <= 2.4 ? 4 : (flat <= 9.0 ? 8 : 16)))
        let inv: f32 = 1.0 / (steps as f32)
        var px: f32 = p0x
        var py: f32 = p0y
        var count: u32 = edgeCount
        for k in 1..(steps + 1) {
            let t: f32 = (k as f32) * inv
            let u: f32 = 1.0 - t
            let nx: f32 = u * u * p0x + 2.0 * u * t * cx + t * t * p1x
            let ny: f32 = u * u * p0y + 2.0 * u * t * cy + t * t * p1y
            count = ContourFlattener.pushEdge(scratch, count: count, x0: px, y0: py, x1: nx, y1: ny)
            px = nx
            py = ny
        }
        count
    }

    private fun validContourRange(_ first: u32, _ last: u32, _ maxPoints: u32) -> bool {
        last > first && last < maxPoints
    }

    /// Emits flattened pixel-space edges for one simple TrueType contour `[first..=last]`.
    pub fun emitContour(
        _ scratch: GlyphRasterScratch, edgeCount: u32, first: u32, last: u32,
        scale: f32, ox: f32, oy: f32
    ) -> u32
    spec { effects unsafe } {
        if !ContourFlattener.validContourRange(first, last, scratch.maxPoints) { return edgeCount }
        let pxBuf: u64 = scratch.rawPtX()
        let pyBuf: u64 = scratch.rawPtY()
        let flBuf: u64 = scratch.rawFlags()
        let n: u32 = last - first + 1
        let f0: u32 = UnsafeRawBuffer.load<u8>(flBuf, at: first as u64) as u32
        let x0: f32 = UnsafeRawBuffer.load<f32>(pxBuf, at: first as u64) * scale + ox
        let y0: f32 = oy - UnsafeRawBuffer.load<f32>(pyBuf, at: first as u64) * scale
        let fL: u32 = UnsafeRawBuffer.load<u8>(flBuf, at: last as u64) as u32
        let xL: f32 = UnsafeRawBuffer.load<f32>(pxBuf, at: last as u64) * scale + ox
        let yL: f32 = oy - UnsafeRawBuffer.load<f32>(pyBuf, at: last as u64) * scale
        var curX: f32 = (f0 & 1) != 0 ? x0 : ((fL & 1) != 0 ? xL : (x0 + xL) * 0.5)
        var curY: f32 = (f0 & 1) != 0 ? y0 : ((fL & 1) != 0 ? yL : (y0 + yL) * 0.5)
        let sX: f32 = curX
        let sY: f32 = curY
        var hasCtrl: bool = false
        var ctrlX: f32 = 0.0
        var ctrlY: f32 = 0.0
        var count: u32 = edgeCount
        var step: u32 = (f0 & 1) != 0 ? 1 : 0
        for step < n limit 4096 {
            let i: u32 = first + step
            let onCurve: bool = ((UnsafeRawBuffer.load<u8>(flBuf, at: i as u64) as u32) & 1) != 0
            let x: f32 = UnsafeRawBuffer.load<f32>(pxBuf, at: i as u64) * scale + ox
            let y: f32 = oy - UnsafeRawBuffer.load<f32>(pyBuf, at: i as u64) * scale
            if onCurve {
                count = hasCtrl
                ? ContourFlattener.flattenQuad(
                    scratch, edgeCount: count, p0x: curX, p0y: curY, cx: ctrlX, cy: ctrlY, p1x: x, p1y: y
                )
                : ContourFlattener.pushEdge(scratch, count: count, x0: curX, y0: curY, x1: x, y1: y)
                hasCtrl = false
                curX = x
                curY = y
            } else {
                if hasCtrl {
                    let mx: f32 = (ctrlX + x) * 0.5
                    let my: f32 = (ctrlY + y) * 0.5
                    count = ContourFlattener.flattenQuad(
                        scratch, edgeCount: count, p0x: curX, p0y: curY, cx: ctrlX, cy: ctrlY, p1x: mx, p1y: my
                    )
                    curX = mx
                    curY = my
                }
                ctrlX = x
                ctrlY = y
                hasCtrl = true
            }
            step += 1
        }
        hasCtrl
        ? ContourFlattener.flattenQuad(
            scratch, edgeCount: count, p0x: curX, p0y: curY, cx: ctrlX, cy: ctrlY, p1x: sX, p1y: sY
        )
        : ContourFlattener.pushEdge(scratch, count: count, x0: curX, y0: curY, x1: sX, y1: sY)
    }
}

/// TrueType `glyf` simple + composite outline decoder.
pub struct TrueTypeOutline {
    private fun decodeAxis(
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

    private fun decodeFlags(buf: u64, len: u64, startOffset: u64, flBuf: u64, nPts: u32) -> u64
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

    private fun readEndPts(_ buf: u64, _ flen: u64, at: u64, nContours: usize, epBuf: u64, maxPts: u32) -> u32
    spec { effects unsafe } {
        var off: u64 = at +% 10
        var lastPt: u32 = 0
        for c in 0..nContours {
            let ep: u32 = BigEndian.readU16(buf, flen, off)
            off = off +% 2
            if ep >= maxPts || (c > 0 && ep < lastPt) { return 0 }
            UnsafeRawBuffer.store<u16>(epBuf, at: c as u64, ep as u16)
            lastPt = ep
        }
        lastPt +% 1
    }

    private fun extractSimple(
        _ face: FontFace, _ scratch: GlyphRasterScratch, glyphID: u32, edgeCount: u32,
        scale: f32, ox: f32, oy: f32
    ) -> u32
    spec { effects unsafe } {
        let range: u64 = face.glyphByteRange(glyphID)
        if (range & 0xFFFF_FFFF) < 10 { return edgeCount }
        let at: u64 = range >> 32
        let buf: u64 = face.rawBuffer()
        let flen: u64 = face.length
        let nContours: i32 = BigEndian.readI16(buf, flen, at)
        if nContours <= 0 || nContours > 256 { return edgeCount }
        let epBuf: u64 = scratch.rawEndPts()
        let nPts: u32 = TrueTypeOutline.readEndPts(buf, flen, at: at, nContours: nContours as usize, epBuf: epBuf, maxPts: scratch.maxPoints)
        if nPts == 0 { return edgeCount }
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

    private fun readSignedByte(_ buf: u64, _ len: u64, _ off: u64) -> f32
    spec { effects unsafe } {
        let b: u32 = BigEndian.readU8(buf, len, off)
        (b >= 128 ? ((b as i32) - 256) : (b as i32)) as f32
    }

    private fun extractComposite(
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
            if !BigEndian.fits(off, 4, flen) { break }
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
            if (flags & 32) == 0 { break }
        }
        count
    }

    /// Extracts flattened pixel-space edges for a simple or composite TrueType glyph.
    pub fun extractEdges(_ face: FontFace, _ scratch: GlyphRasterScratch, glyphID: u32, scale: f32, ox: f32, oy: f32) -> u32
    spec { effects unsafe } {
        let range: u64 = face.glyphByteRange(glyphID)
        if (range & 0xFFFF_FFFF) < 10 { return 0 }
        let at: u64 = range >> 32
        if BigEndian.readI16(face.rawBuffer(), face.length, at) >= 0 {
            return TrueTypeOutline.extractSimple(face, scratch, glyphID: glyphID, edgeCount: 0, scale: scale, ox: ox, oy: oy)
        }
        TrueTypeOutline.extractComposite(face, scratch, startOffset: at +% 10, scale: scale, ox: ox, oy: oy)
    }
}
