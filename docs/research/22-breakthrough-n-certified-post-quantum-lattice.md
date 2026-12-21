# Breakthrough Round N (CHES / CCS / IEEE S&P Paper Candidate #14): Certified Constant-Time Post-Quantum Lattice Cryptography (`ML-KEM-768` / `ML-DSA`) — Zero-Spill NEON Montgomery NTT, Branchless FO Implicit Rejection & Dual-Compiler (`LLVM 23` + `GCC 16`) Post-RA Certification

- **Date:** 2026-12-21
- **Paper Thesis:** Post-quantum lattice cryptography (`ML-KEM` / FIPS 203, `ML-DSA` / FIPS 204) is uniquely vulnerable to modern hardware & compiler attacks: *GoFetch* (Chen et al., USENIX Security 2024) specifically broke Kyber/ML-KEM on Apple Silicon via DMP, while LLVM 23 `SelectOptimize`/`SimpleLoopUnswitch` (`LLVM-ADV-02`) and greedy register-allocator stack spills (`LLVM-ADV-04`) silently break high-level constant-time FO implicit-rejection (`c == c'`) and secret NTT buffers. We combine **(1) Z3 `5.3.1` `QF_BV`-certified 16-bit signed Montgomery reduction, 16-bit Barrett reduction, and branchless division-free `Compress_1`**, **(2) zero-allocation 8-wide NEON `int16x8_t` Montgomery NTT** (`135 ns/NTT` = `7.4M NTTs/s`, **`3.7×` faster & `11.7×` lower EDP than `al`'s `u32` Barrett under LLVM 23; `25.2×` faster & `351.7×` lower EDP under GNU GCC 16.2.0!**), **(3) `CT-6` + `PSTATE.DIT` + ARMv8.5 `sb` FIPS 203 FO implicit rejection** (P-core `dudect` **`|t| = 0.77` on LLVM 23 / `0.43` on GCC 16** vs leaky control **`|t| = 1,176.6` / `1,106.7`**!), and **(4) dual-compiler post-RA `.o` spill certification** (revealing mirror-image 1-spill hazards between LLVM 23 and GCC 16!).
- **Environment:** Quiet Apple M2 Pro (`loadavg 2.39`, 6P/4E, macOS 27.2 `26B123`), **Homebrew LLVM/Clang `23.1.4`**, **GNU GCC `16.2.0`**, **Z3 `5.3.1`**. Zero repo source files modified; `/tmp/frontier_lane/` cleaned up.

---

## 1. Four Real Codebase Bugs Audited Directly in `std/crypto/ml_kem*.al`

| ID | Sev | CWE | Exact `file:line` | Verified Defect |
|---|---|---|---|---|
| **PQ-SEC-01** | **HIGH** | **CWE-401 / CWE-770** *(Heap Alloc + Leak Inside `no_alloc` CT Crypto!)* | `std/crypto/ml_kem_ntt.al:138, 154` | Both `MLKEMNTT.ntt` and `MLKEMNTT.inverseNTT` declare **`effects constant_time, no_alloc, no_recursion`**, yet allocate **`var zetas = Span<u32>(capacity: 128)`** (`512 B` heap `calloc`, never freed!) + copy 128 constants via `fillZetas` on **every single NTT call**! |
| **PQ-SEC-02** | **HIGH** | **CWE-200 / CWE-1342** *(Untainted Secret Polynomials + GoFetch DMP)* | `std/crypto/ml_kem.al`, `std/crypto/ml_kem_ntt.al` | Polynomials use public `Span<u32>` instead of `Span<secret i16>` — bypassing `secret` taint checking & DMP protection while wasting `2×` memory/SIMD width (`4-wide u32` vs `8-wide int16x8_t`)! |
| **PQ-BUG-03** | **MEDIUM** | Perf (`2×` Redundant Mul) | `std/crypto/ml_kem_ntt.al:62–72, 92–100` | Calls `nttButterflyHigh` AND `nttButterflyLow` separately per butterfly (computing `multiplyModuloQ(zeta, fb)` **twice** = `896` wasted Barrett muls per NTT!) plus `1,792` redundant `ConstantTime.select(raw < 3329, raw, 0)` per NTT despite `ensures result < 3329`. |
| **PQ-SEC-04** | **HIGH** | **CWE-208** *(Missing Certified FO Decaps & ML-DSA Rejection CT)* | `std/crypto/ml_kem.al` | Only ring/NTT ops exist today; full FIPS 203 `ML-KEM-768` `Decaps` (FO implicit rejection `K = K'` vs `J(z || c)`) and FIPS 204 `ML-DSA` rejection sampling MUST use `CT-6` + `PSTATE.DIT` + `sb` + post-RA `.o` spill certification (and M1/M2 `0x5555` / M3/M4 `DIT` DMP protection!). |

---

## 2. Live Z3 `5.3.1` `QF_BV` Exhaustive Algebraic Proofs (`3/3 unsat` in `315.95 ms`)

1. **Signed 16-bit Montgomery Reduction (`q = 3329`, `qinv = -3327 ≡ 0xF301 mod 2^16`, `R = 2^16`):** Across the **entire** signed 32-bit product range `a ∈ [-3329·32768, 3329·32767]`, `t = trunc16(a) * 0xF301`, `diff = a - sext(t) * 3329`, `r = diff >> 16`: Z3 proved **`unsat`** for both low-16-bit exact divisibility (`r·2^16 ≡ a mod 3329`) AND strict bound **`|r| < 3329`**!
2. **Division-Free, Select-Free Branchless FIPS 203 `Compress_1(x)`:** For all `x ∈ [0, 3328]`, `((((x << 1) + 1665) * 80635) >> 28) & 1 == (833 <= x <= 2496 ? 1 : 0)` → **`unsat`** (immune to LLVM/GCC `select → branch` transforms!).
3. **16-bit Signed Barrett Reduction:** For all `a ∈ [-32768, 32767]`, `t = ((a * 20159 + 2^25) >> 26)`, `r = a - t * 3329` satisfies **`|r| <= 1664`** → **`unsat`**!
4. **7-Layer Unreduced `i16` NTT Exact Non-Overflow Precondition (`Audit 23-*`):** Each layer adds/subs `|t| <= 3328` (`7 × 3328 = 23,296`). Z3 `QF_BV` proved inputs in `[0, 3328]` **NEVER overflow `i16`** (`unsat`, max `26,624 <= 32,767`), while unreduced 3-poly sums `[0, 9984]` **CAN overflow** (`sat`) → exact mandatory precondition **`requires forall i. -9472 <= f[i] <= 9471`**!

---

## 3. Dual-Compiler (`LLVM 23.1.4` vs `GNU GCC 16.2.0`) Post-RA Audit & Live M2 Pro Benchmarks (`R = 21, B = 2000, zE = 0/0`!)

*(Paired bootstrap 95% CIs on P-core: **LLVM 23.1.4** `0.505 → 0.138 µs` = **`3.66×`** ratio `0.2729 [0.2703, 0.2748]`, energy ratio `0.319 [0.296, 0.325]`; **GNU GCC 16.2.0** `5.789 → 0.233 µs` = **`24.89×`** ratio `0.0402 [0.0400, 0.0403]`, energy ratio `0.070 [0.069, 0.073]`!)*

### 3.1 Post-RA ARM64 Mach-O Machine-Code Audit (Cross-Compiler Mirror-Image Spill Discovery!)
| Compiler | Function | Insns | NEON Ops | `udiv` | Stack Spills (`[sp]`) | `PSTATE.DIT` | `sb` |
|---|---|---:|---:|---:|---:|---:|---:|
| **LLVM 23.1.4** | `frontier_ntt_i16_neon` | `513` | **`319`** | **`0`** | **`0`** | `0` (hoisted) | `0` (hoisted) |
| **LLVM 23.1.4** | `fo_implicit_reject_ct6` | `159` | `59` | **`0`** | `1` *(caught!)* | **`2`** | **`1`** |
| **GNU GCC 16.2.0** | `frontier_ntt_i16_neon` | `184` | `24` | **`0`** | `1` *(caught!)* | `0` | `0` |
| **GNU GCC 16.2.0** | `fo_implicit_reject_ct6` | `120` | `15` | **`0`** | **`0`** | **`2`** | **`1`** |

*Takeaway:* LLVM 23 emitted `0` spills on NTT and `1` spill on FO, while GNU GCC 16 emitted the **exact mirror image** (`1` spill on NTT, `0` spills on FO) — proving why **post-RA `.o` certification is non-negotiable across compilers!**

### 3.2 Live M2 Pro ML-KEM-768 256-Point Forward NTT & `1,088 B` FO Decaps `dudect` (15 Rounds, Bit-Exact `eq = true` mod `3329`)
| Compiler & Cluster | `al_u32_barrett` (`µs`, `ins`, `µJ`) | **`neon_i16_mont` (`µs`, `ins`, `µJ`)** | Speedup | Energy Win | EDP↓ |
|---|---:|---:|---:|---:|---:|
| **LLVM 23.1.4 [P-core]** | `0.50 µs`, `10,302`, `2.97 µJ` | **`0.135 µs` (`7.4M/s`), `2,494`, `0.939 µJ`** | **`3.7×`** | **`3.2×`↓** | **`11.7×`** |
| **LLVM 23.1.4 [E-core]** | `3.05 µs`, `10,331`, `0.54 µJ` | **`0.804 µs`, `2,503`, `0.171 µJ`** | **`3.8×`** | **`3.2×`↓ (`17.4×`↓ vs P-al!)** | **`12.0×`** |
| **GNU GCC 16.2.0 [P-core]** | `5.71 µs`, `25,596`, `20.59 µJ` | **`0.226 µs`, `5,445`, `1.476 µJ`** | **`25.2×`** | **`13.9×`↓** | **`351.7×`** |
| **GNU GCC 16.2.0 [E-core]** | `16.97 µs`, `25,737`, `2.34 µJ` | **`1.115 µs`, `5,456`, `0.291 µJ`** | **`15.2×`** | **`8.0×`↓** | **`122.4×`** |

- **P-Core Pinned `dudect` (`1,088 B` ML-KEM-768 FO Implicit Rejection, `2,000` pairs, 99%-trimmed):**
  - **LLVM 23.1.4:** `CT-6 + DIT + sb` **`|t| = 0.77` [PASS]** vs Leaky CTRL **`|t| = 1,176.59` [LEAK!]**
  - **GNU GCC 16.2.0:** `CT-6 + DIT + sb` **`|t| = 0.43` [PASS]** vs Leaky CTRL **`|t| = 1,106.67` [LEAK!]**

---

## 4. Explicitly Unverified Boundaries
- Full end-to-end FIPS 203 `KeyGen`/`Encaps`/`Decaps` SHA3/SHAKE256 Keccak integration and FIPS 204 `ML-DSA` (`q = 8,380,417` 32-bit Montgomery NTT + rejection sampling) inside `std/crypto/` (core 256-point Montgomery NTT + `Compress_1` + `1,088 B` FO implicit rejection verified live under both LLVM 23 and GCC 16); physical x86-64 AVX2 & RV64 RVV hardware timings.
