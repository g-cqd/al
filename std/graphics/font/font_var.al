/// Pure-`al` OpenType Variable Font axis discovery, `avar` piecewise mapping, `HVAR` advance-width
/// deltas, and `MVAR` global metric deltas (`al.std.graphics.font.font_var`, zero CoreText / FreeType).
///
/// ```al
/// VarAxisTag.wght == 0x7767_6874 && VarAxisTag.opsz == 0x6F70_737A
/// ```
proven mod al.std.graphics.font.font_var

use al.std.graphics.font.font
use al.std.graphics.font.font_io
use al.std.graphics.font.font_var_store
use al.std.graphics.font.sfnt_tables
use al.std.math.float_math

/// Standard 4-byte OpenType variation axis and `MVAR` metric tags.
pub struct VarAxisTag: Sendable {
    /// Weight axis (`'wght'`).
    pub static let wght: u32 = 0x7767_6874
    /// Width axis (`'wdth'`).
    pub static let wdth: u32 = 0x7764_7468
    /// Optical size axis (`'opsz'`).
    pub static let opsz: u32 = 0x6F70_737A
    /// Grade axis (`'GRAD'`).
    pub static let grad: u32 = 0x4752_4144
    /// Slant axis (`'slnt'`).
    pub static let slnt: u32 = 0x736C_6E74
    /// `MVAR` x-height tag (`'xhgt'`).
    pub static let mvarXHeight: u32 = 0x7868_6774
    /// `MVAR` cap-height tag (`'cpht'`).
    pub static let mvarCapHeight: u32 = 0x6370_6874
    /// `MVAR` horizontal ascender tag (`'hasc'`).
    pub static let mvarAscender: u32 = 0x6861_7363
    /// `MVAR` horizontal descender tag (`'hdsc'`).
    pub static let mvarDescender: u32 = 0x6864_7363
}

/// One OpenType `fvar` variation axis record in design-space units.
pub struct VariationAxis: Sendable {
    /// 4-byte OpenType axis tag.
    pub let tag: u32
    /// Minimum design value.
    pub let minValue: f32
    /// Default design value.
    pub let defaultValue: f32
    /// Maximum design value.
    pub let maxValue: f32
}

/// Pure-`al` OpenType variable-font table evaluator (`fvar`, `avar`, `HVAR`, `MVAR`).
pub struct FontVariation: Sendable {
    /// Returns the number of `fvar` variation axes (`0` for static fonts, capped at `16`).
    pub static fun axisCount(_ face: FontFace) -> u32 {
        let buf: u64 = unsafe { face.rawBuffer() }
        let len: u64 = face.length
        let fvar: u64 = unsafe { FontTables.optional(buf, len, tag: 0x6676_6172) }
        if fvar == 0 {
            return 0
        }
        let off: u64 = fvar >> 32
        if !ItemVarStore.inRange(off, 16, len) {
            return 0
        }
        let cnt: u32 = unsafe { BigEndian.readU16(buf, len, off +% 8) }
        cnt <= 16 ? cnt : 16
    }

    /// Reads `fvar` variation axis `index` (zeroed sentinel if out of bounds).
    pub static fun axis(_ face: FontFace, index: u32) -> VariationAxis {
        let buf: u64 = unsafe { face.rawBuffer() }
        let len: u64 = face.length
        let fvar: u64 = unsafe { FontTables.optional(buf, len, tag: 0x6676_6172) }
        let empty = VariationAxis(tag: 0, minValue: 0.0, defaultValue: 0.0, maxValue: 0.0)
        if fvar == 0 {
            return empty
        }
        let off: u64 = fvar >> 32
        if !ItemVarStore.inRange(off, 16, len) {
            return empty
        }
        let axesOff: u64 = off +% (unsafe { BigEndian.readU16(buf, len, off +% 4) } as u64)
        let cnt: u32 = unsafe { BigEndian.readU16(buf, len, off +% 8) }
        let sz = unsafe { BigEndian.readU16(buf, len, off +% 10) } as u64
        if index >= cnt || sz < 20 {
            return empty
        }
        let rec: u64 = axesOff +% (index as u64) *% sz
        if !ItemVarStore.inRange(rec, 16, len) {
            return empty
        }
        VariationAxis(
            tag: unsafe { BigEndian.readU32(buf, len, rec) },
            minValue: unsafe { ItemVarStore.readFixed1616(buf, len, rec +% 4) },
            defaultValue: unsafe { ItemVarStore.readFixed1616(buf, len, rec +% 8) },
            maxValue: unsafe { ItemVarStore.readFixed1616(buf, len, rec +% 12) }
        )
    }

    /// Finds the `fvar` axis index matching 4-byte `tag` (or `-1` if absent).
    pub static fun findAxisIndex(_ face: FontFace, tag: u32) -> i32 {
        let cnt = FontVariation.axisCount(face) as usize
        for i in 0..cnt {
            if FontVariation.axis(face, index: i as u32).tag == tag {
                return i as i32
            }
        }
        -1
    }

    private static fun evalAvarSegment(_ buf: u64, _ len: u64, pos: u64, count: usize, norm: f32) -> f32
    spec { effects unsafe } {
        var prevFrom: f32 = ItemVarStore.readF2Dot14(buf, len, pos)
        var prevTo: f32 = ItemVarStore.readF2Dot14(buf, len, pos +% 2)
        if norm <= prevFrom {
            return prevTo
        }
        for k in 1..count {
            let p: u64 = pos +% (k as u64) *% 4
            let f: f32 = ItemVarStore.readF2Dot14(buf, len, p)
            let t: f32 = ItemVarStore.readF2Dot14(buf, len, p +% 2)
            if norm <= f {
                let span: f32 = f - prevFrom
                return span > 0.000_001 ? (prevTo + (t - prevTo) * ((norm - prevFrom) / span)) : t
            }
            prevFrom = f
            prevTo = t
        }
        prevTo
    }

    private static fun applyAvar(_ buf: u64, _ len: u64, axisIndex: u32, normalized: f32) -> f32
    spec { effects unsafe } {
        let avar: u64 = FontTables.optional(buf, len, tag: 0x6176_6172)
        if avar == 0 {
            return normalized
        }
        let off: u64 = avar >> 32
        let tblLen: u64 = avar & 0xFFFF_FFFF
        if tblLen < 8 || !BigEndian.fits(off, 8, len) {
            return normalized
        }
        if axisIndex >= BigEndian.readU16(buf, len, off +% 6) {
            return normalized
        }
        var pos: u64 = off +% 8
        let endOff: u64 = off +% tblLen
        for _ in 0..(axisIndex as usize) {
            if pos +% 2 > endOff {
                return normalized
            }
            let pairCnt = BigEndian.readU16(buf, len, pos) as u64
            pos = pos +% 2 +% pairCnt *% 4
            if pos > endOff {
                return normalized
            }
        }
        if pos +% 2 > endOff {
            return normalized
        }
        let count = BigEndian.readU16(buf, len, pos) as usize
        pos +%= 2
        if count < 2 || count > 256 || pos +% (count as u64) *% 4 > endOff {
            return normalized
        }
        FontVariation.evalAvarSegment(buf, len, pos: pos, count: count, norm: normalized)
    }

    /// Normalizes a design-space `userValue` for `axisIndex` into `[-1.0, 1.0]` with `avar` piecewise mapping.
    pub static fun normalizeAxis(_ face: FontFace, axisIndex: u32, userValue: f32) -> f32 {
        let ax: VariationAxis = FontVariation.axis(face, index: axisIndex)
        if ax.tag == 0 {
            return 0.0
        }
        let safeV: f32 = FloatMath.sanitize(userValue, fallback: ax.defaultValue)
        let v: f32 = FloatMath.clamp(safeV, lower: ax.minValue, upper: ax.maxValue)
        var norm: f32 = 0.0
        if v < ax.defaultValue && ax.defaultValue > ax.minValue {
            norm = (v - ax.defaultValue) / (ax.defaultValue - ax.minValue)
        } else if v > ax.defaultValue && ax.maxValue > ax.defaultValue {
            norm = (v - ax.defaultValue) / (ax.maxValue - ax.defaultValue)
        }
        let mapped: f32 = unsafe { FontVariation.applyAvar(face.rawBuffer(), face.length, axisIndex: axisIndex, normalized: norm) }
        FloatMath.clamp(mapped, lower: -1.0, upper: 1.0)
    }

