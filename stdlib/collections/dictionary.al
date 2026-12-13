/// Human-friendly generic hash map (`Dictionary<K, V>`, sugar `[K: V]`) with open-addressing,
/// lazy zero-allocation construction (`let d = [u64: u64]()`), automatic geometric rehashing,
/// subscript access (`d[k]`, `d[k] = v`), and compile-time linear cleanup (`defer { d.release() }`).
mod al.std.collections.dictionary

use al.std.core.ops
use al.std.core.literals

/// Linear auto-rehashing generic hash table (`Dictionary<K, V>`, type sugar `[K: V]`).
pub linear struct Dictionary<K, V>: EmptyInitializable, Releasable, ExpressibleByDictionaryLiteral {
    type Key = K
    type Value = V
    var keys_ptr: u64
    var vals_ptr: u64
    var states_ptr: u64
    var mask: usize
    var len: usize

    /// Creates an empty `Dictionary<K, V>` with zero heap allocation (`let d = [u64: u64]()`).
    pub fun empty() -> Dictionary<K, V>
    spec {
        ensures result.len == 0
        ensures result.mask == 0
    } {
        Dictionary<K, V>(keys_ptr: 0, vals_ptr: 0, states_ptr: 0, mask: 0, len: 0)
    }

    /// Creates an empty `Dictionary<K, V>` pre-allocated to a power-of-two capacity `>= capacity`.
    pub fun create(capacity: usize) -> Dictionary<K, V>
    spec {
        ensures result.len == 0
    } {
        var cap: usize = 8
        for cap < capacity limit 24 { cap = cap *% 2 }
        let kp: u64 = RawBuf.alloc(bytes: (cap as u64) *% RawBuf.elem_size<K>())
        let vp: u64 = RawBuf.alloc(bytes: (cap as u64) *% RawBuf.elem_size<V>())
        let sp: u64 = RawBuf.alloc(bytes: cap as u64)
        if kp == 0 || vp == 0 || sp == 0 {
            if kp != 0 { RawBuf.free(kp) }
            if vp != 0 { RawBuf.free(vp) }
            if sp != 0 { RawBuf.free(sp) }
            return Dictionary<K, V>(keys_ptr: 0, vals_ptr: 0, states_ptr: 0, mask: 0, len: 0)
        }
        for i in 0..cap { RawBuf.store_u8(sp, at: i as u64, 0) }
        Dictionary<K, V>(keys_ptr: kp, vals_ptr: vp, states_ptr: sp, mask: cap -% 1, len: 0)
    }

    private fun mix_hash(_ raw: u64) -> u64 {
        let x: u64 = (raw ^ (raw >> 30)) *% 0xbf58476d1ce4e5b9
        let y: u64 = (x ^ (x >> 27)) *% 0x94d049bb133111eb
        y ^ (y >> 31)
    }

    /// Returns the number of entries currently stored in this `Dictionary<K, V>`.
    pub fun count(self) -> usize
    spec { ensures result == self.len } { self.len }

    /// Returns `true` when this `Dictionary<K, V>` contains zero entries.
    pub fun is_empty(self) -> bool
    spec { ensures result == (self.len == 0) } { self.len == 0 }

    /// Returns the current backing bucket count (`0` until first insertion on lazy `empty()`).
    pub fun capacity(self) -> usize { self.states_ptr == 0 ? 0 : (self.mask +% 1) }

    private fun insert_raw(
        _ kp: u64, _ vp: u64, _ sp: u64, mask: usize, key: K, value: V
    ) -> bool {
        let cap: usize = mask +% 1
        let start: usize = (Dictionary<K, V>.mix_hash(key as u64) as usize) & mask
        for step in 0..cap {
            let slot: usize = (start +% step) & mask
            let st: u8 = RawBuf.load_u8(sp, at: slot as u64)
            if st == 0 {
                RawBuf.store<K>(kp, at: slot as u64, key)
                RawBuf.store<V>(vp, at: slot as u64, value)
                RawBuf.store_u8(sp, at: slot as u64, 1)
                return true
            }
            if st == 1 && RawBuf.load<K>(kp, at: slot as u64) == key {
                RawBuf.store<V>(vp, at: slot as u64, value)
                return false
            }
        }
        false
    }

    private fun free_buffers(_ kp: u64, _ vp: u64, _ sp: u64) {
        if kp != 0 { RawBuf.free(kp) }
        if vp != 0 { RawBuf.free(vp) }
        if sp != 0 { RawBuf.free(sp) }
    }

    private fun grow(mut self) {
        let old_cap: usize = self.states_ptr == 0 ? 0 : (self.mask +% 1)
        let new_cap: usize = old_cap < 8 ? 8 : (old_cap *% 2)
        let new_mask: usize = new_cap -% 1
        let nkp: u64 = RawBuf.alloc(bytes: (new_cap as u64) *% RawBuf.elem_size<K>())
        let nvp: u64 = RawBuf.alloc(bytes: (new_cap as u64) *% RawBuf.elem_size<V>())
        let nsp: u64 = RawBuf.alloc(bytes: new_cap as u64)
        if nkp == 0 || nvp == 0 || nsp == 0 {
            Dictionary<K, V>.free_buffers(nkp, nvp, nsp)
            return
        }
        for i in 0..new_cap { RawBuf.store_u8(nsp, at: i as u64, 0) }
        for i in 0..old_cap {
            if RawBuf.load_u8(self.states_ptr, at: i as u64) == 1 {
                let k: K = RawBuf.load<K>(self.keys_ptr, at: i as u64)
                let v: V = RawBuf.load<V>(self.vals_ptr, at: i as u64)
                let _ins: bool = Dictionary<K, V>.insert_raw(nkp, nvp, nsp, mask: new_mask, key: k, value: v)
            }
        }
        Dictionary<K, V>.free_buffers(self.keys_ptr, self.vals_ptr, self.states_ptr)
        self.keys_ptr = nkp; self.vals_ptr = nvp; self.states_ptr = nsp; self.mask = new_mask
    }

    /// Inserts or updates `key -> value`, lazily allocating and auto-rehashing at ~70% load.
    pub fun set(mut self, _ key: K, _ value: V) {
        let cap: usize = self.states_ptr == 0 ? 0 : (self.mask +% 1)
        if cap == 0 || (self.len +% 1) *% 10 >= cap *% 7 { self.grow() }
        if self.states_ptr == 0 { return }
        if Dictionary<K, V>.insert_raw(self.keys_ptr, self.vals_ptr, self.states_ptr, mask: self.mask, key: key, value: value) {
            self.len = self.len +% 1
        }
    }

    /// Returns `true` if `key` is present in this `Dictionary<K, V>`.
    pub fun contains(self, _ key: K) -> bool {
        if self.states_ptr == 0 { return false }
        let cap: usize = self.mask +% 1
        let start: usize = (Dictionary<K, V>.mix_hash(key as u64) as usize) & self.mask
        for step in 0..cap {
            let slot: usize = (start +% step) & self.mask
            let st: u8 = RawBuf.load_u8(self.states_ptr, at: slot as u64)
            if st == 0 { return false }
            if st == 1 && RawBuf.load<K>(self.keys_ptr, at: slot as u64) == key { return true }
        }
        false
    }

    /// Looks up `key`, returning the stored value (or `0` cast to `V` if absent).
    pub subscript(self, _ key: K) -> V {
        if self.states_ptr == 0 { return 0 as V }
        let cap: usize = self.mask +% 1
        let start: usize = (Dictionary<K, V>.mix_hash(key as u64) as usize) & self.mask
        for step in 0..cap {
            let slot: usize = (start +% step) & self.mask
            let st: u8 = RawBuf.load_u8(self.states_ptr, at: slot as u64)
            if st == 0 { return 0 as V }
            if st == 1 && RawBuf.load<K>(self.keys_ptr, at: slot as u64) == key {
                return RawBuf.load<V>(self.vals_ptr, at: slot as u64)
            }
        }
        0 as V
    }

    /// Subscript setter (`dict[key] = value`).
    pub subscript(mut self, _ key: K, _ val: V) {
        self.set(key, val)
    }

    /// Consumes this linear `Dictionary<K, V>` and frees all backing heap buffers.
    pub fun release(move self) {
        if self.keys_ptr != 0 { RawBuf.free(self.keys_ptr) }
        if self.vals_ptr != 0 { RawBuf.free(self.vals_ptr) }
        if self.states_ptr != 0 { RawBuf.free(self.states_ptr) }
    }
}

suite "Dictionary" {
    test "All 6 empty construction forms, literal [k: v], subscript read/write & auto-rehash" {
        var d1 = Dictionary<u64, u64>.empty()
        defer { d1.release() }
        var d2 = Dictionary<u64, u64>.empty
        defer { d2.release() }
        var d3 = Dictionary<u64, u64>()
        defer { d3.release() }
        var d4: [u64: u64] = .()
        defer { d4.release() }
        var d5: [u64: u64] = [:]
        defer { d5.release() }
        var d6 = [u64: u64]()
        defer { d6.release() }
        d1[1] = 11; d2[2] = 22; d3[3] = 33; d4[4] = 44; d5[5] = 55
        for i in 1..=35 { d6[i as u64] = (i as u64) *% 10 }

        var scores: [u64: u64] = [1: 100, 2: 250, 3: 500]
        defer { scores.release() }
        scores[2] = 275

        d1[1] == 11 && d2[2] == 22 && d3[3] == 33 && d4[4] == 44 && d5[5] == 55
            && d6.count() == 35 && d6.capacity() >= 64
            && d6[1] == 10 && d6[35] == 350 && !d6.contains(999)
            && scores.count() == 3 && scores[1] == 100 && scores[2] == 275 && scores[3] == 500
    }
}
