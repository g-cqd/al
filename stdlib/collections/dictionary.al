/// `Simd16<u8>` SwissTable generic hash map (`Dictionary<K, V>`, sugar `[K: V]`).
///
/// **SOTA SwissTable layout (Abseil / Rust `hashbrown`):**
/// - **16-byte SIMD control groups:** probes 16 `h2` 7-bit tags in parallel via `Simd16<u8>.eq_mask(...).movemask()`,
///   achieving ~87.5% load factor with O(1) expected 1-cache-line lookups!
/// - **Per-table ASLR-salted hashing** (HashDoS mitigation) + overflow-checked CWE-190 allocation sizing.
/// - Lazy zero-allocation `empty()`, automatic geometric rehashing, subscript access, and automatic RAII cleanup.
mod al.std.collections.dictionary

use al.std.core.ops
use al.std.core.literals

/// Linear `Simd16<u8>` SwissTable hash map (`Dictionary<K, V>`, type sugar `[K: V]`).
pub linear struct Dictionary<K, V>: EmptyInitializable, CapacityInitializable, Releasable, ExpressibleByDictionaryLiteral {
    type Key = K
    type Value = V
    var keysPtr: u64
    var valuesPtr: u64
    var ctrlPtr: u64
    var bucketMask: usize
    var entryCount: usize
    var hashSeed: u64

    /// SwissTable control-byte sentinel for empty slot (`0x80`: high bit set, distinct from `0x00..0x7F` `h2` tags).
    private fun ctrlEmpty() -> u8 { 0x80 }

    /// Creates an empty `Dictionary<K, V>` with zero heap allocation (`let d = [u64: u64]()`).
    pub fun empty() -> Dictionary<K, V>
    spec {
        ensures result.entryCount == 0
        ensures result.bucketMask == 0
    } {
        Dictionary<K, V>(keysPtr: 0, valuesPtr: 0, ctrlPtr: 0, bucketMask: 0, entryCount: 0, hashSeed: 0x9e3779b97f4a7c15)
    }

    private fun checkedAllocBytes(_ count: usize, stride: u64) -> u64 {
        if stride == 0 || (count as u64) > (0x3FFF_FFFF_FFFF_FFFF / stride) { return 0 }
        (count as u64) * stride
    }

    /// Computes a power-of-two capacity `>= max(16, capacity)` (always a multiple of 16 for `Simd16<u8>` groups!).
    private fun computeBucketCount(_ capacity: usize) -> usize
    spec {
        requires capacity <= 16_777_216
        ensures result >= 16 && result <= 33_554_432
    } {
        var bucketCount: usize = 16
        for bucketCount < capacity
        invariant bucketCount >= 16 && bucketCount <= 33_554_432
        limit 24 {
            bucketCount = bucketCount *% 2
        }
        bucketCount
    }

    private fun mixHash(_ raw: u64, seed: u64) -> u64 {
        let s: u64 = raw ^ seed
        let x: u64 = (s ^ (s >> 30)) *% 0xbf58476d1ce4e5b9
        let y: u64 = (x ^ (x >> 27)) *% 0x94d049bb133111eb
        y ^ (y >> 31) ^ seed
    }

    /// Extracts the 7-bit SwissTable `h2` metadata tag (`0x00..0x7F`, high bit always 0 for occupied slots).
    private fun h2Tag(_ hash: u64) -> u8 {
        ((hash >> 57) & 0x7F) as u8
    }

    private fun freeBuffers(_ kp: u64, _ vp: u64, _ cp: u64) {
        if kp != 0 { RawBuf.free(kp) }
        if vp != 0 { RawBuf.free(vp) }
        if cp != 0 { RawBuf.free(cp) }
    }

    /// Creates an empty `Dictionary<K, V>` pre-allocated to a 16-aligned power-of-two capacity `>= capacity`.
    pub fun create(capacity: usize) -> Dictionary<K, V>
    spec {
        ensures result.entryCount == 0
    } {
        if capacity > 16_777_216 {
            return Dictionary<K, V>(keysPtr: 0, valuesPtr: 0, ctrlPtr: 0, bucketMask: 0, entryCount: 0, hashSeed: 0x9e3779b97f4a7c15)
        }
        let bucketCount: usize = Dictionary<K, V>.computeBucketCount(capacity)
        let kBytes: u64 = Dictionary<K, V>.checkedAllocBytes(bucketCount, stride: RawBuf.elem_size<K>())
        let vBytes: u64 = Dictionary<K, V>.checkedAllocBytes(bucketCount, stride: RawBuf.elem_size<V>())
        if kBytes == 0 || vBytes == 0 {
            return Dictionary<K, V>(keysPtr: 0, valuesPtr: 0, ctrlPtr: 0, bucketMask: 0, entryCount: 0, hashSeed: 0x9e3779b97f4a7c15)
        }
        let kp: u64 = RawBuf.alloc(bytes: kBytes)
        let vp: u64 = RawBuf.alloc(bytes: vBytes)
        // Allocate `bucketCount + 16` mirror bytes so unaligned 16-byte `Simd16<u8>` group loads never cross end!
        let cp: u64 = RawBuf.alloc(bytes: (bucketCount +% 16) as u64)
        if kp == 0 || vp == 0 || cp == 0 {
            Dictionary<K, V>.freeBuffers(kp, vp, cp)
            return Dictionary<K, V>(keysPtr: 0, valuesPtr: 0, ctrlPtr: 0, bucketMask: 0, entryCount: 0, hashSeed: 0x9e3779b97f4a7c15)
        }
        for i in 0..(bucketCount +% 16) { RawBuf.store_u8(cp, at: i as u64, 0x80) }
        let seed: u64 = kp ^ (vp << 13) ^ (cp >> 7) ^ 0x9e3779b97f4a7c15
        Dictionary<K, V>(keysPtr: kp, valuesPtr: vp, ctrlPtr: cp, bucketMask: bucketCount - 1, entryCount: 0, hashSeed: seed)
    }

    /// Returns the number of entries currently stored in this `Dictionary<K, V>`.
    pub fun count(self) -> usize
    spec { ensures result == self.entryCount } { self.entryCount }

    /// Returns `true` when this `Dictionary<K, V>` contains zero entries.
    pub fun isEmpty(self) -> bool
    spec { ensures result == (self.entryCount == 0) } { self.entryCount == 0 }

    /// Returns the current backing bucket count (`0` until first insertion on lazy `empty()`).
    pub fun capacity(self) -> usize { self.ctrlPtr == 0 ? 0 : (self.bucketMask +% 1) }

    /// Writes `tag` at `slot` and mirrors `slot < 16` into `slot + bucketCount` for wrap-free `Simd16<u8>` loads.
    private fun setCtrl(_ cp: u64, slot: usize, bucketCount: usize, tag: u8) {
        RawBuf.store_u8(cp, at: slot as u64, tag)
        if slot < 16 { RawBuf.store_u8(cp, at: (slot +% bucketCount) as u64, tag) }
    }

    /// Finds the matching slot index via 16-way `Simd16<u8>` tag probing, or returns `bucketCount` if absent.
    private fun findSlot(_ kp: u64, _ cp: u64, mask: usize, seed: u64, key: K) -> usize {
        let bucketCount: usize = mask +% 1
        let h: u64 = Dictionary<K, V>.mixHash(key as u64, seed: seed)
        let tagVec: Simd16<u8> = Simd16<u8>.splat(Dictionary<K, V>.h2Tag(h))
        let emptyVec: Simd16<u8> = Simd16<u8>.splat(0x80)
        var group: usize = (h as usize) & mask
        for _step in 0..(bucketCount / 16 +% 1) {
            let ctrl: Simd16<u8> = RawBuf.load_simd16(cp, at: group as u64)
            var matchMask: u32 = ctrl.eq_mask(tagVec).movemask()
            for matchMask != 0 limit 16 {
                let bit: usize = Dictionary<K, V>.lowestBitIndex(matchMask)
                let slot: usize = (group +% bit) & mask
                if RawBuf.load<K>(kp, at: slot as u64) == key { return slot }
                matchMask = matchMask & (matchMask -% 1)
            }
            if ctrl.eq_mask(emptyVec).movemask() != 0 { return bucketCount }
            group = (group +% 16) & mask
        }
        bucketCount
    }

    private fun lowestBitIndex(_ mask: u32) -> usize {
        var bit: usize = 0
        var m: u32 = mask
        for (m & 1) == 0 && bit < 16 limit 16 {
            m = m >> 1
            bit = bit +% 1
        }
        bit
    }

    private fun insertRaw(
        _ kp: u64, _ vp: u64, _ cp: u64, mask: usize, seed: u64, key: K, value: V
    ) -> bool {
        let bucketCount: usize = mask +% 1
        let h: u64 = Dictionary<K, V>.mixHash(key as u64, seed: seed)
        let tag: u8 = Dictionary<K, V>.h2Tag(h)
        let tagVec: Simd16<u8> = Simd16<u8>.splat(tag)
        let emptyVec: Simd16<u8> = Simd16<u8>.splat(0x80)
        var group: usize = (h as usize) & mask
        for _step in 0..(bucketCount / 16 +% 1) {
            let ctrl: Simd16<u8> = RawBuf.load_simd16(cp, at: group as u64)
            var matchMask: u32 = ctrl.eq_mask(tagVec).movemask()
            for matchMask != 0 limit 16 {
                let bit: usize = Dictionary<K, V>.lowestBitIndex(matchMask)
                let slot: usize = (group +% bit) & mask
                if RawBuf.load<K>(kp, at: slot as u64) == key {
                    RawBuf.store<V>(vp, at: slot as u64, value)
                    return false
                }
                matchMask = matchMask & (matchMask -% 1)
            }
            let emptyMask: u32 = ctrl.eq_mask(emptyVec).movemask()
            if emptyMask != 0 {
                let slot: usize = (group +% Dictionary<K, V>.lowestBitIndex(emptyMask)) & mask
                RawBuf.store<K>(kp, at: slot as u64, key)
                RawBuf.store<V>(vp, at: slot as u64, value)
                Dictionary<K, V>.setCtrl(cp, slot: slot, bucketCount: bucketCount, tag: tag)
                return true
            }
            group = (group +% 16) & mask
        }
        false
    }

    private fun rehashInto(
        self,
        _ nkp: u64,
        _ nvp: u64,
        _ ncp: u64,
        oldCapacity: usize,
        newCapacity: usize,
        newMask: usize,
        seed: u64
    ) {
        for i in 0..(newCapacity +% 16) { RawBuf.store_u8(ncp, at: i as u64, 0x80) }
        for i in 0..oldCapacity {
            if (RawBuf.load_u8(self.ctrlPtr, at: i as u64) & 0x80) == 0 {
                let k: K = RawBuf.load<K>(self.keysPtr, at: i as u64)
                let v: V = RawBuf.load<V>(self.valuesPtr, at: i as u64)
                let _inserted: bool = Dictionary<K, V>.insertRaw(nkp, nvp, ncp, mask: newMask, seed: seed, key: k, value: v)
            }
        }
    }

    private fun grow(mut self) {
        let oldCapacity: usize = self.ctrlPtr == 0 ? 0 : (self.bucketMask +% 1)
        if oldCapacity >= 16_777_216 { return }
        let newCapacity: usize = oldCapacity < 16 ? 16 : (oldCapacity * 2)
        let newMask: usize = newCapacity - 1
        let kBytes: u64 = Dictionary<K, V>.checkedAllocBytes(newCapacity, stride: RawBuf.elem_size<K>())
        let vBytes: u64 = Dictionary<K, V>.checkedAllocBytes(newCapacity, stride: RawBuf.elem_size<V>())
        if kBytes == 0 || vBytes == 0 { return }
        let nkp: u64 = RawBuf.alloc(bytes: kBytes)
        let nvp: u64 = RawBuf.alloc(bytes: vBytes)
        let ncp: u64 = RawBuf.alloc(bytes: (newCapacity +% 16) as u64)
        if nkp == 0 || nvp == 0 || ncp == 0 {
            Dictionary<K, V>.freeBuffers(nkp, nvp, ncp)
            return
        }
        let nextSeed: u64 = self.ctrlPtr == 0
            ? (nkp ^ (nvp << 13) ^ (ncp >> 7) ^ 0x9e3779b97f4a7c15)
            : self.hashSeed
        self.rehashInto(nkp, nvp, ncp, oldCapacity: oldCapacity, newCapacity: newCapacity, newMask: newMask, seed: nextSeed)
        Dictionary<K, V>.freeBuffers(self.keysPtr, self.valuesPtr, self.ctrlPtr)
        self.keysPtr = nkp; self.valuesPtr = nvp; self.ctrlPtr = ncp; self.bucketMask = newMask; self.hashSeed = nextSeed
    }

    /// Inserts or updates `key -> value`, updating existing keys in place without spurious rehash,
    /// and auto-rehashing only when inserting a new key would exceed 87.5% SwissTable load!
    pub fun set(mut self, _ key: K, _ value: V) {
        if self.ctrlPtr != 0 {
            let bucketCount: usize = self.bucketMask +% 1
            let existing: usize = Dictionary<K, V>.findSlot(self.keysPtr, self.ctrlPtr, mask: self.bucketMask, seed: self.hashSeed, key: key)
            if existing < bucketCount {
                RawBuf.store<V>(self.valuesPtr, at: existing as u64, value)
                return
            }
        }
        let bucketCount: usize = self.ctrlPtr == 0 ? 0 : (self.bucketMask +% 1)
        if bucketCount == 0 || (self.entryCount +% 1) *% 8 >= bucketCount *% 7 { self.grow() }
        if self.ctrlPtr == 0 { return }
        if Dictionary<K, V>.insertRaw(self.keysPtr, self.valuesPtr, self.ctrlPtr, mask: self.bucketMask, seed: self.hashSeed, key: key, value: value) {
            self.entryCount = self.entryCount +% 1
        }
    }

    /// Returns `true` if `key` is present in this `Dictionary<K, V>`.
    pub fun contains(self, _ key: K) -> bool {
        if self.ctrlPtr == 0 { return false }
        let bucketCount: usize = self.bucketMask +% 1
        Dictionary<K, V>.findSlot(self.keysPtr, self.ctrlPtr, mask: self.bucketMask, seed: self.hashSeed, key: key) < bucketCount
    }

    /// Looks up `key`, returning a tagged optional `V?` (`nil` when absent, distinguishing missing keys from stored `0`!).
    pub fun get(self, _ key: K) -> V? {
        if self.ctrlPtr == 0 { return nil }
        let bucketCount: usize = self.bucketMask +% 1
        let slot: usize = Dictionary<K, V>.findSlot(self.keysPtr, self.ctrlPtr, mask: self.bucketMask, seed: self.hashSeed, key: key)
        if slot < bucketCount { return RawBuf.load<V>(self.valuesPtr, at: slot as u64) }
        nil
    }

    /// Looks up `key`, returning the stored value (or `0` cast to `V` if absent).
    pub subscript(self, _ key: K) -> V {
        if self.ctrlPtr == 0 { return 0 as V }
        let bucketCount: usize = self.bucketMask +% 1
        let slot: usize = Dictionary<K, V>.findSlot(self.keysPtr, self.ctrlPtr, mask: self.bucketMask, seed: self.hashSeed, key: key)
        slot < bucketCount ? RawBuf.load<V>(self.valuesPtr, at: slot as u64) : (0 as V)
    }

    /// Subscript setter (`dictionary[key] = value`).
    pub subscript(mut self, _ key: K, _ value: V) {
        self.set(key, value)
    }

    /// Consumes this linear `Dictionary<K, V>` and frees all backing heap buffers.
    pub fun release(move self) {
        Dictionary<K, V>.freeBuffers(self.keysPtr, self.valuesPtr, self.ctrlPtr)
    }
}

