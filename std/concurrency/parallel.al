/// Data-parallel work partitioning, cache-line alignment (`64B`), and bounded worker scaling (`Parallel`).
///
/// ```al
/// expect(Parallel.cachelineBytes() == 128)
/// expect(Parallel.alignCacheline(65) == 128)
/// expect(Parallel.clampWorkers(16, maximumWorkers: 8) == 8)
/// ```
proven mod al.std.concurrency.parallel

/// Apple Silicon cache-line-aligned parallel work partitioning (`Parallel`)
/// and bounded lock-free ring math (`RingBuffer`).
pub struct Parallel: Sendable {
    /// Apple Silicon (M1–M4) L1/L2 cache-line size is 128 bytes.
    pub static fun cachelineBytes() -> usize
    spec { ensures result == 128 } { 128 }

    /// Rounds `size` up to the next 128-byte Apple Silicon cache-line boundary.
    pub static fun alignCacheline(_ size: usize) -> usize
    spec {
        requires size <= 0xFFFFFF00
        ensures result >= size
        ensures (result & 127) == 0
    } {
        (size + 127) & (~127)
    }

    /// Clamps requested worker thread count into `[1, max_workers]`.
    pub static fun clampWorkers(_ requested: usize, maximumWorkers: usize) -> usize
    spec {
        requires maximumWorkers >= 1
        ensures result >= 1 && result <= maximumWorkers
    } {
        requested < 1 ? 1 : (requested > maximumWorkers ? maximumWorkers : requested)
    }

    /// Computes the 128-byte cache-line-aligned disjoint chunk stride across `workers` threads.
    pub static fun chunkStride(_ totalLength: usize, workers: usize) -> usize
    spec {
        requires workers >= 1 && workers <= 256
        requires totalLength <= 0x7FFFFF00
        ensures (result & 127) == 0
    } {
        let raw: usize = totalLength == 0 ? 0 : ((totalLength - 1) / workers) + 1
        Parallel.alignCacheline(raw)
    }

    /// Computes the start index for `worker_id` given `stride` and `total_len`.
    pub static fun chunkStart(_ workerIdentifier: usize, stride: usize, totalLength: usize) -> usize
    spec {
        requires workerIdentifier <= 256
        requires stride <= 0x00FFFFFF
        ensures result <= totalLength
    } {
        let pos: usize = workerIdentifier * stride
        pos < totalLength ? pos : totalLength
    }

    /// Computes the exclusive end index (`start <= result <= total_len`).
    pub static fun chunkEnd(_ start: usize, stride: usize, totalLength: usize) -> usize
    spec {
        requires start <= totalLength
        requires stride <= 0x7FFFFFFF
        requires totalLength <= 0x7FFFFFFF
        ensures result >= start && result <= totalLength
    } {
        let rem: usize = totalLength - start
        stride < rem ? (start + stride) : totalLength
    }
}

/// Lock-free bounded SPSC/MPMC ring buffer cursor arithmetic.
pub struct RingBuffer {
    var head: usize
    var tail: usize

    /// Maps a monotonic cursor into `[0, cap)` for a power-of-two capacity `cap`.
    pub static fun slot(_ cursor: usize, cap: usize) -> usize
    spec {
        requires cap > 0 && (cap & (cap - 1)) == 0
        ensures result < cap
    } {
        cursor & (cap - 1)
    }

    /// Computes queued item count (`tail - head`).
    pub static fun count(_ head: usize, tail: usize) -> usize
    spec {
        requires tail >= head
        ensures result == tail - head
    } {
        tail - head
    }
}

suite "Parallel & RingBuffer" {
    test "Parallel 128-byte alignment and disjoint chunk bounds" for w in [1, 4, 8] {
        let stride: usize = Parallel.chunkStride(4096, workers: w as usize)
        let s: usize = Parallel.chunkStart(0, stride: stride, totalLength: 4096)
        let e: usize = Parallel.chunkEnd(s, stride: stride, totalLength: 4096)
        expect(Parallel.cachelineBytes() == 128)
        expect(Parallel.clampWorkers(w as usize, maximumWorkers: 4) <= 4)
        expect((stride & 127) == 0)
        expect(s <= e)
        expect(e <= 4096)
    }

    test "RingBuffer power-of-two slot wraps inside capacity" {
        expect(RingBuffer.slot(1029, cap: 1024) == 5)
        expect(RingBuffer.count(10, tail: 16) == 6)
    }
}
