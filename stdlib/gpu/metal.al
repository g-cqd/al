mod al.std.gpu.metal

use al.std.gpu.device

/// Protocol seam separating Apple Silicon GPU compute (`Metal`) from deterministic headless
/// CPU reference execution (`CpuReferenceDevice`) in CI tests.
/// `FormalSAT` verifies `align_page` never shrinks `bytes` on every conforming compute device!
pub protocol ComputeDevice {
    fun is_gpu() -> bool
    fun page_size() -> usize
    fun align_page(_ bytes: usize) -> usize
    spec {
        requires bytes <= 0xFFFF0000
        ensures  result >= bytes
    }
}

/// Linear handle representing a Metal Unified Memory buffer (`storageModeShared` on Apple Silicon).
pub linear struct UnifiedBuffer {
    let byte_len: usize
    let aligned_bytes: usize
}

/// Apple Silicon Metal GPU geometry, 16 KiB Unified Memory alignment & high-level kernel dispatch (`Metal: ComputeDevice`).
pub struct Metal: ComputeDevice {
    pub fun is_gpu() -> bool { true }

    /// Apple Silicon hardware virtual memory page size is 16 KiB (`16_384` bytes).
    pub fun page_size() -> usize { 16384 }

    /// Apple Silicon GPU SIMD-group (warp/wavefront) width is 32 threads.
    pub fun simd_width() -> u32 { 32 }

    /// Maximum threads per threadgroup on Apple M1–M4 GPUs.
    pub fun max_threads_per_group() -> u32 { 1024 }

    /// Rounds `bytes` up to the next 16 KiB Apple Silicon page boundary.
    pub fun align_page(_ bytes: usize) -> usize
    spec {
        requires bytes <= 0xFFFF0000
        ensures  result >= bytes
        ensures  (result & 16383) == 0
    } {
        (bytes + 16383) & (~16383)
    }

    /// Computes threadgroup count for `element_count` items with `threads_per_group` threads.
    pub fun threadgroups_for(_ element_count: u32, threads_per_group: u32) -> u32
    spec {
        requires threads_per_group >= 1 && threads_per_group <= 1024
        ensures  element_count == 0 ==> result == 0
        ensures  element_count > 0 ==> result >= 1
    } {
        element_count == 0 ? 0 : (((element_count - 1) / threads_per_group) + 1)
    }

    /// Selects an optimal Apple Silicon threadgroup size (multiple of 32, clamped to `[32, 256]`).
    pub fun optimal_threadgroup(_ element_count: u32) -> u32
    spec {
        ensures result >= 32 && result <= 256
        ensures (result & 31) == 0
    } {
        element_count <= 32 ? 32 : (element_count <= 128 ? 128 : 256)
    }

    /// Dispatches a 1D Apple Silicon Metal compute shader (`vec_add_u32`) over `count` elements
    /// using typed `MetalDevice` / `MetalBuffer` / `MetalPipeline` / `MetalEncoder` wrappers + `defer`.
    pub fun run_vec_add_u32(count: usize, threads_per_group: u32) -> bool
    spec {
        requires count >= 1 && count <= 16_777_216
        requires threads_per_group >= 1 && threads_per_group <= 1024
    } {
        let dev: MetalDevice = MetalDevice.system_default()
        if !dev.is_valid() { return false }
        let queue: MetalQueue = dev.new_queue()
        defer { queue.release() }
        let pipe: MetalPipeline = dev.compile_pipeline(
            source: "#include <metal_stdlib>\nusing namespace metal;\nkernel void vec_add_u32(device const uint *a [[buffer(0)]], device const uint *b [[buffer(1)]], device uint *out [[buffer(2)]], constant uint &n [[buffer(3)]], uint tid [[thread_position_in_grid]]) { if (tid < n) out[tid] = a[tid] + b[tid]; }\n",
            entry: "vec_add_u32"
        )
        if !pipe.is_valid() { return false }
        defer { pipe.release() }

        let aligned: usize = Metal.align_page(count * 4)
        let buf_a: MetalBuffer = dev.new_shared_buffer(bytes: aligned)
        let buf_b: MetalBuffer = dev.new_shared_buffer(bytes: aligned)
        let buf_out: MetalBuffer = dev.new_shared_buffer(bytes: aligned)
        defer { buf_a.release(); buf_b.release(); buf_out.release() }

        for i in 0..count {
            buf_a.write_u32(at: i, i as u32)
            buf_b.write_u32(at: i, (i as u32) *% 2 +% 1)
        }

        let enc: MetalEncoder = queue.begin_compute()
        enc.set_pipeline(pipe)
        enc.bind_buffer(buf_a, at: 0)
        enc.bind_buffer(buf_b, at: 1)
        enc.bind_buffer(buf_out, at: 2)
        enc.bind_u32(count as u32, at: 3)
        enc.dispatch_1d(groups: Metal.threadgroups_for(count as u32, threads_per_group: threads_per_group), threads: threads_per_group)
        enc.commit_and_wait()

        let last_i: u32 = (count - 1) as u32
        buf_out.read_u32(at: 0) == 1 && buf_out.read_u32(at: count - 1) == (last_i +% (last_i *% 2 +% 1))
    }

    /// Dispatches a checked 2D tiled Metal compute kernel (`mat_add_2d`) over a `rows x cols` grid
    /// using typed `MetalDevice` / `MetalBuffer` / `MetalPipeline` / `MetalEncoder` wrappers + `defer`.
    pub fun run_tiled_mat_add_u32(rows: u32, cols: u32, tile: u32) -> bool
    spec {
        requires rows >= 1 && rows <= 4096 && cols >= 1 && cols <= 4096
        requires tile >= 1 && tile <= 32
    } {
        let dev: MetalDevice = MetalDevice.system_default()
        if !dev.is_valid() { return false }
        let queue: MetalQueue = dev.new_queue()
        defer { queue.release() }
        let pipe: MetalPipeline = dev.compile_pipeline(
            source: "#include <metal_stdlib>\nusing namespace metal;\nkernel void mat_add_2d(device const uint *a [[buffer(0)]], device const uint *b [[buffer(1)]], device uint *out [[buffer(2)]], constant uint &cols [[buffer(3)]], uint2 gid [[thread_position_in_grid]]) { uint idx = gid.y * cols + gid.x; out[idx] = a[idx] + b[idx]; }\n",
            entry: "mat_add_2d"
        )
        if !pipe.is_valid() { return false }
        defer { pipe.release() }

        let total: usize = (rows as usize) * (cols as usize)
        let aligned: usize = Metal.align_page(total * 4)
        let buf_a: MetalBuffer = dev.new_shared_buffer(bytes: aligned)
        let buf_b: MetalBuffer = dev.new_shared_buffer(bytes: aligned)
        let buf_out: MetalBuffer = dev.new_shared_buffer(bytes: aligned)
        defer { buf_a.release(); buf_b.release(); buf_out.release() }

        for i in 0..total {
            buf_a.write_u32(at: i, (i as u32) +% 3)
            buf_b.write_u32(at: i, (i as u32) *% 5)
        }

        let enc: MetalEncoder = queue.begin_compute()
        enc.set_pipeline(pipe)
        enc.bind_buffer(buf_a, at: 0)
        enc.bind_buffer(buf_b, at: 1)
        enc.bind_buffer(buf_out, at: 2)
        enc.bind_u32(cols, at: 3)
        enc.dispatch_2d(
            gx: Metal.threadgroups_for(cols, threads_per_group: tile),
            gy: Metal.threadgroups_for(rows, threads_per_group: tile),
            tx: tile,
            ty: tile
        )
        enc.commit_and_wait()

        let li: u32 = (total - 1) as u32
        buf_out.read_u32(at: 0) == 3 && buf_out.read_u32(at: total - 1) == ((li +% 3) +% (li *% 5))
    }

