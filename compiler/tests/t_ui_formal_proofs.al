/// Formal Verification Fortress Suite for `al.std.ui` (`t1319` — Track T5).
///
/// Exercises every machine-checked RUP-certified contract across `VirtualWindow`, `StackLayout`,
/// `DirtyLayoutCache`, `FocusEngine`, and `SmoothScrollAxis` on boundary & stress inputs
/// (`0`, `1`, `100_000` rows, `0`-width/negative clamps, focus wrap-around & modal traps,
/// scroll overshoot clamping, rubber-band non-divergence, and momentum decay) with `0` leaks.
proven mod compiler.tests.t_ui_formal_proofs

use al.std.ui.a11y.focus_engine
use al.std.ui.core.layout
use al.std.ui.core.layout_cache
use al.std.ui.core.virtual_window
use al.std.ui.motion.scroll_physics

test "1. VirtualWindow RUP-certified containment, empty-list zero, and 100k-row window bounds" {
    // Empty list (`itemCount == 0`) always yields 0 across every helper
    expect(VirtualWindow.clampWindowEnd(rawEnd: 500, itemCount: 0) == 0)
    expect(VirtualWindow.firstVisibleRow(scrollOffset: 1000, rowHeight: 44, itemCount: 0, overscan: 4) == 0)
    expect(VirtualWindow.endVisibleRow(firstVis: 0, visRows: 20, itemCount: 0, overscan: 4) == 0)
    expect(VirtualWindow.visibleCountCapped(first: 0, end: 0, itemCount: 0, maxRows: 64) == 0)
    expect(VirtualWindow.maxScrollBounded(itemCount: 0, rowHeight: 44, viewportHeight: 800) == 0)

    // Single-row list (`itemCount == 1`)
    let f1: u32 = VirtualWindow.firstVisibleRow(scrollOffset: 0, rowHeight: 44, itemCount: 1, overscan: 2)
    let e1: u32 = VirtualWindow.endVisibleRow(firstVis: f1, visRows: 18, itemCount: 1, overscan: 2)
    expect(f1 == 0 && e1 == 1 && VirtualWindow.exactVisibleCount(first: f1, end: e1) == 1)
    expect(VirtualWindow.visibleCountCapped(first: f1, end: e1, itemCount: 1, maxRows: 32) == 1)

    // 100,000-row virtual list: top, middle, and tail clamp strictly inside `[0, 100_000]`
    let fMid: u32 = VirtualWindow.firstVisibleRow(scrollOffset: 44_000, rowHeight: 44, itemCount: 100_000, overscan: 2)
    let eMid: u32 = VirtualWindow.endVisibleRow(firstVis: fMid, visRows: 20, itemCount: 100_000, overscan: 2)
    expect(fMid == 998 && eMid == 1020 && VirtualWindow.exactVisibleCount(first: fMid, end: eMid) == 22)
    expect(VirtualWindow.visibleCountCapped(first: fMid, end: eMid, itemCount: 100_000, maxRows: 16) == 16)
    expect(VirtualWindow.clampWindowFirst(first: 500, end: 200) == 200)
    expect(VirtualWindow.maxScrollBounded(itemCount: 100_000, rowHeight: 44, viewportHeight: 800) == 4_399_200)
}

test "2. StackLayout & DirtyLayoutCache RUP-certified geometry, bitset, slot & depth invariants" {
    // StackLayout clamps negative/overflow sizes & zero-width containers cleanly
    expect(StackLayout.clampSize(size: -50, minSize: 0, maxSize: 300) == 0)
    expect(StackLayout.clampSize(size: 500, minSize: 20, maxSize: 300) == 300)
    expect(StackLayout.clampSize(size: 120, minSize: 20, maxSize: 300) == 120)
    expect(StackLayout.availWidth(container: 100, padStart: 60, padEnd: 60) == 0)
    expect(StackLayout.availWidth(container: 400, padStart: 16, padEnd: 24) == 360)
    expect(StackLayout.childOffset(origin: 10, padStart: 16, cursor: 48) == 74)
    expect(StackLayout.alignedCrossOffset(origin: 10, container: 200, childSize: 100, mode: 0) == 10)
    expect(StackLayout.alignedCrossOffset(origin: 10, container: 200, childSize: 100, mode: 1) == 60)
    expect(StackLayout.alignedCrossOffset(origin: 10, container: 200, childSize: 100, mode: 2) == 110)
    expect(StackLayout.nextStackCursor(cursor: 48, childExtent: 36, spacing: 8) == 92)
    expect(StackLayout.clampTreeDepth(depth: 999, maxDepth: 64) == 64)

    // DirtyLayoutCache slot, word/bit bounds, non-zero mask, and walk-depth monotonicity
    expect(DirtyLayoutCache.cacheSlot(node: 4097, capacity: 64) == 1)
    expect(DirtyLayoutCache.cacheSlot(node: 0, capacity: 1) == 0)
    expect(DirtyLayoutCache.dirtyWordIndex(node: 4095) == 63)
    expect(DirtyLayoutCache.dirtyBitPosition(node: 4095) == 63)
    expect(DirtyLayoutCache.dirtyBitMask(node: 0) == 1 && DirtyLayoutCache.dirtyBitMask(node: 63) == ((1 as u64) << 63))
    expect(DirtyLayoutCache.clampWalkDepth(depth: 500, maxDepth: 128) == 128)
    expect(DirtyLayoutCache.stepWalkDepth(depth: 0, maxDepth: 128) == 1)
}

test "3. FocusEngine RUP-certified zero-focus-trap traversal, wrap-around & modal confinement" {
    // Empty scope -> always -1
    expect(FocusEngine.nextFocusIndex(cur: -1, count: 0) == -1)
    expect(FocusEngine.prevFocusIndex(cur: -1, count: 0) == -1)
    expect(FocusEngine.clampFocusIndex(idx: 5, count: 0) == -1)

    // Singleton scope (`count == 1`) wraps cleanly onto 0
    expect(FocusEngine.nextFocusIndex(cur: -1, count: 1) == 0)
    expect(FocusEngine.nextFocusIndex(cur: 0, count: 1) == 0)
    expect(FocusEngine.prevFocusIndex(cur: 0, count: 1) == 0)

    // Multi-item forward & backward wrap-around + clamp + bounded steps
    expect(FocusEngine.nextFocusIndex(cur: -1, count: 4) == 0)
    expect(FocusEngine.nextFocusIndex(cur: 2, count: 4) == 3)
    expect(FocusEngine.nextFocusIndex(cur: 3, count: 4) == 0)
    expect(FocusEngine.prevFocusIndex(cur: -1, count: 4) == 3)
    expect(FocusEngine.prevFocusIndex(cur: 0, count: 4) == 3)
    expect(FocusEngine.prevFocusIndex(cur: 2, count: 4) == 1)
    expect(FocusEngine.clampFocusIndex(idx: -5, count: 4) == 0 && FocusEngine.clampFocusIndex(idx: 99, count: 4) == 3)
    expect(FocusEngine.boundedStepCount(steps: 500, count: 12) == 12)

    // Modal focus trap strictly stays inside `[modalStart, modalStart + modalCount)`
    expect(FocusEngine.modalFocusIndex(cur: 0, modalStart: 10, modalCount: 3, reverse: false) == 11)
    expect(FocusEngine.modalFocusIndex(cur: 2, modalStart: 10, modalCount: 3, reverse: false) == 10)
    expect(FocusEngine.modalFocusIndex(cur: 0, modalStart: 10, modalCount: 3, reverse: true) == 12)
}

test "4. SmoothScrollAxis RUP-certified scroll clamping, rubber-band non-divergence & momentum decay" {
    // Non-scrollable content (`contentLen <= viewportLen`) => maxScroll == 0
    expect(SmoothScrollAxis.maxScrollExtent(contentLen: 400, viewportLen: 800) == 0)
    expect(SmoothScrollAxis.maxScrollExtent(contentLen: 800, viewportLen: 800) == 0)
    expect(SmoothScrollAxis.maxScrollExtent(contentLen: 2400, viewportLen: 800) == 1600)

    // Overshoot clamping on negative & past-end offsets
    expect(SmoothScrollAxis.clampScrollOffset(offset: -250, maxScroll: 1600) == 0)
    expect(SmoothScrollAxis.clampScrollOffset(offset: 9999, maxScroll: 1600) == 1600)
    expect(SmoothScrollAxis.clampScrollOffset(offset: 420, maxScroll: 1600) == 420)
    expect(SmoothScrollAxis.stepPositionBounded(pos: 100, delta: -500, maxScroll: 1600) == 0)
    expect(SmoothScrollAxis.stepPositionBounded(pos: 1500, delta: 500, maxScroll: 1600) == 1600)

    // Apple c=0.55 fixed-point rubber-band stays strictly <= overscroll and <= dimension
    let rbSmall: i64 = SmoothScrollAxis.rubberBandFixed(overscroll: 100, dimension: 500)
    let rbHuge: i64 = SmoothScrollAxis.rubberBandFixed(overscroll: 50_000, dimension: 500)
    expect(rbSmall > 0 && rbSmall <= 100 && rbSmall <= 500)
    expect(rbHuge > 0 && rbHuge < 500)

    // Momentum velocity decays monotonically to 0 without divergence
    var v: i64 = 10_000
    for _ in 0..32 {
        let nextV: i64 = SmoothScrollAxis.decayVelocityFixed(vel: v, keepPerMille: 920)
        expect(nextV >= 0 && nextV <= v)
        v = nextV
    }
    expect(v < 1000)
}
