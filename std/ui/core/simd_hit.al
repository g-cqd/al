/// Data-oriented 4-wide `Simd4<f32>` SoA UI hit-testing and vectorized dirty-rect union
/// (`al.std.ui.core.simd_hit`) — primary type `SimdHitTest`.
///
/// ```al
/// let xs: Span<f32> = [0.0, 10.0, 10.0, 50.0]
/// let ys: Span<f32> = [0.0, 10.0, 10.0, 50.0]
/// let ws: Span<f32> = [100.0, 20.0, 20.0, 10.0]
/// let hs: Span<f32> = [100.0, 20.0, 20.0, 10.0]
/// let flags: Span<u32> = [1, 1, 0, 1]
/// SimdHitTest.hitTestTopmost(px: 15.0, py: 15.0, xs, ys, ws, hs, flags, count: 4) == 1
/// ```
proven mod al.std.ui.core.simd_hit

use al.std.intrinsics.simd

/// 4-wide `Simd4<f32>` SoA UI hit-testing and dirty-rectangle bounding-box union.
pub struct SimdHitTest: Sendable {
    /// Interactive flag bit (`flags[i] & flagInteractive != 0`); clear bit = pointer passthrough.
    pub static let flagInteractive: u32 = 1

    /// Maximum supported SoA node count per single call (`1_048_576`).
    pub static let maxNodes: usize = 1_048_576

    /// Exact scalar half-open `[x, x + w) x [y, y + h)` interactive hit test for node `idx`.
    private static fun nodeHits(
        px: f32, py: f32,
        _ xs: Span<f32>, _ ys: Span<f32>, _ ws: Span<f32>, _ hs: Span<f32>, _ flags: Span<u32>,
        idx: usize
    ) -> bool spec { effects no_alloc, no_recursion } {
        if (flags[idx] & 1) == 0 { return false }
        let x: f32 = xs[idx]
        let y: f32 = ys[idx]
        px >= x && px < x + ws[idx] && py >= y && py < y + hs[idx]
    }

    /// Scans `[lo, hi)` (packed as `(lo << 32) | hi`) in reverse Z-order; returns topmost index or `-1`.
    private static fun scanPackedReverse(
        px: f32, py: f32,
        _ xs: Span<f32>, _ ys: Span<f32>, _ ws: Span<f32>, _ hs: Span<f32>, _ flags: Span<u32>,
        bounds: u64
    ) -> i32 spec { effects no_alloc, no_recursion; ensures result >= -1 } {
        let lo = (bounds >> 32) as usize
        let hi = (bounds & 0xFFFF_FFFF) as usize
        if hi <= lo || hi > xs.count || hi > ys.count || hi > ws.count || hi > hs.count || hi > flags.count {
            return -1
        }
        var i: usize = hi
        while i > lo invariant i >= lo && i <= hi limit i - lo {
            i -= 1
            if SimdHitTest.nodeHits(px: px, py: py, xs, ys, ws, hs, flags, idx: i) { return i as i32 }
        }
        -1
    }

    /// Portable scalar reverse Z-order hit-test reference (`100%` bit-exact oracle for `hitTestTopmost`).
    pub static fun hitTestTopmostScalar(
        px: f32, py: f32,
        _ xs: Span<f32>, _ ys: Span<f32>, _ ws: Span<f32>, _ hs: Span<f32>, _ flags: Span<u32>,
        count: usize
    ) -> i32
    spec {
        effects no_alloc, no_recursion
        requires count <= xs.count && count <= ys.count && count <= ws.count && count <= hs.count && count <= flags.count && count <= 1_048_576
        ensures result >= -1
    } {
        if count == 0 || px != px || py != py { return -1 }
        var i: usize = count
        while i > 0 invariant i <= count limit i {
            i -= 1
            if SimdHitTest.nodeHits(px: px, py: py, xs, ys, ws, hs, flags, idx: i) { return i as i32 }
        }
        -1
    }

    /// Branchless 4-lane minimum (`min > 0.0` is `false` on any `<= 0.0` or `NaN` lane -> zero false negatives).
    private static fun minLane4(_ v: Simd4<f32>) -> f32 spec { effects no_alloc, no_recursion } {
        let a: f32 = v.lane(0) < v.lane(1) ? v.lane(0) : v.lane(1)
        let b: f32 = v.lane(2) < v.lane(3) ? v.lane(2) : v.lane(3)
        a < b ? a : b
    }

    /// Branchless 4-lane maximum for finite lanes.
    private static fun maxLane4(_ v: Simd4<f32>) -> f32 spec { effects no_alloc, no_recursion } {
        let a: f32 = v.lane(0) > v.lane(1) ? v.lane(0) : v.lane(1)
        let b: f32 = v.lane(2) > v.lane(3) ? v.lane(2) : v.lane(3)
        a > b ? a : b
    }

    /// 4-lane 1D interval outside distance `max(lo - p, p - (lo + len))` (strictly `<= 0.0` on hit).
    private static fun axisDist4(vp: Simd4<f32>, _ lo: Span<f32>, _ len: Span<f32>, base: usize) -> Simd4<f32>
    spec { effects no_alloc, no_recursion } {
        let v0: Simd4<f32> = Simd4<f32>.load(lo, at: base)
        let v1: Simd4<f32> = v0 + Simd4<f32>.load(len, at: base)
        (v0 - vp).max(vp - v1)
    }

    /// Refines a 4-node candidate chunk in reverse Z-order after Y-axis SIMD and passthrough filtering.
    private static fun refineChunk4(
        px: f32, py: f32,
        _ xs: Span<f32>, _ ys: Span<f32>, _ ws: Span<f32>, _ hs: Span<f32>, _ flags: Span<u32>,
        base: usize
    ) -> i32 spec { effects no_alloc, no_recursion; ensures result >= -1 } {
        let dy: Simd4<f32> = SimdHitTest.axisDist4(vp: Simd4<f32>.splat(py), ys, hs, base: base)
        if SimdHitTest.minLane4(dy) > 0.0 { return -1 }
        if Simd4<u32>.load(flags, at: base).and(Simd4<u32>.splat(1)).asSimd16().allZero() { return -1 }
        var k: usize = 4
        while k > 0 invariant k <= 4 limit k {
            k -= 1
            if SimdHitTest.nodeHits(px: px, py: py, xs, ys, ws, hs, flags, idx: base + k) {
                return (base + k) as i32
            }
        }
        -1
    }

    /// Refines a 16-node X-overlapping block in reverse Z-order across its 4 SIMD chunks.
    private static fun refineBlock16(
        px: f32, py: f32,
        _ xs: Span<f32>, _ ys: Span<f32>, _ ws: Span<f32>, _ hs: Span<f32>, _ flags: Span<u32>,
        base: usize
    ) -> i32 spec { effects no_alloc, no_recursion; ensures result >= -1 } {
        let vpy: Simd4<f32> = Simd4<f32>.splat(py)
        let dy3: Simd4<f32> = SimdHitTest.axisDist4(vp: vpy, ys, hs, base: base + 12)
        let dy2: Simd4<f32> = SimdHitTest.axisDist4(vp: vpy, ys, hs, base: base + 8)
        let dy1: Simd4<f32> = SimdHitTest.axisDist4(vp: vpy, ys, hs, base: base + 4)
        let dy0: Simd4<f32> = SimdHitTest.axisDist4(vp: vpy, ys, hs, base: base)
        if SimdHitTest.minLane4(dy3.min(dy2).min(dy1).min(dy0)) > 0.0 { return -1 }
        var c: usize = 4
        while c > 0 invariant c <= 4 limit c {
            c -= 1
            let hit: i32 = SimdHitTest.refineChunk4(px: px, py: py, xs, ys, ws, hs, flags, base: base + c * 4)
            if hit >= 0 { return hit }
        }
        -1
    }

    /// Single-proxy `@target(simd)` reverse Z-order 4-wide `Simd4<f32>` SoA hit test (`-1` if none).
    pub @target(simd) static fun hitTestTopmost(
        px: f32, py: f32,
        _ xs: Span<f32>, _ ys: Span<f32>, _ ws: Span<f32>, _ hs: Span<f32>, _ flags: Span<u32>,
        count: usize
    ) -> i32
    spec {
        effects no_alloc, no_recursion
        requires count <= xs.count && count <= ys.count && count <= ws.count && count <= hs.count && count <= flags.count && count <= 1_048_576
        ensures result >= -1
    } {
        if count == 0 || px != px || py != py { return -1 }
        let aligned4: usize = count & (~(3 as usize))
        let tailBounds: u64 = ((aligned4 as u64) << 32) | (count as u64)
        let tailHit: i32 = SimdHitTest.scanPackedReverse(px: px, py: py, xs, ys, ws, hs, flags, bounds: tailBounds)
        if tailHit >= 0 { return tailHit }
        let vpx: Simd4<f32> = Simd4<f32>.splat(px)
        var i: usize = aligned4
        while i >= 16 invariant i <= aligned4 limit i {
            let base: usize = i - 16
            let dx3: Simd4<f32> = SimdHitTest.axisDist4(vp: vpx, xs, ws, base: base + 12)
            let dx2: Simd4<f32> = SimdHitTest.axisDist4(vp: vpx, xs, ws, base: base + 8)
            let dx1: Simd4<f32> = SimdHitTest.axisDist4(vp: vpx, xs, ws, base: base + 4)
            let dx0: Simd4<f32> = SimdHitTest.axisDist4(vp: vpx, xs, ws, base: base)
            if !(SimdHitTest.minLane4(dx3.min(dx2).min(dx1).min(dx0)) > 0.0) {
                let hit: i32 = SimdHitTest.refineBlock16(px: px, py: py, xs, ys, ws, hs, flags, base: base)
                if hit >= 0 { return hit }
            }
            i = base
        }
        while i >= 4 invariant i <= aligned4 limit i {
            let base: usize = i - 4
            if !(SimdHitTest.minLane4(SimdHitTest.axisDist4(vp: vpx, xs, ws, base: base)) > 0.0) {
                let hit: i32 = SimdHitTest.refineChunk4(px: px, py: py, xs, ys, ws, hs, flags, base: base)
                if hit >= 0 { return hit }
            }
            i = base
        }
        -1
    }

    /// Single-proxy `@target(scalar)` fallback for `hitTestTopmost`.
    pub @target(scalar) static fun hitTestTopmost(
        px: f32, py: f32,
        _ xs: Span<f32>, _ ys: Span<f32>, _ ws: Span<f32>, _ hs: Span<f32>, _ flags: Span<u32>,
        count: usize
    ) -> i32
    spec {
        effects no_alloc, no_recursion
        requires count <= xs.count && count <= ys.count && count <= ws.count && count <= hs.count && count <= flags.count && count <= 1_048_576
        ensures result >= -1
    } {
        SimdHitTest.hitTestTopmostScalar(px: px, py: py, xs, ys, ws, hs, flags, count: count)
    }

    /// Merges one finite non-empty node `(w > 0 && h > 0)` into `acc[0..5]` (`minX, minY, maxX, maxY, hasAny`).
    private static fun mergeScalarNode(
        _ xs: Span<f32>, _ ys: Span<f32>, _ ws: Span<f32>, _ hs: Span<f32>, idx: usize, acc: inout Span<f32>
    ) spec { effects no_alloc, no_recursion } {
        let x: f32 = xs[idx]
        let y: f32 = ys[idx]
        let w: f32 = ws[idx]
        let h: f32 = hs[idx]
        let x2: f32 = x + w
        let y2: f32 = y + h
        if !(w > 0.0 && h > 0.0 && (x - x) == 0.0 && (y - y) == 0.0 && (x2 - x2) == 0.0 && (y2 - y2) == 0.0) { return }
        if acc[4] == 0.0 {
            acc[0] = x
            acc[1] = y
            acc[2] = x2
            acc[3] = y2
            acc[4] = 1.0
            return
        }
        if x < acc[0] { acc[0] = x }
        if y < acc[1] { acc[1] = y }
        if x2 > acc[2] { acc[2] = x2 }
        if y2 > acc[3] { acc[3] = y2 }
    }

    /// Writes `(minX, minY, maxX - minX, maxY - minY)` (or zeroes) into `outRect[0..4]`.
    private static fun finalizeDirtyRect(_ acc: Span<f32>, outRect: inout Span<f32>) -> bool
    spec { effects no_alloc, no_recursion } {
        if acc[4] == 0.0 {
            outRect[0] = 0.0
            outRect[1] = 0.0
            outRect[2] = 0.0
            outRect[3] = 0.0
            return false
        }
        outRect[0] = acc[0]
        outRect[1] = acc[1]
        outRect[2] = acc[2] - acc[0]
        outRect[3] = acc[3] - acc[1]
        true
    }

    /// Portable scalar bounding-box union of all dirty nodes (`dirtyBits` 64-bit bitset).
    pub static fun unionDirtyRectsScalar(
        _ xs: Span<f32>, _ ys: Span<f32>, _ ws: Span<f32>, _ hs: Span<f32>, _ dirtyBits: Span<u64>,
        count: usize, outRect: inout Span<f32>
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        requires count <= xs.count && count <= ys.count && count <= ws.count && count <= hs.count && outRect.count >= 4 && count <= 1_048_576 && ((count + 63) / 64) <= dirtyBits.count
    } {
        var acc = Span<f32>(stack: 5)
        acc[4] = 0.0
        let words: usize = (count + 63) / 64
        for w in 0..words {
            var bits: u64 = dirtyBits[w]
            if bits == 0 { continue }
            let wordBase: usize = w * 64
            while bits != 0 limit 64 {
                let b = Bits.trailingZeros64(bits) as usize
                bits &= bits -% 1
                if wordBase + b < count { SimdHitTest.mergeScalarNode(xs, ys, ws, hs, idx: wordBase + b, &acc) }
            }
        }
        SimdHitTest.finalizeDirtyRect(acc, &outRect)
    }

    /// Returns `true` iff all 4 lanes of a chunk are finite non-empty rectangles.
    private static fun isFiniteChunk4(
        _ vx: Simd4<f32>, _ vy: Simd4<f32>, _ vw: Simd4<f32>, _ vh: Simd4<f32>, _ vx2: Simd4<f32>, _ vy2: Simd4<f32>
    ) -> bool spec { effects no_alloc, no_recursion } {
        if !(SimdHitTest.minLane4(vw.min(vh)) > 0.0) { return false }
        let z: Simd4<f32> = (vx - vx) + (vy - vy) + (vx2 - vx2) + (vy2 - vy2)
        z.lane(0) == 0.0 && z.lane(1) == 0.0 && z.lane(2) == 0.0 && z.lane(3) == 0.0
    }

    /// Merges a 4-wide dirty chunk into `acc[0..5]` using `Simd4<f32>.min`/`max` when full & finite.
    private static fun mergeDirtyNibble(
        _ xs: Span<f32>, _ ys: Span<f32>, _ ws: Span<f32>, _ hs: Span<f32>,
        packedMaskBase: u64, count: usize, acc: inout Span<f32>
    ) spec { effects no_alloc, no_recursion } {
        let mask: u64 = packedMaskBase & 0xF
        let base = (packedMaskBase >> 4) as usize
        if mask == 0xF && base <= 1_048_572 && base + 4 <= count {
            let vx: Simd4<f32> = Simd4<f32>.load(xs, at: base)
            let vy: Simd4<f32> = Simd4<f32>.load(ys, at: base)
            let vw: Simd4<f32> = Simd4<f32>.load(ws, at: base)
            let vh: Simd4<f32> = Simd4<f32>.load(hs, at: base)
            let vx2: Simd4<f32> = vx + vw
            let vy2: Simd4<f32> = vy + vh
            if SimdHitTest.isFiniteChunk4(vx, vy, vw, vh, vx2, vy2) {
                let cMinX: Simd4<f32> = acc[4] != 0.0 ? vx.min(Simd4<f32>.splat(acc[0])) : vx
                let cMinY: Simd4<f32> = acc[4] != 0.0 ? vy.min(Simd4<f32>.splat(acc[1])) : vy
                let cMaxX: Simd4<f32> = acc[4] != 0.0 ? vx2.max(Simd4<f32>.splat(acc[2])) : vx2
                let cMaxY: Simd4<f32> = acc[4] != 0.0 ? vy2.max(Simd4<f32>.splat(acc[3])) : vy2
                acc[0] = SimdHitTest.minLane4(cMinX)
                acc[1] = SimdHitTest.minLane4(cMinY)
                acc[2] = SimdHitTest.maxLane4(cMaxX)
                acc[3] = SimdHitTest.maxLane4(cMaxY)
                acc[4] = 1.0
                return
            }
        }
        for lane in 0..4 {
            if ((mask >> (lane as u64)) & 1) != 0 && base + lane < count {
                SimdHitTest.mergeScalarNode(xs, ys, ws, hs, idx: base + lane, &acc)
            }
        }
    }

    /// Single-proxy `@target(simd)` vectorized dirty-rect union using `Simd4<f32>.min`/`max`.
    pub @target(simd) static fun unionDirtyRects(
        _ xs: Span<f32>, _ ys: Span<f32>, _ ws: Span<f32>, _ hs: Span<f32>, _ dirtyBits: Span<u64>,
        count: usize, outRect: inout Span<f32>
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        requires count <= xs.count && count <= ys.count && count <= ws.count && count <= hs.count && outRect.count >= 4 && count <= 1_048_576 && ((count + 63) / 64) <= dirtyBits.count
    } {
        var acc = Span<f32>(stack: 5)
        acc[4] = 0.0
        let words: usize = (count + 63) / 64
        for w in 0..words {
            let word: u64 = dirtyBits[w]
            if word == 0 { continue }
            let wordBase: usize = w * 64
            for nib in 0..16 {
                let mask: u64 = (word >> ((nib * 4) as u64)) & 0xF
                if mask == 0 { continue }
                let packed: u64 = (((wordBase + nib * 4) as u64) << 4) | mask
                SimdHitTest.mergeDirtyNibble(xs, ys, ws, hs, packedMaskBase: packed, count: count, &acc)
            }
        }
        SimdHitTest.finalizeDirtyRect(acc, &outRect)
    }

    /// Single-proxy `@target(scalar)` fallback for `unionDirtyRects`.
    pub @target(scalar) static fun unionDirtyRects(
        _ xs: Span<f32>, _ ys: Span<f32>, _ ws: Span<f32>, _ hs: Span<f32>, _ dirtyBits: Span<u64>,
        count: usize, outRect: inout Span<f32>
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        requires count <= xs.count && count <= ys.count && count <= ws.count && count <= hs.count && outRect.count >= 4 && count <= 1_048_576 && ((count + 63) / 64) <= dirtyBits.count
    } {
        SimdHitTest.unionDirtyRectsScalar(xs, ys, ws, hs, dirtyBits, count: count, &outRect)
    }
}

suite "al.std.ui.core.simd_hit 4-wide SIMD hit-testing and dirty-rect union" {
    test "topmost reverse Z-order respects passthrough flags and exact half-open boundaries" {
        let xs: Span<f32> = [0.0, 10.0, 10.0, 50.0, 10.0]
        let ys: Span<f32> = [0.0, 10.0, 10.0, 50.0, 10.0]
        let ws: Span<f32> = [100.0, 20.0, 20.0, 10.0, 20.0]
        let hs: Span<f32> = [100.0, 20.0, 20.0, 10.0, 20.0]
        let flags: Span<u32> = [1, 1, 0, 1, 0]
        expect(SimdHitTest.hitTestTopmost(px: 10.0, py: 10.0, xs, ys, ws, hs, flags, count: 5) == 1)
        expect(SimdHitTest.hitTestTopmost(px: 30.0, py: 15.0, xs, ys, ws, hs, flags, count: 5) == 0)
        expect(SimdHitTest.hitTestTopmost(px: 100.0, py: 50.0, xs, ys, ws, hs, flags, count: 5) == -1)
    }

    test "unionDirtyRects computes exact scissor bounds for dirty bitset" {
        let xs: Span<f32> = [10.0, 40.0, 5.0, 20.0, 500.0]
        let ys: Span<f32> = [20.0, 10.0, 30.0, 15.0, 500.0]
        let ws: Span<f32> = [30.0, 25.0, 15.0, 10.0, 50.0]
        let hs: Span<f32> = [40.0, 20.0, 50.0, 10.0, 50.0]
        let dirty: Span<u64> = [0x0F]
        var rect = Span<f32>(stack: 4)
        expect(SimdHitTest.unionDirtyRects(xs, ys, ws, hs, dirty, count: 5, &rect))
        expect(rect[0] == 5.0 && rect[1] == 10.0 && rect[2] == 60.0 && rect[3] == 70.0)
    }
}
