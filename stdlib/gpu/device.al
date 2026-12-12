mod al.std.gpu.device

/// Linear zero-copy Apple Silicon Unified Memory buffer (`MTLBuffer`, `storageModeShared`).
///
/// Declared `linear` so `AlCheck` proves at compile time that every allocated buffer is
/// explicitly released (`defer { buf.release() }` or `buf.release()`) and never double-released.
pub linear struct MetalBuffer {
    let handle: u64
    let contents: u64
    let byte_len: usize

    /// Returns `true` when the underlying `MTLBuffer` allocation succeeded.
    pub fun is_valid(self) -> bool {
        self.handle != 0 && self.contents != 0
    }

    /// Writes a 32-bit unsigned integer at element index `index` in shared Unified Memory.
    pub fun write_u32(self, at index: usize, _ value: u32) {
        ObjC.store_u32(self.contents, at: index, value)
    }

    /// Reads a 32-bit unsigned integer from element index `index` in shared Unified Memory.
    pub fun read_u32(self, at index: usize) -> u32 {
        ObjC.load_u32(self.contents, at: index)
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
    let compile_failed: bool

    /// Returns `true` when shader compilation & pipeline creation succeeded.
    pub fun is_valid(self) -> bool {
        self.handle != 0 && !self.compile_failed
    }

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

    /// Returns `true` when queue creation succeeded.
    pub fun is_valid(self) -> bool {
        self.handle != 0
    }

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

    /// Acquires the system default Metal GPU device (`MTLCreateSystemDefaultDevice`).
    pub fun system_default() -> MetalDevice {
        MetalDevice(handle: ObjC.metal_device())
    }

    /// Returns `true` when a Metal GPU is available.
    pub fun is_valid(self) -> bool {
        self.handle != 0
    }

    /// Creates a new linear `MetalQueue` on this device.
    pub fun new_queue(self) -> MetalQueue {
        MetalQueue(handle: ObjC.msg0(self.handle, "newCommandQueue"))
    }

    /// Compiles a Metal Shading Language (MSL) compute kernel into a linear `MetalPipeline`,
    /// recording compilation failure (`compile_failed == true`) cleanly if MSL compilation fails.
    pub fun compile_pipeline(self, source: Str, entry: Str) -> MetalPipeline {
        let src: u64 = ObjC.nsstring(source)
        let library: u64 = ObjC.compile_library(self.handle, src)
        if library == 0 { return MetalPipeline(handle: 0, compile_failed: true) }
        let mtl_fn: u64 = ObjC.msg1(library, "newFunctionWithName:", ObjC.nsstring(entry))
        if mtl_fn == 0 {
            ObjC.void0(library, "release")
            return MetalPipeline(handle: 0, compile_failed: true)
        }
        let pipe: u64 = ObjC.msg2(self.handle, "newComputePipelineStateWithFunction:error:", mtl_fn, 0)
        ObjC.void0(mtl_fn, "release")
        ObjC.void0(library, "release")
        MetalPipeline(handle: pipe, compile_failed: pipe == 0)
    }

    /// Allocates a linear `storageModeShared` zero-copy Unified Memory `MetalBuffer` of `bytes` bytes.
    pub fun new_shared_buffer(self, bytes: usize) -> MetalBuffer {
        let raw: u64 = ObjC.msg2(self.handle, "newBufferWithLength:options:", bytes as u64, 0)
        let ptr: u64 = raw == 0 ? 0 : ObjC.msg0(raw, "contents")
        MetalBuffer(handle: raw, contents: ptr, byte_len: bytes)
    }
}

suite "MetalDevice Linear GPU Wrappers" {
    serialized test "MetalDevice allocates linear shared buffer, round-trips u32 values & reports bad MSL error" {
        let dev: MetalDevice = MetalDevice.system_default()
        if !dev.is_valid() { return false }
        let buf: MetalBuffer = dev.new_shared_buffer(bytes: 16384)
        defer { buf.release() }
        buf.write_u32(at: 0, 0xCAFEBABE)
        buf.write_u32(at: 1, 42)
        let bad_pipe: MetalPipeline = dev.compile_pipeline(source: "this is not valid metal shader syntax {{{", entry: "missing")
        defer { bad_pipe.release() }
        buf.is_valid() && buf.read_u32(at: 0) == 0xCAFEBABE && buf.read_u32(at: 1) == 42 && !bad_pipe.is_valid() && bad_pipe.compile_failed
    }
}
