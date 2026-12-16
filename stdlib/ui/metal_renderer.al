/// Metal render pipeline (`MTLRenderPipelineState`) and zero-copy 128x64 `GlyphAtlas` texture
/// setup + triple-buffered command ring upload for `al.std.ui.window`.
mod al.std.ui.metal_renderer

use al.std.ui.glyph
use al.std.ui.render

native fun clock_gettime_nsec_np(_ clockID: i32) -> u64

/// Internal Metal `MTLBinaryArchive` disk PSO cache helper (Impeller/GPUI-style warm start).
struct MetalArchiveCache {
    fun attachOrSave(device: u64, descriptor: u64) -> u64
    spec { effects unsafe } {
        let url: u64 = ObjC.msg1(ObjC.cls("NSURL"), "fileURLWithPath:", ObjC.nsstring("/tmp/al_ui_pso_v5.metallib"))
        let archDesc: u64 = ObjC.msg0(ObjC.msg0(ObjC.cls("MTLBinaryArchiveDescriptor"), "alloc"), "init")
        if url == 0 || archDesc == 0 {
            if archDesc != 0 { ObjC.void0(archDesc, "release") }
            return 0
        }
        ObjC.void1(archDesc, "setUrl:", url)
        let existing: u64 = ObjC.msg2(device, "newBinaryArchiveWithDescriptor:error:", archDesc, 0)
        if existing != 0 {
            let arr: u64 = ObjC.msg1(ObjC.cls("NSArray"), "arrayWithObject:", existing)
            if arr != 0 { ObjC.void1(descriptor, "setBinaryArchives:", arr) }
            ObjC.void0(archDesc, "release")
            return existing
        }
        ObjC.void1(archDesc, "setUrl:", 0)
        let fresh: u64 = ObjC.msg2(device, "newBinaryArchiveWithDescriptor:error:", archDesc, 0)
        ObjC.void0(archDesc, "release")
        if fresh != 0 {
            let added: u64 = ObjC.msg2(fresh, "addRenderPipelineFunctionsWithDescriptor:error:", descriptor, 0)
            if added != 0 { let _saved: u64 = ObjC.msg2(fresh, "serializeToURL:error:", url, 0) }
        }
        fresh
    }
}

/// Metal render pipeline and texture helpers shared by macOS AppKit and iOS UIKit window hosts.
pub struct MetalUIRenderer {
    /// Compiles `UIShader.source()` and creates an alpha-blended `BGRA8Unorm` `MTLRenderPipelineState`,
    /// warming or reusing a Metal `MTLBinaryArchive` PSO cache (`/tmp/al_ui_pso_v3.metallib`).
    pub fun buildPipeline(device: u64) -> u64
    spec { effects unsafe } {
        let src: u64 = ObjC.nsstring(UIShader.source())
        let library: u64 = ObjC.msg3(device, "newLibraryWithSource:options:error:", src, 0, 0)
        if library == 0 { return 0 }
        let vertexFn: u64 = ObjC.msg1(library, "newFunctionWithName:", ObjC.nsstring(UIShader.vertexEntry()))
        let fragmentFn: u64 = ObjC.msg1(library, "newFunctionWithName:", ObjC.nsstring(UIShader.fragmentEntry()))
        if vertexFn == 0 || fragmentFn == 0 {
            if vertexFn != 0 { ObjC.void0(vertexFn, "release") }
            if fragmentFn != 0 { ObjC.void0(fragmentFn, "release") }
            ObjC.void0(library, "release")
            return 0
        }
        let descriptor: u64 = ObjC.msg0(ObjC.msg0(ObjC.cls("MTLRenderPipelineDescriptor"), "alloc"), "init")
        ObjC.void1(descriptor, "setVertexFunction:", vertexFn)
        ObjC.void1(descriptor, "setFragmentFunction:", fragmentFn)
        let color0: u64 = ObjC.msg1(ObjC.msg0(descriptor, "colorAttachments"), "objectAtIndexedSubscript:", 0)
        ObjC.void1(color0, "setPixelFormat:", 80)
        ObjC.void1(color0, "setBlendingEnabled:", 1)
        ObjC.void1(color0, "setSourceRGBBlendFactor:", 1)
        ObjC.void1(color0, "setDestinationRGBBlendFactor:", 5)
        ObjC.void1(color0, "setSourceAlphaBlendFactor:", 1)
        ObjC.void1(color0, "setDestinationAlphaBlendFactor:", 5)
        let archive: u64 = MetalArchiveCache.attachOrSave(device: device, descriptor: descriptor)
        let pipeline: u64 = ObjC.msg2(device, "newRenderPipelineStateWithDescriptor:error:", descriptor, 0)
        if archive != 0 { ObjC.void0(archive, "release") }
        ObjC.void0(descriptor, "release")
        ObjC.void0(vertexFn, "release")
        ObjC.void0(fragmentFn, "release")
        ObjC.void0(library, "release")
        pipeline
    }

    /// Populates `atlasBuffer` (`>= 32768` bytes) with `BuiltinFont5x7` glyphs and creates a zero-copy
    /// linear `MTLTexture` (`128x64` `RGBA8Unorm`, `bytesPerRow = 512`).
    pub fun buildAtlasTexture(atlasBuffer: u64) -> u64
    spec { effects unsafe } {
        if atlasBuffer == 0 { return 0 }
        let pointer: u64 = ObjC.msg0(atlasBuffer, "contents")
        if pointer == 0 { return 0 }
        GlyphAtlas.populateRGBA8Raw(destinationPointer: pointer)
        let descriptor: u64 = ObjC.msg4(
            ObjC.cls("MTLTextureDescriptor"),
            "texture2DDescriptorWithPixelFormat:width:height:mipmapped:",
            70, 128, 64, 0
        )
        if descriptor == 0 { return 0 }
        ObjC.void1(descriptor, "setStorageMode:", 0)
        ObjC.void1(descriptor, "setUsage:", 1)
        ObjC.msg3(atlasBuffer, "newTextureWithDescriptor:offset:bytesPerRow:", descriptor, 0, 512)
    }

    /// Copies a dirty byte range `[byteOffset .. byteOffset + byteCount)` of an `R8` atlas into shared `MTLBuffer`.
    pub fun syncR8AtlasBuffer(gpuBuffer: u64, pixels: u64, byteCount: u64, byteOffset: u64 = 0)
    spec { effects unsafe } {
        if gpuBuffer == 0 || pixels == 0 || byteCount == 0 { return }
        let dst: u64 = ObjC.msg0(gpuBuffer, "contents")
        if dst == 0 { return }
        let startWord: u64 = byteOffset / 8
        let words: usize = (byteCount / 8) as usize
        for i in 0..words {
            let w: u64 = startWord +% (i as u64)
            UnsafeRawBuffer.store<u64>(dst, at: w, UnsafeRawBuffer.load<u64>(pixels, at: w))
        }
    }

    /// Creates a linear `MTLPixelFormatR8Unorm` (`10`) Metal texture backed by `gpuBuffer` (`1` byte/pixel).
    pub fun buildR8AtlasTexture(gpuBuffer: u64, pixels: u64, width: u32, height: u32) -> u64
    spec { effects unsafe } {
        if gpuBuffer == 0 || pixels == 0 || width == 0 || height == 0 { return 0 }
        let byteCount: u64 = (width as u64) * (height as u64)
        MetalUIRenderer.syncR8AtlasBuffer(gpuBuffer: gpuBuffer, pixels: pixels, byteCount: byteCount)
        let desc: u64 = ObjC.msg4(
            ObjC.cls("MTLTextureDescriptor"),
            "texture2DDescriptorWithPixelFormat:width:height:mipmapped:",
            10,
            width as u64,
            height as u64,
            0
        )
        ObjC.void1(desc, "setStorageMode:", 0)
        ObjC.void1(desc, "setUsage:", 1)
        ObjC.msg3(gpuBuffer, "newTextureWithDescriptor:offset:bytesPerRow:", desc, 0, width as u64)
    }

    /// Prepares a clear-action `MTLRenderPassDescriptor` targeting `drawable` with explicit `alpha` (`0.0` for glass).
    pub fun prepareClearPassRGBA(drawable: u64, red: f64, green: f64, blue: f64, alpha: f64) -> u64
    spec { effects unsafe } {
        let texture: u64 = drawable != 0 ? ObjC.msg0(drawable, "texture") : 0
        let pass: u64 = texture != 0 ? ObjC.msg0(ObjC.cls("MTLRenderPassDescriptor"), "renderPassDescriptor") : 0
        let attachments: u64 = pass != 0 ? ObjC.msg0(pass, "colorAttachments") : 0
        let color0: u64 = attachments != 0 ? ObjC.msg1(attachments, "objectAtIndexedSubscript:", 0) : 0
        if color0 == 0 { return 0 }
        ObjC.void1(color0, "setTexture:", texture)
        ObjC.void1(color0, "setLoadAction:", 2)
        ObjC.void1(color0, "setStoreAction:", 1)
        ObjC.voidFloat4(color0, "setClearColor:", red * alpha, green * alpha, blue * alpha, alpha)
        pass
    }

    /// Prepares an opaque clear-action `MTLRenderPassDescriptor` targeting `drawable`.
    pub fun prepareClearPass(drawable: u64, red: f64, green: f64, blue: f64) -> u64
    spec { effects unsafe } {
        MetalUIRenderer.prepareClearPassRGBA(drawable: drawable, red: red, green: green, blue: blue, alpha: 1.0)
    }

    /// Configures `NSWindow` and `CAMetalLayer` for 2-drawable Retina presentation and returns backing scale.
    pub fun configureWindowAndLayer(
        app: u64,
        nsWindow: u64,
        contentView: u64,
        metalLayer: u64,
        device: u64,
        title: Str,
        width: f32,
        height: f32
    ) -> f64
    spec { effects unsafe } {
        ObjC.void1(nsWindow, "setTitle:", ObjC.nsstring(title))
        ObjC.void1(nsWindow, "setReleasedWhenClosed:", 0)
        ObjC.void1(nsWindow, "setAcceptsMouseMovedEvents:", 1)
        ObjC.void1(metalLayer, "setDevice:", device)
        ObjC.void1(metalLayer, "setPixelFormat:", 80)
        ObjC.void1(metalLayer, "setFramebufferOnly:", 1)
        ObjC.void1(metalLayer, "setMaximumDrawableCount:", 2)
        let raw: f64 = ObjC.msgFloat0(nsWindow, "backingScaleFactor")
        let scale: f64 = raw >= 1.0 && raw <= 4.0 ? raw : 1.0
        ObjC.voidFloat1(metalLayer, "setContentsScale:", scale)
        ObjC.voidFloat2(metalLayer, "setDrawableSize:", (width as f64) * scale, (height as f64) * scale)
        ObjC.void1(contentView, "setLayer:", metalLayer)
        ObjC.void1(contentView, "setWantsLayer:", 1)
        ObjC.void0(nsWindow, "center")
        ObjC.void1(nsWindow, "makeKeyAndOrderFront:", 0)
        ObjC.void1(app, "activateIgnoringOtherApps:", 1)
        ObjC.void0(app, "finishLaunching")
        scale
    }

    /// Releases any non-zero `+1` retained Metal initialization handles cleanly.
    pub fun releaseHandles(
        device: u64,
        queue: u64,
        pipeline: u64,
        atlasBuffer: u64,
        atlasTexture: u64,
        commandBuffer: u64
    )
    spec { effects unsafe } {
        if commandBuffer != 0 { ObjC.void0(commandBuffer, "release") }
        if atlasTexture != 0 { ObjC.void0(atlasTexture, "release") }
        if atlasBuffer != 0 { ObjC.void0(atlasBuffer, "release") }
        if pipeline != 0 { ObjC.void0(pipeline, "release") }
        if queue != 0 { ObjC.void0(queue, "release") }
        if device != 0 { ObjC.void0(device, "release") }
    }

