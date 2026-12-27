/// Shared SwissTable layout, alignment, control-byte, and OS-CSPRNG seed helpers for `Dictionary<K, V>`.
///
/// ```al
/// expect(SwissLayout.align16(17) == 32)
/// expect(SwissLayout.computeBucketCount(20) == 32)
/// expect((SwissLayout.h2Tag(0x1234_5678_9ABC_DEF0) & 0x80) == 0)
/// ```
proven mod al.std.collections.swiss_layout

use al.std.crypto.csprng
use al.std.crypto.siphash

/// Layout and seeding utilities for 16-byte SIMD SwissTable hash maps.
pub struct SwissLayout: Sendable {
    /// Overflow-checked allocation size (`count * stride`), returning `0` on overflow or zero stride.
    pub static fun checkedAllocBytes(_ count: usize, stride: u64) -> u64 {
        if stride == 0 || (count as u64) > (0x1FFF_FFFF_FFFF_FFFF / stride) {
            return 0
        }
        (count as u64) * stride
    }

    /// Rounds `offset` up to a 16-byte boundary for natural scalar, struct, and `Simd16` alignment.
    pub static fun align16(_ offset: u64) -> u64 {
        (offset +% 15) & 0xFFFF_FFFF_FFFF_FFF0
    }

    /// Computes a power-of-two bucket count `>= max(16, capacity)` (always a multiple of 16).
    pub static fun computeBucketCount(_ capacity: usize) -> usize
    spec {
        requires capacity <= 16_777_216
        ensures result >= 16 && result <= 33_554_432
    } {
        var bucketCount: usize = 16
        while bucketCount < capacity
        invariant bucketCount >= 16 && bucketCount <= 33_554_432
        limit 24 {
            bucketCount = bucketCount *% 2
        }
        bucketCount
    }

    /// Extracts the 7-bit SwissTable `h2` tag (`0x00..0x7F`; bit 7 is 0 for occupied slots).
    pub static fun h2Tag(_ hash: u64) -> u8 {
        ((hash >> 57) & 0x7F) as u8
    }

    /// Hardware O(1) trailing-zero bit index for a non-zero 16-bit `movemask()` value.
    pub static fun lowestBitIndex(_ mask: u32) -> usize {
        Bits.trailingZeros32(mask) as usize
    }

    /// Writes `tag` at `slot` and mirrors `slot < 16` into `slot + bucketCount` for wrap-free SIMD loads (`effects unsafe`).
    pub static fun setCtrl(_ cp: u64, slot: usize, bucketCount: usize, tag: u8)
    spec { effects unsafe } {
        if cp == 0 {
            return
        }
        var p: *u8 = cp
        p[slot] = tag
        if slot < 16 {
            p[slot +% bucketCount] = tag
        }
    }

    /// Draws 16 bytes of OS CSPRNG entropy into `seedOut`; fails closed (`UnsafeRawBuffer.trap()`) on CSPRNG error
    /// for security-critical hash-DoS-resistant tables (`AL-SEC-14`).
    pub static fun fillRandomSeedStrict(seedOut: inout Span<u8>)
    spec {
        effects io.rng
        requires seedOut.count >= 16
    } {
        do {
            var s16: Span<u8> = seedOut[0..16]
            try CSPRNG.fill(&s16)
        } catch _ {
            unsafe { UnsafeRawBuffer.trap() }
        }
    }

    /// Draws 16 bytes of OS CSPRNG entropy into `seedOut` (falling back to ASLR pointer mix only on OS error).
    pub static fun fillRandomSeed(seedOut: inout Span<u8>, fallbackAddr: u64)
    spec { effects io.rng } {
        var ok = false
        do {
            var s16: Span<u8> = seedOut[0..16]
            try CSPRNG.fill(&s16)
            ok = true
        } catch _ {
            ok = false
        }
        if !ok {
            let f0: u64 = fallbackAddr ^ 0x9e3779b97f4a7c15
            let f1: u64 = (fallbackAddr << 13) ^ (fallbackAddr >> 7) ^ 0xbf58476d1ce4e5b9
            for i in 0..8 {
                seedOut[i] = ((f0 >> ((8 * i) as u64)) & 0xFF) as u8
                seedOut[8 + i] = ((f1 >> ((8 * i) as u64)) & 0xFF) as u8
            }
        }
    }

    /// Loads the first 64-bit half of a 16-byte seed span.
    pub static fun seedLo(_ seed: Span<u8>) -> u64
    spec { requires seed.count >= 16 } {
        SipHash.loadLE64(seed, at: 0)
    }

    /// Loads the second 64-bit half of a 16-byte seed span.
    pub static fun seedHi(_ seed: Span<u8>) -> u64
    spec { requires seed.count >= 16 } {
        SipHash.loadLE64(seed, at: 8)
    }
}

suite "SwissLayout Alignment, Bucketing & H2 Tags" {
    test "checkedAllocBytes, align16, computeBucketCount, h2Tag, and lowestBitIndex satisfy invariants" {
        expect(SwissLayout.checkedAllocBytes(16, stride: 8) == 128)
        expect(SwissLayout.checkedAllocBytes(10, stride: 0) == 0)
        expect(SwissLayout.align16(0) == 0)
        expect(SwissLayout.align16(1) == 16)
        expect(SwissLayout.align16(16) == 16)
        expect(SwissLayout.align16(17) == 32)
        expect(SwissLayout.computeBucketCount(0) == 16)
        expect(SwissLayout.computeBucketCount(17) == 32)
        expect(SwissLayout.computeBucketCount(100) == 128)
        expect(SwissLayout.h2Tag(0xFE00_0000_0000_0000) == 0x7F)
        expect(SwissLayout.lowestBitIndex(0x0010) == 4)
        var seed = Span<u8>(capacity: 16)
        SwissLayout.fillRandomSeed(&seed, fallbackAddr: 0x1234)
        expect(SwissLayout.seedLo(seed) != 0 || SwissLayout.seedHi(seed) != 0)
    }
}
