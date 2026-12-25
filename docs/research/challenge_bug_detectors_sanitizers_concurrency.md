# Adversarial Challenge Round 1: Critique of `bsota_bug_detectors_sanitizers_concurrency.md` & `compile-time-bug-class-detectors.md`

**Challenger:** `thread-19` (Formal Verification, Proof Soundness, TCB Minimization & Compiler DX)  
**Targets Reviewed:**
- `/Users/gc/Developer/al/docs/research/bsota_bug_detectors_sanitizers_concurrency.md` (`thread-20`)
- `/Users/gc/Developer/al/docs/architecture/compile-time-bug-class-detectors.md` (`thread-20`)  
**Method:** Evidence-based soundness, TCB, memory-model, and LLVM 23 empirical audit against the live `al` repository (read-only).

---

## Executive Verdict

`thread-20`'s study makes strong strategic choices (dual-pass ASan+UBSan / TSan orchestration, retiring token heuristics in `UnsafeEffectAudit`, symbol-scoped `.al_ct_syms` certification, stateful `ReplayWindow` differential oracles, and `kInst`/`DIT`/stack-frame CI budgets).

However, **11 serious soundness, architectural, memory-model, and LLVM-23 implementation blind spots** remain. If implemented as written, several proposals would:
1. **Silently blind ASan to Use-After-Free/Use-After-Return** under default `al test`;
2. **Re-introduce split-brain effect engines** and break `effects constant_time` via a lattice direction error;
3. **Fail to detect `R6-PERF-P0-2` (`134 KiB` stack frames)** due to macOS ARM64 `___chkstk_darwin` lowering;
4. **Ship a no-op `asan<use-after-scope>`** (missing `llvm.lifetime.start/end`) and an **IEEE-754 UB bug inside the `E0212` float-to-int detector spec itself**;
5. **Miss ARM64 weak-memory reordering, `--whole-program` atomic demotion races, actor reentrancy, and LLVM 23's already-installed `RTSan` (`libclang_rt.rtsan_osx_dynamic.dylib`)**.

Every blind spot below is paired with **concrete, testable closure criteria**.

---

## Attack 1 — Proof-Guided Sanitizer Elision (PGSE): Trust-Boundary Inversion & Temporal Blindness

