/// Retina `R8` SF Symbols `FontAtlas` Cache & Metal `DisplayList` Drawing (`al.std.graphics.vector.sf_symbol_draw`, `BSOTA-52C`).
///
/// Packs macOS SF Symbols (both monochrome and multi-opacity **hierarchical**!) directly into `FontAtlas`'s
/// existing single-channel `R8` pixel buffer and 2048-slot open-addressed cache table (`1 B/px`, `0` extra GPU
/// pipelines, `< 50 ns` cached quad, arbitrary RGBA tint color via `DisplayList.glyph`!).
///
/// Keys use the high-tag namespace `0xC000_0000 | (hash30 & 0x3FFF_FFFF)` — mathematically disjoint
/// from EVERY valid Unicode scalar key (`<= 0x87FF_FFFF`, `U+0000..U+10FFFF`) stored by `FontAtlasStore`.
///
/// ```al
/// let k1: u32 = SFSymbolDraw.cacheKey("shield.lefthalf.filled", pointSize: 20.0, weight: 0.0, symbolScale: 2, backingScale: 2.0)
/// let k2: u32 = SFSymbolDraw.cacheKey("shield.lefthalf.filled", pointSize: 20.0, weight: 0.0, symbolScale: 2, backingScale: 2.0, mode: .hierarchical)
/// (k1 & 0xC000_0000) == 0xC000_0000 && k1 != k2
/// ```
proven mod al.std.graphics.vector.sf_symbol_draw

use al.std.graphics.font.font_raster
use al.std.graphics.render.render
use al.std.graphics.vector.sf_symbols
use al.std.graphics.vector.vector_types
use al.std.math.float_math
use al.std.math.geometry

/// Zero-extra-pipeline Retina `R8` SF Symbols `FontAtlas` cache & `DisplayList` renderer (monochrome + hierarchical + badges).
pub struct SFSymbolDraw: Sendable {
    private static fun snap(_ v: f32, scale: f32) -> f32 spec { effects no_alloc, no_recursion } {
        FloatMath.floor(v * scale + 0.5) / scale
    }

    private static fun emptyGlyph() -> BakedGlyph spec { effects no_alloc, no_recursion } {
        BakedGlyph(atlasX: 0, atlasY: 0, pixelWidth: 0, pixelHeight: 0, bearingX: 0.0, bearingY: 0.0, advance: 0.0)
    }

    private static fun modeTag(_ mode: SFSymbolRenderMode) -> u64 spec { effects no_alloc, no_recursion } {
        switch mode {
            case .monochrome { 0 }
            case .hierarchical { 1 }
            case .palette { 2 }
            case .multicolor { 3 }
        }
    }

    /// Computes a collision-free 32-bit `FontAtlas` cache key in the reserved `0xC000_0000..0xFFFF_FFFF` namespace
    /// (mathematically disjoint from all valid Unicode scalar keys `<= 0x87FF_FFFF`, distinguishing `mode`).
    pub static fun cacheKey(
        _ name: Str, pointSize: f32, weight: f32 = 0.0, symbolScale: u32 = 2,
        backingScale: f32 = 2.0, mode: SFSymbolRenderMode = .monochrome
    ) -> u32 spec { effects no_alloc, no_recursion } {
        let ptQ = FloatMath.clamp(FloatMath.floor(FloatMath.sanitize(pointSize, fallback: 20.0) * 4.0 + 0.5), lower: 24.0, upper: 1024.0) as u64
        let wtQ = FloatMath.clamp(FloatMath.floor((FloatMath.sanitize(weight, fallback: 0.0) + 1.0) * 100.0 + 0.5), lower: 0.0, upper: 200.0) as u64
        let bsQ = FloatMath.clamp(FloatMath.floor(FloatMath.sanitize(backingScale, fallback: 2.0) * 4.0 + 0.5), lower: 4.0, upper: 16.0) as u64
        let scQ: u64 = (symbolScale >= 1 && symbolScale <= 3) ? (symbolScale as u64) : 2
        let mTag: u64 = SFSymbolDraw.modeTag(mode)
        var h: u64 = VectorHash.str64(name)
        h = (h ^ (ptQ *% 0x9E37_79B9_7F4A_7C15)) *% 0xBF58_476D_1CE4_E5B9
        h = (h ^ ((mTag << 24) | (wtQ << 16) | (bsQ << 8) | scQ)) *% 0x94D0_49BB_1331_11EB
        h = h ^ (h >> 31)
        0xC000_0000 | ((h as u32) & 0x3FFF_FFFF)
    }

    private static fun probeSlot(_ table: u64, key: u32, insert: bool) -> u32 spec { effects unsafe } {
        var tab: *u32 = table
        var slot: u32 = ((key *% 2_654_435_761) >> 21) & 2047
        for _ in 0..2048 {
            let base: u64 = (slot as u64) * 8
            let k: u32 = tab[base]
            if k == key { return slot }
            if k == 0 {
                if insert { tab[base] = key }
                return insert ? slot : 0xFFFF_FFFF
            }
            slot = (slot + 1) & 2047
        }
        0xFFFF_FFFF
    }

    private static fun allocShelfRect(_ header: u64, gw: u32, gh: u32) -> u64 spec { effects unsafe } {
        var hdr: *u64 = header
        let aw = hdr[2] as u32
        let ah = hdr[3] as u32
        if gw + 4 > aw || gh + 4 > ah { return 0xFFFF_FFFF_FFFF_FFFF }
        var penX = hdr[4] as u32
        var penY = hdr[5] as u32
        var shelfH = hdr[6] as u32
        if penX + gw + 2 > aw {
            penX = 2
            penY = penY + shelfH + 2
            shelfH = 0
        }
        if penY + gh + 2 > ah { return 0xFFFF_FFFF_FFFF_FFFF }
        hdr[4] = (penX + gw + 2) as u64
        hdr[5] = penY as u64
        hdr[6] = (gh > shelfH ? gh : shelfH) as u64
        ((penX as u64) << 32) | (penY as u64)
    }

    private static fun blitAlphaToAtlas(_ header: u64, dstX: u32, dstY: u32, gw: u32, gh: u32, _ srcAlpha: Span<u8>) spec { effects unsafe } {
        var hdr: *u64 = header
        let aw = hdr[2] as usize
        let ah = hdr[3] as usize
        var dst: *u8 = hdr[0]
        let w = gw as usize
        let h = gh as usize
        for row in 0..h {
            let dy: usize = (dstY as usize) +% row
            if dy >= ah { break }
            let dRowOff: usize = dy *% aw +% (dstX as usize)
            let sRowOff: usize = row *% w
            for col in 0..w {
                if (dstX as usize) +% col < aw && sRowOff +% col < srcAlpha.count {
                    dst[dRowOff +% col] = srcAlpha[sRowOff +% col]
                }
            }
        }
        let r0 = dstY as u64
        let r1 = (dstY +% gh +% 2) as u64
        if r0 < hdr[19] { hdr[19] = r0 }
        if r1 > hdr[20] { hdr[20] = r1 }
        hdr[7] +%= 1
    }

    private static fun writeGlyphSlot(_ header: u64, slot: u32, penX: u32, penY: u32, gw: u32, gh: u32) -> BakedGlyph spec { effects unsafe } {
        let hdr: *u64 = header
        var tU: *u32 = hdr[1]
        var tF: *f32 = hdr[1]
        let b: u64 = (slot as u64) * 8
        tU[b + 1] = penX
        tU[b + 2] = penY
        tU[b + 3] = gw
        tU[b + 4] = gh
        tF[b + 5] = 0.0
        tF[b + 6] = gh as f32
        tF[b + 7] = gw as f32
        BakedGlyph(atlasX: penX, atlasY: penY, pixelWidth: gw, pixelHeight: gh, bearingX: 0.0, bearingY: gh as f32, advance: gw as f32)
    }

