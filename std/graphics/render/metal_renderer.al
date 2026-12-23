/// Metal render pipeline (`MTLRenderPipelineState`) and zero-copy `GlyphAtlas` texture setup
/// + triple-buffered command ring upload (`al.std.graphics.render.metal_renderer`) — primary type `MetalUIRenderer`.
///
/// Built on `al.std.platform.objc.objc_runtime` (`ObjCObject`, `ObjCClass`, image-verified framework lookups)
/// with zero direct `ObjC.*` calls.
///
/// ```al
/// let t0: f64 = MetalUIRenderer.uptimeSeconds()
/// let sc: f64 = unsafe { MetalUIRenderer.clampedScale(nsWindow: 0) }
/// t0 > 0.0 && sc >= 1.0 && sc <= 4.0
/// ```
proven mod al.std.graphics.render.metal_renderer

use al.std.graphics.render.glyph
use al.std.graphics.render.render
use al.std.platform.objc.objc_object
use al.std.platform.objc.objc_runtime
use al.std.time.clock

/// Internal Metal `MTLBinaryArchive` disk PSO cache helper (Impeller/GPUI-style warm start).
struct MetalArchiveCache {
    /// Resolves a user-private Metal binary-archive URL inside `NSCachesDirectory` (`0700`),
    /// never using world-writable `/tmp/` (`AL-SEC-33`).
    private static fun privateArchiveUrl() -> ObjCObject
    spec { effects unsafe } {
        let fm: ObjCObject = ObjCRuntime.lookupClass("NSFileManager", image: .foundation).send0("defaultManager")
        if fm.isNull() {
            return ObjCObject.null()
        }
        // NSCachesDirectory = 13, NSUserDomainMask = 1, create = YES (1)
        let cachesUrl: ObjCObject = fm.send2UInt("URLsForDirectory:inDomains:", 13, 1)
            .send0("firstObject")
        if cachesUrl.isNull() {
            return ObjCObject.null()
        }
        cachesUrl.send1("URLByAppendingPathComponent:", ObjCRuntime.nsString("al_ui_pso_v5.metallib"))
    }

    static fun attachOrSave(device: ObjCObject, descriptor: ObjCObject) -> ObjCObject
    spec { effects unsafe } {
        let url: ObjCObject = MetalArchiveCache.privateArchiveUrl()
        let archDesc: ObjCObject = ObjCRuntime.lookupClass("MTLBinaryArchiveDescriptor", image: .metal).allocInit()
        if url.isNull() || archDesc.isNull() {
            archDesc.releaseObject()
            return ObjCObject.null()
        }
        archDesc.callVoidObject("setUrl:", url)
        let existing: ObjCObject = device.send2UInt("newBinaryArchiveWithDescriptor:error:", archDesc.rawAddress(), 0)
        if existing.isValid() {
            let arr: ObjCObject = ObjCRuntime.lookupClass("NSArray", image: .foundation).send1Object("arrayWithObject:", existing)
            if arr.isValid() {
                descriptor.callVoidObject("setBinaryArchives:", arr)
            }
            archDesc.releaseObject()
            return existing
        }
        archDesc.callVoidUInt("setUrl:", 0)
        let fresh: ObjCObject = device.send2UInt("newBinaryArchiveWithDescriptor:error:", archDesc.rawAddress(), 0)
        archDesc.releaseObject()
        if fresh.isValid() {
            let added: ObjCObject = fresh.send2UInt("addRenderPipelineFunctionsWithDescriptor:error:", descriptor.rawAddress(), 0)
            if added.isValid() {
                let _saved: ObjCObject = fresh.send2UInt("serializeToURL:error:", url.rawAddress(), 0)
            }
        }
        fresh
    }
}

/// Metal render pipeline and texture helpers shared by macOS AppKit and iOS UIKit window hosts.
pub struct MetalUIRenderer: Sendable {
    /// Compiles `UIShader.source()` and creates an alpha-blended `BGRA8Unorm` `MTLRenderPipelineState`.
    pub static fun buildPipeline(device: u64) -> u64
    spec { effects unsafe } {
        let dev = ObjCObject.fromRaw(device)
        let src: ObjCObject = ObjCRuntime.nsString(UIShader.source())
        let library: ObjCObject = dev.send3UInt("newLibraryWithSource:options:error:", src.rawAddress(), 0, 0)
        if library.isNull() {
            return 0
        }
        let vertexFn: ObjCObject = library.send1("newFunctionWithName:", ObjCRuntime.nsString(UIShader.vertexEntry))
        let fragmentFn: ObjCObject = library.send1("newFunctionWithName:", ObjCRuntime.nsString(UIShader.fragmentEntry))
        if vertexFn.isNull() || fragmentFn.isNull() {
            vertexFn.releaseObject()
            fragmentFn.releaseObject()
            library.releaseObject()
            return 0
        }
        let descriptor: ObjCObject = ObjCRuntime.lookupClass("MTLRenderPipelineDescriptor", image: .metal).allocInit()
        descriptor.callVoidObject("setVertexFunction:", vertexFn)
        descriptor.callVoidObject("setFragmentFunction:", fragmentFn)
        let color0: ObjCObject = descriptor.send0("colorAttachments").send1UInt("objectAtIndexedSubscript:", 0)
        color0.callVoidUInt("setPixelFormat:", 80)
        color0.callVoidUInt("setBlendingEnabled:", 1)
        color0.callVoidUInt("setSourceRGBBlendFactor:", 1)
        color0.callVoidUInt("setDestinationRGBBlendFactor:", 5)
        color0.callVoidUInt("setSourceAlphaBlendFactor:", 1)
        color0.callVoidUInt("setDestinationAlphaBlendFactor:", 5)
        let archive: ObjCObject = MetalArchiveCache.attachOrSave(device: dev, descriptor: descriptor)
        let pipeline: ObjCObject = dev.send2UInt("newRenderPipelineStateWithDescriptor:error:", descriptor.rawAddress(), 0)
        archive.releaseObject()
        descriptor.releaseObject()
        vertexFn.releaseObject()
        fragmentFn.releaseObject()
        library.releaseObject()
        pipeline.rawAddress()
    }

    /// Populates `atlasBuffer` (`>= 32768` bytes) with `BuiltinFont5x7` glyphs and creates a zero-copy
    /// linear `MTLTexture` (`128x64` `RGBA8Unorm`, `bytesPerRow = 512`).
    pub static fun buildAtlasTexture(atlasBuffer: u64) -> u64
    spec { effects unsafe } {
        let buf = ObjCObject.fromRaw(atlasBuffer)
        if buf.isNull() {
            return 0
        }
        let pointer: u64 = buf.callUInt64("contents")
        if pointer == 0 {
            return 0
        }
        GlyphAtlas.populateRGBA8Raw(destinationPointer: pointer)
        let descriptor: ObjCObject = ObjCRuntime.lookupClass("MTLTextureDescriptor", image: .metal).send4UInt(
            "texture2DDescriptorWithPixelFormat:width:height:mipmapped:", 70, 128, 64, 0
        )
        if descriptor.isNull() {
            return 0
        }
        descriptor.callVoidUInt("setStorageMode:", 0)
        descriptor.callVoidUInt("setUsage:", 1)
        buf.send3UInt("newTextureWithDescriptor:offset:bytesPerRow:", descriptor.rawAddress(), 0, 512).rawAddress()
    }

    /// Copies a dirty byte range `[byteOffset .. byteOffset + byteCount)` of an `R8` atlas into shared `MTLBuffer`.
    pub static fun syncR8AtlasBuffer(gpuBuffer: u64, pixels: u64, byteCount: u64, byteOffset: u64 = 0)
    spec { effects unsafe } {
        let buf = ObjCObject.fromRaw(gpuBuffer)
        if buf.isNull() || pixels == 0 || byteCount == 0 {
            return
        }
        let dstAddr: u64 = buf.callUInt64("contents")
        if dstAddr == 0 {
            return
        }
        var dst: *u64 = dstAddr
        let src: *u64 = pixels
        let startWord: u64 = byteOffset / 8
        let words = (byteCount / 8) as usize
        for i in 0..words {
            let w: u64 = startWord +% (i as u64)
            dst[w] = src[w]
        }
    }

    /// Creates a linear `MTLPixelFormatR8Unorm` (`10`) Metal texture backed by `gpuBuffer` (`1` byte/pixel).
    pub static fun buildR8AtlasTexture(gpuBuffer: u64, pixels: u64, width: u32, height: u32) -> u64
    spec { effects unsafe } {
        let buf = ObjCObject.fromRaw(gpuBuffer)
        if buf.isNull() || pixels == 0 || width == 0 || height == 0 {
            return 0
        }
        let byteCount: u64 = (width as u64) * (height as u64)
        MetalUIRenderer.syncR8AtlasBuffer(gpuBuffer: gpuBuffer, pixels: pixels, byteCount: byteCount)
        let desc: ObjCObject = ObjCRuntime.lookupClass("MTLTextureDescriptor", image: .metal).send4UInt(
            "texture2DDescriptorWithPixelFormat:width:height:mipmapped:", 10, width as u64, height as u64, 0
        )
        if desc.isNull() {
            return 0
        }
        desc.callVoidUInt("setStorageMode:", 0)
        desc.callVoidUInt("setUsage:", 1)
        buf.send3UInt("newTextureWithDescriptor:offset:bytesPerRow:", desc.rawAddress(), 0, width as u64).rawAddress()
    }

    /// Prepares a clear-action `MTLRenderPassDescriptor` targeting `drawable` with explicit `alpha`.
    pub static fun prepareClearPassRGBA(drawable: u64, red: f64, green: f64, blue: f64, alpha: f64) -> u64
    spec { effects unsafe } {
        let texture = ObjCObject.fromRaw(drawable).send0("texture")
        if texture.isNull() {
            return 0
        }
        let pass: ObjCObject = ObjCRuntime.lookupClass("MTLRenderPassDescriptor", image: .metal).send0("renderPassDescriptor")
        let color0: ObjCObject = pass.send0("colorAttachments").send1UInt("objectAtIndexedSubscript:", 0)
        if color0.isNull() {
            return 0
        }
        color0.callVoidObject("setTexture:", texture)
        color0.callVoidUInt("setLoadAction:", 2)
        color0.callVoidUInt("setStoreAction:", 1)
        color0.callVoidRect("setClearColor:", red * alpha, green * alpha, blue * alpha, alpha)
        pass.rawAddress()
    }

    /// Prepares an opaque clear-action `MTLRenderPassDescriptor` targeting `drawable`.
    pub static fun prepareClearPass(drawable: u64, red: f64, green: f64, blue: f64) -> u64
    spec { effects unsafe } {
        MetalUIRenderer.prepareClearPassRGBA(drawable: drawable, red: red, green: green, blue: blue, alpha: 1.0)
    }

