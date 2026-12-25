# Cross-Thread Adversarial Challenge (Round 1): Critique of `bsota_crypto_ct_energy_perf.md`

> **Target Document:** `/Users/gc/Developer/al/docs/research/bsota_crypto_ct_energy_perf.md` (`thread-18`)  
> **Challenger Domain:** Compile-Time Meta-Detectors, ASan/UBSan/TSan Sanitizer Pipelines, Concurrency Isolation & Native iOS/macOS System Integration  
> **Verdict:** Strong empirical grounding and high-impact fixes (`ReplayWindow`, `NistJac`, `MLDSA` stack, `PostRaCtInsn`), **but 11 concrete blind spots (3 Critical, 5 High, 3 Medium)** will cause silent soundness bypasses, false positives, `SIGILL` crashes, FIPS 204 miscomputations, or CI breakage if implemented as currently specified.

---

## Summary Scorecard of Blind Spots Found

| ID | Severity | Area | Blind Spot Summary |
|---|---|---|---|
| **BS-1** | **CRITICAL** | `.al_ct_syms` + `cert-ct v2` | **Register `val-taint` vs `pointee-taint` conflation**, plus ThinLTO `ArgumentPromotion`/`MachineOutliner`, `-dead_strip`/ICF, and CT-into-non-CT inlining break `.al_ct_syms` soundness |
| **BS-2** | **CRITICAL** | Sanitizers vs `cert-ct v2` | ASan/TSan/UBSan instrumentation, stack canaries, and ARM64e PAC inject branches, shadow loads, and spills directly into CT functions — breaking `al cert-ct v2` and leaking secrets in sanitized builds |
| **BS-3** | **CRITICAL** | Interprocedural `cert-ct v2` | Outlining `NistMontMul.montMul4` (P0-3) while banning `effects constant_time` on inner helpers (`W0206`) means `BL _NistMontMul__montMul4` escapes intra-procedural `.al_ct_syms` auditing completely! |
| **BS-4** | **HIGH** | ARM64 DMP / `PSTATE.DIT` / iOS | LLVM RA callee-saved spills defeat manual `DmpSecretSlot` unless automated in MIR; `0x5555` tagging collides with ARM64e TBI/PAC/MIE; `PSTATE.DIT` is per-thread and unpreserved across FFI/async/QoS migration |
| **BS-5** | **HIGH** | Concurrency & Zeroization | Single-threaded threat model ignores shared LLC contention, concurrent `NoiseSession`/`ReplayWindow` races (no TSan/PCT gate), early-return/`throw` bypass of `wipe`, and ThinLTO DSE stripping `ConstantTime.wipe` |
| **BS-6** | **HIGH** | `@budget(...)` Semantics | Single-function `sub sp` misses transitive callee stack depth (`67 KiB` hidden behind `2 KiB` caller!), and `@budget(maxInsns, maxStackBytes)` breaks under `-O0`/`--fast`/`--sanitize=asan|tsan` |
| **BS-7** | **HIGH** | `al-bench` CI Gate | Hard `> 5%` PR CI gate on wall time and `mJ` energy will flake (`±8–20%` thermal/P-vs-E-core jitter) and fail on Linux x86-64 VMs without PMU/RAPL |
| **BS-8** | **HIGH** | HW SHA-256/512/SHA3 Intrinsics | Gating `sha512h` / `eor3` on baseline `target(neon)` causes **`SIGILL`** on ARMv8.0/8.1 CPUs (missing `FEAT_SHA512`/`FEAT_SHA3`), breaks x86-64, and breaks C11 seed parity |
| **BS-9** | **HIGH** | `MLDSA.sign` Buffer Reuse | Reusing `y`/`yHat` and `wVec`/`w0Vec` in FIPS 204 Algorithm 7 **silently corrupts signatures** (`y` is still required after `NTT(y)` to compute `z = y + c·s1`; `w` and `w0` are both required for `makeHint` + `checkLowBitsNorm`) |
| **BS-10** | **MEDIUM** | `NistEC` Split & Load Widening | Splitting P-256/P-384 risks duplicated edge-case drift; unaligned `load i64, align 1` lowers to strict-aliasing/alignment **UB in C11** (`clang -fsanitize=undefined` failure) unless lowered via `memcpy` |
| **BS-11** | **MEDIUM** | `ReplayWindow` Proof Alignment | Changing `2048 -> 1984` fixes the implementation, but leaves existing TLA+/Z3 specs abstracted away from the 32-word ring-slot mapping unless the modular ring proof is explicitly encoded |

