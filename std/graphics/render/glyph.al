/// Built-in crisp 5x7 ASCII bitmap glyph rasterizer and 128x64 RGBA8 `GlyphAtlas` for `al.std.ui`.
///
/// Packs all printable ASCII glyphs (`' '..'~'`) into a 16x8 grid of 8x8 cells (zero external font
/// files required, 100% deterministic across macOS, iOS, and headless CI) and emits GPU glyph quads
/// directly into a [[DisplayList]] via `GlyphAtlas.drawText` / `GlyphAtlas.drawInt`.
///
/// ```al
/// let dl = DisplayList(capacity: 32)
/// GlyphAtlas.drawText(dl, "AL", x: 0.0, y: 0.0, scale: 2.0, color: 0xFFFF_FFFF) == 24.0
/// ```
proven mod al.std.graphics.render.glyph

use al.std.graphics.render.render
use al.std.math.geometry

/// Compact 35-bit (5 cols x 7 rows, MSB = top-left) bitmap table for printable ASCII (`' '..'~'`).
pub struct BuiltinFont5x7: Sendable {
    /// Returns the 35-bit 5x7 bitmap for ASCII byte `byte` (rows 0.6, 5 bits/row).
    pub static fun bitmap(_ byte: u8) -> u64 {
        let upper: u8 = (byte >= 'a' && byte <= 'z') ? (byte - 32) : byte
        if upper <= '/' {
            return BuiltinFont5x7.punctuationLow(upper)
        }
        if upper <= '@' {
            return BuiltinFont5x7.digitsAndMid(upper)
        }
        if upper <= 'N' {
            return BuiltinFont5x7.lettersAM(upper)
        }
        if upper <= 'Z' {
            return BuiltinFont5x7.lettersNZ(upper)
        }
        BuiltinFont5x7.punctuationHigh(upper)
    }

    private static fun punctuationLow(_ byte: u8) -> u64 {
        switch byte {
            case '!' { 0x108421004 }
            case '%' { 0x674222173 }
            case '(' { 0x088842082 }
            case ')' { 0x208210888 }
            case '*' { 0x009575480 }
            case '+' { 0x0084F9080 }
            case ',' { 0x000000088 }
            case '-' { 0x0000F8000 }
            case '.' { 0x00000018C }
            case '/' { 0x044222110 }
            default { 0 }
        }
    }

    private static fun digitsAndMid(_ byte: u8) -> u64 {
        switch byte {
            case '0' { 0x3A33AE62E }
            case '1' { 0x11842109F }
            case '2' { 0x3A213221F }
            case '3' { 0x3A213062E }
            case '4' { 0x08CA97C42 }
            case '5' { 0x7E1E0862E }
            case '6' { 0x3A1E8C62E }
            case '7' { 0x7C2222108 }
            case '8' { 0x3A317462E }
            case '9' { 0x3A317844C }
            case ':' { 0x008401080 }
            case '=' { 0x001F07C00 }
            case '>' { 0x410411110 }
            default { 0 }
        }
    }

    private static fun lettersAM(_ byte: u8) -> u64 {
        switch byte {
            case 'A' { 0x3A31FC631 }
            case 'B' { 0x7A31F463E }
            case 'C' { 0x3A308422E }
            case 'D' { 0x7A318C63E }
            case 'E' { 0x7E10F421F }
            case 'F' { 0x7E10F4210 }
            case 'G' { 0x3A30BC62E }
            case 'H' { 0x4631FC631 }
            case 'I' { 0x38842108E }
            case 'J' { 0x1C4214A4C }
            case 'K' { 0x4654C5251 }
            case 'L' { 0x42108421F }
            case 'M' { 0x47758C631 }
            case 'N' { 0x47359C631 }
            default { 0 }
        }
    }

    private static fun lettersNZ(_ byte: u8) -> u64 {
        switch byte {
            case 'O' { 0x3A318C62E }
            case 'P' { 0x7A31F4210 }
            case 'Q' { 0x3A318D64D }
            case 'R' { 0x7A31F5251 }
            case 'S' { 0x3E107043E }
            case 'T' { 0x7C8421084 }
            case 'U' { 0x46318C62E }
            case 'V' { 0x46318C544 }
            case 'W' { 0x46318D771 }
            case 'X' { 0x462A22A31 }
            case 'Y' { 0x462A21084 }
            case 'Z' { 0x7C222221F }
            default { 0 }
        }
    }

    private static fun punctuationHigh(_ byte: u8) -> u64 {
        switch byte {
            case '[' { 0x39084210E }
            case ']' { 0x38421084E }
            case '_' { 0x00000001F }
            default { 0 }
        }
    }
}

/// 128x64 RGBA8 glyph atlas (16x8 cells of 8x8 texels) ready for zero-copy Metal upload.
pub struct GlyphAtlas: Sendable {
    /// Fixed atlas texture width in texels (`128`).
    pub static let width: u32 = 128
    /// Fixed atlas texture height in texels (`64`).
    pub static let height: u32 = 64
    /// Total RGBA8 byte size of the atlas (`128 * 64 * 4`).
    pub static let byteCount: usize = 128 * 64 * 4

    /// Safe 128x64 RGBA8 glyph atlas population into a bounds-checked `Span<u32>` (`count >= 8192`).
    pub static fun populateRGBA8(pixels: inout Span<u32>) {
        if pixels.count < 8192 {
            return
        }
        for index in 0..8192 {
            pixels[index] = 0
        }
        for codePoint in 32..127 {
            let bits: u64 = BuiltinFont5x7.bitmap(codePoint as u8)
            if bits == 0 {
                continue
            }
            let cellX: usize = ((codePoint as usize) & 15) * 8
            let cellY: usize = ((codePoint as usize) >> 4) * 8
            for row in 0..7 {
                for column in 0..5 {
                    let bitIndex: u64 = (6 - (row as u64)) * 5 + (4 - (column as u64))
                    if ((bits >> bitIndex) & 1) != 0 {
                        let pixelIndex: usize = (cellY + row) * 128 + (cellX + column)
                        if pixelIndex < pixels.count {
                            pixels[pixelIndex] = 0xFFFF_FFFF
                        }
                    }
                }
            }
        }
    }

    /// Raw-pointer variant for Metal shared buffer upload (`destinationPointer` must point to `>= 32768` writable bytes).
    pub static fun populateRGBA8Raw(destinationPointer: u64)
    spec { effects unsafe } {
        if destinationPointer == 0 {
            return
        }
        var dst: *u32 = destinationPointer
        for index in 0..8192 {
            dst[index] = 0
        }
        for codePoint in 32..127 {
            let bits: u64 = BuiltinFont5x7.bitmap(codePoint as u8)
            if bits == 0 {
                continue
            }
            let cellX: u64 = ((codePoint as u64) & 15) * 8
            let cellY: u64 = ((codePoint as u64) >> 4) * 8
            for row in 0..7 {
                for column in 0..5 {
                    let bitIndex: u64 = (6 - (row as u64)) * 5 + (4 - (column as u64))
                    if ((bits >> bitIndex) & 1) != 0 {
                        dst[(cellY + (row as u64)) * 128 + (cellX + (column as u64))] = 0xFFFF_FFFF
                    }
                }
            }
        }
    }

    /// Emits crisp scaled ASCII text quads into `displayList`; returns advance width in logical points.
    pub static fun drawText(_ displayList: DisplayList, _ text: Str, x: f32, y: f32, scale: f32, color: u32) -> f32 {
        let clampedScale: f32 = scale > 0.5 ? scale : 1.0
        var cursorX: f32 = x
        let glyphWidth: f32 = 5.0 * clampedScale
        let glyphHeight: f32 = 7.0 * clampedScale
        let advance: f32 = 6.0 * clampedScale
        let src = text as *u8
        for index in 0..256 {
            let byte: u8 = unsafe { src[index] }
            if byte == 0 {
                break
            }
            if byte > ' ' && byte < 0x7F {
                let atlasX: u32 = ((byte as u32) & 15) * 8
                let atlasY: u32 = ((byte as u32) >> 4) * 8
                let _ok: bool = displayList.glyph(
                    Rect(x: cursorX, y: y, width: glyphWidth, height: glyphHeight),
                    color: color,
                    atlasX: atlasX,
                    atlasY: atlasY,
                    sourceWidth: 5,
                    sourceHeight: 7
                )
            }
            cursorX += advance
        }
        cursorX - x
    }

