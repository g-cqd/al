mod al.std.gpu.metal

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

/// Apple Silicon Metal GPU geometry & 16 KiB Unified Memory page alignment (`Metal: ComputeDevice`).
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
    private fun compile_kernel(device: u64, _ source: Str, _ entry_name: Str) -> u64 {
        let src: u64 = ObjC.nsstring(source)
        let library: u64 = ObjC.msg3(device, "newLibraryWithSource:options:error:", src, 0, 0)
        if library == 0 { return 0 }
        let mtl_fn: u64 = ObjC.msg1(library, "newFunctionWithName:", ObjC.nsstring(entry_name))
        let pipeline: u64 = ObjC.msg2(device, "newComputePipelineStateWithFunction:error:", mtl_fn, 0)
        ObjC.void0(mtl_fn, "release")
        ObjC.void0(library, "release")
        pipeline
    }

    private fun compile_vec_add_pipeline(device: u64) -> u64 {
        Metal.compile_kernel(
            device: device,
            "#include <metal_stdlib>\nusing namespace metal;\nkernel void vec_add_u32(device const uint *a [[buffer(0)]], device const uint *b [[buffer(1)]], device uint *out [[buffer(2)]], constant uint &n [[buffer(3)]], uint tid [[thread_position_in_grid]]) { if (tid < n) out[tid] = a[tid] + b[tid]; }\n",
            "vec_add_u32"
        )
    }

    private fun compile_mat_add_pipeline(device: u64) -> u64 {
        Metal.compile_kernel(
            device: device,
            "#include <metal_stdlib>\nusing namespace metal;\nkernel void mat_add_2d(device const uint *a [[buffer(0)]], device const uint *b [[buffer(1)]], device uint *out [[buffer(2)]], constant uint &cols [[buffer(3)]], uint2 gid [[thread_position_in_grid]]) { uint idx = gid.y * cols + gid.x; out[idx] = a[idx] + b[idx]; }\n",
            "mat_add_2d"
        )
    }

    /// Dispatches a checked 2D tiled Metal compute kernel (`mat_add_2d`) over a `rows x cols` grid
    /// in zero-copy Apple Silicon Unified Memory using `ObjC.dispatch_2d` (16x16 tiles).
    pub fun run_tiled_mat_add_u32(rows: u32, cols: u32, tile: u32) -> bool
    spec {
        requires rows >= 1 && rows <= 4096 && cols >= 1 && cols <= 4096
        requires tile >= 1 && tile <= 32
    } {
        let device: u64 = ObjC.metal_device()
        if device == 0 { return false }
        let queue: u64 = ObjC.msg0(device, "newCommandQueue")
        let pipeline: u64 = Metal.compile_mat_add_pipeline(device: device)
        if pipeline == 0 { ObjC.void0(queue, "release"); return false }

        let total: usize = (rows as usize) * (cols as usize)
        let aligned: usize = Metal.align_page(total * 4)
        let buf_a: u64 = ObjC.msg2(device, "newBufferWithLength:options:", aligned as u64, 0)
        let buf_b: u64 = ObjC.msg2(device, "newBufferWithLength:options:", aligned as u64, 0)
        let buf_out: u64 = ObjC.msg2(device, "newBufferWithLength:options:", aligned as u64, 0)
        let ptr_a: u64 = ObjC.msg0(buf_a, "contents")
        let ptr_b: u64 = ObjC.msg0(buf_b, "contents")
        for i in 0..total {
            ObjC.store_u32(ptr_a, at: i, (i as u32) +% 3)
            ObjC.store_u32(ptr_b, at: i, (i as u32) *% 5)
        }

        let cmd: u64 = ObjC.msg0(queue, "commandBuffer")
        let enc: u64 = ObjC.msg0(cmd, "computeCommandEncoder")
        ObjC.void1(enc, "setComputePipelineState:", pipeline)
        ObjC.void3(enc, "setBuffer:offset:atIndex:", buf_a, 0, 0)
        ObjC.void3(enc, "setBuffer:offset:atIndex:", buf_b, 0, 1)
        ObjC.void3(enc, "setBuffer:offset:atIndex:", buf_out, 0, 2)
        ObjC.set_bytes_u32(enc, cols, at: 3)
        let gx: u32 = Metal.threadgroups_for(cols, threads_per_group: tile)
        let gy: u32 = Metal.threadgroups_for(rows, threads_per_group: tile)
        ObjC.dispatch_2d(enc, gx: gx as u64, gy: gy as u64, tx: tile as u64, ty: tile as u64)
        ObjC.void0(enc, "endEncoding"); ObjC.void0(cmd, "commit"); ObjC.void0(cmd, "waitUntilCompleted")

        let ptr_out: u64 = ObjC.msg0(buf_out, "contents")
        let first: u32 = ObjC.load_u32(ptr_out, at: 0)
        let last: u32 = ObjC.load_u32(ptr_out, at: total - 1)
        let li: u32 = (total - 1) as u32
        ObjC.void0(buf_a, "release"); ObjC.void0(buf_b, "release"); ObjC.void0(buf_out, "release")
        ObjC.void0(pipeline, "release"); ObjC.void0(queue, "release")
        first == 3 && last == ((li +% 3) +% (li *% 5))
    }

    /// Dispatches a real Apple Silicon Metal GPU compute shader (`vec_add_u32`) over `count` elements
    /// in zero-copy `storageModeShared` Unified Memory directly from pure `al` via `objc_msgSend` (zero Swift!).
    /// Returns `true` when GPU output matches exact expected results at both endpoints.
    pub fun run_vec_add_u32(count: usize, threads_per_group: u32) -> bool
    spec {
        requires count >= 1 && count <= 16_777_216
        requires threads_per_group >= 1 && threads_per_group <= 1024
    } {
        let device: u64 = ObjC.metal_device()
        if device == 0 { return false }
        let queue: u64 = ObjC.msg0(device, "newCommandQueue")
        let pipeline: u64 = Metal.compile_vec_add_pipeline(device: device)
        if pipeline == 0 {
            ObjC.void0(queue, "release")
            return false
        }

        let aligned: usize = Metal.align_page(count * 4)
        // storageModeShared = 0 (Apple Silicon zero-copy Unified Memory!)
        let buf_a: u64 = ObjC.msg2(device, "newBufferWithLength:options:", aligned as u64, 0)
        let buf_b: u64 = ObjC.msg2(device, "newBufferWithLength:options:", aligned as u64, 0)
        let buf_out: u64 = ObjC.msg2(device, "newBufferWithLength:options:", aligned as u64, 0)
        let ptr_a: u64 = ObjC.msg0(buf_a, "contents")
        let ptr_b: u64 = ObjC.msg0(buf_b, "contents")
        for i in 0..count {
            ObjC.store_u32(ptr_a, at: i, i as u32)
            ObjC.store_u32(ptr_b, at: i, ((i as u32) *% 2 +% 1))
        }

        let cmd: u64 = ObjC.msg0(queue, "commandBuffer")
        let enc: u64 = ObjC.msg0(cmd, "computeCommandEncoder")
        ObjC.void1(enc, "setComputePipelineState:", pipeline)
        ObjC.void3(enc, "setBuffer:offset:atIndex:", buf_a, 0, 0)
        ObjC.void3(enc, "setBuffer:offset:atIndex:", buf_b, 0, 1)
        ObjC.void3(enc, "setBuffer:offset:atIndex:", buf_out, 0, 2)
        ObjC.set_bytes_u32(enc, count as u32, at: 3)
        let groups: u32 = Metal.threadgroups_for(count as u32, threads_per_group: threads_per_group)
        ObjC.dispatch_1d(enc, groups: groups as u64, threads: threads_per_group as u64)
        ObjC.void0(enc, "endEncoding")
        ObjC.void0(cmd, "commit")
        ObjC.void0(cmd, "waitUntilCompleted")

        let ptr_out: u64 = ObjC.msg0(buf_out, "contents")
        let first: u32 = ObjC.load_u32(ptr_out, at: 0)
        let last: u32 = ObjC.load_u32(ptr_out, at: count - 1)
        let last_i: u32 = (count - 1) as u32
        let expected_last: u32 = last_i +% (last_i *% 2 +% 1)
        ObjC.void0(buf_a, "release"); ObjC.void0(buf_b, "release"); ObjC.void0(buf_out, "release")
        ObjC.void0(pipeline, "release"); ObjC.void0(queue, "release")
        first == 1 && last == expected_last
    }
}

