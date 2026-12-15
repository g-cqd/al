/// Metal render pipeline (`MTLRenderPipelineState`) and zero-copy 128x64 `GlyphAtlas` texture
/// setup + triple-buffered command ring upload for `al.std.ui.window`.
mod al.std.ui.metal_renderer

use al.std.ui.glyph
use al.std.ui.render

/// Metal render pipeline and texture helpers shared by macOS AppKit and iOS UIKit window hosts.
pub struct MetalUIRenderer {
    /// Compiles `UIShader.source()` and creates an alpha-blended `BGRA8Unorm` `MTLRenderPipelineState`.
    pub fun buildPipeline(device: u64) -> u64
    spec { effects unsafe } {
        let library: u64 = ObjC.msg3(device, "newLibraryWithSource:options:error:", ObjC.nsstring(UIShader.source()), 0, 0)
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
        let pipeline: u64 = ObjC.msg2(device, "newRenderPipelineStateWithDescriptor:error:", descriptor, 0)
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
            UnsafeRawBuffer.store<u64>(destinationPointer, at: index, UnsafeRawBuffer.load<u64>(sourcePointer, at: index))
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
}
