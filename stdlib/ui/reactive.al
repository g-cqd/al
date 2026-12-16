/// Retained declarative spring animation engine (`UIAnimator`) and zero-alloc `UndoHistory` (`al.std.ui.reactive`).
///
/// Mirrors SwiftUI `.animation(.spring, value:)` and Zed GPUI `AnimationElement`:
/// - `UIAnimator` maintains a 64-slot flat table of analytical closed-form damped harmonic springs
///   (`0` per-frame heap allocations, C1-continuous velocity-preserving retargeting).
/// - `animator.animate(key:, target:)` returns the smoothly interpolated value inside any declarative
///   view body; `animator.step(deltaTime:)` returns `true` ONLY while at least one spring is active,
///   automatically dropping `UIApp` back to `0.0%` idle CPU the instant animations settle!
mod al.std.ui.reactive

use al.std.ui.animation
use al.std.ui.float_math
use al.std.ui.geometry
use al.std.ui.render

/// Internal 8-float stride slot layout for `UIAnimator` (`32` bytes/slot x `64` slots = `2 KiB`).
/// Lanes: `0=key, 1=target, 2=initDisp, 3=initVel, 4=elapsed, 5=stiffness, 6=damping, 7=value`.
struct AnimatorSlot {
    fun findOrAlloc(_ slots: u64, key: u32) -> u32
    spec { effects unsafe } {
        var freeSlot: u32 = 0xFFFF_FFFF
        for i in 0..64 {
            let base: u64 = (i as u64) * 8
            let k: u32 = UnsafeRawBuffer.load<u32>(slots, at: base)
            if k == key { return i as u32 }
            if k == 0 && freeSlot == 0xFFFF_FFFF { freeSlot = i as u32 }
        }
        freeSlot
    }

    fun stepSlot(_ slots: u64, idx: u32, dt: f32) -> bool
    spec { effects unsafe } {
        let base: u64 = (idx as u64) * 8
        if UnsafeRawBuffer.load<u32>(slots, at: base) == 0 { return false }
        let target: f32 = UnsafeRawBuffer.load<f32>(slots, at: base + 1)
        let disp0: f32 = UnsafeRawBuffer.load<f32>(slots, at: base + 2)
        let vel0: f32 = UnsafeRawBuffer.load<f32>(slots, at: base + 3)
        let prevT: f32 = UnsafeRawBuffer.load<f32>(slots, at: base + 4)
        let stiff: f32 = UnsafeRawBuffer.load<f32>(slots, at: base + 5)
        let damp: f32 = UnsafeRawBuffer.load<f32>(slots, at: base + 6)
        if FloatMath.abs(disp0) < 0.0005 && FloatMath.abs(vel0) < 0.0005 {
            UnsafeRawBuffer.store<f32>(slots, at: base + 7, target)
            return false
        }
        let nextT: f32 = prevT + dt
        let params: SpringParameters = SpringParameters(mass: 1.0, stiffness: stiff, damping: damp)
        let st: Point2D = SpringSolver.evaluate(params, displacement: disp0, velocity: vel0, elapsed: nextT)
        if FloatMath.abs(st.x) < 0.001 && FloatMath.abs(st.y) < 0.005 {
            UnsafeRawBuffer.store<f32>(slots, at: base + 2, 0.0)
            UnsafeRawBuffer.store<f32>(slots, at: base + 3, 0.0)
            UnsafeRawBuffer.store<f32>(slots, at: base + 4, 0.0)
            UnsafeRawBuffer.store<f32>(slots, at: base + 7, target)
            return false
        }
        UnsafeRawBuffer.store<f32>(slots, at: base + 4, nextT)
        UnsafeRawBuffer.store<f32>(slots, at: base + 7, target + st.x)
        true
    }
}

/// Linear 64-slot retained spring animation table (`0` heap allocations after `init`).
pub linear struct UIAnimator {
    let slots: u64

    /// Creates a new zero-allocation 64-slot declarative spring animator.
    pub init() { Self(slots: allocateZeroed(64 * 8, stride: 4)) }

    /// Releases the spring slot table cleanly (`defer { animator.release() }`).
    pub fun release(move self) {
        if self.slots != 0 { UnsafeRawBuffer.free(self.slots) }
    }

    /// Animates scalar `key` (`!= 0`) smoothly toward `target` with SwiftUI-compatible spring physics.
    /// First observation snaps directly to `target`; subsequent changes retarget with C1 velocity continuity.
    pub fun animate(
        self,
        key: u32,
        target: f32,
        response: f32 = 0.28,
        dampingFraction: f32 = 0.85
    ) -> f32 {
        let safeTarget: f32 = FloatMath.sanitize(target, fallback: 0.0)
        if self.slots == 0 || key == 0 { return safeTarget }
        let idx: u32 = AnimatorSlot.findOrAlloc(self.slots, key: key)
        if idx == 0xFFFF_FFFF { return safeTarget }
        let base: u64 = (idx as u64) * 8
        let existing: u32 = UnsafeRawBuffer.load<u32>(self.slots, at: base)
        let params: SpringParameters = SpringParameters.response(response, dampingFraction: dampingFraction)
        if existing == 0 {
            UnsafeRawBuffer.store<u32>(self.slots, at: base, key)
            UnsafeRawBuffer.store<f32>(self.slots, at: base + 1, safeTarget)
            UnsafeRawBuffer.store<f32>(self.slots, at: base + 2, 0.0)
            UnsafeRawBuffer.store<f32>(self.slots, at: base + 3, 0.0)
            UnsafeRawBuffer.store<f32>(self.slots, at: base + 4, 0.0)
            UnsafeRawBuffer.store<f32>(self.slots, at: base + 5, params.stiffness)
            UnsafeRawBuffer.store<f32>(self.slots, at: base + 6, params.damping)
            UnsafeRawBuffer.store<f32>(self.slots, at: base + 7, safeTarget)
            return safeTarget
        }
        let prevTarget: f32 = UnsafeRawBuffer.load<f32>(self.slots, at: base + 1)
        if FloatMath.abs(safeTarget - prevTarget) > 0.0001 {
            let oldDisp: f32 = UnsafeRawBuffer.load<f32>(self.slots, at: base + 2)
            let oldVel: f32 = UnsafeRawBuffer.load<f32>(self.slots, at: base + 3)
            let oldT: f32 = UnsafeRawBuffer.load<f32>(self.slots, at: base + 4)
            let oldP: SpringParameters = SpringParameters(
                mass: 1.0,
                stiffness: UnsafeRawBuffer.load<f32>(self.slots, at: base + 5),
                damping: UnsafeRawBuffer.load<f32>(self.slots, at: base + 6)
            )
            let cur: Point2D = SpringSolver.evaluate(oldP, displacement: oldDisp, velocity: oldVel, elapsed: oldT)
            let curVal: f32 = prevTarget + cur.x
            UnsafeRawBuffer.store<f32>(self.slots, at: base + 1, safeTarget)
            UnsafeRawBuffer.store<f32>(self.slots, at: base + 2, curVal - safeTarget)
            UnsafeRawBuffer.store<f32>(self.slots, at: base + 3, cur.y)
            UnsafeRawBuffer.store<f32>(self.slots, at: base + 4, 0.0)
            UnsafeRawBuffer.store<f32>(self.slots, at: base + 5, params.stiffness)
            UnsafeRawBuffer.store<f32>(self.slots, at: base + 6, params.damping)
            UnsafeRawBuffer.store<f32>(self.slots, at: base + 7, curVal)
            return curVal
        }
        UnsafeRawBuffer.load<f32>(self.slots, at: base + 7)
    }

    /// Advances all active springs by `deltaTime` seconds; returns `true` iff any spring is still moving.
    pub fun step(self, deltaTime: f32) -> bool {
        if self.slots == 0 { return false }
        let dt: f32 = FloatMath.clamp(FloatMath.sanitize(deltaTime, fallback: 0.016), lower: 0.0001, upper: 0.1)
        var anyActive: bool = false
        for i in 0..64 {
            if AnimatorSlot.stepSlot(self.slots, idx: i as u32, dt: dt) { anyActive = true }
        }
        anyActive
    }

    private fun lerpChannel(_ a: u32, _ b: u32, shift: u32, t: f32) -> u32 {
        let ca: f32 = ((a >> shift) & 255) as f32
        let cb: f32 = ((b >> shift) & 255) as f32
        let v: u32 = FloatMath.clamp(ca + (cb - ca) * t + 0.5, lower: 0.0, upper: 255.0) as u32
        (v & 255) << shift
    }

    /// Smoothly blends two RGBA8 colors (`from` -> `to`) by clamped `progress` in `[0.0, 1.0]`.
    pub fun lerpColor(from a: u32, to b: u32, progress: f32) -> u32 {
        let t: f32 = FloatMath.clamp(FloatMath.sanitize(progress, fallback: 0.0), lower: 0.0, upper: 1.0)
        UIAnimator.lerpChannel(a, b, shift: 24, t: t)
        | UIAnimator.lerpChannel(a, b, shift: 16, t: t)
        | UIAnimator.lerpChannel(a, b, shift: 8, t: t)
        | UIAnimator.lerpChannel(a, b, shift: 0, t: t)
    }
}

/// Linear 64-step zero-allocation undo/redo history stack for scalar or packed app state (`i64`).
pub linear struct UndoHistory {
    let entries: u64
    let meta: u64

    /// Creates a new undo/redo stack seeded with `initial` state.
    pub init(initial: i64) {
        let e: u64 = allocateZeroed(64, stride: 8)
        let m: u64 = allocateZeroed(4, stride: 4)
        UnsafeRawBuffer.store<i64>(e, at: 0, initial)
        UnsafeRawBuffer.store<u32>(m, at: 0, 0)
        UnsafeRawBuffer.store<u32>(m, at: 1, 1)
        Self(entries: e, meta: m)
    }

    /// Releases backing memory cleanly (`defer { history.release() }`).
    pub fun release(move self) {
        if self.entries != 0 { UnsafeRawBuffer.free(self.entries) }
        if self.meta != 0 { UnsafeRawBuffer.free(self.meta) }
    }

    /// Returns `true` when `undo()` can step back to a previous state.
    pub fun canUndo(self) -> bool {
        self.meta != 0 && UnsafeRawBuffer.load<u32>(self.meta, at: 0) > 0
    }

    /// Returns `true` when `redo()` can step forward to a previously undone state.
    pub fun canRedo(self) -> bool {
        if self.meta == 0 { return false }
        let cur: u32 = UnsafeRawBuffer.load<u32>(self.meta, at: 0)
        let cnt: u32 = UnsafeRawBuffer.load<u32>(self.meta, at: 1)
        cur +% 1 < cnt
    }

    /// Records a new state snapshot (truncating any abandoned redo branch; shifts oldest at 64).
    pub fun record(self, _ value: i64) {
        if self.entries == 0 || self.meta == 0 { return }
        var cur: u32 = UnsafeRawBuffer.load<u32>(self.meta, at: 0)
        if cur >= 63 {
            for i in 0..63 {
                let nextVal: i64 = UnsafeRawBuffer.load<i64>(self.entries, at: (i + 1) as u64)
                UnsafeRawBuffer.store<i64>(self.entries, at: i as u64, nextVal)
            }
            cur = 62
        }
        let nextIdx: u32 = cur +% 1
        UnsafeRawBuffer.store<i64>(self.entries, at: nextIdx as u64, value)
        UnsafeRawBuffer.store<u32>(self.meta, at: 0, nextIdx)
        UnsafeRawBuffer.store<u32>(self.meta, at: 1, nextIdx +% 1)
    }

    /// Steps backward one snapshot and returns the restored value.
    pub fun undo(self, fallback: i64) -> i64 {
        if self.entries == 0 || self.meta == 0 { return fallback }
        let cur: u32 = UnsafeRawBuffer.load<u32>(self.meta, at: 0)
        if cur == 0 { return UnsafeRawBuffer.load<i64>(self.entries, at: 0) }
        let prev: u32 = cur - 1
        UnsafeRawBuffer.store<u32>(self.meta, at: 0, prev)
        UnsafeRawBuffer.load<i64>(self.entries, at: prev as u64)
    }

    /// Steps forward one snapshot and returns the redone value.
    pub fun redo(self, fallback: i64) -> i64 {
        if self.entries == 0 || self.meta == 0 { return fallback }
        let cur: u32 = UnsafeRawBuffer.load<u32>(self.meta, at: 0)
        let cnt: u32 = UnsafeRawBuffer.load<u32>(self.meta, at: 1)
        if cur +% 1 >= cnt || cur >= 63 { return UnsafeRawBuffer.load<i64>(self.entries, at: cur as u64) }
        let nxt: u32 = cur +% 1
        UnsafeRawBuffer.store<u32>(self.meta, at: 0, nxt)
        UnsafeRawBuffer.load<i64>(self.entries, at: nxt as u64)
    }
}

suite "al.std.ui.reactive UIAnimator and UndoHistory" {
    test "UIAnimator smoothly retargets springs and settles to 0% idle; UndoHistory undoes and redoes" {
        let anim: UIAnimator = UIAnimator()
        let hist: UndoHistory = UndoHistory(initial: 10)
        defer {
            hist.release()
            anim.release()
        }
        let v0: f32 = anim.animate(key: 1, target: 0.0)
        let vStart: f32 = anim.animate(key: 1, target: 100.0, response: 0.2, dampingFraction: 1.0)
        var stillMoving: bool = false
        for _ in 0..80 { stillMoving = anim.step(deltaTime: 0.016) }
        let vEnd: f32 = anim.animate(key: 1, target: 100.0)
        let midCol: u32 = UIAnimator.lerpColor(from: 0x0000_00FF, to: 0xFFFF_FFFF, progress: 0.5)
        hist.record(20)
        hist.record(30)
        let u1: i64 = hist.undo(fallback: 0)
        let r1: i64 = hist.redo(fallback: 0)
        v0 == 0.0 && vStart == 0.0 && !stillMoving && FloatMath.abs(vEnd - 100.0) < 0.05
            && ((midCol >> 24) & 255) == 128 && u1 == 20 && r1 == 30
    }
}
