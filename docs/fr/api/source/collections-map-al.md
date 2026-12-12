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

Compile-time monomorphized generic open-addressing hash table (`HashMap<K, V>`) with Fibonacci hashing, tombstone reuse, and typed `throws(MapError)`.

[← Back to al.std.collections.map API](https://g-cqd.github.io/al/fr/api/al-std-collections-map) [View collections/map.al on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/collections/map.al)

Jump to definition

[MapError :5](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L5) [HashMap :15](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L15)

1.

/// Compile-time monomorphized generic open-addressing hash table (`HashMap<K, V>`) with Fibonacci hashing, tombstone reuse, and typed `throws(MapError)`.

2.

mod al.std.collections.map

3.
4.

/// Typed error domain for generic open-addressing [[HashMap]] operations.

5.

pub enum MapError {

6.

    case table_full

7.

    case key_not_found

8.

}

9.
10.

/// Pure-`al` compile-time monomorphized generic open-addressing hash table (`HashMap<K, V>`)

11.

/// with `FormalSAT`-proven power-of-two probe masking and zero-cost typed `throws(MapError)`.

12.

///

13.

/// Uses a power-of-two backing triplet `(keys: Span<K>, vals: Span<V>, states: Span<u8>)`

14.

/// where `states[i]` is `0` (empty), `1` (occupied), or `2` (tombstone).

15.

pub struct HashMap<K, V> {

16.

    let mask: usize

17.

    var count: usize

18.
19.

    /// Creates a table descriptor for a power-of-two capacity `cap = mask + 1`.

20.

    pub fun create(mask: usize) -> HashMap<K, V> {

21.

        HashMap<K, V>(mask: mask, count: 0)

22.

    }

23.
24.

    /// Computes an in-bounds slot index `[0, mask]` for a power-of-two capacity.

25.

    pub fun slot_index(_ hash: u64, cap_mask: usize) -> usize

26.

    spec {

27.

        requires cap_mask <= 1_000_000_000

28.

        ensures result <= cap_mask

29.

    } {

30.

        (hash as usize) & cap_mask

31.

    }

32.
33.

    /// SplitMix64 / Fibonacci 64-bit mixing hash over any integer key converted to `u64`.

34.

    pub fun hash_key(_ key: K) -> u64 {

35.

        let k64: u64 = key as u64

36.

        let mixed: u64 = (k64 ^ (k64 >> 30)) *% 0xBF58476D1CE4E5B9

37.

        let mixed2: u64 = (mixed ^ (mixed >> 27)) *% 0x94D049BB133111EB

38.

        mixed2 ^ (mixed2 >> 31)

39.

    }

40.
41.

    /// Inserts or overwrites `(key, value)` in the table, throwing `MapError.table_full` if saturated.

42.

    ///

43.

    /// @param keys Backing key array (`len >= mask + 1`).

44.

    /// @param vals Backing value array (`len >= mask + 1`).

45.

    /// @param states Slot state array (`0` empty, `1` occupied, `2` tombstone).

46.

    /// @param key Key to insert or update.

47.

    /// @param value Value to store.

48.

    /// @throws MapError `table_full` when no empty or tombstone slot remains.

49.

    pub fun put(

50.

        mut self, mut keys: Span<K>, mut vals: Span<V>, mut states: Span<u8>,

51.

        key: K, value: V

52.

    ) throws(MapError) {

53.

        let cap: usize = self.mask + 1

54.

        if cap > keys.len || cap > vals.len || cap > states.len { throw MapError.table_full }

55.

        let start: usize = HashMap<K, V>.slot_index(HashMap<K, V>.hash_key(key), cap_mask: self.mask)

56.

        var first_tomb: usize = cap

57.

        for step in 0..cap {

58.

            let idx: usize = (start + step) & self.mask

59.

            let st: u8 = states[idx]

60.

            if st == 1 && keys[idx] == key {

61.

                vals[idx] = value

62.

                return

63.

            }

64.

            if st == 2 && first_tomb == cap { first_tomb = idx }

65.

            if st == 0 {

66.

                let dst: usize = first_tomb < cap ? first_tomb : idx

67.

                keys[dst] = key; vals[dst] = value; states[dst] = 1

68.

                self.count += 1

69.

                return

70.

            }

71.

        }

72.

        if first_tomb < cap {

73.

            keys[first_tomb] = key; vals[first_tomb] = value; states[first_tomb] = 1

74.

            self.count += 1

75.

            return

76.

        }

77.

        throw MapError.table_full

78.

    }

79.
80.

    /// Looks up `key`, throwing `MapError.key_not_found` when absent.

81.

    ///

82.

    /// @throws MapError `key_not_found` when `key` is not in the table.

83.

    pub fun get(

84.

        self, _ keys: Span<K>, _ vals: Span<V>, _ states: Span<u8>, key: K

85.

    ) throws(MapError) -> V {

86.

        let cap: usize = self.mask + 1

87.

        if cap > keys.len || cap > vals.len || cap > states.len { throw MapError.key_not_found }

88.

        let start: usize = HashMap<K, V>.slot_index(HashMap<K, V>.hash_key(key), cap_mask: self.mask)

89.

        for step in 0..cap {

90.

            let idx: usize = (start + step) & self.mask

91.

            let st: u8 = states[idx]

92.

            if st == 0 { throw MapError.key_not_found }

93.

            if st == 1 && keys[idx] == key { return vals[idx] }

94.

        }

95.

        throw MapError.key_not_found

96.

    }

97.
98.

    /// Removes `key` via tombstone (`2`), returning `true` if the key existed.

99.

    pub fun remove(mut self, _ keys: Span<K>, mut states: Span<u8>, key: K) -> bool {

100.

        let cap: usize = self.mask + 1

101.

        if cap > keys.len || cap > states.len { return false }

102.

        let start: usize = HashMap<K, V>.slot_index(HashMap<K, V>.hash_key(key), cap_mask: self.mask)

103.

        for step in 0..cap {

104.

            let idx: usize = (start + step) & self.mask

105.

            let st: u8 = states[idx]

106.

            if st == 0 { return false }

107.

            if st == 1 && keys[idx] == key {

108.

                states[idx] = 2

109.

                if self.count > 0 { self.count -= 1 }

110.

                return true

111.

            }

112.

        }

113.

        false

114.

    }

115.

}

116.
117.

suite "Generic HashMap<K, V> Monomorphization & Typed throws(MapError)" {

118.

    test "HashMap<u64, u64> probe slot index is always within power-of-two mask" for m in [7, 15, 63, 255] {

119.

        let idx: usize = HashMap<u64, u64>.slot_index(HashMap<u64, u64>.hash_key(0xCAFEBABE), cap_mask: m as usize)

120.

        idx <= (m as usize)

121.

    }

122.
123.

    throws test "Generic HashMap<u64, u64> & HashMap<u32, f32> put, get, remove & throw MapError.key_not_found" {

124.

        var keys: Span<u64> = StackBuf.alloc_u64(32)

125.

        var vals: Span<u64> = StackBuf.alloc_u64(32)

126.

        var states: Span<u8> = StackBuf.alloc(32)

127.

        for i in 0..32 { keys[i] = 0; vals[i] = 0; states[i] = 0 }

128.
129.

        var m64: HashMap<u64, u64> = HashMap<u64, u64>.create(mask: 31)

130.

        try m64.put(mut keys, mut vals, mut states, key: 101, value: 1001)

131.

        try m64.put(mut keys, mut vals, mut states, key: 202, value: 2002)

132.

        try m64.put(mut keys, mut vals, mut states, key: 101, value: 9999)

133.

        let v1: u64 = try m64.get(keys, vals, states, key: 101)

134.

        let v2: u64 = try m64.get(keys, vals, states, key: 202)

135.

        let rm: bool = m64.remove(keys, mut states, key: 101)

136.

        let missing_caught: bool = do {

137.

            let _x: u64 = try m64.get(keys, vals, states, key: 101)

138.

            false

139.

        } catch err {

140.

            switch err {

141.

                case .key_not_found { true }

142.

                default { false }

143.

            }

144.

        }

145.
146.

        // Second specialization: HashMap<u32, f32>!

147.

        var k32: Span<u32> = StackBuf.alloc_u32(16)

148.

        var vf: Span<f32> = StackBuf.alloc_f32(16)

149.

        var st2: Span<u8> = StackBuf.alloc(16)

150.

        for i in 0..16 { k32[i] = 0; vf[i] = 0.0; st2[i] = 0 }

151.

        var m32f: HashMap<u32, f32> = HashMap<u32, f32>.create(mask: 15)

152.

        try m32f.put(mut k32, mut vf, mut st2, key: 7, value: 3.25)

153.

        let got_f: f32 = try m32f.get(k32, vf, st2, key: 7)

154.
155.

        v1 == 9999 && v2 == 2002 && rm && m64.count == 1 && missing_caught && got_f == 3.25

156.

    }

157.

}

158.

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette
