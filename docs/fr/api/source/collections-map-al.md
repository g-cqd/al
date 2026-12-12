# collections/map.al · Source · al

> Syntax-highlighted source code for al.std.collections.map (collections/map.al) with line anchors and clickable API links.

[Retour](https://g-cqd.github.io/al/fr/api)

[Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

Guides

- [Tous les guides](https://g-cqd.github.io/al/fr/guides)
- [First Steps](https://g-cqd.github.io/al/fr/guides/01-getting-started)
- [Data: Structs & Enums](https://g-cqd.github.io/al/fr/guides/02-structs-and-enums)
- [Collections & Errors](https://g-cqd.github.io/al/fr/guides/03-errors-and-collections)
- [Memory Without Headaches](https://g-cqd.github.io/al/fr/guides/04-memory-model)
- [Protocols & Functional Style](https://g-cqd.github.io/al/fr/guides/05-protocols-and-fp)
- [KeyPaths, Builders & Metaprogramming](https://g-cqd.github.io/al/fr/guides/06-metaprogramming-and-dsls)
- [Contracts, Proofs & Reflection](https://g-cqd.github.io/al/fr/guides/07-verification-and-reflection)
- [SIMD, Constant-Time & WebAssembly](https://g-cqd.github.io/al/fr/guides/08-simd-and-wasm)
- [Actors & Native Hot Reload](https://g-cqd.github.io/al/fr/guides/09-actors-and-hot-reload)
- [Backends, Linking & Packages](https://g-cqd.github.io/al/fr/guides/10-backends-linking-packages)
- [Syntax Highlighting & Tooling](https://g-cqd.github.io/al/fr/guides/11-syntax-highlighting)
- [Concurrency, Sync, Native FFI & Testing](https://g-cqd.github.io/al/fr/guides/12-concurrency-sync-and-testing)
- [Documentation Format & API Site Generation](https://g-cqd.github.io/al/fr/guides/13-documentation-format)

Référence

- [Standard Library API](https://g-cqd.github.io/al/fr/api)
- [Architecture](https://g-cqd.github.io/al/fr/architecture)

Navigation

Guides

- [Tous les guides](https://g-cqd.github.io/al/fr/guides)
- [First Steps](https://g-cqd.github.io/al/fr/guides/01-getting-started)
- [Data: Structs & Enums](https://g-cqd.github.io/al/fr/guides/02-structs-and-enums)
- [Collections & Errors](https://g-cqd.github.io/al/fr/guides/03-errors-and-collections)
- [Memory Without Headaches](https://g-cqd.github.io/al/fr/guides/04-memory-model)
- [Protocols & Functional Style](https://g-cqd.github.io/al/fr/guides/05-protocols-and-fp)
- [KeyPaths, Builders & Metaprogramming](https://g-cqd.github.io/al/fr/guides/06-metaprogramming-and-dsls)
- [Contracts, Proofs & Reflection](https://g-cqd.github.io/al/fr/guides/07-verification-and-reflection)
- [SIMD, Constant-Time & WebAssembly](https://g-cqd.github.io/al/fr/guides/08-simd-and-wasm)
- [Actors & Native Hot Reload](https://g-cqd.github.io/al/fr/guides/09-actors-and-hot-reload)
- [Backends, Linking & Packages](https://g-cqd.github.io/al/fr/guides/10-backends-linking-packages)
- [Syntax Highlighting & Tooling](https://g-cqd.github.io/al/fr/guides/11-syntax-highlighting)
- [Concurrency, Sync, Native FFI & Testing](https://g-cqd.github.io/al/fr/guides/12-concurrency-sync-and-testing)
- [Documentation Format & API Site Generation](https://g-cqd.github.io/al/fr/guides/13-documentation-format)

Référence

- [Standard Library API](https://g-cqd.github.io/al/fr/api)
- [Architecture](https://g-cqd.github.io/al/fr/architecture)

1. [Accueil](https://g-cqd.github.io/al/fr/)
2. [API](https://g-cqd.github.io/al/fr/api)
3. collections/map.al

SOURCE · al.std.collections.map

## collections/map.al

Compile-time monomorphized generic open-addressing hash table (\`HashMap\<K, V>\`) with Fibonacci hashing, tombstone reuse, and typed \`throws(MapError)\`.

[← Back to al.std.collections.map API](https://g-cqd.github.io/al/fr/api/al-std-collections-map)· [View collections/map.al on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/collections/map.al)

Jump to definition

[MapError :5](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L5) [HashMap :15](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L15)

```al
/// Compile-time monomorphized generic open-addressing hash table (`HashMap<K, V>`) with Fibonacci hashing, tombstone reuse, and typed `throws(MapError)`.
mod al.std.collections.map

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
pub struct HashMap<K, V> {
    let mask: usize
    var count: usize

    /// Creates a table descriptor for a power-of-two capacity `cap = mask + 1`.
    pub fun create(mask: usize) -> HashMap<K, V> {
        HashMap<K, V>(mask: mask, count: 0)
    }

    /// Computes an in-bounds slot index `[0, mask]` for a power-of-two capacity.
    pub fun slot_index(_ hash: u64, cap_mask: usize) -> usize
    spec {
        requires cap_mask <= 1_000_000_000
        ensures  result <= cap_mask
    } {
        (hash as usize) & cap_mask
    }

    /// SplitMix64 / Fibonacci 64-bit mixing hash over any integer key converted to `u64`.
    pub fun hash_key(_ key: K) -> u64 {
        let k64: u64 = key as u64
        let mixed: u64 = (k64 ^ (k64 >> 30)) *% 0xBF58476D1CE4E5B9
        let mixed2: u64 = (mixed ^ (mixed >> 27)) *% 0x94D049BB133111EB
        mixed2 ^ (mixed2 >> 31)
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
    ) throws(MapError) {
        let cap: usize = self.mask + 1
        if cap > keys.len || cap > vals.len || cap > states.len { throw MapError.table_full }
        let start: usize = HashMap<K, V>.slot_index(HashMap<K, V>.hash_key(key), cap_mask: self.mask)
        var first_tomb: usize = cap
        for step in 0..cap {
            let idx: usize = (start + step) & self.mask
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
    ) throws(MapError) -> V {
        let cap: usize = self.mask + 1
        if cap > keys.len || cap > vals.len || cap > states.len { throw MapError.key_not_found }
        let start: usize = HashMap<K, V>.slot_index(HashMap<K, V>.hash_key(key), cap_mask: self.mask)
        for step in 0..cap {
            let idx: usize = (start + step) & self.mask
            let st: u8 = states[idx]
            if st == 0 { throw MapError.key_not_found }
            if st == 1 && keys[idx] == key { return vals[idx] }
        }
        throw MapError.key_not_found
    }

    /// Removes `key` via tombstone (`2`), returning `true` if the key existed.
    pub fun remove(mut self, _ keys: Span<K>, mut states: Span<u8>, key: K) -> bool {
        let cap: usize = self.mask + 1
        if cap > keys.len || cap > states.len { return false }
        let start: usize = HashMap<K, V>.slot_index(HashMap<K, V>.hash_key(key), cap_mask: self.mask)
        for step in 0..cap {
            let idx: usize = (start + step) & self.mask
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
        let idx: usize = HashMap<u64, u64>.slot_index(HashMap<u64, u64>.hash_key(0xCAFEBABE), cap_mask: m as usize)
        idx <= (m as usize)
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

```

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette
