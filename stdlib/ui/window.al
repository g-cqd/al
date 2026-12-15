/// Native macOS AppKit (`NSWindow` + `CAMetalLayer`) window host for `al.std.ui`.
///
/// 100% pure `al` via direct ObjC runtime and Metal ABI — zero C/Swift/ObjC bridge files.
/// Linear `NativeWindow` enforces deterministic teardown (`defer { window.close() }`), releases all
/// partially acquired `+1` handles on error paths, triple-buffers GPU commands via `MetalUIRenderer`,
/// caches swapchain size, and blocks in AppKit's Mach event loop for 0.0% idle CPU.
mod al.std.ui.window

use al.std.ui.float_math
use al.std.ui.geometry
use al.std.ui.input
use al.std.ui.metal_renderer
use al.std.ui.render

/// Linear handle to a live native macOS AppKit `NSWindow` backed by a Metal `CAMetalLayer`.
pub linear struct NativeWindow {
    let app: u64
    let nsWindow: u64
    let contentView: u64
    let metalLayer: u64
    let device: u64
    let queue: u64
    let pipeline: u64
    let atlasBuffer: u64
    let atlasTexture: u64
    let commandGpuBuffer: u64
    let commandCapacity: u32
    let scratch: u64
    let runLoopMode: u64

    /// Opens a native macOS Metal-backed window (`title`, logical `width` x `height`, `maxCommands` per frame).
    /// Returns an inert handle (`isValid() == false`) if Metal or AppKit initialization fails.
    pub fun open(title: Str, width: f32, height: f32, maxCommands: u32 = 2048) -> NativeWindow {
        let clampedW: f32 = FloatMath.clamp(width, lower: 160.0, upper: 8192.0)
        let clampedH: f32 = FloatMath.clamp(height, lower: 120.0, upper: 8192.0)
        let rawCap: u32 = maxCommands > 0 && maxCommands <= 65_532 ? maxCommands : 2048
        let cap: u32 = (rawCap + 3) & 0xFFFF_FFFC
        let pool: u64 = ObjC.autorelease_push()
        let device: u64 = ObjC.metal_device()
        if device == 0 {
            ObjC.autorelease_pop(pool)
            return NativeWindow.invalid()
        }
        let queue: u64 = ObjC.msg0(device, "newCommandQueue")
        let pipeline: u64 = MetalUIRenderer.buildPipeline(device: device)
        let atlasBuffer: u64 = ObjC.msg2(device, "newBufferWithLength:options:", 32_768, 0)
        let atlasTexture: u64 = MetalUIRenderer.buildAtlasTexture(atlasBuffer: atlasBuffer)
        let commandGpuBuffer: u64 = ObjC.msg2(device, "newBufferWithLength:options:", (cap as u64) * 64 * 3, 0)
        let app: u64 = ObjC.msg0(ObjC.cls("NSApplication"), "sharedApplication")
        if !NativeWindow.allNonZero(a: queue, b: pipeline, c: atlasTexture, d: commandGpuBuffer, e: app) {
            MetalUIRenderer.releaseHandles(device: device, queue: queue, pipeline: pipeline, atlasBuffer: atlasBuffer, atlasTexture: atlasTexture, commandBuffer: commandGpuBuffer)
            ObjC.autorelease_pop(pool)
            return NativeWindow.invalid()
        }
        let nsWindow: u64 = NativeWindow.createNSWindow(app: app, width: clampedW, height: clampedH)
        let contentView: u64 = nsWindow != 0 ? ObjC.msg0(nsWindow, "contentView") : 0
        let metalLayer: u64 = nsWindow != 0 ? ObjC.msg0(ObjC.cls("CAMetalLayer"), "layer") : 0
        if !NativeWindow.allNonZero(a: nsWindow, b: contentView, c: metalLayer, d: 1, e: 1) {
            if nsWindow != 0 {
                ObjC.void0(nsWindow, "close")
                ObjC.void0(nsWindow, "release")
            }
            MetalUIRenderer.releaseHandles(device: device, queue: queue, pipeline: pipeline, atlasBuffer: atlasBuffer, atlasTexture: atlasTexture, commandBuffer: commandGpuBuffer)
            ObjC.autorelease_pop(pool)
            return NativeWindow.invalid()
        }
        let _retainedLayer: u64 = ObjC.msg0(metalLayer, "retain")
        let scale: f64 = NativeWindow.configureWindowAndLayer(app: app, nsWindow: nsWindow, contentView: contentView, metalLayer: metalLayer, device: device, title: title, width: clampedW, height: clampedH)
        let runLoopMode: u64 = ObjC.msg0(ObjC.nsstring("kCFRunLoopDefaultMode"), "retain")
        let scratch: u64 = allocateZeroed(96, stride: 1)
        UnsafeRawBuffer.store<f64>(scratch, at: 7, (clampedW as f64) * scale)
        UnsafeRawBuffer.store<f64>(scratch, at: 8, (clampedH as f64) * scale)
        UnsafeRawBuffer.store<f64>(scratch, at: 9, scale)
        ObjC.autorelease_pop(pool)

        NativeWindow(
            app: app, nsWindow: nsWindow, contentView: contentView, metalLayer: metalLayer,
            device: device, queue: queue, pipeline: pipeline, atlasBuffer: atlasBuffer,
            atlasTexture: atlasTexture, commandGpuBuffer: commandGpuBuffer,
            commandCapacity: cap, scratch: scratch, runLoopMode: runLoopMode
        )
    }

    /// Inert sentinel window handle when headless or Metal/AppKit is unavailable.
    pub fun invalid() -> NativeWindow {
        NativeWindow(
            app: 0, nsWindow: 0, contentView: 0, metalLayer: 0, device: 0, queue: 0,
            pipeline: 0, atlasBuffer: 0, atlasTexture: 0, commandGpuBuffer: 0,
            commandCapacity: 0, scratch: 0, runLoopMode: 0
        )
    }

    /// Returns `true` when the native window and Metal pipeline initialized cleanly.
    pub fun isValid(self) -> bool {
        self.nsWindow != 0 && self.metalLayer != 0 && self.pipeline != 0 && self.queue != 0
    }

    /// Returns `true` while the user has not closed the window.
    pub fun isOpen(self) -> bool {
        if !self.isValid() { return false }
        ObjC.msg0(self.nsWindow, "isVisible") != 0
    }

    /// Updates the native window title bar text.
    pub fun setTitle(self, _ title: Str) {
        if !self.isValid() { return }
        let pool: u64 = ObjC.autorelease_push()
        ObjC.void1(self.nsWindow, "setTitle:", ObjC.nsstring(title))
        ObjC.autorelease_pop(pool)
    }

    /// Current logical content size in points (tracks live window resize).
    pub fun contentSize(self) -> Size {
        if !self.isValid() || self.scratch == 0 { return Size.make(width: 0.0, height: 0.0) }
        ObjC.msg_rect0(self.contentView, "bounds", self.scratch)
        let width: f64 = UnsafeRawBuffer.load<f64>(self.scratch, at: 2)
        let height: f64 = UnsafeRawBuffer.load<f64>(self.scratch, at: 3)
        Size.make(width: width as f32, height: height as f32)
    }

    /// Current HiDPI backing scale factor clamped into `[1.0, 4.0]`.
    pub fun backingScale(self) -> f32 {
        if !self.isValid() { return 1.0 }
        NativeWindow.clampedScale(nsWindow: self.nsWindow) as f32
    }

    /// Polls one pending macOS AppKit event without blocking.
    pub fun pollEvent(self) -> UIEvent { self.waitEvent(timeoutSeconds: 0.0) }

    /// Waits up to `timeoutSeconds` inside macOS AppKit's Mach event loop (0.0% idle CPU when waiting).
    /// Sanitizes `NaN`/`Inf`/negative timeouts to `0.0` and caps blocking waits at `60.0` seconds.
    pub fun waitEvent(self, timeoutSeconds: f64) -> UIEvent {
        if !self.isValid() { return UIEvent.none() }
        let pool: u64 = ObjC.autorelease_push()
        let finitePos: bool = (timeoutSeconds - timeoutSeconds) == 0.0 && timeoutSeconds > 0.0
        let safeTimeout: f64 = finitePos ? (timeoutSeconds > 60.0 ? 60.0 : timeoutSeconds) : 0.0
        let untilDate: u64 = safeTimeout > 0.0
        ? ObjC.msg_f64_1(ObjC.cls("NSDate"), "dateWithTimeIntervalSinceNow:", safeTimeout)
        : 0
        let event: u64 = ObjC.msg4(
            self.app,
            "nextEventMatchingMask:untilDate:inMode:dequeue:",
            0xFFFF_FFFF_FFFF_FFFF,
            untilDate,
            self.runLoopMode,
            1
        )
        if event == 0 {
            ObjC.autorelease_pop(pool)
            return self.isOpen()
            ? UIEvent.none()
            : UIEvent(kind: EventKind.windowClosed(), x: 0.0, y: 0.0, deltaY: 0.0, keyCode: 0, modifiers: 0)
        }
        let nsType: u64 = ObjC.msg0(event, "type")
        let translated: UIEvent = self.translateEvent(event: event, nsType: nsType)
        ObjC.void1(self.app, "sendEvent:", event)
        ObjC.void0(self.app, "updateWindows")
        ObjC.autorelease_pop(pool)
        translated
    }

    /// Renders `displayList` onto the next `CAMetalLayer` drawable and presents on screen.
    pub fun present(self, _ displayList: DisplayList, clearRed: f64 = 0.07, clearGreen: f64 = 0.07, clearBlue: f64 = 0.09) -> bool {
        if !self.isValid() || self.scratch == 0 { return false }
        let pool: u64 = ObjC.autorelease_push()
        let size: Size = self.contentSize()
        let scale: f64 = NativeWindow.clampedScale(nsWindow: self.nsWindow)
        let pixelWidth: f64 = (FloatMath.max(size.width, 1.0) as f64) * scale
        let pixelHeight: f64 = (FloatMath.max(size.height, 1.0) as f64) * scale
        self.syncDrawableSizeIfChanged(pixelWidth: pixelWidth, pixelHeight: pixelHeight, scale: scale)

        let drawable: u64 = ObjC.msg0(self.metalLayer, "nextDrawable")
        let pass: u64 = NativeWindow.prepareClearPass(drawable: drawable, red: clearRed, green: clearGreen, blue: clearBlue)
        if pass == 0 {
            ObjC.autorelease_pop(pool)
            return false
        }
        let commandBuffer: u64 = ObjC.msg0(self.queue, "commandBuffer")
        let encoder: u64 = commandBuffer != 0 ? ObjC.msg1(commandBuffer, "renderCommandEncoderWithDescriptor:", pass) : 0
        if encoder == 0 {
            ObjC.autorelease_pop(pool)
            return false
        }
        UnsafeRawBuffer.store<f32>(self.scratch, at: 8, pixelWidth as f32)
        UnsafeRawBuffer.store<f32>(self.scratch, at: 9, pixelHeight as f32)
        UnsafeRawBuffer.store<f32>(self.scratch, at: 10, scale as f32)
        UnsafeRawBuffer.store<f32>(self.scratch, at: 11, 0.0)
        MetalUIRenderer.encodeDraw(
            encoder: encoder,
            pipeline: self.pipeline,
            atlasTexture: self.atlasTexture,
            commandGpuBuffer: self.commandGpuBuffer,
            commandCapacity: self.commandCapacity,
            scratch: self.scratch,
            displayList
        )
        ObjC.void0(encoder, "endEncoding")
        ObjC.void1(commandBuffer, "presentDrawable:", drawable)
        ObjC.void0(commandBuffer, "commit")
        ObjC.autorelease_pop(pool)
        true
    }

    /// Consumes and releases the native window, Metal pipeline, textures, and scratch memory.
    pub fun close(move self) {
        let pool: u64 = ObjC.autorelease_push()
        if self.nsWindow != 0 {
            ObjC.void0(self.nsWindow, "close")
            ObjC.void0(self.nsWindow, "release")
        }
        if self.metalLayer != 0 { ObjC.void0(self.metalLayer, "release") }
        MetalUIRenderer.releaseHandles(
            device: self.device,
            queue: self.queue,
            pipeline: self.pipeline,
            atlasBuffer: self.atlasBuffer,
            atlasTexture: self.atlasTexture,
            commandBuffer: self.commandGpuBuffer
        )
        if self.runLoopMode != 0 { ObjC.void0(self.runLoopMode, "release") }
        if self.scratch != 0 { UnsafeRawBuffer.free(self.scratch) }
        ObjC.autorelease_pop(pool)
    }

    private fun allNonZero(a: u64, b: u64, c: u64, d: u64, e: u64) -> bool {
        a != 0 && b != 0 && c != 0 && d != 0 && e != 0
    }

    private fun createNSWindow(app: u64, width: f32, height: f32) -> u64 {
        let _policy: u64 = ObjC.msg1(app, "setActivationPolicy:", 0)
        let allocated: u64 = ObjC.msg0(ObjC.cls("NSWindow"), "alloc")
        ObjC.msg_rect3(allocated, "initWithContentRect:styleMask:backing:defer:", 120.0, 120.0, width as f64, height as f64, 15, 2, 0)
    }

    private fun prepareClearPass(drawable: u64, red: f64, green: f64, blue: f64) -> u64 {
        let texture: u64 = drawable != 0 ? ObjC.msg0(drawable, "texture") : 0
        let pass: u64 = texture != 0 ? ObjC.msg0(ObjC.cls("MTLRenderPassDescriptor"), "renderPassDescriptor") : 0
        let attachments: u64 = pass != 0 ? ObjC.msg0(pass, "colorAttachments") : 0
        let color0: u64 = attachments != 0 ? ObjC.msg1(attachments, "objectAtIndexedSubscript:", 0) : 0
        if color0 == 0 { return 0 }
        ObjC.void1(color0, "setTexture:", texture)
        ObjC.void1(color0, "setLoadAction:", 2)
        ObjC.void1(color0, "setStoreAction:", 1)
        ObjC.void_f64_4(color0, "setClearColor:", red, green, blue, 1.0)
        pass
    }

    private fun configureWindowAndLayer(
        app: u64, nsWindow: u64, contentView: u64, metalLayer: u64,
        device: u64, title: Str, width: f32, height: f32
    ) -> f64 {
        ObjC.void1(nsWindow, "setTitle:", ObjC.nsstring(title))
        ObjC.void1(nsWindow, "setReleasedWhenClosed:", 0)
        ObjC.void1(nsWindow, "setAcceptsMouseMovedEvents:", 1)
        ObjC.void1(metalLayer, "setDevice:", device)
        ObjC.void1(metalLayer, "setPixelFormat:", 80)
        ObjC.void1(metalLayer, "setFramebufferOnly:", 1)
        let scale: f64 = NativeWindow.clampedScale(nsWindow: nsWindow)
        ObjC.void_f64_1(metalLayer, "setContentsScale:", scale)
        ObjC.void_f64_2(metalLayer, "setDrawableSize:", (width as f64) * scale, (height as f64) * scale)
        ObjC.void1(contentView, "setLayer:", metalLayer)
        ObjC.void1(contentView, "setWantsLayer:", 1)
        ObjC.void0(nsWindow, "center")
        ObjC.void1(nsWindow, "makeKeyAndOrderFront:", 0)
        ObjC.void1(app, "activateIgnoringOtherApps:", 1)
        ObjC.void0(app, "finishLaunching")
        scale
    }

    private fun syncDrawableSizeIfChanged(self, pixelWidth: f64, pixelHeight: f64, scale: f64) {
        let lastWidth: f64 = UnsafeRawBuffer.load<f64>(self.scratch, at: 7)
        let lastHeight: f64 = UnsafeRawBuffer.load<f64>(self.scratch, at: 8)
        let lastScale: f64 = UnsafeRawBuffer.load<f64>(self.scratch, at: 9)
        if pixelWidth != lastWidth || pixelHeight != lastHeight || scale != lastScale {
            ObjC.void_f64_1(self.metalLayer, "setContentsScale:", scale)
            ObjC.void_f64_2(self.metalLayer, "setDrawableSize:", pixelWidth, pixelHeight)
            UnsafeRawBuffer.store<f64>(self.scratch, at: 7, pixelWidth)
            UnsafeRawBuffer.store<f64>(self.scratch, at: 8, pixelHeight)
            UnsafeRawBuffer.store<f64>(self.scratch, at: 9, scale)
        }
    }

    private fun clampedScale(nsWindow: u64) -> f64 {
        let raw: f64 = ObjC.msg_f64_0(nsWindow, "backingScaleFactor")
        raw >= 1.0 && raw <= 4.0 ? raw : 1.0
    }

    private fun translateEvent(self, event: u64, nsType: u64) -> UIEvent {
        let size: Size = self.contentSize()
        if nsType == 1 || nsType == 2 || nsType == 5 || nsType == 6 {
            ObjC.msg_point0(event, "locationInWindow", self.scratch)
            let x: f32 = UnsafeRawBuffer.load<f64>(self.scratch, at: 0) as f32
            let y: f32 = UnsafeRawBuffer.load<f64>(self.scratch, at: 1) as f32
            let mapped: u32 = nsType == 1
            ? EventKind.pointerDown()
            : (nsType == 2 ? EventKind.pointerUp() : EventKind.pointerMoved())
            return UIEvent.fromAppKit(mapped, x: x, y: y, windowHeight: size.height)
        }
        if nsType == 10 {
            return UIEvent.keyDown(ObjC.msg0(event, "keyCode") as u32, modifiers: ObjC.msg0(event, "modifierFlags") as u32)
        }
        if nsType == 22 {
            ObjC.msg_point0(event, "locationInWindow", self.scratch)
            let x: f32 = UnsafeRawBuffer.load<f64>(self.scratch, at: 0) as f32
            let y: f32 = size.height - (UnsafeRawBuffer.load<f64>(self.scratch, at: 1) as f32)
            return UIEvent.wheel(x: x, y: y, deltaY: ObjC.msg_f64_0(event, "scrollingDeltaY") as f32)
        }
        UIEvent.none()
    }
}
