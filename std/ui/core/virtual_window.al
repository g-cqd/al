/// O(1) formally verified virtualized list window arithmetic (`al.std.ui.core.virtual_window`).
///
/// Maps any scroll offset over up to 1,000,000,000 uniform-extent rows into a bounded visible
/// half-open range `[first, end)` with configurable overscan, power-of-two pool slot recycling,
/// and overflow-safe scroll clamping — keeping live UI nodes strictly `O(viewport)`.
///
/// ```al
/// let r: VisibleRange = VirtualWindow.visibleRangePoints(scrollOffset: 440.0, viewportHeight: 800.0, rowHeight: 44.0, itemCount: 1_000, overscan: 2)
/// r.first == 8 && r.end > r.first
/// ```
proven mod al.std.ui.core.virtual_window

use al.std.core.ops
use al.std.core.protocols
use al.std.math.float_math
use al.std.text.string
use al.std.text.text_stream
use al.std.ui.core.reconcile

/// Bounded half-open range `[first, end)` of materialized virtual list rows (`first <= end`).
/// `Equatable` and `Hashable` are compiler-synthesized directly from the protocol conformance.
pub struct VisibleRange: Equatable, Hashable, TextOutputStreamable, Sendable {
    /// First materialized row index (inclusive).
    pub let first: u32
    /// One past the last materialized row index (exclusive).
    pub let end: u32

    /// Canonical empty range `[0, 0)` supporting `.empty` dot-shorthand.
    pub static let empty: VisibleRange = VisibleRange(first: 0, end: 0)

    /// Constructs a valid `VisibleRange`, clamping `first` to `<= end`.
    pub init(first: u32, end: u32)
    spec {
        effects no_alloc, no_recursion
        ensures result.first <= result.end && result.end == end
    } {
        VisibleRange(first: first > end ? end : first, end: end)
    }

    /// Constructs a valid `VisibleRange`, clamping `first` to `<= end`.
    pub static fun make(first: u32, end: u32) -> VisibleRange
    spec {
        effects no_alloc, no_recursion
        ensures result.first <= result.end && result.end == end
    } {
        VisibleRange(first: first, end: end)
    }

    /// Number of materialized rows in `[first, end)`.
    pub var count: u32 { self.end >= self.first ? (self.end -% self.first) : 0 }

    /// `true` iff zero rows are visible.
    pub var isEmpty: bool { self.first == self.end }

    /// Returns `true` when `row` lies within `[first, end)`.
    pub fun contains(_ row: u32) -> bool
    spec {
        effects no_alloc, no_recursion
        ensures result == (row >= self.first && row < self.end)
    } {
        row >= self.first && row < self.end
    }

    /// `TextOutputStreamable`: streams `"VisibleRange(<first>..<end>, count=<c>)"` (`0` allocs on `TextSpanSink`).
    pub fun write(to out: inout some TextOutputStream) -> bool {
        TextStreamFmt.writeText(to: &out, b"VisibleRange(")
            && TextStreamFmt.writeU64(to: &out, self.first as u64)
            && TextStreamFmt.writeText(to: &out, b"..")
            && TextStreamFmt.writeU64(to: &out, self.end as u64)
            && TextStreamFmt.writeText(to: &out, b", count=")
            && TextStreamFmt.writeU64(to: &out, self.count as u64)
            && TextStreamFmt.writeByte(to: &out, ')')
    }

    /// Formats this visible row range into an owned `String`.
    pub fun toString() -> String {
        var s = String(capacity: 48)
        _ = self.write(to: &s)
        s
    }
}

/// O(1) virtualized viewport window arithmetic (`proven`, `no_alloc`, `no_recursion`).
pub struct VirtualWindow: Sendable {
    /// Computes the visible + overscanned row range `[first, end)` intersecting `[scrollOffset, scrollOffset + viewportHeight)`.
    /// All extents use identical caller units (e.g. `26.6` fixed-point pixels or integer points).
    pub static fun visibleRange(
        scrollOffset: i32,
        viewportHeight: i32,
        rowHeight: i32,
        itemCount: u32,
        overscan: u32
    ) -> VisibleRange
    spec {
        effects no_alloc, no_recursion
        requires rowHeight > 0 && rowHeight <= 67_108_864 && viewportHeight >= 0 && viewportHeight <= 67_108_864
        requires scrollOffset >= 0 && itemCount <= 1_000_000_000 && overscan <= 64
        ensures result.first <= result.end && result.end <= itemCount
    } {
        if itemCount == 0 || viewportHeight == 0 {
            return VisibleRange.make(first: 0, end: 0)
        }
        let firstVis = (scrollOffset / rowHeight) as u32
        let vis = ((viewportHeight + rowHeight - 1) / rowHeight) as u32
        let f0: u32 = firstVis > overscan ? firstVis - overscan : 0
        let e0: u64 = (firstVis as u64) + (vis as u64) + (overscan as u64)
        let e: u32 = e0 > (itemCount as u64) ? itemCount : (e0 as u32)
        VisibleRange.make(first: f0, end: e)
    }

    /// Floating-point points convenience wrapper (NaN/negative hardened, `64` subpixel units per point).
    pub static fun visibleRangePoints(
        scrollOffset: f32,
        viewportHeight: f32,
        rowHeight: f32,
        itemCount: u32,
        overscan: u32
    ) -> VisibleRange
    spec {
        effects no_alloc, no_recursion
        requires itemCount <= 1_000_000_000 && overscan <= 64
        ensures result.first <= result.end && result.end <= itemCount
    } {
        let safeRow: f32 = FloatMath.clamp(FloatMath.sanitize(rowHeight, fallback: 1.0), lower: 1.0, upper: 1_000_000.0)
        let safeVp: f32 = FloatMath.clamp(FloatMath.sanitize(viewportHeight, fallback: 0.0), lower: 0.0, upper: 1_000_000.0)
        let safeOff: f32 = FloatMath.clamp(FloatMath.sanitize(scrollOffset, fallback: 0.0), lower: 0.0, upper: 30_000_000.0)
        let rowQ = FloatMath.roundToInt32(safeRow * 64.0)
        let vpQ = FloatMath.roundToInt32(safeVp * 64.0)
        let offQ = FloatMath.roundToInt32(safeOff * 64.0)
        let clampedRow: i32 = rowQ < 1 ? 1 : (rowQ > 67_108_864 ? 67_108_864 : rowQ)
        let clampedVp: i32 = vpQ < 0 ? 0 : (vpQ > 67_108_864 ? 67_108_864 : vpQ)
        let clampedOff: i32 = offQ < 0 ? 0 : offQ
        VirtualWindow.visibleRange(
            scrollOffset: clampedOff,
            viewportHeight: clampedVp,
            rowHeight: clampedRow,
            itemCount: itemCount,
            overscan: overscan
        )
    }

    /// Maps `row` into a recycled power-of-two pool slot (`row & (poolSize - 1)`), proven strictly `< poolSize`.
    pub static fun poolSlot(row: u32, poolSize: u32) -> u32
    spec {
        effects no_alloc, no_recursion
        requires poolSize > 0 && (poolSize & (poolSize - 1)) == 0
        ensures result < poolSize
    } {
        row & (poolSize - 1)
    }

    /// Computes the maximum valid scroll offset `max(itemCount * rowHeight - viewportHeight, 0)`,
    /// evaluated in 64-bit arithmetic and saturated to `[0, 2_000_000_000]`.
    pub static fun maxScrollOffset(itemCount: u32, rowHeight: i32, viewportHeight: i32) -> i32
    spec {
        effects no_alloc, no_recursion
        requires rowHeight > 0 && viewportHeight >= 0
        ensures result >= 0 && result <= 2_000_000_000
    } {
        let content: i64 = (itemCount as i64) *% (rowHeight as i64)
        let diff: i64 = content -% (viewportHeight as i64)
        diff <= 0 ? 0 : (diff > 2_000_000_000 ? 2_000_000_000 : (diff as i32))
    }

    /// Computes a clamped scroll offset that aligns `row` to the leading edge of the viewport.
    pub static fun scrollOffsetForRow(row: u32, rowHeight: i32, viewportHeight: i32, itemCount: u32) -> i32
    spec {
        effects no_alloc, no_recursion
        requires rowHeight > 0 && viewportHeight >= 0
        ensures result >= 0 && result <= 2_000_000_000
    } {
        let maxOff: i32 = VirtualWindow.maxScrollOffset(itemCount: itemCount, rowHeight: rowHeight, viewportHeight: viewportHeight)
        let target: i64 = (row as i64) *% (rowHeight as i64)
        if target <= 0 {
            return 0
        }
        if target > (maxOff as i64) {
            return maxOff
        }
        target as i32
    }

    /// Clamps a candidate leading row index `first` to never exceed `end` (`result <= end`).
    pub static fun clampWindowFirst(first: u32, end: u32) -> u32
    spec {
        effects no_alloc, no_recursion
        requires end <= 1_000_000_000
        ensures result <= end
    } {
        first > end ? end : first
    }

    /// Clamps a candidate exclusive end index `rawEnd` to `[0, itemCount]` (`itemCount == 0 ==> result == 0`).
    pub static fun clampWindowEnd(rawEnd: u32, itemCount: u32) -> u32
    spec {
        effects no_alloc, no_recursion
        requires itemCount <= 1_000_000_000
        ensures result <= itemCount && result <= 1_000_000_000 && (itemCount == 0 ==> result == 0)
    } {
        if itemCount == 0 {
            return 0
        }
        rawEnd > itemCount ? itemCount : rawEnd
    }

    /// Computes exact visible row count `end - first` for a valid half-open range `[first, end)`.
    pub static fun exactVisibleCount(first: u32, end: u32) -> u32
    spec {
        effects no_alloc, no_recursion
        requires first <= end && end <= 1_000_000_000
        ensures result == end - first && result <= end && result <= 1_000_000_000 && (first == end ==> result == 0)
    } {
        if first == end {
            return 0
        }
        end - first
    }

    /// Computes the capped visible row count `min(end - first, maxRows)` (`<= maxRows`, `<= itemCount`, `0` when empty).
    pub static fun visibleCountCapped(first: u32, end: u32, itemCount: u32, maxRows: u32) -> u32
    spec {
        effects no_alloc, no_recursion
        requires first <= end && end <= itemCount && itemCount <= 1_000_000_000 && maxRows <= 1_000_000_000
        ensures result <= maxRows && result <= itemCount && result <= 1_000_000_000 && (itemCount == 0 ==> result == 0)
    } {
        if itemCount == 0 {
            return 0
        }
        let span: u32 = end - first
        span > maxRows ? maxRows : span
    }

    /// Computes the overscanned first visible row index strictly within `[0, itemCount]` (`0` when `itemCount == 0`).
    pub static fun firstVisibleRow(scrollOffset: i32, rowHeight: i32, itemCount: u32, overscan: u32) -> u32
    spec {
        effects no_alloc, no_recursion
        requires scrollOffset >= 0 && scrollOffset <= 1_000_000_000 && rowHeight >= 1 && rowHeight <= 65_536
        requires itemCount <= 1_000_000_000 && overscan <= 64
        ensures result <= itemCount && result <= 1_000_000_000 && (itemCount == 0 ==> result == 0)
    } {
        if itemCount == 0 {
            return 0
        }
        let firstVis = (scrollOffset / rowHeight) as u32
        let f0: u32 = firstVis > overscan ? firstVis - overscan : 0
        f0 > itemCount ? itemCount : f0
    }

    /// Computes the overscanned exclusive end row index satisfying `firstVis <= result <= itemCount`.
    pub static fun endVisibleRow(firstVis: u32, visRows: u32, itemCount: u32, overscan: u32) -> u32
    spec {
        effects no_alloc, no_recursion
        requires firstVis <= itemCount && itemCount <= 1_000_000_000 && visRows <= 4096 && overscan <= 64
        ensures result >= firstVis && result <= itemCount && result <= 1_000_000_000 && (itemCount == 0 ==> result == 0)
    } {
        if itemCount == 0 {
            return 0
        }
        let sum: u32 = firstVis + visRows + overscan
        sum > itemCount ? itemCount : sum
    }

    /// Computes bounded non-negative `maxScrollOffset` (`itemCount == 0 ==> result == 0`).
    pub static fun maxScrollBounded(itemCount: u32, rowHeight: i32, viewportHeight: i32) -> i32
    spec {
        effects no_alloc, no_recursion
        requires itemCount <= 1_000_000 && rowHeight >= 1 && rowHeight <= 1024 && viewportHeight >= 0 && viewportHeight <= 65_536
        ensures result >= 0 && result <= 1_024_000_000 && (itemCount == 0 ==> result == 0)
    } {
        if itemCount == 0 {
            return 0
        }
        let content: i32 = (itemCount as i32) * rowHeight
        content <= viewportHeight ? 0 : (content - viewportHeight)
    }
}

suite "al.std.ui.core.virtual_window — O(1) Virtualization & 100k-Row KeyedReconciler Proof" {
    test "computes bounded overscanned ranges, pool slots, max scroll & NaN-hardened point ranges" {
        let mid: VisibleRange = VirtualWindow.visibleRange(
            scrollOffset: 64 * 44 * 1000, viewportHeight: 64 * 800, rowHeight: 64 * 44, itemCount: 100_000, overscan: 2
        )
        let tail: VisibleRange = VirtualWindow.visibleRange(
            scrollOffset: 64 * 44 * 99_990, viewportHeight: 64 * 800, rowHeight: 64 * 44, itemCount: 100_000, overscan: 2
        )
        let empty: VisibleRange = VirtualWindow.visibleRange(
            scrollOffset: 0, viewportHeight: 800, rowHeight: 44, itemCount: 0, overscan: 2
        )
        let pts: VisibleRange = VirtualWindow.visibleRangePoints(
            scrollOffset: 440.0, viewportHeight: 800.0, rowHeight: 44.0, itemCount: 1_000, overscan: 2
        )
        expect(mid.first == 998 && mid.end == 1021 && mid.count == 23 && mid.contains(1000) && !mid.contains(1021))
        expect(tail.first == 99_988 && tail.end == 100_000 && empty.isEmpty)
        expect(pts.first == 8 && pts.end == 31 && pts.count == 23)
        expect(VirtualWindow.poolSlot(row: 1021, poolSize: 32) == 29)
        expect(VirtualWindow.maxScrollOffset(itemCount: 100_000, rowHeight: 44, viewportHeight: 800) == 4_399_200)
        expect(VirtualWindow.scrollOffsetForRow(row: 500, rowHeight: 44, viewportHeight: 800, itemCount: 100_000) == 22_000)
        expect(VirtualWindow.scrollOffsetForRow(row: 99_999, rowHeight: 44, viewportHeight: 800, itemCount: 100_000) == 4_399_200)
    }

    test "scrolling 100,000 rows keeps live window O(viewport) and 1-row step performs 0 moves" {
        var prevKeys = Span<u64>(stack: 64)
        var curKeys = Span<u64>(stack: 64)
        var ops = Span<ReconcileOp>(stack: 64)
        var opCount = Span<usize>(stack: 1)
        var prevLen: usize = 0
        var maxLive: u32 = 0
        var totalStepMoves: u32 = 0

        // 1. Fast jump across 200 positions of a 100,000-row list
        for step in 0..200 {
            let w: VisibleRange = VirtualWindow.visibleRange(
                scrollOffset: (step as i32) * 44 * 497, viewportHeight: 800, rowHeight: 44, itemCount: 100_000, overscan: 2
            )
            if w.count > maxLive {
                maxLive = w.count
            }
        }
        expect(maxLive <= 23)

        // 2. Smooth 1-row incremental scroll over 30 frames: MUST perform 0 moves per frame
        for row in 100..130 {
            let w: VisibleRange = VirtualWindow.visibleRange(
                scrollOffset: (row as i32) * 44, viewportHeight: 800, rowHeight: 44, itemCount: 100_000, overscan: 2
            )
            let n = w.count as usize
            for i in 0..n {
                curKeys[i] = (w.first +% (i as u32)) as u64
            }
            if prevLen > 0 {
                let st: ReconcileStats = KeyedReconciler.diff(prevKeys, oldCount: prevLen, curKeys, newCount: n, &ops, &opCount)
                totalStepMoves +%= st.moved
                expect(!st.truncated && st.moved == 0 && st.inserted == 1 && st.removed == 1)
            }
            for i in 0..n {
                prevKeys[i] = curKeys[i]
            }
            prevLen = n
        }
        expect(totalStepMoves == 0)
    }
}
