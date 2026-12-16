/// Zero-copy `mmap` TrueType/OpenType font file loader, bounds-proven big-endian readers,
/// SFNT table directory locator, and system `FontCatalog` (`al.std.ui.font_io`).
mod al.std.ui.font_io

native fun open(_ path: Str, _ flags: i32, _ mode: u32) -> i32
native fun lseek(_ fd: i32, _ off: i64, _ whence: i32) -> i64
native fun close(_ fd: i32) -> i32
native fun mmap(_ addr: u64, _ len: usize, _ prot: i32, _ flags: i32, _ fd: i32, _ off: i64) -> u64
native fun munmap(_ addr: u64, _ len: usize) -> i32

/// Typed font parsing and loading errors.
pub enum FontError {
    case ioFailed
    case truncated
    case badMagic(u32)
    case missingTable(u32)
    case unsupportedCmap
}

/// Semantic system font family selector (CoreFont / `CTFontUIFontType` equivalent).
pub enum FontFamily {
    case system
    case rounded
    case monospaced
    case inter
}

/// Resolved CoreFont vertical metrics in points at a given `fontSize`.
pub struct FontMetrics {
    pub let fontSize: f32
    pub let ascent: f32
    pub let descent: f32
    pub let leading: f32
    pub let capHeight: f32
    pub let xHeight: f32
    pub let lineHeight: f32
}

/// Axis-aligned glyph bounding box in font design units.
pub struct GlyphBox {
    pub let xMin: i32
    pub let yMin: i32
    pub let xMax: i32
    pub let yMax: i32

    /// Width in font units (`>= 0`).
    pub fun width(self) -> i32 { self.xMax > self.xMin ? (self.xMax -% self.xMin) : 0 }
    /// Height in font units (`>= 0`).
    pub fun height(self) -> i32 { self.yMax > self.yMin ? (self.yMax -% self.yMin) : 0 }
}

/// System font catalog resolving semantic `FontFamily` values to macOS/system TrueType paths.
pub struct FontCatalog {
    /// Returns the primary TrueType font path for `family`.
    pub fun primaryPath(_ family: FontFamily) -> Str {
        switch family {
            case .system { "/System/Library/Fonts/SFNS.ttf" }
            case .rounded { "/System/Library/Fonts/SFNSRounded.ttf" }
            case .monospaced { "/System/Library/Fonts/SFNSMono.ttf" }
            case .inter { "/Library/Fonts/InterVariable.ttf" }
        }
    }

    /// Loads `family` via zero-copy `mmap`, falling back to system SF Pro if optional user font is absent.
    pub fun load(_ family: FontFamily) throws(FontError) -> FontData {
        do {
            try FontData.load(path: FontCatalog.primaryPath(family))
        } catch _ {
            try FontData.load(path: "/System/Library/Fonts/SFNS.ttf")
        }
    }
}

/// Bounds-proven big-endian integer readers over raw immutable font blobs.
pub struct BigEndian {
    /// Returns `true` iff `[offset, offset + count)` lies within `length` bytes (overflow-free).
    pub fun fits(_ offset: u64, _ count: u64, _ length: u64) -> bool
    spec {
        effects no_alloc, no_recursion
        requires count <= 8
        ensures result == (offset <= length && count <= length - offset)
    } { offset <= length && count <= length - offset }

    /// Reads an unsigned byte at `offset` (returns `0` if out of range).
    pub fun readU8(_ buffer: u64, _ length: u64, _ offset: u64) -> u32
    spec { effects unsafe } {
        offset >= length ? 0 : (UnsafeRawBuffer.load<u8>(buffer, at: offset) as u32)
    }

    /// Reads a big-endian `u16` at `offset` (returns `0` if out of range).
    pub fun readU16(_ buffer: u64, _ length: u64, _ offset: u64) -> u32
    spec { effects unsafe } {
        if !BigEndian.fits(offset, 2, length) { return 0 }
        let hi: u32 = UnsafeRawBuffer.load<u8>(buffer, at: offset) as u32
        let lo: u32 = UnsafeRawBuffer.load<u8>(buffer, at: offset + 1) as u32
        (hi << 8) | lo
    }

    /// Reads a big-endian signed `i16` at `offset` (returns `0` if out of range).
    pub fun readI16(_ buffer: u64, _ length: u64, _ offset: u64) -> i32
    spec { effects unsafe } {
        let v: u32 = BigEndian.readU16(buffer, length, offset)
        v >= 32_768 ? ((v as i32) - 65_536) : (v as i32)
    }

    /// Reads a big-endian `u32` at `offset` (returns `0` if out of range).
    pub fun readU32(_ buffer: u64, _ length: u64, _ offset: u64) -> u32
    spec { effects unsafe } {
        if !BigEndian.fits(offset, 4, length) { return 0 }
        (BigEndian.readU16(buffer, length, offset) << 16) | BigEndian.readU16(buffer, length, offset + 2)
    }
}

