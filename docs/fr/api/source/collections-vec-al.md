# collections/vec.al · Source · al

> Syntax-highlighted source code for al.std.collections.vec (collections/vec.al) with line anchors.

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
3. collections/vec.al

SOURCE · al.std.collections.vec

## collections/vec.al

[← Back to al.std.collections.vec API](https://g-cqd.github.io/al/fr/api/al-std-collections-vec) · [View on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/collections/vec.al)

| [1](https://g-cqd.github.io/al/fr/api/source/collections-vec-al#L1) |

mod al.std.collections.vec

 |
| [2](https://g-cqd.github.io/al/fr/api/source/collections-vec-al#L2) | |
| [3](https://g-cqd.github.io/al/fr/api/source/collections-vec-al#L3) |

/// Pure-`al` fixed/growable vector geometry & operations (`VecU64`) with `FormalSAT`-proven bounds.

 |
| [4](https://g-cqd.github.io/al/fr/api/source/collections-vec-al#L4) |

pub struct VecU64 {

 |
| [5](https://g-cqd.github.io/al/fr/api/source/collections-vec-al#L5) |

    /// Computes next geometric growth capacity (`max(min_cap, cap * 2)`) without overflow.

 |
| [6](https://g-cqd.github.io/al/fr/api/source/collections-vec-al#L6) |

    pub fun next_capacity(_ current: usize, min_needed: usize) -> usize

 |
| [7](https://g-cqd.github.io/al/fr/api/source/collections-vec-al#L7) |

    spec {

 |
| [8](https://g-cqd.github.io/al/fr/api/source/collections-vec-al#L8) |

        requires current <= 1_000_000_000

 |
| [9](https://g-cqd.github.io/al/fr/api/source/collections-vec-al#L9) |

        requires min_needed <= 1_000_000_000

 |
| [10](https://g-cqd.github.io/al/fr/api/source/collections-vec-al#L10) |

        ensures result >= min_needed

 |
| [11](https://g-cqd.github.io/al/fr/api/source/collections-vec-al#L11) |

        ensures result >= current

 |
| [12](https://g-cqd.github.io/al/fr/api/source/collections-vec-al#L12) |

    } {

 |
| [13](https://g-cqd.github.io/al/fr/api/source/collections-vec-al#L13) |

        let doubled: usize = current == 0 ? 8 : (current * 2)

 |
| [14](https://g-cqd.github.io/al/fr/api/source/collections-vec-al#L14) |

        doubled >= min_needed ? doubled : min_needed

 |
| [15](https://g-cqd.github.io/al/fr/api/source/collections-vec-al#L15) |

    }

 |
| [16](https://g-cqd.github.io/al/fr/api/source/collections-vec-al#L16) | |
| [17](https://g-cqd.github.io/al/fr/api/source/collections-vec-al#L17) |

    /// Returns `true` when `index` is strictly within `[0, length)`.

 |
| [18](https://g-cqd.github.io/al/fr/api/source/collections-vec-al#L18) |

    pub fun index_in_bounds(_ index: usize, length: usize) -> bool

 |
| [19](https://g-cqd.github.io/al/fr/api/source/collections-vec-al#L19) |

    spec {

 |
| [20](https://g-cqd.github.io/al/fr/api/source/collections-vec-al#L20) |

        ensures result == (index < length)

 |
| [21](https://g-cqd.github.io/al/fr/api/source/collections-vec-al#L21) |

    } {

 |
| [22](https://g-cqd.github.io/al/fr/api/source/collections-vec-al#L22) |

        index < length

 |
| [23](https://g-cqd.github.io/al/fr/api/source/collections-vec-al#L23) |

    }

 |
| [24](https://g-cqd.github.io/al/fr/api/source/collections-vec-al#L24) | |
| [25](https://g-cqd.github.io/al/fr/api/source/collections-vec-al#L25) |

    /// Appends `value` into `storage` at `len`, returning `len + 1` (proven `<= storage.len`).

 |
| [26](https://g-cqd.github.io/al/fr/api/source/collections-vec-al#L26) |

    pub fun push(mut storage: Span<u64>, len: usize, _ value: u64) -> usize

 |
| [27](https://g-cqd.github.io/al/fr/api/source/collections-vec-al#L27) |

    spec {

 |
| [28](https://g-cqd.github.io/al/fr/api/source/collections-vec-al#L28) |

        requires len < storage.len

 |
| [29](https://g-cqd.github.io/al/fr/api/source/collections-vec-al#L29) |

        ensures result == len + 1

 |
| [30](https://g-cqd.github.io/al/fr/api/source/collections-vec-al#L30) |

        ensures result <= storage.len

 |
| [31](https://g-cqd.github.io/al/fr/api/source/collections-vec-al#L31) |

    } {

 |
| [32](https://g-cqd.github.io/al/fr/api/source/collections-vec-al#L32) |

        storage[len] = value

 |
| [33](https://g-cqd.github.io/al/fr/api/source/collections-vec-al#L33) |

        len + 1

 |
| [34](https://g-cqd.github.io/al/fr/api/source/collections-vec-al#L34) |

    }

 |
| [35](https://g-cqd.github.io/al/fr/api/source/collections-vec-al#L35) | |
| [36](https://g-cqd.github.io/al/fr/api/source/collections-vec-al#L36) |

    /// Pops the last element length (`len - 1` when non-empty, `0` when empty).

 |
| [37](https://g-cqd.github.io/al/fr/api/source/collections-vec-al#L37) |

    pub fun pop_len(_ len: usize) -> usize

 |
| [38](https://g-cqd.github.io/al/fr/api/source/collections-vec-al#L38) |

    spec {

 |
| [39](https://g-cqd.github.io/al/fr/api/source/collections-vec-al#L39) |

        ensures len == 0 ==> result == 0

 |
| [40](https://g-cqd.github.io/al/fr/api/source/collections-vec-al#L40) |

        ensures len > 0 ==> result == len - 1

 |
| [41](https://g-cqd.github.io/al/fr/api/source/collections-vec-al#L41) |

    } {

 |
| [42](https://g-cqd.github.io/al/fr/api/source/collections-vec-al#L42) |

        len == 0 ? 0 : (len - 1)

 |
| [43](https://g-cqd.github.io/al/fr/api/source/collections-vec-al#L43) |

    }

 |
| [44](https://g-cqd.github.io/al/fr/api/source/collections-vec-al#L44) | |
| [45](https://g-cqd.github.io/al/fr/api/source/collections-vec-al#L45) |

    /// Reverses `storage[0..<len]` in place.

 |
| [46](https://g-cqd.github.io/al/fr/api/source/collections-vec-al#L46) |

    pub fun reverse(mut storage: Span<u64>, len: usize) {

 |
| [47](https://g-cqd.github.io/al/fr/api/source/collections-vec-al#L47) |

        if len <= 1 || len > storage.len { return }

 |
| [48](https://g-cqd.github.io/al/fr/api/source/collections-vec-al#L48) |

        var lo: usize = 0

 |
| [49](https://g-cqd.github.io/al/fr/api/source/collections-vec-al#L49) |

        var hi: usize = len - 1

 |
| [50](https://g-cqd.github.io/al/fr/api/source/collections-vec-al#L50) |

        for lo < hi limit hi - lo {

 |
| [51](https://g-cqd.github.io/al/fr/api/source/collections-vec-al#L51) |

            let tmp: u64 = storage[lo]

 |
| [52](https://g-cqd.github.io/al/fr/api/source/collections-vec-al#L52) |

            storage[lo] = storage[hi]

 |
| [53](https://g-cqd.github.io/al/fr/api/source/collections-vec-al#L53) |

            storage[hi] = tmp

 |
| [54](https://g-cqd.github.io/al/fr/api/source/collections-vec-al#L54) |

            lo += 1

 |
| [55](https://g-cqd.github.io/al/fr/api/source/collections-vec-al#L55) |

            hi -= 1

 |
| [56](https://g-cqd.github.io/al/fr/api/source/collections-vec-al#L56) |

        }

 |
| [57](https://g-cqd.github.io/al/fr/api/source/collections-vec-al#L57) |

    }

 |
| [58](https://g-cqd.github.io/al/fr/api/source/collections-vec-al#L58) |

}

 |
| [59](https://g-cqd.github.io/al/fr/api/source/collections-vec-al#L59) | |
| [60](https://g-cqd.github.io/al/fr/api/source/collections-vec-al#L60) |

suite "VecU64 Pure-al Growable Vector" {

 |
| [61](https://g-cqd.github.io/al/fr/api/source/collections-vec-al#L61) |

    test "Geometric growth and bounds hold across capacities" for c in [0, 4, 8, 64] {

 |
| [62](https://g-cqd.github.io/al/fr/api/source/collections-vec-al#L62) |

        let next: usize = VecU64.next_capacity(c as usize, min_needed: (c as usize) + 1)

 |
| [63](https://g-cqd.github.io/al/fr/api/source/collections-vec-al#L63) |

        next >= (c as usize) + 1 && VecU64.index_in_bounds(c as usize, length: next)

 |
| [64](https://g-cqd.github.io/al/fr/api/source/collections-vec-al#L64) |

    }

 |
| [65](https://g-cqd.github.io/al/fr/api/source/collections-vec-al#L65) | |
| [66](https://g-cqd.github.io/al/fr/api/source/collections-vec-al#L66) |

    test "VecU64 push, pop, reverse & heap growth execute natively" {

 |
| [67](https://g-cqd.github.io/al/fr/api/source/collections-vec-al#L67) |

        var buf: Span<u64> = HeapBuf.alloc_u64(16)

 |
| [68](https://g-cqd.github.io/al/fr/api/source/collections-vec-al#L68) |

        defer { HeapBuf.free_u64(buf) }

 |
| [69](https://g-cqd.github.io/al/fr/api/source/collections-vec-al#L69) |

        var n: usize = 0

 |
| [70](https://g-cqd.github.io/al/fr/api/source/collections-vec-al#L70) |

        for i in 1..6 {

 |
| [71](https://g-cqd.github.io/al/fr/api/source/collections-vec-al#L71) |

            n = VecU64.push(mut buf, len: n, (i * 10) as u64)

 |
| [72](https://g-cqd.github.io/al/fr/api/source/collections-vec-al#L72) |

        }

 |
| [73](https://g-cqd.github.io/al/fr/api/source/collections-vec-al#L73) |

        VecU64.reverse(mut buf, len: n)

 |
| [74](https://g-cqd.github.io/al/fr/api/source/collections-vec-al#L74) |

        let popped: usize = VecU64.pop_len(n)

 |
| [75](https://g-cqd.github.io/al/fr/api/source/collections-vec-al#L75) |

        n == 5 && popped == 4 && buf[0] == 50 && buf[4] == 10

 |
| [76](https://g-cqd.github.io/al/fr/api/source/collections-vec-al#L76) |

    }

 |
| [77](https://g-cqd.github.io/al/fr/api/source/collections-vec-al#L77) |

}

 |
| [78](https://g-cqd.github.io/al/fr/api/source/collections-vec-al#L78) | |

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette
