# al.std.crypto.constant_time · API · al

> Hardware timing-safety primitives (`ConstantTime`): ARMv8.4 `PSTATE.DIT`, non-eliminable volatile `wipe`, optimization barriers, and constant-time equality. (4 symbols in crypto/constant_time.al).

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

1. [ConstantTime](https://g-cqd.github.io/al/fr/api/al-std-crypto-constant_time#constanttime)
2. [ConstantTime.equal](https://g-cqd.github.io/al/fr/api/al-std-crypto-constant_time#constanttime-equal)
3. [ConstantTime.equal_bytes](https://g-cqd.github.io/al/fr/api/al-std-crypto-constant_time#constanttime-equal-bytes)
4. [ConstantTime.check_dit_active](https://g-cqd.github.io/al/fr/api/al-std-crypto-constant_time#constanttime-check-dit-active)

1. [Accueil](https://g-cqd.github.io/al/fr/)
2. [API](https://g-cqd.github.io/al/fr/api)
3. al.std.crypto.constant_time

CRYPTO · safe · 4 SYMBOLS · ☑ 3 VERIFIED

## al.std.crypto.constant_time

Hardware timing-safety primitives (\`ConstantTime\`): ARMv8.4 \`PSTATE.DIT\`, non-eliminable volatile \`wipe\`, optimization barriers, and constant-time equality.

Source: [`crypto/constant_time.al`](https://g-cqd.github.io/al/fr/api/source/crypto-constant_time-al)· [View crypto/constant_time.al on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/crypto/constant_time.al)

Symbols in al.std.crypto.constant_time

[ConstantTime (struct)](https://g-cqd.github.io/al/fr/api/al-std-crypto-constant_time#constanttime)

## [ConstantTime](https://g-cqd.github.io/al/fr/api/al-std-crypto-constant_time#constanttime)

struct

```al
pub struct ConstantTime
```

Definition: [crypto/constant_time.al:10](https://g-cqd.github.io/al/fr/api/source/crypto-constant_time-al#L10)· [GitHub L10](https://github.com/g-cqd/al/blob/main/stdlib/crypto/constant_time.al#L10)

Hardware timing-safety & constant-time primitives for Apple Silicon (ARMv8.4 `PSTATE.DIT` + `CSDB`) and LLVM non-eliminable secret zeroization.

Functions marked `effects constant_time` automatically enable Apple's `timingsafe_enable_if_supported()`
(`PSTATE.DIT` bit 24) on entry, emit an ARM64 `csdb` speculative barrier, and restore `PSTATE.DIT`
before every return.

Referenced by (32)

- [crypto/argon2.al:95](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L95) — `ConstantTime.wipe(mut z)`
- [crypto/argon2.al:163](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L163) — `ConstantTime.wipe(mut r_buf); ConstantTime.wipe(mut z_buf)`
- [crypto/argon2.al:164](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L164) — `ConstantTime.wipe(mut address); ConstantTime.wipe(mut input); ConstantTime.wipe(mut scratch)`
- [crypto/argon2.al:178](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L178) — `ConstantTime.wipe(mut prefixed); HeapBuf.free(prefixed); return`
- [crypto/argon2.al:182](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L182) — `ConstantTime.wipe(mut prefixed); HeapBuf.free(prefixed)`
- [crypto/argon2.al:194](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L194) — `ConstantTime.wipe(mut cur); ConstantTime.wipe(mut nxt)`
- [crypto/argon2.al:212](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L212) — `ConstantTime.wipe(mut buf); HeapBuf.free(buf)`
- [crypto/argon2.al:229](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L229) — `ConstantTime.wipe(mut inp); ConstantTime.wipe(mut blk)`
- [crypto/argon2.al:240](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L240) — `let w_dit: u64 = ConstantTime.begin_timing_safe()`
- [crypto/argon2.al:246](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L246) — `ConstantTime.end_timing_safe(w_dit)`
- [crypto/argon2.al:261](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L261) — `ConstantTime.wipe(mut last_bytes)`
- [crypto/argon2.al:270](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L270) — `let dit: u64 = ConstantTime.begin_timing_safe()`
- [crypto/argon2.al:275](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L275) — `Argon2.seed_initial_blocks(mut mem, seed, lanes: lanes, lane_len: lane_len); ConstantTime.wipe(mut seed)`
- [crypto/argon2.al:283](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L283) — `HeapBuf.munmap_u64(mem); ConstantTime.end_timing_safe(dit)`
- [crypto/argon2.al:294](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L294) — `let matches: bool = rc == 0 && ConstantTime.equal_bytes(computed, expected_tag)`
- [crypto/argon2.al:295](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L295) — `ConstantTime.wipe(mut computed); HeapBuf.free(computed)`
- [crypto/blake2b.al:83](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L83) — `ConstantTime.wipe(mut v)`
- [crypto/blake2b.al:97](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L97) — `let dit_tok: u64 = ConstantTime.begin_timing_safe()`
- [crypto/blake2b.al:120](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L120) — `ConstantTime.wipe(mut state)`
- [crypto/blake2b.al:121](https://g-cqd.github.io/al/fr/api/source/crypto-blake2b-al#L121) — `ConstantTime.wipe(mut m)`

### [ConstantTime.equal](https://g-cqd.github.io/al/fr/api/al-std-crypto-constant_time#constanttime-equal)

method effects constant_time · 1 requires ☑ FormalSAT PROVEN (1)

```al
pub fun equal(_ a: Span<secret u8>, _ b: Span<secret u8>) -> secret bool
```

Definition: [crypto/constant_time.al:13](https://g-cqd.github.io/al/fr/api/source/crypto-constant_time-al#L13)· [GitHub L13](https://github.com/g-cqd/al/blob/main/stdlib/crypto/constant_time.al#L13)

Constant-time byte-slice comparison whose runtime depends ONLY on `a.len` (never on content). Runs under hardware `PSTATE.DIT` with a compiler optimization barrier on every byte and ARM64 `CSDB`.

### [ConstantTime.equal_bytes](https://g-cqd.github.io/al/fr/api/al-std-crypto-constant_time#constanttime-equal-bytes)

method effects constant_time · 1 requires ☑ FormalSAT PROVEN (1)

```al
pub fun equal_bytes(_ a: Span<u8>, _ b: Span<u8>) -> bool
```

Definition: [crypto/constant_time.al:26](https://g-cqd.github.io/al/fr/api/source/crypto-constant_time-al#L26)· [GitHub L26](https://github.com/g-cqd/al/blob/main/stdlib/crypto/constant_time.al#L26)

Plain-span constant-time comparison wrapper for verified tags.

Referenced by (3)

- [crypto/argon2.al:294](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L294) — `let matches: bool = rc == 0 && ConstantTime.equal_bytes(computed, expected_tag)`
- [crypto/constant_time.al:63](https://g-cqd.github.io/al/fr/api/source/crypto-constant_time-al#L63) — `let eq1: bool = ConstantTime.equal_bytes(a, b)`
- [crypto/constant_time.al:65](https://g-cqd.github.io/al/fr/api/source/crypto-constant_time-al#L65) — `let eq2: bool = ConstantTime.equal_bytes(a, b)`

### [ConstantTime.check_dit_active](https://g-cqd.github.io/al/fr/api/al-std-crypto-constant_time#constanttime-check-dit-active)

method effects constant_time ☑ FormalSAT VERIFIED

```al
pub fun check_dit_active() -> bool
```

Definition: [crypto/constant_time.al:39](https://g-cqd.github.io/al/fr/api/source/crypto-constant_time-al#L39)· [GitHub L39](https://github.com/g-cqd/al/blob/main/stdlib/crypto/constant_time.al#L39)

Helper verifying hardware `PSTATE.DIT` is active inside any `effects constant_time` function!

Referenced by (1)

- [crypto/constant_time.al:49](https://g-cqd.github.io/al/fr/api/source/crypto-constant_time-al#L49) — `let inside_dit: bool = ConstantTime.check_dit_active()`

[Previous Module al.std.crypto.blake2b](https://g-cqd.github.io/al/fr/api/al-std-crypto-blake2b) [Next Module al.std.simd](https://g-cqd.github.io/al/fr/api/al-std-simd)

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

Sur cette page

1. [ConstantTime](https://g-cqd.github.io/al/fr/api/al-std-crypto-constant_time#constanttime)
2. [ConstantTime.equal](https://g-cqd.github.io/al/fr/api/al-std-crypto-constant_time#constanttime-equal)
3. [ConstantTime.equal_bytes](https://g-cqd.github.io/al/fr/api/al-std-crypto-constant_time#constanttime-equal-bytes)
4. [ConstantTime.check_dit_active](https://g-cqd.github.io/al/fr/api/al-std-crypto-constant_time#constanttime-check-dit-active)