    /// Configures `NSWindow` and `CAMetalLayer` for 2-drawable Retina presentation and returns backing scale.
    pub static fun configureWindowAndLayer(
        app: u64, nsWindow: u64, contentView: u64, metalLayer: u64,
        device: u64, title: Str, width: f32, height: f32
    ) -> f64
    spec { effects unsafe } {
        let appObj = ObjCObject.fromRaw(app)
        let win = ObjCObject.fromRaw(nsWindow)
        let view = ObjCObject.fromRaw(contentView)
        let layer = ObjCObject.fromRaw(metalLayer)
        win.callVoidObject("setTitle:", ObjCRuntime.nsString(title))
        win.callVoidUInt("setReleasedWhenClosed:", 0)
        win.callVoidUInt("setAcceptsMouseMovedEvents:", 1)
        layer.callVoidUInt("setDevice:", device)
        layer.callVoidUInt("setPixelFormat:", 80)
        layer.callVoidUInt("setFramebufferOnly:", 1)
        layer.callVoidUInt("setMaximumDrawableCount:", 2)
        let raw: f64 = win.callDouble("backingScaleFactor")
        let scale: f64 = raw >= 1.0 && raw <= 4.0 ? raw : 1.0
        layer.callVoidFloat1("setContentsScale:", scale)
        layer.callVoidFloat2("setDrawableSize:", (width as f64) * scale, (height as f64) * scale)
        view.callVoidObject("setLayer:", layer)
        view.callVoidUInt("setWantsLayer:", 1)
        win.callVoid("center")
        win.callVoidUInt("makeKeyAndOrderFront:", 0)
        appObj.callVoidUInt("activateIgnoringOtherApps:", 1)
        appObj.callVoid("finishLaunching")
        scale
    }

    /// Releases any non-zero `+1` retained Metal initialization handles cleanly.
    pub static fun releaseHandles(
        device: u64, queue: u64, pipeline: u64, atlasBuffer: u64, atlasTexture: u64, commandBuffer: u64
    )
    spec { effects unsafe } {
        ObjCObject.fromRaw(commandBuffer).releaseObject()
        ObjCObject.fromRaw(atlasTexture).releaseObject()
        ObjCObject.fromRaw(atlasBuffer).releaseObject()
        ObjCObject.fromRaw(pipeline).releaseObject()
        ObjCObject.fromRaw(queue).releaseObject()
        ObjCObject.fromRaw(device).releaseObject()
    }

    /// Copies `displayList` into the next 256B-aligned triple-buffer slot and encodes a single Metal draw call.
    pub static fun encodeDraw(
        encoder: u64, pipeline: u64, atlasTexture: u64, commandGpuBuffer: u64,
        commandCapacity: u32, scratch: u64, _ displayList: DisplayList
    )
    spec { effects unsafe } {
        if commandCapacity == 0 || commandCapacity > 65_536 {
            return
        }
        let rawCount: u32 = displayList.count()
        let count: u32 = rawCount <= commandCapacity ? rawCount : commandCapacity
        if count == 0 {
            return
        }
        let gpuBase: u64 = ObjCObject.fromRaw(commandGpuBuffer).callUInt64("contents")
        let sourcePointer: u64 = displayList.rawBuffer()
        if gpuBase == 0 || sourcePointer == 0 {
            return
        }
        var sc: *u64 = scratch
        let rawSlot: u64 = sc[6]
        let slot: u64 = rawSlot <= 2 ? rawSlot : 0
        sc[6] = slot >= 2 ? 0 : slot + 1
        let byteOffset: u64 = slot * ((commandCapacity as u64) * 64)
        var dst: *u64 = gpuBase +% byteOffset
        let src: *u64 = sourcePointer
        let quadWords: u64 = (count as u64) * 8
        for index in 0..quadWords {
            dst[index] = src[index]
        }
        let enc = ObjCObject.fromRaw(encoder)
        let viewportPointer: u64 = scratch +% 32
        enc.callVoidUInt("setRenderPipelineState:", pipeline)
        enc.callVoid3UInt("setVertexBuffer:offset:atIndex:", commandGpuBuffer, byteOffset, 0)
        enc.callVoid3UInt("setVertexBytes:length:atIndex:", viewportPointer, 16, 1)
        enc.callVoid3UInt("setFragmentBuffer:offset:atIndex:", commandGpuBuffer, byteOffset, 0)
        enc.callVoid3UInt("setFragmentBytes:length:atIndex:", viewportPointer, 16, 1)
        enc.callVoid2UInt("setFragmentTexture:atIndex:", atlasTexture, 0)
        enc.callVoid3UInt("drawPrimitives:vertexStart:vertexCount:", 3, 0, (count as u64) * 6)
    }

    /// Commits `commandBuffer` and presents `drawable`, using Apple's synchronous `CATransaction`
    /// handoff (`commit` -> `waitUntilScheduled` -> `[drawable present]`) when `synchronous` is true.
    pub static fun commitDrawable(metalLayer: u64, commandBuffer: u64, drawable: u64, synchronous: bool)
    spec { effects unsafe } {
        let cmd = ObjCObject.fromRaw(commandBuffer)
        let drw = ObjCObject.fromRaw(drawable)
        let layer = ObjCObject.fromRaw(metalLayer)
        if synchronous {
            cmd.callVoid("commit")
            cmd.callVoid("waitUntilScheduled")
            drw.callVoid("present")
            layer.callVoidUInt("setPresentsWithTransaction:", 0)
        } else {
            cmd.callVoidObject("presentDrawable:", drw)
            cmd.callVoid("commit")
        }
    }

    /// Creates an AppKit `NSWindow` with an explicit `NSWindow.StyleMask` and optional transparent titlebar.
    pub static fun createNSWindow(
        app: u64, width: f32, height: f32, styleMask: u64 = 15, transparentTitlebar: bool = false
    ) -> u64
    spec { effects unsafe } {
        let _policy = ObjCObject.fromRaw(app).send1UInt("setActivationPolicy:", 0)
        let allocated: ObjCObject = ObjCRuntime.lookupClass("NSWindow", image: .appKit).send0("alloc")
        let win: ObjCObject = allocated.sendRect3(
            "initWithContentRect:styleMask:backing:defer:",
            120.0, 120.0, width as f64, height as f64, styleMask, 2, 0
        )
        if transparentTitlebar && win.isValid() {
            win.callVoidUInt("setTitlebarAppearsTransparent:", 1)
            win.callVoidUInt("setTitleVisibility:", 1)
        }
        win.rawAddress()
    }

    /// Returns clamped `[1.0, 4.0]` backing scale factor for `nsWindow`.
    pub static fun clampedScale(nsWindow: u64) -> f64
    spec { effects unsafe } {
        let raw: f64 = ObjCObject.fromRaw(nsWindow).callDouble("backingScaleFactor")
        raw >= 1.0 && raw <= 4.0 ? raw : 1.0
    }

    /// Queries the active macOS display's native maximum refresh rate (`120.0` ProMotion, `60.0` standard).
    pub static fun refreshRateHz(nsWindow: u64) -> f32
    spec { effects unsafe } {
        var screen = ObjCObject.fromRaw(nsWindow).send0("screen")
        if screen.isNull() {
            screen = ObjCRuntime.lookupClass("NSScreen", image: .appKit).send0("mainScreen")
        }
        if screen.isNull() {
            return 60.0
        }
        let fps = screen.callUInt64("maximumFramesPerSecond") as f32
        fps >= 30.0 && fps <= 240.0 ? fps : 60.0
    }

    /// Monotonic high-resolution uptime clock in seconds (`CLOCK_UPTIME_RAW`, nanosecond precision).
    /// Monotonic wall-clock uptime in seconds via `Clock.nowNanoseconds()` (`io.clock`).
    pub static fun uptimeSeconds() -> f64
    spec { effects io.clock } { (Clock.nowNanoseconds() as f64) * 0.000_000_001 }
}

suite "MetalUIRenderer clock & headless display metric bounds" {
    test "uptimeSeconds is monotonic positive and clampedScale/refreshRateHz stay bounded on nsWindow == 0" {
        let t0: f64 = MetalUIRenderer.uptimeSeconds()
        let t1: f64 = MetalUIRenderer.uptimeSeconds()
        let sc: f64 = unsafe { MetalUIRenderer.clampedScale(nsWindow: 0) }
        let hz: f32 = unsafe { MetalUIRenderer.refreshRateHz(nsWindow: 0) }
        expect(t0 > 0.0 && t1 >= t0)
        expect(sc >= 1.0 && sc <= 4.0)
        expect(hz >= 30.0 && hz <= 240.0)
    }
}
