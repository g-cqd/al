/// Apple Silicon M1/M2 GoFetch DMP-Safe Tagged-Half Secret Storage (`std/crypto/dmp_slot.al`).
///
/// ```al
/// var backing = Span<u64>(stack: 2)
/// DmpSecretSlot.storeWord(0xDEAD_BEEF_CAFE_BABE, &backing, at: 0)
/// expect(DmpSecretSlot.isCanonicalVaFree(backing, wordCount: 1))
/// expect(DmpSecretSlot.loadWord(from: backing, at: 0) == 0xDEAD_BEEF_CAFE_BABE)
/// DmpSecretSlot.wipe(&backing)
/// ```
///
/// Closes `AL-SEC-01`:
/// Stores every 64-bit secret word as two non-canonical 64-bit tagged slots
/// (`0x5555_0000_0000_0000 | lo32` and `0x5555_0000_0000_0000 | hi32`) so `0/128` bits in L1D
/// can ever form a canonical ARM64 EL0 virtual address (`0x0000_xxxx_xxxx_xxxx`) that the M1/M2
/// Data Memory-Dependent Prefetcher (DMP / GoFetch) could speculatively dereference.
proven mod al.std.crypto.dmp_slot

use al.std.crypto.constant_time

/// Non-canonical `0x5555` tagged-half secret storage defeating Apple Silicon M1/M2 GoFetch DMP (`AL-SEC-01`).
pub struct DmpSecretSlot: Sendable {
    /// Non-canonical high-16-bit tag (`0x5555_0000_0000_0000`) guaranteed outside ARM64 EL0/EL1 VA space.
    pub static let nonCanonicalTag: u64 = 0x5555_0000_0000_0000

    /// Encodes a 64-bit secret `word` into two non-canonical tagged-half slots `backing[slotIdx * 2 .. +2]`.
    pub static fun storeWord(_ word: u64, into backing: inout Span<u64>, at slotIdx: usize)
    spec {
        effects constant_time, no_alloc, no_recursion
        requires slotIdx * 2 + 1 < backing.count
    } {
        let lo: u64 = DmpSecretSlot.nonCanonicalTag | (word & 0xFFFF_FFFF)
        let hi: u64 = DmpSecretSlot.nonCanonicalTag | ((word >> 32) & 0xFFFF_FFFF)
        backing[slotIdx *% 2] = lo
        backing[slotIdx *% 2 +% 1] = hi
    }

    /// Reassembles the original 64-bit secret word from two tagged-half slots in registers.
    pub static fun loadWord(from backing: Span<u64>, at slotIdx: usize) -> u64
    spec {
        effects constant_time, no_alloc, no_recursion
        requires slotIdx * 2 + 1 < backing.count
    } {
        let lo: u64 = backing[slotIdx *% 2] & 0xFFFF_FFFF
        let hi: u64 = backing[slotIdx *% 2 +% 1] & 0xFFFF_FFFF
        lo | (hi << 32)
    }

    /// Returns `true` iff every raw 64-bit word in `backing[0..count)` carries the non-canonical `0x5555` top tag
    /// (audit predicate proving 0 canonical EL0 pointers exist anywhere in the L1D backing buffer).
    pub static fun isCanonicalVaFree(_ backing: Span<u64>, wordCount: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires wordCount <= backing.count
    } {
        for i in 0..wordCount {
            if (backing[i] >> 48) != 0x5555 {
                return false
            }
        }
        true
    }

    /// Scrubs all tagged secret slots with volatile `ConstantTime.wipe`.
    pub static fun wipe(backing: inout Span<u64>)
    spec { effects constant_time, no_alloc, no_recursion } {
        ConstantTime.wipe(&backing)
    }
}

suite "std.crypto.dmp_slot — M1/M2 GoFetch DMP 0x5555 Tagged-Half Secret Storage (AL-SEC-01)" {
    test "masks canonical EL0 pointer bit-patterns in L1D and round-trips 64-bit secrets losslessly" {
        var backing = Span<u64>(stack: 8)
        // Store 4 adversarial canonical macOS ARM64 EL0 virtual addresses as secret words.
        let va0: u64 = 0x0000_0001_6FD8_4020
        let va1: u64 = 0x0000_6000_03A1_8F00
        let va2: u64 = 0xFFFF_FFFF_FFFF_FFFF
        let va3: u64 = 0x0000_0000_0000_0000
        DmpSecretSlot.storeWord(va0, into: &backing, at: 0)
        DmpSecretSlot.storeWord(va1, into: &backing, at: 1)
        DmpSecretSlot.storeWord(va2, into: &backing, at: 2)
        DmpSecretSlot.storeWord(va3, into: &backing, at: 3)
        expect(DmpSecretSlot.isCanonicalVaFree(backing, wordCount: 8))
        expect(DmpSecretSlot.loadWord(from: backing, at: 0) == va0)
        expect(DmpSecretSlot.loadWord(from: backing, at: 1) == va1)
        expect(DmpSecretSlot.loadWord(from: backing, at: 2) == va2)
        expect(DmpSecretSlot.loadWord(from: backing, at: 3) == va3)
        DmpSecretSlot.wipe(&backing)
        expect(backing[0] == 0 && backing[7] == 0)
    }
}
