/// `al` CoreFont / OpenType (`sfnt`) `FontFace` parser & glyph/metric queries (`al.std.graphics.font.font`).
///
/// Parses `head`, `maxp`, `hhea`, `hmtx`, `OS/2` (`capHeight`/`xHeight`), `cmap` (Format 4 BMP +
/// Format 12 full Unicode `U+0000..U+10FFFF`), legacy `kern` Format 0, and `loca`/`glyf` boxes.
///
/// ```al
/// let ok: bool = do {
///     let data: FontData = try FontCatalog.load(.system)
///     let face: FontFace = try FontFace.parse(consume data)
///     face.unitsPerEm > 0 && face.glyphIndex(65) > 0
/// } catch _ { Target.os != .macOS }
/// ok
/// ```
proven mod al.std.graphics.font.font

use al.std.core.protocols
use al.std.graphics.font.font_io
use al.std.graphics.font.sfnt_tables
use al.std.text.string
use al.std.text.text_stream

@target(posix)
extern "C" {
    fun munmap(_ addr: u64, _ len: usize) -> i32
}

/// Pure cross-platform OpenType / TrueType face metric summary (`no_alloc`, `TextOutputStreamable`, `Sendable`).
pub struct FontFaceSummary: Equatable, TextOutputStreamable, Sendable {
    /// Design-space units per em (`head.unitsPerEm`).
    pub let unitsPerEm: u32
    /// Typographic ascender in font design units.
    pub let ascender: i32
    /// Typographic descender in font design units.
    pub let descender: i32
    /// Total number of glyphs declared in `maxp.numGlyphs`.
    pub let glyphCount: u32

    /// `TextOutputStreamable`: streams `"FontFaceSummary(upem=<u>, asc=<a>, desc=<d>, glyphs=<g>)"` (`0` allocs on `TextSpanSink`).
    pub fun write(to out: inout some TextOutputStream) -> bool {
        TextStreamFmt.writeText(to: &out, b"FontFaceSummary(upem=")
            && TextStreamFmt.writeU64(to: &out, self.unitsPerEm as u64)
            && TextStreamFmt.writeText(to: &out, b", asc=")
            && TextStreamFmt.writeI64(to: &out, self.ascender as i64)
            && TextStreamFmt.writeText(to: &out, b", desc=")
            && TextStreamFmt.writeI64(to: &out, self.descender as i64)
            && TextStreamFmt.writeText(to: &out, b", glyphs=")
            && TextStreamFmt.writeU64(to: &out, self.glyphCount as u64)
            && TextStreamFmt.writeByte(to: &out, ')')
    }

    /// Formats this face summary into an owned `String`.
    pub fun toString() -> String {
        var s = String(capacity: 80)
        _ = self.write(to: &s)
        s
    }
}

