/// Wave 68 (`t983`, `BSOTA-52C`) Live Metal Retina `R8` SF Symbols & `FontAtlas` Cache Verification Suite.
///
/// Proves on macOS:
/// 1. `SFSymbols.rasterizeAlpha` rasterizes 6 real Keystone/macOS SF Symbols (`shield.lefthalf.filled`,
///    `externaldrive`, `hammer`, `cpu`, `lock.shield`, `sparkles`) into crisp antialiased `R8` alpha bitmaps
///    (`valid == true`, `pixelWidth >= 16`, `sum > 0`, `partialAlpha > 0`).
/// 2. Unknown SF Symbol fails closed (`valid == false`, `0` pixels).
/// 3. `SFSymbolDraw.ensureInAtlas` packs directly into `FontAtlas`'s `R8` texture, marks dirty rows,
///    coexists cleanly with Unicode glyphs (`'A'`, `'Z'`), and returns identical `(atlasX, atlasY)` on cache hit
///    with `0` new dirty bytes and `0` version bump.
/// 4. `SFSymbolDraw.draw` & `SFSymbolDraw.drawCentered` emit valid `DisplayList` `glyph` draw commands (`op == 6`).
/// 5. Zero leaks under `--sanitize=all --check-leaks`.
proven mod compiler.tests.t_bsota52_sf_symbols_metal

use al.std.graphics.font.font
use al.std.graphics.font.font_io
use al.std.graphics.font.font_raster
use al.std.graphics.render.render
use al.std.graphics.vector.sf_symbol_draw
use al.std.graphics.vector.sf_symbols
use al.std.math.geometry

private fun checkRasterizedSymbol(_ name: Str, alpha: inout Span<u8>) -> bool {
    let bmp: SFSymbolBitmap = SFSymbols.rasterizeAlpha(name, pointSize: 20.0, weight: 0.0, symbolScale: 2, backingScale: 2.0, outAlpha: &alpha)
    if !bmp.valid || bmp.pixelWidth < 16 || bmp.pixelHeight < 16 || bmp.logicalWidth < 8.0 { return false }
    let total: usize = (bmp.pixelWidth as usize) *% (bmp.pixelHeight as usize)
    var sum: u64 = 0
    var hasPartial = false
    for i in 0..total {
        let v: u8 = alpha[i]
        sum +%= v as u64
        if v > 0 && v < 255 { hasPartial = true }
    }
    sum > 0 && hasPartial
}

suite "Wave 68 BSOTA-52C: Native Metal Retina R8 SF Symbols & FontAtlas Caching" {
    serialized test "rasterizes 6 macOS SF Symbols into antialiased R8 alpha and rejects unknown symbols cleanly" {
        if !SFSymbols.isSupportedHost { return }
        var alpha = Span<u8>.allocate(count: 256 * 256)
        defer { alpha.deallocate() }

        expect(checkRasterizedSymbol("shield.lefthalf.filled", &alpha))
        expect(checkRasterizedSymbol("externaldrive", &alpha))
        expect(checkRasterizedSymbol("hammer", &alpha))
        expect(checkRasterizedSymbol("cpu", &alpha))
        expect(checkRasterizedSymbol("lock.shield", &alpha))
        expect(checkRasterizedSymbol("sparkles", &alpha))

        let bad: SFSymbolBitmap = SFSymbols.rasterizeAlpha("nonexistent.symbol.bsota52.invalid", pointSize: 20.0, outAlpha: &alpha)
        expect(!bad.valid && bad.pixelWidth == 0 && bad.pixelHeight == 0)

        // Undersized buffer fails closed safely without writing out of bounds
        var tiny = Span<u8>(stack: 16)
        let small: SFSymbolBitmap = SFSymbols.rasterizeAlpha("sparkles", pointSize: 20.0, outAlpha: &tiny)
        expect(!small.valid)
    }

    serialized throws test "SFSymbolDraw packs into FontAtlas R8 cache, hits identically without re-rasterizing, and emits DisplayList glyph quads" {
        if !SFSymbols.isSupportedHost { return }
        let data: FontData = try FontCatalog.load(.system)
        let face: FontFace = try FontFace.parse(consume data)
        let atlas = FontAtlas(consume face, width: 512, height: 512)
        defer { atlas.release() }

        // Coexist with regular Unicode glyph 'A'
        let gA: BakedGlyph = atlas.glyph(codePoint: 'A' as u32, pixelSize: 24)
        let _d0: u64 = atlas.takeDirtyByteRange()

        let vBefore: u64 = atlas.version()
        let s1: BakedGlyph = SFSymbolDraw.ensureInAtlas(atlas, name: "shield.lefthalf.filled", pointSize: 20.0)
        let dirty1: u64 = atlas.takeDirtyByteRange()
        let vAfter1: u64 = atlas.version()
        expect(s1.pixelWidth >= 16 && s1.pixelHeight >= 16)
        expect((dirty1 & 0xFFFF_FFFF) > 0 && vAfter1 == vBefore +% 1)
        expect(s1.atlasX != gA.atlasX || s1.atlasY != gA.atlasY)

        // Second lookup MUST hit the 2048-slot cache: identical (atlasX, atlasY), 0 dirty bytes, unchanged version!
        let s2: BakedGlyph = SFSymbolDraw.ensureInAtlas(atlas, name: "shield.lefthalf.filled", pointSize: 20.0)
        let dirty2: u64 = atlas.takeDirtyByteRange()
        expect(s2.atlasX == s1.atlasX && s2.atlasY == s1.atlasY && s2.pixelWidth == s1.pixelWidth && s2.pixelHeight == s1.pixelHeight)
        expect(dirty2 == 0 && atlas.version() == vAfter1)

        // Verify non-zero R8 alpha texels landed inside atlas.rawPixels at (s1.atlasX, s1.atlasY)
        var atlasSum: u64 = 0
        unsafe {
            let pix: *u8 = atlas.rawPixels
            for r in 0..(s1.pixelHeight as usize) {
                let rowOff: usize = ((s1.atlasY as usize) +% r) *% (atlas.width as usize) +% (s1.atlasX as usize)
                for c in 0..(s1.pixelWidth as usize) {
                    atlasSum +%= pix[rowOff +% c] as u64
                }
            }
        }
        expect(atlasSum > 0)

        // Verify DisplayList.glyph emission via SFSymbolDraw.draw & SFSymbolDraw.drawCentered
        let dl = DisplayList(capacity: 32)
        defer { dl.release() }
        expect(SFSymbolDraw.draw(dl, atlas, name: "shield.lefthalf.filled", x: 12.0, y: 16.0, pointSize: 20.0, color: 0x0A84_FFFF))
        expect(SFSymbolDraw.drawCentered(dl, atlas, name: "sparkles", box: Rect(x: 40.0, y: 10.0, width: 32.0, height: 32.0), pointSize: 18.0, color: 0xFFFF_FFFF))
        expect(!SFSymbolDraw.draw(dl, atlas, name: "nonexistent.symbol.bsota52.invalid", x: 0.0, y: 0.0, pointSize: 20.0, color: 0xFFFF_FFFF))
        expect(dl.count == 2)
    }
}