/// Deterministic headless CPU compute fallback (`CpuReferenceDevice: ComputeDevice`) for CI tests.
pub struct CpuReferenceDevice: ComputeDevice {
    var dispatches: u32

    pub fun is_gpu() -> bool { false }
    pub fun page_size() -> usize { 128 }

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
    test "Metal 16 KiB page alignment and threadgroup geometry" for count in [32, 1000, 1_048_576] {
        Metal.is_gpu()
            && Metal.align_page(1) == 16384
            && Metal.align_page(16384) == 16384
            && Metal.threadgroups_for(count as u32, threads_per_group: 256) >= 1
            && (Metal.optimal_threadgroup(count as u32) & 31) == 0
    }

    test "CpuReferenceDevice conforms to ComputeDevice for deterministic headless CI tests" {
        var dev: CpuReferenceDevice = CpuReferenceDevice.create()
        let d1: u32 = dev.record_dispatch()
        !CpuReferenceDevice.is_gpu()
            && CpuReferenceDevice.align_page(1) == 128
            && d1 == 1
            && dev.dispatches == 1
    }

    serialized test "Pure-al Metal dispatches 1,048,576-element vec_add_u32 on Apple Silicon Unified Memory via objc_msgSend" {
        Metal.run_vec_add_u32(count: 1_048_576, threads_per_group: 256)
    }

    serialized test "Pure-al Metal dispatches 2D tiled 128x128 mat_add_2d on Apple Silicon Unified Memory via ObjC.dispatch_2d" {
        Metal.run_tiled_mat_add_u32(rows: 128, cols: 128, tile: 16)
    }
}