    /// Dispatches a checked 2D threadgroup-tiled shared-memory GEMM (`C = A * B`, `n x n`, 16x16 tiles)
    /// directly on the Apple Silicon GPU using linear `MetalBuffer`/`MetalPipeline`/`MetalQueue` + `defer`.
    pub fun run_tiled_gemm_u32(n: u32, tile: u32) -> bool
    spec {
        requires n >= 16 && n <= 1024
        requires tile == 16
    } {
        let dev: MetalDevice = MetalDevice.system_default()
        if !dev.is_valid() { return false }
        let queue: MetalQueue = dev.new_queue()
        defer { queue.release() }
        let pipe: MetalPipeline = dev.compile_pipeline(
            source: "#include <metal_stdlib>\nusing namespace metal;\nkernel void gemm_tiled_u32(device const uint *A [[buffer(0)]], device const uint *B [[buffer(1)]], device uint *C [[buffer(2)]], constant uint &N [[buffer(3)]], uint2 gid [[thread_position_in_grid]], uint2 lid [[thread_position_in_threadgroup]]) { threadgroup uint As[16][16]; threadgroup uint Bs[16][16]; uint acc = 0; uint tiles = N / 16; for (uint t = 0; t < tiles; ++t) { As[lid.y][lid.x] = A[gid.y * N + t * 16 + lid.x]; Bs[lid.y][lid.x] = B[(t * 16 + lid.y) * N + gid.x]; threadgroup_barrier(mem_flags::mem_threadgroup); for (uint k = 0; k < 16; ++k) { acc += As[lid.y][k] * Bs[k][lid.x]; } threadgroup_barrier(mem_flags::mem_threadgroup); } C[gid.y * N + gid.x] = acc; }\n",
            entry: "gemm_tiled_u32"
        )
        if !pipe.is_valid() { return false }
        defer { pipe.release() }

        let total: usize = (n as usize) * (n as usize)
        let aligned: usize = Metal.align_page(total * 4)
        let buf_a: MetalBuffer = dev.new_shared_buffer(bytes: aligned)
        let buf_b: MetalBuffer = dev.new_shared_buffer(bytes: aligned)
        let buf_c: MetalBuffer = dev.new_shared_buffer(bytes: aligned)
        defer { buf_a.release(); buf_b.release(); buf_c.release() }

        // A[r, c] = 2, B[r, c] = 3 => every C[r, c] = N * 6!
        for i in 0..total {
            buf_a.write_u32(at: i, 2)
            buf_b.write_u32(at: i, 3)
        }

        let enc: MetalEncoder = queue.begin_compute()
        enc.set_pipeline(pipe)
        enc.bind_buffer(buf_a, at: 0)
        enc.bind_buffer(buf_b, at: 1)
        enc.bind_buffer(buf_c, at: 2)
        enc.bind_u32(n, at: 3)
        let g: u32 = Metal.threadgroups_for(n, threads_per_group: tile)
        enc.dispatch_2d(gx: g, gy: g, tx: tile, ty: tile)
        enc.commit_and_wait()

        let expected: u32 = n *% 6
        buf_c.read_u32(at: 0) == expected && buf_c.read_u32(at: total - 1) == expected
    }
}

/// Deterministic headless CPU compute fallback (`CpuReferenceDevice: ComputeDevice`) for CI tests.
pub struct CpuReferenceDevice: ComputeDevice {
    var dispatches: u32

    pub fun is_gpu() -> bool { false }
    pub fun page_size() -> usize { 128 }

    /// Rounds `bytes` up to a 128-byte Apple Silicon cache line.
    pub fun align_page(_ bytes: usize) -> usize
    spec {
        requires bytes <= 0xFFFF0000
        ensures  result >= bytes
        ensures  (result & 127) == 0
    } {
        (bytes + 127) & (~127)
    }

    pub fun create() -> CpuReferenceDevice {
        CpuReferenceDevice(dispatches: 0)
    }

    pub fun record_dispatch(mut self) -> u32 {
        self.dispatches += 1
        self.dispatches
    }
}

suite "ComputeDevice Protocol (Metal & CpuReferenceDevice)" {
    test "Metal 16 KiB page alignment and threadgroup geometry" for count in [32, 1000, 1048576] {
        let aligned: usize = Metal.align_page((count as usize) * 4)
        let tg: u32 = Metal.optimal_threadgroup(count as u32)
        let groups: u32 = Metal.threadgroups_for(count as u32, threads_per_group: tg)
        Metal.is_gpu()
            && aligned >= (count as usize) * 4
            && (aligned & 16383) == 0
            && (tg & 31) == 0
            && groups >= 1
    }

    test "CpuReferenceDevice conforms to ComputeDevice for deterministic headless CI tests" {
        var dev: CpuReferenceDevice = CpuReferenceDevice.create()
        let d1: u32 = dev.record_dispatch()
        !CpuReferenceDevice.is_gpu()
            && CpuReferenceDevice.align_page(1) == 128
            && d1 == 1
            && dev.dispatches == 1
    }

    serialized test "Pure-al Metal dispatches 1,048,576-element vec_add_u32 via MetalDevice/MetalEncoder wrappers" {
        Metal.run_vec_add_u32(count: 1_048_576, threads_per_group: 256)
    }

    serialized test "Pure-al Metal dispatches 2D tiled 128x128 mat_add_2d via MetalDevice/MetalEncoder wrappers" {
        Metal.run_tiled_mat_add_u32(rows: 128, cols: 128, tile: 16)
    }

    serialized test "Pure-al Metal dispatches 2D shared-memory tiled 64x64 GEMM on Apple Silicon GPU" {
        Metal.run_tiled_gemm_u32(n: 64, tile: 16)
    }
}
