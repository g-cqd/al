/// O(1) 50 ms quantized `DeadlineWheel` & 87.5% hysteresis `AdmissionGate` (`AemiHTTP` SOTA parity, 100% `proven`).
///
/// Single flat `wheel: Span<u32>` (`len >= 1_024`):
/// - `wheel[0..256)`: head slot index per 50 ms bucket (`0xFFFF_FFFF` = empty)
/// - `wheel[256 + slot*3 + 0..3)`: `[prev, next, bucket]` intrusive doubly-linked node per slot.
proven mod al.std.http.server.deadline_wheel

/// O(1) intrusive 256-bucket timing wheel (50 ms quantized ticks, 0 heap allocs, `proven`).
pub struct DeadlineWheel {
    pub fun none() -> u32 spec { ensures result == 0xFFFF_FFFF } { 0xFFFF_FFFF }
    pub fun tick_ns() -> u64 spec { ensures result == 50_000_000 } { 50_000_000 }

    /// Initializes all 256 bucket heads and `slots` link triples in `wheel[0..1024)` to `none()`.
    pub fun init(mut wheel: Span<u32>, slots: usize)
    spec {
        effects no_alloc, no_recursion
        requires wheel.count >= 1_024 && slots <= 256
    } {
        let nil: u32 = DeadlineWheel.none()
        for b in 0..256 { wheel[b] = nil }
        for s in 0..slots {
            let o: usize = 256 +% (s *% 3)
            wheel[o] = nil; wheel[o + 1] = nil; wheel[o + 2] = nil
        }
    }

    /// Maps a monotonic timestamp in nanoseconds to its quantized 50 ms bucket (`0..255`).
    pub fun bucket_for(_ deadline_ns: u64) -> usize
    spec { effects no_alloc, no_recursion; ensures result < 256 } {
        ((deadline_ns / 50_000_000) & 255) as usize
    }

    /// O(1) unlinks `slot` from whichever bucket it is currently armed in (no-op if disarmed).
    pub fun disarm(mut wheel: Span<u32>, slot: usize)
    spec {
        effects no_alloc, no_recursion
        requires wheel.count >= 1_024 && slot < 256
    } {
        let nil: u32 = DeadlineWheel.none()
        let o: usize = 256 +% (slot *% 3)
        let bk: u32 = wheel[o + 2]
        if bk >= 256 { return }
        let prev: u32 = wheel[o]
        let next: u32 = wheel[o + 1]
        if prev < 256 {
            wheel[256 +% ((prev as usize) *% 3) +% 1] = next
        } else {
            wheel[bk as usize] = next
        }
        if next < 256 {
            wheel[256 +% ((next as usize) *% 3)] = prev
        }
        wheel[o] = nil; wheel[o + 1] = nil; wheel[o + 2] = nil
    }

    /// O(1) arms or re-arms `slot` into the 50 ms bucket for `deadline_ns`.
    pub fun arm(mut wheel: Span<u32>, slot: usize, deadline_ns: u64)
    spec {
        effects no_alloc, no_recursion
        requires wheel.count >= 1_024 && slot < 256
    } {
        let bk: usize = DeadlineWheel.bucket_for(deadline_ns)
        let o: usize = 256 +% (slot *% 3)
        if wheel[o + 2] == (bk as u32) { return }
        DeadlineWheel.disarm(mut wheel, slot: slot)
        let old_head: u32 = wheel[bk]
        wheel[o] = DeadlineWheel.none()
        wheel[o + 1] = old_head
        wheel[o + 2] = bk as u32
        if old_head < 256 {
            wheel[256 +% ((old_head as usize) *% 3)] = slot as u32
        }
        wheel[bk] = slot as u32
    }
}

/// 87.5% hysteresis admission gate (`AemiHTTP` `ConnectionAdmission` parity, `proven`).
pub struct AdmissionGate {
    pub fun init(mut gate: Span<u64>, cap: usize)
    spec {
        effects no_alloc, no_recursion
        requires gate.count >= 4 && cap >= 1 && cap <= 256
        ensures  gate[0] == 0 && gate[1] == (cap as u64) && gate[3] == 0
    } {
        gate[0] = 0; gate[1] = cap as u64; gate[2] = (((cap as u64) *% 7) / 8); gate[3] = 0
    }

    pub fun on_admit(mut gate: Span<u64>) -> bool
    spec { effects no_alloc, no_recursion; requires gate.count >= 4 } {
        gate[0] = gate[0] +% 1
        if gate[3] == 0 && gate[0] >= gate[1] { gate[3] = 1; return true }
        false
    }

    pub fun on_release(mut gate: Span<u64>) -> bool
    spec { effects no_alloc, no_recursion; requires gate.count >= 4 } {
        if gate[0] > 0 { gate[0] = gate[0] -% 1 }
        if gate[3] != 0 && gate[0] <= gate[2] { gate[3] = 0; return true }
        false
    }
}

test "DeadlineWheel arms/disarms O(1) cohorts & AdmissionGate enforces 87.5% hysteresis watermark" {
    var wheel: Span<u32> = StackBuf.alloc_u32(1_024)
    DeadlineWheel.init(mut wheel, slots: 8)
    let bk: usize = DeadlineWheel.bucket_for(1_000_000_000)
    DeadlineWheel.arm(mut wheel, slot: 2, deadline_ns: 1_000_000_000)
    DeadlineWheel.arm(mut wheel, slot: 5, deadline_ns: 1_020_000_000)
    let armed_ok: bool = wheel[bk] == 5 && wheel[256 + 15 + 1] == 2 && wheel[256 + 6] == 5
    DeadlineWheel.disarm(mut wheel, slot: 5)
    let disarmed_ok: bool = wheel[bk] == 2 && wheel[256 + 6] == DeadlineWheel.none()

    var gate: Span<u64> = StackBuf.alloc_u64(4)
    AdmissionGate.init(mut gate, cap: 8)
    var sat_edge: u32 = 0
    for _ in 0..8 { if AdmissionGate.on_admit(mut gate) { sat_edge = sat_edge +% 1 } }
    let resume_at_7: bool = AdmissionGate.on_release(mut gate)
    let no_double: bool = !AdmissionGate.on_release(mut gate)
    armed_ok && disarmed_ok && sat_edge == 1 && resume_at_7 && no_double
}
