/// Formally verified hardware-accelerated dense bit sets (`BitSet256` & `BitSetOps`, `proven`).
///
/// Uses `Bits.popcount64` (ARM64 `cnt` / x86 `popcnt`) and `Bits.trailingZeros64` (`rbit+clz` / `tzcnt`)
/// for single-cycle set cardinality, `firstSetBit`/`nextSetBit` iteration, and word-parallel set algebra.
///
/// ```al
/// var s = BitSet256()
/// s.insert(5)
/// s.insert(130)
/// expect(s.count == 2 && s.contains(5) && s.nextSetBit(from: 6) == 130)
/// ```
proven mod al.std.collections.bitset

use al.std.core.ops
use al.std.core.protocols
use al.std.text.string
use al.std.text.text_stream

/// Fixed 256-bit (`4 × u64`) zero-allocation value bit set (`proven`, `no_alloc`, `no_recursion`).
/// Conforms to `SetAlgebra`, `Equatable`, `Hashable`, `TextOutputStreamable`, and `Sendable`.
pub struct BitSet256: SetAlgebra, Equatable, Hashable, TextOutputStreamable, Sendable {
    type Element = usize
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

    private fun wordAt(_ idx: usize) -> u64 spec { effects no_alloc, no_recursion; requires idx < 4 } {
        if idx == 0 { return self.w0 }
        if idx == 1 { return self.w1 }
        idx == 2 ? self.w2 : self.w3
    }
    private mutating fun setWord(_ idx: usize, _ val: u64) spec { effects no_alloc, no_recursion; requires idx < 4 } {
        if idx == 0 { self.w0 = val } else if idx == 1 { self.w1 = val } else if idx == 2 { self.w2 = val } else { self.w3 = val }
    }

    /// Inserts bit `bit` (`0 <= bit < 256`).
    pub mutating fun insert(_ bit: usize)
    spec {
        effects no_alloc, no_recursion
        requires bit < 256
    } {
        let wi: usize = bit >> 6
        let mask: u64 = 1 << ((bit & 63) as u64)
        let curWord: u64 = self.wordAt(wi)
        self.setWord(wi, curWord | mask)
    }

    /// Removes bit `bit` (`0 <= bit < 256`).
    pub mutating fun remove(_ bit: usize)
    spec {
        effects no_alloc, no_recursion
        requires bit < 256
    } {
        let wi: usize = bit >> 6
        let mask: u64 = 1 << ((bit & 63) as u64)
        let curWord: u64 = self.wordAt(wi)
        self.setWord(wi, curWord & (0xFFFF_FFFF_FFFF_FFFF ^ mask))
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

    /// Exact number of set bits (`0..=256`) using 4 hardware `popcount64` instructions.
    pub var count: usize {
        (Bits.popcount64(self.w0) +% Bits.popcount64(self.w1) +% Bits.popcount64(self.w2) +% Bits.popcount64(self.w3)) as usize
    }

    /// `true` iff zero bits are set.
    pub var isEmpty: bool { (self.w0 | self.w1 | self.w2 | self.w3) == 0 }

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

    /// `true` iff exactly one bit is set across all 4 words.
    pub var isSingleton: bool { self.count == 1 }

    /// Returns bitwise union `self | other` (`SetAlgebra`).
    pub fun union(_ other: BitSet256) -> BitSet256
    spec { effects no_alloc, no_recursion } {
        BitSet256(w0: self.w0 | other.w0, w1: self.w1 | other.w1, w2: self.w2 | other.w2, w3: self.w3 | other.w3)
    }

    /// Returns bitwise intersection `self & other` (`SetAlgebra`).
    pub fun intersection(_ other: BitSet256) -> BitSet256
    spec { effects no_alloc, no_recursion } {
        BitSet256(w0: self.w0 & other.w0, w1: self.w1 & other.w1, w2: self.w2 & other.w2, w3: self.w3 & other.w3)
    }

    /// Returns bitwise difference `self & ~other` (`SetAlgebra`).
    pub fun subtracting(_ other: BitSet256) -> BitSet256
    spec { effects no_alloc, no_recursion } {
        let all: u64 = 0xFFFF_FFFF_FFFF_FFFF
        BitSet256(
            w0: self.w0 & (all ^ other.w0),
            w1: self.w1 & (all ^ other.w1),
            w2: self.w2 & (all ^ other.w2),
            w3: self.w3 & (all ^ other.w3)
        )
    }

    /// Returns bitwise symmetric difference `self ^ other` (`SetAlgebra`).
    pub fun symmetricDifference(_ other: BitSet256) -> BitSet256
    spec { effects no_alloc, no_recursion } {
        BitSet256(w0: self.w0 ^ other.w0, w1: self.w1 ^ other.w1, w2: self.w2 ^ other.w2, w3: self.w3 ^ other.w3)
    }

    /// Returns `true` iff every bit in `self` is also set in `other` (`SetAlgebra`).
    pub fun isSubset(of other: BitSet256) -> bool
    spec { effects no_alloc, no_recursion } {
        let all: u64 = 0xFFFF_FFFF_FFFF_FFFF
        ((self.w0 & (all ^ other.w0)) | (self.w1 & (all ^ other.w1)) | (self.w2 & (all ^ other.w2)) | (self.w3 & (all ^ other.w3))) == 0
    }

    /// Returns `true` iff `self` is a proper subset of `other` (`self ⊂ other`).
    pub fun isStrictSubset(of other: BitSet256) -> bool
    spec { effects no_alloc, no_recursion } { self.isSubset(of: other) && self != other }

    /// Returns `true` iff every bit in `other` is also set in `self` (`self ⊇ other`).
    pub fun isSuperset(of other: BitSet256) -> bool
    spec { effects no_alloc, no_recursion } { other.isSubset(of: self) }

    /// Returns `true` iff `self` is a proper superset of `other` (`self ⊃ other`).
    pub fun isStrictSuperset(of other: BitSet256) -> bool
    spec { effects no_alloc, no_recursion } { other.isSubset(of: self) && self != other }

    /// Returns `true` iff `self` and `other` share zero set bits (`(self & other) == 0`).
    pub fun isDisjointWith(_ other: BitSet256) -> bool
    spec { effects no_alloc, no_recursion } {
        ((self.w0 & other.w0) | (self.w1 & other.w1) | (self.w2 & other.w2) | (self.w3 & other.w3)) == 0
    }

    /// Returns `true` iff `self` and `other` share at least one set bit (`(self & other) != 0`).
    pub fun containsAny(_ other: BitSet256) -> bool
    spec { effects no_alloc, no_recursion } {
        ((self.w0 & other.w0) | (self.w1 & other.w1) | (self.w2 & other.w2) | (self.w3 & other.w3)) != 0
    }

    /// Computes `self |= other` in place (`SetAlgebra`).
    pub mutating fun formUnion(_ other: BitSet256)
    spec { effects no_alloc, no_recursion } {
        self.w0 |= other.w0
        self.w1 |= other.w1
        self.w2 |= other.w2
        self.w3 |= other.w3
    }

    /// Computes `self &= other` in place (`SetAlgebra`).
    pub mutating fun formIntersection(_ other: BitSet256)
    spec { effects no_alloc, no_recursion } {
        self.w0 &= other.w0
        self.w1 &= other.w1
        self.w2 &= other.w2
        self.w3 &= other.w3
    }

    /// Computes `self ^= other` in place (`SetAlgebra`).
    pub mutating fun formSymmetricDifference(_ other: BitSet256)
    spec { effects no_alloc, no_recursion } {
        self.w0 ^= other.w0
        self.w1 ^= other.w1
        self.w2 ^= other.w2
        self.w3 ^= other.w3
    }

    /// Computes `self &= ~other` in place (`SetAlgebra`).
    pub mutating fun subtract(_ other: BitSet256)
    spec { effects no_alloc, no_recursion } {
        let all: u64 = 0xFFFF_FFFF_FFFF_FFFF
        self.w0 &= all ^ other.w0
        self.w1 &= all ^ other.w1
        self.w2 &= all ^ other.w2
        self.w3 &= all ^ other.w3
    }

    /// Pops and returns the lowest set bit index (`0..255`) using hardware `cttz` + BLSR (`w & (w - 1)`), or `256` if empty.
    pub mutating fun popFirst() -> usize
    spec {
        effects no_alloc, no_recursion
        ensures result <= 256
    } {
        if self.w0 != 0 {
            let b = Bits.trailingZeros64(self.w0) as usize
            self.w0 &= self.w0 -% 1
            return b
        }
        if self.w1 != 0 {
            let b: usize = 64 +% (Bits.trailingZeros64(self.w1) as usize)
            self.w1 &= self.w1 -% 1
            return b
        }
        if self.w2 != 0 {
            let b: usize = 128 +% (Bits.trailingZeros64(self.w2) as usize)
            self.w2 &= self.w2 -% 1
            return b
        }
        if self.w3 != 0 {
            let b: usize = 192 +% (Bits.trailingZeros64(self.w3) as usize)
            self.w3 &= self.w3 -% 1
            return b
        }
        256
    }

    /// Returns the lowest set bit index (`0..255`), or `nil` when empty.
    pub fun firstSetBit() -> usize?
    spec { effects no_alloc, no_recursion } {
        let b: usize = self.nextSetBit(from: 0)
        b < 256 ? b : nil
    }

    /// `TextOutputStreamable`: streams set bit indices as `"{0, 3, 7}"` (`"{}"` when empty; `0` allocs on `TextSpanSink`).
    pub fun write(to out: inout some TextOutputStream) -> bool {
        if !TextStreamFmt.writeByte(to: &out, '{') { return false }
        var cur: usize = self.nextSetBit(from: 0)
        var first = true
        for _step in 0..256 {
            if cur >= 256 { break }
            if !first && !TextStreamFmt.writeText(to: &out, b", ") { return false }
            if !TextStreamFmt.writeU64(to: &out, cur as u64) { return false }
            first = false
            cur = self.nextSetBit(from: cur +% 1)
        }
        TextStreamFmt.writeByte(to: &out, '}')
    }

    /// Formats set bit indices as an owned `String` (e.g. `"{0, 3, 7}"`).
    pub fun toString() -> String {
        var s = String(capacity: 32)
        _ = self.write(to: &s)
        s
    }

    /// 100% branchless CT-6 constant-time membership check across all 4 words; returns `1` if `bit` is set, else `0`.
    pub fun ctContains(_ bit: usize) -> u64
    spec {
        effects no_alloc, no_recursion
        requires bit < 256
        ensures result <= 1
    } {
        let wi = (bit >> 6) as u64
        let shift = (bit & 63) as u64
        let m0: u64 = 0 -% ((wi == 0) ? 1 : 0)
        let m1: u64 = 0 -% ((wi == 1) ? 1 : 0)
        let m2: u64 = 0 -% ((wi == 2) ? 1 : 0)
        let m3: u64 = 0 -% ((wi == 3) ? 1 : 0)
        let word: u64 = (self.w0 & m0) | (self.w1 & m1) | (self.w2 & m2) | (self.w3 & m3)
        (word >> shift) & 1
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
    expect(a.isEmpty && a.count == 0)
    a.insert(0)
    a.insert(63)
    a.insert(64)
    a.insert(199)
    a.insert(255)
    b.insert(64)
    b.insert(128)
    b.insert(255)
    expect(a.count == 5 && a.contains(0) && a.contains(199) && !a.contains(128))
    expect(a.nextSetBit(from: 0) == 0 && a.nextSetBit(from: 1) == 63 && a.nextSetBit(from: 65) == 199 && a.nextSetBit(from: 200) == 255)
    let inter: BitSet256 = a.intersection(b)
    let uni: BitSet256 = a.union(b)
    let diff: BitSet256 = a.subtracting(b)
    expect(inter.count == 2 && inter.contains(64) && inter.contains(255))
    expect(uni.count == 6 && inter.isSubset(of: a) && inter.isSubset(of: b) && !a.isSubset(of: b))
    expect(diff.count == 3 && diff.contains(0) && diff.contains(199))
    a.remove(63)
    expect(a.count == 4 && !a.contains(63))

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

test "BitSet256 SetAlgebra lattice laws, popFirst(), ctContains() & 0-call POD Equatable/Hashable" {
    var a = BitSet256()
    var b = BitSet256()
    var c = BitSet256()
    a.insert(3)
    a.insert(70)
    a.insert(200)
    b.insert(70)
    b.insert(140)
    b.insert(250)
    c.insert(3)
    c.insert(250)

    // Boolean lattice laws: commutativity, associativity, absorption, symmetric difference, De Morgan
    expect(a.union(b) == b.union(a) && a.intersection(b) == b.intersection(a))
    expect(a.union(b).union(c) == a.union(b.union(c)))
    expect(a.intersection(b).intersection(c) == a.intersection(b.intersection(c)))
    expect(a.union(a.intersection(b)) == a && a.intersection(a.union(b)) == a)
    let sym: BitSet256 = a.symmetricDifference(b)
    expect(sym == a.union(b).subtracting(a.intersection(b)))
    let u: BitSet256 = a.union(b).union(c)
    expect(u.subtracting(a.union(b)) == u.subtracting(a).intersection(u.subtracting(b)))

    // Lattice predicates & singleton check
    let inter: BitSet256 = a.intersection(b)
    expect(inter.isSingleton && inter.isStrictSubset(of: a) && a.isStrictSuperset(of: inter))
    expect(a.isSubset(of: a) && !a.isStrictSubset(of: a) && a.isSuperset(of: a) && !a.isStrictSuperset(of: a))
    expect(a.containsAny(b) && !a.isDisjointWith(b) && sym.isDisjointWith(inter))

    // In-place SetAlgebra mutations
    var m: BitSet256 = a
    m.formUnion(b)
    expect(m == a.union(b))
    m.formIntersection(a)
    expect(m == a)
    m.formSymmetricDifference(b)
    expect(m == sym)
    m.subtract(a)
    expect(m == b.subtracting(a))

    // Hardware popFirst() & CT-6 ctContains()
    expect(a.ctContains(3) == 1 && a.ctContains(70) == 1 && a.ctContains(200) == 1 && a.ctContains(140) == 0 && a.ctContains(255) == 0)
    var p: BitSet256 = a
    expect(p.popFirst() == 3 && p.popFirst() == 70 && p.popFirst() == 200 && p.popFirst() == 256 && p.isEmpty)

    // Synthesized Hashable consistency
    var h1 = Hasher(k0: 1, k1: 2)
    var h2 = Hasher(k0: 1, k1: 2)
    sym.hash(into: &h1)
    a.union(b).subtracting(a.intersection(b)).hash(into: &h2)
    expect(h1.finalize() == h2.finalize())
}
