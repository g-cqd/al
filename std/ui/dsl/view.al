/// Declarative `View` handle and fluent SwiftUI-style modifier chain (`al.std.ui.dsl.view`).
///
/// `View` is an 8-byte generational handle (`index` + `generation`) into the active `UIScene` arena.
/// Modifiers clamp and sanitize hostile floats (`NaN`/`±Inf`/negatives) and remain safe no-ops on
/// stale or overflow handles.
///
/// ```al
/// let scene = UIScene(capacity: 8, textCapacity: 64)
/// let h: u64 = unsafe { scene.headerAddress() }
/// let prev: u64 = unsafe { UISceneStore.swapActiveHeader(h) }
/// let idx: u32 = unsafe { UISceneStore.pushNode(h, kind: UINodeKind.card) }
/// let gen: u32 = unsafe { (h as *u64)[9] as u32 }
/// let v = View(index: idx, generation: gen).padding(12.0).opacity(0.75)
/// let _restore: u64 = unsafe { UISceneStore.swapActiveHeader(prev) }
/// v.index == idx && unsafe { UISceneStore.loadF32(h, idx, UIColumn.padH) } == 12.0
/// ```
proven mod al.std.ui.dsl.view

use al.std.graphics.render.material
use al.std.graphics.sdf.sdf
use al.std.math.float_math
use al.std.ui.core.arena

/// Internal extent, alignment, and live-store helpers for `View`.
struct ViewUtil {
    static fun sanitizeExtent(_ v: f32) -> f32 {
        FloatMath.clamp(FloatMath.sanitize(v, fallback: 0.0), lower: 0.0, upper: 1_000_000.0)
    }

    static fun alignmentCode(_ alignment: Alignment) -> u32 {
        switch alignment {
            case .leading { 0 }
            case .center { 1 }
            case .trailing { 2 }
            case .fill { 3 }
        }
    }

    static fun isLive(_ index: u32, _ generation: u32, _ header: u64) -> bool
    spec { effects unsafe } {
        if header == 0 || index == 0xFFFF_FFFF {
            return false
        }
        let hdr: *u64 = header
        let gen = hdr[9] as u32
        let count = hdr[6] as u32
        generation == gen && index < count
    }

    static fun putF32(_ idx: u32, _ gen: u32, _ col: u64, _ val: f32)
    spec { effects unsafe } {
        let h: u64 = UISceneStore.activeHeader()
        if ViewUtil.isLive(idx, gen, h) {
            UISceneStore.storeF32(h, idx, col, val)
        }
    }

    static fun putU32(_ idx: u32, _ gen: u32, _ col: u64, _ val: u32)
    spec { effects unsafe } {
        let h: u64 = UISceneStore.activeHeader()
        if ViewUtil.isLive(idx, gen, h) {
            UISceneStore.storeU32(h, idx, col, val)
        }
    }

    static fun setFlag(_ idx: u32, _ gen: u32, bit: u32, enabled: bool)
    spec { effects unsafe } {
        let h: u64 = UISceneStore.activeHeader()
        if ViewUtil.isLive(idx, gen, h) {
            let flags: u32 = UISceneStore.loadU32(h, idx, UIColumn.flags)
            let next: u32 = enabled ? (flags | bit) : (flags & (0xFFFF_FFFF ^ bit))
            UISceneStore.storeU32(h, idx, UIColumn.flags, next)
        }
    }

    static fun matchHit(_ idx: u32, _ gen: u32, slot: u64, isU32: bool) -> bool
    spec { effects unsafe } {
        let h: u64 = UISceneStore.activeHeader()
        if !ViewUtil.isLive(idx, gen, h) {
            return false
        }
        let hid: u32 = UISceneStore.loadU32(h, idx, UIColumn.hitID)
        let target: u32 = isU32
        ? (h as *u32)[slot]
        : ((h as *u64)[slot] as u32)
        hid != 0 && hid == target
    }
}

/// Value-type generational handle to a node inside the active `UIScene` (`8` bytes).
pub struct View: Sendable {
    /// Zero-based node slot index inside the owning `UIScene`.
    pub let index: u32
    /// Monotonic arena generation token used to reject stale handles.
    pub let generation: u32

    private fun setFlag(bit: u32, enabled: bool) -> View {
        unsafe { ViewUtil.setFlag(self.index, self.generation, bit: bit, enabled: enabled) }
        self
    }

    /// Uniform padding on all four sides: `.padding(16.0)`.
    pub fun padding(_ all: f32) -> View {
        let p: f32 = ViewUtil.sanitizeExtent(all)
        unsafe { ViewUtil.putF32(self.index, self.generation, UIColumn.padH, p) }
        unsafe { ViewUtil.putF32(self.index, self.generation, UIColumn.padV, p) }
        self
    }

    /// Axis-specific padding: `.padding(.horizontal, 12.0)` or `.padding(.vertical, 8.0)`.
    pub fun padding(_ edges: EdgeSet, _ length: f32) -> View {
        let p: f32 = ViewUtil.sanitizeExtent(length)
        let setH: bool = switch edges {
            case .vertical { false }
            default { true }
        }
        let setV: bool = switch edges {
            case .horizontal { false }
            default { true }
        }
        if setH {
            unsafe { ViewUtil.putF32(self.index, self.generation, UIColumn.padH, p) }
        }
        if setV {
            unsafe { ViewUtil.putF32(self.index, self.generation, UIColumn.padV, p) }
        }
        self
    }

    /// Explicit horizontal and vertical padding: `.padding(horizontal: 12.0, vertical: 8.0)`.
    pub fun padding(horizontal: f32 = 0.0, vertical: f32 = 0.0) -> View {
        unsafe { ViewUtil.putF32(self.index, self.generation, UIColumn.padH, ViewUtil.sanitizeExtent(horizontal)) }
        unsafe { ViewUtil.putF32(self.index, self.generation, UIColumn.padV, ViewUtil.sanitizeExtent(vertical)) }
        self
    }

    /// Fixed width and/or height in points (`< 0.0` leaves that axis content-sized).
    pub fun frame(width: f32 = -1.0, height: f32 = -1.0) -> View {
        if FloatMath.isFinite(width) && width >= 0.0 {
            unsafe { ViewUtil.putF32(self.index, self.generation, UIColumn.fixedWidth, ViewUtil.sanitizeExtent(width)) }
        }
        if FloatMath.isFinite(height) && height >= 0.0 {
            unsafe { ViewUtil.putF32(self.index, self.generation, UIColumn.fixedHeight, ViewUtil.sanitizeExtent(height)) }
        }
        self
    }

    /// Main-axis flexible weight inside `VStack`/`HStack` (e.g., `.flex(1.0)` or `.flex(2.0)`).
    pub fun flex(_ weight: f32) -> View {
        let w: f32 = FloatMath.clamp(FloatMath.sanitize(weight, fallback: 0.0), lower: 0.0, upper: 1024.0)
        unsafe { ViewUtil.putF32(self.index, self.generation, UIColumn.flexWeight, w) }
        self
    }

    /// Cross-axis / text alignment (`.leading`, `.center`, `.trailing`, `.fill`).
    pub fun alignment(_ align: Alignment) -> View {
        unsafe { ViewUtil.putU32(self.index, self.generation, UIColumn.alignment, ViewUtil.alignmentCode(align)) }
        self
    }

    /// Solid RGBA8 background fill with optional continuous squircle `cornerRadius`.
    pub fun background(_ rgba: u32, cornerRadius: f32 = 0.0) -> View {
        unsafe { ViewUtil.putU32(self.index, self.generation, UIColumn.backgroundColor, rgba) }
        if cornerRadius > 0.0 {
            unsafe { ViewUtil.putF32(self.index, self.generation, UIColumn.cornerRadius, ViewUtil.sanitizeExtent(cornerRadius)) }
        }
        self.setFlag(bit: 4, enabled: false)
    }

    /// Vertical linear RGBA8 gradient background with optional `cornerRadius`.
    pub fun gradientBackground(top: u32, bottom: u32, cornerRadius: f32 = 0.0) -> View {
        unsafe { ViewUtil.putU32(self.index, self.generation, UIColumn.backgroundColor, top) }
        unsafe { ViewUtil.putU32(self.index, self.generation, UIColumn.backgroundBottom, bottom) }
        if cornerRadius > 0.0 {
            unsafe { ViewUtil.putF32(self.index, self.generation, UIColumn.cornerRadius, ViewUtil.sanitizeExtent(cornerRadius)) }
        }
        self.setFlag(bit: 4, enabled: true)
    }

    /// Foreground RGBA8 text tint color.
    pub fun foregroundColor(_ rgba: u32) -> View {
        unsafe { ViewUtil.putU32(self.index, self.generation, UIColumn.foregroundColor, rgba) }
        self
    }