    /// Copies `displayList` into the next 256B-aligned triple-buffer slot and encodes a single Metal draw call.
    pub fun encodeDraw(
        encoder: u64,
        pipeline: u64,
        atlasTexture: u64,
        commandGpuBuffer: u64,
        commandCapacity: u32,
        scratch: u64,
        _ displayList: DisplayList
    )
    spec { effects unsafe } {
        if commandCapacity == 0 || commandCapacity > 65_536 { return }
        let rawCount: u32 = displayList.count()
        let count: u32 = rawCount <= commandCapacity ? rawCount : commandCapacity
        if count == 0 { return }
        let gpuBase: u64 = ObjC.msg0(commandGpuBuffer, "contents")
        let sourcePointer: u64 = displayList.rawBuffer()
        if gpuBase == 0 || sourcePointer == 0 { return }
        let rawSlot: u64 = UnsafeRawBuffer.load<u64>(scratch, at: 6)
        let slot: u64 = rawSlot <= 2 ? rawSlot : 0
        UnsafeRawBuffer.store<u64>(scratch, at: 6, slot >= 2 ? 0 : slot + 1)
        let byteOffset: u64 = slot * ((commandCapacity as u64) * 64)
        let destinationPointer: u64 = gpuBase +% byteOffset
        let quadWords: u64 = (count as u64) * 8
        for index in 0..quadWords {
            let word: u64 = UnsafeRawBuffer.load<u64>(sourcePointer, at: index)
            UnsafeRawBuffer.store<u64>(destinationPointer, at: index, word)
        }
        let viewportPointer: u64 = scratch +% 32
        ObjC.void1(encoder, "setRenderPipelineState:", pipeline)
        ObjC.void3(encoder, "setVertexBuffer:offset:atIndex:", commandGpuBuffer, byteOffset, 0)
        ObjC.void3(encoder, "setVertexBytes:length:atIndex:", viewportPointer, 16, 1)
        ObjC.void3(encoder, "setFragmentBuffer:offset:atIndex:", commandGpuBuffer, byteOffset, 0)
        ObjC.void3(encoder, "setFragmentBytes:length:atIndex:", viewportPointer, 16, 1)
        ObjC.void2(encoder, "setFragmentTexture:atIndex:", atlasTexture, 0)
        ObjC.void3(encoder, "drawPrimitives:vertexStart:vertexCount:", 3, 0, (count as u64) * 6)
    }

    /// Commits `commandBuffer` and presents `drawable`, using Apple's synchronous `CATransaction`
    /// handoff (`commit` -> `waitUntilScheduled` -> `[drawable present]`) when `synchronous` is true.
    pub fun commitDrawable(metalLayer: u64, commandBuffer: u64, drawable: u64, synchronous: bool)
    spec { effects unsafe } {
        if synchronous {
            ObjC.void0(commandBuffer, "commit")
            ObjC.void0(commandBuffer, "waitUntilScheduled")
            ObjC.void0(drawable, "present")
            ObjC.void1(metalLayer, "setPresentsWithTransaction:", 0)
        } else {
            ObjC.void1(commandBuffer, "presentDrawable:", drawable)
            ObjC.void0(commandBuffer, "commit")
        }
    }

    /// Creates an AppKit `NSWindow` with standard resizable titled window chrome.
    pub fun createNSWindow(app: u64, width: f32, height: f32) -> u64
    spec { effects unsafe } {
        let _policy: u64 = ObjC.msg1(app, "setActivationPolicy:", 0)
        let allocated: u64 = ObjC.msg0(ObjC.cls("NSWindow"), "alloc")
        ObjC.msgRect3(
            allocated, "initWithContentRect:styleMask:backing:defer:",
            120.0, 120.0, width as f64, height as f64, 15, 2, 0
        )
    }

    /// Returns clamped `[1.0, 4.0]` backing scale factor for `nsWindow`.
    pub fun clampedScale(nsWindow: u64) -> f64
    spec { effects unsafe } {
        let raw: f64 = ObjC.msgFloat0(nsWindow, "backingScaleFactor")
        raw >= 1.0 && raw <= 4.0 ? raw : 1.0
    }

    /// Queries the active macOS display's native maximum refresh rate (`120.0` ProMotion, `60.0` standard).
    pub fun refreshRateHz(nsWindow: u64) -> f32
    spec { effects unsafe } {
        var screen: u64 = nsWindow != 0 ? ObjC.msg0(nsWindow, "screen") : 0
        if screen == 0 {
            let cls: u64 = ObjC.cls("NSScreen")
            if cls != 0 { screen = ObjC.msg0(cls, "mainScreen") }
        }
        if screen == 0 { return 60.0 }
        let fps: f32 = ObjC.msg0(screen, "maximumFramesPerSecond") as f32
        fps >= 30.0 && fps <= 240.0 ? fps : 60.0
    }

    /// Monotonic high-resolution uptime clock in seconds (`CLOCK_UPTIME_RAW`, nanosecond precision).
    pub fun uptimeSeconds() -> f64 { (clock_gettime_nsec_np(8) as f64) * 0.000_000_001 }
}
