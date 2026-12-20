// style:disable:file lint file_length -- multiline formatted
/// Pure-`al` OpenType `gvar` glyph variation decoder with full OpenType IUP emitting directly
/// into `VectorOutline` (`al.std.graphics.font.font_var_glyph`).
mod al.std.graphics.font.font_var_glyph

use al.std.graphics.font.font
use al.std.graphics.font.font_gvar_kernel
use al.std.graphics.font.font_io
use al.std.graphics.font.font_var
use al.std.graphics.font.sfnt_tables
use al.std.graphics.render.render
use al.std.graphics.vector.vector_morph
use al.std.graphics.vector.vector_outline
use al.std.graphics.vector.vector_types
use al.std.math.float_math

/// Internal glyph point buffers shared across `glyf` decode and `gvar` variation passes.
struct GlyphPointWork {
    let origX: u64
    let origY: u64
    let accX: u64
    let accY: u64
    let flags: u64
    let ends: u64
    let nPts: u32
    let numC: u32

    fun isAllocated() -> bool {
        self.origX != 0 && self.origY != 0 && self.accX != 0
            && self.accY != 0 && self.flags != 0 && self.ends != 0
    }

    fun freeAll() {
        if self.ends != 0 {
            unsafe { UnsafeRawBuffer.free(self.ends) }
        }
        if self.flags != 0 {
            unsafe { UnsafeRawBuffer.free(self.flags) }
        }
        if self.accY != 0 {
            unsafe { UnsafeRawBuffer.free(self.accY) }
        }
        if self.accX != 0 {
            unsafe { UnsafeRawBuffer.free(self.accX) }
        }
        if self.origY != 0 {
            unsafe { UnsafeRawBuffer.free(self.origY) }
        }
        if self.origX != 0 {
            unsafe { UnsafeRawBuffer.free(self.origX) }
        }
    }
}

/// Internal `gvar` table slice metadata passed into tuple evaluation.
struct GvarSlice {
    let buf: u64
    let len: u64
    let gdEnd: u64
    let sharedOff: u64
    let axisCnt: u32
    let sharedCnt: u32
    let shPtCnt: u32
}

/// Internal `glyf` simple-glyph decoder & `gvar` tuple scratch executor.
struct GvarExecutor {
    let sharedPts: u64
    let privPts: u64
    let rawDX: u64
    let rawDY: u64
    let tmpDX: u64
    let tmpDY: u64
    let touched: u64
    let totalPts: u32

    fun isAllocated() -> bool {
        self.sharedPts != 0 && self.privPts != 0 && self.rawDX != 0 && self.rawDY != 0
            && self.tmpDX != 0 && self.tmpDY != 0 && self.touched != 0
    }

    fun freeAll()
    spec { effects unsafe } {
        if self.touched != 0 {
            UnsafeRawBuffer.free(self.touched)
        }
        if self.tmpDY != 0 {
            UnsafeRawBuffer.free(self.tmpDY)
        }
        if self.tmpDX != 0 {
            UnsafeRawBuffer.free(self.tmpDX)
        }
        if self.rawDY != 0 {
            UnsafeRawBuffer.free(self.rawDY)
        }
        if self.rawDX != 0 {
            UnsafeRawBuffer.free(self.rawDX)
        }
        if self.privPts != 0 {
            UnsafeRawBuffer.free(self.privPts)
        }
        if self.sharedPts != 0 {
            UnsafeRawBuffer.free(self.sharedPts)
        }
    }

    static fun decodeSimpleGlyf(_ buf: u64, _ len: u64, gOff: u64, numC: u32, work: GlyphPointWork) -> u32
    spec { effects unsafe } {
        if numC == 0 || numC > 256 || !GvarKernel.inRange(gOff +% 10, (numC as u64) *% 2, len) {
            return 0
        }
        for c in 0..(numC as usize) {
            let e: u16 = BigEndian.readU16(buf, len, gOff +% 10 +% (c as u64) *% 2) as u16
            UnsafeRawBuffer.store<u16>(work.ends, at: c as u64, e)
        }
        let nPts: u32 = (UnsafeRawBuffer.load<u16>(work.ends, at: (numC - 1) as u64) as u32) +% 1
        let instOff: u64 = gOff +% 10 +% (numC as u64) *% 2
        if nPts == 0 || nPts > 2048 || !BigEndian.fits(instOff, 2, len) {
            return 0
        }
        var pos: u64 = instOff +% 2 +% (BigEndian.readU16(buf, len, instOff) as u64)
        GlyfDecoder.decodeGlyfFlags(buf, len, inout pos, nPts: nPts, flags: work.flags)
        GlyfDecoder.decodeGlyfAxis(buf, len, inout pos, nPts: nPts, flags: work.flags, outArr: work.origX, bits: 0x1002)
        GlyfDecoder.decodeGlyfAxis(buf, len, inout pos, nPts: nPts, flags: work.flags, outArr: work.origY, bits: 0x2004)
        nPts
    }

    fun scatterAndAccum(ptCnt: u32, nDel: u32, ptBuf: u64, work: GlyphPointWork, scalar: f32)
    spec { effects unsafe } {
        let nPts: u32 = work.nPts
        for p in 0..(nPts as usize) {
            UnsafeRawBuffer.store<f32>(self.tmpDX, at: p as u64, 0.0)
            UnsafeRawBuffer.store<f32>(self.tmpDY, at: p as u64, 0.0)
            UnsafeRawBuffer.store<u8>(self.touched, at: p as u64, 0)
        }
        for k in 0..(nDel as usize) {
            let ptIdx: u32 = ptCnt == 0 ? (k as u32) : UnsafeRawBuffer.load<u32>(ptBuf, at: k as u64)
            if ptIdx < nPts {
                let rx: f32 = UnsafeRawBuffer.load<i32>(self.rawDX, at: k as u64) as f32
                let ry: f32 = UnsafeRawBuffer.load<i32>(self.rawDY, at: k as u64) as f32
                UnsafeRawBuffer.store<f32>(self.tmpDX, at: ptIdx as u64, rx)
                UnsafeRawBuffer.store<f32>(self.tmpDY, at: ptIdx as u64, ry)
                UnsafeRawBuffer.store<u8>(self.touched, at: ptIdx as u64, 1)
            }
        }
        if ptCnt != 0 {
            GvarKernel.applyIUPContours(
                origX: work.origX, origY: work.origY, tmpDX: self.tmpDX, tmpDY: self.tmpDY,
                touched: self.touched, ends: work.ends, nPts: nPts, numC: work.numC
            )
        }
        for p in 0..(nPts as usize) {
            let ox: f32 = UnsafeRawBuffer.load<f32>(work.accX, at: p as u64)
            let oy: f32 = UnsafeRawBuffer.load<f32>(work.accY, at: p as u64)
            let dx: f32 = UnsafeRawBuffer.load<f32>(self.tmpDX, at: p as u64) * scalar
            let dy: f32 = UnsafeRawBuffer.load<f32>(self.tmpDY, at: p as u64) * scalar
            UnsafeRawBuffer.store<f32>(work.accX, at: p as u64, ox + dx)
            UnsafeRawBuffer.store<f32>(work.accY, at: p as u64, oy + dy)
        }
    }

    fun applyTuple(_ sl: GvarSlice, dStart: u64, dEnd: u64, hasPriv: bool, work: GlyphPointWork, scalar: f32)
    spec { effects unsafe } {
        var curD: u64 = dStart
        let ptCnt: u32 = hasPriv
        ? GvarKernel.decodePackedPoints(
            sl.buf, sl.len, inout curD, endOff: dEnd, outPts: self.privPts, maxOut: self.totalPts
        )
        : sl.shPtCnt
        let nDel: u32 = ptCnt == 0 ? self.totalPts : ptCnt
        GvarKernel.decodePackedDeltas(
            sl.buf, sl.len, inout curD, endOff: dEnd, count: nDel, outDeltas: self.rawDX, maxOut: self.totalPts
        )
        GvarKernel.decodePackedDeltas(
            sl.buf, sl.len, inout curD, endOff: dEnd, count: nDel, outDeltas: self.rawDY, maxOut: self.totalPts
        )
        let ptBuf: u64 = hasPriv ? self.privPts : self.sharedPts
        self.scatterAndAccum(ptCnt: ptCnt, nDel: nDel, ptBuf: ptBuf, work: work, scalar: scalar)
    }

    fun stepTupleHeader(
        _ sl: GvarSlice, hdrPos: inout u64, serPos: inout u64,
        work: GlyphPointWork, coords: Span<f32>, coordCount: u32
    )
    spec { effects unsafe } {
        let dSz: u64 = BigEndian.readU16(sl.buf, sl.len, hdrPos) as u64
        let tIdx: u32 = BigEndian.readU16(sl.buf, sl.len, hdrPos +% 2)
        hdrPos = hdrPos +% 4
        let emb: bool = (tIdx & 0x8000) != 0
        let inter: bool = (tIdx & 0x4000) != 0
        let priv: bool = (tIdx & 0x2000) != 0
        let peakOff: u64 = emb ? hdrPos : (sl.sharedOff +% ((tIdx & 0x0FFF) as u64) *% (sl.axisCnt as u64) *% 2)
        if emb {
            hdrPos = hdrPos +% (sl.axisCnt as u64) *% 2
        }
        let interOff: u64 = hdrPos
        if inter {
            hdrPos = hdrPos +% (sl.axisCnt as u64) *% 4
        }
        let dStart: u64 = serPos
        let dEnd: u64 = dStart +% dSz <= sl.gdEnd ? (dStart +% dSz) : sl.gdEnd
        serPos = dEnd
        if !emb && (tIdx & 0x0FFF) >= sl.sharedCnt {
            return
        }
        let sc: f32 = GvarKernel.tupleScalar(
            sl.buf, sl.len, peakOff: peakOff, interOff: interOff, hasInter: inter,
            axisCount: sl.axisCnt, coords: coords, coordCount: coordCount
        )
        if FloatMath.abs(sc) >= 0.000_01 {
            self.applyTuple(sl, dStart: dStart, dEnd: dEnd, hasPriv: priv, work: work, scalar: sc)
        }
    }
}

/// Pure-`al` variable-font glyph outline extractor (`glyf` + `gvar` + IUP + `HVAR` -> `VectorOutline`).
pub struct VariableGlyphOutline: Sendable {
    private static fun runSlice(
        _ sl: GvarSlice, gd: u64, tvRaw: u32, serInit: u64, work: GlyphPointWork, coords: Span<f32>, coordCount: u32
    )
    spec { effects unsafe } {
        if work.nPts > 2048 { // keeps `tp` small: allocateZeroed `requires` holds locally
            return
        }
        let tvCnt: u32 = tvRaw & 0x0FFF
        var serPos: u64 = serInit
        let tp: u32 = work.nPts +% 4
        let ws: GvarExecutor = GvarExecutor(
            sharedPts: allocateZeroed(tp as u64, stride: 4), privPts: allocateZeroed(tp as u64, stride: 4),
            rawDX: allocateZeroed(tp as u64, stride: 4), rawDY: allocateZeroed(tp as u64, stride: 4),
            tmpDX: allocateZeroed(tp as u64, stride: 4), tmpDY: allocateZeroed(tp as u64, stride: 4),
            touched: allocateZeroed(tp as u64, stride: 1), totalPts: tp
        )
        defer {
            ws.freeAll()
        }
        if !ws.isAllocated() {
            return
        }
        let shCnt: u32 = (tvRaw & 0x8000) != 0
        ? GvarKernel.decodePackedPoints(
            sl.buf, sl.len, inout serPos, endOff: sl.gdEnd, outPts: ws.sharedPts, maxOut: tp
        )
        : 0
        let active: GvarSlice = GvarSlice(
            buf: sl.buf, len: sl.len, gdEnd: sl.gdEnd, sharedOff: sl.sharedOff,
            axisCnt: sl.axisCnt, sharedCnt: sl.sharedCnt, shPtCnt: shCnt
        )
        var hdrPos: u64 = gd +% 4
        for _ in 0..(tvCnt as usize) {
            if hdrPos +% 4 > sl.gdEnd {
                break
            }
            ws.stepTupleHeader(active, inout hdrPos, inout serPos, work: work, coords: coords, coordCount: coordCount)
        }
    }

    private static fun readGlyphSpan(_ buf: u64, _ len: u64, go: u64, glyphID: u32, is32: bool) -> u64
    spec { effects unsafe } {
        let idxOff: u64 = go +% 20 +% (glyphID as u64) *% (is32 ? 4 : 2)
        let gStart: u64 = is32
        ? (BigEndian.readU32(buf, len, idxOff) as u64)
        : ((BigEndian.readU16(buf, len, idxOff) as u64) *% 2)
        let gEnd: u64 = is32
        ? (BigEndian.readU32(buf, len, idxOff +% 4) as u64)
        : ((BigEndian.readU16(buf, len, idxOff +% 2) as u64) *% 2)
        gEnd > gStart ? ((gStart << 32) | (gEnd & 0xFFFF_FFFF)) : 0
    }

    private static fun applyGvar(_ face: FontFace, glyphID: u32, work: GlyphPointWork, coords: Span<f32>, coordCount: u32)
    spec { effects unsafe } {
        let buf: u64 = face.rawBuffer()
        let len: u64 = face.length
        let gvar: u64 = FontTables.optional(buf, len, tag: 0x6776_6172)
        let go: u64 = gvar >> 32
        if gvar == 0 || work.nPts == 0 || !GvarKernel.inRange(go, 20, len) {
            return
        }
        let axisCnt: u32 = BigEndian.readU16(buf, len, go +% 4)
        let sharedCnt: u32 = BigEndian.readU16(buf, len, go +% 6)
        let sharedOff: u64 = go +% (BigEndian.readU32(buf, len, go +% 8) as u64)
        let is32: bool = (BigEndian.readU16(buf, len, go +% 14) & 1) != 0
        let dataBase: u64 = go +% (BigEndian.readU32(buf, len, go +% 16) as u64)
        if glyphID >= BigEndian.readU16(buf, len, go +% 12) || axisCnt == 0 || axisCnt > 16 {
            return
        }
        let span: u64 = VariableGlyphOutline.readGlyphSpan(buf, len, go: go, glyphID: glyphID, is32: is32)
        let gStart: u64 = span >> 32
        let gEnd: u64 = span & 0xFFFF_FFFF
        if span == 0 || dataBase +% gEnd > len {
            return
        }
        let gd: u64 = dataBase +% gStart
        let gdEnd: u64 = dataBase +% gEnd
        let tvRaw: u32 = BigEndian.readU16(buf, len, gd)
        let serInit: u64 = gd +% (BigEndian.readU16(buf, len, gd +% 2) as u64)
        if (tvRaw & 0x0FFF) == 0 || serInit > gdEnd {
            return
        }
        let sl: GvarSlice = GvarSlice(
            buf: buf, len: len, gdEnd: gdEnd, sharedOff: sharedOff,
            axisCnt: axisCnt, sharedCnt: sharedCnt, shPtCnt: 0
        )
        VariableGlyphOutline.runSlice(
            sl, gd: gd, tvRaw: tvRaw, serInit: serInit, work: work, coords: coords, coordCount: coordCount
        )
    }

    private static fun writePointsAndContours(work: GlyphPointWork, into dest: VectorOutline)
    spec { effects unsafe } {
        for p in 0..(work.nPts as usize) {
            let x: f32 = UnsafeRawBuffer.load<f32>(work.origX, at: p as u64)
            + UnsafeRawBuffer.load<f32>(work.accX, at: p as u64)
            let y: f32 = UnsafeRawBuffer.load<f32>(work.origY, at: p as u64)
            + UnsafeRawBuffer.load<f32>(work.accY, at: p as u64)
            let onC: bool = (UnsafeRawBuffer.load<u8>(work.flags, at: p as u64) & 1) != 0
            let tag: u8 = onC ? VectorPointTag.onCurve : VectorPointTag.quadControl
            let _pi: u32 = dest.pushPoint(x: x, y: y, tag: tag)
        }
        var cStart: u32 = 0
        for c in 0..(work.numC as usize) {
            let cEnd: u32 = UnsafeRawBuffer.load<u16>(work.ends, at: c as u64) as u32
            if cEnd >= cStart && cEnd < work.nPts {
                let _ci: u32 = dest.pushContour(firstPoint: cStart, pointCount: cEnd -% cStart +% 1, isClosed: true)
            }
            cStart = cEnd +% 1
        }
    }

    /// Extracts variable-font `glyphID` at normalized axis `coords` into `dest` (`VectorOutline`).
    pub static fun extract(
        _ face: FontFace, glyphID: u32, coords: Span<f32>, axisCount: u32, into dest: VectorOutline
    ) -> bool {
        dest.clear()
        let buf: u64 = unsafe { face.rawBuffer() }
        let len: u64 = face.length
        let range: u64 = face.glyphByteRange(glyphID)
        let gOff: u64 = range >> 32
        if (range & 0xFFFF_FFFF) < 10 || !GvarKernel.inRange(gOff, 10, len) {
            return false
        }
        let numC: i32 = unsafe { BigEndian.readI16(buf, len, gOff) }
        if numC <= 0 || numC > 256 {
            return false
        }
        let work0: GlyphPointWork = GlyphPointWork(
            origX: unsafe { allocateZeroed(2048, stride: 4) }, origY: unsafe { allocateZeroed(2048, stride: 4) },
            accX: unsafe { allocateZeroed(2048, stride: 4) }, accY: unsafe { allocateZeroed(2048, stride: 4) },
            flags: unsafe { allocateZeroed(2048, stride: 1) }, ends: unsafe { allocateZeroed(256, stride: 2) }, nPts: 0, numC: numC as u32
        )
        defer {
            work0.freeAll()
        }
        if !work0.isAllocated() {
            return false
        }
        let nPts: u32 = unsafe { GvarExecutor.decodeSimpleGlyf(buf, len, gOff: gOff, numC: numC as u32, work: work0) }
        if nPts == 0 {
            return false
        }
        let work: GlyphPointWork = GlyphPointWork(
            origX: work0.origX, origY: work0.origY, accX: work0.accX, accY: work0.accY,
            flags: work0.flags, ends: work0.ends, nPts: nPts, numC: numC as u32
        )
        unsafe { VariableGlyphOutline.applyGvar(face, glyphID: glyphID, work: work, coords: coords, coordCount: axisCount) }
        unsafe { VariableGlyphOutline.writePointsAndContours(work: work, into: dest) }
        let _li: u32 = dest.pushLayer(VectorLayer(
                idHash: (glyphID as u64) +% 1, firstContour: 0, contourCount: dest.contourCount(),
                centerlineFirst: 0, centerlineCount: 0, motionGroup: 0, tintRole: VectorTintRole.primary,
                fillRule: VectorFillRule.nonZero, renderRole: VectorRenderRole.fill,
                colorRGBA: 0xFFFF_FFFF, strokeWidth: 0.0, opacity: 1.0
        ))
        let advD: f32 = FontVariation.advanceDelta(face, glyphID: glyphID, coords: coords, axisCount: axisCount)
        dest.setMetrics(VectorMetrics(
                minX: 0.0, minY: 0.0, maxX: 0.0, maxY: 0.0,
                unitsPerEm: face.unitsPerEm as f32, advanceWidth: (face.advance(glyphID) as f32) + advD,
                baselineY: 0.0, yUp: true
        ))
        dest.recomputeBounds()
        true
    }
}

suite "al.std.graphics.font.font_var_glyph OpenType gvar + IUP on SFNS.ttf" {
    test "SF Pro 'A' at wght=100 vs wght=900 shares topology and widens via gvar + IUP" {
        let data: FontData = do { try FontCatalog.load(.system) } catch _ { return true }
        let face: FontFace = do { try FontFace.parse(consume data) } catch _ { return false }
        let nAxes: u32 = FontVariation.axisCount(face)
        let wi: i32 = FontVariation.findAxisIndex(face, tag: VarAxisTag.wght)
        if nAxes == 0 || wi < 0 {
            return false
        }
        var cL = Span<f32>(stack: 4)
        var cB = Span<f32>(stack: 4)
        cL[wi as usize] = FontVariation.normalizeAxis(face, axisIndex: wi as u32, userValue: 100.0)
        cB[wi as usize] = FontVariation.normalizeAxis(face, axisIndex: wi as u32, userValue: 900.0)
        let gid: u32 = face.glyphIndex(65)
        let sk: u32 = VectorSourceKind.fontGlyph
        let lo: VectorOutline = VectorOutline(maxPoints: 512, maxContours: 16, maxLayers: 4, sourceKind: sk)
        let hi: VectorOutline = VectorOutline(maxPoints: 512, maxContours: 16, maxLayers: 4, sourceKind: sk)
        let mid: VectorOutline = VectorOutline(maxPoints: 512, maxContours: 16, maxLayers: 4, sourceKind: sk)
        defer {
            mid.release()
            hi.release()
            lo.release()
        }
        let okL: bool = VariableGlyphOutline.extract(face, glyphID: gid, coords: cL, axisCount: nAxes, into: lo)
        let okB: bool = VariableGlyphOutline.extract(face, glyphID: gid, coords: cB, axisCount: nAxes, into: hi)
        let okM: bool = VectorMorph.interpolate(from: lo, to: hi, progress: 0.5, into: mid)
        okL && okB && okM && lo.pointCount() > 10 && VectorMorph.isCompatible(lo, hi)
            && (hi.metrics().maxX - hi.metrics().minX) > (lo.metrics().maxX - lo.metrics().minX) + 50.0
            && hi.metrics().advanceWidth > lo.metrics().advanceWidth
    }
}
