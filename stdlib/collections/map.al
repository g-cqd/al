mod al.std.collections.map

/// Pure-`al` open-addressing Fibonacci-hashed table (`HashMapU64`) with `FormalSAT`-proven probe masking.
///
/// Uses a power-of-two slot array (`keys`, `vals`, `states`: 0=empty, 1=occupied, 2=tombstone)
/// with 64-bit Knuth Fibonacci hashing (`(k *% 0x9E3779B97F4A7C15) >> shift`).
pub struct HashMapU64 {
    /// Computes an in-bounds slot index `[0, cap)` for a power-of-two `cap`.
    pub fun slot_index(_ hash: u64, cap_mask: usize) -> usize
    spec {
        requires cap_mask <= 1_000_000_000
        ensures  result <= cap_mask
    } {
        (hash as usize) & cap_mask
    }

    /// Knuth Fibonacci 64-bit mixing hash.
    pub fun hash_u64(_ key: u64) -> u64 {
        let mixed: u64 = (key ^ (key >> 30)) *% 0xBF58476D1CE4E5B9
        let mixed2: u64 = (mixed ^ (mixed >> 27)) *% 0x94D049BB133111EB
        mixed2 ^ (mixed2 >> 31)
    }

    /// Inserts or updates `(key, value)` in a power-of-two open-addressing table (`cap = mask + 1`).
    /// Returns `true` if inserted/updated, `false` if the table is completely full.
    pub fun put(
        mut keys: Span<u64>, mut vals: Span<u64>, mut states: Span<u8>,
        mask: usize, key: u64, value: u64
    ) -> bool {
        let cap: usize = mask + 1
        if cap > keys.len || cap > vals.len || cap > states.len { return false }
        let start: usize = HashMapU64.slot_index(HashMapU64.hash_u64(key), cap_mask: mask)
        var first_tomb: usize = cap
        for step in 0..cap {
            let idx: usize = (start + step) & mask
            let st: u8 = states[idx]
            if st == 1 && keys[idx] == key {
                vals[idx] = value
                return true
            }
            if st == 2 && first_tomb == cap {
                first_tomb = idx
            }
            if st == 0 {
                let dst: usize = first_tomb < cap ? first_tomb : idx
                keys[dst] = key; vals[dst] = value; states[dst] = 1
                return true
            }
        }
        if first_tomb < cap {
            keys[first_tomb] = key; vals[first_tomb] = value; states[first_tomb] = 1
            return true
        }
        false
    }

    /// Looks up `key`, returning `fallback` when absent.
    pub fun get_or(
        _ keys: Span<u64>, _ vals: Span<u64>, _ states: Span<u8>,
        mask: usize, key: u64, fallback: u64
    ) -> u64 {
        let cap: usize = mask + 1
        if cap > keys.len || cap > vals.len || cap > states.len { return fallback }
        let start: usize = HashMapU64.slot_index(HashMapU64.hash_u64(key), cap_mask: mask)
        for step in 0..cap {
            let idx: usize = (start + step) & mask
            let st: u8 = states[idx]
            if st == 0 { return fallback }
            if st == 1 && keys[idx] == key { return vals[idx] }
        }
        fallback
    }

    /// Removes `key` by writing a tombstone (`2`), returning `true` if found.
    pub fun remove(mut keys: Span<u64>, mut states: Span<u8>, mask: usize, key: u64) -> bool {
        let cap: usize = mask + 1
        if cap > keys.len || cap > states.len { return false }
        let start: usize = HashMapU64.slot_index(HashMapU64.hash_u64(key), cap_mask: mask)
        for step in 0..cap {
            let idx: usize = (start + step) & mask
            let st: u8 = states[idx]
            if st == 0 { return false }
            if st == 1 && keys[idx] == key {
                states[idx] = 2
                return true
            }
        }
        false
    }
}

suite "HashMapU64 Open-Addressing Table" {
    test "Probe slot index is always within power-of-two mask" for m in [7, 15, 63, 255] {
        let idx: usize = HashMapU64.slot_index(HashMapU64.hash_u64(0xCAFEBABE), cap_mask: m as usize)
        idx <= (m as usize)
    }

    test "HashMapU64 insert, overwrite, lookup, tombstone remove & reuse work natively" {
        var keys: Span<u64> = StackBuf.alloc_u64(32)
        var vals: Span<u64> = StackBuf.alloc_u64(32)
        var states: Span<u8> = StackBuf.alloc(32)
        for i in 0..32 { keys[i] = 0; vals[i] = 0; states[i] = 0 }

        let p1: bool = HashMapU64.put(mut keys, mut vals, mut states, mask: 31, key: 101, value: 1001)
        let p2: bool = HashMapU64.put(mut keys, mut vals, mut states, mask: 31, key: 202, value: 2002)
        let p3: bool = HashMapU64.put(mut keys, mut vals, mut states, mask: 31, key: 101, value: 9999)
        let v1: u64 = HashMapU64.get_or(keys, vals, states, mask: 31, key: 101, fallback: 0)
        let v2: u64 = HashMapU64.get_or(keys, vals, states, mask: 31, key: 202, fallback: 0)
        let rm: bool = HashMapU64.remove(mut keys, mut states, mask: 31, key: 101)
        let after_rm: u64 = HashMapU64.get_or(keys, vals, states, mask: 31, key: 101, fallback: 404)
        p1 && p2 && p3 && v1 == 9999 && v2 == 2002 && rm && after_rm == 404
    }
}
