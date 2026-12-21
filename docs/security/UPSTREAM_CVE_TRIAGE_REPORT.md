# Upstream Vulnerability Triage, Prior-Art Deduplication & Cross-Project Impact Report

- **Date:** 2026-12-21
- **Scope:** Independent deduplication, upstream LLVM `main` source audit, multi-version regression testing (`LLVM 15.0.7` vs `Apple Clang 21.0.0` vs `LLVM 23.1.4`), downstream toolchain testing (`clang`, `rustc 1.100.1`, `swiftc 6.4`), and responsible-disclosure triage of all 6 cross-project findings from [`BUG_AND_CWE_ADVISORY_REGISTER.md`](BUG_AND_CWE_ADVISORY_REGISTER.md) (`LLVM-ADV-01..05` + `METH-01`).
- **Upstream LLVM `main` Checked:** `llvm/llvm-project` @ `60f607aa00` (2026-12-21).
- **Policy Baseline:** [`llvm/docs/Security.html`](https://llvm.org/docs/Security.html) and `llvm/docs/SecurityTransparencyReports.md` (2021–2025, including `GHSA-627p-g235-23pm`).
- **Disclosure Discipline:** Zero external issues filed, zero emails sent, zero exploits published. All scratch artifacts in `/tmp/upstream_cve_lane/` deleted.

---

## 0. Executive Triage Verdict Table

| ID | Summary | Official Triage Classification | Version Range Verified | Downstream Exposure | Recommended Channel |
|---|---|---|---|---|---|
| **`LLVM-ADV-05`** | RV64 (`RVWMO` & `+ztso`) emits **back-to-back duplicate `fence rw, rw; fence rw, rw`** on adjacent `store seq_cst; load seq_cst` | **`NEW_NON_SECURITY_BUG` (Upstream Issue / PR Candidate — Real LLVM 19+ Regression!)** | Clean on LLVM 15.0.7 (`1` fence); **regressed** by commit `a4fec164bf87` (`PR #90267`, 2024-07-08); **still present on `main` & LLVM 23.1.4** | ALL LLVM 19–23 RV64 toolchains (`clang`, `rustc`, `swiftc`, `zig`, `al`) using `seq_cst` store→load | **Public GitHub Issue / PR** on `llvm/llvm-project` (50% redundant SC barrier elimination) |
| **`LLVM-ADV-01`** | RV64 `+m,+zkt,+zbb` lowers `add i256` limb 1 via `Select_GPR_Using_CC_GPR` → **`beq`** (while limb 2 is branchless!) | **`OUT_OF_SCOPE_BY_UPSTREAM_POLICY` (Security/CVE) + `NEW_NON_SECURITY_BUG` (Upstream Codegen Quality / `+zkt` Gap Issue)** | Longstanding: reproduces on **LLVM 15.0.7** & **LLVM 23.1.4** (and `main`); branchless only with `+zicond` | **Affects C23 `unsigned _BitInt(256)`** in Clang 23 RV64; **does NOT affect** portable C `__uint128_t` limbs or `rustc 1.100.1` `u64::carrying_add` / `u128`! | **Public GitHub Issue** on `llvm/llvm-project` (codegen inconsistency + `+zkt` feature unused outside MC!) |
| **`LLVM-ADV-02a/b`** | `SelectOptimize` (x86 `znver4`) & `SimpleLoopUnswitch` (ARM64 `apple-m2`) turn `select`/masks into branches **even with `speculative_load_hardening`** | **`KNOWN_DUPLICATE` + `OUT_OF_SCOPE_BY_UPSTREAM_POLICY`** (`GHSA-627p-g235-23pm`, `llvm#42246`, `rust#149522`, `llvm#246338`, `llvm#127648`) | `02a`: LLVM 15–23 (`znver3`/`znver4`). `02b` (`SimpleLoopUnswitch`): **clean on LLVM 15**, **regressed on Apple Clang 21 & LLVM 23** | Affects naive C & naive Rust (`tbnz w0, #0`); **BoringSSL `value_barrier` & Rust `subtle`/`black_box` are IMMUNE** | **Do NOT file CVE** (explicitly rejected in `GHSA-627p-g235-23pm`) |
| **`LLVM-ADV-03`** | x86-64 `udiv i64` emits 32/64-bit `divl`/`divq` branch (`BypassSlowDivision`) | **`KNOWN_DUPLICATE` + `OUT_OF_SCOPE_BY_UPSTREAM_POLICY`** (`BypassSlowDivision.cpp` since LLVM 3.2; related poison bug `llvm#233090`) | Longstanding (`-march=x86-64` on LLVM 15; enabled on `znver4` in Apple Clang 21 & LLVM 23) | Affects both Clang & `rustc 1.100.1` (`je` + `divq`/`divl`); hardware `divq` is already non-CT | **Do NOT file CVE** (hardware `div` already banned in CT crypto) |
| **`LLVM-ADV-04`** | Greedy RA 64/128-bit GPR/NEON & callee-save secret spills bypass IR DMP splitting | **`KNOWN_ACADEMIC_GAP` + `OUT_OF_SCOPE_BY_UPSTREAM_POLICY`** (*GoFetch* USENIX 2024; *SplittingSecrets* µASC 2026; `GHSA-627p-g235-23pm`) | All LLVM versions (15–23+) on ARM64 / x86-64 / RV64 | Any compiler/library relying solely on IR-level DMP secret splitting on Apple M1/M2 | **Research / compiler design contribution** (`09-breakthrough-b-postra-ct-dmp.md`), not an LLVM CVE |
| **`METH-01`** | Heterogeneous Apple Silicon E-core jitter & untrimmed Welch `\|t\|` blind `dudect` (`FALSE PASS`) | **`KNOWN_PARTIAL` (untrimmed crop) + `NEW_CROSS_PROJECT_HAZARD` (Apple Silicon E-core QoS blinding)** | `oreparaz/dudect` already implements 100 percentile crops (`dudect.h:89`), **but is x86 `rdtsc`-only with 0 macOS P-core QoS pinning** | Any ARM64 / macOS `dudect` port (`dudect-bencher`, custom CI runners) executed in low-QoS background CI | **Informational upstream hardening PR/advisory** for ARM64 `dudect` ports & CT CI harnesses |

---

## 1. Upstream Policy Baseline (Why None of `LLVM-ADV-01..04` Qualify for an LLVM CVE)

Directly verified from `llvm/docs/Security.html` and `llvm/docs/SecurityTransparencyReports.md` (2025 Transparency Report, Item #11):
- **Reporting channel:** `https://github.com/llvm/llvm-security-repo/security/advisories/new` (GitHub Private Vulnerability Reporting, not email).
- **Explicit Constant-Time Exclusion (`GHSA-627p-g235-23pm`, 2025):**
  > *"11. 'Compiler-induced non-constant-time code' — The reporters shared a pre-print article evaluating non-constant-time code generated by Clang. **We all agreed this did not need coordinated disclosure because Clang offers no guarantees of constant-time code.**"*
- **Explicit SLH Threat-Model Boundary (`llvm/llvm-project#127648`, 2022 Transparency Report):** `speculative_load_hardening` mitigates Spectre-v1 speculative load-value leaks along branches; it is **not** a contract forbidding `SelectOptimize` or `SimpleLoopUnswitch` from converting IR `select` into branches.

**Bottom line:** Filing `LLVM-ADV-01..04` as private security advisories / CVE requests to the LLVM Security Response Group would be **rejected as out-of-scope**. By contrast, **`LLVM-ADV-05`** and **`LLVM-ADV-01`** ARE legitimate, unreported **public upstream LLVM GitHub issues / PRs** (one a real LLVM 19+ performance regression on RV64 atomics, the other an unreported legalization inconsistency + unused `+zkt` feature affecting C23 `_BitInt(256)`).

---

## 2. Detailed Triage & Disclosure-Ready Reports for `NEW_*` Findings

### 2.1 `LLVM-ADV-05` — **`NEW_NON_SECURITY_BUG` (Verified LLVM 19–23+ Regression on `main`)**
- **Title:** `[RISCV][AtomicExpand] Adjacent seq_cst store followed by seq_cst load emits duplicate back-to-back 'fence rw, rw' on both RVWMO and +ztso`
- **Affected Versions:** Introduced **2024-07-08** in commit **`a4fec164bf87`** (`PR #90267`, reapplying `PR #87376`: *"Enable trailing fences for seq-cst stores by default"*). Clean on **LLVM 15.0.7**; reproduces on **LLVM 23.1.4** and verified unfixed on **`llvm/llvm-project` `main` (`60f607aa00`)**.
- **Prior-Art Check:** Zero open/closed issues or PRs in `llvm/llvm-project` deduplicating adjacent `fence seq_cst` after `AtomicExpand` (`PR #67108` closed unmerged; `PR #151638` only adds `-mfence-tso`; `#233007` & `#164194` concern missing/reordered load fences, not duplicate `seq_cst` fences).
- **Exact Root Cause in `llvm/llvm-project` `main`:**
  - `llvm/lib/Target/RISCV/RISCVISelLowering.cpp:31111–31142`: `emitTrailingFence(StoreInst, seq_cst)` emits `fence seq_cst` (both for `Ztso` and for `RVWMO` when `Subtarget.enableTrailingSeqCstFence()` is true — default since `a4fec164bf87`), AND `emitLeadingFence(LoadInst, seq_cst)` ALSO emits `fence seq_cst` (both for `Ztso` and `RVWMO`).
  - `llvm/lib/CodeGen/AtomicExpandPass.cpp:590–601`: `bracketInstWithFences()` inserts both fences blindly; `-print-after=atomic-expand` literally shows:
    ```llvm
    store atomic i64 %v, ptr %x monotonic, align 8
    fence seq_cst
    fence seq_cst
    %r = load atomic i64, ptr %y monotonic, align 8
    ```
  - **Cross-target contrast verified live on LLVM 23.1.4:**
    - `PPC64LE`: `sync; std 5, 0(3); sync; ld 3, 0(4)` (**1** `sync` between `std` and `ld`; `PPCISelLowering.cpp:13248` emits leading `sync` only).
    - `AArch64`: `stlr x2, [x0]; ldar x0, [x1]` (**0** fences).
    - `RV64 +no-trailing-seq-cst-fence`: `fence rw, w; sd; fence rw, rw; ld; fence r, rw` (**1** `fence rw, rw`).
    - **`RV64` default (`RVWMO`) & `+ztso`:** **2 back-to-back `fence rw, rw; fence rw, rw`**!
- **Minimal Disclosure-Ready Reproducer (`6` lines):**
  ```llvm
  define i64 @sc_double_fence(ptr %x, ptr %y, i64 %v) nounwind {
    store atomic i64 %v, ptr %x seq_cst, align 8
    %r = load atomic i64, ptr %y seq_cst, align 8
    ret i64 %r
  }
  ```
  ```bash
  llc -O3 -mtriple=riscv64-unknown-linux-gnu -mattr=+a,+m sc_double_fence.ll -o -
  llc -O3 -mtriple=riscv64-unknown-linux-gnu -mattr=+a,+m,+ztso sc_double_fence.ll -o -
  # Both emit consecutive `fence rw, rw` / `fence rw, rw`!
  ```
- **Proposed Upstream Fix (~8 LOC):** In `AtomicExpandImpl::bracketInstWithFences()` (or a tiny peephole at the end of `AtomicExpandImpl::run()` in `llvm/lib/CodeGen/AtomicExpandPass.cpp`), skip inserting `LeadingFence` if the immediately preceding non-debug instruction in the same basic block is already an identical-or-stronger `FenceInst` with matching `SyncScopeID` (e.g., `fence seq_cst` followed by `fence seq_cst` or `fence release`). Automatically fixes both `RVWMO` and `+ztso` and any future target using both leading & trailing fences!
- **Disclosure Channel:** Public GitHub Issue / PR on `llvm/llvm-project` (component: `libraries:Backend:RISCV` / `CodeGen`).

---

### 2.2 `LLVM-ADV-01` — **`NEW_NON_SECURITY_BUG` (Upstream Codegen Quality & `+zkt` Gap Issue; Out-of-Scope for CVE)**
- **Title:** `[RISCV] SelectionDAG expansion of add i256 emits conditional branch (Select_GPR_Using_CC_GPR -> beq) on limb 1 while limb 2 is branchless; +zkt is completely unused in codegen`
- **Affected Versions:** Longstanding — reproduces identically on **LLVM 15.0.7**, **LLVM 23.1.4**, and **`llvm/llvm-project` `main` (`60f607aa00`)** whenever `+zicond` is absent.
- **Exact Root Cause in `llvm/llvm-project` `main`:**
  1. `llvm/lib/CodeGen/SelectionDAG/LegalizeIntegerTypes.cpp:3969–3999` (`DAGTypeLegalizer::ExpandIntRes_ADDSUB`): For `add i256`, limb 1's carry-out is legalized via `SELECT_CC` (`carry1 = (sum1 == a1) ? carry0 : (sum1 <u a1)`), lowering to `Select_GPR_Using_CC_GPR` in `riscv-isel`, which `finalize-isel` expands into **`BEQ %15, %11, %bb.2`** on RV64 without `+zicond` — **even though limb 2 of the exact same `add i256` lowers branchlessly (`add + sltu + sltu + add`)!**
  2. `llvm/lib/Target/RISCV/RISCVFeatures.td:639–641` defines `FeatureStdExtZkt` (`Data Independent Execution Latency`), **but `hasStdExtZkt` has ZERO references in `RISCVSubtarget.h`, `RISCVISelLowering.cpp`, or `RISCVTargetTransformInfo.cpp`!**
- **Downstream Impact Tested Live:**
  - **C23 `unsigned _BitInt(256)` (`clang 23.1.4 --target=riscv64-unknown-linux-gnu -march=rv64im_zkt_zbb -O3`):** **AFFECTED** — emits `beq a2, a7, .LBB0_2`!
  - **Portable C 4-limb `__uint128_t` loop (OpenSSL / libsodium / Fiat-Crypto):** **NOT affected** (`0` branches).
  - **`rustc 1.100.1` (`u64::carrying_add` used by RustCrypto `crypto-bigint`, and `u128::wrapping_add`):** **NOT affected** (`0` branches — lowers to `add + sltu + sltu + or`).
- **Minimal Reproducer (`4` lines `.ll` or `3` lines C23):**
  ```c
  unsigned _BitInt(256) bitint256_add(unsigned _BitInt(256) a, unsigned _BitInt(256) b) {
      return a + b;
  }
  ```
  ```bash
  clang --target=riscv64-unknown-linux-gnu -march=rv64im_zkt_zbb -O3 -S bitint.c -o -
  # Observed: `beq a2, a7, .LBB0_2` on limb 1 carry!
  ```
- **Proposed Upstream Fix:** Lower `UADDO_CARRY` / `ExpandIntRes_ADDSUB` carry-out uniformly via branchless `sltu + sltu + or` (matching limb 2 and Rust's `carrying_add` — also faster and smaller than a mispredicted branch on in-order & OoO RV64 cores without `+zicond`!).
- **Disclosure Channel:** Public GitHub Issue on `llvm/llvm-project` (`Backend:RISCV`); **not** an LLVM Security Response Group CVE per `GHSA-627p-g235-23pm`.

---

## 3. Deduplication & Cross-Toolchain Evidence for Known / Out-of-Scope Items

### 3.1 `LLVM-ADV-02a` & `LLVM-ADV-02b` — `KNOWN_DUPLICATE` + `OUT_OF_SCOPE_BY_UPSTREAM_POLICY`
- **Verified Prior Art (Primary Sources):**
  - `llvm/llvm-project#42246` (open since 2019-08-06): *"Optimization introduces branch where none existed in the LLVM IR"*.
  - `rust-lang/rust#149522` (2025-12-01, fixed in `llvm/llvm-project#170860`): `nikic` explicitly warned `RustCrypto`/`subtle` that `SelectOptimize` converts `sext x` (`x ? -1 : 0`) into a conditional branch inside `crypto-bigint` on AArch64!
  - `llvm/llvm-project#246338` (2026-11-26): `[RISCV] SelectOptimize turns minu/czero idioms back into branches in hot loops` (discovered in SPEC CPU 2026 `750.sealcrypto_r`, regression from Clang 22.1 → 23.1 when RISC-V `SelectOptimize` became default).
  - `dalek-cryptography/subtle#101` (2023-01-10) & `#156` (2026-07-14); `GHSA-627p-g235-23pm` (2025); `llvm/llvm-project#127648` (2022 SLH scope); Simon et al. (*EuroS&P 2018*); Gerlach et al. (*LNCS 2026*).
- **Live Downstream Matrix Verified Across 5 Compilers:**
  - `SelectOptimize.cpp:374–397` & `SimpleLoopUnswitch.cpp` on LLVM `main` have **zero** `SpeculativeLoadHardening` checks.
  - **`ct_mask_loop_naive` (ARM64):** **LLVM 15.0.7 (`apple-m1`) = 0 secret branches**, whereas **Apple Clang 21.0.0, LLVM 23.1.4, AND `rustc 1.100.1` (`apple-m2`) ALL emit `tbnz w0, #0`** (real LLVM 16–21+ `SimpleLoopUnswitch` regression for unbarriered bitwise masks!).
  - **`ct_mask_loop_boringssl` (`google/boringssl/crypto/internal.h:265` `__asm__("" : "+r"(a))`):** **IMMUNE** (0 secret branches, pure registers, auto-vectorized) across LLVM 15, Apple Clang 21, LLVM 23, ARM64, x86-64, RV64!
  - **`rust_subtle_select` / `rust_subtle_mask_loop` (`core::hint::black_box`):** **IMMUNE** across ARM64, x86-64 `znver4`, RV64 `+zkt` — *though `black_box` forces an extra 1-byte stack spill (`movb %dil, -1(%rbp)` / `sb a0, 15(sp)`) unlike BoringSSL's register-only asm!*
  - **`swiftc 6.4` (ARM64):** `swift_ct_select_naive` emitted `csel`; `swift_ct_mask_loop_naive` vectorized via NEON `cmeq.4s` without unswitching (still no formal CT guarantee without a barrier).

### 3.2 `LLVM-ADV-03` — `KNOWN_DUPLICATE` + `OUT_OF_SCOPE_BY_UPSTREAM_POLICY`
- **Verified Prior Art:** `llvm/lib/CodeGen/BypassSlowDivision.cpp` (`FeatureSlowDivide64`, in LLVM since ~2012); related open soundness issue **`llvm/llvm-project#233090`** (2026-10-17: `[CodeGenPrepare] BypassSlowDivision branches on an unfrozen, possibly poison dividend`).
- **Live Version & Downstream Check:** Reproduces on **LLVM 15.0.7 (`-march=x86-64`)**, **Apple Clang 21.0.0 (`-march=znver4`)**, **LLVM 23.1.4 (`-march=znver4`)**, AND **`rustc 1.100.1` (`x86_64-apple-darwin -C target-cpu=znver4`)** — while LLVM 15 `-march=znver3` omitted it because `FeatureSlowDivide64` was added to Zen 4 scheduling later. Not a CVE: x86 hardware `divq` is already variable-latency and banned on secret data.

### 3.3 `LLVM-ADV-04` — `KNOWN_ACADEMIC_GAP` + `OUT_OF_SCOPE_BY_UPSTREAM_POLICY`
- **Verified Prior Art:** Chen et al. (*GoFetch*, USENIX Security 2024); Sharma, Grossman & Kohlbrenner (*SplittingSecrets*, µASC 2026); `GHSA-627p-g235-23pm`. Zero LLVM upstream issues track DMP-aware register allocation; LLVM does not promise Apple Silicon M1/M2 DMP protection. Valid research contribution (`09-breakthrough-b-postra-ct-dmp.md`), not an upstream CVE.

### 3.4 `METH-01` — `KNOWN_PARTIAL` + `NEW_CROSS_PROJECT_HAZARD` (ARM64/macOS `dudect` Ports)
- **Live Source Audit (`oreparaz/dudect/src/dudect.h`):**
  - **Already handled upstream:** `dudect.h:24–36, 89` already performs `DUDECT_NUMBER_PERCENTILES = 100` upper-tail crops alongside uncropped and 2nd-order tests (`DUDECT_ENOUGH_MEASUREMENTS = 10000`, `t_threshold_moderate = 10` with comment noting `4.5`).
  - **Genuinely unaddressed cross-project gap:** `dudect.h:281–284` is x86-only (`_mm_mfence(); __rdtsc()`) with **no Apple Silicon / ARM64 P-core QoS pinning (`QOS_CLASS_USER_INTERACTIVE`)** and **no mandatory leaky positive-control self-check**. Any ARM64/macOS port of `dudect` running in low-QoS background CI (`taskpolicy -b`) silently suffers **`FALSE PASS` blinding** (`|t| = 0.87, 0.21` on real leaky branches while P-core catches them at `|t| = 8.66, 4.54, 13.49`).

---

## 4. Explicitly Unverified Items
- Local `rustc` had `aarch64-apple-darwin` and `x86_64-apple-darwin` targets installed (not `riscv64gc-unknown-linux-gnu`), so Rust→RV64 was tested by emitting `rustc 1.100.1 --emit=llvm-ir` and lowering with Homebrew LLVM 23.1.4 `llc -mtriple=riscv64 -mattr=+m,+zkt,+zbb`.
- `GHSA-627p-g235-23pm` summary & official rejection rationale were verified directly from `llvm/docs/SecurityTransparencyReports.md` on `llvm/llvm-project` `main`; the private GHSA REST endpoint returned `404`.
- NVD/MITRE web search was not queried separately beyond GitHub `llvm/llvm-project`, `rust-lang/rust`, `dalek-cryptography/subtle`, `google/boringssl`, `oreparaz/dudect`, and `llvm/docs/SecurityTransparencyReports.md` (which catalogs all LLVM Security Response Group CVEs/GHSAs).
