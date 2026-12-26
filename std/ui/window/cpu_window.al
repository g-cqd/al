/// 100% Pure-CPU Live macOS `NSWindow` Host (`al.std.ui.window.cpu_window`) — ZERO Metal, ZERO `MTLDevice`, ZERO GPU.
///
/// Built on `al.std.platform.objc.objc_runtime` (`ObjCObject`, `ObjCClass`, linear `AutoreleaseScope`) with zero
/// raw `ObjC.*` calls. Presents a `al` CPU `Framebuffer` directly to a native macOS `NSWindow`
/// via CoreGraphics `CGBitmapContextCreateImage` -> `CALayer.setContents:` with hardware WindowServer
/// materials (`NSVisualEffectView`, macOS 26 `NSGlassEffectView`, and `CGSSetWindowBackgroundBlurRadius`).
///
/// ```al
/// let inv: CPUWindow = CPUWindow.invalidHandle()
/// let open: bool = inv.isOpen
/// inv.close()
/// !open
/// ```
proven mod al.std.ui.window.cpu_window

use al.std.graphics.render.metal_renderer
use al.std.graphics.render.raster
use al.std.graphics.render.render
use al.std.graphics.render.window_style
use al.std.math.float_math
use al.std.math.geometry
use al.std.platform.objc.objc_object
use al.std.platform.objc.objc_runtime
use al.std.ui.core.input
use al.std.ui.window.appkit_events
use al.std.ui.window.window_backdrop

target(darwin) native fun CGColorSpaceCreateDeviceRGB() -> u64
target(darwin) native fun CGColorSpaceRelease(_ cs: u64)
target(darwin) native fun CGBitmapContextCreate(
    _ data: u64, _ width: usize, _ height: usize, _ bitsPerComponent: usize,
    _ bytesPerRow: usize, _ space: u64, _ bitmapInfo: u32
) -> u64
target(darwin) native fun CGBitmapContextGetData(_ ctx: u64) -> u64
target(darwin) native fun CGBitmapContextCreateImage(_ ctx: u64) -> u64
target(darwin) native fun CGContextRelease(_ ctx: u64)
target(darwin) native fun CGImageRelease(_ image: u64)

/// Linear handle to a 100% CPU-rendered live macOS `NSWindow` (no Metal / no GPU pipeline).
pub linear struct CPUWindow {
    let app: ObjCObject
    let nsWindow: ObjCObject
    let contentView: ObjCObject
    let layer: ObjCObject
    let colorSpace: u64
    let scratch: u64
    let runLoopMode: ObjCObject
    let backdrop: WindowBackdropHost

    /// Returns an inert handle (`isValid() == false`) for hybrid/interchangeable backend holders.
    pub static fun invalidHandle() -> CPUWindow { CPUWindow.invalid() }

    private static fun invalid() -> CPUWindow {
        CPUWindow(
            app: ObjCObject.null, nsWindow: ObjCObject.null, contentView: ObjCObject.null,
            layer: ObjCObject.null, colorSpace: 0, scratch: 0, runLoopMode: ObjCObject.null,
            backdrop: WindowBackdropHost()
        )
    }

    /// Opens a live macOS `NSWindow` backed purely by CPU `CALayer` + `CGImage` (ZERO Metal / GPU).
    pub static fun open(
        title: Str, width: f32, height: f32, style: WindowStyle = WindowStyle.opaque(),
        styleMask: u64 = 15, transparentTitlebar: bool = false
    ) -> CPUWindow
    spec { effects io.window } {
        switch Target.os {
            case .macOS, .iOS {
                let cw: f32 = FloatMath.clamp(width, lower: 160.0, upper: 4096.0)
                let ch: f32 = FloatMath.clamp(height, lower: 120.0, upper: 4096.0)
                let _pool: AutoreleaseScope = unsafe { AutoreleaseScope.push() }
                let app: ObjCObject = unsafe { ObjCRuntime.lookupClass("NSApplication", image: .appKit).send0("sharedApplication") }
                let nsWinRaw: u64 = app.isValid
                ? unsafe { MetalUIRenderer.createNSWindow(
                        app: unsafe { app.rawAddress }, width: cw, height: ch,
                        styleMask: styleMask, transparentTitlebar: transparentTitlebar
                    ) }
                : 0
                let nsWin: ObjCObject = unsafe { ObjCObject.fromRaw(nsWinRaw) }
                let view: ObjCObject = unsafe { nsWin.send0("contentView") }
                let cs: u64 = CGColorSpaceCreateDeviceRGB()
                if nsWin.isNull || view.isNull || cs == 0 {
                    if cs != 0 { CGColorSpaceRelease(cs) }
                    if nsWin.isValid {
                        unsafe { nsWin.callVoid("close") }
                        unsafe { nsWin.releaseObject() }
                    }
                    return CPUWindow.invalid()
                }
                unsafe { view.callVoidUInt("setWantsLayer:", 1) }
                let layer: ObjCObject = unsafe { view.send0("layer") }
                let scale: f64 = unsafe { MetalUIRenderer.clampedScale(nsWindow: unsafe { nsWin.rawAddress }) }
                if layer.isValid { unsafe { layer.callVoidFloat1("setContentsScale:", scale) } }
                unsafe { nsWin.callVoidObject("setTitle:", unsafe { ObjCRuntime.nsString(title) }) }
                unsafe { nsWin.callVoid("center") }
                unsafe { nsWin.callVoidUInt("makeKeyAndOrderFront:", 0) }
                unsafe { app.callVoidUInt("activateIgnoringOtherApps:", 1) }
                let scratch: u64 = unsafe { allocateZeroed(16, stride: 8) }
                unsafe {
                    var su: *u64 = scratch
                    su[11] = ObjCRuntime.attachResizeDelegate(nsWin).rawAddress
                }
                let mode: ObjCObject = unsafe { ObjCRuntime.nsString("kCFRunLoopDefaultMode").retainObject() }
                let bd = WindowBackdropHost()
                unsafe { bd.apply(style, nsWindow: unsafe { nsWin.rawAddress }, contentLayer: unsafe { layer.rawAddress }) }
                return CPUWindow(app: app, nsWindow: nsWin, contentView: view, layer: layer, colorSpace: cs, scratch: scratch, runLoopMode: mode, backdrop: bd)
            }
            default { return CPUWindow.invalid() }
        }
    }

    /// Returns `true` if the CPU window initialized cleanly.
    pub var isValid: bool {
        self.nsWindow.isValid && self.layer.isValid && self.colorSpace != 0
    }

    /// Returns `true` while the macOS window remains open on screen.
    pub var isOpen: bool {
        self.isValid && unsafe { self.nsWindow.callBool("isVisible") }
    }

    /// Current logical content-view size in points.
    pub var contentSize: Size {
        if !self.isValid {
            return Size(width: 0.0, height: 0.0)
        }
        unsafe { self.contentView.callRect("bounds", scratch: self.scratch) }
        let sf: *f64 = self.scratch
        Size(width: unsafe { sf[2] } as f32, height: unsafe { sf[3] } as f32)
    }

    /// Current HiDPI backing scale factor (`1.0..4.0`).
    pub var backingScale: f32 {
        self.isValid ? (unsafe { MetalUIRenderer.clampedScale(nsWindow: self.nsWindow.rawAddress) } as f32) : 1.0
    }

    /// Active display refresh rate in Hz (`120.0` ProMotion, `60.0` standard).
    pub var refreshRateHz: f32 {
        unsafe { MetalUIRenderer.refreshRateHz(nsWindow: self.nsWindow.rawAddress) }
    }

    /// Native display frame interval in seconds (`1.0 / refreshRateHz`).
    pub var frameInterval: f64 { 1.0 / (self.refreshRateHz as f64) }

    /// Live-updates the window's hardware backdrop material, blur radius, and tint.
    pub fun setWindowStyle(_ style: WindowStyle) {
        if !self.isValid {
            return
        }
        unsafe { self.backdrop.apply(style, nsWindow: unsafe { self.nsWindow.rawAddress }, contentLayer: unsafe { self.layer.rawAddress }) }
    }

    /// Packs `Framebuffer` (`0xRRGGBBAA`) into a CoreGraphics-owned `CGBitmapContext` (COW immutable
    /// `CGImage`) and presents onto `CALayer.contents` (100% CPU, ZERO Metal).
    pub fun presentFramebuffer(_ fb: Framebuffer) -> bool {
        switch Target.os {
            case .macOS, .iOS {
                if !self.isValid || fb.width == 0 || fb.height == 0 { return false }
                let _pool: AutoreleaseScope = unsafe { AutoreleaseScope.push() }
                let ctx: u64 = CGBitmapContextCreate(0, fb.width as usize, fb.height as usize, 8, (fb.width as usize) * 4, self.colorSpace, 1)
                if ctx == 0 { return false }
                let dst: u64 = CGBitmapContextGetData(ctx)
                if dst == 0 {
                    CGContextRelease(ctx)
                    return false
                }
                let count: u64 = (fb.width as u64) *% (fb.height as u64)
                let srcPix: *u32 = fb.rawPixels
                var dstPix: *u32 = dst
                unsafe {
                    for i in 0..(count as usize) {
                        let p: u32 = srcPix[i]
                        let a: u32 = p & 255
                        if a == 255 {
                            dstPix[i] = 0xFF00_0000 | (((p >> 8) & 255) << 16) | (((p >> 16) & 255) << 8) | ((p >> 24) & 255)
                        } else if a == 0 {
                            dstPix[i] = 0
                        } else {
                            let r: u32 = (((p >> 24) & 255) *% a +% 128) >> 8
                            let g: u32 = (((p >> 16) & 255) *% a +% 128) >> 8
                            let b: u32 = (((p >> 8) & 255) *% a +% 128) >> 8
                            dstPix[i] = (a << 24) | (b << 16) | (g << 8) | r
                        }
                    }
                }
                let img: u64 = CGBitmapContextCreateImage(ctx)
                CGContextRelease(ctx)
                if img == 0 { return false }
                unsafe { self.layer.callVoidUInt("setContents:", img) }
                CGImageRelease(img)
                true
            }
            default { false }
        }
    }

    /// Waits up to `timeoutSeconds` in AppKit's event loop, invoking `onResize` synchronously during live resize.
    pub fun waitEventLive(timeoutSeconds: f64, _ onResize: () -> void) -> UIEvent {
        if !self.isValid {
            return UIEvent.none()
        }
        let _pool: AutoreleaseScope = unsafe { AutoreleaseScope.push() }
        let finitePos: bool = (timeoutSeconds - timeoutSeconds) == 0.0 && timeoutSeconds > 0.0
        let safeTimeout: f64 = finitePos ? (timeoutSeconds > 60.0 ? 60.0 : timeoutSeconds) : 0.0
        let untilDate: ObjCObject = safeTimeout > 0.0
        ? unsafe { ObjCRuntime.lookupClass("NSDate", image: .foundation).sendWithFloat1("dateWithTimeIntervalSinceNow:", safeTimeout) }
        : ObjCObject.null
        let event: ObjCObject = unsafe { self.app.send4UInt(
                "nextEventMatchingMask:untilDate:inMode:dequeue:",
                0xFFFF_FFFF_FFFF_FFFF, unsafe { untilDate.rawAddress }, unsafe { self.runLoopMode.rawAddress }, 1
            ) }
        if event.isNull {
            return self.isOpen ? UIEvent.none() : UIEvent(kind: EventKind.windowClosed, x: 0.0, y: 0.0, deltaY: 0.0, keyCode: 0, modifiers: 0)
        }
        let nsType: u64 = unsafe { event.callUInt64("type") }
        let translated: UIEvent = unsafe { AppKitEvents.translate(
                event: unsafe { event.rawAddress }, nsWindow: unsafe { self.nsWindow.rawAddress }, nsType: nsType,
                scratch: self.scratch, size: self.contentSize
            ) }
        unsafe { ObjCRuntime.sendEventWithResize(self.app, event, onResize) }
        translated
    }

    /// Polls one pending event without blocking.
    pub fun pollEvent() -> UIEvent {
        self.waitEventLive(timeoutSeconds: 0.0) { return }
    }

    /// Closes the CPU window and releases all AppKit, CoreGraphics, backdrop, and delegate resources.
    pub consuming fun close() {
        self.backdrop.release()
        if self.scratch != 0 {
            let del: ObjCObject = unsafe { ObjCObject.fromRaw((self.scratch as *u64)[11]) }
            unsafe { del.releaseObject() }
            unsafe { UnsafeRawBuffer.free(self.scratch) }
        }
        unsafe { self.runLoopMode.releaseObject() }
        if self.nsWindow.isValid {
            unsafe { self.nsWindow.callVoidUInt("setDelegate:", 0) }
            unsafe { self.nsWindow.callVoid("close") }
            unsafe { self.nsWindow.releaseObject() }
        }
        switch Target.os {
            case .macOS, .iOS {
                if self.colorSpace != 0 {
                    CGColorSpaceRelease(self.colorSpace)
                }
            }
            default {}
        }
    }
}
