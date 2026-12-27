/// BSOTA-53 Wave 69-A (`t992`): Automatic `AutoScroll` (`ScrollStateTable`) & 2-Pass Live-Resize
/// `ResponsiveGrid` (`UINodeKind.grid`) Verification Suite (`proven`).
///
/// Proves:
///   1. `ResponsiveGrid` reflows 6 cards cleanly across live window widths:
///      - `900 px` -> 3 columns × 2 rows (`y` of card 3 == row 1, `y` of card 2 == row 0)
///      - `600 px` -> 2 columns × 3 rows (`y` of card 2 == row 1)
///      - `300 px` -> 1 column × 6 rows (all 6 cards stacked vertically)
///   2. Enclosing `AutoScroll` (`ScrollStateTable`) automatically updates `measuredContentH` on the
///      exact same 2-pass `layout()` call:
///      - At `height = 900`: `maxScroll == 0`, `!isScrollable`, no scrollbar thumb painted.
///      - Shrunk to `height = 300`: `maxScroll > 0`, `isScrollable`, scroll wheel advances offset,
///        slim 4pt scrollbar thumb paints, and `hitTest` rejects clipped off-screen cards!
///      - Resized back to `height = 900`: `scrollOffset` automatically clamps back to `0.0`!
///   3. Zero memory leaks under `--sanitize=all --check-leaks`.
proven mod compiler.tests.t_bsota53_autoscroll_responsive_grid

use al.std.graphics.render.render
use al.std.math.float_math
use al.std.math.geometry
use al.std.ui.core.arena
use al.std.ui.core.engine
use al.std.ui.core.interaction
use al.std.ui.core.paint

/// Builds a scene: `AutoScroll(key=50)` -> `ResponsiveGrid(minColW=260, gap=12)` -> 6 cards (`height=120`, `hitID=101..106`).
private fun buildGridInsideAutoScroll(_ scene: UIScene) -> u32 {
    let h: u64 = unsafe { scene.headerAddress() }
    unsafe {
        var hdr: *u64 = h
        hdr[6] = 0
        hdr[7] = 0
        hdr[8] = 0
        let scrollIdx: u32 = UISceneStore.pushNode(h, kind: UINodeKind.autoScroll)
        UISceneStore.storeU32(h, scrollIdx, UIColumn.hitID, 50)
        UISceneStore.storeF32(h, scrollIdx, UIColumn.spacing, 0.0)

        let gridIdx: u32 = UISceneStore.pushNode(h, kind: UINodeKind.grid)
        UISceneStore.storeU32(h, scrollIdx, UIColumn.firstChild, gridIdx)
        UISceneStore.storeU32(h, scrollIdx, UIColumn.lastChild, gridIdx)
        UISceneStore.storeU32(h, gridIdx, UIColumn.parent, scrollIdx)
        UISceneStore.storeF32(h, gridIdx, UIColumn.fixedWidth, 260.0)
        UISceneStore.storeF32(h, gridIdx, UIColumn.spacing, 12.0)

        var prev: u32 = 0xFFFF_FFFF
        for k in 0..6 {
            let card: u32 = UISceneStore.pushNode(h, kind: UINodeKind.card)
            UISceneStore.storeU32(h, card, UIColumn.parent, gridIdx)
            UISceneStore.storeF32(h, card, UIColumn.fixedHeight, 120.0)
            UISceneStore.storeU32(h, card, UIColumn.backgroundColor, 0x2226_31FF)
            UISceneStore.storeF32(h, card, UIColumn.cornerRadius, 12.0)
            UISceneStore.storeU32(h, card, UIColumn.hitID, 101 +% (k as u32))
            if prev == 0xFFFF_FFFF {
                UISceneStore.storeU32(h, gridIdx, UIColumn.firstChild, card)
            } else {
                UISceneStore.storeU32(h, prev, UIColumn.nextSibling, card)
            }
            UISceneStore.storeU32(h, gridIdx, UIColumn.lastChild, card)
            prev = card
        }
        gridIdx
    }
}

suite "BSOTA-53 W69-A — Automatic AutoScroll & 2-Pass Live-Resize ResponsiveGrid" {
    test "ResponsiveGrid reflows 6 cards across 900px (3x2), 600px (2x3) & 300px (1x6) in O(N)" {
        let scene = UIScene(capacity: 32, textCapacity: 256)
        defer { scene.release() }
        let gridIdx: u32 = buildGridInsideAutoScroll(scene)
        // Card indices are 2..7 (0=autoScroll, 1=grid, 2=c0, 3=c1, 4=c2, 5=c3, 6=c4, 7=c5)
        expect(gridIdx == 1)

        // 1. 900px wide: floor((900 + 12) / (260 + 12)) = 3 cols -> 2 rows (height = 2*120 + 12 = 252)
        let _n1: u32 = UISceneEngine.layout(scene, size: Size(width: 900.0, height: 900.0))
        let f900C0: Rect = scene.nodeFrame(2)
        let f900C2: Rect = scene.nodeFrame(4)
        let f900C3: Rect = scene.nodeFrame(5)
        let f900Grid: Rect = scene.nodeFrame(1)
        expect(f900C0.y == 0.0 && f900C2.y == 0.0 && f900C2.x > f900C0.x)
        expect(FloatMath.abs(f900C3.y - 132.0) < 0.5 && f900C3.x == 0.0)
        expect(FloatMath.abs(f900Grid.height - 252.0) < 0.5)

        // 2. 600px wide: floor((600 + 12) / (260 + 12)) = 2 cols -> 3 rows (height = 3*120 + 24 = 384)
        let _n2: u32 = UISceneEngine.layout(scene, size: Size(width: 600.0, height: 900.0))
        let f600C1: Rect = scene.nodeFrame(3)
        let f600C2: Rect = scene.nodeFrame(4)
        let f600C4: Rect = scene.nodeFrame(6)
        let f600Grid: Rect = scene.nodeFrame(1)
        expect(f600C1.y == 0.0 && FloatMath.abs(f600C2.y - 132.0) < 0.5 && f600C2.x == 0.0)
        expect(FloatMath.abs(f600C4.y - 264.0) < 0.5)
        expect(FloatMath.abs(f600Grid.height - 384.0) < 0.5)

        // 3. 300px wide: floor((300 + 12) / (260 + 12)) = 1 col -> 6 rows (height = 6*120 + 60 = 780)
        let _n3: u32 = UISceneEngine.layout(scene, size: Size(width: 300.0, height: 900.0))
        let f300C0: Rect = scene.nodeFrame(2)
        let f300C1: Rect = scene.nodeFrame(3)
        let f300C5: Rect = scene.nodeFrame(7)
        let f300Grid: Rect = scene.nodeFrame(1)
        expect(f300C0.x == 0.0 && f300C1.x == 0.0 && FloatMath.abs(f300C1.y - 132.0) < 0.5)
        expect(FloatMath.abs(f300C5.y - 660.0) < 0.5)
        expect(FloatMath.abs(f300Grid.height - 780.0) < 0.5)
    }

    test "AutoScroll auto-activates on shrink, paints 4pt scrollbar, gates hitTest, and clamps to 0 on grow" {
        let scene = UIScene(capacity: 32, textCapacity: 256)
        defer { scene.release() }
        let dl = DisplayList(capacity: 128)
        defer { dl.release() }
        let _g: u32 = buildGridInsideAutoScroll(scene)

        // At 300x900: 1-col grid height = 780 <= 900 -> maxScroll == 0, NOT scrollable, 6 cards painted (no scrollbar)
        let _l0: u32 = UISceneEngine.layout(scene, size: Size(width: 300.0, height: 900.0))
        let stTall: ScrollSlotState = scene.scrollState(key: 50)
        let drawnTall: u32 = UISceneEngine.paint(scene, dl, size: Size(width: 300.0, height: 900.0))
        expect(stTall.maxScroll == 0.0 && !stTall.isScrollable && stTall.offset == 0.0)
        expect(drawnTall == 6 && dl.count == 6)

        // Shrink window to 300x300: 780 > 300 -> maxScroll == 480, isScrollable == true!
        let _l1: u32 = UISceneEngine.layout(scene, size: Size(width: 300.0, height: 300.0))
        let stShort: ScrollSlotState = scene.scrollState(key: 50)
        expect(stShort.isScrollable && FloatMath.abs(stShort.maxScroll - 480.0) < 0.5)
        expect(UISceneEngine.hitTestScroll(scene, x: 50.0, y: 50.0) == 50)
        // Top card (101) is hittable inside viewport, bottom card (106 at y=660) is outside clip -> hitTest MUST return 0!
        expect(UISceneEngine.hitTest(scene, x: 50.0, y: 50.0) == 101)
        expect(UISceneEngine.hitTest(scene, x: 50.0, y: 350.0) == 0)

        // Paint at 300x300: only 3 cards visible (y=0, 132, 264) + 1 slim 4pt scrollbar thumb = 4 commands!
        let drawnShort: u32 = UISceneEngine.paint(scene, dl, size: Size(width: 300.0, height: 300.0))
        expect(drawnShort == 4 && dl.count == 4)
        // Last command must be the 4pt-wide right-edge scrollbar thumb!
        expect(FloatMath.abs(dl.float32Word(3, 3) - 4.0) < 0.1)

        // Scroll down by 200pt via pending scroll delta -> card 103 (originally at y=264 -> now y=64) becomes hittable at y=80!
        UISceneInput.setPendingScroll(scene, targetHitID: 50, deltaY: 200.0)
        let _l2: u32 = UISceneEngine.layout(scene, size: Size(width: 300.0, height: 300.0))
        let stScrolled: ScrollSlotState = scene.scrollState(key: 50)
        expect(FloatMath.abs(stScrolled.offset - 200.0) < 0.5)
        let fCard103: Rect = scene.nodeFrame(4)
        expect(FloatMath.abs(fCard103.y - 64.0) < 0.5)
        expect(UISceneEngine.hitTest(scene, x: 50.0, y: 80.0) == 103)

        // Resize back to 300x900: scrollOffset MUST automatically clamp back to 0.0 and hide scrollbar!
        let _l3: u32 = UISceneEngine.layout(scene, size: Size(width: 300.0, height: 900.0))
        let stReset: ScrollSlotState = scene.scrollState(key: 50)
        expect(stReset.offset == 0.0 && stReset.maxScroll == 0.0 && !stReset.isScrollable)
        expect(UISceneEngine.hitTest(scene, x: 50.0, y: 50.0) == 101)
    }
}
