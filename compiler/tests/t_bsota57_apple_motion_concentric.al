/// End-to-End Cross-Platform Regression Suite — `BSOTA-57 W85-D` (`t1073`):
/// Apple macOS 26 Concentric Radius Presets (`ConcentricSpec`), SwiftUI/Loom Spring Presets &
/// Reduce-Motion Accessibility Resolution, and Overlay Scrollbar Indicator Metrics (`0` leaks).
proven mod compiler.tests.t_bsota57_apple_motion_concentric

use al.std.math.float_math
use al.std.math.geometry
use al.std.ui.core.concentric
use al.std.ui.motion.animation
use al.std.ui.motion.scroll_metrics

test "t1073 #1: ConcentricSpec presets preserve R_inner = max(min, R_outer - inset) without pinching (0 leaks)" {
    let winCard: ConcentricSpec = ConcentricSpec.windowCard(padding: 8.0, windowRadius: 20.0)
    expect(winCard.outerRadius == 20.0 && winCard.inset == 8.0 && winCard.innerRadius == 12.0)

    let ctrl: ConcentricSpec = ConcentricSpec.controlInCard(cardRadius: 14.0, padding: 8.0)
    expect(ctrl.outerRadius == 14.0 && ctrl.innerRadius == 6.0)

    let thumb: ConcentricSpec = ConcentricSpec.segmentedThumb(trackRadius: 7.0, inset: 2.0)
    expect(thumb.outerRadius == 7.0 && thumb.innerRadius == 5.0)

    // Chained nesting & floor clamp (never negative, never pinched on NaN/huge padding)
    let nested: ConcentricSpec = winCard.nested(padding: 4.0, minRadius: 2.0)
    let clamped: ConcentricSpec = ConcentricSpec.pair(outerRadius: 10.0, inset: 40.0, minRadius: 3.0)
    let nanSafe: f32 = ConcentricMath.nestedRadius(outerRadius: 0.0 / 0.0, inset: -5.0, minRadius: 2.0)
    expect(nested.outerRadius == 12.0 && nested.innerRadius == 8.0 && clamped.innerRadius == 3.0 && nanSafe == 2.0)

    // Cross-check with ConcentricField linear teardown (0 leaks)
    let field = ConcentricField(capacity: 16)
    defer { field.release() }
    let slot: u32 = field.publishUniform(frame: Rect(x: 0.0, y: 0.0, width: 400.0, height: 300.0), radius: winCard.outerRadius, layer: 0)
    let rField: f32 = field.resolveUniform(inner: Rect(x: 8.0, y: 8.0, width: 200.0, height: 150.0), layer: 1, parentSlot: slot, minRadius: 2.0)
    expect(FloatMath.abs(rField - winCard.innerRadius) < 0.01)
}

test "t1073 #2: SwiftUI/Loom Spring presets (.snappy/.smooth/.bouncy/.instant) & Reduce Motion snapping" {
    let pSnappy: SpringParameters = SpringParameters.snappy()
    let pSmooth: SpringParameters = SpringParameters.smooth()
    let pBouncy: SpringParameters = SpringParameters.bouncy()
    let pInstant: SpringParameters = SpringParameters.instant()

    // Regimes: snappy & bouncy are underdamped (0), smooth & instant are critically damped (1)
    expect(pSnappy.regime() == 0 && pBouncy.regime() == 0 && pSmooth.regime() == 1 && pInstant.regime() == 1)
    expect(pBouncy.dampingRatio() < pSnappy.dampingRatio() && pSnappy.dampingRatio() < pSmooth.dampingRatio())

    // Reduce Motion converts bouncy/snappy springs into critically damped instant snap (zero overshoot, settled immediately!)
    let pReduced: SpringParameters = pBouncy.resolvedForAccessibility(reduceMotion: true)
    expect(pReduced.regime() == 1 && pReduced.stiffness == pInstant.stiffness)

    var sNorm: Spring = Spring.snappy(from: 0.0, to: 100.0, reduceMotion: false)
    let mid: f32 = sNorm.step(deltaTime: 0.05)
    expect(mid > 10.0 && mid < 100.0)

    let sReduced: Spring = sNorm.resolvedForAccessibility(reduceMotion: true)
    expect(sReduced.isSettled() && FloatMath.abs(sReduced.value() - 100.0) < 0.001)

    var sInst: Spring = Spring.bouncy(from: 0.0, to: 50.0, reduceMotion: true)
    let afterOneFrame: f32 = sInst.step(deltaTime: 0.016)
    expect(afterOneFrame > 49.5 && afterOneFrame <= 50.1)
}

test "t1073 #3: ScrollMetrics macOS overlay scrollbar progress, visibility, and >= 24pt thumb geometry" {
    let stdCfg: ScrollConfig = ScrollConfig.standard()
    let hiddenCfg: ScrollConfig = ScrollConfig.custom(showsIndicators: false)

    expect(ScrollMetrics.shouldShowScrollbar(contentExtent: 1200.0, viewportExtent: 400.0, config: stdCfg))
    expect(!ScrollMetrics.shouldShowScrollbar(contentExtent: 300.0, viewportExtent: 400.0, config: stdCfg))
    expect(!ScrollMetrics.shouldShowScrollbar(contentExtent: 1200.0, viewportExtent: 400.0, config: hiddenCfg))

    let p0: f32 = ScrollMetrics.scrollProgress(offset: 0.0, contentExtent: 1200.0, viewportExtent: 400.0)
    let pMid: f32 = ScrollMetrics.scrollProgress(offset: 400.0, contentExtent: 1200.0, viewportExtent: 400.0)
    let pEnd: f32 = ScrollMetrics.scrollProgress(offset: 9999.0, contentExtent: 1200.0, viewportExtent: 400.0)
    expect(p0 == 0.0 && FloatMath.abs(pMid - 0.5) < 0.001 && pEnd == 1.0)

    // Huge content still clamps thumbHeight >= 24.0 pt; elastic overscroll compresses without dropping below 24.0 pt
    let tinyThumb: f32 = ScrollMetrics.thumbHeight(contentExtent: 50_000.0, viewportExtent: 400.0, trackExtent: 380.0)
    let normalThumb: f32 = ScrollMetrics.thumbHeight(contentExtent: 800.0, viewportExtent: 400.0, trackExtent: 400.0)
    let overThumb: f32 = ScrollMetrics.thumbHeight(contentExtent: 800.0, viewportExtent: 400.0, trackExtent: 400.0, overscroll: 100.0)
    expect(tinyThumb == 24.0 && FloatMath.abs(normalThumb - 200.0) < 0.1 && overThumb < normalThumb && overThumb >= 24.0)

    let offEnd: f32 = ScrollMetrics.thumbOffset(offset: 400.0, contentExtent: 800.0, viewportExtent: 400.0, trackExtent: 400.0)
    expect(FloatMath.abs(offEnd - 200.0) < 0.1)
}
