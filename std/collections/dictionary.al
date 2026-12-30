/// `Simd16<u8>` Single-Allocation SwissTable generic hash map (`Dictionary<K, V>`, sugar `[K: V]`).
/// Single contiguous allocation `[ctrl (N+16) | pad | keys | pad | values]` with 16-way SIMD probing,
/// `DELETED` (`0xFE`) tombstone reuse, tombstone-reclaiming rehash, and OS-CSPRNG keyed SipHash-1-3 (`Hashable`).
///
/// ```al
/// var d = Dictionary<u64, u64>()
/// d.set(7, 70)
/// d.set(9, 90)
/// expect(d.count == 2 && d.getOr(7, fallback: 0) == 70 && d.contains(9))
/// d.release()
/// ```
proven mod al.std.collections.dictionary

use al.std.collections.swiss_layout
use al.std.core.literals
use al.std.core.ops
use al.std.text.string
use al.std.text.text_stream

/// Linear `Simd16<u8>` single-allocation SwissTable hash map (`Dictionary<K, V>`, type sugar `[K: V]`).
pub linear struct Dictionary<K, V>: Releasable, ExpressibleByDictionaryLiteral {
    type Key = K
    type Value = V
    var ctrlPtr: u64
    var keysPtr: u64
    var valuesPtr: u64
    var bucketMask: usize
    var entryCount: usize
    var tombstoneCount: usize
    var seed0: u64
    var seed1: u64
    var hasSeed: bool

    /// Creates an empty `Dictionary<K, V>` with zero heap allocation (`let d = [u64: u64]()`).
    pub init()
    spec { ensures result.entryCount == 0 && result.bucketMask == 0 } {
        Dictionary<K, V>(ctrlPtr: 0, keysPtr: 0, valuesPtr: 0, bucketMask: 0, entryCount: 0, tombstoneCount: 0, seed0: 0, seed1: 0, hasSeed: false)
    }

    private static fun hashKey(_ key: K, seed0: u64, seed1: u64) -> u64 {
        var hasher = Hasher(k0: seed0, k1: seed1)
        key.hash(into: &hasher)
        hasher.finalize()
    }

    private static fun allocRawBlock(bucketCount: usize) -> u64 {
        let ctrlBytes: u64 = SwissLayout.align16((bucketCount +% 16) as u64)
        let kBytes: u64 = SwissLayout.checkedAllocBytes(bucketCount, stride: unsafe { UnsafeRawBuffer.stride<K>() })
        let vBytes: u64 = SwissLayout.checkedAllocBytes(bucketCount, stride: unsafe { UnsafeRawBuffer.stride<V>() })
        if kBytes == 0 || vBytes == 0 { return 0 }
        let kAligned: u64 = SwissLayout.align16(kBytes)
        if kAligned < kBytes || ctrlBytes > 0x3FFF_FFFF_FFFF_FFFF -% kAligned { return 0 }
        let vOff: u64 = ctrlBytes +% kAligned
        if vBytes > 0x3FFF_FFFF_FFFF_FFFF -% vOff { return 0 }
        let base: u64 = unsafe { UnsafeRawBuffer.alloc(bytes: vOff +% vBytes) }
        if base == 0 { return 0 }
        let words: usize = (bucketCount +% 16) / 8
        unsafe {
            var cw: *u64 = base
            for w in 0..words { cw[w] = 0x8080_8080_8080_8080 }
        }
        base
    }

    private static fun keysOffset(bucketCount: usize) -> u64 { SwissLayout.align16((bucketCount +% 16) as u64) }

    private static fun valuesOffset(bucketCount: usize) -> u64 {
        let ctrlBytes: u64 = Dictionary<K, V>.keysOffset(bucketCount)
        let kBytes: u64 = SwissLayout.checkedAllocBytes(bucketCount, stride: unsafe { UnsafeRawBuffer.stride<K>() })
        ctrlBytes +% SwissLayout.align16(kBytes)
    }

    /// Creates an empty `Dictionary<K, V>` pre-allocated to capacity `>= capacity` with OS CSPRNG SipHash key.
    pub init(capacity: usize)
    spec { effects io.rng; ensures result.entryCount == 0 } {
        if capacity > 16_777_216 { return Dictionary<K, V>(ctrlPtr: 0, keysPtr: 0, valuesPtr: 0, bucketMask: 0, entryCount: 0, tombstoneCount: 0, seed0: 0, seed1: 0, hasSeed: false) }
        let bucketCount: usize = SwissLayout.computeBucketCount(capacity)
        let base: u64 = Dictionary<K, V>.allocRawBlock(bucketCount)
        if base == 0 { return Dictionary<K, V>(ctrlPtr: 0, keysPtr: 0, valuesPtr: 0, bucketMask: 0, entryCount: 0, tombstoneCount: 0, seed0: 0, seed1: 0, hasSeed: false) }
        let kp: u64 = base +% Dictionary<K, V>.keysOffset(bucketCount)
        let vp: u64 = base +% Dictionary<K, V>.valuesOffset(bucketCount)
        var seed = Span<u8>(stack: 16)
        SwissLayout.fillRandomSeedStrict(&seed)
        let s0: u64 = SwissLayout.seedLo(seed)
        let s1: u64 = SwissLayout.seedHi(seed)
        ConstantTime.wipe(&seed)
        Dictionary<K, V>(ctrlPtr: base, keysPtr: kp, valuesPtr: vp, bucketMask: bucketCount - 1, entryCount: 0, tombstoneCount: 0, seed0: s0, seed1: s1, hasSeed: true)
    }

    /// Creates an empty `Dictionary<K, V>` with an explicit 128-bit SipHash-1-3 key `(k0, k1)`.
    pub init(capacity: usize, k0: u64, k1: u64)
    spec { ensures result.entryCount == 0 } {
        if capacity == 0 || capacity > 16_777_216 { return Dictionary<K, V>(ctrlPtr: 0, keysPtr: 0, valuesPtr: 0, bucketMask: 0, entryCount: 0, tombstoneCount: 0, seed0: k0, seed1: k1, hasSeed: true) }
        let bucketCount: usize = SwissLayout.computeBucketCount(capacity)
        let base: u64 = Dictionary<K, V>.allocRawBlock(bucketCount)
        if base == 0 { return Dictionary<K, V>(ctrlPtr: 0, keysPtr: 0, valuesPtr: 0, bucketMask: 0, entryCount: 0, tombstoneCount: 0, seed0: k0, seed1: k1, hasSeed: true) }
        let kp: u64 = base +% Dictionary<K, V>.keysOffset(bucketCount)
        let vp: u64 = base +% Dictionary<K, V>.valuesOffset(bucketCount)
        Dictionary<K, V>(ctrlPtr: base, keysPtr: kp, valuesPtr: vp, bucketMask: bucketCount - 1, entryCount: 0, tombstoneCount: 0, seed0: k0, seed1: k1, hasSeed: true)
    }

    /// Computes this table's keyed SipHash-1-3 hash of `key`.
    pub fun hashOf(_ key: K) -> u64 {
        Dictionary<K, V>.hashKey(key, seed0: self.seed0, seed1: self.seed1)
    }

    /// Number of entries currently stored in this `Dictionary<K, V>`.
    pub var count: usize spec { effects no_alloc, no_recursion; ensures result == self.entryCount } { self.entryCount }
    /// `true` when this `Dictionary<K, V>` contains zero entries.
    pub var isEmpty: bool spec { effects no_alloc, no_recursion; ensures result == (self.entryCount == 0) } { self.entryCount == 0 }
    /// Current backing bucket count (`0` until first insertion on lazy init).
    pub var capacity: usize spec { effects no_alloc, no_recursion; ensures self.ctrlPtr != 0 || result == 0 } { self.ctrlPtr == 0 ? 0 : (self.bucketMask +% 1) }
    /// Load factor percentage `0..=100` (`0` when unallocated).
    pub var loadFactorPercent: u32 spec { effects no_alloc, no_recursion; ensures result <= 100 } {
        let cap: usize = self.ctrlPtr == 0 ? 0 : (self.bucketMask +% 1)
        if cap == 0 || self.entryCount == 0 { return 0 }
        let pct: usize = self.entryCount >= cap ? 100 : ((self.entryCount *% 100) / cap)
        pct as u32
    }
    /// Returns `true` iff `occupied + 1` reaches the SwissTable 87.5% (`7/8`) rehash threshold.
    pub static fun shouldGrow(occupied: usize, bucketCount: usize) -> bool
    spec { effects no_alloc, no_recursion; requires occupied <= 16_777_216 && bucketCount <= 16_777_216; ensures bucketCount != 0 || result } {
        bucketCount == 0 || (occupied + 1) * 8 >= bucketCount * 7
    }
    /// Computes the next power-of-two bucket count (`>= 16`): reclaims tombstones in-place if `< 50%` live, else doubles.
    pub static fun nextGrowthCapacity(oldCapacity: usize, liveCount: usize) -> usize
    spec { effects no_alloc, no_recursion; requires oldCapacity <= 16_777_216 && liveCount <= 16_777_216; ensures result >= 16 && result <= 33_554_432 && (oldCapacity >= 16 || result == 16) } {
        oldCapacity < 16 ? 16 : (liveCount * 8 < oldCapacity * 4 ? oldCapacity : oldCapacity * 2)
    }
    /// Triangular SwissTable probe step advancing `group` by `nextJump` modulo `mask + 1`.
    pub static fun nextGroupOffset(group: usize, nextJump: usize, mask: usize) -> usize
    spec { effects no_alloc, no_recursion; requires mask <= 16_777_215; ensures result <= mask } { (group +% nextJump) & mask }
    /// Hardware 16-way `Simd16<u8>` control-byte tag match mask (`bit i == 1` iff `ctrl[i] == tag`).
    @inline(always) pub static fun matchTagMask(_ ctrl: Simd16<u8>, tag: u8) -> u32
    spec { effects no_alloc, no_recursion; ensures result <= 65_535 } { ctrl.eqMask(Simd16<u8>.splat(tag)).movemask() & 0xFFFF }
    /// Hardware 16-way `Simd16<u8>` empty-slot (`0x80`) match mask (`bit i == 1` iff `ctrl[i] == 0x80`).
    @inline(always) pub static fun matchEmptyMask(_ ctrl: Simd16<u8>) -> u32
    spec { effects no_alloc, no_recursion; ensures result <= 65_535 } { ctrl.eqMask(Simd16<u8>.splat(0x80)).movemask() & 0xFFFF }
    /// Hardware 16-way `Simd16<u8>` available-slot (`EMPTY 0x80` or `DELETED 0xFE`) mask.
    @inline(always) pub static fun matchAvailableMask(_ ctrl: Simd16<u8>) -> u32
    spec { effects no_alloc, no_recursion; ensures result <= 65_535 } { ctrl.movemask() & 0xFFFF }

    private static fun findSlot(_ kp: u64, _ cp: u64, mask: usize, seed0: u64, seed1: u64, key: K) -> usize {
        let bucketCount: usize = mask +% 1
        let h: u64 = Dictionary<K, V>.hashKey(key, seed0: seed0, seed1: seed1)
        let tag: u8 = SwissLayout.h2Tag(h)
        var group: usize = (h as usize) & mask
        var jump: usize = 0
        for _step in 0..(bucketCount / 16 +% 1) {
            let ctrl: Simd16<u8> = unsafe { UnsafeRawBuffer.loadSIMD16(cp, at: group as u64) }
            var matchMask: u32 = Dictionary<K, V>.matchTagMask(ctrl, tag: tag)
            while matchMask != 0 limit 16 {
                let slot: usize = (group +% SwissLayout.lowestBitIndex(matchMask)) & mask
                let storedKey: K = unsafe { UnsafeRawBuffer.load<K>(kp, at: slot as u64) }
                if storedKey == key {
                    return slot
                }
                matchMask = matchMask & (matchMask -% 1)
            }
            if Dictionary<K, V>.matchEmptyMask(ctrl) != 0 {
                return bucketCount
            }
            jump = jump +% 16
            group = Dictionary<K, V>.nextGroupOffset(group: group, nextJump: jump, mask: mask)
        }
        bucketCount
    }

    private static fun writeEntry(
        _ kp: u64, _ vp: u64, _ cp: u64, slot: usize, bucketCount: usize, tag: u8, key: K, value: V, reused: bool
    ) -> u8 {
        unsafe { UnsafeRawBuffer.store<K>(kp, at: slot as u64, key) }
        unsafe { UnsafeRawBuffer.store<V>(vp, at: slot as u64, value) }
        unsafe { SwissLayout.setCtrl(cp, slot: slot, bucketCount: bucketCount, tag: tag) }
        reused ? 2 : 1
    }

    /// Inserts or updates `(key, value)`, reusing the first `DELETED` (`0xFE`) tombstone encountered.
    /// Returns `0` (updated existing), `1` (inserted into `EMPTY`), or `2` (reused tombstone).
    private static fun insertRaw(
        _ kp: u64, _ vp: u64, _ cp: u64, mask: usize, seed0: u64, seed1: u64, key: K, value: V
    ) -> u8 {
        let bucketCount: usize = mask +% 1
        let h: u64 = Dictionary<K, V>.hashKey(key, seed0: seed0, seed1: seed1)
        let tag: u8 = SwissLayout.h2Tag(h)
        let tagVec = Simd16<u8>.splat(tag)
        let emptyVec = Simd16<u8>.splat(0x80)
        var group: usize = (h as usize) & mask
        var jump: usize = 0
        var firstFree: usize = bucketCount
        var reused = false
        for _step in 0..(bucketCount / 16 +% 1) {
            let ctrl: Simd16<u8> = unsafe { UnsafeRawBuffer.loadSIMD16(cp, at: group as u64) }
            var matchMask: u32 = ctrl.eqMask(tagVec).movemask()
            while matchMask != 0 limit 16 {
                let slot: usize = (group +% SwissLayout.lowestBitIndex(matchMask)) & mask
                let storedKey: K = unsafe { UnsafeRawBuffer.load<K>(kp, at: slot as u64) }
                if storedKey == key {
                    unsafe { UnsafeRawBuffer.store<V>(vp, at: slot as u64, value) }
                    return 0
                }
                matchMask = matchMask & (matchMask -% 1)
            }
            if firstFree == bucketCount {
                let availMask: u32 = ctrl.movemask()
                if availMask != 0 {
                    let cand: usize = (group +% SwissLayout.lowestBitIndex(availMask)) & mask
                    firstFree = cand
                    reused = unsafe { (cp as *u8)[cand] } == 0xFE
                }
            }
            if ctrl.eqMask(emptyVec).movemask() != 0 {
                if firstFree < bucketCount {
                    return Dictionary<K, V>.writeEntry(
                        kp, vp, cp, slot: firstFree, bucketCount: bucketCount, tag: tag, key: key, value: value, reused: reused
                    )
                }
                return 3
            }
            jump = jump +% 16
            group = (group +% jump) & mask
        }
        if firstFree < bucketCount {
            return Dictionary<K, V>.writeEntry(
                kp, vp, cp, slot: firstFree, bucketCount: bucketCount, tag: tag, key: key, value: value, reused: reused
            )
        }
        3
    }

    private fun rehashInto(
        _ nkp: u64, _ nvp: u64, _ ncp: u64, oldCapacity: usize, newMask: usize, seed0: u64, seed1: u64
    ) {
        for i in 0..oldCapacity {
            if (unsafe { (self.ctrlPtr as *u8)[i] } & 0x80) == 0 {
                let k: K = unsafe { UnsafeRawBuffer.load<K>(self.keysPtr, at: i as u64) }
                let v: V = unsafe { UnsafeRawBuffer.load<V>(self.valuesPtr, at: i as u64) }
                let _ins: u8 = Dictionary<K, V>.insertRaw(
                    nkp, nvp, ncp, mask: newMask, seed0: seed0, seed1: seed1, key: k, value: v
                )
            }
        }
    }

    private mutating fun grow()
    spec { effects io.rng, unsafe } {
        let oldCapacity: usize = self.ctrlPtr == 0 ? 0 : (self.bucketMask +% 1)
        if oldCapacity >= 16_777_216 && self.entryCount *% 8 >= oldCapacity *% 4 {
            unsafe { UnsafeRawBuffer.trap() }
            return
        }
        let newCapacity: usize = Dictionary<K, V>.nextGrowthCapacity(oldCapacity: oldCapacity, liveCount: self.entryCount)
        let ncp: u64 = Dictionary<K, V>.allocRawBlock(newCapacity)
        if ncp == 0 {
            unsafe { UnsafeRawBuffer.trap() }
            return
        }
        let nkp: u64 = ncp +% Dictionary<K, V>.keysOffset(newCapacity)
        let nvp: u64 = ncp +% Dictionary<K, V>.valuesOffset(newCapacity)
        let newMask: usize = newCapacity - 1
        var nextSeed0: u64 = self.seed0
        var nextSeed1: u64 = self.seed1
        if !self.hasSeed {
            var seed = Span<u8>(stack: 16)
            SwissLayout.fillRandomSeedStrict(&seed)
            nextSeed0 = SwissLayout.seedLo(seed)
            nextSeed1 = SwissLayout.seedHi(seed)
            ConstantTime.wipe(&seed)
        }
        self.rehashInto(nkp, nvp, ncp, oldCapacity: oldCapacity, newMask: newMask, seed0: nextSeed0, seed1: nextSeed1)
        if self.ctrlPtr != 0 {
            unsafe { UnsafeRawBuffer.free(self.ctrlPtr) }
        }
        self.ctrlPtr = ncp
        self.keysPtr = nkp
        self.valuesPtr = nvp
        self.bucketMask = newMask
        self.tombstoneCount = 0
        self.seed0 = nextSeed0
        self.seed1 = nextSeed1
        self.hasSeed = true
    }

    private fun lookupSlot(_ key: K) -> usize {
        Dictionary<K, V>.findSlot(
            self.keysPtr, self.ctrlPtr, mask: self.bucketMask, seed0: self.seed0, seed1: self.seed1, key: key
        )
    }

    /// Inserts or updates `key -> value`, updating existing keys in place without spurious rehash at 87.5% load
    /// and trapping fail-closed on OOM (`MED-10`).
    pub mutating fun set(_ key: K, _ value: V)
    spec { effects io.rng } {
        let bucketCount: usize = self.ctrlPtr == 0 ? 0 : (self.bucketMask +% 1)
        let loadFull: bool = Dictionary<K, V>.shouldGrow(occupied: self.entryCount +% self.tombstoneCount, bucketCount: bucketCount)
        if loadFull {
            if bucketCount > 0 {
                let existing: usize = self.lookupSlot(key)
                if existing < bucketCount {
                    unsafe { UnsafeRawBuffer.store<V>(self.valuesPtr, at: existing as u64, value) }
                    return
                }
            }
            self.grow()
        }
        if self.ctrlPtr == 0 {
            unsafe { UnsafeRawBuffer.trap() }
        }
        let status: u8 = Dictionary<K, V>.insertRaw(
            self.keysPtr, self.valuesPtr, self.ctrlPtr,
            mask: self.bucketMask, seed0: self.seed0, seed1: self.seed1, key: key, value: value
        )
        if status == 3 {
            unsafe { UnsafeRawBuffer.trap() }
        } else if status == 1 {
            self.entryCount = self.entryCount +% 1
        } else if status == 2 {
            self.entryCount = self.entryCount +% 1
            if self.tombstoneCount > 0 {
                self.tombstoneCount -= 1
            }
        }
    }

    /// Returns `true` if `key` is present in this `Dictionary<K, V>`.
    pub fun contains(_ key: K) -> bool {
        self.ctrlPtr != 0 && self.lookupSlot(key) < (self.bucketMask +% 1)
    }

    /// Looks up `key`, returning a tagged optional `V?` (`nil` when absent).
    pub fun get(_ key: K) -> V? {
        if self.ctrlPtr == 0 {
            return nil
        }
        let slot: usize = self.lookupSlot(key)
        if slot < (self.bucketMask +% 1) {
            return unsafe { UnsafeRawBuffer.load<V>(self.valuesPtr, at: slot as u64) }
        }
        nil
    }

    /// Looks up `key` in `O(1)`, returning `fallback` when absent.
    pub fun getOr(_ key: K, fallback: V) -> V {
        if self.ctrlPtr == 0 {
            return fallback
        }
        let slot: usize = self.lookupSlot(key)
        slot < (self.bucketMask +% 1) ? unsafe { UnsafeRawBuffer.load<V>(self.valuesPtr, at: slot as u64) } : fallback
    }

    /// Removes all entries in O(capacity) while keeping the allocated bucket table and random SipHash seed for reuse.
    pub mutating fun clear()
    spec { effects no_alloc, no_recursion } {
        if self.ctrlPtr != 0 {
            let bucketCount: usize = self.bucketMask +% 1
            let totalCtrl: usize = bucketCount +% 16
            var ctrl: *u8 = self.ctrlPtr
            for i in 0..totalCtrl {
                unsafe { ctrl[i] = 0x80 }
            }
        }
        self.entryCount = 0
        self.tombstoneCount = 0
    }

    /// Removes `key` if present, marking its slot `DELETED` (`0xFE`) and returning the previous value (`nil` if absent).
    pub mutating fun remove(_ key: K) -> V? {
        if self.ctrlPtr == 0 {
            return nil
        }
        let bucketCount: usize = self.bucketMask +% 1
        let slot: usize = self.lookupSlot(key)
        if slot >= bucketCount {
            return nil
        }
        let old: V = unsafe { UnsafeRawBuffer.load<V>(self.valuesPtr, at: slot as u64) }
        unsafe { SwissLayout.setCtrl(self.ctrlPtr, slot: slot, bucketCount: bucketCount, tag: 0xFE) }
        if self.entryCount > 0 {
            self.entryCount -= 1
        }
        self.tombstoneCount = self.tombstoneCount +% 1
        old
    }

    /// Looks up `key`, returning the stored value or trapping cleanly if absent.
    pub subscript(self, _ key: K) -> V {
        if self.ctrlPtr == 0 {
            unsafe { UnsafeRawBuffer.trap() }
        }
        let slot: usize = self.lookupSlot(key)
        if slot >= (self.bucketMask +% 1) {
            unsafe { UnsafeRawBuffer.trap() }
        }
        unsafe { UnsafeRawBuffer.load<V>(self.valuesPtr, at: slot as u64) }
    }

    /// Subscript setter (`dictionary[key] = value`).
    pub mutating subscript(_ key: K, _ value: V)
    spec { effects io.rng } { self.set(key, value) }

    /// Consumes this linear `Dictionary<K, V>` and frees the single contiguous heap allocation.
    pub consuming fun release() {
        if self.ctrlPtr != 0 {
            unsafe { UnsafeRawBuffer.free(self.ctrlPtr) }
        }
    }

    /// Securely scrubs the entire contiguous control+keys+values allocation with volatile `ConstantTime.wipe`
    /// (`MED-10`) before freeing — use for dictionaries holding keys, session tokens, or credentials.
    pub consuming fun releaseZeroized() {
        if self.ctrlPtr != 0 {
            let cap: usize = self.bucketMask +% 1
            let vStride: u64 = unsafe { UnsafeRawBuffer.stride<V>() }
            let vBytes: u64 = (cap as u64) *% (vStride > 0 ? vStride : 1)
            let totalBytes: u64 = Dictionary<K, V>.valuesOffset(cap) +% vBytes
            var raw: Span<u8> = unsafe {
                Span(self.ctrlPtr as *u8, count: totalBytes as usize)
            }
            ConstantTime.wipe(&raw)
            unsafe { UnsafeRawBuffer.free(self.ctrlPtr) }
        }
    }

    /// Streams `"Dictionary(count=<n>, capacity=<c>)"` into any `inout some TextOutputStream` (`no_alloc`).
    pub fun writeSummary(to stream: inout some TextOutputStream) -> bool
    spec { effects no_alloc, no_recursion } {
        let cap: usize = self.ctrlPtr == 0 ? 0 : (self.bucketMask +% 1)
        TextStreamFmt.writeText(to: &stream, b"Dictionary(count=")
            && TextStreamFmt.writeU64(to: &stream, self.entryCount as u64)
            && TextStreamFmt.writeText(to: &stream, b", capacity=")
            && TextStreamFmt.writeU64(to: &stream, cap as u64)
            && TextStreamFmt.writeByte(to: &stream, ')')
    }

    /// Formats `"Dictionary(count=<n>, capacity=<c>)"` into an owned `String` (`0` leaks).
    pub fun summaryString() -> String {
        var s = String(capacity: 40)
        _ = self.writeSummary(to: &s)
        s
    }
}

suite "Simd16 SwissTable Dictionary (Keyed SipHash-1-3 + Hashable)" {
    test "All 6 empty forms, capacity init, [k: v] literal, remove, tombstone reuse & 87.5% auto-rehash" {
        var d1 = Dictionary<u64, u64>()
        var d2 = Dictionary<u64, u64>()
        var d3 = Dictionary<u64, u64>()
        var d4: [u64: u64] = .()
        var d5: [u64: u64] = [:]
        var d6 = [u64: u64]()
        var d7 = [u64: u64](capacity: 32)
        d1[1] = 11
        d2[2] = 22
        d3[3] = 33
        d4[4] = 44
        d5[5] = 55
        d7[7] = 77
        for i in 1..=50 {
            d6[i as u64] = (i as u64) *% 10
        }
        let removed25: u64? = d6.remove(25)
        let removedMissing: u64? = d6.remove(999)
        let got25: u64? = d6.get(25)
        d6[25] = 2500
        var scores: [u64: u64] = [1: 100, 2: 250, 3: 500]
        scores[2] = 275
        expect(d1[1] == 11 && d2[2] == 22 && d3[3] == 33 && d4[4] == 44 && d5[5] == 55)
        expect(d7.capacity >= 32 && d7[7] == 77)
        expect((removed25 ?? 0) == 250 && removedMissing == nil && got25 == nil)
        expect(d6.count == 50 && !d6.isEmpty && d6.capacity >= 64)
        expect(d6[1] == 10 && d6[25] == 2500 && d6[50] == 500 && !d6.contains(999))
        expect(scores.count == 3 && scores[1] == 100 && scores[2] == 275 && scores[3] == 500)
        scores.clear()
        expect(scores.isEmpty && scores.count == 0 && !scores.contains(1))
        scores[9] = 900
        expect(scores.count == 1 && scores[9] == 900)
    }

    test "Keyed SipHash-1-3 deterministic createSeeded and distinct OS-CSPRNG per-table seeds" {
        var a = Dictionary<u64, u64>(capacity: 16, k0: 1, k1: 2)
        var b = Dictionary<u64, u64>(capacity: 16, k0: 1, k1: 2)
        var c = Dictionary<u64, u64>(capacity: 16, k0: 3, k1: 4)
        var r1 = Dictionary<u64, u64>(capacity: 16)
        var r2 = Dictionary<u64, u64>(capacity: 16)
        expect(a.hashOf(42) == b.hashOf(42))
        expect(a.hashOf(42) != c.hashOf(42))
        expect(r1.hashOf(42) != r2.hashOf(42))
    }
}
