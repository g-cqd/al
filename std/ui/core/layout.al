/// Clean-room SwiftUI-style single-pass layout engine (`ProposedSize`, `StackLayout`) for `al.std.ui`:
/// zero exponential multi-pass layout thrash, NaN-safe, and bounded stack placement.
///
/// ```al
/// let p = ProposedSize(width: 200.0, height: 100.0).inset(horizontal: 10.0, vertical: 20.0)
/// p.width == 180.0 && p.height == 60.0
/// ```
proven mod al.std.ui.core.layout

use al.std.core.protocols
use al.std.graphics.render.protocols
use al.std.math.float_math
use al.std.math.geometry
use al.std.text.string
use al.std.text.string_fmt
use al.std.text.text_stream

/// Parent size proposal passed down during SwiftUI-style `sizeThatFits` measurement.
pub struct ProposedSize: Equatable, TextOutputStreamable, Sendable {
    /// Proposed width in logical points (`>= 0`).
    pub let width: f32
    /// Proposed height in logical points (`>= 0`).
    pub let height: f32

    /// Initializes a non-negative, NaN-sanitized size proposal.
    pub init(width: f32, height: f32) {
        Self(
            width: FloatMath.max(FloatMath.sanitize(width, fallback: 0.0), 0.0),
            height: FloatMath.max(FloatMath.sanitize(height, fallback: 0.0), 0.0)
        )
    }

    /// Zero size proposal `(0, 0)`.
    pub static var zero: ProposedSize { ProposedSize(width: 0.0, height: 0.0) }

    /// `true` when either dimension is `<= 0`.
    pub var isEmpty: bool { self.width <= 0.0 || self.height <= 0.0 }

    /// Proposed area (`width * height`).
    pub var area: f32 { self.width * self.height }

    /// Returns a proposal reduced horizontally by `2 * dx` and vertically by `2 * dy`.
    pub fun inset(dx: f32, dy: f32) -> ProposedSize {
        ProposedSize(width: self.width - 2.0 * dx, height: self.height - 2.0 * dy)
    }

    private static fun writeFixed2(to out: inout some TextOutputStream, _ val: f32) -> bool {
        var buf = Span<u8>(stack: 32)
        let n: usize = StringFmt.formatFixed(FloatMath.sanitize(val, fallback: 0.0) as f64, decimals: 2, &buf)
        TextStreamFmt.writeText(to: &out, buf[0..n])
    }

    /// `TextOutputStreamable`: streams `"ProposedSize(width=<w>, height=<h>)"` (`0` allocs on `TextSpanSink`).
    pub fun write(to out: inout some TextOutputStream) -> bool {
        TextStreamFmt.writeText(to: &out, b"ProposedSize(width=")
            && ProposedSize.writeFixed2(to: &out, self.width)
            && TextStreamFmt.writeText(to: &out, b", height=")
            && ProposedSize.writeFixed2(to: &out, self.height)
            && TextStreamFmt.writeByte(to: &out, ')')
    }

    /// Formats this size proposal into an owned `String`.
    pub fun toString() -> String {
        var s = String(capacity: 48)
        _ = self.write(to: &s)
        s
    }
}

/// Pure single-pass stack placement helpers (`VStack`, `HStack`) without heap allocation.
pub struct StackLayout: Sendable {
    /// Maximum number of children placed in a single stack pass (`65_536`; fail-closed `-1.0` on overflow, zero silent truncation).
    pub static var maxChildren: usize spec { effects no_alloc, no_recursion; ensures result == 65_536 } { 65_536 }

    /// Computes aligned cross-axis origin inside `[origin, origin + container)` for a child of `childSize`.
    pub static fun alignCross(origin: f32, container: f32, childSize: f32, alignment: Alignment) -> f32 {
        let gap: f32 = FloatMath.max(container - childSize, 0.0)
        switch alignment {
            case .leading { origin }
            case .center { origin + gap * 0.5 }
            case .trailing { origin + gap }
            case .fill { origin }
        }
    }

    /// Computes child cross-axis size when `alignment == .fill`, else clamps `childSize` into `container`.
    pub static fun crossExtent(container: f32, childSize: f32, alignment: Alignment) -> f32 {
        switch alignment {
            case .fill { FloatMath.max(container, 0.0) }
            default { FloatMath.min(FloatMath.max(childSize, 0.0), FloatMath.max(container, 0.0)) }
        }
    }

    private static fun fitsBounds(
        count: usize,
        _ cw: Span<f32>, _ ch: Span<f32>, _ ox: Span<f32>, _ oy: Span<f32>, _ ow: Span<f32>, _ oh: Span<f32>
    ) -> bool spec { effects no_alloc, no_recursion } {
        count <= StackLayout.maxChildren && count <= cw.count && count <= ch.count
            && count <= ox.count && count <= oy.count && count <= ow.count && count <= oh.count
    }

    /// Clamps a proposed integer/subpixel size into `[minSize, maxSize]` (`result >= 0`).
    pub static fun clampSize(size: i64, minSize: i64, maxSize: i64) -> i64
    spec {
        effects no_alloc, no_recursion
        requires minSize >= 0 && minSize <= maxSize && maxSize <= 1_000_000 && size >= -1_000_000 && size <= 2_000_000
        ensures result >= 0 && result <= 1_000_000 && result >= minSize && result <= maxSize
    } {
        size < minSize ? minSize : (size > maxSize ? maxSize : size)
    }

    /// Computes non-negative inner available extent `max(container - padStart - padEnd, 0)` (`<= container`).
    pub static fun availWidth(container: i64, padStart: i64, padEnd: i64) -> i64
    spec {
        effects no_alloc, no_recursion
        requires container >= 0 && container <= 1_000_000 && padStart >= 0 && padStart <= 100_000 && padEnd >= 0 && padEnd <= 100_000
        ensures result >= 0 && result <= 1_000_000 && result <= container
    } {
        let pad: i64 = padStart + padEnd
        pad >= container ? 0 : (container - pad)
    }

    /// Computes child leading offset `origin + padStart + cursor`, proven `>= padStart` and `>= origin + padStart`.
    pub static fun childOffset(origin: i64, padStart: i64, cursor: i64) -> i64
    spec {
        effects no_alloc, no_recursion
        requires origin >= 0 && origin <= 1_000_000 && padStart >= 0 && padStart <= 100_000 && cursor >= 0 && cursor <= 1_000_000
        ensures result >= 0 && result >= padStart && result >= origin + padStart && result <= 2_100_000
    } {
        origin + padStart + cursor
    }

    /// Computes aligned integer cross-axis origin (`mode: 0=leading, 1=center, 2=trailing, 3=fill`), proven inside `[origin, origin + container]`.
    pub static fun alignedCrossOffset(origin: i64, container: i64, childSize: i64, mode: u32) -> i64
    spec {
        effects no_alloc, no_recursion
        requires origin >= 0 && origin <= 1_000_000 && container >= 0 && container <= 1_000_000 && childSize >= 0 && childSize <= container && mode <= 3
        ensures result >= 0 && result >= origin && result <= origin + container && result <= 2_000_000
    } {
        let gap: i64 = container - childSize
        if mode == 1 {
            return origin + (gap / 2)
        }
        if mode == 2 {
            return origin + gap
        }
        origin
    }

    /// Advances a stack layout cursor monotonically by `childExtent + spacing` (overflow-free).
    pub static fun nextStackCursor(cursor: i64, childExtent: i64, spacing: i64) -> i64
    spec {
        effects no_alloc, no_recursion
        requires cursor >= 0 && cursor <= 1_000_000 && childExtent >= 0 && childExtent <= 100_000 && spacing >= 0 && spacing <= 10_000
        ensures result >= 0 && result >= cursor && result <= 1_110_000
    } {
        cursor + childExtent + spacing
    }

    /// Clamps a layout recursion/traversal depth strictly to `[0, maxDepth]` (`maxDepth <= 256`).
    pub static fun clampTreeDepth(depth: u32, maxDepth: u32) -> u32
    spec {
        effects no_alloc, no_recursion
        requires maxDepth >= 1 && maxDepth <= 256
        ensures result <= maxDepth
    } {
        depth > maxDepth ? maxDepth : depth
    }

    /// Places `childHeights[0..count)` vertically inside `bounds` (`-1.0` fail-closed on `count > maxChildren` or short spans).
    pub static fun placeVStack(
        bounds: Rect,
        spacing: f32,
        alignment: Alignment,
        _ childWidths: Span<f32>,
        _ childHeights: Span<f32>,
        count: usize,
        outX: inout Span<f32>,
        outY: inout Span<f32>,
        outWidth: inout Span<f32>,
        outHeight: inout Span<f32>
    ) -> f32
    spec { effects no_alloc, no_recursion } {
        if !StackLayout.fitsBounds(count: count, childWidths, childHeights, outX, outY, outWidth, outHeight) {
            return -1.0
        }
        let gap: f32 = FloatMath.max(FloatMath.sanitize(spacing, fallback: 0.0), 0.0)
        var cursorY: f32 = bounds.y
        for index in 0..count {
            let cw: f32 = StackLayout.crossExtent(container: bounds.width, childSize: childWidths[index], alignment: alignment)
            let ch: f32 = FloatMath.max(FloatMath.sanitize(childHeights[index], fallback: 0.0), 0.0)
            outX[index] = StackLayout.alignCross(origin: bounds.x, container: bounds.width, childSize: cw, alignment: alignment)
            outY[index] = cursorY
            outWidth[index] = cw
            outHeight[index] = ch
            cursorY = cursorY + ch + (index + 1 < count ? gap : 0.0)
        }
        cursorY - bounds.y
    }

