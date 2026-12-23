/// Formally verified hardware-accelerated dense bit sets (`BitSet256` & `BitSetOps`, `proven`).
///
/// Uses `Bits.popcount64` (ARM64 `cnt` / x86 `popcnt`) and `Bits.trailingZeros64` (`rbit+clz` / `tzcnt`)
/// for single-cycle set cardinality, `firstSetBit`/`nextSetBit` iteration, and word-parallel set algebra.
///
/// ```al
/// var s = BitSet256()
/// s.insert(5)
/// s.insert(130)
/// expect(s.count() == 2 && s.contains(5) && s.nextSetBit(from: 6) == 130)
/// ```
proven mod al.std.collections.bitset

use al.std.core.ops

/// Fixed 256-bit (`4 × u64`) zero-allocation value bit set (`proven`, `no_alloc`, `no_recursion`).
pub struct BitSet256: Sendable {
    var w0: u64
    var w1: u64
    var w2: u64
    var w3: u64

    /// Creates an empty 256-bit set (`0` bits set).
    pub init()
    spec {
        effects no_alloc, no_recursion
        ensures result.w0 == 0 && result.w1 == 0 && result.w2 == 0 && result.w3 == 0
    } {
        BitSet256(w0: 0, w1: 0, w2: 0, w3: 0)
    }

    private fun wordAt(_ idx: usize) -> u64
    spec {
        effects no_alloc, no_recursion
        requires idx < 4
    } {
        if idx == 0 {
            return self.w0
        }
        if idx == 1 {
            return self.w1
        }
        idx == 2 ? self.w2 : self.w3
    }

    private mutating fun setWord(_ idx: usize, _ val: u64)
    spec {
        effects no_alloc, no_recursion
        requires idx < 4
    } {
        if idx == 0 {
            self.w0 = val
        }
        else if idx == 1 {
            self.w1 = val
        }
        else if idx == 2 {
            self.w2 = val
        }
        else {
            self.w3 = val
        }
    }

    /// Inserts bit `bit` (`0 <= bit < 256`).
    pub mutating fun insert(_ bit: usize)
    spec {
        effects no_alloc, no_recursion
        requires bit < 256
    } {
        let wi: usize = bit >> 6
        let mask: u64 = 1 << ((bit & 63) as u64)
        self.setWord(wi, self.wordAt(wi) | mask)
    }

    /// Removes bit `bit` (`0 <= bit < 256`).
    pub mutating fun remove(_ bit: usize)
    spec {
        effects no_alloc, no_recursion
        requires bit < 256
    } {
        let wi: usize = bit >> 6
        let mask: u64 = 1 << ((bit & 63) as u64)
        self.setWord(wi, self.wordAt(wi) & (0xFFFF_FFFF_FFFF_FFFF ^ mask))
    }

    /// Returns `true` iff bit `bit` is set.
    pub fun contains(_ bit: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires bit < 256
    } {
        let wi: usize = bit >> 6
        let mask: u64 = 1 << ((bit & 63) as u64)
        (self.wordAt(wi) & mask) != 0
    }

    /// Returns exact number of set bits (`0..=256`) using 4 hardware `popcount64` instructions.
    pub fun count() -> usize
    spec {
        effects no_alloc, no_recursion
        ensures result <= 256
    } {
        (Bits.popcount64(self.w0) +% Bits.popcount64(self.w1) +% Bits.popcount64(self.w2) +% Bits.popcount64(self.w3)) as usize
    }

    /// Returns `true` iff zero bits are set.
    pub fun isEmpty() -> bool
    spec { effects no_alloc, no_recursion } {
        (self.w0 | self.w1 | self.w2 | self.w3) == 0
    }

    /// Returns the lowest set bit index `>= start`, or `256` if none exist.
    pub fun nextSetBit(from start: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires start <= 256
        ensures result <= 256
    } {
        if start >= 256 {
            return 256
        }
        var wi: usize = start >> 6
        let firstMask: u64 = 0xFFFF_FFFF_FFFF_FFFF << ((start & 63) as u64)
        var w: u64 = self.wordAt(wi) & firstMask
        for _step in 0..4 {
            if w != 0 {
                return (wi << 6) +% (Bits.trailingZeros64(w) as usize)
            }
            wi = wi +% 1
            if wi >= 4 {
                return 256
            }
            w = self.wordAt(wi)
        }
        256
    }

    /// Returns bitwise union `self | other`.
    pub fun unionWith(_ other: BitSet256) -> BitSet256
    spec { effects no_alloc, no_recursion } {
        BitSet256(w0: self.w0 | other.w0, w1: self.w1 | other.w1, w2: self.w2 | other.w2, w3: self.w3 | other.w3)
    }

    /// Returns bitwise intersection `self & other`.
    pub fun intersectionWith(_ other: BitSet256) -> BitSet256
    spec { effects no_alloc, no_recursion } {
        BitSet256(w0: self.w0 & other.w0, w1: self.w1 & other.w1, w2: self.w2 & other.w2, w3: self.w3 & other.w3)
    }

    /// Returns bitwise difference `self & ~other`.
    pub fun differenceWith(_ other: BitSet256) -> BitSet256
    spec { effects no_alloc, no_recursion } {
        let all: u64 = 0xFFFF_FFFF_FFFF_FFFF
        BitSet256(
            w0: self.w0 & (all ^ other.w0),
            w1: self.w1 & (all ^ other.w1),
            w2: self.w2 & (all ^ other.w2),
            w3: self.w3 & (all ^ other.w3)
        )
    }

    /// Returns `true` iff every bit in `self` is also set in `other`.
    pub fun isSubsetOf(_ other: BitSet256) -> bool
    spec { effects no_alloc, no_recursion } {
        let all: u64 = 0xFFFF_FFFF_FFFF_FFFF
        ((self.w0 & (all ^ other.w0)) | (self.w1 & (all ^ other.w1)) | (self.w2 & (all ^ other.w2)) | (self.w3 & (all ^ other.w3))) == 0
    }
}

/// Arbitrary-width zero-allocation bitset operations over caller-owned `Span<u64>` word arrays (`proven`).
pub struct BitSetOps {
    /// Sets bit `bit` in `words` (`bit / 64 < words.count`).
    pub static fun set(words: inout Span<u64>, _ bit: usize)
    spec {
        effects no_alloc, no_recursion
        requires (bit >> 6) < words.count
    } {
        words[bit >> 6] |= 1 << ((bit & 63) as u64)
    }

    /// Clears bit `bit` in `words`.
    pub static fun clear(words: inout Span<u64>, _ bit: usize)
    spec {
        effects no_alloc, no_recursion
        requires (bit >> 6) < words.count
    } {
        words[bit >> 6] &= 0xFFFF_FFFF_FFFF_FFFF ^ (1 << ((bit & 63) as u64))
    }

    /// Returns `true` iff bit `bit` is set in `words`.
    pub static fun contains(_ words: Span<u64>, _ bit: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires (bit >> 6) < words.count
    } {
        (words[bit >> 6] & (1 << ((bit & 63) as u64))) != 0
    }

    /// Counts total set bits across all `words` using hardware `popcount64`.
    pub static fun count(_ words: Span<u64>) -> usize
    spec {
        effects no_alloc, no_recursion
        requires words.count <= 1_048_576
    } {
        var total: usize = 0
        for i in 0..words.count {
            total +%= Bits.popcount64(words[i]) as usize
        }
        total
    }

    /// Finds the next set bit `>= start` in `words`, or `words.count * 64` if none exist.
    pub static fun nextSetBit(_ words: Span<u64>, from start: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires words.count <= 1_048_576
    } {
        let limitBits: usize = words.count *% 64
        guard start < limitBits else {
            return limitBits
        }
        var wi: usize = start >> 6
        var w: u64 = words[wi] & (0xFFFF_FFFF_FFFF_FFFF << ((start & 63) as u64))
        for _step in 0..words.count {
            if w != 0 {
                return (wi << 6) +% (Bits.trailingZeros64(w) as usize)
            }
            wi +%= 1
            guard wi < words.count else {
                return limitBits
            }
            w = words[wi]
        }
        limitBits
    }

    /// Computes `dst |= src` in-place across `min(dst.count, src.count)` words.
    pub static fun unionInPlace(dst: inout Span<u64>, _ src: Span<u64>)
    spec {
        effects no_alloc, no_recursion
        requires dst.count <= 1_048_576 && src.count <= 1_048_576
    } {
        let n: usize = dst.count < src.count ? dst.count : src.count
        for i in 0..n {
            dst[i] |= src[i]
        }
    }

    /// Computes `dst &= src` in-place across `min(dst.count, src.count)` words.
    pub static fun intersectInPlace(dst: inout Span<u64>, _ src: Span<u64>)
    spec {
        effects no_alloc, no_recursion
        requires dst.count <= 1_048_576 && src.count <= 1_048_576
    } {
        let n: usize = dst.count < src.count ? dst.count : src.count
        for i in 0..n {
            dst[i] &= src[i]
        }
    }
}

test "BitSet256 and BitSetOps perform hardware popcount, nextSetBit iteration and set algebra" {
    var a = BitSet256()
    var b = BitSet256()
    expect(a.isEmpty() && a.count() == 0)
    a.insert(0)
    a.insert(63)
    a.insert(64)
    a.insert(199)
    a.insert(255)
    b.insert(64)
    b.insert(128)
    b.insert(255)
    expect(a.count() == 5 && a.contains(0) && a.contains(199) && !a.contains(128))
    expect(a.nextSetBit(from: 0) == 0 && a.nextSetBit(from: 1) == 63 && a.nextSetBit(from: 65) == 199 && a.nextSetBit(from: 200) == 255)
    let inter: BitSet256 = a.intersectionWith(b)
    let uni: BitSet256 = a.unionWith(b)
    let diff: BitSet256 = a.differenceWith(b)
    expect(inter.count() == 2 && inter.contains(64) && inter.contains(255))
    expect(uni.count() == 6 && inter.isSubsetOf(a) && inter.isSubsetOf(b) && !a.isSubsetOf(b))
    expect(diff.count() == 3 && diff.contains(0) && diff.contains(199))
    a.remove(63)
    expect(a.count() == 4 && !a.contains(63))

    var w1 = Span<u64>(stack: 16)
    var w2 = Span<u64>(stack: 16)
    BitSetOps.set(&w1, 10)
    BitSetOps.set(&w1, 700)
    BitSetOps.set(&w2, 700)
    BitSetOps.set(&w2, 1000)
    expect(BitSetOps.count(w1) == 2 && BitSetOps.nextSetBit(w1, from: 0) == 10 && BitSetOps.nextSetBit(w1, from: 11) == 700)
    BitSetOps.unionInPlace(&w1, w2)
    expect(BitSetOps.count(w1) == 3 && BitSetOps.contains(w1, 1000))
    BitSetOps.intersectInPlace(&w1, w2)
    expect(BitSetOps.count(w1) == 2 && !BitSetOps.contains(w1, 10))
}
