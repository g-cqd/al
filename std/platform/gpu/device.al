/// Typed linear Apple Silicon Metal GPU primitives (`MetalDevice`, `MetalQueue`, `MetalPipeline`, `MetalBuffer`, `MetalEncoder`) with `throws(MetalError)`.
///
/// ```al
/// let ok: bool = do {
///     let dev: MetalDevice = try MetalDevice.systemDefault()
///     let buf: MetalBuffer = try dev.newSharedBuffer(bytes: 4096)
///     buf.writeU32(at: 0, 42)
///     buf.readU32(at: 0) == 42
/// } catch _ {
///     false
/// }
/// ok
/// ```
proven mod al.std.platform.gpu.device

use al.std.core.ops
use al.std.core.protocols
use al.std.text.string
use al.std.text.text_stream

/// Typed error domain for Apple Silicon Metal GPU device, pipeline, and buffer operations.
pub enum MetalError: Error, TextOutputStreamable, Sendable {
    case noDevice
    case queueCreationFailed
    case shaderCompileFailed
    case functionNotFound
    case pipelineCreationFailed
    case bufferAllocationFailed

    /// Numeric `Error` code (`1..6`).
    pub fun errorCode() -> i32 spec { effects no_alloc, no_recursion } {
        switch self {
            case .noDevice { 1 } case .queueCreationFailed { 2 } case .shaderCompileFailed { 3 }
            case .functionNotFound { 4 } case .pipelineCreationFailed { 5 } case .bufferAllocationFailed { 6 }
        }
    }

    /// Human-readable diagnostic description.
    pub fun description() -> Str spec { effects no_alloc, no_recursion } {
        switch self {
            case .noDevice { "no Metal device available" } case .queueCreationFailed { "Metal queue creation failed" }
            case .shaderCompileFailed { "Metal shader compile failed" } case .functionNotFound { "Metal function not found" }
            case .pipelineCreationFailed { "Metal pipeline creation failed" }
            case .bufferAllocationFailed { "Metal buffer allocation failed" }
        }
    }

    /// `TextOutputStreamable`: streams the canonical variant name (`0` allocs on `TextSpanSink`).
    pub fun write(to out: inout some TextOutputStream) -> bool {
        switch self {
            case .noDevice { TextStreamFmt.writeText(to: &out, b"noDevice") }
            case .queueCreationFailed { TextStreamFmt.writeText(to: &out, b"queueCreationFailed") }
            case .shaderCompileFailed { TextStreamFmt.writeText(to: &out, b"shaderCompileFailed") }
            case .functionNotFound { TextStreamFmt.writeText(to: &out, b"functionNotFound") }
            case .pipelineCreationFailed { TextStreamFmt.writeText(to: &out, b"pipelineCreationFailed") }
            case .bufferAllocationFailed { TextStreamFmt.writeText(to: &out, b"bufferAllocationFailed") }
        }
    }

    /// Formats this error variant into an owned `String`.
    pub fun toString() -> String {
        var s = String(capacity: 32)
        _ = self.write(to: &s)
        s
    }
}

/// Pure cross-platform Metal Unified Memory buffer allocation descriptor (`no_alloc`, `TextOutputStreamable`).
pub struct MetalBufferDescriptor: Equatable, TextOutputStreamable, Sendable {
    /// Requested logical byte size.
    pub let bytes: usize
    /// Page-aligned byte size (`16 KiB` Apple Silicon Unified Memory boundary).
    pub let alignedBytes: usize
    /// `true` for zero-copy CPU/GPU `storageModeShared`, `false` for GPU-private memory.
    pub let sharedStorage: bool

    /// Constructs a `storageModeShared` descriptor with `16 KiB` page alignment.
    pub static fun shared(bytes: usize) -> MetalBufferDescriptor
    spec { effects no_alloc, no_recursion; requires bytes <= 0xFFFF_0000 } {
        MetalBufferDescriptor(bytes: bytes, alignedBytes: (bytes + 16383) & (~16383), sharedStorage: true)
    }

