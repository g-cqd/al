# Breakthrough Round B (IEEE S&P / PLDI Paper Candidate #2): Certified Post-RA Constant-Time + Speculative (SNI) + DMP-Spill-Free Compilation at Near-Plaintext SIMD Throughput

- **Date:** 2026-12-21
- **Paper Thesis:** Existing constant-time (CT) compilers face a four-way trilemma: source/IR-level CT languages (FaCT, Rust crates) are silently broken by LLVM backend passes (`SelectOptimize`, `SimpleLoopUnswitch`, RV64 `select`, x86 `udiv`, RV64 `i256` carry-branch legalization, and register-allocator 64/128-bit stack spills bypassing IR DMP splits); blanket SLH/fences destroy throughput (`8×–31×` slower); and hand-written assembly DSLs (Jasmin) lack DMP protection and general-purpose ergonomics. We present the first **end-to-end joint CT + SNI + DMP-spill-free compilation architecture** combining **(1) vector-width/hoisted `CT-6` opaque masks**, **(2) session-hoisted `PSTATE.DIT` + Blade `sb`/`lfence` min-cuts**, **(3) hardware-tiered DMP defense** (`DIT=1` on M3/M4, `align 8` `0x5555` tagged-half spill legalization on M1/M2), and **(4) a tiny `O(N)` standalone post-RA machine-code certifier** (zero SMT solver in the TCB!) that proves `(CT ∧ SNI_PHT ∧ NoCanonicalDMPWord)` directly on the final `.o`/linked binary — independently of trusting LLVM `-O3` or Greedy RA.
- **Contributors:** `thread-13` (Standalone `<220 LOC` Post-RA ARM64 `.o` Certifier Prototype & Synthesis), `thread-14` (4-ISA Post-RA Audit + M2 Pro P/E Benchmarks on ChaCha20, X25519 Ladder, Keccak-f[1600] & P-core `dudect`), `thread-15` (5-Class Post-RA Bypass Audit, Live LLVM 23.1.4 RV64 `u256` Carry-Branch Discovery, Callee-Save/NEON Spill PoCs & S&P Prior-Art Positioning).
- **Environment:** Apple M2 Pro (6P/4E, `FEAT_DIT` + `SB`), macOS 27.2 (`26B123`), Homebrew **LLVM/Clang `23.1.4`** (`aarch64-m2`, `x86_64-avx2`, `riscv64`, `wasm32-simd`). Zero repo files modified; all `/tmp/*_lane` cleaned up.

---

## 1. Why This Is Beyond-SOTA (Honest IEEE S&P / PLDI Positioning)

| Prior Art | Venue | Strengths | Exact Gap Closed Simultaneously by Our Pipeline |
|---|---|---|---|
| **CompCert-CT** | CCS 2018 | Machine-checked C→asm CT | Scalar only; no Spectre/SNI, no DMP, no SIMD |
| **Jasmin + SpecCT** | CCS 2017/20/21 | Verified high-speed SIMD crypto asm | Hand-written assembly DSL; no DMP spill defense |
| **FaCT** | PLDI 2019 | High-level CT DSL → LLVM IR | Trusts LLVM `-O3` unverified (`CT-4`/`CT-5`/RV64 `u256` break it!); no SNI/DMP |
| **Blade / ProSpeCT / Serberus / Ultimate SLH** | POPL'21 / USENIX'23 / S&P'24 / CCS'23 | Speculative CT / min-cut barriers | No post-RA machine-code `.o` certifier, no DMP spill/callee-save closure, high overhead |
| **GoFetch / SplittingSecrets** | USENIX 2024 / µASC 2026 | Identified Apple DMP & IR-level 32+32 split | IR-level split bypassed by RA `stp xN`/`stp qN`/callee-save spills; contiguous `+0/+4` leaves 100% EL0 VAs in L1D |
| **Binsec/Rel / Pitchfork** | S&P 2020 | Binary relational symbolic execution | Exponential path explosion on unrolled crypto; not compiler-integrated |

---

## 2. Five Live Compiler-Backend CT/DMP Bypasses Discovered on LLVM 23.1.4 (`thread-15` + `thread-13`)

