/// Clean-room SwiftUI-grade protocol-oriented UI primitives for `al.std.ui`:
/// `ShapeStyle`, `Shape`, `InsettableShape`, `Animatable`, `EnvironmentKey`, `EdgeSet`, and `Alignment`.
///
/// Uses `some ShapeStyle` opaque parameter syntax so callers write `RoundedRectangle(radius: 16.0).fill(ColorStyle(...))`
/// without explicit type arguments, while decoupling geometry (`Shape`) from paint (`PaintDescriptor`).
proven mod al.std.graphics.render.protocols

/// Edge selector for SwiftUI-style `.padding(.horizontal, 12.0)` / `.padding(.all, 16.0)`.
pub enum EdgeSet {
    case all
    case horizontal
    case vertical
}

/// Cross-axis alignment token supporting contextual `.leading` / `.center` / `.trailing` / `.fill`.
pub enum Alignment {
    case leading
    case center
    case trailing
    case fill
}

/// Fixed-size GPU paint descriptor produced by any `ShapeStyle` (solid or vertical linear gradient).
pub struct PaintDescriptor: Sendable {
    /// Paint command kind (`1` = solid fill, `5` = vertical linear gradient).
    pub let kind: u32
    /// Primary (or top gradient stop) packed RGBA8 color.
    pub let color0: u32
    /// Secondary (or bottom gradient stop) packed RGBA8 color.
    pub let color1: u32
    /// Optional blur radius in logical points.
    pub let blur: f32

    /// Constructs a solid-color `PaintDescriptor` for `rgba`.
    pub static fun solid(_ rgba: u32) -> PaintDescriptor
    spec {
        effects no_alloc, no_recursion
        ensures result.kind == 1 && result.color0 == rgba && result.color1 == rgba
    } {
        PaintDescriptor(kind: 1, color0: rgba, color1: rgba, blur: 0.0)
    }

    /// Constructs a vertical linear-gradient `PaintDescriptor` from `top` to `bottom`.
    pub static fun gradient(top: u32, bottom: u32) -> PaintDescriptor
    spec {
        effects no_alloc, no_recursion
        ensures result.kind == 5 && result.color0 == top && result.color1 == bottom
    } {
        PaintDescriptor(kind: 5, color0: top, color1: bottom, blur: 0.0)
    }
}

/// Unified paint protocol (`ColorStyle`, `LinearGradientStyle`, `AdaptiveStyle`).
pub protocol ShapeStyle {
    /// Resolves this style into a concrete `PaintDescriptor` for the current appearance.
    fun resolvePaint(darkMode: bool) -> PaintDescriptor
}

/// Solid RGBA color conforming to `ShapeStyle`.
pub struct ColorStyle: ShapeStyle, Sendable {
    /// Packed RGBA8 color value.
    pub let rgba: u32

    /// Resolves to a solid `PaintDescriptor` independent of `darkMode`.
    pub fun resolvePaint(darkMode: bool) -> PaintDescriptor
    spec {
        effects no_alloc, no_recursion
        ensures result.kind == 1 && result.color0 == self.rgba
    } {
        let _unused: bool = darkMode
        PaintDescriptor.solid(self.rgba)
    }
}

/// Vertical linear gradient conforming to `ShapeStyle`.
pub struct LinearGradientStyle: ShapeStyle, Sendable {
    /// Top stop packed RGBA8 color.
    pub let top: u32
    /// Bottom stop packed RGBA8 color.
    pub let bottom: u32

    /// Resolves to a vertical linear-gradient `PaintDescriptor`.
    pub fun resolvePaint(darkMode: bool) -> PaintDescriptor
    spec {
        effects no_alloc, no_recursion
        ensures result.kind == 5 && result.color0 == self.top && result.color1 == self.bottom
    } {
        let _unused: bool = darkMode
        PaintDescriptor.gradient(top: self.top, bottom: self.bottom)
    }
}

/// Adaptive light/dark semantic color conforming to `ShapeStyle`.
pub struct AdaptiveStyle: ShapeStyle, Sendable {
    /// Packed RGBA8 color used in light appearance.
    pub let lightRGBA: u32
    /// Packed RGBA8 color used in dark appearance.
    pub let darkRGBA: u32

    /// Resolves to `darkRGBA` when `darkMode` is `true`, else `lightRGBA`.
    pub fun resolvePaint(darkMode: bool) -> PaintDescriptor
    spec {
        effects no_alloc, no_recursion
        ensures result.kind == 1 && result.color0 == (darkMode ? self.darkRGBA : self.lightRGBA)
    } {
        PaintDescriptor.solid(darkMode ? self.darkRGBA : self.lightRGBA)
    }
}

/// Result of pairing any `Shape` with any `ShapeStyle` (`shape.fill(style)`).
pub struct FilledShape: Sendable {
    /// Signed-distance-field primitive kind (`1` = circular rect, `2` = continuous squircle).
    pub let sdfKind: u32
    /// Corner radius in logical points.
    pub let radius: f32
    /// Resolved fill paint descriptor.
    pub let paint: PaintDescriptor
}

/// Resolution-independent vector geometry protocol (`RoundedRectangle`, `Capsule`, `Circle`).
pub protocol Shape {
    /// Returns the SDF primitive kind identifier for this shape.
    fun sdfKind() -> u32
    /// Returns the corner radius in logical points.
    fun cornerRadius() -> f32
}

/// Insettable shape protocol with compiler-synthesized default `insetTwice` returning `Self`.
pub protocol InsettableShape: Shape {
    /// Returns a copy of this shape inset inward by `amount` points.
    fun inset(_ amount: f32) -> Self
    /// Returns a copy of this shape inset twice by `amount` points.
    fun insetTwice(_ amount: f32) -> Self {
        let once: Self = self.inset(amount)
        once.inset(amount)
    }
}

/// Continuous-corner rounded rectangle (squircle SDF fast path) conforming to `InsettableShape`.
pub struct RoundedRectangle: InsettableShape, Sendable {
    /// Corner radius in logical points.
    pub let radius: f32
    /// Uses Apple continuous curvature when `true`, circular corners when `false`.
    pub let continuous: bool = true

    /// Returns `2` for continuous squircle corners or `1` for circular corners.
    pub fun sdfKind() -> u32
    spec {
        effects no_alloc, no_recursion
        ensures result == 1 || result == 2
    } { self.continuous ? 2 : 1 }
    /// Returns `self.radius`.
    pub fun cornerRadius() -> f32
    spec { effects no_alloc, no_recursion } { self.radius }

    /// Returns a `RoundedRectangle` with radius reduced by `amount` (clamped at `0.0`).
    pub fun inset(_ amount: f32) -> RoundedRectangle
    spec { effects no_alloc, no_recursion } {
        let nextRadius: f32 = self.radius > amount ? self.radius - amount : 0.0
        RoundedRectangle(radius: nextRadius, continuous: self.continuous)
    }

    /// SwiftUI-style `.fill(style)` using `some ShapeStyle` (no explicit generic brackets required).
    ///
    /// ```al
    /// let rect = RoundedRectangle(radius: 16.0, continuous: true)
    /// let pill: RoundedRectangle = rect.insetTwice(2.0)
    /// let filled: FilledShape = pill.fill(ColorStyle(rgba: 0x0A84_FFFF), darkMode: false)
    /// expect(filled.radius == 12.0 && filled.paint.color0 == 0x0A84_FFFF)
    /// ```
    pub fun fill(_ style: some ShapeStyle, darkMode: bool = false) -> FilledShape {
        FilledShape(
            sdfKind: self.sdfKind(),
            radius: self.cornerRadius(),
            paint: style.resolvePaint(darkMode: darkMode)
        )
    }
}

/// Compile-time-safe environment key: every key MUST supply a default value (zero missing-Environment crash).
pub protocol EnvironmentKey {
    /// Returns the fallback value used when no ancestor overrides this key.
    fun defaultValue() -> u32
}

/// Accent color environment key with built-in Apple system-blue default.
pub struct AccentColorKey: EnvironmentKey, Sendable {
    /// Zero-size key marker byte.
    pub let marker: u8 = 0
    /// Returns the default Apple system-blue accent color (`0x0A84_FFFF`).
    pub fun defaultValue() -> u32 { 0x0A84_FFFF }
}

/// Animatable value protocol unifying smooth spring and timeline interpolation (including overshoot).
pub protocol Animatable {
    /// Returns the interpolated value between `self` (`progress == 0`) and `target` (`progress == 1`).
    fun interpolated(to target: Self, progress: f32) -> Self
}

suite "al.std.graphics.render.protocols ShapeStyle, InsettableShape, and EnvironmentKey" {
    test "RoundedRectangle.insetTwice default synthesis and some ShapeStyle .fill(style)" {
        let rect = RoundedRectangle(radius: 20.0, continuous: true)
        let inset: RoundedRectangle = rect.insetTwice(3.0)
        let accent = AccentColorKey()
        let filled: FilledShape = inset.fill(ColorStyle(rgba: accent.defaultValue()), darkMode: true)
        let gradPaint: PaintDescriptor = LinearGradientStyle(top: 0x1122_33FF, bottom: 0x4455_66FF).resolvePaint(darkMode: false)
        let adapt = AdaptiveStyle(lightRGBA: 0xFFFF_FFFF, darkRGBA: 0x0000_00FF)
        let lightP: PaintDescriptor = adapt.resolvePaint(darkMode: false)
        let darkP: PaintDescriptor = adapt.resolvePaint(darkMode: true)
        expect(inset.radius == 14.0)
        expect(filled.sdfKind == 2 && filled.paint.kind == 1 && filled.paint.color0 == 0x0A84_FFFF)
        expect(gradPaint.kind == 5 && gradPaint.color0 == 0x1122_33FF && gradPaint.color1 == 0x4455_66FF)
        expect(lightP.color0 == 0xFFFF_FFFF && darkP.color0 == 0x0000_00FF)
    }
}