    /// Emits `count` ASCII bytes from `bytes` as scaled glyph quads into `displayList` (zero allocation).
    pub static fun drawBytes(
        _ displayList: DisplayList,
        _ bytes: Span<u8>,
        count: usize,
        x: f32,
        y: f32,
        scale: f32,
        color: u32
    ) -> f32 {
        let clampedScale: f32 = scale > 0.5 ? scale : 1.0
        let limitCount: usize = count <= bytes.count ? (count <= 256 ? count : 256) : bytes.count
        var cursorX: f32 = x
        let glyphWidth: f32 = 5.0 * clampedScale
        let glyphHeight: f32 = 7.0 * clampedScale
        let advance: f32 = 6.0 * clampedScale
        for index in 0..limitCount {
            let byte: u8 = bytes[index]
            if byte > ' ' && byte < 0x7F {
                let atlasX: u32 = ((byte as u32) & 15) * 8
                let atlasY: u32 = ((byte as u32) >> 4) * 8
                let _ok: bool = displayList.glyph(
                    Rect(x: cursorX, y: y, width: glyphWidth, height: glyphHeight),
                    color: color,
                    atlasX: atlasX,
                    atlasY: atlasY,
                    sourceWidth: 5,
                    sourceHeight: 7
                )
            }
            cursorX += advance
        }
        cursorX - x
    }

    /// Emits a signed 64-bit integer as crisp text into `displayList` (handles `i64.min` without overflow).
    pub static fun drawInt(_ displayList: DisplayList, _ value: i64, x: f32, y: f32, scale: f32, color: u32) -> f32 {
        let clampedScale: f32 = scale > 0.5 ? scale : 1.0
        let glyphWidth: f32 = 5.0 * clampedScale
        let glyphHeight: f32 = 7.0 * clampedScale
        let advance: f32 = 6.0 * clampedScale
        var cursorX: f32 = x
        var magnitude = value as u64
        if value < 0 {
            let _minus: bool = displayList.glyph(
                Rect(x: cursorX, y: y, width: glyphWidth, height: glyphHeight),
                color: color,
                atlasX: 13 * 8,
                atlasY: 2 * 8,
                sourceWidth: 5,
                sourceHeight: 7
            )
            cursorX += advance
            magnitude = 0 -% (value as u64)
        }
        var digits = Span<u8>(capacity: 24)
        var digitCount: usize = 0
        if magnitude == 0 {
            digits[0] = '0'
            digitCount = 1
        } else {
            while magnitude > 0 && digitCount < 20 limit 24 {
                digits[digitCount] = '0' +% ((magnitude % 10) as u8)
                magnitude = magnitude / 10
                digitCount +%= 1
            }
        }
        var remaining: usize = digitCount
        while remaining > 0 limit 24 {
            remaining -%= 1
            let byte: u8 = digits[remaining]
            let atlasX: u32 = ((byte as u32) & 15) * 8
            let atlasY: u32 = ((byte as u32) >> 4) * 8
            let _ok: bool = displayList.glyph(
                Rect(x: cursorX, y: y, width: glyphWidth, height: glyphHeight),
                color: color,
                atlasX: atlasX,
                atlasY: atlasY,
                sourceWidth: 5,
                sourceHeight: 7
            )
            cursorX += advance
        }
        cursorX - x
    }
}

suite "al.std.graphics.render.glyph bitmap font and text emission" {
    test "populates atlas, records scaled glyph quads, and handles i64.min without overflow" {
        let displayList = DisplayList(capacity: 64)
        let textWidth: f32 = GlyphAtlas.drawText(displayList, "AL UI", x: 10.0, y: 10.0, scale: 2.0, color: 0xFFFF_FFFF)
        let intWidth: f32 = GlyphAtlas.drawInt(displayList, 42, x: 10.0, y: 30.0, scale: 2.0, color: 0x0A84_FFFF)
        let minInt64: i64 = (0 -% 9_223_372_036_854_775_807) -% 1
        let minWidth: f32 = GlyphAtlas.drawInt(displayList, minInt64, x: 10.0, y: 50.0, scale: 1.0, color: 0xFFFF_FFFF)
        expect(textWidth == 60.0)
        expect(intWidth == 24.0)
        expect(minWidth == 120.0)
        expect(displayList.count == 26)
    }
}