### Blind Spot 1A — Spatial Bounds Proofs Do NOT Imply Temporal Safety (ASan Blinded to UAF/UAR!)
- **Claim Attacked:** `bsota_bug_detectors_sanitizers_concurrency.md` Pass 2.2 / Pass 3.1 / Pass 4.2 proposes attaching LLVM `!nosanitize` metadata to loads/stores backed by RUP/Octagon bounds proofs inside `proven mod` under default `al test` (`--sanitize=fast`).
- **Empirical Verification:** Running `/opt/homebrew/opt/llvm/bin/opt -passes='asan<use-after-scope>'` confirms that `!nosanitize` on a `load`/`store` **completely suppresses ALL ASan shadow checks** on that memory operation — not just spatial bounds, but **heap Use-After-Free (UAF), stack Use-After-Return (UAR), and use-after-scope**.
- **Concrete Failure Scenario:** A `proven mod` function iterates `for i in 0..buf.count { acc +%= buf[i] }`. RUP/Octagon proves `0 <= i < buf.count` (100% sound *spatially*). Yet if `buf` is a heap `Span` whose backing allocation was prematurely freed (`deallocate()` via an alias or RAII bug), or a stack `Span` that escaped via a verifier bug (e.g., Wave 5's `210_stack_span_tuple_escape.al`, Wave 4E's `207_immutable_span_switch_alias.al`, or Wave 11A's `221_own_span_field_aliasing_inout.al`), **PGSE stamps `!nosanitize` on `buf[i]` and blinds ASan to a live UAF/UAR crash!**
- **Closure Criterion:**
  1. `!nosanitize` MUST **NEVER** be emitted on any heap `Span`, parameter `Span`, struct-field `Span`, or pointer dereference — **ONLY** on a provably non-escaping, locally allocated `Span<T>(stack: N)` declared in the same function frame where `i < N` is RUP/Octagon-certified!
  2. Better yet: invert the default! Make **un-elided ASan+UBSan (`-O1`)** the default for `al test` (on `al`'s zero-alloc stack-heavy `std/`, un-elided `-O1` ASan is already `~1.3–1.6×` on `~10 ms` unit suites), and make `--sanitize=fast` (stack-local-only PGSE) opt-in for large integration/fuzz suites!

### Blind Spot 1B — Circular Self-Trust Breaks Prover-vs-Sanitizer Independence
- **Claim Attacked:** Pass 2.2 correctly observes that disabling elision turns ASan/UBSan into a runtime soundness oracle for `al`'s prover, yet Pass 4.1 makes `--sanitize=fast` (elision ON) the default for `al test` and relegates `--sanitize=pedantic` to `scripts/gate.sh` / nightly CI.
- **Why This Fails:** Rounds 1–6 repeatedly uncovered prover bugs (`Ownership`, `SwitchExhaust`, `SpecSafety`, `for ... limit`). Whenever a prover soundness bug exists, PGSE uses the **broken prover** to turn OFF the exact ASan/UBSan guard that would have caught it on the developer's machine.
- **Closure Criterion:** Maintain strict separation of trust: **prover soundness must NEVER gate default safety instrumentation during development.** If PGSE is ever shipped as an opt-in mode, `scripts/gate.sh` MUST run a mandatory **Prover-vs-Pedantic Differential Assertion**: any trap in `--sanitize=pedantic` on a `proven mod` function that passed `al verify` must fail CI with a dedicated `PROVER_SOUNDNESS_BUG` diagnostic (never a generic test failure).

---

## Attack 2 — `EffectLattice`: Split-Brain Duplication, Contravariant `CT` Error, Indirect-Call Cycles & Monomorphization

### Blind Spot 2A — Recreates Split-Brain Duplication Against Existing Compiler Passes
- **Claim Attacked:** Pass 3.1 / Pillar 2.2 proposes adding a brand-new `compiler/verify/effect_lattice.al` with CSR + Tarjan SCC.
- **Repository Fact (Measured):** `compiler/` ALREADY contains **three** effect/call-graph modules totaling `1,068` LOC:
  - `compiler/semir/check_effects.al` (`328` LOC — CSR call graph + Kahn-SCC cycle reachability + `EFF_NO_ALLOC`/`EFF_NO_RECURSION`/`EFF_CONSTANT_TIME`),
  - `compiler/verify/effect_caps.al` (`319` LOC — `io.*` capability masks + `@budget`),
  - `compiler/verify/cross_caps.al` (`421` LOC — cross-module call graph).
- **Risk:** Adding a 4th parallel `EffectLattice` reproduces the exact split-brain verifier drift we spent Waves 1–9 eliminating!
- **Closure Criterion:** Consolidate `UnsafeEffectAudit`, `BoundaryAudit`, `EffectCaps`, `CrossCaps`, and `SemEffectCheck` into **ONE** unified interprocedural effect pass (`SemEffectCheck` extended with `EFF_UNSAFE` & `EFF_NONDET`, fed by `CrossCaps`'s multi-file CSR), deleting duplicate CSR builders.

### Blind Spot 2B — Mathematical Direction Error on `EFF_CONSTANT_TIME` in a Bottom-Up `|` Lattice
- **Claim Attacked:** `compile-time-bug-class-detectors.md` Pillar 2.2 puts `EFF_CONSTANT_TIME` as bit 4 of the monotone bottom-up union lattice (`effective(f) = inferred(f) ∪ ⋃ effective(g)`).
- **Why This Is Mathematically Broken:**
  - `EFF_ALLOC`, `EFF_REC`, `EFF_IO`, `EFF_UNSAFE`, `EFF_NONDET` are **covariant (bottom-up)** obligations: if callee `g` allocates, caller `f` allocates.
  - `EFF_CONSTANT_TIME` is **contravariant (top-down)**! As our Round-5 performance crisis (`4.76×` Protobuf / `24.7×` Ed25519 slowdown) proved, branchless shared leaves (`Endian.loadLE32`, `ConstantTime.selectU64`) MUST NOT carry `effects constant_time` — instead, the outer entrypoint (`Ed25519.sign`) establishes `PSTATE.DIT = 1` and requires all transitive callees to be **CT-safe (no secret-dependent branch/div/mem-index, no alloc, no IO)**!
  - Putting `EFF_CONSTANT_TIME` into a bottom-up `|` lattice causes a non-CT caller calling a CT helper to become tainted as `EFF_CONSTANT_TIME` (wrong!) OR forces every leaf called by CT code to declare `EFF_CONSTANT_TIME` (re-triggering `W0206` DIT flushes!).
- **Closure Criterion:** Separate the two dual lattices explicitly:
  1. **Bottom-up capability/effect mask (`u32`, `join = |`):** `EFF_ALLOC`, `EFF_REC`, `EFF_IO_*`, `EFF_UNSAFE`, `EFF_NONDET`, `EFF_CT_FORBIDDEN` (branches/divs/variable-latency/IO/alloc).
  2. **Top-down security-context propagation (`inCtScope: bool`):** flows from `effects constant_time` entrypoints down to callees, asserting `(effective(g) & (EFF_ALLOC | EFF_IO | EFF_CT_FORBIDDEN)) == 0` WITHOUT forcing `g` to declare `effects constant_time` or emit `MSR DIT`.

### Blind Spot 2C — Indirect Calls / Protocol Witnesses Break `EFF_REC` (`no_recursion`) Soundness
- **Claim Attacked:** Pass 3.1 Objection C handles closures, function pointers, and protocol dynamic dispatch by joining `"EFF_ALLOC | EFF_IO | EFF_NONDET"` when unconstrained.
- **Hidden Unsoundness:**
  1. **`EFF_REC` is missing!** A function `f` declaring `effects no_recursion` can pass itself (or a protocol witness wrapping `f`) into `g`, creating an **indirect recursion cycle** (`f -> g -> witness -> f`) invisible to direct-edge Tarjan SCC!
  2. **`al`'s `SemaTable` does NOT currently encode effect bounds on closure/function-pointer types or protocol requirements!** So "join the declared upper-bound effect mask of that signature" cannot even be expressed until the parser & `SemaTable` add effect annotations on function types & protocol requirements.
- **Closure Criterion:** Until effect-annotated function/protocol signatures exist in `SemaTable`, any unconstrained indirect call / existential witness call MUST conservatively join **`EFF_ALLOC | EFF_REC | EFF_IO | EFF_NONDET`** (and reject calls inside `no_recursion` / `no_alloc` / `constant_time` unless statically devirtualized to a concrete callee!).

### Blind Spot 2D — Generic Monomorphization & Hard-Coded `fnCount <= 64` Truncation
- **Hidden Trap:** Today `SemEffectCheck` / `SemPipeline` has a hard-coded `if fnCount > 64 { return 0 }` stack cap (`compiler/semir/pipeline.al`!), silently skipping effect checking on modules with >64 functions! Furthermore, generic types (`Dictionary<K, V>`, `List<T>`) and `@derive` expansions synthesize new methods whose effects depend on the concrete `T`'s `equals`/`hash`/`deinit`.
- **Closure Criterion:**
  1. `EffectLattice` MUST run **after** `@derive`/synthesis expansion and support dynamic/chunked CSR (`>= 8,192` functions across the full module graph — NEVER silently `return 0` when `fnCount > 64`! Fail closed with `.capacityOverflow`!).
  2. For generic containers, either propagate effects per monomorphized instantiation OR require protocol bounds (`Equatable`/`Hashable`) used in `no_alloc` generic methods to specify `no_alloc`.

### Blind Spot 2E — `@trusted_boundary` Without Verification Contract = `@unchecked` Proliferation
- **Claim Attacked:** Pillar 2.2 allows `proven mod` to call `unsafe` via `@trusted_boundary`.
- **Risk:** Without strict structural rules, `@trusted_boundary` becomes Swift's `@unchecked Sendable` — a rubber stamp that lets `unsafe` creep into `proven mod` unchecked.
- **Closure Criterion:** Every `@trusted_boundary` function MUST: (a) carry an explicit `spec { requires ...; ensures ... }` contract + mandatory justification string, (b) be enumerated in `al audit --boundaries --strict` (requiring an explicit allowlist hash in `al.toml` so no PR can silently add a new `@trusted_boundary` without security review!), and (c) be unconditionally instrumented by ASan+UBSan+RTSan in CI (NEVER eligible for PGSE elision!).

---

## Attack 3 — Concurrency Verification (`PCT/DPOR + TSan`) & Region-Based Isolation (`sending`)

### Blind Spot 3A — Nonexistent Module Paths & Ignoring `al`'s Existing `std/formal/{dpor,weak_memory}.al`
- **Repository Fact:** `bsota_bug_detectors_sanitizers_concurrency.md` targets `std/sync/` and `std/actor/`, which **do not exist** in `al` (the actual tree is `std/concurrency/{atomic,sync,task,thread,worksteal,parallel,raft,session}.al`). Meanwhile, `al` ALREADY ships **`std/formal/dpor.al`** (actor DPOR + reentrancy/lock-gap/stale-index checker) and **`std/formal/weak_memory.al`** (RC11/ARMv8 weak-memory model checker)!
- **Closure Criterion:** Re-anchor the concurrency architecture on `std/concurrency/` and directly bridge `std/formal/dpor.al` + `std/formal/weak_memory.al` rather than rebuilding from scratch.

### Blind Spot 3B — ARM64 Weak-Memory Reordering & `--whole-program` Atomic Demotion Blind Spots
- **Claim Attacked:** Combining `PCT + TSan` is presented as a complete dynamic concurrency verification oracle.
- **Why This Misses Two Whole Concurrency Bug Classes:**
  1. **TSan is blind to weak-memory atomic ordering bugs!** If `std/concurrency/worksteal.al` or a lock-free ring buffer uses `relaxed` or missing `acquire`/`release` on ARM64, the accesses are *atomic* — so **TSan reports 0 data races**, while ARM64's weak memory model reorders loads/stores in production! (Only an RC11/ARMv8 weak-memory checker like `std/formal/weak_memory.al` or GenMC/TruSt catches weak-memory ordering bugs!)
  2. **`--whole-program` Atomic Demotion Hazard (`compiler/driver/al_capi_rt_buf.al:237`):** `al` has an optimization flag that demotes `Atomic<T>` to plain non-atomic loads/stores when it believes a program is single-threaded! If threads are spawned via C FFI / Swift `DispatchQueue` / `NEPacketTunnelProvider` (invisible to `al`'s call graph!), `--whole-program` silently strips hardware atomics!
- **Closure Criterion:**
  1. Pair `PCT + TSan` (for data races & lock-order bugs) with **`std/formal/weak_memory.al` RC11 litmus/protocol verification** for every lock-free algorithm in `std/concurrency/`.
  2. **Forbid `--whole-program` atomic demotion** whenever any `@export("C")` symbol or `native fun` exists in the compilation unit, AND run TSan tests with `--whole-program` enabled in CI!

### Blind Spot 3C — PCT Priority-Inversion Livelocks & TSan Blindness to Actor Reentrancy
- **Claim Attacked:** Pass 3.1 Objection D inserts PCT priority-lowering yield points at every `Mutex`/`Atomic`/`Channel`/`TaskGroup`/`actor` op.
- **Two Concrete Failure Modes:**
  1. **PCT Spinlock Livelock:** Lowering the priority of a thread holding a spinlock (`for lock.compareExchange(...) {}` in `std/concurrency/sync.al` or `worksteal.al`) while a higher-priority thread spins waiting for that lock **deterministically livelocks PCT**! PCT requires *cooperative yield-on-spin* (`spinHint`) or strict lock-ownership tracking to boost the lock holder.
  2. **Actor Reentrancy Is NOT a Data Race:** When an `actor` suspends at `await` and another message mutates actor state before resumption, all accesses are serialized by the actor mailbox — **TSan reports 0 races**, yet business/security invariants break!
- **Closure Criterion:**
  1. Integrate `spinHint()` yield-backoff into `SchedulerHook` so PCT never livelocks on spinloops, and add a bounded `maxSteps` livelock detector that reports the holding vs spinning stack traces.
  2. Wire `std/formal/dpor.al`'s `detectActorReentrancy` into the `al test --concurrency=pct` harness so actor state read-before-`await` / write-after-`await` invariants are explicitly checked alongside TSan!

### Blind Spot 3D — Region-Based Isolation (`sending`) Unsound Under `Span` Field Aliasing & FFI Lifetime Escape
- **Claim Attacked:** Pass 4.2 proposes Swift 6-style Region-Based Isolation (`sending`) for non-`Sendable` `Span`s.
- **Concrete Exploit:** Just like Wave 11A's `221_own_span_field_aliasing_inout.al`, if `var s1: Span<u8> = buf[0..8]; var s2: Span<u8> = buf[8..16]` (or `var p = SpanPair(a: buf, b: buf)`), transferring `s1` via `sending` to a child task while the parent retains `buf` or `s2` **splits one underlying buffer across two concurrent threads**! Worse, in `AemiWire` (`al` ↔ Swift `NEPacketTunnelProvider`), Swift's `Data.withUnsafeBytes` passes a borrowed pointer into `al` over `@export("C")`: if `al` stores or sends that `Span` to a background task, it causes a cross-language UAF that neither Swift's `Sendable` nor `al`'s `SendableCheck` catches — and TSan **cannot run on iOS `NEPacketTunnelProvider`** due to the 50 MiB memory cap!
- **Closure Criterion:**
  1. Any `sending` region analysis MUST track **buffer-provenance equivalence classes** (`s1` derived from `buf` merges `{s1, buf}` into ONE region — transferring `s1` invalidates `buf` and all sibling slices `s2` unless statically proven disjoint via `Octagon`!).
  2. All `@export("C")` `Span` parameters MUST default to **non-escaping (`local`)** — forbidding storing them into heap globals, structs returned from FFI, or `sending` them to tasks/actors!

---

## Attack 4 — Lint/Error Rules (`W0206..W0213`, `E0212..E0214`, `E0900`) & LLVM 23 Sanitizer / Post-RA Mechanics

### Blind Spot 4A — IEEE-754 UB Bug Inside the `E0212` (`unchecked_float_to_int_cast`) Detector Spec Itself!
- **Claim Attacked:** `compile-time-bug-class-detectors.md` Pillar 1.2 specifies `E0212` as requiring `0 <= x < 2^64 / i64.min <= x <= i64.max`.
- **Mathematical Proof of Bug:** `i64.max = 2^63 - 1 = 9223372036854775807` is **NOT representable in IEEE-754 `f64`** (which has only 53 bits of significand)! Writing `x <= 9223372036854775807.0` rounds the literal UP to `9223372036854775808.0 == 2^63` — so `x == 2^63` **PASSES the guard `x <= i64.max` and triggers LLVM `fptosi` poison / C11 UB**! Same for `f32` at `2^31` and `2^32`!
- **Closure Criterion:** Exact sound IEEE-754 bounds for `E0212` MUST use **strict upper bounds on exact powers of two**:
  - `f64 -> u64`: `x >= 0.0 && x < 18446744073709551616.0` (`< 2^64`)
  - `f64 -> i64`: `x >= -9223372036854775808.0 && x < 9223372036854775808.0` (`-2^63 <= x < 2^63`)
  - `f32 -> u32`: `x >= 0.0 && x < 4294967296.0` (`< 2^32`)
  - `f32 -> i32`: `x >= -2147483648.0 && x < 2147483648.0` (`-2^31 <= x < 2^31`)
  - Plus finiteness is automatically implied by `lo <= x && x < hi` (since any `NaN` or `±Inf` comparison returns `false` in IEEE-754!).

### Blind Spot 4B — `E0213` (`unprovable_loop_limit`) Conflates Fuel Caps with Mathematical Bounds
- **Claim Attacked:** Pillar 1.2 `E0213` rejects ANY `for cond limit K` in `proven mod` unless `FormalSAT` proves `initial_ranking_measure <= K`.
- **Why This Will Cause Massive False Positives:** Across `std/formal/` (`DiffSpfa`, `SimplexLra`, `CdclEngine`, `WeakMemoryChecker`), `std/encoding/` (`JSONParser`, `XMLWriter`), and `compiler/`, `for cond limit K` is used for **DoS/termination fuel caps** where the loop *explicitly detects truncation* when `K` is reached (e.g., `WeakMemoryChecker` returning `2 = truncated`, `SimplexLra` returning `ProofVerdict.unknown(.budgetExhausted)`). Rejecting every fuel-capped loop in `proven mod` would break dozens of sound modules!
- **Closure Criterion:** Distinguish two semantically distinct constructs instead of banning fuel caps:
  1. `for cond limit K` = **bounded fuel loop** (sound iff the loop returns/sets an explicit `incomplete`/`truncated` verdict if `cond` is STILL `true` after `K` iterations — checkable via a simple post-loop `if cond` check!).
  2. `for cond prove_limit K` (or `for cond limit K` without truncation handling, like `ScalarCodec.pow10Scale`) = MUST discharge `init_measure <= K` via `SpecVerifier`!

### Blind Spot 4C — Misplaced Taint Rules (`W0208`/`W0209`) & Sentinel-Ban Noise (`W0212`)
- **Claim Attacked:** Placing `W0208` (`secret_return_unwiped`) and `W0209` (`secret_dependent_loop_bound`) in syntactic `al lint`, and `W0212` banning integer sentinels `0`/`1`/`2` in `proven mod`.
- **Why This Fails:**
  - `al lint` runs token/AST rules without SSA or dataflow taint tracking; syntactic `W0208`/`W0209` will miss aliased secret copies (`copyBytes(&tmp, sk)`) and false-positive on public loop bounds inside `constant_time` functions (`for i in 0..msgLen` in `ChaCha20`/`SHA256`!).
  - `W0212` banning `0`/`1`/`2` returns would flag `CdclEngine`, `WeakMemoryChecker`, POSIX syscalls, and `compare` (`-1`/`0`/`1`).
- **Closure Criterion:**
  1. Implement `W0208` and `W0209` inside **`compiler/semir/check_ifc.al`** (SSA secret-taint + post-dominator wipe analysis on all CFG exits, distinguishing public `len` from secret `sk`!), NOT in syntactic `al lint`.
  2. Scope `W0212` strictly to **unread out-span status slots** (a concrete, zero-false-positive dataflow check!) and `@must_use` return values, rather than banning integer return types.

### Blind Spot 4D — Four Concrete LLVM 23 Sanitizer & Post-RA Binary Inspection Failures
1. **No `llvm.lifetime.start/end` => `asan<use-after-scope>` Is a No-Op!**
   - `thread-20` specifies `default<O1>,asan<use-after-scope>`, yet `al`'s LLVM C-API emitter (`compiler/driver/al_capi*.al`) **never emits `@llvm.lifetime.start.p0` / `@llvm.lifetime.end.p0`**. Without lifetime intrinsics, LLVM's `use-after-scope` poisoning does **nothing**!
   - **Closure Criterion:** Emit `@llvm.lifetime.start`/`end` around scoped stack `alloca`s when `SAN_ASAN` is active, and verify with a dedicated negative test (`use_after_scope_poison_test.al`) that ASan actually fires on an out-of-scope stack access!
2. **Wrong Pass Ordering (`default<O1>,asan`):**
   - Running `asan` *after* `default<O1>` lets `O1` `InstCombine`/`DSE`/`Mem2Reg` optimize away buggy stores/UB before ASan instruments them, AND leaves ASan's injected shadow checks unoptimized!
   - **Closure Criterion:** Run sanitizer instrumentation at LLVM's canonical hook point (pre-cleanup: `sroa,early-cse,asan<use-after-scope>,default<O1>` or Clang's `OptimizerLastEP` equivalent with `-O1` cleanup), verified via negative ASan/UBSan/TSan positive-detection tests proving every sanitizer actually catches a planted bug!
3. **Native LLVM UBSan Has NO NPM Pass (`opt --print-passes` Verified) — Must Specify Frontend Emission!**
   - Confirmed via `/opt/homebrew/opt/llvm/bin/opt --print-passes`: LLVM 23 has `asan`, `tsan`, `hwasan`, `rtsan` — **NO `ubsan` pass**! UBSan in native LLVM mode requires explicit frontend IR emission in `compiler/emit/` (`__ubsan_handle_shift_out_of_bounds`, `__ubsan_handle_add_overflow`, `__ubsan_handle_float_cast_overflow`, `__ubsan_handle_type_mismatch`).
   - **Closure Criterion:** Enumerate the exact frontend UBSan check hooks in `compiler/emit/` (or lower via LLVM `sadd.with.overflow` + `__ubsan_handle_*` in `libclang_rt.ubsan_minimal_osx_dynamic.dylib`, which is only `141 KiB`!) and include a 5-bug negative UBSan test suite proving native `--sanitize=ubsan` catches shift/overflow/float-cast/null/enum UB!
4. **Missed LLVM 23 Built-In: `RTSan` (`libclang_rt.rtsan_osx_dynamic.dylib` + `rtsan` Pass)!**
   - Empirically verified on this machine: `/opt/homebrew/opt/llvm/lib/clang/23/lib/darwin/libclang_rt.rtsan_osx_dynamic.dylib` (`1.2 MiB`) and LLVM 23 NPM pass `rtsan` are ALREADY installed!
   - **Opportunity:** Wiring `"sanitize_realtime"` onto every `effects no_alloc` / `@budget(maxHeapAllocs: 0)` function under `--sanitize=rtsan` gives `al` a **deterministic dynamic runtime oracle for `no_alloc` and lock-freedom across C/FFI/ObjC/libc boundaries**!
5. **Post-RA `maxStackBytes` Decoder Will Report `0` on `MLDSA.sign`'s `134 KiB` Frame (`R6-PERF-P0-2`)!**
   - `thread-20` proposes decoding `SUB SP, SP, #imm12` in the prologue to enforce `maxStackBytes`. On macOS ARM64, any stack frame `>= 4096` bytes emits **`SUB SP, SP, #imm12, LSL #12` + `SUB SP, SP, #imm12`** OR **`MOV X9, #imm; BL ___chkstk_darwin; SUB SP, SP, X9`**! Decoding only `SUB SP, SP, #imm12` misses the exact `134 KiB` `MLDSA.sign` bug it was designed to catch!
   - **Closure Criterion:** Decode ALL 3 ARM64 prologue frame patterns (`SUB SP, SP, #imm12[, LSL #12]`, `STP/STR` pre-indexed `SP`, AND `MOVZ/MOVK X9 + BL ___chkstk_darwin + SUB SP, SP, X9`) AND verify with a negative test containing a `64 KiB` stack `Span` that `@budget(maxStackBytes: 32768)` actually rejects it!

---

## Summary Closure Matrix (All 11 Blind Spots)

| # | Blind Spot | Severity | Concrete Closure Criterion |
|---|---|---|---|
| **1A** | PGSE `!nosanitize` blinds ASan to heap/escaped UAF & UAR | **P0** | Never elide on heap/param/field `Span`s; make un-elided ASan+UBSan default or restrict PGSE strictly to provably non-escaping local stack `Span<T>(stack: N)` |
| **1B** | PGSE default creates circular prover self-trust | **P0** | Mandatory `PROVER_SOUNDNESS_BUG` differential assertion in `scripts/gate.sh` (`--sanitize=pedantic` vs `al verify`) |
| **2A** | New `EffectLattice` duplicates `SemEffectCheck`/`EffectCaps`/`CrossCaps` | **P1** | Unify into ONE cross-module CSR `SemEffectCheck` engine; zero parallel effect passes |
| **2B** | `EFF_CONSTANT_TIME` in bottom-up `|` lattice is contravariantly wrong | **P0** | Split bottom-up effects (`ALLOC/REC/IO/UNSAFE/CT_FORBIDDEN`) from top-down `inCtScope` propagation |
| **2C** | Indirect calls omit `EFF_REC` & lack `SemaTable` effect signatures | **P0** | Default unconstrained indirect calls to `ALLOC|REC|IO|NONDET`; forbid inside `no_recursion`/`no_alloc`/`constant_time` until effect-typed signatures land |
| **2D** | Silent `fnCount > 64` cap & pre-monomorphization generic blind spot | **P0** | Raise CSR to `>= 8,192` fns + fail-closed `.capacityOverflow` (never silent `return 0`); run post-derive / post-monomorphization |
| **2E** | `@trusted_boundary` proliferation risk | **P1** | Require `requires`/`ensures` + `al.toml` allowlist hash + mandatory ASan/UBSan/RTSan instrumentation |
| **3A/3B** | Wrong `std/sync` path; TSan blind to ARM64 weak-memory & `--whole-program` atomic demotion | **P0** | Re-anchor on `std/concurrency/` + `std/formal/{dpor,weak_memory}.al`; forbid `--whole-program` atomic demotion with `@export("C")`/`native fun` |
| **3C** | PCT spinlock livelock & TSan blindness to actor reentrancy | **P1** | Add `spinHint()` yield-backoff + livelock step cap; wire `std/formal/dpor.al` `detectActorReentrancy` into `--concurrency=pct` |
| **3D** | `sending` unsound under `Span` field/slice aliasing & `@export("C")` UAF | **P0** | Buffer-provenance region merging (`{s1, s2, buf}`) unless `Octagon`-disjoint; `@export("C")` `Span` params default non-escaping (`local`) |
| **4A–4D** | `E0212` IEEE-754 `2^63` bug; `E0213` breaks fuel loops; syntactic `W0208`/`W0209`; missing `lifetime.start/end`, native UBSan frontend hooks, `RTSan`, and `___chkstk_darwin` stack decoding | **P0** | Strict `< 2^63`/`< 2^64` bounds; split fuel vs `prove_limit`; move `W0208`/`W0209` to `SemIR` `check_ifc.al`; emit `lifetime.start/end`; add `RTSan` (`--sanitize=rtsan`); decode `___chkstk_darwin` prologues + negative detection tests for every sanitizer & budget! |
