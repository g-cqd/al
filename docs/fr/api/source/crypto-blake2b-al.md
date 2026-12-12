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

```al
/// Pure-`al` RFC 7693 BLAKE2b cryptographic hash function (`Blake2b.hash`) verified against official RFC test vectors.
mod al.std.crypto.blake2b

/// RFC 7693 BLAKE2b cryptographic hash (1–64 byte digests) written in pure `al`.
/// Uses SWAR nibble-packed `sigma` message schedule (zero table memory traffic!).
pub struct Blake2b {
    private fun iv(_ i: usize) -> u64 {
        switch i {
            case 0 { 0x6a09e667f3bcc908 }
            case 1 { 0xbb67ae8584caa73b }
            case 2 { 0x3c6ef372fe94f82b }
            case 3 { 0xa54ff53a5f1d36f1 }
            case 4 { 0x510e527fade682d1 }
            case 5 { 0x9b05688c2b3e6c1f }
            case 6 { 0x1f83d9abfb41bd6b }
            default { 0x5be0cd19137e2179 }
        }
    }

    private fun sigma_row(_ round: usize) -> u64 {
        switch round % 10 {
            case 0 { 0xFEDCBA9876543210 }
            case 1 { 0x357B20C16DF984AE }
            case 2 { 0x491763EADF250C8B }
            case 3 { 0x8F04A562EBCD1397 }
            case 4 { 0xD386CB1EFA427509 }
            case 5 { 0x91EF57D438B0A6C2 }
            case 6 { 0xB8293670A4DEF15C }
            case 7 { 0xA2684F05931CE7BD }
            case 8 { 0x5A417D2C803B9EF6 }
            default { 0x0DC3E9BF5167482A }
        }
    }

    private fun rotr64(_ x: u64, _ n: u64) -> u64
    spec {
        requires n >= 1 && n < 64
    } {
        (x >> n) | (x << (64 - n))
    }

    private fun g_mix(mut v: Span<u64>, a: usize, b: usize, c: usize, d: usize, x: u64, y: u64) {
        var va: u64 = v[a] +% v[b] +% x
        var vd: u64 = Blake2b.rotr64(v[d] ^ va, 32)
        var vc: u64 = v[c] +% vd
        var vb: u64 = Blake2b.rotr64(v[b] ^ vc, 24)
        va = va +% vb +% y
        vd = Blake2b.rotr64(vd ^ va, 16)
        vc = vc +% vd
        vb = Blake2b.rotr64(vb ^ vc, 63)
        v[a] = va
        v[b] = vb
        v[c] = vc
        v[d] = vd
    }

    /// Compresses one 128-byte block `m` (`16 x u64`) into `state` (`8 x u64`).
    pub fun compress(mut state: Span<u64>, _ m: Span<u64>, count_low: u64, count_high: u64, is_last: bool) {
        var v: Span<u64> = StackBuf.alloc_u64(16)
        for i in 0..8 {
            v[i] = state[i]
            v[i + 8] = Blake2b.iv(i)
        }
        v[12] = v[12] ^ count_low
        v[13] = v[13] ^ count_high
        if is_last {
            v[14] = v[14] ^ 0xFFFFFFFFFFFFFFFF
        }
        for r in 0..12 {
            let row: u64 = Blake2b.sigma_row(r)
            Blake2b.g_mix(mut v, a: 0, b: 4, c: 8, d: 12, x: m[((row >> 0) & 15) as usize], y: m[((row >> 4) & 15) as usize])
            Blake2b.g_mix(mut v, a: 1, b: 5, c: 9, d: 13, x: m[((row >> 8) & 15) as usize], y: m[((row >> 12) & 15) as usize])
            Blake2b.g_mix(mut v, a: 2, b: 6, c: 10, d: 14, x: m[((row >> 16) & 15) as usize], y: m[((row >> 20) & 15) as usize])
            Blake2b.g_mix(mut v, a: 3, b: 7, c: 11, d: 15, x: m[((row >> 24) & 15) as usize], y: m[((row >> 28) & 15) as usize])
            Blake2b.g_mix(mut v, a: 0, b: 5, c: 10, d: 15, x: m[((row >> 32) & 15) as usize], y: m[((row >> 36) & 15) as usize])
            Blake2b.g_mix(mut v, a: 1, b: 6, c: 11, d: 12, x: m[((row >> 40) & 15) as usize], y: m[((row >> 44) & 15) as usize])
            Blake2b.g_mix(mut v, a: 2, b: 7, c: 8, d: 13, x: m[((row >> 48) & 15) as usize], y: m[((row >> 52) & 15) as usize])
            Blake2b.g_mix(mut v, a: 3, b: 4, c: 9, d: 14, x: m[((row >> 56) & 15) as usize], y: m[((row >> 60) & 15) as usize])
        }
        for i in 0..8 {
            state[i] = state[i] ^ v[i] ^ v[i + 8]
        }
        ConstantTime.wipe(mut v)
    }

    private fun load_block(_ data: Span<u8>, offset: usize, count: usize, mut m: Span<u64>) {
        for w in 0..16 { m[w] = 0 }
        for i in 0..count {
            let word: usize = i >> 3
            let shift: u64 = ((i & 7) as u64) * 8
            m[word] = m[word] | ((data[offset + i] as u64) << shift)
        }
    }

    /// Computes unkeyed RFC 7693 BLAKE2b digest (`1 <= digest_len <= 64`) under hardware `PSTATE.DIT`.
    pub fun hash(_ data: Span<u8>, byte_len: usize, mut out: Span<u8>, digest_len: usize) {
        let dit_tok: u64 = ConstantTime.begin_timing_safe()
        var state: Span<u64> = StackBuf.alloc_u64(8)
        for i in 0..8 { state[i] = Blake2b.iv(i) }
        state[0] = state[0] ^ (0x01010000 | (digest_len as u64))

        var m: Span<u64> = StackBuf.alloc_u64(16)
        var offset: usize = 0
        var total: u64 = 0
        for (byte_len - offset) > 128 limit byte_len - offset {
            Blake2b.load_block(data, offset: offset, count: 128, mut m)
            total = total +% 128
            Blake2b.compress(mut state, m, count_low: total, count_high: 0, is_last: false)
            offset += 128
        }
        let rem: usize = byte_len - offset
        Blake2b.load_block(data, offset: offset, count: rem, mut m)
        total = total +% (rem as u64)
        Blake2b.compress(mut state, m, count_low: total, count_high: 0, is_last: true)

        for i in 0..digest_len {
            let word: u64 = state[i >> 3]
            out[i] = ((word >> (((i & 7) as u64) * 8)) & 0xFF) as u8
        }
        ConstantTime.wipe(mut state)
        ConstantTime.wipe(mut m)
        ConstantTime.end_timing_safe(dit_tok)
    }
}

suite "RFC 7693 BLAKE2b (Pure al)" {
    test "BLAKE2b-512 matches official RFC 7693 test vector for empty input" {
        var empty: Span<u8> = StackBuf.alloc(1)
        var digest: Span<u8> = StackBuf.alloc(64)
        Blake2b.hash(empty, byte_len: 0, mut digest, digest_len: 64)
        // RFC 7693 BLAKE2b-512("") = 786a02f742015903...fe9be2ce
        digest[0] == 0x78 && digest[1] == 0x6A && digest[2] == 0x02 && digest[3] == 0xF7
            && digest[60] == 0xFE && digest[61] == 0x9B && digest[62] == 0xE2 && digest[63] == 0xCE
    }

    test "BLAKE2b-512 matches official RFC 7693 test vector for 'abc'" {
        var msg: Span<u8> = StackBuf.alloc(4)
        msg[0] = 'a'; msg[1] = 'b'; msg[2] = 'c'
        var digest: Span<u8> = StackBuf.alloc(64)
        Blake2b.hash(msg, byte_len: 3, mut digest, digest_len: 64)
        // RFC 7693 BLAKE2b-512("abc") = ba80a53f981c4d0d...d4009923
        digest[0] == 0xBA && digest[1] == 0x80 && digest[2] == 0xA5 && digest[3] == 0x3F
            && digest[60] == 0xD4 && digest[61] == 0x00 && digest[62] == 0x99 && digest[63] == 0x23
    }
}

```

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette
