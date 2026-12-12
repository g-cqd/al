# crypto/blake2b.al · Source · al

> Syntax-highlighted source code for al.std.crypto.blake2b (crypto/blake2b.al) with line anchors.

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
3. crypto/blake2b.al

SOURCE · al.std.crypto.blake2b

## crypto/blake2b.al

[← Back to al.std.crypto.blake2b API](https://g-cqd.github.io/al/fr/api/al-std-crypto-blake2b) · [View on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/crypto/blake2b.al)

| [1](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L1) |

mod al.std.crypto.blake2b

 |
| [2](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L2) | |
| [3](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L3) |

/// RFC 7693 BLAKE2b cryptographic hash (1–64 byte digests) written in pure `al`.

 |
| [4](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L4) |

/// Uses SWAR nibble-packed `sigma` message schedule (zero table memory traffic!).

 |
| [5](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L5) |

pub struct Blake2b {

 |
| [6](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L6) |

    private fun iv(_ i: usize) -> u64 {

 |
| [7](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L7) |

        switch i {

 |
| [8](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L8) |

            case 0 { 0x6a09e667f3bcc908 }

 |
| [9](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L9) |

            case 1 { 0xbb67ae8584caa73b }

 |
| [10](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L10) |

            case 2 { 0x3c6ef372fe94f82b }

 |
| [11](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L11) |

            case 3 { 0xa54ff53a5f1d36f1 }

 |
| [12](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L12) |

            case 4 { 0x510e527fade682d1 }

 |
| [13](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L13) |

            case 5 { 0x9b05688c2b3e6c1f }

 |
| [14](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L14) |

            case 6 { 0x1f83d9abfb41bd6b }

 |
| [15](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L15) |

            default { 0x5be0cd19137e2179 }

 |
| [16](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L16) |

        }

 |
| [17](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L17) |

    }

 |
| [18](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L18) | |
| [19](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L19) |

    private fun sigma_row(_ round: usize) -> u64 {

 |
| [20](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L20) |

        switch round % 10 {

 |
| [21](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L21) |

            case 0 { 0xFEDCBA9876543210 }

 |
| [22](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L22) |

            case 1 { 0x357B20C16DF984AE }

 |
| [23](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L23) |

            case 2 { 0x491763EADF250C8B }

 |
| [24](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L24) |

            case 3 { 0x8F04A562EBCD1397 }

 |
| [25](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L25) |

            case 4 { 0xD386CB1EFA427509 }

 |
| [26](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L26) |

            case 5 { 0x91EF57D438B0A6C2 }

 |
| [27](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L27) |

            case 6 { 0xB8293670A4DEF15C }

 |
| [28](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L28) |

            case 7 { 0xA2684F05931CE7BD }

 |
| [29](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L29) |

            case 8 { 0x5A417D2C803B9EF6 }

 |
| [30](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L30) |

            default { 0x0DC3E9BF5167482A }

 |
| [31](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L31) |

        }

 |
| [32](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L32) |

    }

 |
| [33](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L33) | |
| [34](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L34) |

    private fun rotr64(_ x: u64, _ n: u64) -> u64

 |
| [35](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L35) |

    spec {

 |
| [36](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L36) |

        requires n >= 1 && n < 64

 |
| [37](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L37) |

    } {

 |
| [38](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L38) |

        (x >> n) | (x << (64 - n))

 |
| [39](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L39) |

    }

 |
| [40](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L40) | |
| [41](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L41) |

    private fun g_mix(mut v: Span<u64>, a: usize, b: usize, c: usize, d: usize, x: u64, y: u64) {

 |
| [42](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L42) |

        var va: u64 = v[a] +% v[b] +% x

 |
| [43](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L43) |

        var vd: u64 = Blake2b.rotr64(v[d] ^ va, 32)

 |
| [44](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L44) |

        var vc: u64 = v[c] +% vd

 |
| [45](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L45) |

        var vb: u64 = Blake2b.rotr64(v[b] ^ vc, 24)

 |
| [46](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L46) |

        va = va +% vb +% y

 |
| [47](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L47) |

        vd = Blake2b.rotr64(vd ^ va, 16)

 |
| [48](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L48) |

        vc = vc +% vd

 |
| [49](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L49) |

        vb = Blake2b.rotr64(vb ^ vc, 63)

 |
| [50](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L50) |

        v[a] = va

 |
| [51](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L51) |

        v[b] = vb

 |
| [52](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L52) |

        v[c] = vc

 |
| [53](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L53) |

        v[d] = vd

 |
| [54](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L54) |

    }

 |
| [55](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L55) | |
| [56](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L56) |

    /// Compresses one 128-byte block `m` (`16 x u64`) into `state` (`8 x u64`).

 |
| [57](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L57) |

    pub fun compress(mut state: Span<u64>, _ m: Span<u64>, count_low: u64, count_high: u64, is_last: bool) {

 |
| [58](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L58) |

        var v: Span<u64> = StackBuf.alloc_u64(16)

 |
| [59](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L59) |

        for i in 0..8 {

 |
| [60](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L60) |

            v[i] = state[i]

 |
| [61](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L61) |

            v[i + 8] = Blake2b.iv(i)

 |
| [62](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L62) |

        }

 |
| [63](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L63) |

        v[12] = v[12] ^ count_low

 |
| [64](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L64) |

        v[13] = v[13] ^ count_high

 |
| [65](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L65) |

        if is_last {

 |
| [66](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L66) |

            v[14] = v[14] ^ 0xFFFFFFFFFFFFFFFF

 |
| [67](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L67) |

        }

 |
| [68](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L68) |

        for r in 0..12 {

 |
| [69](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L69) |

            let row: u64 = Blake2b.sigma_row(r)

 |
| [70](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L70) |

            Blake2b.g_mix(mut v, a: 0, b: 4, c: 8, d: 12, x: m[((row >> 0) & 15) as usize], y: m[((row >> 4) & 15) as usize])

 |
| [71](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L71) |

            Blake2b.g_mix(mut v, a: 1, b: 5, c: 9, d: 13, x: m[((row >> 8) & 15) as usize], y: m[((row >> 12) & 15) as usize])

 |
| [72](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L72) |

            Blake2b.g_mix(mut v, a: 2, b: 6, c: 10, d: 14, x: m[((row >> 16) & 15) as usize], y: m[((row >> 20) & 15) as usize])

 |
| [73](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L73) |

            Blake2b.g_mix(mut v, a: 3, b: 7, c: 11, d: 15, x: m[((row >> 24) & 15) as usize], y: m[((row >> 28) & 15) as usize])

 |
| [74](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L74) |

            Blake2b.g_mix(mut v, a: 0, b: 5, c: 10, d: 15, x: m[((row >> 32) & 15) as usize], y: m[((row >> 36) & 15) as usize])

 |
| [75](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L75) |

            Blake2b.g_mix(mut v, a: 1, b: 6, c: 11, d: 12, x: m[((row >> 40) & 15) as usize], y: m[((row >> 44) & 15) as usize])

 |
| [76](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L76) |

            Blake2b.g_mix(mut v, a: 2, b: 7, c: 8, d: 13, x: m[((row >> 48) & 15) as usize], y: m[((row >> 52) & 15) as usize])

 |
| [77](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L77) |

            Blake2b.g_mix(mut v, a: 3, b: 4, c: 9, d: 14, x: m[((row >> 56) & 15) as usize], y: m[((row >> 60) & 15) as usize])

 |
| [78](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L78) |

        }

 |
| [79](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L79) |

        for i in 0..8 {

 |
| [80](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L80) |

            state[i] = state[i] ^ v[i] ^ v[i + 8]

 |
| [81](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L81) |

        }

 |
| [82](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L82) |

        ConstantTime.wipe(mut v)

 |
| [83](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L83) |

    }

 |
| [84](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L84) | |
| [85](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L85) |

    private fun load_block(_ data: Span<u8>, offset: usize, count: usize, mut m: Span<u64>) {

 |
| [86](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L86) |

        for w in 0..16 { m[w] = 0 }

 |
| [87](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L87) |

        for i in 0..count {

 |
| [88](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L88) |

            let word: usize = i >> 3

 |
| [89](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L89) |

            let shift: u64 = ((i & 7) as u64) * 8

 |
| [90](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L90) |

            m[word] = m[word] | ((data[offset + i] as u64) << shift)

 |
| [91](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L91) |

        }

 |
| [92](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L92) |

    }

 |
| [93](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L93) | |
| [94](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L94) |

    /// Computes unkeyed RFC 7693 BLAKE2b digest (`1 <= digest_len <= 64`) under hardware `PSTATE.DIT`.

 |
| [95](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L95) |

    pub fun hash(_ data: Span<u8>, byte_len: usize, mut out: Span<u8>, digest_len: usize) {

 |
| [96](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L96) |

        let dit_tok: u64 = ConstantTime.begin_timing_safe()

 |
| [97](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L97) |

        var state: Span<u64> = StackBuf.alloc_u64(8)

 |
| [98](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L98) |

        for i in 0..8 { state[i] = Blake2b.iv(i) }

 |
| [99](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L99) |

        state[0] = state[0] ^ (0x01010000 | (digest_len as u64))

 |
| [100](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L100) | |
| [101](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L101) |

        var m: Span<u64> = StackBuf.alloc_u64(16)

 |
| [102](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L102) |

        var offset: usize = 0

 |
| [103](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L103) |

        var total: u64 = 0

 |
| [104](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L104) |

        for (byte_len - offset) > 128 limit byte_len - offset {

 |
| [105](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L105) |

            Blake2b.load_block(data, offset: offset, count: 128, mut m)

 |
| [106](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L106) |

            total = total +% 128

 |
| [107](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L107) |

            Blake2b.compress(mut state, m, count_low: total, count_high: 0, is_last: false)

 |
| [108](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L108) |

            offset += 128

 |
| [109](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L109) |

        }

 |
| [110](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L110) |

        let rem: usize = byte_len - offset

 |
| [111](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L111) |

        Blake2b.load_block(data, offset: offset, count: rem, mut m)

 |
| [112](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L112) |

        total = total +% (rem as u64)

 |
| [113](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L113) |

        Blake2b.compress(mut state, m, count_low: total, count_high: 0, is_last: true)

 |
| [114](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L114) | |
| [115](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L115) |

        for i in 0..digest_len {

 |
| [116](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L116) |

            let word: u64 = state[i >> 3]

 |
| [117](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L117) |

            out[i] = ((word >> (((i & 7) as u64) * 8)) & 0xFF) as u8

 |
| [118](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L118) |

        }

 |
| [119](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L119) |

        ConstantTime.wipe(mut state)

 |
| [120](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L120) |

        ConstantTime.wipe(mut m)

 |
| [121](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L121) |

        ConstantTime.end_timing_safe(dit_tok)

 |
| [122](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L122) |

    }

 |
| [123](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L123) |

}

 |
| [124](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L124) | |
| [125](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L125) |

suite "RFC 7693 BLAKE2b (Pure al)" {

 |
| [126](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L126) |

    test "BLAKE2b-512 matches official RFC 7693 test vector for empty input" {

 |
| [127](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L127) |

        var empty: Span<u8> = StackBuf.alloc(1)

 |
| [128](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L128) |

        var digest: Span<u8> = StackBuf.alloc(64)

 |
| [129](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L129) |

        Blake2b.hash(empty, byte_len: 0, mut digest, digest_len: 64)

 |
| [130](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L130) |

        // RFC 7693 BLAKE2b-512("") = 786a02f742015903...fe9be2ce

 |
| [131](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L131) |

        digest[0] == 0x78 && digest[1] == 0x6A && digest[2] == 0x02 && digest[3] == 0xF7

 |
| [132](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L132) |

            && digest[60] == 0xFE && digest[61] == 0x9B && digest[62] == 0xE2 && digest[63] == 0xCE

 |
| [133](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L133) |

    }

 |
| [134](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L134) | |
| [135](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L135) |

    test "BLAKE2b-512 matches official RFC 7693 test vector for 'abc'" {

 |
| [136](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L136) |

        var msg: Span<u8> = StackBuf.alloc(4)

 |
| [137](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L137) |

        msg[0] = 'a'; msg[1] = 'b'; msg[2] = 'c'

 |
| [138](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L138) |

        var digest: Span<u8> = StackBuf.alloc(64)

 |
| [139](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L139) |

        Blake2b.hash(msg, byte_len: 3, mut digest, digest_len: 64)

 |
| [140](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L140) |

        // RFC 7693 BLAKE2b-512("abc") = ba80a53f981c4d0d...d4009923

 |
| [141](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L141) |

        digest[0] == 0xBA && digest[1] == 0x80 && digest[2] == 0xA5 && digest[3] == 0x3F

 |
| [142](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L142) |

            && digest[60] == 0xD4 && digest[61] == 0x00 && digest[62] == 0x99 && digest[63] == 0x23

 |
| [143](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L143) |

    }

 |
| [144](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L144) |

}

 |
| [145](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L145) | |

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette
