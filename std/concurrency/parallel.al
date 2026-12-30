/// Data-parallel work partitioning, cache-line alignment (`64B`), and bounded worker scaling (`Parallel`).
///
/// ```al
/// expect(Parallel.cachelineBytes() == 128)
/// expect(Parallel.alignCacheline(65) == 128)
/// expect(Parallel.clampWorkers(16, maximumWorkers: 8) == 8)
/// ```
proven mod al.std.concurrency.parallel

use al.std.core.protocols
use al.std.text.string
use al.std.text.text_stream

/// Cache-line-aligned disjoint work partition `[start, end)` assigned to `workerId` (`no_alloc`, `TextOutputStreamable`).
pub struct ChunkRange: Equatable, TextOutputStreamable, Sendable {
    /// Zero-based worker index.
    pub let workerId: usize
    /// Inclusive start element index (`<= end`).
    pub let start: usize
    /// Exclusive end element index.
    pub let end: usize

    /// Number of elements assigned to this worker (`end - start`).
    pub var count: usize spec { effects no_alloc, no_recursion } { self.end >= self.start ? (self.end -% self.start) : 0 }

    /// `true` iff this partition contains zero elements.
    pub var isEmpty: bool spec { effects no_alloc, no_recursion } { self.end <= self.start }

    /// `TextOutputStreamable`: streams `"ChunkRange(worker=<w>, range=<s>..<e>, count=<c>)"` (`0` allocs on `TextSpanSink`).
    pub fun write(to out: inout some TextOutputStream) -> bool
    spec { effects no_alloc, no_recursion } {
        TextStreamFmt.writeText(to: &out, b"ChunkRange(worker=")
            && TextStreamFmt.writeU64(to: &out, self.workerId as u64)
            && TextStreamFmt.writeText(to: &out, b", range=")
            && TextStreamFmt.writeU64(to: &out, self.start as u64)
            && TextStreamFmt.writeText(to: &out, b"..")
            && TextStreamFmt.writeU64(to: &out, self.end as u64)
            && TextStreamFmt.writeText(to: &out, b", count=")
            && TextStreamFmt.writeU64(to: &out, self.count as u64)
            && TextStreamFmt.writeByte(to: &out, ')')
    }

    /// Formats this chunk partition into an owned `String`.
    pub fun toString() -> String { var s = String(capacity: 64)
        _ = self.write(to: &s)
        s }
}

/// Apple Silicon cache-line-aligned parallel work partitioning (`Parallel`).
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

    /// Computes the disjoint cache-line-aligned `ChunkRange` for `workerId` out of `workers` threads.
    pub static fun workerRange(workerId: usize, totalLength: usize, workers: usize) -> ChunkRange
    spec {
        effects no_alloc, no_recursion
        requires workers >= 1 && workers <= 256 && workerId <= 256 && totalLength <= 0x00FF_FF00
    } {
        let stride: usize = Parallel.chunkStride(totalLength, workers: workers)
        let s: usize = Parallel.chunkStart(workerId, stride: stride, totalLength: totalLength)
        let e: usize = Parallel.chunkEnd(s, stride: stride, totalLength: totalLength)
        ChunkRange(workerId: workerId, start: s, end: e)
    }
}

suite "Parallel" {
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
}