    /// `TextOutputStreamable`: streams `"MetalBufferDescriptor(bytes=<b>, aligned=<a>, shared=<true|false>)"`.
    pub fun write(to out: inout some TextOutputStream) -> bool {
        TextStreamFmt.writeText(to: &out, b"MetalBufferDescriptor(bytes=")
            && TextStreamFmt.writeU64(to: &out, self.bytes as u64)
            && TextStreamFmt.writeText(to: &out, b", aligned=")
            && TextStreamFmt.writeU64(to: &out, self.alignedBytes as u64)
            && TextStreamFmt.writeText(to: &out, self.sharedStorage ? b", shared=true)" : b", shared=false)")
    }

    /// Formats this buffer descriptor into an owned `String`.
    pub fun toString() -> String {
        var s = String(capacity: 72)
        _ = self.write(to: &s)
        s
    }
}

/// Linear zero-copy Apple Silicon Unified Memory buffer (`MTLBuffer`, `storageModeShared`).
///
/// Declared `linear` so `AlCheck` proves at compile time that every allocated buffer is
/// explicitly released (`defer { buf.release() }` or `buf.release()`) and never double-released.
pub linear struct MetalBuffer: Releasable, TextOutputStreamable {
    let handle: u64
    let contents: u64
    let count: usize

    /// The underlying Objective-C object pointer (`id<MTLBuffer>`), for calling Metal APIs this module does not wrap.
    /// The value is borrowed: it stays owned by this handle and must not be released by the caller.
    pub var rawHandle: u64 {
        self.handle
    }

    /// Writes a 32-bit unsigned integer at element index `index` in shared Unified Memory (bounds-checked).
    pub fun writeU32(at index: usize, _ value: u32) {
        if self.contents == 0 || (index as u64) >= ((self.count as u64) >> 2) {
            return
        }
        unsafe { ObjC.store<u32>(self.contents, at: index, value) }
    }

    /// Reads a 32-bit unsigned integer from element index `index` in shared Unified Memory (`0` if out of bounds).
    pub fun readU32(at index: usize) -> u32 {
        if self.contents == 0 || (index as u64) >= ((self.count as u64) >> 2) {
            return 0
        }
        unsafe { ObjC.load<u32>(self.contents, at: index) }
    }

    /// Writes an IEEE-754 `f32` at element index `index` in shared Unified Memory (bounds-checked).
    pub fun writeF32(at index: usize, _ value: f32) {
        if self.contents == 0 || (index as u64) >= ((self.count as u64) >> 2) {
            return
        }
        unsafe { ObjC.store<f32>(self.contents, at: index, value) }
    }

    /// Reads an IEEE-754 `f32` from element index `index` in shared Unified Memory (`0.0` if out of bounds).
    pub fun readF32(at index: usize) -> f32 {
        if self.contents == 0 || (index as u64) >= ((self.count as u64) >> 2) {
            return 0.0
        }
        unsafe { ObjC.load<f32>(self.contents, at: index) }
    }

    /// Consumes this linear buffer handle and releases the underlying Objective-C `MTLBuffer`.
    pub consuming fun release() {
        if self.handle != 0 {
            unsafe { ObjC.void0(self.handle, "release") }
        }
    }

    /// `TextOutputStreamable`: borrows `self` without consuming and streams `"MetalBuffer(bytes=<n>)"`.
    pub fun write(to out: inout some TextOutputStream) -> bool {
        TextStreamFmt.writeText(to: &out, b"MetalBuffer(bytes=")
            && TextStreamFmt.writeU64(to: &out, self.count as u64)
            && TextStreamFmt.writeByte(to: &out, ')')
    }

    /// Formats this buffer's byte capacity without consuming it into an owned `String`.
    pub fun toString() -> String {
        var s = String(capacity: 32)
        _ = self.write(to: &s)
        s
    }
}

/// Linear compiled Apple Silicon Metal compute pipeline (`MTLComputePipelineState`).
pub linear struct MetalPipeline: Releasable {
    let handle: u64

    /// The underlying Objective-C object pointer (`id<MTLComputePipelineState>`), for calling Metal APIs this module does not wrap.
    /// The value is borrowed: it stays owned by this handle and must not be released by the caller.
    pub var rawHandle: u64 {
        self.handle
    }

    /// Consumes this linear pipeline handle and releases the underlying `MTLComputePipelineState`.
    pub consuming fun release() {
        if self.handle != 0 {
            unsafe { ObjC.void0(self.handle, "release") }
        }
    }
}

/// Active Metal compute command encoder (`MTLCommandBuffer` + `MTLComputeCommandEncoder`).
pub struct MetalEncoder {
    let cmd: u64
    let enc: u64

    /// Selects the compiled compute pipeline for subsequent dispatches.
    pub fun setPipeline(_ pipeline: MetalPipeline) {
        unsafe { ObjC.void1(self.enc, "setComputePipelineState:", pipeline.handle) }
    }

    /// Binds a `MetalBuffer` at buffer slot `index` with zero offset.
    pub fun bindBuffer(_ buffer: MetalBuffer, at index: u64) {
        unsafe { ObjC.void3(self.enc, "setBuffer:offset:atIndex:", buffer.handle, 0, index) }
    }

    /// Binds a constant 32-bit unsigned integer uniform at buffer slot `index`.
    pub fun bindU32(_ value: u32, at index: u64) {
        unsafe { ObjC.setBytes(self.enc, value, at: index) }
    }

    /// Dispatches a 1D compute grid (`groups` threadgroups × `threads` threads per group).
    pub fun dispatch1D(groups: u32, threads: u32) {
        unsafe { ObjC.dispatch1D(self.enc, groups: groups as u64, threads: threads as u64) }
    }

    /// Dispatches a 2D tiled compute grid (`gx × gy` threadgroups × `tx × ty` threads per tile).
    pub fun dispatch2D(gx: u32, gy: u32, tx: u32, ty: u32) {
        unsafe { ObjC.dispatch2D(self.enc, gx: gx as u64, gy: gy as u64, tx: tx as u64, ty: ty as u64) }
    }

    /// Ends encoding, commits the command buffer to the GPU, and waits synchronously for completion.
    pub fun commitAndWait() {
        unsafe { ObjC.void0(self.enc, "endEncoding") }
        unsafe { ObjC.void0(self.cmd, "commit") }
        unsafe { ObjC.void0(self.cmd, "waitUntilCompleted") }
    }
}

/// Linear Metal GPU command submission queue (`MTLCommandQueue`).
pub linear struct MetalQueue: Releasable {
    let handle: u64

    /// The underlying Objective-C object pointer (`id<MTLCommandQueue>`), for calling Metal APIs this module does not wrap.
    /// The value is borrowed: it stays owned by this handle and must not be released by the caller.
    pub var rawHandle: u64 {
        self.handle
    }

    /// Allocates a command buffer and opens a compute command encoder on this queue.
    pub fun beginCompute() -> MetalEncoder {
        let cmd: u64 = unsafe { ObjC.msg0(self.handle, "commandBuffer") }
        let enc: u64 = unsafe { ObjC.msg0(cmd, "computeCommandEncoder") }
        MetalEncoder(cmd: cmd, enc: enc)
    }

    /// Consumes this linear queue handle and releases the underlying `MTLCommandQueue`.
    pub consuming fun release() {
        if self.handle != 0 {
            unsafe { ObjC.void0(self.handle, "release") }
        }
    }
}

/// Handle to the system default Apple Silicon Metal GPU (`MTLDevice`).
pub struct MetalDevice {
    let handle: u64

    /// The underlying Objective-C object pointer (`id<MTLDevice>`), for calling Metal APIs this module does not wrap.
    /// The value is borrowed: it stays owned by this handle and must not be released by the caller.
    pub var rawHandle: u64 {
        self.handle
    }

