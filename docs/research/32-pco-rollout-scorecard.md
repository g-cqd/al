# Proof-Carrying & Universal Optimization Rollout Scorecard (Studies 29–31, Waves 1–9)

This scorecard is the shared Red-TDD acceptance contract and live Apple M2 Pro measurement ledger coordinating all 3 lanes across the **9 optimization waves** from Studies [`29-*`](29-proof-carrying-optimizations-bsota-5pass.md), [`30-*`](30-frontier-performance-architecture-bsota.md), and [`31-*`](31-universal-binary-acceleration-bsota-5pass.md):

- **Compiler lane (`main`):** implements each LLVM/ABI/driver optimization in `compiler/` and closes `compiler/verify/` soundness prerequisites.
- **Red-TDD & verified-pass lane (`thread-13`):** shipped `fixtures/verify/pco/01..09*.al`, `scripts/test_pco_redtdd.sh`, `scripts/gate.sh pco`, and `BoundedModQ` (`8103cba2`), plus `proven mod` decision libraries (`std/compiler/{proof_opt,proof_abi,pco_lower}.al`, `std/core/{batch_lookup,eytzinger,niche_pack}.al`, `std/text/log_scan.al`). Live Wave 0 run verified: `10/10` mandatory soundness/invariant/CT-6 gates PASS, `0 GREEN-DONE / 9 RED-TODO`.
- **Benchmark, audit & docs lane (`thread-17`):** owns this scorecard, `Benchmarks/cross_lang/run_cross_lang.py` (`al-bench cmd`), `docs/BENCHMARKS.md`, and updating Studies 29–31 + `docs-site/` as each wave flips `[RED-TODO]` → `[GREEN-DONE]`.

---

## 1. Wave 0 Frozen Baseline (Apple M2 Pro, macOS 27.2, `arm64`, LLVM 23.1.4)

Measured before any Wave 1–9 compiler pass lands (`build/al` Stage-2, `-O3`, `al-bench cmd`):

| Baseline Metric | Wave 0 Value | Reference / Disassembly Detail |
| --- | ---: | --- |
| `Benchmarks/cross_lang/bench.al` `LOG` (`32 MiB`) | `23.04 ms` (`1.46 GB/s`) | `_scanLogs`: `63` insns, `1` `brk`, `3` `b.hs` |
| `Benchmarks/cross_lang/bench.al` `JSON` (`16 MiB`) | `16.93 ms` (`991.2 MB/s`) | `_scanJson`: `0` `brk` in inner loop |
| `Benchmarks/cross_lang/bench.al` `HASH` (`32 MiB`) | `39.82 ms` (`0.84 GB/s`) | `_fnv1a64`: `5`-insn inner loop (`0` `brk`) |
| `Benchmarks/cross_lang/bench.al` `TS` (`2M` queries) | `110.20 ms` (`18.1 Mq/s`) | `_queryTimestamps`: `37` insns (`10` insns/iter), `1` `brk`, `2` `b.hs` |
| `Benchmarks/cross_lang/bench.al` end-to-end (`al-bench cmd`) | `1,515.9 ± 15.3 ms` (`67.0 MiB` RSS) | vs. C `1,401.0 ms`, Rust `1,500.2 ms`, Swift `1,488.1 ms`, Go `2,632.2 ms` |
| `build/al-bench` (`__text`, sharded `-O3`) | `122,976 B` (`148` trap branches = `10.4%`) | `--whole-program`: `63,752 B` (`-48.2%`) |
| `build/al` (`__text`, `219` compiler modules) | `1,028,632 B` (`2,864` trap branches = `7.3%`) | `sharded -O3`: `1,248,860 B`; `verify --auto` wall `25.61 ± 0.13 ms` / CPU `66.31 ms` |
| `std/encoding/json/` + `std/collections/dictionary.al` IR | `alloca %al_obj` (`512 B`), `@__al_err_flag` global | Non-inlined `16 B` struct return `20.77×` slower than regs; `throws` `1.23×` slower |

---

## 2. The 9 Optimization Waves — Red-TDD Acceptance Criteria & Measured Targets

Every wave MUST satisfy **all 4 gates** before flipping from `[RED-TODO]` to `[GREEN-DONE]`:
1. **Formal & Soundness Gate:** `fixtures/verify/pco/0N_*.al` passes `al verify --auto --certify-rup` AND all negative/adversarial guards (`CT-6` secret immunity, `CRIT-09` 32-bit `wasm32` width cap, `al cert-ct` post-RA CT check, `scripts/test_verify_soundness.sh`).
2. **IR / Disassembly Structural Gate:** Exact emitted LLVM IR attribute or ARM64 disassembly assertion in `scripts/test_pco_redtdd.sh` passes (zero silent no-ops!).
3. **Bit-Exact Differential Parity Gate:** `-O0 == -O3` output bit-identical AND `Benchmarks/cross_lang/run_cross_lang.py` 64-bit checksums match all compared languages (`LOG=0x9244dd24`, `JSON=0x04000064`, `HASH=0xa7d24ddc625c9644`, `TS=0xc511d8ee0b3c9a3c`).
4. **Statistical `al-bench cmd` Target Gate:** Paired SplitMix64 bootstrap 95% CI shows measurable improvement (or verified code-size/insn reduction) with zero regression on Peak RSS or unrelated suites.

| Wave | Optimization Family (Study Ref) | Red-TDD Fixture | Structural IR / ARM64 Gate | Target Speedup / Size Delta (`al-bench cmd` 95% CI) | Mandatory Soundness Guard | Status |
| --- | --- | --- | --- | --- | --- | --- |
| **W1** | **PCO-1+2: Proof-Gated Bounds Elision + `nuw`/`nsw` + `freeze`** (Study 29) | `fixtures/verify/pco/01_bounds_nuw_ct6.al` | `_queryTimestamps` `brk == 0` (`10 → 8` insns/iter); `_scanLogs` `b.hs <= 1`; `add nuw` present on proven indices; **0** `nuw`/elision on `secret` fn | `TS`: `110.2 → <= 101 ms` (`>= 1.07×`, beats `-O3` C); `LOG`: `23.0 → <= 20.5 ms` (`>= 1.10×`) | `ProofOpt.canElideBounds` + `noWrapAddFlags`; `CT-6` (`isSecretOrCt == false`) + `CRIT-09` (`u32.max - 1 + 2` rejected) + `al cert-ct` | `[RED-TODO]` |
| **W2** | **PCO-3+4: `Span<T>` `readonly`/`nocapture`/`noalias` + `effects` `memory(argmem: read)`/`willreturn`/`nosync`** (Study 29) | `fixtures/verify/pco/02_span_effects_attrs.al` | Emitted LLVM IR has `readonly nocapture` on immutable `Span` ptr, `memory(argmem: read)` + `willreturn` on `no_alloc, no_recursion` fns; **0** `noalias` on potentially overlapping spans | `_fillLogs` overlap guards `5 → <= 1`; `bench.al` end-to-end `al-bench cmd` **`<= 1,460 ms`** (beats `-O3` C!) | `ProofOpt.spanAttrMask` + `effectAttrMask`; refuse `noalias` when `isDisjointProvenance == false` | `[RED-TODO]` |
| **W3** | **High-Water Intra-Block Bounds Coalescing** (Study 31) | `fixtures/verify/pco/03_highwater_bounds.al` | 5 sequential constant-offset loads (`buf[0], buf[14], buf[15], buf[16], buf[22]`) emit **`<= 1` `cmp+b.ls`** (0 if `requires buf.count > 22`); fails closed across any mutating call | `build/al` trap branches drop **`2,864 → <= 2,000` (`>= -30%`)**; `_PureCapiRt__initModule` size drops `>= 15%` | `ProofAbi.coalesceHighWaterBounds`; reset high-water across any `mutating` call or `isSecretOrCt` | `[RED-TODO]` |
| **W4** | **Exact-Size Register Struct ABI (`<= 32 B` `fastcc` vs `512 B` `%al_obj`)** (Study 31) | `fixtures/verify/pco/04_compact_struct_abi.al` | `16 B` struct function emits **`0` `alloca [64 x i64]`** & returns `{ i64, i64 }` in `x0, x1`; `native fun` retains C ABI | Non-inlined `16 B` struct loop **`>= 10×`** faster (`~20×` ceiling); `build/al-bench` stack frames `>= 512 B` drop **`54 → <= 15`** | `ProofAbi.planStructAbi`; never apply `fastcc` to `native fun` or `@export` | `[RED-TODO]` |
| **W5** | **Zero-Global Thread-Safe Register `throws(E)` ABI** (Study 31) | `fixtures/verify/pco/05_register_throws_abi.al` | **`0` loads/stores to `@__al_err_flag`** in throwing functions; returns `{ T, i64 }` in `x0, x1` | `40M` throwing calls **`>= 1.15×`** faster (`1.23×` ceiling); concurrent `TaskGroup` throwing stress test passes race-free | `ProofAbi.planThrowsAbi`; fallback to `sret` only when `sizeof(E) > 8 B` | `[RED-TODO]` |
| **W6** | **Cold-Path `preserve_most` + `-dead_strip` + Default `-O3` Whole-Program/ThinLTO** (Study 31) | `fixtures/verify/pco/06_cold_preserve_most.al` | Cold helpers (`grow`/`rehash`/error) carry `preserve_most` + `cold` on ARM64/x86-64 (**never** on `wasm32`/`native`); `ld` receives `-dead_strip` | Hot loop w/ cold call **`>= 1.12×`** (`-50%` spills); `build/al-bench` `__text` **`<= 70 KiB` (`-43%+`)**; `build/al verify` **`>= 1.15×`** faster | `ProofAbi.planColdPreserveMost`; never tag `wasm32`, `native fun`, or `secret` CT-6 helpers | `[RED-TODO]` |
| **W7** | **Invariant Niche-Tag Packing (`16 B → 4 B` `Optional<Bounded>`)** (Study 30 F2) | `fixtures/verify/pco/07_invariant_niche_pack.al` | `Optional<BoundedModQ>` (`invariant { self.val < 3329 }`) lowers to **`4 B` `i32`** (`sentinel = 0xFFFF_FFFF`); full `u8` (`[0, 255]`) fails closed to `2 B` | `8.4M` `Optional<BoundedModQ>` sum **`>= 5×`** faster (`11.29×` ceiling) & `4×` lower RSS | `ProofOpt.nicheSentinel` + `std/core/niche_pack.al`; require certified `invariant` on all constructors/mutators | `[RED-TODO]` |
| **W8** | **Narrow-Domain Self-Certified Barrett Division (`[0, 80] / 9`)** (Study 29 PCO-7) | `fixtures/verify/pco/08_narrow_barrett_div.al` | Proven `[0, 80]` `x / 9` emits `(x * 57) >> 9` (**`0` `udiv` on ARM64, `0` `div_u` on WASM32**); `[0, 512]` widens/rejects `(57, 9)` | `64 MiB` `[0, 80]` grid div/mod **`>= 1.12×`** on ARM64 (`1.16×` ceiling) + trap-free WASM32 | `ProofOpt.narrowBarrettMagic` + `verifyBarrettPair`; reject `isSecretOrCt` unless constant-time mul-shift certified | `[RED-TODO]` |
| **W9** | **Protocol-Axiom 4-Way Associative Monoid Reduction** (Study 29 PCO-6) | `fixtures/verify/pco/09_assoc_monoid_4way.al` | Reduction over `Associative` + `Identity` protocol (`addModQ`, `Q = 3329`) lowers to 4 independent accumulators | L1/L2 `addModQ` reduction **`>= 1.75×`** faster than LLVM 23 `-O3` (`1.98×` ceiling) | `ProofOpt.planMonoidLanes` + `protocol_axioms.al` `QF_ABV` proof; never reassociate unproved ops or IEEE-754 floats | `[RED-TODO]` |

---

## 3. Running the Rollout Gate & Recording Measured Deltas

```sh
# 1. Run all 9 Red-TDD fixtures & print [RED-TODO] vs [GREEN-DONE] dashboard
bash scripts/test_pco_redtdd.sh build/al

# 2. Verify zero soundness regressions & post-RA CT integrity
AL_BIN="$PWD/build/al" bash scripts/test_verify_soundness.sh

# 3. Re-measure cross-language al-bench cmd 95% CIs (al vs C, C++, Rust, Go, Zig, Swift)
python3 Benchmarks/cross_lang/run_cross_lang.py \
  --al-bin build/al --al-bench build/al-bench --al-bench-rounds 3 \
  --markdown-out /tmp/pco-wave-report.md --json-out /tmp/pco-wave-report.json
```

As each wave flips `[GREEN-DONE]`, record the commit SHA, before/after `al-bench cmd` 95% CI, binary `__text` size delta, and `al cert-ct` status in the wave's table row and refresh `docs/BENCHMARKS.md` + `README.md`.
