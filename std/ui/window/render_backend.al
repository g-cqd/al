/// Interchangeable & Hybrid-Adaptive UI Rendering Backend (`al.std.ui.window.render_backend`) —
/// unifies the Metal GPU backend (`NativeWindow`) and Pure-CPU backend (`CPUWindow` / `Framebuffer`)
/// behind one shared `DisplayList` + `WindowStyle` + `SurfaceMaterial` contract so apps and transitions
/// can run purely on CPU, purely on Metal GPU, or switch/combine backends per workload for optimal
/// latency, memory footprint, and 120 Hz ProMotion throughput.
mod al.std.ui.window.render_backend

use al.std.graphics.font.font_raster
use al.std.graphics.render.cpu_backdrop
use al.std.graphics.render.raster
use al.std.graphics.render.render
use al.std.graphics.render.window_style
use al.std.math.float_math
use al.std.math.geometry
use al.std.ui.core.input
use al.std.ui.window.cpu_window
use al.std.ui.window.window
use al.std.ui.window.window_backdrop

/// Rendering backend selector (`0 = metalGPU`, `1 = cpuSoftware`, `2 = hybridAdaptive`).
pub struct RenderBackend: Sendable {
    /// Hardware-accelerated Apple Metal GPU pipeline (`120 Hz` animations, high primitive counts).
    pub static let metalGPU: u32 = 0
    /// 100% Pure-CPU CoreGraphics `Framebuffer` pipeline (zero Metal/GPU allocation, deterministic readback).
    pub static let cpuSoftware: u32 = 1
    /// Hybrid-adaptive policy selecting Metal GPU or Pure-CPU per workload/transition characteristics.
    pub static let hybridAdaptive: u32 = 2
}

/// Workload descriptor used by `RenderPolicy` to pick the most efficient backend for a frame or pass.
pub struct RenderWorkload: Sendable {
    /// `true` when active spring or transition animations require high-frequency redraws.
    pub let isAnimating: bool
    /// Number of draw commands recorded in the current frame's `DisplayList`.
    pub let commandCount: u32
    /// Physical surface area in pixels (`width * height`).
    pub let pixelArea: u64
    /// `true` when deterministic CPU pixel readback is required for this frame.
    pub let needsPixelReadback: bool
    /// `true` when running under strict low-memory constraints.
    pub let lowMemoryMode: bool

    /// Creates a workload snapshot for backend optimization decisions.
    pub static fun describe(
        isAnimating: bool = false, commandCount: u32 = 0, pixelArea: u64 = 0,
        needsPixelReadback: bool = false, lowMemoryMode: bool = false
    ) -> RenderWorkload {
        RenderWorkload(
            isAnimating: isAnimating, commandCount: commandCount, pixelArea: pixelArea,
            needsPixelReadback: needsPixelReadback, lowMemoryMode: lowMemoryMode
        )
    }
}

/// Cost-model selector choosing the optimal execution backend (`metalGPU` vs `cpuSoftware`) per pass.
pub struct RenderPolicy: Sendable {
    /// Selects the optimal backend (`RenderBackend.metalGPU` or `RenderBackend.cpuSoftware`) for `workload`:
    /// - Deterministic pixel readback / optical CPU readback (`needsPixelReadback`) -> CPU (avoids GPU stall).
    /// - Strict low-memory budget without active high-FPS animation -> CPU (avoids Metal/IOAccelerator RSS).
    /// - Active 120 Hz animations, large Retina surfaces (`>= 1.2M px`), or dense draw lists (`>= 96 cmds`) -> Metal GPU.
    /// - Static / lightweight frames -> CPU software rasterizer.
    ///
    /// ```al
    /// let anim: RenderWorkload = RenderWorkload.describe(
    ///     isAnimating: true, commandCount: 16, pixelArea: 500_000,
    ///     needsPixelReadback: false, lowMemoryMode: false
    /// )
    /// let snap: RenderWorkload = RenderWorkload.describe(
    ///     isAnimating: false, commandCount: 16, pixelArea: 2_000_000,
    ///     needsPixelReadback: true, lowMemoryMode: false
    /// )
    /// RenderPolicy.select(RenderBackend.hybridAdaptive, workload: anim) == RenderBackend.metalGPU
    ///     && RenderPolicy.select(RenderBackend.hybridAdaptive, workload: snap) == RenderBackend.cpuSoftware
    /// ```
    pub static fun select(_ requested: u32, workload: RenderWorkload) -> u32 {
        if requested == RenderBackend.metalGPU {
            return RenderBackend.metalGPU
        }
        if requested == RenderBackend.cpuSoftware {
            return RenderBackend.cpuSoftware
        }
        if workload.needsPixelReadback {
            return RenderBackend.cpuSoftware
        }
        if workload.lowMemoryMode && !workload.isAnimating {
            return RenderBackend.cpuSoftware
        }
        if workload.isAnimating || workload.commandCount >= 96 || workload.pixelArea >= 1_200_000 {
            return RenderBackend.metalGPU
        }
        RenderBackend.cpuSoftware
    }
}

/// Unified interchangeable window surface supporting BOTH `RenderBackend.metalGPU` AND `RenderBackend.cpuSoftware`
/// with shared `WindowStyle` (Sunset/AemiFX backdrop), `DisplayList`, `FontAtlas`, and 120 Hz ProMotion timing.
pub linear struct RenderSurface {
    /// Active resolved backend discriminator (`RenderBackend.metalGPU` or `RenderBackend.cpuSoftware`).
    pub let backend: u32
    let gpuWindow: NativeWindow
    let cpuWindow: CPUWindow
    let backdrop: WindowBackdropHost

    /// Opens a live macOS window on the chosen `backend` (`metalGPU` or `cpuSoftware`) with `WindowStyle`.
    pub static fun open(
        title: Str, width: f32, height: f32,
        backend: u32 = 0, style: WindowStyle = WindowStyle.opaque(), maxCommands: u32 = 4096,
        styleMask: u64 = 15, transparentTitlebar: bool = false
    ) -> RenderSurface
    spec { effects io<window> } {
        let resolved: u32 = backend == RenderBackend.cpuSoftware ? RenderBackend.cpuSoftware : RenderBackend.metalGPU
        if resolved == RenderBackend.cpuSoftware {
            let cw: CPUWindow = CPUWindow.open(
                title: title, width: width, height: height, style: style,
                styleMask: styleMask, transparentTitlebar: transparentTitlebar
            )
            return RenderSurface(backend: resolved, gpuWindow: NativeWindow.invalidHandle(), cpuWindow: cw, backdrop: WindowBackdropHost())
        }
        let gw: NativeWindow = NativeWindow.open(
            title: title, width: width, height: height, maxCommands: maxCommands,
            styleMask: styleMask, transparentTitlebar: transparentTitlebar
        )
        let bd: WindowBackdropHost = WindowBackdropHost()
        if gw.isValid() {
            unsafe { bd.apply(style, nsWindow: unsafe { gw.rawNSWindow() }, contentLayer: unsafe { gw.rawMetalLayer() }) }
        }
        RenderSurface(backend: resolved, gpuWindow: gw, cpuWindow: CPUWindow.invalidHandle(), backdrop: bd)
    }

    /// Returns `true` if the underlying window backend initialized cleanly.
    pub fun isValid() -> bool {
        self.backend == RenderBackend.cpuSoftware ? self.cpuWindow.isValid() : self.gpuWindow.isValid()
    }

    /// Returns `true` while the window stays visible on screen.
    pub fun isOpen() -> bool {
        self.backend == RenderBackend.cpuSoftware ? self.cpuWindow.isOpen() : self.gpuWindow.isOpen()
    }

    /// Current logical content size in points.
    pub fun contentSize() -> Size {
        self.backend == RenderBackend.cpuSoftware ? self.cpuWindow.contentSize() : self.gpuWindow.contentSize()
    }

    /// Current Retina backing scale (`1.0..4.0`).
    pub fun backingScale() -> f32 {
        self.backend == RenderBackend.cpuSoftware ? self.cpuWindow.backingScale() : self.gpuWindow.backingScale()
    }

    /// Active display refresh rate in Hz (`120.0` ProMotion, `60.0` standard).
    pub fun refreshRateHz() -> f32 {
        self.backend == RenderBackend.cpuSoftware ? self.cpuWindow.refreshRateHz() : self.gpuWindow.refreshRateHz()
    }

    /// Native display frame interval in seconds (`1.0 / refreshRateHz()`).
    pub fun frameInterval() -> f64 {
        self.backend == RenderBackend.cpuSoftware ? self.cpuWindow.frameInterval() : self.gpuWindow.frameInterval()
    }

    /// Applies Sunset / AemiFX `WindowStyle` (materials, Liquid Glass, custom window blur) on EITHER backend!
    pub fun setWindowStyle(_ style: WindowStyle) {
        if self.backend == RenderBackend.cpuSoftware {
            self.cpuWindow.setWindowStyle(style)
        } else if self.gpuWindow.isValid() {
            unsafe { self.backdrop.apply(style, nsWindow: unsafe { self.gpuWindow.rawNSWindow() }, contentLayer: unsafe { self.gpuWindow.rawMetalLayer() }) }
        }
    }

    /// Binds a `FontAtlas` for hardware GPU rendering (no-op on pure CPU, which reads `FontAtlas` directly).
    pub fun setFontAtlas(_ atlas: FontAtlas) -> bool {
        self.backend == RenderBackend.cpuSoftware ? true : self.gpuWindow.setFontAtlas(atlas)
    }

    /// Synchronizes newly rasterized glyphs in `atlas` to the Metal GPU (zero-cost no-op on pure CPU).
    pub fun syncFontAtlas(_ atlas: FontAtlas) {
        if self.backend != RenderBackend.cpuSoftware {
            self.gpuWindow.syncFontAtlas(atlas)
        }
    }

    /// Presents a `DisplayList` through whichever backend is active (`Metal GPU` OR `Pure-CPU Framebuffer`)!
    pub fun presentDisplayList(_ dl: DisplayList, clearRGBA: u32 = 0x1010_15FF, synchronous: bool = false) -> bool {
        if self.backend == RenderBackend.cpuSoftware {
            let sz: Size = self.cpuWindow.contentSize()
            let scale: f32 = self.cpuWindow.backingScale()
            let pw: u32 = FloatMath.clamp(sz.width * scale + 0.5, lower: 16.0, upper: 4096.0) as u32
            let ph: u32 = FloatMath.clamp(sz.height * scale + 0.5, lower: 16.0, upper: 4096.0) as u32
            let fb: Framebuffer = Framebuffer(width: pw, height: ph)
            fb.clear(clearRGBA)
            let _n: u64 = fb.draw(dl, damage: IntegerRect(x: 0, y: 0, width: pw as i32, height: ph as i32), scale: scale)
            return self.cpuWindow.presentFramebuffer(fb)
        }
        self.gpuWindow.presentRGBA(dl, clearRGBA: clearRGBA, synchronous: synchronous)
    }

    /// Polls one pending AppKit event without blocking on EITHER backend.
    pub fun pollEvent() -> UIEvent {
        self.backend == RenderBackend.cpuSoftware ? self.cpuWindow.pollEvent() : self.gpuWindow.pollEvent()
    }

    /// Waits for the next AppKit event with live 120 Hz synchronous resize redraw on EITHER backend.
    pub fun waitEventLive(timeoutSeconds: f64, _ onResize: () -> void) -> UIEvent {
        self.backend == RenderBackend.cpuSoftware
        ? self.cpuWindow.waitEventLive(timeoutSeconds: timeoutSeconds, onResize)
        : self.gpuWindow.waitEventLive(timeoutSeconds: timeoutSeconds, onResize)
    }

    /// Closes the surface and releases all GPU / CPU / backdrop resources cleanly.
    pub consuming fun close() {
        self.backdrop.release()
        self.cpuWindow.close()
        self.gpuWindow.close()
    }
}

suite "Interchangeable & Hybrid-Adaptive RenderBackend Policy" {
    test "selects optimal backend per workload (readback, low-memory, 120Hz animation, dense drawlist)" {
        let readback: u32 = RenderPolicy.select(RenderBackend.hybridAdaptive, workload: RenderWorkload.describe(isAnimating: true, commandCount: 500, needsPixelReadback: true))
        let anim: u32 = RenderPolicy.select(RenderBackend.hybridAdaptive, workload: RenderWorkload.describe(isAnimating: true, commandCount: 20))
        let staticSmall: u32 = RenderPolicy.select(RenderBackend.hybridAdaptive, workload: RenderWorkload.describe(isAnimating: false, commandCount: 24, pixelArea: 400_000))
        let forcedCPU: u32 = RenderPolicy.select(RenderBackend.cpuSoftware, workload: RenderWorkload.describe(isAnimating: true, commandCount: 1000))
        let forcedGPU: u32 = RenderPolicy.select(RenderBackend.metalGPU, workload: RenderWorkload.describe(isAnimating: false, commandCount: 1))
        expect(readback == RenderBackend.cpuSoftware)
        expect(anim == RenderBackend.metalGPU)
        expect(staticSmall == RenderBackend.cpuSoftware)
        expect(forcedCPU == RenderBackend.cpuSoftware)
        expect(forcedGPU == RenderBackend.metalGPU)
    }
}
