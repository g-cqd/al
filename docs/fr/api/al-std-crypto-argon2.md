# al.std.crypto.argon2 · API · al

> API documentation for al.std.crypto.argon2 (8 symbols) in crypto/argon2.al.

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

1. [Argon2Variant](https://g-cqd.github.io/al/fr/api/al-std-crypto-argon2#argon2variant)
2. [Argon2](https://g-cqd.github.io/al/fr/api/al-std-crypto-argon2#argon2)
3. [Argon2.valid_params](https://g-cqd.github.io/al/fr/api/al-std-crypto-argon2#argon2-valid_params)
4. [Argon2.lane_length](https://g-cqd.github.io/al/fr/api/al-std-crypto-argon2#argon2-lane_length)
5. [Argon2.blamka](https://g-cqd.github.io/al/fr/api/al-std-crypto-argon2#argon2-blamka)
6. [Argon2.reference_column](https://g-cqd.github.io/al/fr/api/al-std-crypto-argon2#argon2-reference_column)
7. [Argon2.hash](https://g-cqd.github.io/al/fr/api/al-std-crypto-argon2#argon2-hash)
8. [Argon2.verify](https://g-cqd.github.io/al/fr/api/al-std-crypto-argon2#argon2-verify)

1. [Accueil](https://g-cqd.github.io/al/fr/)
2. [API](https://g-cqd.github.io/al/fr/api)
3. al.std.crypto.argon2

CRYPTO · safe · 8 SYMBOLS

## al.std.crypto.argon2

Source: [`crypto/argon2.al`](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al) · [View crypto/argon2.al on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/crypto/argon2.al)

**Imports:** [`al.std.crypto.blake2b`](/fr/api/al-std-crypto-blake2b), [`al.std.crypto.constant_time`](/fr/api/al-std-crypto-constant_time)

## Argon2Variant {#argon2variant}

`enum`

```al
enum Argon2Variant { d, i, id }
```

**Definition:** [`crypto/argon2.al:7`](/fr/api/source/crypto-argon2-al#L7) · [GitHub `L7`](https://github.com/g-cqd/al/blob/main/stdlib/crypto/argon2.al#L7)

RFC 9106 Argon2 variants (`d = 0`, `i = 1`, `id = 2`).

---

## Argon2 {#argon2}

`struct`

```al
public struct Argon2
```

**Definition:** [`crypto/argon2.al:13`](/fr/api/source/crypto-argon2-al#L13) · [GitHub `L13`](https://github.com/g-cqd/al/blob/main/stdlib/crypto/argon2.al#L13)

Timing-safe NEON+SHA3 RFC 9106 Argon2 (`Argon2d`, `Argon2i`, `Argon2id`) in 100% pure `al`: - Imports [`Blake2b`](/fr/api/al-std-crypto-blake2b#blake2b) (`al.std.crypto.blake2b`) and [`ConstantTime`](/fr/api/al-std-crypto-constant_time#constanttime) (`al.std.crypto.constant_time`) via `use` - Hardware ARMv8.4 `PSTATE.DIT` + 128-bit `Simd2<u64>` (`UMULL.2D` + `XAR` + `EOR3` + `EXT.16B`) - Page-aligned `mmap`/`munmap` memory arena with volatile zeroing + constant-time [`Argon2.verify`](#argon2-verify)

**Referenced by (38):**

- [`crypto/argon2.al:60`](/fr/api/source/crypto-argon2-al#L60) — `for row in 0..8 { Argon2.permute_stripe(mut z, base: row * 16, s: 2) }`
- [`crypto/argon2.al:61`](/fr/api/source/crypto-argon2-al#L61) — `for col in 0..8 { Argon2.permute_stripe(mut z, base: col * 2, s: 16) }`
- [`crypto/argon2.al:73`](/fr/api/source/crypto-argon2-al#L73) — `Argon2.permute_block(mut z)`
- [`crypto/argon2.al:92`](/fr/api/source/crypto-argon2-al#L92) — `Argon2.permute_block(mut z)`
- [`crypto/argon2.al:99`](/fr/api/source/crypto-argon2-al#L99) — `Argon2.compress_zero_block(mut scratch, input)`
- [`crypto/argon2.al:100`](/fr/api/source/crypto-argon2-al#L100) — `Argon2.compress_zero_block(mut address, scratch)`
- [`crypto/argon2.al:124`](/fr/api/source/crypto-argon2-al#L124) — `if pass == 0 && slice == 0 { Argon2.next_addresses(mut address, mut input, mut scratch) }`
- [`crypto/argon2.al:132`](/fr/api/source/crypto-argon2-al#L132) — `if (idx & 127) == 0 { Argon2.next_addresses(mut address, mut input, mut scratch) }`
- [`crypto/argon2.al:142`](/fr/api/source/crypto-argon2-al#L142) — `Argon2.init_address_state(`
- [`crypto/argon2.al:152`](/fr/api/source/crypto-argon2-al#L152) — `let pseudo: u64 = Argon2.next_pseudo(mem, lane_base: lane_base, prev: prev, idx: idx, independent: indep, mut address, mut input, mut scratch)`
- [`crypto/argon2.al:154`](/fr/api/source/crypto-argon2-al#L154) — `let ref_col: u32 = Argon2.reference_column(pass: pass, slice: slice, lane_len: lane_len, index: idx, pseudo_low: (pseudo & 0xFFFFFFFF) as u32, same_lane: ref_lane == lane)`
- [`crypto/argon2.al:155`](/fr/api/source/crypto-argon2-al#L155) — `Argon2.compress_block_with_scratch(`
- [`crypto/argon2.al:173`](/fr/api/source/crypto-argon2-al#L173) — `Argon2.write_le32(mut prefixed, at: 0, target_len as u32)`
- [`crypto/argon2.al:202`](/fr/api/source/crypto-argon2-al#L202) — `Argon2.write_le32(mut buf, at: 0, lanes); Argon2.write_le32(mut buf, at: 4, tag_len)`
- [`crypto/argon2.al:203`](/fr/api/source/crypto-argon2-al#L203) — `Argon2.write_le32(mut buf, at: 8, memory_kib); Argon2.write_le32(mut buf, at: 12, passes)`

---

### Argon2.valid_params {#argon2-valid_params}

`method` · `1 ensures` · **☑ FormalSAT PROVEN (2)**

```al
fun Argon2.valid_params(memory_kib: named(name: "u32", args: []), passes: named(name: "u32", args: []), lanes: named(name: "u32", args: []), tag_len: named(name: "u32", args: [])) -> named(name: "bool", args: [])
```

**Definition:** [`crypto/argon2.al:15`](/fr/api/source/crypto-argon2-al#L15) · [GitHub `L15`](https://github.com/g-cqd/al/blob/main/stdlib/crypto/argon2.al#L15)

RFC 9106 parameter validation (proven by FormalSAT).

**Referenced by (1):**

- [`crypto/argon2.al:268`](/fr/api/source/crypto-argon2-al#L268) — `if !Argon2.valid_params(memory_kib: memory_kib, passes: passes, lanes: lanes, tag_len: tag_out.len as u32) { return -1 }`

---

### Argon2.lane_length {#argon2-lane_length}

`method` · `2 requires · 1 ensures` · **☑ FormalSAT PROVEN (5)**

```al
fun Argon2.lane_length(memory_kib: named(name: "u32", args: []), lanes: named(name: "u32", args: [])) -> named(name: "u32", args: [])
```

**Definition:** [`crypto/argon2.al:23`](/fr/api/source/crypto-argon2-al#L23) · [GitHub `L23`](https://github.com/g-cqd/al/blob/main/stdlib/crypto/argon2.al#L23)

Computes RFC 9106 `lane_length = (memory_kib / (4 * lanes)) * 4` (proven multiple of 4).

**Referenced by (1):**

- [`crypto/argon2.al:270`](/fr/api/source/crypto-argon2-al#L270) — `let lane_len: u32 = Argon2.lane_length(memory_kib: memory_kib, lanes: lanes)`

---

### Argon2.blamka {#argon2-blamka}

`method` · **☑ FormalSAT VERIFIED**

```al
fun Argon2.blamka(x: named(name: "u64", args: []), y: named(name: "u64", args: [])) -> named(name: "u64", args: [])
```

**Definition:** [`crypto/argon2.al:33`](/fr/api/source/crypto-argon2-al#L33) · [GitHub `L33`](https://github.com/g-cqd/al/blob/main/stdlib/crypto/argon2.al#L33)

RFC 9106 BlaMka multiply-add: `x + y + 2 * lo32(x) * lo32(y) (mod 2^64)`.

---

### Argon2.reference_column {#argon2-reference_column}

`method` · **☑ FormalSAT PROVEN (3)**

```al
fun Argon2.reference_column(pass: named(name: "u32", args: []), slice: named(name: "u32", args: []), lane_len: named(name: "u32", args: []), index: named(name: "u32", args: []), pseudo_low: named(name: "u32", args: []), same_lane: named(name: "bool", args: [])) -> named(name: "u32", args: [])
```

**Definition:** [`crypto/argon2.al:104`](/fr/api/source/crypto-argon2-al#L104) · [GitHub `L104`](https://github.com/g-cqd/al/blob/main/stdlib/crypto/argon2.al#L104)

RFC 9106 §3.4.1.2 branchless reference column calculation.

**Referenced by (1):**

- [`crypto/argon2.al:154`](/fr/api/source/crypto-argon2-al#L154) — `let ref_col: u32 = Argon2.reference_column(pass: pass, slice: slice, lane_len: lane_len, index: idx, pseudo_low: (pseudo & 0xFFFFFFFF) as u32, same_lane: ref_lane == lane)`

---

### Argon2.hash {#argon2-hash}

`method` · **☑ FormalSAT VERIFIED**

```al
fun Argon2.hash(pwd: named(name: "Span", args: [AlParse.TypeExpr.named(name: "u8", args: [])]), salt: named(name: "Span", args: [AlParse.TypeExpr.named(name: "u8", args: [])]), secret: named(name: "Span", args: [AlParse.TypeExpr.named(name: "u8", args: [])]), ad: named(name: "Span", args: [AlParse.TypeExpr.named(name: "u8", args: [])]), memory_kib: named(name: "u32", args: []), passes: named(name: "u32", args: []), lanes: named(name: "u32", args: []), variant: named(name: "u32", args: []), threads: named(name: "u32", args: []), mut tag_out: named(name: "Span", args: [AlParse.TypeExpr.named(name: "u8", args: [])])) -> named(name: "i32", args: [])
```

**Definition:** [`crypto/argon2.al:264`](/fr/api/source/crypto-argon2-al#L264) · [GitHub `L264`](https://github.com/g-cqd/al/blob/main/stdlib/crypto/argon2.al#L264)

Computes full RFC 9106 Argon2 (`variant`: 0=d, 1=i, 2=id) under hardware `PSTATE.DIT` + `mmap`/`munmap` + volatile wipe.

**Referenced by (5):**

- [`crypto/argon2.al:292`](/fr/api/source/crypto-argon2-al#L292) — `let rc: i32 = Argon2.hash(pwd, salt, secret, ad, memory_kib: memory_kib, passes: passes, lanes: lanes, variant: variant, threads: threads, mut computed)`
- [`crypto/argon2.al:305`](/fr/api/source/crypto-argon2-al#L305) — `let rc1: i32 = Argon2.hash(pwd, salt, sec, ad, memory_kib: 32, passes: 3, lanes: 4, variant: 2, threads: 1, mut tag1)`
- [`crypto/argon2.al:306`](/fr/api/source/crypto-argon2-al#L306) — `let rc4: i32 = Argon2.hash(pwd, salt, sec, ad, memory_kib: 32, passes: 3, lanes: 4, variant: 2, threads: 4, mut tag4)`
- [`crypto/argon2.al:318`](/fr/api/source/crypto-argon2-al#L318) — `let rcd: i32 = Argon2.hash(pwd, salt, sec, ad, memory_kib: 32, passes: 3, lanes: 4, variant: 0, threads: 2, mut tag_d)`
- [`crypto/argon2.al:319`](/fr/api/source/crypto-argon2-al#L319) — `let rci: i32 = Argon2.hash(pwd, salt, sec, ad, memory_kib: 32, passes: 3, lanes: 4, variant: 1, threads: 2, mut tag_i)`

---

### Argon2.verify {#argon2-verify}

`method` · **☑ FormalSAT VERIFIED**

```al
fun Argon2.verify(expected_tag: named(name: "Span", args: [AlParse.TypeExpr.named(name: "u8", args: [])]), pwd: named(name: "Span", args: [AlParse.TypeExpr.named(name: "u8", args: [])]), salt: named(name: "Span", args: [AlParse.TypeExpr.named(name: "u8", args: [])]), secret: named(name: "Span", args: [AlParse.TypeExpr.named(name: "u8", args: [])]), ad: named(name: "Span", args: [AlParse.TypeExpr.named(name: "u8", args: [])]), memory_kib: named(name: "u32", args: []), passes: named(name: "u32", args: []), lanes: named(name: "u32", args: []), variant: named(name: "u32", args: []), threads: named(name: "u32", args: [])) -> named(name: "bool", args: [])
```

**Definition:** [`crypto/argon2.al:287`](/fr/api/source/crypto-argon2-al#L287) · [GitHub `L287`](https://github.com/g-cqd/al/blob/main/stdlib/crypto/argon2.al#L287)

Constant-time password verification: derives tag under `PSTATE.DIT`, compares via [`ConstantTime.equal_bytes`](/fr/api/al-std-crypto-constant_time#constanttime-equal_bytes), wipes computed tag.

**Referenced by (2):**

- [`crypto/argon2.al:307`](/fr/api/source/crypto-argon2-al#L307) — `let ok_ver: bool = Argon2.verify(tag1, pwd, salt, sec, ad, memory_kib: 32, passes: 3, lanes: 4, variant: 2, threads: 4)`
- [`crypto/argon2.al:309`](/fr/api/source/crypto-argon2-al#L309) — `let bad_ver: bool = Argon2.verify(tag4, pwd, salt, sec, ad, memory_kib: 32, passes: 3, lanes: 4, variant: 2, threads: 4)`

---

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

Sur cette page

1. [Argon2Variant](https://g-cqd.github.io/al/fr/api/al-std-crypto-argon2#argon2variant)
2. [Argon2](https://g-cqd.github.io/al/fr/api/al-std-crypto-argon2#argon2)
3. [Argon2.valid_params](https://g-cqd.github.io/al/fr/api/al-std-crypto-argon2#argon2-valid_params)
4. [Argon2.lane_length](https://g-cqd.github.io/al/fr/api/al-std-crypto-argon2#argon2-lane_length)
5. [Argon2.blamka](https://g-cqd.github.io/al/fr/api/al-std-crypto-argon2#argon2-blamka)
6. [Argon2.reference_column](https://g-cqd.github.io/al/fr/api/al-std-crypto-argon2#argon2-reference_column)
7. [Argon2.hash](https://g-cqd.github.io/al/fr/api/al-std-crypto-argon2#argon2-hash)
8. [Argon2.verify](https://g-cqd.github.io/al/fr/api/al-std-crypto-argon2#argon2-verify)
