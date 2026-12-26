/// Zero-copy `mmap` TrueType/OpenType font file loader & system `FontCatalog` (`al.std.graphics.font.font_io`) —
/// primary type `FontData` plus its support types `FontError`, `FontFamily`, `FontMetrics`, `GlyphBox`, `FontCatalog`.
///
/// ```al
/// let box: GlyphBox = .(xMin: 10, yMin: -20, xMax: 110, yMax: 180)
/// box.extentWidth == 100 && box.extentHeight == 200 && !box.isEmpty
/// ```
proven mod al.std.graphics.font.font_io

use al.std.core.protocols

target(posix)
native fun open(_ path: Str, _ flags: i32, _ mode: u32) -> i32
target(posix)
native fun lseek(_ fd: i32, _ off: i64, _ whence: i32) -> i64
target(posix)
native fun close(_ fd: i32) -> i32
target(posix)
native fun mmap(_ addr: u64, _ len: usize, _ prot: i32, _ flags: i32, _ fd: i32, _ off: i64) -> u64
target(posix)
native fun munmap(_ addr: u64, _ len: usize) -> i32

/// Typed font parsing and loading errors.
pub enum FontError: Error, Sendable {
    case ioFailed
    case truncated
    case badMagic(u32)
    case missingTable(u32)
    case unsupportedCmap

    /// Numeric `Error` code (`1..5`).
    pub fun errorCode() -> i32 spec { effects no_alloc, no_recursion } {
        switch self {
            case .ioFailed { 1 } case .truncated { 2 } case .badMagic(_) { 3 }
            case .missingTable(_) { 4 } case .unsupportedCmap { 5 }
        }
    }

    /// Human-readable diagnostic description.
    pub fun description() -> Str spec { effects no_alloc, no_recursion } {
        switch self {
            case .ioFailed { "font IO failed" } case .truncated { "font data truncated" }
            case .badMagic(_) { "invalid font magic" } case .missingTable(_) { "missing required font table" }
            case .unsupportedCmap { "unsupported font cmap" }
        }
    }
}

/// Semantic system font family selector (CoreFont / `CTFontUIFontType` equivalent).
pub enum FontFamily {
    case system
    case rounded
    case monospaced
    case inter
}

/// Resolved CoreFont vertical metrics in points at a given `fontSize`.
pub struct FontMetrics: Sendable {
    /// Requested point size.
    pub let fontSize: f32
    /// Scaled ascender above baseline in points.
    pub let ascent: f32
    /// Scaled descender magnitude below baseline in points.
    pub let descent: f32
    /// Scaled line gap / leading in points.
    pub let leading: f32
    /// Scaled capital height in points.
    pub let capHeight: f32
    /// Scaled lowercase x-height in points.
    pub let xHeight: f32
    /// Total line-to-line advance height in points.
    pub let lineHeight: f32
}

/// Axis-aligned glyph bounding box in font design units.
pub struct GlyphBox: Sendable {
    /// Leftmost design-space X coordinate.
    pub let xMin: i32
    /// Bottommost design-space Y coordinate.
    pub let yMin: i32
    /// Rightmost design-space X coordinate.
    pub let xMax: i32
    /// Topmost design-space Y coordinate.
    pub let yMax: i32

    /// Width in font units (`>= 0`, computed property).
    pub var extentWidth: i32 { self.xMax > self.xMin ? (self.xMax -% self.xMin) : 0 }
    /// Height in font units (`>= 0`, computed property).
    pub var extentHeight: i32 { self.yMax > self.yMin ? (self.yMax -% self.yMin) : 0 }
    /// `true` iff this bounding box has zero width or zero height.
    pub var isEmpty: bool { self.xMax <= self.xMin || self.yMax <= self.yMin }

    /// Width in font units (`>= 0`).
    pub fun width() -> i32 { self.xMax > self.xMin ? (self.xMax -% self.xMin) : 0 }
    /// Height in font units (`>= 0`).
    pub fun height() -> i32 { self.yMax > self.yMin ? (self.yMax -% self.yMin) : 0 }
}

/// System font catalog resolving semantic `FontFamily` values to macOS/system TrueType paths.
pub struct FontCatalog: Sendable {
    /// Returns the primary TrueType font path for `family`.
    pub static fun primaryPath(_ family: FontFamily) -> Str {
        switch family {
            case .system { "/System/Library/Fonts/SFNS.ttf" }
            case .rounded { "/System/Library/Fonts/SFNSRounded.ttf" }
            case .monospaced { "/System/Library/Fonts/SFNSMono.ttf" }
            case .inter { "/Library/Fonts/InterVariable.ttf" }
        }
    }

    /// Loads `family` via zero-copy `mmap`, falling back to system SF Pro if optional user font is absent.
    pub static fun load(_ family: FontFamily) throws(FontError) -> FontData {
        do {
            try FontData.load(path: FontCatalog.primaryPath(family))
        } catch _ {
            try FontData.load(path: "/System/Library/Fonts/SFNS.ttf")
        }
    }
}

/// Linear zero-copy `mmap`-backed font file handle (`0` dirty heap bytes even for 28 MiB system fonts).
pub linear struct FontData {
    let pointer: u64
    /// Byte length of the memory-mapped font file.
    pub let byteCount: u64

    private static fun rawOpen(_ path: Str) -> i32 {
        if Target.arch == .wasm32 { return -1 }
        switch Target.os { case .macOS, .iOS, .linux { open(path, 0, 0) } }
    }

    private static fun rawLseek(_ fd: i32) -> i64 {
        if Target.arch == .wasm32 { return -1 }
        switch Target.os { case .macOS, .iOS, .linux { lseek(fd, 0, 2) } }
    }

    private static fun rawClose(_ fd: i32) -> i32 {
        if Target.arch == .wasm32 { return -1 }
        switch Target.os { case .macOS, .iOS, .linux { close(fd) } }
    }

    private static fun rawMmap(_ size: usize, _ fd: i32) -> u64 {
        if Target.arch == .wasm32 { return 0xFFFF_FFFF_FFFF_FFFF }
        switch Target.os { case .macOS, .iOS, .linux { mmap(0, size, 1, 2, fd, 0) } }
    }

    private static fun rawMunmap(_ ptr: u64, _ len: usize) -> i32 {
        if Target.arch == .wasm32 { return -1 }
        switch Target.os { case .macOS, .iOS, .linux { munmap(ptr, len) } }
    }

    /// Memory-maps a `.ttf`/`.otf` file read-only (`PROT_READ | MAP_PRIVATE`, capped at 64 MiB).
    pub static fun load(path: Str) throws(FontError) -> FontData {
        let fd: i32 = FontData.rawOpen(path)
        if fd < 0 {
            throw .ioFailed
        }
        defer {
            let _c: i32 = FontData.rawClose(fd)
        }
        let size: i64 = FontData.rawLseek(fd)
        if size <= 12 || size > 67_108_864 {
            throw .ioFailed
        }
        let mapped: u64 = FontData.rawMmap(size as usize, fd)
        if mapped == 0 || mapped == 0xFFFF_FFFF_FFFF_FFFF {
            throw .ioFailed
        }
        FontData(pointer: mapped, byteCount: size as u64)
    }

    /// Creates a `FontData` from an already-`mmap`'d read-only region (`effects unsafe`).
    pub static fun adoptMapped(pointer: u64, byteCount: u64) -> FontData
    spec { effects unsafe } { FontData(pointer: pointer, byteCount: byteCount) }

    /// Consumes `FontData` without unmapping and returns its raw pointer (`effects unsafe`, for ownership transfer).
    pub consuming fun intoRaw() -> u64
    spec { effects unsafe } { self.pointer }

    /// Returns the raw byte pointer (`effects unsafe`, for internal `al.std.ui.*` parsers).
    pub var rawPointer: u64 spec { effects unsafe } { self.pointer }

    /// Unmaps the font file cleanly, returning all pages to the OS immediately.
    pub consuming fun release() {
        if self.pointer != 0 && self.byteCount > 0 {
            let _rc: i32 = FontData.rawMunmap(self.pointer, self.byteCount as usize)
        }
    }
}

suite "GlyphBox Extents & FontCatalog Resolution" {
    test "GlyphBox computes non-negative extents and empty state cleanly" {
        let box: GlyphBox = .(xMin: 10, yMin: -20, xMax: 110, yMax: 180)
        expect(box.extentWidth == 100 && box.extentHeight == 200 && !box.isEmpty)
        expect(box.width() == 100 && box.height() == 200)
        let emptyBox: GlyphBox = .(xMin: 50, yMin: 10, xMax: 50, yMax: 10)
        expect(emptyBox.isEmpty && emptyBox.extentWidth == 0 && emptyBox.extentHeight == 0)
    }
}
