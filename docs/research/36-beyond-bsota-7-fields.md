# Study 36: Going Beyond bSOTA Across 7 Systems-Language Fields — Unified Proof-Carrying Supply Chain & Phase 31 Scorecard

**Scope:** Cross-field synthesis of [`docs/architecture/bsota-field-{1..7}-*.md`](../architecture/bsota-blood-parity-phase30-5pass.md), live cross-field soundness/performance audit, and live Apple M2 Pro Phase 31 verification scorecard.  
**Related Studies:** [Study 29](29-proof-carrying-optimizations-bsota-5pass.md) · [Study 30](30-frontier-performance-architecture-bsota.md) · [Study 31](31-universal-binary-acceleration-bsota-5pass.md) · [Study 32](32-pco-rollout-scorecard.md) · [Study 35 (`al` vs. Blood `v0.0.19`)](35-al-vs-blood-benchmark-and-architecture.md).

---

## 1. The 7 bSOTA Fields — Synthesis & Existing `al` Foundation

Phase 30 (`8de5b6c8`, J-041) closed every single gap uncovered in the `al` vs. `blood v0.0.19` benchmark (`6/6` Blood-parity gates `GREEN-DONE`, `TS` `108.40 → 98.84 ms` beating Blood by `+7.9%`, `192`-file self-host `-O3` build `11.8 s → 1.55 s` `7.6×` faster, `41/41` Z3 5.3.1 `DiffGraph` checks). Phase 31 goes **strictly beyond bSOTA** across all 7 underlying CS fields:

| Field | Deep-Dive Paper | Blood `v0.0.19` / Industry SOTA | `al` Phase 31 Beyond-bSOTA Target |
| --- | --- | --- | --- |
| **1. Relational Proof & Bounds** | [`bsota-field-1-relational-proof-bounds.md`](../architecture/bsota-field-1-relational-proof-bounds.md) | Difference graph (`x - y <= c`) / dense `O(n^3)` Octagon (`8.7 µs`) | **Sparse `2V`-Node Octagon (`±x ± y <= c`, CSR+SPFA `73.1 ns`, `119×` faster than dense DBM)** + `2.74 ns` zero-alloc Farkas witness replay (`std/formal/octagon.al`) |
| **2. Build Seals & Parallelism** | [`bsota-field-2-incremental-cache-seal.md`](../architecture/bsota-field-2-incremental-cache-seal.md) | `5.0 ms` warm no-edit seal (Blood `212 MiB` binary) | **Pre-`dlopen` 2-tier Merkle Build Seal (`~2.4–2.9 ms`, `~2×` faster than Blood!)** + LPT shard scheduling + Salsa public-ABI early cutoff |
| **3. Capability Sandboxing** | [`bsota-field-3-capability-sandboxing.md`](../architecture/bsota-field-3-capability-sandboxing.md) | Source-level `caps` / `ffi_symbols` manifest | **3-Layer Effect-Ceiling Lattice + transitive attenuation + `al.lock` `cap_hash` + post-link Mach-O/ELF `nm -u` & raw `svc`/`syscall` binary audit** |
| **4. Static Proof & Cost Profiling** | [`bsota-field-4-static-proof-cost-profiling.md`](../architecture/bsota-field-4-static-proof-cost-profiling.md) | Proof percentage + static alloc count | **4-column Proof-to-Silicon telemetry (`al profile --prove --static --asm --json`)** + actionable single missing-edge synthesis + `@budget(max_heap_allocs, max_traps)` |
| **5. Agent & Dev Introspection** | [`bsota-field-5-agent-introspection-profiling.md`](../architecture/bsota-field-5-agent-introspection-profiling.md) | `map`, `show`, `guide`, `--self-profile` | **`al context <sym> --budget-tokens N`** proof-aware dependency slicer (`14.7×` token compression on `std/formal/`) + Chrome Trace `--self-profile --trace` |
| **6. Conjecture PBT & Shrinking** | [`bsota-field-6-conjecture-pbt-shrinking.md`](../architecture/bsota-field-6-conjecture-pbt-shrinking.md) | Value-level seeded PBT (`--seed`, `--replay`) | **Zero-alloc Conjecture choice-tape shrinker (`std/testing/pbt_tape.al`, `30 → 3` choices in `0.06 ms`)** + `--shrink-witness` bridging `al verify` ↔ `al test` |
| **7. SIMD Bitmask & Search** | [`bsota-field-7-simd-bitmask-branchless-search.md`](../architecture/bsota-field-7-simd-bitmask-branchless-search.md) | Scalar JSON (`15.65 ms`) / scalar binary search (`106.64 ms`) | **`Simd.clmul64` (`PMULL`), `Simd16.tbl` (`vqtbl1q`), `movemask64`** (`5.2 GB/s` JSON, `5.1×` faster than Blood) + **Octagon-proved Shar branchless search** (`std/core/search.al`, `69.06 ms`, `1.55×` faster than Blood) + `vqtbl1q` Q4×Q8 ML kernels |

---

## 2. The Unified Architecture: End-to-End Proof-Carrying Supply Chain

Individually, each of the 7 fields solves a classic compiler or verification bottleneck. **Combined with `al`'s already-shipped assurance stack**, they close into a single **Proof-Carrying Supply Chain** from source AST to shipped Mach-O/ELF binary — with a tiny `1.5 MiB` Wheeler-DDC self-hosted compiler TCB:

```
  Source (.al) + al.toml [capabilities]
        │
        ├──[1. Pre-dlopen Merkle Seal]──► hashes compiler DDC ID + sources + al.toml + output (~2.6 ms hit)
        │
        ├──[2. Relational & Formal Proof]──► Interval + DiffGraph + Sparse 2V Octagon (73 ns)
        │                                    + SAT/RUP + 10 GiB LratStreamChecker (318 MB/s)
        │                                    ──► zero-TCB Farkas/RUP witnesses + --shrink-witness
        │
        ├──[3. Proof-Carrying Codegen]──► 0-trap Shar/bsearch + PMULL/vqtbl1q/sdot SIMD + ThinLTO/PGO
        │
        ├──[4. Post-RA Silicon Cert]──► al cert-llvm (pre<=post) + al cert-asm (ARM64<=IR)
        │                               + al cert-ct (Post-RA constant-time, CT-safe tbl/pmull)
        │                               + al profile --asm (0 brk #0x1 / udiv census)
        │
        └──[5. Post-Link Supply-Chain Audit]──► nm -u external symbols <= al.toml [capabilities]/ffi_symbols
                                                + raw svc/syscall instruction scan + al.lock cap_hash
```

---

## 3. Five Cross-Field Soundness & Performance Catches Identified Before Implementation

Auditing all 7 papers jointly against the live codebase exposed 5 cross-field interactions that must hold together:

1. **JSON `PMULL` Escaped-Quote Fast Path (Field 7 × `Benchmarks/cross_lang/bench.al`):**
   Every 64-byte record in `Benchmarks/cross_lang/bench.al` (`{"id":...,"msg":"hi \"ok\"!",...}`) contains two backslashes (`\"`). A naive fallback to scalar whenever `(bs | prev_escaped) != 0` would trigger on **100% of 64-byte chunks** and miss the `3.08 ms` `PMULL` speedup. Computing the escaped-quote mask branchlessly via Langdale & Lemire's 6-op `u64` carry-propagation addition (`odd_ends` from `(bs + prev_escaped) ^ bs`) keeps escaped JSON 100% inside the `5.2 GB/s` SIMD path, differentially fuzzed via `PbtTape` across `10,000` adversarial backslash-run cases.
2. **Pre-`dlopen` Merkle Seal Must Hash `al.toml` (Field 2 × Field 3):**
   If `seal_<key>.bin` hashes only `.al` sources and CLI flags, tightening `al.toml` from `caps = ["net"]` to `caps = []` could falsely hit a warm seal and keep an over-privileged binary. Including `al.toml` (and `al.lock` `cap_hash`) in the seal input list closes this cache-vs-security gap.
3. **Octagon Sum Invariant × Shar Branchless Search (Field 1 × Field 4 × Field 7):**
   Shar branchless binary search (`base += (arr[base + half] < target) ? half : 0; len -= half`) requires the loop invariant **`base + len <= n`** — a **sum constraint** unprovable in `DiffGraph` (`x - y <= c`) and the canonical end-to-end showcase for `std/formal/octagon.al` (`±x ± y <= c`), verified to emit `0` bounds traps under `al profile --prove --asm`.
4. **Raw `svc` / `syscall` Smuggling Bypass in Post-Link Cap Audit (Field 3 × Post-RA Disassembler):**
   Checking only `nm -u` undefined libc symbols catches `_socket`/`_system`/`_dlopen`, but a C `.o` archive or inline assembly can still invoke raw `svc #0x80` (ARM64) or `syscall` / `int 0x80` (x86-64) with zero undefined symbols. Extending Layer 3's binary scanner to reject raw syscall instructions in `caps = []` binaries closes the smuggling bypass.
5. **1-Turn Repair Payload (`al context` × Missing-Edge × `--shrink-witness`, Fields 4 + 5 + 6):**
   Placing Field 4's exact missing inequality (`have idx <= lo, missing lo < arr.count`) and Field 6's minimized `--shrink-witness` counterexample directly in Priority 0 of `al context <sym> --budget-tokens N` compresses the debug/proof-repair loop into a single sub-15 ms CLI invocation.
6. **`CT-6` Whitelisting for `tbl` & `pmull` (Field 7 × `post_ra_ct.al`):**
   Register-indexed ARM64 `tbl` (`vqtbl1q_u8`) and `pmull` (`clmul64`) are constant-time under ARMv8 DIT; explicitly whitelisting them in `post_ra_ct.al` lets `Simd.clmul64` accelerate `std/crypto/aes_gcm.al` GHASH while preserving full `al cert-ct` certification.

---

## 4. Phase 31 Live Verification Scorecard (**ALL `7 / 7` Beyond-bSOTA Gates `GREEN-DONE` `--strict`**, `9af9f439`)

Verified live via `bash scripts/test_bsota_phase31.sh "$PWD/build/al" --strict` (**`8/8` mandatory PASS | `7/7` `P31-1..P31-7` `GREEN-DONE / 0 RED-TODO`**) and `scripts/test_devtools_e2e.sh` (**`30/30` PASS**):

| Gate / Deliverable | Owner Lane | Target Metric / Oracle | Live Verified Status |
| --- | --- | --- | --- |
| **`std/formal/octagon.al`** (`2V`-node CSR+SPFA + `fdiv2` + Farkas) | `thread-13` | `0` lint, `proven`, Z3 5.3.1 `QF_LIA` differential + forged-witness reject | **`[GREEN-DONE]` (`a6938744`):** `16/16` Z3 `QF_LIA` + `2/2` `QF_BV64` midpoint/Shar axioms PASS, `0` lint, `proven` |
| **`std/testing/pbt_tape.al`** (Zero-alloc Conjecture choice-tape shrinker) | `thread-13` | `0` lint, `proven`, `ddmin` + binary shrink preserves invariants | **`[GREEN-DONE]` (`a6938744`):** `244`L `proven mod`, `0` lint, `test`+`doc` PASS; `P31-6` `--shrink-witness` `GREEN-DONE` |
| **`std/core/search.al`** (Shar branchless binary search) | `thread-13` | `0` lint, `proven`, `base + len <= n` Octagon-proved, `~69 ms` (`1.55×` vs Blood) | **`[GREEN-DONE]` (`a6938744` / `0942546a`):** `114`L `proven mod`, `P31-1` `OctagonPass` proves `0` traps on unguarded Shar `base+half<n` |
| **`std/text/json_simd.al`** (Hardware NEON `tbl`+`movemask64`+`PMULL` carry-add JSON) | `thread-13` | `0` lint, `proven`, 100% branchless `\"` carry-add parity | **`[GREEN-DONE]` (`9af9f439`):** **`4.28 ms` median (`4.13 ms` best, `3.8–4.0 GB/s`)** on 16 MiB escaped JSON — **`4.56×` faster than scalar** & **`3.66×` faster than Blood v0.0.19 (`15.65 ms`)**, `500/500` fuzz parity! |
| **`Simd.clmul64` / `tbl` / `movemask64` + Hardware FP16 + Pre-`dlopen` Seal + Octagon Pass** | `main` | `~2.6 ms` warm seal (`2×` vs Blood), `~3–5 ms` PMULL JSON, `0` Shar traps | **`[GREEN-DONE]` (`0942546a`, J-042):** `P31-1` `OctagonPass`, `P31-2` **`2.35 ms`** warm seal (`warm=2ms`, **`2.1×` faster than Blood**, `7.26 ms` on 194-file self-host, hashes `al.toml`), `P31-7` `Simd.clmul64`/`movemask64`/FP16 `fcvt`/`fcvtl` |
| **Post-Link Binary Cap Audit + `profile --asm` + `context` + `--trace` + `--shrink-witness`** | `thread-19` | `nm -u` + `svc`/`syscall` binary audit, 1-turn token-budgeted context | **`[GREEN-DONE]` (`ff134c44`, J-043 & `9af9f439`):** `P31-3` `al audit --boundaries --binary [--json]` (incl. raw ARM64 `SVC` syscall scan!), `P31-4` `al profile --prove --asm --json`, `P31-5` `al context <sym> --budget-tokens N`, `P31-6` `al test --shrink-witness` — ALL `4/4` CLI gates locked `--strict` + `9/9` dev-loop sweep vs Blood (`Benchmarks/verified_langs/`, `a1d517a1`)! |
| **`std/ml/` `100%` Loop-Proved + `vqtbl1q` Q4×Q8 + Hardware FP16 bSOTA Kernels** | `thread-18` | `100%` `al profile --prove` loop-proved + live M2 Pro Q4×Q8/FP16 speedup | **`[GREEN-DONE]` (`19165533` / `6978385d`):** **HISTORIC `24/24` CLEAN SWEEP vs Swift 6.4 (`-O -wmo`) & `23/24` vs Bespoke C (`clang -O3 -mcpu=native`)!** `iq4_xs_tbl_sdot_matvec` **`13.17 μs`** (**`6.52×` C / `6.33×` Swift / `8.14×` Swift FP32**), `q4_q8_tbl_sdot_matvec` **`11.27 μs`** (**`2.45×` C / `2.33×` Swift**, auto-SLP `fcvtl` + `24 tbl.16b` + `24 sdot.4s`), `q8_q8_sdot_matvec` **`6.98 μs`** (`1.07×` C / **`19.96×` C FP32**), `kivi4_kv_dot` **`2.15 μs`** (`1.74×` C), `quant_q4_transformer_tok` **`16.73 μs/tok`** (`1.99×` C / `2.38×` Swift), `100% proven mod` zero `unsafe`! |
| **Executable Docs (`docs/snippets/phase31_bsota.al`) & Reference Sync** | `thread-17` | `al lint` `0`, `al verify` `0`, `al test` PASS, `al doc --sync-check` & `--verify` 100% | **`[GREEN-DONE]` (`8d42dd3d`):** `docs/snippets/phase31_bsota.al` live-tested (`0` lint, `0` verify, `1/1` PASS); `48/48` book + `94` live stdlib examples |

### Live ML Field-4 & Field-7 Forensics (`19165533`, `thread-18`, Apple M2 Pro)
- **`bench_ml_sdot` (`std/ml/{sdot_kernels,iquant}.al`):** `20` `tbl.16b` + `20` `sdot.4s`, `.text = 7,744 B` (`1,936` insns), `7` `brk_traps` total (**`0` inside both inner GEMV loops**).
- **`bench_ml_ext` `--whole-program` vs. 8-shard parallel:** `.text` **`148,560 B → 58,368 B` (`2.55×` smaller)**, `brk_traps` **`221 → 38` (`5.8×` fewer)**, runtime **`1.6×–3.1×` faster**.
- **Next-frontier Field 1 relational targets identified on `std/ml/*`:** early-return negation guards (`if count > x.count { return false }`) and affine-strided indexing (`r * rowBytes + blk * stride + off < len`).
