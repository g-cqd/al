mod al.std.concurrency.parallel

/// Apple Silicon (M1–M4) L1/L2 cache-line size is 128 bytes (2x x86-64's 64 bytes).
/// Padding producer/consumer cursors and parallel chunk boundaries to 128 bytes eliminates
/// cross-core false sharing completely.
pub fun apple_cacheline_bytes() -> usize { 128 }

/// Rounds `size` up to the next 128-byte Apple Silicon cache-line boundary.
///
/// Verified by FormalSAT across 32-bit portable `usize`: result >= size and 128-byte aligned.
pub fun align_cacheline_128(_ size: usize) -> usize
spec {
    requires size <= 0xFFFFFF00
    ensures  result >= size
    ensures  (result & 127) == 0
} {
    (size + 127) & (~127)
}

/// Computes a safe bounded worker thread count in `[1, max_workers]`.
///
/// Verified by FormalSAT: always >= 1 and <= max_workers.
pub fun clamp_workers(_ requested: usize, max_workers: usize) -> usize
spec {
    requires max_workers >= 1
    ensures  result >= 1 && result <= max_workers
} {
    requested < 1 ? 1 : (requested > max_workers ? max_workers : requested)
}

/// Computes the disjoint chunk size for splitting `total_len` across `workers` threads,
/// aligned to 128-byte Apple Silicon cache lines (eliminating false sharing on `mut Span` writes).
pub fun parallel_chunk_stride(_ total_len: usize, workers: usize) -> usize
spec {
    requires workers >= 1 && workers <= 256
    requires total_len <= 0x7FFFFF00
    ensures  (result & 127) == 0
} {
    let raw: usize = total_len == 0 ? 0 : ((total_len - 1) / workers) + 1
    align_cacheline_128(raw)
}

/// Computes the exclusive start index for worker `worker_id` given `stride` and `total_len`.
///
/// Verified by FormalSAT: always `<= total_len`.
pub fun chunk_start(_ worker_id: usize, stride: usize, total_len: usize) -> usize
spec {
    requires worker_id <= 256
    requires stride <= 0x00FFFFFF
    ensures  result <= total_len
} {
    let pos: usize = worker_id * stride
    pos < total_len ? pos : total_len
}

/// Computes the exclusive end index for worker `worker_id` given `start`, `stride`, and `total_len`.
///
/// Verified by FormalSAT: guarantees `start <= result <= total_len` (zero out-of-bounds, zero overlap!).
pub fun chunk_end(_ start: usize, stride: usize, total_len: usize) -> usize
spec {
    requires start <= total_len
    requires stride <= 0x7FFFFFFF
    requires total_len <= 0x7FFFFFFF
    ensures  result >= start && result <= total_len
} {
    let rem: usize = total_len - start
    stride < rem ? (start + stride) : total_len
}

/// Maps a monotonic lock-free ring cursor into `[0, cap)` for a power-of-two ring capacity `cap`.
///
/// Verified by FormalSAT: when `cap > 0 && (cap & (cap - 1)) == 0`, `(cursor & (cap - 1)) < cap`.
pub fun ring_slot(_ cursor: usize, cap: usize) -> usize
spec {
    requires cap > 0 && (cap & (cap - 1)) == 0
    ensures  result < cap
} {
    cursor & (cap - 1)
}

/// Computes the number of items currently queued in a bounded SPSC/MPMC ring buffer.
pub fun ring_len(_ head: usize, tail: usize) -> usize
spec {
    requires tail >= head
    ensures  result == tail - head
} {
    tail - head
}

test "128-byte cache-line alignment and disjoint parallel chunks" {
    align_cacheline_128(1) == 128
        && align_cacheline_128(128) == 128
        && align_cacheline_128(129) == 256
        && clamp_workers(0, max_workers: 8) == 1
        && clamp_workers(16, max_workers: 8) == 8
        && parallel_chunk_stride(1024, workers: 4) == 256
        && chunk_start(1, stride: 256, total_len: 1024) == 256
        && chunk_end(256, stride: 256, total_len: 1024) == 512
        && ring_slot(1029, cap: 1024) == 5
}
