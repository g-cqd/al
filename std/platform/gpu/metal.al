/// Apple Silicon Metal GPU compute geometry, 16 KiB page alignment, 1D/2D/GEMM dispatch (`Metal`), and deterministic CPU reference fallback (`CPUReferenceDevice`).
///
/// ```al
/// let aligned: usize = Metal.alignPage(100)
/// var cpu = CPUReferenceDevice()
/// aligned == 16384 && Metal.simdWidth() == 32 && cpu.recordDispatch() == 1
/// ```
proven mod al.std.platform.gpu.metal

use al.std.core.ops
use al.std.core.protocols
use al.std.platform.gpu.device
use al.std.text.string
use al.std.text.text_stream

/// Protocol seam separating Apple Silicon GPU compute (`Metal`) from deterministic headless
/// CPU reference execution (`CPUReferenceDevice`) in CI tests.
/// `FormalSAT` verifies `align_page` never shrinks `bytes` on every conforming compute device.
pub protocol ComputeDevice {
    static var isGPU: bool { get }
    static fun pageSize() -> usize
    static fun alignPage(_ bytes: usize) -> usize
    spec {
        requires bytes <= 0xFFFF0000
        ensures result >= bytes
    }
}

/// Linear handle representing a Metal Unified Memory buffer (`storageModeShared` on Apple Silicon).
pub linear struct UnifiedBuffer: Releasable {
    let count: usize
    let alignedBytes: usize

    /// Releases this linear [[UnifiedBuffer]] handle.
    pub consuming fun release() {}
}

/// Apple Silicon Metal GPU geometry, 16 KiB Unified Memory alignment & typed-throwing kernel dispatch (`Metal: ComputeDevice`).
pub struct Metal: ComputeDevice, Sendable {
    /// Returns `true` because [[Metal]] dispatches compute kernels onto the Apple Silicon GPU.
    pub static var isGPU: bool
    spec { ensures result == true } { true }

    /// Apple Silicon hardware virtual memory page size is 16 KiB (`16_384` bytes).
    pub static fun pageSize() -> usize
    spec { ensures result == 16384 } { 16384 }

    /// Apple Silicon GPU SIMD-group (warp/wavefront) width is 32 threads.
    pub static fun simdWidth() -> u32
    spec { ensures result == 32 } { 32 }

    /// Maximum threads per threadgroup on Apple M1–M4 GPUs.
    pub static fun maximumThreadsPerGroup() -> u32
    spec { ensures result == 1024 } { 1024 }

    /// Rounds `bytes` up to the next 16 KiB Apple Silicon page boundary.
    pub static fun alignPage(_ bytes: usize) -> usize
    spec {
        requires bytes <= 0xFFFF0000
        ensures result >= bytes
        ensures (result & 16383) == 0
    } {
        (bytes + 16383) & (~16383)
    }

    /// Computes threadgroup count for `element_count` items with `threads_per_group` threads.
    pub static fun threadgroupsFor(_ elementCount: u32, threadsPerGroup: u32) -> u32
    spec {
        requires threadsPerGroup >= 1 && threadsPerGroup <= 1024
        ensures elementCount == 0 ==> result == 0
        ensures elementCount > 0 ==> result >= 1
    } {
        elementCount == 0 ? 0 : (((elementCount - 1) / threadsPerGroup) + 1)
    }

    /// Selects an optimal Apple Silicon threadgroup size (multiple of 32, clamped to `[32, 256]`).
    pub static fun optimalThreadgroup(_ elementCount: u32) -> u32
    spec {
        ensures result >= 32 && result <= 256
        ensures (result & 31) == 0
    } {
        elementCount <= 32 ? 32 : (elementCount <= 128 ? 128 : 256)
    }

    /// Dispatches a 1D Apple Silicon Metal compute shader (`vec_add_u32`) over `count` elements
    /// using linear `MetalDevice` / `MetalBuffer` / `MetalPipeline` + typed `throws(MetalError)` + `defer`.
    pub static fun runVectorAddU32(count: usize, threadsPerGroup: u32) throws(MetalError) -> bool
    spec {
        requires count >= 1 && count <= 16_777_216
        requires threadsPerGroup >= 1 && threadsPerGroup <= 1024
    } {
        let dev: MetalDevice = try MetalDevice.systemDefault()
        let queue: MetalQueue = try dev.newQueue()
        let pipe: MetalPipeline = try dev.compilePipeline(
            source: "#include <metal_stdlib>\nusing namespace metal;\nkernel void vec_add_u32(device const uint *a [[buffer(0)]], device const uint *b [[buffer(1)]], device uint *out [[buffer(2)]], constant uint &n [[buffer(3)]], uint tid [[thread_position_in_grid]]) { if (tid < n) out[tid] = a[tid] + b[tid]; }\n",
            entry: "vec_add_u32"
        )

        let aligned: usize = Metal.alignPage(count * 4)
        let bufferA: MetalBuffer = try dev.newSharedBuffer(bytes: aligned)
        let bufferB: MetalBuffer = try dev.newSharedBuffer(bytes: aligned)
        let outputBuffer: MetalBuffer = try dev.newSharedBuffer(bytes: aligned)

        for i in 0..count {
            bufferA.writeU32(at: i, i as u32)
            bufferB.writeU32(at: i, (i as u32) *% 2 +% 1)
        }

        let enc: MetalEncoder = queue.beginCompute()
        enc.setPipeline(pipe)
        enc.bindBuffer(bufferA, at: 0)
        enc.bindBuffer(bufferB, at: 1)
        enc.bindBuffer(outputBuffer, at: 2)
        enc.bindU32(count as u32, at: 3)
        enc.dispatch1D(groups: Metal.threadgroupsFor(count as u32, threadsPerGroup: threadsPerGroup), threads: threadsPerGroup)
        enc.commitAndWait()

        let lastIndex = (count - 1) as u32
        outputBuffer.readU32(at: 0) == 1 && outputBuffer.readU32(at: count - 1) == (lastIndex +% (lastIndex *% 2 +% 1))
    }

    /// Dispatches a checked 2D tiled Metal compute kernel (`mat_add_2d`) over a `rows x cols` grid.
    pub static fun runTiledMatAddU32(rows: u32, cols: u32, tile: u32) throws(MetalError) -> bool
    spec {
        requires rows >= 1 && rows <= 4096 && cols >= 1 && cols <= 4096
        requires tile >= 1 && tile <= 32
    } {
        let dev: MetalDevice = try MetalDevice.systemDefault()
        let queue: MetalQueue = try dev.newQueue()
        let pipe: MetalPipeline = try dev.compilePipeline(
            source: "#include <metal_stdlib>\nusing namespace metal;\nkernel void mat_add_2d(device const uint *a [[buffer(0)]], device const uint *b [[buffer(1)]], device uint *out [[buffer(2)]], constant uint &cols [[buffer(3)]], uint2 gid [[thread_position_in_grid]]) { uint idx = gid.y * cols + gid.x; out[idx] = a[idx] + b[idx]; }\n",
            entry: "mat_add_2d"
        )

        let total: usize = (rows as usize) * (cols as usize)
        let aligned: usize = Metal.alignPage(total * 4)
        let bufferA: MetalBuffer = try dev.newSharedBuffer(bytes: aligned)
        let bufferB: MetalBuffer = try dev.newSharedBuffer(bytes: aligned)
        let outputBuffer: MetalBuffer = try dev.newSharedBuffer(bytes: aligned)

        for i in 0..total {
            bufferA.writeU32(at: i, (i as u32) +% 3)
            bufferB.writeU32(at: i, (i as u32) *% 5)
        }

        let enc: MetalEncoder = queue.beginCompute()
        enc.setPipeline(pipe)
        enc.bindBuffer(bufferA, at: 0)
        enc.bindBuffer(bufferB, at: 1)
        enc.bindBuffer(outputBuffer, at: 2)
        enc.bindU32(cols, at: 3)
        enc.dispatch2D(
            gx: Metal.threadgroupsFor(cols, threadsPerGroup: tile),
            gy: Metal.threadgroupsFor(rows, threadsPerGroup: tile),
            tx: tile,
            ty: tile
        )
        enc.commitAndWait()

        let li = (total - 1) as u32
        outputBuffer.readU32(at: 0) == 3 && outputBuffer.readU32(at: total - 1) == ((li +% 3) +% (li *% 5))
    }

    /// Dispatches a checked 2D shared-memory tiled `f32` GEMM (`C = A * B`, `n x n`, 16x16 tiles)
    /// directly on the Apple Silicon GPU using linear `MetalBuffer` `f32` loads/stores + `throws(MetalError)`.
    pub static fun runTiledGemmF32(n: u32, tile: u32) throws(MetalError) -> bool
    spec {
        requires n >= 16 && n <= 1024
        requires tile == 16
    } {
        let dev: MetalDevice = try MetalDevice.systemDefault()
        let queue: MetalQueue = try dev.newQueue()
        let pipe: MetalPipeline = try dev.compilePipeline(
            source: "#include <metal_stdlib>\nusing namespace metal;\nkernel void gemm_tiled_f32(device const float *A [[buffer(0)]], device const float *B [[buffer(1)]], device float *C [[buffer(2)]], constant uint &N [[buffer(3)]], uint2 gid [[thread_position_in_grid]], uint2 lid [[thread_position_in_threadgroup]]) { threadgroup float As[16][16]; threadgroup float Bs[16][16]; float acc = 0.0f; uint tiles = N / 16; for (uint t = 0; t < tiles; ++t) { As[lid.y][lid.x] = A[gid.y * N + t * 16 + lid.x]; Bs[lid.y][lid.x] = B[(t * 16 + lid.y) * N + gid.x]; threadgroup_barrier(mem_flags::mem_threadgroup); for (uint k = 0; k < 16; ++k) { acc = fma(As[lid.y][k], Bs[k][lid.x], acc); } threadgroup_barrier(mem_flags::mem_threadgroup); } C[gid.y * N + gid.x] = acc; }\n",
            entry: "gemm_tiled_f32"
        )

        let total: usize = (n as usize) * (n as usize)
        let aligned: usize = Metal.alignPage(total * 4)
        let bufferA: MetalBuffer = try dev.newSharedBuffer(bytes: aligned)
        let bufferB: MetalBuffer = try dev.newSharedBuffer(bytes: aligned)
        let bufferC: MetalBuffer = try dev.newSharedBuffer(bytes: aligned)

        // A[r, c] = 1.5f, B[r, c] = 2.0f => every C[r, c] = N * 3.0f.
        for i in 0..total {
            bufferA.writeF32(at: i, 1.5)
            bufferB.writeF32(at: i, 2.0)
        }

        let enc: MetalEncoder = queue.beginCompute()
        enc.setPipeline(pipe)
        enc.bindBuffer(bufferA, at: 0)
        enc.bindBuffer(bufferB, at: 1)
        enc.bindBuffer(bufferC, at: 2)
        enc.bindU32(n, at: 3)
        let g: u32 = Metal.threadgroupsFor(n, threadsPerGroup: tile)
        enc.dispatch2D(gx: g, gy: g, tx: tile, ty: tile)
        enc.commitAndWait()

        let expected: f32 = (n as f32) * 3.0
        bufferC.readF32(at: 0) == expected && bufferC.readF32(at: total - 1) == expected
    }
    /// Returns `true` if this host provides a working Metal compute shader compiler and command queue
    /// (returns `false` on headless/paravirtualized CI VMs lacking the Metal shader compiler).
    static fun supportsLiveCompute() -> bool {
        do {
            let dev: MetalDevice = try MetalDevice.systemDefault()
            let _queue: MetalQueue = try dev.newQueue()
            let _probe: MetalPipeline = try dev.compilePipeline(
                source: "#include <metal_stdlib>\nusing namespace metal;\nkernel void _al_probe() {}\n",
                entry: "_al_probe"
            )
            true
        } catch _err {
            false
        }
    }
}

/// Deterministic headless CPU compute fallback (`CPUReferenceDevice: ComputeDevice, TextOutputStreamable`) for CI tests.
pub struct CPUReferenceDevice: ComputeDevice, TextOutputStreamable {
    var dispatches: u32

    /// Returns `false` because [[CPUReferenceDevice]] executes deterministically on CPU without GPU hardware.
    pub static var isGPU: bool
    spec { ensures result == false } { false }

    /// Returns the 128-byte Apple Silicon CPU cache-line alignment unit (`128`).
    pub static fun pageSize() -> usize
    spec { ensures result == 128 } { 128 }

    /// Rounds `bytes` up to a 128-byte Apple Silicon cache line.
    ///
    /// @param bytes Unaligned byte count (`<= 0xFFFF0000`).
    /// @returns Byte count rounded up to a 128-byte multiple.
    pub static fun alignPage(_ bytes: usize) -> usize
    spec {
        requires bytes <= 0xFFFF0000
        ensures result >= bytes
        ensures (result & 127) == 0
    } {
        (bytes + 127) & (~127)
    }

    /// Creates a fresh [[CPUReferenceDevice]] with `0` recorded dispatches.
    ///
    /// @returns Initialized headless reference device.
    pub init()
    spec { ensures result.dispatches == 0 } {
        CPUReferenceDevice(dispatches: 0)
    }

    /// Increments and returns the recorded dispatch counter for test assertions.
    ///
    /// @returns Updated total dispatch count.
    pub mutating fun recordDispatch() -> u32
    spec {
        requires self.dispatches < 0xFFFFFFFF
        ensures result == self.dispatches
        ensures result >= 1
    } {
        self.dispatches += 1
        self.dispatches
    }

    /// `TextOutputStreamable`: streams `"CPUReferenceDevice(dispatches=<n>, page=128)"` (`0` allocs on `TextSpanSink`).
    pub fun write(to out: inout some TextOutputStream) -> bool {
        TextStreamFmt.writeText(to: &out, b"CPUReferenceDevice(dispatches=")
            && TextStreamFmt.writeU64(to: &out, self.dispatches as u64)
            && TextStreamFmt.writeText(to: &out, b", page=128)")
    }

    /// Formats this reference device summary into an owned `String`.
    pub fun toString() -> String {
        var s = String(capacity: 48)
        _ = self.write(to: &s)
        s
    }
}

/// Pure cross-platform Metal compute dispatch grid geometry (`groupsX x groupsY` threadgroups × `threadsX x threadsY` threads).
pub struct DispatchGrid: Equatable, TextOutputStreamable, Sendable {
    /// Threadgroup count along X.
    pub let groupsX: u32
    /// Threadgroup count along Y.
    pub let groupsY: u32
    /// Threads per threadgroup along X.
    pub let threadsX: u32
    /// Threads per threadgroup along Y.
    pub let threadsY: u32

    /// Constructs a 1D compute dispatch grid (auto-selecting `Metal.optimalThreadgroup(elements)` when `threadsPerGroup == 0`).
    pub static fun for1D(elements: u32, threadsPerGroup: u32 = 0) -> DispatchGrid
    spec { effects no_alloc, no_recursion } {
        let tg: u32 = (threadsPerGroup >= 1 && threadsPerGroup <= 1024) ? threadsPerGroup : Metal.optimalThreadgroup(elements)
        DispatchGrid(groupsX: Metal.threadgroupsFor(elements, threadsPerGroup: tg), groupsY: elements == 0 ? 0 : 1, threadsX: tg, threadsY: 1)
    }

    /// Constructs a 2D tiled compute dispatch grid over `cols × rows` with `tile × tile` threadgroups.
    pub static fun for2D(cols: u32, rows: u32, tile: u32 = 16) -> DispatchGrid
    spec { effects no_alloc, no_recursion } {
        let t: u32 = (tile >= 1 && tile <= 32) ? tile : 16
        DispatchGrid(
            groupsX: Metal.threadgroupsFor(cols, threadsPerGroup: t),
            groupsY: Metal.threadgroupsFor(rows, threadsPerGroup: t),
            threadsX: t,
            threadsY: t
        )
    }

    /// Total GPU threads launched by this dispatch grid.
    pub var totalThreads: u64
    spec { effects no_alloc, no_recursion } {
        (self.groupsX as u64) *% (self.groupsY as u64) *% (self.threadsX as u64) *% (self.threadsY as u64)
    }

    /// `TextOutputStreamable`: streams `"DispatchGrid(groups=<gx>x<gy>, threads=<tx>x<ty>)"` (`0` allocs on `TextSpanSink`).
    pub fun write(to out: inout some TextOutputStream) -> bool {
        TextStreamFmt.writeText(to: &out, b"DispatchGrid(groups=")
            && TextStreamFmt.writeU64(to: &out, self.groupsX as u64)
            && TextStreamFmt.writeByte(to: &out, 'x')
            && TextStreamFmt.writeU64(to: &out, self.groupsY as u64)
            && TextStreamFmt.writeText(to: &out, b", threads=")
            && TextStreamFmt.writeU64(to: &out, self.threadsX as u64)
            && TextStreamFmt.writeByte(to: &out, 'x')
            && TextStreamFmt.writeU64(to: &out, self.threadsY as u64)
            && TextStreamFmt.writeByte(to: &out, ')')
    }

    /// Formats this dispatch grid into an owned `String`.
    pub fun toString() -> String {
        var s = String(capacity: 64)
        _ = self.write(to: &s)
        s
    }
}

suite "ComputeDevice Protocol (Metal & CPUReferenceDevice)" {
    test "Metal 16 KiB page alignment and threadgroup geometry" for count in [32, 1000, 1048576] {
        let aligned: usize = Metal.alignPage((count as usize) * 4)
        let tg: u32 = Metal.optimalThreadgroup(count as u32)
        let groups: u32 = Metal.threadgroupsFor(count as u32, threadsPerGroup: tg)
        expect(Metal.isGPU)
        expect(Metal.pageSize() == 16384)
        expect(Metal.simdWidth() == 32)
        expect(Metal.maximumThreadsPerGroup() == 1024)
        expect(aligned >= (count as usize) * 4)
        expect((aligned & 16383) == 0)
        expect((tg & 31) == 0)
        expect(groups >= 1)
    }

    test "CPUReferenceDevice conforms to ComputeDevice for deterministic headless CI tests" {
        var dev = CPUReferenceDevice()
        let d1: u32 = dev.recordDispatch()
        expect(!CPUReferenceDevice.isGPU)
        expect(CPUReferenceDevice.pageSize() == 128)
        expect(CPUReferenceDevice.alignPage(1) == 128)
        expect(d1 == 1)
        expect(dev.dispatches == 1)
    }

    serialized throws test "al Metal dispatches 1,048,576-element vec_add_u32 via linear MetalDevice + throws(MetalError)" {
        if !Metal.supportsLiveCompute() {
            return
        }
        expect(try Metal.runVectorAddU32(count: 1_048_576, threadsPerGroup: 256))
    }

    serialized throws test "al Metal dispatches 2D tiled 128x128 mat_add_2d via linear MetalDevice + throws(MetalError)" {
        if !Metal.supportsLiveCompute() {
            return
        }
        expect(try Metal.runTiledMatAddU32(rows: 128, cols: 128, tile: 16))
    }

    serialized throws test "al Metal dispatches 2D shared-memory tiled 64x64 f32 FMA GEMM on Apple Silicon GPU" {
        if !Metal.supportsLiveCompute() {
            return
        }
        expect(try Metal.runTiledGemmF32(n: 64, tile: 16))
    }
}
