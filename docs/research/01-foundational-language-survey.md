# Foundational Language Survey & AemiFamily Empirical Audit

> **Origin:** Distilled from the initial cross-ecosystem audit (`45` repositories, `1,746,576` LOC across AemiFamily + `17` external consumer projects), deep comparative audits of **13 programming languages**, and a **4-pass adversarial SOTA literature survey (68 DOI-verified papers, 1995–2026)** that motivated building **`al`**.

---

## 1. Empirical Pain Points Measured Across AemiFamily (Why `al` Exists)

Auditing all 45 repositories in the AemiFamily Swift 6.4 stack (`1,532,486` LOC Swift, `112,408` LOC C/H, `9,797` LOC Metal, `8,092` LOC `.smt2`/`.lean`/`.tla`) exposed five structural ceilings no existing language resolved simultaneously:

1. **SIMD / Hardware Forced 112k LOC of C & 4,742 Safety Bypasses:** Swift's portable `SIMD<T>` (281 hits across 1.53M LOC) lacked lane-table shuffles (`vqtbl1q_u8`/`vpshufb`), narrowing movemasks (`vshrn_n_u16`), carryless multiply (`vmull_p64`/`pclmulqdq`), and ISA multiversioning — forcing triplicated unverified C files (`*_neon.c`, `*_x86.c`, `*_scalar.c`) and `4,742` `Unsafe*`/`@unchecked Sendable`/`nonisolated(unsafe)` bypasses.
2. **162k-LOC External Verification Shadow Stack:** `AemiFormal`, `fcheck`, `arcleak`, `deadwood`, `litmus`, `dolly`, and `AnalyzerKit` had to parse Swift out-of-band, encode contracts as strings in `@Spec(...)` macros invisible to `swiftc`/LLVM, and hunt ARC retain cycles and actor reentrancy externally.
3. **Constant-Time vs Compiler Warfare:** `aemi_ct.c` required inline-assembly barriers to stop LLVM from turning constant-time loops into short-circuiting branches or dead-store-eliminating secret zeroization.
4. **Actor Reentrancy & Missing Fault Isolation:** Because Swift actors re-enter across every `await`, the ecosystem wrote **948 manual locks/atomics vs 161 actors**, and any trap crashed the entire OS process.
5. **Zero Native Compiled Hot Reload & `swift-syntax` Build Tax:** 18 repositories paid the out-of-process `swift-syntax` macro tax, with no type-safe, proof-preserving live code swap.

---

## 2. Comparative Synthesis of the 13 Audited Languages

### 2.1 Core Five (`Go`, `Swift 6.4`, `Rust`, `Zig`, `Erlang/BEAM`)

| Language | What `al` Adopted | What `al` Explicitly Avoided |
|---|---|---|
| **Go** | Fast edit-compile-run velocity; pragmatic stdlib ergonomics | Data-race multi-word tearing; nilable pointers; GC pauses; `cgo` stack-switch overhead |
| **Swift 6.4** | Readable `fun`/`enum`/`struct`, parameter labels, `Span<T>`, Protocol-Oriented Programming, Family 1 `mutating`/`consuming`/`inout` | Global atomic ARC contention & retain cycles; silent actor reentrancy; thin `SIMD<T>`; slow out-of-process `swift-syntax` macros |
| **Rust** | Zero-GC speed, `noalias` exclusivity, `Send`/`Sync` race freedom, first-class `core::arch` SIMD, `Result`/ADT rigor | Viral `<'a, 'b>` stored-reference lifetime hell; affine-only `mem::forget`; slow monomorphization; hostile hot reload |
| **Zig** | Explicit allocators, `packed struct` bit-exact layouts, checked/wrapping/saturating arithmetic (`+%`, `+|`), zero-tax `comptime` | Unchecked temporal safety (UAF); unchecked data races; UB in `ReleaseFast` |
| **Erlang/BEAM** | Isolated actor heaps, 2-generation module hot code loading, quiescent turn boundaries, supervision trees | Dynamic typing; 10–100× VM numeric overhead; process-crashing unsafe C NIFs |

### 2.2 Eight Complementary SOTA Languages

| Language / System | Missing Pillar Contributed to `al` |
|---|---|
| **Lean 4** | Tiny independent proof kernel (de Bruijn criterion), zero-cost `Prop` erasure, FBIP reuse |
| **F\* / Low\* (`EverCrypt` / `EverParse`)** | Secret-independent constant-time types & zero-copy verified binary parsers |
| **Ada / SPARK** | Graduated assurance policies (`draft` → `safe` → `proven` → `sealed`), AoRTE default |
| **Verus** | Unified `exec`/`spec`/`proof` modes + zero-byte linear ghost permissions (`Tracked<T>`) |
| **Koka** | Perceus exact last-use RC with in-place reuse & zero-overhead lexical effect handlers |
| **Hylo** | Mutable Value Semantics (`borrowing`/`inout`/`consuming`) eliminating `<'a>` lifetimes |
| **Pony & Austral** | True **linear** must-consume types, anti-ambient-authority capabilities, isolated actor heaps |
| **Unison & Exo / Jasmin** | Content-addressed AST/schema hashes for hot reload; verified multi-target SIMD & speculative constant-time |

---

## 3. Core 4-Pass Foundational Survey Resolutions (1995–2026)

1. **Pass 1 (Foundations):** Stacked Borrows (POPL 2020), Perceus (PLDI 2021), CompCert, EverCrypt (IEEE S&P 2020), `simdjson` (VLDB 2019), Exo (PLDI 2022), Jasmin (CCS 2017 / S&P 2020), FaCT (PLDI 2019), Kitsune DSU (TOPLAS 2014), Copy-and-Patch (OOPSLA 2021).
2. **Pass 2 (2022–2025 Convergence):** Tree Borrows (PLDI 2025), Verus (OOPSLA 2023 / SOSP 2024), Flux (PLDI 2023), RefinedRust (PLDI 2024), Aeneas (ICFP 2022/2024), Hylo MVS (JOT 2022), Verona Dynamic Region Ownership (PLDI 2025), Zero-Overhead Lexical Effect Handlers (OOPSLA 2025), Exo 2 (ASPLOS 2025), Speculative Constant-Time & Spectre-RSB (POPL/ASPLOS 2025).
3. **Pass 3 (Adversarial Failures):** SMT instability cliff (Mariposa / SMT-COMP 2025), `rustc` type-checker soundness bugs (FSE 2026), LLVM Alive2 miscompilations (PLDI 2021), TikTag breaking ARM MTE speculatively (IEEE S&P 2025), atomic RC multicore contention (PLDI 2021/2024), async liveness/reentrancy (`Lion`, SOSP 2026), and the five structural blockers of compiled hot reload.
4. **Pass 4 (2025–2026 Frontier Resolutions):** Certified word-level BV solving without bitblasting (Onderka et al. 2026), first-class refinement types (Bovel, Kunčak, Odersky 2026), verified Cranelift ISLE ISA selection (OOPSLA 2025), partial borrows (2026), multiparty session-typed actors (Fowler & Hu, PACMPL 2026), Minotaur SMT SIMD equivalence (OOPSLA 2024), and Exo-GPU (2026).

Every individual study adopted into `al` is mapped to live code and verified commit SHAs in [`EVIDENCE_REGISTRY.json`](EVIDENCE_REGISTRY.json) and [`EVIDENCE_MATRIX.md`](EVIDENCE_MATRIX.md).