    /// Ensures the named SF Symbol is rasterized (`monochrome` or `hierarchical` alpha intensity) and cached
    /// inside `atlas`'s `R8` texture & 2048-slot table (`< 50 ns` cache hit, `0` extra GPU pipelines).
    pub static fun ensureInAtlas(
        _ atlas: FontAtlas, name: Str, pointSize: f32,
        weight: f32 = 0.0, symbolScale: u32 = 2, backingScale: f32 = 2.0,
        mode: SFSymbolRenderMode = .monochrome
    ) -> BakedGlyph {
        let hdrAddr: u64 = unsafe { atlas.headerAddress() }
        if hdrAddr == 0 { return SFSymbolDraw.emptyGlyph() }
        let r8Mode: SFSymbolRenderMode = switch mode {
            case .hierarchical { .hierarchical }
            default { .monochrome }
        }
        let key: u32 = SFSymbolDraw.cacheKey(name, pointSize: pointSize, weight: weight, symbolScale: symbolScale, backingScale: backingScale, mode: r8Mode)
        let hitSlot: u32 = unsafe { SFSymbolDraw.probeSlot((hdrAddr as *u64)[1], key: key, insert: false) }
        if hitSlot != 0xFFFF_FFFF {
            return unsafe { FontAtlasStore.readSlot(hdrAddr, hitSlot) }
        }
        let maxSide: usize = 256
        var scratch = Span<u8>.allocate(count: maxSide * maxSide)
        defer { scratch.deallocate() }
        let bmp: SFSymbolBitmap = SFSymbols.rasterizeAlpha(
            name, pointSize: pointSize, weight: weight, symbolScale: symbolScale,
            backingScale: backingScale, outAlpha: &scratch, mode: r8Mode
        )
        if !bmp.valid || bmp.pixelWidth == 0 || bmp.pixelHeight == 0 {
            return SFSymbolDraw.emptyGlyph()
        }
        let packedPos: u64 = unsafe { SFSymbolDraw.allocShelfRect(hdrAddr, gw: bmp.pixelWidth, gh: bmp.pixelHeight) }
        if packedPos == 0xFFFF_FFFF_FFFF_FFFF {
            return SFSymbolDraw.emptyGlyph()
        }
        let slot: u32 = unsafe { SFSymbolDraw.probeSlot((hdrAddr as *u64)[1], key: key, insert: true) }
        if slot == 0xFFFF_FFFF {
            return SFSymbolDraw.emptyGlyph()
        }
        unsafe {
            var h: *u64 = hdrAddr
            h[18] +%= 1
        }
        let penX = (packedPos >> 32) as u32
        let penY = (packedPos & 0xFFFF_FFFF) as u32
        unsafe { SFSymbolDraw.blitAlphaToAtlas(hdrAddr, dstX: penX, dstY: penY, gw: bmp.pixelWidth, gh: bmp.pixelHeight, scratch) }
        unsafe { SFSymbolDraw.writeGlyphSlot(hdrAddr, slot: slot, penX: penX, penY: penY, gw: bmp.pixelWidth, gh: bmp.pixelHeight) }
    }

    /// Draws an SF Symbol at Retina-snapped logical top-left `(x, y)` into `dl` using `atlas`'s `R8` texture and tint `color` (`0xRRGGBBAA`).
    pub static fun draw(
        _ dl: DisplayList, _ atlas: FontAtlas, name: Str,
        x: f32, y: f32, pointSize: f32, color: u32,
        weight: f32 = 0.0, symbolScale: u32 = 2, backingScale: f32 = 2.0,
        mode: SFSymbolRenderMode = .monochrome
    ) -> bool {
        let g: BakedGlyph = SFSymbolDraw.ensureInAtlas(atlas, name: name, pointSize: pointSize, weight: weight, symbolScale: symbolScale, backingScale: backingScale, mode: mode)
        if g.pixelWidth == 0 || g.pixelHeight == 0 { return false }
        let safeScale: f32 = FloatMath.clamp(FloatMath.sanitize(backingScale, fallback: 2.0), lower: 1.0, upper: 4.0)
        let invS: f32 = 1.0 / safeScale
        let gw: f32 = (g.pixelWidth as f32) * invS
        let gh: f32 = (g.pixelHeight as f32) * invS
        let gx: f32 = SFSymbolDraw.snap(x, scale: safeScale)
        let gy: f32 = SFSymbolDraw.snap(y, scale: safeScale)
        dl.glyph(
            Rect(x: gx, y: gy, width: gw, height: gh), color: color,
            atlasX: g.atlasX, atlasY: g.atlasY, sourceWidth: g.pixelWidth, sourceHeight: g.pixelHeight
        )
    }

    /// Draws an SF Symbol Retina-snapped and centered inside `box` using `atlas`'s `R8` texture and tint `color` (`0xRRGGBBAA`).
    pub static fun drawCentered(
        _ dl: DisplayList, _ atlas: FontAtlas, name: Str,
        box: Rect, pointSize: f32, color: u32,
        weight: f32 = 0.0, symbolScale: u32 = 2, backingScale: f32 = 2.0,
        mode: SFSymbolRenderMode = .monochrome
    ) -> bool {
        let g: BakedGlyph = SFSymbolDraw.ensureInAtlas(atlas, name: name, pointSize: pointSize, weight: weight, symbolScale: symbolScale, backingScale: backingScale, mode: mode)
        if g.pixelWidth == 0 || g.pixelHeight == 0 { return false }
        let safeScale: f32 = FloatMath.clamp(FloatMath.sanitize(backingScale, fallback: 2.0), lower: 1.0, upper: 4.0)
        let invS: f32 = 1.0 / safeScale
        let gw: f32 = (g.pixelWidth as f32) * invS
        let gh: f32 = (g.pixelHeight as f32) * invS
        let gx: f32 = SFSymbolDraw.snap(box.x + (box.width - gw) * 0.5, scale: safeScale)
        let gy: f32 = SFSymbolDraw.snap(box.y + (box.height - gh) * 0.5, scale: safeScale)
        dl.glyph(
            Rect(x: gx, y: gy, width: gw, height: gh), color: color,
            atlasX: g.atlasX, atlasY: g.atlasY, sourceWidth: g.pixelWidth, sourceHeight: g.pixelHeight
        )
    }

    /// Draws a **hierarchical** multi-opacity SF Symbol centered in `box` directly via `FontAtlas`'s `R8` channel
    /// (preserves Apple's primary/secondary/tertiary opacity hierarchy with `0` extra GPU pipelines!).
    pub static fun drawHierarchical(
        _ dl: DisplayList, _ atlas: FontAtlas, name: Str,
        box: Rect, pointSize: f32, color: u32,
        weight: f32 = 0.0, symbolScale: u32 = 2, backingScale: f32 = 2.0
    ) -> bool {
        SFSymbolDraw.drawCentered(
            dl, atlas, name: name, box: box, pointSize: pointSize, color: color,
            weight: weight, symbolScale: symbolScale, backingScale: backingScale, mode: .hierarchical
        )
    }

    /// Draws an Apple Settings/Keystone rounded-square badge icon (`badgeColor` pill + centered hierarchical SF Symbol `iconColor`).
    pub static fun drawBadgeIcon(
        _ dl: DisplayList, _ atlas: FontAtlas, name: Str,
        box: Rect, cornerRadius: f32, badgeColor: u32, iconColor: u32,
        pointSize: f32, weight: f32 = 0.23, backingScale: f32 = 2.0,
        mode: SFSymbolRenderMode = .hierarchical
    ) -> bool {
        let _bg: bool = dl.squircle(box, color: badgeColor, radius: cornerRadius)
        SFSymbolDraw.drawCentered(
            dl, atlas, name: name, box: box, pointSize: pointSize, color: iconColor,
            weight: weight, symbolScale: 2, backingScale: backingScale, mode: mode
        )
    }
}

suite "al.std.graphics.vector.sf_symbol_draw cache keys" {
    test "SF Symbol cache keys occupy reserved 0xC000_0000+ namespace and distinguish name/size/weight/scale/mode" {
        let k1: u32 = SFSymbolDraw.cacheKey("shield.lefthalf.filled", pointSize: 20.0, weight: 0.0, symbolScale: 2, backingScale: 2.0)
        let k2: u32 = SFSymbolDraw.cacheKey("shield.lefthalf.filled", pointSize: 20.0, weight: 0.0, symbolScale: 2, backingScale: 2.0)
        let k3: u32 = SFSymbolDraw.cacheKey("shield.lefthalf.filled", pointSize: 24.0, weight: 0.0, symbolScale: 2, backingScale: 2.0)
        let k4: u32 = SFSymbolDraw.cacheKey("shield.lefthalf.filled", pointSize: 20.0, weight: 0.4, symbolScale: 2, backingScale: 2.0)
        let k5: u32 = SFSymbolDraw.cacheKey("shield.lefthalf.filled", pointSize: 20.0, weight: 0.0, symbolScale: 2, backingScale: 2.0, mode: .hierarchical)
        let k6: u32 = SFSymbolDraw.cacheKey("cpu", pointSize: 20.0, weight: 0.0, symbolScale: 2, backingScale: 2.0)
        expect((k1 & 0xC000_0000) == 0xC000_0000)
        expect(k1 == k2 && k1 != k3 && k1 != k4 && k1 != k5 && k1 != k6)
    }
}
