/// SOTA `al` SwissTable SIMD 128-bit Fingerprint Set (`al.std.formal.fingerprint_set`).
///
/// Mirrors `AemiFormal.FormalKernels.FingerprintSet` (Roadmap 0012 + 0037) in 100% `safe` `al`:
/// - **16-way SIMD control-tag probing** via `Simd16<u8>.load` + `eq_mask` + `movemask` + `Bits.trailingZeros32`
///   (compiles directly to ARM64 NEON `CMEQ.16B` + bitmask / x86-64 `PCMPEQB` + `PMOVMSKB`)
/// - **Mirrored 16-byte control tail** (`ctrl.count == capacity + 16`) eliminating wrap-around branches on group loads
/// - **Cache-interleaved 128-bit slots** (`slots[idx << 1] = lo`, `slots[(idx << 1) | 1] = hi`, 16 bytes per slot)
/// - **Quadratic triangular group probing** (`jump += 16`, `group = (group + jump) & mask`) visiting every slot mod `2^k`
///
/// ```al
/// expect(FingerprintSet.nextPowerOfTwo(1000) == 1024)
/// expect((FingerprintSet.controlTag(0xAB) & 0x80) == 0x80)
/// ```
proven mod al.std.formal.fingerprint_set

use al.std.formal.verdict

/// 128-bit state fingerprint value (`lo`, `hi`).
pub struct Fingerprint128: Sendable {
    /// Lower 64 bits (used for bucket group selection).
    pub let lo: u64
    /// Upper 64 bits (low byte seeds the non-zero SwissTable `h2` control tag).
    pub let hi: u64
}

/// SwissTable SIMD 128-bit open-addressed fingerprint set operations over flat caller/arena spans.
///
/// Layout for power-of-two `cap >= 16`:
/// - `ctrl`: `cap + 16` bytes (`0x00` = empty, `0x80 | (h2 & 0x7F)` = occupied, tail `cap..cap+16` mirrors `0..16`)
/// - `slots`: `cap * 2` `u64` words (`slots[idx << 1] = lo`, `slots[(idx << 1) | 1] = hi`)
pub struct FingerprintSet {
    /// Computes the non-zero SwissTable `h2` control tag (`0x80 | (lowByte & 0x7F)`).
    pub static fun controlTag(_ lowByte: u8) -> u8
    spec {
        ensures result >= 128 && result != 0
        effects no_alloc, no_recursion
    } {
        (lowByte & 0x7F) | 0x80
    }

    /// Rounds `n` up to the smallest power of two `>= 16`.
    pub static fun nextPowerOfTwo(_ n: usize) -> usize
    spec {
        ensures result >= 16
        effects no_alloc, no_recursion
    } {
        var power: usize = 16
        for _step in 0..48 {
            if power >= n || power >= 0x4000_0000_0000 {
                break
            }
            power <<= 1
        }
        power < 16 ? 16 : power
    }

    /// Probes for `(lo, hi)` inside `(ctrl, slots)` of power-of-two capacity `cap >= 16`.
    /// Returns `(idx << 1) | 1` when found at `idx`, `(emptyIdx << 1)` when absent,
    /// or `(cap << 1)` when full or invalid (fail-closed, never aliases slot `0`).
    pub static fun probe(
        _ ctrl: Span<u8>,
        _ slots: Span<u64>,
        cap: usize,
        lo: u64,
        hi: u64
    ) -> usize {
        if cap < 16 || (cap & (cap -% 1)) != 0 || ctrl.count < cap +% 16 || slots.count < (cap << 1) {
            return cap << 1
        }
        let mask: usize = cap -% 1
        let tag: u8 = FingerprintSet.controlTag((hi & 0xFF) as u8)
        let tagVec = Simd16<u8>.splat(tag)
        let emptyVec = Simd16<u8>.splat(0)
        var groupStart: usize = (lo as usize) & mask
        var jump: usize = 0
        let maxGroups: usize = cap >> 3
        for _g in 0..maxGroups {
            let group = Simd16<u8>.load(ctrl, at: groupStart)
            var matches: u32 = group.eq_mask(tagVec).movemask()
            for _m in 0..16 {
                if matches == 0 {
                    break
                }
                let lane = Bits.trailingZeros32(matches) as usize
                let idx: usize = (groupStart +% lane) & mask
                let sOff: usize = idx << 1
                if slots[sOff] == lo && slots[sOff | 1] == hi {
                    return (idx << 1) | 1
                }
                matches = matches & (matches -% 1)
            }
            let empties: u32 = group.eq_mask(emptyVec).movemask()
            if empties != 0 {
                let lane = Bits.trailingZeros32(empties) as usize
                let idx: usize = (groupStart +% lane) & mask
                return idx << 1
            }
            jump +%= 16
            groupStart = (groupStart +% jump) & mask
        }
        cap << 1
    }

    /// Returns `true` iff `(lo, hi)` is already stored in `(ctrl, slots)`.
    pub static fun contains(
        _ ctrl: Span<u8>,
        _ slots: Span<u64>,
        cap: usize,
        lo: u64,
        hi: u64
    ) -> bool {
        (FingerprintSet.probe(ctrl, slots, cap: cap, lo: lo, hi: hi) & 1) != 0
    }

    /// Inserts `(lo, hi)` returning a 3-state [[InsertStatus]] (`inserted`, `duplicate`, or `full`).
    pub static fun insertStatus(
        ctrl: inout Span<u8>,
        slots: inout Span<u64>,
        cap: usize,
        lo: u64,
        hi: u64
    ) -> InsertStatus {
        if cap < 16 || (cap & (cap -% 1)) != 0 || ctrl.count < cap +% 16 || slots.count < (cap << 1) {
            return InsertStatus.full
        }
        let outcome: usize = FingerprintSet.probe(ctrl, slots, cap: cap, lo: lo, hi: hi)
        if (outcome & 1) != 0 {
            return InsertStatus.duplicate
        }
        let idx: usize = outcome >> 1
        if idx >= cap {
            return InsertStatus.full
        }
        let tag: u8 = FingerprintSet.controlTag((hi & 0xFF) as u8)
        ctrl[idx] = tag
        if idx < 16 {
            ctrl[cap +% idx] = tag
        }
        let sOff: usize = idx << 1
        slots[sOff] = lo
        slots[sOff | 1] = hi
        InsertStatus.inserted
    }

    /// Inserts `(lo, hi)` into `(ctrl, slots)` if absent; returns `true` iff newly inserted (`false` if duplicate or full).
    pub static fun insert(
        ctrl: inout Span<u8>,
        slots: inout Span<u64>,
        cap: usize,
        lo: u64,
        hi: u64
    ) -> bool {
        let st: InsertStatus = FingerprintSet.insertStatus(&ctrl, &slots, cap: cap, lo: lo, hi: hi)
        st == InsertStatus.inserted
    }
}

suite "std.formal.fingerprint_set — SwissTable Simd16 128-bit FingerprintSet" {
    test "inserts, deduplicates, and probes 2048 128-bit state fingerprints via Simd16" {
        let cap: usize = FingerprintSet.nextPowerOfTwo(4096)
        var ctrl = Span<u8>(capacity: cap +% 16)
        var slots = Span<u64>(capacity: cap << 1)
        var uniqueCount: usize = 0
        for i in 0..2048 {
            let k: u64 = (i as u64) +% 1
            let lo: u64 = k *% 0x9E37_79B9_7F4A_7C15
            let hi: u64 = (k ^ (k >> 17)) *% 0xBF58_476D_1CE4_E5B9
            if FingerprintSet.insert(&ctrl, &slots, cap: cap, lo: lo, hi: hi) {
                uniqueCount +%= 1
            }
            require(!FingerprintSet.insert(&ctrl, &slots, cap: cap, lo: lo, hi: hi))
        }
        var foundAll = true
        for i in 0..2048 {
            let k: u64 = (i as u64) +% 1
            let lo: u64 = k *% 0x9E37_79B9_7F4A_7C15
            let hi: u64 = (k ^ (k >> 17)) *% 0xBF58_476D_1CE4_E5B9
            if !FingerprintSet.contains(ctrl, slots, cap: cap, lo: lo, hi: hi) {
                foundAll = false
            }
        }
        let missing: bool = FingerprintSet.contains(ctrl, slots, cap: cap, lo: 0xDEAD_BEEF, hi: 0xCAFE_BABE)
        expect(uniqueCount == 2048)
        expect(foundAll)
        expect(!missing)
    }
}