    /// Text scale multiplier (`0.5..32.0`) for bitmap glyphs.
    pub fun fontScale(_ scale: f32) -> View {
        let s: f32 = FloatMath.clamp(FloatMath.sanitize(scale, fallback: 2.0), lower: 0.5, upper: 32.0)
        unsafe { ViewUtil.putF32(self.index, self.generation, UIColumn.fontScale, s) }
        self.setFlag(bit: 8, enabled: false)
    }

    /// Exact typographic point size (`6.0..180.0` pt) for TrueType vector font rendering.
    pub fun font(size: f32) -> View {
        let pt: f32 = FloatMath.clamp(FloatMath.sanitize(size, fallback: 16.0), lower: 6.0, upper: 180.0)
        unsafe { ViewUtil.putF32(self.index, self.generation, UIColumn.fontScale, pt) }
        self.setFlag(bit: 8, enabled: true)
    }

    /// Letter-spacing / tracking in points (`-4.0..20.0`, like SwiftUI `.tracking(_:)`).
    pub fun tracking(_ points: f32) -> View {
        let tr: f32 = FloatMath.clamp(FloatMath.sanitize(points, fallback: 0.0), lower: -4.0, upper: 20.0)
        unsafe { ViewUtil.putF32(self.index, self.generation, UIColumn.tracking, tr) }
        self
    }

    /// Extra line spacing in points (`0.0..64.0`, like SwiftUI `.lineSpacing(_:)`).
    pub fun lineSpacing(_ points: f32) -> View {
        let ls: f32 = FloatMath.clamp(FloatMath.sanitize(points, fallback: 0.0), lower: 0.0, upper: 64.0)
        unsafe { ViewUtil.putF32(self.index, self.generation, UIColumn.lineSpacing, ls) }
        self
    }

    /// Continuous corner radius in points.
    pub fun cornerRadius(_ radius: f32) -> View {
        unsafe { ViewUtil.putF32(self.index, self.generation, UIColumn.cornerRadius, ViewUtil.sanitizeExtent(radius)) }
        self
    }

    /// Selects corner SDF curve (`CornerCurve.appleContinuous()`, `.circular()`, `.superellipse(n)`, `.chamfer()`).
    pub fun cornerCurve(_ curve: CornerCurve) -> View {
        let expn: f32 = FloatMath.clamp(FloatMath.sanitize(curve.exponent, fallback: 4.0), lower: 1.0, upper: 32.0)
        unsafe { ViewUtil.putF32(self.index, self.generation, UIColumn.cornerExponent, expn) }
        let _a: View = self.setFlag(bit: 256, enabled: curve.mode == 1)
        self.setFlag(bit: 512, enabled: curve.mode == 2)
    }

    /// Uses Apple's exact `CALayerCornerCurveContinuous` curve (default for rounded backgrounds & borders).
    pub fun continuousCorners() -> View { self.cornerCurve(CornerCurve.appleContinuous()) }
    /// Uses Apple `RoundedCornerStyle.circular` quarter-circle L2 SDF.
    pub fun circularCorners() -> View { self.cornerCurve(CornerCurve.circular()) }
    /// Uses classic Lp superellipse SDF with custom `exponent` (`1.0`=chamfer, `2.0`=circle, `4.0`=squircle).
    pub fun superellipseCorners(_ exponent: f32 = 4.0) -> View {
        self.cornerCurve(CornerCurve.superellipse(exponent))
    }

    /// Marks this view's corner radius as concentric (`R_inner = max(minRadius, R_outer - inset)`),
    /// propagated during layout across enclosing ancestors and underlying `ZStack` layers.
    pub fun concentric(minRadius: f32 = 0.0) -> View {
        unsafe { ViewUtil.putF32(self.index, self.generation, UIColumn.cornerRadius, ViewUtil.sanitizeExtent(minRadius)) }
        self.setFlag(bit: 32, enabled: true)
    }

    /// Crisp analytical SDF border stroke (`rgba`, `width` in points).
    pub fun border(_ rgba: u32, width: f32 = 1.0) -> View {
        unsafe { ViewUtil.putU32(self.index, self.generation, UIColumn.borderColor, rgba) }
        unsafe { ViewUtil.putF32(self.index, self.generation, UIColumn.borderWidth, ViewUtil.sanitizeExtent(width)) }
        self
    }

    /// Soft analytical SDF drop shadow (`radius` blur in points).
    pub fun shadow(radius: f32 = 12.0) -> View {
        unsafe { ViewUtil.putF32(self.index, self.generation, UIColumn.shadowBlur, ViewUtil.sanitizeExtent(radius)) }
        self
    }

    /// Clips descendants and hit-testing strictly to this view's laid-out bounds.
    pub fun clipped(_ enabled: bool = true) -> View { self.setFlag(bit: 1, enabled: enabled) }
    /// Disables pointer hit-testing for this view.
    pub fun disabled(_ isDisabled: bool = true) -> View {
        self.setFlag(bit: 2, enabled: isDisabled)
    }
    /// Hides this view from layout, painting, and hit-testing.
    pub fun hidden(_ isHidden: bool = true) -> View { self.setFlag(bit: 16, enabled: isHidden) }
    /// Enables greedy word-wrapping and `\n` line breaks for `Text` labels (`CoreText` parity).
    pub fun multiline(_ enabled: bool = true) -> View { self.setFlag(bit: 128, enabled: enabled) }
    /// Draws an analytical crisp underline rule below `Text` baselines (GPUI `Underline` parity).
    pub fun underline(_ enabled: bool = true) -> View { self.setFlag(bit: 64, enabled: enabled) }

    /// Hierarchical opacity multiplier in `[0.0, 1.0]` (multiplies with ancestor opacity, like SwiftUI).
    pub fun opacity(_ alpha: f32) -> View {
        let a: f32 = FloatMath.clamp(FloatMath.sanitize(alpha, fallback: 1.0), lower: 0.0, upper: 1.0)
        unsafe { ViewUtil.putF32(self.index, self.generation, UIColumn.opacity, a) }
        self
    }

    /// Returns `true` when this interactive view currently holds keyboard focus.
    pub fun isFocused() -> bool {
        unsafe { ViewUtil.matchHit(self.index, self.generation, slot: 35, isU32: true) }
    }
    /// Returns `true` when this button/interactive view is currently hovered by the pointer.
    pub fun isHovered() -> bool {
        unsafe { ViewUtil.matchHit(self.index, self.generation, slot: 10, isU32: false) }
    }
    /// Returns `true` when this button/interactive view is currently pressed by the pointer.
    pub fun isPressed() -> bool {
        unsafe { ViewUtil.matchHit(self.index, self.generation, slot: 11, isU32: false) }
    }

    /// Applies hover and press background tints automatically for interactive controls.
    pub fun interactiveBackground(base: u32, hover: u32, press: u32, cornerRadius: f32 = 0.0) -> View {
        let col: u32 = self.isPressed() ? press : (self.isHovered() ? hover : base)
        self.background(col, cornerRadius: cornerRadius)
    }

    /// Applies a Sunset / AemiFX component material style (`UltraThin..UltraThick`, `ClearGlass`, `LiquidGlass`,
    /// `Frosted`, `Acrylic`) with crisp specular rim border and Apple continuous corners.
    pub fun material(_ style: SurfaceMaterial, cornerRadius: f32 = 14.0) -> View {
        self.background(style.tintRGBA, cornerRadius: cornerRadius)
            .continuousCorners()
            .border(style.borderRGBA, width: style.rimLightStrength > 0.25 ? 1.25 : 1.0)
    }
}

suite "View Fluent Modifiers & Generational Safety" {
    test "applies padding, background, cornerRadius, opacity, and font modifiers to active UIScene node" {
        let scene = UIScene(capacity: 8, textCapacity: 64)
        let h: u64 = unsafe { scene.headerAddress() }
        require(h != 0)
        let prev: u64 = unsafe { UISceneStore.swapActiveHeader(h) }
        let idx: u32 = unsafe { UISceneStore.pushNode(h, kind: UINodeKind.card) }
        let gen: u32 = unsafe { (h as *u64)[9] as u32 }
        let v = View(index: idx, generation: gen)
            .padding(12.0)
            .background(0x1122_33FF, cornerRadius: 8.0)
            .opacity(0.75)
            .font(size: 18.0)
            .clipped()
        let _restore: u64 = unsafe { UISceneStore.swapActiveHeader(prev) }
        expect(v.index == idx)
        expect(unsafe { UISceneStore.loadF32(h, idx, UIColumn.padH) } == 12.0)
        expect(unsafe { UISceneStore.loadF32(h, idx, UIColumn.cornerRadius) } == 8.0)
        expect(unsafe { UISceneStore.loadU32(h, idx, UIColumn.backgroundColor) } == 0x1122_33FF)
        expect(unsafe { UISceneStore.loadF32(h, idx, UIColumn.opacity) } == 0.75)
        expect((unsafe { UISceneStore.loadU32(h, idx, UIColumn.flags) } & 9) == 9)
    }
}
