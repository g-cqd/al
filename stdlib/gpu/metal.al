mod al.std.gpu.metal

/// Apple Silicon hardware page & SIMD-group geometry constants.
///
/// Apple Silicon (M1–M4) uses 16 KiB VM pages and 32-lane Metal SIMD-groups
/// sharing Unified Memory directly between CPU NEON and GPU compute pipelines.
pub fun apple_page_size() -> usize   { 16384 }
pub fun metal_simd_width() -> usize  { 32 }
pub fun max_threads_per_group() -> usize { 1024 }

/// Linear handle to a zero-copy Apple Silicon Metal Unified Memory buffer (`storageModeShared`).
pub linear struct MetalBuffer {
    let handle_id: u64
    let byte_len: usize

    pub fun len(self) -> usize { self.byte_len }
}

/// Rounds `byte_len` up to the next 16 KiB Apple Silicon page boundary for zero-copy Metal `newBuffer(bytesNoCopy:)`.
///
/// Verified by FormalSAT across 32-bit portable `usize`: result is always `>= byte_len` and 16 KiB aligned.
pub fun align_page_16k(_ byte_len: usize) -> usize
spec {
    requires byte_len <= 0xFFFF0000
    ensures  result >= byte_len
    ensures  (result & 16383) == 0
} {
    (byte_len + 16383) & (~16383)
}

/// Computes the exact number of Metal threadgroups needed to cover `element_count` items.
///
/// Verified by FormalSAT: for `element_count > 0`, returns at least `1` threadgroup and never overflows.
pub fun threadgroups_for(_ element_count: usize, threads_per_group: usize) -> usize
spec {
    requires threads_per_group > 0 && threads_per_group <= 1024
    requires element_count <= 0xFFFFF000
    ensures  element_count == 0 || result >= 1
} {
    element_count == 0 ? 0 : ((element_count - 1) / threads_per_group) + 1
}

/// Selects a SIMD-group-aligned threadgroup size (`32..=256`) for Apple Silicon GPUs.
///
/// Verified by FormalSAT: always a multiple of 32 (`(result & 31) == 0`) and in `[32, 256]`.
pub fun optimal_threadgroup_size(_ element_count: usize) -> usize
spec {
    ensures result >= 32 && result <= 256
    ensures (result & 31) == 0
} {
    element_count <= 32 ? 32 : (element_count <= 128 ? 128 : 256)
}

test "Apple Silicon 16 KiB page alignment and Metal threadgroup sizing" {
    align_page_16k(0) == 0
        && align_page_16k(1) == 16384
        && align_page_16k(16384) == 16384
        && align_page_16k(16385) == 32768
        && threadgroups_for(1_048_576, threads_per_group: 256) == 4096
        && threadgroups_for(257, threads_per_group: 256) == 2
        && optimal_threadgroup_size(1_048_576) == 256
}
