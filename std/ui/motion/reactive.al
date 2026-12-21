/// Retained declarative spring animation engine (`al.std.ui.motion.reactive`) —
/// primary type `UIAnimator` (`0` per-frame heap allocations, C1-continuous velocity-preserving retargeting).
mod al.std.ui.motion.reactive

use al.std.graphics.render.render
use al.std.math.float_math
use al.std.math.geometry
use al.std.observation.undo_history
use al.std.ui.motion.animation

/// Internal 8-float stride slot layout for `UIAnimator` (`32` bytes/slot x `64` slots = `2 KiB`).
/// Lanes: `0=key, 1=target, 2=initDisp, 3=initVel, 4=elapsed, 5=stiffness, 6=damping, 7=value`.
struct AnimatorSlot {
    static fun findOrAlloc(_ slots: u64, key: u32) -> u32
    spec { effects unsafe } {
        var freeSlot: u32 = 0xFFFF_FFFF
        for i in 0..64 {
            let base: u64 = (i as u64) * 8
            let k: u32 = UnsafeRawBuffer.load<u32>(slots, at: base)
            if k == key {
                return i as u32
            }
            if k == 0 && freeSlot == 0xFFFF_FFFF {
                freeSlot = i as u32
            }
        }
        freeSlot
    }

    static fun stepSlot(_ slots: u64, idx: u32, dt: f32) -> bool
    spec { effects unsafe } {
        let base: u64 = (idx as u64) * 8
        if UnsafeRawBuffer.load<u32>(slots, at: base) == 0 {
            return false
        }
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
    pub init() {
        Self(slots: unsafe { allocateZeroed(64 * 8, stride: 4) })
    }

    /// Releases the spring slot table cleanly (`defer { animator.release() }`).
    pub consuming fun release() {
        if self.slots != 0 {
            unsafe { UnsafeRawBuffer.free(self.slots) }
        }
    }

    /// Animates scalar `key` (`!= 0`) smoothly toward `target` with SwiftUI-compatible spring physics.
    /// First observation snaps directly to `target`; subsequent changes retarget with C1 velocity continuity.
    pub fun animate(
        key: u32,
        target: f32,
        response: f32 = 0.28,
        dampingFraction: f32 = 0.85
    ) -> f32 {
        let safeTarget: f32 = FloatMath.sanitize(target, fallback: 0.0)
        if self.slots == 0 || key == 0 {
            return safeTarget
        }
        let idx: u32 = unsafe { AnimatorSlot.findOrAlloc(self.slots, key: key) }
        if idx == 0xFFFF_FFFF {
            return safeTarget
        }
        let base: u64 = (idx as u64) * 8
        let existing: u32 = unsafe { UnsafeRawBuffer.load<u32>(self.slots, at: base) }
        let params: SpringParameters = SpringParameters.response(response, dampingFraction: dampingFraction)
        if existing == 0 {
            unsafe { UnsafeRawBuffer.store<u32>(self.slots, at: base, key) }
            unsafe { UnsafeRawBuffer.store<f32>(self.slots, at: base + 1, safeTarget) }
            unsafe { UnsafeRawBuffer.store<f32>(self.slots, at: base + 2, 0.0) }
            unsafe { UnsafeRawBuffer.store<f32>(self.slots, at: base + 3, 0.0) }
            unsafe { UnsafeRawBuffer.store<f32>(self.slots, at: base + 4, 0.0) }
            unsafe { UnsafeRawBuffer.store<f32>(self.slots, at: base + 5, params.stiffness) }
            unsafe { UnsafeRawBuffer.store<f32>(self.slots, at: base + 6, params.damping) }
            unsafe { UnsafeRawBuffer.store<f32>(self.slots, at: base + 7, safeTarget) }
            return safeTarget
        }
        let prevTarget: f32 = unsafe { UnsafeRawBuffer.load<f32>(self.slots, at: base + 1) }
        if FloatMath.abs(safeTarget - prevTarget) > 0.0001 {
            let oldDisp: f32 = unsafe { UnsafeRawBuffer.load<f32>(self.slots, at: base + 2) }
            let oldVel: f32 = unsafe { UnsafeRawBuffer.load<f32>(self.slots, at: base + 3) }
            let oldT: f32 = unsafe { UnsafeRawBuffer.load<f32>(self.slots, at: base + 4) }
            let oldP: SpringParameters = SpringParameters(
                mass: 1.0,
                stiffness: unsafe { UnsafeRawBuffer.load<f32>(self.slots, at: base + 5) },
                damping: unsafe { UnsafeRawBuffer.load<f32>(self.slots, at: base + 6) }
            )
            let cur: Point2D = SpringSolver.evaluate(oldP, displacement: oldDisp, velocity: oldVel, elapsed: oldT)
            let curVal: f32 = prevTarget + cur.x
            unsafe { UnsafeRawBuffer.store<f32>(self.slots, at: base + 1, safeTarget) }
            unsafe { UnsafeRawBuffer.store<f32>(self.slots, at: base + 2, curVal - safeTarget) }
            unsafe { UnsafeRawBuffer.store<f32>(self.slots, at: base + 3, cur.y) }
            unsafe { UnsafeRawBuffer.store<f32>(self.slots, at: base + 4, 0.0) }
            unsafe { UnsafeRawBuffer.store<f32>(self.slots, at: base + 5, params.stiffness) }
            unsafe { UnsafeRawBuffer.store<f32>(self.slots, at: base + 6, params.damping) }
            unsafe { UnsafeRawBuffer.store<f32>(self.slots, at: base + 7, curVal) }
            return curVal
        }
        unsafe { UnsafeRawBuffer.load<f32>(self.slots, at: base + 7) }
    }

    /// Advances all active springs by `deltaTime` seconds; returns `true` iff any spring is still moving.
    pub fun step(deltaTime: f32) -> bool {
        if self.slots == 0 {
            return false
        }
        let dt: f32 = FloatMath.clamp(FloatMath.sanitize(deltaTime, fallback: 0.016), lower: 0.0001, upper: 0.1)
        var anyActive: bool = false
        for i in 0..64 {
            if unsafe { AnimatorSlot.stepSlot(self.slots, idx: i as u32, dt: dt) } {
                anyActive = true
            }
        }
        anyActive
    }

    private static fun lerpChannel(_ a: u32, _ b: u32, shift: u32, t: f32) -> u32 {
        let ca: f32 = ((a >> shift) & 255) as f32
        let cb: f32 = ((b >> shift) & 255) as f32
        let v: u32 = FloatMath.clamp(ca + (cb - ca) * t + 0.5, lower: 0.0, upper: 255.0) as u32
        (v & 255) << shift
    }

    /// Smoothly blends two RGBA8 colors (`from` -> `to`) by clamped `progress` in `[0.0, 1.0]`.
    pub static fun lerpColor(from a: u32, to b: u32, progress: f32) -> u32 {
        let t: f32 = FloatMath.clamp(FloatMath.sanitize(progress, fallback: 0.0), lower: 0.0, upper: 1.0)
        UIAnimator.lerpChannel(a, b, shift: 24, t: t)
        | UIAnimator.lerpChannel(a, b, shift: 16, t: t)
        | UIAnimator.lerpChannel(a, b, shift: 8, t: t)
        | UIAnimator.lerpChannel(a, b, shift: 0, t: t)
    }
}

suite "al.std.ui.motion.reactive UIAnimator and UndoHistory" {
    test "UIAnimator smoothly retargets springs and settles to 0% idle; UndoHistory undoes and redoes" {
        let anim: UIAnimator = UIAnimator()
        let hist: UndoHistory = UndoHistory(initial: 10)
        let v0: f32 = anim.animate(key: 1, target: 0.0)
        let vStart: f32 = anim.animate(key: 1, target: 100.0, response: 0.2, dampingFraction: 1.0)
        var stillMoving: bool = false
        for _ in 0..80 {
            stillMoving = anim.step(deltaTime: 0.016)
        }
        let vEnd: f32 = anim.animate(key: 1, target: 100.0)
        let midCol: u32 = UIAnimator.lerpColor(from: 0x0000_00FF, to: 0xFFFF_FFFF, progress: 0.5)
        hist.record(20)
        hist.record(30)
        let u1: i64 = hist.undo(fallback: 0)
        let r1: i64 = hist.redo(fallback: 0)
        expect(v0 == 0.0)
        expect(vStart == 0.0)
        expect(!stillMoving)
        expect(FloatMath.abs(vEnd - 100.0) < 0.05)
        expect(((midCol >> 24) & 255) == 128)
        expect(u1 == 20)
        expect(r1 == 30)
    }
}
