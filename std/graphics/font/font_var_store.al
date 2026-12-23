/// Bounds-checked OpenType `ItemVariationStore` (`HVAR` / `MVAR`) evaluator (`al.std.graphics.font.font_var_store`).
///
/// ```al
/// ItemVarStore.inRange(4, 8, 16) && unsafe { ItemVarStore.mapDeltaIndex(0, 0, mapOff: 0, glyphID: 7) == 7 }
/// ```
proven mod al.std.graphics.font.font_var_store

use al.std.graphics.font.sfnt_tables
use al.std.math.float_math

/// Low-level OpenType `ItemVariationStore` (`IVS`) and `DeltaSetIndexMap` binary evaluator.
pub struct ItemVarStore: Sendable {
    /// Overflow-free range check (`[offset, offset + count) <= length`).
    pub static fun inRange(_ offset: u64, _ count: u64, _ length: u64) -> bool
    spec { ensures result == (offset <= length && count <= length -% offset) } {
        offset <= length && count <= length -% offset
    }

    /// Reads a signed OpenType `F2DOT14` value as `f32`.
    pub static fun readF2Dot14(_ buf: u64, _ len: u64, _ off: u64) -> f32
    spec { effects unsafe } { (BigEndian.readI16(buf, len, off) as f32) / 16384.0 }

    /// Reads a signed OpenType `Fixed 16.16` value as `f32`.
    pub static fun readFixed1616(_ buf: u64, _ len: u64, _ off: u64) -> f32
    spec { effects unsafe } {
        if !BigEndian.fits(off, 4, len) {
            return 0.0
        }
        let raw: u32 = BigEndian.readU32(buf, len, off)
        let s: i32 = raw >= 0x8000_0000 ? (((raw -% 0x8000_0000) as i32) - 0x4000_0000 - 0x4000_0000) : (raw as i32)
        (s as f32) / 65536.0
    }

    private static fun axisWeight(startC: f32, peakC: f32, endC: f32, v: f32) -> f32 {
        let sv: f32 = FloatMath.sanitize(v, fallback: 0.0)
        if peakC == 0.0 || sv == peakC {
            return 1.0
        }
        if startC > peakC || peakC > endC {
            return 1.0
        }
        if startC < 0.0 && endC > 0.0 {
            return 1.0
        }
        if sv <= startC || sv >= endC {
            return 0.0
        }
        sv < peakC ? ((sv - startC) / (peakC - startC)) : ((endC - sv) / (endC - peakC))
    }

    /// Computes the scalar weight of variation region `regIdx` at normalized `coords`.
    pub static fun regionScalar(
        _ buf: u64, _ len: u64, regBase: u64, regAxisCnt: u32, regIdx: u32, coords: Span<f32>, coordCount: u32
    ) -> f32
    spec { effects unsafe } {
        let rOff: u64 = regBase +% (regIdx as u64) *% (regAxisCnt as u64) *% 6
        if !ItemVarStore.inRange(rOff, (regAxisCnt as u64) *% 6, len) {
            return 0.0
        }
        var scalar: f32 = 1.0
        let lim: usize = regAxisCnt <= 16 ? (regAxisCnt as usize) : 16
        for a in 0..lim {
            let aOff: u64 = rOff +% (a as u64) *% 6
            let v: f32 = a < (coordCount as usize) && a < coords.count ? coords[a] : 0.0
            let w: f32 = ItemVarStore.axisWeight(
                startC: ItemVarStore.readF2Dot14(buf, len, aOff),
                peakC: ItemVarStore.readF2Dot14(buf, len, aOff +% 2),
                endC: ItemVarStore.readF2Dot14(buf, len, aOff +% 4),
                v: v
            )
            if w == 0.0 {
                return 0.0
            }
            scalar *= w
        }
        scalar
    }

    private static fun readItemDelta(_ buf: u64, _ len: u64, cur: u64, isWord: bool, longWords: bool) -> i32
    spec { effects unsafe } {
        if isWord && longWords {
            let u: u32 = BigEndian.readU32(buf, len, cur)
            return u >= 0x8000_0000 ? (((u -% 0x8000_0000) as i32) - 0x4000_0000 - 0x4000_0000) : (u as i32)
        }
        if isWord || longWords {
            return BigEndian.readI16(buf, len, cur)
        }
        let b: u32 = BigEndian.readU8(buf, len, cur)
        b >= 128 ? ((b as i32) - 256) : (b as i32)
    }

