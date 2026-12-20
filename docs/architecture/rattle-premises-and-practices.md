# Extracting & Synthesizing `anthropics/rattle`'s Core Premises and Engineering Practices — How to Improve `al` & AemiFamily

> **Purpose:** Distill the underlying architectural premises and day-to-day compiler/proof engineering practices of `anthropics/rattle` (`rattle/` + `antt/` + `x86-model/` + `skills/{rattle,antt}`), stripped of hype and grounded in Rattle's own threat model and soundness record, and map them directly into concrete improvements for **`al`**, **`AemiFormal`**, and **AemiFamily**.

---

## Part I — Rattle's 10 Core First-Principles Premises

Beneath Rattle's 3.5M lines of `.antt` proofs, almost every win comes from **10 disciplined design premises**:

### 1. Untrusted Search + Verified Checker (Translation Validation)
Rather than formally verifying complex heuristic algorithms (register allocation, loop vectorization, instruction simplification, LZ77 match finding, BVH SAH partitioning), Rattle splits every hard step into two pieces:
- An **untrusted heuristic proposer** (`alloc`, `simplify`, `vector`, LZ77 planner, BVH `cuts.rt`) that is free to be fast, messy, or even AI-tuned, and needs **zero functional proofs** (at most bounds + termination).
- A **small, verified checker or narrow sink** (`check_alloc`, `check_rename`, `check_reshape`, zlib's `Blocks` bitstream emitter, BVH traversal soundness) that proves behavioral refinement `⊑` (or refuses invalid proposals and falls back cleanly to a verified slow path).
- **Result:** Verified O3 code that beats PGO+LTO `libdeflate 1.26` by 1.5–2.2× and matches Intel Embree 4.4 — *without* proving a 200k-LOC optimizer!

### 2. Non-Deterministic Specifications (`May`) & Forgetful `Model`s
Specifications deliberately leave **implementation freedom** open (traversal order, data layout, floating-point rounding within ε, sampling pattern, compression ratio):
- In `ray_tracer`, `picture` returns a *set* of acceptable images (`May (List Color)`) allowing ε-margin geometry hits and either rounding direction; `SpecConverges` proves the *spec* converges to Kajiya's rendering equation, and implementations only prove `result ∈ picture ε`.
- Data structures built purely for speed (BVHs, hash tables, compression hash chains) implement a **forgetful `Model`** (`Model::Value`) that projects away internal indexing/layout so callers reason about a simple mathematical value (a set, list, or map).

### 3. Plain Reference Oracle First, Fast Implementation Against the Exact Same Contract
Every flagship verified library (`zlib`, `ray_tracer`, `exprc`) is built in **three strata sharing ONE contract**:
1. **Executable `plain` implementation** (~500 LOC) mirroring the spec function-by-function — serves as both a fast test oracle and a source of reusable lemmas.
2. **`fast` implementation** (AoSoA layouts, SIMD, threads, wavefronts, huge pages) proving the *identical* top-level `ensures` clause.
3. **Verified `asm fn` inner loops** (only for whole hot loops, never single instructions), carrying **both** machine bytes AND a scalar reference body proved against the same spec so callers never know assembly exists.

### 4. Polymorphic Generics by Default, Specialization as Fuel-Bounded Optimization
Instead of Rust's mandatory whole-crate monomorphization (slow builds) or Go's boxed interfaces (slow runtime), Rattle copies Swift's witness-table architecture (`abi/tables/`):
- Generic code compiles **once** against lock-free cached runtime type tables (built by non-recursive constant recipes) → **<100ms incremental debug builds**.
- **Tier 1 (`quick-specialize`)** spends a deterministic per-function **fuel budget** (`N × size`) specializing hot generic calls and seamlessly falls back to shared generics when fuel runs out.
- **Tier 2 (`optimize` O3)** specializes aggressively across crates/whole-program with optional PGO (`--profile`).
- Crucially, **verification runs once per generic function**, never re-verifying monomorphized copies!

### 5. Whole-Program & Closed-World Optimization Passes (`atomics`, `recursion`, `statics`, `prune`)
When building an executable (`whole_program = True`), Rattle exploits closed-world facts that per-file compilers miss:
- **Single-thread atomic demotion (`passes/atomics/`):** If whole-program call-graph reachability proves no thread spawn exists, every atomic RMW/CAS/load/store demotes to plain scalar instructions.
- **Accumulator recursion → loop (`passes/recursion/`):** Not just tail calls, but associative accumulator patterns (`+`, `*`, `^`) transform into constant-stack loops automatically.
- **Reachability pruning & static constant folding (`prune`, `statics`)** shrink code before O3 regalloc/vectorization.

### 6. Linear-by-Default Types + Checked Operations Without Runtime Traps
- Every type and generic parameter is **linear by default** (`Drop` and `Copy` are opt-in), making resource/witness leaks impossible to ignore at API boundaries.
- Arithmetic (`+`, `-`, `*`, `/`, `<<`), indexing (`a[i]`), slicing (`a[i..j]`), casts (`as u8`), and float ops carry **compile-time proof obligations** rather than hidden runtime panics — turning verified safety directly into zero-overhead machine code.

### 7. "Definitions Are Shut by Default" (`unfolding` Discipline)
Inside `AnTT`, **no definition unfolds automatically** — not even in its own file — unless explicitly marked `abbrev` (type-level computation) or opened locally by `unfolding f g`.
- **Why it matters:** Prevents exponential term blowup during equality checking and keeps unification O(arguments) instead of silently expanding 50-layer helpers.

### 8. Data-Oriented, Deterministic-Budget Compiler & Proof Infrastructure
- **Zero-allocation compiler worker scratch (`worker/zeroed.rt`):** Flat SoA tables backed by lazy demand-paged virtual memory (no allocator churn inside hot O3 passes).
- **Query-driven incremental `Engine` + work-stealing `Pool`:** Tracks fine-grained per-batch dependencies so edits re-run only reachable queries.
- **Deterministic step budgets (`E` elaboration steps vs `K` kernel steps, independent of wall-clock CPU speed!)** + structured JSON profiling (`antt report`) so slow proofs are diagnosed like CPU hotspots, not guessed at.

### 9. Elaborator-Free Independent Auditing (`antt-core`)
`antt-core` links **zero** elaborator, cache, or tactic code (enforced by CI gate!). It re-checks finished artifacts from an empty kernel and prints the **exact canonical kernel statement + transitive axiom closure** (`--show NAME`) — separating *producing* a proof from *trusting* a proof.

### 10. Radical Epistemic Honesty & Living Soundness Accounting
Rattle ships three public accountability artifacts that almost no compiler project maintains:
- **`THREAT_MODEL.md` + `THREAT_MODEL_DETAILS.md`:** Lists every assumption, every known front-end miscompilation, and every silent contract-misreading footgun.
- **`soundness-record.md` + `soundness-ledger.md`:** Tracks every historical "wrong yes" (`591` total, `31` accepted `⊥`) by root cause (kernel vs elaborator vs cache) and marks which remain open.
- **Planted-fault mutation testing** of both user contracts ("break the body on purpose and watch the proof fail") and the kernel itself (4,710/7,081 planted faults caught).

---

## Part II — Rattle's 12-Step Verified-Performance Workflow (`skills/rattle/references/large.md`)

Distilled directly from how Rattle teams ship Embree-grade and `libdeflate`-beating verified software without drowning in proof churn:

1. **Adversarially attack the spec BEFORE writing code:** Ask *"what could a lazy or hostile program return and still satisfy my `ensures`?"* (e.g., ignoring I/O errors, returning an empty list, trapping on OOM). Explicitly note what the spec leaves free (order, layout, ε rounding).
2. **Run, differential-test, and benchmark BEFORE proving:** Prototype with an unproved fast build against an independent reference implementation. **Redoing proofs after a design change is the single largest avoidable cost.**
3. **Write `plain` first, `fast` second under the exact same contract:** `plain` becomes your oracle and lemma bank; each pipeline stage states *what* its output means, never *how* it is laid out in memory.
4. **Quarantine heuristics outside the proof:** Search, ordering, scheduling, and partitioning get bounds/termination only — validate at a narrow typed sink (or runtime check + verified slow fallback).
5. **Keep pure math lemmas decoupled from function-specific goals:** Reusable `lemmas/` outlive refactors of function bodies.
6. **Shape code deliberately for verification:** Small functions with named clauses; isolate wide loads/stores/SIMD lanes in one tiny module; label loops; prefer explicit `return` in large `switch`/`match` arms so control flow doesn't merge unnecessarily.
7. **Cap module/crate size (~1,000 LOC) for fast incremental proof turnaround:** Large files multiply solver context and re-verification latency.
8. **Optimize in strict ROI order — measuring each change alone before proving it:**
   `Algorithm & data layout → Allocation → Branches → SIMD → Threads (disjoint slices!) → Inline assembly`. Drop anything within measurement noise *before* paying its proof cost.
9. **Read compiler optimization-decline notes & disassembly:** A hot loop that O3 silently declined to optimize wastes weeks. Always emit structured notes explaining *why* a pass skipped a function (register pressure, alias uncertainty, non-literal swizzle, unsupported op).
10. **Budget floating-point error on paper first:** Prove per-operation `Near(real)` lemmas and let branch conditions overlap by an ε margin so both rounding directions satisfy the spec.
11. **Write hand-tuned SIMD/asm LAST — for whole hot loops only — with a scalar reference body.**
12. **Close every feature by planting bugs (mutation testing):** Intentionally break the body and confirm the verifier rejects it; benchmark on **unseen inputs, both large AND tiny (4 KiB)** so warm-state bias doesn't hide cold-path regressions.

---

## Part III — Concrete Improvement Plan for `al`, `AemiFormal` & AemiFamily

### 1. Where `al` Already Beats Rattle (Hold These Lines Strictly!)
Do **not** regress on the 6 places where `al`'s architecture is structurally superior to Rattle:
1. **Single-language contracts (`spec { }` in `al` syntax)** — avoids Rattle's 45+ two-language silent contract-misreading bugs.
2. **Memory-safe unproved/fast builds (`draft` / `safe`)** — never let fast iteration sacrifice memory safety like Rattle's `--unproved`.
3. **Tiny, stateless proof kernel (`AemiFormal` `FormalSAT` + `LeanKernel`/RUP)** — never put a bytecode JIT, inline caches, or 40 conversion heuristics into the trusted kernel (`antt/judge` had 4 closed `⊥` proofs in a single month).
4. **First-class `secret` + `effects constant_time` + capability effects** — Rattle has zero side-channel guarantees and no unified effect system.
5. **Multi-target portability (`arm64`/NEON, `x86-64`/AVX2/AVX-512, `wasm32`/`wasm64`/`wasm128`, Metal)** — Rattle is x86-64 Linux only with no runtime CPUID dispatch.
6. **`effects no_alloc, no_recursion` + bounded loops** — closes Rattle's vacuous OOM/stack-overflow loophole on critical kernels.

### 2. High-Leverage Improvements to Adopt Now (Prioritized Roadmap)

#### Priority 1 — Immediate / Low-Effort, High-Impact (Weeks 1–3)

| # | Practice From Rattle | Concrete Change in `al` / `AemiFamily` |
|---|---|---|
| **P1.1** | **Living Threat Model & Soundness Ledger (`THREAT_MODEL_DETAILS.md` + `soundness-record.md`)** | Add `docs/THREAT_MODEL.md` and `docs/SOUNDNESS_RECORD.md` in `al` (and `AemiFormal`). Explicitly enumerate: (a) what `proven` vs `safe` vs `draft` proves, (b) what is trusted (Stage-0 Swift checker, LLVM/C11 backend, FFI `unsafe { }`), (c) every discovered RT-xx soundness bug and its fix commit, and (d) known contract/verification limits. |
| **P1.2** | **Independent, Elaborator-Free Receipt Verifier (`antt-core` pattern)** | Build a standalone `al-audit` (or `al receipt verify --strict --no-cache`) binary that links **ONLY** `AemiFormal`'s tiny kernel/RUP checker — **zero** `AlParse`/`AlCheck`/`AlEmitLLVM`/cache code (enforced in `Package.swift` + `scripts/gate.sh`) — to independently re-check `receipt.json` certificates and print canonical statements + transitive axioms + `unsafe` / `unsafe Sendable` usage. |
| **P1.3** | **Fail-Closed Content-Addressed Proof Cache (Avoid AnTT's 21/31 Cache `⊥` Bugs)** | Audit `ProofCache.swift` & `FnReceiptCache` against AnTT's cache failure catalog: (1) include compiler binary build-ID + transitive axiom/import canonical hashes in every cache key, (2) write ONLY via exclusive temp file + atomic `rename`, (3) add `--no-cache` clean verification flag to `al test`/`al check` and require `--no-cache` in release CI verdicts! |
| **P1.4** | **Deterministic Verification Budgets & Structured `al report` Profiling (`slow-checks.md`)** | Add deterministic solver-step / SAT-conflict budgets (never wall-clock timeouts!) and a JSON `al verify --report` showing per-function verification phase breakdown (VC gen, QF_BV solving, Lean/RUP check, peak memory, largest obligation) so slow `proven` modules are diagnosed quantitatively instead of by guesswork. |
| **P1.5** | **12-Step Verified-Performance Playbook for `std/` Ports** | Adopt Rattle's `plain` → `fast` → `simd` + `quarantined heuristics` + `planted-bug mutation` playbook immediately for our upcoming ports of **AemiJSON, AemiProtobuf, AemiSerialization, AemiHTTP, and Aemi** into `al/std/`: write a tiny pure `plain` reference spec/oracle first, keep fast heuristics (compression/index planners) outside proofs behind narrow verified sinks, and require `.buggy.al` / `litmus` mutation kills for every `proven` module! |

#### Priority 2 — Near-Term Compiler & Backend Wins (Months 1–2)

| # | Practice From Rattle | Concrete Change in `al` |
|---|---|---|
| **P2.1** | **Whole-Program Single-Thread Atomic Demotion (`passes/atomics/`)** | Add a simple whole-program pass in `AlEmitLLVM` (and `bootstrap/semir/`): when reachability from `main` proves zero `Thread.spawn` / actor concurrency (or on single-threaded `wasm32`), demote `Atomic*` ops to plain non-atomic loads/stores. Instant free speedup for CLI tools, WASM builds, and `std/concurrency`. |
| **P2.2** | **Optimization Decline Diagnostics (`--opt-notes`)** | Emit structured notes whenever `AlEmitLLVM` / `AlVerify` cannot elide a bounds check, cannot vectorize a loop, falls back from `constant_time` SLH, or declines stack promotion — copying Rattle's O3 note discipline so performance engineers never fly blind. |
| **P2.3** | **Multi-Mode Differential Testing in `scripts/gate.sh`** | Copy Rattle's 3-way/4-way differential oracle: on a deterministic corpus of generated + stdlib `al` programs, assert bit-identical results across `LLVM -O0`, `LLVM -O3`, `C11`, `WASM`, and `bootstrap` (`al_pure`) — catching subtle backend/opt miscompilations (like block-shadowing under `--opt`) automatically! |
| **P2.4** | **Dual-Body Verified SIMD Kernels (`asm fn` / `target(...)` + Runtime Dispatch)** | Standardize `al`'s `target(neon | avx2 | avx512 | wasm128)` functions so every SIMD kernel is bound to a mandatory `target(scalar)` reference body proved equivalent via `QF_BV` — **improving on Rattle** by automatically generating runtime CPUID/feature dispatch so binaries never die with `SIGILL` on older hardware. |
| **P2.5** | **Forgetful `Model` + Non-Deterministic `May` Specs for Codecs & Graphics** | Support `model` projections on `struct`s (for `AemiJSON` tapes, `AemiSearch` BM25 indexes, `AemiHTTP` HPACK tables, `AemiFX`/`Basalt` float kernels) and ε-tolerance interval specs for `f32`/`f64` kernels so fast SIMD/AoSoA implementations verify cleanly against simple mathematical models. |

#### Priority 3 — Strategic / Longer-Term Compiler Evolution (Months 3–6)

| # | Practice From Rattle | Concrete Change in `al` |
|---|---|---|
| **P3.1** | **Translation Validation ("Untrusted Search + Proved Checker") for `al`'s Own Passes** | As `bootstrap/` (`al_pure`) grows its own optimizer & codegen (reducing LLVM reliance for fast dev builds & Tier-0 hot reload), adopt Rattle's `untrusted optimizer + small verified checker` architecture (regalloc checker, CFG/GVN refinement checker) rather than trying to verify heuristic passes directly — and add Alive2-style bounded translation validation on critical LLVM-emitted crypto/SIMD functions! |
| **P3.2** | **Hybrid Witness-Table Generics + Fuel-Bounded Quick Specializer** | As `al` scales to 1.75M LOC across AemiFamily, combine shared generic compilation (for **<100ms dev incremental builds** & fast `seam` hot-reload!) with a fuel-bounded `quick` specializer and full O3 monomorphization — getting fast iteration *without* Rust's compile-time cliff. |
| **P3.3** | **Query-Driven Incremental Compiler `Engine` + Flat SoA Scratch Arenas** | Replace whole-file/whole-module rebuild loops in `AlCheck`/`AlVerify` with a fine-grained memoized query `Engine` (invalidating only reachable declarations/proofs on edit) backed by reusable SoA arenas — essential for sub-15ms `seam` hot reload and IDE-speed `AlLSP`. |
| **P3.4** | **Controlled Unfolding (`opaque` / `unfold` in `spec { }`)** | As `al`'s `spec` expressions grow richer across `std/`, adopt AnTT's "definitions are shut by default" rule for heavy recursive spec functions (explicit `unfold` / `transparent` annotations) so SMT/Lean checking stays linear and immune to term explosion. |
| **P3.5** | **Verified Allocator with Linear Ownership Tokens (`library/heap/` pattern)** | When building `al`'s native `Region` / thread-local slab allocator (`std/mem/`), model Rattle's verified Mimalloc-style allocator: per-actor/thread heaps, lock-free cross-thread free lists, 2 MiB segment alignment, and ghost linear `may_free` tokens proving zero UAF/double-free! |

---

## Summary Scorecard — The Synthesis

| Engineering Axis | Rattle's Lesson | Our Concrete Action for `al` |
|---|---|---|
| **Verification Architecture** | Separate untrusted proof/opt search from tiny checked validation (`check_alloc`, `antt-core`) | Add standalone `al-audit` kernel-only checker; keep `AemiFormal` TCB tiny & stateless; add `--no-cache` release verdicts |
| **Specification Craft** | Non-deterministic `May` specs, forgetful `Model`s, `plain` oracle first, heuristics quarantined | Adopt the 12-step verified-performance workflow for `AemiJSON`/`AemiProtobuf`/`AemiHTTP`/`Aemi` ports into `std/` |
| **Compiler Performance** | Shared generics + fuel-bounded quick spec + query `Engine` + SoA scratch + atomic demotion | Ship whole-program atomic demotion & `--opt-notes` first; evolve toward query `Engine` + hybrid generics |
| **Quality & Honesty** | Living `THREAT_MODEL_DETAILS.md`, `soundness-record.md`, planted-fault mutation, 4-way differential testing | Create `docs/THREAT_MODEL.md` & `docs/SOUNDNESS_RECORD.md`; add multi-backend differential oracle + `litmus` mutation gates |
| **Anti-Patterns Rejected** | Two-language contracts, JIT inside kernel, unsafe `--unproved`, vacuous OOM, x86-only, no CT | Keep unified `al` specs, safe dev builds, `no_alloc`/`no_recursion`, `secret`/`constant_time`, ARM64/x86/WASM/Metal |
