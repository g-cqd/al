# al.std.crypto.blake2b · API · al

> API documentation for al.std.crypto.blake2b (3 symbols) in crypto/blake2b.al.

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

CRYPTO · safe · 3 SYMBOLS

## al.std.crypto.blake2b

Source: [`crypto/blake2b.al`](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al) · [View crypto/blake2b.al on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/crypto/blake2b.al)

## Blake2b {#blake2b}

`struct`

```al
public struct Blake2b
```

**Definition:** [`crypto/blake2b.al:5`](/fr/api/source/crypto-blake2b-al#L5) · [GitHub `L5`](https://github.com/g-cqd/al/blob/main/stdlib/crypto/blake2b.al#L5)

RFC 7693 BLAKE2b cryptographic hash (1–64 byte digests) written in pure `al`. Uses SWAR nibble-packed `sigma` message schedule (zero table memory traffic!).

**Referenced by (26):**

- [`crypto/argon2.al:176`](/fr/api/source/crypto-argon2-al#L176) — `Blake2b.hash(prefixed, byte_len: in_len + 4, mut out, digest_len: target_len)`
- [`crypto/argon2.al:180`](/fr/api/source/crypto-argon2-al#L180) — `Blake2b.hash(prefixed, byte_len: in_len + 4, mut cur, digest_len: 64)`
- [`crypto/argon2.al:185`](/fr/api/source/crypto-argon2-al#L185) — `Blake2b.hash(cur, byte_len: 64, mut nxt, digest_len: 64)`
- [`crypto/argon2.al:191`](/fr/api/source/crypto-argon2-al#L191) — `Blake2b.hash(cur, byte_len: 64, mut nxt, digest_len: tail)`
- [`crypto/argon2.al:210`](/fr/api/source/crypto-argon2-al#L210) — `Blake2b.hash(buf, byte_len: total, mut seed_out, digest_len: 64)`
- [`crypto/blake2b.al:43`](/fr/api/source/crypto-blake2b-al#L43) — `var vd: u64 = Blake2b.rotr64(v[d] ^ va, 32)`
- [`crypto/blake2b.al:45`](/fr/api/source/crypto-blake2b-al#L45) — `var vb: u64 = Blake2b.rotr64(v[b] ^ vc, 24)`
- [`crypto/blake2b.al:47`](/fr/api/source/crypto-blake2b-al#L47) — `vd = Blake2b.rotr64(vd ^ va, 16)`
- [`crypto/blake2b.al:49`](/fr/api/source/crypto-blake2b-al#L49) — `vb = Blake2b.rotr64(vb ^ vc, 63)`
- [`crypto/blake2b.al:61`](/fr/api/source/crypto-blake2b-al#L61) — `v[i + 8] = Blake2b.iv(i)`
- [`crypto/blake2b.al:69`](/fr/api/source/crypto-blake2b-al#L69) — `let row: u64 = Blake2b.sigma_row(r)`
- [`crypto/blake2b.al:70`](/fr/api/source/crypto-blake2b-al#L70) — `Blake2b.g_mix(mut v, a: 0, b: 4, c: 8, d: 12, x: m[((row >> 0) & 15) as usize], y: m[((row >> 4) & 15) as usize])`
- [`crypto/blake2b.al:71`](/fr/api/source/crypto-blake2b-al#L71) — `Blake2b.g_mix(mut v, a: 1, b: 5, c: 9, d: 13, x: m[((row >> 8) & 15) as usize], y: m[((row >> 12) & 15) as usize])`
- [`crypto/blake2b.al:72`](/fr/api/source/crypto-blake2b-al#L72) — `Blake2b.g_mix(mut v, a: 2, b: 6, c: 10, d: 14, x: m[((row >> 16) & 15) as usize], y: m[((row >> 20) & 15) as usize])`
- [`crypto/blake2b.al:73`](/fr/api/source/crypto-blake2b-al#L73) — `Blake2b.g_mix(mut v, a: 3, b: 7, c: 11, d: 15, x: m[((row >> 24) & 15) as usize], y: m[((row >> 28) & 15) as usize])`

---

### Blake2b.compress {#blake2b-compress}

`method` · **☑ FormalSAT VERIFIED**

```al
fun Blake2b.compress(mut state: named(name: "Span", args: [AlParse.TypeExpr.named(name: "u64", args: [])]), m: named(name: "Span", args: [AlParse.TypeExpr.named(name: "u64", args: [])]), count_low: named(name: "u64", args: []), count_high: named(name: "u64", args: []), is_last: named(name: "bool", args: []))
```

**Definition:** [`crypto/blake2b.al:57`](/fr/api/source/crypto-blake2b-al#L57) · [GitHub `L57`](https://github.com/g-cqd/al/blob/main/stdlib/crypto/blake2b.al#L57)

Compresses one 128-byte block `m` (`16 x u64`) into `state` (`8 x u64`).

**Referenced by (2):**

- [`crypto/blake2b.al:107`](/fr/api/source/crypto-blake2b-al#L107) — `Blake2b.compress(mut state, m, count_low: total, count_high: 0, is_last: false)`
- [`crypto/blake2b.al:113`](/fr/api/source/crypto-blake2b-al#L113) — `Blake2b.compress(mut state, m, count_low: total, count_high: 0, is_last: true)`

---

### Blake2b.hash {#blake2b-hash}

`method` · **☑ FormalSAT VERIFIED**

```al
fun Blake2b.hash(data: named(name: "Span", args: [AlParse.TypeExpr.named(name: "u8", args: [])]), byte_len: named(name: "usize", args: []), mut out: named(name: "Span", args: [AlParse.TypeExpr.named(name: "u8", args: [])]), digest_len: named(name: "usize", args: []))
```

**Definition:** [`crypto/blake2b.al:95`](/fr/api/source/crypto-blake2b-al#L95) · [GitHub `L95`](https://github.com/g-cqd/al/blob/main/stdlib/crypto/blake2b.al#L95)

Computes unkeyed RFC 7693 BLAKE2b digest (`1 <= digest_len <= 64`) under hardware `PSTATE.DIT`.

**Referenced by (7):**

- [`crypto/argon2.al:176`](/fr/api/source/crypto-argon2-al#L176) — `Blake2b.hash(prefixed, byte_len: in_len + 4, mut out, digest_len: target_len)`
- [`crypto/argon2.al:180`](/fr/api/source/crypto-argon2-al#L180) — `Blake2b.hash(prefixed, byte_len: in_len + 4, mut cur, digest_len: 64)`
- [`crypto/argon2.al:185`](/fr/api/source/crypto-argon2-al#L185) — `Blake2b.hash(cur, byte_len: 64, mut nxt, digest_len: 64)`
- [`crypto/argon2.al:191`](/fr/api/source/crypto-argon2-al#L191) — `Blake2b.hash(cur, byte_len: 64, mut nxt, digest_len: tail)`
- [`crypto/argon2.al:210`](/fr/api/source/crypto-argon2-al#L210) — `Blake2b.hash(buf, byte_len: total, mut seed_out, digest_len: 64)`
- [`crypto/blake2b.al:129`](/fr/api/source/crypto-blake2b-al#L129) — `Blake2b.hash(empty, byte_len: 0, mut digest, digest_len: 64)`
- [`crypto/blake2b.al:139`](/fr/api/source/crypto-blake2b-al#L139) — `Blake2b.hash(msg, byte_len: 3, mut digest, digest_len: 64)`

---

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

Sur cette page

1. [Blake2b](https://g-cqd.github.io/al/fr/api/al-std-crypto-blake2b#blake2b)
2. [Blake2b.compress](https://g-cqd.github.io/al/fr/api/al-std-crypto-blake2b#blake2b-compress)
3. [Blake2b.hash](https://g-cqd.github.io/al/fr/api/al-std-crypto-blake2b#blake2b-hash)
