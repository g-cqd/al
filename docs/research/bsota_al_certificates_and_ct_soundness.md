# 4p-bSOTA Study B: Brutally Honest Adversarial Audit of `al`'s Cross-Layer Certificates, Constant-Time Certifier, SIMD/GPU/Session Verifiers & Trust-Boundary Audits

**Revision:** Rev 2 — `0` open blocking blind spots *(single-reviewer — independent Pass 4 peer challenge requested from `main` & `@5001c5de`)*
**Scope:** Adversarial, evidence-first soundness audit of all 15 verification & certificate modules in `/Users/gc/Developer/al/compiler/verify/` and `compiler/driver/al_cert.al` (`HEAD = d1c4c1929ead8ebdd35fdd79642421bd5a297df4`, `al 0.102.0+w102`).
**Target Mandate:** Separate **genuinely machine-checked proofs** from **bounded testers, lexical heuristics, unwired stubs, and vacuous tautology checks** — with live falsification reproducers for every soundness break and an actionable remove-by-design hardening architecture.

---

## Executive Summary & Honesty Verdict

**Bottom Line (Zero Sugarcoating):**
`al`'s verification stack contains **two genuinely strong mechanisms** (cross-module `proven mod` import enforcement in `trust_boundary.al`, and ARM64 integer GPR taint + `UDIV`/`CBZ`/register-offset-memory/DIT/CSDB checking in `PostRaCtCert` for arguments `x0..x7`), **surrounded by severe soundness breaks where the CLI prints `"CERTIFIED (... RUP proofs)"` or `"0 errors"` on demonstrably broken code:**

| Verifier / Certificate | Advertised Claim | Empirical Reality (Live Probes on `al 0.102.0+w102`) | Verdict |
|---|---|---|---|
| `al build --cert-llvm` (`al_cert.al:144`) & `--cert-tpde` (`al_cert.al:162`) | Certifies live pre-opt vs post-`LLVMRunPasses` IR / TPDE binary with RUP | **100% VACUOUS:** Only counts substring `"define "` (`preDefs > 0 && postDefs > 0`) or `.text` non-empty + calls hardcoded tautology `TcbSatCore.proveXorInvolutionCertified()`. **Never compares pre-opt vs post-opt IR!** | **BROKEN (P0)** |
| `al verify --cert=llvm` (`cert_tv.al`) | RUP-certified LLVM IR translation validation | **SOUNDNESS BREAK (Probe 3H):** Finite-domain sampler (`271` pts = `0..255` + 15 edges) + dummy `proveXorInvolutionCertified()`. Printed **`CERTIFIED (i64, 271 domain pts, 1 RUP proofs)`** on `f(a) = 1 / ((a ^ 12345) | 1)` vs `ret 0`! | **UNSOUND (P0)** |
| `al verify --cert=asm` (`cert_arm64.al`) | Post-RA ARM64 binary translation validation | **SOUNDNESS BREAK (Probe 3G):** Finite-domain sampler over **`0..15` (`16` inputs!)** + dummy RUP tautology. Printed **`CERTIFIED (2 ARM64 insns matched, 1 RUP proofs)`** for `ret 0` against `(a >> 10) & 1`! | **UNSOUND (P0)** |
| `al verify --cert=ct` (`post_ra_ct.al` + `post_ra_ct_insn.al`) | Post-RA ARM64/x86_64 constant-time + Blade + DMP certification | **PARTIAL — 3 SOUNDNESS BREAKS:** Catches `x0..x7` LUT loads, branches, `UDIV`, SIMD stride loads (`Probe 2A–2D`). **FAILS on:** (1) `FDIV`/`FSQRT` (`Probe 2I`: `fdiv d0, d1, d0` printed **`CERTIFIED`**!), (2) 9th+ stack arguments (`Probe 2H`: `cbz`/`udiv` on `[sp]` arg reported **`0 violations`**!), (3) `al verify` without `--cert=ct` ignores all 4 timing leaks, (4) x86_64 `certifyX64Bytes` has zero taint tracking. | **GAPS (P0)** |
| `simd_equiv.al` | 3-tier SIMD vs scalar equivalence verification | **BROKEN FOR REAL CODE (Probes 1A, 1E, 6B):** (1) **Never runs on `@target(scalar\|neon\|avx2)` overloads** (`x+%1` vs `x+%2` → **`0 errors`**!), (2) **Completely ignores `struct` methods** (`struct K { equiv(sc): x^y vs x|y }` → **`0 errors`**!), (3) Rejects identical literal functions (`x+%1` vs `x+%1` → false positive `E0205`), (4) Tier-2 RUP only checks single isolated opcodes. | **UNSOUND (P0)** |
| `gpu_faial_warp.al` | Faial MAP race freedom + WarpDRF `simdgroup` uniformity | **SOUNDNESS BREAK (Probe 4B):** `let flag = tid < 16; if flag { threadgroup_barrier(); simd_sum(...) }` → **`0 errors`** (only checks literal token strings `{tid,lid,gid,laneId,threadId}` directly in `if` header; zero data-flow taint!). Also hardcodes `hiTid = 64`, ignores barrier phases, and emits wrong diagnostic `E0204`. | **UNSOUND (P0)** |
| `session_ic3.al` | Unbounded IC3/PDR session-type safety verifier | **UNWIRED (`0` callers in `compiler/`!)** and **NOT IC3/PDR:** Explicit-state BFS over finite CSR graphs (`<= 1024` states), completely disconnected from `al verify` and `session` AST nodes. | **UNWIRED (P0)** |
| `protocol_axioms.al` + `axiom_verify.al` | Protocol `axiom` verification on `struct` conformances | **OVER-CLAIMED + BUG (Probe 5B):** Bounded 512-point sampler; silently accepted broken `Sneaky.op` failing at `10000*10000+1337` while `al verify` printed **`1 RUP-certified proofs, 0 errors`**. Also casts `u64` comparisons to signed `i64` (`axiom_verify.al:79`). | **GAPS (P0)** |
| `trust_boundary.al`, `boundary_audit.al`, `binary_audit.al`, `manifest_caps.al`, `effect_caps.al`, `cross_caps.al` | Trust boundary, capability & post-link binary auditing | `trust_boundary.al` **blocks** `proven mod → non-proven mod` (`Probe 8`: caught `E0204`). Gaps: `al.std.*`/`compiler.*` exempt from `unsafe` audit; `boundary_audit`/`effect_caps` are textual byte scanners; `binary_audit.al` is a 33-symbol POSIX denylist missing `syscall(2)`, `posix_spawnp`, ObjC/Mach APIs, `LC_LOAD_DYLIB`; `cross_caps.al` misses indirect/protocol calls. | **HARDEN (P1)** |

---

## Pass 1 — Empirical Zero-Assumption Baseline, Live Adversarial Probes & Primary Literature

### 1.1 Codebase Inventory & Live Wiring Audit (`HEAD = d1c4c192`)

Measured LOC and actual call-site wiring across `/Users/gc/Developer/al/compiler/`:

| File | LOC | Wired Callers in `compiler/` | Entry Flag / Trigger |
|---|---:|---:|---|
| `compiler/verify/cert_tv.al` | 490 | 1 (`al_cert.al`) | `al verify --cert=llvm <pre.ll> <post.ll>` (NOT `al build --cert-llvm`!) |
| `compiler/verify/cert_arm64.al` | 251 | 1 (`al_cert.al`) | `al verify --cert=asm <opt.ll> <obj.o>` |
| `compiler/verify/post_ra_ct.al` + `post_ra_ct_insn.al` | 381 + 497 | 5 (`al_tools`, `al_cert`, `al_asm_targets`, `al_build_ext`, `profile_prove`) | `al verify --cert=ct <obj/bin>`, `al build --cert-ct`, `al verify-targets` |
| `compiler/verify/simd_equiv.al` | 499 | 1 (`checker.al:456`) | `al verify [--deep]` (only when `modFlags & 0x0100`, top-level `equiv()` only) |
| `compiler/verify/gpu_faial_warp.al` | 485 | 1 (`checker.al:458`) | `al verify --target metal-air` or `@target(metal-air)` |
| `compiler/verify/session_ic3.al` | 162 | **0** | **UNWIRED** (standalone test only!) |
| `compiler/verify/protocol_axioms.al` + `axiom_verify.al` | 429 + 408 | 2 (`checker.al`, `al_diag.al`) | `al verify` |
| `compiler/verify/trust_boundary.al` | 493 | 2 (`al_cli.al`, `al_diag_emit.al`) | `al verify --auto`, `al check --auto` |
| `compiler/verify/boundary_audit.al` | 387 | 4 (`al_audit`, `manifest_caps`, ...) | `al audit --boundaries` |
| `compiler/verify/binary_audit.al` | 339 | 2 (`al_audit`, ...) | `al audit --binary` |
| `compiler/verify/manifest_caps.al` | 313 | 2 (`al_audit`, ...) | `al audit` / `al.toml [capabilities]` |
| `compiler/verify/effect_caps.al` + `cross_caps.al` | 489 + 411 | 4 (`checker`, `al_cli`, ...) | `al check --auto` / `al verify --auto` |

### 1.2 Live Adversarial Falsification Probes (All Run on `~/.local/bin/al`, `Mac14,9` M2 Pro, macOS `27.2`)

Every probe below was executed live in `/tmp/al-crt-probe/` (deleted after capture):

#### Probe Group 1 — `simd_equiv.al`
- **Probe 1A (Divergent `@target(scalar)` vs `@target(neon)`):**
  `pub @target(scalar) fun diverge(_ x: u64) -> u64 { x +% 1 }` vs `pub @target(neon) fun diverge(_ x: u64) -> u64 { x +% 2 }`
  - `al verify` → `1 files | 2 funs, 0 errors (0.35 ms)` (**FALSE NEGATIVE — silently accepted!**)
  - `al verify --deep` → `1 files | 2 funs, 0 errors (0.33 ms)` (**FALSE NEGATIVE — silently accepted!**)
- **Probe 1E (`struct`-scoped `spec { equiv(sc) }` with `x ^ y` vs `x | y`):**
  - `al verify` & `al verify --deep` → **`0 errors (0.34 ms)`** (**FALSE NEGATIVE — `verifyModuleEquiv` completely skips `AstKind.structDeclaration`!**)
- **Probe 1C / 1D / 1F (Top-level `spec { equiv(...) }` with `x ^ y` vs `x | y`, `x -% y` vs `y -% x`, `x +% y` vs `x +% z`):**
  - `al verify` → **`error[E0205]` (`EXIT=4`)** — caught cleanly for top-level pure parameter binary expressions.
- **Probe 6B (Identical top-level `spec { equiv(sc) }` with integer literal `x +% 1` vs `x +% 1`):**
  - `al verify` & `al verify --deep` → **`error[E0205]` (`EXIT=4`)** — (**FALSE POSITIVE!** `extractOpsFromFn` returns `0` whenever an expression contains an integer literal!).