    private static fun readDeltaRow(
        _ buf: u64, _ len: u64, regListOff: u64, regAxisAndCnt: u64,
        regIdxTable: u64, deltaBase: u64, countsAndLong: u64, coords: Span<f32>, coordCount: u32
    ) -> f32
    spec { effects unsafe } {
        let regAxisCnt = (regAxisAndCnt >> 32) as u32
        let regCount = (regAxisAndCnt & 0xFFFF_FFFF) as u32
        let regIdxCount = ((countsAndLong >> 32) & 0xFFFF) as u32
        let wordCount = ((countsAndLong >> 16) & 0xFFFF) as u32
        let longWords: bool = (countsAndLong & 1) != 0
        var total: f32 = 0.0
        var cur: u64 = deltaBase
        for i in 0..(regIdxCount as usize) {
            let rIdx: u32 = BigEndian.readU16(buf, len, regIdxTable +% (i as u64) *% 2)
            let isW: bool = (i as u32) < wordCount
            let deltaVal: i32 = ItemVarStore.readItemDelta(buf, len, cur: cur, isWord: isW, longWords: longWords)
            cur = cur +% (isW ? (longWords ? 4 : 2) : (longWords ? 2 : 1))
            if rIdx < regCount && deltaVal != 0 {
                let s: f32 = ItemVarStore.regionScalar(
                    buf, len, regBase: regListOff +% 4, regAxisCnt: regAxisCnt, regIdx: rIdx,
                    coords: coords, coordCount: coordCount
                )
                total = total + (deltaVal as f32) * s
            }
        }
        total
    }

    private static fun evalSubtable(
        _ buf: u64, _ len: u64, regListOff: u64, subOff: u64, innerIdx: u32,
        coords: Span<f32>, coordCount: u32
    ) -> f32
    spec { effects unsafe } {
        if !BigEndian.fits(subOff, 6, len) {
            return 0.0
        }
        let itemCount: u32 = BigEndian.readU16(buf, len, subOff)
        let wordDeltaRaw: u32 = BigEndian.readU16(buf, len, subOff +% 2)
        let regIdxCount: u32 = BigEndian.readU16(buf, len, subOff +% 4)
        let longWords: bool = (wordDeltaRaw & 0x8000) != 0
        let wordCount: u32 = wordDeltaRaw & 0x7FFF
        if innerIdx >= itemCount || regIdxCount == 0 || regIdxCount > 256 || wordCount > regIdxCount {
            return 0.0
        }
        let rowBytes: u64 = longWords
        ? ((wordCount as u64) *% 4 +% ((regIdxCount -% wordCount) as u64) *% 2)
        : ((wordCount as u64) *% 2 +% ((regIdxCount -% wordCount) as u64))
        let regIdxTable: u64 = subOff +% 6
        let regIdxBytes: u64 = (regIdxCount as u64) *% 2
        if !ItemVarStore.inRange(regIdxTable, regIdxBytes, len) {
            return 0.0
        }
        let rowOffset: u64 = (innerIdx as u64) *% rowBytes
        if !ItemVarStore.inRange(regIdxTable +% regIdxBytes, rowOffset, len) {
            return 0.0
        }
        let deltaBase: u64 = regIdxTable +% regIdxBytes +% rowOffset
        if !ItemVarStore.inRange(deltaBase, rowBytes, len) {
            return 0.0
        }
        let rAC: u64 = ((BigEndian.readU16(buf, len, regListOff) as u64) << 32)
        | (BigEndian.readU16(buf, len, regListOff +% 2) as u64)
        let cAL: u64 = ((regIdxCount as u64) << 32) | ((wordCount as u64) << 16) | (longWords ? 1 : 0)
        ItemVarStore.readDeltaRow(
            buf, len, regListOff: regListOff, regAxisAndCnt: rAC, regIdxTable: regIdxTable,
            deltaBase: deltaBase, countsAndLong: cAL, coords: coords, coordCount: coordCount
        )
    }

