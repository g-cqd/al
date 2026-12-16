/// Cross-platform UI surface contract, declarative `WindowSpec`, and frame telemetry (`al.std.ui.platform`).
///
/// Mirrors the platform-portability boundary of Zed GPUI and Coffee/Iced: user UI code targets
/// `WindowSpec` and `UIApp`, while macOS AppKit/Metal and future Linux Wayland/Vulkan or `wl_shm`
/// backends implement the same surface capabilities and `DisplayList` presentation contract.
mod al.std.ui.platform

use al.std.ui.font_io
use al.std.ui.theme

/// Rendering and windowing backend selector.
pub enum PlatformBackend {
    case macOSMetalAppKit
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

/// Declarative window geometry, font, and capacity configuration passed to `UIApp.runSpec`.
pub struct WindowSpec {
    pub let width: f32
    pub let height: f32
    pub let font: FontFamily
    pub let initialTheme: ThemeMode
    pub let nodeCapacity: u32
    pub let commandCapacity: u32
    pub let escapeQuits: bool

    /// Creates a standard declarative window configuration with sensible HIG defaults.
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
                    maxTextureSize: 16_384,
                    synchronousLiveResize: true,
                    subpixelTextQuantization: true,
                    hiDPI: true,
                    targetRefreshHz: 120
                )
            }
            case .linuxWaylandVulkan {
                SurfaceCapabilities(
                    maxTextureSize: 16_384,
                    synchronousLiveResize: true,
                    subpixelTextQuantization: true,
                    hiDPI: true,
                    targetRefreshHz: 120
                )
            }
            case .linuxWaylandShm {
                SurfaceCapabilities(
                    maxTextureSize: 4096,
                    synchronousLiveResize: true,
                    subpixelTextQuantization: true,
                    hiDPI: true,
                    targetRefreshHz: 60
                )
            }
            case .headlessCPU {
                SurfaceCapabilities(
                    maxTextureSize: 4096,
                    synchronousLiveResize: false,
                    subpixelTextQuantization: false,
                    hiDPI: false,
                    targetRefreshHz: 60
                )
            }
        }
    }
}

suite "al.std.ui.platform capabilities and WindowSpec" {
    test "macOS Metal and Linux Wayland backends declare full HiDPI and subpixel text support" {
        let spec: WindowSpec = WindowSpec.desktop()
        let mac: SurfaceCapabilities = PlatformRuntime.capabilities(.macOSMetalAppKit)
        let wayland: SurfaceCapabilities = PlatformRuntime.capabilities(.linuxWaylandVulkan)
        let cpu: SurfaceCapabilities = PlatformRuntime.capabilities(.headlessCPU)
        spec.width == 760.0 && spec.height == 520.0
            && mac.synchronousLiveResize && mac.subpixelTextQuantization && mac.targetRefreshHz == 120
            && wayland.synchronousLiveResize && wayland.hiDPI
            && !cpu.synchronousLiveResize
    }
}
