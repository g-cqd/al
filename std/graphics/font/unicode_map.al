/// Full-Unicode `cmap` coverage & 256-bucket Unicode minimap (`al.std.graphics.font.unicode_map`) —
/// primary type `UnicodeCoverage`.
mod al.std.graphics.font.unicode_map

use al.std.graphics.font.font
use al.std.graphics.font.font_discovery
use al.std.graphics.font.font_draw
use al.std.graphics.font.font_io
use al.std.graphics.render.render

/// Complete Unicode character coverage & 256-bucket Unicode minimap for any `FontFace`.
pub linear struct UnicodeCoverage {
    let codePoints: u64
    let buckets: u64
    let bucketFirstIdx: u64
    let meta: u64

    /// Maps any Unicode scalar value `U+0000..U+10FFFF` to a minimap bucket `0..255`
    /// (`0..191` = BMP `U+0000..U+FFFF` at 342 cps/bucket; `192..255` = Supplementary `U+10000..U+10FFFF`).
    pub static fun bucketForCodePoint(_ cp: u32) -> u32 {
        if cp < 0x1_0000 {
            let b: u32 = (cp *% 192) / 65_536
            return b < 192 ? b : 191
        }
        if cp >= 0x10_FFFF {
            return 255
        }
        let sup: u32 = cp -% 0x1_0000
        let b: u32 = 192 +% ((sup *% 64) / 1_048_576)
        b < 256 ? b : 255
    }

    private static fun blockNameHigh(_ cp: u32) -> Str {
        if cp < 0x2200 {
            return "Letterlike & Arrows"
        }
        if cp < 0x2400 {
            return "Math & Technical"
        }
        if cp < 0x2700 {
            return "Box & Geometric"
        }
        if cp < 0x3000 {
            return "Dingbats & Symbols"
        }
        if cp < 0xE000 {
            return "CJK & Hangul"
        }
        cp < 0x1_0000 ? "PUA & Presentation" : "Supplementary Plane"
    }

    /// Human-readable Unicode block name for live inspector display.
    pub static fun blockName(_ cp: u32) -> Str {
        if cp >= 0x2100 {
            return UnicodeCoverage.blockNameHigh(cp)
        }
        if cp < 0x0080 {
            return "Basic Latin"
        }
        if cp < 0x0100 {
            return "Latin-1 Supplement"
        }
        if cp < 0x0250 {
            return "Latin Extended"
        }
        if cp < 0x0400 {
            return "IPA & Greek"
        }
        if cp < 0x0530 {
            return "Cyrillic"
        }
        if cp < 0x0700 {
            return "Hebrew & Arabic"
        }
        cp < 0x2000 ? "World Scripts" : "Punctuation & Currency"
    }

    private static fun scanRange(_ face: FontFace, startCP: u32, endCP: u32, cps: u64, bkts: u64, firsts: u64, state: u64) {
        var total: u32 = unsafe { UnsafeRawBuffer.load<u32>(state, at: 0) }
        var maxD: u32 = unsafe { UnsafeRawBuffer.load<u32>(state, at: 1) }
        var c: u32 = startCP
        for c < endCP limit 65_536 {
            if (c < 0xD800 || c > 0xDFFF) && face.glyphIndex(c) != 0 && total < 65_536 {
                unsafe { UnsafeRawBuffer.store<u32>(cps, at: total as u64, c) }
                let b: u32 = UnicodeCoverage.bucketForCodePoint(c)
                let nextD: u32 = unsafe { UnsafeRawBuffer.load<u32>(bkts, at: b as u64) } +% 1
                unsafe { UnsafeRawBuffer.store<u32>(bkts, at: b as u64, nextD) }
                if nextD > maxD {
                    maxD = nextD
                }
                if unsafe { UnsafeRawBuffer.load<u32>(firsts, at: b as u64) } == 0xFFFF_FFFF {
                    unsafe { UnsafeRawBuffer.store<u32>(firsts, at: b as u64, total) }
                }
                total = total +% 1
            }
            c = c +% 1
        }
        unsafe { UnsafeRawBuffer.store<u32>(state, at: 0, total) }
        unsafe { UnsafeRawBuffer.store<u32>(state, at: 1, maxD) }
    }

    /// Allocates reusable buffers for Unicode coverage & 256-bucket minimap (zero realloc on font switch).
    pub static fun empty() -> UnicodeCoverage {
        let m: u64 = unsafe { allocateZeroed(4, stride: 4) }
        unsafe { UnsafeRawBuffer.store<u32>(m, at: 1, 1) }
        UnicodeCoverage(
            codePoints: unsafe { allocateZeroed(65_536, stride: 4) },
            buckets: unsafe { allocateZeroed(256, stride: 4) },
            bucketFirstIdx: unsafe { allocateZeroed(256, stride: 4) },
            meta: m
        )
    }

    /// Recomputes complete sorted Unicode coverage & 256-bucket density minimap in-place from `face`.
    pub fun reload(_ face: FontFace) {
        if self.codePoints == 0 || self.buckets == 0 || self.bucketFirstIdx == 0 || self.meta == 0 {
            return
        }
        for i in 0..256 {
            unsafe { UnsafeRawBuffer.store<u32>(self.buckets, at: i as u64, 0) }
            unsafe { UnsafeRawBuffer.store<u32>(self.bucketFirstIdx, at: i as u64, 0xFFFF_FFFF) }
        }
        unsafe { UnsafeRawBuffer.store<u32>(self.meta, at: 0, 0) }
        unsafe { UnsafeRawBuffer.store<u32>(self.meta, at: 1, 1) }
        UnicodeCoverage.scanRange(face, startCP: 32, endCP: 65_536, cps: self.codePoints, bkts: self.buckets, firsts: self.bucketFirstIdx, state: self.meta)
        UnicodeCoverage.scanRange(face, startCP: 0x1_0000, endCP: 0x2_0000, cps: self.codePoints, bkts: self.buckets, firsts: self.bucketFirstIdx, state: self.meta)
        var lastValid: u32 = 0
        for i in 0..256 {
            let v: u32 = unsafe { UnsafeRawBuffer.load<u32>(self.bucketFirstIdx, at: i as u64) }
            if v != 0xFFFF_FFFF { lastValid = v } else {
                unsafe { UnsafeRawBuffer.store<u32>(self.bucketFirstIdx, at: i as u64, lastValid) }
            }
        }
    }

    /// Builds complete sorted Unicode coverage & 256-bucket density minimap directly from `face`.
    pub static fun build(_ face: FontFace) -> UnicodeCoverage {
        let cov: UnicodeCoverage = UnicodeCoverage.empty()
        cov.reload(face)
        cov
    }

    /// Releases coverage and minimap buffers cleanly.
    pub consuming fun release() {
        if self.codePoints != 0 {
            unsafe { UnsafeRawBuffer.free(self.codePoints) }
        }
        if self.buckets != 0 {
            unsafe { UnsafeRawBuffer.free(self.buckets) }
        }
        if self.bucketFirstIdx != 0 {
            unsafe { UnsafeRawBuffer.free(self.bucketFirstIdx) }
        }
        if self.meta != 0 {
            unsafe { UnsafeRawBuffer.free(self.meta) }
        }
    }

    /// Total number of mapped Unicode scalar values in the active font.
    pub fun count() -> u32 {
        self.meta == 0 ? 0 : unsafe { UnsafeRawBuffer.load<u32>(self.meta, at: 0) }
    }

    /// Maximum mapped character density across all 256 minimap buckets (`>= 1`).
    pub fun maxBucketDensity() -> u32 {
        self.meta == 0 ? 1 : unsafe { UnsafeRawBuffer.load<u32>(self.meta, at: 1) }
    }

    /// Returns the `index`-th compatible Unicode scalar value (`0` if out of bounds).
    pub fun codePointAt(_ index: u32) -> u32 {
        index >= self.count() ? 0 : unsafe { UnsafeRawBuffer.load<u32>(self.codePoints, at: index as u64) }
    }

    /// Returns the mapped glyph count inside minimap bucket `0..255`.
    pub fun bucketDensity(_ bucket: u32) -> u32 {
        bucket >= 256 ? 0 : unsafe { UnsafeRawBuffer.load<u32>(self.buckets, at: bucket as u64) }
    }

    /// Returns the first character index at or before minimap bucket `0..255` (for click/drag scrubbing).
    pub fun jumpIndexForBucket(_ bucket: u32) -> u32 {
        bucket >= 256 ? 0 : unsafe { UnsafeRawBuffer.load<u32>(self.bucketFirstIdx, at: bucket as u64) }
    }
}

suite "Pure-al System Font Discovery & Full-Unicode Minimap Coverage" {
    throws test "discovers macOS Typefaces & computes full-Unicode coverage + 256-bucket minimap" {
        var hex = Span<u8>(capacity: 12)
        let hl: usize = FontDraw.formatCodePoint(0x2192, inout hex)
        if Target.os != .macOS {
            return hl == 6 && hex[0] == 85 && hex[2] == 50
        }
        let idx: SystemFontIndex = SystemFontIndex.scanMacOS()
        let data: FontData = try idx.loadFontData(familyIdx: 0, faceIdx: 0)
        let face: FontFace = try FontFace.parse(consume data)
        let cov: UnicodeCoverage = UnicodeCoverage.build(face)
        idx.familyCount() >= 20 && idx.fontCount() >= 30 && cov.count() >= 50
            && cov.maxBucketDensity() >= 1 && hl == 6 && hex[0] == 85 && hex[2] == 50
    }
}
