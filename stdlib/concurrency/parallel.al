/// Data-parallel work partitioning, cache-line alignment (`64B`), and bounded worker scaling (`Parallel`).
mod al.std.concurrency.parallel

/// Apple Silicon cache-line-aligned parallel work partitioning (`Parallel`)
/// and bounded lock-free ring math (`RingBuffer`).
pub struct Parallel {
    /// Apple Silicon (M1–M4) L1/L2 cache-line size is 128 bytes.
    pub fun cacheline_bytes() -> usize
    spec { ensures result == 128 } { 128 }

    /// Rounds `size` up to the next 128-byte Apple Silicon cache-line boundary.
    pub fun align_cacheline(_ size: usize) -> usize
    spec {
        requires size <= 0xFFFFFF00
        ensures  result >= size
        ensures  (result & 127) == 0
    } {
        (size + 127) & (~127)
    }

    /// Clamps requested worker thread count into `[1, max_workers]`.
    pub fun clamp_workers(_ requested: usize, max_workers: usize) -> usize
    spec {
        requires max_workers >= 1
        ensures  result >= 1 && result <= max_workers
    } {
        requested < 1 ? 1 : (requested > max_workers ? max_workers : requested)
    }

    /// Computes the 128-byte cache-line-aligned disjoint chunk stride across `workers` threads.
    pub fun chunk_stride(_ total_len: usize, workers: usize) -> usize
    spec {
        requires workers >= 1 && workers <= 256
        requires total_len <= 0x7FFFFF00
        ensures  (result & 127) == 0
    } {
        let raw: usize = total_len == 0 ? 0 : ((total_len - 1) / workers) + 1
        Parallel.align_cacheline(raw)
    }

    /// Computes the start index for `worker_id` given `stride` and `total_len`.
    pub fun chunk_start(_ worker_id: usize, stride: usize, total_len: usize) -> usize
    spec {
        requires worker_id <= 256
        requires stride <= 0x00FFFFFF
        ensures  result <= total_len
    } {
        let pos: usize = worker_id * stride
        pos < total_len ? pos : total_len
    }

    /// Computes the exclusive end index (`start <= result <= total_len`).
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
}

/// Lock-free bounded SPSC/MPMC ring buffer cursor arithmetic.
pub struct RingBuffer {
    var head: usize
    var tail: usize

    /// Maps a monotonic cursor into `[0, cap)` for a power-of-two capacity `cap`.
    pub fun slot(_ cursor: usize, cap: usize) -> usize
    spec {
        requires cap > 0 && (cap & (cap - 1)) == 0
        ensures  result < cap
    } {
        cursor & (cap - 1)
    }

    /// Computes queued item count (`tail - head`).
    pub fun len(_ head: usize, tail: usize) -> usize
    spec {
        requires tail >= head
        ensures  result == tail - head
    } {
        tail - head
    }
}

suite "Parallel & RingBuffer" {
    test "Parallel 128-byte alignment and disjoint chunk bounds" for w in [1, 4, 8] {
        let stride: usize = Parallel.chunk_stride(4096, workers: w as usize)
        let s: usize = Parallel.chunk_start(0, stride: stride, total_len: 4096)
        let e: usize = Parallel.chunk_end(s, stride: stride, total_len: 4096)
        Parallel.cacheline_bytes() == 128
            && Parallel.clamp_workers(w as usize, max_workers: 4) <= 4
            && (stride & 127) == 0
            && s <= e
            && e <= 4096
    }

    test "RingBuffer power-of-two slot wraps inside capacity" {
        RingBuffer.slot(1029, cap: 1024) == 5 && RingBuffer.count(10, tail: 16) == 6
    }
}
