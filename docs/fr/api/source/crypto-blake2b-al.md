# crypto/blake2b.al · Source · al

> Syntax-highlighted source code for al.std.crypto.blake2b (crypto/blake2b.al) with line anchors and clickable API links.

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

Pure-`al` RFC 7693 BLAKE2b cryptographic hash function ([`Blake2b.hash`](/fr/api/al-std-crypto-blake2b/blake2b#hash)) verified against official RFC test vectors.

[← Back to al.std.crypto.blake2b API](https://g-cqd.github.io/al/fr/api/al-std-crypto-blake2b) [View crypto/blake2b.al on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/crypto/blake2b.al)

Jump to definition

[Blake2b :6](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L6)

1.

/// Pure-`al` RFC 7693 BLAKE2b cryptographic hash function (`Blake2b.hash`) verified against official RFC test vectors.

2.

mod al.std.crypto.blake2b

3.
4.

/// RFC 7693 BLAKE2b cryptographic hash (1–64 byte digests) written in pure `al`.

5.

/// Uses SWAR nibble-packed `sigma` message schedule (zero table memory traffic!).

6.

pub struct Blake2b {

7.

    private fun iv(_ i: usize) -> u64 {

8.

        switch i {

9.

            case 0 { 0x6a09e667f3bcc908 }

10.

            case 1 { 0xbb67ae8584caa73b }

11.

            case 2 { 0x3c6ef372fe94f82b }

12.

            case 3 { 0xa54ff53a5f1d36f1 }

13.

            case 4 { 0x510e527fade682d1 }

14.

            case 5 { 0x9b05688c2b3e6c1f }

15.

            case 6 { 0x1f83d9abfb41bd6b }

16.

            default { 0x5be0cd19137e2179 }

17.

        }

18.

    }

19.
20.

    private fun sigma_row(_ round: usize) -> u64 {

21.

        switch round % 10 {

22.

            case 0 { 0xFEDCBA9876543210 }

23.

            case 1 { 0x357B20C16DF984AE }

24.

            case 2 { 0x491763EADF250C8B }

25.

            case 3 { 0x8F04A562EBCD1397 }

26.

            case 4 { 0xD386CB1EFA427509 }

27.

            case 5 { 0x91EF57D438B0A6C2 }

28.

            case 6 { 0xB8293670A4DEF15C }

29.

            case 7 { 0xA2684F05931CE7BD }

30.

            case 8 { 0x5A417D2C803B9EF6 }

31.

            default { 0x0DC3E9BF5167482A }

32.

        }

33.

    }

34.
35.

    private fun rotr64(_ x: u64, _ n: u64) -> u64

36.

    spec {

37.

        requires n >= 1 && n < 64

38.

    } {

39.

        (x >> n) | (x << (64 - n))

40.

    }

41.
42.

    private fun g_mix(mut v: Span<u64>, a: usize, b: usize, c: usize, d: usize, x: u64, y: u64) {

43.

        var va: u64 = v[a] +% v[b] +% x

44.

        var vd: u64 = Blake2b.rotr64(v[d] ^ va, 32)

45.

        var vc: u64 = v[c] +% vd

46.

        var vb: u64 = Blake2b.rotr64(v[b] ^ vc, 24)

47.

        va = va +% vb +% y

48.

        vd = Blake2b.rotr64(vd ^ va, 16)

49.

        vc = vc +% vd

50.

        vb = Blake2b.rotr64(vb ^ vc, 63)

51.

        v[a] = va

52.

        v[b] = vb

53.

        v[c] = vc

54.

        v[d] = vd

55.

    }

56.
57.

    /// Compresses one 128-byte block `m` (`16 x u64`) into `state` (`8 x u64`).

58.

    pub fun compress(mut state: Span<u64>, _ m: Span<u64>, count_low: u64, count_high: u64, is_last: bool) {

59.

        var v: Span<u64> = StackBuf.alloc_u64(16)

60.

        for i in 0..8 {

61.

            v[i] = state[i]

62.

            v[i + 8] = Blake2b.iv(i)

63.

        }

64.

        v[12] = v[12] ^ count_low

65.

        v[13] = v[13] ^ count_high

66.

        if is_last {

67.

            v[14] = v[14] ^ 0xFFFFFFFFFFFFFFFF

68.

        }

69.

        for r in 0..12 {

70.

            let row: u64 = Blake2b.sigma_row(r)

71.

            Blake2b.g_mix(mut v, a: 0, b: 4, c: 8, d: 12, x: m[((row >> 0) & 15) as usize], y: m[((row >> 4) & 15) as usize])

72.

            Blake2b.g_mix(mut v, a: 1, b: 5, c: 9, d: 13, x: m[((row >> 8) & 15) as usize], y: m[((row >> 12) & 15) as usize])

73.

            Blake2b.g_mix(mut v, a: 2, b: 6, c: 10, d: 14, x: m[((row >> 16) & 15) as usize], y: m[((row >> 20) & 15) as usize])

74.

            Blake2b.g_mix(mut v, a: 3, b: 7, c: 11, d: 15, x: m[((row >> 24) & 15) as usize], y: m[((row >> 28) & 15) as usize])

75.

            Blake2b.g_mix(mut v, a: 0, b: 5, c: 10, d: 15, x: m[((row >> 32) & 15) as usize], y: m[((row >> 36) & 15) as usize])

76.

            Blake2b.g_mix(mut v, a: 1, b: 6, c: 11, d: 12, x: m[((row >> 40) & 15) as usize], y: m[((row >> 44) & 15) as usize])

77.

            Blake2b.g_mix(mut v, a: 2, b: 7, c: 8, d: 13, x: m[((row >> 48) & 15) as usize], y: m[((row >> 52) & 15) as usize])

78.

            Blake2b.g_mix(mut v, a: 3, b: 4, c: 9, d: 14, x: m[((row >> 56) & 15) as usize], y: m[((row >> 60) & 15) as usize])

79.

        }

80.

        for i in 0..8 {

81.

            state[i] = state[i] ^ v[i] ^ v[i + 8]

82.

        }

83.

        ConstantTime.wipe(mut v)

84.

    }

85.
86.

    private fun load_block(_ data: Span<u8>, offset: usize, count: usize, mut m: Span<u64>) {

87.

        for w in 0..16 { m[w] = 0 }

88.

        for i in 0..count {

89.

            let word: usize = i >> 3

90.

            let shift: u64 = ((i & 7) as u64) * 8

91.

            m[word] = m[word] | ((data[offset + i] as u64) << shift)

92.

        }

93.

    }

94.
95.

    /// Computes unkeyed RFC 7693 BLAKE2b digest (`1 <= digest_len <= 64`) under hardware `PSTATE.DIT`.

96.

    pub fun hash(_ data: Span<u8>, byte_len: usize, mut out: Span<u8>, digest_len: usize) {

97.

        let dit_tok: u64 = ConstantTime.begin_timing_safe()

98.

        var state: Span<u64> = StackBuf.alloc_u64(8)

99.

        for i in 0..8 { state[i] = Blake2b.iv(i) }

100.

        state[0] = state[0] ^ (0x01010000 | (digest_len as u64))

101.
102.

        var m: Span<u64> = StackBuf.alloc_u64(16)

103.

        var offset: usize = 0

104.

        var total: u64 = 0

105.

        for (byte_len - offset) > 128 limit byte_len - offset {

106.

            Blake2b.load_block(data, offset: offset, count: 128, mut m)

107.

            total = total +% 128

108.

            Blake2b.compress(mut state, m, count_low: total, count_high: 0, is_last: false)

109.

            offset += 128

110.

        }

111.

        let rem: usize = byte_len - offset

112.

        Blake2b.load_block(data, offset: offset, count: rem, mut m)

113.

        total = total +% (rem as u64)

114.

        Blake2b.compress(mut state, m, count_low: total, count_high: 0, is_last: true)

115.
116.

        for i in 0..digest_len {

117.

            let word: u64 = state[i >> 3]

118.

            out[i] = ((word >> (((i & 7) as u64) * 8)) & 0xFF) as u8

119.

        }

120.

        ConstantTime.wipe(mut state)

121.

        ConstantTime.wipe(mut m)

122.

        ConstantTime.end_timing_safe(dit_tok)

123.

    }

124.

}

125.
126.

suite "RFC 7693 BLAKE2b (Pure al)" {

127.

    test "BLAKE2b-512 matches official RFC 7693 test vector for empty input" {

128.

        var empty: Span<u8> = StackBuf.alloc(1)

129.

        var digest: Span<u8> = StackBuf.alloc(64)

130.

        Blake2b.hash(empty, byte_len: 0, mut digest, digest_len: 64)

131.

        // RFC 7693 BLAKE2b-512("") = 786a02f742015903...fe9be2ce

132.

        digest[0] == 0x78 && digest[1] == 0x6A && digest[2] == 0x02 && digest[3] == 0xF7

133.

            && digest[60] == 0xFE && digest[61] == 0x9B && digest[62] == 0xE2 && digest[63] == 0xCE

134.

    }

135.
136.

    test "BLAKE2b-512 matches official RFC 7693 test vector for 'abc'" {

137.

        var msg: Span<u8> = StackBuf.alloc(4)

138.

        msg[0] = 'a'; msg[1] = 'b'; msg[2] = 'c'

139.

        var digest: Span<u8> = StackBuf.alloc(64)

140.

        Blake2b.hash(msg, byte_len: 3, mut digest, digest_len: 64)

141.

        // RFC 7693 BLAKE2b-512("abc") = ba80a53f981c4d0d...d4009923

142.

        digest[0] == 0xBA && digest[1] == 0x80 && digest[2] == 0xA5 && digest[3] == 0x3F

143.

            && digest[60] == 0xD4 && digest[61] == 0x00 && digest[62] == 0x99 && digest[63] == 0x23

144.

    }

145.

}

146.

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette
