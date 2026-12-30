/// Shared SwissTable layout, alignment, control-byte, SIMD group matching, and OS-CSPRNG seed helpers for `Dictionary<K, V>`.
///
/// ```al
/// expect(SwissLayout.align16(17) == 32)
/// expect(SwissLayout.computeBucketCount(20) == 32)
/// expect((SwissLayout.h2Tag(0x1234_5678_9ABC_DEF0) & 0x80) == 0)
/// ```
proven mod al.std.collections.swiss_layout

use al.std.crypto.csprng
use al.std.crypto.siphash
use al.std.intrinsics.simd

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

    /// Reference scalar 16-byte SwissTable control-byte tag matcher (returns 16-bit match mask).
    private static fun matchTagGroupScalar(_ ctrl: Span<u8>, at offset: usize, tag: u8) -> u32
    spec {
        effects no_alloc, no_recursion
        requires offset <= 1_000_000_000 && offset + 16 <= ctrl.count && ctrl.count <= 1_000_000_000
        ensures result <= 0xFFFF
    } {
        var mask: u32 = 0
        var i: usize = 0
        while i < 16 limit 16 {
            if ctrl[offset +% i] == tag {
                mask = mask | (1 << (i as u32))
            }
            i +%= 1
        }
        mask & 0xFFFF
    }

    /// Single-proxy multi-ISA 16-byte SwissTable tag matcher (`NEON` `CMEQ.16B` + bitmask).
    pub @target(neon) static fun matchTagGroup(_ ctrl: Span<u8>, at offset: usize, tag: u8) -> u32
    spec {
        effects no_alloc, no_recursion
        requires offset <= 1_000_000_000 && offset + 16 <= ctrl.count && ctrl.count <= 1_000_000_000
        ensures result <= 0xFFFF
    } {
        Simd16<u8>.load(ctrl, at: offset).eqMask(Simd16<u8>.splat(tag)).movemask() & 0xFFFF
    }

    /// Single-proxy multi-ISA 16-byte SwissTable tag matcher (`AVX2` `VPCMPEQB` + `VPMOVMSKB`).
    pub @target(avx2) static fun matchTagGroup(_ ctrl: Span<u8>, at offset: usize, tag: u8) -> u32
    spec {
        effects no_alloc, no_recursion
        requires offset <= 1_000_000_000 && offset + 16 <= ctrl.count && ctrl.count <= 1_000_000_000
        ensures result <= 0xFFFF
    } {
        Simd16<u8>.load(ctrl, at: offset).eqMask(Simd16<u8>.splat(tag)).movemask() & 0xFFFF
    }

    /// Single-proxy multi-ISA 16-byte SwissTable tag matcher (`WASM SIMD` `i8x16.eq` + `i8x16.bitmask`).
    pub @target(wasm_simd) static fun matchTagGroup(_ ctrl: Span<u8>, at offset: usize, tag: u8) -> u32
    spec {
        effects no_alloc, no_recursion
        requires offset <= 1_000_000_000 && offset + 16 <= ctrl.count && ctrl.count <= 1_000_000_000
        ensures result <= 0xFFFF
    } {
        Simd16<u8>.load(ctrl, at: offset).eqMask(Simd16<u8>.splat(tag)).movemask() & 0xFFFF
    }

    /// Portable scalar fallback for `matchTagGroup`.
    pub @target(scalar) static fun matchTagGroup(_ ctrl: Span<u8>, at offset: usize, tag: u8) -> u32
    spec {
        effects no_alloc, no_recursion
        requires offset <= 1_000_000_000 && offset + 16 <= ctrl.count && ctrl.count <= 1_000_000_000
        ensures result <= 0xFFFF
    } {
        SwissLayout.matchTagGroupScalar(ctrl, at: offset, tag: tag)
    }

    /// Reference scalar 16-byte SwissTable empty/deleted matcher (MSB == 1: `0x80` EMPTY or `0xFE` DELETED).
    private static fun matchAvailableGroupScalar(_ ctrl: Span<u8>, at offset: usize) -> u32
    spec {
        effects no_alloc, no_recursion
        requires offset <= 1_000_000_000 && offset + 16 <= ctrl.count && ctrl.count <= 1_000_000_000
        ensures result <= 0xFFFF
    } {
        var mask: u32 = 0
        var i: usize = 0
        while i < 16 limit 16 {
            if (ctrl[offset +% i] & 0x80) != 0 {
                mask = mask | (1 << (i as u32))
            }
            i +%= 1
        }
        mask & 0xFFFF
    }

    /// Single-proxy multi-ISA 16-byte SwissTable available-slot matcher (`NEON` `movemask`).
    pub @target(neon) static fun matchAvailableGroup(_ ctrl: Span<u8>, at offset: usize) -> u32
    spec {
        effects no_alloc, no_recursion
        requires offset <= 1_000_000_000 && offset + 16 <= ctrl.count && ctrl.count <= 1_000_000_000
        ensures result <= 0xFFFF
    } {
        Simd16<u8>.load(ctrl, at: offset).movemask() & 0xFFFF
    }

    /// Single-proxy multi-ISA 16-byte SwissTable available-slot matcher (`AVX2` `VPMOVMSKB`).
    pub @target(avx2) static fun matchAvailableGroup(_ ctrl: Span<u8>, at offset: usize) -> u32
    spec {
        effects no_alloc, no_recursion
        requires offset <= 1_000_000_000 && offset + 16 <= ctrl.count && ctrl.count <= 1_000_000_000
        ensures result <= 0xFFFF
    } {
        Simd16<u8>.load(ctrl, at: offset).movemask() & 0xFFFF
    }

    /// Single-proxy multi-ISA 16-byte SwissTable available-slot matcher (`WASM SIMD` `i8x16.bitmask`).
    pub @target(wasm_simd) static fun matchAvailableGroup(_ ctrl: Span<u8>, at offset: usize) -> u32
    spec {
        effects no_alloc, no_recursion
        requires offset <= 1_000_000_000 && offset + 16 <= ctrl.count && ctrl.count <= 1_000_000_000
        ensures result <= 0xFFFF
    } {
        Simd16<u8>.load(ctrl, at: offset).movemask() & 0xFFFF
    }

    /// Portable scalar fallback for `matchAvailableGroup`.
    pub @target(scalar) static fun matchAvailableGroup(_ ctrl: Span<u8>, at offset: usize) -> u32
    spec {
        effects no_alloc, no_recursion
        requires offset <= 1_000_000_000 && offset + 16 <= ctrl.count && ctrl.count <= 1_000_000_000
        ensures result <= 0xFFFF
    } {
        SwissLayout.matchAvailableGroupScalar(ctrl, at: offset)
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

    test "matchTagGroup & matchAvailableGroup match scalar oracle across aligned, unaligned & edge control bytes" {
        var ctrl = Span<u8>(stack: 35)
        for i in 0..35 {
            ctrl[i] = ((i *% 13 +% 5) & 0x7F) as u8
        }
        ctrl[0] = 0x80
        ctrl[3] = 0x42
        ctrl[7] = 0xFE
        ctrl[15] = 0x42
        ctrl[16] = 0x00
        ctrl[17] = 0x7F
        ctrl[19] = 0xFF
        ctrl[22] = 0x42
        ctrl[34] = 0x80

        // Test aligned (0, 16) and unaligned (1, 3, 7, 19) offsets against scalar reference
        let offsets: Span<usize> = [0, 1, 3, 7, 16, 19]
        let tags: Span<u8> = [0x00, 0x42, 0x7F, 0x80, 0xFE, 0xFF, 0x55]
        for oi in 0..offsets.count {
            let off: usize = offsets[oi]
            let availSimd: u32 = SwissLayout.matchAvailableGroup(ctrl, at: off)
            let availRef: u32 = SwissLayout.matchAvailableGroupScalar(ctrl, at: off)
            expect(availSimd == availRef)
            for ti in 0..tags.count {
                let tag: u8 = tags[ti]
                expect(SwissLayout.matchTagGroup(ctrl, at: off, tag: tag) == SwissLayout.matchTagGroupScalar(ctrl, at: off, tag: tag))
            }
        }
        expect(SwissLayout.matchTagGroup(ctrl, at: 0, tag: 0x42) == ((1 << 3) | (1 << 15)))
        expect(SwissLayout.matchAvailableGroup(ctrl, at: 0) == ((1 << 0) | (1 << 7)))
    }
}
