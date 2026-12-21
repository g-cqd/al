/// Built-in crisp 5x7 ASCII bitmap glyph rasterizer and 128x64 RGBA8 `GlyphAtlas` for `al.std.ui`.
///
/// Packs all printable ASCII glyphs (`32..126`) into a 16x8 grid of 8x8 cells (zero external font
/// files required, 100% deterministic across macOS, iOS, and headless CI) and emits GPU glyph quads
/// directly into a [[DisplayList]] via `GlyphAtlas.drawText` / `GlyphAtlas.drawInt`.
mod al.std.graphics.render.glyph

use al.std.graphics.render.render
use al.std.math.geometry

/// Compact 35-bit (5 cols x 7 rows, MSB = top-left) bitmap table for printable ASCII (`32..126`).
pub struct BuiltinFont5x7: Sendable {
    /// Returns the 35-bit 5x7 bitmap for ASCII byte `byte` (rows 0..6, 5 bits/row).
    pub static fun bitmap(_ byte: u8) -> u64 {
        let upper: u8 = (byte >= 97 && byte <= 122) ? (byte - 32) : byte
        if upper <= 47 {
            return BuiltinFont5x7.punctuationLow(upper)
        }
        if upper <= 64 {
            return BuiltinFont5x7.digitsAndMid(upper)
        }
        if upper <= 78 {
            return BuiltinFont5x7.lettersAM(upper)
        }
        if upper <= 90 {
            return BuiltinFont5x7.lettersNZ(upper)
        }
        BuiltinFont5x7.punctuationHigh(upper)
    }

    private static fun punctuationLow(_ byte: u8) -> u64 {
        switch byte {
            case 33 { 0x108421004 }
            case 37 { 0x674222173 }
            case 40 { 0x088842082 }
            case 41 { 0x208210888 }
            case 42 { 0x009575480 }
            case 43 { 0x0084F9080 }
            case 44 { 0x000000088 }
            case 45 { 0x0000F8000 }
            case 46 { 0x00000018C }
            case 47 { 0x044222110 }
            default { 0 }
        }
    }

    private static fun digitsAndMid(_ byte: u8) -> u64 {
        switch byte {
            case 48 { 0x3A33AE62E }
            case 49 { 0x11842109F }
            case 50 { 0x3A213221F }
            case 51 { 0x3A213062E }
            case 52 { 0x08CA97C42 }
            case 53 { 0x7E1E0862E }
            case 54 { 0x3A1E8C62E }
            case 55 { 0x7C2222108 }
            case 56 { 0x3A317462E }
            case 57 { 0x3A317844C }
            case 58 { 0x008401080 }
            case 61 { 0x001F07C00 }
            case 62 { 0x410411110 }
            default { 0 }
        }
    }

    private static fun lettersAM(_ byte: u8) -> u64 {
        switch byte {
            case 65 { 0x3A31FC631 }
            case 66 { 0x7A31F463E }
            case 67 { 0x3A308422E }
            case 68 { 0x7A318C63E }
            case 69 { 0x7E10F421F }
            case 70 { 0x7E10F4210 }
            case 71 { 0x3A30BC62E }
            case 72 { 0x4631FC631 }
            case 73 { 0x38842108E }
            case 74 { 0x1C4214A4C }
            case 75 { 0x4654C5251 }
            case 76 { 0x42108421F }
            case 77 { 0x47758C631 }
            case 78 { 0x47359C631 }
            default { 0 }
        }
    }

    private static fun lettersNZ(_ byte: u8) -> u64 {
        switch byte {
            case 79 { 0x3A318C62E }
            case 80 { 0x7A31F4210 }
            case 81 { 0x3A318D64D }
            case 82 { 0x7A31F5251 }
            case 83 { 0x3E107043E }
            case 84 { 0x7C8421084 }
            case 85 { 0x46318C62E }
            case 86 { 0x46318C544 }
            case 87 { 0x46318D771 }
            case 88 { 0x462A22A31 }
            case 89 { 0x462A21084 }
            case 90 { 0x7C222221F }
            default { 0 }
        }
    }

    private static fun punctuationHigh(_ byte: u8) -> u64 {
        switch byte {
            case 91 { 0x39084210E }
            case 93 { 0x38421084E }
            case 95 { 0x00000001F }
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
        for index in 0..8192 {
            UnsafeRawBuffer.store<u32>(destinationPointer, at: index as u64, 0)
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
                        let pixelIndex: u64 = (cellY + (row as u64)) * 128 + (cellX + (column as u64))
                        UnsafeRawBuffer.store<u32>(destinationPointer, at: pixelIndex, 0xFFFF_FFFF)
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
        for index in 0..256 {
            let byte: u8 = unsafe { UnsafeRawBuffer.stringByte(text, at: index as u64) }
            if byte == 0 {
                break
            }
            if byte > 32 && byte < 127 {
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
            cursorX = cursorX + advance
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
            if byte > 32 && byte < 127 {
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
            cursorX = cursorX + advance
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
        var magnitude: u64 = value as u64
        if value < 0 {
            let _minus: bool = displayList.glyph(
                Rect(x: cursorX, y: y, width: glyphWidth, height: glyphHeight),
                color: color,
                atlasX: 13 * 8,
                atlasY: 2 * 8,
                sourceWidth: 5,
                sourceHeight: 7
            )
            cursorX = cursorX + advance
            magnitude = 0 -% (value as u64)
        }
        var digits = Span<u8>(capacity: 24)
        var digitCount: usize = 0
        if magnitude == 0 {
            digits[0] = 48
            digitCount = 1
        } else {
            for magnitude > 0 && digitCount < 20 limit 24 {
                digits[digitCount] = (48 + (magnitude % 10)) as u8
                magnitude = magnitude / 10
                digitCount = digitCount +% 1
            }
        }
        var remaining: usize = digitCount
        for remaining > 0 limit 24 {
            remaining = remaining -% 1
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
            cursorX = cursorX + advance
        }
        cursorX - x
    }
}

suite "al.std.graphics.render.glyph bitmap font and text emission" {
    test "populates atlas, records scaled glyph quads, and handles i64.min without overflow" {
        let displayList: DisplayList = DisplayList(capacity: 64)
        let textWidth: f32 = GlyphAtlas.drawText(displayList, "AL UI", x: 10.0, y: 10.0, scale: 2.0, color: 0xFFFF_FFFF)
        let intWidth: f32 = GlyphAtlas.drawInt(displayList, 42, x: 10.0, y: 30.0, scale: 2.0, color: 0x0A84_FFFF)
        let minInt64: i64 = (0 -% 9_223_372_036_854_775_807) -% 1
        let minWidth: f32 = GlyphAtlas.drawInt(displayList, minInt64, x: 10.0, y: 50.0, scale: 1.0, color: 0xFFFF_FFFF)
        expect(textWidth == 60.0)
        expect(intWidth == 24.0)
        expect(minWidth == 120.0)
        expect(displayList.count() == 26)
    }
}
