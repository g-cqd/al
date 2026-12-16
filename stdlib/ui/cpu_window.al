/// 100% Pure-CPU Live macOS `NSWindow` Host (`al.std.ui.cpu_window`) — ZERO Metal, ZERO `MTLDevice`, ZERO GPU!
///
/// Presents a pure-`al` CPU `Framebuffer` directly to a native macOS `NSWindow` via CoreGraphics
/// `CGImageCreate` -> `CALayer.setContents:` with full per-pixel alpha transparency and full support
/// for Sunset / AemiFX window materials (`NSVisualEffectView`, macOS 26 `NSGlassEffectView` Liquid Glass,
/// and `CABackdropLayer` custom window blur).
mod al.std.ui.cpu_window

use al.std.ui.float_math
use al.std.ui.geometry
use al.std.ui.input
use al.std.ui.material
use al.std.ui.metal_renderer
use al.std.ui.raster
use al.std.ui.render
use al.std.ui.window_backdrop

native fun CGColorSpaceCreateDeviceRGB() -> u64
native fun CGColorSpaceRelease(_ cs: u64) -> void
native fun CGBitmapContextCreate(
    _ data: u64, _ width: usize, _ height: usize, _ bitsPerComponent: usize,
    _ bytesPerRow: usize, _ space: u64, _ bitmapInfo: u32
) -> u64
native fun CGBitmapContextGetData(_ ctx: u64) -> u64
native fun CGBitmapContextCreateImage(_ ctx: u64) -> u64
native fun CGContextRelease(_ ctx: u64) -> void
native fun CGImageRelease(_ image: u64) -> void

/// Linear handle to a 100% CPU-rendered live macOS `NSWindow` (no Metal / no GPU pipeline).
pub linear struct CPUWindow {
    let app: u64
    let nsWindow: u64
    let contentView: u64
    let layer: u64
    let colorSpace: u64
    let scratch: u64
    let runLoopMode: u64
    let backdrop: WindowBackdropHost

    /// Returns an inert handle (`isValid() == false`) for hybrid/interchangeable backend holders.
    pub fun invalidHandle() -> CPUWindow { CPUWindow.invalid() }

    private fun invalid() -> CPUWindow {
        CPUWindow(app: 0, nsWindow: 0, contentView: 0, layer: 0, colorSpace: 0, scratch: 0, runLoopMode: 0, backdrop: WindowBackdropHost())
    }

    private fun inContent(_ x: f32, _ y: f32, _ size: Size) -> bool {
        x >= 0.0 && x <= size.width && y >= 0.0 && y <= size.height
    }

    private fun translatePointer(nsType: u64, x: f32, y: f32, scratch: u64, size: Size) -> UIEvent spec { effects unsafe } {
        let inside: bool = CPUWindow.inContent(x, y, size)
        if nsType == 1 {
            if !inside { return UIEvent.none() }
            UnsafeRawBuffer.store<u64>(scratch, at: 10, 1)
            return UIEvent.fromAppKit(EventKind.pointerDown(), x: x, y: y, windowHeight: size.height)
        }
        if nsType == 5 {
            if !inside {
                if UnsafeRawBuffer.load<u64>(scratch, at: 10) != 0 {
                    UnsafeRawBuffer.store<u64>(scratch, at: 10, 0)
                    return UIEvent(kind: EventKind.pointerMoved(), x: -1.0, y: -1.0, deltaY: 0.0, keyCode: 0, modifiers: 0)
                }
                return UIEvent.none()
            }
            UnsafeRawBuffer.store<u64>(scratch, at: 10, 1)
            return UIEvent.fromAppKit(EventKind.pointerMoved(), x: x, y: y, windowHeight: size.height)
        }
        UIEvent.fromAppKit(nsType == 2 ? EventKind.pointerUp() : EventKind.pointerMoved(), x: x, y: y, windowHeight: size.height)
    }

    private fun translateEvent(event: u64, nsType: u64, scratch: u64, size: Size) -> UIEvent spec { effects unsafe } {
        if nsType == 1 || nsType == 2 || nsType == 5 || nsType == 6 {
            ObjC.msgPoint0(event, "locationInWindow", scratch)
            let x: f32 = UnsafeRawBuffer.load<f64>(scratch, at: 0) as f32
            let y: f32 = UnsafeRawBuffer.load<f64>(scratch, at: 1) as f32
            return CPUWindow.translatePointer(nsType: nsType, x: x, y: y, scratch: scratch, size: size)
        }
        if nsType == 10 {
            return UIEvent.keyDown(ObjC.msg0(event, "keyCode") as u32, modifiers: ObjC.msg0(event, "modifierFlags") as u32)
        }
        if nsType == 22 {
            ObjC.msgPoint0(event, "locationInWindow", scratch)
            let x: f32 = UnsafeRawBuffer.load<f64>(scratch, at: 0) as f32
            let ay: f32 = UnsafeRawBuffer.load<f64>(scratch, at: 1) as f32
            if !CPUWindow.inContent(x, ay, size) { return UIEvent.none() }
            let rawY: f32 = ObjC.msgFloat0(event, "scrollingDeltaY") as f32
            let precise: u32 = (ObjC.msg0(event, "hasPreciseScrollingDeltas") & 255) != 0 ? 1 : 0
            let phase: u32 = (ObjC.msg0(event, "phase") & 63) as u32
            let mPhase: u32 = (ObjC.msg0(event, "momentumPhase") & 63) as u32
            return UIEvent.wheel(x: x, y: size.height - ay, deltaY: rawY, modifiers: precise | (phase << 1) | (mPhase << 7))
        }
        UIEvent.none()
    }

    /// Opens a live macOS `NSWindow` backed purely by CPU `CALayer` + `CGImage` (ZERO Metal / GPU).
    pub fun open(title: Str, width: f32, height: f32, style: WindowStyle = WindowStyle.opaque()) -> CPUWindow
    spec { effects io<window> } {
        let cw: f32 = FloatMath.clamp(width, lower: 160.0, upper: 4096.0)
        let ch: f32 = FloatMath.clamp(height, lower: 120.0, upper: 4096.0)
        let pool: u64 = ObjC.autoreleasePush()
        let app: u64 = ObjC.msg0(ObjC.cls("NSApplication"), "sharedApplication")
        let nsWin: u64 = app != 0 ? MetalUIRenderer.createNSWindow(app: app, width: cw, height: ch) : 0
        let view: u64 = nsWin != 0 ? ObjC.msg0(nsWin, "contentView") : 0
        let cs: u64 = CGColorSpaceCreateDeviceRGB()
        if nsWin == 0 || view == 0 || cs == 0 {
            if cs != 0 { CGColorSpaceRelease(cs) }
            if nsWin != 0 {
                ObjC.void0(nsWin, "close")
                ObjC.void0(nsWin, "release")
            }
            ObjC.autoreleasePop(pool)
            return CPUWindow.invalid()
        }
        ObjC.void1(view, "setWantsLayer:", 1)
        let layer: u64 = ObjC.msg0(view, "layer")
        let scale: f64 = MetalUIRenderer.clampedScale(nsWindow: nsWin)
        if layer != 0 { ObjC.voidFloat1(layer, "setContentsScale:", scale) }
        ObjC.void1(nsWin, "setTitle:", ObjC.nsstring(title))
        ObjC.void0(nsWin, "center")
        ObjC.void1(nsWin, "makeKeyAndOrderFront:", 0)
        ObjC.void1(app, "activateIgnoringOtherApps:", 1)
        let scratch: u64 = allocateZeroed(16, stride: 8)
        UnsafeRawBuffer.store<u64>(scratch, at: 11, ObjC.attachResizeDelegate(nsWin))
        let mode: u64 = ObjC.nsstring("kCFRunLoopDefaultMode")
        ObjC.void0(mode, "retain")
        let bd: WindowBackdropHost = WindowBackdropHost()
        bd.apply(style, nsWindow: nsWin, contentLayer: layer)
        ObjC.autoreleasePop(pool)
        CPUWindow(app: app, nsWindow: nsWin, contentView: view, layer: layer, colorSpace: cs, scratch: scratch, runLoopMode: mode, backdrop: bd)
    }

    /// Returns `true` if the CPU window initialized cleanly.
    pub fun isValid(self) -> bool { self.nsWindow != 0 && self.layer != 0 && self.colorSpace != 0 }

    /// Returns `true` while the macOS window remains open on screen.
    pub fun isOpen(self) -> bool { self.isValid() && (ObjC.msg0(self.nsWindow, "isVisible") & 255) != 0 }

    /// Current logical content-view size in points.
    pub fun contentSize(self) -> Size {
        if !self.isValid() { return Size(width: 0.0, height: 0.0) }
        ObjC.msgRect0(self.contentView, "bounds", self.scratch)
        Size(width: UnsafeRawBuffer.load<f64>(self.scratch, at: 2) as f32, height: UnsafeRawBuffer.load<f64>(self.scratch, at: 3) as f32)
    }

    /// Current HiDPI backing scale factor (`1.0..4.0`).
    pub fun backingScale(self) -> f32 { self.isValid() ? (MetalUIRenderer.clampedScale(nsWindow: self.nsWindow) as f32) : 1.0 }

    /// Active display refresh rate in Hz (`120.0` ProMotion, `60.0` standard).
    pub fun refreshRateHz(self) -> f32 { MetalUIRenderer.refreshRateHz(nsWindow: self.nsWindow) }

    /// Native display frame interval in seconds (`1.0 / refreshRateHz()`).
    pub fun frameInterval(self) -> f64 { 1.0 / (self.refreshRateHz() as f64) }

    /// Live-updates the window's Sunset / AemiFX backdrop material, blur radius, and tint!
    pub fun setWindowStyle(self, _ style: WindowStyle) {
        if !self.isValid() { return }
        self.backdrop.apply(style, nsWindow: self.nsWindow, contentLayer: self.layer)
    }

    /// Packs `Framebuffer` (`0xRRGGBBAA`) directly into a CoreGraphics-owned `CGBitmapContext` (COW immutable
    /// `CGImage` with zero dangling pointers across resizes) and presents onto `CALayer.contents` (100% CPU, ZERO Metal!).
    pub fun presentFramebuffer(self, _ fb: Framebuffer) -> bool {
        if !self.isValid() || fb.width == 0 || fb.height == 0 { return false }
        let pool: u64 = ObjC.autoreleasePush()
        defer { ObjC.autoreleasePop(pool) }
        let ctx: u64 = CGBitmapContextCreate(0, fb.width as usize, fb.height as usize, 8, (fb.width as usize) * 4, self.colorSpace, 1)
        if ctx == 0 { return false }
        let dst: u64 = CGBitmapContextGetData(ctx)
        if dst == 0 {
            CGContextRelease(ctx)
            return false
        }
        let count: u64 = (fb.width as u64) *% (fb.height as u64)
        let srcPix: u64 = fb.rawPixels()
        for i in 0..(count as usize) {
            let p: u32 = UnsafeRawBuffer.load<u32>(srcPix, at: i as u64)
            let a: u32 = p & 255
            if a == 255 {
                let packed: u32 = 0xFF00_0000 | (((p >> 8) & 255) << 16) | (((p >> 16) & 255) << 8) | ((p >> 24) & 255)
                UnsafeRawBuffer.store<u32>(dst, at: i as u64, packed)
            } else if a == 0 {
                UnsafeRawBuffer.store<u32>(dst, at: i as u64, 0)
            } else {
                let r: u32 = (((p >> 24) & 255) *% a +% 128) >> 8
                let g: u32 = (((p >> 16) & 255) *% a +% 128) >> 8
                let b: u32 = (((p >> 8) & 255) *% a +% 128) >> 8
                UnsafeRawBuffer.store<u32>(dst, at: i as u64, (a << 24) | (b << 16) | (g << 8) | r)
            }
        }
        let img: u64 = CGBitmapContextCreateImage(ctx)
        CGContextRelease(ctx)
        if img == 0 { return false }
        ObjC.void1(self.layer, "setContents:", img)
        CGImageRelease(img)
        true
    }

    /// Waits up to `timeoutSeconds` in AppKit's event loop, invoking `onResize` synchronously during live resize.
    pub fun waitEventLive(self, timeoutSeconds: f64, _ onResize: () -> void) -> UIEvent {
        if !self.isValid() { return UIEvent.none() }
        let pool: u64 = ObjC.autoreleasePush()
        let finitePos: bool = (timeoutSeconds - timeoutSeconds) == 0.0 && timeoutSeconds > 0.0
        let safeTimeout: f64 = finitePos ? (timeoutSeconds > 60.0 ? 60.0 : timeoutSeconds) : 0.0
        let untilDate: u64 = safeTimeout > 0.0 ? ObjC.msgWithFloat1(ObjC.cls("NSDate"), "dateWithTimeIntervalSinceNow:", safeTimeout) : 0
        let event: u64 = ObjC.msg4(self.app, "nextEventMatchingMask:untilDate:inMode:dequeue:", 0xFFFF_FFFF_FFFF_FFFF, untilDate, self.runLoopMode, 1)
        if event == 0 {
            ObjC.autoreleasePop(pool)
            return self.isOpen() ? UIEvent.none() : UIEvent(kind: EventKind.windowClosed(), x: 0.0, y: 0.0, deltaY: 0.0, keyCode: 0, modifiers: 0)
        }
        let nsType: u64 = ObjC.msg0(event, "type")
        let translated: UIEvent = CPUWindow.translateEvent(event: event, nsType: nsType, scratch: self.scratch, size: self.contentSize())
        ObjC.sendEventWithResize(self.app, event, onResize)
        ObjC.autoreleasePop(pool)
        translated
    }

    /// Polls one pending event without blocking.
    pub fun pollEvent(self) -> UIEvent {
        self.waitEventLive(timeoutSeconds: 0.0) { return }
    }

    /// Closes the CPU window and releases all AppKit, CoreGraphics, backdrop, and staging resources.
    pub fun close(move self) {
        self.backdrop.release()
        if self.scratch != 0 {
            let staging: u64 = UnsafeRawBuffer.load<u64>(self.scratch, at: 12)
            if staging != 0 { UnsafeRawBuffer.free(staging) }
            let del: u64 = UnsafeRawBuffer.load<u64>(self.scratch, at: 11)
            if del != 0 { ObjC.void0(del, "release") }
            UnsafeRawBuffer.free(self.scratch)
        }
        if self.colorSpace != 0 { CGColorSpaceRelease(self.colorSpace) }
        if self.runLoopMode != 0 { ObjC.void0(self.runLoopMode, "release") }
        if self.nsWindow != 0 {
            ObjC.void1(self.nsWindow, "setDelegate:", 0)
            ObjC.void0(self.nsWindow, "close")
            ObjC.void0(self.nsWindow, "release")
        }
    }
}
