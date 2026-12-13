/// Compile-time monomorphized generic open-addressing hash table (`HashMap<K, V>`) with keyed SipHash-1-3 hashing, tombstone reuse, and typed `throws(MapError)`.
mod al.std.collections.map

use al.std.crypto.siphash

/// Fills `buf[0..len]` with OS randomness (`len <= 256`); returns `0` on success (macOS 10.12+, Linux glibc 2.25+).
native fun getentropy(mut buf: Span<u8>, _ len: usize) -> i32

/// Typed error domain for generic open-addressing [[HashMap]] operations.
pub enum MapError {
    case table_full
    case key_not_found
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
        ensures result.mask == mask
        ensures result.count == 0
    } {
        var seed: Span<u8> = StackBuf.alloc(16)
        for i in 0..16 { seed[i] = 0 }
        let rc: i32 = getentropy(mut seed, 16)
        let k0: u64 = rc == 0 ? SipHash.load_le64(seed, at: 0) : 0x9e3779b97f4a7c15
        let k1: u64 = rc == 0 ? SipHash.load_le64(seed, at: 8) : 0xbf58476d1ce4e5b9
        HashMap<K, V>(mask: mask, count: 0, seed0: k0, seed1: k1)
    }

    /// Creates a table with an explicit hashing key (reproducible tests, persisted layouts).
    pub fun create_seeded(mask: usize, k0: u64, k1: u64) -> HashMap<K, V>
    spec {
        ensures result.mask == mask
        ensures result.count == 0
        ensures result.seed0 == k0 && result.seed1 == k1
    } {
        HashMap<K, V>(mask: mask, count: 0, seed0: k0, seed1: k1)
    }

    /// Computes an in-bounds slot index `[0, mask]` for a power-of-two capacity.
    pub fun slot_index(_ hash: u64, cap_mask: usize) -> usize
    spec {
        requires cap_mask <= 1_000_000_000
        ensures  result <= cap_mask
    } {
        (hash as usize) & cap_mask
    }

    /// Keyed SipHash-1-3 hash of an integer key under this table's key.
    pub fun hash_of(self, _ key: K) -> u64 {
        SipHash.hash13_u64(k0: self.seed0, k1: self.seed1, key as u64)
    }

    /// Inserts or overwrites `(key, value)` in the table, throwing `MapError.table_full` if saturated.
    ///
    /// @param keys Backing key array (`len >= mask + 1`).
    /// @param vals Backing value array (`len >= mask + 1`).
    /// @param states Slot state array (`0` empty, `1` occupied, `2` tombstone).
    /// @param key Key to insert or update.
    /// @param value Value to store.
    /// @throws MapError `table_full` when no empty or tombstone slot remains.
    pub fun put(
        mut self, mut keys: Span<K>, mut vals: Span<V>, mut states: Span<u8>,
        key: K, value: V
    ) throws(MapError)
    spec {
        requires self.mask <= 1_000_000_000 && self.count <= 1_000_000_000
        requires self.mask + 1 <= keys.len && self.mask + 1 <= vals.len && self.mask + 1 <= states.len
    } {
        let cap: usize = self.mask + 1
        if cap > keys.len || cap > vals.len || cap > states.len { throw MapError.table_full }
        let start: usize = HashMap<K, V>.slot_index(self.hash_of(key), cap_mask: self.mask)
        var first_tomb: usize = cap
        for step in 0..cap {
            let idx: usize = (start +% step) & self.mask
            let st: u8 = states[idx]
            if st == 1 && keys[idx] == key {
                vals[idx] = value
                return
            }
            if st == 2 && first_tomb == cap { first_tomb = idx }
            if st == 0 {
                let dst: usize = first_tomb < cap ? first_tomb : idx
                keys[dst] = key; vals[dst] = value; states[dst] = 1
                self.count += 1
                return
            }
        }
        if first_tomb < cap {
            keys[first_tomb] = key; vals[first_tomb] = value; states[first_tomb] = 1
            self.count += 1
            return
        }
        throw MapError.table_full
    }

    /// Looks up `key`, throwing `MapError.key_not_found` when absent.
    ///
    /// @throws MapError `key_not_found` when `key` is not in the table.
    pub fun get(
        self, _ keys: Span<K>, _ vals: Span<V>, _ states: Span<u8>, key: K
    ) throws(MapError) -> V
    spec {
        requires self.mask <= 1_000_000_000
        requires self.mask + 1 <= keys.len && self.mask + 1 <= vals.len && self.mask + 1 <= states.len
    } {
        let cap: usize = self.mask + 1
        if cap > keys.len || cap > vals.len || cap > states.len { throw MapError.key_not_found }
        let start: usize = HashMap<K, V>.slot_index(self.hash_of(key), cap_mask: self.mask)
        for step in 0..cap {
            let idx: usize = (start +% step) & self.mask
            let st: u8 = states[idx]
            if st == 0 { throw MapError.key_not_found }
            if st == 1 && keys[idx] == key { return vals[idx] }
        }
        throw MapError.key_not_found
    }

    /// Removes `key` via tombstone (`2`), returning `true` if the key existed.
    pub fun remove(mut self, _ keys: Span<K>, mut states: Span<u8>, key: K) -> bool
    spec {
        requires self.mask <= 1_000_000_000
        requires self.mask + 1 <= keys.len && self.mask + 1 <= states.len
    } {
        let cap: usize = self.mask + 1
        if cap > keys.len || cap > states.len { return false }
        let start: usize = HashMap<K, V>.slot_index(self.hash_of(key), cap_mask: self.mask)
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
        let idx: usize = HashMap<u64, u64>.slot_index(probe.hash_of(0xCAFEBABE), cap_mask: m as usize)
        idx <= (m as usize)
    }

    test "seeded tables hash identically and differently keyed tables do not" {
        let a: HashMap<u64, u64> = HashMap<u64, u64>.create_seeded(mask: 63, k0: 1, k1: 2)
        let b: HashMap<u64, u64> = HashMap<u64, u64>.create_seeded(mask: 63, k0: 1, k1: 2)
        let c: HashMap<u64, u64> = HashMap<u64, u64>.create_seeded(mask: 63, k0: 3, k1: 4)
        let r1: HashMap<u64, u64> = HashMap<u64, u64>.create(mask: 63)
        let r2: HashMap<u64, u64> = HashMap<u64, u64>.create(mask: 63)
        a.hash_of(42) == b.hash_of(42) && a.hash_of(42) != c.hash_of(42)
            && (r1.seed0 != r2.seed0 || r1.seed1 != r2.seed1)
    }

    throws test "Generic HashMap<u64, u64> & HashMap<u32, f32> put, get, remove & throw MapError.key_not_found" {
        var keys: Span<u64> = StackBuf.alloc_u64(32)
        var vals: Span<u64> = StackBuf.alloc_u64(32)
        var states: Span<u8> = StackBuf.alloc(32)
        for i in 0..32 { keys[i] = 0; vals[i] = 0; states[i] = 0 }

        var m64: HashMap<u64, u64> = HashMap<u64, u64>.create(mask: 31)
        try m64.put(mut keys, mut vals, mut states, key: 101, value: 1001)
        try m64.put(mut keys, mut vals, mut states, key: 202, value: 2002)
        try m64.put(mut keys, mut vals, mut states, key: 101, value: 9999)
        let v1: u64 = try m64.get(keys, vals, states, key: 101)
        let v2: u64 = try m64.get(keys, vals, states, key: 202)
        let rm: bool = m64.remove(keys, mut states, key: 101)
        let missing_caught: bool = do {
            let _x: u64 = try m64.get(keys, vals, states, key: 101)
            false
        } catch err {
            switch err {
                case .key_not_found { true }
                default { false }
            }
        }

        // Second specialization: HashMap<u32, f32>!
        var k32: Span<u32> = StackBuf.alloc_u32(16)
        var vf: Span<f32> = StackBuf.alloc_f32(16)
        var st2: Span<u8> = StackBuf.alloc(16)
        for i in 0..16 { k32[i] = 0; vf[i] = 0.0; st2[i] = 0 }
        var m32f: HashMap<u32, f32> = HashMap<u32, f32>.create(mask: 15)
        try m32f.put(mut k32, mut vf, mut st2, key: 7, value: 3.25)
        let got_f: f32 = try m32f.get(k32, vf, st2, key: 7)

        v1 == 9999 && v2 == 2002 && rm && m64.count == 1 && missing_caught && got_f == 3.25
    }
}