suite "Simd16 SwissTable Dictionary" {
    test "All 6 empty forms, capacity init, [k: v] literal, Simd16 16-way probing & 87.5% auto-rehash" {
        var d1 = Dictionary<u64, u64>.empty()
        var d2 = Dictionary<u64, u64>.empty
        var d3 = Dictionary<u64, u64>()
        var d4: [u64: u64] = .()
        var d5: [u64: u64] = [:]
        var d6 = [u64: u64]()
        var d7 = [u64: u64](capacity: 32)
        d1[1] = 11; d2[2] = 22; d3[3] = 33; d4[4] = 44; d5[5] = 55; d7[7] = 77
        for i in 1..=50 { d6[i as u64] = (i as u64) *% 10 }

        var scores: [u64: u64] = [1: 100, 2: 250, 3: 500]
        scores[2] = 275

        d1[1] == 11 && d2[2] == 22 && d3[3] == 33 && d4[4] == 44 && d5[5] == 55
            && d7.capacity >= 32 && d7[7] == 77
            && d6.count == 50 && !d6.isEmpty && d6.capacity >= 64
            && d6[1] == 10 && d6[50] == 500 && !d6.contains(999)
            && scores.count == 3 && scores[1] == 100 && scores[2] == 275 && scores[3] == 500
    }
}
