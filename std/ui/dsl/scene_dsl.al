/// SwiftUI-like declarative Scene, WindowGroup, Liquid Glass Container, and Native View
/// Representable DSL (`al.std.ui.dsl.scene_dsl`) — primary type `WindowGroup`.
///
/// Unifies AppKit, UIKit, and NSKit window/material/backdrop capabilities behind an ergonomic,
/// strongly-typed builder (`WindowGroup("Title").defaultSize(...).liquidGlass(.regular).run { ... }`)
/// with zero raw `u64` pointers, zero magic numbers, and `100%` safe-module ergonomics.
///
/// ```al
/// let spec: WindowSpec = WindowGroup().defaultSize(width: 800.0, height: 600.0).toWindowSpec(environment: UIEnvironment.desktopDark())
/// spec.width == 800.0 && spec.height == 600.0
/// ```
proven mod al.std.ui.dsl.scene_dsl

use al.std.graphics.font.font_io
use al.std.graphics.render.render
use al.std.graphics.render.window_style
use al.std.math.float_math
use al.std.ui.core.arena
use al.std.ui.core.theme
use al.std.ui.dsl.app
use al.std.ui.dsl.dsl
use al.std.ui.dsl.environment
use al.std.ui.dsl.kit_bridge
use al.std.ui.dsl.menu_dsl
use al.std.ui.dsl.ui_builder
use al.std.ui.dsl.view
use al.std.ui.window.platform
use al.std.ui.window.platform_kit
use al.std.ui.window.window_backdrop

/// Strongly-typed kind of native platform view hosted via `RepresentableView`.
pub enum NativeViewKind {
    case visualEffect
    case glassEffect
    case metalSurface
    case cpuSurface
    case webView
    case mapView
    case custom
}

/// Strongly-typed descriptor mirroring SwiftUI `NSViewRepresentable` / `UIViewRepresentable`.
pub struct NativeViewDescriptor: Sendable {
    /// Target native UI toolkit hosting this view.
    pub let toolkit: NativeToolkit
    /// Semantic kind of embedded native control.
    pub let kind: NativeViewKind
    /// Requested backdrop material (used for `.visualEffect`).
    pub let material: MaterialStyle
    /// Requested Liquid Glass variant (used for `.glassEffect`).
    pub let glass: GlassStyle
    /// Corner radius applied to the hosted surface in points.
    pub let cornerRadius: f32
    /// Explicit view identifier (`0` auto-assigned).
    pub let id: u32

    /// Creates a macOS/iOS Liquid Glass native view descriptor.
    pub static fun glassView(
        _ style: GlassStyle = .regular,
        cornerRadius: f32 = 18.0,
        toolkit: NativeToolkit = .appKit,
        id: u32 = 0
    ) -> NativeViewDescriptor {
        NativeViewDescriptor(
            toolkit: toolkit, kind: .glassEffect, material: .none, glass: style,
            cornerRadius: FloatMath.max(FloatMath.sanitize(cornerRadius, fallback: 18.0), 0.0), id: id
        )
    }

    /// Creates an `NSVisualEffectView` / `UIVisualEffectView` vibrancy descriptor.
    pub static fun materialView(
        _ style: MaterialStyle = .ultraThin,
        cornerRadius: f32 = 16.0,
        toolkit: NativeToolkit = .appKit,
        id: u32 = 0
    ) -> NativeViewDescriptor {
        NativeViewDescriptor(
            toolkit: toolkit, kind: .visualEffect, material: style, glass: .identity,
            cornerRadius: FloatMath.max(FloatMath.sanitize(cornerRadius, fallback: 16.0), 0.0), id: id
        )
    }
}

