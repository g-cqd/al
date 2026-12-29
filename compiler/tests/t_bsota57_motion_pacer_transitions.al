/// End-to-End Cross-Platform Regression Suite — `BSOTA-57 W86-D` (`t1078`):
/// Apple ProMotion `FramePacer` 120/60/30 Hz Presets, Reduce-Motion `ColorMorph`, & `SymbolTransition` (`0` leaks).
proven mod compiler.tests.t_bsota57_motion_pacer_transitions

use al.std.graphics.render.color_science
use al.std.math.float_math
use al.std.math.geometry
use al.std.ui.motion.color_transition
use al.std.ui.motion.frame_pacer
use al.std.ui.motion.symbol_transition

test "t1078 #1: FramePacer ProMotion 120/60/30 Hz presets, accessibility resolution & 0% idle stillness" {
    let p120: FramePacer = FramePacer.proMotion120()
    let p60: FramePacer = FramePacer.standard60()
    let p30: FramePacer = FramePacer.lowPower30()

    expect(FloatMath.abs(p120.targetFrameMs() - 8.3333) < 0.01)
    expect(FloatMath.abs(p60.targetFrameMs() - 16.6667) < 0.01)
    expect(FloatMath.abs(p30.targetFrameMs() - 33.3333) < 0.01)

    // Accessibility / power resolution: lowPower wins (30 Hz), else proMotion (120 Hz adaptive), else 60 Hz
    var pAccLow: FramePacer = FramePacer.resolvedForAccessibility(lowPower: true, proMotion: true)
    var pAccPro: FramePacer = FramePacer.resolvedForAccessibility(lowPower: false, proMotion: true)
    let pAccStd: FramePacer = FramePacer.resolvedForAccessibility(lowPower: false, proMotion: false)
    expect(FloatMath.isApproximatelyEqual(pAccLow.activeTargetHz, 30.0, tolerance: 0.1))
    expect(FloatMath.isApproximatelyEqual(pAccPro.activeTargetHz, 120.0, tolerance: 0.1))
    expect(FloatMath.isApproximatelyEqual(pAccStd.activeTargetHz, 60.0, tolerance: 0.1))

    // Quiescent idle stillness (0.0% CPU sleep timeout >= 0.25 s)
    pAccPro.enterIdle()
    expect(pAccPro.activeTargetHz == 0.0 && pAccPro.targetFrameMs() == 0.0)
    expect(pAccPro.waitSeconds(now: 5.0, animating: false) >= 0.25)
    let wakeDt: f32 = pAccPro.beginFrame(now: 15.0, animating: true)
    expect(FloatMath.abs(wakeDt - (1.0 / 120.0)) < 0.001)
}

test "t1078 #2: ColorMorph OKLab interpolation & Reduce Motion instant target snap without flicker" {
    expect(ColorMorph.resolvedDuration(normalDuration: 0.28, reduceMotion: false) == 0.28)
    expect(ColorMorph.resolvedDuration(normalDuration: 0.28, reduceMotion: true) == 0.0)

    // Normal smooth OKLab transition produces clean intermediate color and stays active
    var smooth = ColorMorph(from: 0x0070_F3FF, to: 0x30D1_58FF, space: ColorSpace.oklab)
    let stillActive: bool = smooth.stepResolved(dt: 0.06, reduceMotion: false)
    let midColor: u32 = smooth.currentRGBA()
    expect(stillActive && midColor != 0x0070_F3FF && midColor != 0x30D1_58FF)

    // Under macOS Reduce Motion: snaps immediately to target color in 1 call & settles to 0% idle CPU
    var snapped = ColorMorph(from: 0x0070_F3FF, to: 0x30D1_58FF, space: ColorSpace.oklab)
    let activeAfter: bool = snapped.stepResolved(dt: 0.016, reduceMotion: true)
    expect(!activeAfter && !snapped.active && snapped.currentRGBA() == 0x30D1_58FF)
}

test "t1078 #3: SymbolTransition resolvedForAccessibility downgrades MagicReplace/DrawOn to cross-dissolve" {
    let layer = SymbolLayerRef(
        layerId: 0xABCD, motionGroup: 1,
        bounds: Rect(x: 0.0, y: 0.0, width: 24.0, height: 24.0),
        centroidX: 12.0, centroidY: 12.0, strokeLength: 48.0
    )

    let rich = SymbolTransition(
        effect: SymbolEffectKind.magicReplace,
        replaceStyle: SymbolReplaceStyle.upUp(),
        scope: SymbolTransitionScope.byLayer(),
        reducedMotion: false,
        staggerFraction: 0.2
    )
    let kept: SymbolTransition = rich.resolvedForAccessibility(reduceMotion: false)
    expect(!kept.reducedMotion && kept.effect == SymbolEffectKind.magicReplace && kept.staggerFraction > 0.1)

    var degraded: SymbolTransition = rich.resolvedForAccessibility(reduceMotion: true)
    expect(degraded.reducedMotion && degraded.effect == SymbolEffectKind.replace)
    expect(degraded.scope == SymbolTransitionScope.wholeSymbol() && degraded.staggerFraction == 0.0)
    expect(degraded.spring.parameters().regime() == 1)

    _ = degraded.step(deltaTime: 0.04)
    let pose: LayerTransitionPose = degraded.evaluateReplaceLayer(groupIndex: 1, groupCount: 3, isExiting: false)
    let drawPose: LayerTransitionPose = degraded.evaluateDrawLayer(layer: layer, groupCount: 3)
    expect(FloatMath.isApproximatelyEqual(pose.scale, 1.0, tolerance: 0.0001) && pose.offsetY == 0.0)
    expect(drawPose.drawStart == 0.0 && drawPose.drawEnd == 1.0 && drawPose.opacity > 0.0)
}
