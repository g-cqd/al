/// Cross-platform UI surface contract, declarative `WindowSpec`, and frame telemetry (`al.std.ui.window.platform`).
///
/// Unifies macOS Metal GPU, 100% Pure-CPU (`CPUWindow`), hardware WindowServer materials
/// (`WindowStyle.liquidGlass`, `.material`, `.translucentColor`), and Linux Wayland/Vulkan capabilities
/// behind one zero-boilerplate declarative `WindowSpec`.
mod al.std.ui.window.platform

use al.std.graphics.font.font_io
use al.std.graphics.render.window_style
use al.std.ui.window.render_backend
use al.std.ui.core.theme

/// Rendering and windowing backend selector.
pub enum PlatformBackend {
    case macOSMetalAppKit
    case macOSCPUSoftware
    case linuxWaylandVulkan
    case linuxWaylandShm
    case headlessCPU
}

/// Hardware and compositor capabilities exposed by a `PlatformBackend`.
pub struct SurfaceCapabilities {
    pub let maxTextureSize: u32
    pub let synchronousLiveResize: bool
    pub let subpixelTextQuantization: bool
    pub let hiDPI: bool
    pub let targetRefreshHz: u32
}

/// Declarative window geometry, font, backend (`metalGPU` / `cpuSoftware`), and `WindowStyle`
/// (Opaque / Liquid Glass / Vibrancy / Desktop Blur) passed to `UIApp.runSpec`.
pub struct WindowSpec {
    pub let width: f32
    pub let height: f32
    pub let font: FontFamily
    pub let initialTheme: ThemeMode
    pub let backend: u32
    pub let windowStyle: WindowStyle
    pub let nodeCapacity: u32
    pub let commandCapacity: u32
    pub let escapeQuits: bool

    /// Creates a standard Metal GPU opaque desktop window configuration with sensible HIG defaults.
    pub fun desktop(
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
            backend: RenderBackend.metalGPU(),
            windowStyle: WindowStyle.opaque(),
            nodeCapacity: 1024,
            commandCapacity: 4096,
            escapeQuits: true
        )
    }

    /// Creates a macOS 26 Liquid Glass (`NSGlassEffectView`) declarative window configuration.
    pub fun liquidGlass(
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
            escapeQuits: true
        )
    }

    /// Creates a native macOS `NSVisualEffectView` vibrancy window (`MaterialThickness.ultraThin()..ultraThick()`).
    pub fun vibrancy(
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
            escapeQuits: true
        )
    }

    /// Creates a 100% Pure-CPU CoreGraphics window (`RenderBackend.cpuSoftware()`, zero GPU memory).
    pub fun cpu(
        width: f32 = 760.0,
        height: f32 = 520.0,
        style: WindowStyle = WindowStyle.opaque()
    ) -> WindowSpec {
        WindowSpec(
            width: width,
            height: height,
            font: .system,
            initialTheme: .dark,
            backend: RenderBackend.cpuSoftware(),
            windowStyle: style,
            nodeCapacity: 1024,
            commandCapacity: 4096,
            escapeQuits: true
        )
    }
}

/// Runtime presentation telemetry counters (tracks identical-frame GPU skips and command density).
pub struct FrameMetrics {
    pub let presentedFrames: u64
    pub let skippedFrames: u64
    pub let lastCommandCount: u32
    pub let lastNodeCount: u32

    /// Returns an empty zero-initialized metrics snapshot.
    pub fun zero() -> FrameMetrics {
        FrameMetrics(presentedFrames: 0, skippedFrames: 0, lastCommandCount: 0, lastNodeCount: 0)
    }
}

/// Platform runtime capability queries.
pub struct PlatformRuntime {
    /// Returns the active native backend for the current host target.
    pub fun currentBackend() -> PlatformBackend { .macOSMetalAppKit }

    /// Returns static compositor/GPU capabilities for `backend`.
    pub fun capabilities(_ backend: PlatformBackend) -> SurfaceCapabilities {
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
        let desk: WindowSpec = WindowSpec.desktop()
        let glass: WindowSpec = WindowSpec.liquidGlass(clear: true)
        let vib: WindowSpec = WindowSpec.vibrancy(thickness: MaterialThickness.sidebar())
        let cpu: WindowSpec = WindowSpec.cpu(style: WindowStyle.translucentColor(blurRadius: 32.0))
        let mac: SurfaceCapabilities = PlatformRuntime.capabilities(.macOSMetalAppKit)
        let macCPU: SurfaceCapabilities = PlatformRuntime.capabilities(.macOSCPUSoftware)
        desk.backend == RenderBackend.metalGPU()
            && glass.windowStyle.kind == WindowMaterialKind.liquidGlass() && !glass.windowStyle.isOpaque()
            && vib.windowStyle.kind == WindowMaterialKind.systemMaterial()
            && cpu.backend == RenderBackend.cpuSoftware()
            && mac.targetRefreshHz == 120 && macCPU.synchronousLiveResize
    }
}
