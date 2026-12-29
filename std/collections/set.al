/// `Simd16<u8>` Single-Allocation SwissTable generic hash set (`Set<T>`).
///
/// Stores ONLY `[ctrl (N+16) | pad | keys]` with ZERO wasted value array — 16-way SIMD probing,
/// `DELETED` (`0xFE`) tombstone reuse, OS-CSPRNG keyed SipHash-1-3 (`Hashable`), and linear RAII cleanup.
///
/// ```al
/// var s = Set<u64>()
/// expect(s.insert(10) && s.insert(20) && !s.insert(10))
/// expect(s.count == 2 && s.contains(20))
/// s.release()
/// ```
proven mod al.std.collections.set

use al.std.collections.swiss_layout
use al.std.core.ops
use al.std.crypto.constant_time
use al.std.text.string
use al.std.text.text_stream

/// Linear `Simd16<u8>` single-allocation SwissTable hash set (`Set<T>`).
pub linear struct Set<T>: Releasable {
    var ctrlPtr: u64
    var keysPtr: u64
    var bucketMask: usize
    var entryCount: usize
    var tombstoneCount: usize
    var seed0: u64
    var seed1: u64
    var hasSeed: bool

    /// Creates an empty `Set<T>` with zero heap allocation.
    pub init()
    spec { ensures result.entryCount == 0 && result.bucketMask == 0 } {
        Set<T>(ctrlPtr: 0, keysPtr: 0, bucketMask: 0, entryCount: 0, tombstoneCount: 0, seed0: 0, seed1: 0, hasSeed: false)
    }

    private static fun hashKey(_ key: T, seed0: u64, seed1: u64) -> u64 {
        var hasher = Hasher(k0: seed0, k1: seed1)
        key.hash(into: &hasher)
        hasher.finalize()
    }

    private static fun allocRawBlock(bucketCount: usize) -> u64 {
        let ctrlBytes: u64 = SwissLayout.align16((bucketCount +% 16) as u64)
        let kBytes: u64 = SwissLayout.checkedAllocBytes(bucketCount, stride: unsafe { UnsafeRawBuffer.stride<T>() })
        if kBytes == 0 || ctrlBytes > 0x3FFF_FFFF_FFFF_FFFF -% kBytes { return 0 }
        let base: u64 = unsafe { UnsafeRawBuffer.alloc(bytes: ctrlBytes +% kBytes) }
        if base == 0 { return 0 }
        let words = (ctrlBytes / 8) as usize
        unsafe {
            var cw: *u64 = base
            for w in 0..words { cw[w] = 0x8080_8080_8080_8080 }
        }
        base
    }

    private mutating fun ensureSeed()
    spec { effects io.rng } {
        if !self.hasSeed {
            var seed = Span<u8>(stack: 16)
            SwissLayout.fillRandomSeedStrict(&seed)
            self.seed0 = SwissLayout.seedLo(seed)
            self.seed1 = SwissLayout.seedHi(seed)
            ConstantTime.wipe(&seed)
            self.hasSeed = true
        }
    }

    private static fun keyOffset(bucketCount: usize) -> u64 { SwissLayout.align16((bucketCount +% 16) as u64) }

    private fun findSlot(_ key: T, h1: u64, h2: u8) -> usize {
        let mask: usize = self.bucketMask
        let needle = Simd16<u8>.splat(h2)
        let emptyVec = Simd16<u8>.splat(0x80)
        var group: usize = (h1 as usize) & mask
        for _step in 0..(mask +% 1) {
            let ctrl: Simd16<u8> = unsafe { UnsafeRawBuffer.loadSIMD16(self.ctrlPtr, at: group as u64) }
            var matchMask: u32 = ctrl.eqMask(needle).movemask()
            while matchMask != 0 limit 16 {
                let bit = Bits.trailingZeros32(matchMask) as usize
                let slot: usize = (group +% bit) & mask
                if unsafe { UnsafeRawBuffer.load<T>(self.keysPtr, at: slot as u64) } == key { return slot }
                matchMask = matchMask & (matchMask -% 1)
            }
            if ctrl.eqMask(emptyVec).movemask() != 0 { return 0xFFFF_FFFF_FFFF_FFFF }
            group = (group +% 16) & mask
        }
        0xFFFF_FFFF_FFFF_FFFF
    }

    private mutating fun rehash(newBucketCount: usize)
    spec { effects io.rng, unsafe } {
        let base: u64 = Set<T>.allocRawBlock(bucketCount: newBucketCount)
        if base == 0 { return }
        let newKeys: u64 = base +% Set<T>.keyOffset(bucketCount: newBucketCount)
        let newMask: usize = newBucketCount -% 1
        let oldCtrl: u64 = self.ctrlPtr
        let oldKeys: u64 = self.keysPtr
        let oldCount: usize = self.bucketMask != 0 ? (self.bucketMask +% 1) : 0
        self.ctrlPtr = base
        self.keysPtr = newKeys
        self.bucketMask = newMask
        self.entryCount = 0
        self.tombstoneCount = 0
        for i in 0..oldCount {
            if (unsafe { (oldCtrl as *u8)[i] } & 0x80) == 0 {
                let _ins: bool = self.insert(unsafe { UnsafeRawBuffer.load<T>(oldKeys, at: i as u64) })
            }
        }
        if oldCtrl != 0 { unsafe { UnsafeRawBuffer.free(oldCtrl) } }
    }

    /// Number of unique elements stored in the set.
    pub var count: usize { self.entryCount }

    /// `true` when the set contains zero elements.
    pub var isEmpty: bool { self.entryCount == 0 }

    /// Returns `true` iff `value` is present in `O(1)` expected time.
    pub fun contains(_ value: T) -> bool {
        if self.entryCount == 0 || self.ctrlPtr == 0 {
            return false
        }
        let h: u64 = Set<T>.hashKey(value, seed0: self.seed0, seed1: self.seed1)
        let slot: usize = self.findSlot(value, h1: h >> 7, h2: (h & 0x7F) as u8)
        slot != 0xFFFF_FFFF_FFFF_FFFF
    }

    private mutating fun ensureCapacity() -> bool
    spec { effects io.rng } {
        if self.ctrlPtr == 0 {
            self.rehash(newBucketCount: 16)
            return self.ctrlPtr != 0
        }
        let buckets: usize = self.bucketMask +% 1
        if (self.entryCount +% self.tombstoneCount +% 1) *% 8 > buckets *% 7 {
            let nextCap: usize = self.entryCount *% 2 >= buckets ? (buckets *% 2) : buckets
            self.rehash(newBucketCount: nextCap)
        }
        self.ctrlPtr != 0
    }

    private fun groupContains(_ group: usize, mask: usize, ctrl: Simd16<u8>, needle: Simd16<u8>, _ value: T) -> bool {
        var mm: u32 = ctrl.eqMask(needle).movemask()
        while mm != 0 limit 16 {
            let bit = Bits.trailingZeros32(mm) as usize
            let slot: usize = (group +% bit) & mask
            if unsafe { UnsafeRawBuffer.load<T>(self.keysPtr, at: slot as u64) } == value {
                return true
            }
            mm = mm & (mm -% 1)
        }
        false
    }

    /// Inserts `value` into the set; returns `true` if newly inserted, `false` if already present.
    pub mutating fun insert(_ value: T) -> bool
    spec { effects io.rng } {
        self.ensureSeed()
        if !self.ensureCapacity() {
            return false
        }
        let h: u64 = Set<T>.hashKey(value, seed0: self.seed0, seed1: self.seed1)
        let h1: u64 = h >> 7
        let h2 = (h & 0x7F) as u8
        let mask: usize = self.bucketMask
        let buckets: usize = mask +% 1
        let needle = Simd16<u8>.splat(h2)
        let emptyVec = Simd16<u8>.splat(0x80)
        var firstTomb: usize = 0xFFFF_FFFF_FFFF_FFFF
        var group: usize = (h1 as usize) & mask
        for _step in 0..buckets {
            let ctrl: Simd16<u8> = unsafe { UnsafeRawBuffer.loadSIMD16(self.ctrlPtr, at: group as u64) }
            if self.groupContains(group, mask: mask, ctrl: ctrl, needle: needle, value) {
                return false
            }
            if firstTomb == 0xFFFF_FFFF_FFFF_FFFF {
                let dm: u32 = ctrl.eqMask(Simd16<u8>.splat(0xFE)).movemask()
                if dm != 0 {
                    firstTomb = (group +% (Bits.trailingZeros32(dm) as usize)) & mask
                }
            }
            let em: u32 = ctrl.eqMask(emptyVec).movemask()
            if em != 0 {
                let dst: usize = firstTomb != 0xFFFF_FFFF_FFFF_FFFF ? firstTomb : ((group +% (Bits.trailingZeros32(em) as usize)) & mask)
                if firstTomb != 0xFFFF_FFFF_FFFF_FFFF {
                    self.tombstoneCount = self.tombstoneCount -% 1
                }
                unsafe {
                    SwissLayout.setCtrl(self.ctrlPtr, slot: dst, bucketCount: buckets, tag: h2)
                    UnsafeRawBuffer.store<T>(self.keysPtr, at: dst as u64, value)
                }
                self.entryCount = self.entryCount +% 1
                return true
            }
            group = (group +% 16) & mask
        }
        false
    }

    /// Removes `value` from the set; returns `true` if removed.
    pub mutating fun remove(_ value: T) -> bool {
        if self.entryCount == 0 || self.ctrlPtr == 0 {
            return false
        }
        let h: u64 = Set<T>.hashKey(value, seed0: self.seed0, seed1: self.seed1)
        let slot: usize = self.findSlot(value, h1: h >> 7, h2: (h & 0x7F) as u8)
        if slot == 0xFFFF_FFFF_FFFF_FFFF {
            return false
        }
        unsafe { SwissLayout.setCtrl(self.ctrlPtr, slot: slot, bucketCount: self.bucketMask +% 1, tag: 0xFE) }
        self.entryCount = self.entryCount -% 1
        self.tombstoneCount = self.tombstoneCount +% 1
        true
    }

    /// Returns `true` iff every element of `self` is contained in `other`.
    pub fun isSubsetOf(_ other: inout Set<T>) -> bool {
        if self.entryCount > other.entryCount {
            return false
        }
        if self.entryCount == 0 || self.ctrlPtr == 0 {
            return true
        }
        let buckets: usize = self.bucketMask +% 1
        for i in 0..buckets {
            let tag: u8 = unsafe { (self.ctrlPtr as *u8)[i] }
            if (tag & 0x80) == 0 {
                let k: T = unsafe { UnsafeRawBuffer.load<T>(self.keysPtr, at: i as u64) }
                if !other.contains(k) {
                    return false
                }
            }
        }
        true
    }

    private fun scanDisjoint(_ other: inout Set<T>) -> bool {
        let buckets: usize = self.bucketMask +% 1
        for i in 0..buckets {
            if (unsafe { (self.ctrlPtr as *u8)[i] } & 0x80) == 0 && other.contains(unsafe { UnsafeRawBuffer.load<T>(self.keysPtr, at: i as u64) }) {
                return false
            }
        }
        true
    }

    /// Returns `true` iff `self` and `other` share zero elements (`O(min(|self|, |other|))`).
    pub fun isDisjointWith(_ other: inout Set<T>) -> bool {
        if self.entryCount == 0 || other.entryCount == 0 || self.ctrlPtr == 0 || other.ctrlPtr == 0 {
            return true
        }
        if self.entryCount <= other.entryCount {
            return self.scanDisjoint(&other)
        }
        let otherBuckets: usize = other.bucketMask +% 1
        for i in 0..otherBuckets {
            if (unsafe { (other.ctrlPtr as *u8)[i] } & 0x80) == 0 && self.contains(unsafe { UnsafeRawBuffer.load<T>(other.keysPtr, at: i as u64) }) {
                return false
            }
        }
        true
    }

    /// Returns `true` iff `self` is a proper subset of `other` (`self ⊂ other`).
    pub fun isStrictSubset(of other: inout Set<T>) -> bool {
        self.entryCount < other.entryCount && self.isSubsetOf(&other)
    }

    /// Returns `true` iff every element of `other` is contained in `self` (`self ⊇ other`).
    pub fun isSuperset(of other: inout Set<T>) -> bool {
        if other.entryCount > self.entryCount {
            return false
        }
        if other.entryCount == 0 || other.ctrlPtr == 0 {
            return true
        }
        let buckets: usize = other.bucketMask +% 1
        for i in 0..buckets {
            if (unsafe { (other.ctrlPtr as *u8)[i] } & 0x80) == 0 && !self.contains(unsafe { UnsafeRawBuffer.load<T>(other.keysPtr, at: i as u64) }) {
                return false
            }
        }
        true
    }

    /// Returns `true` iff `self` is a proper superset of `other` (`self ⊃ other`).
    pub fun isStrictSuperset(of other: inout Set<T>) -> bool {
        self.entryCount > other.entryCount && self.isSuperset(of: &other)
    }

    /// Returns `true` iff `self` and `other` share at least one element (`O(min(|self|, |other|))`).
    pub fun containsAny(_ other: inout Set<T>) -> bool { !self.isDisjointWith(&other) }

    /// Inserts all elements of `other` into `self` in place (`self ∪= other`).
    pub mutating fun formUnion(_ other: inout Set<T>)
    spec { effects io.rng } {
        if other.entryCount == 0 || other.ctrlPtr == 0 {
            return
        }
        let buckets: usize = other.bucketMask +% 1
        for i in 0..buckets {
            if (unsafe { (other.ctrlPtr as *u8)[i] } & 0x80) == 0 {
                let _ins: bool = self.insert(unsafe { UnsafeRawBuffer.load<T>(other.keysPtr, at: i as u64) })
            }
        }
    }

    /// Removes all elements of `other` from `self` in place (`self \= other`).
    pub mutating fun subtract(_ other: inout Set<T>) {
        if self.entryCount == 0 || other.entryCount == 0 || self.ctrlPtr == 0 || other.ctrlPtr == 0 {
            return
        }
        let buckets: usize = other.bucketMask +% 1
        for i in 0..buckets {
            if (unsafe { (other.ctrlPtr as *u8)[i] } & 0x80) == 0 {
                let _rm: bool = self.remove(unsafe { UnsafeRawBuffer.load<T>(other.keysPtr, at: i as u64) })
            }
        }
    }

    /// Returns a new `Set<T>` containing all elements from `self` or `other` (`self ∪ other`).
    pub fun union(_ other: inout Set<T>) -> Set<T>
    spec { effects io.rng } {
        var out = Set<T>()
        if self.entryCount > 0 && self.ctrlPtr != 0 {
            let buckets: usize = self.bucketMask +% 1
            for i in 0..buckets {
                if (unsafe { (self.ctrlPtr as *u8)[i] } & 0x80) == 0 {
                    let _a: bool = out.insert(unsafe { UnsafeRawBuffer.load<T>(self.keysPtr, at: i as u64) })
                }
            }
        }
        out.formUnion(&other)
        out
    }

    private fun appendSelfMatching(_ other: inout Set<T>, wantPresent: bool, out: inout Set<T>)
    spec { effects io.rng } {
        let buckets: usize = self.bucketMask +% 1
        for i in 0..buckets {
            if (unsafe { (self.ctrlPtr as *u8)[i] } & 0x80) == 0 {
                let k: T = unsafe { UnsafeRawBuffer.load<T>(self.keysPtr, at: i as u64) }
                if other.contains(k) == wantPresent {
                    let _ins: bool = out.insert(k)
                }
            }
        }
    }

    private fun appendOtherMatching(_ other: inout Set<T>, wantPresent: bool, out: inout Set<T>)
    spec { effects io.rng } {
        let buckets: usize = other.bucketMask +% 1
        for i in 0..buckets {
            if (unsafe { (other.ctrlPtr as *u8)[i] } & 0x80) == 0 {
                let k: T = unsafe { UnsafeRawBuffer.load<T>(other.keysPtr, at: i as u64) }
                if self.contains(k) == wantPresent {
                    let _ins: bool = out.insert(k)
                }
            }
        }
    }

    /// Returns a new `Set<T>` containing elements present in both `self` and `other` (`O(min(|self|, |other|))`).
    pub fun intersection(_ other: inout Set<T>) -> Set<T>
    spec { effects io.rng } {
        var out = Set<T>()
        if self.entryCount == 0 || other.entryCount == 0 || self.ctrlPtr == 0 || other.ctrlPtr == 0 {
            return out
        }
        if self.entryCount <= other.entryCount {
            self.appendSelfMatching(&other, wantPresent: true, &out)
        } else {
            self.appendOtherMatching(&other, wantPresent: true, &out)
        }
        out
    }

    /// Returns a new `Set<T>` containing elements in `self` that are not in `other` (`self \ other`).
    pub fun subtracting(_ other: inout Set<T>) -> Set<T>
    spec { effects io.rng } {
        var out = Set<T>()
        if self.entryCount > 0 && self.ctrlPtr != 0 {
            self.appendSelfMatching(&other, wantPresent: false, &out)
        }
        out
    }

    /// Returns a new `Set<T>` containing elements in exactly one of `self` or `other` (`self △ other`).
    pub fun symmetricDifference(_ other: inout Set<T>) -> Set<T>
    spec { effects io.rng } {
        var out: Set<T> = self.subtracting(&other)
        if other.entryCount > 0 && other.ctrlPtr != 0 {
            self.appendOtherMatching(&other, wantPresent: false, &out)
        }
        out
    }

    /// Clears all elements while retaining allocated table capacity.
    pub mutating fun clear()
    spec { ensures self.entryCount == 0 } {
        if self.ctrlPtr != 0 {
            let words = (SwissLayout.align16((self.bucketMask +% 17) as u64) / 8) as usize
            unsafe {
                var cw: *u64 = self.ctrlPtr
                for w in 0..words {
                    cw[w] = 0x8080_8080_8080_8080
                }
            }
        }
        self.entryCount = 0
        self.tombstoneCount = 0
    }

    /// Consumes this linear `Set<T>` and frees its single backing SwissTable block (`Releasable`).
    pub consuming fun release() {
        if self.ctrlPtr != 0 { unsafe { UnsafeRawBuffer.free(self.ctrlPtr) } }
    }

    /// Allocated SwissTable bucket capacity (`0` when unallocated).
    pub var capacity: usize { self.ctrlPtr == 0 ? 0 : (self.bucketMask +% 1) }

    /// Streams `"Set(count=<n>, capacity=<c>)"` into any `inout some TextOutputStream` (`no_alloc`).
    pub fun writeSummary(to stream: inout some TextOutputStream) -> bool
    spec { effects no_alloc, no_recursion } {
        let cap: usize = self.ctrlPtr == 0 ? 0 : (self.bucketMask +% 1)
        TextStreamFmt.writeText(to: &stream, b"Set(count=")
            && TextStreamFmt.writeU64(to: &stream, self.entryCount as u64)
            && TextStreamFmt.writeText(to: &stream, b", capacity=")
            && TextStreamFmt.writeU64(to: &stream, cap as u64)
            && TextStreamFmt.writeByte(to: &stream, ')')
    }

    /// Formats `"Set(count=<n>, capacity=<c>)"` into an owned `String` (`0` leaks).
    pub fun summaryString() -> String {
        var s = String(capacity: 36)
        _ = self.writeSummary(to: &s)
        s
    }
}

