# Beyond-SOTA (BSOTA) Research Program: Verified Constant-Time Cryptography, Post-RA Side-Channel Certification, Energy/Memory Efficiency & Proof-Carrying Codegen

**Status:** 4-Pass BSOTA Research Report — **Rev 2 (Post-Challenge Convergence, All 11 `thread-20` Blind Spots Closed)** (`HEAD = e63006cb`, 2026-12-25)  
**Scope:** Verified constant-time & post-quantum cryptography (`Ed25519`, `ECDSA P-256/P-384`, `ML-DSA-44/65/87`, `XChaCha20-Poly1305`, `BLAKE2s`, `SHA-256/512`, `AES-GCM`, `Argon2id`, `ReplayWindow`), post-RA machine-code side-channel certification (`al cert-ct`, `PostRaCtInsn`, ARMv8.4-DIT / x86 DOITM, Spectre/DMP defenses), hardware energy/IPC/memory efficiency (`al-bench 0.4.0` PMU + `phys_footprint` + I-cache/transitive stack budgets), and proof-carrying optimization / relational bounds-check elimination (`DiffGraph`/`OctagonPass`, feature-dispatched hardware crypto & SIMD intrinsics).  
**Empirical Anchor:** Live Apple Silicon ARM64 (`M`-series) measurements taken strictly read-only at `HEAD = e63006cb` using `~/.local/bin/al`, `~/.local/bin/al-bench 0.4.0`, `objdump -d`, and `al profile --static` / `--prove`.  
**Adversarial Challenge Addressed:** [`docs/research/challenge_crypto_ct_energy_perf.md`](challenge_crypto_ct_energy_perf.md) (`thread-20`, Round 1 — 3 Critical, 5 High, 3 Medium blind spots: `BS-1` through `BS-11`, all closed below).

---

## Executive Summary & Baseline Scorecard (`HEAD = e63006cb`)

`al` already combines capabilities that do not coexist in any single mainstream language or verification toolchain: a 100% self-hosted compiler (`228` modules, 3-compiler Wheeler DDC), built-in RUP-certified `FormalSAT`/`DiffGraph`/`OctagonPass`, native `secret T` + `effects constant_time` + ARMv8.4 `PSTATE.DIT`/`CSDB` lowering, a standalone post-RA machine-code certifier (`al cert-ct`), and integrated PMU energy/instruction/`phys_footprint` benchmarking (`al-bench 0.4.0`).

However, our Round-5 & Round-6 adversarial red-team audits — deepened by `thread-20`'s Round-1 challenge (`BS-1..BS-11`) — exposed the exact architectural boundaries where today's SOTA and `al`'s current implementation still break down:

| Dimension | Live Measured Baseline (`HEAD = e63006cb`) | Primary Gap / Adversarial Finding | BSOTA Target (Rev 2) |
|---|---:|---|---|
| **Comprehensive Suite vs C (`suite.al` vs `suite.c`)** | `247.7 ms` / `624.4 mJ` / `2,028.9M` instrs vs C `240.0 ms` / `582.2 mJ` / `1,797.4M` (`+12.9%` instrs, `+7.3%` energy, identical `102.8 MiB` `phys`) | `CHACHA` (`+15%`: `64` per-block bounds checks + 16 stack spills), `PROTO` (`+14%`: `49` vs `18` branches, `15`-insn `fixed64` vs `1` `ldr`), `JSON` scalar (`19.4 ms` vs `JsonBitmaskScanner` `3.77 GB/s`) | **`<= 1,750M` retired instrs (`<= C`), `< 560 mJ`, C11 `memcpy` UB-free** |
| **Bulk Crypto Throughput (`-O3 --whole-program`)** | `AES-128-GCM` **`3,429 MiB/s`**, `Poly1305` **`3,302 MiB/s`**, `ChaCha20` `1,330 MiB/s`, `SHA-512` `517 MiB/s`, `BLAKE2s` `502 MiB/s`, `SHA-256` **`225 MiB/s`**, `TLS1.3` `407 MiB/s` | `SHA-256`/`512` scalar (missing runtime-dispatched `FEAT_SHA256`/`FEAT_SHA512`); `ChaCha20` 1-block NEON; `BLAKE2s` byte-by-byte 64B copy; `TLS1.3` 66 KiB stack + `18` DIT insns | **`SHA-256 >= 2.2 GB/s`, `SHA-512 >= 1.5 GB/s`, `ChaCha20 >= 3.2 GB/s`, `TLS1.3 >= 900 MiB/s` (zero `SIGILL` on older ARM64/x86-64/C11)** |
| **Asymmetric & PQC Signatures + Code/Stack Footprint** | `Ed25519` `28.0/39.2 μs`, `P-256` `39.0/77.3 μs`, `P-384` `130.8/233.1 μs`, `ML-DSA-44` `31.3/142.3/34.4 μs` | **`NistJac__jacAdd` = `14,622` insns** (`466 KiB` `.text`, `16.4s` build); **`MLDSA.sign` = `134 KiB` stack** (`sub sp, #0x20b00`, risks iOS/worker stack overflow); nested `MSR DIT` (`9` in P-256, `6` in P-384) | **`NistJac` `<= 600` insns (`-80%` `.text`), `MLDSA.sign` transitive stack `<= 48 KiB` (L44) / `<= 32 KiB` (L87) with non-destructive `y` + on-the-fly `lowBits(w)`, `<= 1` DIT pair/root** |
| **Crypto State-Machine & Concurrency Soundness** | `ReplayWindow` (`std/crypto/replay.al`), `LPM` (`std/net/lpm.al`), `NoiseSession` | **LIVE `P0` RFC 6479 replay bypass** (`accept(2047) -> accept(63) -> accept(2048) -> accept(63)` = `true`!); `LPM` accepts IPv6 (`0x60`) as IPv4; no TSan/PCT gate on stateful crypto | **100% concrete 32-word ring TLA+/Z3 + stateful-oracle proofs + TSan/PCT concurrency stress + DSE-verified `defer wipe`** |
| **Post-RA Machine-Code CT Certification (`al cert-ct`)** | `PostRaCtCert` + `PostRaCtInsn` (`0.04 ms`/obj) | **2 live `P0` ARM64 bypasses** (`BLR X_secret`, `LDARB [X_secret]`); global `x0..x7` taint causes `2,783` false violations on `std/crypto/` | **2-mask (`valTaint` + `ptrToSecret`) interprocedural CT-subgraph `.al_ct_syms` (`FLAG_CT_ROOT` / `FLAG_CT_CALLEE`) + post-LTO MIR emission + PAC/canary decode + `E0013` sanitizer exclusion** |

---

## Pass 1 — State of the Art (SOTA): Scientific & Technological Survey

### 1.1 Verified Constant-Time Cryptography & Post-Quantum Crypto

| System / Paper | Core Technique & Trust Boundary | Quantitative Benchmark / Strength | Key Limitation |
|---|---|---|---|
| **Jasmin + EasyCrypt** (Almeida et al., CCS 2017; Barthe et al., CCS 2020; Barbosa et al., S&P 2023 *Formosa Crypto*) | Assembly-level DSL compiled via Coq-verified compiler; EasyCrypt proves functional correctness + constant-time + speculative CT (`SpecCT`) directly on register-level programs (ML-KEM / Kyber, ChaCha20, SHA-3). | Matches hand-written `libjade`/OpenSSL AVX2 & ARM64 assembly (`0%` overhead); mechanized proofs for ML-KEM-768 and ChaCha20-Poly1305. | High manual proof effort (months per primitive); no general-purpose high-level language, separate assembly per target ISA. |
| **Fiat-Crypto** (Erbsen et al., IEEE S&P 2019) | Coq-verified partial evaluation synthesizing straight-line C/Rust/Go/Zig multiprecision modular arithmetic (Curve25519, P-256, P-384, Poly1305). Deployed in BoringSSL, Go `crypto/elliptic`, Chrome. | Bit-exact proven limbs with zero runtime overhead; eliminates carry-chain bugs (OpenSSL CVE-2015-3193, CVE-2017-3736). | Emits C through an **unverified C compiler (Clang/GCC)** which can reintroduce secret branches or spills during optimization (`SelectOptimize`, `SimplifyCFG`). |
| **HACL\* / EverCrypt / libcrux** (Zinzindohoué et al., CCS 2017; Protzenko et al., S&P 2020; Cryspen `libcrux` 2024–2025) | F\* + Low\* (`KaRaMeL` -> C) and Rust (`hax` -> F\* / Lean) verified crypto libraries (TLS 1.3, Curve25519, Ed25519, ML-KEM, ML-DSA). | Production speed (NSS/Firefox, Linux kernel, Python); `libcrux` ML-KEM-768/ML-DSA-65 verified for panic freedom and functional equivalence to FIPS 203/204. | Emits C/Rust through **unverified LLVM**, leaving post-RA machine-code CT (spills, `select->branch`, DMP, DIT placement, DSE of wipes) uncertified. |
| **FaCT** (Cauligi et al., PLDI 2019) | Dedicated DSL with `secret` types that rewrites secret conditionals/memory ops into branchless LLVM IR (`select` + bitmasks). | Expresses libsodium/OpenSSL primitives cleanly with `<= 1.05×` overhead. | Stops at LLVM IR before `SelectionDAG`/`MachineCFG` lowering; LLVM backends have repeatedly broken `select` lowering into branches. |
| **Dilithium / FIPS 204 ML-DSA Low-Stack & Vectorized Implementations** (Becker et al., TCHES 2022; Abdulrahman et al., TCHES 2022; PQClean / `pqm4`) | **On-the-fly streaming Matrix `A` generation** (expand one `A[i][j]` polynomial at a time via 2×/4× batched SHAKE128 + NEON Barrett/Montgomery NTT), 1-polynomial `yHatPoly` streaming (keeping time-domain `y` intact), and on-the-fly `lowBits(w)` recomputation instead of storing `w0Vec`. | Reduces ML-DSA-44/65/87 stack usage from `~100–140 KiB` down to **`14–36 KiB`** while matching or beating cached-`A` speed on ARMv8 NEON via `sqrdmulh`/`mul`+`mls` Montgomery butterflies (`~2×` faster NTT). | Streaming `A` re-expands `A` on each rejection-sampling iteration (avg `~4.25` for ML-DSA-44, `~5.1` for ML-DSA-65), trading Keccak throughput for dramatic stack and L1 D-cache savings. |

### 1.2 Compiler-Preserved & Post-RA Side-Channel Certification

| System / Paper | Level & Guarantee | Threat Model Covered | Key Limitation |
|---|---|---|---|
| **CompCert-CT** (Barthe et al., CCS 2018; POPL 2020) | Mechanized Coq proof that compiler passes preserve constant-time equivalence from Clight down to assembly. | Sequential timing/cache CT (no secret branch, no secret address). | No SIMD/NEON vectorization, no speculative CT, `~1.5–3×` slower than LLVM `-O3` on crypto kernels. |
| **LLVM `ct-verif`** (Almeida et al., USENIX Security 2016) & **Pitchfork** (Cauligi et al., CCS 2020) & **Binsec/Rel** (Daniel et al., S&P 2020) | Self-composition on LLVM IR (`ct-verif`) or relational symbolic execution on x86 binaries (`Pitchfork`/`Binsec/Rel`). | Source/IR CT (`ct-verif`); binary speculative CT (`Pitchfork`). | `ct-verif` misses post-IR backend leaks; binary symbolic tools suffer path explosion on multi-thousand-instruction curves (seconds–hours/fn). |
| **Blade** (Vassena et al., POPL 2021) & **ProSpeCT** (Daniel et al., USENIX Security 2023) & **Spectector** (Guarnieri et al., S&P 2020) | Dataflow min-cut placement of speculation barriers (`lfence` / ARMv8.5 `sb` / `csdb`) or HW-SW contracts eliminating Spectre v1 transient leaks. | Speculative non-interference (Spectre-PHT / v1) with `~1–5%` overhead (vs `30–60%` for naive all-loads SLH). | Requires precise public-vs-secret taint lattice; unverified if backend moves loads across barriers. |
| **Microarchitectural Side Channels Beyond Sequential CT:** **ARMv8.4-DIT** & **Intel DOITM**, **Augury** (Vicarte et al., S&P 2022), **GoFetch** (Chen et al., USENIX Security 2024), **Hertzbleed** (Wang et al., USENIX Security 2022) | Hardware data-independent timing modes (`PSTATE.DIT` / `DOITM`); Apple Silicon DMP dereferencing 64-bit secret values that resemble canonical EL0 virtual addresses (breaking RSA, DH, Kyber, Dilithium); DVFS frequency/power leakage via Hamming weight (`Hertzbleed`). | Reveals that sequential CT + `PSTATE.DIT` **does not** protect against Apple M1/M2 DMP (DIT suppresses DMP only on M3+/M4+), cache-line, branch-predictor, or Hertzbleed power channels. | Inconsistent vendor guarantees across CPU generations (`M1/M2` vs `M3/M4`, `FEAT_SHA512`/`FEAT_SHA3` absent on ARMv8.0/8.1). |

### 1.3 Energy/Memory Efficiency, Roofline/EDP & Proof-Carrying Optimization (PCO)

