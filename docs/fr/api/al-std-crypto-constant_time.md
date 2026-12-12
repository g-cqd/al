# al.std.crypto.constant_time · API · al

> API documentation for al.std.crypto.constant_time (4 symbols) in crypto/constant_time.al.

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
3. [ConstantTime.equal_bytes](https://g-cqd.github.io/al/fr/api/al-std-crypto-constant_time#constanttime-equal_bytes)
4. [ConstantTime.check_dit_active](https://g-cqd.github.io/al/fr/api/al-std-crypto-constant_time#constanttime-check_dit_active)

1. [Accueil](https://g-cqd.github.io/al/fr/)
2. [API](https://g-cqd.github.io/al/fr/api)
3. al.std.crypto.constant_time

CRYPTO · safe · 4 SYMBOLS

## al.std.crypto.constant_time

Source: [`crypto/constant_time.al`](https://g-cqd.github.io/al/fr/api/source/crypto-constant_time-al) · [View crypto/constant_time.al on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/crypto/constant_time.al)

## ConstantTime {#constanttime}

`struct`

```al
public struct ConstantTime
```

**Definition:** [`crypto/constant_time.al:9`](/fr/api/source/crypto-constant_time-al#L9) · [GitHub `L9`](https://github.com/g-cqd/al/blob/main/stdlib/crypto/constant_time.al#L9)

Hardware timing-safety & constant-time primitives for Apple Silicon (ARMv8.4 `PSTATE.DIT` + `CSDB`) and LLVM non-eliminable secret zeroization.

Functions marked `effects constant_time` automatically enable Apple's `timingsafe_enable_if_supported()`
(`PSTATE.DIT` bit 24) on entry, emit an ARM64 `csdb` speculative barrier, and restore `PSTATE.DIT`
before every return.

**Referenced by (32):**

- [`crypto/argon2.al:94`](/fr/api/source/crypto-argon2-al#L94) — `ConstantTime.wipe(mut z)`
- [`crypto/argon2.al:162`](/fr/api/source/crypto-argon2-al#L162) — `ConstantTime.wipe(mut r_buf); ConstantTime.wipe(mut z_buf)`
- [`crypto/argon2.al:163`](/fr/api/source/crypto-argon2-al#L163) — `ConstantTime.wipe(mut address); ConstantTime.wipe(mut input); ConstantTime.wipe(mut scratch)`
- [`crypto/argon2.al:177`](/fr/api/source/crypto-argon2-al#L177) — `ConstantTime.wipe(mut prefixed); HeapBuf.free(prefixed); return`
- [`crypto/argon2.al:181`](/fr/api/source/crypto-argon2-al#L181) — `ConstantTime.wipe(mut prefixed); HeapBuf.free(prefixed)`
- [`crypto/argon2.al:193`](/fr/api/source/crypto-argon2-al#L193) — `ConstantTime.wipe(mut cur); ConstantTime.wipe(mut nxt)`
- [`crypto/argon2.al:211`](/fr/api/source/crypto-argon2-al#L211) — `ConstantTime.wipe(mut buf); HeapBuf.free(buf)`
- [`crypto/argon2.al:228`](/fr/api/source/crypto-argon2-al#L228) — `ConstantTime.wipe(mut inp); ConstantTime.wipe(mut blk)`
- [`crypto/argon2.al:239`](/fr/api/source/crypto-argon2-al#L239) — `let w_dit: u64 = ConstantTime.begin_timing_safe()`
- [`crypto/argon2.al:245`](/fr/api/source/crypto-argon2-al#L245) — `ConstantTime.end_timing_safe(w_dit)`
- [`crypto/argon2.al:260`](/fr/api/source/crypto-argon2-al#L260) — `ConstantTime.wipe(mut last_bytes)`
- [`crypto/argon2.al:269`](/fr/api/source/crypto-argon2-al#L269) — `let dit: u64 = ConstantTime.begin_timing_safe()`
- [`crypto/argon2.al:274`](/fr/api/source/crypto-argon2-al#L274) — `Argon2.seed_initial_blocks(mut mem, seed, lanes: lanes, lane_len: lane_len); ConstantTime.wipe(mut seed)`
- [`crypto/argon2.al:282`](/fr/api/source/crypto-argon2-al#L282) — `HeapBuf.munmap_u64(mem); ConstantTime.end_timing_safe(dit)`
- [`crypto/argon2.al:293`](/fr/api/source/crypto-argon2-al#L293) — `let matches: bool = rc == 0 && ConstantTime.equal_bytes(computed, expected_tag)`

---

### ConstantTime.equal {#constanttime-equal}

`method` · `effects constantTime · 1 requires` · **☑ FormalSAT PROVEN (1)**

```al
fun ConstantTime.equal(a: named(name: "Span", args: [AlParse.TypeExpr.secret(AlParse.TypeExpr.named(name: "u8", args: []))]), b: named(name: "Span", args: [AlParse.TypeExpr.secret(AlParse.TypeExpr.named(name: "u8", args: []))])) -> secret(AlParse.TypeExpr.named(name: "bool", args: []))
```

**Definition:** [`crypto/constant_time.al:12`](/fr/api/source/crypto-constant_time-al#L12) · [GitHub `L12`](https://github.com/g-cqd/al/blob/main/stdlib/crypto/constant_time.al#L12)

Constant-time byte-slice comparison whose runtime depends ONLY on `a.len` (never on content). Runs under hardware `PSTATE.DIT` with a compiler optimization barrier on every byte and ARM64 `CSDB`.

---

### ConstantTime.equal_bytes {#constanttime-equal_bytes}

`method` · `effects constantTime · 1 requires` · **☑ FormalSAT PROVEN (1)**

```al
fun ConstantTime.equal_bytes(a: named(name: "Span", args: [AlParse.TypeExpr.named(name: "u8", args: [])]), b: named(name: "Span", args: [AlParse.TypeExpr.named(name: "u8", args: [])])) -> named(name: "bool", args: [])
```

**Definition:** [`crypto/constant_time.al:25`](/fr/api/source/crypto-constant_time-al#L25) · [GitHub `L25`](https://github.com/g-cqd/al/blob/main/stdlib/crypto/constant_time.al#L25)

Plain-span constant-time comparison wrapper for verified tags.

**Referenced by (3):**

- [`crypto/argon2.al:293`](/fr/api/source/crypto-argon2-al#L293) — `let matches: bool = rc == 0 && ConstantTime.equal_bytes(computed, expected_tag)`
- [`crypto/constant_time.al:62`](/fr/api/source/crypto-constant_time-al#L62) — `let eq1: bool = ConstantTime.equal_bytes(a, b)`
- [`crypto/constant_time.al:64`](/fr/api/source/crypto-constant_time-al#L64) — `let eq2: bool = ConstantTime.equal_bytes(a, b)`

---

### ConstantTime.check_dit_active {#constanttime-check_dit_active}

`method` · `effects constantTime` · **☑ FormalSAT VERIFIED**

```al
fun ConstantTime.check_dit_active() -> named(name: "bool", args: [])
```

**Definition:** [`crypto/constant_time.al:38`](/fr/api/source/crypto-constant_time-al#L38) · [GitHub `L38`](https://github.com/g-cqd/al/blob/main/stdlib/crypto/constant_time.al#L38)

Helper verifying hardware `PSTATE.DIT` is active inside any `effects constant_time` function!

**Referenced by (1):**

- [`crypto/constant_time.al:48`](/fr/api/source/crypto-constant_time-al#L48) — `let inside_dit: bool = ConstantTime.check_dit_active()`

---

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

Sur cette page

1. [ConstantTime](https://g-cqd.github.io/al/fr/api/al-std-crypto-constant_time#constanttime)
2. [ConstantTime.equal](https://g-cqd.github.io/al/fr/api/al-std-crypto-constant_time#constanttime-equal)
3. [ConstantTime.equal_bytes](https://g-cqd.github.io/al/fr/api/al-std-crypto-constant_time#constanttime-equal_bytes)
4. [ConstantTime.check_dit_active](https://g-cqd.github.io/al/fr/api/al-std-crypto-constant_time#constanttime-check_dit_active)
