# Frontier bSOTA Performance Architecture: Unexplored 2×–16× Mechanisms Beyond Conventional Compilers

- **Date:** 2026-12-22
- **Study ID:** `30-frontier-performance-architecture-bsota`
- **Thesis:** Standard proof-carrying LLVM flags (`nuw`, `noalias`, bounds-check elision — Study [`29-*`](29-proof-carrying-optimizations-bsota-5pass.md)) close the final `3–10%` gap to `-O3` C/C++/Swift. Going **`2×–16×` faster than `-O3` C, C++, Rust, Go, Zig, and Swift** requires attacking **five deeper hardware & ABI bottlenecks** that conventional compilers cannot touch safely: **(1) Memory-Level Parallelism (MSHR saturation), (2) Data-Layout Compression (Invariant Niche-Tag Packing & Proof-Verified AoS→SoA), (3) Equivalence-Certified SIMD/PMULL Idiom Lifting, (4) Zero-Global Register `throws(E)` + Compact Exact-Size ABI + `preserve_most` Cold Outlining, and (5) Zero-Config In-Process ORC-LLJIT Auto-PGO + Escape-Proven Heap-to-Stack Elision**.
- **Companion Docs:** [`04-frontier-beyond-sota-architecture.md`](04-frontier-beyond-sota-architecture.md) · [`11-breakthrough-d-proof-gated-ub.md`](11-breakthrough-d-proof-gated-ub.md) · [`28-stdlib-scripting-bsota-5pass.md`](28-stdlib-scripting-bsota-5pass.md) · [`29-proof-carrying-optimizations-bsota-5pass.md`](29-proof-carrying-optimizations-bsota-5pass.md) · [`31-universal-binary-acceleration-bsota-5pass.md`](31-universal-binary-acceleration-bsota-5pass.md)
- **Shipped Pure-`al` Frontier Stdlib Primitives (`thread-13`, `3170c233` & `dc683150`, all `proven mod`, `0` lint, `0` verify errors):**
  - [`std/compiler/proof_opt.al`](../../std/compiler/proof_opt.al) (`ProofOpt.nicheSentinel`, PCO-1..8 certificate evaluators)
  - [`std/compiler/pco_lower.al`](../../std/compiler/pco_lower.al) (lowering bridge to `TpdeArm64`, `TpdeX86_64`, `WasmEmitter`, 4-way `reduceAddModQ`)
  - [`std/core/batch_lookup.al`](../../std/core/batch_lookup.al) (MSHR 8-way `lowerBoundBatch8`, `getBatch8`, `sumSoAInRange`)
  - [`std/core/eytzinger.al`](../../std/core/eytzinger.al) (non-recursive Eytzinger BFS layout + branchless `lowerBound` + 8-way `lowerBoundBatch8`)
  - [`std/core/niche_pack.al`](../../std/core/niche_pack.al) (4-byte invariant-niche `NichePackedU32`)
  - [`std/text/log_scan.al`](../../std/text/log_scan.al) (dual-verified `Simd16<u8>` vs scalar `LogScan` + zero-alloc `triageLines`)
  - [`examples/frontier_perf_demo.al`](../../examples/frontier_perf_demo.al) (end-to-end native AOT showcase, `16/16` examples PASS)

---

## 1. Live Apple M2 Pro Empirical Summary (All `parity=OK` vs. `-O3` Clang 23)

| Frontier Mechanism | Real-World Workload | Baseline (`clang -O3 -mcpu=native`) | Frontier Prototype | Measured Speedup | Why `al` Can Do This Safely |
| --- | --- | ---: | ---: | ---: | --- |
| **F1 — Scalar-to-NEON-Bitmask Synthesis** | HTTP Log Triage (`32 MiB`) | `19.69 ms` (`1.70 GB/s`) | **`1.19 ms` (`28.23 GB/s`)** | **`16.57×`** | `effects no_alloc` + `Span<u8>` + `Verifier+TargetEquiv` proves NEON 64B `vpaddq`+`ctz` bitmask identical to scalar loop |
| **F2 — Invariant Niche-Tag Packing (`16 B → 4 B`)** | `8.4M` `Optional<ModQ>` sum | `7.24 ms` (`16 B` tagged) | **`0.64 ms` (`4 B` niche)** | **`11.29×`** | `invariant { self.val < 3329 }` frees 20+ high bits -> sentinel `0xFFFF_FFFF` shrinks RAM `4×` AND unlocks 4-wide NEON auto-vectorization |
| **F3 — Automatic AoS → SoA Transposition** | `2.1M` `64 B` entities (3 hot fields) | `5.92 ms` (AoS) | **`0.82 ms` (SoA)** | **`7.21×`** | Value semantics + `linear` ownership (zero escaping `&entity.field` pointers!) makes compiler AoS→SoA transpose legally sound |
| **F4 — MSHR-Saturating 8-Way Batching** | Time-Series Binary Search (`2M` queries / `262k` keys) | `97.24 ms` (1-at-a-time) | **`28.33 ms` (8-way branchless)** | **`3.43×`** | Same sorted array (zero layout change!); issues 8 independent L2/L3 loads in flight to saturate Apple M2's 12+ L1D MSHRs |
| **F5 — ARM64 `PMULL` (`vmull_p64`) SIMD Scanner** | JSON Structural Scan (`16 MiB`) | `16.85 ms` (`1.00 GB/s`) | **`6.03 ms` (`2.78 GB/s`)** | **`2.79×`** | 1-cycle carryless multiply computes `in_string` across 64 bytes in parallel; scalar `scanJson` acts as the executable spec |
| **F6 — Protocol-Proven 4-Way Associative Reduction** | ML-KEM `addModQ` (`Q = 3329`) | `29.26 ms` (1-lane) | **`14.79 ms` (4-way)** | **`1.98×`** | `protocol_axioms.al` certifies `Associative` + `Identity(0)`, breaking loop-carried latency where C/Rust/LLVM cannot reassociate |
| **F7 — Register-Returned `throws(E)` ABI** | `40M` throwing calls (happy path) | `58.28 ms` (`@__al_err_flag` global) | **`47.38 ms` (`{ u64, u64 }` regs)** | **`1.23×`** | Eliminates global `@__al_err_flag` store/load (fixes multithreaded data race AND unlocks `memory(none)` purity!) |
| **F8 — Narrow-Domain Barrett Division** | `64 MiB` `[0, 80]` grid `x / 9, x % 9` | `13.26 ms` (`umulh`) | **`11.48 ms` (`(x*57)>>9`)** | **`1.16×`** | `RupIntervalCert` / `std/compiler/proof_opt.al` certifies exact magic `(57, 9)` on `[0, 80]` (`4→0` `wasm32 div_u`) |

---

## 2. Three Hidden Structural Bottlenecks Found in `al`'s Current Codegen (`compiler/`)

Inspecting emitted LLVM IR for `std/collections/dictionary.al` and `compiler/driver/al_pure_llvm.al` revealed **three high-impact architectural drags** that affect *every* real `al` application today:

### 2.1 `%al_obj = type [64 x i64]` (`512 Bytes`!) Universal Struct Representation
- Today, general user structs and `throws` error values lower through `%al_obj = type [64 x i64]` (`512 bytes`) in `compiler/emit/llvm_rt_hdr.al` and `compiler/emit/llvm_obj.al`.
- Even a 2-field `16-byte` struct (`Span`, `Pair`, `Point2D`, `ProcessExit`) can pay stack `alloca [64 x i64]` + `sret` + memcpy overhead instead of living in two ARM64 registers (`x0, x1`).
- **Fix (Tiered Exact-Size Struct ABI):** Emit exact LLVM struct types `{ i64 }`, `{ i64, i64 }`, `{ i64, i64, i64, i64 }` (register-passed up to `<= 32 B` under internal `fastcc`!) and reserve indirect `sret` pointers strictly for structs `> 32 B`.

### 2.2 Global `@__al_err_flag` / `@__al_err_val` for `throws(E)`
- Today, `compiler/emit/llvm_rt_hdr.al:94` lowers `throws(E)` via two module-global variables (`@__al_err_flag` and `@__al_err_val`).
- **Triple cost:** (1) **`1.23×` slower** on every throwing call (`58.28 ms -> 47.38 ms` measured above), (2) **destroys LLVM `memory(none)` / `readonly` purity** so throwing functions cannot be CSE'd or hoisted, and (3) **is a data race** when two `TaskGroup` threads call throwing functions concurrently!
- **Fix:** Return `{ T, i1, E }` (or `{ i64, i64 }` in `x0, x1` for common scalar + enum-tag `throws(E)`) directly in registers — zero globals, 100% thread-safe, `memory(none)`-compatible.

### 2.3 Cross-Shard Inlining Wall (`al build` Default Sharding vs. In-Process ThinLTO / `--whole-program`)
- By default, `al build` shards multi-file builds into 8 independent LLVM modules linked as separate `.o` files. Small `std/` helpers (`Array.subscript`, `Dictionary.get`, `JSONTape.tag`, `BenchClock.nowNanoseconds`) cannot inline across shard boundaries unless `--whole-program` is passed.
- **Fix:** At `-O3`, automatically enable `--whole-program` internalization (or `LLVMLinkModules2` in-process LTO for release builds), letting LLVM inline across `std/` boundaries and dead-strip unused stdlib code with zero subprocess forks.

---

## 3. Six Unexplored Frontier Optimization Axes (Deep Technical Design)

### Axis 1 — Memory-Level Parallelism (MLP): Compiler-Synthesized Group Batching (`F4`: `3.43×`)
- **The Wall:** Modern CPUs (Apple M2/M3/M4, Zen 5) have `8–12×` wider execution engines than DRAM/L3 latency (`~40–90 cycles`). One-at-a-time pointer chasing (`Dictionary.get`, `BTreeMap.get`, `lowerBound`, graph BFS) leaves **85% of the CPU idle** waiting on one cache miss at a time.
- **The Unexplored Idea (Coroutines-as-Batch-Iterators / AMAC — Asynchronous Memory Access Chaining):**
  - Because `al` has pure `effects no_alloc, no_recursion` lookup functions (`queryTimestamps`, `Dictionary.get`, `BTreeMap.get`), the compiler (or a `@batch(8)` stdlib combinator) can **interleave `K = 8` independent lookups in lockstep** — issuing 8 loads per step so all 8 L2/L3 misses overlap in Apple M2's MSHRs.
  - **Live M2 Pro proof:** `ts_batched8` ran **`3.43×` faster than `-O3` C** (`97.24 ms -> 28.33 ms`, **zero change to the sorted array layout**, 100% bit-exact!).
  - **Generalizes to:** `Dictionary.getBatch(keys)`, `BTreeMap.getBatch(keys)`, `HTTP/2` header table lookups, and `std/formal/cdcl.al` watched-literal probing!

### Axis 2 — Invariant-Driven Data Compression: Niche-Tag Packing (`F2`: `11.29×`) & Proof-Verified AoS→SoA (`F3`: `7.21×`)
- **Niche-Tag Packing from `invariant`:**
  - Rust only packs niches for `NonZero*`, `bool`, and `&T` (pointer non-null).
  - `al` has **arbitrary `invariant { ... }` clauses** on structs (`invariant { self.val < 3329 }`, `invariant { self.cell < 81 }`, `invariant { self.len <= 1_000_000 }`).
  - `al` can use `RupIntervalCert` to automatically discover **any unused bit pattern** (`0xFFFF_FFFF` for `val < 3329`, high bit for `len <= 2^62`) and pack `Optional<T>` and `enum` discriminants into **0 extra bytes** — cutting memory footprint `2×–4×` and unlocking NEON/AVX2 auto-vectorization (`11.29×` measured!).
- **Automatic AoS → SoA (`SoAArray<T>`):**
  - C/C++ cannot automatically transpose `std::vector<Entity>` because raw pointers `&vec[i].field` can escape and assume contiguous struct layout.
  - `al`'s value semantics + `local struct` escape rejection (`35e82758`) guarantee no interior field pointer escapes `SoAArray<T>`, allowing zero-syntax columnar storage (`7.21×` measured on 2M `64 B` entities!).

### Axis 3 — Equivalence-Certified SIMD & `PMULL` Idiom Lifting (`F1`: `16.57×`, `F5`: `2.79×`)
- Every byte-scanning loop (`findByte`, `scanLogs`, `scanJson`, UTF-8 validation, Base64, CSV/HTTP delimiter scan) spends 95% of cycles branching on 1 byte at a time.
- With `Simd16<u8>.movemask` + `vpaddq` 64-byte bitmasks (`16.57×` on `LOG`, `28.23 GB/s`) and ARM64 `vmull_p64` (`PMULL`) / x86-64 `PCLMULQDQ` carryless-multiply prefix-XOR (`2.79×` on `JSON`, `8–12 GB/s` for tape-only Stage-1!), `al` can ship **dual-implementation kernels** where the scalar loop is the specification and `Verifier+TargetEquiv` / differential property tests certify the NEON/AVX2/WASM128 kernel bit-exact!

### Axis 4 — Zero-Config In-Process ORC-LLJIT Auto-PGO + `preserve_most` Cold Outlining
- **Why nobody uses PGO in C/Rust:** Running a separate instrumented build -> collecting `.profraw` -> running `llvm-profdata merge` -> rebuilding is painful multi-step ceremony.
- **Why `al` can make PGO 1 flag (`al build -O3 --pgo`):** `al` ALREADY has in-process LLVM 23 ORC LLJIT AND built-in `test` / `al-bench` suites in the **same `.al` files**!
  1. Compile instrumented IR in-memory -> run `al test` / `al-bench` via ORC LLJIT (zero disk `.profraw` ceremony!) -> collect exact branch counts & hot call edges -> feed directly into LLVM 23 PGO + Basic Block Sections / hot-cold splitting (`5–20%` free speedup across branch-heavy compilers, parsers, and servers!).
- **`preserve_most` Calling Convention for Cold Paths:** Tagging cold error/trap/grow paths (`Array.grow`, `Dictionary.rehash`, `throw` builders) with LLVM's `preserve_most` calling convention on ARM64 keeps all hot-loop registers (`x0..x15`) live across the cold call — eliminating register spills in every hot loop!

### Axis 5 — Escape-Proven Heap-to-Stack Elision & Linear Region Arenas (`DefiniteInit` + `local struct`)
- Combining `local struct` escape proofs (`35e82758`) with `linear struct` single-owner lifetime proofs enables:
  1. **Automatic Heap-to-Stack Promotion:** Short-lived `Span(heap:)` / `Array(capacity: N)` that never escape the function lower to stack `alloca` (zero `malloc`/`free` syscalls, zero allocator lock contention!).
  2. **Proof-Verified Definite-Init (`calloc -> malloc`):** When dataflow proves every byte of `buf[0..n)` is written before read, safely skip `calloc`'s zero-fill pass (zero `MaybeUninit` footguns!).
  3. **O(1) Linear Arena Reset (`RegionArena`):** Bump-pointer allocation (`add x0, x1, #64` — 1 cycle!) with compile-time proof that no `local` slice outlives `arena.reset()`.

### Axis 6 — Proof-Guided Value Specialization & Compile-Time Partial Evaluation (`#param` / `spec`)
- When a hot loop calls a helper parameterized by `capacity` (power-of-two), `stride`, or an `enum` mode, proof-guided cloning specializes the loop body once outside the loop (e.g., turning `idx % cap` into `idx & (cap - 1)` when `requires (cap & (cap - 1)) == 0`, or specializing `sort` / `hash` / `codec` for concrete key widths with zero dynamic dispatch!).

---

## 4. Prioritized Frontier Execution Plan (Ranked by Impact / Effort)

| Rank | Frontier Deliverable | Owner Lane | Expected Speedup | Concrete Benchmark Target |
| --- | --- | --- | --- | --- |
| **1** | **Compact Exact-Size Struct ABI + Register `throws(E)`** (eliminate `512 B` `%al_obj` & global `@__al_err_flag`) | `compiler/emit/` (`main`) | **`1.23×` on `throws` + huge stack/register win across all `std/`** + fixes multithreaded `throws` race | `std/encoding/json/`, `std/collections/`, `al_tests/` |
| **2** | **Wire `std/compiler/proof_opt.al` (`a3ef80ba`) into `al_pure_capi_*.al`** (Wave 1–3 of Study `29-*`: bounds elision, `nuw`, `readonly`/`noalias`, `memory(argmem: read)`, Barrett div) | `compiler/driver/` (`main`) | **`al` beats `-O3` C on `Benchmarks/cross_lang/` (`TS` `-6.7%`, end-to-end `1.05×`)** | `Benchmarks/cross_lang/run_cross_lang.py` (`al-bench`) |
| **3** | **Default `-O3` Cross-Shard Inlining (`--whole-program`) + `preserve_most` Cold Grow/Trap Outlining** | `compiler/driver/` (`main`) | **`1.10×–1.40×` on multi-module apps** (`std/` helpers inline across modules, 0 hot spills) | `al-bench self`, `examples/`, compiler self-build |
| **4** | **MSHR 8-Way Batched Lookups (`std/collections/` & `Benchmarks/`) + NEON/PMULL Dual-Verified Scanners** | `std/` (`main`/`thread-13`) | **`3.43×` on binary search/lookups, `16.57×` on log triage, `2.79×–10×` on JSON scan** | `Benchmarks/cross_lang/`, `std/encoding/json/` |
| **5** | **Invariant Niche-Tag Packing (`16 B → 4 B`) + `SoAArray<T>` Columnar Container** | `compiler/sema/` + `std/collections/` | **`7.21×` on columnar entity scans, `11.29×` on `Optional<Bounded>` arrays** | `std/bench/`, ECS/telemetry/ML-KEM benchmarks |
| **6** | **Single-Command ORC-LLJIT Auto-PGO (`al build -O3 --pgo`) + Escape-Proven Stack Promotion** | `compiler/driver/` + `compiler/verify/` | **`1.05×–1.20×` across branch-heavy servers/compilers + `0` heap allocs on scoped buffers** | Self-hosted `build/al` compile speed & HTTP server |
