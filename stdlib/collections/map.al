/// Compile-time monomorphized generic open-addressing hash table (`HashMap<K, V>`) with keyed SipHash-1-3 hashing, tombstone reuse, and typed `throws(MapError)`.
mod al.std.collections.map

use al.std.crypto.constant_time
use al.std.crypto.siphash

/// Fills `buf[0..count]` with OS randomness (`len <= 256`); returns `0` on success (macOS 10.12+, Linux glibc 2.25+).
native fun getentropy(mut buf: Span<u8>, _ len: usize) -> i32

/// Typed error domain for generic open-addressing [[HashMap]] operations.
pub enum MapError {
    case tableFull
    case keyNotFound
    case invalidMask
}

/// Pure-`al` compile-time monomorphized generic open-addressing hash table (`HashMap<K, V>`)
/// with `FormalSAT`-proven power-of-two probe masking and zero-cost typed `throws(MapError)`.
///
/// Uses a power-of-two backing triplet `(keys: Span<K>, vals: Span<V>, states: Span<u8>)`
/// where `states[i]` is `0` (empty), `1` (occupied), or `2` (tombstone).
///
/// Keys are hashed with SipHash-1-3 under a per-table random 128-bit key, so an attacker who
/// chooses the keys cannot force them into one probe chain (HashDoS).
pub struct HashMap<K, V> {
    let mask: usize
    var count: usize
    let seed0: u64
    let seed1: u64

    /// Creates a table for a power-of-two capacity `cap = mask + 1`, keyed with fresh OS randomness.
    ///
    /// If the OS refuses randomness (not observed on supported platforms) the table falls back to a
    /// fixed key and is then no longer HashDoS-resistant.
    pub fun create(mask: usize) -> HashMap<K, V>
    spec {
        requires mask <= 1_000_000_000 && (mask & (mask +% 1)) == 0
        ensures  result.mask == mask
        ensures  result.count == 0
    } {
        var seed = Span<u8>(capacity: 16)
        for i in 0..16 { seed[i] = 0 }
        let rc: i32 = getentropy(mut seed, 16)
        let k0: u64 = rc == 0 ? SipHash.loadLE64(seed, at: 0) : 0x9e3779b97f4a7c15
        let k1: u64 = rc == 0 ? SipHash.loadLE64(seed, at: 8) : 0xbf58476d1ce4e5b9
        ConstantTime.wipe(mut seed)
        HashMap<K, V>(mask: mask, count: 0, seed0: k0, seed1: k1)
    }

    /// Creates a table with an explicit hashing key (reproducible tests, persisted layouts).
    pub fun createSeeded(mask: usize, k0: u64, k1: u64) -> HashMap<K, V>
    spec {
        requires mask <= 1_000_000_000 && (mask & (mask +% 1)) == 0
        ensures  result.mask == mask
        ensures  result.count == 0
        ensures  result.seed0 == k0 && result.seed1 == k1
    } {
        HashMap<K, V>(mask: mask, count: 0, seed0: k0, seed1: k1)
    }

    /// Computes an in-bounds slot index `[0, mask]` for a power-of-two capacity.
    pub fun slotIndex(_ hash: u64, capacityMask: usize) -> usize
    spec {
        requires capacityMask <= 1_000_000_000 && (capacityMask & (capacityMask +% 1)) == 0
        ensures  result <= capacityMask
    } {
        (hash as usize) & capacityMask
    }

    /// Keyed SipHash-1-3 hash of an integer key under this table's key.
    pub fun hashOf(self, _ key: K) -> u64 {
        SipHash.hash13U64(k0: self.seed0, k1: self.seed1, key as u64)
    }

    private fun checkValidAndFit(self, keysLen: usize, valsLen: usize, statesLen: usize) throws(MapError) {
        if (self.mask & (self.mask +% 1)) != 0 { throw .invalidMask }
        let cap: usize = self.mask +% 1
        if cap > keysLen || cap > valsLen || cap > statesLen { throw .tableFull }
    }

    /// Inserts or overwrites `(key, value)` in the table, throwing `MapError.tableFull` if saturated
    /// or `MapError.invalidMask` if `self.mask + 1` is not a power of two.
    pub fun put(
        mut self, mut keys: Span<K>, mut vals: Span<V>, mut states: Span<u8>,
        key: K, value: V
    ) throws(MapError)
    spec {
        requires self.mask <= 1_000_000_000 && (self.mask & (self.mask +% 1)) == 0
        requires self.count <= 1_000_000_000
        requires self.mask + 1 <= keys.count && self.mask + 1 <= vals.count && self.mask + 1 <= states.count
    } {
        try self.checkValidAndFit(keysLen: keys.count, valsLen: vals.count, statesLen: states.count)
        let cap: usize = self.mask + 1
        let start: usize = HashMap<K, V>.slotIndex(self.hashOf(key), capacityMask: self.mask)
        var firstTombstone: usize = cap
        for step in 0..cap {
            let idx: usize = (start +% step) & self.mask
            let st: u8 = states[idx]
            if st == 1 && keys[idx] == key { vals[idx] = value; return }
            if st == 2 && firstTombstone == cap { firstTombstone = idx }
            if st == 0 {
                let dst: usize = firstTombstone < cap ? firstTombstone : idx
                keys[dst] = key; vals[dst] = value; states[dst] = 1
                self.count = self.count +% 1
                return
            }
        }
        if firstTombstone < cap {
            keys[firstTombstone] = key; vals[firstTombstone] = value; states[firstTombstone] = 1
            self.count = self.count +% 1
            return
        }
        throw .tableFull
    }

    /// Looks up `key`, throwing `MapError.key_not_found` when absent.
    ///
    /// @throws MapError `key_not_found` when `key` is not in the table.
    pub fun get(
        self, _ keys: Span<K>, _ vals: Span<V>, _ states: Span<u8>, key: K
    ) throws(MapError) -> V
    spec {
        requires self.mask <= 1_000_000_000 && (self.mask & (self.mask +% 1)) == 0
        requires self.mask + 1 <= keys.count && self.mask + 1 <= vals.count && self.mask + 1 <= states.count
    } {
        if (self.mask & (self.mask +% 1)) != 0 { throw .invalidMask }
        let cap: usize = self.mask + 1
        if cap > keys.count || cap > vals.count || cap > states.count { throw .keyNotFound }
        let start: usize = HashMap<K, V>.slotIndex(self.hashOf(key), capacityMask: self.mask)
        for step in 0..cap {
            let idx: usize = (start +% step) & self.mask
            let st: u8 = states[idx]
            if st == 0 { throw .keyNotFound }
            if st == 1 && keys[idx] == key { return vals[idx] }
        }
        throw .keyNotFound
    }

    /// Removes `key` via tombstone (`2`), returning `true` if the key existed.
    pub fun remove(mut self, _ keys: Span<K>, mut states: Span<u8>, key: K) -> bool
    spec {
        requires self.mask <= 1_000_000_000 && (self.mask & (self.mask +% 1)) == 0
        requires self.mask + 1 <= keys.count && self.mask + 1 <= states.count
    } {
        if (self.mask & (self.mask +% 1)) != 0 { return false }
        let cap: usize = self.mask + 1
        if cap > keys.count || cap > states.count { return false }
        let start: usize = HashMap<K, V>.slotIndex(self.hashOf(key), capacityMask: self.mask)
        for step in 0..cap {
            let idx: usize = (start +% step) & self.mask
            let st: u8 = states[idx]
            if st == 0 { return false }
            if st == 1 && keys[idx] == key {
                states[idx] = 2
                if self.count > 0 { self.count -= 1 }
                return true
            }
        }
        false
    }
}

suite "Generic HashMap<K, V> Monomorphization & Typed throws(MapError)" {
    test "HashMap<u64, u64> probe slot index is always within power-of-two mask" for m in [7, 15, 63, 255] {
        let probe: HashMap<u64, u64> = HashMap<u64, u64>.create(mask: m as usize)
        let idx: usize = HashMap<u64, u64>.slotIndex(probe.hashOf(0xCAFEBABE), capacityMask: m as usize)
        idx <= (m as usize)
    }

    test "seeded tables hash identically and differently keyed tables do not" {
        let a: HashMap<u64, u64> = HashMap<u64, u64>.createSeeded(mask: 63, k0: 1, k1: 2)
        let b: HashMap<u64, u64> = HashMap<u64, u64>.createSeeded(mask: 63, k0: 1, k1: 2)
        let c: HashMap<u64, u64> = HashMap<u64, u64>.createSeeded(mask: 63, k0: 3, k1: 4)
        let r1: HashMap<u64, u64> = HashMap<u64, u64>.create(mask: 63)
        let r2: HashMap<u64, u64> = HashMap<u64, u64>.create(mask: 63)
        a.hashOf(42) == b.hashOf(42) && a.hashOf(42) != c.hashOf(42)
            && (r1.seed0 != r2.seed0 || r1.seed1 != r2.seed1)
    }

    throws test "Generic HashMap<u64, u64> & HashMap<u32, f32> put, get, remove & throw MapError.key_not_found" {
        var keys = Span<u64>(capacity: 32)
        var vals = Span<u64>(capacity: 32)
        var states = Span<u8>(capacity: 32)
        for i in 0..32 { keys[i] = 0; vals[i] = 0; states[i] = 0 }

        var m64: HashMap<u64, u64> = HashMap<u64, u64>.create(mask: 31)
        try m64.put(mut keys, mut vals, mut states, key: 101, value: 1001)
        try m64.put(mut keys, mut vals, mut states, key: 202, value: 2002)
        try m64.put(mut keys, mut vals, mut states, key: 101, value: 9999)
        let v1: u64 = try m64.get(keys, vals, states, key: 101)
        let v2: u64 = try m64.get(keys, vals, states, key: 202)
        let rm: bool = m64.remove(keys, mut states, key: 101)
        let missingCaught: bool = do {
            let _x: u64 = try m64.get(keys, vals, states, key: 101)
            false
        } catch err {
            switch err {
                case .keyNotFound { true }
                default { false }
            }
        }

        // Second specialization: HashMap<u32, f32>!
        var k32 = Span<u32>(capacity: 16)
        var vf = Span<f32>(capacity: 16)
        var st2 = Span<u8>(capacity: 16)
        for i in 0..16 { k32[i] = 0; vf[i] = 0.0; st2[i] = 0 }
        var m32f: HashMap<u32, f32> = HashMap<u32, f32>.create(mask: 15)
        try m32f.put(mut k32, mut vf, mut st2, key: 7, value: 3.25)
        let gotValue: f32 = try m32f.get(k32, vf, st2, key: 7)

        // Non-power-of-two mask (10) MUST fail closed with MapError.invalidMask instead of silently stranding slots!
        var badKeys = Span<u64>(capacity: 11)
        var badVals = Span<u64>(capacity: 11)
        var badStates = Span<u8>(capacity: 11)
        for i in 0..11 { badKeys[i] = 0; badVals[i] = 0; badStates[i] = 0 }
        var badMap: HashMap<u64, u64> = HashMap<u64, u64>.createSeeded(mask: 10, k0: 1, k1: 2)
        let badRejected: bool = do {
            try badMap.put(mut badKeys, mut badVals, mut badStates, key: 1, value: 1)
            false
        } catch err {
            switch err {
                case .invalidMask { true }
                default { false }
            }
        }

        v1 == 9999 && v2 == 2002 && rm && m64.count == 1 && missingCaught && gotValue == 3.25 && badRejected
    }
}
