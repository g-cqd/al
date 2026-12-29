/// O(1) 50 ms quantized `DeadlineWheel` & 87.5% hysteresis `AdmissionGate` (`AemiHTTP` SOTA parity, 100% `proven`).
///
/// Single flat `wheel: Span<u32>` (`count >= 49_408` = 256 + 3 * 16_384 slots):
/// - `wheel[0..256)`: head slot index per 50 ms bucket (`0xFFFF_FFFF` = empty)
/// - `wheel[256 + slot*3 + 0..3)`: `[prev, next, bucket]` intrusive doubly-linked node per slot.
///
/// ```al
/// var gate = Span<u64>(stack: 4)
/// AdmissionGate.initialize(&gate, capacity: 8)
/// expect(DeadlineWheel.bucketFor(100_000_000) == 2 && gate[0] == 0)
/// ```
proven mod al.std.http.server.deadline_wheel

use al.std.core.ops
use al.std.text.string
use al.std.text.text_stream

/// Immutable diagnostic snapshot of an 87.5% hysteresis `AdmissionGate` (`Equatable`, `TextOutputStreamable`, `Sendable`).
pub struct AdmissionStats: Equatable, TextOutputStreamable, Sendable {
    pub let active: u64
    pub let capacity: u64
    pub let lowWatermark: u64
    pub let saturated: bool

    /// `TextOutputStreamable`: writes `"AdmissionGate(active=<a>/<c>, watermark=<w>, saturated=<bool>)"` (`no_alloc`).
    pub fun write(to stream: inout some TextOutputStream) -> bool
    spec { effects no_alloc, no_recursion } {
        let okHead: bool = TextStreamFmt.writeText(to: &stream, b"AdmissionGate(active=")
            && TextStreamFmt.writeU64(to: &stream, self.active)
            && TextStreamFmt.writeByte(to: &stream, '/')
            && TextStreamFmt.writeU64(to: &stream, self.capacity)
        okHead
            && TextStreamFmt.writeText(to: &stream, b", watermark=")
            && TextStreamFmt.writeU64(to: &stream, self.lowWatermark)
            && TextStreamFmt.writeText(to: &stream, self.saturated ? b", saturated=true)" : b", saturated=false)")
    }

    /// Formats admission gate occupancy into an owned `String` (`0` leaks).
    pub fun toString() -> String {
        var s = String(capacity: 72)
        _ = self.write(to: &s)
        s
    }
}

/// O(1) intrusive 256-bucket timing wheel (50 ms quantized ticks, 0 heap allocs, `proven`).
pub struct DeadlineWheel: Sendable {
    /// Sentinel empty-link index (`0xFFFF_FFFF`).
    pub static let none: u32 = 0xFFFF_FFFF
    /// Duration of one timing-wheel tick (`50_000_000` ns = 50 ms).
    pub static let tickNanoseconds: u64 = 50_000_000

    /// Initializes all 256 bucket heads and `slots` link triples in `wheel[0..49_408)` to `none()`.
    pub static fun initialize(wheel: inout Span<u32>, slots: usize)
    spec {
        effects no_alloc, no_recursion
        requires wheel.count >= 49_408 && slots <= 16_384
    } {
        let empty: u32 = DeadlineWheel.none
        for b in 0..256 {
            wheel[b] = empty
        }
        for s in 0..slots {
            let o: usize = 256 +% (s *% 3)
            wheel[o] = empty
            wheel[o + 1] = empty
            wheel[o + 2] = empty
        }
    }

    /// Maps a monotonic timestamp in nanoseconds to its quantized 50 ms bucket (`0..255`).
    pub static fun bucketFor(_ deadlineNanoseconds: u64) -> usize
    spec {
        effects no_alloc, no_recursion
        ensures result < 256
    } {
        ((deadlineNanoseconds / 50_000_000) & 255) as usize
    }

    /// O(1) unlinks `slot` from whichever bucket it is currently armed in (no-op if disarmed).
    pub static fun disarm(wheel: inout Span<u32>, slot: usize)
    spec {
        effects no_alloc, no_recursion
        requires wheel.count >= 49_408 && slot < 16_384
    } {
        let empty: u32 = DeadlineWheel.none
        let o: usize = 256 +% (slot *% 3)
        let bucket: u32 = wheel[o + 2]
        if bucket >= 256 {
            return
        }
        let prev: u32 = wheel[o]
        let next: u32 = wheel[o + 1]
        if prev < 16_384 {
            wheel[256 +% ((prev as usize) *% 3) +% 1] = next
        } else {
            wheel[bucket as usize] = next
        }
        if next < 16_384 {
            wheel[256 +% ((next as usize) *% 3)] = prev
        }
        wheel[o] = empty
        wheel[o + 1] = empty
        wheel[o + 2] = empty
    }

    /// O(1) arms or re-arms `slot` into the 50 ms bucket for `deadline_ns`.
    pub static fun arm(wheel: inout Span<u32>, slot: usize, deadlineNanoseconds: u64)
    spec {
        effects no_alloc, no_recursion
        requires wheel.count >= 49_408 && slot < 16_384
    } {
        let bucket: usize = DeadlineWheel.bucketFor(deadlineNanoseconds)
        let o: usize = 256 +% (slot *% 3)
        if wheel[o + 2] == (bucket as u32) {
            return
        }
        DeadlineWheel.disarm(&wheel, slot: slot)
        let oldHead: u32 = wheel[bucket]
        wheel[o] = DeadlineWheel.none
        wheel[o + 1] = oldHead
        wheel[o + 2] = bucket as u32
        if oldHead < 16_384 {
            wheel[256 +% ((oldHead as usize) *% 3)] = slot as u32
        }
        wheel[bucket] = slot as u32
    }

    /// Streams `"DeadlineWheel(bucket=<b>, tickMs=50)"` for `deadlineNanoseconds` directly into `stream` (`no_alloc`).
    pub static fun writeBucket(to stream: inout some TextOutputStream, _ deadlineNanoseconds: u64) -> bool
    spec { effects no_alloc, no_recursion } {
        TextStreamFmt.writeText(to: &stream, b"DeadlineWheel(bucket=")
            && TextStreamFmt.writeU64(to: &stream, DeadlineWheel.bucketFor(deadlineNanoseconds) as u64)
            && TextStreamFmt.writeText(to: &stream, b", tickMs=50)")
    }
}

/// 87.5% hysteresis admission gate (`AemiHTTP` `ConnectionAdmission` parity, `proven`).
pub struct AdmissionGate: Sendable {
    /// Initializes `gate[0..4)` (`[active, capacity, lowWatermark = 7/8 capacity, saturated]`).
    pub static fun initialize(gate: inout Span<u64>, capacity: usize)
    spec {
        effects no_alloc, no_recursion
        requires gate.count >= 4 && capacity >= 1 && capacity <= 16_384
        ensures gate[0] == 0 && gate[1] == (capacity as u64) && gate[3] == 0
    } {
        gate[0] = 0
        gate[1] = capacity as u64
        gate[2] = (((capacity as u64) *% 7) / 8)
        gate[3] = 0
    }

    /// Increments active count; returns `true` on the transition into saturation (disable ingress accept).
    pub static fun onAdmit(gate: inout Span<u64>) -> bool
    spec {
        effects no_alloc, no_recursion
        requires gate.count >= 4
    } {
        gate[0] +%= 1
        if gate[3] == 0 && gate[0] >= gate[1] {
            gate[3] = 1
            return true
        }
        false
    }

    /// Decrements active count; returns `true` when draining below the 87.5% low watermark (re-enable accept).
    pub static fun onRelease(gate: inout Span<u64>) -> bool
    spec {
        effects no_alloc, no_recursion
        requires gate.count >= 4
    } {
        if gate[0] > 0 {
            gate[0] -%= 1
        }
        if gate[3] != 0 && gate[0] <= gate[2] {
            gate[3] = 0
            return true
        }
        false
    }

    /// Captures an `AdmissionStats` snapshot from `gate[0..4)` (`no_alloc`).
    pub static fun snapshot(_ gate: Span<u64>) -> AdmissionStats
    spec { effects no_alloc, no_recursion; requires gate.count >= 4 } {
        AdmissionStats(active: gate[0], capacity: gate[1], lowWatermark: gate[2], saturated: gate[3] != 0)
    }

    /// Streams `"AdmissionGate(active=<a>/<c>, watermark=<w>, saturated=<bool>)"` directly into `stream` (`no_alloc`).
    pub static fun writeSummary(to stream: inout some TextOutputStream, _ gate: Span<u64>) -> bool
    spec { effects no_alloc, no_recursion; requires gate.count >= 4 } {
        let st: AdmissionStats = AdmissionGate.snapshot(gate)
        st.write(to: &stream)
    }
}

test "DeadlineWheel arms/disarms O(1) cohorts & AdmissionGate enforces 87.5% hysteresis watermark" {
    var wheel = Span<u32>(capacity: 49_408)
    DeadlineWheel.initialize(&wheel, slots: 8)
    let bucket: usize = DeadlineWheel.bucketFor(1_000_000_000)
    DeadlineWheel.arm(&wheel, slot: 2, deadlineNanoseconds: 1_000_000_000)
    DeadlineWheel.arm(&wheel, slot: 5, deadlineNanoseconds: 1_020_000_000)
    let armedValid: bool = wheel[bucket] == 5 && wheel[256 + 15 + 1] == 2 && wheel[256 + 6] == 5
    DeadlineWheel.disarm(&wheel, slot: 5)
    let disarmedValid: bool = wheel[bucket] == 2 && wheel[256 + 6] == DeadlineWheel.none

    var gate = Span<u64>(stack: 4)
    AdmissionGate.initialize(&gate, capacity: 8)
    var saturationEdges: u32 = 0
    for _ in 0..8 {
        if AdmissionGate.onAdmit(&gate) {
            saturationEdges +%= 1
        }
    }
    let resumeAtSeven: bool = AdmissionGate.onRelease(&gate)
    let noDouble: bool = !AdmissionGate.onRelease(&gate)
    expect(armedValid)
    expect(disarmedValid)
    expect(saturationEdges == 1)
    expect(resumeAtSeven)
    expect(noDouble)
}

test "DeadlineWheel re-arms cleanly across buckets & AdmissionGate prevents active underflow" {
    var wheel = Span<u32>(capacity: 49_408)
    DeadlineWheel.initialize(&wheel, slots: 4)
    let b1: usize = DeadlineWheel.bucketFor(50_000_000)
    let b2: usize = DeadlineWheel.bucketFor(150_000_000)
    DeadlineWheel.arm(&wheel, slot: 1, deadlineNanoseconds: 50_000_000)
    expect(wheel[b1] == 1)
    // Re-arm same slot into a different bucket -> old bucket must become empty
    DeadlineWheel.arm(&wheel, slot: 1, deadlineNanoseconds: 150_000_000)
    expect(wheel[b1] == DeadlineWheel.none && wheel[b2] == 1)
    // Idempotent double-disarm
    DeadlineWheel.disarm(&wheel, slot: 1)
    DeadlineWheel.disarm(&wheel, slot: 1)
    expect(wheel[b2] == DeadlineWheel.none)

    var gate = Span<u64>(stack: 4)
    AdmissionGate.initialize(&gate, capacity: 4)
    expect(!AdmissionGate.onRelease(&gate) && gate[0] == 0)
}