test "Set SwissTable insert, dedup, rehash, remove, tombstone reuse & set algebra work accurately" {
    var s = Set<u64>()
    expect(s.isEmpty && s.count == 0)
    for k in 0..64 {
        expect(s.insert(k as u64))
    }
    expect(s.count == 64 && !s.insert(17))
    expect(s.contains(0) && s.contains(63) && !s.contains(99))
    expect(s.remove(17) && !s.remove(17) && s.count == 63 && !s.contains(17))
    expect(s.insert(17) && s.contains(17) && s.count == 64)

    var sub = Set<u64>()
    let _a: bool = sub.insert(5)
    let _b: bool = sub.insert(42)
    expect(sub.isSubsetOf(&s) && !s.isSubsetOf(&sub) && !sub.isDisjointWith(&s))

    var disj = Set<u64>()
    let _c: bool = disj.insert(999)
    expect(disj.isDisjointWith(&s) && s.isDisjointWith(&disj) && !s.containsAny(&disj))
    expect(sub.isStrictSubset(of: &s) && s.isSuperset(of: &sub) && s.isStrictSuperset(of: &sub) && sub.containsAny(&s))

    var a = Set<u64>()
    var b = Set<u64>()
    for x in 1..4 {
        let _ia: bool = a.insert(x as u64)
    }
    for y in 2..6 {
        let _ib: bool = b.insert(y as u64)
    }
    var aCopy = Set<u64>()
    aCopy.formUnion(&a)
    expect(!a.isStrictSubset(of: &aCopy) && a.isSuperset(of: &aCopy) && !a.isStrictSuperset(of: &aCopy))
    var uni: Set<u64> = a.union(&b)
    var inter: Set<u64> = b.intersection(&a)
    var diff: Set<u64> = a.subtracting(&b)
    var sym: Set<u64> = a.symmetricDifference(&b)
    expect(uni.count == 5 && uni.contains(1) && uni.contains(5))
    expect(inter.count == 2 && inter.contains(2) && inter.contains(3) && !inter.contains(1))
    expect(diff.count == 1 && diff.contains(1) && !diff.contains(2))
    expect(sym.count == 3 && sym.contains(1) && sym.contains(4) && sym.contains(5) && !sym.contains(2))
    a.formUnion(&b)
    expect(a.count == 5 && a.isSuperset(of: &b))
    a.subtract(&b)
    expect(a.count == 1 && a.contains(1) && a.isDisjointWith(&b))
    aCopy.release()
    uni.release()
    inter.release()
    diff.release()
    sym.release()
    a.release()
    b.release()

    s.clear()
    expect(s.isEmpty && !s.contains(5))
    sub.release()
    disj.release()
    s.release()
}
