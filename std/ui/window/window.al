/// Native macOS AppKit (`NSWindow` + `CAMetalLayer`) window host (`al.std.ui.window.window`) —
/// primary type `NativeWindow`.
///
/// Built on `al.std.platform.objc.objc_runtime` (`ObjCObject`, `ObjCClass`, linear `AutoreleaseScope`, image-verified
/// framework lookups) with zero direct `ObjC.*` calls.
///
/// ```al
/// let inv: NativeWindow = NativeWindow.invalid()
/// let open: bool = inv.isOpen
/// inv.close()
/// !open
/// ```
proven mod al.std.ui.window.window

use al.std.graphics.font.font_raster
use al.std.graphics.render.metal_renderer
use al.std.graphics.render.render
use al.std.math.float_math
use al.std.math.geometry
use al.std.platform.objc.objc_object
use al.std.platform.objc.objc_runtime
use al.std.ui.core.input
use al.std.ui.window.appkit_events
use al.std.ui.window.titlebar_probe
use al.std.ui.window.window_backdrop

@target(darwin)
extern "C" {
    fun CFRunLoopGetMain() -> u64
    fun CFRunLoopWakeUp(_ rl: u64)
}

/// Internal custom atlas & handle helpers for `NativeWindow`.
struct WindowEvents {
    static fun releaseCustomAtlas(_ scratch: u64)
    spec { effects unsafe } {
        let sc: *u64 = scratch
        ObjCObject.fromRaw(sc[13]).releaseObject()
        ObjCObject.fromRaw(sc[12]).releaseObject()
    }

    static fun syncDrawableSize(metalLayer: ObjCObject, scratch: u64, pixelWidth: f64, pixelHeight: f64, scale: f64)
    spec { effects unsafe } {
        var sf: *f64 = scratch
        let lastWidth: f64 = sf[7]
        let lastHeight: f64 = sf[8]
        let lastScale: f64 = sf[9]
        if pixelWidth != lastWidth || pixelHeight != lastHeight || scale != lastScale {
            metalLayer.callVoidFloat1("setContentsScale:", scale)
            metalLayer.callVoidFloat2("setDrawableSize:", pixelWidth, pixelHeight)
            sf[7] = pixelWidth
            sf[8] = pixelHeight
            sf[9] = scale
        }
    }

    static fun configureChromeAndProMotion(nsWin: ObjCObject, layer: ObjCObject, transparentTitlebar: bool)
    spec { effects unsafe } {
        if transparentTitlebar {
            let _sep: bool = ObjCRuntime.setUIntIfSupported(nsWin, selector: "setTitlebarSeparatorStyle:", value: 1)
            layer.callVoidUInt("setOpaque:", 0)
        }
        let hz: f32 = MetalUIRenderer.refreshRateHz(nsWindow: nsWin.rawAddress)
        let _dc: bool = ObjCRuntime.setUIntIfSupported(layer, selector: "setMaximumDrawableCount:", value: hz > 65.0 ? 3 : 2)
    }

    static fun allocScratch(nsWindow: ObjCObject, width: f32, height: f32, scale: f64) -> u64
    spec { effects unsafe } {
        // 160 B = 20 x u64: [0..15] existing slots, [16]=lastMouseDownNSEvent, [17]=titlebarWakeupObserver, [18]=backdropHostSlots
        let scratch: u64 = allocateZeroed(160, stride: 1)
        let resizeDel: ObjCObject = ObjCRuntime.attachResizeDelegate(nsWindow)
        let wakeupObs: u64 = TitlebarProbe.attachWakeupObserver(nsWindow: nsWindow.rawAddress)
        let bdHost = WindowBackdropHost()
        var sf: *f64 = scratch
        var su: *u64 = scratch
        sf[7] = (width as f64) * scale
        sf[8] = (height as f64) * scale
        sf[9] = scale
        su[11] = resizeDel.rawAddress
        su[17] = wakeupObs
        su[18] = bdHost.intoRawSlots()
        scratch
    }

    static fun bindR8Atlas(device: ObjCObject, scratch: u64, _ atlas: FontAtlas) -> bool
    spec { effects unsafe } {
        let bytes: u64 = (atlas.width as u64) * (atlas.height as u64)
        if bytes == 0 || bytes > 16_777_216 {
            return false
        }
        let _pool = AutoreleaseScope.push()
        let gpuBuf: ObjCObject = device.send2UInt("newBufferWithLength:options:", bytes, 0)
        let tex = ObjCObject.fromRaw(
            MetalUIRenderer.buildR8AtlasTexture(
                gpuBuffer: gpuBuf.rawAddress, pixels: atlas.rawPixels, width: atlas.width, height: atlas.height
            )
        )
        if gpuBuf.isNull || tex.isNull {
            tex.releaseObject()
            gpuBuf.releaseObject()
            return false
        }
        WindowEvents.releaseCustomAtlas(scratch)
        var su: *u64 = scratch
        su[12] = gpuBuf.rawAddress
        su[13] = tex.rawAddress
        su[14] = atlas.headerAddress()
        su[15] = atlas.version()
        true
    }

    static fun allNonZero(_ a: u64, _ b: u64, _ c: u64, _ d: u64, _ e: u64) -> bool {
        a != 0 && b != 0 && c != 0 && d != 0 && e != 0
    }
}

/// Linear handle to a live native macOS AppKit `NSWindow` backed by a Metal `CAMetalLayer`.
pub linear struct NativeWindow {
    let app: ObjCObject
    let nsWindow: ObjCObject
    let contentView: ObjCObject
    let metalLayer: ObjCObject
    let device: ObjCObject
    let queue: ObjCObject
    let pipeline: u64
    let atlasBuffer: u64
    let atlasTexture: u64
    let commandGpuBuffer: u64
    let commandCapacity: u32
    let scratch: u64
    let runLoopMode: ObjCObject

    /// Opens a native macOS Metal-backed window (`title`, logical `width` x `height`, `maxCommands` per frame).
    pub static fun open(
        title: Str, width: f32, height: f32, maxCommands: u32 = 2048,
        styleMask: u64 = 15, transparentTitlebar: bool = false
    ) -> NativeWindow {
        let clampedW: f32 = FloatMath.clamp(width, lower: 160.0, upper: 8192.0)
        let clampedH: f32 = FloatMath.clamp(height, lower: 120.0, upper: 8192.0)
        let cap: u32 = ((maxCommands > 0 && maxCommands <= 65_532 ? maxCommands : 2048) + 3) & 0xFFFF_FFFC
        let _pool: AutoreleaseScope = unsafe { AutoreleaseScope.push() }
        let device: ObjCObject = unsafe { ObjCRuntime.metalDevice() }
        if device.isNull { return NativeWindow.invalid() }
        let queue: ObjCObject = unsafe { device.send0("newCommandQueue") }
        let pipeline: u64 = unsafe { MetalUIRenderer.buildPipeline(device: unsafe { device.rawAddress }) }
        let atlasBuffer: u64 = unsafe { device.send2UInt("newBufferWithLength:options:", 32_768, 0).rawAddress }
        let atlasTexture: u64 = unsafe { MetalUIRenderer.buildAtlasTexture(atlasBuffer: atlasBuffer) }
        let cmdGpu: u64 = unsafe { device.send2UInt("newBufferWithLength:options:", (cap as u64) * 64 * 3, 0).rawAddress }
        let app: ObjCObject = unsafe { ObjCRuntime.lookupClass("NSApplication", image: .appKit).send0("sharedApplication") }
        let coreOK: bool = WindowEvents.allNonZero(unsafe { queue.rawAddress }, pipeline, atlasTexture, cmdGpu, unsafe { app.rawAddress })
        let nsWin: ObjCObject = unsafe { ObjCObject.fromRaw(
                coreOK ? MetalUIRenderer.createNSWindow(app: unsafe { app.rawAddress }, width: clampedW, height: clampedH, styleMask: styleMask, transparentTitlebar: transparentTitlebar) : 0
            ) }
        let view: ObjCObject = unsafe { nsWin.send0("contentView") }
        let layer: ObjCObject = nsWin.isValid ? unsafe { ObjCRuntime.lookupClass("CAMetalLayer", image: .quartzCore).send0("layer") } : ObjCObject.null
        if view.isNull || layer.isNull {
            if nsWin.isValid { unsafe { nsWin.callVoid("close") }
                unsafe { nsWin.releaseObject() } }
            unsafe { MetalUIRenderer.releaseHandles(device: unsafe { device.rawAddress }, queue: unsafe { queue.rawAddress }, pipeline: pipeline, atlasBuffer: atlasBuffer, atlasTexture: atlasTexture, commandBuffer: cmdGpu) }
            return NativeWindow.invalid()
        }
        let _retainedLayer: ObjCObject = unsafe { layer.retainObject() }
        let scale: f64 = unsafe { MetalUIRenderer.configureWindowAndLayer(app: unsafe { app.rawAddress }, nsWindow: unsafe { nsWin.rawAddress }, contentView: unsafe { view.rawAddress }, metalLayer: unsafe { layer.rawAddress }, device: unsafe { device.rawAddress }, title: title, width: clampedW, height: clampedH) }
        unsafe { WindowEvents.configureChromeAndProMotion(nsWin: nsWin, layer: layer, transparentTitlebar: transparentTitlebar) }
        let mode: ObjCObject = unsafe { ObjCRuntime.nsString("kCFRunLoopDefaultMode").retainObject() }
        let scratch: u64 = unsafe { WindowEvents.allocScratch(nsWindow: nsWin, width: clampedW, height: clampedH, scale: scale) }
        NativeWindow(
            app: app, nsWindow: nsWin, contentView: view, metalLayer: layer, device: device, queue: queue,
            pipeline: pipeline, atlasBuffer: atlasBuffer, atlasTexture: atlasTexture, commandGpuBuffer: cmdGpu,
            commandCapacity: cap, scratch: scratch, runLoopMode: mode
        )
    }

    /// Opens a modern chromeless full-bleed Apple Glass / Standard Material window (traffic lights preserved, zero titlebar chrome).
    pub static fun openChromeless(
        title: Str, width: f32, height: f32, material: WindowMaterialMode = WindowMaterialMode.automatic,
        maxCommands: u32 = 2048, resizable: bool = true
    ) -> NativeWindow {
        // Chromeless styleMask: Titled (1) | Closable (2) | Miniaturizable (4) | Resizable (8) | FullSizeContentView (32768)
        let mask: u64 = 1 | 2 | 4 | (resizable ? 8 : 0) | 32_768
        let win: NativeWindow = NativeWindow.open(title: title, width: width, height: height, maxCommands: maxCommands, styleMask: mask, transparentTitlebar: true)
        if win.isValid { let _eff: WindowMaterialMode = win.setMaterialMode(material) }
        win
    }

    /// Inert sentinel window handle when headless or Metal/AppKit is unavailable.
    pub static fun invalid() -> NativeWindow {
        NativeWindow(
            app: ObjCObject.null, nsWindow: ObjCObject.null, contentView: ObjCObject.null,
            metalLayer: ObjCObject.null, device: ObjCObject.null, queue: ObjCObject.null,
            pipeline: 0, atlasBuffer: 0, atlasTexture: 0, commandGpuBuffer: 0,
            commandCapacity: 0, scratch: 0, runLoopMode: ObjCObject.null
        )
    }

    /// Returns `true` when the native window and Metal pipeline initialized cleanly.
    pub var isValid: bool {
        self.nsWindow.isValid && self.metalLayer.isValid && self.pipeline != 0 && self.queue.isValid
    }

    /// Returns `true` while the user has not closed the window.
    pub var isOpen: bool {
        self.isValid && unsafe { self.nsWindow.callBool("isVisible") }
    }

    /// Binds a dynamic `R8` `FontAtlas` (Inter / SF Pro) to this window's Metal GPU texture slot.
    pub fun setFontAtlas(_ atlas: FontAtlas) -> bool {
        if !self.isValid || self.scratch == 0 {
            return false
        }
        unsafe { WindowEvents.bindR8Atlas(device: self.device, scratch: self.scratch, atlas) }
    }

    /// Synchronizes any newly on-demand-rasterized glyphs in `atlas` to the GPU (`0` work if unchanged).
    pub fun syncFontAtlas(_ atlas: FontAtlas) {
        if !self.isValid || self.scratch == 0 {
            return
        }
        var su: *u64 = self.scratch
        if unsafe { su[14] } != unsafe { atlas.headerAddress() } {
            let _ok: bool = self.setFontAtlas(atlas)
            return
        }
        let ver: u64 = atlas.version()
        if ver == unsafe { su[15] } {
            return
        }
        let gpuBuf: u64 = unsafe { su[12] }
        let dirty: u64 = atlas.takeDirtyByteRange()
        let off: u64 = dirty >> 32
        let len: u64 = dirty & 0xFFFF_FFFF
        unsafe {
            MetalUIRenderer.syncR8AtlasBuffer(gpuBuffer: gpuBuf, pixels: atlas.rawPixels, byteCount: len, byteOffset: off)
            su[15] = ver
        }
    }

    /// Updates the native window title bar text.
    pub fun setTitle(_ title: Str) {
        if !self.isValid {
            return
        }
        let _pool: AutoreleaseScope = unsafe { AutoreleaseScope.push() }
        unsafe { self.nsWindow.callVoidObject("setTitle:", unsafe { ObjCRuntime.nsString(title) }) }
    }

    /// Shows (`makeKeyAndOrderFront:` + activate) or hides (`orderOut:`) the native window (`NSStatusBar` Show/Hide).
    pub fun setVisible(_ visible: bool) {
        if !self.isValid || Target.os != .macOS {
            return
        }
        let _pool: AutoreleaseScope = unsafe { AutoreleaseScope.push() }
        if visible {
            let app: ObjCObject = unsafe { ObjCRuntime.lookupClass("NSApplication", image: .appKit).send0("sharedApplication") }
            unsafe { app.callVoidUInt("activateIgnoringOtherApps:", 1) }
            unsafe { self.nsWindow.callVoidUInt("makeKeyAndOrderFront:", 0) }
        } else {
            unsafe { self.nsWindow.callVoidUInt("orderOut:", 0) }
        }
    }

    /// Current logical content size in points (tracks live window resize).
    pub var contentSize: Size {
        if !self.isValid || self.scratch == 0 {
            return Size(width: 0.0, height: 0.0)
        }
        let activeView: ObjCObject = unsafe { self.nsWindow.send0("contentView") }
        let targetView: ObjCObject = activeView.isValid ? activeView : self.contentView
        unsafe { targetView.callRect("bounds", scratch: self.scratch) }
        let sf: *f64 = self.scratch
        let bw: f64 = unsafe { sf[2] }
        let bh: f64 = unsafe { sf[3] }
        if targetView.rawAddress != self.contentView.rawAddress && bw > 0.0 && bh > 0.0 {
            unsafe { self.contentView.callVoidRect("setFrame:", 0.0, 0.0, bw, bh) }
        }
        Size(width: bw as f32, height: bh as f32)
    }

    /// Current HiDPI backing scale factor clamped into `[1.0, 4.0]`.
    pub var backingScale: f32 {
        self.isValid ? (unsafe { MetalUIRenderer.clampedScale(nsWindow: self.nsWindow.rawAddress) } as f32) : 1.0
    }
    /// Returns an inert handle (`isValid == false`) for interchangeable backend composition.
    pub static fun invalidHandle() -> NativeWindow { NativeWindow.invalid() }
    /// Raw `NSWindow` pointer for `WindowBackdropHost` integration (`effects unsafe`).
    pub var rawNSWindow: u64 spec { effects unsafe } { self.nsWindow.rawAddress }
    /// Raw `CAMetalLayer` pointer for `WindowBackdropHost` integration (`effects unsafe`).
    pub var rawMetalLayer: u64 spec { effects unsafe } { self.metalLayer.rawAddress }
    /// Active display refresh rate in Hz (`120.0` on ProMotion, `60.0` on standard panels).
    pub var refreshRateHz: f32 {
        unsafe { MetalUIRenderer.refreshRateHz(nsWindow: self.nsWindow.rawAddress) }
    }
    /// Native display frame interval in seconds (`1.0 / refreshRateHz`).
    pub var frameInterval: f64 { 1.0 / (self.refreshRateHz as f64) }
    /// Polls one pending macOS AppKit event without blocking.
    pub fun pollEvent() -> UIEvent { self.waitEvent(timeoutSeconds: 0.0) }

    /// Waits up to `timeoutSeconds` in AppKit's event loop AND invokes `onResize` synchronously on live resize.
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
        if self.scratch != 0 {
            var su: *u64 = self.scratch
            if nsType == 1 { unsafe { su[16] = event.rawAddress } }
            else if nsType == 2 { unsafe { su[16] = 0 } }
        }
        let translated: UIEvent = unsafe { AppKitEvents.translate(
                event: unsafe { event.rawAddress }, nsWindow: unsafe { self.nsWindow.rawAddress },
                nsType: nsType, scratch: self.scratch, size: self.contentSize
            ) }
        unsafe { ObjCRuntime.sendEventWithResize(self.app, event, onResize) }
        unsafe { self.app.callVoid("updateWindows") }
        translated
    }

    /// Measures live titlebar safe area (traffic lights, macOS "Being Shared" capsule, RTL, fullscreen).
    pub fun titlebarSafeArea() -> TitlebarSafeArea {
        self.isValid ? TitlebarProbe.measure(nsWindow: unsafe { self.nsWindow.rawAddress }, contentView: unsafe { self.contentView.rawAddress }) : TitlebarSafeArea.standard(isMacOS26: false)
    }

    /// Applies `mode` (`.automatic`, `.liquidGlass`, `.appleMaterial`, `.opaque`) respecting live Reduce Transparency.
    pub fun setMaterialMode(_ mode: WindowMaterialMode, clearGlass: bool = false, tintRGBA: u32 = 0, opaqueRGBA: u32 = 0x1013_1CFF) -> WindowMaterialMode {
        if !self.isValid || self.scratch == 0 { return WindowMaterialMode.opaque }
        let rawSlots: u64 = unsafe { (self.scratch as *u64)[18] }
        let host: WindowBackdropHost = WindowBackdropHost.fromRawSlots(rawSlots)
        let eff: WindowMaterialMode = unsafe { host.applyMode(mode, nsWindow: self.nsWindow.rawAddress, contentLayer: self.metalLayer.rawAddress, metalView: self.contentView.rawAddress, clearGlass: clearGlass, tintRGBA: tintRGBA, opaqueRGBA: opaqueRGBA) }
        let _keep: u64 = host.intoRawSlots()
        eff
    }

    /// Initiates a native macOS WindowServer drag using `performWindowDragWithEvent:` for custom chromeless drag strips.
    pub fun beginWindowDrag() -> bool {
        if !self.isValid || Target.os != .macOS { return false }
        let _pool: AutoreleaseScope = unsafe { AutoreleaseScope.push() }
        let lastDown: u64 = self.scratch != 0 ? unsafe { (self.scratch as *u64)[16] } : 0
        let ev: ObjCObject = lastDown != 0 ? unsafe { ObjCObject.fromRaw(lastDown) } : unsafe { self.app.send0("currentEvent") }
        if ev.isNull { return false }
        unsafe { self.nsWindow.callVoidObject("performWindowDragWithEvent:", ev) }
        true
    }

    /// Renders `displayList` onto a fully transparent Metal clear (`0x0000_0000`) so native Apple Glass / Vibrancy shines through.
    pub fun presentTransparent(_ displayList: DisplayList, synchronous: bool = false) -> bool {
        self.presentRGBA(displayList, clearRGBA: 0x0000_0000, synchronous: synchronous)
    }

    /// Waits up to `timeoutSeconds` inside macOS AppKit's Mach event loop (`0.0%` idle CPU when waiting).
    pub fun waitEvent(timeoutSeconds: f64) -> UIEvent {
        self.waitEventLive(timeoutSeconds: timeoutSeconds) {}
    }

    /// Posts a synthetic AppKit `NSEventTypeApplicationDefined` (`15`) event to `NSApp` and wakes
    /// the main `CFRunLoop` so background worker threads wake `waitEvent` immediately with `0.0%` idle CPU.
    pub static fun postWakeupEvent() -> bool {
        switch Target.os {
            case .macOS {
                let _pool: AutoreleaseScope = unsafe { AutoreleaseScope.push() }
                let appCls: ObjCClass = ObjCRuntime.lookupClass("NSApplication", image: .appKit)
                let evCls: ObjCClass = ObjCRuntime.lookupClass("NSEvent", image: .appKit)
                let invCls: ObjCClass = ObjCRuntime.lookupClass("NSInvocation", image: .foundation)
                if !appCls.isValid || !evCls.isValid || !invCls.isValid { return false }
                let app: ObjCObject = unsafe { appCls.send0("sharedApplication") }
                if app.isNull { return false }
                let sel: u64 = unsafe { ObjCRuntime.selector("otherEventWithType:location:modifierFlags:timestamp:windowNumber:context:subtype:data1:data2:") }
                let sig: ObjCObject = sel != 0 ? unsafe { evCls.send1UInt("methodSignatureForSelector:", sel) } : ObjCObject.null
                let inv: ObjCObject = sig.isValid ? unsafe { invCls.send1Object("invocationWithMethodSignature:", sig) } : ObjCObject.null
                if inv.isNull {
                    let rl: u64 = CFRunLoopGetMain()
                    if rl != 0 { CFRunLoopWakeUp(rl) }
                    return false
                }
                var evType = Span<u64>(stack: 1)
                var zero16 = Span<u64>(stack: 2)
                var retEv = Span<u64>(stack: 1)
                evType[0] = 15
                unsafe {
                    inv.callVoidObject("setTarget:", ObjCObject.fromRaw(evCls.rawAddress))
                    inv.callVoidUInt("setSelector:", sel)
                    inv.callVoid2UInt("setArgument:atIndex:", evType.rawPtr as u64, 2)
                    for idx in 3..11 {
                        inv.callVoid2UInt("setArgument:atIndex:", zero16.rawPtr as u64, idx as u64)
                    }
                    inv.callVoid("invoke")
                    inv.callVoidUInt("getReturnValue:", retEv.rawPtr as u64)
                    if retEv[0] != 0 {
                        app.callVoid2UInt("postEvent:atStart:", retEv[0], 0)
                    }
                }
                let rl: u64 = CFRunLoopGetMain()
                if rl != 0 { CFRunLoopWakeUp(rl) }
                retEv[0] != 0
            }
            default { false }
        }
    }

    /// Renders `displayList` onto the next `CAMetalLayer` drawable using packed `clearRGBA`.
    pub fun presentRGBA(_ displayList: DisplayList, clearRGBA: u32, synchronous: bool = false) -> bool {
        if !self.isValid || self.scratch == 0 {
            return false
        }
        let _pool: AutoreleaseScope = unsafe { AutoreleaseScope.push() }
        let size: Size = self.contentSize
        let scale: f64 = unsafe { MetalUIRenderer.clampedScale(nsWindow: self.nsWindow.rawAddress) }
        let pw: f64 = (FloatMath.max(size.width, 1.0) as f64) * scale
        let ph: f64 = (FloatMath.max(size.height, 1.0) as f64) * scale
        unsafe { WindowEvents.syncDrawableSize(metalLayer: self.metalLayer, scratch: self.scratch, pixelWidth: pw, pixelHeight: ph, scale: scale) }
        if synchronous {
            unsafe { self.metalLayer.callVoidUInt("setPresentsWithTransaction:", 1) }
        }
        let drawable: ObjCObject = unsafe { self.metalLayer.send0("nextDrawable") }
        let pass: u64 = unsafe { MetalUIRenderer.prepareClearPassRGBA(
                drawable: drawable.rawAddress, red: (((clearRGBA >> 24) & 255) as f64) / 255.0,
                green: (((clearRGBA >> 16) & 255) as f64) / 255.0, blue: (((clearRGBA >> 8) & 255) as f64) / 255.0,
                alpha: ((clearRGBA & 255) as f64) / 255.0
            ) }
        let cmdBuf: ObjCObject = pass != 0 ? unsafe { self.queue.send0("commandBuffer") } : ObjCObject.null
        let enc: ObjCObject = cmdBuf.isValid ? unsafe { cmdBuf.send1UInt("renderCommandEncoderWithDescriptor:", pass) } : ObjCObject.null
        if enc.isNull {
            if synchronous {
                unsafe { self.metalLayer.callVoidUInt("setPresentsWithTransaction:", 0) }
            }
            return false
        }
        unsafe {
            var sf32: *f32 = self.scratch
            sf32[8] = pw as f32
            sf32[9] = ph as f32
            sf32[10] = scale as f32
            sf32[11] = 0.0
        }
        let customAtlas: u64 = unsafe { (self.scratch as *u64)[13] }
        unsafe { MetalUIRenderer.encodeDraw(
                encoder: enc.rawAddress, pipeline: self.pipeline,
                atlasTexture: customAtlas != 0 ? customAtlas : self.atlasTexture,
                commandGpuBuffer: self.commandGpuBuffer, commandCapacity: self.commandCapacity,
                scratch: self.scratch, displayList
            ) }
        unsafe { enc.callVoid("endEncoding") }
        unsafe { MetalUIRenderer.commitDrawable(
                metalLayer: self.metalLayer.rawAddress, commandBuffer: cmdBuf.rawAddress,
                drawable: drawable.rawAddress, synchronous: synchronous
            ) }
        true
    }

    /// Renders `displayList` onto the next `CAMetalLayer` drawable (`synchronous: true` for tear-free live resize).
    pub fun present(_ displayList: DisplayList, clearRed: f64 = 0.07, clearGreen: f64 = 0.07, clearBlue: f64 = 0.09, synchronous: bool = false) -> bool {
        let r = FloatMath.clamp((clearRed * 255.0 + 0.5) as f32, lower: 0.0, upper: 255.0) as u32
        let g = FloatMath.clamp((clearGreen * 255.0 + 0.5) as f32, lower: 0.0, upper: 255.0) as u32
        let b = FloatMath.clamp((clearBlue * 255.0 + 0.5) as f32, lower: 0.0, upper: 255.0) as u32
        self.presentRGBA(displayList, clearRGBA: (r << 24) | (g << 16) | (b << 8) | 0xFF, synchronous: synchronous)
    }

    /// Consumes and releases the native window, backdrop host, observers, Metal pipeline, textures, and scratch memory.
    pub consuming fun close() {
        let _pool: AutoreleaseScope = unsafe { AutoreleaseScope.push() }
        if self.scratch != 0 {
            let bdRaw: u64 = unsafe { (self.scratch as *u64)[18] }
            if bdRaw != 0 { WindowBackdropHost.fromRawSlots(bdRaw).release() }
            unsafe { TitlebarProbe.detachWakeupObserver((self.scratch as *u64)[17]) }
        }
        if self.nsWindow.isValid {
            unsafe { self.nsWindow.callVoidUInt("setDelegate:", 0) }
            unsafe { self.nsWindow.callVoid("close") }
            unsafe { self.nsWindow.releaseObject() }
        }
        unsafe { self.metalLayer.releaseObject() }
        unsafe { MetalUIRenderer.releaseHandles(
                device: self.device.rawAddress, queue: self.queue.rawAddress, pipeline: self.pipeline,
                atlasBuffer: self.atlasBuffer, atlasTexture: self.atlasTexture, commandBuffer: self.commandGpuBuffer
            ) }
        unsafe { self.runLoopMode.releaseObject() }
        if self.scratch != 0 {
            unsafe {
                ObjCObject.fromRaw((self.scratch as *u64)[11]).releaseObject()
                WindowEvents.releaseCustomAtlas(self.scratch)
                UnsafeRawBuffer.free(self.scratch)
            }
        }
    }
}
