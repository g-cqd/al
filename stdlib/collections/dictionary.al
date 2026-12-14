/// Human-friendly generic hash map (`Dictionary<K, V>`, sugar `[K: V]`) with open-addressing,
/// lazy zero-allocation construction (`let d = [u64: u64]()`), automatic geometric rehashing,
/// subscript access (`d[k]`, `d[k] = v`), and automatic RAII linear cleanup at scope exit.
mod al.std.collections.dictionary

use al.std.core.ops
use al.std.core.literals

/// Linear auto-rehashing generic hash table (`Dictionary<K, V>`, type sugar `[K: V]`).
pub linear struct Dictionary<K, V>: EmptyInitializable, CapacityInitializable, Releasable, ExpressibleByDictionaryLiteral {
    type Key = K
    type Value = V
    var keysPtr: u64
    var valuesPtr: u64
    var statesPtr: u64
    var bucketMask: usize
    var entryCount: usize
    var hashSeed: u64

    /// Creates an empty `Dictionary<K, V>` with zero heap allocation (`let d = [u64: u64]()`).
    pub fun empty() -> Dictionary<K, V>
    spec {
        ensures result.entryCount == 0
        ensures result.bucketMask == 0
    } {
        Dictionary<K, V>(keysPtr: 0, valuesPtr: 0, statesPtr: 0, bucketMask: 0, entryCount: 0, hashSeed: 0x9e3779b97f4a7c15)
    }

    private fun checkedAllocBytes(_ count: usize, stride: u64) -> u64 {
        if stride == 0 || (count as u64) > (0x3FFF_FFFF_FFFF_FFFF / stride) { return 0 }
        (count as u64) * stride
    }

    private fun computeBucketCount(_ capacity: usize) -> usize
    spec {
        requires capacity <= 16_777_216
        ensures result >= 8 && result <= 33_554_432
    } {
        var bucketCount: usize = 8
        for bucketCount < capacity
        invariant bucketCount >= 8 && bucketCount <= 33_554_432
        limit 24 {
            bucketCount = bucketCount *% 2
        }
        bucketCount
    }

    /// Creates an empty `Dictionary<K, V>` pre-allocated to a power-of-two capacity `>= capacity`.
    pub fun create(capacity: usize) -> Dictionary<K, V>
    spec {
        ensures result.entryCount == 0
    } {
        if capacity > 16_777_216 {
            return Dictionary<K, V>(keysPtr: 0, valuesPtr: 0, statesPtr: 0, bucketMask: 0, entryCount: 0, hashSeed: 0x9e3779b97f4a7c15)
        }
        let bucketCount: usize = Dictionary<K, V>.computeBucketCount(capacity)
        let kBytes: u64 = Dictionary<K, V>.checkedAllocBytes(bucketCount, stride: RawBuf.elem_size<K>())
        let vBytes: u64 = Dictionary<K, V>.checkedAllocBytes(bucketCount, stride: RawBuf.elem_size<V>())
        if kBytes == 0 || vBytes == 0 {
            return Dictionary<K, V>(keysPtr: 0, valuesPtr: 0, statesPtr: 0, bucketMask: 0, entryCount: 0, hashSeed: 0x9e3779b97f4a7c15)
        }
        let kp: u64 = RawBuf.alloc(bytes: kBytes)
        let vp: u64 = RawBuf.alloc(bytes: vBytes)
        let sp: u64 = RawBuf.alloc(bytes: bucketCount as u64)
        if kp == 0 || vp == 0 || sp == 0 {
            Dictionary<K, V>.freeBuffers(kp, vp, sp)
            return Dictionary<K, V>(keysPtr: 0, valuesPtr: 0, statesPtr: 0, bucketMask: 0, entryCount: 0, hashSeed: 0x9e3779b97f4a7c15)
        }
        for i in 0..bucketCount { RawBuf.store_u8(sp, at: i as u64, 0) }
        let seed: u64 = kp ^ (vp << 13) ^ (sp >> 7) ^ 0x9e3779b97f4a7c15
        Dictionary<K, V>(keysPtr: kp, valuesPtr: vp, statesPtr: sp, bucketMask: bucketCount - 1, entryCount: 0, hashSeed: seed)
    }

    private fun mixHash(_ raw: u64, seed: u64) -> u64 {
        let s: u64 = raw ^ seed
        let x: u64 = (s ^ (s >> 30)) *% 0xbf58476d1ce4e5b9
        let y: u64 = (x ^ (x >> 27)) *% 0x94d049bb133111eb
        y ^ (y >> 31) ^ seed
    }

    /// Returns the number of entries currently stored in this `Dictionary<K, V>`.
    pub fun count(self) -> usize
    spec { ensures result == self.entryCount } { self.entryCount }

    /// Returns `true` when this `Dictionary<K, V>` contains zero entries.
    pub fun isEmpty(self) -> bool
    spec { ensures result == (self.entryCount == 0) } { self.entryCount == 0 }

    /// Returns the current backing bucket count (`0` until first insertion on lazy `empty()`).
    pub fun capacity(self) -> usize { self.statesPtr == 0 ? 0 : (self.bucketMask +% 1) }

    private fun insertRaw(
        _ kp: u64, _ vp: u64, _ sp: u64, mask: usize, seed: u64, key: K, value: V
    ) -> bool {
        let bucketCount: usize = mask +% 1
        let start: usize = (Dictionary<K, V>.mixHash(key as u64, seed: seed) as usize) & mask
        for step in 0..bucketCount {
            let slot: usize = (start +% step) & mask
            let state: u8 = RawBuf.load_u8(sp, at: slot as u64)
            if state == 0 {
                RawBuf.store<K>(kp, at: slot as u64, key)
                RawBuf.store<V>(vp, at: slot as u64, value)
                RawBuf.store_u8(sp, at: slot as u64, 1)
                return true
            }
            if state == 1 && RawBuf.load<K>(kp, at: slot as u64) == key {
                RawBuf.store<V>(vp, at: slot as u64, value)
                return false
            }
        }
        false
    }

    private fun freeBuffers(_ kp: u64, _ vp: u64, _ sp: u64) {
        if kp != 0 { RawBuf.free(kp) }
        if vp != 0 { RawBuf.free(vp) }
        if sp != 0 { RawBuf.free(sp) }
    }

    private fun rehashInto(
        self,
        _ nkp: u64,
        _ nvp: u64,
        _ nsp: u64,
        oldCapacity: usize,
        newCapacity: usize,
        newMask: usize,
        seed: u64
    ) {
        for i in 0..newCapacity { RawBuf.store_u8(nsp, at: i as u64, 0) }
        for i in 0..oldCapacity {
            if RawBuf.load_u8(self.statesPtr, at: i as u64) == 1 {
                let k: K = RawBuf.load<K>(self.keysPtr, at: i as u64)
                let v: V = RawBuf.load<V>(self.valuesPtr, at: i as u64)
                let _inserted: bool = Dictionary<K, V>.insertRaw(nkp, nvp, nsp, mask: newMask, seed: seed, key: k, value: v)
            }
        }
    }

    private fun grow(mut self) {
        let oldCapacity: usize = self.statesPtr == 0 ? 0 : (self.bucketMask +% 1)
        if oldCapacity >= 16_777_216 { return }
        let newCapacity: usize = oldCapacity < 8 ? 8 : (oldCapacity * 2)
        let newMask: usize = newCapacity - 1
        let kBytes: u64 = Dictionary<K, V>.checkedAllocBytes(newCapacity, stride: RawBuf.elem_size<K>())
        let vBytes: u64 = Dictionary<K, V>.checkedAllocBytes(newCapacity, stride: RawBuf.elem_size<V>())
        if kBytes == 0 || vBytes == 0 { return }
        let nkp: u64 = RawBuf.alloc(bytes: kBytes)
        let nvp: u64 = RawBuf.alloc(bytes: vBytes)
        let nsp: u64 = RawBuf.alloc(bytes: newCapacity as u64)
        if nkp == 0 || nvp == 0 || nsp == 0 {
            Dictionary<K, V>.freeBuffers(nkp, nvp, nsp)
            return
        }
        let nextSeed: u64 = self.statesPtr == 0
            ? (nkp ^ (nvp << 13) ^ (nsp >> 7) ^ 0x9e3779b97f4a7c15)
            : self.hashSeed
        self.rehashInto(nkp, nvp, nsp, oldCapacity: oldCapacity, newCapacity: newCapacity, newMask: newMask, seed: nextSeed)
        Dictionary<K, V>.freeBuffers(self.keysPtr, self.valuesPtr, self.statesPtr)
        self.keysPtr = nkp; self.valuesPtr = nvp; self.statesPtr = nsp; self.bucketMask = newMask; self.hashSeed = nextSeed
    }

    /// Inserts or updates `key -> value`, lazily allocating and auto-rehashing at ~70% load.
    pub fun set(mut self, _ key: K, _ value: V) {
        let bucketCount: usize = self.statesPtr == 0 ? 0 : (self.bucketMask +% 1)
        if bucketCount == 0 || (self.entryCount +% 1) *% 10 >= bucketCount *% 7 { self.grow() }
        if self.statesPtr == 0 { return }
        if Dictionary<K, V>.insertRaw(self.keysPtr, self.valuesPtr, self.statesPtr, mask: self.bucketMask, seed: self.hashSeed, key: key, value: value) {
            self.entryCount = self.entryCount +% 1
        }
    }

    /// Returns `true` if `key` is present in this `Dictionary<K, V>`.
    pub fun contains(self, _ key: K) -> bool {
        if self.statesPtr == 0 { return false }
        let bucketCount: usize = self.bucketMask +% 1
        let start: usize = (Dictionary<K, V>.mixHash(key as u64, seed: self.hashSeed) as usize) & self.bucketMask
        for step in 0..bucketCount {
            let slot: usize = (start +% step) & self.bucketMask
            let state: u8 = RawBuf.load_u8(self.statesPtr, at: slot as u64)
            if state == 0 { return false }
            if state == 1 && RawBuf.load<K>(self.keysPtr, at: slot as u64) == key { return true }
        }
        false
    }

    /// Looks up `key`, returning the stored value (or `0` cast to `V` if absent).
    pub subscript(self, _ key: K) -> V {
        if self.statesPtr == 0 { return 0 as V }
        let bucketCount: usize = self.bucketMask +% 1
        let start: usize = (Dictionary<K, V>.mixHash(key as u64, seed: self.hashSeed) as usize) & self.bucketMask
        for step in 0..bucketCount {
            let slot: usize = (start +% step) & self.bucketMask
            let state: u8 = RawBuf.load_u8(self.statesPtr, at: slot as u64)
            if state == 0 { return 0 as V }
            if state == 1 && RawBuf.load<K>(self.keysPtr, at: slot as u64) == key {
                return RawBuf.load<V>(self.valuesPtr, at: slot as u64)
            }
        }
        0 as V
    }

    /// Subscript setter (`dictionary[key] = value`).
    pub subscript(mut self, _ key: K, _ value: V) {
        self.set(key, value)
    }

    /// Consumes this linear `Dictionary<K, V>` and frees all backing heap buffers.
    pub fun release(move self) {
        if self.keysPtr != 0 { RawBuf.free(self.keysPtr) }
        if self.valuesPtr != 0 { RawBuf.free(self.valuesPtr) }
        if self.statesPtr != 0 { RawBuf.free(self.statesPtr) }
    }
}

suite "Dictionary" {
    test "All 6 empty construction forms, capacity init, literal [k: v], subscript read/write & auto-rehash" {
        var d1 = Dictionary<u64, u64>.empty()
        var d2 = Dictionary<u64, u64>.empty
        var d3 = Dictionary<u64, u64>()
        var d4: [u64: u64] = .()
        var d5: [u64: u64] = [:]
        var d6 = [u64: u64]()
        var d7 = [u64: u64](capacity: 32)
        d1[1] = 11; d2[2] = 22; d3[3] = 33; d4[4] = 44; d5[5] = 55; d7[7] = 77
        for i in 1..=35 { d6[i as u64] = (i as u64) *% 10 }

        var scores: [u64: u64] = [1: 100, 2: 250, 3: 500]
        scores[2] = 275

        d1[1] == 11 && d2[2] == 22 && d3[3] == 33 && d4[4] == 44 && d5[5] == 55
            && d7.capacity >= 32 && d7[7] == 77
            && d6.count == 35 && !d6.isEmpty && d6.capacity >= 64
            && d6[1] == 10 && d6[35] == 350 && !d6.contains(999)
            && scores.count == 3 && scores[1] == 100 && scores[2] == 275 && scores[3] == 500
    }
}