/// Parsed OpenType / TrueType (`sfnt`) font face (`linear struct` owning its `mmap` backing).
pub linear struct FontFace: TextOutputStreamable {
    let buffer: u64
    /// Total byte length of the mapped font file.
    pub let length: u64
    /// Design-space units per em (`head.unitsPerEm`).
    pub let unitsPerEm: u32
    /// Typographic ascender in font design units.
    pub let ascender: i32
    /// Typographic descender in font design units (typically negative).
    pub let descender: i32
    /// Additional inter-line gap in font design units.
    pub let lineGap: i32
    /// Capital letter height in font design units (`OS/2.sCapHeight`).
    pub let capHeight: i32
    /// Lowercase x-height in font design units (`OS/2.sxHeight`).
    pub let xHeight: i32
    /// Total number of glyphs declared in `maxp.numGlyphs`.
    pub let glyphCount: u32
    /// Number of horizontal metric entries in `hhea.numberOfHMetrics`.
    pub let hMetricCount: u32
    let hmtxOffset: u64
    let cmap4Offset: u64
    let cmap12Offset: u64
    let locaOffset: u64
    let glyfOffset: u64
    let glyfLength: u64
    let kern0Offset: u64
    let locaIsLong: bool
    let owned: bool

    /// Parses an `sfnt` font taking exclusive ownership of `data` (unmaps `data` automatically on error).
    pub static fun parse(data: consuming FontData) throws(FontError) -> FontFace {
        let ptr: u64 = unsafe { data.rawPointer }
        let len: u64 = data.byteCount
        let face: FontFace = do {
            try unsafe { FontFace.parseRaw(ptr, length: len, owned: true) }
        } catch err {
            data.release()
            throw err
        }
        let _transferred: u64 = unsafe { data.intoRaw() }
        face
    }

    /// Releases the owned `mmap` backing cleanly (no-op for borrowed internal handles).
    pub consuming fun release() {
        if Target.arch == .wasm32 {
            return
        }
        if self.owned && self.buffer != 0 && self.length > 0 {
            let _rc: i32 = switch Target.os {
                case .macOS, .iOS, .linux { munmap(self.buffer, self.length as usize) }
            }
        }
    }

    /// Transfers ownership of the backing `mmap` pointer to another linear owner (`effects unsafe`).
    pub consuming fun intoRaw() -> u64
    spec { effects unsafe } { self.buffer }

    /// `true` if this `FontFace` owns its underlying `mmap` mapping.
    pub var isOwned: bool { self.owned }

    private static fun validateHeader(_ buffer: u64, _ length: u64) throws(FontError)
    spec { effects unsafe } {
        if buffer == 0 || length < 12 {
            throw .truncated
        }
        let ver: u32 = BigEndian.readU32(buffer, length, 0)
        if ver != 0x0001_0000 && ver != 0x7472_7565 && ver != 0x4F54_544F {
            throw .badMagic(ver)
        }
    }

    /// Parses an `sfnt` font from raw memory (`effects unsafe`, for internal loaders/tests).
    pub static fun parseRaw(_ buffer: u64, length: u64, owned: bool = false) throws(FontError) -> FontFace
    spec { effects unsafe } {
        try FontFace.validateHeader(buffer, length)
        let head: u64 = (try FontTables.find(buffer, length, tag: 0x6865_6164)) >> 32
        let maxp: u64 = (try FontTables.find(buffer, length, tag: 0x6D61_7870)) >> 32
        let hhea: u64 = (try FontTables.find(buffer, length, tag: 0x6868_6561)) >> 32
        let hmtx: u64 = try FontTables.find(buffer, length, tag: 0x686D_7478)
        let cmap: u64 = (try FontTables.find(buffer, length, tag: 0x636D_6170)) >> 32
        let magic: u32 = BigEndian.readU32(buffer, length, head +% 12)
        if magic != 0x5F0F_3CF5 {
            throw .badMagic(magic)
        }
        let nhm: u32 = BigEndian.readU16(buffer, length, hhea +% 34)
        if nhm == 0 || (nhm as u64) *% 4 > (hmtx & 0xFFFF_FFFF) {
            throw .truncated
        }
        let c4: u64 = FontTables.findCmap(buffer, length, cmap: cmap, format: 4)
        let c12: u64 = FontTables.findCmap(buffer, length, cmap: cmap, format: 12)
        if c4 == 0 && c12 == 0 {
            throw .unsupportedCmap
        }
        let glyfRec: u64 = FontTables.optional(buffer, length, tag: 0x676C_7966)
        let os2Rec: u64 = FontTables.optional(buffer, length, tag: 0x4F53_2F32)
        let os2Off: u64 = os2Rec >> 32
        let hasCap: bool = os2Off != 0 && (os2Rec & 0xFFFF_FFFF) >= 90 && BigEndian.readU16(buffer, length, os2Off) >= 2
        let asc: i32 = BigEndian.readI16(buffer, length, hhea +% 4)
        let upemRaw: u32 = BigEndian.readU16(buffer, length, head +% 18)
        let kernTab: u64 = FontTables.optional(buffer, length, tag: 0x6B65_726E) >> 32
        FontFace(
            buffer: buffer,
            length: length,
            unitsPerEm: upemRaw == 0 ? 1000 : upemRaw,
            ascender: asc,
            descender: BigEndian.readI16(buffer, length, hhea +% 6),
            lineGap: BigEndian.readI16(buffer, length, hhea +% 8),
            capHeight: hasCap ? BigEndian.readI16(buffer, length, os2Off +% 88) : ((asc *% 7) / 10),
            xHeight: hasCap ? BigEndian.readI16(buffer, length, os2Off +% 86) : ((asc *% 5) / 10),
            glyphCount: BigEndian.readU16(buffer, length, maxp +% 4),
            hMetricCount: nhm,
            hmtxOffset: hmtx >> 32,
            cmap4Offset: c4,
            cmap12Offset: c12,
            locaOffset: FontTables.optional(buffer, length, tag: 0x6C6F_6361) >> 32,
            glyfOffset: glyfRec >> 32,
            glyfLength: glyfRec & 0xFFFF_FFFF,
            kern0Offset: FontTables.findKern0(buffer, length, kern: kernTab),
            locaIsLong: BigEndian.readI16(buffer, length, head +% 50) == 1,
            owned: owned
        )
    }

    /// Returns the raw font buffer address (`effects unsafe`, for outline rasterizers).
    pub var rawBuffer: u64 spec { effects unsafe } { self.buffer }

    /// Computes scaled `FontMetrics` in points at `fontSize`.
    pub fun metrics(fontSize: f32) -> FontMetrics {
        let s: f32 = fontSize / (self.unitsPerEm as f32)
        let asc: f32 = (self.ascender as f32) * s
        let desc: f32 = (self.descender as f32) * s
        let lead: f32 = (self.lineGap as f32) * s
        FontMetrics(
            fontSize: fontSize,
            ascent: asc,
            descent: desc,
            leading: lead,
            capHeight: (self.capHeight as f32) * s,
            xHeight: (self.xHeight as f32) * s,
            lineHeight: asc - desc + lead
        )
    }

    private fun clampGlyph(_ g: u32) -> u32 { g < self.glyphCount ? g : 0 }

    private fun lookupCmap12(_ cp: u32) -> u32 {
        let nGroups = unsafe { BigEndian.readU32(self.buffer, self.length, self.cmap12Offset +% 12) } as u64
        let base: u64 = self.cmap12Offset +% 16
        var lo: u64 = 0
        var hi: u64 = nGroups
        while lo < hi limit 24 {
            let mid: u64 = (lo +% hi) / 2
            let endChar: u32 = unsafe { BigEndian.readU32(self.buffer, self.length, base +% mid *% 12 +% 4) }
            if endChar < cp {
                lo = mid +% 1
            } else {
                hi = mid
            }
        }
        if lo >= nGroups {
            return 0
        }
        let rec: u64 = base +% lo *% 12
        let sc: u32 = unsafe { BigEndian.readU32(self.buffer, self.length, rec) }
        let sg: u32 = unsafe { BigEndian.readU32(self.buffer, self.length, rec +% 8) }
        cp < sc ? 0 : self.clampGlyph(sg +% (cp -% sc))
    }

    /// Maps a Unicode scalar value (`U+0000..U+10FFFF`) to a glyph index (`0` = `.notdef`).
    pub fun glyphIndex(_ codePoint: u32) -> u32 {
        if self.cmap12Offset != 0 {
            return self.lookupCmap12(codePoint)
        }
        if self.cmap4Offset == 0 || codePoint > 0xFFFF {
            return 0
        }
        let segX2 = unsafe { BigEndian.readU16(self.buffer, self.length, self.cmap4Offset +% 6) } as u64
        let segCount: u64 = segX2 / 2
        let ends: u64 = self.cmap4Offset +% 14
        let starts: u64 = ends +% segX2 +% 2
        let deltas: u64 = starts +% segX2
        let ranges: u64 = deltas +% segX2
        var lo: u64 = 0
        var hi: u64 = segCount
        while lo < hi limit 20 {
            let mid: u64 = (lo +% hi) / 2
            let e: u32 = unsafe { BigEndian.readU16(self.buffer, self.length, ends +% mid *% 2) }
            if e < codePoint {
                lo = mid +% 1
            } else {
                hi = mid
            }
        }
        if lo >= segCount {
            return 0
        }
        let start: u32 = unsafe { BigEndian.readU16(self.buffer, self.length, starts +% lo *% 2) }
        if start > codePoint {
            return 0
        }
        let delta: u32 = unsafe { BigEndian.readU16(self.buffer, self.length, deltas +% lo *% 2) }
        let ro: u32 = unsafe { BigEndian.readU16(self.buffer, self.length, ranges +% lo *% 2) }
        if ro == 0 {
            return self.clampGlyph((codePoint +% delta) & 0xFFFF)
        }
        let gOff: u64 = ranges +% lo *% 2 +% (ro as u64) +% ((codePoint -% start) as u64) *% 2
        let g: u32 = unsafe { BigEndian.readU16(self.buffer, self.length, gOff) }
        g == 0 ? 0 : self.clampGlyph((g +% delta) & 0xFFFF)
    }

    /// Horizontal advance width in font design units.
    pub fun advance(_ glyphID: u32) -> u32 {
        let i: u32 = glyphID < self.hMetricCount ? glyphID : (self.hMetricCount -% 1)
        unsafe { BigEndian.readU16(self.buffer, self.length, self.hmtxOffset +% (i as u64) *% 4) }
    }

    /// Legacy `kern` format-0 horizontal kerning adjustment in font units (`0` if none).
    pub fun kerning(left: u32, right: u32) -> i32 {
        if self.kern0Offset == 0 {
            return 0
        }
        let nPairs = unsafe { BigEndian.readU16(self.buffer, self.length, self.kern0Offset) } as u64
        let target: u32 = (left << 16) | (right & 0xFFFF)
        let base: u64 = self.kern0Offset +% 8
        var lo: u64 = 0
        var hi: u64 = nPairs
        while lo < hi limit 20 {
            let mid: u64 = (lo +% hi) / 2
            let pair: u32 = unsafe { BigEndian.readU32(self.buffer, self.length, base +% mid *% 6) }
            if pair < target {
                lo = mid +% 1
            } else {
                hi = mid
            }
        }
        if lo >= nPairs || unsafe { BigEndian.readU32(self.buffer, self.length, base +% lo *% 6) } != target {
            return 0
        }
        unsafe { BigEndian.readI16(self.buffer, self.length, base +% lo *% 6 +% 4) }
    }

    /// Returns `(glyfByteOffset << 32) | glyfByteLength` for `glyphID` (`0` if empty or non-TrueType).
    pub fun glyphByteRange(_ glyphID: u32) -> u64 {
        if self.locaOffset == 0 || self.glyfOffset == 0 || glyphID >= self.glyphCount {
            return 0
        }
        let g = glyphID as u64
        let o0: u64 = self.locaIsLong
        ? (unsafe { BigEndian.readU32(self.buffer, self.length, self.locaOffset +% g *% 4) } as u64)
        : ((unsafe { BigEndian.readU16(self.buffer, self.length, self.locaOffset +% g *% 2) } as u64) *% 2)
        let o1: u64 = self.locaIsLong
        ? (unsafe { BigEndian.readU32(self.buffer, self.length, self.locaOffset +% g *% 4 +% 4) } as u64)
        : ((unsafe { BigEndian.readU16(self.buffer, self.length, self.locaOffset +% g *% 2 +% 2) } as u64) *% 2)
        if o1 <= o0 || o1 > self.glyfLength {
            return 0
        }
        ((self.glyfOffset +% o0) << 32) | ((o1 -% o0) & 0xFFFF_FFFF)
    }

    /// Glyph bounding box in font design units.
    pub fun glyphBox(_ glyphID: u32) -> GlyphBox {
        let range: u64 = self.glyphByteRange(glyphID)
        if (range & 0xFFFF_FFFF) < 10 {
            return GlyphBox(xMin: 0, yMin: 0, xMax: 0, yMax: 0)
        }
        let at: u64 = range >> 32
        GlyphBox(
            xMin: unsafe { BigEndian.readI16(self.buffer, self.length, at +% 2) },
            yMin: unsafe { BigEndian.readI16(self.buffer, self.length, at +% 4) },
            xMax: unsafe { BigEndian.readI16(self.buffer, self.length, at +% 6) },
            yMax: unsafe { BigEndian.readI16(self.buffer, self.length, at +% 8) }
        )
    }

    /// Returns a pure value `FontFaceSummary` snapshot without consuming `self`.
    pub fun summary() -> FontFaceSummary
    spec { effects no_alloc, no_recursion } {
        FontFaceSummary(unitsPerEm: self.unitsPerEm, ascender: self.ascender, descender: self.descender, glyphCount: self.glyphCount)
    }

    /// `TextOutputStreamable`: borrows `self` without consuming and streams `"FontFace(upem=<u>, asc=<a>, desc=<d>, glyphs=<g>)"`.
    pub fun write(to out: inout some TextOutputStream) -> bool {
        TextStreamFmt.writeText(to: &out, b"FontFace(upem=")
            && TextStreamFmt.writeU64(to: &out, self.unitsPerEm as u64)
            && TextStreamFmt.writeText(to: &out, b", asc=")
            && TextStreamFmt.writeI64(to: &out, self.ascender as i64)
            && TextStreamFmt.writeText(to: &out, b", desc=")
            && TextStreamFmt.writeI64(to: &out, self.descender as i64)
            && TextStreamFmt.writeText(to: &out, b", glyphs=")
            && TextStreamFmt.writeU64(to: &out, self.glyphCount as u64)
            && TextStreamFmt.writeByte(to: &out, ')')
    }

    /// Formats this font face metadata without consuming it into an owned `String`.
    pub fun toString() -> String {
        var s = String(capacity: 80)
        _ = self.write(to: &s)
        s
    }
}

suite "al CoreFont SFNT Parser & Zero-Copy mmap (SF Pro & Inter)" {
    throws test "loads macOS SFNS.ttf via mmap and extracts OS/2 capHeight, xHeight, cmap12, and glyf boxes" {
        let data: FontData = do { try FontCatalog.load(.system) } catch _ { return }
        let face: FontFace = try FontFace.parse(consume data)
        let m: FontMetrics = face.metrics(fontSize: 24.0)
        let gA: u32 = face.glyphIndex(65)
        let gMul: u32 = face.glyphIndex(0x00D7)
        let gDiv: u32 = face.glyphIndex(0x00F7)
        let gEmDash: u32 = face.glyphIndex(0x2014)
        expect(face.unitsPerEm == 2048)
        expect(m.capHeight > 14.0 && m.xHeight > 10.0 && m.lineHeight > 24.0)
        expect(gA > 0 && gMul > 0 && gDiv > 0 && gEmDash > 0)
        expect(face.glyphBox(gA).width() > 800)
    }
}
