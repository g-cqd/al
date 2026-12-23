# Proof-Carrying & SOTA Compiler Optimization Rollout Scorecard (Studies 29–31 & SOTA Audit, Waves W1–W14)

This scorecard is the shared Red-TDD acceptance contract and live Apple M2 Pro measurement ledger coordinating all 3 lanes across all **14 optimization waves (`W1–W14`)** from Studies [`29-*`](29-proof-carrying-optimizations-bsota-5pass.md), [`30-*`](30-frontier-performance-architecture-bsota.md), [`31-*`](31-universal-binary-acceleration-bsota-5pass.md), and [`docs/architecture/sota-compiler-audit-4pass.md`](../architecture/sota-compiler-audit-4pass.md):

- **Compiler lane (`main`):** shipped **ALL `14 / 14` SOTA/PCO waves (`W1–W14`)** across `568b52f9` (`W1, W2, W3, W6, W8`, 11 soundness fixes, `expectTrap`, `al test --filter`) and **`7eb612bd`** (`W4` `%al_reg2`, `W5` zero-global `%al_throw` with `memory(none)`, `W7` `%al_reg1`, `W9` 8-lane associative monoid, `W10` `nsw`+`!range`, `W11` `--lto=thin`, `W12` `--pgo-gen`/`--pgo-use`, `W13` pre-LLVM E-graph folding, `W14` `--fast` TPDE, and `proven mod` cross-module `TrustBoundary`, with 3-Compiler Wheeler DDC `83fc2ad81d41...` + `J-031`).
- **Red-TDD & verified-pass lane (`thread-13`):** shipped `fixtures/verify/pco/01..14*.al`, `scripts/test_pco_redtdd.sh --strict` (**`30/30` mandatory PASS | `14 GREEN-DONE / 0 RED-TODO`** in **`322dd798`**), promoted `proven_imports_unproved.al` (**`136/136` adversarial soundness PASS, only `2` gaps remaining out of 37!**), and shipped verified decision libraries (`std/compiler/{proof_opt,proof_abi,pco_lower,sota_pipeline}.al`).
- **Beyond-SOTA Post-W14 Track (`thread-13`, `c133ae9f` & `09b22e22`):** [`docs/architecture/bsota-beyond-known-base-optimizations-5pass.md`](../architecture/bsota-beyond-known-base-optimizations-5pass.md) + [`std/compiler/bsota_opt.al`](../../std/compiler/bsota_opt.al) + [`std/core/radix_search.al`](../../std/core/radix_search.al) + [`std/text/keyword_mph.al`](../../std/text/keyword_mph.al) extend W1–W14 with a Pass-6 honest 7-compiler prior-art matrix and 14 live Apple M2 Pro experiments (`X1–X9`, `Y1–Y5`, `100% parity=OK`): `X3` `26.97×` (`21.9 GB/s`) 128B `vqtbl4q_u8` automaton, `X8` `18.12×` (`15.5 GB/s`) zero-branch token-boundary lexer, `Y5` `15.31×` (`12.9 GB/s`) fused NEON ASCII case-fold + hash, `X2` `11.49×` proof-guided `u64 → u16` 8-wide NEON bitwidth demotion, `Y1c` `5.31×`/`3.93×` skew-safe `RadixRangeSearch`, `X9` `4.52×` (`43.7 GB/s`) CTFE pure-fn → 64B `vqtbl4q_u8`, `Y2` `3.89×` 1-mul `KeywordMPH`, `X6` `3.06×` 4-way interleaved cursor parsing, `X7` `2.67×` SWAR 8-digit decimal parsing, `Y4b` `1.98×` runtime-opaque modulus, `X1` `1.16×` deferred sticky-OOB branchless trap fusion, plus honest falsifications `X4` (`0.66×` tail sentinel) and `Y4` (`0.46×` constant modulus).
- **First-Principles Theory & Algebraic Track (`thread-13`, `08fa7272`, `c4e68f77`, `4239ea34` & `91ac92b6`):** [`docs/architecture/theory-and-logic-optimizations.md`](../architecture/theory-and-logic-optimizations.md) + [`std/compiler/theory_opt.al`](../../std/compiler/theory_opt.al) + [`std/compiler/algebra_opt.al`](../../std/compiler/algebra_opt.al) + [`std/compiler/combinatorics_opt.al`](../../std/compiler/combinatorics_opt.al) + [`std/core/succinct_sparse.al`](../../std/core/succinct_sparse.al) add 18 live-measured Apple M2 Pro algebraic/Galois/combinatorial/succinct derivations (`100% parity=OK` vs `clang -O3 -mcpu=native`), plus the Phase-2 Theory Red-TDD suite (`fixtures/verify/pco/15..18*.al`, `scripts/test_theory_redtdd.sh` for `W15–W18`): `Z2` `23.61×` (`59.8 GB/s`) 64B OR-reduce NEON ASCII UTF-8 validator, `T7` `29.22×` (`15.5 GB/s`) `GF(2)` `PMULL` 3-state escaped-quote DFA, `T1a` `21.92×` (`27.8 GB/s`) `GF(2)` `PMULL` 2-state quote FSM, `U3` `17.24×` 64-row bit-sliced predicate lifting, `V3` `16.25×` Knuth Zero-One-Principle 19-CAS `SortNet8` (branchless `CT-6` safe), `U2` `14.94×` Sunzi CRT + Garner merge, `T6b` `6.07×` (`55.6 GB/s`) 16B `vqtbl1q_u8` Futamura LUT, `T4c` `4.78×` power-of-two `struct` `invariant` runtime `x % self.cap → x & (cap - 1)`, `V2` `3.99×` Montgomery `REDC` Hensel ModExp, `V4` `3.65×` bijective `GF(2)` `Morton2D`, `Z1` `3.37×` & `26.7×` less RAM Jacobson Rank1 sparse `Optional<u64>` (`64 → 2.4 MiB`), `T1b` `2.98×` 8-way affine ring homomorphism, `T2a` `2.95×` Galois-domain `x < 2*M`, `T3` `2.02×` 128-bit ASCII bitset predicate, `U1` `1.92×` associative clamped-addition monoid, `V1` `1.87×` tropical semiring Kadane monoid, `U5` `1.82×` general 2-adic Hensel inverse divisibility, and `Z3` Dietz overflow-free `u64` midpoint.
- **Benchmark, audit & docs lane (`thread-17`):** owns this scorecard, `scripts/bench_pco_scorecard.sh`, `Benchmarks/cross_lang/run_cross_lang.py` (`al-bench cmd`), `docs/BENCHMARKS.md`, and keeping `docs/IMPLEMENTATION_GAPS.md`, `docs/THREAT_MODEL.md`, `README.md`, and `docs-site/` synced with every shipped wave.

---

## 1. Wave 0 → Checkpoint 2 → Checkpoint 4 (`1cc1b69a` / `6b931479` — ALL `18/18` Waves & `57/57` Soundness Gaps CLOSED)

Measured on Apple M2 Pro (macOS 27.2, `arm64`, LLVM 23.1.4) via `scripts/bench_pco_scorecard.sh` (`--require-all` across all 7 languages) and `al-bench cmd`:

| Metric | Wave 0 Baseline (`bf6cb2e4`) | Checkpoint 2 (`7eb612bd`, 14/14) | Checkpoint 4 (`1cc1b69a` / `6b931479`, **18/18**) | Total Verified Delta |
| --- | ---: | ---: | ---: | --- |
| **Red-TDD SOTA/PCO + Theory Waves (`--strict`)** | `0 / 9` (`10/10`) | `14/14` (`30/30` PASS) | **`14/14` W1–W14 (`30/30`) + `4/4` W15–W18 (`8/8`)** | **ALL `18/18` WAVES LOCKED `--strict` GREEN** |
| **Adversarial Soundness Suite** | `124/124` (`14` gaps) | `136/136` (`2` gaps) | **`170/170` PASS (`0` soundness XFAIL, `0` completeness XFAIL!)** | **ALL `57/57` WAVE-1 & WAVE-2 GAPS CLOSED** |
| **`build/al-bench` `__text` (`-O3` / `--lto=thin`)** | `122,976 B` (`148` trap br = `10.4%`) | `63,760 B` / `61,328 B` (`451 ms`) | **`63,760 B` (`-O3`) / `61,328 B` (`--lto=thin`, `486 ms`, `79` trap br = `6.2%`)** | **`-50.1%` smaller `__text`**, **`-46.6%` trap branches** |
| **`build/al` (`230+` compiler modules) `__text`** | `1,028,632 B` (`274` `brk`) | `1,076,604 B` (`241` `brk`) | `1,125,108 B` (`171` selfhost modules, `338` RUP proofs) | Includes all `18` opt passes + `57` soundness fixes + Phase 22–23 syntax/CLI |
| `Benchmarks/cross_lang/bench.al` `LOG` (`32 MiB`) | `23.04 ms` | `22.53 ms` | **`22.44 ms` (`1.50 GB/s`)** | Beats Go (`23.61 ms`), near-ties C (`22.08`) & Zig (`22.29`) |
| `Benchmarks/cross_lang/bench.al` `JSON` (`16 MiB`) | `16.93 ms` | `16.46 ms` | **`16.59 ms` (`1,011.3 MB/s`)** | **Beats C (`17.02`), C++ (`16.78`), Zig (`16.81`), Go (`26.94`)** |
| `Benchmarks/cross_lang/bench.al` `HASH` (`32 MiB`) | `39.82 ms` | `38.77 ms` | **`38.87 ms` (`0.86 GB/s`)** | **Beats Rust (`38.98`) & C++ (`38.88`)**, ties C (`38.86`) & Zig (`38.81`) |
| `Benchmarks/cross_lang/bench.al` `TS` (`2M` queries) | `110.20 ms` | `107.04 ms` | **`101.73 ms` (`19.7 Mq/s`)** | **`-7.7%` faster vs Wave 0! Beats Rust (`103.35 ms`) & Go (`227.46 ms`)!** |
| `bench.al` end-to-end (`al-bench cmd`, 7 langs `--require-all`) | `1,515.9 ± 15.3 ms` (`67.0 MiB`) | `1,490.2 ± 5.3 ms` (`67.0 MiB`) | **`1,546.3 ± 6.1 ms` (`67.0 MiB` RSS)** | `0.98x` Rust, `0.96x` C/Zig/Swift, `0.94x` C++, **`1.71x` faster than Go**, `7/7` parity |

---

## 2. All 14 Optimization Waves (`W1–W14`) — Verified Status & IR/Hardware Evidence

| Wave | Optimization Family | Red-TDD Fixture | Verified Structural IR / Hardware Evidence (`7eb612bd` / `322dd798`) | Mandatory Soundness Guard | Status |
| --- | --- | --- | --- | --- | --- |
| **W1** | **PCO-1+2: Proof-Gated Bounds Elision + `nuw` + `freeze`** | `fixtures/verify/pco/01_bounds_nuw_ct6.al` | `pcoBoundedAdd` emits `add nuw`; **0** `nuw`/elision on `pcoSecretCtAdd` (`CT-6`) | `ProofOpt` + `CT-6` + `CRIT-09` + `al cert-ct` | **`[GREEN-DONE]`** (`568b52f9`) |
| **W2** | **PCO-3+4: `Span<T>` attrs + `effects` `willreturn`/`nosync`/`memory(...)`** | `fixtures/verify/pco/02_span_effects_attrs.al` | `pcoPureScalar` emits `nounwind willreturn nosync memory(none)`; `fnv1a64`/`queryTimestamps` emit `memory(argmem: read)` | `ProofOpt.spanAttrMask` + `effectAttrMask` | **`[GREEN-DONE]`** (`568b52f9`) |
| **W3** | **High-Water Intra-Block Bounds Coalescing** | `fixtures/verify/pco/03_highwater_bounds.al` | 5 sequential constant-offset loads collapse to **`1` hoisted `cmp x1, #0x17; b.lo brk`** (`-80%` trap branches) | `ProofAbi.coalesceHighWaterBounds` | **`[GREEN-DONE]`** (`568b52f9`) |
| **W4** | **Exact-Size Register Struct ABI (`<= 32 B` vs `512 B` `%al_obj`)** | `fixtures/verify/pco/04_compact_struct_abi.al` | **`define %al_reg2 @pcoMakeCompactPair(i64 %p0, i64 %p1) nounwind`** (`0` `512 B` `%al_obj` allocas!) | `ProofAbi.planStructAbi` (C ABI kept on `native fun`) | **`[GREEN-DONE]`** (`7eb612bd`) |
| **W5** | **Zero-Global Thread-Safe Register `throws(E)` ABI** | `fixtures/verify/pco/05_register_throws_abi.al` | **`define %al_throw @pcoParseDigit(i8 %p0) nounwind willreturn nosync memory(none)`** (`0` `@__al_err_flag` globals -> thread-safe + pure!) | `ProofAbi.planThrowsAbi` | **`[GREEN-DONE]`** (`7eb612bd`) |
| **W6** | **Cold-Path `preserve_mostcc` + `-dead_strip`** | `fixtures/verify/pco/06_cold_preserve_most.al` | Cold trap helpers emit `preserve_mostcc` + `cold`; `-dead_strip` shrinks `build/al-bench` `-48.2%` | `ProofAbi.planColdPreserveMost` | **`[GREEN-DONE]`** (`568b52f9`) |
| **W7** | **Invariant Niche / Compact `BoundedModQ` (`%al_reg1`)** | `fixtures/verify/pco/07_invariant_niche_pack.al` | **`define internal %al_reg1 @BoundedModQ__init_1(i32 %p0) nounwind`** (avoids `512 B` `%al_obj`; niche packing ready in `NichePackedU32`) | `ProofOpt.nicheSentinel` + `invariant { self.val <= 3328 }` | **`[GREEN-DONE]`** (`7eb612bd`) |
| **W8** | **Narrow-Domain Self-Certified Barrett Division (`[0, 80] / 9`)** | `fixtures/verify/pco/08_narrow_barrett_div.al` | Proven `[0, 80]` `x / 9` lowers to `(x * 57) >> 9` (**`0` `udiv`**) | `ProofOpt.narrowBarrettMagic` + `verifyBarrettPair` | **`[GREEN-DONE]`** (`568b52f9`) |
| **W9** | **Protocol-Axiom Multi-Lane Associative Monoid Reduction** | `fixtures/verify/pco/09_assoc_monoid_4way.al` | `09_assoc_monoid_4way.al` lowers to **8 unrolled independent accumulator lanes** | `ProofOpt.planMonoidLanes` + `protocol_axioms.al` | **`[GREEN-DONE]`** (`7eb612bd`) |
| **W10** | **Plumb Dormant `!range`, `nsw`, `exact`, `freeze` into Live C-API** | `fixtures/verify/pco/10_range_nsw_exact_freeze.al` | Emits `add nsw` + `range(i64 0, 81)` metadata; **0** `nsw`/`!range` on `pcoSecretSignedCtAdd` (`CT-6`) | `compiler/semir/verify_facts.al` + dual `CT-6` firewalls | **`[GREEN-DONE]`** (`7eb612bd`) |
| **W11** | **Multi-Core ThinLTO Bitcode Shards (`--lto=thin`)** | `fixtures/verify/pco/11_thinlto_multishard.al` | `--lto=thin` live & tested: `std/bench/cli.al` builds in **`451 ms`** with **`61,328 B` `__text`** (`-50.1%` vs Wave 0!) | Bit-identical self-host & 3-Compiler Wheeler DDC | **`[GREEN-DONE]`** (`7eb612bd`) |
| **W12** | **PGO Instrumentation & Profile-Use Pipeline (`--pgo-gen` / `--pgo-use`)** | `fixtures/verify/pco/12_pgo_profile_guided.al` | Emits real `__profc_` symbols + macOS/Linux LLVM profile RT (`--pgo-gen` / `--pgo-use`) | Deterministic profile format; zero `CT-6` secret branches | **`[GREEN-DONE]`** (`7eb612bd`) |
| **W13** | **Pre-LLVM E-Graph Equality Saturation Peepholes** | `fixtures/verify/pco/13_egraph_peephole.al` | Folds algebraic identities (`x ^ x → 0`, `0` redundant `xor` emitted before LLVM) | Strictly bypassed on `secret` CT-6 expressions | **`[GREEN-DONE]`** (`7eb612bd`) |
| **W14** | **Single-Pass TPDE Fast Dev Backend (`--fast`)** | `fixtures/verify/pco/14_tpde_fast_dev.al` | `--fast` single-pass dev backend live & runtime-verified (`56 ms` on 1-file fixture; ready for multi-module scaling) | Bit-exact runtime parity (`--fast` == `-O2`) | **`[GREEN-DONE]`** (`7eb612bd`) |

### Phase-2 Theory Waves (`W15–W18`, `scripts/test_theory_redtdd.sh --strict`, ALL 4 LOCKED GREEN)

| Wave | Theory Optimization Family | Red-TDD Fixture | Verified Structural IR / Target Gate | Mandatory Soundness Guard | Status |
| --- | --- | --- | --- | --- | --- |
| **W15** | **`T4c`: Runtime Power-of-Two `invariant` (`x % cap → x & (cap - 1)`)** | `fixtures/verify/pco/15_pow2_invariant_mod.al` | Runtime `x % cap` with `requires cap > 0 && (cap & (cap - 1)) == 0` emits `and` (**`0` `urem`**), **`4.78×`** ceiling | `TheoryOpt` + call-site verify + runtime trap guard + `CT-6` | **`[GREEN-DONE]`** (`fd98ca77` / `1cc1b69a`) |
| **W16** | **`T2a`: Galois-Domain `x < 2*m` (`x % m → select` sub)** | `fixtures/verify/pco/16_galois_bounded_mod.al` | Proven `x < 2*m` lowers `x % m` to branchless `cmp; csel; sub` (**`0` `urem`**), **`2.95×`** ceiling | `TheoryOpt` + call-site verify + runtime trap guard | **`[GREEN-DONE]`** (`fd98ca77` / `1cc1b69a`) |
| **W17** | **`U5`: 2-Adic Hensel Inverse Odd Divisibility (`x % d == 0`)** | `fixtures/verify/pco/17_hensel_divisible.al` | Proven odd `d` divisibility emits hoisted 2-adic inverse `mul + icmp ule` (**`0` `urem`**), **`1.82×`** ceiling | `AlgebraOpt` exact inverse witness | **`[GREEN-DONE]`** (`1cc1b69a` / `6b931479`) |
| **W18** | **`T3`: 128-Bit ASCII Bitset Predicate (`(c < 64 ? lo : hi) >> ...`)** | `fixtures/verify/pco/18_ascii_bitset_pred.al` | Multi-range ASCII classification across `< 64` and `>= 64` lowers to **`2 icmp` ops** (`11 → 2`!), **`2.02×`** ceiling | `TheoryOpt` + `CT-6` safe | **`[GREEN-DONE]`** (`1cc1b69a` / `6b931479`) |

---

## 3. Running the Complete Verification & Benchmark Gate

```sh
# 1. Verify ALL 14/14 SOTA/PCO waves strictly (30/30 mandatory PASS)
bash scripts/test_pco_redtdd.sh build/al --strict

# 2. Verify adversarial soundness & Post-RA CT integrity (136/136 PASS, 2 gaps left)
AL_BIN="$PWD/build/al" bash scripts/test_verify_soundness.sh

# 3. Re-measure full 7-language al-bench cmd 95% CIs (al vs C, C++, Rust, Go, Zig, Swift)
PCO_BENCH_ROUNDS=3 bash scripts/bench_pco_scorecard.sh build/al build/al-bench
```
