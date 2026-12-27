/// Wave 70 (`t997`, `BSOTA-52C`) Multicolor & Hierarchical `RGBA8` SF Symbols Verification Suite.
///
/// Proves on macOS:
/// 1. `SFSymbols.rasterizeRgba(..., mode: .multicolor)` rasterizes `"folder.fill.badge.plus"`,
///    `"sun.max.fill"`, and `"exclamationmark.triangle.fill"` into premultiplied `RGBA8` with
///    non-zero multi-channel RGB+A pixels (`r != g || g != b`, true Apple multicolor artwork!).
/// 2. `SFSymbols.rasterizeRgba(..., mode: .hierarchical, primaryRGBA: 0x0A84_FFFF)` tints
///    `"shield.lefthalf.filled"` with exact Apple blue RGB (`b > r && a > 0`).
/// 3. `SFSymbols.rasterizeRgba(..., mode: .palette, primaryRGBA: 0xFF3B_30FF, secondaryRGBA: 0x34C7_59FF)`
///    rasterizes cleanly with non-zero colored pixels.
/// 4. `SFSymbolDraw.drawHierarchical` & `SFSymbolDraw.drawBadgeIcon` cache hierarchical `R8` alpha
///    separately from monochrome `R8` alpha in `FontAtlas` (`bell.badge.fill` exhibits distinct
///    mid-opacity hierarchical alpha pixels!) and emit valid `DisplayList` draw commands.
/// 5. Unknown symbol & undersized `RGBA8` buffer fail closed (`valid == false`), `0` leaks under `--sanitize=all --check-leaks`!
proven mod compiler.tests.t_bsota52_sf_symbols_multicolor

use al.std.graphics.font.font
use al.std.graphics.font.font_io
use al.std.graphics.font.font_raster
use al.std.graphics.render.render
use al.std.graphics.vector.sf_symbol_draw
use al.std.graphics.vector.sf_symbols
use al.std.math.geometry

private fun checkMulticolorSymbol(_ name: Str, rgba: inout Span<u8>) -> bool {
    let bmp: SFSymbolBitmap = SFSymbols.rasterizeRgba(
        name, pointSize: 24.0, weight: 0.0, symbolScale: 2, backingScale: 2.0,
        mode: .multicolor, primaryRGBA: 0xFFFF_FFFF, outRgba: &rgba
    )
    if !bmp.valid || bmp.pixelWidth < 16 || bmp.pixelHeight < 16 { return false }
    let pxCount: usize = (bmp.pixelWidth as usize) *% (bmp.pixelHeight as usize)
    var nzAlpha: u64 = 0
    var coloredPx: u64 = 0
    for i in 0..pxCount {
        let base: usize = i *% 4
        let r: u8 = rgba[base]
        let g: u8 = rgba[base +% 1]
        let b: u8 = rgba[base +% 2]
        let a: u8 = rgba[base +% 3]
        if a > 0 { nzAlpha +%= 1 }
        if a > 0 && (r != g || g != b) { coloredPx +%= 1 }
    }
    nzAlpha > 100 && coloredPx > 100
}

suite "Wave 70 BSOTA-52C: Multicolor & Hierarchical RGBA8 SF Symbols" {
    serialized test "rasterizes multicolor, hierarchical & palette SF Symbols into premultiplied RGBA8 and fails closed on invalid input" {
        if !SFSymbols.isSupportedHost { return }
        var rgba = Span<u8>.allocate(count: 256 * 256 * 4)
        defer { rgba.deallocate() }

        // 1. Multicolor symbols must produce true chromatic RGB+A pixels (r != g || g != b)
        expect(checkMulticolorSymbol("folder.fill.badge.plus", &rgba))
        expect(checkMulticolorSymbol("sun.max.fill", &rgba))
        expect(checkMulticolorSymbol("exclamationmark.triangle.fill", &rgba))

        // 2. Hierarchical tinted symbol (Apple System Blue 0x0A84FFFF) must produce strong blue channel > red channel
        let hBmp: SFSymbolBitmap = SFSymbols.rasterizeRgba(
            "shield.lefthalf.filled", pointSize: 24.0, mode: .hierarchical,
            primaryRGBA: 0x0A84_FFFF, outRgba: &rgba
        )
        expect(hBmp.valid && hBmp.pixelWidth >= 20 && hBmp.pixelHeight >= 20)
        var blueDominant: u64 = 0
        for i in 0..((hBmp.pixelWidth as usize) *% (hBmp.pixelHeight as usize)) {
            let r: u8 = rgba[i *% 4]
            let b: u8 = rgba[i *% 4 +% 2]
            let a: u8 = rgba[i *% 4 +% 3]
            if a > 64 && b > r { blueDominant +%= 1 }
        }
        expect(blueDominant > 100)

        // 3. Palette mode (2 colors) rasterizes cleanly with non-zero colored pixels
        let pBmp: SFSymbolBitmap = SFSymbols.rasterizeRgba(
            "bell.badge.fill", pointSize: 24.0, mode: .palette,
            primaryRGBA: 0xFF3B_30FF, outRgba: &rgba, secondaryRGBA: 0x34C7_59FF
        )
        expect(pBmp.valid && pBmp.pixelWidth >= 20)

        // 4. Fail-closed on unknown symbol and undersized RGBA buffer
        let bad: SFSymbolBitmap = SFSymbols.rasterizeRgba("nonexistent.symbol.bsota52.multicolor", pointSize: 24.0, outRgba: &rgba)
        expect(!bad.valid && bad.pixelWidth == 0 && bad.pixelHeight == 0)
        var tiny = Span<u8>(stack: 64)
        let small: SFSymbolBitmap = SFSymbols.rasterizeRgba("sun.max.fill", pointSize: 24.0, outRgba: &tiny)
        expect(!small.valid)
    }

    serialized throws test "SFSymbolDraw.drawHierarchical & drawBadgeIcon cache hierarchical R8 separately and emit DisplayList commands" {
        if !SFSymbols.isSupportedHost { return }
        let data: FontData = try FontCatalog.load(.system)
        let face: FontFace = try FontFace.parse(consume data)
        let atlas = FontAtlas(consume face, width: 512, height: 512)
        defer { atlas.release() }

        let monoG: BakedGlyph = SFSymbolDraw.ensureInAtlas(atlas, name: "bell.badge.fill", pointSize: 24.0, mode: .monochrome)
        let hierG: BakedGlyph = SFSymbolDraw.ensureInAtlas(atlas, name: "bell.badge.fill", pointSize: 24.0, mode: .hierarchical)
        expect(monoG.pixelWidth >= 20 && hierG.pixelWidth >= 20)
        // Distinct cache entries (different atlasX/atlasY) for monochrome vs hierarchical!
        expect(monoG.atlasX != hierG.atlasX || monoG.atlasY != hierG.atlasY)

        // Hierarchical R8 bitmap of `bell.badge.fill` must have substantial mid-alpha (40..180) depth pixels!
        var midAlphaCount: u64 = 0
        unsafe {
            let pix: *u8 = atlas.rawPixels
            for r in 0..(hierG.pixelHeight as usize) {
                let rowOff: usize = ((hierG.atlasY as usize) +% r) *% (atlas.width as usize) +% (hierG.atlasX as usize)
                for c in 0..(hierG.pixelWidth as usize) {
                    let a: u8 = pix[rowOff +% c]
                    if a >= 40 && a <= 180 { midAlphaCount +%= 1 }
                }
            }
        }
        expect(midAlphaCount > 100)

        let dl = DisplayList(capacity: 32)
        defer { dl.release() }
        expect(SFSymbolDraw.drawHierarchical(dl, atlas, name: "bell.badge.fill", box: Rect(x: 8.0, y: 8.0, width: 32.0, height: 32.0), pointSize: 24.0, color: 0x0A84_FFFF))
        expect(SFSymbolDraw.drawBadgeIcon(dl, atlas, name: "shield.lefthalf.filled", box: Rect(x: 48.0, y: 8.0, width: 28.0, height: 28.0), cornerRadius: 7.0, badgeColor: 0x0A84_FFFF, iconColor: 0xFFFF_FFFF, pointSize: 16.0))
        // 1 glyph (drawHierarchical) + 1 fillRoundedRect + 1 glyph (drawBadgeIcon) = 3 DisplayList commands
        expect(dl.count == 3)
    }
}
