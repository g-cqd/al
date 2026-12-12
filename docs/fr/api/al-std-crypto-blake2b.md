# al.std.crypto.blake2b · API · al

> Pure-`al` RFC 7693 BLAKE2b cryptographic hash function (`Blake2b.hash`) verified against official RFC test vectors. (3 symbols in crypto/blake2b.al).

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

Sur cette page

1. [Blake2b](https://g-cqd.github.io/al/fr/api/al-std-crypto-blake2b#blake2b)
2. [Blake2b.compress](https://g-cqd.github.io/al/fr/api/al-std-crypto-blake2b#blake2b-compress)
3. [Blake2b.hash](https://g-cqd.github.io/al/fr/api/al-std-crypto-blake2b#blake2b-hash)

1. [Accueil](https://g-cqd.github.io/al/fr/)
2. [API](https://g-cqd.github.io/al/fr/api)
3. al.std.crypto.blake2b

CRYPTO · safe · 3 SYMBOLS · ☑ 2 VERIFIED

## al.std.crypto.blake2b

Pure-\`al\` RFC 7693 BLAKE2b cryptographic hash function (\`Blake2b.hash\`) verified against official RFC test vectors.

Source: [`crypto/blake2b.al`](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al)· [View crypto/blake2b.al on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/crypto/blake2b.al)

Symbols in al.std.crypto.blake2b

[Blake2b (struct)](https://g-cqd.github.io/al/fr/api/al-std-crypto-blake2b#blake2b)

## [Blake2b](https://g-cqd.github.io/al/fr/api/al-std-crypto-blake2b#blake2b)

struct

```al
pub struct Blake2b
```

Definition: [crypto/blake2b.al:6](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L6)· [GitHub L6](https://github.com/g-cqd/al/blob/main/stdlib/crypto/blake2b.al#L6)

RFC 7693 BLAKE2b cryptographic hash (1–64 byte digests) written in pure `al`. Uses SWAR nibble-packed `sigma` message schedule (zero table memory traffic!).

Referenced by (26)

- [crypto/argon2.al:177](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L177) — `Blake2b.hash(prefixed, byte_len: in_len + 4, mut out, digest_len: target_len)`
- [crypto/argon2.al:181](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L181) — `Blake2b.hash(prefixed, byte_len: in_len + 4, mut cur, digest_len: 64)`
- [crypto/argon2.al:186](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L186) — `Blake2b.hash(cur, byte_len: 64, mut nxt, digest_len: 64)`
- [crypto/argon2.al:192](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L192) — `Blake2b.hash(cur, byte_len: 64, mut nxt, digest_len: tail)`
- [crypto/argon2.al:211](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L211) — `Blake2b.hash(buf, byte_len: total, mut seed_out, digest_len: 64)`
- [crypto/blake2b.al:44](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L44) — `var vd: u64 = Blake2b.rotr64(v\[d\] ^ va, 32)`
- [crypto/blake2b.al:46](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L46) — `var vb: u64 = Blake2b.rotr64(v\[b\] ^ vc, 24)`
- [crypto/blake2b.al:48](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L48) — `vd = Blake2b.rotr64(vd ^ va, 16)`
- [crypto/blake2b.al:50](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L50) — `vb = Blake2b.rotr64(vb ^ vc, 63)`
- [crypto/blake2b.al:62](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L62) — `v\[i + 8\] = Blake2b.iv(i)`
- [crypto/blake2b.al:70](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L70) — `let row: u64 = Blake2b.sigma_row(r)`
- [crypto/blake2b.al:71](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L71) — `Blake2b.g_mix(mut v, a: 0, b: 4, c: 8, d: 12, x: m\[((row >> 0) & 15) as usize\], y: m\[((row >> 4) & 15) as usize\])`
- [crypto/blake2b.al:72](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L72) — `Blake2b.g_mix(mut v, a: 1, b: 5, c: 9, d: 13, x: m\[((row >> 8) & 15) as usize\], y: m\[((row >> 12) & 15) as usize\])`
- [crypto/blake2b.al:73](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L73) — `Blake2b.g_mix(mut v, a: 2, b: 6, c: 10, d: 14, x: m\[((row >> 16) & 15) as usize\], y: m\[((row >> 20) & 15) as usize\])`
- [crypto/blake2b.al:74](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L74) — `Blake2b.g_mix(mut v, a: 3, b: 7, c: 11, d: 15, x: m\[((row >> 24) & 15) as usize\], y: m\[((row >> 28) & 15) as usize\])`
- [crypto/blake2b.al:75](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L75) — `Blake2b.g_mix(mut v, a: 0, b: 5, c: 10, d: 15, x: m\[((row >> 32) & 15) as usize\], y: m\[((row >> 36) & 15) as usize\])`
- [crypto/blake2b.al:76](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L76) — `Blake2b.g_mix(mut v, a: 1, b: 6, c: 11, d: 12, x: m\[((row >> 40) & 15) as usize\], y: m\[((row >> 44) & 15) as usize\])`
- [crypto/blake2b.al:77](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L77) — `Blake2b.g_mix(mut v, a: 2, b: 7, c: 8, d: 13, x: m\[((row >> 48) & 15) as usize\], y: m\[((row >> 52) & 15) as usize\])`
- [crypto/blake2b.al:78](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L78) — `Blake2b.g_mix(mut v, a: 3, b: 4, c: 9, d: 14, x: m\[((row >> 56) & 15) as usize\], y: m\[((row >> 60) & 15) as usize\])`
- [crypto/blake2b.al:99](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L99) — `for i in 0..8 { state\[i\] = Blake2b.iv(i) }`

### [Blake2b.compress](https://g-cqd.github.io/al/fr/api/al-std-crypto-blake2b#blake2b-compress)

method ☑ FormalSAT VERIFIED

```al
pub fun compress(mut state: Span<u64>, _ m: Span<u64>, count_low: u64, count_high: u64, is_last: bool)
```

Definition: [crypto/blake2b.al:58](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L58)· [GitHub L58](https://github.com/g-cqd/al/blob/main/stdlib/crypto/blake2b.al#L58)

Compresses one 128-byte block `m` (`16 x u64`) into `state` (`8 x u64`).

Referenced by (2)

- [crypto/blake2b.al:108](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L108) — `Blake2b.compress(mut state, m, count_low: total, count_high: 0, is_last: false)`
- [crypto/blake2b.al:114](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L114) — `Blake2b.compress(mut state, m, count_low: total, count_high: 0, is_last: true)`

### [Blake2b.hash](https://g-cqd.github.io/al/fr/api/al-std-crypto-blake2b#blake2b-hash)

method ☑ FormalSAT VERIFIED

```al
pub fun hash(_ data: Span<u8>, byte_len: usize, mut out: Span<u8>, digest_len: usize)
```

Definition: [crypto/blake2b.al:96](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L96)· [GitHub L96](https://github.com/g-cqd/al/blob/main/stdlib/crypto/blake2b.al#L96)

Computes unkeyed RFC 7693 BLAKE2b digest (`1 <= digest_len <= 64`) under hardware `PSTATE.DIT`.

Referenced by (7)

- [crypto/argon2.al:177](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L177) — `Blake2b.hash(prefixed, byte_len: in_len + 4, mut out, digest_len: target_len)`
- [crypto/argon2.al:181](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L181) — `Blake2b.hash(prefixed, byte_len: in_len + 4, mut cur, digest_len: 64)`
- [crypto/argon2.al:186](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L186) — `Blake2b.hash(cur, byte_len: 64, mut nxt, digest_len: 64)`
- [crypto/argon2.al:192](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L192) — `Blake2b.hash(cur, byte_len: 64, mut nxt, digest_len: tail)`
- [crypto/argon2.al:211](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L211) — `Blake2b.hash(buf, byte_len: total, mut seed_out, digest_len: 64)`
- [crypto/blake2b.al:130](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L130) — `Blake2b.hash(empty, byte_len: 0, mut digest, digest_len: 64)`
- [crypto/blake2b.al:140](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L140) — `Blake2b.hash(msg, byte_len: 3, mut digest, digest_len: 64)`

[Previous Module al.std.crypto.argon2](https://g-cqd.github.io/al/fr/api/al-std-crypto-argon2) [Next Module al.std.crypto.constant_time](https://g-cqd.github.io/al/fr/api/al-std-crypto-constant_time)

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

Sur cette page

1. [Blake2b](https://g-cqd.github.io/al/fr/api/al-std-crypto-blake2b#blake2b)
2. [Blake2b.compress](https://g-cqd.github.io/al/fr/api/al-std-crypto-blake2b#blake2b-compress)
3. [Blake2b.hash](https://g-cqd.github.io/al/fr/api/al-std-crypto-blake2b#blake2b-hash)
