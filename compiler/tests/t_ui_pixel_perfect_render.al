/// End-to-End Verification for Pixel-Perfect HiDPI `PixelGrid`, `glassRim` Specular Highlights,
/// BloodKit MSL Gradient/Glass Dithering, Theme-Aware Scrollbar Pills, and Ellipsis (`…`) Text Truncation.
proven mod t_ui_pixel_perfect_render

use al.std.graphics.render.render
use al.std.math.float_math
use al.std.math.geometry
use al.std.ui.core.arena
use al.std.ui.core.paint
use al.std.ui.core.pixel_grid
use al.std.ui.core.text_render

fun spanContains(_ hay: Span<u8>, _ needle: Span<u8>) -> bool
spec { effects no_alloc, no_recursion } {
    let hLen: usize = hay.count
    let nLen: usize = needle.count
    if nLen == 0 { return true }
    if nLen > hLen { return false }
    let limitIdx: usize = hLen - nLen + 1
    var i: usize = 0
    while i < limitIdx limit 65536 {
        var matched: bool = true
        var j: usize = 0
        while j < nLen limit 256 {
            if hay[i +% j] != needle[j] {
                matched = false
                break
            }
            j += 1
        }
        if matched { return true }
        i += 1
    }
    false
}

fun spanEquals(_ a: Span<u8>, aLen: usize, _ b: Span<u8>) -> bool
spec { effects no_alloc, no_recursion } {
    if aLen != b.count { return false }
    for i in 0..aLen {
        if a[i] != b[i] { return false }
    }
    true
}

suite "Pixel-Perfect HiDPI Rendering, glassRim, MSL Dithering & Ellipsis Truncation" {
    test "PixelGrid snaps 1x/2x/3x coordinates with zero adjacent sibling gap, hairlines & RUP millipixels" {
        expect(PixelGrid.hairlinePt(scale: 1.0) == 1.0)
        expect(PixelGrid.hairlinePt(scale: 2.0) == 0.5)
        expect(FloatMath.abs(PixelGrid.hairlinePt(scale: 3.0) - (1.0 / 3.0)) < 0.0001)
        expect(PixelGrid.hairlinePt(scale: 0.0) == 1.0 && PixelGrid.hairlinePt(scale: -3.0) == 1.0)

        // Adjacent 3-column grid cards at 2x Retina: zero 1px seam gap or overlap!
        let c0: Rect = PixelGrid.snapRectVal(Rect(x: 12.1, y: 8.3, width: 33.33, height: 48.2), scale: 2.0)
        let c1: Rect = PixelGrid.snapRectVal(Rect(x: 45.43, y: 8.3, width: 33.33, height: 48.2), scale: 2.0)
        let c2: Rect = PixelGrid.snapRectVal(Rect(x: 78.76, y: 8.3, width: 33.34, height: 48.2), scale: 2.0)
        expect(c0.x + c0.width == c1.x)
        expect(c1.x + c1.width == c2.x)

        // Adjacent sibling cards at 3x Super Retina: exact shared edge!
        var left3 = Span<f32>(stack: 4)
        var right3 = Span<f32>(stack: 4)
        PixelGrid.snapRect(x: 10.11, y: 4.22, w: 33.33, h: 22.1, scale: 3.0, &left3)
        PixelGrid.snapRect(x: 43.44, y: 4.22, w: 33.33, h: 22.1, scale: 3.0, &right3)
        expect(FloatMath.abs((left3[0] + left3[2]) - right3[0]) < 0.0001)

        // Corner radius clamping & snapped border width
        expect(PixelGrid.clampCornerRadius(r: 50.0, w: 32.0, h: 18.0) == 9.0)
        expect(PixelGrid.clampCornerRadius(r: -4.0, w: 32.0, h: 18.0) == 0.0)
        expect(PixelGrid.snapBorderWidth(0.25, scale: 2.0) == 0.5)
        expect(PixelGrid.snapBorderWidth(1.1, scale: 2.0) == 1.0)
        expect(PixelGrid.snapBorderWidth(0.0, scale: 2.0) == 0.0)

        // RUP-certified integer millipixel companions
        expect(PixelGrid.hairlineMillis(scaleInt: 1) == 1000)
        expect(PixelGrid.hairlineMillis(scaleInt: 2) == 500)
        expect(PixelGrid.hairlineMillis(scaleInt: 3) == 333)
        expect(PixelGrid.hairlineMillis(scaleInt: 4) == 250)
        expect(PixelGrid.snapMillis(vMilli: 1260, scaleInt: 2) == 1500)
        expect(PixelGrid.snapMillis(vMilli: -1260, scaleInt: 2) == -1500)
    }

    test "UIShader.source() includes BloodKit screen-space hash dithering ui_dither in MSL" {
        let src: Span<u8> = UIShader.source()
        expect(spanContains(src, "static float ui_dither(float2 px)"))
        expect(spanContains(src, "43758.5453"))
        expect(spanContains(src, "clamp(ty + ui_dither(px), 0.0, 1.0)"))
        expect(spanContains(src, "clamp(v.rgb + ui_dither(px), 0.0, 1.0)"))
    }

    test "UISceneEngine.paint emits glassRim on elevated cards, snaps surface rects & adapts scrollbar colors" {
        expect(UISceneEngine.isLightBackground(0xFFFF_FFFF))
        expect(UISceneEngine.isLightBackground(0xF4F4_F5FF))
        expect(!UISceneEngine.isLightBackground(0x1C1C_1EFF))
        expect(!UISceneEngine.isLightBackground(0x0000_0000))
        expect(UISceneEngine.scrollbarColorForBackground(0xFFFF_FFFF) == 0x0000_0058)
        expect(UISceneEngine.scrollbarColorForBackground(0x1C1C_1EFF) == 0xFFFF_FF58)

        let scene = UIScene(capacity: 16, textCapacity: 64)
        let h: u64 = unsafe { scene.headerAddress() }
        require(h != 0)
        let root: u32 = unsafe { UISceneStore.pushNode(h, kind: UINodeKind.vStack) }
        let card: u32 = unsafe { UISceneStore.pushNode(h, kind: UINodeKind.card) }
        unsafe {
            UISceneStore.storeU32(h, root, UIColumn.firstChild, card)
            UISceneStore.storeU32(h, root, UIColumn.lastChild, card)
            UISceneStore.storeU32(h, card, UIColumn.parent, root)
            UISceneStore.storeF32(h, card, UIColumn.fixedWidth, 160.3)
            UISceneStore.storeF32(h, card, UIColumn.fixedHeight, 80.2)
            UISceneStore.storeF32(h, card, UIColumn.cornerRadius, 14.0)
            UISceneStore.storeF32(h, card, UIColumn.shadowBlur, 12.0)
            UISceneStore.storeU32(h, card, UIColumn.backgroundColor, 0x2424_26D8)
        }
        let sz = Size(width: 240.0, height: 140.0)
        _ = UISceneEngine.layout(scene, size: sz)
        let dl = DisplayList(capacity: 64)
        let drawn: u32 = UISceneEngine.paint(scene, dl, size: sz)
        expect(drawn >= 1 && dl.count >= 3)

        var foundGlassRim: bool = false
        var rimWidth: f32 = 0.0
        var foundSnappedCard: bool = false
        let n: u32 = dl.count
        for k in 0..(n as usize) {
            let idx = k as u32
            let op: u32 = dl.word(idx, 0)
            if op == DrawOp.border && dl.word(idx, 13) == 0x100 {
                foundGlassRim = true
                rimWidth = dl.float32Word(idx, 8)
            }
            if op == DrawOp.squircle && dl.word(idx, 5) == 0x2424_26D8 {
                let w: f32 = dl.float32Word(idx, 3)
                let hVal: f32 = dl.float32Word(idx, 4)
                foundSnappedCard = (w == 160.5 && hVal == 80.0)
            }
        }
        expect(foundGlassRim)
        expect(rimWidth == 0.5)
        expect(foundSnappedCard)
    }

    test "UISceneEngine.paint emits dark scrollbar pill on Light surface and light pill on Dark surface" {
        let lightScene = UIScene(capacity: 16, textCapacity: 64)
        let lh: u64 = unsafe { lightScene.headerAddress() }
        require(lh != 0)
        let lScroll: u32 = unsafe { UISceneStore.pushNode(lh, kind: UINodeKind.autoScroll) }
        let lChild: u32 = unsafe { UISceneStore.pushNode(lh, kind: UINodeKind.card) }
        unsafe {
            UISceneStore.storeU32(lh, lScroll, UIColumn.firstChild, lChild)
            UISceneStore.storeU32(lh, lScroll, UIColumn.lastChild, lChild)
            UISceneStore.storeU32(lh, lChild, UIColumn.parent, lScroll)
            UISceneStore.storeU32(lh, lScroll, UIColumn.backgroundColor, 0xFFFF_FFFF)
            UISceneStore.storeF32(lh, lChild, UIColumn.fixedWidth, 180.0)
            UISceneStore.storeF32(lh, lChild, UIColumn.fixedHeight, 500.0)
        }
        let sz = Size(width: 200.0, height: 120.0)
        _ = UISceneEngine.layout(lightScene, size: sz)
        let dlLight = DisplayList(capacity: 64)
        _ = UISceneEngine.paint(lightScene, dlLight, size: sz)
        var foundDarkPill: bool = false
        for k in 0..(dlLight.count as usize) {
            let idx = k as u32
            if dlLight.word(idx, 0) == DrawOp.squircle && dlLight.word(idx, 5) == 0x0000_0058 {
                foundDarkPill = true
            }
        }
        expect(foundDarkPill)

        let darkScene = UIScene(capacity: 16, textCapacity: 64)
        let dh: u64 = unsafe { darkScene.headerAddress() }
        require(dh != 0)
        let dScroll: u32 = unsafe { UISceneStore.pushNode(dh, kind: UINodeKind.autoScroll) }
        let dChild: u32 = unsafe { UISceneStore.pushNode(dh, kind: UINodeKind.card) }
        unsafe {
            UISceneStore.storeU32(dh, dScroll, UIColumn.firstChild, dChild)
            UISceneStore.storeU32(dh, dScroll, UIColumn.lastChild, dChild)
            UISceneStore.storeU32(dh, dChild, UIColumn.parent, dScroll)
            UISceneStore.storeU32(dh, dScroll, UIColumn.backgroundColor, 0x1C1C_1EFF)
            UISceneStore.storeF32(dh, dChild, UIColumn.fixedWidth, 180.0)
            UISceneStore.storeF32(dh, dChild, UIColumn.fixedHeight, 500.0)
        }
        _ = UISceneEngine.layout(darkScene, size: sz)
        let dlDark = DisplayList(capacity: 64)
        _ = UISceneEngine.paint(darkScene, dlDark, size: sz)
        var foundLightPill: bool = false
        for k in 0..(dlDark.count as usize) {
            let idx = k as u32
            if dlDark.word(idx, 0) == DrawOp.squircle && dlDark.word(idx, 5) == 0xFFFF_FF58 {
                foundLightPill = true
            }
        }
        expect(foundLightPill)
    }

    test "UITextRenderer snapBaselineY & UTF-8-safe ellipsis truncation (no_alloc, 0 leaks)" {
        let b2x: f32 = UITextRenderer.snapBaselineY(
            rectY: 10.1, rectH: 32.3, padV: 4.0,
            ascender: 11.2, lineHeight: 16.0, capHeight: 10.0, isButton: true, scale: 2.0
        )
        expect(b2x * 2.0 == FloatMath.floor(b2x * 2.0))

        // Full text fits without ellipsis
        var out1 = Span<u8>(stack: 64)
        let n1: usize = UITextRenderer.truncateWithEllipsis("Hello", maxWidthPx: 80.0, charAdvancePx: 8.0, useUtf8Ellipsis: true, &out1)
        expect(spanEquals(out1, aLen: n1, "Hello"))

        // Overflow truncates cleanly with UTF-8 ellipsis '…' (0xE2 0x80 0xA6)
        var out2 = Span<u8>(stack: 64)
        let n2: usize = UITextRenderer.truncateWithEllipsis("Hello World", maxWidthPx: 48.0, charAdvancePx: 8.0, useUtf8Ellipsis: true, &out2)
        expect(n2 == 8)
        expect(out2[0] == 'H' && out2[4] == 'o' && out2[5] == 0xE2 && out2[6] == 0x80 && out2[7] == 0xA6)

        // ASCII "..." fallback mode
        var out3 = Span<u8>(stack: 64)
        let n3: usize = UITextRenderer.truncateWithEllipsis("Hello World", maxWidthPx: 48.0, charAdvancePx: 8.0, useUtf8Ellipsis: false, &out3)
        expect(spanEquals(out3, aLen: n3, "Hel..."))

        // Multi-byte UTF-8 boundary safety: "Café résumé" (é = 0xC3 0xA9, 2 bytes) never splits a scalar!
        var out4 = Span<u8>(stack: 64)
        let n4: usize = UITextRenderer.truncateWithEllipsis("Café résumé", maxWidthPx: 40.0, charAdvancePx: 8.0, useUtf8Ellipsis: true, &out4)
        // 40px / 8px = 5 chars budget -> 4 chars ("Café" = 5 UTF-8 bytes) + "…" (3 bytes) = 8 bytes
        expect(n4 == 8)
        expect(out4[0] == 'C' && out4[1] == 'a' && out4[2] == 'f' && out4[3] == 0xC3 && out4[4] == 0xA9)
        expect(out4[5] == 0xE2 && out4[6] == 0x80 && out4[7] == 0xA6)
    }
}