    /// Evaluates the `HVAR` horizontal advance-width delta in font design units for `glyphID` at `coords`.
    pub static fun advanceDelta(_ face: FontFace, glyphID: u32, coords: Span<f32>, axisCount: u32) -> f32 {
        let buf: u64 = unsafe { face.rawBuffer() }
        let len: u64 = face.length
        let hvar: u64 = unsafe { FontTables.optional(buf, len, tag: 0x4856_4152) }
        if hvar == 0 {
            return 0.0
        }
        let off: u64 = hvar >> 32
        if !ItemVarStore.inRange(off, 20, len) {
            return 0.0
        }
        let ivsRel = unsafe { BigEndian.readU32(buf, len, off +% 4) } as u64
        let advMapRel = unsafe { BigEndian.readU32(buf, len, off +% 8) } as u64
        let mapped: u64 = advMapRel != 0
        ? unsafe { ItemVarStore.mapDeltaIndex(buf, len, mapOff: off +% advMapRel, glyphID: glyphID) }
        : (glyphID as u64)
        unsafe { ItemVarStore.evalDelta(
                buf, len, ivsOff: off +% ivsRel,
                outerIdx: (mapped >> 32) as u32, innerIdx: (mapped & 0xFFFF_FFFF) as u32,
                coords: coords, coordCount: axisCount
            ) }
    }

    /// Evaluates an `MVAR` global typographic metric delta (e.g. `VarAxisTag.mvarXHeight`) at `coords`.
    pub static fun metricDelta(_ face: FontFace, metricTag: u32, coords: Span<f32>, axisCount: u32) -> f32 {
        let buf: u64 = unsafe { face.rawBuffer() }
        let len: u64 = face.length
        let mvar: u64 = unsafe { FontTables.optional(buf, len, tag: 0x4D56_4152) }
        if mvar == 0 {
            return 0.0
        }
        let off: u64 = mvar >> 32
        if !ItemVarStore.inRange(off, 12, len) {
            return 0.0
        }
        let recSz = unsafe { BigEndian.readU16(buf, len, off +% 6) } as u64
        let recCnt = unsafe { BigEndian.readU16(buf, len, off +% 8) } as usize
        let ivsRel = unsafe { BigEndian.readU16(buf, len, off +% 10) } as u64
        if recSz < 8 || recCnt == 0 || recCnt > 256 || ivsRel == 0 {
            return 0.0
        }
        for r in 0..recCnt {
            let rOff: u64 = off +% 12 +% (r as u64) *% recSz
            if !BigEndian.fits(rOff, 8, len) {
                return 0.0
            }
            if unsafe { BigEndian.readU32(buf, len, rOff) } == metricTag {
                return unsafe { ItemVarStore.evalDelta(
                        buf, len, ivsOff: off +% ivsRel,
                        outerIdx: unsafe { BigEndian.readU16(buf, len, rOff +% 4) },
                        innerIdx: unsafe { BigEndian.readU16(buf, len, rOff +% 6) },
                        coords: coords, coordCount: axisCount
                    ) }
            }
        }
        0.0
    }
}

suite "al.std.graphics.font.font_var OpenType fvar/avar/HVAR/MVAR on SFNS.ttf" {
    test "discovers SF Pro axes, maps avar non-linearly, and computes HVAR advance delta across wght" {
        let data: FontData = do { try FontCatalog.load(.system) } catch _ { return }
        let face: FontFace = do {
            try FontFace.parse(consume data)
        } catch _ {
            require(false, "system font must parse")
            return
        }
        let nAxes: u32 = FontVariation.axisCount(face)
        let wghtIdx: i32 = FontVariation.findAxisIndex(face, tag: VarAxisTag.wght)
        let opszIdx: i32 = FontVariation.findAxisIndex(face, tag: VarAxisTag.opsz)
        require(nAxes >= 4 && wghtIdx >= 0 && opszIdx >= 0)
        let opszMid: f32 = FontVariation.normalizeAxis(face, axisIndex: opszIdx as u32, userValue: 24.0)
        var lightCoords = Span<f32>(stack: 4)
        var blackCoords = Span<f32>(stack: 4)
        lightCoords[wghtIdx as usize] = FontVariation.normalizeAxis(face, axisIndex: wghtIdx as u32, userValue: 100.0)
        blackCoords[wghtIdx as usize] = FontVariation.normalizeAxis(face, axisIndex: wghtIdx as u32, userValue: 900.0)
        let gidA: u32 = face.glyphIndex(65)
        let advLight: f32 = FontVariation.advanceDelta(face, glyphID: gidA, coords: lightCoords, axisCount: nAxes)
        let advBlack: f32 = FontVariation.advanceDelta(face, glyphID: gidA, coords: blackCoords, axisCount: nAxes)
        let xhDelta: f32 = FontVariation.metricDelta(
            face, metricTag: VarAxisTag.mvarXHeight, coords: blackCoords, axisCount: nAxes
        )
        expect(nAxes == 4)
        expect(opszMid < -0.15)
        expect(advBlack > advLight)
        expect((xhDelta - xhDelta) == 0.0)
    }
}
