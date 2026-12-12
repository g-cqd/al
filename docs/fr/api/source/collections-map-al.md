# collections/map.al · Source · al

> Syntax-highlighted source code for al.std.collections.map (collections/map.al) with line anchors.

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

[← Back to al.std.collections.map API](https://g-cqd.github.io/al/fr/api/al-std-collections-map) · [View on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/collections/map.al)

| [1](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L1) |

mod al.std.collections.map

 |
| [2](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L2) | |
| [3](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L3) |

/// Pure-`al` open-addressing Fibonacci-hashed table (`HashMapU64`) with `FormalSAT`-proven probe masking.

 |
| [4](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L4) |

///

 |
| [5](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L5) |

/// Uses a power-of-two slot array (`keys`, `vals`, `states`: 0=empty, 1=occupied, 2=tombstone)

 |
| [6](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L6) |

/// with 64-bit Knuth Fibonacci hashing (`(k *% 0x9E3779B97F4A7C15) >> shift`).

 |
| [7](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L7) |

pub struct HashMapU64 {

 |
| [8](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L8) |

    /// Computes an in-bounds slot index `[0, cap)` for a power-of-two `cap`.

 |
| [9](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L9) |

    pub fun slot_index(_ hash: u64, cap_mask: usize) -> usize

 |
| [10](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L10) |

    spec {

 |
| [11](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L11) |

        requires cap_mask <= 1_000_000_000

 |
| [12](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L12) |

        ensures result <= cap_mask

 |
| [13](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L13) |

    } {

 |
| [14](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L14) |

        (hash as usize) & cap_mask

 |
| [15](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L15) |

    }

 |
| [16](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L16) | |
| [17](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L17) |

    /// Knuth Fibonacci 64-bit mixing hash.

 |
| [18](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L18) |

    pub fun hash_u64(_ key: u64) -> u64 {

 |
| [19](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L19) |

        let mixed: u64 = (key ^ (key >> 30)) *% 0xBF58476D1CE4E5B9

 |
| [20](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L20) |

        let mixed2: u64 = (mixed ^ (mixed >> 27)) *% 0x94D049BB133111EB

 |
| [21](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L21) |

        mixed2 ^ (mixed2 >> 31)

 |
| [22](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L22) |

    }

 |
| [23](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L23) | |
| [24](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L24) |

    /// Inserts or updates `(key, value)` in a power-of-two open-addressing table (`cap = mask + 1`).

 |
| [25](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L25) |

    /// Returns `true` if inserted/updated, `false` if the table is completely full.

 |
| [26](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L26) |

    pub fun put(

 |
| [27](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L27) |

        mut keys: Span<u64>, mut vals: Span<u64>, mut states: Span<u8>,

 |
| [28](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L28) |

        mask: usize, key: u64, value: u64

 |
| [29](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L29) |

    ) -> bool {

 |
| [30](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L30) |

        let cap: usize = mask + 1

 |
| [31](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L31) |

        if cap > keys.len || cap > vals.len || cap > states.len { return false }

 |
| [32](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L32) |

        let start: usize = HashMapU64.slot_index(HashMapU64.hash_u64(key), cap_mask: mask)

 |
| [33](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L33) |

        var first_tomb: usize = cap

 |
| [34](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L34) |

        for step in 0..cap {

 |
| [35](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L35) |

            let idx: usize = (start + step) & mask

 |
| [36](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L36) |

            let st: u8 = states[idx]

 |
| [37](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L37) |

            if st == 1 && keys[idx] == key {

 |
| [38](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L38) |

                vals[idx] = value

 |
| [39](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L39) |

                return true

 |
| [40](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L40) |

            }

 |
| [41](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L41) |

            if st == 2 && first_tomb == cap {

 |
| [42](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L42) |

                first_tomb = idx

 |
| [43](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L43) |

            }

 |
| [44](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L44) |

            if st == 0 {

 |
| [45](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L45) |

                let dst: usize = first_tomb < cap ? first_tomb : idx

 |
| [46](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L46) |

                keys[dst] = key; vals[dst] = value; states[dst] = 1

 |
| [47](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L47) |

                return true

 |
| [48](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L48) |

            }

 |
| [49](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L49) |

        }

 |
| [50](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L50) |

        if first_tomb < cap {

 |
| [51](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L51) |

            keys[first_tomb] = key; vals[first_tomb] = value; states[first_tomb] = 1

 |
| [52](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L52) |

            return true

 |
| [53](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L53) |

        }

 |
| [54](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L54) |

        false

 |
| [55](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L55) |

    }

 |
| [56](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L56) | |
| [57](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L57) |

    /// Looks up `key`, returning `fallback` when absent.

 |
| [58](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L58) |

    pub fun get_or(

 |
| [59](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L59) |

        _ keys: Span<u64>, _ vals: Span<u64>, _ states: Span<u8>,

 |
| [60](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L60) |

        mask: usize, key: u64, fallback: u64

 |
| [61](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L61) |

    ) -> u64 {

 |
| [62](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L62) |

        let cap: usize = mask + 1

 |
| [63](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L63) |

        if cap > keys.len || cap > vals.len || cap > states.len { return fallback }

 |
| [64](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L64) |

        let start: usize = HashMapU64.slot_index(HashMapU64.hash_u64(key), cap_mask: mask)

 |
| [65](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L65) |

        for step in 0..cap {

 |
| [66](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L66) |

            let idx: usize = (start + step) & mask

 |
| [67](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L67) |

            let st: u8 = states[idx]

 |
| [68](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L68) |

            if st == 0 { return fallback }

 |
| [69](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L69) |

            if st == 1 && keys[idx] == key { return vals[idx] }

 |
| [70](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L70) |

        }

 |
| [71](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L71) |

        fallback

 |
| [72](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L72) |

    }

 |
| [73](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L73) | |
| [74](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L74) |

    /// Removes `key` by writing a tombstone (`2`), returning `true` if found.

 |
| [75](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L75) |

    pub fun remove(mut keys: Span<u64>, mut states: Span<u8>, mask: usize, key: u64) -> bool {

 |
| [76](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L76) |

        let cap: usize = mask + 1

 |
| [77](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L77) |

        if cap > keys.len || cap > states.len { return false }

 |
| [78](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L78) |

        let start: usize = HashMapU64.slot_index(HashMapU64.hash_u64(key), cap_mask: mask)

 |
| [79](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L79) |

        for step in 0..cap {

 |
| [80](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L80) |

            let idx: usize = (start + step) & mask

 |
| [81](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L81) |

            let st: u8 = states[idx]

 |
| [82](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L82) |

            if st == 0 { return false }

 |
| [83](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L83) |

            if st == 1 && keys[idx] == key {

 |
| [84](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L84) |

                states[idx] = 2

 |
| [85](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L85) |

                return true

 |
| [86](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L86) |

            }

 |
| [87](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L87) |

        }

 |
| [88](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L88) |

        false

 |
| [89](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L89) |

    }

 |
| [90](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L90) |

}

 |
| [91](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L91) | |
| [92](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L92) |

suite "HashMapU64 Open-Addressing Table" {

 |
| [93](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L93) |

    test "Probe slot index is always within power-of-two mask" for m in [7, 15, 63, 255] {

 |
| [94](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L94) |

        let idx: usize = HashMapU64.slot_index(HashMapU64.hash_u64(0xCAFEBABE), cap_mask: m as usize)

 |
| [95](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L95) |

        idx <= (m as usize)

 |
| [96](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L96) |

    }

 |
| [97](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L97) | |
| [98](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L98) |

    test "HashMapU64 insert, overwrite, lookup, tombstone remove & reuse work natively" {

 |
| [99](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L99) |

        var keys: Span<u64> = StackBuf.alloc_u64(32)

 |
| [100](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L100) |

        var vals: Span<u64> = StackBuf.alloc_u64(32)

 |
| [101](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L101) |

        var states: Span<u8> = StackBuf.alloc(32)

 |
| [102](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L102) |

        for i in 0..32 { keys[i] = 0; vals[i] = 0; states[i] = 0 }

 |
| [103](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L103) | |
| [104](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L104) |

        let p1: bool = HashMapU64.put(mut keys, mut vals, mut states, mask: 31, key: 101, value: 1001)

 |
| [105](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L105) |

        let p2: bool = HashMapU64.put(mut keys, mut vals, mut states, mask: 31, key: 202, value: 2002)

 |
| [106](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L106) |

        let p3: bool = HashMapU64.put(mut keys, mut vals, mut states, mask: 31, key: 101, value: 9999)

 |
| [107](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L107) |

        let v1: u64 = HashMapU64.get_or(keys, vals, states, mask: 31, key: 101, fallback: 0)

 |
| [108](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L108) |

        let v2: u64 = HashMapU64.get_or(keys, vals, states, mask: 31, key: 202, fallback: 0)

 |
| [109](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L109) |

        let rm: bool = HashMapU64.remove(mut keys, mut states, mask: 31, key: 101)

 |
| [110](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L110) |

        let after_rm: u64 = HashMapU64.get_or(keys, vals, states, mask: 31, key: 101, fallback: 404)

 |
| [111](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L111) |

        p1 && p2 && p3 && v1 == 9999 && v2 == 2002 && rm && after_rm == 404

 |
| [112](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L112) |

    }

 |
| [113](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L113) |

}

 |
| [114](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L114) | |

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette
