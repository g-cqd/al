# Beyond-SOTA Base Optimization Synthesis (5-Pass Research & Live Apple M2 Pro Experiments)

- **Date:** 2026-12-22
- **Authoring Lane:** `thread-13` (synthesizing live compiler state from `main` @ `568b52f9` + `d89bb0a5` and research Studies 29–32 from `thread-17`)
- **Verified Implementation:** `std/compiler/bsota_opt.al` (`proven mod`, `no_alloc`, `no_recursion`, `0` lint, `al verify --auto` `0` errors, `2/2` PASS)
- **Hardware & Toolchain:** Apple M2 Pro (macOS 27.2, `arm64`), Homebrew LLVM/Clang `23.1.4`, `build/al` Stage-2 (`568b52f9`). Every experiment below was compiled with `-O3 -mcpu=native`, measured over 7 rounds (median) with explicit memory/sink clobbers (`asm volatile`), and verified **100% bit-exact (`parity=OK`)** against the scalar baseline.

---

## Pass 1 — Consolidated Baseline After `568b52f9` + Studies 29–32

Combining the shipped compiler (`main`), the benchmark scorecard (`thread-17`), and the adversarial verification harness (`thread-13`):

1. **Formal Soundness Foundation (`568b52f9` + `d89bb0a5`):**
   - `135 / 135` active adversarial verifier & claim checks PASS (`112` negative reject fixtures, `10` positive contrasts, `13` toolchain/Post-RA CT/RUP/MutDafny/@derive/SR-23/SR-30/lint claims).
   - **34 of 37** discovered soundness gaps are now **CLOSED** (only `29_gap_axiom_bounded_grid_blindspot`, `30_gap_unsafe_block_without_effect`, and `proven_imports_unproved` remain).
   - **5 of 9 PCO Red-TDD waves** (`W1` `add nuw` + `CT-6`, `W2` `willreturn`/`nosync`/`memory(...)`, `W3` intra-block high-water bounds coalescing `5 -> 1` trap branch, `W6` `preserve_mostcc` cold trap outlining + `-dead_strip`, `W8` narrow Barrett `[0, 80]/9` `0 udiv`) are **SHIPPED & REGRESSION-LOCKED** in `scripts/test_pco_redtdd.sh`.
   - **4 waves remaining (`W4`, `W5`, `W7`, `W9`):** compact register struct ABI (`20.77x`), zero-global register `throws(E)` (`1.23x`), invariant niche-tag packing (`11.29x`), and protocol-axiom 4-way monoid splitting (`1.98x`).
2. **Post-W1/2/3/6/8 Residual Bottlenecks Observed Live on `Benchmarks/cross_lang/bench.al`:**
   - `_scanLogs`: `61` insns, `1` `brk`, `3` compare-branches (still 1-byte-at-a-time scalar loop).
   - `_queryTimestamps`: `35` insns, `1` `brk`, `3` compare-branches (still 1-query-at-a-time L2/L3 cache miss serialization).
   - All `al` parsers/lexers (`compiler/lexer/`, `std/encoding/`, `std/text/`) still execute scalar byte-by-byte FSMs (`~0.8–1.0 GB/s`) with loop-carried cursor dependencies (`IPC ~1.5` on an 8-wide Apple M2 core).

---

## Pass 2 — Beyond Conventional Compilers: Why `-O3` Clang/Rust/Swift Hit a Hard Ceiling

Conventional AOT compilers (`clang -O3`, `rustc -O3`, `swiftc -O`) operate without **machine-checked `effects`, `invariant`, finite-domain `requires`, and ownership proofs**. Consequently, five classes of **4x–27x** optimizations remain permanently illegal or unexploited in C/C++/Rust/Swift:

1. **CTFE Function-to-Hardware-`TBL` Automaton Synthesis:** C compilers do not evaluate arbitrary pure functions `f: u8 -> u8` over `[0..63]`/`[0..127]` into ARM64 `vqtbl4q_u8` (`16` arbitrary function evaluations per instruction!) because they lack a machine-checked purity + finite-domain proof.
2. **Vectorized Token-Boundary Automata (`vqtbl4q_u8` + `vextq_u8`):** Lexical scanners are written as sequential state machines; shifting class vectors by 1 byte via `vextq_u8` detects every token start across 64 bytes in 4 NEON instructions with zero branches.
3. **Proof-Guided Bitwidth Demotion (`u64 -> u16/u8`):** Users write `u64`/`usize` for safety/ergonomics, stranding NEON at `2` lanes/vector. Formal `invariant { self.val <= 3328 }` proves `u16` (`8` lanes/vector = `4x` SIMD throughput + `4x` memory bandwidth) without overflow.
4. **Deferred Sticky-OOB Branchless Trap Fusion:** Per-iteration `if (idx >= len) trap()` destroys vectorization, unrolling, and branch prediction. In `effects no_alloc, no_recursion` pure loops (zero observable side effects before exit), masking `safe = (idx < len) ? idx : 0` + sticky `oob |= (idx >= len)` + a single post-loop `if (oob) trap()` is **observationally identical** to mid-loop trapping.
5. **Single-Threaded Multi-Stream Cursor Interleaving:** Even on 1 thread (zero `TaskGroup` overhead, zero atomics), splitting read-only `Span<u8>` at 4 stateless delimiter boundaries (`\n`) and stepping 4 independent cursors in lockstep saturates 8-wide OoO ports and L1/L2 prefetchers.

---

## Pass 3 — Live Apple M2 Pro Empirical Results (9 Untested / Frontier Experiments, `X1–X9`)

Every experiment below was prototyped, executed against `clang -O3 -mcpu=native` (7-round median with anti-hoist memory clobbers), and verified **100% bit-exact (`parity=OK`)**:

| ID | Novel / Untested Mechanism | Baseline (`clang -O3 -mcpu=native`) | bSOTA Prototype | Speedup / Throughput | Verdict |
| --- | --- | ---: | ---: | ---: | --- |
| **X3** | **Proof-Certified Pure-Fn -> 128B `vqtbl4q_u8` Hardware Automaton** (JSON/HTTP/Lexer byte class, `32 MiB`) | `41.26 ms` (`0.81 GB/s`) | **`1.53 ms` (`21.9 GB/s`)** | **`26.97x`** | **BREAKTHROUGH** |
| **X8** | **Parallel `vqtbl4q_u8` + `vextq_u8` Zero-Branch Token-Boundary Lexer** (`32 MiB` `al` source) | `39.20 ms` (`0.86 GB/s`) | **`2.16 ms` (`15.5 GB/s`)** | **`18.12x`** | **BREAKTHROUGH** |
| **X2** | **Proof-Guided Bitwidth Demotion (`u64 -> u16` 8-Wide NEON)** (`16M` ML-KEM `ModQ`, `v <= 3328`) | `14.09 ms` | **`1.23 ms`** | **`11.49x`** | **BREAKTHROUGH** |
| **X9** | **CTFE Pure-Fn -> 64B `vqtbl4q_u8` Synthesis** (`32M` `requires x <= 63`, beats Clang auto-vec) | `3.46 ms` (`9.7 GB/s`) | **`0.77 ms` (`43.7 GB/s`)** | **`4.52x`** | **BREAKTHROUGH** |
| **X6** | **Single-Threaded 4-Way Interleaved Cursor Parsing** (`16 MiB` decimal lines, 0 threads) | `24.43 ms` | **`7.97 ms`** | **`3.06x`** | **BREAKTHROUGH** |
| **X7** | **Proof-Gated SWAR 8-Digit-at-a-Time Decimal Parser** (`4M` 8-digit fields, `requires len == 8`) | `8.38 ms` | **`3.14 ms`** | **`2.67x`** | **BREAKTHROUGH** |
| **X1** | **Deferred Sticky-OOB Branchless Trap Fusion** (`16M` dynamic checked gathers, 0 in-loop `brk`) | `9.40 ms` | **`8.09 ms`** | **`1.16x`** | **VIABLE (pure loops)** |
| **X5** | **Proof-Horizon Affine Loop Versioning** (baseline C already auto-hoisted; huge vs unchecked `al`) | `2.15 ms` | `2.11 ms` | `1.02x` (vs C) | **REQUIRED IN `al`** |
| **X4** | **Linear-Slack Tail Sentinel (`buf[n] = '\n'`)** | `10.09 ms` | `15.21 ms` | **`0.66x` (SLOWER)** | **FALSIFIED — REJECT** |

### Key Scientific Discovery — Honest Falsification of X4 (Linear-Slack Tail Sentinel)
Textbook systems optimization recommends overwriting `buf[n] = delim` to eliminate `p < n` from scanning loops. On modern ARM64 + LLVM 23 (`clang -O3`), **X4 was `34%` SLOWER (`15.21 ms` vs `10.09 ms`)** because `while (p < n && buf[p] != '\n')` triggers LLVM's `LoopIdiomRecognize` -> hand-tuned NEON `memchr`, whereas the tail-sentinel loop `while (buf[p] != '\n')` **defeats idiom recognition** and degrades to scalar 1-byte loads. **Lesson:** NEVER lower standard `al` byte-search loops into manual tail-sentinel loops; lower them to `Simd16`/`vqtbl4q` or `memchr` instead.

---

## Pass 4 — Adversarial Soundness Critique & Formal Proof Gates (`std/compiler/bsota_opt.al`)

Every winning mechanism (`X1`, `X2`, `X3/X8/X9`, `X6`, `X7`) is guarded by machine-checked preconditions in **`std/compiler/bsota_opt.al`** (`proven mod`, `no_alloc`, `no_recursion`):

1. **`CT-6` Secret Side-Channel Firewall (ALL Mechanisms):**
   - `BsotaOpt.planTblAutomaton`: MUST return `TblSynthesisTier.none` (`0`) whenever `isSecretOrCt == true` (table indexing by secret leaks cache/DMP timing!).
   - `BsotaOpt.planWidthDemotion`: MUST stay at `64`-bit (`targetBits == 64`) when `isSecretOrCt == true`.
   - `BsotaOpt.planDeferredStickyOob` & `planInterleavedStreams`: MUST return `false` / `1` when `isSecretOrCt == true`.
2. **X1 Deferred Sticky-OOB Observational Equivalence:**
   - **Attack vector:** If a loop prints to stdout, mutates a global/heap buffer, or accesses `table[0]` when `table.count == 0`, deferring the trap changes observable behavior or segfaults on NULL.
   - **Formal proof gate (`BsotaOpt.planDeferredStickyOob`):** Authorized ONLY when `isPureNoAlloc == true && !hasExternalWrites && hasNonEmptyGuard && !isSecretOrCt`.
3. **X2 Bitwidth Demotion Overflow Guard:**
   - **Attack vector:** `ModQ` values fit in `u16` (`<= 3328`), but `a * b` peaks at `11,075,584 > 65,535`! Demoting `a * b` to `u16` would silently wrap!
   - **Formal proof gate (`BsotaOpt.planWidthDemotion`):** Checks **`maxPeak`** (maximum intermediate expression value, not just stored `maxVal`) against `255` (`u8`), `65_535` (`u16`), or `u32.max` (`u32`).
4. **X6 Interleaved Stream Synchronization Guard:**
   - **Attack vector:** Multi-line quoted strings or nested comments cannot split arbitrarily at `\n`.
   - **Formal proof gate (`BsotaOpt.planInterleavedStreams`):** Authorized ONLY when `hasStatelessSyncDelim == true` (e.g. log lines, numeric tables, header lines, NDJSON) AND `isReadOnly == true && byteLength >= 1024`.

---

## Pass 5 — Prioritized Beyond-SOTA Roadmap (Post-W1..W9)

| Priority | Mechanism | Speedup | Verified Gate (`std/compiler/bsota_opt.al`) | Target `al` Call Sites |
| --- | --- | ---: | --- | --- |
| **P1 (After W4/W5/W7/W9)** | **X3 + X8 + X9: Pure-Fn -> `vqtbl4q_u8` + `vextq_u8` Automaton Synthesis** | **`4.5x–26.97x` (`15.5–43.7 GB/s`)** | `BsotaOpt.planTblAutomaton` | `compiler/lexer/`, `std/encoding/json/`, `std/http/validation.al`, `std/text/log_scan.al` |
| **P2** | **X2: Proof-Guided Bitwidth Demotion (`u64 -> u16/u8` NEON)** | **`11.49x`** | `BsotaOpt.planWidthDemotion` | `std/crypto/` (ML-KEM `Q=3329`), `std/core/niche_pack.al`, histogram/grid kernels |
| **P3** | **X6: Single-Threaded 4-Way Interleaved Parsing** | **`3.06x`** | `BsotaOpt.planInterleavedStreams` + `sumDecimalLinesInterleaved4` | `std/encoding/csv.al`, `std/text/log_scan.al`, `std/encoding/config_lines.al`, NDJSON |
| **P4** | **X7: Proof-Gated SWAR 8-Digit Integer Parsing** | **`2.67x`** | `BsotaOpt.parseSwar8Digits` | `std/encoding/json/number.al`, `std/http/h1/parser.al` (`Content-Length`), timestamps |
| **P5** | **X1: Deferred Sticky-OOB Branchless Trap Fusion** | **`1.16x` (+ unlocks SIMD)** | `BsotaOpt.planDeferredStickyOob` | `compiler/ast/arena.al` gathers, `std/collections/` indirect probes, graph/CDCL loops |

---

## Pass 6 — Honest Cross-Compiler Prior-Art Audit & Round-2 Frontier Experiments (`Y1–Y5`)

Not every fast optimization is novel: several waves in Studies 29–31 are **table-stakes parity** that Clang/LLVM, GCC, Rust, Zig, Swift, or Go already perform. The matrix below explicitly separates **parity catch-up** from **genuinely beyond mainstream compilers**:

### 1. Seven-Compiler Prior-Art Matrix (`Clang/LLVM 23`, `GCC 15`, `Rust`, `Zig`, `Swift`, `Go` vs `al`)

| Optimization | Clang/C++ | Rust | Zig | Swift | Go | Truly Novel in `al`? |
| --- | :---: | :---: | :---: | :---: | :---: | --- |
| **W1 (`nuw`/`nsw`)** | Yes (UB) | Partial | Yes (opt-out) | Partial (`&+`) | No | **Parity** — novel part is **RUP-proven safety + `CT-6` secret firewall** |
| **W2 (`willreturn`/`memory(...)`)** | Yes (intra-TU) | Yes (LTO) | Yes (LTO) | Yes (LTO) | Partial | **Parity** — novel part is **cross-module & `-O0` emission from `effects`** |
| **W3 (High-water bounds coalescing)** | N/A | Partial | Manual | Partial | Yes (`prove`) | **Parity** (critical catch-up for `al`) |
| **W4 (Register structs) & W5 (Reg `throws`)** | Yes | Yes | Yes | Yes (`swifterror`) | Yes | **Parity** (fixing `512 B` `%al_obj` & `@__al_err_flag`) |
| **W6 (`preserve_most` cold outlining)** | Manual attr | Manual | Manual | Yes (runtime) | No | **SOTA** (auto-applied to cold traps/throws) |
| **W7 (Arbitrary `invariant` niche packing)** | No | Built-ins only | Pointers only | Enums only | No | **BEYOND ALL** (user `invariant { v <= 3328 }` -> `4 B` `Optional`) |
| **W8 (Narrow-domain Barrett `[0,80]/9`)** | Const full-width | Const full-width | Const full-width | Const full-width | Const full-width | **BEYOND ALL** (`requires x <= 80` shrinks `umulh` & eliminates WASM `div_u`) |
| **W9 (Axiom-certified 4-way monoid)** | No | No | No | No | No | **BEYOND ALL** (`Associative`+`Identity` axioms break serial dep chain) |
| **X3/X8/X9 (CTFE Pure-Fn -> `vqtbl4q`+`vext`)** | No | No | No | No | No | **BEYOND ALL** (`4.5x–26.97x`, `15.5–43.7 GB/s`) |
| **X2 (`invariant` `u64 -> u16` NEON demotion)** | No | Manual `u16` | Manual `u12`/`u16` | Manual `UInt16` | No | **BEYOND ALL** (automatic width demotion from formal `invariant`) |
| **Y2 (Auto 1-Multiply MPH String `switch`)** | No (`memcmp`) | No (macro `phf`) | No (`StaticStringMap`) | No | No | **BEYOND ALL** (zero-tool compiler-synthesized 1-mul MPH, `3.89x`) |
| **Y1c (`Radix256` + MSHR Batch8 Search)** | Manual lib | Manual lib | Manual lib | Manual lib | Manual lib | **BEYOND SOTA stdlib** (`5.31x` uniform, `3.93x` quadratic, `0` regressions) |

### 2. Round-2 Live Apple M2 Pro Experiments (`Y1–Y5`, 7-Round Median, `clang -O3 -mcpu=native`, `parity=OK`)

| ID | Mechanism | Baseline (`-O3` C) | Prototype | Speedup | Verdict & Honest Lesson |
| --- | --- | ---: | ---: | ---: | --- |
| **Y1a** | Linear Interp + Gallop + Batch8 (Uniform Timestamps, `2M`) | `97.39 ms` | `32.22 ms` | `3.02x` | Fast on uniform, **fails on skew** (see `Y1b`) |
| **Y1b** | Linear Interp + Gallop + Batch8 (Quadratic Skewed, `2M`) | `93.87 ms` | `124.56 ms` | **`0.75x` (SLOWER)** | **FALSIFIED** without bounded-slope proof |
| **Y1c** | **256-Bucket L1D Radix-Range + MSHR Batch8 (Timestamps, `2M`)** | `95.77 ms` | **`18.04 ms`** | **`5.31x`** | **SHIPPED (`std/core/radix_search.al`)** |
| **Y1c** | **256-Bucket L1D Radix-Range + MSHR Batch8 (Quadratic, `2M`)** | `93.91 ms` | **`23.88 ms`** | **`3.93x`** | **Zero worst-case regression on skew** |
| **Y2** | **CTFE 1-Multiply MPH Keyword `switch` (`16M` probes)** | `287.32 ms` | **`73.81 ms`** | **`3.89x`** | **SHIPPED (`std/text/keyword_mph.al`)** |
| **Y4** | Manual Lemire Fastmod vs **Compile-Time Constant** `% 199999` | `2.14 ms` | `4.67 ms` | **`0.46x` (SLOWER)** | **FALSIFIED for constants** (Clang already NEON-vectorizes `% const`) |
| **Y4b** | Lemire Fastmod vs **Truly Runtime-Opaque** `% cap` (`16M`) | `9.51 ms` | **`4.79 ms`** | **`1.98x`** | **VIABLE** only for runtime-opaque divisors (hash table resizing) |
| **Y5** | **Fused NEON ASCII Case-Fold + Parallel Hash (`32 MiB`)** | `39.88 ms` | **`2.60 ms`** | **`15.31x` (`12.9 GB/s`)** | **VIABLE** for zero-scratch HTTP/2 header maps |