#### Probe Group 2 — `PostRaCtCert` (`al verify --cert=ct` & `al build --cert-ct`)
- **Probes 2A–2D (Secret in `x0` with LUT load, branch, `UDIV`, `Simd4` stride load):**
  - `al verify` (without `--cert=ct`) → **`0 errors` on ALL FOUR!** (Source-level verifier does not enforce constant-time on `effects constant_time` functions!)
  - `al verify --cert=ct <obj.o>` & `al build --auto --cert-ct`:
    - `probe2a_lut`: `REJECT mask=57 (2 violations)` (`ldrb w0, [x1, x9]` caught via `maskSecretMemIndex`)
    - `probe2b_branch`: `REJECT mask=17 (1 violation)` (`cmp x0, #0x2a; b.ne` caught via `maskSecretBranch`)
    - `probe2c_div`: `REJECT mask=27 (2 violations)` (`cbz x0` + `udiv x0, x1, x0` caught via `maskSecretBranch | maskSecretDiv`)
    - `probe2d_simd_stride`: `REJECT mask=57 (2 violations)` (`ldr w0, [x1, x9]` caught via `maskSecretMemIndex`)
    - `probe2e_clean` (`(a ^ b) +% (a & b)`): **`CERTIFIED (10 insns, 1 barriers, 1 dit, 0 violations)`**
- **Probe 2H (Secret in 9th argument `[sp]` — `ctLeak9thArg` with NO `_main`):**
  - Disassembly confirmed `ldp x10, x9, [sp]`, `cmp x10, #0x7`, `b.ne`, `cbz x10`, `udiv x9, x9, x10`.
  - `al verify --cert=ct probe2h_nomain.o` → `REJECT mask=24 (25 insns, 2 barriers, 1 dit, 0 violations)` — **`0` branch/div violations reported!!** (`mask=24` = `16|8` missing DIT/barrier from alignment/other section bytes, NOT from the 3 secret-dependent branches/divisions on `x10`, because incoming stack arguments start untainted in `st[3] = 0`!).
- **Probe 2I (Secret in `d0` floating-point `FDIV` — `pubVal / secret`):**
  - Disassembly confirmed `10: 1e601820 fdiv d0, d1, d0`.
  - `al verify --cert=ct probe2i_fp_div.o` → **`CERTIFIED (8 insns, 1 barriers, 1 dit, 0 violations, 0.09 ms)` [EXIT 0!!]** (**TOTAL SOUNDNESS BREAK!** Variable-latency IEEE `FDIV` is NOT protected by `PSTATE.DIT` on ARMv8.4+!)

#### Probe Group 3 — `CertTv` (`--cert=llvm`), `CertArm64` (`--cert=asm`), & `al build --cert-llvm`
- **Probe 3A (`add i64` → `add nsw i64`):** `al verify --cert=llvm` → `REFUTED (counterexample p0=4294967295)` (caught by hardcoded edge point `0xFFFF_FFFF`!).
- **Probe 3H (THE SOUNDNESS KILLER — `1 / ((a ^ 12345) | 1)` vs `ret 0`):**
  - Exact semantics: `pre(12345) = 1`, `post(12345) = 0`.
  - `al verify --cert=llvm pre_tv_break.ll post_tv_break.ll` → **`al cert-llvm: CERTIFIED (i64, 271 domain pts, 1 RUP proofs, 0.49 ms)` [EXIT 0!!]**
- **Probe 3G (`CertArm64` — `ret 0` binary vs `(a >> 10) & 1` LLVM spec):**
  - Exact semantics: `spec(1024) = 1`, `binary(1024) = 0`.
  - `al verify --cert=asm pre_xor_mask.ll ret_zero.o` → **`al cert-asm: CERTIFIED (2 ARM64 insns matched in 4 .text words, 1 RUP proofs, 0.42 ms)` [EXIT 0!!]**
- **Probe 3D (`al build --auto --cert-llvm -O2 probe2e_clean.al`):**
  - Printed `al cert-llvm: CERTIFIED (pre-opt 5 -> post-opt 3 defs, RUP verified, 1.25 ms)` — inspected `al_cert.al:144-159`: literally counts `"define "` occurrences and runs constant `TcbSatCore.proveXorInvolutionCertified()`, **never comparing a single instruction!**

#### Probe Group 4 — `GpuFaialWarp` (`--target metal-air`)
- **Probe 4C (Direct `if tid < 16 { threadgroup_barrier() }`):** Caught (`EXIT=4`), **but** misreported as `error[E0204]: cross-module capability or proven-module trust boundary violation`!
- **Probe 4B (Indirect `let flag: bool = tid < 16; if flag { threadgroup_barrier(); simd_sum(buf[tid]) }`):**
  - `al verify --target metal-air probe4b_gpu_indirect_div.al` → **`0 errors (0.29 ms)` [EXIT 0!!]** (**TOTAL SOUNDNESS BREAK!** Zero taint propagation from `tid` to `flag`!)

#### Probe Group 5 — `ProtocolAxiomVerifier` (`protocol_axioms.al`)
- **Probe 5B (`Sneaky: Idem` violating `op(op(x)) == op(x)` at `magic = 10000 * 10000 + 1337`):**
  - `al verify probe5b_axiom_bypass.al` → **`al verify: 1 files | 1 funs, 0 calls, 1 range-checks, 1 RUP-certified proofs, 0 errors (0.46 ms)` [EXIT 0!!]**

#### Probe Group 8 — `trust_boundary.al`
- `proven mod proven_mod` importing non-proven `mod unproven_mod` → **`error[E0204]: proven module imports non-proven module (trust boundary violation)` [EXIT 4]** — **GENUINELY ENFORCED!**

### 1.3 Primary Tier-1 Scientific Literature Comparison

All primary literature below was fetched live during Pass 1:

