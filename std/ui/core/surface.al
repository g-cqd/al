/// Cross-platform software & Linux Wayland `wl_shm`-compatible presentation surface (`al.std.ui.core.surface`).
///
/// Renders any declarative `UIScene` through the exact platform-independent `DisplayList` contract
/// into a CPU `Framebuffer`, tracks identical-frame skips via `DisplayList.contentHash()`, and
/// packs pixels into Wayland `WL_SHM_FORMAT_ARGB8888` (`0xAARRGGBB`) byte order — enabling both
/// Linux Wayland `wl_shm` clients and deterministic pixel-accurate headless UI verification!
mod al.std.ui.core.surface

use al.std.graphics.render.raster
use al.std.graphics.render.render
use al.std.math.float_math
use al.std.math.geometry
use al.std.ui.core.arena
use al.std.ui.core.paint
use al.std.ui.dsl.dsl
use al.std.ui.window.platform

/// Pixel conversion helpers for Linux Wayland `wl_shm` (`WL_SHM_FORMAT_ARGB8888` / `XRGB8888`).
pub struct WaylandPixelFormat: Sendable {
    /// Converts `al.std.ui` packed RGBA8 (`0xRRGGBBAA`) to Wayland `ARGB8888` (`0xAARRGGBB`).
    pub static fun rgbaToARGB8888(_ rgba: u32) -> u32 {
        let r: u32 = (rgba >> 24) & 0xFF
        let g: u32 = (rgba >> 16) & 0xFF
        let b: u32 = (rgba >> 8) & 0xFF
        let a: u32 = rgba & 0xFF
        (a << 24) | (r << 16) | (g << 8) | b
    }

    /// Converts Wayland `ARGB8888` (`0xAARRGGBB`) back to `al.std.ui` RGBA8 (`0xRRGGBBAA`).
    pub static fun argb8888ToRGBA(_ argb: u32) -> u32 {
        let a: u32 = (argb >> 24) & 0xFF
        let r: u32 = (argb >> 16) & 0xFF
        let g: u32 = (argb >> 8) & 0xFF
        let b: u32 = argb & 0xFF
        (r << 24) | (g << 16) | (b << 8) | a
    }
}

/// Linear cross-platform CPU / Wayland-`wl_shm` rendering surface backed by `UIScene`, `DisplayList`,
/// and `Framebuffer`, with RenderBox-style dirty-hash frame skipping.
pub linear struct SoftwareSurface {
    let scene: UIScene
    let displayList: DisplayList
    let framebuffer: Framebuffer
    let state: u64
    /// Logical surface width in points (`16..4096`).
    pub let width: u32
    /// Logical surface height in points (`16..4096`).
    pub let height: u32
    /// Backing pixel scale factor (`1.0..4.0`).
    pub let scale: f32

    /// Creates a software / Wayland-`wl_shm`-ready surface (`width x height` logical pts at `scale`).
    pub init(width: u32, height: u32, scale: f32 = 1.0, nodeCapacity: u32 = 512, commandCapacity: u32 = 2048) {
        let s: f32 = FloatMath.clamp(FloatMath.sanitize(scale, fallback: 1.0), lower: 1.0, upper: 4.0)
        let w: u32 = width < 16 ? 16 : (width > 4096 ? 4096 : width)
        let h: u32 = height < 16 ? 16 : (height > 4096 ? 4096 : height)
        let pw: u32 = FloatMath.clamp((w as f32) * s + 0.5, lower: 16.0, upper: 4096.0) as u32
        let ph: u32 = FloatMath.clamp((h as f32) * s + 0.5, lower: 16.0, upper: 4096.0) as u32
        Self(
            scene: UIScene(capacity: nodeCapacity),
            displayList: DisplayList(capacity: commandCapacity),
            framebuffer: Framebuffer(width: pw, height: ph),
            state: unsafe { allocateZeroed(4, stride: 8) },
            width: w,
            height: h,
            scale: s
        )
    }

    /// Releases all backing buffers deterministically (`defer { surface.release() }`).
    pub consuming fun release() {
        if self.state != 0 {
            unsafe { UnsafeRawBuffer.free(self.state) }
        }
        self.framebuffer.release()
        self.displayList.release()
        self.scene.release()
    }

    /// Evaluates `body`, lays out, paints `DisplayList`, and rasterizes into `framebuffer` ONLY when
    /// the emitted `DisplayList.contentHash()` changed (returns `true` if rasterized, `false` if skipped).
    pub fun renderFrame(clearColor: u32 = 0x1013_1BFF, _ body: () -> void) -> bool {
        let size: Size = Size(width: self.width as f32, height: self.height as f32)
        let _nodes: u32 = renderScene(self.scene, body)
        let _laid: u32 = UISceneEngine.layout(self.scene, size: size)
        let _drawn: u32 = UISceneEngine.paint(self.scene, self.displayList, size: size)
        let fp: u64 = self.displayList.contentHash() ^ (clearColor as u64)
        let prevHash: u64 = self.state == 0 ? 0 : unsafe { UnsafeRawBuffer.load<u64>(self.state, at: 0) }
        let presented: u64 = self.state == 0 ? 0 : unsafe { UnsafeRawBuffer.load<u64>(self.state, at: 1) }
        if presented > 0 && fp == prevHash {
            if self.state != 0 {
                unsafe { UnsafeRawBuffer.store<u64>(self.state, at: 2, unsafe { UnsafeRawBuffer.load<u64>(self.state, at: 2) } +% 1) }
            }
            return false
        }
        self.framebuffer.clear(clearColor)
        let dmg: IntegerRect = IntegerRect(
            x: 0, y: 0, width: self.framebuffer.width as i32, height: self.framebuffer.height as i32
        )
        let _shaded: u64 = self.framebuffer.draw(self.displayList, damage: dmg, scale: self.scale)
        if self.state != 0 {
            unsafe { UnsafeRawBuffer.store<u64>(self.state, at: 0, fp) }
            unsafe { UnsafeRawBuffer.store<u64>(self.state, at: 1, presented +% 1) }
        }
        true
    }

    /// Reads the rendered RGBA8 pixel at physical `(x, y)` (for pixel-accurate verification tests).
    pub fun pixelRGBA(x: u32, y: u32) -> u32 { self.framebuffer.get(x, y) }

    /// Reads the rendered pixel in Wayland `WL_SHM_FORMAT_ARGB8888` (`0xAARRGGBB`) byte order.
    pub fun pixelWaylandARGB(x: u32, y: u32) -> u32 {
        WaylandPixelFormat.rgbaToARGB8888(self.framebuffer.get(x, y))
    }

    /// Deterministic 64-bit FNV-1a snapshot hash over all rendered pixels.
    pub fun snapshotHash() -> u64 { self.framebuffer.fnv1aHash() }

    /// Exports `maxPixels` pixels starting at `(0, 0)` into a Wayland `wl_shm` `ARGB8888` destination span.
    pub fun copyWaylandARGBRow(y: u32, dst: inout Span<u32>) -> usize {
        if y >= self.framebuffer.height {
            return 0
        }
        let count: usize = (self.framebuffer.width as usize) < dst.count
        ? (self.framebuffer.width as usize)
        : dst.count
        for x in 0..count {
            dst[x] = self.pixelWaylandARGB(x: x as u32, y: y)
        }
        count
    }

    /// Returns current presentation and dirty-hash skip telemetry snapshot.
    pub fun metrics() -> FrameMetrics {
        FrameMetrics(
            presentedFrames: self.state == 0 ? 0 : unsafe { UnsafeRawBuffer.load<u64>(self.state, at: 1) },
            skippedFrames: self.state == 0 ? 0 : unsafe { UnsafeRawBuffer.load<u64>(self.state, at: 2) },
            lastCommandCount: self.displayList.count(),
            lastNodeCount: self.scene.nodeCount()
        )
    }
}

suite "al.std.ui.core.surface cross-platform CPU / Wayland wl_shm surface" {
    test "SoftwareSurface renders declarative UI pixels, converts to Wayland ARGB8888, and skips identical frames" {
        let surface: SoftwareSurface = SoftwareSurface(width: 80, height: 60, scale: 1.0)
        let drew1: bool = surface.renderFrame(clearColor: 0x1010_10FF) {
            VStack(spacing: 0.0) {
                HStack(spacing: 0.0) {}.frame(height: 60.0).background(0x0A84_FFFF)
            }
        }
        let drew2: bool = surface.renderFrame(clearColor: 0x1010_10FF) {
            VStack(spacing: 0.0) {
                HStack(spacing: 0.0) {}.frame(height: 60.0).background(0x0A84_FFFF)
            }
        }
        let px: u32 = surface.pixelRGBA(x: 40, y: 30)
        let wl: u32 = surface.pixelWaylandARGB(x: 40, y: 30)
        var row = Span<u32>(capacity: 80)
        let copied: usize = surface.copyWaylandARGBRow(y: 30, &row)
        let m: FrameMetrics = surface.metrics()
        expect(drew1)
        expect(!drew2)
        expect(px == 0x0A84_FFFF)
        expect(wl == 0xFF0A_84FF)
        expect(WaylandPixelFormat.argb8888ToRGBA(wl) == px)
        expect(copied == 80)
        expect(row[40] == 0xFF0A_84FF)
        expect(m.presentedFrames == 1)
        expect(m.skippedFrames == 1)
    }
}
