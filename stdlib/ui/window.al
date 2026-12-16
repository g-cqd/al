/// Native macOS AppKit (`NSWindow` + `CAMetalLayer`) window host for `al.std.ui`.
///
/// 100% pure `al` via direct ObjC runtime and Metal ABI — zero C/Swift/ObjC bridge files.
/// Linear `NativeWindow` enforces deterministic teardown (`defer { window.close() }`), releases all
/// partially acquired `+1` handles on error paths, triple-buffers GPU commands via `MetalUIRenderer`,
/// caches swapchain size, supports Apple `presentsWithTransaction` synchronous live resize, and
/// blocks in AppKit's Mach event loop for 0.0% idle CPU.
mod al.std.ui.window

use al.std.ui.float_math
use al.std.ui.font_raster
use al.std.ui.geometry
use al.std.ui.input
use al.std.ui.metal_renderer
use al.std.ui.render

/// Internal AppKit `NSEvent` translation and scratch helpers for `NativeWindow`.
struct WindowEvents {
    fun inContent(_ x: f32, _ y: f32, _ size: Size) -> bool { x >= 0.0 && x <= size.width && y >= 0.0 && y <= size.height }
    fun translatePointer(nsType: u64, x: f32, y: f32, scratch: u64, size: Size) -> UIEvent spec { effects unsafe } {
        let inside: bool = WindowEvents.inContent(x, y, size)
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
    fun translate(event: u64, nsType: u64, scratch: u64, size: Size) -> UIEvent spec { effects unsafe } {
        if nsType == 1 || nsType == 2 || nsType == 5 || nsType == 6 {
            ObjC.msgPoint0(event, "locationInWindow", scratch)
            return WindowEvents.translatePointer(nsType: nsType, x: UnsafeRawBuffer.load<f64>(scratch, at: 0) as f32, y: UnsafeRawBuffer.load<f64>(scratch, at: 1) as f32, scratch: scratch, size: size)
        }
        if nsType == 10 { return UIEvent.keyDown(ObjC.msg0(event, "keyCode") as u32, modifiers: ObjC.msg0(event, "modifierFlags") as u32) }
        if nsType == 22 {
            ObjC.msgPoint0(event, "locationInWindow", scratch)
            let x: f32 = UnsafeRawBuffer.load<f64>(scratch, at: 0) as f32
            let ay: f32 = UnsafeRawBuffer.load<f64>(scratch, at: 1) as f32
            if !WindowEvents.inContent(x, ay, size) { return UIEvent.none() }
            let precise: u32 = (ObjC.msg0(event, "hasPreciseScrollingDeltas") & 255) != 0 ? 1 : 0
            let mods: u32 = precise | (((ObjC.msg0(event, "phase") & 63) as u32) << 1) | (((ObjC.msg0(event, "momentumPhase") & 63) as u32) << 7)
            return UIEvent.wheel(x: x, y: size.height - ay, deltaY: ObjC.msgFloat0(event, "scrollingDeltaY") as f32, modifiers: mods)
        }
        UIEvent.none()
    }

    fun releaseCustomAtlas(_ scratch: u64)
    spec { effects unsafe } {
        let customBuf: u64 = UnsafeRawBuffer.load<u64>(scratch, at: 12)
        let customTex: u64 = UnsafeRawBuffer.load<u64>(scratch, at: 13)
        if customTex != 0 { ObjC.void0(customTex, "release") }
        if customBuf != 0 { ObjC.void0(customBuf, "release") }
    }

    fun syncDrawableSize(metalLayer: u64, scratch: u64, pixelWidth: f64, pixelHeight: f64, scale: f64)
    spec { effects unsafe } {
        let lastWidth: f64 = UnsafeRawBuffer.load<f64>(scratch, at: 7)
        let lastHeight: f64 = UnsafeRawBuffer.load<f64>(scratch, at: 8)
        let lastScale: f64 = UnsafeRawBuffer.load<f64>(scratch, at: 9)
        if pixelWidth != lastWidth || pixelHeight != lastHeight || scale != lastScale {
            ObjC.voidFloat1(metalLayer, "setContentsScale:", scale)
            ObjC.voidFloat2(metalLayer, "setDrawableSize:", pixelWidth, pixelHeight)
            UnsafeRawBuffer.store<f64>(scratch, at: 7, pixelWidth)
            UnsafeRawBuffer.store<f64>(scratch, at: 8, pixelHeight)
            UnsafeRawBuffer.store<f64>(scratch, at: 9, scale)
        }
    }

    fun allocScratch(nsWindow: u64, width: f32, height: f32, scale: f64) -> u64
    spec { effects unsafe } {
        let scratch: u64 = allocateZeroed(128, stride: 1)
        let resizeDel: u64 = ObjC.attachResizeDelegate(nsWindow)
        UnsafeRawBuffer.store<f64>(scratch, at: 7, (width as f64) * scale)
        UnsafeRawBuffer.store<f64>(scratch, at: 8, (height as f64) * scale)
        UnsafeRawBuffer.store<f64>(scratch, at: 9, scale)
        UnsafeRawBuffer.store<u64>(scratch, at: 11, resizeDel)
        scratch
    }
    fun bindR8Atlas(device: u64, scratch: u64, _ atlas: FontAtlas) -> bool
    spec { effects unsafe } {
        let bytes: u64 = (atlas.width as u64) * (atlas.height as u64)
        if bytes == 0 || bytes > 16_777_216 { return false }
        let pool: u64 = ObjC.autoreleasePush()
        let gpuBuf: u64 = ObjC.msg2(device, "newBufferWithLength:options:", bytes, 0)
        let tex: u64 = MetalUIRenderer.buildR8AtlasTexture(
            gpuBuffer: gpuBuf, pixels: atlas.rawPixels(), width: atlas.width, height: atlas.height
        )
        if gpuBuf == 0 || tex == 0 {
            if tex != 0 { ObjC.void0(tex, "release") }
            if gpuBuf != 0 { ObjC.void0(gpuBuf, "release") }
            ObjC.autoreleasePop(pool)
            return false
        }
        WindowEvents.releaseCustomAtlas(scratch)
        UnsafeRawBuffer.store<u64>(scratch, at: 12, gpuBuf)
        UnsafeRawBuffer.store<u64>(scratch, at: 13, tex)
        UnsafeRawBuffer.store<u64>(scratch, at: 14, atlas.headerAddress())
        UnsafeRawBuffer.store<u64>(scratch, at: 15, atlas.version())
        ObjC.autoreleasePop(pool)
        true
    }

    fun allNonZero(_ a: u64, _ b: u64, _ c: u64, _ d: u64, _ e: u64) -> bool {
        a != 0 && b != 0 && c != 0 && d != 0 && e != 0
    }
}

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
        let cap: u32 = ((maxCommands > 0 && maxCommands <= 65_532 ? maxCommands : 2048) + 3) & 0xFFFF_FFFC
        let pool: u64 = ObjC.autoreleasePush()
        let device: u64 = ObjC.metalDevice()
        if device == 0 {
            ObjC.autoreleasePop(pool)
            return NativeWindow.invalid()
        }
        let queue: u64 = ObjC.msg0(device, "newCommandQueue")
        let pipeline: u64 = MetalUIRenderer.buildPipeline(device: device)
        let atlasBuffer: u64 = ObjC.msg2(device, "newBufferWithLength:options:", 32_768, 0)
        let atlasTexture: u64 = MetalUIRenderer.buildAtlasTexture(atlasBuffer: atlasBuffer)
        let cmdGpu: u64 = ObjC.msg2(device, "newBufferWithLength:options:", (cap as u64) * 64 * 3, 0)
        let app: u64 = ObjC.msg0(ObjC.cls("NSApplication"), "sharedApplication")
        let coreOK: bool = WindowEvents.allNonZero(queue, pipeline, atlasTexture, cmdGpu, app)
        let nsWin: u64 = coreOK ? MetalUIRenderer.createNSWindow(app: app, width: clampedW, height: clampedH) : 0
        let view: u64 = nsWin != 0 ? ObjC.msg0(nsWin, "contentView") : 0
        let layer: u64 = nsWin != 0 ? ObjC.msg0(ObjC.cls("CAMetalLayer"), "layer") : 0
        if view == 0 || layer == 0 {
            if nsWin != 0 {
                ObjC.void0(nsWin, "close")
                ObjC.void0(nsWin, "release")
            }
            MetalUIRenderer.releaseHandles(
                device: device, queue: queue, pipeline: pipeline,
                atlasBuffer: atlasBuffer, atlasTexture: atlasTexture, commandBuffer: cmdGpu
            )
            ObjC.autoreleasePop(pool)
            return NativeWindow.invalid()
        }
        let _retainedLayer: u64 = ObjC.msg0(layer, "retain")
        let scale: f64 = MetalUIRenderer.configureWindowAndLayer(
            app: app, nsWindow: nsWin, contentView: view, metalLayer: layer,
            device: device, title: title, width: clampedW, height: clampedH
        )
        let mode: u64 = ObjC.msg0(ObjC.nsstring("kCFRunLoopDefaultMode"), "retain")
        let scratch: u64 = WindowEvents.allocScratch(nsWindow: nsWin, width: clampedW, height: clampedH, scale: scale)
        ObjC.autoreleasePop(pool)
        NativeWindow(
            app: app, nsWindow: nsWin, contentView: view, metalLayer: layer, device: device, queue: queue,
            pipeline: pipeline, atlasBuffer: atlasBuffer, atlasTexture: atlasTexture, commandGpuBuffer: cmdGpu,
            commandCapacity: cap, scratch: scratch, runLoopMode: mode
        )
    }

    /// Inert sentinel window handle when headless or Metal/AppKit is unavailable.
    pub fun invalid() -> NativeWindow {
        NativeWindow(
            app: 0, nsWindow: 0, contentView: 0, metalLayer: 0, device: 0, queue: 0, pipeline: 0,
            atlasBuffer: 0, atlasTexture: 0, commandGpuBuffer: 0, commandCapacity: 0, scratch: 0, runLoopMode: 0
        )
    }

    /// Returns `true` when the native window and Metal pipeline initialized cleanly.
    pub fun isValid(self) -> bool {
        self.nsWindow != 0 && self.metalLayer != 0 && self.pipeline != 0 && self.queue != 0
    }

    /// Returns `true` while the user has not closed the window.
    pub fun isOpen(self) -> bool { self.isValid() && ObjC.msg0(self.nsWindow, "isVisible") != 0 }

    /// Binds a dynamic `R8` `FontAtlas` (Inter / SF Pro) to this window's Metal GPU texture slot.
    pub fun setFontAtlas(self, _ atlas: FontAtlas) -> bool {
        if !self.isValid() || self.scratch == 0 { return false }
        WindowEvents.bindR8Atlas(device: self.device, scratch: self.scratch, atlas)
    }

    /// Synchronizes any newly on-demand-rasterized glyphs in `atlas` to the GPU (`0` work if unchanged!).
    pub fun syncFontAtlas(self, _ atlas: FontAtlas) {
        if !self.isValid() || self.scratch == 0 { return }
        if UnsafeRawBuffer.load<u64>(self.scratch, at: 14) != atlas.headerAddress() {
            let _ok: bool = self.setFontAtlas(atlas)
            return
        }
        let ver: u64 = atlas.version()
        if ver == UnsafeRawBuffer.load<u64>(self.scratch, at: 15) { return }
        let gpuBuf: u64 = UnsafeRawBuffer.load<u64>(self.scratch, at: 12)
        let dirty: u64 = atlas.takeDirtyByteRange()
        let off: u64 = dirty >> 32
        let len: u64 = dirty & 0xFFFF_FFFF
        MetalUIRenderer.syncR8AtlasBuffer(gpuBuffer: gpuBuf, pixels: atlas.rawPixels(), byteCount: len, byteOffset: off)
        UnsafeRawBuffer.store<u64>(self.scratch, at: 15, ver)
    }

    /// Updates the native window title bar text.
    pub fun setTitle(self, _ title: Str) {
        if !self.isValid() { return }
        let pool: u64 = ObjC.autoreleasePush()
        ObjC.void1(self.nsWindow, "setTitle:", ObjC.nsstring(title))
        ObjC.autoreleasePop(pool)
    }

    /// Current logical content size in points (tracks live window resize).
    pub fun contentSize(self) -> Size {
        if !self.isValid() || self.scratch == 0 { return Size(width: 0.0, height: 0.0) }
        ObjC.msgRect0(self.contentView, "bounds", self.scratch)
        let width: f64 = UnsafeRawBuffer.load<f64>(self.scratch, at: 2)
        let height: f64 = UnsafeRawBuffer.load<f64>(self.scratch, at: 3)
        Size(width: width as f32, height: height as f32)
    }

    /// Current HiDPI backing scale factor clamped into `[1.0, 4.0]`.
    pub fun backingScale(self) -> f32 { self.isValid() ? (MetalUIRenderer.clampedScale(nsWindow: self.nsWindow) as f32) : 1.0 }
    /// Returns an inert handle (`isValid() == false`) for interchangeable backend composition.
    pub fun invalidHandle() -> NativeWindow { NativeWindow.invalid() }
    /// Raw `NSWindow` pointer for `WindowBackdropHost` integration (`effects unsafe`).
    pub fun rawNSWindow(self) -> u64 spec { effects unsafe } { self.nsWindow }
    /// Raw `CAMetalLayer` pointer for `WindowBackdropHost` integration (`effects unsafe`).
    pub fun rawMetalLayer(self) -> u64 spec { effects unsafe } { self.metalLayer }
    /// Active display refresh rate in Hz (`120.0` on ProMotion, `60.0` on standard panels).
    pub fun refreshRateHz(self) -> f32 { MetalUIRenderer.refreshRateHz(nsWindow: self.nsWindow) }
    /// Native display frame interval in seconds (`1.0 / refreshRateHz()`).
    pub fun frameInterval(self) -> f64 { 1.0 / (self.refreshRateHz() as f64) }
    /// Polls one pending macOS AppKit event without blocking.
    pub fun pollEvent(self) -> UIEvent { self.waitEvent(timeoutSeconds: 0.0) }

    /// Waits up to `timeoutSeconds` in AppKit's event loop AND invokes `onResize` synchronously on every
    /// pixel of live window resize drag (instantaneous 60–120 Hz Metal redraw with zero resize lag!).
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
        let translated: UIEvent = WindowEvents.translate(event: event, nsType: ObjC.msg0(event, "type"), scratch: self.scratch, size: self.contentSize())
        ObjC.sendEventWithResize(self.app, event, onResize)
        ObjC.void0(self.app, "updateWindows")
        ObjC.autoreleasePop(pool)
        translated
    }

    /// Waits up to `timeoutSeconds` inside macOS AppKit's Mach event loop (0.0% idle CPU when waiting).
    pub fun waitEvent(self, timeoutSeconds: f64) -> UIEvent { self.waitEventLive(timeoutSeconds: timeoutSeconds) {} }

    /// Renders `displayList` onto the next `CAMetalLayer` drawable using packed `clearRGBA` (alpha `0x00` for glass).
    pub fun presentRGBA(self, _ displayList: DisplayList, clearRGBA: u32, synchronous: bool = false) -> bool {
        if !self.isValid() || self.scratch == 0 { return false }
        let pool: u64 = ObjC.autoreleasePush()
        let size: Size = self.contentSize()
        let scale: f64 = MetalUIRenderer.clampedScale(nsWindow: self.nsWindow)
        let pw: f64 = (FloatMath.max(size.width, 1.0) as f64) * scale
        let ph: f64 = (FloatMath.max(size.height, 1.0) as f64) * scale
        WindowEvents.syncDrawableSize(metalLayer: self.metalLayer, scratch: self.scratch, pixelWidth: pw, pixelHeight: ph, scale: scale)
        if synchronous { ObjC.void1(self.metalLayer, "setPresentsWithTransaction:", 1) }
        let drawable: u64 = ObjC.msg0(self.metalLayer, "nextDrawable")
        let pass: u64 = MetalUIRenderer.prepareClearPassRGBA(
            drawable: drawable, red: (((clearRGBA >> 24) & 255) as f64) / 255.0,
            green: (((clearRGBA >> 16) & 255) as f64) / 255.0, blue: (((clearRGBA >> 8) & 255) as f64) / 255.0,
            alpha: ((clearRGBA & 255) as f64) / 255.0
        )
        let cmdBuf: u64 = pass != 0 ? ObjC.msg0(self.queue, "commandBuffer") : 0
        let enc: u64 = cmdBuf != 0 ? ObjC.msg1(cmdBuf, "renderCommandEncoderWithDescriptor:", pass) : 0
        if enc == 0 {
            if synchronous { ObjC.void1(self.metalLayer, "setPresentsWithTransaction:", 0) }
            ObjC.autoreleasePop(pool)
            return false
        }
        UnsafeRawBuffer.store<f32>(self.scratch, at: 8, pw as f32)
        UnsafeRawBuffer.store<f32>(self.scratch, at: 9, ph as f32)
        UnsafeRawBuffer.store<f32>(self.scratch, at: 10, scale as f32)
        UnsafeRawBuffer.store<f32>(self.scratch, at: 11, 0.0)
        let customAtlas: u64 = UnsafeRawBuffer.load<u64>(self.scratch, at: 13)
        MetalUIRenderer.encodeDraw(encoder: enc, pipeline: self.pipeline, atlasTexture: customAtlas != 0 ? customAtlas : self.atlasTexture, commandGpuBuffer: self.commandGpuBuffer, commandCapacity: self.commandCapacity, scratch: self.scratch, displayList)
        ObjC.void0(enc, "endEncoding")
        MetalUIRenderer.commitDrawable(metalLayer: self.metalLayer, commandBuffer: cmdBuf, drawable: drawable, synchronous: synchronous)
        ObjC.autoreleasePop(pool)
        true
    }
    /// Renders `displayList` onto the next `CAMetalLayer` drawable (`synchronous: true` for tear-free live resize).
    pub fun present(self, _ displayList: DisplayList, clearRed: f64 = 0.07, clearGreen: f64 = 0.07, clearBlue: f64 = 0.09, synchronous: bool = false) -> bool {
        let r: u32 = FloatMath.clamp((clearRed * 255.0 + 0.5) as f32, lower: 0.0, upper: 255.0) as u32
        let g: u32 = FloatMath.clamp((clearGreen * 255.0 + 0.5) as f32, lower: 0.0, upper: 255.0) as u32
        let b: u32 = FloatMath.clamp((clearBlue * 255.0 + 0.5) as f32, lower: 0.0, upper: 255.0) as u32
        self.presentRGBA(displayList, clearRGBA: (r << 24) | (g << 16) | (b << 8) | 0xFF, synchronous: synchronous)
    }
    /// Consumes and releases the native window, Metal pipeline, textures, and scratch memory.
    pub fun close(move self) {
        let pool: u64 = ObjC.autoreleasePush()
        if self.nsWindow != 0 {
            ObjC.void1(self.nsWindow, "setDelegate:", 0)
            ObjC.void0(self.nsWindow, "close")
            ObjC.void0(self.nsWindow, "release")
        }
        if self.metalLayer != 0 { ObjC.void0(self.metalLayer, "release") }
        MetalUIRenderer.releaseHandles(device: self.device, queue: self.queue, pipeline: self.pipeline, atlasBuffer: self.atlasBuffer, atlasTexture: self.atlasTexture, commandBuffer: self.commandGpuBuffer)
        if self.runLoopMode != 0 { ObjC.void0(self.runLoopMode, "release") }
        if self.scratch != 0 {
            let resizeDel: u64 = UnsafeRawBuffer.load<u64>(self.scratch, at: 11)
            if resizeDel != 0 { ObjC.void0(resizeDel, "release") }
            WindowEvents.releaseCustomAtlas(self.scratch)
            UnsafeRawBuffer.free(self.scratch)
        }
        ObjC.autoreleasePop(pool)
    }
}