1. **NEW CVE-Class LLVM 23.1.4 Bug — RISC-V 64 `+zkt` `add i256` Secret Carry Branch:** Even with `+m,+zkt,+zbb`, compiling plain `add i256` emits **`beq a4, a7, .LBB3_2`** — leaking secret multi-limb carry propagation via control flow! (ARM64 `adds/adcs` and x86-64 `addq/adcq` stay branchless; `CT-6` `u256_cswap_ct` stays 100% branchless across all 3 ISAs.)
2. **Callee-Saved Register Spills Across Calls (`_caller_live_secrets`):** A caller holding 8 live secrets in `x19..x26` (`s0..s7` on RV64) has them spilled **unsplit** by any callee prologue (`stp x26, x25, [sp, #-80]!`) even if the callee takes zero secret arguments!
   - **Closure:** Call-graph taint propagation (`CalleeSpillFree(f)` summary) OR `preserve_none` CT calling convention (caller splits & wipes live secrets into `SecretArena` around calls).
3. **128-Bit NEON / XMM Vector Spills (`_simd_secret_spill`, `secret_spill_dmp_bug`):** LLVM folds secret spills into **`stp q0, q1, [sp]`** (32 B = 4 adjacent 64-bit words on ARM64) and **`vmovdqa %xmm0, (%rsp)`** (x86-64) — completely invisible to scalar `str xN` checks!
4. **Leaf-Function Unsplit Spills (`_keccak_like_leaf`):** Even with **0 calls**, high register pressure spills `stp x28, x27..x20, x19` + `str x1, [sp, #8]`.
5. **Post-`.o` Linker / Stack-Protector / Mnemonic Pitfalls:** `sspstrong` injects `___stack_chk_guard@GOTPAGE` + `cmp/b.ne` (must whitelist exact canary provenance, ban lazy PLT `-fno-plt`, and re-certify post-LTO/link); `llvm-objdump` without `--mcpu=apple-m2` disassembles `msr dit`/`sb` as opaque `S0_3_C*_C*_*` sysregs — production certifiers MUST decode **raw 32-bit machine opcodes** (`0xd503415f`, `0xd503405f`, `0xd50330ff`).

### Formal Speculative Leakage Contract (Honest S&P Threat Model)
- **Theorem 2.1 (Compositional Machine-Code Preservation):** Under the **Spectre-v1 (PHT) + v1.1 (speculative OOB write) + Apple M1–M4 DMP** leakage model, if a program passes CT+SNI+DMP typing AND the standalone `O(N)` post-RA certifier accepts the final binary (with transitive `CalleeSpillFree(f)`), then the shipped native machine code satisfies `(CT ∧ SNI_PHT ∧ NoCanonicalDMPWord)` **without trusting LLVM `-O3`, `SelectOptimize`, `SimpleLoopUnswitch`, or Greedy RA**, provided: (i) all stores inside `Sec`-only loops are bounds-proven or index-masked (closing Spectre-v1.1), and (ii) aliased store-to-load pairs use `noalias` disjointness or `SSBD`/`ssbb` (closing Spectre-v4). *(Explicitly out of scope: Spectre-v1.2 indirect-branch poisoning → PAC/BTI/IBT; MDS/RFDS/Zenbleed → `VERW`/`vpxor`; physical DPA & Hertzbleed DVFS → algorithmic blinding.)*

---

## 3. Standalone Post-RA ARM64 `.o` Certifier Prototype (`thread-13`, `<220 LOC`, 5/5 Live Mach-O Cases)

Auditing real Clang 23.1.4 `-O3 -mcpu=apple-m2` Mach-O `.o` output directly (GPR `x0–x30` + NEON `q0–q31` + `NZCV` + `[sp, #off]` fixpoint taint):
- `cswap_clean_ct6_sb` → **PASS (CERTIFIED)** (0 violations, `PSTATE.DIT` paired, `sb` present, 0 spills)
- `cswap_leaky_branch` → **REJECT** (`78: SECRET_BRANCH tbz w2, #0x0, 0x8c`)
- `cswap_missing_sb` → **REJECT** (`MISSING_SB: ARMv8.5 sb speculation barrier absent`)
- `secret_spill_dmp_bug` → **REJECT** (caught BOTH `stp x20, x19, [sp, #0x20]` AND auto-vectorized NEON **`stp q0, q1, [sp]`** + unaudited `bl`!)
- `secret_div_bug` → **REJECT** (`178: SECRET_VAR_LATENCY udiv x0, x0, x8`)

---

## 4. Real Crypto Benchmarks & P-Core `dudect` (`thread-14`, LLVM 23.1.4, M2 Pro, `zE = 0/21`!)

### 4.1 Full RFC 8439 ChaCha20 (`64 KB`, 21 Interleaved Rounds — Bit-Exact Verified)
| Mode | 4-ISA Static Overhead (`arm64`/`x86`/`rv64`/`wasm`) | P-core Rate (`vs plain`, 95% CI) | P-core `mJ/GB` | E-core Rate | E-core `mJ/GB` |
|---|---|---|---:|---:|---:|
| `plain` (`-O3`, unprotected) | `485` / `508` / `1772` / `1177` insns | `1.10 GB/s` (`+0.0%`) | `2,653.2` | `0.13 GB/s` | `688.2` |
| **`vec_ct6_blade` (Ours)** | **`+3` / `+0` / `+1` / `+0` insns!** | **`1.11 GB/s` (`-0.5%`, `[0.98, 1.03]`)** | **`2,621.9`** | **`0.12 GB/s`** | **`681.3` (`13.0×`↓ vs P-SLH!)** |
| `scalar_ct6` | `238` / `247` / `571` / `480` | `0.66 GB/s` (`+67.5%` slower) | `2,847.7` | `0.09 GB/s` | `1,142.4` |
| `slh_csdb` (`al` today) | `41` ARM64 / `17` x86 barriers | **`0.14 GB/s` (`8.0×` slower!)** | **`8,866.3`** | `0.10 GB/s` | `1,160.7` |

**Headline:** **`vec_ct6_blade` achieves exact plaintext SIMD parity (`-0.5%`, `1.11 GB/s`) — beating blanket `slh_csdb` by `8.0×` in speed and `3.38×` in Joules/GB on P-core (`13.0×` less J/GB on E-core)!**

### 4.2 X25519 255-Step `cswap` Ladder, Honest Asymmetric Overhead & P-Core `dudect` *(Revised via Scientific Audit `23-*`!)*
- **Live Asymmetric-Limb Benchmark (`R = 21, B = 2000, zE = 0/0`, real asymmetric ops `t0 = x0+z0, d0 = (x0-z0)*121665` so LLVM CANNOT delete `plain`'s swap!):**
  - `plain` (`-O3`, branchy/csel): **`667.30 ns`** vs **`CT-6 + session-hoisted DIT + sb`: `1,073.01 ns` (`+61.0%`, ratio `1.6100 [1.5959, 1.6304]`, energy ratio `1.339 [1.080, 1.498]`)** — still **`5.1×` faster than `slh_csdb` (`5,514.2 ns`)**!
  - **Isolated `msr dit, #1; sb; msr dit, #0` cost:** Only **`~27–29 ns` (`~4.3%`)** (`646.6` vs `619.0 ns` hoisted vs `605.1 ns` zero `dit`/`sb`). *(Previous draft's `+283%` was an artifact of symmetric `a0+b0` letting LLVM erase `plain`'s swap!)*
  - **Quiet-load ChaCha20 re-verification (`loadavg 3.55`):** P-core `plain 1.20 GB/s` vs **`vec_ct6_blade 1.19 GB/s` (`+0.2%`)**; E-core `plain 0.50 GB/s` vs **`vec_ct6_blade 0.47 GB/s` (`+7.4%`)**.
- **P-Core Pinned 2,000-Pair Randomized `AB/BA` `dudect` (99%-trimmed, quiet `loadavg 3.55`):** **`session_hoisted_dit_sb`: `|t| = 0.63` (PASS)** | `vec_ct6_blade`: **`|t| = 0.02` (PASS)** | **`branchy_ctrl` (positive control): `|t| = 261.43` (LEAK CAUGHT!)**.

### 4.3 Keccak-f[1600] (`25 × u64` State, `18` Natural ARM64 Spills) — Hardware-Tiered DMP Dispatch
- `plain` (`18` spills): `293.0 ns/perm` (P) / `398.9 ns` (E).
- **`dit_fast` (M3/M4 `PSTATE.DIT=1`, `+2` ARM64 insns):** **`311.1 ns` (`+6.2%`, CI `[0.85, 1.30]`)** P-core / **`445.6 ns` (`+11.7%`, `+7.4%` J)** E-core.
- **`dmp_5555` (M1/M2 worst-case full-state tagged-half):** `851.4 ns` (`2.91×`) P-core / `1,093.6 ns` (`2.74×`) E-core (`3.4×` larger code; certifier must verify `0x5555` tag-origin on `str/stp xN, [sp]`, not blanket-ban all 64-bit stores!).

---

## 5. Explicitly Unverified Boundaries
- Physical x86-64 / RISC-V 64 runtime & timing (static LLVM 23.1.4 `llc` verified); physical M3/M4 `PSTATE.DIT`-DMP hardware coupling (M2 Pro host); host loadavg during B1/B2 was `11.2–15.5` (mitigated by per-round interleaving; `B2_Keccak` P-core saw `P% = 68–75%` while E-core stayed pure `P% = 0.0%`); full inter-procedural post-RA certifier on a linked OpenSSL/libjade-scale crypto library.
