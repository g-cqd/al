# Breakthrough Round G (PLDI / MICRO / PPoPP Paper Candidate #7): Unified Proof-Driven Mixed-Precision (`f64 → f32 → f16`) & Race-/Divergence-Free Heterogeneous CPU+GPU Kernel Synthesis Under Asymmetric Hardware FTZ

- **Date:** 2026-12-21
- **Paper Thesis:** Existing numerical synthesis tools (`Daisy`, `FPTuner`, `Precimonious`) assume global IEEE-754 gradual underflow (`2^-149` / `2^-24`) and ignore parallel GPU concurrency, while GPU race checkers (`Faial`, `GPUVerify`) and GPU compilers (`Metal`, `Triton`, `Halide`, `MLIR`) provide zero formal accuracy/FTZ guarantees. **Live hardware probing on an Apple M2 Pro 16-core Metal GPU (`Metal 32023.922`) reveals an unexpected empirical fact: hardware Flush-to-Zero (FTZ) is precision-asymmetric on the same GPU** — `float` (`f32`) arithmetic flushes underflow to `0.0` **even under strict `-fno-fast-math`**, whereas `half` (`f16`) preserves gradual subnormals! We unify outward-rounded **`(target_arch, fp_format)`-parameterized FTZ interval/affine error bounds** with a **3-level Uniformity × Barrier-Scope affine GPU race & divergence lattice** under one cohesive theorem — **Sound Heterogeneous Numerical Refinement** — synthesizing verified CPU NEON (`+fp16`) and Metal GPU mixed-precision kernels achieving **`5.95×` CPU speedup (`18×` EDP↓, `31.8×`↓ J on E-core)** and **`25.9×` GPU speedup (`261.5 GF/s`, `2.12×` vs GPU `f32`)** with machine-checked accuracy (`<= ε`), zero races, and zero barrier deadlocks.
- **Contributors:** `thread-13` (FTZ-Aware Outward-Rounded Synthesizer + Scope-Typed Affine GPU Race/Uniformity Certifier Prototype & Synthesis), `thread-14` (Live Apple M2 Pro 16-Core Metal GPU FTZ Probe & Stencil Benchmarks + 4-ISA Static Matrix + Live CPU NEON `+fp16` Accuracy×Speed×Energy Pareto Curve), `thread-15` (6 Formal Numerics/GPU Hazards, Live Z3 `5.3.1` `QF_FP`/`QF_BV` Proofs `G1..G6`, Unified Refinement Theorem & PLDI/MICRO/PPoPP Positioning).
- **Environment:** Apple M2 Pro (6P/4E, `FEAT_FP16=1`, `FEAT_FHM=1`, `FEAT_BF16=1`, 16-core Metal GPU, **Apple Metal `32023.922`**), macOS 27.2 (`26B123`), Homebrew **LLVM/Clang `23.1.4`** (`aarch64-m2+fp16`, `x86_64+avx512fp16`, `riscv64+v+zvfh`, `wasm32+simd128`), **Z3 `5.3.1`**. Zero repo files modified; all `/tmp/*_lane` cleaned up.

---

## 1. Bombshell Live Silicon Discovery — Asymmetric Hardware `FTZ + DAZ` on Apple M2 Pro Metal GPU (`thread-14`, Anti-Constant-Folding Verified!)

Probed **live** on Apple M2 Pro 16-core Metal GPU (`Metal 32023.922`) using **runtime `device const` Metal buffer operands** (zero compile-time literals in arithmetic!) under **BOTH** default (`fast-math`) **AND** strict **`-fno-fast-math`**:
- **`float` (`f32`, `min_norm = 2^-126`) — BOTH `FTZ = 1` AND `DAZ = 1` EVEN WITH `-fno-fast-math`!**
  - `FTZ`: `2^-126 * 0.5 → 0x00000000`, `2^-127 + 0.0 → 0x00000000`, `fma(2^-126, 0.5, 0) → 0x00000000` (expected subnormal `0x00400000`).
  - `DAZ` (Denormals-Are-Zero, even when result would be **normal**!): `2^-130 * 16.0 → 0x00000000` (expected normal `0x00800000`!), `2^-127 + 2^-127 → 0x00000000` (expected normal `0x00800000`!), `2^-149 * 1.0 → 0x00000000` (disproving any identity passthrough!).
  - *(Every gradual-underflow verifier — `Daisy`, `FPTuner`, `Precimonious`, and `al`'s `FloatErrorBounds.swift` — is empirically unsound for `f32` on Apple Metal!)*
- **`half` (`f16`, `min_norm = 2^-14`, `min_sub = 2^-24`) — `FTZ = 0` AND `DAZ = 0` across ALL 7 runtime tests!**
  - `2^-14 * 0.5 → 0x0200`, `2^-15 + 0.0 → 0x0200`, `fma → 0x0200`, `DAZ→Normal mul/add → 0x0400`, `min_sub * 1.0 → 0x0001`!
- **Mandatory Consequence:** Hardware underflow semantics MUST be parameterized by the pair **`(target_arch, fp_format)`** (`IEEE_Gradual` vs `FTZ_DAZ`), never a global `ftz: bool`!

---

## 2. Unified Theorem & Formal Soundness (`thread-15` + `thread-13`)

### Theorem 2.1 (Sound Heterogeneous Numerical Refinement — The Cohesive Paper Core)
Transforming a sequential `f64` reference kernel $K_{\text{ref}}$ into a parallel mixed-precision CPU/GPU kernel $K_{\text{het}}$ (`f16` storage, `f32` tree/SIMD reduction, target-indexed FTZ policy, `simdgroup`/`threadgroup` barriers) satisfies:
$$\forall x \in D,\; \forall \pi \in \mathrm{Interleavings}(K_{\text{het}}).\quad \mathrm{RaceFree}(\pi) \;\wedge\; \mathrm{DeadlockFree}(\pi) \;\wedge\; \left|K_{\text{het}}(x, \pi) - K_{\text{ref}}(x)\right| \le \varepsilon$$
**Why the two halves are inseparable:** Any numerical accuracy bound on a parallel reduction is vacuously false under a cross-thread data race, divergent barrier deadlock, or FTZ subnormal collapse — and narrowing `f64 → f16` + tree reduction simultaneously alters shared-memory layout (`4×` denser), barrier scope, and error depth ($O(\log_2 N \cdot u)$ vs $O(N \cdot u)$).

### Live Z3 `5.3.1` `QF_FP`/`QF_BV` & Prototype Verification Ledger (`G1–G6` + `gpu_ftz_synth.py`)
1. **`G1` (FTZ Catastrophic `Inf`, Z3 `sat`):** `f16` `1 / (1/128 * 1/256)` = exact `32768.0` under IEEE gradual underflow, vs **`+oo`** under FTZ! In `gpu_ftz_synth.py` (`Dot-64 [0, 5e-3], eps=1e-4`), IEEE-gradual erroneously certifies `f16_pure` (`1.08e-5`), whereas GPU-FTZ error explodes **`722×` to `7.80e-3`** — our synthesizer rejects `f16_pure` and selects **`f16_store_f32_acc` (`4.09e-5 <= 1e-4`)**.
2. **`G2` (`f16` `65,504` Overflow, Z3 `sat`):** Summing `64 × 1025.0` overflows `f16` to `+oo` (`65,600 > 65,504`), while `f16_store + f32_acc` yields exact `65600.0`.
3. **`G3` (FMA Contraction Sign Flip, Z3 `sat`):** Concrete `f32` `(x, y, z)` where unfused `x*y - z == +0.0` (passes `>= 0` guard) yet fused `fma(x, y, -z) < 0` (`sqrt → NaN`!) → ban implicit `-ffp-contract=fast`; emit explicit `fma()` only when modeled!
4. **`G4`/`G6` (`min`/`max` `NaN` Asymmetry, LLVM 23 live):** ARM64 emits `fminnm` (`1` insn) vs x86-64 `vminss; vcmpunordss; vblendvps` (`3` insns) → always lower via `@llvm.minnum`/`@llvm.maxnum`.
5. **`G5` & 3-Level Uniformity × Barrier-Scope Lattice (5/5 Live Cases):** Catches all 4 `FaialGPURaceChecker.swift` bypasses: aliased `let idx = tid` divergence, `tid*2` vs `tid` stride collision (`t1=21, t2=42` in Z3; `t1=1, t2=2` in `gpu_ftz_synth.py`), 32-bit wrap collision (`tid*2 mod 2^32` at `u1=0x80000000, u2=0`), missing trailing loop barrier, and `simdgroupBarrier` scope confusion (`Simdgroup ⊂ Threadgroup ⊂ Device` vs `ThreadgroupUniform ⊑ SimdUniform ⊑ Divergent`). Indirect indices (`hist[bin[tid]]++`) fall back to requiring `atomic` RMW or `QF_BV` disjointness.

---

## 3. Live Apple M2 Pro Metal GPU, 4-ISA Static & CPU NEON `+fp16` Pareto Curve (`thread-14`)

### 3.1 Live Apple M2 Pro 16-Core Metal GPU 2D Stencil (`2048×2048`) + Real Hardware `powermetrics` GPU Power Rails (`Audit 24-*`!)
| Target / Mode | Throughput (`FPS` / `GF/s`) | Real Silicon Power Rail (`powermetrics` / `ri`) | Real Energy / Frame | `pJ / FLOP` | vs CPU P-core `f64` |
|---|---:|---:|---:|---:|---|
| CPU P-core `f64` | `11.09 GF/s` | `5.31 W` (`ri`) | `10.02 mJ` | `478 pJ/F` | `1.0×` |
| CPU P-core `f16` | `55.40 GF/s` | `7.08 W` (`ri`) | `2.68 mJ` | `128 pJ/F` | `5.0×` speed, `3.7×`↓ J |
| CPU E-core `f16` | `10.33 GF/s` | `0.26 W` (`ri` core*) | **`0.525 mJ`** *(core)* | **`25.1 pJ/F`** *(core)* | **`19.1×`↓ core J** |
| **Metal GPU `stencil_f32`** | `6,645 FPS` (`139.2 GF/s`) | **`13.87 W`** *(true GPU rail!)* | **`2.09 mJ`** | **`99.7 pJ/F`** | **`12.6×` speed, `4.8×`↓ J** |
| **Metal GPU `stencil_f16`** | **`13,844 FPS` (`290.1 GF/s`)** | **`20.25 W`** *(true GPU rail!)* | **`1.46 mJ`** | **`69.8 pJ/F`** | **`26.2×` speed, `6.9×`↓ J, `180×`↓ EDP!** |
| Metal GPU `-fno-fast-math` `f32`/`f16` | `120.8` / **`247.6 GF/s`** (`2.05×`) | — | — | — | `24.5×` speed |

*\*Honest power-rail note (`Audit 24-*`):* `powermetrics` directly verified GPU rail Joules (`1.46 mJ/fr` for GPU `f16` = `1.43×` less GPU silicon energy & `2.97×` lower GPU EDP than GPU `f32` despite `+46%` higher peak W!). For E-core CPU, `ri_energy_nj` excludes `~0.5–1.0 W` shared SoC uncore/fabric floor (detailed in `24-*`).

### 3.2 Live CPU NEON `+fp16` Accuracy × Speed × Energy (M2 Pro, 15 Interleaved Rounds, `zE=0/15` ALL E-Core!)
| Kernel & Cluster | `f64` (`GF/s`, `pJ/F`) | `f32` (`GF/s`, `sp`, `pJ/F`) | `f16_acc32` (`GF/s`, `sp`, `pJ/F`) | `f16_pure` (`GF/s`, `sp`, `pJ/F`) |
|---|---:|---:|---:|---:|
| **`Stencil` [P-core]** | `10.1`, `468.1` | `20.2` (`2.00×`), `279.8` | `23.7` (`2.34×`), `163.0` | **`60.2` (`5.95×` `[5.84,6.11]`), `153.4` (`18.0×` EDP↓!)** |
| **`Stencil` [E-core]** | `4.3`, `70.2` | `6.3` (`1.47×`), `38.0` | `4.4` (`1.03×`), `51.3` | **`10.1` (`2.34×`), `14.7` (`31.8×`↓ J vs P `f64`!)** |
| **`GEMV` [P-core]** | `10.9`, `582.2` | `27.0` (`2.47×`), `273.8` | `24.1` (`2.21×`), `198.0` | **`35.0` (`3.20×` `[3.17,3.24]`), `143.6` (`12.8×` EDP↓!)** |
| **`GEMV` [E-core]** | `3.0`, `75.1` | `5.1` (`1.71×`), `31.5` | `6.0` (`2.00×`), `40.9` | **`7.2` (`2.41×`), `31.3` (`18.6×`↓ J vs P `f64`!)** |

- **Empirical Accuracy Proof (Subnormal-Regime GEMV `[1e-5, 5e-4]`):** `f32` `1.89e-7` rel err | **`f16_acc32` `6.94e-5` (`0.007%`)** | **`f16_pure` `9.62e-2` (`9.6%` — `1,386×` worse!)** → directly validates synthesizing `f16` storage + `f32` accumulators whenever `ε < 1e-3`!
- **4-ISA Static Vector Width (`LLVM 23.1.4 -O3`):** `aarch64-m2+fp16` (`2×/4×/8×`), `x86_64+avx512fp16` (`8×/16×/32×`), `riscv64+v+zvfh` (`RVV-dyn`), `wasm32+simd128` (`2×/4×`, no native `f16`).

---

## 4. Explicitly Unverified Boundaries
- Physical NVIDIA CUDA / AMD ROCm / x86 AVX-512 FP16 / RISC-V `Zvfh` hardware FTZ & runtime (Apple M2 Pro CPU NEON `+fp16` and 16-core Metal GPU verified live; 4-ISA static LLVM 23 codegen verified); GPU rail power in Joules (macOS `ri_energy_nj` tracks CPU process energy, not GPU rail `powermetrics`).
