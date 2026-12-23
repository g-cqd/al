# Study 35: `al` vs. `anomalyco/blood v0.0.19` — Empirical Benchmarks, Architecture Comparison & Phase 30 Adoption Plan

**Platform:** Apple M2 Pro (macOS 27.2, `arm64`), Homebrew LLVM `23.1.4`, `al` pure-`al` Stage-2 (`build/al`), Apple Clang `21.0.0`, `anomalyco/blood v0.0.19`.  
**Companion Harness:** [`Benchmarks/cross_lang/bench.blood`](../../Benchmarks/cross_lang/bench.blood) + [`Benchmarks/cross_lang/run_cross_lang.py`](../../Benchmarks/cross_lang/run_cross_lang.py) (optional 8th language alongside `al`, C, C++, Rust, Go, Zig, Swift, enforcing 100% bit-exact 64-bit checksum parity).

---

## 1. Executive Summary

`anomalyco/blood` (`v0.0.19`) shares several core design premises with `al`: native ahead-of-time systems compilation, formal contracts/proofs, deterministic safety, fast edit-compile-test feedback loops, and agent-friendly tooling. Benchmarking both languages head-to-head on identical real-world workloads (`LOG`, `JSON`, `HASH`, `TS`) and realistic multi-file developer workflows exposes a crisp division of strengths:

- **Where `al` leads decisively today:**
  - **Self-hosted footprint & supply-chain assurance:** `al` is a **`1.5 MiB`** 100% self-hosted pure-`al` binary bootstrapped from a **`420 KiB`** C11 seed under 3-Compiler Wheeler Diverse Double-Compiling (`Clang 21 == LLVM Clang 23 == GCC 16 == Stage-2`), with machine-checked RUP certificates, 5-oracle external differential verification (`25/25` PASS against `Kissat`, `drat-trim`, `lrat-check`, `Z3 5.3.1`, `TLA+ TLC 2.19`), post-RA constant-time certification (`al cert-ct`), and Beat-CompCert CLI translation validation (`al cert-llvm`, `al cert-asm`, `al build --cert-tpde`). `blood v0.0.19` ships a **`212 MiB`** toolchain binary (`141×` larger).
  - **Cold verification & incremental edit latency:** On a 270-LOC file, `al` cold verify is **`46×` faster** (`3.5 ms` vs. `160.1 ms`), 1-line edit `test` is **`2.8×` faster** (`30.2 ms` vs. `84.4 ms`), and 1-line edit dev build (TPDE `--fast`) is **`4.8×` faster** (`48.1 ms` vs. `232.5 ms`). On a 101-file / 500-function workspace, `al` cold check is **`14.5×` faster** (`14.6 ms` vs. `211.5 ms`) and 1-file edit `-O3` build is **`2.8×` faster** (`270.6 ms` vs. `757.9 ms`).
  - **Emitted binary size:** `al` produces **`34 KiB`** release binaries (tying `clang -O3`), **`5.3×` smaller** than `blood --release --opt 3` (`182 KiB`, or `148 KiB` with `--lto thin`).
- **Where `blood v0.0.19` leads today — and what `al` Phase 30 absorbs:**
  - **Warm no-edit release build (`5.0 ms` vs. `al`'s `95.7 ms`):** Blood's content-addressed build seal hits in `5.0 ms` (`19×` faster). Investigating this gap immediately uncovered a real macOS `-dead_strip` bug in `al` that silently stripped `alPureShardWorker`, neutralizing parallel shard compilation and incremental cache reuse!
  - **Slightly faster `JSON` & `TS` runtime (`15.65` vs. `16.90 ms`; `107.38` vs. `108.40 ms`):** Driven by leaner LLVM codegen on stateful byte loops and branchless indexing.
  - **Ergonomic developer & agent introspection UX:** `blood`'s difference-graph prover + replayable counterexample witnesses, `profile --prove/--static` cost/proof inspection, `map`/`show`/`guide`/`--self-profile` codebase & compiler-phase introspection, manifest capability & FFI symbol sandboxing (`caps` / `ffi_symbols`), and deterministic property-based testing + `@budget` allocation/step contracts are high-leverage additions that strengthen `al` without enlarging its TCB.

---

## 2. Measured Apple M2 Pro Benchmarks

### 2.1 Real-World Systems Runtime (35 samples, median wall time, bit-exact 64-bit checksum parity)

Identical algorithms and SplitMix64 seed (`0x123456789ABCDEF0`) across all 4 workloads (`Benchmarks/cross_lang/`):
`LOG_CHK = 2453986596` (`0x000000009244dd24`), `JSON_CHK = 67108964` (`0x0000000004000064`), `HASH_CHK = 12092813558381581892` (`0xa7d24ddc625c9644`), `TS_CHK = 14200369616978221628` (`0xc511d8ee0b3c9a3c`).

| Workload | C (`clang -O3 -mcpu=native`) | `al` (`build -O3 --auto`, `proven mod`) | `blood v0.0.19` (`--release --opt 3`) | `al` vs. Blood |
| --- | ---: | ---: | ---: | --- |
| **HTTP Log Triage** (`LOG`, 32 MiB) | 22.45 ms | **20.12 ms** | **19.89 ms** | `1.01×` (virtual tie; both beat C by ~11%) |
| **JSON Structural Scan** (`JSON`, 16 MiB) | 17.50 ms | **16.90 ms** | **15.65 ms** | Blood `1.08×` faster (`al` beats C by 3.4%) |
| **Streaming FNV-1a Digest** (`HASH`, 32 MiB) | 39.32 ms | **39.06 ms** | 39.56 ms | **`al` `1.01×` faster** (beats both C & Blood) |
| **Time-Series Binary Search** (`TS`, 2M queries) | 99.45 ms | 108.40 ms | **107.38 ms** | `1.01×` (virtual tie) |
| **Stripped Binary Size** | **34 KiB** | **34 KiB** | 182 KiB (`148 KiB` `--lto thin`) | **`al` `5.35×` smaller** (`4.35×` vs. ThinLTO) |

### 2.2 Single-File Developer Feedback Loop (270 LOC)

| Workflow Step (270 LOC) | `al` (`build/al`) | `blood v0.0.19` | Speedup / Verdict |
| --- | ---: | ---: | --- |
| **Cold verify (`al verify` vs. `blood verify`)** | **3.5 ms** | 160.1 ms | **`al` `45.7×` faster** |
| **1-line edit `test` (`al test` vs. `blood test`)** | **30.2 ms** | 84.4 ms | **`al` `2.8×` faster** |
| **1-line edit dev build (`al build --fast` TPDE vs. `blood build`)** | **48.1 ms** | 232.5 ms | **`al` `4.8×` faster** |
| **Warm no-edit release build** | 95.7 ms *(cache bypassed by `-dead_strip` bug)* | **5.0 ms** *(content-addressed seal hit)* | **Blood `19.1×` faster** -> fixed in Phase 30 |

### 2.3 Multi-File Workspace Scaling (101 files, 500 functions) & Toolchain Footprint

| Metric | `al` | `blood v0.0.19` | Ratio |
| --- | ---: | ---: | --- |
| **Cold workspace check (101 files / 500 fns)** | **14.6 ms** | 211.5 ms | **`al` `14.5×` faster** |
| **1-file edit `-O3` release build (101 files)** | **270.6 ms** | 757.9 ms | **`al` `2.8×` faster** |
| **Compiler toolchain binary size** | **1.5 MiB** (`420 KiB` C11 seed) | 212 MiB | **`al` `141×` smaller** |

---

## 3. Architectural Comparison Matrix

| Dimension | `al` (Through Phase 29) | `blood v0.0.19` | Phase 30 Synthesis |
| --- | --- | --- | --- |
| **Self-hosting & TCB** | 100% pure-`al` (`1.5 MiB`), 3-Compiler Wheeler DDC (`420 KiB` seed) | Rust-hosted (`212 MiB`) | Keep `al`'s tiny self-hosted TCB |
| **Formal Verification** | Built-in SAT/RUP (`--certify-rup`), `170/170` soundness, 5-oracle differential (`25/25`), Beat-CompCert CLI (`4/4` `--strict`) | Fast relational difference-graph prover + replayable counterexample witnesses | Add difference-graph relational fast-path & replayable witness harness while preserving RUP proof certificates |
| **Build Caching & Parallelism** | Content-addressed cache + parallel shards (silently disabled on macOS by `-dead_strip` stripping `alPureShardWorker`) | Content-addressed build seal (`5.0 ms` warm no-edit hit) | Export `alPureShardWorker` via `-export_dynamic` + add top-level build seal for `<5 ms` warm no-edit builds |
| **Static Cost & Proof Profiling** | `al obligations`, `al coverage`, `al-bench` runtime profiler | `profile --prove` / `profile --static` (static allocation/step/proof inspection) | Ship `al profile --prove` / `--static` + `@budget(max_heap_allocs: N)` contracts |
| **Agent & Human Codebase Introspection** | `al search`, `al resolve`, `al doc --verify`, `al lsp` | `map`, `show`, `guide`, `--self-profile` compiler-phase breakdown | Ship `al map --sig`, `al show --callers`, `al guide`, and `--self-profile` |
| **Manifest Capability Sandboxing** | Module-level `effects` + `al audit --boundaries` | Manifest `caps` & `ffi_symbols` allowlist | Add `al.toml` `[capabilities]` & `ffi_symbols` static enforcement |
| **Testing & PBT** | `suite`/`test`, `expect`/`require`/`expectTrap`, `al test --doc`, `al mutate` | Deterministic seeded property-based testing + counterexample shrinking | Ship deterministic seeded PBT + shrinking integrated with `al test` |

---

## 4. Phase 30 Adoption Plan

1. **P30-1 — Difference-Graph Relational Prover & Witness Replay:** Fast `O(V + E)` difference-constraint (`x - y <= c`) fast-path feeding RUP proof generation, plus one-command counterexample witness replay so failing `al verify` obligations emit runnable test regressions.
2. **P30-2 — `al profile --prove` / `--static` & `@budget` Contracts:** Compile-time static proof/cost/allocation profiler and `@budget(max_heap_allocs: 0)` / step-bound annotations verified alongside `effects no_alloc`.
3. **P30-3 — `-export_dynamic` Parallel Shard Revival & Content-Addressed Build Seal:** Fix the macOS `-dead_strip` symbol-stripping bug on `alPureShardWorker`, restoring parallel LLVM shard codegen and adding a top-level content-addressed build seal targeting `<5 ms` warm no-edit release builds.
4. **P30-4 — Agent & Developer Introspection (`al map`, `al show`, `al guide`, `--self-profile`):** Zero-indexing codebase outline (`al map --sig`), symbol & caller inspection (`al show --callers`), built-in concise language guide (`al guide`), and per-phase compiler latency profiling (`--self-profile`).
5. **P30-5 — Package Manifest Sandboxing (`al.toml` `[capabilities]` & `ffi_symbols`):** Enforce declared OS/IO/unsafe capability ceilings and explicit FFI symbol allowlists at `al check` / `al build` / `al audit --boundaries` time.
6. **P30-6 — Deterministic Seeded Property-Based Testing:** Built-in deterministic SplitMix64 PBT generators and counterexample shrinking in `std/testing/` + `al test`.
7. **P30-7 — Reproducible 8-Language Benchmark & Executable Docs:** Maintain `Benchmarks/cross_lang/bench.blood` in `run_cross_lang.py` (optional when `blood` is installed) and back every new Phase 30 feature with compiled, tested `docs/snippets/` examples checked by `al doc --sync-check` and `al doc --verify`.

---

## 5. Post-Phase 30 Live Results (`8de5b6c8`, J-041 — ALL `6/6` Blood-Parity Gates `GREEN-DONE`)

Verified live via `bash scripts/test_blood_parity_phase30.sh "$PWD/build/al" --strict` (**`8/8` mandatory PASS, `6/6` Blood-parity gates `GREEN-DONE / 0 RED-TODO`**):

| Metric | Pre-Phase 30 `al` | `blood v0.0.19` | Post-Phase 30 `al` (`8de5b6c8`) | Verified Impact |
| --- | ---: | ---: | ---: | --- |
| **JSON Structural Scan (`JSON`, 16 MiB escaped)** | 16.90 ms *(scalar)* | 15.65 ms | **4.28 ms** *(best `4.13 ms`, `3.8–4.0 GB/s`, `std/text/json_simd.al` `9af9f439`: NEON `tbl`+`movemask64`+`PMULL`+carry-add escape)* | **`3.66×` faster than Blood & `4.56×` faster than scalar** (`500/500` adversarial fuzz parity!) |
| **Time-Series Binary Search (`TS`, 2M queries)** | 108.40 ms | 106.64 ms | **96.58 ms** *(Phase 30: `98.84 ms`; Phase 31B `Benchmarks/verified_langs/` `a1d517a1`: **`96.58 ms` — `#1` of 8 languages!**; Octagon-proved `SharSearch` `0` traps in `P31-1`)* | **Beats Blood by `+10.4%` & `#1` of all 8 languages**; `queryTimestamps` **`3/3` loop-proved**, `19_bsearch_diff_graph.al` 7-insn branchless ARM64 loop (`0` bounds traps) |
| **192-file Self-Host `-O3` Build** | 11.8 s *(workers stripped)* | — | **1.55 s** (`workers=3/3`) | **`7.6×` faster** via `-export_dynamic` parallel revival (`alPureShardWorker`, `alPureFeWorker`, `alPureLlvmPreloadWorker`) |
| **101-File 1-Edit `-O3` Build (`verified_langs`)** | 270.6 ms | 152.9 ms | **52.8 ms** *(Phase 31B `a1d517a1`)* | **`2.90×` faster than Blood** — **`al` sweeps `9 / 9` dev-loop metrics vs. `blood v0.0.19`!** (`2.8 ms` vs `5.4 ms` warm seal, `4.6 ms` vs `159.4 ms` cold verify) |
| **Warm No-Edit Cache Seal** | 95.7 ms | 5.0 ms | **2.35 ms** *(Phase 30: `14 ms`; Phase 31A `0942546a` Pre-`dlopen` Merkle Seal: `2.35 ms` wall / `0.12 ms` internal, `7.26 ms` on 194-file self-host!)* | **`2.1×` faster than Blood (`40.7×` faster than Pre-Phase 30!)** + hashes `al.toml` for capability soundness |
| **Multi-File Verify Latency** | 108 ms | — | **46 ms** | **`2.35×` faster** |
| **DiffGraph Oracle (`std/formal/diff_graph.al`)** | — | Relational prover | **`41/41` Z3 5.3.1 PASS** | `18/18` SAT/UNSAT + `10/10` bounds + `3/3` signed overflow fail-closed + `10/10` forged Farkas rejected |
| **Agent, Profile, Caps & PBT Tooling (`B3–B6`)** | — | `profile`/`map`/`show`/`guide`/caps/PBT | **ALL `6/6` `GREEN-DONE`** | `al profile --prove/--static`, `al map --sig/--deps`, `al show --callers`, `al guide`, `--self-profile`, `al audit --caps al.toml` + `al pkg check`, `al test --seed N` + `std.testing.pbt` (`docs/snippets/phase30_blood_features.al`) |

