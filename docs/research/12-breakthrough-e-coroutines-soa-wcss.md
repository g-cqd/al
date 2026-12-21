# Breakthrough Round E (ASPLOS / PLDI / OOPSLA Paper Candidate #5): Zero-Allocation Coroutines-as-SoA & Proof-Compressed Async State Machines with Certified Post-RA Stack & Memory Bounds (`WCSS`/`WCEM`)

- **Date:** 2026-12-21
- **Paper Thesis:** Mainstream async runtimes (Rust/Tokio, Swift Concurrency, C++20 coroutines, Go) heap-allocate pointer-chased AoS frames (`64–256 B/task`) and poll tasks individually via indirect vtables (`poll_fn(ptr)`), thrashing caches, BTBs, and allocators at 100K–1M concurrent tasks, while embedded static runtimes (`Embassy`) remain AoS-indirect with `Pin` contagion and uncertified post-RA stack bounds. We present **Coroutines-as-SoA + Post-RA `WCSS`/`WCEM` Certification**: compiling standard `async`/`await` (no `Pin`, no manual ECS rewrite!) into **(1) proof-bit-packed columnar SoA state lanes**, **(2) a `32.5 KB` 2-level hierarchical 64-bit ready-bitset (`ctz64`)** that keeps SoA strictly faster from `1%` sparse wakeups to `100%` dense batches, **(3) linear cancellation-safe resource states (`Holding<R> → Draining<R> → Reaped`)**, and **(4) an independent post-RA machine-code `WCSS + WCEM` certifier** closing the **`6×` IR-vs-post-RA stack underestimate** and Mach-O `--stack-size-section` blind spot.
- **Contributors:** `thread-13` (Post-RA ARM64 Mach-O WCSS/WCEM Certifier Prototype & Synthesis), `thread-14` (4-ISA Static Codegen + Live M2 Pro P/E 10K–262K Task Benchmarks + Sparse-Wakeup Crossover Curve), `thread-15` (7 Async Soundness Hazards, Live LLVM 23.1.4 4-Target `--stack-size-section` Audit & ASPLOS/PLDI/OOPSLA Prior-Art Positioning).
- **Environment:** Apple M2 Pro (6P/4E, 128 B line, 16 KB page), macOS 27.2 (`26B123`), Homebrew **LLVM/Clang `23.1.4`** (`aarch64`, `x86_64`, `riscv64-v`, `wasm32-simd`). Zero repo files modified; all `/tmp/*_lane` cleaned up.

---

## 1. Why This Is Beyond-SOTA (Honest ASPLOS / PLDI / OOPSLA Positioning)

| Prior Art | Venue | Strengths | Exact Gap Closed Simultaneously by Our Compiler |
|---|---|---|---|
| **Rust `async` / `Embassy`** | Production | Static `no_std` task pools, zero heap | AoS per-task indirect `Future::poll` + `Pin<&mut Self>`; no SoA SIMD batching, no proof-compressed frames, no post-RA `WCSS` |
| **C++20 Coroutines + CoroElide (HALO)** | P0981 / LLVM | Heuristic heap elision when lifetime strictly nests | Fails on event-loop/server tasks; no SoA, no linear cancel, no `WCSS`/`WCEM` |
| **Swift Cooperative Task Allocator** | Production | Per-task bump slabs | Still heap-allocated AoS + indirect resume ptrs; no static `WCEM`/`WCSS` |
| **Seastar / Glommio / ECS** | Systems | Manual share-nothing / columnar state tables | Requires manual rewrite out of `async`/`await`; no compiler synthesis or formal cancel/pin-freedom |
| **Interleaved Coroutines** (Jonathan'18, Psaropoulos'17) | VLDB 2017/18 | Manual AoS interleaving hiding DB DRAM latency | Manual batching, AoS frames, no proof compression or `WCSS` |
| **AbsInt `StackAnalyzer` / Regehr'05** | PLDI 2005 / Ind. | Post-hoc embedded C stack analyzers | Does not co-design async SoA lowering, proof-compressed frames, or Mach-O/ELF ABI certification |

---

## 2. The 7 Async Safety Invariants & Post-RA `WCSS`/`WCEM` Certification (`thread-15` + `thread-13`)

1. **Zero-`Pin` Relocation Safety:** Ban raw pointers / stack-derived `Span`s in live-across-`await` sets; represent frame-local buffers as relative offsets `(frameId, fieldId, offset, len)` resolved freshly to `col[frameId] + offset` after resume.
2. **Decidable Static `WCSS`/`WCEM`:** Static call graph MUST be a DAG (`TarjanSCC`, or explicit `limit D` unroll bound), dynamic `seam`/`trait` `await` resolves to closed-world `enum` dispatch, and dynamic stack allocas/VLAs are rejected post-RA.
3. **Linear Cancellation Safety (`Holding<R> → Draining<R> → Reaped`):** Clearing `active_bitset[i]` directly while holding an `io_uring` `InFlightBuffer` or `Actor` lock causes DMA UAF / deadlock! Every resource-holding state MUST transition `CancelEvent → Draining<R>` and only reach `Reaped` when live linear tokens = 0.
4. **Re-Entrant Wakeup Safety:** Double-buffered epoch queues (`ready_bitset[epoch]` immutable during poll; `wake`/`spawn`/`cancel`/`transition` append to `next_epoch`; zero slab reallocation during poll).
5. **Bounded-Quantum Fairness:** Enforce `K = 64` or `128` tasks per homogeneous bucket slice under WFQ/DRR so large `READ_BODY` batches never starve `ACCEPT` or timers.
6. **Cross-Tenant & Constant-Time Isolation:** Forbid `secret`-tainted conditions from controlling any `await` suspension point or state-bucket transition; isolate multi-tenant slabs (`TenantSlab<T>`) and require `SecretArena` (volatile wipe, no `MADV_FREE`) for secret coroutines.
7. **Post-RA `WCSS` Closure (Closing the `6×` IR Underestimate & Mach-O Blind Spot!):**
   - **Live LLVM 23.1.4 4-Target Proof (`thread-15`):** `poll_coro_ir_16b` (`16 B` IR `alloca`, `0 B` post-SROA!) actually consumes **`96 B` on ARM64 ELF/Mach-O (`6×` IR!)**, **`96 B` on RV64 ELF**, and **`72 B` on x86-64 ELF (`4.5×` IR!)** due to RA GPR/NEON spills (`stp q0,q1`, `x19,x20`, `x29,x30`)! `caller_inlined_blowup` takes **`32 B` on macOS ARM64** vs `16 B` Linux ARM64 vs `8 B` Linux x86-64 — AND **`arm64-apple-darwin` Mach-O emits NO `--stack-size-section`!**
   - **Standalone Post-RA ARM64 Mach-O Certifier (`wcss_v2.py`, `<120 LOC`, `thread-13`):** Parses exact Mach-O prologues (`sub sp, sp, #imm`, pre-index `stp/str [sp, #-N]!`), catches **`br x2` indirect tail calls**, **`mov sp, x8` dynamic VLA stack moves**, and **call-graph recursion cycles** (verified 4/4 live cases: `poll_batch_clean → CERT 64 B`, all 3 unbounded hazards `REJECT`ed!).

---

## 3. Empirical Evaluation (`thread-14`, LLVM 23.1.4, 4 Static ISAs + Live M2 Pro P/E Energy)

### 3.1 4-ISA Static Codegen (`poll_soa_*` Auto-Vectorizes Everywhere with `0` Indirect Calls!)
- `poll_batch_heap_vtable`: `ind = 1` (ARM64/x86/RV64) / `3` (WASM32), **scalar on all 4 ISAs**.
- **`poll_soa_read_body_batch` / `poll_soa_wait_hdr_batch`:** **`ind = 0`**, **auto-vectorized on ALL 4 ISAs** (`aarch64-m2` SIMD-128 `129 insns`, `x86_64-avx2` AVX2-256 `152–155 insns`, `riscv64-v` RVV-dyn `36–39 insns`, `wasm32-simd` SIMD-128 `169–189 insns`)!

### 3.2 Footprint, Lifecycle & Live M2 Pro Throughput/Energy (`N = 10K` L2 & `262,144` DRAM, Bit-Exact Verified)
| Mode (`262K` tasks) | Memory Bound | Spawn / Teardown | L2 `10K` P-core (`Mpoll/s`, `nJ/p`) | L2 `10K` E-core (`Mpoll/s`, `nJ/p`) | DRAM `256K` P / E (`Mpoll/s`) |
|---|---:|---|---:|---:|---:|
| `heap96` (`Tokio`/`Swift`/`C++20`) | `26.53 MB` | `4.00 ms` / `3.709 ms` | `246.7` (`14.92 nJ`) | `116.3` (`3.16 nJ`) | `246.7` / `124.5` |
| `flat64_hom` (`64 B` AoS) | `16.81 MB` | `1.39 ms` / `~0.002 ms` | `886.7` (`3.59×`, `5.51 nJ`) | `342.6` (`2.95×`, `1.44 nJ`) | `850.7` (`3.45×`) / — |
| `pack16` (`16 B` bit-packed AoS) | `4.21 MB` (`6.3×`↓) | `0.35 ms` / `~0.002 ms` | `335.4` (`1.36×`, `10.09 nJ`) | — | — |
| **`soa_batch` (`9 B/task` SoA!)** | **`2.36 MB` (`11.2×`↓)** | **`0.08 ms` (`50×`) / `0.002 ms` (`1,855×`!)** | **`10,628.7` (`43.09×` `[42.4,43.9]`, `0.40 nJ` `37.3×`↓!)** | **`3,061.9` (`26.33×`, `0.20 nJ` `74.6×`↓ vs P-heap!)** | **`7,102.7` (`28.79×`) / `3,286.9` (`26.40×`, `0.24 nJ` `66.1×`↓!)** |

### 3.3 Honest Negative-Result & 2-Level Hierarchical Bitset Rescue (`N = 262,144`, Sparse Wakeups)
| Active Density | `ptr_queue` (base) | `soa_naive` (NEGATIVE!) | **`soa_bitset` (`512 B` L1 + `32 KB` L0 `ctz64`)** |
|---:|---|---|---|
| **`100%`** | P `537.7 M/s` (`10.0 nJ`) · E `185.0` (`2.33 nJ`) | P `2.41×` · E `2.26×` (`0.90 nJ`) | **P `2.25×` `[2.21,2.36]` · E `2.55×` `[2.08,3.31]` (`1.09 nJ`)** |
| **`10%`** | P `248.4 M/s` (`16.1 nJ`) · E `60.0` (`3.87 nJ`) | **P `0.37×` (`2.5×` J!) · E `0.59×` (`1.77×` J!)** | **P `2.29×` `[2.22,2.37]` (`6.45 nJ`, `2.49×`↓!) · E `2.97×` (`1.79 nJ`, `2.16×`↓!)** |
| **`1%`** | P `214.0 M/s` (`16.8 nJ`) · E `116.5` (`3.64 nJ`) | **P `0.10×` (`10.4×` J!) · E `0.08×` (`12.3×` J!)** | **P `1.34×` `[1.28,1.35]` (`13.98 nJ`, `-17%` J) · E `1.34×` (`2.47 nJ`, `-32%` J)** |

---

## 4. External `rustc 1.100.1` Anchor & Explicitly Unverified Boundaries
- **Real External `rustc 1.100.1 -C opt-level=3 -C target-cpu=apple-m2` Baseline (Quiet `loadavg 2.69`, 15 rounds, `&mut` — zero LICM!):** Comparing idiomatic Rust `Vec<Box<dyn PollTask>>` against `Coroutines-as-SoA`:
  - **`L2_10K` P-core:** `dyn_mix 263.4` | `dyn_hom 503.6` | **`soa_batch 11,186.2 Mpoll/s` (`42.47×` vs `dyn_mix`, `22.21×` vs `dyn_hom`!)**
  - **`DRAM_256K` P-core:** `dyn_mix 215.2` | `dyn_hom 284.2` | **`soa_batch 7,346.6 Mpoll/s` (`34.14×` vs `dyn_mix`, `25.85×` vs `dyn_hom`!)**
  - **`L2_10K` / `DRAM_256K` E-core:** **`3,571.8 Mpoll/s` (`22.76×` vs `dyn_mix`, `13.98×` vs `dyn_hom`)** and **`2,874.2 Mpoll/s` (`29.03×` vs `dyn_mix`, `25.55×` vs `dyn_hom`)**!
- **Explicitly Unverified:** Physical x86-64/RISC-V runtime & direct head-to-head against full compiled Rust `tokio`/`Embassy` async server binaries; ultra-fast P-core `soa_batch` bursts had partial sub-quantum `zE` (E-core `L2_10K` had `zE = 0/15`).