- **Roofline & Energy-Delay Product (EDP = `Energy × Time`, Williams et al., CACM 2009; Horowitz, ISSCC 2014):** On Apple Silicon M-series (5nm/3nm), an integer ALU op costs `~0.1–0.3 pJ`, an L1 hit `~5–10 pJ`, an L1 I-cache miss / L2 fetch `~50–100 pJ`, and a DRAM access `~500–1,000 pJ`. Code bloat (`NistJac__jacAdd` = `14,622` insns = `58.5 KiB` for one function) and redundant memory copies (`TLS13RecordLayer` 66 KiB stack frames + 4× 16 KiB `memcpy`/`bzero`) dominate both latency and energy (`mJ`).
- **Alive2** (Lopes et al., PLDI 2021) & **Relational Abstract Interpretation** (Miné, *Octagon* HOSC 2006): Discharging bounds checks (`BCE`) pre-IR lets LLVM freely unroll, widen, and schedule trap-free loops without violating precise trap semantics.
- **ARMv8 Feature Extensions:** Baseline `ASIMD` (`NEON`) is mandatory on AArch64; `FEAT_SHA256` (ARMv8.0-Crypto), `FEAT_SHA512`, and `FEAT_SHA3` (`eor3`/`rax1`/`xar`/`bcax`, ARMv8.2-A) are **optional extensions** requiring feature-gated dispatch (`sysctlbyname` / `getauxval`) to avoid `SIGILL` on older ARM64 cores.

---

## Pass 2 — Challenge of Pass 1 + Widening

### 2.1 Challenging Five Core Assumptions of SOTA (and Pass 1)

1. **Challenge 1 — "Hardware `PSTATE.DIT` + Source `effects constant_time` Makes Crypto Safe."**
   - **Refutation:** `PSTATE.DIT` does not stop secret branches, cache-line leaks, M1/M2 GoFetch DMP dereferences, Spectre v1, or Hertzbleed. Furthermore, `PSTATE.DIT` is **per-thread architectural state** that is **NOT preserved across `async` suspension, `TaskGroup` worker switches, or arbitrary foreign FFI callbacks** (`BS-4`), AND misplacing `effects constant_time` on `@inline(always)` non-crypto helpers (`std/core/endian.al`, `ConstantTime.selectU64`) caused `2.86×` (`ProtoIndex`) and `24.7×` (`Ed25519.sign`) regressions via pipeline-serializing `msr DIT + csdb` flushes! Even at `e63006cb`, `ECDSAP256.signDigest` still executes `9` DIT insns (`loadCurve` nested DIT) and `TLS13RecordLayer` executes `18` DIT insns per round-trip.
2. **Challenge 2 — "Source/IR-Level CT Verification (FaCT / Fiat-Crypto / HACL\* / `ct-verif`) Is Sufficient."**
   - **Refutation:** LLVM `-O3` violates source CT via `SelectOptimize` (hit in `SR-29`), RA spilling 64-bit secrets onto `[SP]`/`[X29]`, and **ThinLTO Dead-Store Elimination (DSE) deleting `ConstantTime.wipe`** right before stack-frame return (`BS-5`) unless backed by volatile stores + post-link disassembly verification.
3. **Challenge 3 — "`@inline(always)` Makes Crypto Faster."**
   - **Refutation:** `@inline(always)` on `NistMontMul.montMul` + `NistField.modAdd4/6` with runtime `n == 4/6` branches blew `_NistJac__jacAdd` to **`14,622` insns (`58.5 KiB`)** and 5 Jacobian functions to **`217 KiB`** (`3.4×` Apple P-core L1 I-cache), pushing `-O3 --whole-program` compile time to **`16.44 seconds`**.
4. **Challenge 4 — "Global `x0..x7` Binary Taint (`al cert-ct`) Is Sound."**
   - **Refutation:** Global `x0..x7` taint fails with **`2,783` false positives** on `al`'s own `std/crypto/` (public `Span.count` checks) while simultaneously **missing** `BLR`/`BR` secret jumps, `LDAR`/`STLR` atomic loads, backward loop-carried taint, and `.text > 256 KiB` (`bench_r6_all` is `466 KiB`).
5. **Challenge 5 — "Memory Safety & Single-Threaded Proofs Eliminate Protocol/Crypto Bugs."**
   - **Refutation:** `ReplayWindow` passed `al verify --certify-rup` and abstract TLA+/Z3 specs yet had a **live RFC 6479 circular-buffer replay attack** (`accept(2047) -> accept(63) -> accept(2048) -> accept(63) == true`, because the formal specs abstracted away the concrete 32-word ring `(c >> 6) & 31` — `BS-11`!). `LPM.extractIPv4Address` accepted IPv6 headers as IPv4. And single-threaded proofs miss **concurrent `NoiseSession`/`ReplayWindow`/`TLS13` races** that cause nonce reuse under multi-threaded VPN/TLS workloads (`BS-5`).

### 2.2 Widening Across Five Frontiers

1. **Speculative CT (Blade Min-Cut + Zero-Trap BCE):** Eliminate public bounds branches statically (`@budget(maxTraps: 0)`) and place `csdb`/`sb` only on remaining untrusted-index table lookups.
2. **Specialized Constant-Time Field Arithmetic (`P-256` & `P-384`):** Separate 4-limb and 6-limb Montgomery modules with zero runtime `n` branching, verified against Wycheproof degenerate-point vectors & CryptoKit differential oracles (`BS-10`).
3. **FIPS 204 Non-Destructive Low-Stack PQC:** Reduce `ML-DSA.sign` transitive stack from `134 KiB` to `<= 32–48 KiB` without corrupting time-domain `y` (`BS-9`).
4. **Sanitizer-Aware & Concurrency-Hardened Crypto Verification:** Clean separation between `--sanitize=asan,ubsan,tsan` testing passes and unsanitized `--cert-ct` release certification (`BS-2`), plus TSan/PCT concurrent stress tests on all stateful crypto (`BS-5`).
5. **Deterministic vs. Statistical Energy/Performance CI Gating:** Tier-1 deterministic PR blockers (`ri_instructions`, transitive stack bytes, static insns/DIT/allocs) separated from Tier-2 statistical wall/energy (`mJ`) release gates (`BS-7`).

---

## Pass 3 — Challenge of Pass 2 + Deepening (Incorporating All `thread-20` Rebuttals `BS-1..BS-11`)

### 3.1 Deepening & Fixing Every Architectural Trap Surfaced in Cross-Thread Review

