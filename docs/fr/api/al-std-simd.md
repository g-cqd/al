# al.std.simd · API · al

> API documentation for al.std.simd (3 symbols) in simd/simd.al.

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

1. [SimdOps](https://g-cqd.github.io/al/fr/api/al-std-simd#simdops)
2. [SimdOps.xor_sum_u64](https://g-cqd.github.io/al/fr/api/al-std-simd#simdops-xor_sum_u64)
3. [SimdOps.equal_16](https://g-cqd.github.io/al/fr/api/al-std-simd#simdops-equal_16)

1. [Accueil](https://g-cqd.github.io/al/fr/)
2. [API](https://g-cqd.github.io/al/fr/api)
3. al.std.simd

SIMD · safe · 3 SYMBOLS

## al.std.simd

Source: [`simd/simd.al`](https://g-cqd.github.io/al/fr/api/source/simd-simd-al) · [View simd/simd.al on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/simd/simd.al)

## SimdOps {#simdops}

`struct`

```al
public struct SimdOps
```

**Definition:** [`simd/simd.al:9`](/fr/api/source/simd-simd-al#L9) · [GitHub `L9`](https://github.com/g-cqd/al/blob/main/stdlib/simd/simd.al#L9)

Portable 128-bit hardware SIMD vector helpers (`Simd2<u64>`, `Simd4<u32>`, `Simd16<u8>`).

Lowers directly to native LLVM vectors:
  - Apple Silicon: NEON (`UMULL.2D`, `ADD.2D`, `EXT.16B`, `ZIP1`/`ZIP2`) + ARMv8.2 SHA3 (`XAR`, `EOR3`)
  - x86-64: SSE4 / AVX2 (`VPMULUDQ`, `VPADDD`, `VPXORD`)
  - WebAssembly: `v128` SIMD

**Referenced by (2):**

- [`simd/simd.al:56`](/fr/api/source/simd-simd-al#L56) — `let same: bool = SimdOps.equal_16(bytes_a, bytes_b)`
- [`simd/simd.al:58`](/fr/api/source/simd-simd-al#L58) — `let diff: bool = !SimdOps.equal_16(bytes_a, bytes_b)`

---

### SimdOps.xor_sum_u64 {#simdops-xor_sum_u64}

`method` · **☑ FormalSAT VERIFIED**

```al
fun SimdOps.xor_sum_u64(a: named(name: "Span", args: [AlParse.TypeExpr.named(name: "u64", args: [])]), b: named(name: "Span", args: [AlParse.TypeExpr.named(name: "u64", args: [])])) -> named(name: "u64", args: [])
```

**Definition:** [`simd/simd.al:11`](/fr/api/source/simd-simd-al#L11) · [GitHub `L11`](https://github.com/g-cqd/al/blob/main/stdlib/simd/simd.al#L11)

Vectorized `u64` XOR-accumulate over 2-lane `Simd2<u64>` pairs.

---

### SimdOps.equal_16 {#simdops-equal_16}

`method` · **☑ FormalSAT VERIFIED**

```al
fun SimdOps.equal_16(a: named(name: "Span", args: [AlParse.TypeExpr.named(name: "u8", args: [])]), b: named(name: "Span", args: [AlParse.TypeExpr.named(name: "u8", args: [])])) -> named(name: "bool", args: [])
```

**Definition:** [`simd/simd.al:24`](/fr/api/source/simd-simd-al#L24) · [GitHub `L24`](https://github.com/g-cqd/al/blob/main/stdlib/simd/simd.al#L24)

Vectorized 16-byte constant-time equality check using `Simd16<u8>`.

**Referenced by (2):**

- [`simd/simd.al:56`](/fr/api/source/simd-simd-al#L56) — `let same: bool = SimdOps.equal_16(bytes_a, bytes_b)`
- [`simd/simd.al:58`](/fr/api/source/simd-simd-al#L58) — `let diff: bool = !SimdOps.equal_16(bytes_a, bytes_b)`

---

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

Sur cette page

1. [SimdOps](https://g-cqd.github.io/al/fr/api/al-std-simd#simdops)
2. [SimdOps.xor_sum_u64](https://g-cqd.github.io/al/fr/api/al-std-simd#simdops-xor_sum_u64)
3. [SimdOps.equal_16](https://g-cqd.github.io/al/fr/api/al-std-simd#simdops-equal_16)
