/// Clay-Style Zero-Allocation Floating Z-Layer Popover / Tooltip / Sheet Anchoring (`al.std.ui.core.floating`).
///
/// Computes exact anchored `(x, y)` coordinates across all 9 canonical anchor points relative to an
/// anchor rectangle `(ax, ay, aw, ah)` + gap, automatically flipping bottom<->top or trailing<->leading
/// on viewport overflow and clamping strictly inside `[pad, win - pad]` (`effects no_alloc, no_recursion`),
/// backed by RUP-certified integer millipoint proofs (`FloatingLayout.clampViewportMilli`).
///
/// ```al
/// let anchor = Rect(x: 100.0, y: 200.0, width: 80.0, height: 32.0)
/// let pop = Size(width: 160.0, height: 90.0)
/// let win = Size(width: 800.0, height: 600.0)
/// let p: FloatPlacement = FloatingLayout.placeAnchored(anchor: FloatAnchor.bottomLeading, anchorRect: anchor, popupSize: pop, viewport: win, gapPt: 8.0, padPt: 12.0, zIndex: 100)
/// expect(p.x == 100.0 && p.y == 240.0 && !p.flippedX && !p.flippedY && p.zIndex == 100)
/// expect(FloatingLayout.clampViewportMilli(pos: 750_000, size: 160_000, winSize: 800_000, pad: 12_000) == 628_000)
/// ```
proven mod al.std.ui.core.floating

use al.std.math.float_math
use al.std.math.geometry

/// 9 canonical Clay-style floating overlay anchor positions.
pub struct FloatAnchor: Sendable {
    /// Below anchor, aligned with leading (left) edge (`0`).
    pub static let bottomLeading: u32 = 0
    /// Below anchor, horizontally centered (`1`).
    pub static let bottomCenter: u32 = 1
    /// Below anchor, aligned with trailing (right) edge (`2`).
    pub static let bottomTrailing: u32 = 2
    /// Above anchor, aligned with leading (left) edge (`3`).
    pub static let topLeading: u32 = 3
    /// Above anchor, horizontally centered (`4`).
    pub static let topCenter: u32 = 4
    /// Above anchor, aligned with trailing (right) edge (`5`).
    pub static let topTrailing: u32 = 5
    /// Left of anchor, vertically centered (`6`).
    pub static let leadingCenter: u32 = 6
    /// Right of anchor, vertically centered (`7`).
    pub static let trailingCenter: u32 = 7
    /// Centered in the viewport window (modal/sheet) (`8`).
    pub static let windowCenter: u32 = 8
}

/// Resolved floating overlay geometry, flip indicators, and Z-layer order (`Equatable`, `Sendable`).
pub struct FloatPlacement: Equatable, Sendable {
    /// Resolved top-left X coordinate in logical points (clamped inside viewport).
    pub let x: f32
    /// Resolved top-left Y coordinate in logical points (clamped inside viewport).
    pub let y: f32
    /// Resolved popup width in logical points (`>= 0`).
    pub let w: f32
    /// Resolved popup height in logical points (`>= 0`).
    pub let h: f32
    /// `true` iff horizontal placement flipped between leading and trailing due to viewport overflow.
    pub let flippedX: bool
    /// `true` iff vertical placement flipped between bottom and top due to viewport overflow.
    pub let flippedY: bool
    /// Z-layer stacking order for floating pass sorting.
    pub let zIndex: i32

    /// Returns the resolved bounding `Rect(x, y, width: w, height: h)`.
    pub fun rect() -> Rect
    spec { effects no_alloc, no_recursion } {
        Rect(x: self.x, y: self.y, width: self.w, height: self.h)
    }
}

/// Zero-allocation Clay-style floating overlay anchor, flip, and viewport-clamp solver (`proven`, `no_alloc`, `no_recursion`).
pub struct FloatingLayout: Sendable {
    /// RUP-certified integer millipoint viewport clamp: proves `0 <= result && result + size <= winSize`
    /// and `pad <= result && result + size + pad <= winSize` whenever `size + 2 * pad <= winSize`.
    pub static fun clampViewportMilli(pos: i64, size: i64, winSize: i64, pad: i64) -> i64
    spec {
        effects no_alloc, no_recursion
        requires pos >= -100_000_000 && pos <= 100_000_000
        requires winSize >= 0 && winSize <= 100_000_000
        requires size >= 0 && size <= winSize
        requires pad >= 0 && pad <= 10_000_000 && size + 2 * pad <= winSize
        ensures result >= 0 && result <= 100_000_000
        ensures result >= pad && result + size + pad <= winSize
        ensures result >= 0 && result + size <= winSize
    } {
        let hi: i64 = winSize - size - pad
        if pos < pad { return pad }
        if pos > hi { return hi }
        pos
    }

    /// RUP-certified 1-D flip-then-clamp helper in integer millipoints (`preferAfter`: `true` = bottom/trailing, `false` = top/leading).
    /// Proves final placed coordinate always satisfies `0 <= result && result + popSize <= winSize`.
    pub static fun placeAxisMilli(
        anchorStart: i64,
        anchorSize: i64,
        popSize: i64,
        gap: i64,
        winSize: i64,
        pad: i64,
        preferAfter: bool
    ) -> i64
    spec {
        effects no_alloc, no_recursion
        requires anchorStart >= -10_000_000 && anchorStart <= 100_000_000
        requires anchorSize >= 0 && anchorSize <= 100_000_000
        requires gap >= 0 && gap <= 10_000_000
        requires winSize >= 0 && winSize <= 100_000_000
        requires popSize >= 0 && popSize <= winSize
        requires pad >= 0 && pad <= 10_000_000 && popSize + 2 * pad <= winSize
        ensures result >= 0 && result + popSize <= winSize
    } {
        let afterPos: i64 = anchorStart + anchorSize + gap
        let beforePos: i64 = anchorStart - gap - popSize
        let raw: i64 = preferAfter
            ? ((afterPos + popSize + pad > winSize && beforePos >= pad) ? beforePos : afterPos)
            : ((beforePos < pad && afterPos + popSize + pad <= winSize) ? afterPos : beforePos)
        FloatingLayout.clampViewportMilli(pos: raw, size: popSize, winSize: winSize, pad: pad)
    }

    private static fun clampAxisF32(pos: f32, size: f32, winSize: f32, pad: f32) -> f32
    spec { effects no_alloc, no_recursion } {
        let maxPos: f32 = winSize - size - pad
        if maxPos < pad {
            let tightMax: f32 = FloatMath.max(winSize - size, 0.0)
            return FloatMath.clamp(pos, lower: 0.0, upper: tightMax)
        }
        FloatMath.clamp(pos, lower: pad, upper: maxPos)
    }

    private static fun alignedHorizX(anchor: u32, ax: f32, aw: f32, pw: f32) -> f32
    spec { effects no_alloc, no_recursion } {
        switch anchor {
            case 0, 3 { ax }
            case 1, 4 { ax + (aw - pw) * 0.5 }
            default { ax + aw - pw }
        }
    }

    private static fun altHorizX(anchor: u32, ax: f32, aw: f32, pw: f32, rawX: f32) -> f32
    spec { effects no_alloc, no_recursion } {
        switch anchor {
            case 0, 3 { ax + aw - pw }
            case 2, 5 { ax }
            default { rawX }
        }
    }

    private static fun shouldFlipHoriz(rawX: f32, altX: f32, pw: f32, winW: f32, pad: f32) -> bool
    spec { effects no_alloc, no_recursion } {
        if altX == rawX { return false }
        (rawX + pw + pad > winW && altX >= pad) || (rawX < pad && altX + pw + pad <= winW)
    }

    private static fun placeVerticalAnchor(
        anchor: u32, _ ar: Rect, pw: f32, ph: f32, gap: f32, winW: f32, winH: f32, pad: f32, zIndex: i32
    ) -> FloatPlacement
    spec { effects no_alloc, no_recursion } {
        let preferBottom: bool = anchor <= FloatAnchor.bottomTrailing
        let belowY: f32 = ar.y + ar.height + gap
        let aboveY: f32 = ar.y - gap - ph
        let flipY: bool = preferBottom
            ? (belowY + ph + pad > winH && aboveY >= pad)
            : (aboveY < pad && belowY + ph + pad <= winH)
        let chosenY: f32 = flipY ? (preferBottom ? aboveY : belowY) : (preferBottom ? belowY : aboveY)
        let rawX: f32 = FloatingLayout.alignedHorizX(anchor: anchor, ax: ar.x, aw: ar.width, pw: pw)
        let altX: f32 = FloatingLayout.altHorizX(anchor: anchor, ax: ar.x, aw: ar.width, pw: pw, rawX: rawX)
        let flipX: bool = FloatingLayout.shouldFlipHoriz(rawX: rawX, altX: altX, pw: pw, winW: winW, pad: pad)
        let cx: f32 = FloatingLayout.clampAxisF32(pos: flipX ? altX : rawX, size: pw, winSize: winW, pad: pad)
        let cy: f32 = FloatingLayout.clampAxisF32(pos: chosenY, size: ph, winSize: winH, pad: pad)
        FloatPlacement(x: cx, y: cy, w: pw, h: ph, flippedX: flipX, flippedY: flipY, zIndex: zIndex)
    }

    private static fun placeHorizontalAnchor(
        anchor: u32, _ ar: Rect, pw: f32, ph: f32, gap: f32, winW: f32, winH: f32, pad: f32, zIndex: i32
    ) -> FloatPlacement
    spec { effects no_alloc, no_recursion } {
        let preferTrailing: bool = anchor == FloatAnchor.trailingCenter
        let rightX: f32 = ar.x + ar.width + gap
        let leftX: f32 = ar.x - gap - pw
        let flipX: bool = preferTrailing
            ? (rightX + pw + pad > winW && leftX >= pad)
            : (leftX < pad && rightX + pw + pad <= winW)
        let chosenX: f32 = flipX ? (preferTrailing ? leftX : rightX) : (preferTrailing ? rightX : leftX)
        let rawY: f32 = ar.y + (ar.height - ph) * 0.5
        let cx: f32 = FloatingLayout.clampAxisF32(pos: chosenX, size: pw, winSize: winW, pad: pad)
        let cy: f32 = FloatingLayout.clampAxisF32(pos: rawY, size: ph, winSize: winH, pad: pad)
        FloatPlacement(x: cx, y: cy, w: pw, h: ph, flippedX: flipX, flippedY: false, zIndex: zIndex)
    }

    /// Places a floating overlay (`popupSize`) relative to `anchorRect` inside `viewport`,
    /// automatically flipping bottom<->top or trailing<->leading on edge overflow and clamping inside `padPt`.
    pub static fun placeAnchored(
        anchor: u32,
        anchorRect: Rect,
        popupSize: Size,
        viewport: Size,
        gapPt: f32,
        padPt: f32,
        zIndex: i32
    ) -> FloatPlacement
    spec { effects no_alloc, no_recursion } {
        let ax: f32 = FloatMath.sanitize(anchorRect.x, fallback: 0.0)
        let ay: f32 = FloatMath.sanitize(anchorRect.y, fallback: 0.0)
        let aw: f32 = FloatMath.max(FloatMath.sanitize(anchorRect.width, fallback: 0.0), 0.0)
        let ah: f32 = FloatMath.max(FloatMath.sanitize(anchorRect.height, fallback: 0.0), 0.0)
        let pw: f32 = FloatMath.max(FloatMath.sanitize(popupSize.width, fallback: 0.0), 0.0)
        let ph: f32 = FloatMath.max(FloatMath.sanitize(popupSize.height, fallback: 0.0), 0.0)
        let winW: f32 = FloatMath.max(FloatMath.sanitize(viewport.width, fallback: 0.0), 0.0)
        let winH: f32 = FloatMath.max(FloatMath.sanitize(viewport.height, fallback: 0.0), 0.0)
        let gap: f32 = FloatMath.max(FloatMath.sanitize(gapPt, fallback: 0.0), 0.0)
        let pad: f32 = FloatMath.max(FloatMath.sanitize(padPt, fallback: 0.0), 0.0)
        let safeAnchor = Rect(x: ax, y: ay, width: aw, height: ah)
        if anchor >= FloatAnchor.windowCenter {
            let cx: f32 = FloatingLayout.clampAxisF32(pos: (winW - pw) * 0.5, size: pw, winSize: winW, pad: pad)
            let cy: f32 = FloatingLayout.clampAxisF32(pos: (winH - ph) * 0.5, size: ph, winSize: winH, pad: pad)
            return FloatPlacement(x: cx, y: cy, w: pw, h: ph, flippedX: false, flippedY: false, zIndex: zIndex)
        }
        if anchor == FloatAnchor.leadingCenter || anchor == FloatAnchor.trailingCenter {
            return FloatingLayout.placeHorizontalAnchor(anchor: anchor, safeAnchor, pw: pw, ph: ph, gap: gap, winW: winW, winH: winH, pad: pad, zIndex: zIndex)
        }
        FloatingLayout.placeVerticalAnchor(anchor: anchor, safeAnchor, pw: pw, ph: ph, gap: gap, winW: winW, winH: winH, pad: pad, zIndex: zIndex)
    }
}

suite "FloatingLayout — Clay 9-Point Z-Layer Anchoring, Edge Flip & RUP Viewport Clamp" {
    test "anchors, flips bottom->top & trailing->leading on overflow, clamps strictly, & verifies RUP millis" {
        let win = Size(width: 800.0, height: 600.0)
        let pop = Size(width: 180.0, height: 100.0)

        // Normal bottom-center placement
        let mid = Rect(x: 350.0, y: 200.0, width: 100.0, height: 30.0)
        let p0: FloatPlacement = FloatingLayout.placeAnchored(anchor: FloatAnchor.bottomCenter, anchorRect: mid, popupSize: pop, viewport: win, gapPt: 6.0, padPt: 8.0, zIndex: 50)
        expect(p0.x == 310.0 && p0.y == 236.0 && !p0.flippedX && !p0.flippedY && p0.zIndex == 50)

        // Near bottom edge -> flips bottom -> top!
        let low = Rect(x: 100.0, y: 540.0, width: 80.0, height: 30.0)
        let p1: FloatPlacement = FloatingLayout.placeAnchored(anchor: FloatAnchor.bottomLeading, anchorRect: low, popupSize: pop, viewport: win, gapPt: 6.0, padPt: 8.0, zIndex: 60)
        expect(p1.flippedY && p1.y == 434.0 && p1.x == 100.0)

        // Near right edge -> trailingCenter flips right -> left!
        let right = Rect(x: 700.0, y: 250.0, width: 80.0, height: 40.0)
        let p2: FloatPlacement = FloatingLayout.placeAnchored(anchor: FloatAnchor.trailingCenter, anchorRect: right, popupSize: pop, viewport: win, gapPt: 8.0, padPt: 8.0, zIndex: 70)
        expect(p2.flippedX && p2.x == 512.0 && p2.y == 220.0)

        // Window-centered sheet
        let p3: FloatPlacement = FloatingLayout.placeAnchored(anchor: FloatAnchor.windowCenter, anchorRect: mid, popupSize: pop, viewport: win, gapPt: 0.0, padPt: 8.0, zIndex: 200)
        expect(p3.x == 310.0 && p3.y == 250.0 && p3.rect().width == 180.0)

        // RUP-certified integer millipoint clamp & flip
        expect(FloatingLayout.clampViewportMilli(pos: -50_000, size: 100_000, winSize: 800_000, pad: 10_000) == 10_000)
        expect(FloatingLayout.clampViewportMilli(pos: 900_000, size: 100_000, winSize: 800_000, pad: 10_000) == 690_000)
        expect(FloatingLayout.placeAxisMilli(anchorStart: 540_000, anchorSize: 30_000, popSize: 100_000, gap: 6_000, winSize: 600_000, pad: 8_000, preferAfter: true) == 434_000)
    }
}