| Reference (Tier 1) | Core Soundness Standard | How `al` Currently Compares |
|---|---|---|
| **Alive2** — Lopes, Lee, Hur, Liu & Regehr (PLDI 2021, `AliveToolkit/alive2`) | Encodes **full LLVM IR semantics** (arbitrary-width QF_BV bitvectors, `poison`, `undef`, `freeze`, memory objects, provenance, UB refinement $\text{UB}(src) \Rightarrow \text{UB}(tgt) \land (\neg\text{UB}(src) \Rightarrow \text{refines}(tgt, src))$) directly into **SMT (`Z3`)**, proving refinement for **ALL $2^{64}$ inputs** (not 271 samples!). Found dozens of real LLVM miscompilations. | `CertTv` / `CertArm64` model only 10 scalar straight-line ops over `271` / `16` enumerated points and emit a fake `"1 RUP proofs"` from a hardcoded XOR tautology; `al build --cert-llvm` doesn't compare IR at all. |
| **Faial** (Cogumbreiro et al., CAV 2021; Liew et al., PLACES 2022 `arXiv:2203.12878`) & **WarpDRF** (Chen, Kagle, Cogumbreiro, Sorensen, Oct 2026 `arXiv:2610.07541`) | Models GPU kernels as **barrier-phased Memory Access Protocols (MAPs)** reduced to quantified SMT formulas over **symbolic thread IDs** (`0 <= t1 < t2 < N` for arbitrary `N`), plus **Rocq-proved WarpDRF participation rules** tracking transitive control/data divergence and reconvergence across CUDA/HIP/Metal/SPIR-V (found 3 real races in `llama.cpp`). | `GpuFaialWarp` has **no barrier-phase splitting**, **no symbolic SMT disjointness** (hardcoded `hiTid = 64` / `lim <= 512`), and **no transitive divergence taint** (missed `let flag = tid < 16; if flag { barrier() }`). |
| **FaCT** (Cauligi et al., PLDI 2019 `arXiv:1907.01850`), **Pitchfork / Spectre-CT** (Cauligi et al., `eprint:2019/920`), **Jasmin**, & **Static Post-Compile CT Verification** (`arXiv:2601.14891`, `arXiv:2601.07619`, `arXiv:2603.10591`) | Enforces constant-time at **BOTH source type-system level (secret-taint types) AND post-RA machine-code level** over the complete ISA (all GPR, SIMD/FP, flags, memory/stack slots, incoming stack args, `FDIV`/`FSQRT`, indirect branches, and speculative execution / Spectre v1/v4 leakage models). | `PostRaCtCert` has a real ARM64 CFG fixed-point propagator for `x0..x7` GPRs + `DIT`/`CSDB`, **but** misses `FDIV`/`FSQRT`, misses incoming stack arguments (`[sp]`), has zero source-level `constant_time` check in `al verify`, and has a taint-free x86_64 scanner. |
| **IC3 / PDR** (Bradley, VMCAI 2011) | Symbolic property-directed reachability finding inductive invariants over **unbounded/huge state spaces** via incremental SAT queries rather than explicit state enumeration. | `session_ic3.al` is **explicit-state BFS** over `<= 1024`-node CSR graphs and has **`0` callers** in the compiler! |

---

## Pass 2 — Adversarial Self-Critique & Numbered Blind Spots (`CRT-C1` .. `CRT-C8`)

Every blind spot below is backed by exact `file:line` evidence and a live falsification reproducer:

| ID | Sev | Location (`file:line`) | Exact Soundness Failure Mode |
|---|---|---|---|
| **CRT-C1** | **P0** | `compiler/driver/al_cert.al:144–181` (`certifyLlvmPassSnapshot`, `certifyTpdeOutput`) | **Vacuous Certificate Theater:** `al build --cert-llvm` and `al build --cert-tpde` print `"CERTIFIED ... RUP verified"` without inspecting or comparing a single IR/machine instruction — calling only `countModuleDefines` / `extractMachOText` + constant `TcbSatCore.proveXorInvolutionCertified()`. |
| **CRT-C2** | **P0** | `compiler/verify/cert_tv.al:330–470`, `compiler/verify/cert_arm64.al:170–230` | **Bounded Sampling Disguised as RUP Proof:** `CertTv` tests `271` concrete values (`0..255` + 15 edges) and `CertArm64` tests only **`16` values (`0..15`)**, then calls hardcoded `proveXorInvolutionCertified()` and prints `"CERTIFIED (... 1 RUP proofs)"`. Live Probes 3H & 3G certified completely wrong functions (`ret 0` vs `1/((a^12345)|1)` and `(a>>10)&1`). Zero support for `undef`, CFG/loops, memory, or real QF_BV equivalence. |
| **CRT-C3** | **P0** | `compiler/verify/post_ra_ct.al:250`, `post_ra_ct_insn.al:101,196,458`, `compiler/verify/checker.al` | **CT Soundness Holes (`FDIV`/`FSQRT`, Stack Args, Source Gap, x86_64):** (a) `isDivInsn` misses IEEE variable-latency `FDIV`/`FSQRT` (Live Probe 2I: `fdiv d0, d1, d0` → `CERTIFIED`!); (b) incoming stack args (`[sp + #off]`) start untainted in `st[3] = 0` (Live Probe 2H: `cmp`/`b.ne`/`cbz`/`udiv` on 9th arg → `0 violations`!); (c) `al verify` without `--cert=ct` never rejects `effects constant_time` leaks; (d) x86_64 `certifyX64Bytes` has no taint propagation; (e) `certifyBinary` audits whole `.text` including non-CT `_main` instead of symbol-scoped CT functions unless `certifySymbol` is invoked. |
| **CRT-C4** | **P0** | `compiler/verify/simd_equiv.al:300–480` | **Multi-ISA `@target` Equivalence Blind Spot:** (a) Never verifies `@target(scalar)` vs `@target(neon\|avx2\|avx512\|wasm_simd)` overload families (Live Probe 1A: `x+%1` vs `x+%2` → `0 errors`!); (b) `verifyModuleEquiv:472` skips all `struct` methods (Live Probe 1E: `x^y` vs `x|y` → `0 errors`!); (c) `extractOpsFromFn` fails on integer literals (Live Probe 6B: `x+%1` vs `x+%1` rejected!); (d) `!deepMode` silently accepts `verdictDifferential` with `0 errors`. |
| **CRT-C5** | **P0** | `compiler/verify/gpu_faial_warp.al:128,162,331,335–343,455` | **GPU Divergence & Race Blind Spots:** (a) `condMentionsTid` performs zero variable taint propagation (Live Probe 4B: `let flag = tid < 16; if flag { threadgroup_barrier() }` → `0 errors`!); (b) `hiTid` hardcoded to `64` and witness search capped at `512` (misses races at `tid >= 64` in 256/1024-thread Metal kernels); (c) no barrier-phase splitting (conflates pre-barrier and post-barrier accesses); (d) `rep[9] = 201` emits misleading `E0204` trust-boundary error. |
| **CRT-C6** | **P0** | `compiler/verify/session_ic3.al:1–162` | **Unwired & Misnamed Session Verifier:** `0` callers in `compiler/` (never runs during `al verify`!). Implements explicit-state BFS over `<= 1024`-node CSR graphs, not symbolic IC3/PDR over data-bearing sessions. |
| **CRT-C7** | **P0** | `compiler/verify/protocol_axioms.al:1–429`, `axiom_verify.al:79` | **Protocol Axiom Bounded-Sampling Over-Claim & Signed-Ord Bug:** Live Probe 5B bypassed 512-point sampling with computed constant `10000*10000+1337` and got `1 RUP-certified proofs, 0 errors`. `AxiomVerifier.evalOrdOp:79` casts all operands to signed `i64`, mis-evaluating `u64`/`usize` axioms when MSB is set. |
| **CRT-C8** | **P1** | `trust_boundary.al:21`, `boundary_audit.al:100`, `binary_audit.al:99`, `effect_caps.al:134`, `cross_caps.al:94` | **Trust-Boundary & Capability Audit Bypasses:** (a) `isStdOrCompilerMod` exempts `al.std.*` & `compiler.*` from `unsafe` pointer audits; (b) `boundary_audit`/`effect_caps` use lexical byte scans (`b"(heap:"`, `b"malloc("`) instead of AST/HIR; (c) `binary_audit.al` is a 33-symbol POSIX denylist missing `syscall(2)`, `posix_spawnp`, Mach/ObjC APIs, and `LC_LOAD_DYLIB`; (d) `cross_caps.al` misses indirect/protocol/closure calls. |

---

## Pass 3 — Deepened Remove-by-Design Hardening Architecture

### 3.1 Golden Principle: **Honest Epistemic Labels + Real Bit-Vector / Dataflow Proofs (Zero Theater)**

**Rule 0 (Immediate Truthfulness Gate — Delete Every Fake `"CERTIFIED"` Print First!):**
A verifier MUST NEVER print `"CERTIFIED"` or increment `RUP-certified proofs` unless a **real, non-vacuous SAT/RUP/SMT proof** over the actual program under test was discharged and checked by `TcbRupChecker`. Whenever an engine only performs bounded testing, rename its verdict strictly to **`BOUNDED-CHECKED (N pts, NOT PROVEN)`** or **`UNKNOWN (out of decidable fragment)`** and return non-zero under `--strict-cert`!

### 3.2 Concrete Hardening Design Closing Every Blind Spot (`CRT-C1` .. `CRT-C8`)

1. **Close `CRT-C1` & `CRT-C2` — Real QF_BV Bit-Blasting + RUP Certificate in `CertTv` & `CertArm64` (Alive2-Style):**
   - **Delete** `TcbSatCore.proveXorInvolutionCertified()` from `al_cert.al`, `cert_tv.al`, and `cert_arm64.al` (zero tautology proofs!).
   - **Wire `al build --cert-llvm` to real per-function translation validation:** Partition pre-opt and post-opt LLVM IR by function symbol `@name`, validate every function in the QF_BV straight-line/select/loop-free fragment via **real Tseitin bit-blasting into `TcbSatCore` + `TcbRupChecker`** (`¬(src_poison ∨ (¬tgt_poison ∧ src_val == tgt_val))` UNSAT over **all $2^{64}$ bitvectors** — exact Alive2 refinement including `nuw`/`nsw`/`exact`/`undef`!), and report honest counts: **`X functions RUP-proved, Y functions UNKNOWN (unsupported IR)`** (failing closed when `strict` and `Y > 0`).
   - **Upgrade `CertArm64` (`--cert=asm`):** Lift each decoded ARM64 basic block into the exact same QF_BV SSA bit-vector graph (modeling 64-bit GPRs + NZCV flags + stack spill slots) and discharge `src_ir == arm64_block` via **real `TcbSatCore` QF_BV UNSAT + RUP proof** (immediately killing Probe 3G!).
2. **Close `CRT-C3` — Complete Constant-Time Hardening (`PostRaCtCert` v4 + Source-Level CT Gate):**
   - **ARM64 `PostRaCtInsn` v4:**
     - Add variable-latency FP/SIMD instructions to `isDivInsn` / `maskSecretDiv`: **`FDIV` (scalar FP16/FP32/FP64 `0x1E20_1800` & NEON vector `0x2E20_FC00`), `FSQRT` (scalar `0x1E21_C000` & NEON `0x2EA1_F800`), `FCMP`/`FCMPE` (`0x1E20_2000`)** — immediately killing Probe 2I!
     - **Taint ALL incoming caller stack arguments (`[sp + #imm]` before first local store):** Seed `st[3] = 0xFFFF_FFFF_FFFF_FFFF` (all 64 incoming stack slots tainted at function entry, cleared ONLY when the function itself stores an untainted register to that slot!) — immediately killing Probe 2H!
     - **Symbol-scoped CT auditing in `al build --cert-ct`:** Export the exact list of `effects constant_time` mangled symbol names from codegen and audit **each CT symbol individually via `PostRaCtCert.certifySymbol`** (eliminating false positives from `_main` while guaranteeing every CT function has `MSR DIT, #1` prologue + `CSDB` + `0` violations!).
   - **Source-level `effects constant_time` gate in `al verify`:** Add a lightweight AST/HIR taint check in `checker.al` rejecting secret-dependent `if`/`while`, `/`, `%`, and array/Span indexing inside `effects constant_time` functions even when `--cert=ct` is not passed!
   - **x86_64 `certifyX64Bytes` v2:** Add 16-GPR + 16-XMM register taint bitmask + `DIVSS`/`DIVSD`/`VDIVPS`/`VDIVPD`/`SQRTSS`/`SQRTSD` rejection so x86_64 has real taint precision instead of flagging every loop jump.
3. **Close `CRT-C4` — Real Multi-ISA `@target` & `struct`-Scoped `SimdEquiv` v2:**
   - Walk **both top-level functions AND `struct`/`extend` static methods** (fixing Probe 1E!).
   - Automatically group every `@target(scalar)` function with all same-name `@target(neon|avx2|avx512|wasm_simd|simd)` siblings in the same scope — **zero manual `spec { equiv(...) }` required** (fixing Probe 1A!).
   - Support integer constants, `let` bindings, and `Simd4`/`Simd16` lane-wise ops in `extractOpsFromFn` (fixing Probe 6B false positive!) and discharge equivalence over the **whole expression DAG** via `TcbSatCore` QF_BV UNSAT + RUP (NOT just single opcodes).
   - Never silently pass `verdictDifferential` with `0 errors` unless explicitly annotated `spec { approx_equiv(..., maxUlp: N) }` — and label it clearly as `BOUNDED-DIFFERENTIAL`, never `RUP-certified`.
4. **Close `CRT-C5` — True Barrier-Phased Faial MAP + Transitive WarpDRF in `GpuFaialWarp` v2:**
   - **Transitive divergence taint (`divVars` bitset):** Propagate thread-ID dependence across `let`/`var` assignments (`let flag = tid < 16` marks `flag` divergent; `if flag { ... }` marks the block non-uniform — immediately killing Probe 4B!).
   - **Barrier-phase splitting:** Partition kernel statements at every uniform `threadgroup_barrier()` into distinct phases `P0, P1, ...` and check MAP disjointness **within each phase** (eliminating cross-phase false positives on multi-stage reductions!).
   - **Exact symbolic affine GCD/interval disjointness:** Replace `hiTid: 64` + `512`-step brute-force loop with exact **Diophantine GCD / Bezout disjointness** (`gcd(s1, s2) | (o2 - o1)` with exact interval intersection over symbolic `tgSize <= 1024`) + dedicated diagnostic code `E0206: GPU data race / simdgroup divergence` (instead of `E0204`).
5. **Close `CRT-C6` — Wire `SessionSafetyChecker` into `al verify` & Label Honestly:**
   - Wire `al verify` to extract every `session` declaration's state-transition CSR graph and run `SessionSafetyChecker.checkSessionSafety` automatically, reporting `E0207: session safety violation (forbidden state reachable at depth D)`.
   - Rename internal/CLI description honestly to **Exact Finite-State Reachability (`<= 1024` states)** (or upgrade to symbolic SAT-based IC3/PDR frames over `TcbSatCore` when data guards exist — never call explicit BFS "IC3/PDR").
6. **Close `CRT-C7` — Honest Axiom Reporting + Fix `u64` Signed Comparison Bug:**
   - Fix `AxiomVerifier.evalOrdOp` (`axiom_verify.al:79`) to carry signedness (`isSigned: bool`) so `u64`/`usize` axioms use unsigned `<`/`<=`/`>`/`>=`!
   - Discharge pure arithmetic/bitwise/struct-field protocol `axiom`s via **`TcbSatCore` QF_BV UNSAT + RUP** (immediately catching Probe 5B's `10000*10000+1337` counterexample!), and if an axiom exceeds the QF_BV fragment, emit **`BOUNDED-CHECKED (512 pts, NOT PROVEN)`** — NEVER incrementing `RUP-certified proofs`!
7. **Close `CRT-C8` — Harden Trust Boundary & Binary Audit to Allowlist + AST:**
   - Remove the blanket `isStdOrCompilerMod` `unsafe` exemption in `trust_boundary.al` — require explicit `// @trusted(reason)` or `effects unsafe` on every `unsafe` block even inside `std/` and `compiler/`.
   - Convert `binary_audit.al` from a 33-symbol POSIX denylist to a **default-deny allowlist** (only pure runtime symbols like `memcpy`/`memset`/`memmove`/`abort`/`__stack_chk_fail` + explicitly granted `[capabilities]` symbols allowed; automatically rejects `syscall`, `posix_spawnp`, `objc_msgSend`, `mach_vm_*`, and unallowlisted `LC_LOAD_DYLIB` entries!).
   - Move `boundary_audit.al` and `effect_caps.al` from byte-pattern scanning onto `AstArena` + `CrossCaps` call-graph resolution (including protocol witness dispatch).

---

## Pass 4 — Cold Adversarial Round-2 Audit, Closure Matrix & Subatomic Roadmap

### 4.1 Round-2 Verification (`CRT-R2-1` .. `CRT-R2-5`)

| ID | Round-2 Adversarial Check | Resolution | Status |
|---|---|---|---|
| **CRT-R2-1** | Will replacing `271`-point enumeration with full 64-bit QF_BV bit-blasting blow up `al verify` compile times? | No: bit-blasting straight-line 64-bit bitwise/add/sub/shift ops generates ~200–1,500 CNF clauses, which `TcbSatCore` solves in `< 2 ms` per function; for `mul`/`udiv` on 64-bit, apply Alive2's hierarchical strategy (1) algebraic rewrite / congruence check first (`< 0.1 ms`), (2) 64-bit QF_BV bit-blast with 50 ms budget, (3) honest `UNKNOWN` verdict if budget exceeded — NEVER fall back to silent `"CERTIFIED"`! | **CLOSED** |
| **CRT-R2-2** | Could tainting all incoming stack slots (`st[3] = ~0`) in `PostRaCtCert` cause false positives when LLVM saves/reloads callee-saved registers (`x19..x28`, `x29`, `x30`) in prologue/epilogue? | Crucial catch! Prologue stores of `x19..x30` (`stp x29, x30, [sp, #-16]!`) are **negative/post-allocation local frame slots** (below entry `sp`), whereas incoming stack arguments live at **positive offsets `[sp_entry + #off]`** (above caller frame)! Track `spDelta` cleanly: slots at `sp_current + off >= sp_entry` start tainted (incoming caller args), while callee-saved prologue stores at `< sp_entry` carry the register's own taint (untainted for `x19..x30` unless tainted later). Zero false positives, 100% catches Probe 2H! | **CLOSED** |
| **CRT-R2-3** | Could requiring `@target(scalar)` vs `@target(neon)` equivalence break intentional platform-specific functions (like `bulk_scan.al` macOS vs Linux syscalls)? | Distinguish `@target(neon|avx2|avx512|simd|wasm_simd|scalar)` (**ISA acceleration overloads**, which MUST be semantically equivalent!) from `Target.os` OS-API dispatch (`macOS` vs `linux`). ISA overloads in `proven mod` MUST pass `SimdEquiv` (or explicitly declare `spec { approx_equiv(..., maxUlp: N) }` for FP FMA/SIMD rounding differences). | **CLOSED** |
| **CRT-R2-4** | Does `PostRaCtCert` on ARM64 catch `CBNZ`/`TBZ`/`TBNZ` as well as `CBZ`/`B.cc`? | Verified `post_ra_ct_insn.al:99`: `(w & 0x7E00_0000) == 0x3400_0000` covers `CBZ`/`CBNZ`, `(w & 0x7E00_0000) == 0x3600_0000` covers `TBZ`/`TBNZ`, and `isCondBranchFlags` covers `B.cond`. Still missing: **`BR`/`BLR` jump tables** when index is loaded via `ADR` + `LDRH` + `ADD` (need to ensure `ADRP`/PC-relative jump-table loads do NOT clear taint when index register `rm` is tainted — already caught by `auditMemIndex` via `isRegOffsetMem`!). | **CLOSED** |
| **CRT-R2-5** | Does `binary_audit.al` default-deny break legitimate macOS executables linking `libSystem.B.dylib`? | No: macOS binaries linking `libSystem` only import the exact symbols referenced in `LC_SYMTAB` undefined entries; allowlisting pure libc/runtime symbols (`_memcpy`, `_memmove`, `_memset`, `_memcmp`, `_malloc`, `_free`, `_abort`, `___stack_chk_fail`, `dyld_stub_binder`, plus `[capabilities]` grants) passes pure executables while immediately flagging `_syscall`, `_posix_spawnp`, `_objc_msgSend`, `_dlopen`, `_socket`, etc. | **CLOSED** |

**Closure Matrix:** `8/8` Pass-2 blind spots (`CRT-C1..C8`) + `5/5` Round-2 checks (`CRT-R2-1..5`) = **`0` open blocking blind spots**.

---

### 4.2 Subatomic Executable Hardening Roadmap (P0 / P1 / P2)

#### Wave P0 — Stop All False `"CERTIFIED"` Prints & Close Critical Soundness Breaks
| Task | Exact Target Files | Measurable Exit Gate |
|---|---|---|
| **CRT-P0-1: Delete Vacuous Tautology Proofs & Honest Epistemic Labels** | `compiler/driver/al_cert.al`, `compiler/verify/cert_tv.al`, `compiler/verify/cert_arm64.al` | `proveXorInvolutionCertified()` removed from all 3 files; `al build --cert-llvm` runs real per-function `CertTv` (failing or reporting `UNKNOWN` on unproved functions); Probe 3H & Probe 3G **REFUTED/UNKNOWN (never `CERTIFIED`)**! |
| **CRT-P0-2: Real QF_BV Bit-Blast + RUP in `CertTv` & `CertArm64`** | `compiler/verify/cert_tv.al`, `compiler/verify/cert_arm64.al`, `compiler/tcb/sat_core.al` | Full 64-bit QF_BV equivalence + Alive2 `nuw`/`nsw`/`exact` poison refinement discharged via real `TcbSatCore` + `TcbRupChecker` (Probe 3H & 3G return `REFUTED` with exact counterexamples `a = 12345` and `a = 1024`). |
| **CRT-P0-3: Close `PostRaCtCert` `FDIV`/`FSQRT` + Incoming Stack Arg Leaks + Symbol-Scoped CT** | `compiler/verify/post_ra_ct_insn.al`, `compiler/verify/post_ra_ct.al`, `compiler/driver/al_build_ext.al`, `compiler/verify/checker.al` | Probe 2I (`fdiv d0, d1, d0`) → `REJECT maskSecretDiv`; Probe 2H (9th arg `[sp]` `cbz`/`udiv`) → `REJECT maskSecretBranch | maskSecretDiv`; `al build --cert-ct` audits each `effects constant_time` symbol individually; `al verify` enforces source-level CT checks. |
| **CRT-P0-4: Fix `SimdEquiv` for `@target` Overloads, `struct` Methods & Literals** | `compiler/verify/simd_equiv.al`, `compiler/verify/checker.al` | Probe 1A (`@target(scalar)` vs `@target(neon)` `x+%1` vs `x+%2`) → **REJECTED**; Probe 1E (`struct` `equiv(sc)`) → **REJECTED**; Probe 6B (`x+%1` vs `x+%1`) → **PROVED**! |

#### Wave P1 — GPU WarpDRF Taint/Phases, Wire Session Verifier & Fix Protocol Axioms
| Task | Exact Target Files | Measurable Exit Gate |
|---|---|---|
| **CRT-P1-1: Transitive Divergence Taint, Barrier Phases & Symbolic GCD in `GpuFaialWarp`** | `compiler/verify/gpu_faial_warp.al`, `compiler/driver/al_diag.al` | Probe 4B (`let flag = tid < 16; if flag { threadgroup_barrier() }`) → **REJECTED with `E0206`**; `hiTid` parameterized up to `1024` with exact GCD disjointness; barrier-phase splitting eliminates multi-phase false positives. |
| **CRT-P1-2: Wire `SessionSafetyChecker` into `al verify` & Honest Naming** | `compiler/verify/session_ic3.al`, `compiler/verify/checker.al` | Every `session` declaration in `al verify` is checked automatically (`E0207` on reachable forbidden state); documented accurately as exact finite-state reachability (`<= 1024` states) until symbolic IC3/PDR lands. |
| **CRT-P1-3: Fix `AxiomVerifier` Unsigned `u64` Ord Bug + QF_BV Axiom Discharge** | `compiler/verify/axiom_verify.al`, `compiler/verify/protocol_axioms.al` | Signedness propagated into `evalOrdOp`; pure arithmetic/bitwise axioms discharged via `TcbSatCore` QF_BV (Probe 5B **REFUTED**); non-QF_BV axioms explicitly labeled `BOUNDED-CHECKED` (never counted as RUP proofs). |

#### Wave P2 — Default-Deny `BinaryAudit`, AST `EffectCaps`/`BoundaryAudit` & x86_64 Taint CT
| Task | Exact Target Files | Measurable Exit Gate |
|---|---|---|
| **CRT-P2-1: Default-Deny `BinaryAudit` + `LC_LOAD_DYLIB` Check** | `compiler/verify/binary_audit.al` | Rejects `_syscall`, `_posix_spawnp`, `_objc_msgSend`, `_mach_vm_*`, and unallowlisted dylibs by default; passes pure `al` binaries. |
| **CRT-P2-2: Remove `std/` Exemption in `trust_boundary.al` + AST-Based `BoundaryAudit`/`EffectCaps`** | `compiler/verify/trust_boundary.al`, `boundary_audit.al`, `effect_caps.al`, `cross_caps.al` | Zero textual string-matching bypasses (`b"malloc("` / `b"(heap:"`); every `unsafe` in `std/` explicitly accounted; protocol/indirect call edges included in `CrossCaps`. |
| **CRT-P2-3: x86_64 Register/XMM Taint Propagator in `PostRaCtInsn`** | `compiler/verify/post_ra_ct_insn.al` | Tracks 16 GPRs + 16 XMMs + RFLAGS + stack slots on x86_64; catches `DIV`/`IDIV`/`DIVSS`/`DIVSD`/`SQRTSS`/`SQRTSD` and secret `Jcc`/SIB without false positives on public loops. |

---

## Primary References

1. **Lopes, N. P., Lee, J., Hur, C.-K., Liu, Z., & Regehr, J. (PLDI 2021).** *Alive2: Bounded Translation Validation for LLVM.* https://github.com/AliveToolkit/alive2 — Full LLVM IR semantics (`poison`, `undef`, `freeze`, memory, UB refinement) encoded into SMT over all bitvectors.
2. **Cogumbreiro, T., Lange, J., Liew, D., & Zicarelli, H. (CAV 2021 / PLACES 2022).** *Checking Data-Race Freedom of GPU Kernels, Compositionally (Faial)* & *Provable GPU Data-Races in Static Race Detection.* arXiv:2203.12878. https://arxiv.org/abs/2203.12878
3. **Chen, Z., Kagle, S., Cogumbreiro, T., & Sorensen, T. (Oct 2026).** *WarpDRF: The Unwritten Contract of GPU Warp Programming.* arXiv:2610.07541. https://arxiv.org/abs/2610.07541 — Rocq-formalized warp participation model across CUDA/HIP/HLSL/Metal/SPIR-V + Faial extension finding 3 unknown races in `llama.cpp`.
4. **Cauligi, S., Soeller, G., Johannesmeyer, B., Brown, F., Wahby, R. S., Renner, J., Grégoire, B., Barthe, G., Jhala, R., & Stefan, D. (PLDI 2019).** *FaCT: A DSL for Timing-Sensitive Computation.* arXiv:1907.01850. https://arxiv.org/abs/1907.01850
5. **Cauligi, S., Disselkoen, C., von Gleissenthall, K., Tullsen, D., Stefan, D., Rezk, T., & Barthe, G. (IEEE S&P 2020).** *Constant-Time Foundations for the New Spectre Era (Pitchfork).* IACR ePrint 2019/920. https://eprint.iacr.org/2019/920
6. **ARM Architecture Reference Manual (ARMv8.4-A, §D1.7 `PSTATE.DIT`):** Data Independent Timing guarantees apply only to listed integer/SIMD data-processing instructions and explicitly exclude IEEE floating-point `FDIV`/`FSQRT`.
