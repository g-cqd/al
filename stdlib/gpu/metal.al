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
}
