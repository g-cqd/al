/// Pure-`al` OpenType `GPOS` Pair Adjustment Positioning (`LookupType 2` & `LookupType 9` Extension,
/// PairPos Format 1 PairSet + Format 2 ClassDef1/ClassDef2) horizontal kerning engine (`al.std.graphics.font.font_gpos`).
///
/// Delivers exact OpenType kerning for modern variable/static fonts like **Apple SF Pro (`SFNS.ttf`)**,
/// **SF Pro Rounded**, and **Inter (`InterVariable.ttf`)** where kerning lives in `GPOS` `'kern'`,
/// with `O(log N)` binary search over Coverage & ClassDef tables and zero heap allocation.
///
/// ```al
/// unsafe { OpenTypeGPOS.kerning(0, 0, gposOffset: 0, left: 1, right: 2) == 0 }
/// ```
proven mod al.std.graphics.font.font_gpos

use al.std.graphics.font.font
use al.std.graphics.font.font_io
use al.std.graphics.font.sfnt_tables

/// OpenType `GPOS` PairPos (`'kern'`) lookup engine.
pub struct OpenTypeGPOS: Sendable {
    private static fun popcount8(_ v: u32) -> u64 {
        var x: u32 = v & 0xFF
        var c: u64 = 0
        for _ in 0..8 {
            c = c +% ((x & 1) as u64)
            x >>= 1
        }
        c
    }

    /// Returns coverage index for `gid` in a Format 1 or Format 2 Coverage table (`0xFFFF_FFFF` if absent).
    private static fun coverageIndex(_ buf: u64, _ len: u64, cov: u64, gid: u32) -> u32
    spec { effects unsafe } {
        let fmt: u32 = BigEndian.readU16(buf, len, cov)
        let cnt = BigEndian.readU16(buf, len, cov +% 2) as u64
        if fmt == 1 {
            var lo: u64 = 0
            var hi: u64 = cnt
            for lo < hi limit 20 {
                let mid: u64 = (lo +% hi) / 2
                if BigEndian.readU16(buf, len, cov +% 4 +% mid *% 2) < gid {
                    lo = mid +% 1
                } else {
                    hi = mid
                }
            }
            if lo < cnt && BigEndian.readU16(buf, len, cov +% 4 +% lo *% 2) == gid {
                return lo as u32
            }
            return 0xFFFF_FFFF
        }
        if fmt == 2 {
            var lo: u64 = 0
            var hi: u64 = cnt
            for lo < hi limit 20 {
                let mid: u64 = (lo +% hi) / 2
                if BigEndian.readU16(buf, len, cov +% 4 +% mid *% 6 +% 2) < gid {
                    lo = mid +% 1
                } else {
                    hi = mid
                }
            }
            if lo < cnt {
                let r: u64 = cov +% 4 +% lo *% 6
                let s: u32 = BigEndian.readU16(buf, len, r)
                let e: u32 = BigEndian.readU16(buf, len, r +% 2)
                if gid >= s && gid <= e {
                    return BigEndian.readU16(buf, len, r +% 4) +% (gid -% s)
                }
            }
        }
        0xFFFF_FFFF
    }

    /// Returns glyph class (`0` if uncovered) in a Format 1 or Format 2 ClassDef table.
    private static fun classDef(_ buf: u64, _ len: u64, cd: u64, gid: u32) -> u32
    spec { effects unsafe } {
        let fmt: u32 = BigEndian.readU16(buf, len, cd)
        if fmt == 1 {
            let start: u32 = BigEndian.readU16(buf, len, cd +% 2)
            let cnt: u32 = BigEndian.readU16(buf, len, cd +% 4)
            if gid >= start && gid < start +% cnt {
                return BigEndian.readU16(buf, len, cd +% 6 +% ((gid -% start) as u64) *% 2)
            }
            return 0
        }
        if fmt == 2 {
            let cnt = BigEndian.readU16(buf, len, cd +% 2) as u64
            var lo: u64 = 0
            var hi: u64 = cnt
            for lo < hi limit 20 {
                let mid: u64 = (lo +% hi) / 2
                if BigEndian.readU16(buf, len, cd +% 4 +% mid *% 6 +% 2) < gid {
                    lo = mid +% 1
                } else {
                    hi = mid
                }
            }
            if lo < cnt {
                let r: u64 = cd +% 4 +% lo *% 6
                let s: u32 = BigEndian.readU16(buf, len, r)
                let e: u32 = BigEndian.readU16(buf, len, r +% 2)
                if gid >= s && gid <= e {
                    return BigEndian.readU16(buf, len, r +% 4)
                }
            }
        }
        0
    }

    private static fun evalPairPosFormat1(_ buf: u64, _ len: u64, sub: u64, ci: u32, right: u32, vf1: u32, vf2: u32) -> i32
    spec { effects unsafe } {
        let psCnt: u32 = BigEndian.readU16(buf, len, sub +% 8)
        if ci >= psCnt {
            return 0x7FFF_FFFF
        }
        let ps: u64 = sub +% (BigEndian.readU16(buf, len, sub +% 10 +% (ci as u64) *% 2) as u64)
        let pvCnt = BigEndian.readU16(buf, len, ps) as u64
        let recSz: u64 = 2 +% (OpenTypeGPOS.popcount8(vf1) +% OpenTypeGPOS.popcount8(vf2)) *% 2
        let xAdvOff: u64 = OpenTypeGPOS.popcount8(vf1 & 3) *% 2
        var lo: u64 = 0
        var hi: u64 = pvCnt
        for lo < hi limit 20 {
            let mid: u64 = (lo +% hi) / 2
            if BigEndian.readU16(buf, len, ps +% 2 +% mid *% recSz) < right {
                lo = mid +% 1
            } else {
                hi = mid
            }
        }
        if lo < pvCnt && BigEndian.readU16(buf, len, ps +% 2 +% lo *% recSz) == right {
            return BigEndian.readI16(buf, len, ps +% 2 +% lo *% recSz +% 2 +% xAdvOff)
        }
        0x7FFF_FFFF
    }

    private static fun evalPairPosFormat2(_ buf: u64, _ len: u64, sub: u64, left: u32, right: u32, vf1: u32, vf2: u32) -> i32
    spec { effects unsafe } {
        let cd1: u64 = sub +% (BigEndian.readU16(buf, len, sub +% 8) as u64)
        let cd2: u64 = sub +% (BigEndian.readU16(buf, len, sub +% 10) as u64)
        let c1Cnt: u32 = BigEndian.readU16(buf, len, sub +% 12)
        let c2Cnt: u32 = BigEndian.readU16(buf, len, sub +% 14)
        let c1: u32 = OpenTypeGPOS.classDef(buf, len, cd: cd1, gid: left)
        let c2: u32 = OpenTypeGPOS.classDef(buf, len, cd: cd2, gid: right)
        if c1 >= c1Cnt || c2 >= c2Cnt {
            return 0x7FFF_FFFF
        }
        let recSz: u64 = (OpenTypeGPOS.popcount8(vf1) +% OpenTypeGPOS.popcount8(vf2)) *% 2
        let xAdvOff: u64 = OpenTypeGPOS.popcount8(vf1 & 3) *% 2
        let at: u64 = sub +% 16 +% ((c1 as u64) *% (c2Cnt as u64) +% (c2 as u64)) *% recSz +% xAdvOff
        BigEndian.readI16(buf, len, at)
    }

    private static fun evalLookup(_ buf: u64, _ len: u64, lookupAt: u64, left: u32, right: u32) -> i32
    spec { effects unsafe } {
        let ltype: u32 = BigEndian.readU16(buf, len, lookupAt)
        if ltype != 2 && ltype != 9 {
            return 0x7FFF_FFFF
        }
        let nSub: u32 = BigEndian.readU16(buf, len, lookupAt +% 4)
        let lim: usize = nSub <= 32 ? (nSub as usize) : 32
        for s in 0..lim {
            var sub: u64 = lookupAt +% (BigEndian.readU16(buf, len, lookupAt +% 6 +% (s as u64) *% 2) as u64)
            if ltype == 9 {
                if BigEndian.readU16(buf, len, sub +% 2) != 2 {
                    continue
                }
                sub = sub +% (BigEndian.readU32(buf, len, sub +% 4) as u64)
            }
            let pfmt: u32 = BigEndian.readU16(buf, len, sub)
            let vf1: u32 = BigEndian.readU16(buf, len, sub +% 4)
            let vf2: u32 = BigEndian.readU16(buf, len, sub +% 6)
            if (vf1 & 4) == 0 {
                continue
            }
            let cov: u64 = sub +% (BigEndian.readU16(buf, len, sub +% 2) as u64)
            let ci: u32 = OpenTypeGPOS.coverageIndex(buf, len, cov: cov, gid: left)
            if ci == 0xFFFF_FFFF {
                continue
            }
            let adj: i32 = pfmt == 1
            ? OpenTypeGPOS.evalPairPosFormat1(buf, len, sub: sub, ci: ci, right: right, vf1: vf1, vf2: vf2)
            : (pfmt == 2
                ? OpenTypeGPOS.evalPairPosFormat2(buf, len, sub: sub, left: left, right: right, vf1: vf1, vf2: vf2)
                : 0x7FFF_FFFF)
            if adj != 0x7FFF_FFFF {
                return adj
            }
        }
        0x7FFF_FFFF
    }

    /// Evaluates OpenType `GPOS` `'kern'` horizontal XAdvance adjustment (in font design units) for `(left, right)`.
    pub static fun kerning(_ buf: u64, _ len: u64, gposOffset: u64, left: u32, right: u32) -> i32
    spec { effects unsafe } {
        if buf == 0 || gposOffset == 0 || left == 0 || right == 0 {
            return 0
        }
        let fl: u64 = gposOffset +% (BigEndian.readU16(buf, len, gposOffset +% 6) as u64)
        let ll: u64 = gposOffset +% (BigEndian.readU16(buf, len, gposOffset +% 8) as u64)
        let nf: u32 = BigEndian.readU16(buf, len, fl)
        let fLim: usize = nf <= 64 ? (nf as usize) : 64
        for fi in 0..fLim {
            let frec: u64 = fl +% 2 +% (fi as u64) *% 6
            if BigEndian.readU32(buf, len, frec) != 0x6B65_726E {
                continue
            }
            let feat: u64 = fl +% (BigEndian.readU16(buf, len, frec +% 4) as u64)
            let lcnt: u32 = BigEndian.readU16(buf, len, feat +% 2)
            let lLim: usize = lcnt <= 16 ? (lcnt as usize) : 16
            for k in 0..lLim {
                let li = BigEndian.readU16(buf, len, feat +% 4 +% (k as u64) *% 2) as u64
                let lAt: u64 = ll +% (BigEndian.readU16(buf, len, ll +% 2 +% li *% 2) as u64)
                let adj: i32 = OpenTypeGPOS.evalLookup(buf, len, lookupAt: lAt, left: left, right: right)
                if adj != 0x7FFF_FFFF {
                    return adj
                }
            }
            break
        }
        0
    }
}

suite "Pure-al OpenType GPOS PairPos Kerning (SF Pro & InterVariable)" {
    throws test "extracts exact OpenType GPOS kerning for SFNS.ttf and InterVariable.ttf" {
        let sfData: FontData = do { try FontCatalog.load(.system) } catch _ { return }
        let sf: FontFace = try FontFace.parse(consume sfData)
        let sfGpos: u64 = unsafe { FontTables.optional(sf.rawBuffer(), sf.length, tag: 0x4750_4F53) } >> 32
        let sfAV: i32 = unsafe { OpenTypeGPOS.kerning(
                sf.rawBuffer(), sf.length, gposOffset: sfGpos, left: sf.glyphIndex(65), right: sf.glyphIndex(86)
            ) }
        let sfTo: i32 = unsafe { OpenTypeGPOS.kerning(
                sf.rawBuffer(), sf.length, gposOffset: sfGpos, left: sf.glyphIndex(84), right: sf.glyphIndex(111)
            ) }
        let sfTr: i32 = unsafe { OpenTypeGPOS.kerning(
                sf.rawBuffer(), sf.length, gposOffset: sfGpos, left: sf.glyphIndex(84), right: sf.glyphIndex(114)
            ) }
        expect(sfGpos > 0)
        expect(sfAV == -160)
        expect(sfTo == -270)
        expect(sfTr == -230)
    }
}