| Challenge (`BS-1..BS-11`) | Why Naive Pass 2/3 Fails | Deepened, Sound Resolution |
|---|---|---|
| **`BS-1` (CRITICAL): `val-taint` vs `pointee-taint` + ThinLTO/Linker Subversion** | A single `secretArgMask` bit per register conflates `seed.ptr` (`x0`, a **public pointer to secret memory**) with a secret value: marking `x0` tainted triggers 100% `SECRET_MEM_INDEX` false positives on `LDRB w8, [x0]`; leaving it untainted gives 100% false negatives! Plus ThinLTO `ArgumentPromotion`/`MachineOutliner`, `-dead_strip`, `.o` relocations, and CT-into-non-CT inlining break pre-LTO `.al_ct_syms`. | **2-Mask Taint Lattice + Post-LTO Emission:** Split metadata & lattice into **`valTaintMask`** (secret scalar — forbidden in branches, `UDIV`/`SDIV`, `BR`/`BLR`, and memory addresses) and **`ptrToSecretMask`** (public pointer to secret buffer — `ADD Xd, Xn, #public` preserves `ptrToSecret`, `LDR Rt, [Xn, #public]` sets `valTaint(Rt)` WITHOUT triggering `SECRET_MEM_INDEX`, while `LDR [Xn, X_valTaint]` IS flagged!). Emit `.al_ct_syms` with **`S_ATTR_NO_DEAD_STRIP` (`@llvm.used`)**, mark CT roots/callees **`nooutline`** + **`noinline` at non-CT call sites** (preventing CT-into-non-CT escape & ThinLTO ABI mutation), and parse both Mach-O/ELF relocations (`.o` mode) and resolved VAs (binary mode). |
| **`BS-2` (CRITICAL): ASan/TSan/UBSan, Stack Canaries & ARM64e PAC Collision** | ASan/TSan inject shadow loads, conditional abort branches (`cbnz __asan_report_*`), and runtime spills into CT functions; ARM64e `PACIASP`/`AUTIASP`/`RETAA` & `__stack_chk_guard` break naive instruction decoding. | **Hard CLI Mutual Exclusion (`E0013`):** Reject `--cert-ct` combined with `--sanitize=asan|tsan` (`run --sanitize and --cert-ct as separate gate passes`), set **`FLAG_SANITIZED`** in `.al_ct_syms` so `al cert-ct` refuses to certify any sanitized object, and add explicit AArch64 PAC (`PACIASP`/`AUTIASP`/`XPACI`/`RETAA`/`RETAB`) & stack-canary epilogue recognition to `PostRaCtInsn` (verified in `post_ra_ct_gadgets_test.al`). |
| **`BS-3` (CRITICAL): Outlined Helpers Escaping Intra-Procedural `cert-ct v2`** | Outlining `NistMontMul.montMul4` (P0-3) while banning `effects constant_time` on inner helpers (`W0206`) removes `montMul4` from `.al_ct_syms` — leaving `BL _NistMontMul__montMul4` completely unaudited! | **Interprocedural CT-Subgraph Closure:** Emit `.al_ct_syms` for **every function transitively reachable from an `effects constant_time` root**, distinguishing **`FLAG_CT_ROOT`** (must have `ditPairs == 1`, zero leaks) from **`FLAG_CT_CALLEE`** (must have `ditPairs == 0`, zero leaks, zero `W0206` violation!). On `BL callee`, `PostRaCtCert` propagates caller's live `(valTaintMask, ptrToSecretMask)` into `callee`'s entry state and joins return taint back; any `BL` to an unaudited external symbol with tainted args is a **hard `CT_UNAUDITED_CALL` error**! |
| **`BS-4` (HIGH): M1/M2 vs M3/M4 DMP, RA Spills & Per-Thread `PSTATE.DIT`** | LLVM RA automatically spills callee-saved regs (`STP x19, x20, [sp]`), breaking naive `--strict-dmp` on P-384/ML-DSA; `PSTATE.DIT` is lost across `async` suspension or foreign FFI callbacks. | **Honest Tiered DMP + `EffectLattice` Isolation:** (1) Enforce in `EffectLattice` that `effects constant_time` is **mutually exclusive with `async`, `EFF_IO`, `EFF_ALLOC`, and non-CT foreign FFI** (synchronous single-OS-thread execution from `MSR DIT, #1` to restore). (2) Use `PSTATE.DIT` for hardware DMP suppression on Apple M3+/M4+, `DmpSecretSlot` (32-bit split halves, compatible with ARM64e TBI/PAC since non-pointer data is never dereferenced) for long-lived keys on M1/M2, and gate `--strict-dmp` spill checking on an opt-in MIR 32-bit spill-splitting pass (stating M1/M2 RA spill residual risk transparently in `THREAT_MODEL.md`). |
| **`BS-5` (HIGH): Concurrent Crypto Races, ThinLTO DSE of `wipe`, & Table Roles** | Multi-threaded VPN/TLS servers can race on `NoiseSession`/`ReplayWindow` (nonce reuse!); ThinLTO DSE can delete plain-store `ConstantTime.wipe` before return; early `return`/`throw` skips trailing wipes. | (1) Require **TSan + PCT/DPOR concurrent stress tests** on `NoiseSession`, `ReplayWindow`, `TLS13RecordLayer`, and Swift FFI bridges (`inout` exclusive ownership enforced). (2) Verify in `scripts/gate.sh` via `objdump -d` that `ConstantTime.wipe` emits real volatile stores/barriers surviving `-O3 --lto=thin`. (3) Enforce lint **`W0208`** requiring `defer { ConstantTime.wipe(&secret) }` (verified on early `return` & `throw`). (4) Explicitly separate `ctTableLookup` (full-scan on signing) from `publicTableLookup` (indexed on public verification). |
| **`BS-6` (HIGH): `@budget(...)` Profile Breakage & Transitive Stack Depth** | `@budget(maxInsns, maxStackBytes, maxDitPairs)` fails under `-O0`/`--fast`/`--sanitize=asan|tsan`, and local `sub sp` misses `131 KiB` hidden inside a callee! | Qualify `@budget` enforcement to **unsanitized release profiles (`-O2`/`-O3`, `sanMask == 0`)** (informational skip note under `-O0`/sanitizers), and enforce `maxStackBytes` against **transitive call-graph stack depth** over the non-recursive (`EFF_REC == 0`) call DAG: `stackDepth(f) = localFrame(f) + max_{g in callees(f)} stackDepth(g)`! |
| **`BS-7` (HIGH): Flaky `> 5%` Wall/Energy PR CI Gate** | macOS thermal/P-vs-E-core jitter causes `±8–20%` wall/energy variance; Linux VMs lack RAPL/PMU access. | Split into **Tier 1 (Hard PR Merge Blocker, `< 0.5%` deterministic variance):** static `@budget(maxInsns, maxStackBytes, maxDitPairs, maxTraps)`, `0` heap leaks (`--check-leaks`), and retired instructions (`ri_instructions <= 3%` on pinned self-hosted ARM64 runner) vs **Tier 2 (Release / Dedicated Hardware Gate):** P-core QoS-pinned wall (`μs`) & energy (`mJ`) using Welch's t-test / Mann-Whitney U (`p < 0.001` AND effect size `> 10%`) against per-arch baselines. |
| **`BS-8` (HIGH): `SIGILL` from `sha512h`/`eor3` Under `target(neon)`** | `FEAT_SHA256`, `FEAT_SHA512`, and `FEAT_SHA3` are optional on ARMv8 (absent on Cortex-A53/A72, Apple A11/A12, x86-64, C11 seed). | Define granular feature predicates (`target(arm64_sha256)`, `target(arm64_sha512)`, `target(arm64_sha3)`) with **runtime capability dispatch** (`sysctlbyname("hw.optional.arm.FEAT_SHA512")` / `getauxval(AT_HWCAP)`), portable scalar fallback for C11/x86-64/older ARM64, and mandatory bit-exact `hwHash == scalarHash` differential tests (`0..4096 B`). |
| **`BS-9` (HIGH): `MLDSA.sign` Destructive `y`/`yHat` Reuse Corrupts FIPS 204** | Time-domain `y` is still required at FIPS 204 Alg 7 Step 21 (`z = y + INTT(cHat·s1Hat)`) AFTER `NTT(y)`! Overwriting `y` with `yHat` corrupts signatures! | **Non-Destructive Low-Stack ML-DSA:** Keep time-domain `y` intact (`4–7 KiB`), compute `yHat` **1 polynomial at a time** into a `1 KiB` `yHatPoly` scratch (`saves 6 KiB`), eliminate `w0Vec` (`8 KiB`) by recomputing `lowBits(w[i])` on the fly (`0` extra Keccak/NTT!), and separate ML-DSA-44 (`matA = 16 KiB`), ML-DSA-65 (`30 KiB`), and row-streaming ML-DSA-87 (`7 KiB` `matA`). Gate on FIPS 204 KAT + Apple CryptoKit differential + ASan/UBSan + transitive `@budget(maxStackBytes: 49152)`. |
| **`BS-10` (MEDIUM): P-256/P-384 Split Drift & C11 Unaligned `load i64` UB** | Separate P-256/P-384 files risk degenerate-point divergence; raw `*(uint64_t*)(buf + off)` in `al emit-c` triggers C11 strict-aliasing/alignment UB under UBSan. | Gate both P-256 and P-384 on Wycheproof degenerate points (`h=0, r=0, Q=G, k∈1..31, Z=0`) + CryptoKit differential + ASan/UBSan; lower widened `Endian.loadLE` in `c11_expr.al` via **`memcpy(&v, buf + off, 8)`** (0 UB under UBSan, still compiles to 1 `ldr` on ARM64/x86-64). |
| **`BS-11` (MEDIUM): `ReplayWindow` Abstract vs Concrete Ring Proof** | Changing `2048 -> 1984` fixes code, but abstract TLA+/Z3 specs missed the bug because they didn't model `(counter >> 6) & 31`! | Explicitly model the **concrete 32-word circular bitmap `(c >> 6) & 31`** in both Z3/TLA+ proofs and stateful `Set<u64>` oracle tests across `0`, `63`, `64`, `1983`, `1984`, `2047`, `2048`, `maxCounter`, `u64.max`, including initial `highest == 0, counter == 0`. |

### 3.2 Deepened Exact Algorithms (Rev 2 — Fully Closed)

#### Algorithm A (Rev 2) — Interprocedural 2-Mask CFG Fixpoint Post-RA CT Certifier (`al cert-ct v2`)
1. **Post-LTO `.al_ct_syms` Emission (`S_ATTR_NO_DEAD_STRIP`):**
   - For every function `F` in the **transitive call subgraph** rooted at any `effects constant_time` function, emit a 20-byte record in `__DATA_CONST,__al_ct_syms` / `.note.al.ct`:
     `{ symReloc, codeSize: u32, valTaintMask: u16, ptrToSecretMask: u16, flags: u16 }`
     where `flags` encodes `FLAG_CT_ROOT` (`ditPairs == 1`), `FLAG_CT_CALLEE` (`ditPairs == 0`), `FLAG_DMP_SPLIT`, and `FLAG_SANITIZED` (hard reject if set!).
   - Attach LLVM `nooutline` to all CT subgraph functions and `noinline` across CT←non-CT call edges so ThinLTO cannot mutate ABI registers or inline secret bodies into unaudited non-CT wrappers.
2. **2-Mask Instruction Semantics (`PostRaCtInsn v2`):**
   - Lattice state per BB: `(valTaint: u32, ptrToSecret: u32, simdValTaint: u32, nzcvValTaint: bool, stackValSlots: u64[4], ditActive: bool)`.
   - **Safe `ptrToSecret` operations:** `ADD/SUB Xd, X_ptr, #pub` propagates `ptrToSecret(Xd)`; `LDR Rt, [X_ptr, #pub]` sets **`valTaint(Rt)`** (zero false positives on key loads!).
   - **Forbidden `valTaint` sinks (HARD VIOLATIONS):**
     - Any branch (`B.cond` on `nzcvValTaint`, `CBZ`/`CBNZ`/`TBZ`/`TBNZ` on `valTaint(Rt)`),
     - Indirect branches (**`BR Xn` / `BLR Xn`** on `valTaint(Rn)` — closes `R6-SEC-P0-2`),
     - Any memory address (`LDR`/`STR`/`LDUR`/`STUR`/`LDP`/`STP`/pre-/post-index/**atomic `LDAR`/`STLR`/`LDAXR`/`STLXR`/`LDADD`/`CAS`**) with `valTaint(Rn)` or `valTaint(Rm)` (excluding `[SP]`/`[X29]` stack-slot propagation),
     - Variable-latency ops (`UDIV`/`SDIV`/`FSQRT`/`FDIV`) on `valTaint`,
     - Any `BL` to a symbol outside `.al_ct_syms` when any argument reg has `valTaint` or `ptrToSecret` (**`CT_UNAUDITED_CALL`**!).
   - **Recognized benign system instructions:** ARM64e PAC (`PACIASP`/`AUTIASP`/`XPACI`/`RETAA`/`RETAB`) and stack-canary checks (`__stack_chk_guard`), plus explicit `ADR`/`ADRP` taint clear.
3. **Interprocedural Worklist Fixpoint:**
   - Parse Mach-O/ELF relocations (`.o` mode) or resolved VAs (binary mode). Partition each function into BBs, run monotone intra-procedural fixpoint, and at every `BL callee` inside `.al_ct_syms`, join caller's live `(valTaint, ptrToSecret)` into `callee`'s entry state (re-queuing `callee` if widened) and propagate callee's return taint back to caller!
   - Enforce `ditActive == true` at every `valTaint` instruction, `ditPairs == 1` on `FLAG_CT_ROOT`, `ditPairs == 0` on `FLAG_CT_CALLEE`, and `ditActive == false` on every `RET`/`RETAA` of a root.

#### Algorithm B (Rev 2) — Relational BCE (`DiffGraph` + `OctagonPass`) & UB-Free Load Widening
1. **Constant-Offset Dominance (`x + k < bound`):** From `x + c <= bound` (or `for blk in 0..(n >> 6)` with `n <= buf.count`), discharge all `0 <= k < c` traps pre-IR (`CHACHA` `64 -> 0` bounds checks/block).
2. **Monotone Accumulator Invariant (`written <= cap`):** Propagate `written <= buf.count` from guarded encoder loops into decoder loops (`PROTO` `49 -> ~18` branches).
3. **UB-Free Endian Load Widening:** Lower proved-in-bounds `Endian.loadLE32/64` to unaligned `load i32/i64, align 1` in LLVM IR (1 ARM64 `ldr` instead of 15 `ldrb`/`orr` insns) AND to **`memcpy(&v, buf + off, 8)` in `compiler/emit/c11_expr.al`** (zero strict-aliasing/alignment UB under `clang -std=c11 -fsanitize=undefined`, `BS-10`).

#### Algorithm C (Rev 2) — Concrete 32-Word Ring RFC 6479 `ReplayWindow`
- Set `windowSize = 2048 - 64 = 1984` (`delta >= 1984`), preserving `O(1)` `& 31` indexing and `33`-word layout while proving in **concrete 32-word ring Z3/TLA+ specs**:
  $$\forall h, c \in \mathbb{N}_0.\; (c \le h \land h - c < 1984) \implies \lfloor h/64 \rfloor - \lfloor c/64 \rfloor \le 31 \implies \text{word}(\lfloor h/64 \rfloor) \ne \text{word}(\lfloor c/64 \rfloor) \text{ whenever } \lfloor h/64 \rfloor \ne \lfloor c/64 \rfloor.$$
- Explicitly verify initial state `(highest == 0, bitmap == 0)` on `counter == 0` (accepted once, duplicate `0` rejected, `counter == 1..1983` accepted) and `maxCounter` / `u64.max` rejection.

---

## Pass 4 — Challenge of Pass 3 + Beyond-SOTA (`al` Architecture Blueprint)

### 4.1 What Makes `al` Genuinely Beyond-SOTA

No existing language or formal toolchain — not Rust, Swift, Zig, C, Jasmin, HACL\*, Fiat-Crypto, Blade, or CompCert — unifies all four guarantees inside one zero-external-solver self-hosted compiler:
1. **Concrete-Representation Functional & Concurrency Proofs:** `FormalSAT`/RUP + concrete-ring TLA+/Z3 state machines (`ReplayWindow`, `TLS13`, `NoiseSession`) + TSan/PCT concurrent stress tests.
2. **Proof-Carrying Zero-Trap Codegen:** Pre-IR `DiffGraph`/`OctagonPass` BCE + UB-free `memcpy`/unaligned load widening matching or beating C `-O3` in wall time, retired instructions, AND energy (`mJ`).
3. **End-to-End Interprocedural Secret-to-Silicon CT Certification:** `secret T` + `EffectLattice` (`constant_time` excludes `async`/`IO`/`alloc`) + `W0206` (no inner DIT) + `W0208` (`defer wipe` + DSE check) -> post-LTO `.al_ct_syms` (`valTaint` + `ptrToSecret`, `FLAG_CT_ROOT`/`FLAG_CT_CALLEE`) -> interprocedural CFG-fixpoint `al cert-ct v2` (covering `BR`/`BLR`/`LDAR`/PAC/canaries + `E0013` sanitizer exclusion).
4. **Profile-Qualified Transitive Silicon Resource Budgets + 2-Tier CI Gates:** `@budget(maxTraps:, maxHeapAllocs:, maxInsns:, maxStackBytes:, maxDitPairs:)` enforced on unsanitized release builds over the full non-recursive call DAG, paired with deterministic Tier-1 PR blockers (`ri_instructions`, static `.text`/stack/DIT) and statistical Tier-2 release energy/wall gates (`al-bench 0.4.0`).

---

### 4.2 Converged Prioritized Engineering Roadmap (`P0` / `P1` / `P2`)

#### P0 — Immediate Soundness, Interprocedural CT-6 & I-Cache/Stack Fixes
1. **Fix RFC 6479 `ReplayWindow` + Concrete 32-Word Ring Proofs (`std/crypto/replay.al`, `BS-11`):** Set `delta >= 1984`, add exhaustive stateful `Set<u64>` oracle (`0`, `63`, `64`, `1983`, `1984`, `2047`, `2048`, `maxCounter`, `u64.max`), and update Z3/TLA+ proofs to model `(c >> 6) & 31` directly.
2. **Upgrade `al cert-ct v2` (`compiler/verify/post_ra_ct*.al` + `al_llvm.al`, `BS-1/2/3`):**
   - 2-mask lattice (`valTaintMask` + `ptrToSecretMask`), interprocedural CT-subgraph closure (`FLAG_CT_ROOT` vs `FLAG_CT_CALLEE`, hard `CT_UNAUDITED_CALL`), post-LTO `.al_ct_syms` (`S_ATTR_NO_DEAD_STRIP`, `nooutline`, `noinline` on non-CT callers), `BR`/`BLR` + `LDAR`/`STLR` + PAC/canary decoding, and `E0013` exclusion with `--sanitize=asan|tsan`.
   - Gate CI on `12/12` adversarial ARM64 CT gadgets REJECTED AND `100%` of `std/crypto/` CT entrypoints CERTIFIED!
3. **Split `NistEC`/`NistJac` (`P-256` vs `P-384`) & Outline `montMul4/6` (`std/crypto/nist_ec*.al`, `BS-3/10`):**
   - Eliminate `14,622`-insn blowup -> `<= 600` insns/point-op, `bench_r6_all` `.text` `466 KiB -> < 120 KiB`, `-O3` build `16.4s -> < 3s`; audit outlined `montMul4/6` via `FLAG_CT_CALLEE`; gate both curves on Wycheproof + CryptoKit differential + ASan/UBSan.
4. **Fix `MLDSA.sign` Non-Destructive Low-Stack Refactor (`std/crypto/ml_dsa.al`, `BS-9`):**
   - Keep `y` intact, stream 1-poly `yHatPoly` (`1 KiB`), recompute `lowBits(w)` on the fly (eliminates `8 KiB` `w0Vec`), specialize L44 (`16 KiB` `A`), L65 (`30 KiB` `A`), and row-streaming L87 (`7 KiB` `A`). Target transitive stack `<= 48 KiB` (L44) / `<= 32 KiB` (L87); gate on FIPS 204 KAT + CryptoKit differential + ASan/UBSan.
5. **Fix `CryptoKeyRouter.extractIPv4Address` (`std/net/lpm.al`):** Validate `(packet[0] >> 4) == 4 && (packet[0] & 0x0F) >= 5`.

#### P1 — Systemic Meta-Detectors, Concurrency/Zeroization, Feature-Dispatched HW Crypto & Relational BCE
6. **`EffectLattice` + `W0206` + `W0208` + Transitive Profile-Qualified `@budget(...)` (`BS-4/5/6`):**
   - Forbid `async`/`EFF_IO`/`EFF_ALLOC`/foreign non-CT calls inside `effects constant_time`.
   - `W0206`: forbid `effects constant_time` on private/shared `@inline(always)` leaves (`std/core/*`, `loadCurve`).
   - `W0208`: require `defer { ConstantTime.wipe(&secret) }` + `scripts/gate.sh` `objdump` check verifying volatile stores survive `-O3 --lto=thin`.
   - `@budget(maxInsns:, maxStackBytes:, maxDitPairs:, maxTraps:)` qualified to unsanitized `-O2`/`-O3`, with `maxStackBytes` computed transitively over the non-recursive call DAG.
7. **TSan + PCT/DPOR Concurrency Stress Suite (`BS-5`):** Add concurrent race tests for `NoiseSession`, `ReplayWindow`, `TLS13RecordLayer`, and Swift FFI wrappers.
8. **Feature-Dispatched Hardware Crypto + Zero-Copy `TLS13RecordLayer` + `Blake2s` Block Path + 4-Way `ChaCha20` (`BS-8`):**
   - Add granular predicates `target(arm64_sha256)`, `target(arm64_sha512)`, `target(arm64_sha3)` with runtime capability dispatch (`sysctlbyname`/`getauxval`) + portable scalar fallback (zero `SIGILL` on older ARM64/x86-64/C11) + bit-exact `hw == scalar` conformance tests: **`SHA-256 >= 2,200 MiB/s`**, **`SHA-512 >= 1,500 MiB/s`**.
   - In-place `TLS13RecordLayer` (single outer `effects constant_time`, backward-copy/offset safe, wipe on error, RFC 8446 §5.4 `padLen`) -> **`>= 900 MiB/s`**, `<= 256 B` stack, `1` DIT pair.
   - `Blake2s` direct 64B blocks (`>= 850 MiB/s`) + 4-way interleaved NEON `ChaCha20` (`>= 3,200 MiB/s`).
9. **Relational BCE (`DiffGraph`/`OctagonPass`) + C11 `memcpy` Load Widening (`BS-10`):**
   - `x + k < bound` + monotone `written <= cap` + LLVM unaligned `load` / C11 `memcpy` widening -> close `suite.al`'s `+12.9%` instruction gap (`<= 1,750M` instrs, `< 560 mJ`, `>= 85%` loop-proved).

#### P2 — Next-Generation BSOTA & 2-Tier CI Gates
10. **NEON Montgomery NTT + Feature-Dispatched ARMv8.2 SHA3 Keccak (`ML-DSA`/`ML-KEM`)** & **`JsonBitmaskScanner`-backed `JSONTape` + `Simd16` `TOML`**.
11. **2-Tier `al-bench 0.4.0` Regression CI Gate (`BS-7`):** Deterministic Tier-1 PR blockers (`ri_instructions <= 3%`, static insns/transitive stack/DIT/`0` leaks) + statistical Tier-2 release gates (P-core QoS-pinned wall & `mJ` energy, Welch's t-test `p < 0.001` & `> 10%` effect size per arch).

---

## Measurable Success Criteria (Rev 2 Verification Matrix)

| Gate / Metric | Baseline (`e63006cb`) | Target After P0+P1 | Verification Command |
|---|---:|---:|---|
| `ReplayWindow` concrete 32-word ring proof & oracle | **FAIL** (replay on `63` after `2048`) | **100% PASS** (`window=1984`, TLA+/Z3 + oracle) | `al test --auto std/crypto/replay.al` + Z3/TLC |
| `al cert-ct v2` adversarial ARM64 gadget suite | `2` bypasses (`BLR`, `LDARB`) | **100% REJECT (`14/14` incl. unaudited `BL`)** | `scripts/test_cert_ct_adversarial.sh` |
| `al build-obj --cert-ct` on `std/crypto/` CT subgraph | `2,783` false violations | **100% CERTIFIED (`0` violations, `valTaint`+`ptrToSecret`)** | `scripts/test_cert_ct_stdlib.sh` |
| `ConstantTime.wipe` ThinLTO DSE + `W0208` + TSan | Unchecked under ThinLTO / single-threaded | **Volatile stores verified + `0` TSan races** | `scripts/gate.sh` + `al test --sanitize=tsan` |
| `suite.al` vs `suite.c` retired instrs & energy | `2,029M` (`+12.9%`), `624 mJ` (`+7.3%`) | **`<= 1,750M` (Tier-1), `< 560 mJ` (Tier-2), `0` UBSan** | `al-bench` Tier-1/Tier-2 + `step_c11_diff` |
| `NistJac__jacAdd` size & `bench_r6_all` `.text` | `14,622` insns / `466 KiB` | **`<= 600` insns / `< 120 KiB`**, Wycheproof+CryptoKit PASS | `@budget(maxInsns:)` + `al profile --static` |
| `MLDSA.sign` transitive stack depth | `134 KiB` (`0x20b00`) | **`<= 48 KiB` (L44) / `<= 32 KiB` (L87)**, FIPS 204 KAT PASS | Transitive `@budget(maxStackBytes:)` + ASan |
| Feature-dispatched `SHA-256`/`512`/`ChaCha20`/`TLS1.3` | `225` / `517` / `1,330` / `407 MiB/s` | **`2,200+` / `1,500+` / `3,200+` / `900+ MiB/s`** (`0` `SIGILL`) | `al-bench` + `hw == scalar` conformance |
| `ECDSAP256`/`TLS13` DIT pairs | `9` / `18` DIT insns | **`1` DIT pair on root, `0` on callees** | `@budget(maxDitPairs: 1)` + `W0206` |

---

## Round-2 Peer-Challenge Reconciliation (`challenge_crypto_ct_energy_perf.md`, `thread-20`)

Every blind spot raised by `thread-20` was verified directly against the live codebase (`compiler/verify/post_ra_ct*.al`, `std/crypto/{constant_time,replay,ml_dsa,nist_ec*}.al`, `compiler/emit/c11_*.al`) and reconciled into Pass 3, Pass 4, and the roadmap above:

| Blind Spot | Severity | Live Codebase Verification | Closure Integrated in Rev 2 |
|---|---|---|---|
| **BS-1** (`val-taint` vs `ptrToSecretMask`, ThinLTO/outliner/`-dead_strip`/relocs) | **CRITICAL** | Confirmed `PostRaCtCert` currently uses a single flat `gprMask` (1 bit/reg) and caps `.text` at `65_536` insns (`post_ra_ct.al:269`), with no `.al_ct_syms` section yet. | Pass 3 §3.1 + Algorithm A Rev 2 + P0-2: 2-mask lattice (`valTaintMask` + `ptrToSecretMask`), `S_ATTR_NO_DEAD_STRIP`, `nooutline`, `noinline` on non-CT callers, post-LTO MIR emission, Mach-O/ELF relocation & VA parsing. |
| **BS-2** (ASan/TSan/UBSan + PAC + stack canaries vs `cert-ct`) | **CRITICAL** | Confirmed `PostRaCtInsn` has no `PACIASP`/`AUTIASP`/`RETAA` or `__stack_chk_guard` recognition and no `--cert-ct` + `--sanitize` CLI guard. | Pass 3 §3.1 + Algorithm A Rev 2 + P0-2: CLI `E0013` mutual exclusion (`--cert-ct` vs `--sanitize=asan|tsan`), `FLAG_SANITIZED` hard reject, explicit PAC/canary decoding + gadget tests. |
| **BS-3** (Outlined helpers escaping intra-procedural `cert-ct`) | **CRITICAL** | Confirmed outlining `montMul4/6` while banning inner `effects constant_time` (`W0206`) would leave `BL _NistMontMul__montMul4` outside an intra-procedural `.al_ct_syms` audit. | Pass 3 §3.1 + Algorithm A Rev 2 + P0-2/P0-3: interprocedural CT-subgraph closure (`FLAG_CT_ROOT` `ditPairs == 1`, `FLAG_CT_CALLEE` `ditPairs == 0`, taint propagation across `BL`, hard `CT_UNAUDITED_CALL` error). |
| **BS-4** (M1/M2 vs M3/M4 DMP RA spills & per-thread `PSTATE.DIT` across async/FFI) | **HIGH** | Confirmed `EffectLattice` does not yet reject `async`/`EFF_IO`/`EFF_ALLOC` inside `constant_time`; LLVM RA emits `[SP]` callee-saved spills in P-384/ML-DSA. | Pass 3 §3.1 + P1-6: `EffectLattice` forbids `async`/`IO`/`alloc`/non-CT FFI inside `constant_time`; tiered M3+/M4+ DIT vs M1/M2 `DmpSecretSlot` + opt-in MIR 32-bit spill splitting. |
| **BS-5** (Concurrent crypto races, ThinLTO DSE of `ConstantTime.wipe`, table roles) | **HIGH** | Confirmed `ConstantTime.wipe` is a compiler intrinsic (`std/crypto/constant_time.al`), no ThinLTO `objdump` volatile-store check in `gate.sh`, and no TSan/PCT gate on `NoiseSession`/`ReplayWindow`/`TLS13`. | Pass 3 §3.1 + P1-6/P1-7: TSan + PCT/DPOR concurrent stress suite, `objdump` volatile-store survival check under `-O3 --lto=thin`, lint `W0208` (`defer wipe`), `ctTableLookup` vs `publicTableLookup`. |
| **BS-6** (`@budget` profile breakage & transitive stack depth) | **HIGH** | Confirmed local `sub sp` misses callee frames (`MLDSA.sign` -> `trySignAttempt` -> `Keccak`) and `-O0`/ASan/TSan inflate frames/insns `2–6×`. | Pass 3 §3.1 + P1-6: qualify `@budget` to unsanitized `-O2`/`-O3` (`sanMask == 0`) and compute `maxStackBytes` transitively over the non-recursive (`EFF_REC == 0`) call DAG. |
| **BS-7** (Flaky `> 5%` wall/energy PR CI gate & Linux VMs) | **HIGH** | Confirmed `al-bench` wall/energy variance exceeds 5% under thermal/P-vs-E jitter and Linux CI VMs restrict RAPL/PMU. | Pass 3 §3.1 + P2-11: Tier-1 deterministic PR blockers (`ri_instructions <= 3%`, static insns/transitive stack/DIT/`0` leaks) + Tier-2 statistical release gates (P-core QoS, Welch's t-test `p < 0.001` & `> 10%`). |
| **BS-8** (`SIGILL` from `FEAT_SHA512`/`FEAT_SHA3` under `target(neon)`) | **HIGH** | Confirmed ARMv8.0/8.1 CPUs and x86-64/C11 seed lack `FEAT_SHA512`/`FEAT_SHA3`. | Pass 3 §3.1 + P1-8: granular `target(arm64_sha256|sha512|sha3)` + runtime `sysctlbyname`/`getauxval` dispatch + portable scalar fallback + bit-exact `hw == scalar` differential tests. |
| **BS-9** (`MLDSA.sign` destructive `y`/`yHat` reuse corrupts FIPS 204) | **HIGH** | Confirmed in `std/crypto/ml_dsa.al:128-145`: `y` is passed to `MLDSACore.checkResponseAndHints` for `z = y + c·s1` AFTER `yHat = NTT(y)`. | Pass 3 §3.1 + P0-4: keep `y` intact, stream 1-poly `yHatPoly` (`1 KiB`), recompute `lowBits(w)` on the fly (eliminates `8 KiB` `w0Vec` at `0` extra Keccak/NTT), gate on FIPS 204 KAT + CryptoKit diff + ASan. |
| **BS-10** (P-256/P-384 split drift & C11 strict-aliasing UB) | **MEDIUM** | Confirmed `c11_expr.al` has no `memcpy` load-widening path yet; raw pointer cast would trip UBSan. | Pass 3 §3.1 + Algorithm B Rev 2 + P0-3/P1-9: Wycheproof + CryptoKit diff + ASan/UBSan on both curves; lower widened loads via `memcpy(&v, buf + off, 8)` in `c11_expr.al`. |
| **BS-11** (`ReplayWindow` abstract vs concrete 32-word ring TLA+/Z3 proof) | **MEDIUM** | Confirmed `std/crypto/replay.al:47-100` uses 32-word `(counter >> 6) & 31` ring with `delta >= 2048` (reproduced live replay of `63` after `2048`). | Pass 3 §3.1 + Algorithm C Rev 2 + P0-1: `delta >= 1984`, concrete 32-word ring `(c >> 6) & 31` TLA+/Z3 proof + stateful `Set<u64>` oracle including `highest == 0, counter == 0`. |

**Residual Blind Spots:** `0` — **SIGNED OFF by `thread-20` (Round 2)** *(implementation note: `maxStackBytes` prologue decoder must handle all 3 macOS ARM64 frame shapes, including `MOVZ/MOVK X9 + BL ___chkstk_darwin + SUB SP, SP, X9` for frames `>= 4096 B`!)*.

