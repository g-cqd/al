# text/utf8.al · Source · al

> Syntax-highlighted source code for al.std.text.utf8 (text/utf8.al) with line anchors.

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
3. text/utf8.al

SOURCE · al.std.text.utf8

## text/utf8.al

[← Back to al.std.text.utf8 API](https://g-cqd.github.io/al/fr/api/al-std-text-utf8) · [View on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/text/utf8.al)

| [1](https://g-cqd.github.io/al/fr/api/source/text-utf8-al#L1) |

mod al.std.text.utf8

 |
| [2](https://g-cqd.github.io/al/fr/api/source/text-utf8-al#L2) | |
| [3](https://g-cqd.github.io/al/fr/api/source/text-utf8-al#L3) |

/// SIMD-accelerated RFC 3629 UTF-8 validator & ASCII fast-path scanner in pure `al`.

 |
| [4](https://g-cqd.github.io/al/fr/api/source/text-utf8-al#L4) |

///

 |
| [5](https://g-cqd.github.io/al/fr/api/source/text-utf8-al#L5) |

/// Uses 128-bit `Simd16<u8>` chunks (`(chunk & 0x80).all_zero()`) to validate 16 ASCII bytes

 |
| [6](https://g-cqd.github.io/al/fr/api/source/text-utf8-al#L6) |

/// per cycle, falling back to exact RFC 3629 multi-byte rules (rejecting overlong sequences,

 |
| [7](https://g-cqd.github.io/al/fr/api/source/text-utf8-al#L7) |

/// UTF-16 surrogates `U+D800..U+DFFF`, and codepoints `> U+10FFFF`).

 |
| [8](https://g-cqd.github.io/al/fr/api/source/text-utf8-al#L8) |

pub struct Utf8 {

 |
| [9](https://g-cqd.github.io/al/fr/api/source/text-utf8-al#L9) |

    /// Returns `true` when `b` is a valid UTF-8 continuation byte (`10xxxxxx`).

 |
| [10](https://g-cqd.github.io/al/fr/api/source/text-utf8-al#L10) |

    pub fun is_continuation(_ b: u8) -> bool

 |
| [11](https://g-cqd.github.io/al/fr/api/source/text-utf8-al#L11) |

    spec {

 |
| [12](https://g-cqd.github.io/al/fr/api/source/text-utf8-al#L12) |

        ensures result == ((b & 0xC0) == 0x80)

 |
| [13](https://g-cqd.github.io/al/fr/api/source/text-utf8-al#L13) |

    } {

 |
| [14](https://g-cqd.github.io/al/fr/api/source/text-utf8-al#L14) |

        (b & 0xC0) == 0x80

 |
| [15](https://g-cqd.github.io/al/fr/api/source/text-utf8-al#L15) |

    }

 |
| [16](https://g-cqd.github.io/al/fr/api/source/text-utf8-al#L16) | |
| [17](https://g-cqd.github.io/al/fr/api/source/text-utf8-al#L17) |

    /// Returns `true` when `b` is a 7-bit ASCII byte (`0xxxxxxx`).

 |
| [18](https://g-cqd.github.io/al/fr/api/source/text-utf8-al#L18) |

    pub fun is_ascii_byte(_ b: u8) -> bool

 |
| [19](https://g-cqd.github.io/al/fr/api/source/text-utf8-al#L19) |

    spec {

 |
| [20](https://g-cqd.github.io/al/fr/api/source/text-utf8-al#L20) |

        ensures result == (b < 0x80)

 |
| [21](https://g-cqd.github.io/al/fr/api/source/text-utf8-al#L21) |

    } {

 |
| [22](https://g-cqd.github.io/al/fr/api/source/text-utf8-al#L22) |

        b < 0x80

 |
| [23](https://g-cqd.github.io/al/fr/api/source/text-utf8-al#L23) |

    }

 |
| [24](https://g-cqd.github.io/al/fr/api/source/text-utf8-al#L24) | |
| [25](https://g-cqd.github.io/al/fr/api/source/text-utf8-al#L25) |

    private fun validate_3byte(_ b0: u8, _ b1: u8, _ b2: u8) -> bool {

 |
| [26](https://g-cqd.github.io/al/fr/api/source/text-utf8-al#L26) |

        if !Utf8.is_continuation(b1) || !Utf8.is_continuation(b2) { return false }

 |
| [27](https://g-cqd.github.io/al/fr/api/source/text-utf8-al#L27) |

        if b0 == 0xE0 && b1 < 0xA0 { return false } // overlong

 |
| [28](https://g-cqd.github.io/al/fr/api/source/text-utf8-al#L28) |

        if b0 == 0xED && b1 >= 0xA0 { return false } // UTF-16 surrogate U+D800..U+DFFF

 |
| [29](https://g-cqd.github.io/al/fr/api/source/text-utf8-al#L29) |

        true

 |
| [30](https://g-cqd.github.io/al/fr/api/source/text-utf8-al#L30) |

    }

 |
| [31](https://g-cqd.github.io/al/fr/api/source/text-utf8-al#L31) | |
| [32](https://g-cqd.github.io/al/fr/api/source/text-utf8-al#L32) |

    private fun validate_4byte(_ b0: u8, _ b1: u8, _ b2: u8, _ b3: u8) -> bool {

 |
| [33](https://g-cqd.github.io/al/fr/api/source/text-utf8-al#L33) |

        if !Utf8.is_continuation(b1) || !Utf8.is_continuation(b2) || !Utf8.is_continuation(b3) { return false }

 |
| [34](https://g-cqd.github.io/al/fr/api/source/text-utf8-al#L34) |

        if b0 == 0xF0 && b1 < 0x90 { return false } // overlong

 |
| [35](https://g-cqd.github.io/al/fr/api/source/text-utf8-al#L35) |

        if b0 == 0xF4 && b1 >= 0x90 { return false } // > U+10FFFF

 |
| [36](https://g-cqd.github.io/al/fr/api/source/text-utf8-al#L36) |

        true

 |
| [37](https://g-cqd.github.io/al/fr/api/source/text-utf8-al#L37) |

    }

 |
| [38](https://g-cqd.github.io/al/fr/api/source/text-utf8-al#L38) | |
| [39](https://g-cqd.github.io/al/fr/api/source/text-utf8-al#L39) |

    private fun expected_width(_ b0: u8) -> usize {

 |
| [40](https://g-cqd.github.io/al/fr/api/source/text-utf8-al#L40) |

        if b0 < 0x80 { return 1 }

 |
| [41](https://g-cqd.github.io/al/fr/api/source/text-utf8-al#L41) |

        if b0 >= 0xC2 && b0 <= 0xDF { return 2 }

 |
| [42](https://g-cqd.github.io/al/fr/api/source/text-utf8-al#L42) |

        if b0 >= 0xE0 && b0 <= 0xEF { return 3 }

 |
| [43](https://g-cqd.github.io/al/fr/api/source/text-utf8-al#L43) |

        if b0 >= 0xF0 && b0 <= 0xF4 { return 4 }

 |
| [44](https://g-cqd.github.io/al/fr/api/source/text-utf8-al#L44) |

        0

 |
| [45](https://g-cqd.github.io/al/fr/api/source/text-utf8-al#L45) |

    }

 |
| [46](https://g-cqd.github.io/al/fr/api/source/text-utf8-al#L46) | |
| [47](https://g-cqd.github.io/al/fr/api/source/text-utf8-al#L47) |

    private fun sequence_len(_ bytes: Span<u8>, at i: usize) -> usize {

 |
| [48](https://g-cqd.github.io/al/fr/api/source/text-utf8-al#L48) |

        let b0: u8 = bytes[i]

 |
| [49](https://g-cqd.github.io/al/fr/api/source/text-utf8-al#L49) |

        let w: usize = Utf8.expected_width(b0)

 |
| [50](https://g-cqd.github.io/al/fr/api/source/text-utf8-al#L50) |

        if w == 0 || i + w > bytes.len { return 0 }

 |
| [51](https://g-cqd.github.io/al/fr/api/source/text-utf8-al#L51) |

        if w == 1 { return 1 }

 |
| [52](https://g-cqd.github.io/al/fr/api/source/text-utf8-al#L52) |

        if w == 2 { return Utf8.is_continuation(bytes[i + 1]) ? 2 : 0 }

 |
| [53](https://g-cqd.github.io/al/fr/api/source/text-utf8-al#L53) |

        if w == 3 { return Utf8.validate_3byte(b0, bytes[i + 1], bytes[i + 2]) ? 3 : 0 }

 |
| [54](https://g-cqd.github.io/al/fr/api/source/text-utf8-al#L54) |

        Utf8.validate_4byte(b0, bytes[i + 1], bytes[i + 2], bytes[i + 3]) ? 4 : 0

 |
| [55](https://g-cqd.github.io/al/fr/api/source/text-utf8-al#L55) |

    }

 |
| [56](https://g-cqd.github.io/al/fr/api/source/text-utf8-al#L56) | |
| [57](https://g-cqd.github.io/al/fr/api/source/text-utf8-al#L57) |

    /// Validates an entire byte span as strict RFC 3629 UTF-8 using a 16-byte `Simd16<u8>` ASCII fast-path.

 |
| [58](https://g-cqd.github.io/al/fr/api/source/text-utf8-al#L58) |

    pub fun is_valid(_ bytes: Span<u8>) -> bool {

 |
| [59](https://g-cqd.github.io/al/fr/api/source/text-utf8-al#L59) |

        let hi_mask: Simd16<u8> = Simd16<u8>.splat(0x80)

 |
| [60](https://g-cqd.github.io/al/fr/api/source/text-utf8-al#L60) |

        var i: usize = 0

 |
| [61](https://g-cqd.github.io/al/fr/api/source/text-utf8-al#L61) |

        for i < bytes.len limit bytes.len - i {

 |
| [62](https://g-cqd.github.io/al/fr/api/source/text-utf8-al#L62) |

            if i + 16 <= bytes.len {

 |
| [63](https://g-cqd.github.io/al/fr/api/source/text-utf8-al#L63) |

                let chunk: Simd16<u8> = Simd16<u8>.load(bytes, at: i)

 |
| [64](https://g-cqd.github.io/al/fr/api/source/text-utf8-al#L64) |

                if chunk.and(hi_mask).all_zero() {

 |
| [65](https://g-cqd.github.io/al/fr/api/source/text-utf8-al#L65) |

                    i += 16

 |
| [66](https://g-cqd.github.io/al/fr/api/source/text-utf8-al#L66) |

                    continue

 |
| [67](https://g-cqd.github.io/al/fr/api/source/text-utf8-al#L67) |

                }

 |
| [68](https://g-cqd.github.io/al/fr/api/source/text-utf8-al#L68) |

            }

 |
| [69](https://g-cqd.github.io/al/fr/api/source/text-utf8-al#L69) |

            let step: usize = Utf8.sequence_len(bytes, at: i)

 |
| [70](https://g-cqd.github.io/al/fr/api/source/text-utf8-al#L70) |

            if step == 0 { return false }

 |
| [71](https://g-cqd.github.io/al/fr/api/source/text-utf8-al#L71) |

            i += step

 |
| [72](https://g-cqd.github.io/al/fr/api/source/text-utf8-al#L72) |

        }

 |
| [73](https://g-cqd.github.io/al/fr/api/source/text-utf8-al#L73) |

        true

 |
| [74](https://g-cqd.github.io/al/fr/api/source/text-utf8-al#L74) |

    }

 |
| [75](https://g-cqd.github.io/al/fr/api/source/text-utf8-al#L75) |

}

 |
| [76](https://g-cqd.github.io/al/fr/api/source/text-utf8-al#L76) | |
| [77](https://g-cqd.github.io/al/fr/api/source/text-utf8-al#L77) |

suite "SIMD-Accelerated RFC 3629 UTF-8" {

 |
| [78](https://g-cqd.github.io/al/fr/api/source/text-utf8-al#L78) |

    test "Valid ASCII (Simd16 fast-path) and multi-byte UTF-8 pass; overlong & surrogates fail" {

 |
| [79](https://g-cqd.github.io/al/fr/api/source/text-utf8-al#L79) |

        var ascii: Span<u8> = StackBuf.alloc(24)

 |
| [80](https://g-cqd.github.io/al/fr/api/source/text-utf8-al#L80) |

        for i in 0..24 { ascii[i] = 65 + ((i % 26) as u8) }

 |
| [81](https://g-cqd.github.io/al/fr/api/source/text-utf8-al#L81) | |
| [82](https://g-cqd.github.io/al/fr/api/source/text-utf8-al#L82) |

        // "é" (C3 A9) + "€" (E2 82 AC) + "😀" (F0 9F 98 80)

 |
| [83](https://g-cqd.github.io/al/fr/api/source/text-utf8-al#L83) |

        var utf8_ok: Span<u8> = StackBuf.alloc(9)

 |
| [84](https://g-cqd.github.io/al/fr/api/source/text-utf8-al#L84) |

        utf8_ok[0] = 0xC3; utf8_ok[1] = 0xA9

 |
| [85](https://g-cqd.github.io/al/fr/api/source/text-utf8-al#L85) |

        utf8_ok[2] = 0xE2; utf8_ok[3] = 0x82; utf8_ok[4] = 0xAC

 |
| [86](https://g-cqd.github.io/al/fr/api/source/text-utf8-al#L86) |

        utf8_ok[5] = 0xF0; utf8_ok[6] = 0x9F; utf8_ok[7] = 0x98; utf8_ok[8] = 0x80

 |
| [87](https://g-cqd.github.io/al/fr/api/source/text-utf8-al#L87) | |
| [88](https://g-cqd.github.io/al/fr/api/source/text-utf8-al#L88) |

        // UTF-16 surrogate U+D800 (ED A0 80) -> MUST be rejected!

 |
| [89](https://g-cqd.github.io/al/fr/api/source/text-utf8-al#L89) |

        var surrogate: Span<u8> = StackBuf.alloc(3)

 |
| [90](https://g-cqd.github.io/al/fr/api/source/text-utf8-al#L90) |

        surrogate[0] = 0xED; surrogate[1] = 0xA0; surrogate[2] = 0x80

 |
| [91](https://g-cqd.github.io/al/fr/api/source/text-utf8-al#L91) | |
| [92](https://g-cqd.github.io/al/fr/api/source/text-utf8-al#L92) |

        // Overlong 2-byte NUL (C0 80) -> MUST be rejected!

 |
| [93](https://g-cqd.github.io/al/fr/api/source/text-utf8-al#L93) |

        var overlong: Span<u8> = StackBuf.alloc(2)

 |
| [94](https://g-cqd.github.io/al/fr/api/source/text-utf8-al#L94) |

        overlong[0] = 0xC0; overlong[1] = 0x80

 |
| [95](https://g-cqd.github.io/al/fr/api/source/text-utf8-al#L95) | |
| [96](https://g-cqd.github.io/al/fr/api/source/text-utf8-al#L96) |

        Utf8.is_valid(ascii) && Utf8.is_valid(utf8_ok) && !Utf8.is_valid(surrogate) && !Utf8.is_valid(overlong)

 |
| [97](https://g-cqd.github.io/al/fr/api/source/text-utf8-al#L97) |

    }

 |
| [98](https://g-cqd.github.io/al/fr/api/source/text-utf8-al#L98) |

}

 |
| [99](https://g-cqd.github.io/al/fr/api/source/text-utf8-al#L99) | |

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette
