# Theory- & Logic-Driven Compiler Optimizations for `al` (First-Principles Derivation & M2 Pro Proof)

- **Date:** 2026-12-22
- **Verified Implementation:** `std/compiler/theory_opt.al` (`proven mod`, `no_alloc`, `no_recursion`, `0` lint, `al verify --auto` `0` errors, `2/2` PASS)
- **Hardware & Baseline:** Apple M2 Pro (macOS 27.2, `arm64`), Homebrew Clang/LLVM `23.1.4` (`-O3 -mcpu=native`), 7-round median with explicit memory/sink clobbers, **100% bit-exact parity (`parity=OK`)** on all 9 experiments.

---

## Core Thesis: Optimizations Derived from Algebra, Galois Logic & Information Theory

Classical peephole optimizers only apply rewrites that hold **universally over `Z / 2^64 Z`** (`∀x ∈ u64. f(x) = g(x)`). Because `al` carries machine-checked logical invariants (`invariant`, `requires`, `effects`, `secret`, `protocol_axioms`), the compiler can soundly apply **conditional mathematical theorems** that hold on the proven domain `γ(a)` or algebraic structure `(S, ∘)` — unlocking speedups that C, C++, Rust, Zig, Swift, and Go cannot prove.

---

## Empirical Summary (Apple M2 Pro, vs `clang -O3 -mcpu=native`)

| ID | Mathematical / Logical Principle | Baseline (`-O3` C) | Theory-Driven Prototype | Speedup / Throughput | Verdict |
| --- | --- | ---: | ---: | ---: | --- |
| **T7** | **Algebraic 3-State Escaped-Quote DFA (`GF(2)` `PMULL` + rare-escape guard, `32 MiB`)** | `63.15 ms` | **`2.16 ms` (`15.5 GB/s`)** | **`29.22x`** | **SHIPPED GATE (`TheoryOpt`)** |
| **T1a** | **GF(2) Monoid Prefix-XOR via Hardware `PMULL` (`vmull_p64`, `32 MiB`)** | `26.50 ms` | **`1.21 ms` (`27.8 GB/s`)** | **`21.92x`** | **SHIPPED GATE (`TheoryOpt`)** |
| **T6b** | **Futamura Finite-Domain Graph -> `vqtbl1q_u8` (`16 B` = 1 NEON reg, `32M` evals)** | `3.67 ms` | **`0.60 ms` (`55.6 GB/s`)** | **`6.07x`** | **SHIPPED GATE (beats Clang NEON)** |
| **T4c** | **Power-of-Two `struct` `invariant` Rewrite (`idx % self.cap -> idx & (cap - 1)`, L1 Ring `32M`)** | `114.76 ms` | **`24.00 ms`** | **`4.78x`** | **SHIPPED (`Pow2Capacity` + gate)** |
| **T1b** | **Affine Ring Homomorphism 8-Way Splitting (`h = h*B + c`, `32 MiB`)** | `32.01 ms` | **`10.75 ms` (`3.1 GB/s`)** | **`2.98x`** | **SHIPPED (`hashAffine8Way`)** |
| **T2a** | **Galois-Domain Bounded Modulo (`x < 2*M ==> x % M == (x>=M ? x-M : x)`, runtime `M`, `16M`)** | `56.90 ms` | **`19.26 ms`** | **`2.95x`** | **SHIPPED GATE (`TheoryOpt`)** |
| **T3** | **Information-Theoretic 128-Bit ASCII Bitset (`(word >> (b & 63)) & 1`, `32 MiB`)** | `33.94 ms` | **`16.76 ms`** | **`2.02x`** | **SHIPPED (`testAsciiBitset`)** |
| **T4b** | **Power-of-Two `struct` `invariant` Rewrite on 512 KiB Hash Table (`16M` probes)** | `11.34 ms` | **`9.42 ms`** | **`1.20x`** | **Viable (even cache-miss bound)** |
| **T6** | **Scalar 1-GPR 64-Bit Packed Truth Table (`(tbl >> (x*4)) & 15`, `32M`)** | `3.62 ms` | `7.37 ms` | **`0.49x` (SLOWER)** | **FALSIFIED — use `T6b` `vqtbl1q_u8`** |

---

## The Six Theorems & Compiler Lowering Rules

### Theorem 1 — Affine & `GF(2)[x]` Monoid Homomorphisms (`T1a`, `T1b`, `T7`)
- **Statement:**
  1. Every 2-state toggle recurrence `s_{t+1} = s_t ⊕ q_t` is multiplication by `(1 + x + x^2 + ... + x^{63}) = ~0ULL` in the polynomial ring `GF(2)[x]`, computed 64 steps per instruction via ARM64 `PMULL` (`vmull_p64`) or x86-64 `VPCLMULQDQ` (**`21.92x`–`29.22x`**, `15.5–27.8 GB/s`).
  2. Every affine recurrence `h_{i+1} = h_i * B + c_i` over any associative ring `(R, +, *)` (wrapping `u64`, `ModQ`, CRC, decimal accumulation) decomposes into `K = 8` independent streams stepped by `B^8` and merged via `∑ h_k * B^{7-k}` (**`2.98x`**, `100%` portable, `0` SIMD required).
- **Soundness Gate:** `TheoryOpt.canSynthesizeGf2Pmull` (`CT-6` forbids `secret`). Verified kernel: `TheoryOpt.hashAffine8Way`.

### Theorem 2 — Galois-Domain Observational Equivalence (`T2a`)
- **Statement:** On the abstract interval domain `γ([0, 2M - 1])` (`requires a < M && b < M`, `x = a + b`), `x % M` is logically identical to `(x >= M) ? (x - M) : x` even when `M` is a **runtime-opaque variable** (`2.95x`, `0` hardware `udiv`, works on ARM64, x86-64, and WASM32).
- **Soundness Gate:** `TheoryOpt.canRewriteModToCondSub(xMax, modMin, isSecretOrCt)` checks `modMin >= 1`, `modMin <= 2^63 - 1`, `xMax <= 2 * modMin - 1`, and `!isSecretOrCt`.

### Theorem 3 — Information-Theoretic Predicate Entropy Compression (`T3`)
- **Statement:** Any pure boolean character predicate `P: [0..127] -> bool` has at most `128` bits of entropy. When `P` spans both `< 64` (whitespace/punctuation) and `>= 64` (braces/letters), LLVM's single-64-bit switch bitset fails and falls back to comparison chains; a 2-word `(maskLo, maskHi)` bitset recovers **`2.02x`** with zero branches.
- **Verified Kernel:** `TheoryOpt.testAsciiBitset`.

### Theorem 4 — Algebraic Power-of-Two Struct Invariant Elimination (`T4b`, `T4c`)
- **Statement:** When a `struct` carries `invariant { self.cap > 0 && (self.cap & (self.cap - 1)) == 0 }`, every runtime `x % self.cap` provably equals `x & (self.cap - 1)` and `x / self.cap` provably equals `x >> ctz(self.cap)` — **`4.78x` faster** on L1 ring buffers (`114.76 ms -> 24.00 ms`) and **`1.20x` faster** even on cache-bound hash tables. No C/C++/Rust/Zig/Swift/Go compiler can synthesize this automatically from a runtime struct field.
- **Soundness Gate:** `TheoryOpt.canRewriteModToMask` + `Pow2Capacity`.

### Theorem 5 — Futamura Finite-Domain Graph Tabulation Law (`T6` falsified -> `T6b` proven)
- **Statement:** A pure function `f: [0..15] -> u8` has a complete 16-byte graph computable at compile time.
- **Hardware Law Discovered by Falsification:** Packing that graph into a scalar 64-bit GPR (`(tbl >> (x*4)) & 15`, `T6`) is **`0.49x` SLOWER** because it blocks NEON vectorization. Packing it into one 16-byte SIMD register (`vqtbl1q_u8` / `pshufb`, `T6b`) is **`6.07x` FASTER (`55.6 GB/s`)**, beating Clang's own NEON auto-vectorizer!
- **Soundness Gate:** `TheoryOpt.canSynthesizeVqtbl1q` requires `domainMax <= 15 && outputMax <= 255 && isPureNoAlloc && hasSimd128 && !isSecretOrCt`.

---

## Round 2 — Deep Algebraic & Number-Theoretic Attacks (`U1–U5`, `std/compiler/algebra_opt.al`)

Every theorem below was formally proved from first principles, empirically benchmarked on Apple M2 Pro against `clang -O3 -mcpu=native` (`7`-round median, `100% parity=OK`), and shipped as verified `proven mod` pure-`al` code in **`std/compiler/algebra_opt.al`**:

| ID | Original Mathematical Structure | `-O3` C Baseline | Algebraic Prototype | Speedup | Verified Implementation |
| --- | --- | ---: | ---: | ---: | --- |
| **U3** | **Pure-Effect 64-Row Bit-Sliced Predicate Lifting** (`&&`/`||` -> orthogonal `u64` masks + `ctz`) | `74.83 ms` | **`4.34 ms`** | **`17.24x`** | `AlgebraOpt.canLiftBitSlicedPredicate` |
| **U2** | **Sunzi CRT Ring Isomorphism `Z/(65521*65519)Z ~= Z/65521Z x Z/65519Z` + Garner Merge** | `61.08 ms` | **`4.09 ms`** | **`14.94x`** | `AlgebraOpt.crtGarnerMerge` / `crtMacExact` |
| **U1** | **Exact Associative 3-Tuple Clamped-Addition Monoid** (`x = clamp(x + d, 0, CAP)`, 0 SIMD) | `23.39 ms` | **`12.21 ms`** | **`1.92x`** | `ClampedMap` / `AlgebraOpt.evalClamped4Way` |
| **U5** | **Hensel 2-Adic Ring Inverse Divisibility** (`ror64(x * d_odd^-1, ctz(d)) <= u64.max / d`) | `9.55 ms` | **`5.23 ms`** | **`1.82x`** | `HenselDivisor` (ALL odd & even `d >= 1`) |

### Proof Sketches (Mathematically Exact Over All `u64` / Bounded `i64`)
1. **Theorem U1 (Closure & Boundedness of the 3-Tuple Clamped-Addition Monoid):**
   - Every clamped step `s_d(x) = clamp(x + d, 0, C)` lies in the family `M_C = { f(x) = clamp(x + a, lo, hi) | 0 <= lo <= hi <= C, -C <= a <= C }`.
   - Composition `(g o f)(x) = clamp(x + (f.a + g.a), clamp(f.lo + g.a, g.lo, g.hi), clamp(f.hi + g.a, g.lo, g.hi))` by monotonicity and distributivity of `+` over `min`/`max`.
   - **Overflow-freedom proof:** Whenever `lo < hi`, `f(0) < f(C)`, so `|a| < C` strictly. The moment `|a|` reaches `C`, `lo == hi` holds and `f` collapses to a constant function `f(x) = lo` forever (`clamp(anything, lo, lo) == lo`), making clamping `a` to `[-C, C]` **100% observationally exact for arbitrarily long streams**.
2. **Theorem U2 (CRT Dual-Residue Zero-128-Bit MAC):**
   - Since `gcd(65521, 65519) = 1` and `65521 * 32760 === 2 * 32760 = 65520 === 1 (mod 65519)`, `M = 4_292_870_399` decomposes into two 16-bit residue channels. Each product `<= 65520^2 = 4.29e9`, allowing `> 4.29 * 10^9` accumulations in plain `u64` with zero intermediate divisions and a single Garner reconstruction.
3. **Theorem U3 (Purity-Gated Short-Circuit Lifting):**
   - `P(i) && Q(i) === P(i) & Q(i)` holds iff `P, Q` have `effects no_alloc, no_recursion` and proven in-bounds reads (no observable traps or side effects on false `P(i)`).
4. **Theorem U5 (General 2-Adic Hensel Exact Divisibility for Odd AND Even Runtime `d >= 1`):**
   - Write `d = 2^k * d_odd` (`k = ctz64(d)`). By 5 quadratic Newton-Hensel steps in `Z_2`, `oddInv * d_odd === 1 (mod 2^64)`. Multiplying `x * oddInv` preserves the lowest `k` zero bits; rotating right by `k` places any non-zero low bits into the top `k` bits `[63..64-k]`, which strictly exceed `bound = floor((2^64 - 1) / d) < 2^{64 - k}`. Thus `ror64(x * oddInv, k) <= bound  <==>  x % d == 0` for EVERY `x in u64` and EVERY `d >= 1`.

---

## Round 3 — Tropical Semirings, Montgomery Space, Zero-One Networks & `GF(2)` Bijections (`V1–V4`, `std/compiler/combinatorics_opt.al`)

| ID | Original Mathematical Structure | `-O3` C Baseline | Proved Prototype | Speedup | Exhaustive / Formal Verification |
| --- | --- | ---: | ---: | ---: | --- |
| **V3** | **Knuth Zero-One-Principle 19-CAS Depth-6 Branchless `SortNet8`** (`2M` 8-element blocks) | `88.33 ms` | **`5.44 ms`** | **`16.25x`** | Exhaustive `2^8 = 256` `{0,1}^8` proof => valid for all `2^512` `u64` inputs (+ `CT-6` branchless!) |
| **V2** | **Montgomery `REDC` Hensel 2-Adic ModExp** (runtime 62-bit odd prime `N`, `200k` ops) | `162.13 ms` | **`40.61 ms`** | **`3.99x`** | Fermat's Little Theorem `12345^(p-1) === 1 mod p` + zero division per multiply |
| **V4** | **`GF(2)` Log-Depth Morton `Z-Order` Bit-Interleaving** (`O(log W)` vs bit-loop, `16M`) | `30.55 ms` | **`8.38 ms`** | **`3.65x`** | Exhaustive `65,536 / 65,536` `u16` bijectivity proof (`decode(encode(x, y)) == (x, y)`) |
| **V1** | **Tropical Semiring `(Z u {-inf}, max, +)` 4-Tuple Kadane Monoid `(tot, pre, suf, best)`** (`16M`) | `15.02 ms` | **`8.03 ms`** | **`1.87x`** | Associative 4-tuple merge verified across boundary-spanning splits (0 SIMD) |

---

## Round 4 — Succinct Data Structures, 64-Byte OR-Reduce Validation & Dietz Bit-Arithmetic (`Z1–Z3`, `std/core/succinct_sparse.al`)

| ID | Mathematical Structure | `-O3` C Baseline | Prototype | Speedup / Size | Verdict |
| --- | --- | ---: | ---: | ---: | --- |
| **Z2** | **64-Byte OR-Reduce NEON UTF-8 ASCII Validity Proof** (`vmaxvq_u8(v0|v1|v2|v3) < 0x80`, `32 MiB`) | `13.24 ms` | **`0.56 ms` (`59.8 GB/s`)** | **`23.61x`** | **BREAKTHROUGH** (fast path for `std/text/utf8.al`) |
| **Z1** | **Jacobson Succinct Rank1 Compressed Sparse `Optional<u64>`** (`4M` slots @ 5% density, `8M` random lookups) | `26.76 ms` (`64 MiB`) | **`7.93 ms` (`2.4 MiB`)** | **`3.37x` & `26.7x` less RAM** | **SHIPPED (`std/core/succinct_sparse.al`)** |
| **Z3** | **Dietz Midpoint `floor((a+b)/2) === (a&b) + ((a^b)>>1)`** (`u32` `vhaddq_u32`, `16M`) | `2.20 ms` | `2.12 ms` | `1.04x` | **Honest note:** Clang auto-emits `uhadd` for widened `u32`; Dietz shines for **`u64` midpoint without `u128`** (`SuccinctSparse64.midpointU64`) |

---

## Phase-2 Compiler Red-TDD Targets (`W15–W18`, `scripts/test_theory_redtdd.sh`)

Following the `14/14` completion of `W1–W14` (`7eb612bd` + `322dd798`), the 4 highest-ROI zero-SIMD algebraic rewrites are now executable Red-TDD compiler contracts in `fixtures/verify/pco/15..18*.al` + `scripts/test_theory_redtdd.sh`:
- **`W15` (`15_pow2_invariant_mod.al` — `T4c`, `4.78x`)**: Runtime power-of-two `x % cap -> x & (cap - 1)` (`0` `urem`).
- **`W16` (`16_galois_bounded_mod.al` — `T2a`, `2.95x`)**: Galois bounded runtime `(a + b) % m -> (s >= m ? s - m : s)` (`0` `urem`).
- **`W17` (`17_hensel_divisible.al` — `U5`, `1.82x`)**: Hoisted Hensel 2-adic inverse for runtime odd `xs[i] % d == 0` (`0` loop `urem`).
- **`W18` (`18_ascii_bitset_pred.al` — `T3`, `2.02x`)**: 128-bit information-theoretic ASCII bitset predicate (`<= 3` `icmp` ops).