    /// Acquires the system default Metal GPU device, throwing `MetalError.no_device` if unavailable.
    pub static fun systemDefault() throws(MetalError) -> MetalDevice {
        let raw: u64 = unsafe { ObjC.metalDevice() }
        if raw == 0 {
            throw .noDevice
        }
        MetalDevice(handle: raw)
    }

    /// Creates a new linear `MetalQueue` on this device, throwing `MetalError.queue_creation_failed` on failure.
    pub fun newQueue() throws(MetalError) -> MetalQueue {
        let q: u64 = unsafe { ObjC.msg0(self.handle, "newCommandQueue") }
        if q == 0 {
            throw .queueCreationFailed
        }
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
    pub fun compilePipeline(source: Str, entry: Str) throws(MetalError) -> MetalPipeline {
        let src: u64 = unsafe { ObjC.nsstring(source) }
        let library: u64 = unsafe { ObjC.compileLibrary(self.handle, src) }
        if library == 0 {
            throw .shaderCompileFailed
        }
        let mtlFunction: u64 = unsafe { ObjC.msg1(library, "newFunctionWithName:", unsafe { ObjC.nsstring(entry) }) }
        if mtlFunction == 0 {
            unsafe { ObjC.void0(library, "release") }
            throw .functionNotFound
        }
        let pipe: u64 = unsafe { ObjC.msg2(self.handle, "newComputePipelineStateWithFunction:error:", mtlFunction, 0) }
        unsafe { ObjC.void0(mtlFunction, "release") }
        unsafe { ObjC.void0(library, "release") }
        if pipe == 0 {
            throw .pipelineCreationFailed
        }
        MetalPipeline(handle: pipe)
    }

    /// Allocates a linear `storageModeShared` zero-copy Unified Memory `MetalBuffer` of `bytes` bytes.
    pub fun newSharedBuffer(bytes: usize) throws(MetalError) -> MetalBuffer {
        if bytes == 0 {
            throw .bufferAllocationFailed
        }
        let raw: u64 = unsafe { ObjC.msg2(self.handle, "newBufferWithLength:options:", bytes as u64, 0) }
        if raw == 0 {
            throw .bufferAllocationFailed
        }
        let ptr: u64 = unsafe { ObjC.msg0(raw, "contents") }
        if ptr == 0 {
            unsafe { ObjC.void0(raw, "release") }
            throw .bufferAllocationFailed
        }
        MetalBuffer(handle: raw, contents: ptr, count: bytes)
    }
}

suite "MetalDevice Linear GPU Wrappers & Typed throws(MetalError)" {
    serialized throws test "MetalDevice allocates linear shared u32/f32 buffers & throws MetalError.shader_compile_failed on bad MSL" {
        let dev: MetalDevice = try MetalDevice.systemDefault()
        let buf: MetalBuffer = try dev.newSharedBuffer(bytes: 16384)
        buf.writeU32(at: 0, 0xCAFEBABE)
        buf.writeF32(at: 1, 3.5)
        // Out-of-bounds accesses fail closed without memory corruption or crash.
        buf.writeU32(at: 500_000_000, 0x4141_4141)
        buf.writeF32(at: 500_000_000, 9.0)
        let oobU32: u32 = buf.readU32(at: 500_000_000)
        let oobF32: f32 = buf.readF32(at: 500_000_000)

        let caughtCompileError: bool = do {
            let _bad: MetalPipeline = try dev.compilePipeline(
                source: "this is not valid metal shader syntax {{{",
                entry: "missing"
            )
            false
        } catch err {
            switch err {
                case .shaderCompileFailed { true }
                default { false }
            }
        }
        expect(buf.readU32(at: 0) == 0xCAFEBABE)
        expect(buf.readF32(at: 1) == 3.5)
        expect(oobU32 == 0)
        expect(oobF32 == 0.0)
        expect(caughtCompileError)
    }
}
