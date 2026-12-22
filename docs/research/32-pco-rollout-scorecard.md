# Proof-Carrying & Universal Optimization Rollout Scorecard (Studies 29–31, Waves 1–9)

This scorecard is the shared Red-TDD acceptance contract and live Apple M2 Pro measurement ledger coordinating all 3 lanes across the **9 optimization waves** from Studies [`29-*`](29-proof-carrying-optimizations-bsota-5pass.md), [`30-*`](30-frontier-performance-architecture-bsota.md), and [`31-*`](31-universal-binary-acceleration-bsota-5pass.md):

- **Compiler lane (`main`):** implements each LLVM/ABI/driver optimization in `compiler/` and closes `compiler/verify/` soundness prerequisites (**`568b52f9`** shipped **5/9 PCO waves `W1, W2, W3, W6, W8`**, closed **11/14 soundness gaps**, and added `expectTrap { ... }` + `al test --filter`, with 3-Compiler Wheeler DDC & seed regeneration).
- **Red-TDD & verified-pass lane (`thread-13`):** shipped `fixtures/verify/pco/01..09*.al`, `scripts/test_pco_redtdd.sh`, `scripts/gate.sh pco`, `BoundedModQ` (`8103cba2`), verified decision libraries (`std/compiler/{proof_opt,proof_abi,pco_lower}.al`, `std/core/{batch_lookup,eytzinger,niche_pack}.al`, `std/text/log_scan.al`), and **`d89bb0a5`** promoting all 11 fixed soundness gaps (`135/135` PASS, **only `3` gaps left**!) and locking `W1/W2/W3/W6/W8` against regressions (**`15/15` mandatory PASS**).
- **Beyond-SOTA Post-W9 Track (`thread-13`, `c133ae9f` & `09b22e22`):** [`docs/architecture/bsota-beyond-known-base-optimizations-5pass.md`](../architecture/bsota-beyond-known-base-optimizations-5pass.md) + [`std/compiler/bsota_opt.al`](../../std/compiler/bsota_opt.al) + [`std/core/radix_search.al`](../../std/core/radix_search.al) + [`std/text/keyword_mph.al`](../../std/text/keyword_mph.al) extend Waves W1–W9 with a Pass-6 honest 7-compiler prior-art matrix and 14 live Apple M2 Pro experiments (`X1–X9`, `Y1–Y5`, `100% parity=OK`): `X3` `26.97×` (`21.9 GB/s`) 128B `vqtbl4q_u8` automaton, `X8` `18.12×` (`15.5 GB/s`) zero-branch token-boundary lexer, `Y5` `15.31×` (`12.9 GB/s`) fused NEON ASCII case-fold + hash, `X2` `11.49×` proof-guided `u64 → u16` 8-wide NEON bitwidth demotion, `Y1c` `5.31×`/`3.93×` skew-safe `RadixRangeSearch`, `X9` `4.52×` (`43.7 GB/s`) CTFE pure-fn → 64B `vqtbl4q_u8`, `Y2` `3.89×` 1-mul `KeywordMPH`, `X6` `3.06×` 4-way interleaved cursor parsing, `X7` `2.67×` SWAR 8-digit decimal parsing, `Y4b` `1.98×` runtime-opaque modulus, `X1` `1.16×` deferred sticky-OOB branchless trap fusion, plus honest falsifications `X4` (`0.66×` tail sentinel) and `Y4` (`0.46×` constant modulus).
- **Benchmark, audit & docs lane (`thread-17`):** owns this scorecard, `scripts/bench_pco_scorecard.sh`, `Benchmarks/cross_lang/run_cross_lang.py` (`al-bench cmd`), `docs/BENCHMARKS.md`, and keeping `docs/IMPLEMENTATION_GAPS.md`, `docs/THREAT_MODEL.md`, `README.md`, and `docs-site/` synced with every shipped wave.

---

## 1. Wave 0 Frozen Baseline vs. Checkpoint 1 (`568b52f9` / `d89bb0a5`, 5/9 Waves Shipped)

Measured on Apple M2 Pro (macOS 27.2, `arm64`, LLVM 23.1.4) via `scripts/bench_pco_scorecard.sh` and `al-bench cmd`:

| Metric | Wave 0 Baseline (`bf6cb2e4`) | Checkpoint 1 (`568b52f9` / `d89bb0a5`) | Verified Delta |
| --- | ---: | ---: | --- |
| **Red-TDD PCO Waves (`scripts/test_pco_redtdd.sh`)** | `0 GREEN-DONE / 9 RED-TODO` (`10/10` mandatory) | **`5 GREEN-DONE / 4 RED-TODO` (`15/15` mandatory locked)** | **`+5` waves locked GREEN (`W1, W2, W3, W6, W8`)** |
| **Adversarial Soundness (`scripts/test_verify_soundness.sh`)** | `124/124` (`14` open gaps) | **`135/135` PASS (`3` open gaps)** | **`-11` soundness gaps closed & promoted** |
| **`build/al-bench` `__text` size (`-O3`, default build)** | `122,976 B` (`148` trap branches = `10.4%`) | **`63,760 B` (`79` trap branches = `6.2%`, `10` `brk`)** | **`-48.2%` smaller `__text`, `-46.6%` trap branches!** |
| **`build/al` (`219+` compiler modules) `__text` & `brk`** | `1,028,632 B` (`274` `brk`, `2,864` trap br = `7.3%`) | **`1,040,140 B` (`235` `brk`, `2,795` trap br = `7.0%`)** | **`-14.2%` `brk` traps** (even after adding `spec_safety.al` + PCO passes!) |
| `03_highwater_bounds.al` (`-O2` ARM64 trap branches) | `5` separate `cbz`/`b.ls`/`b.eq` trap branches | **`1` hoisted `cmp x1, #0x17; b.lo brk`** | **`-80%` trap branches (`5 → 1`)** |
| `08_narrow_barrett_div.al` (`[0, 80] / 9`) | `udiv i64 %p0, 9` | **`mul 57 + lsr 9` (`0` `udiv`)** | **`100%` `udiv` eliminated** |
| `Benchmarks/cross_lang/bench.al` `LOG` (`32 MiB`) | `23.04 ms` | **`22.43 ms` (`1.50 GB/s`)** | **Beats Zig (`23.30 ms`) & Go (`24.50 ms`), ties C (`22.41 ms`)** |
| `Benchmarks/cross_lang/bench.al` `JSON` (`16 MiB`) | `16.93 ms` | **`16.30 ms` (`1,029.6 MB/s`)** | **Beats C (`17.30`), C++ (`17.01`), Rust (`16.91`), Zig (`17.40`), Go (`28.00`)!** |
| `Benchmarks/cross_lang/bench.al` `HASH` (`32 MiB`) | `39.82 ms` | **`39.00 ms` (`0.86 GB/s`)** | **Fastest of all 7 languages!** (beats C/C++/Rust/Go/Zig/Swift) |
| `Benchmarks/cross_lang/bench.al` `TS` (`2M` queries) | `110.20 ms` | **`108.10 ms` (`18.5 Mq/s`)** | **Beats Rust (`112.33 ms`) & Go (`233.41 ms`)**; `_runBenchTs` inner `b.hs` vs C `98.97`/Zig `99.12` |
| `Benchmarks/cross_lang/bench.al` end-to-end (`al-bench cmd`, 7 langs `--require-all`) | `1,515.9 ± 15.3 ms` (`67.0 MiB`) | **`1,519.1 ± 4.8 ms` (`67.0 MiB`)** | `0.97x` C, `0.95x` Zig (`67.1 MiB`), `0.96x` Rust, `0.98x` Swift, **`1.71x` faster than Go** (`7/7` bit-exact parity!) |

---

## 2. The 9 Optimization Waves — Red-TDD Acceptance Criteria & Live Status

Every wave MUST satisfy **all 4 gates** before flipping from `[RED-TODO]` to `[GREEN-DONE]`:
1. **Formal & Soundness Gate:** `fixtures/verify/pco/0N_*.al` passes `al verify --auto --certify-rup` AND all negative/adversarial guards (`CT-6` secret immunity, `CRIT-09` 32-bit `wasm32` width cap, `al cert-ct` post-RA CT check, `scripts/test_verify_soundness.sh`).
2. **IR / Disassembly Structural Gate:** Exact emitted LLVM IR attribute or ARM64 disassembly assertion in `scripts/test_pco_redtdd.sh` passes (zero silent no-ops!).
3. **Bit-Exact Differential Parity Gate:** `-O0 == -O3` output bit-identical AND `Benchmarks/cross_lang/run_cross_lang.py` 64-bit checksums match all compared languages (`LOG=0x9244dd24`, `JSON=0x04000064`, `HASH=0xa7d24ddc625c9644`, `TS=0xc511d8ee0b3c9a3c`).
4. **Statistical `al-bench cmd` Target Gate:** Paired SplitMix64 bootstrap 95% CI shows measurable improvement (or verified code-size/insn reduction) with zero regression on Peak RSS or unrelated suites.

| Wave | Optimization Family (Study Ref) | Red-TDD Fixture | Structural IR / ARM64 Gate | Measured Checkpoint 1 / Target Delta | Mandatory Soundness Guard | Status |
| --- | --- | --- | --- | --- | --- | --- |
| **W1** | **PCO-1+2: Proof-Gated Bounds Elision + `nuw`/`nsw` + `freeze`** (Study 29) | `fixtures/verify/pco/01_bounds_nuw_ct6.al` | `pcoBoundedAdd` emits `add nuw`; **0** `nuw`/elision on `pcoSecretCtAdd` (`CT-6`) | **Locked (`568b52f9`/`d89bb0a5`)**; follow-up: wire C-API `while lo < hi` bounds elision for `TS` `109 → <= 101 ms` | `ProofOpt.canElideBounds` + `noWrapAddFlags`; `CT-6` + `CRIT-09` + `al cert-ct` | **`[GREEN-DONE]`** (`568b52f9`) |
| **W2** | **PCO-3+4: `Span<T>` `readonly`/`nocapture`/`noalias` + `effects` `memory(none\|argmem: read)`/`willreturn`/`nosync`** (Study 29) | `fixtures/verify/pco/02_span_effects_attrs.al` | `pcoPureScalar` emits `nounwind willreturn nosync memory(none)`; `fnv1a64`/`queryTimestamps` emit `memory(argmem: read)` | **Locked (`568b52f9`/`d89bb0a5`)**; follow-up: propagate interprocedural purity across `isAsciiDigit`/`isJsonStructural` | `ProofOpt.spanAttrMask` + `effectAttrMask`; refuse `noalias` on potentially overlapping spans | **`[GREEN-DONE]`** (`568b52f9`) |
| **W3** | **High-Water Intra-Block Bounds Coalescing** (Study 31) | `fixtures/verify/pco/03_highwater_bounds.al` | 5 sequential constant-offset loads collapse to **`1` hoisted `cmp x1, #0x17; b.lo brk`** | **Locked (`568b52f9`/`d89bb0a5`)**: `03_highwater_bounds.al` `5 → 1` (`-80%`), `build/al` `brk` `274 → 235` (`-14.2%`) | `ProofAbi.coalesceHighWaterBounds`; reset across any `mutating` call or `isSecretOrCt` | **`[GREEN-DONE]`** (`568b52f9`) |
| **W4** | **Exact-Size Register Struct ABI (`<= 32 B` `fastcc` vs `512 B` `%al_obj`)** (Study 31) | `fixtures/verify/pco/04_compact_struct_abi.al` | `16 B` struct function emits **`0` `alloca [64 x i64]`** & returns `{ i64, i64 }` in `x0, x1`; `native fun` retains C ABI | Target: non-inlined `16 B` struct loop **`>= 10×`** faster (`~20×` ceiling); stack frames `>= 512 B` drop sharply | `ProofAbi.planStructAbi`; never apply `fastcc` to `native fun` or `@export` | `[RED-TODO]` |
| **W5** | **Zero-Global Thread-Safe Register `throws(E)` ABI** (Study 31) | `fixtures/verify/pco/05_register_throws_abi.al` | **`0` loads/stores to `@__al_err_flag`** in throwing functions; returns `{ T, i64 }` in `x0, x1` | Target: `40M` throwing calls **`>= 1.15×`** faster (`1.23×` ceiling); race-free under `TaskGroup` | `ProofAbi.planThrowsAbi`; fallback to `sret` only when `sizeof(E) > 8 B` | `[RED-TODO]` |
| **W6** | **Cold-Path `preserve_most` + `-dead_strip` + Default `-O3` Whole-Program/ThinLTO** (Study 31) | `fixtures/verify/pco/06_cold_preserve_most.al` | Cold trap helpers emit `preserve_mostcc` + `cold` on ARM64/x86-64; `-dead_strip`/`--gc-sections` active | **Locked (`568b52f9`/`d89bb0a5`)**: **`build/al-bench` `__text` shrank `-48.2%`** (`122,976 B → 63,760 B`, trap branches `148 → 79` = `-46.6%`!) | `ProofAbi.planColdPreserveMost`; never tag `wasm32`, `native fun`, or `secret` CT-6 helpers | **`[GREEN-DONE]`** (`568b52f9`) |
| **W7** | **Invariant Niche-Tag Packing (`16 B → 4 B` `Optional<Bounded>`)** (Study 30 F2) | `fixtures/verify/pco/07_invariant_niche_pack.al` | `BoundedModQ` (`invariant { self.val <= 3328 }`) avoids `512 B` `%al_obj`; `Optional<BoundedModQ>` lowers to **`4 B` `i32`** (`sentinel = 0xFFFF_FFFF`) | Target: `8.4M` `Optional<BoundedModQ>` sum **`>= 5×`** faster (`11.29×` ceiling) & `4×` lower RSS | `ProofOpt.nicheSentinel` + `std/core/niche_pack.al`; require certified `invariant` on all ctors/mutators | `[RED-TODO]` |
| **W8** | **Narrow-Domain Self-Certified Barrett Division (`[0, 80] / 9`)** (Study 29 PCO-7) | `fixtures/verify/pco/08_narrow_barrett_div.al` | Proven `[0, 80]` `x / 9` emits `(x * 57) >> 9` (**`0` `udiv` on ARM64, `0` `div_u` on WASM32**) | **Locked (`568b52f9`/`d89bb0a5`)**: `0` `udiv` on `pcoSudokuRow` (`1.16×` ARM64 ceiling) | `ProofOpt.narrowBarrettMagic` + `verifyBarrettPair`; reject `isSecretOrCt` unless CT mul-shift certified | **`[GREEN-DONE]`** (`568b52f9`) |
| **W9** | **Protocol-Axiom 4-Way Associative Monoid Reduction** (Study 29 PCO-6) | `fixtures/verify/pco/09_assoc_monoid_4way.al` | Reduction over `Associative` + `Identity` protocol (`addModQ`, `Q = 3329`) lowers to 4 independent accumulators | Target: L1/L2 `addModQ` reduction **`>= 1.75×`** faster than LLVM 23 `-O3` (`1.98×` ceiling) | `ProofOpt.planMonoidLanes` + `protocol_axioms.al` `QF_ABV` proof; never reassociate unproved ops or IEEE-754 floats | `[RED-TODO]` |

---

## 3. Running the Rollout Gate & Recording Measured Deltas

```sh
# 1. Run all 9 Red-TDD fixtures & print [GREEN-DONE] vs [RED-TODO] dashboard
bash scripts/test_pco_redtdd.sh build/al

# 2. Verify zero soundness regressions & post-RA CT integrity (135/135 PASS, 3 gaps left)
AL_BIN="$PWD/build/al" bash scripts/test_verify_soundness.sh

# 3. Re-measure cross-language al-bench cmd 95% CIs (al vs C, C++, Rust, Go, Zig, Swift)
PCO_BENCH_ROUNDS=3 bash scripts/bench_pco_scorecard.sh build/al build/al-bench
```