    /// Places `childWidths[0..count)` horizontally inside `bounds` (`-1.0` fail-closed on `count > maxChildren` or short spans).
    pub static fun placeHStack(
        bounds: Rect,
        spacing: f32,
        alignment: Alignment,
        _ childWidths: Span<f32>,
        _ childHeights: Span<f32>,
        count: usize,
        outX: inout Span<f32>,
        outY: inout Span<f32>,
        outWidth: inout Span<f32>,
        outHeight: inout Span<f32>
    ) -> f32
    spec { effects no_alloc, no_recursion } {
        if !StackLayout.fitsBounds(count: count, childWidths, childHeights, outX, outY, outWidth, outHeight) {
            return -1.0
        }
        let gap: f32 = FloatMath.max(FloatMath.sanitize(spacing, fallback: 0.0), 0.0)
        var cursorX: f32 = bounds.x
        for index in 0..count {
            let cw: f32 = FloatMath.max(FloatMath.sanitize(childWidths[index], fallback: 0.0), 0.0)
            let ch: f32 = StackLayout.crossExtent(container: bounds.height, childSize: childHeights[index], alignment: alignment)
            outX[index] = cursorX
            outY[index] = StackLayout.alignCross(origin: bounds.y, container: bounds.height, childSize: ch, alignment: alignment)
            outWidth[index] = cw
            outHeight[index] = ch
            cursorX = cursorX + cw + (index + 1 < count ? gap : 0.0)
        }
        cursorX - bounds.x
    }
}

suite "al.std.ui.core.layout single-pass VStack and HStack placement" {
    test "places centered VStack, trailing HStack, lifts 256-child cap, and fails closed on overflow" {
        var widths = Span<f32>(stack: 3)
        var heights = Span<f32>(stack: 3)
        var outX = Span<f32>(stack: 3)
        var outY = Span<f32>(stack: 3)
        var outWidth = Span<f32>(stack: 3)
        var outHeight = Span<f32>(stack: 3)
        widths[0] = 100.0
        widths[1] = 200.0
        widths[2] = 50.0
        heights[0] = 20.0
        heights[1] = 30.0
        heights[2] = 40.0
        let totalHeight: f32 = StackLayout.placeVStack(
            bounds: Rect(x: 10.0, y: 20.0, width: 300.0, height: 200.0),
            spacing: 8.0,
            alignment: .center,
            widths,
            heights,
            count: 3,
            &outX,
            &outY,
            &outWidth,
            &outHeight
        )
        expect(totalHeight == 106.0 && outX[0] == 110.0 && outY[0] == 20.0 && outX[1] == 60.0 && outY[1] == 48.0 && outY[2] == 86.0)
        let totalWidth: f32 = StackLayout.placeHStack(
            bounds: Rect(x: 0.0, y: 0.0, width: 500.0, height: 100.0),
            spacing: 10.0,
            alignment: .trailing,
            widths,
            heights,
            count: 3,
            &outX,
            &outY,
            &outWidth,
            &outHeight
        )
        let insetProp: ProposedSize = ProposedSize(width: 100.0, height: 60.0).inset(dx: 10.0, dy: 50.0)
        expect(totalWidth == 370.0 && outX[0] == 0.0 && outY[0] == 80.0 && outX[1] == 110.0 && outY[2] == 60.0)
        expect(insetProp.width == 80.0 && insetProp.height == 0.0 && insetProp.isEmpty)

        // Verify > 256 children (300) place completely without silent truncation AND overflow fails closed (-1.0)
        var w300 = Span<f32>(stack: 300)
        var h300 = Span<f32>(stack: 300)
        var x300 = Span<f32>(stack: 300)
        var y300 = Span<f32>(stack: 300)
        var ow300 = Span<f32>(stack: 300)
        var oh300 = Span<f32>(stack: 300)
        for i in 0..300 {
            w300[i] = 40.0
            h300[i] = 10.0
        }
        let hTot: f32 = StackLayout.placeVStack(
            bounds: Rect(x: 0.0, y: 0.0, width: 100.0, height: 5000.0),
            spacing: 0.0, alignment: .leading, w300, h300, count: 300, &x300, &y300, &ow300, &oh300
        )
        let overflow: f32 = StackLayout.placeVStack(
            bounds: Rect(x: 0.0, y: 0.0, width: 100.0, height: 5000.0),
            spacing: 0.0, alignment: .leading, w300, h300, count: StackLayout.maxChildren + 1, &x300, &y300, &ow300, &oh300
        )
        expect(hTot == 3000.0 && y300[299] == 2990.0 && overflow == -1.0)
    }
}