---

## Axis 1: Attacking `.al_ct_syms` + `al cert-ct v2`

### BS-1 (CRITICAL): `val-taint` vs `pointee-taint` Conflation & ThinLTO / Linker Subversion

`bsota_crypto_ct_energy_perf.md` (Pass 3 §3.1 & Algorithm A) proposes emitting a 16-byte `{ symAddr, codeSize, secretArgMask: u16, flags: u16 }` record in `__DATA_CONST,__al_ct_syms` / `.note.al.ct` and running an intra-procedural CFG fixpoint seeded with `secretArgMask`. Four concrete mechanisms break this:

1. **The `val-taint` vs `pointee-taint` Fatal Flaw:**  
   In `Ed25519.sign(seed: Span<u8>, ...)`, `seed` arrives as `(x0 = ptr, x1 = count)`. `x0` is a **public pointer to secret memory**, NOT a secret value! Under Algorithm A's single `gprMask` bit per register:
   - If `x0` is marked tainted in `secretArgMask`, then the very first instruction `LDRB w8, [x0, #0]` reads from a tainted base register `Rn = x0` — which Algorithm A flags as **`SECRET_MEM_INDEX`**, causing 100% false positives on every key load!
   - If `x0` is *not* marked tainted, then `w8` loaded from `[x0, #0]` is never tainted — causing **100% false negatives** on the entire private key!
   - **Closure Criterion:** Split the taint lattice into **two distinct bitmasks**: `valTaintMask` (register holds secret data — forbidden in branch conditions, `UDIV`/`SDIV`, `BR`/`BLR`, and memory addresses) and `ptrToSecretMask` (register holds a *public* pointer whose dereference produces `valTaint` in the destination register `Rt`, while pointer arithmetic `ADD Xd, Xn, #public_imm` preserves `ptrToSecretMask` without triggering `SECRET_MEM_INDEX`).
2. **ThinLTO Argument Mutation & MachineOutliner Blind Spots:**  
   Under `-O3 --lto=thin`, LLVM passes (`IPSCCP`, `DeadArgumentElimination`, `ArgumentPromotion`, `HotColdSplitting`, `MachineOutliner`) can reorder/drop parameters (invalidating static `secretArgMask`), split cold error paths into separate unannotated symbols, or outline shared instruction sequences into `OUTLINED_FUNCTION_N` stubs that have no `.al_ct_syms` entry.
   - **Closure Criterion:** Mark every `.al_ct_syms` target with LLVM `nooutline` + preserve ABI (`external`/non-internalized or emit `.al_ct_syms` **post-LTO / post-codegen in MIR**, not pre-LTO!), and require `al cert-ct v2` to follow every `BL` target (see BS-3).
3. **CT-into-Non-CT Inlining Escape:**  
   When an `@export("C")` FFI wrapper (`b_ed_sign` in `libal_wg.a`) or Swift caller is NOT marked `effects constant_time`, ThinLTO freely inlines `Ed25519.sign` into the wrapper. The inlined body no longer belongs to `Ed25519.sign`'s `.al_ct_syms` symbol range and can be optimized by LLVM (`SelectOptimize`, `SimplifyCFG`) completely unchecked!
   - **Closure Criterion:** Either attach LLVM `noinline` to `effects constant_time` entrypoints at non-CT call sites, OR propagate `.al_ct_syms` / `constant_time` certification onto any caller that inlines a CT callee (`EffectLattice` + `noinline` barrier across CT←non-CT edges).
4. **Mach-O `-dead_strip` & Relocations:**  
   `ld_prime -dead_strip` strips unreferenced custom sections unless `__al_ct_syms` carries `S_ATTR_NO_DEAD_STRIP` (`@llvm.used`). Additionally, `.o` object files hold unresolved `ARM64_RELOC_UNSIGNED` relocations (`symAddr == 0`), so `al cert-ct` must parse Mach-O/ELF relocations (for `.o` mode) AND post-link addresses (for final binary mode).

---

### BS-2 (CRITICAL): Collision Between Sanitizers (ASan/TSan/UBSan), Stack Canaries, PAC & `al cert-ct v2`

With our Round-6 user directive integrating ASan, UBSan, and TSan into the build/test pipeline:
- **ASan** injects shadow-memory address calculation + loads + conditional branches (`cbnz w8, __asan_report_*`) on every secret stack/memory access.
- **TSan** injects `bl __tsan_readN` / `bl __tsan_writeN` on every load/store, spilling secret registers to shadow/runtime stacks outside `DmpSecretSlot` and exposing fine-grained access timing.
- **Stack Canaries (`__stack_chk_guard`) & ARM64e PAC (`PACIASP`/`AUTIASP`/`BLRAA`/`RETAA`):** Unrecognized PAC opcodes or canary epilogue comparisons (`cmp x8, x9; b.ne __stack_chk_fail`) can either false-positive as `SECRET_BRANCH` or corrupt `sub sp` stack-frame accounting.
- **Closure Criterion:**
  1. Explicitly forbid combining `--cert-ct` with `--sanitize=asan|tsan` at the CLI (`E0013: constant-time binary certification requires unsanitized release codegen; run --sanitize and --cert-ct as separate gate passes`), while tagging `.al_ct_syms` flags with `FLAG_SANITIZED` so `al cert-ct` refuses to certify a sanitized binary.
  2. Add explicit AArch64 PAC (`PACIASP`/`AUTIASP`/`XPACI`/`RETAA`/`RETAB`) and stack-canary recognition to `PostRaCtInsn` and verify them in `post_ra_ct_gadgets_test.al`.
  3. Never ship sanitized binaries in production (enforce in `scripts/gate.sh` & Xcode Release configs).

---

### BS-3 (CRITICAL): Outlined Secret-Processing Helpers Escape Intra-Procedural `al cert-ct v2`

`thread-18` simultaneously proposes:
- **P0-3:** Outline `NistMontMul.montMul4/6` and `NistMontSqr.montSqr4/6` out of `NistJac`/`NistEC` to eliminate the 14,622-insn blowup.
- **P1-6 (`W0206`):** Forbid `effects constant_time` on inner/private helpers so they don't emit nested `MSR DIT` barriers.
- **Algorithm A:** Certify *only* functions in `.al_ct_syms` (i.e., `effects constant_time` functions) using an **intra-procedural** CFG fixpoint!

**This creates a fatal soundness hole:** `ECDSAP256.signDigest` (in `.al_ct_syms`) executes `BL _NistEC__scalarMultBaseComb` → `BL _NistMontMul__montMul4`, passing tainted secret scalar/key limbs. Because `montMul4` is **not** marked `effects constant_time`, it is **absent from `.al_ct_syms`**, so `al cert-ct v2` **never audits a single instruction of `montMul4` or `scalarMultBaseComb`!** If LLVM turns a `ctSelectU64` inside `montMul4` into a conditional branch, `al cert-ct v2` reports **100% CERTIFIED (0 violations)**!

- **Closure Criterion:** Make `al cert-ct v2` **interprocedurally closed over the CT call subgraph**:
  1. Emit `.al_ct_syms` for **every function transitively reachable from an `effects constant_time` root** (tagged with `FLAG_CT_ROOT` requiring `ditPairs == 1`, vs `FLAG_CT_CALLEE` requiring `ditPairs == 0` AND zero secret branches/divs/mem-indices/spills!).
  2. On `BL callee` inside `PostRaCtCert`, propagate the caller's live `(valTaintMask, ptrToSecretMask)` into `callee`'s worklist entry state and join `callee`'s return taint (`x0`, and `inout` pointer targets) back into the caller! Any `BL` to an un-audited external symbol with any tainted argument is a **hard `CT_UNAUDITED_CALL` error**.

