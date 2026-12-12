# al.std.testing.property · API · al

> API documentation for al.std.testing.property (13 symbols) in testing/property.al.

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

1. [RandomSource](https://g-cqd.github.io/al/fr/api/al-std-testing-property#randomsource)
2. [SplitMix64](https://g-cqd.github.io/al/fr/api/al-std-testing-property#splitmix64)
3. [SplitMix64.is_deterministic](https://g-cqd.github.io/al/fr/api/al-std-testing-property#splitmix64-is_deterministic)
4. [SplitMix64.step](https://g-cqd.github.io/al/fr/api/al-std-testing-property#splitmix64-step)
5. [SplitMix64.mix](https://g-cqd.github.io/al/fr/api/al-std-testing-property#splitmix64-mix)
6. [SplitMix64.sample_masked](https://g-cqd.github.io/al/fr/api/al-std-testing-property#splitmix64-sample_masked)
7. [SplitMix64.create](https://g-cqd.github.io/al/fr/api/al-std-testing-property#splitmix64-create)
8. [SplitMix64.next](https://g-cqd.github.io/al/fr/api/al-std-testing-property#splitmix64-next)
9. [FixedRandom](https://g-cqd.github.io/al/fr/api/al-std-testing-property#fixedrandom)
10. [FixedRandom.is_deterministic](https://g-cqd.github.io/al/fr/api/al-std-testing-property#fixedrandom-is_deterministic)
11. [FixedRandom.create](https://g-cqd.github.io/al/fr/api/al-std-testing-property#fixedrandom-create)
12. [FixedRandom.draw](https://g-cqd.github.io/al/fr/api/al-std-testing-property#fixedrandom-draw)
13. [FixedRandom.sample_masked](https://g-cqd.github.io/al/fr/api/al-std-testing-property#fixedrandom-sample_masked)

1. [Accueil](https://g-cqd.github.io/al/fr/)
2. [API](https://g-cqd.github.io/al/fr/api)
3. al.std.testing.property

TESTING · safe · 13 SYMBOLS

## al.std.testing.property

Source: [`testing/property.al`](https://g-cqd.github.io/al/fr/api/source/testing-property-al) · [View testing/property.al on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/testing/property.al)

## RandomSource {#randomsource}

`protocol`

```al
protocol RandomSource
```

**Definition:** [`testing/property.al:5`](/fr/api/source/testing-property-al#L5) · [GitHub `L5`](https://github.com/g-cqd/al/blob/main/stdlib/testing/property.al#L5)

Protocol seam for randomness ([`SplitMix64`](#splitmix64) for seeded property testing, [`FixedRandom`](#fixedrandom) for deterministic boundary-case test doubles).

**Referenced by (2):**

- [`testing/property.al:15`](/fr/api/source/testing-property-al#L15) — `pub struct SplitMix64: RandomSource {`
- [`testing/property.al:53`](/fr/api/source/testing-property-al#L53) — `pub struct FixedRandom: RandomSource {`

---

## SplitMix64 {#splitmix64}

`struct`

```al
public struct SplitMix64: named(name: "RandomSource", args: [])
```

**Definition:** [`testing/property.al:15`](/fr/api/source/testing-property-al#L15) · [GitHub `L15`](https://github.com/g-cqd/al/blob/main/stdlib/testing/property.al#L15)

Deterministic SplitMix64 generator & unbiased range projection for property tests.

**Referenced by (7):**

- [`testing/property.al:42`](/fr/api/source/testing-property-al#L42) — `pub fun create(seed: u64) -> SplitMix64 {`
- [`testing/property.al:43`](/fr/api/source/testing-property-al#L43) — `SplitMix64(state: seed)`
- [`testing/property.al:47`](/fr/api/source/testing-property-al#L47) — `self.state = SplitMix64.step(self.state)`
- [`testing/property.al:48`](/fr/api/source/testing-property-al#L48) — `SplitMix64.mix(self.state)`
- [`testing/property.al:79`](/fr/api/source/testing-property-al#L79) — `var rng1: SplitMix64 = SplitMix64.create(seed: seed as u64)`
- [`testing/property.al:80`](/fr/api/source/testing-property-al#L80) — `var rng2: SplitMix64 = SplitMix64.create(seed: seed as u64)`
- [`testing/property.al:83`](/fr/api/source/testing-property-al#L83) — `let bounded: u32 = SplitMix64.sample_masked(r1 as u32, lo: 10, mask: 15)`

---

### SplitMix64.is_deterministic {#splitmix64-is_deterministic}

`method` · **☑ FormalSAT VERIFIED**

```al
fun SplitMix64.is_deterministic() -> named(name: "bool", args: [])
```

**Definition:** [`testing/property.al:6`](/fr/api/source/testing-property-al#L6) · [GitHub `L6`](https://github.com/g-cqd/al/blob/main/stdlib/testing/property.al#L6)

---

### SplitMix64.step {#splitmix64-step}

`method` · **☑ FormalSAT VERIFIED**

```al
fun SplitMix64.step(state: named(name: "u64", args: [])) -> named(name: "u64", args: [])
```

**Definition:** [`testing/property.al:21`](/fr/api/source/testing-property-al#L21) · [GitHub `L21`](https://github.com/g-cqd/al/blob/main/stdlib/testing/property.al#L21)

Advances a SplitMix64 state by one golden-ratio Weyl increment (`0x9E3779B97F4A7C15`).

**Referenced by (1):**

- [`testing/property.al:47`](/fr/api/source/testing-property-al#L47) — `self.state = SplitMix64.step(self.state)`

---

### SplitMix64.mix {#splitmix64-mix}

`method` · **☑ FormalSAT PROVEN (3)**

```al
fun SplitMix64.mix(state: named(name: "u64", args: [])) -> named(name: "u64", args: [])
```

**Definition:** [`testing/property.al:26`](/fr/api/source/testing-property-al#L26) · [GitHub `L26`](https://github.com/g-cqd/al/blob/main/stdlib/testing/property.al#L26)

Finalizes a SplitMix64 state into a uniformly distributed `u64` sample.

**Referenced by (1):**

- [`testing/property.al:48`](/fr/api/source/testing-property-al#L48) — `SplitMix64.mix(self.state)`

---

### SplitMix64.sample_masked {#splitmix64-sample_masked}

`method` · `1 requires · 1 ensures` · **☑ FormalSAT PROVEN (4)**

```al
fun SplitMix64.sample_masked(raw: named(name: "u32", args: []), lo: named(name: "u32", args: []), mask: named(name: "u32", args: [])) -> named(name: "u32", args: [])
```

**Definition:** [`testing/property.al:7`](/fr/api/source/testing-property-al#L7) · [GitHub `L7`](https://github.com/g-cqd/al/blob/main/stdlib/testing/property.al#L7)

**Referenced by (1):**

- [`testing/property.al:83`](/fr/api/source/testing-property-al#L83) — `let bounded: u32 = SplitMix64.sample_masked(r1 as u32, lo: 10, mask: 15)`

---

### SplitMix64.create {#splitmix64-create}

`method` · **☑ FormalSAT VERIFIED**

```al
fun SplitMix64.create(seed: named(name: "u64", args: [])) -> named(name: "SplitMix64", args: [])
```

**Definition:** [`testing/property.al:42`](/fr/api/source/testing-property-al#L42) · [GitHub `L42`](https://github.com/g-cqd/al/blob/main/stdlib/testing/property.al#L42)

Stateful instance helper: creates a seeded PRNG and yields the next `u64`.

**Referenced by (2):**

- [`testing/property.al:79`](/fr/api/source/testing-property-al#L79) — `var rng1: SplitMix64 = SplitMix64.create(seed: seed as u64)`
- [`testing/property.al:80`](/fr/api/source/testing-property-al#L80) — `var rng2: SplitMix64 = SplitMix64.create(seed: seed as u64)`

---

### SplitMix64.next {#splitmix64-next}

`method` · **☑ FormalSAT VERIFIED**

```al
fun SplitMix64.next(mut self) -> named(name: "u64", args: [])
```

**Definition:** [`testing/property.al:46`](/fr/api/source/testing-property-al#L46) · [GitHub `L46`](https://github.com/g-cqd/al/blob/main/stdlib/testing/property.al#L46)

---

## FixedRandom {#fixedrandom}

`struct`

```al
public struct FixedRandom: named(name: "RandomSource", args: [])
```

**Definition:** [`testing/property.al:53`](/fr/api/source/testing-property-al#L53) · [GitHub `L53`](https://github.com/g-cqd/al/blob/main/stdlib/testing/property.al#L53)

Deterministic constant-value test double implementing [`RandomSource`](#randomsource) for exact boundary tests.

**Referenced by (5):**

- [`testing/property.al:59`](/fr/api/source/testing-property-al#L59) — `pub fun create(_ value: u64) -> FixedRandom {`
- [`testing/property.al:60`](/fr/api/source/testing-property-al#L60) — `FixedRandom(fixed_value: value, draws: 0)`
- [`testing/property.al:88`](/fr/api/source/testing-property-al#L88) — `var fixed: FixedRandom = FixedRandom.create(0xFFFF)`
- [`testing/property.al:91`](/fr/api/source/testing-property-al#L91) — `FixedRandom.is_deterministic()`
- [`testing/property.al:95`](/fr/api/source/testing-property-al#L95) — `&& FixedRandom.sample_masked(v1 as u32, lo: 10, mask: 7) == 17`

---

### FixedRandom.is_deterministic {#fixedrandom-is_deterministic}

`method` · **☑ FormalSAT VERIFIED**

```al
fun FixedRandom.is_deterministic() -> named(name: "bool", args: [])
```

**Definition:** [`testing/property.al:6`](/fr/api/source/testing-property-al#L6) · [GitHub `L6`](https://github.com/g-cqd/al/blob/main/stdlib/testing/property.al#L6)

**Referenced by (1):**

- [`testing/property.al:91`](/fr/api/source/testing-property-al#L91) — `FixedRandom.is_deterministic()`

---

### FixedRandom.create {#fixedrandom-create}

`method` · **☑ FormalSAT VERIFIED**

```al
fun FixedRandom.create(value: named(name: "u64", args: [])) -> named(name: "FixedRandom", args: [])
```

**Definition:** [`testing/property.al:42`](/fr/api/source/testing-property-al#L42) · [GitHub `L42`](https://github.com/g-cqd/al/blob/main/stdlib/testing/property.al#L42)

Stateful instance helper: creates a seeded PRNG and yields the next `u64`.

**Referenced by (1):**

- [`testing/property.al:88`](/fr/api/source/testing-property-al#L88) — `var fixed: FixedRandom = FixedRandom.create(0xFFFF)`

---

### FixedRandom.draw {#fixedrandom-draw}

`method` · **☑ FormalSAT VERIFIED**

```al
fun FixedRandom.draw(mut self) -> named(name: "u64", args: [])
```

**Definition:** [`testing/property.al:63`](/fr/api/source/testing-property-al#L63) · [GitHub `L63`](https://github.com/g-cqd/al/blob/main/stdlib/testing/property.al#L63)

---

### FixedRandom.sample_masked {#fixedrandom-sample_masked}

`method` · `1 requires · 1 ensures` · **☑ FormalSAT PROVEN (4)**

```al
fun FixedRandom.sample_masked(raw: named(name: "u32", args: []), lo: named(name: "u32", args: []), mask: named(name: "u32", args: [])) -> named(name: "u32", args: [])
```

**Definition:** [`testing/property.al:7`](/fr/api/source/testing-property-al#L7) · [GitHub `L7`](https://github.com/g-cqd/al/blob/main/stdlib/testing/property.al#L7)

**Referenced by (1):**

- [`testing/property.al:95`](/fr/api/source/testing-property-al#L95) — `&& FixedRandom.sample_masked(v1 as u32, lo: 10, mask: 7) == 17`

---

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

Sur cette page

1. [RandomSource](https://g-cqd.github.io/al/fr/api/al-std-testing-property#randomsource)
2. [SplitMix64](https://g-cqd.github.io/al/fr/api/al-std-testing-property#splitmix64)
3. [SplitMix64.is_deterministic](https://g-cqd.github.io/al/fr/api/al-std-testing-property#splitmix64-is_deterministic)
4. [SplitMix64.step](https://g-cqd.github.io/al/fr/api/al-std-testing-property#splitmix64-step)
5. [SplitMix64.mix](https://g-cqd.github.io/al/fr/api/al-std-testing-property#splitmix64-mix)
6. [SplitMix64.sample_masked](https://g-cqd.github.io/al/fr/api/al-std-testing-property#splitmix64-sample_masked)
7. [SplitMix64.create](https://g-cqd.github.io/al/fr/api/al-std-testing-property#splitmix64-create)
8. [SplitMix64.next](https://g-cqd.github.io/al/fr/api/al-std-testing-property#splitmix64-next)
9. [FixedRandom](https://g-cqd.github.io/al/fr/api/al-std-testing-property#fixedrandom)
10. [FixedRandom.is_deterministic](https://g-cqd.github.io/al/fr/api/al-std-testing-property#fixedrandom-is_deterministic)
11. [FixedRandom.create](https://g-cqd.github.io/al/fr/api/al-std-testing-property#fixedrandom-create)
12. [FixedRandom.draw](https://g-cqd.github.io/al/fr/api/al-std-testing-property#fixedrandom-draw)
13. [FixedRandom.sample_masked](https://g-cqd.github.io/al/fr/api/al-std-testing-property#fixedrandom-sample_masked)
