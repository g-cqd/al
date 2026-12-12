# gpu/device.al · Source · al

> Syntax-highlighted source code for al.std.gpu.device (gpu/device.al) with line anchors and clickable API links.

[Retour](https://g-cqd.github.io/al/fr/api)

[Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

Guides

- [Tous les guides](https://g-cqd.github.io/al/fr/guides)
- [First Steps](https://g-cqd.github.io/al/fr/guides/01-getting-started)
- [Data: Structs & Enums](https://g-cqd.github.io/al/fr/guides/02-structs-and-enums)
- [Collections & Errors](https://g-cqd.github.io/al/fr/guides/03-errors-and-collections)
- [Memory Without Headaches](https://g-cqd.github.io/al/fr/guides/04-memory-model)
- [Protocols & Functional Style](https://g-cqd.github.io/al/fr/guides/05-protocols-and-fp)
- [KeyPaths, Builders & Metaprogramming](https://g-cqd.github.io/al/fr/guides/06-metaprogramming-and-dsls)
- [Contracts, Proofs & Reflection](https://g-cqd.github.io/al/fr/guides/07-verification-and-reflection)
- [SIMD, Constant-Time & WebAssembly](https://g-cqd.github.io/al/fr/guides/08-simd-and-wasm)
- [Actors & Native Hot Reload](https://g-cqd.github.io/al/fr/guides/09-actors-and-hot-reload)
- [Backends, Linking & Packages](https://g-cqd.github.io/al/fr/guides/10-backends-linking-packages)
- [Syntax Highlighting & Tooling](https://g-cqd.github.io/al/fr/guides/11-syntax-highlighting)
- [Concurrency, Sync, Native FFI & Testing](https://g-cqd.github.io/al/fr/guides/12-concurrency-sync-and-testing)
- [Documentation Format & API Site Generation](https://g-cqd.github.io/al/fr/guides/13-documentation-format)

Référence

- [Standard Library API](https://g-cqd.github.io/al/fr/api)
- [Architecture](https://g-cqd.github.io/al/fr/architecture)

Navigation

Guides

- [Tous les guides](https://g-cqd.github.io/al/fr/guides)
- [First Steps](https://g-cqd.github.io/al/fr/guides/01-getting-started)
- [Data: Structs & Enums](https://g-cqd.github.io/al/fr/guides/02-structs-and-enums)
- [Collections & Errors](https://g-cqd.github.io/al/fr/guides/03-errors-and-collections)
- [Memory Without Headaches](https://g-cqd.github.io/al/fr/guides/04-memory-model)
- [Protocols & Functional Style](https://g-cqd.github.io/al/fr/guides/05-protocols-and-fp)
- [KeyPaths, Builders & Metaprogramming](https://g-cqd.github.io/al/fr/guides/06-metaprogramming-and-dsls)
- [Contracts, Proofs & Reflection](https://g-cqd.github.io/al/fr/guides/07-verification-and-reflection)
- [SIMD, Constant-Time & WebAssembly](https://g-cqd.github.io/al/fr/guides/08-simd-and-wasm)
- [Actors & Native Hot Reload](https://g-cqd.github.io/al/fr/guides/09-actors-and-hot-reload)
- [Backends, Linking & Packages](https://g-cqd.github.io/al/fr/guides/10-backends-linking-packages)
- [Syntax Highlighting & Tooling](https://g-cqd.github.io/al/fr/guides/11-syntax-highlighting)
- [Concurrency, Sync, Native FFI & Testing](https://g-cqd.github.io/al/fr/guides/12-concurrency-sync-and-testing)
- [Documentation Format & API Site Generation](https://g-cqd.github.io/al/fr/guides/13-documentation-format)

Référence

- [Standard Library API](https://g-cqd.github.io/al/fr/api)
- [Architecture](https://g-cqd.github.io/al/fr/architecture)

1. [Accueil](https://g-cqd.github.io/al/fr/)
2. [API](https://g-cqd.github.io/al/fr/api)
3. gpu/device.al

SOURCE · al.std.gpu.device

## gpu/device.al

Typed linear Apple Silicon Metal GPU primitives ([`MetalDevice`](/fr/api/al-std-gpu-device#metaldevice), [`MetalQueue`](/fr/api/al-std-gpu-device#metalqueue), [`MetalPipeline`](/fr/api/al-std-gpu-device#metalpipeline), [`MetalBuffer`](/fr/api/al-std-gpu-device#metalbuffer), [`MetalEncoder`](/fr/api/al-std-gpu-device#metalencoder)) with `throws(MetalError)`.

[← Back to al.std.gpu.device API](https://g-cqd.github.io/al/fr/api/al-std-gpu-device) [View gpu/device.al on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/gpu/device.al)

Jump to definition

[MetalError :5](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L5) [MetalBuffer :18](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L18) [MetalPipeline :52](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L52) [MetalEncoder :64](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L64) [MetalQueue :102](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L102) [MetalDevice :121](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L121)

```al
/// Typed linear Apple Silicon Metal GPU primitives (`MetalDevice`, `MetalQueue`, `MetalPipeline`, `MetalBuffer`, `MetalEncoder`) with `throws(MetalError)`.
mod al.std.gpu.device

/// Typed error domain for Apple Silicon Metal GPU device, pipeline, and buffer operations.
pub enum MetalError {
    case no_device
    case queue_creation_failed
    case shader_compile_failed
    case function_not_found
    case pipeline_creation_failed
    case buffer_allocation_failed
}

/// Linear zero-copy Apple Silicon Unified Memory buffer (`MTLBuffer`, `storageModeShared`).
///
/// Declared `linear` so `AlCheck` proves at compile time that every allocated buffer is
/// explicitly released (`defer { buf.release() }` or `buf.release()`) and never double-released.
pub linear struct MetalBuffer {
    let handle: u64
    let contents: u64
    let byte_len: usize

    /// Writes a 32-bit unsigned integer at element index `index` in shared Unified Memory.
    pub fun write_u32(self, at index: usize, _ value: u32) {
        ObjC.store_u32(self.contents, at: index, value)
    }

    /// Reads a 32-bit unsigned integer from element index `index` in shared Unified Memory.
    pub fun read_u32(self, at index: usize) -> u32 {
        ObjC.load_u32(self.contents, at: index)
    }

    /// Writes an IEEE-754 `f32` at element index `index` in shared Unified Memory.
    pub fun write_f32(self, at index: usize, _ value: f32) {
        ObjC.store_f32(self.contents, at: index, value)
    }

    /// Reads an IEEE-754 `f32` from element index `index` in shared Unified Memory.
    pub fun read_f32(self, at index: usize) -> f32 {
        ObjC.load_f32(self.contents, at: index)
    }

    /// Consumes this linear buffer handle and releases the underlying Objective-C `MTLBuffer`.
    pub fun release(move self) {
        if self.handle != 0 {
            ObjC.void0(self.handle, "release")
        }
    }
}

/// Linear compiled Apple Silicon Metal compute pipeline (`MTLComputePipelineState`).
pub linear struct MetalPipeline {
    let handle: u64

    /// Consumes this linear pipeline handle and releases the underlying `MTLComputePipelineState`.
    pub fun release(move self) {
        if self.handle != 0 {
            ObjC.void0(self.handle, "release")
        }
    }
}

/// Active Metal compute command encoder (`MTLCommandBuffer` + `MTLComputeCommandEncoder`).
pub struct MetalEncoder {
    let cmd: u64
    let enc: u64

    /// Selects the compiled compute pipeline for subsequent dispatches.
    pub fun set_pipeline(self, _ pipeline: MetalPipeline) {
        ObjC.void1(self.enc, "setComputePipelineState:", pipeline.handle)
    }

    /// Binds a `MetalBuffer` at buffer slot `index` with zero offset.
    pub fun bind_buffer(self, _ buffer: MetalBuffer, at index: u64) {
        ObjC.void3(self.enc, "setBuffer:offset:atIndex:", buffer.handle, 0, index)
    }

    /// Binds a constant 32-bit unsigned integer uniform at buffer slot `index`.
    pub fun bind_u32(self, _ value: u32, at index: u64) {
        ObjC.set_bytes_u32(self.enc, value, at: index)
    }

    /// Dispatches a 1D compute grid (`groups` threadgroups × `threads` threads per group).
    pub fun dispatch_1d(self, groups: u32, threads: u32) {
        ObjC.dispatch_1d(self.enc, groups: groups as u64, threads: threads as u64)
    }

    /// Dispatches a 2D tiled compute grid (`gx × gy` threadgroups × `tx × ty` threads per tile).
    pub fun dispatch_2d(self, gx: u32, gy: u32, tx: u32, ty: u32) {
        ObjC.dispatch_2d(self.enc, gx: gx as u64, gy: gy as u64, tx: tx as u64, ty: ty as u64)
    }

    /// Ends encoding, commits the command buffer to the GPU, and waits synchronously for completion.
    pub fun commit_and_wait(self) {
        ObjC.void0(self.enc, "endEncoding")
        ObjC.void0(self.cmd, "commit")
        ObjC.void0(self.cmd, "waitUntilCompleted")
    }
}

/// Linear Metal GPU command submission queue (`MTLCommandQueue`).
pub linear struct MetalQueue {
    let handle: u64

    /// Allocates a command buffer and opens a compute command encoder on this queue.
    pub fun begin_compute(self) -> MetalEncoder {
        let cmd: u64 = ObjC.msg0(self.handle, "commandBuffer")
        let enc: u64 = ObjC.msg0(cmd, "computeCommandEncoder")
        MetalEncoder(cmd: cmd, enc: enc)
    }

    /// Consumes this linear queue handle and releases the underlying `MTLCommandQueue`.
    pub fun release(move self) {
        if self.handle != 0 {
            ObjC.void0(self.handle, "release")
        }
    }
}

/// Handle to the system default Apple Silicon Metal GPU (`MTLDevice`).
pub struct MetalDevice {
    let handle: u64

    /// Acquires the system default Metal GPU device, throwing `MetalError.no_device` if unavailable.
    pub fun system_default() throws(MetalError) -> MetalDevice {
        let raw: u64 = ObjC.metal_device()
        if raw == 0 { throw MetalError.no_device }
        MetalDevice(handle: raw)
    }

    /// Creates a new linear `MetalQueue` on this device, throwing `MetalError.queue_creation_failed` on failure.
    pub fun new_queue(self) throws(MetalError) -> MetalQueue {
        let q: u64 = ObjC.msg0(self.handle, "newCommandQueue")
        if q == 0 { throw MetalError.queue_creation_failed }
        MetalQueue(handle: q)
    }

    /// Compiles a Metal Shading Language (MSL) compute kernel into a linear [[MetalPipeline]].
    ///
    /// Release the returned pipeline with `defer { pipe.release() }` so `AlCheck` proves
    /// zero GPU pipeline leaks on both normal return and `throw` paths.
    ///
    /// @param source Metal Shading Language source code containing the `kernel` function.
    /// @param entry Name of the `kernel` entry point inside `source`.
    /// @returns Linear [[MetalPipeline]] ready to bind on a [[MetalEncoder]].
    /// @throws MetalError `shader_compile_failed`, `function_not_found`, or `pipeline_creation_failed`.
    /// @see MetalEncoder, MetalBuffer
    pub fun compile_pipeline(self, source: Str, entry: Str) throws(MetalError) -> MetalPipeline {
        let src: u64 = ObjC.nsstring(source)
        let library: u64 = ObjC.compile_library(self.handle, src)
        if library == 0 { throw MetalError.shader_compile_failed }
        let mtl_fn: u64 = ObjC.msg1(library, "newFunctionWithName:", ObjC.nsstring(entry))
        if mtl_fn == 0 {
            ObjC.void0(library, "release")
            throw MetalError.function_not_found
        }
        let pipe: u64 = ObjC.msg2(self.handle, "newComputePipelineStateWithFunction:error:", mtl_fn, 0)
        ObjC.void0(mtl_fn, "release")
        ObjC.void0(library, "release")
        if pipe == 0 { throw MetalError.pipeline_creation_failed }
        MetalPipeline(handle: pipe)
    }

    /// Allocates a linear `storageModeShared` zero-copy Unified Memory `MetalBuffer` of `bytes` bytes.
    pub fun new_shared_buffer(self, bytes: usize) throws(MetalError) -> MetalBuffer {
        let raw: u64 = ObjC.msg2(self.handle, "newBufferWithLength:options:", bytes as u64, 0)
        if raw == 0 { throw MetalError.buffer_allocation_failed }
        let ptr: u64 = ObjC.msg0(raw, "contents")
        if ptr == 0 {
            ObjC.void0(raw, "release")
            throw MetalError.buffer_allocation_failed
        }
        MetalBuffer(handle: raw, contents: ptr, byte_len: bytes)
    }
}

suite "MetalDevice Linear GPU Wrappers & Typed throws(MetalError)" {
    serialized throws test "MetalDevice allocates linear shared u32/f32 buffers & throws MetalError.shader_compile_failed on bad MSL" {
        let dev: MetalDevice = try MetalDevice.system_default()
        let buf: MetalBuffer = try dev.new_shared_buffer(bytes: 16384)
        defer { buf.release() }
        buf.write_u32(at: 0, 0xCAFEBABE)
        buf.write_f32(at: 1, 3.5)

        let caught_compile_err: bool = do {
            let bad: MetalPipeline = try dev.compile_pipeline(
                source: "this is not valid metal shader syntax {{{",
                entry: "missing"
            )
            defer { bad.release() }
            false
        } catch err {
            switch err {
                case .shader_compile_failed { true }
                default { false }
            }
        }
        buf.read_u32(at: 0) == 0xCAFEBABE && buf.read_f32(at: 1) == 3.5 && caught_compile_err
    }
}

```

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette
