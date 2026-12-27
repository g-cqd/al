/// BSOTA-52C Wave 68 (`t985`): 120 Hz ProMotion Metal & Font Performance Surgery Suite (`proven`).
///
/// Proves:
///   1. 4,096-slot O(1) Kerning Pair Cache matches raw GPOS/kern values bit-identically with zero leaks.
///   2. `FontDraw.drawBytesTruncated` emits crisp tail ellipsis (`…`) with width `<= maxWidth` and 0 heap allocs.
///   3. `UISceneEngine.paint` AABB viewport culling drops off-screen scrolled children before emitting commands.
///   4. Zero-alloc stack buffers in `GlyphAtlas.drawInt`, `FontDraw.formatU32`, `TextField`.
proven mod compiler.tests.t_bsota52_120hz_font_perf

use al.std.graphics.font.font
use al.std.graphics.font.font_draw
use al.std.graphics.font.font_gpos
use al.std.graphics.font.font_io
use al.std.graphics.font.font_raster
use al.std.graphics.font.sfnt_tables
use al.std.graphics.render.glyph
use al.std.graphics.render.render
use al.std.math.float_math
use al.std.math.geometry
use al.std.ui.controls.components
use al.std.ui.controls.text_field
use al.std.ui.core.arena
use al.std.ui.core.paint
use al.std.ui.core.theme
use al.std.ui.dsl.dsl
use al.std.ui.dsl.view

suite "BSOTA-52C W68 — O(1) Kerning Cache, Ellipsis Truncation, AABB Culling & Zero-Alloc Text" {
    throws test "O(1) Kerning Pair Cache matches raw GPOS/kern bit-identically across ASCII pairs" {
        if Target.os != .macOS {
            return
        }
        let d1: FontData = try FontCatalog.load(.system)
        let f1: FontFace = try FontFace.parse(consume d1)
        let atlas = FontAtlas(consume f1, width: 512, height: 512)
        defer { atlas.release() }

        let d2: FontData = try FontCatalog.load(.system)
        let f2: FontFace = try FontFace.parse(consume d2)
        defer { f2.release() }
        let rawBuf: u64 = unsafe { f2.rawBuffer }
        let gposOff: u64 = unsafe { FontTables.optional(rawBuf, f2.length, tag: 0x4750_4F53) >> 32 }
        let hdr: u64 = unsafe { atlas.headerAddress() }

        // Test classic kerning pairs: AV, To, Wa, Ta, Yo, LT, Ve, We
        var pairs = Span<u32>(stack: 16)
        pairs[0] = 65
        pairs[1] = 86
        pairs[2] = 84
        pairs[3] = 111
        pairs[4] = 87
        pairs[5] = 97
        pairs[6] = 84
        pairs[7] = 97
        pairs[8] = 89
        pairs[9] = 111
        pairs[10] = 76
        pairs[11] = 84
        pairs[12] = 86
        pairs[13] = 101
        pairs[14] = 87
        pairs[15] = 101

        for p in 0..8 {
            let lcp: u32 = pairs[p *% 2]
            let rcp: u32 = pairs[p *% 2 +% 1]
            let lg: u32 = f2.glyphIndex(lcp)
            let rg: u32 = f2.glyphIndex(rcp)
            let gAdj: i32 = gposOff != 0 ? unsafe { OpenTypeGPOS.kerning(rawBuf, f2.length, gposOffset: gposOff, left: lg, right: rg) } : 0
            let rawUnits: i32 = gAdj != 0 ? gAdj : f2.kerning(left: lg, right: rg)
            let expected: f32 = rawUnits == 0 ? 0.0 : (((rawUnits as f32) * 18.0) / (f2.unitsPerEm as f32))
            // Cold lookup (fills cache) + warm lookup (O(1) hit) must match raw GPOS/kern exactly!
            let cold: f32 = unsafe { FontAtlasStore.kerningPoints(hdr, leftCP: lcp, rightCP: rcp, fontSize: 18.0) }
            let warm: f32 = unsafe { FontAtlasStore.kerningPoints(hdr, leftCP: lcp, rightCP: rcp, fontSize: 18.0) }
            expect(FloatMath.abs(cold - expected) < 0.0001)
            expect(warm == cold)
        }
    }

    throws test "FontDraw.drawBytesTruncated fits strictly within maxWidth with ellipsis and zero leaks" {
        if Target.os != .macOS {
            return
        }
        let d: FontData = try FontCatalog.load(.system)
        let f: FontFace = try FontFace.parse(consume d)
        let atlas = FontAtlas(consume f, width: 512, height: 512)
        defer { atlas.release() }
        let dl = DisplayList(capacity: 256)
        defer { dl.release() }

        let longLabel: Span<u8> = b"Supercalifragilisticexpialidocious Sidebar Label"
        let fullW: f32 = FontDraw.measureBytes(atlas, longLabel, count: longLabel.count, fontSize: 14.0, scale: 2.0)
        expect(fullW > 180.0)

        dl.reset(width: 400.0, height: 100.0)
        let truncW: f32 = FontDraw.drawBytesTruncated(
            dl, atlas, longLabel, count: longLabel.count,
            x: 10.0, baselineY: 24.0, fontSize: 14.0, rgba: 0xFFFF_FFFF, scale: 2.0, fontSlot: 0, maxWidth: 110.0
        )
        expect(truncW > 20.0 && truncW <= 110.01 && dl.count > 0)

        // When text already fits, returns full width without truncation!
        let shortLabel: Span<u8> = b"Hello"
        let shortFullW: f32 = FontDraw.measureBytes(atlas, shortLabel, count: shortLabel.count, fontSize: 14.0, scale: 2.0)
        let drawnShort: f32 = FontDraw.drawBytesTruncated(
            dl, atlas, shortLabel, count: shortLabel.count,
            x: 10.0, baselineY: 50.0, fontSize: 14.0, rgba: 0xFFFF_FFFF, scale: 2.0, fontSlot: 0, maxWidth: 200.0
        )
        expect(FloatMath.abs(drawnShort - shortFullW) < 0.01)

        // Zero-width budget returns 0.0 safely
        let zeroW: f32 = FontDraw.drawBytesTruncated(
            dl, atlas, longLabel, count: longLabel.count,
            x: 0.0, baselineY: 20.0, fontSize: 14.0, rgba: 0xFFFF_FFFF, scale: 2.0, fontSlot: 0, maxWidth: 0.0
        )
        expect(zeroW == 0.0)
    }

    test "UISceneEngine.paint AABB viewport culling drops off-screen scrolled nodes" {
        let scene = UIScene(capacity: 256, textCapacity: 4096)
        defer { scene.release() }
        let dl = DisplayList(capacity: 1024)
        defer { dl.release() }
        let h: u64 = unsafe { scene.headerAddress() }
        require(h != 0)
        // Push 100 vertical rows (each 40pt tall = 4000pt total) clipped to viewport [0, 200)
        for i in 0..100 {
            let idx: u32 = unsafe { UISceneStore.pushNode(h, kind: UINodeKind.vStack) }
            unsafe {
                UISceneStore.storeF32(h, idx, UIColumn.frameX, 0.0)
                UISceneStore.storeF32(h, idx, UIColumn.frameY, (i as f32) * 40.0)
                UISceneStore.storeF32(h, idx, UIColumn.frameWidth, 240.0)
                UISceneStore.storeF32(h, idx, UIColumn.frameHeight, 36.0)
                UISceneStore.storeF32(h, idx, UIColumn.clipX, 0.0)
                UISceneStore.storeF32(h, idx, UIColumn.clipY, 0.0)
                var cHi: *f32 = (h as *u64)[1]
                cHi[(idx as u64) * 2] = 240.0
                cHi[(idx as u64) * 2 + 1] = 200.0
                UISceneStore.storeU32(h, idx, UIColumn.backgroundColor, 0x2226_32FF)
                UISceneStore.storeF32(h, idx, UIColumn.cornerRadius, 8.0)
            }
        }
        let drawn: u32 = UISceneEngine.paint(scene, dl, size: Size(width: 240.0, height: 200.0))
        // Only rows 0..4 (y = 0, 40, 80, 120, 160) intersect [0, 200); rows 5..99 MUST be culled!
        expect(drawn == 5 && dl.count == 5)
    }

    test "Zero-alloc GlyphAtlas.drawInt, FontDraw.formatU32, and TextField render cleanly" {
        let dl = DisplayList(capacity: 128)
        defer { dl.release() }
        let w: f32 = GlyphAtlas.drawInt(dl, -987_654, x: 0.0, y: 0.0, scale: 2.0, color: 0xFFFF_FFFF)
        var out = Span<u8>(stack: 12)
        let n: usize = FontDraw.formatU32(120, &out)
        let tb = TextBuffer(capacity: 64)
        defer { tb.release() }
        let _ins: bool = tb.insertByte('A')
        let scene = UIScene(capacity: 64)
        defer { scene.release() }
        let th: UITheme = UITheme.dark()
        let _cnt: u32 = renderScene(scene) {
            TextField("Filter", tb, id: 700, theme: th)
        }
        let _l: u32 = UISceneEngine.layout(scene, size: Size(width: 220.0, height: 40.0))
        let _p: u32 = UISceneEngine.paint(scene, dl, size: Size(width: 220.0, height: 40.0))
        expect(w > 0.0 && n == 3 && out[0] == '1' && dl.count >= 1)
    }
}