---

## Axis 2: Attacking `PSTATE.DIT`, Apple Silicon DMP, Concurrency & Key Zeroization

### BS-4 (HIGH): Apple Silicon M1/M2 vs M3/M4 DMP, LLVM RA Spills & Per-Thread `PSTATE.DIT` Fragility

1. **Automated vs. Manual DMP Spill Defense:**  
   `thread-18` checks for 64-bit tainted spills in `PostRaCtInsn` (`--strict-dmp`), but LLVM's register allocator automatically inserts callee-saved spills (`STP x19, x20, [sp, #-16]!`) and temporary spills in high-register-pressure kernels (`P-384`, `ML-DSA` NTT, `Keccak`). Flagging spills without an automated lowering pass makes `--strict-dmp` unpassable on real PQC/P-384 code. Moreover, manual `0x5555` top-16-bit tagging must be verified compatible with ARM64e TBI/PAC/MIE on iOS (`arm64e` pointers use bits `48..63` for PAC signatures; non-pointer secret data in `DmpSecretSlot` is fine only when split into 32-bit halves with non-canonical upper 32 bits, never dereferenced).
   - **Closure Criterion:** Either document `--strict-dmp` as M1/M2-only opt-in paired with an LLVM/MIR pass that splits 64-bit tainted spills into two 32-bit `STR W_t, [sp, #off]` stores, OR enforce `DmpSecretSlot` specifically for long-lived key buffers while relying on `PSTATE.DIT` for M3+/M4+ hardware DMP suppression — and state the exact M1/M2 residual risk honestly.
2. **Per-Thread `PSTATE.DIT` Clobbering on iOS/macOS:**  
   `PSTATE.DIT` is architectural per-thread state. If an `effects constant_time` function ever suspends across an `async` continuation, yields to a cooperative `TaskGroup` worker, or calls an OS/ObjC/Swift callback, `PSTATE.DIT` is **not preserved** across suspension/resumption or arbitrary foreign frames.
   - **Closure Criterion:** Enforce in `EffectLattice` that `effects constant_time` is **mutually exclusive with `async`, `EFF_IO`, `EFF_ALLOC`, and foreign non-CT calls** (a `constant_time` function must execute synchronously on one OS thread from `MSR DIT, #1` to restore).

---

### BS-5 (HIGH): Multi-Threaded Crypto Races, Shared LLC Leakage & ThinLTO DSE Stripping `ConstantTime.wipe`

1. **Concurrent Crypto State Races (`NoiseSession`, `ReplayWindow`, `TLS13RecordLayer`):**  
   `bsota_crypto_ct_energy_perf.md` evaluates all crypto state machines single-threaded. In real deployments (`AemiWire` `NEPacketTunnelProvider` or multi-threaded TLS servers), concurrent calls to `encryptTransport`, `decryptTransport`, `tick`, and `ReplayWindow.accept` race on `state[328..360]` and `replay[0..32]` — silently enabling **nonce reuse** or **replay bypass** even when single-threaded proofs pass!
   - **Closure Criterion:** Explicitly mark `NoiseSession`/`ReplayWindow` buffers as non-concurrent (`inout` exclusive ownership) and require **TSan + PCT/DPOR concurrent stress tests** on every `std/crypto` stateful wrapper (`TLS13`, `NoiseSession`) and Swift FFI bridge (`AlWirePacketTunnelProvider`).
2. **ThinLTO Dead-Store Elimination (DSE) of `ConstantTime.wipe` + Early-Return/Throw Bypass:**  
   Under `--lto=thin -O3`, if `ConstantTime.wipe(&buf)` uses plain stores without a compiler memory barrier (`asm volatile("" :: "r"(ptr) : "memory")` or LLVM `store volatile`), LLVM DSE can legally delete the wipe right before stack-frame return! And any early `return` or `throw` before a trailing `wipe` leaves secret stack frames intact (caught in Round 6 in `ecdsa_p256.al`, `ecdsa_p384.al`, `ml_dsa_core.al`).
   - **Closure Criterion:** (a) Verify via `objdump -d` in `scripts/gate.sh` that `ConstantTime.wipe` emits real volatile stores (`str`/`stp` / `memset_s`) that survive `-O3 --lto=thin`; (b) enforce lint `W0208` requiring `defer { ConstantTime.wipe(&secret) }` (which also fires on `throw`/early `return` once C11/LLVM `defer` lowering is verified!).
3. **Public-vs-Secret Table Distinction (Shared LLC Cache Attacks):**  
   `NistECTable` / `Ed25519Table` affine comb tables used during **signing** (`scalarMultBaseComb`) MUST use full constant-time table scans (touching every cache line on every lookup), whereas `loadOddBNiels` / `loadP256OddGAff` used during **verification** operate strictly on public signatures. Explicitly annotate table-lookup helpers (`ctTableLookup` vs `publicTableLookup`) so `al cert-ct v2` verifies secret-index freedom on signing paths while allowing indexed access on public verify paths.

---

## Axis 3: Attacking `@budget(...)` & `al-bench --fail-regression`

### BS-6 (HIGH): `@budget(maxInsns:, maxStackBytes:, maxDitPairs:)` Breaks Across Profiles & Misses Transitive Stack Depth

1. **Build-Profile Breakage:**  
   Enforcing `@budget(maxInsns: 600, maxStackBytes: 36864, maxDitPairs: 1)` unconditionally fails on:
   - Debug (`-O0`) and `--fast` (TPDE) builds (`3×–6×` more instructions and un-coalesced stack slots),
   - `--sanitize=asan,ubsan` builds (`2×–4×` larger stack frames from ASan redzones + `__asan_stack_malloc`),
   - `--sanitize=tsan` builds (`bl __tsan_*` on every memory access).
   - **Closure Criterion:** Qualify `@budget` enforcement to **release unsanitized profiles (`-O2`/`-O3`, `sanMask == 0`)** by default, emitting an informational note (not an error) when skipped under `-O0`/`--sanitize`.
2. **Transitive Stack High-Water Mark Blind Spot:**  
   Checking `sub sp, sp, #imm` on a single function (`MLDSA.sign`) misses stack allocated by its callees (`trySignAttempt` + `checkResponseAndHints` + `Keccak.permute2x`). A caller with `sub sp, #1024` calling a helper with `sub sp, #131072` passes a local `maxStackBytes: 36864` check while still blowing an iOS thread stack!
   - **Closure Criterion:** Compute **transitive call-graph max stack depth** over the DAG of non-recursive callees (`stackDepth(f) = localFrame(f) + max_{g in callees(f)} stackDepth(g)` — guaranteed finite when `EFF_REC == 0` in `EffectLattice`!) and enforce `@budget(maxStackBytes:)` against `stackDepth(f)`.

---

### BS-7 (HIGH): `al-bench --fail-regression` Flakiness on Wall Time, Energy & Cross-Arch CI

Pinning a hard `> 5%` PR CI failure gate on wall time and `mJ` package energy (`P2-11`) will generate constant false-positive CI failures:
- macOS Apple Silicon `TASK_POWER_INFO_V2` / wall time drifts `±8%–20%` under thermal throttling, battery vs AC power, P-core vs E-core scheduling, and M1/M2/M3/M4 microarchitectural differences.
- Standard Linux x86-64 CI VMs (GitHub Actions) restrict `/sys/class/powercap` RAPL and hardware PMU counters (`perf_event_paranoid`).
- **Closure Criterion:** Separate the regression gate into two tiers:
  1. **Tier 1 (Hard PR Merge Blocker — Deterministic, `< 0.5%` variance):** Static `.text` instruction count (`@budget(maxInsns)`), transitive stack frame bytes (`@budget(maxStackBytes)`), static `MSR DIT` count (`@budget(maxDitPairs)`), `0` heap allocations (`--check-leaks`), and **retired instructions** (`ri_instructions` on dedicated self-hosted ARM64 runner with `<= 3%` threshold).
  2. **Tier 2 (Release / Dedicated-Hardware Gate — Statistical):** Wall time (`μs`) and energy (`mJ`) run with P-core QoS pinning (`QOS_CLASS_USER_INTERACTIVE`), warmup, and Welch's t-test / Mann-Whitney U (`p < 0.001` AND effect size `> 10%`) against per-arch baseline files (`arm64-m-series.json`, `x86_64-linux.json`).

---

## Axis 4: Attacking the Crypto Performance Roadmap

### BS-8 (HIGH): Hardware `SHA-256`/`SHA-512`/`SHA-3` Intrinsics Cause `SIGILL` & Break Portability / C11 Seed

`thread-18` (P1-7 & P2-10) gates `sha256h`, `sha512h`, and `eor3`/`rax1`/`xar` under `target(neon)`.
- **Hardware Reality:** On ARM64, `NEON` (`ASIMD`) is mandatory, **`FEAT_SHA256`** is optional (ARMv8.0-Crypto), and **`FEAT_SHA512` & `FEAT_SHA3`** are ARMv8.2-A optional extensions absent on older ARM64 Linux boards (Cortex-A53/A72) and older iOS devices (A11/A12). Unconditional emission causes immediate **`SIGILL`**! Moreover, x86-64 builds and `al emit-c` C11 seed builds have no ARMv8 crypto instructions.
- **Closure Criterion:**
  1. Define fine-grained CPU feature predicates (`target(arm64_sha256)`, `target(arm64_sha512)`, `target(arm64_sha3)`) with **runtime capability dispatch** (`sysctlbyname("hw.optional.arm.FEAT_SHA512")` / `getauxval(AT_HWCAP)`) + clean portable scalar fallback for C11/x86-64/older ARM64.
  2. Require a **differential bit-exact parity test** in `step_conformance` asserting `hwHash(msg) == scalarHash(msg)` across empty, partial-block, exact-block, multi-block, and unaligned inputs (`0..4096 B`).

---

### BS-9 (HIGH): `MLDSA.sign` In-Place `y`/`yHat` & `wVec`/`w0Vec` Reuse Corrupts FIPS 204 Signatures

`thread-18` (P0-4) proposes cutting `MLDSA.sign` stack from `134 KiB` down to `24–36 KiB` by *"reusing `y`/`yHat` & `wVec`/`w0Vec` buffers"*.
- **Exact FIPS 204 Algorithm 7 Dependency Conflict:**
  - `y` is needed in time domain at Step 21 (`z = y + INTT(cHat · s1Hat)`), **after** `yHat = NTT(y)` is multiplied by `matA` at Step 16! Overwriting `y` with `yHat` destroys `y` unless you re-run `ExpandMask` (adding `l` extra SHAKE256 calls per rejection iteration) or run `l` extra `INTT`s!
  - `wVec` is needed for `makeHint(-c·t0, w - c·s2 + c·t0)` while `w0Vec` (the centered low bits of `w`) is needed for `checkLowBitsNorm(w0 - c·s2)`. You CAN eliminate storing `w0Vec` separately by **recomputing `lowBits(w[i])` on the fly** inside `checkLowBitsNorm` (2 cycles/coeff, saves `8 KiB` with zero extra Keccak/NTT!) — and you CAN compute `yHat` **one polynomial `j` at a time** (1 KiB scratch `yHatPoly` instead of `7 KiB` `yHat` vector!) while keeping `y` intact!
- **Closure Criterion:**
  1. Never alias `y` and `yHat` destructively without explicit re-expansion or 1-poly `yHatPoly` streaming (`y` stays intact; `w0Vec` eliminated by on-the-fly `lowBits(w)` — saves `~15 KiB` with `0` extra SHAKE/NTT cost!).
  2. Gate the refactor on **bidirectional FIPS 204 KAT + Apple CryptoKit differential tests** (ML-DSA-44/65/87) AND **ASan/UBSan + transitive `@budget(maxStackBytes: 49152)`**.

---

### BS-10 (MEDIUM): `NistEC` P-256/P-384 Split Drift & C11 Strict-Aliasing UB in Load-Widening

1. **P-256/P-384 Split:** Duplicating Jacobian doubling/mixed-addition across separate P-256 and P-384 modules risks divergence on degenerate point-at-infinity (`h == 0`, `r == 0`, `Q = G`, `k ∈ {1..31}`) and batch-inversion `Z == 0` fallbacks.
   - **Closure Criterion:** Run the full Wycheproof degenerate-point & CryptoKit bidirectional differential suite on **both** P-256 and P-384 plus `al test --sanitize=asan,ubsan`.
2. **Unaligned Load-Widening in C11 Backend (`Algorithm B #3`):** Lowering `Endian.loadLE64` to raw `*(uint64_t*)(buf + off)` in `al emit-c` triggers **C11 strict-aliasing & misaligned-pointer UB** under `clang -std=c11 -fsanitize=undefined`!
   - **Closure Criterion:** Emit `uint64_t v; memcpy(&v, buf + off, 8);` in `compiler/emit/c11_expr.al` (zero UB under UBSan, lowers to 1 `ldr` on ARM64/x86-64) and verify in `step_c11_diff`.

---

### BS-11 (MEDIUM): `ReplayWindow` TLA+/Z3 Spec Alignment

Changing `delta >= 2048` to `delta >= 1984` in `std/crypto/replay.al` closes `R6-SEC-P0-1`, **but** the existing formal proofs (`AemiWire/formal/ReplayWindow.tla` and `formal/replay_window.smt2`) passed *with the bug present* because they modeled an abstract sliding window instead of the concrete 32-word ring `(counter >> 6) & 31`!
- **Closure Criterion:** Update both the `al` stateful differential oracle (`Set<u64>` across `0`, `63`, `64`, `1983`, `1984`, `2047`, `2048`, `u64.max`) AND the Z3/TLA+ proofs to explicitly model the 32-word circular bitmap indexing (`(c >> 6) & 31`) and prove **zero slot aliasing** for all `0 <= h - c < 1984` and initial `highest == 0, counter == 0` edge cases.

---

## Summary of Required Revisions to `bsota_crypto_ct_energy_perf.md`

To close all 11 blind spots before locking the unified roadmap:
1. Upgrade Algorithm A (`al cert-ct v2`) to a **2-mask taint lattice (`valTaintMask` + `ptrToSecretMask`)**, **interprocedural CT-subgraph closure** (`FLAG_CT_ROOT` vs `FLAG_CT_CALLEE`), **post-LTO MIR emission** (`nooutline`, `noinline` on non-CT callers, `S_ATTR_NO_DEAD_STRIP`), PAC/canary decoding, and explicit sanitizer mutual-exclusion (`E0013`).
2. Add **multi-threaded TSan/PCT concurrency testing** for stateful crypto (`NoiseSession`, `ReplayWindow`, `TLS13`), **`ConstantTime.wipe` ThinLTO DSE verification + `defer` (`W0208`)**, and **`EffectLattice` prohibition of `async`/IO/alloc inside `constant_time`**.
3. Qualify `@budget(...)` by build profile (release unsanitized only) and upgrade `maxStackBytes` to **transitive call-graph stack depth**; split `al-bench` into **deterministic Tier-1 PR blockers** vs **statistical Tier-2 release gates**.
4. Fix the **ARMv8 feature-gate portability (`FEAT_SHA512`/`FEAT_SHA3` runtime dispatch + scalar parity)**, **FIPS 204 `MLDSA.sign` non-destructive `y` + on-the-fly `lowBits(w)` stack reduction**, **C11 `memcpy` load-widening**, and **concrete 32-word ring TLA+/Z3 proof**.
