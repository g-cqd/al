/// Wave 129 (`t1335` — `W129-D`) Verification Suite:
///   1. `DetentPhysics.rubberBandClamp`: exact identity inside `[minVal, maxVal]` & asymptotic Apple `c=0.55` compression outside.
///   2. `DetentPhysics.magneticSnapHysteresis`: separate `captureRadius` vs `releaseRadius` (zero boundary jitter, lock hold & release).
///   3. `DetentPhysics.projectedDetentIndex` & `stepDetentIndex`: kinematic velocity projection + directional flick override & clamping across `0, 1, 3, 5` detents (`0` leaks!).
proven mod compiler.tests.t_w129_ui_detent_physics

use al.std.math.float_math
use al.std.ui.motion.scroll_physics

test "1. rubberBandClamp is exact identity inside [min, max] and asymptotically compressed outside" {
    // Identity inside [100, 500]
    expect(FloatMath.abs(DetentPhysics.rubberBandClamp(pos: 100.0, minVal: 100.0, maxVal: 500.0, dimension: 400.0) - 100.0) < 0.001)
    expect(FloatMath.abs(DetentPhysics.rubberBandClamp(pos: 325.0, minVal: 100.0, maxVal: 500.0, dimension: 400.0) - 325.0) < 0.001)
    expect(FloatMath.abs(DetentPhysics.rubberBandClamp(pos: 500.0, minVal: 100.0, maxVal: 500.0, dimension: 400.0) - 500.0) < 0.001)

    // Above maxVal: compressed strictly in (500, 500 + dimension) and monotonic
    let hiSmall: f32 = DetentPhysics.rubberBandClamp(pos: 600.0, minVal: 100.0, maxVal: 500.0, dimension: 400.0)
    let hiHuge: f32 = DetentPhysics.rubberBandClamp(pos: 50_500.0, minVal: 100.0, maxVal: 500.0, dimension: 400.0)
    expect(hiSmall > 500.0 && hiSmall < 560.0)
    expect(hiHuge > hiSmall && hiHuge < 900.0)

    // Below minVal: symmetric resistance strictly in (100 - dimension, 100)
    let loSmall: f32 = DetentPhysics.rubberBandClamp(pos: 0.0, minVal: 100.0, maxVal: 500.0, dimension: 400.0)
    let loHuge: f32 = DetentPhysics.rubberBandClamp(pos: -50_000.0, minVal: 100.0, maxVal: 500.0, dimension: 400.0)
    expect(loSmall < 100.0 && loSmall > 40.0)
    expect(loHuge < loSmall && loHuge > -300.0)
}

test "2. magneticSnapHysteresis enforces captureRadius vs releaseRadius with zero boundary jitter" {
    let detents: Span<f32> = [0.0, 200.0, 500.0]
    var snapped = Span<f32>(stack: 1)

    // Outside captureRadius (10.0): stays unlocked (-1) and passes raw pos through
    let r0: i32 = DetentPhysics.magneticSnapHysteresis(pos: 185.0, detents, count: 3, lockedIndex: -1, captureRadius: 10.0, releaseRadius: 24.0, &snapped)
    expect(r0 == -1 && FloatMath.abs(snapped[0] - 185.0) < 0.001)

    // Enters captureRadius (|192 - 200| = 8 <= 10): locks onto detent #1 (200.0)
    let r1: i32 = DetentPhysics.magneticSnapHysteresis(pos: 192.0, detents, count: 3, lockedIndex: -1, captureRadius: 10.0, releaseRadius: 24.0, &snapped)
    expect(r1 == 1 && FloatMath.abs(snapped[0] - 200.0) < 0.001)

    // Hysteresis zone (captureRadius 10 < |218 - 200| = 18 <= releaseRadius 24): MUST stay locked on #1!
    let r2: i32 = DetentPhysics.magneticSnapHysteresis(pos: 218.0, detents, count: 3, lockedIndex: 1, captureRadius: 10.0, releaseRadius: 24.0, &snapped)
    expect(r2 == 1 && FloatMath.abs(snapped[0] - 200.0) < 0.001)

    // Beyond releaseRadius (|226 - 200| = 26 > 24): releases cleanly to -1 with raw pos 226.0
    let r3: i32 = DetentPhysics.magneticSnapHysteresis(pos: 226.0, detents, count: 3, lockedIndex: 1, captureRadius: 10.0, releaseRadius: 24.0, &snapped)
    expect(r3 == -1 && FloatMath.abs(snapped[0] - 226.0) < 0.001)

    // Empty detent span returns -1 and preserves pos
    let rEmpty: i32 = DetentPhysics.magneticSnapHysteresis(pos: 42.0, detents, count: 0, lockedIndex: -1, captureRadius: 10.0, releaseRadius: 20.0, &snapped)
    expect(rEmpty == -1 && FloatMath.abs(snapped[0] - 42.0) < 0.001)
}

test "3. projectedDetentIndex & stepDetentIndex across 0, 1, 3, and 5 detents with flick clamping" {
    let d3: Span<f32> = [0.0, 300.0, 600.0]
    let d5: Span<f32> = [0.0, 150.0, 300.0, 450.0, 600.0]

    // 0 detents -> always -1
    expect(DetentPhysics.stepDetentIndex(startIdx: 0, count: 0, dir: 1) == -1)
    expect(DetentPhysics.projectedDetentIndex(pos: 50.0, velocity: 800.0, decelRate: 2500.0, d3, count: 0, startIdx: 0, flickVelocityThreshold: 400.0) == -1)

    // 1 detent -> always clamps to 0 even on strong upward or downward flick
    expect(DetentPhysics.stepDetentIndex(startIdx: 0, count: 1, dir: 1) == 0)
    expect(DetentPhysics.stepDetentIndex(startIdx: 0, count: 1, dir: -1) == 0)
    expect(DetentPhysics.projectedDetentIndex(pos: 10.0, velocity: 1200.0, decelRate: 2500.0, d3, count: 1, startIdx: 0, flickVelocityThreshold: 400.0) == 0)

    // 3 detents: slow release near 80 -> stays on 0; moderate flick (500 >= 450) from startIdx=0 -> overrides to 1!
    expect(DetentPhysics.projectedDetentIndex(pos: 80.0, velocity: 100.0, decelRate: 4000.0, d3, count: 3, startIdx: 0, flickVelocityThreshold: 450.0) == 0)
    expect(DetentPhysics.projectedDetentIndex(pos: 40.0, velocity: 500.0, decelRate: 4000.0, d3, count: 3, startIdx: 0, flickVelocityThreshold: 450.0) == 1)
    // Downward flick from startIdx=2 -> moves to 1; downward flick from startIdx=0 -> clamps at 0; upward flick from 2 -> clamps at 2
    expect(DetentPhysics.projectedDetentIndex(pos: 560.0, velocity: -500.0, decelRate: 4000.0, d3, count: 3, startIdx: 2, flickVelocityThreshold: 450.0) == 1)
    expect(DetentPhysics.projectedDetentIndex(pos: 10.0, velocity: -900.0, decelRate: 4000.0, d3, count: 3, startIdx: 0, flickVelocityThreshold: 450.0) == 0)
    expect(DetentPhysics.projectedDetentIndex(pos: 590.0, velocity: 900.0, decelRate: 4000.0, d3, count: 3, startIdx: 2, flickVelocityThreshold: 450.0) == 2)

    // 5 detents: strong positive velocity projects across multiple detents from 0 straight to 3 or 4!
    let projFast: i32 = DetentPhysics.projectedDetentIndex(pos: 20.0, velocity: 1600.0, decelRate: 2500.0, d5, count: 5, startIdx: 0, flickVelocityThreshold: 400.0)
    // rest = 20 + (1600^2)/5000 = 20 + 512 = 532 -> nearest to 600 (idx 4) or 450 (idx 3): |532-600|=68 < |532-450|=82 => idx 4!
    expect(projFast == 4)
    let projBack: i32 = DetentPhysics.projectedDetentIndex(pos: 580.0, velocity: -1500.0, decelRate: 2500.0, d5, count: 5, startIdx: 4, flickVelocityThreshold: 400.0)
    // rest = 580 - 450 = 130 -> nearest to 150 (idx 1)
    expect(projBack == 1)
}