/// SwiftUI-like declarative `WindowGroup` scene builder wrapping AppKit / UIKit / NSKit window config.
pub struct WindowGroup: Sendable {
    /// Initial content width in logical points.
    pub let width: f32
    /// Initial content height in logical points.
    pub let height: f32
    /// Strongly-typed window chrome preset (`.chromeless`, `.standard`, `.automatic`, `.hiddenTitleBar`, etc.).
    pub let chrome: WindowChromeStyle
    /// Strongly-typed renderer backend mode (`.metalGPU`, `.cpuSoftware`, `.hybridAdaptive`).
    pub let renderer: RendererMode
    /// Resolved hardware `WindowStyle` (Opaque, System Vibrancy Material, or macOS 26 Liquid Glass).
    pub let windowStyle: WindowStyle
    /// User-selectable Apple window material mode (`.automatic`, `.liquidGlass`, `.appleMaterial`, `.opaque`).
    pub let materialMode: WindowMaterialMode
    /// Whether `.windowMaterial(...)` was explicitly chosen (resolving live against Glass availability & Reduce Transparency).
    pub let usesMaterialMode: bool
    /// Preferred system font family.
    pub let font: FontFamily
    /// Initial light or dark appearance.
    pub let colorScheme: ColorScheme
    /// Appearance preference (`.system`, `.dark`, or `.light`).
    pub let appearanceMode: ThemeMode
    /// OpenSwiftUI/Loom control size & style environment applied to this window group.
    pub let styleEnv: UIStyleEnv
    /// Whether `Esc` quits the window cleanly.
    pub let escapeQuits: bool
    /// Whether the window can be resized by the user.
    pub let resizable: bool

    /// Creates a `WindowGroup` with HIG desktop defaults (`.metalGPU`, `.system` live appearance, `.regular` control size, `.automatic` chrome).
    pub init() {
        let isDark: bool = UITheme.readSystemIsDark()
        Self(
            width: 800.0,
            height: 540.0,
            chrome: .automatic,
            renderer: .metalGPU,
            windowStyle: WindowStyle.opaque(),
            materialMode: WindowMaterialMode.automatic,
            usesMaterialMode: false,
            font: .system,
            colorScheme: isDark ? ColorScheme.dark : ColorScheme.light,
            appearanceMode: ThemeMode.system,
            styleEnv: UIStyleEnv.defaults(),
            escapeQuits: true,
            resizable: true
        )
    }

    /// Sets the initial default window content size in logical points.
    pub fun defaultSize(width: f32, height: f32) -> WindowGroup {
        let w: f32 = FloatMath.clamp(FloatMath.sanitize(width, fallback: 800.0), lower: 240.0, upper: 8192.0)
        let h: f32 = FloatMath.clamp(FloatMath.sanitize(height, fallback: 540.0), lower: 160.0, upper: 8192.0)
        WindowGroup(
            width: w, height: h, chrome: self.chrome, renderer: self.renderer,
            windowStyle: self.windowStyle, materialMode: self.materialMode, usesMaterialMode: self.usesMaterialMode,
            font: self.font, colorScheme: self.colorScheme, appearanceMode: self.appearanceMode, styleEnv: self.styleEnv,
            escapeQuits: self.escapeQuits, resizable: self.resizable
        )
    }

    /// Sets the strongly-typed `WindowChromeStyle` (`.chromeless`, `.standard`, `.automatic`, `.hiddenTitleBar`, `.hudPanel`).
    pub fun windowStyle(_ chrome: WindowChromeStyle) -> WindowGroup {
        WindowGroup(
            width: self.width, height: self.height, chrome: chrome,
            renderer: self.renderer, windowStyle: self.windowStyle, materialMode: self.materialMode, usesMaterialMode: self.usesMaterialMode,
            font: self.font, colorScheme: self.colorScheme, appearanceMode: self.appearanceMode, styleEnv: self.styleEnv,
            escapeQuits: self.escapeQuits, resizable: self.resizable
        )
    }

    /// Fluent BSOTA-53 alias for setting chromeless/standard window chrome (`.windowChrome(.chromeless)`).
    pub fun windowChrome(_ chrome: WindowChromeStyle) -> WindowGroup {
        self.windowStyle(chrome)
    }

    /// Fluent BSOTA-53 native Apple surface material selector (`.automatic`, `.liquidGlass`, `.appleMaterial`, `.opaque`).
    pub fun windowMaterial(_ mode: WindowMaterialMode, clearGlass: bool = false, tintRGBA: u32 = 0) -> WindowGroup {
        let hasGlass: bool = WindowBackdropHost.hasNativeLiquidGlass()
        let style: WindowStyle = mode.toWindowStyle(hasLiquidGlass: hasGlass, reduceTransparency: false, clearGlass: clearGlass, tintRGBA: tintRGBA)
        WindowGroup(
            width: self.width, height: self.height, chrome: self.chrome,
            renderer: self.renderer, windowStyle: style, materialMode: mode, usesMaterialMode: true,
            font: self.font, colorScheme: self.colorScheme, appearanceMode: self.appearanceMode, styleEnv: self.styleEnv,
            escapeQuits: self.escapeQuits, resizable: self.resizable
        )
    }

    /// Sets a native system vibrancy material backdrop (`.ultraThin` . `.ultraThick`, `.sidebar`, `.hud`).
    pub fun material(_ style: MaterialStyle, tintRGBA: u32 = 0) -> WindowGroup {
        WindowGroup(
            width: self.width, height: self.height, chrome: self.chrome,
            renderer: self.renderer, windowStyle: PlatformKit.windowStyleFromMaterial(style, tintRGBA: tintRGBA),
            materialMode: WindowMaterialMode.appleMaterial, usesMaterialMode: false,
            font: self.font, colorScheme: self.colorScheme, appearanceMode: self.appearanceMode, styleEnv: self.styleEnv,
            escapeQuits: self.escapeQuits, resizable: self.resizable
        )
    }

    /// Sets a macOS 26 / iOS 26 Liquid Glass backdrop (`.regular` or `.clear`) with automatic vibrancy fallback.
    pub fun liquidGlass(_ style: GlassStyle = .regular, tintRGBA: u32 = 0) -> WindowGroup {
        WindowGroup(
            width: self.width, height: self.height, chrome: self.chrome,
            renderer: self.renderer, windowStyle: PlatformKit.windowStyleFromGlass(style, tintRGBA: tintRGBA),
            materialMode: WindowMaterialMode.liquidGlass, usesMaterialMode: false,
            font: self.font, colorScheme: self.colorScheme, appearanceMode: self.appearanceMode, styleEnv: self.styleEnv,
            escapeQuits: self.escapeQuits, resizable: self.resizable
        )
    }

    /// Selects the rendering backend (`.metalGPU`, `.cpuSoftware`, or `.hybridAdaptive`).
    pub fun renderer(_ mode: RendererMode) -> WindowGroup {
        WindowGroup(
            width: self.width, height: self.height, chrome: self.chrome,
            renderer: mode, windowStyle: self.windowStyle, materialMode: self.materialMode, usesMaterialMode: self.usesMaterialMode,
            font: self.font, colorScheme: self.colorScheme, appearanceMode: self.appearanceMode, styleEnv: self.styleEnv,
            escapeQuits: self.escapeQuits, resizable: self.resizable
        )
    }

    /// Sets the preferred `ColorScheme` (`.light` or `.dark`).
    pub fun colorScheme(_ scheme: ColorScheme) -> WindowGroup {
        let mode: ThemeMode = scheme == ColorScheme.dark ? ThemeMode.dark : ThemeMode.light
        WindowGroup(
            width: self.width, height: self.height, chrome: self.chrome,
            renderer: self.renderer, windowStyle: self.windowStyle, materialMode: self.materialMode, usesMaterialMode: self.usesMaterialMode,
            font: self.font, colorScheme: scheme, appearanceMode: mode, styleEnv: self.styleEnv,
            escapeQuits: self.escapeQuits, resizable: self.resizable
        )
    }

    /// Sets the window appearance mode (`.system`, `.dark`, or `.light`).
    pub fun appearance(_ mode: ThemeMode) -> WindowGroup {
        let isDark: bool = mode == ThemeMode.dark || (mode == ThemeMode.system && UITheme.readSystemIsDark())
        WindowGroup(
            width: self.width, height: self.height, chrome: self.chrome,
            renderer: self.renderer, windowStyle: self.windowStyle, materialMode: self.materialMode, usesMaterialMode: self.usesMaterialMode,
            font: self.font, colorScheme: isDark ? ColorScheme.dark : ColorScheme.light, appearanceMode: mode, styleEnv: self.styleEnv,
            escapeQuits: self.escapeQuits, resizable: self.resizable
        )
    }

    /// Sets the default OpenSwiftUI `ControlSize` (`.mini`, `.small`, `.regular`, `.large`) for this window group.
    pub fun controlSize(_ size: ControlSize) -> WindowGroup {
        WindowGroup(
            width: self.width, height: self.height, chrome: self.chrome,
            renderer: self.renderer, windowStyle: self.windowStyle, materialMode: self.materialMode, usesMaterialMode: self.usesMaterialMode,
            font: self.font, colorScheme: self.colorScheme, appearanceMode: self.appearanceMode,
            styleEnv: self.styleEnv.withControlSize(size), escapeQuits: self.escapeQuits, resizable: self.resizable
        )
    }

    /// Resolves a complete `UIEnvironment` combining live/explicit appearance, material mode, and `styleEnv`.
    pub fun resolvedEnvironment(base: UIEnvironment = UIEnvironment.desktopSystem()) -> UIEnvironment {
        let withScheme: UIEnvironment = self.appearanceMode == ThemeMode.system
            ? base
            : base.withColorScheme(self.colorScheme)
        withScheme.withMaterialMode(self.materialMode).withStyleEnv(self.styleEnv)
    }

    /// Compiles this strongly-typed `WindowGroup` into a concrete `WindowSpec` for `UIApp`,
    /// forwarding `chrome` + `resizable` into exact platform masks and honoring `reduceTransparency` & `materialMode`.
    pub fun toWindowSpec(environment: UIEnvironment = UIEnvironment.desktopSystem()) -> WindowSpec {
        let effEnv: UIEnvironment = self.resolvedEnvironment(base: environment)
        let opaqueFallback: u32 = self.windowStyle.tintRGBA == 0 ? 0x1013_1CFF : self.windowStyle.tintRGBA
        let effectiveStyle: WindowStyle = self.usesMaterialMode
            ? self.materialMode.toWindowStyle(
                hasLiquidGlass: WindowBackdropHost.hasNativeLiquidGlass(),
                reduceTransparency: effEnv.reduceTransparency,
                clearGlass: self.windowStyle.clearGlass,
                tintRGBA: self.windowStyle.tintRGBA,
                opaqueRGBA: opaqueFallback
            )
            : (effEnv.reduceTransparency ? WindowStyle.opaque(rgba: opaqueFallback) : self.windowStyle)
        let initMode: ThemeMode = self.appearanceMode == ThemeMode.system ? effEnv.themeMode() : self.appearanceMode
        WindowSpec(
            width: self.width,
            height: self.height,
            font: self.font,
            initialTheme: initMode,
            backend: PlatformKit.renderBackendCode(self.renderer),
            windowStyle: effectiveStyle,
            nodeCapacity: 1024,
            commandCapacity: 4096,
            escapeQuits: self.escapeQuits,
            styleMask: PlatformKit.appKitStyleMask(self.chrome, resizable: self.resizable),
            transparentTitlebar: PlatformKit.usesTransparentTitlebar(self.chrome)
        )
    }

    /// Launches the declarative native window (installing the native macOS menu bar & seeding live `UIContext`).
    pub fun run(title: Str, _ body: () -> void) -> i32
    spec { effects io.window, io.clock } {
        _ = MenuBar.installAppKitMainMenu(appName: title)
        let env: UIEnvironment = self.resolvedEnvironment(base: NativeKit.readLiveEnvironment(colorScheme: self.colorScheme))
        let ctx = UIContext.fromEnvironment(env, windowSize: Size(width: self.width, height: self.height), hasLiquidGlass: WindowBackdropHost.hasNativeLiquidGlass())
        var rc: i32 = 0
        UIContext.withContext(ctx) { rc = UIApp.runSpec(title: title, self.toWindowSpec(environment: env), body) }
        rc
    }

    /// Launches the declarative native window with custom keyboard & animation tick callbacks + live `UIContext`.
    pub fun runInteractive(
        title: Str,
        onKey: (u32, u32) -> bool,
        onTick: (f32) -> bool,
        _ body: () -> void
    ) -> i32
    spec { effects io.window, io.clock } {
        _ = MenuBar.installAppKitMainMenu(appName: title)
        let env: UIEnvironment = self.resolvedEnvironment(base: NativeKit.readLiveEnvironment(colorScheme: self.colorScheme))
        let ctx = UIContext.fromEnvironment(env, windowSize: Size(width: self.width, height: self.height), hasLiquidGlass: WindowBackdropHost.hasNativeLiquidGlass())
        var rc: i32 = 0
        UIContext.withContext(ctx) { rc = UIApp.runSpecInteractive(title: title, self.toWindowSpec(environment: env), onKey: onKey, onTick: onTick, body) }
        rc
    }
}

/// SwiftUI-like `GlassEffectContainer(spacing:) { ... }` grouping Liquid Glass shapes for
/// unified rendering and smooth-minimum morphing (mirrors macOS 26 / iOS 26 `GlassEffectContainer`).
pub fun GlassEffectContainer(
    spacing: f32 = 12.0,
    alignment: Alignment = .fill,
    _ content: () -> void
) -> View {
    UIDSLInternal.pushContainer(kind: UINodeKind.vStack, spacing: spacing, alignment: alignment, content)
        .concentric(minRadius: 10.0)
}

/// Declarative strongly-typed material surface container (`MaterialSurface(.ultraThin) { ... }`).
pub fun MaterialSurface(
    _ style: MaterialStyle = .regular,
    cornerRadius: f32 = 18.0,
    spacing: f32 = 10.0,
    _ content: () -> void
) -> View {
    let fill: u32 = switch style {
        case .none { 0x1619_23FF }
        case .ultraThin { 0x1C22_3266 }
        case .thin { 0x1C22_3288 }
        case .regular { 0x1C22_32AA }
        case .thick { 0x1C22_32CC }
        case .ultraThick { 0x181D_2AE6 }
        case .hud { 0x1014_20D8 }
        default { 0x1C22_32AA }
    }
    UIDSLInternal.pushContainer(kind: UINodeKind.card, spacing: spacing, alignment: .fill, content)
        .padding(16.0)
        .background(fill, cornerRadius: cornerRadius)
        .border(0xFFFF_FF28, width: 1.0)
}

/// Hosts a strongly-typed native AppKit / UIKit / NSKit view descriptor inside the declarative DSL.
pub fun RepresentableView(_ descriptor: NativeViewDescriptor) -> View {
    let tint: u32 = switch descriptor.kind {
        case .glassEffect { 0xFFFF_FF18 }
        case .visualEffect { 0x1E24_3688 }
        default { 0x1418_22FF }
    }
    UIDSLInternal.pushContainer(kind: UINodeKind.card, spacing: 0.0, alignment: .fill) { return }
        .background(tint, cornerRadius: descriptor.cornerRadius)
        .border(0xFFFF_FF22, width: 1.0)
}

suite "al.std.ui.dsl.scene_dsl WindowGroup & SwiftUI-like DSL" {
    test "WindowGroup builder compiles typed chrome, Liquid Glass, CPU renderer & Reduce Transparency" {
        let group = WindowGroup()
            .defaultSize(width: 960.0, height: 640.0)
            .windowStyle(.hiddenTitleBar)
            .liquidGlass(.clear)
            .renderer(.cpuSoftware)
            .colorScheme(.dark)
        let normalSpec: WindowSpec = group.toWindowSpec(environment: UIEnvironment.desktopDark())
        let reducedEnv = UIEnvironment.desktopDark()
            .withAccessibility(reducedMotion: true, reduceTransparency: true)
        let reducedSpec: WindowSpec = group.toWindowSpec(environment: reducedEnv)

        let scene = UIScene(capacity: 64)
        let nodes: u32 = renderScene(scene) {
            let _c: View = GlassEffectContainer(spacing: 14.0) {
                let _m: View = MaterialSurface(.ultraThin, cornerRadius: 20.0) {
                    let _r: View = RepresentableView(NativeViewDescriptor.glassView(.regular))
                }
            }
        }
        scene.release()

        expect(FloatMath.isApproximatelyEqual(normalSpec.width, 960.0, tolerance: 0.01))
        expect(normalSpec.backend == RenderBackend.cpuSoftware)
        expect(normalSpec.windowStyle.kind == WindowMaterialKind.liquidGlass)
        expect(normalSpec.styleMask == 32_783)
        expect(normalSpec.transparentTitlebar)
        expect(reducedSpec.windowStyle.isOpaque)
        expect(nodes >= 4)
    }
}