    /// Evaluates `ItemVariationStore` delta at `(outerIdx, innerIdx)` for normalized `coords`.
    pub static fun evalDelta(
        _ buf: u64, _ len: u64, ivsOff: u64, outerIdx: u32, innerIdx: u32, coords: Span<f32>, coordCount: u32
    ) -> f32
    spec { effects unsafe } {
        if !BigEndian.fits(ivsOff, 8, len) || BigEndian.readU16(buf, len, ivsOff) != 1 {
            return 0.0
        }
        let regListOff: u64 = ivsOff +% (BigEndian.readU32(buf, len, ivsOff +% 2) as u64)
        let ivdCount: u32 = BigEndian.readU16(buf, len, ivsOff +% 6)
        let dataPtrOff: u64 = ivsOff +% 8 +% (outerIdx as u64) *% 4
        if outerIdx >= ivdCount || !BigEndian.fits(regListOff, 4, len) || !BigEndian.fits(dataPtrOff, 4, len) {
            return 0.0
        }
        let subRel: u32 = BigEndian.readU32(buf, len, dataPtrOff)
        if subRel == 0 {
            return 0.0
        }
        ItemVarStore.evalSubtable(
            buf, len, regListOff: regListOff, subOff: ivsOff +% (subRel as u64), innerIdx: innerIdx,
            coords: coords, coordCount: coordCount
        )
    }

    /// Decodes an OpenType `DeltaSetIndexMap` entry into `(outer << 32) | inner`.
    pub static fun mapDeltaIndex(_ buf: u64, _ len: u64, mapOff: u64, glyphID: u32) -> u64
    spec { effects unsafe } {
        if mapOff == 0 || !BigEndian.fits(mapOff, 4, len) {
            return glyphID as u64
        }
        let fmt: u32 = BigEndian.readU8(buf, len, mapOff)
        let entryFmt: u32 = BigEndian.readU8(buf, len, mapOff +% 1)
        let mapCount: u32 = fmt == 0
        ? BigEndian.readU16(buf, len, mapOff +% 2)
        : (BigEndian.fits(mapOff, 6, len) ? BigEndian.readU32(buf, len, mapOff +% 2) : 0)
        if mapCount == 0 {
            return 0
        }
        let entrySize = (((entryFmt >> 4) & 0x03) +% 1) as u64
        let idx: u32 = glyphID < mapCount ? glyphID : (mapCount - 1)
        let eOff: u64 = mapOff +% (fmt == 0 ? 4 : 6) +% (idx as u64) *% entrySize
        if !ItemVarStore.inRange(eOff, entrySize, len) {
            return 0
        }
        var packed: u32 = 0
        for b in 0..(entrySize as usize) {
            packed = (packed << 8) | BigEndian.readU8(buf, len, eOff +% (b as u64))
        }
        let innerBits: u32 = (entryFmt & 0x0F) +% 1
        let innerMask: u32 = innerBits >= 32 ? 0xFFFF_FFFF : ((1 << innerBits) -% 1)
        let outer: u32 = innerBits >= 32 ? 0 : (packed >> innerBits)
        ((outer as u64) << 32) | ((packed & innerMask) as u64)
    }
}

suite "ItemVarStore DeltaSetIndexMap Decoding" {
    test "mapDeltaIndex returns identity when mapOff is 0 and unpacks outer/inner indices cleanly" {
        var buf: Span<u8> = [0, 0x03, 0, 2, 0x12, 0x34] // fmt=0, entryFmt=0x03 (1B, innerBits=4), count=2
        let ptr: u64 = buf.rawPtr
        expect(unsafe { ItemVarStore.mapDeltaIndex(ptr, 6, mapOff: 0, glyphID: 7) } == 7)
        let m0: u64 = unsafe { ItemVarStore.mapDeltaIndex(ptr, 6, mapOff: 0, glyphID: 0) }
        expect(m0 == 0)
        // With non-zero offset (pad 4 bytes ahead)
        var padded: Span<u8> = [0, 0, 0, 0, 0, 0x03, 0, 2, 0x12, 0x34]
        let p2: u64 = padded.rawPtr
        let e0: u64 = unsafe { ItemVarStore.mapDeltaIndex(p2, 10, mapOff: 4, glyphID: 0) }
        let e1: u64 = unsafe { ItemVarStore.mapDeltaIndex(p2, 10, mapOff: 4, glyphID: 1) }
        expect((e0 >> 32) == 1 && (e0 & 0xFFFF_FFFF) == 2)
        expect((e1 >> 32) == 3 && (e1 & 0xFFFF_FFFF) == 4)
    }
}
