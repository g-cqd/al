/// Cross-platform UI surface contract, declarative `WindowSpec`, and frame telemetry (`al.std.ui.window.platform`).
///
/// Unifies macOS Metal GPU, 100% Pure-CPU (`CPUWindow`), hardware WindowServer materials
/// (`WindowStyle.liquidGlass`, `.material`, `.translucentColor`), and Linux Wayland/Vulkan capabilities
/// behind one zero-boilerplate declarative `WindowSpec`.
///
/// ```al
/// let desk = WindowSpec.desktop()
/// let glass = WindowSpec.liquidGlass(clear: true)
/// desk.backend == RenderBackend.metalGPU && !glass.windowStyle.isOpaque()
/// ```
proven mod al.std.ui.window.platform

use al.std.graphics.font.font_io
use al.std.graphics.render.window_style
use al.std.ui.core.theme
use al.std.ui.window.render_backend

/// Rendering and windowing backend selector.
pub enum PlatformBackend {
    case macOSMetalAppKit
    case macOSCPUSoftware
    case linuxWaylandVulkan
    case linuxWaylandShm
    case headlessCPU
}

/// Hardware and compositor capabilities exposed by a `PlatformBackend`.
pub struct SurfaceCapabilities: Sendable {
    /// Maximum supported 2D texture dimension in pixels.
    pub let maxTextureSize: u32
    /// `true` when window live-resize presents synchronously without visual lag.
    pub let synchronousLiveResize: bool
    /// `true` when text rendering quantizes glyph placement to subpixel positions.
    pub let subpixelTextQuantization: bool
    /// `true` when the display surface supports HiDPI backing scale factors (`>= 2x`).
    pub let hiDPI: bool
    /// Nominal target display refresh rate in Hertz (e.g. `60` or `120`).
    pub let targetRefreshHz: u32
}

/// Declarative window geometry, font, backend (`metalGPU` / `cpuSoftware`), and `WindowStyle`
/// (Opaque / Liquid Glass / Vibrancy / Desktop Blur) passed to `UIApp.runSpec`.
pub struct WindowSpec: Sendable {
    /// Initial window content width in logical points.
    pub let width: f32
    /// Initial window content height in logical points.
    pub let height: f32
    /// Default system or bundled typeface family for text rendering.
    pub let font: FontFamily
    /// Initial dark or light appearance mode.
    pub let initialTheme: ThemeMode
    /// Requested rendering backend (`RenderBackend.metalGPU`, `cpuSoftware()`, or `hybridAdaptive()`).
    pub let backend: u32
    /// Window backdrop material, tint, and blur configuration.
    pub let windowStyle: WindowStyle
    /// Pre-allocated `UIScene` node slot capacity.
    pub let nodeCapacity: u32
    /// Pre-allocated `DisplayList` draw-command slot capacity.
    pub let commandCapacity: u32
    /// Closes the window when Escape is pressed if `true`.
    pub let escapeQuits: bool
    /// Platform window chrome mask (`NSWindow.StyleMask`, default `15` = titled+closable+miniaturizable+resizable).
    pub let styleMask: u64
    /// Enables a transparent full-size-content titlebar when `true`.
    pub let transparentTitlebar: bool

    /// Creates a standard Metal GPU opaque desktop window configuration with sensible HIG defaults.
    pub static fun desktop(
        width: f32 = 760.0,
        height: f32 = 520.0,
        font: FontFamily = .system,
        initialTheme: ThemeMode = .dark
    ) -> WindowSpec {
        WindowSpec(
            width: width,
            height: height,
            font: font,
            initialTheme: initialTheme,
            backend: RenderBackend.metalGPU,
            windowStyle: WindowStyle.opaque(),
            nodeCapacity: 1024,
            commandCapacity: 4096,
            escapeQuits: true,
            styleMask: 15,
            transparentTitlebar: false
        )
    }

    /// Creates a macOS 26 Liquid Glass (`NSGlassEffectView`) declarative window configuration.
    pub static fun liquidGlass(
        width: f32 = 760.0,
        height: f32 = 520.0,
        clear: bool = false,
        backend: u32 = 0
    ) -> WindowSpec {
        WindowSpec(
            width: width,
            height: height,
            font: .system,
            initialTheme: .dark,
            backend: backend,
            windowStyle: WindowStyle.liquidGlass(clear: clear),
            nodeCapacity: 1024,
            commandCapacity: 4096,
            escapeQuits: true,
            styleMask: 15,
            transparentTitlebar: false
        )
    }

    /// Creates a native macOS `NSVisualEffectView` vibrancy window (`MaterialThickness.ultraThin..ultraThick()`).
    pub static fun vibrancy(
        width: f32 = 760.0,
        height: f32 = 520.0,
        thickness: u32 = 21,
        backend: u32 = 0
    ) -> WindowSpec {
        WindowSpec(
            width: width,
            height: height,
            font: .system,
            initialTheme: .dark,
            backend: backend,
            windowStyle: WindowStyle.material(thickness),
            nodeCapacity: 1024,
            commandCapacity: 4096,
            escapeQuits: true,
            styleMask: 15,
            transparentTitlebar: false
        )
    }

    /// Creates a 100% Pure-CPU CoreGraphics window (`RenderBackend.cpuSoftware`, zero GPU memory).
    pub static fun cpu(
        width: f32 = 760.0,
        height: f32 = 520.0,
        style: WindowStyle = WindowStyle.opaque()
    ) -> WindowSpec {
        WindowSpec(
            width: width,
            height: height,
            font: .system,
            initialTheme: .dark,
            backend: RenderBackend.cpuSoftware,
            windowStyle: style,
            nodeCapacity: 1024,
            commandCapacity: 4096,
            escapeQuits: true,
            styleMask: 15,
            transparentTitlebar: false
        )
    }
}

/// Runtime presentation telemetry counters (tracks identical-frame GPU skips and command density).
pub struct FrameMetrics: Sendable {
    /// Total number of rendered frames presented to the surface.
    pub let presentedFrames: u64
    /// Total number of identical frames skipped via content-hash deduplication.
    pub let skippedFrames: u64
    /// Number of draw commands emitted during the most recent frame.
    pub let lastCommandCount: u32
    /// Number of UI scene nodes built during the most recent frame.
    pub let lastNodeCount: u32

    /// Returns an empty zero-initialized metrics snapshot.
    pub static fun zero() -> FrameMetrics
    spec {
        effects no_alloc, no_recursion
        ensures result.presentedFrames == 0 && result.skippedFrames == 0 && result.lastCommandCount == 0 && result.lastNodeCount == 0
    } {
        FrameMetrics(presentedFrames: 0, skippedFrames: 0, lastCommandCount: 0, lastNodeCount: 0)
    }
}

/// Platform runtime capability queries.
pub struct PlatformRuntime: Sendable {
    /// Returns the compile-time default native backend for the active `Target.os`.
    pub static fun currentBackend() -> PlatformBackend {
        switch Target.os {
            case .macOS { .macOSMetalAppKit }
            case .iOS { .macOSMetalAppKit }
            default { .linuxWaylandVulkan }
        }
    }

    /// Returns static compositor/GPU capabilities for `backend`.
    pub static fun capabilities(_ backend: PlatformBackend) -> SurfaceCapabilities {
        switch backend {
            case .macOSMetalAppKit {
                SurfaceCapabilities(
                    maxTextureSize: 16_384, synchronousLiveResize: true,
                    subpixelTextQuantization: true, hiDPI: true, targetRefreshHz: 120
                )
            }
            case .macOSCPUSoftware {
                SurfaceCapabilities(
                    maxTextureSize: 4096, synchronousLiveResize: true,
                    subpixelTextQuantization: true, hiDPI: true, targetRefreshHz: 120
                )
            }
            case .linuxWaylandVulkan {
                SurfaceCapabilities(
                    maxTextureSize: 16_384, synchronousLiveResize: true,
                    subpixelTextQuantization: true, hiDPI: true, targetRefreshHz: 120
                )
            }
            case .linuxWaylandShm {
                SurfaceCapabilities(
                    maxTextureSize: 4096, synchronousLiveResize: true,
                    subpixelTextQuantization: true, hiDPI: true, targetRefreshHz: 60
                )
            }
            case .headlessCPU {
                SurfaceCapabilities(
                    maxTextureSize: 4096, synchronousLiveResize: false,
                    subpixelTextQuantization: false, hiDPI: false, targetRefreshHz: 60
                )
            }
        }
    }
}

suite "al.std.ui.window.platform capabilities and WindowSpec" {
    test "WindowSpec supports Metal GPU, Pure-CPU, Liquid Glass, and Vibrancy presets cleanly" {
        let desk = WindowSpec.desktop()
        let glass = WindowSpec.liquidGlass(clear: true)
        let vib = WindowSpec.vibrancy(thickness: MaterialThickness.sidebar)
        let cpu = WindowSpec.cpu(style: WindowStyle.translucentColor(blurRadius: 32.0))
        let mac: SurfaceCapabilities = PlatformRuntime.capabilities(.macOSMetalAppKit)
        let macCPU: SurfaceCapabilities = PlatformRuntime.capabilities(.macOSCPUSoftware)
        expect(desk.backend == RenderBackend.metalGPU)
        expect(glass.windowStyle.kind == WindowMaterialKind.liquidGlass)
        expect(!glass.windowStyle.isOpaque())
        expect(vib.windowStyle.kind == WindowMaterialKind.systemMaterial)
        expect(cpu.backend == RenderBackend.cpuSoftware)
        expect(mac.targetRefreshHz == 120)
        expect(macCPU.synchronousLiveResize)
    }
}
