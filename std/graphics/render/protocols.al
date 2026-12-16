/// Clean-room SwiftUI-grade protocol-oriented UI primitives for `al.std.ui`:
/// `ShapeStyle`, `Shape`, `InsettableShape`, `Animatable`, `EnvironmentKey`, `EdgeSet`, and `Alignment`.
///
/// Uses `some ShapeStyle` opaque parameter syntax so callers write `RoundedRectangle(radius: 16.0).fill(ColorStyle(...))`
/// without explicit type arguments, while decoupling geometry (`Shape`) from paint (`PaintDescriptor`).
safe mod al.std.graphics.render.protocols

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
pub struct PaintDescriptor {
    pub let kind: u32
    pub let color0: u32
    pub let color1: u32
    pub let blur: f32

    pub fun solid(_ rgba: u32) -> PaintDescriptor {
        PaintDescriptor(kind: 1, color0: rgba, color1: rgba, blur: 0.0)
    }

    pub fun gradient(top: u32, bottom: u32) -> PaintDescriptor {
        PaintDescriptor(kind: 5, color0: top, color1: bottom, blur: 0.0)
    }
}

/// Unified paint protocol (`ColorStyle`, `LinearGradientStyle`, `AdaptiveStyle`).
pub protocol ShapeStyle {
    fun resolvePaint(self, darkMode: bool) -> PaintDescriptor
}

/// Solid RGBA color conforming to `ShapeStyle`.
pub struct ColorStyle: ShapeStyle {
    pub let rgba: u32

    pub fun resolvePaint(self, darkMode: bool) -> PaintDescriptor {
        let _unused: bool = darkMode
        PaintDescriptor.solid(self.rgba)
    }
}

/// Vertical linear gradient conforming to `ShapeStyle`.
pub struct LinearGradientStyle: ShapeStyle {
    pub let top: u32
    pub let bottom: u32

    pub fun resolvePaint(self, darkMode: bool) -> PaintDescriptor {
        let _unused: bool = darkMode
        PaintDescriptor.gradient(top: self.top, bottom: self.bottom)
    }
}

/// Adaptive light/dark semantic color conforming to `ShapeStyle`.
pub struct AdaptiveStyle: ShapeStyle {
    pub let lightRGBA: u32
    pub let darkRGBA: u32

    pub fun resolvePaint(self, darkMode: bool) -> PaintDescriptor {
        PaintDescriptor.solid(darkMode ? self.darkRGBA : self.lightRGBA)
    }
}

/// Result of pairing any `Shape` with any `ShapeStyle` (`shape.fill(style)`).
pub struct FilledShape {
    pub let sdfKind: u32
    pub let radius: f32
    pub let paint: PaintDescriptor
}

/// Resolution-independent vector geometry protocol (`RoundedRectangle`, `Capsule`, `Circle`).
pub protocol Shape {
    fun sdfKind(self) -> u32
    fun cornerRadius(self) -> f32
}

/// Insettable shape protocol with compiler-synthesized default `insetTwice` returning `Self`.
pub protocol InsettableShape: Shape {
    fun inset(self, _ amount: f32) -> Self
    fun insetTwice(self, _ amount: f32) -> Self {
        let once: Self = self.inset(amount)
        once.inset(amount)
    }
}

/// Continuous-corner rounded rectangle (squircle SDF fast path) conforming to `InsettableShape`.
pub struct RoundedRectangle: InsettableShape {
    pub let radius: f32
    pub let continuous: bool = true

    pub fun sdfKind(self) -> u32 { self.continuous ? 2 : 1 }
    pub fun cornerRadius(self) -> f32 { self.radius }

    pub fun inset(self, _ amount: f32) -> RoundedRectangle {
        let nextRadius: f32 = self.radius > amount ? self.radius - amount : 0.0
        RoundedRectangle(radius: nextRadius, continuous: self.continuous)
    }

    /// SwiftUI-style `.fill(style)` using `some ShapeStyle` (no explicit generic brackets required!).
    pub fun fill(self, _ style: some ShapeStyle, darkMode: bool = false) -> FilledShape {
        FilledShape(
            sdfKind: self.sdfKind(),
            radius: self.cornerRadius(),
            paint: style.resolvePaint(darkMode: darkMode)
        )
    }
}

/// Compile-time-safe environment key: every key MUST supply a default value (zero missing-Environment crash!).
pub protocol EnvironmentKey {
    fun defaultValue(self) -> u32
}

/// Accent color environment key with built-in Apple system-blue default.
pub struct AccentColorKey: EnvironmentKey {
    pub let marker: u8 = 0
    pub fun defaultValue(self) -> u32 { 0x0A84_FFFF }
}

/// Animatable value protocol for smooth spring/timeline interpolation.
pub protocol Animatable {
    fun animatableValue(self) -> f32
}

suite "al.std.graphics.render.protocols ShapeStyle, InsettableShape, and EnvironmentKey" {
    test "RoundedRectangle.insetTwice default synthesis and some ShapeStyle .fill(style)" {
        let rect: RoundedRectangle = RoundedRectangle(radius: 20.0, continuous: true)
        let inset: RoundedRectangle = rect.insetTwice(3.0)
        let accent: AccentColorKey = AccentColorKey()
        let filled: FilledShape = inset.fill(ColorStyle(rgba: accent.defaultValue()), darkMode: true)
        inset.radius == 14.0 && filled.sdfKind == 2 && filled.paint.color0 == 0x0A84_FFFF
    }
}