/// Linear zero-copy `mmap`-backed font file handle (`0` dirty heap bytes even for 28 MiB system fonts).
pub linear struct FontData {
    let pointer: u64
    pub let byteCount: u64

    /// Memory-maps a `.ttf`/`.otf` file read-only (`PROT_READ | MAP_PRIVATE`, capped at 64 MiB).
    pub fun load(path: Str) throws(FontError) -> FontData {
        let fd: i32 = open(path, 0, 0)
        if fd < 0 { throw .ioFailed }
        defer { let _c: i32 = close(fd) }
        let size: i64 = lseek(fd, 0, 2)
        if size <= 12 || size > 67_108_864 { throw .ioFailed }
        let mapped: u64 = mmap(0, size as usize, 1, 2, fd, 0)
        if mapped == 0 || mapped == 0xFFFF_FFFF_FFFF_FFFF { throw .ioFailed }
        FontData(pointer: mapped, byteCount: size as u64)
    }

    /// Creates a `FontData` from an already-`mmap`'d read-only region (`effects unsafe`).
    pub fun adoptMapped(pointer: u64, byteCount: u64) -> FontData
    spec { effects unsafe } { FontData(pointer: pointer, byteCount: byteCount) }

    /// Consumes `FontData` without unmapping and returns its raw pointer (`effects unsafe`, for ownership transfer).
    pub fun intoRaw(move self) -> u64
    spec { effects unsafe } { self.pointer }

    /// Returns the raw byte pointer (`effects unsafe`, for internal `al.std.ui.*` parsers).
    pub fun rawPointer(self) -> u64
    spec { effects unsafe } { self.pointer }

    /// Unmaps the font file cleanly, returning all pages to the OS immediately.
    pub fun release(move self) {
        if self.pointer != 0 && self.byteCount > 0 {
            let _rc: i32 = munmap(self.pointer, self.byteCount as usize)
        }
    }
}

/// SFNT table directory locator helpers.
pub struct FontTables {
    /// Finds SFNT table `tag` and returns `(offset << 32) | length`, validated in-bounds.
    pub fun find(_ buffer: u64, _ length: u64, tag: u32) throws(FontError) -> u64
    spec { effects unsafe } {
        let count: usize = BigEndian.readU16(buffer, length, 4) as usize
        if !BigEndian.fits(12, 8, length) || (count as u64) *% 16 > length -% 12 { throw .truncated }
        for index in 0..count {
            let rec: u64 = 12 +% (index as u64) *% 16
            if BigEndian.readU32(buffer, length, rec) == tag {
                let off: u64 = BigEndian.readU32(buffer, length, rec +% 8) as u64
                let ln: u64 = BigEndian.readU32(buffer, length, rec +% 12) as u64
                if off > length || ln > length -% off { throw .truncated }
                return (off << 32) | ln
            }
        }
        throw .missingTable(tag)
    }

    /// Finds an optional SFNT table or returns `0` if absent.
    pub fun optional(_ buffer: u64, _ length: u64, tag: u32) -> u64
    spec { effects unsafe } {
        do { try FontTables.find(buffer, length, tag: tag) } catch _ { 0 }
    }

    /// Locates a Unicode (or Microsoft Symbol `pid=3,eid=0` fallback) `cmap` subtable of `format` (`4` or `12`).
    pub fun findCmap(_ buffer: u64, _ length: u64, cmap: u64, format: u32) -> u64
    spec { effects unsafe } {
        let count: usize = BigEndian.readU16(buffer, length, cmap +% 2) as usize
        var symFallback: u64 = 0
        for index in 0..count {
            let rec: u64 = cmap +% 4 +% (index as u64) *% 8
            let pid: u32 = BigEndian.readU16(buffer, length, rec)
            let eid: u32 = BigEndian.readU16(buffer, length, rec +% 2)
            let sub: u64 = cmap +% (BigEndian.readU32(buffer, length, rec +% 4) as u64)
            if sub >= length || BigEndian.readU16(buffer, length, sub) != format { continue }
            if pid == 0 || (pid == 3 && (eid == 1 || eid == 10)) { return sub }
            if pid == 3 && eid == 0 && symFallback == 0 { symFallback = sub }
        }
        symFallback
    }

    /// Locates a horizontal legacy `kern` format-0 subtable payload offset (`0` if absent).
    pub fun findKern0(_ buffer: u64, _ length: u64, kern: u64) -> u64
    spec { effects unsafe } {
        if kern == 0 { return 0 }
        let nTables: u32 = BigEndian.readU16(buffer, length, kern +% 2)
        let lim: usize = nTables <= 16 ? (nTables as usize) : 16
        var pos: u64 = kern +% 4
        for _ in 0..lim {
            if !BigEndian.fits(pos, 6, length) { break }
            let subLen: u64 = BigEndian.readU16(buffer, length, pos +% 2) as u64
            let cov: u32 = BigEndian.readU16(buffer, length, pos +% 4)
            if (cov & 0xFF00) == 0 && (cov & 1) != 0 { return pos +% 6 }
            if subLen < 6 { break }
            pos = pos +% subLen
        }
        0
    }
}
