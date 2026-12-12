# al.std.crypto.argon2 · API · al

> Timing-safe NEON+SHA3 RFC 9106 Argon2 (`Argon2d`, `Argon2i`, `Argon2id`) password KDF under hardware `PSTATE.DIT` + `mmap`/`munmap` + volatile wipe. (8 symbols in crypto/argon2.al).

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
3. [Argon2.valid_params](https://g-cqd.github.io/al/fr/api/al-std-crypto-argon2#argon2-valid-params)
4. [Argon2.lane_length](https://g-cqd.github.io/al/fr/api/al-std-crypto-argon2#argon2-lane-length)
5. [Argon2.blamka](https://g-cqd.github.io/al/fr/api/al-std-crypto-argon2#argon2-blamka)
6. [Argon2.reference_column](https://g-cqd.github.io/al/fr/api/al-std-crypto-argon2#argon2-reference-column)
7. [Argon2.hash](https://g-cqd.github.io/al/fr/api/al-std-crypto-argon2#argon2-hash)
8. [Argon2.verify](https://g-cqd.github.io/al/fr/api/al-std-crypto-argon2#argon2-verify)

1. [Accueil](https://g-cqd.github.io/al/fr/)
2. [API](https://g-cqd.github.io/al/fr/api)
3. al.std.crypto.argon2

CRYPTO · safe · 8 SYMBOLS · ☑ 6 VERIFIED

## al.std.crypto.argon2

Timing-safe NEON+SHA3 RFC 9106 Argon2 (\`Argon2d\`, \`Argon2i\`, \`Argon2id\`) password KDF under hardware \`PSTATE.DIT\` + \`mmap\`/\`munmap\` + volatile wipe.

Source: [`crypto/argon2.al`](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al)· [View crypto/argon2.al on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/crypto/argon2.al)· Imports: [`al.std.crypto.blake2b`](https://g-cqd.github.io/al/fr/api/al-std-crypto-blake2b) [`al.std.crypto.constant_time`](https://g-cqd.github.io/al/fr/api/al-std-crypto-constant_time)

Symbols in al.std.crypto.argon2

[Argon2Variant (enum)](https://g-cqd.github.io/al/fr/api/al-std-crypto-argon2#argon2variant) [Argon2 (struct)](https://g-cqd.github.io/al/fr/api/al-std-crypto-argon2#argon2)

## [Argon2Variant](https://g-cqd.github.io/al/fr/api/al-std-crypto-argon2#argon2variant)

enum

```al
pub enum Argon2Variant: u32
```

Definition: [crypto/argon2.al:8](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L8)· [GitHub L8](https://github.com/g-cqd/al/blob/main/stdlib/crypto/argon2.al#L8)

RFC 9106 Argon2 variants (`d = 0`, `i = 1`, `id = 2`).

Cases

`case d`

`case i`

`case id`

## [Argon2](https://g-cqd.github.io/al/fr/api/al-std-crypto-argon2#argon2)

struct

```al
pub struct Argon2
```

Definition: [crypto/argon2.al:14](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L14)· [GitHub L14](https://github.com/g-cqd/al/blob/main/stdlib/crypto/argon2.al#L14)

Timing-safe NEON+SHA3 RFC 9106 Argon2 (`Argon2d`, `Argon2i`, `Argon2id`) in 100% pure `al`: - Imports [`Blake2b`](/fr/api/al-std-crypto-blake2b#blake2b) (`al.std.crypto.blake2b`) and [`ConstantTime`](/fr/api/al-std-crypto-constant_time#constanttime) (`al.std.crypto.constant_time`) via `use` - Hardware ARMv8.4 `PSTATE.DIT` + 128-bit `Simd2<u64>` (`UMULL.2D` + `XAR` + `EOR3` + `EXT.16B`) - Page-aligned `mmap`/`munmap` memory arena with volatile zeroing + constant-time [`Argon2.verify`](#argon2-verify)

Referenced by (38)

- [crypto/argon2.al:61](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L61) — `for row in 0..8 { Argon2.permute_stripe(mut z, base: row \* 16, s: 2) }`
- [crypto/argon2.al:62](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L62) — `for col in 0..8 { Argon2.permute_stripe(mut z, base: col \* 2, s: 16) }`
- [crypto/argon2.al:74](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L74) — `Argon2.permute_block(mut z)`
- [crypto/argon2.al:93](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L93) — `Argon2.permute_block(mut z)`
- [crypto/argon2.al:100](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L100) — `Argon2.compress_zero_block(mut scratch, input)`
- [crypto/argon2.al:101](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L101) — `Argon2.compress_zero_block(mut address, scratch)`
- [crypto/argon2.al:125](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L125) — `if pass == 0 && slice == 0 { Argon2.next_addresses(mut address, mut input, mut scratch) }`
- [crypto/argon2.al:133](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L133) — `if (idx & 127) == 0 { Argon2.next_addresses(mut address, mut input, mut scratch) }`
- [crypto/argon2.al:143](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L143) — `Argon2.init_address_state(`
- [crypto/argon2.al:153](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L153) — `let pseudo: u64 = Argon2.next_pseudo(mem, lane_base: lane_base, prev: prev, idx: idx, independent: indep, mut address, mut input, mut scratch)`
- [crypto/argon2.al:155](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L155) — `let ref_col: u32 = Argon2.reference_column(pass: pass, slice: slice, lane_len: lane_len, index: idx, pseudo_low: (pseudo & 0xFFFFFFFF) as u32, same_lane: ref_lane == lane)`
- [crypto/argon2.al:156](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L156) — `Argon2.compress_block_with_scratch(`
- [crypto/argon2.al:174](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L174) — `Argon2.write_le32(mut prefixed, at: 0, target_len as u32)`
- [crypto/argon2.al:203](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L203) — `Argon2.write_le32(mut buf, at: 0, lanes); Argon2.write_le32(mut buf, at: 4, tag_len)`
- [crypto/argon2.al:204](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L204) — `Argon2.write_le32(mut buf, at: 8, memory_kib); Argon2.write_le32(mut buf, at: 12, passes)`
- [crypto/argon2.al:205](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L205) — `Argon2.write_le32(mut buf, at: 16, 0x13); Argon2.write_le32(mut buf, at: 20, variant)`
- [crypto/argon2.al:207](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L207) — `Argon2.write_le32(mut buf, at: p, pwd.len as u32); p += 4; for i in 0..pwd.len { buf\[p + i\] = pwd\[i\] }; p += pwd.len`
- [crypto/argon2.al:208](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L208) — `Argon2.write_le32(mut buf, at: p, salt.len as u32); p += 4; for i in 0..salt.len { buf\[p + i\] = salt\[i\] }; p += salt.len`
- [crypto/argon2.al:209](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L209) — `Argon2.write_le32(mut buf, at: p, secret.len as u32); p += 4; for i in 0..secret.len { buf\[p + i\] = secret\[i\] }; p += secret.len`
- [crypto/argon2.al:210](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L210) — `Argon2.write_le32(mut buf, at: p, ad.len as u32); p += 4; for i in 0..ad.len { buf\[p + i\] = ad\[i\] }`

### [Argon2.valid_params](https://g-cqd.github.io/al/fr/api/al-std-crypto-argon2#argon2-valid-params)

method 1 ensures ☑ FormalSAT PROVEN (2)

```al
pub fun valid_params(memory_kib: u32, passes: u32, lanes: u32, tag_len: u32) -> bool
```

Definition: [crypto/argon2.al:16](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L16)· [GitHub L16](https://github.com/g-cqd/al/blob/main/stdlib/crypto/argon2.al#L16)

RFC 9106 parameter validation (proven by FormalSAT).

Referenced by (1)

- [crypto/argon2.al:269](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L269) — `if !Argon2.valid_params(memory_kib: memory_kib, passes: passes, lanes: lanes, tag_len: tag_out.len as u32) { return -1 }`

### [Argon2.lane_length](https://g-cqd.github.io/al/fr/api/al-std-crypto-argon2#argon2-lane-length)

method 2 requires · 1 ensures ☑ FormalSAT PROVEN (5)

```al
pub fun lane_length(memory_kib: u32, lanes: u32) -> u32
```

Definition: [crypto/argon2.al:24](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L24)· [GitHub L24](https://github.com/g-cqd/al/blob/main/stdlib/crypto/argon2.al#L24)

Computes RFC 9106 `lane_length = (memory_kib / (4 * lanes)) * 4` (proven multiple of 4).

Referenced by (1)

- [crypto/argon2.al:271](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L271) — `let lane_len: u32 = Argon2.lane_length(memory_kib: memory_kib, lanes: lanes)`

### [Argon2.blamka](https://g-cqd.github.io/al/fr/api/al-std-crypto-argon2#argon2-blamka)

method ☑ FormalSAT VERIFIED

```al
pub fun blamka(_ x: u64, _ y: u64) -> u64
```

Definition: [crypto/argon2.al:34](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L34)· [GitHub L34](https://github.com/g-cqd/al/blob/main/stdlib/crypto/argon2.al#L34)

RFC 9106 BlaMka multiply-add: `x + y + 2 * lo32(x) * lo32(y) (mod 2^64)`.

### [Argon2.reference_column](https://g-cqd.github.io/al/fr/api/al-std-crypto-argon2#argon2-reference-column)

method ☑ FormalSAT PROVEN (3)

```al
pub fun reference_column(pass: u32, slice: u32, lane_len: u32, index: u32, pseudo_low: u32, same_lane: bool) -> u32
```

Definition: [crypto/argon2.al:105](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L105)· [GitHub L105](https://github.com/g-cqd/al/blob/main/stdlib/crypto/argon2.al#L105)

RFC 9106 §3.4.1.2 branchless reference column calculation.

Referenced by (1)

- [crypto/argon2.al:155](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L155) — `let ref_col: u32 = Argon2.reference_column(pass: pass, slice: slice, lane_len: lane_len, index: idx, pseudo_low: (pseudo & 0xFFFFFFFF) as u32, same_lane: ref_lane == lane)`

### [Argon2.hash](https://g-cqd.github.io/al/fr/api/al-std-crypto-argon2#argon2-hash)

method ☑ FormalSAT VERIFIED

```al
pub fun hash(_ pwd: Span<u8>, _ salt: Span<u8>, _ secret: Span<u8>, _ ad: Span<u8>, memory_kib: u32, passes: u32, lanes: u32, variant: u32, threads: u32, mut tag_out: Span<u8>) -> i32
```

Definition: [crypto/argon2.al:265](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L265)· [GitHub L265](https://github.com/g-cqd/al/blob/main/stdlib/crypto/argon2.al#L265)

Computes full RFC 9106 Argon2 (`variant`: 0=d, 1=i, 2=id) under hardware `PSTATE.DIT` + `mmap`/`munmap` + volatile wipe.

Referenced by (5)

- [crypto/argon2.al:293](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L293) — `let rc: i32 = Argon2.hash(pwd, salt, secret, ad, memory_kib: memory_kib, passes: passes, lanes: lanes, variant: variant, threads: threads, mut computed)`
- [crypto/argon2.al:306](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L306) — `let rc1: i32 = Argon2.hash(pwd, salt, sec, ad, memory_kib: 32, passes: 3, lanes: 4, variant: 2, threads: 1, mut tag1)`
- [crypto/argon2.al:307](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L307) — `let rc4: i32 = Argon2.hash(pwd, salt, sec, ad, memory_kib: 32, passes: 3, lanes: 4, variant: 2, threads: 4, mut tag4)`
- [crypto/argon2.al:319](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L319) — `let rcd: i32 = Argon2.hash(pwd, salt, sec, ad, memory_kib: 32, passes: 3, lanes: 4, variant: 0, threads: 2, mut tag_d)`
- [crypto/argon2.al:320](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L320) — `let rci: i32 = Argon2.hash(pwd, salt, sec, ad, memory_kib: 32, passes: 3, lanes: 4, variant: 1, threads: 2, mut tag_i)`

### [Argon2.verify](https://g-cqd.github.io/al/fr/api/al-std-crypto-argon2#argon2-verify)

method ☑ FormalSAT VERIFIED

```al
pub fun verify(_ expected_tag: Span<u8>, _ pwd: Span<u8>, _ salt: Span<u8>, _ secret: Span<u8>, _ ad: Span<u8>, memory_kib: u32, passes: u32, lanes: u32, variant: u32, threads: u32) -> bool
```

Definition: [crypto/argon2.al:288](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L288)· [GitHub L288](https://github.com/g-cqd/al/blob/main/stdlib/crypto/argon2.al#L288)

Constant-time password verification: derives tag under `PSTATE.DIT`, compares via [`ConstantTime.equal_bytes`](/fr/api/al-std-crypto-constant_time#constanttime-equal-bytes), wipes computed tag.

Referenced by (2)

- [crypto/argon2.al:308](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L308) — `let ok_ver: bool = Argon2.verify(tag1, pwd, salt, sec, ad, memory_kib: 32, passes: 3, lanes: 4, variant: 2, threads: 4)`
- [crypto/argon2.al:310](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L310) — `let bad_ver: bool = Argon2.verify(tag4, pwd, salt, sec, ad, memory_kib: 32, passes: 3, lanes: 4, variant: 2, threads: 4)`

[Previous Module al.std.concurrency.thread](https://g-cqd.github.io/al/fr/api/al-std-concurrency-thread) [Next Module al.std.crypto.blake2b](https://g-cqd.github.io/al/fr/api/al-std-crypto-blake2b)

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

Sur cette page

1. [Argon2Variant](https://g-cqd.github.io/al/fr/api/al-std-crypto-argon2#argon2variant)
2. [Argon2](https://g-cqd.github.io/al/fr/api/al-std-crypto-argon2#argon2)
3. [Argon2.valid_params](https://g-cqd.github.io/al/fr/api/al-std-crypto-argon2#argon2-valid-params)
4. [Argon2.lane_length](https://g-cqd.github.io/al/fr/api/al-std-crypto-argon2#argon2-lane-length)
5. [Argon2.blamka](https://g-cqd.github.io/al/fr/api/al-std-crypto-argon2#argon2-blamka)
6. [Argon2.reference_column](https://g-cqd.github.io/al/fr/api/al-std-crypto-argon2#argon2-reference-column)
7. [Argon2.hash](https://g-cqd.github.io/al/fr/api/al-std-crypto-argon2#argon2-hash)
8. [Argon2.verify](https://g-cqd.github.io/al/fr/api/al-std-crypto-argon2#argon2-verify)
