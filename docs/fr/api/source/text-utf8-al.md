# text/utf8.al · Source · al

> Syntax-highlighted source code for al.std.text.utf8 (text/utf8.al) with line anchors and clickable API links.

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

SIMD-accelerated (`Simd16<u8>`) RFC 3629 UTF-8 validator rejecting overlong encodings, UTF-16 surrogates, and out-of-range codepoints.

[← Back to al.std.text.utf8 API](https://g-cqd.github.io/al/fr/api/al-std-text-utf8) [View text/utf8.al on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/text/utf8.al)

Jump to definition

[Utf8 :9](https://g-cqd.github.io/al/fr/api/source/text-utf8-al#L9)

1.

/// SIMD-accelerated (`Simd16<u8>`) RFC 3629 UTF-8 validator rejecting overlong encodings, UTF-16 surrogates, and out-of-range codepoints.

2.

mod al.std.text.utf8

3.
4.

/// SIMD-accelerated RFC 3629 UTF-8 validator & ASCII fast-path scanner in pure `al`.

5.

///

6.

/// Uses 128-bit `Simd16<u8>` chunks (`(chunk & 0x80).all_zero()`) to validate 16 ASCII bytes

7.

/// per cycle, falling back to exact RFC 3629 multi-byte rules (rejecting overlong sequences,

8.

/// UTF-16 surrogates `U+D800..U+DFFF`, and codepoints `> U+10FFFF`).

9.

pub struct Utf8 {

10.

    /// Returns `true` when `b` is a valid UTF-8 continuation byte (`10xxxxxx`).

11.

    pub fun is_continuation(_ b: u8) -> bool

12.

    spec {

13.

        ensures result == ((b & 0xC0) == 0x80)

14.

    } {

15.

        (b & 0xC0) == 0x80

16.

    }

17.
18.

    /// Returns `true` when `b` is a 7-bit ASCII byte (`0xxxxxxx`).

19.

    pub fun is_ascii_byte(_ b: u8) -> bool

20.

    spec {

21.

        ensures result == (b < 0x80)

22.

    } {

23.

        b < 0x80

24.

    }

25.
26.

    private fun validate_3byte(_ b0: u8, _ b1: u8, _ b2: u8) -> bool {

27.

        if !Utf8.is_continuation(b1) || !Utf8.is_continuation(b2) { return false }

28.

        if b0 == 0xE0 && b1 < 0xA0 { return false } // overlong

29.

        if b0 == 0xED && b1 >= 0xA0 { return false } // UTF-16 surrogate U+D800..U+DFFF

30.

        true

31.

    }

32.
33.

    private fun validate_4byte(_ b0: u8, _ b1: u8, _ b2: u8, _ b3: u8) -> bool {

34.

        if !Utf8.is_continuation(b1) || !Utf8.is_continuation(b2) || !Utf8.is_continuation(b3) { return false }

35.

        if b0 == 0xF0 && b1 < 0x90 { return false } // overlong

36.

        if b0 == 0xF4 && b1 >= 0x90 { return false } // > U+10FFFF

37.

        true

38.

    }

39.
40.

    private fun expected_width(_ b0: u8) -> usize {

41.

        if b0 < 0x80 { return 1 }

42.

        if b0 >= 0xC2 && b0 <= 0xDF { return 2 }

43.

        if b0 >= 0xE0 && b0 <= 0xEF { return 3 }

44.

        if b0 >= 0xF0 && b0 <= 0xF4 { return 4 }

45.

        0

46.

    }

47.
48.

    private fun sequence_len(_ bytes: Span<u8>, at i: usize) -> usize {

49.

        let b0: u8 = bytes[i]

50.

        let w: usize = Utf8.expected_width(b0)

51.

        if w == 0 || i + w > bytes.len { return 0 }

52.

        if w == 1 { return 1 }

53.

        if w == 2 { return Utf8.is_continuation(bytes[i + 1]) ? 2 : 0 }

54.

        if w == 3 { return Utf8.validate_3byte(b0, bytes[i + 1], bytes[i + 2]) ? 3 : 0 }

55.

        Utf8.validate_4byte(b0, bytes[i + 1], bytes[i + 2], bytes[i + 3]) ? 4 : 0

56.

    }

57.
58.

    /// Validates an entire byte span as strict RFC 3629 UTF-8 using a 16-byte `Simd16<u8>` ASCII fast-path.

59.

    pub fun is_valid(_ bytes: Span<u8>) -> bool {

60.

        let hi_mask: Simd16<u8> = Simd16<u8>.splat(0x80)

61.

        var i: usize = 0

62.

        for i < bytes.len limit bytes.len - i {

63.

            if i + 16 <= bytes.len {

64.

                let chunk: Simd16<u8> = Simd16<u8>.load(bytes, at: i)

65.

                if chunk.and(hi_mask).all_zero() {

66.

                    i += 16

67.

                    continue

68.

                }

69.

            }

70.

            let step: usize = Utf8.sequence_len(bytes, at: i)

71.

            if step == 0 { return false }

72.

            i += step

73.

        }

74.

        true

75.

    }

76.

}

77.
78.

suite "SIMD-Accelerated RFC 3629 UTF-8" {

79.

    test "Valid ASCII (Simd16 fast-path) and multi-byte UTF-8 pass; overlong & surrogates fail" {

80.

        var ascii: Span<u8> = StackBuf.alloc(24)

81.

        for i in 0..24 { ascii[i] = 65 + ((i % 26) as u8) }

82.
83.

        // "é" (C3 A9) + "€" (E2 82 AC) + "😀" (F0 9F 98 80)

84.

        var utf8_ok: Span<u8> = StackBuf.alloc(9)

85.

        utf8_ok[0] = 0xC3; utf8_ok[1] = 0xA9

86.

        utf8_ok[2] = 0xE2; utf8_ok[3] = 0x82; utf8_ok[4] = 0xAC

87.

        utf8_ok[5] = 0xF0; utf8_ok[6] = 0x9F; utf8_ok[7] = 0x98; utf8_ok[8] = 0x80

88.
89.

        // UTF-16 surrogate U+D800 (ED A0 80) -> MUST be rejected!

90.

        var surrogate: Span<u8> = StackBuf.alloc(3)

91.

        surrogate[0] = 0xED; surrogate[1] = 0xA0; surrogate[2] = 0x80

92.
93.

        // Overlong 2-byte NUL (C0 80) -> MUST be rejected!

94.

        var overlong: Span<u8> = StackBuf.alloc(2)

95.

        overlong[0] = 0xC0; overlong[1] = 0x80

96.
97.

        Utf8.is_valid(ascii) && Utf8.is_valid(utf8_ok) && !Utf8.is_valid(surrogate) && !Utf8.is_valid(overlong)

98.

    }

99.

}

100.

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette
