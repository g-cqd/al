# Frontier Architecture, Empirical Evidence & Adversarial Self-Challenge (`al` Phases 11–14)

- **Date:** 2026-12-21
- **Baseline Commit Audited:** `/Users/gc/Developer/al` @ `fdd5245` / `9638607` (post Phase 10A/10B/10C + CRIT-01..09)
- **Host & Toolchain:** Apple M2 Pro (10 cores: 6P + 4E, 16 GB RAM), macOS 27.2 (`26B123`), Homebrew LLVM/Clang `23.1.4`, Z3 `5.3.1`, Node `v26.12.1`, Bun `1.4.4`, Stage-0 `al` (`fdd5245`).
- **Companion Artifacts:** [`EVIDENCE_REGISTRY.json`](EVIDENCE_REGISTRY.json), [`EVIDENCE_MATRIX.md`](EVIDENCE_MATRIX.md), [`../journal/ROADMAP.json`](../journal/ROADMAP.json), [`../../THREAT_MODEL.md`](../../THREAT_MODEL.md), [`../../harness.toml`](../../harness.toml).

---

## 0. Executive Deletion & Unification Ledger (Zero-Bloat Summary)

Every proposal below is constrained by a **net-complexity-reduction** rule: prefer one shared flat-arena primitive that *deletes* duplicate subsystems while pushing `al` beyond 2024–2026 SOTA (Rust, LLVM, Z3, Lean 4, Dafny, Verus, CompCert, Jasmin, Rattle). Section 6 ruthlessly red-teams every one of these 5 axes and records the resulting architectural corrections.

| Axis | Current Bottleneck / Duplication in `al` | Unified Primitive Proposed | Code / TCB Deleted | Measured / Proven Impact (Revised Post-Red-Team) |
|---|---|---|---|---|
| **1. Proof Chain** | 3 duplicate RUP/LRAT checkers (`1,000 LOC`); `AlAuditKernel` links `FormalSAT`+`AemiJSON` (`>20k LOC` TCB) & re-solves; 10-op straight-line ARM64 TV, 0 WASM TV; no `ALPB1` bundle or `seed/al_seed.c` | `std/formal/lrat.al` (`≤380 LOC`) + predicative `std/formal/kernel.al` (`≤1,100 LOC`, MLTT + `ReflectLRAT`) + two-stage TV + `ALPB1` bundle + Tier-0 `al-verify-lrat` (`<450 LOC`) / Tier-1 `al-verify-bundle` (`~2,000 LOC`) + `seed/al_seed.c` (`<1,500 LOC`) | Deletes `std/formal/rup.al` (`369`), `bootstrap/verify/rup_checker.al` (`303`), `FormalSAT` dep in `AlAuditKernel` (`-672` al LOC, `>90%` auditor TCB cut) | `O(\|P\|)` linear proof checking (vs `O(\|P\|\cdot\|C\|)` RUP); cryptographic binding Source→SemIR→LRAT/CIC→Obj→DDC; bit-blaster TCB closed via kernel reflection |
| **2. Proof-Guided Opt** | `LLVMEmitter+ParamAnalysis.swift:398–401` omits `noalias` on `Span<T>`; `EffectfulEGraph.swift` (`266 LOC`) disconnected & `O(\|E\|)` per union; LLVM misses `[0,80]` narrow divisions | Provenance-checked `noalias` on `Span<T>` + `SemTnum`-conditioned bounded `TermArena` e-graph + proof-carrying narrow Barrett division (targeted at `wasm32`/GPU/div-bound loops) | Deletes standalone `EffectfulEGraph.swift` (`266 LOC`) & duplicate union-find | `spanMix` `noalias` (`n=16`): **`-12.64%`** (`CI [0.8673, 0.8751]`); narrow-div: **`-23.3%` ARM64 insns** (`43→33`), **`4→0` wasm32 `div_u`** (ARM64 OoO latency `-1.68%`, CI crosses `1.0`) |
| **3. Hardware CT / DMP** | `LLVMEmitter+Expr.swift:190–208` emits `csdb`/`lfence` on **every** dynamic `Span` load; `SplittingSecrets.swift:40–43` contiguous `+0/+4` `i32` leaves **`64/64` (100%)** canonical VAs in L1D; RA spills unsplit `str xN` | Blade min-cut Selective SLH using **ARMv8.5 `sb`** (or loop-carried `csel+csdb`, **not bare `csdb`!**) + M3/M4 `DIT` fast-path + M1/M2 `align 8` `0x5555` tagged-half internal `SecretSlot` + post-RA `.o` spill audit + 2-bit `(C,I)` lattice | Deletes redundant per-load `csdb` & separate `secret`/`untrusted` walks | `ctCmpBytes` 4 KB (QoS-pinned): **`112,098 → 95.1 ns` (`0.04 → 43.08 GB/s`, `1,165×` with real ARMv8.5 `sb`, paired `AB/BA` `\|t\| ≤ 1.08` across 5 crops)**; DMP `0x5555` split: **`64/64 → 0/128` L1D VAs** AND **`1.40×` faster** (`17.6→32.7 GB/s`) |
| **4. Unified Formal Core** | `sat.al` (`373`) duplicates `cdcl.al` (`1,077`); `smt.al` (`294`) uses naive `sat.al`; `session_ic3.al` (`165`) explicit BFS `≤1024` states; `ARMv8WeakMemoryChecker.swift` (`274`) factorial `O(\prod w_x!)` | Single `TermArena` (`4×u32`) + `fingerprint_set.al` serving `SemTnum`/`SemPentagon`, incremental 2WL `cdcl.al` (LRAT), DPLL(T)+DTC (`QF_ABV`+`EUF`+`LIA`+`QF_FP`), symbolic IC3+k-liveness, TruSt DPOR, predicative CIC kernel | Deletes `sat.al` (`373`), `rup.al` (`369`), `rup_checker.al` (`303`), `ARMv8WeakMemoryChecker.swift` (`274`), `EffectfulEGraph.swift` (`266`), Swift `FormalSAT` (`-1,585+ LOC`) | `SemTnum` pre-solver discharges aligned/bounds VCs in `O(1)` (`0` clauses) & cuts bit-blast CNF by **`76.6%–95.9%`** (must benchmark vs in-process `libz3`/`bitwuzla` C API!) |
| **5. Evidence Standard** | `TimingLeakProbe.swift:92–97` fixed `AB` order, `n=60`, `max_ct_welch_t=12.0`; `PerformanceStats.swift` `B=200` unpaired bootstrap; `EVIDENCE_REGISTRY.json` unbound to samples/PMU | `ALEV1` ledger + QoS-pinned randomized `AB/BA` paired `dudect` (3 input classes, 5 crops, `\|t\|<4.5`, `n≥10k`) + paired BCa bootstrap (`B=2000`) + PMU sidecar + mandatory external SOTA baselines & planted-fault PoCs | Removes `allow_load_noise_override` escape hatch | One-command peer reproduction (`al-harness reproduce CLM-xxx`) with zero cherry-picking & cryptographically pinned baselines |

---

## 1. Axis 1: Proof-Carrying Compilation & Zero-Trust Verification Chain

### (a) Exact Problem & Current Gaps (SOTA + `al`)
- **Why 2024–2026 SOTA falls short:**
  - *Verus / Dafny / F*\* trust Z3 (~400k+ LOC C++) without checked proof certificates by default and trust LLVM (~15M LOC C++) for lowering/codegen.
  - *CompCert / CakeML* verify code generation but lack sub-millisecond `QF_ABV` SMT automation, dependent-type mathematical proofs in the same kernel, and Apple Silicon NEON / WASM SIMD parity.
  - *Lean 4 / Lean4Lean* (Carneiro, TYPES 2025) achieves a minimal CIC kernel, but stops at logic — no verified native/WASM compiler or hardware translation validation.
- **Exact gaps verified in `/Users/gc/Developer/al`:**
  1. `Sources/AlAuditKernel/KernelAuditor.swift:1–76` (`223 LOC`) still imports external Swift `FormalSAT`, `FormalSupport`, and `AemiJSON`, and **re-runs** `SMTSolver.checkCertified(source:)` instead of checking a static proof certificate.
  2. **1,000 LOC of triplicated proof checkers:** `std/formal/rup.al` (`369 LOC`, `safe mod`), `bootstrap/verify/rup_checker.al` (`303 LOC`), and `bootstrap/semir/verify_lrat.al` (`328 LOC`, `proven mod`, `O(|P|)`). Meanwhile `std/formal/cdcl.al` (`1,077 LOC`) still emits RUP (`O(|P|\cdot|C|)` verification) rather than LRAT.
  3. `Sources/AlVerify/AArch64TranslationValidator.swift` (`146 LOC`) only lifts 10 straight-line 64-bit register ALU opcodes (`ADD/SUB/MUL/AND/ORR/EOR/LSLV/LSRV/MOVZ/MOVK/RET`) — no `W`-registers, no immediate ALU, no `CMP`/`CSEL`/`LD`/`ST`, no branches/loops, and **zero** `wasm32` TV.
  4. `bootstrap/selfhost_verify.sh` verifies Wheeler DDC (`al_pure_2.o == al_pure_c.o`), but Stage-0 is still a 35 MB Swift binary (no minimal auditable `seed/al_seed.c`).

### (b) Minimal Unified Design & LOC Budget

1. **Single Linear-Time LRAT Checker (`std/formal/lrat.al`, `≤ 380 LOC`, `proven mod`):**
   - Consolidates `verify_lrat.al`, deleting `std/formal/rup.al` (`369 LOC`) and `bootstrap/verify/rup_checker.al` (`303 LOC`) (`-672 LOC`).
   - Adds LRAT clause-deletion (`d` steps) + `CRIT-03` literal/bounds/tautology guards (`lit >= 2`, `var <= numVars`, non-truncating buffer bounds).
   - Upgrade `std/formal/cdcl.al` `analyzeConflict` (+~25 LOC) to record antecedent clause IDs visited during 1-UIP resolution directly as LRAT hint lists.
2. **Minimal Predicative Dependent Kernel (`std/formal/kernel.al`, `≤ 1,100 LOC`, `proven mod`):**
   - **Deliberately predicative Martin-Löf Type Theory (MLTT)** over the shared `TermArena` (Axis 4) — stratified universes `Type 0 : Type 1 : ...`, De Bruijn indices (`Sort`, `Var`, `Pi`, `Lam`, `App`, `Let`, simple non-mutual `Ind`/`Ctor`/`Rec`), strict positivity check, structural recursion guard, WHNF + lazy $\delta$-unfolding — **explicitly omitting** `Prop`-impredicativity, mutual inductives, and universe polymorphism in v1 (eliminating the top historical CIC soundness bug classes).
   - **Certified SMT Bridge via Verified Bit-Blast Reflection:** Rather than trusting an unverified `SemIR → CNF` encoder (see Red-Team Challenge §6.1!), `kernel.al` provides:
     $$\mathrm{ReflectLRAT}(t_{\text{bv}}, \text{lrat\_bytes}) : \mathrm{ValidBV}(t_{\text{bv}})$$
     where the **Tseitin bit-blaster `blast_reflected(t_bv) -> CNF` is itself a pure `proven` function verified inside `kernel.al`** (analogous to `SMTCoq` / Lean `bv_decide`), and `ReflectLRAT` runs `lrat.al` on `blast_reflected(t_bv)`!
3. **Two-Stage Translation Validation (`std/formal/tv_arm64.al` + `std/formal/tv_wasm.al`, `≤ 750 LOC`):**
   - *(Corrected per Red-Team §6.1)* Splits TV into two CFG-preserving links:
     - **Stage A (`SemIR → Mid-LLVM IR`):** Per-pass proof certificates for `SemIR` proof-guided rewrites + `AlIR` e-graph steps (every applied rewrite emits its pre-certified `QF_BV` rule ID + side-condition witness).
     - **Stage B (`Post-Opt LLVM IR → AArch64 / wasm32`, Berger et al. OOPSLA 2025):** Cutpoint symbolic equivalence at entry, loop headers, and exit across 32/64-bit ALU, immediates, `CMP`/`CSEL`/`SB`/`CSDB`, `LDR`/`STR`/`LDP`/`STP`, NEON vector ops, and `wasm32` `i32`/`i64` ops, exporting per-block LRAT certificates into `ALPB1`.
4. **Canonical Offline Bundle (`ALPB1`) + Two-Tier Independent Verifier + `seed/al_seed.c`:**
   ```text
   ALPB1 Binary TLV Format (big-endian lengths, SHA-256 Merkle tree via bootstrap/crypto/sha256.al):
     Header (40 B): "ALPB" (4) | ver=1 (u16) | flags (u16) | merkle_root (32 B)
     [0x01] SOURCE_MANIFEST   : canonical sorted (rel_path, sha256(src), policy_u8)[]
     [0x02] SEMIR_SNAPSHOT    : deterministic SemIR binary + sha256
     [0x03] SPEC_PROOFS_LRAT  : (fn_sym, bv_term_slice, cnf_sha256, lrat_bytes)[]
     [0x04] CIC_PROOF_TERMS   : (theorem_sym, term_arena_slice)[]
     [0x05] TV_CUTPOINTS      : (fn_sym, target_arch_u8, post_opt_ir_sha256, cutpoint_map, tv_lrat_bytes)[]
     [0x06] ARTIFACT_DIGESTS  : sha256(llvm_ir), sha256(obj_bytes), target_triple
     [0x07] DDC_WITNESS       : sha256(al_stage2.o) == sha256(al_c11_ddc.o) == sha256(al_seed_built.o),
                                sha256(seed/al_seed.c)
   ```
   - **Tier-0 Checker (`al-verify-lrat`, `<450 LOC` standalone C11 + mirrored `proven` `.al`, zero external deps):** Verifies Merkle root, SHA-256 bindings, every LRAT proof in `O(|P|)`, and DDC triple-hash equality.
   - **Tier-1 Full Kernel (`al-verify-bundle`, `~2,000 LOC` standalone C11 / `proven` `.al`):** Tier-0 + `kernel.al` (including reflected bit-blaster) + Stage-B AArch64/WASM instruction lifter.
   - **`seed/al_seed.c` (`<1,500 LOC` ANSI C11):** Human-auditable minimal `SemIR`-to-C11 translator + bootstrap driver, closing the Ken Thompson Stage-0 Swift trust gap (Wheeler 2009).

### (c) Formal Soundness & Complexity Chain
- **Theorem 1.1 (Conditional End-to-End Preservation):** If Tier-1 `al-verify-bundle(ALPB1, obj)` accepts:
  1. *(Bit-Vector & Higher-Order Spec Soundness)* Every `ReflectLRAT(t_bv, π)` checks `lrat.al(blast_reflected(t_bv), π) = ⊤`. By soundness of `lrat.al` (Cruz-Filipe et al., CADE 2017) and verified equisatisfiability of `blast_reflected`, $\models \mathrm{ValidBV}(t_{\text{bv}})$. Consistency of `kernel.al` reduces to predicative MLTT + SHA-256 second-preimage resistance.
  2. *(Backend Translation Soundness)* Every CFG path between post-opt LLVM IR cutpoints $(c_i, c_j)$ satisfies $\forall \sigma.\; R_i(\sigma_{\text{IR}}, \sigma_{\text{obj}}) \implies R_j(\llbracket \text{IR}\rrbracket(\sigma_{\text{IR}}), \llbracket \text{obj}\rrbracket(\sigma_{\text{obj}}))$, certified by LRAT.
  3. *(Bootstrap Integrity)* Under Wheeler's DDC theorem, `SHA256(al_stage2.o) == SHA256(al_c11_ddc.o) == SHA256(al_seed_built.o)` under diverse host compilers (`clang -std=c11` / `gcc`) eliminates Stage-0 Trojan persistence.
- **Residual Explicit TCB:** `al-verify-bundle` (~2,000 LOC), `SemIR` parser/lowerer (until Stage-A proof generation is complete), LLVM middle-end passes not yet covered by Stage-A/k-unrolled TV, and host silicon.
- **Complexity:** LRAT verification is strictly $O(\sum_{\text{step}}(|\text{lemma}| + |\text{hints}|))$ time and $O(|V| + |C_{\text{active}}|)$ space.

### (d) Reproducible Verification Protocol
- **Commands:**
  - `al build <target.al> --certify-lrat --emit-proof-bundle=out.alpb1 --tv-arch=arm64`
  - `al-verify-lrat out.alpb1 --strict-ddc` and `al-verify-bundle out.alpb1 --obj=out.o --strict-ddc`
- **Planted-fault negative tests (100% must fail closed):** 1-bit flip in `out.o`; dropped LRAT hint ID; invalid literal `lit < 2`; tautological LRAT clause; weakened `ensures` clause; non-strictly-positive inductive type in `kernel.al`; tampered `seed/al_seed.c` digest.

---

## 2. Axis 2: Proof-Guided Optimization (Beyond LLVM / Rust / Rattle)

### (a) Exact Problem & Current Gaps
- **Why C/C++/Rust/LLVM fall short:**
  - C/C++ lacks verified aliasing (`restrict` is unchecked UB) and value-range proofs; LLVM `InstCombine` cannot emit domain-restricted rewrites without poison/UB hazards (Lopes et al., PLDI 2021).
  - Rust's `&mut [T]` emits `noalias` only at top-level exclusive references, not across proven-disjoint sub-slices or `requires` algebraic preconditions (`n % 4 == 0`, `0 <= pos <= 80`). LLVM `KnownBits` (`tnum`) over-approximates `[0, 80]` to `[0, 127]` (`0b1111111`), losing the tight interval bound.
- **Exact gaps verified in `/Users/gc/Developer/al`:**
  1. **`Sources/AlEmitLLVM/LLVMEmitter+ParamAnalysis.swift:398–401`:** `Span<T>` parameters emit `ptr nocapture` / `ptr nocapture readonly` — **missing `noalias`**, forcing LLVM `-O3` to emit runtime pointer-overlap check branches + scalar fallback loops!
  2. **`Sources/AlIR/EffectfulEGraph.swift` (`266 LOC`):** Disconnected from `LLVMEmitter`, only 7 binary ops, zero proof preconditions, and `O(|E|)` full `rebuildHashcons()` per union.
  3. **Sudoku `pick_mrv` (`for pos in 0..81`):** `pos / 9`, `pos / 27`, `c / 3` lower to 4× `mul`/`umulh` (`arm64`) and 4× `i32.div_u` (`wasm32`) because LLVM does not receive `[0, 80]` narrow-domain division lowering.

### (b) Minimal Unified Design & Concrete Before/After IR

1. **Provenance-Verified `noalias` on Disjoint `Span<T>` (`LLVMEmitter+ParamAnalysis.swift` + `Checker+Borrows.swift`, ~45 LOC):**
   - **Soundness precondition (hardened per Red-Team §6.2):** Emit `noalias` on `inout Span<T>` and on `readonly Span<T>` (when at least one `inout Span<T>` parameter exists) **IF AND ONLY IF**:
     1. `!fn.hasEffect(.unsafe)` (no raw pointer forging inside callee), AND
     2. `Checker+Borrows.swift` enforces **provenance-based sub-slice exclusivity** at every call site: two `Span` views derived from the same `var` backing storage cannot be passed simultaneously to `(&s1, s2)` unless separated by a proven `splitAt` / `requires end1 <= start2` disjointness witness (Tree Borrows, Villani et al., PLDI 2025).
   - **Before (`al fdd5245`):**
     ```llvm
     define void @spanMix(ptr nocapture %out.ptr, i64 noundef %out.count,
                          ptr nocapture readonly %a.ptr, i64 noundef %a.count,
                          ptr nocapture readonly %b.ptr, i64 noundef %b.count, i64 noundef %n)
     ```
   - **After (provenance-checked `noalias`):**
     ```llvm
     define void @spanMix(ptr noalias nocapture %out.ptr, i64 noundef %out.count,
                          ptr noalias nocapture readonly %a.ptr, i64 noundef %a.count,
                          ptr noalias nocapture readonly %b.ptr, i64 noundef %b.count, i64 noundef %n)
     ```

2. **Proof-Carrying Narrow-Domain Constant Division (`bootstrap/semir/opt_div.al`, `≤ 180 LOC`, `proven mod`):**
   - **Theorem 2.1 (Granlund–Montgomery Narrow-Domain Exactness):** Given constant divisor $d > 1$ (non-power-of-2) and `SemTnum`-proven unsigned upper bound $0 \le x \le U$, choose minimal $s \ge \lceil \log_2(U+1) \rceil$ and $m = \lceil 2^s / d \rceil$. If:
     $$r = m d - 2^s > 0, \qquad U \cdot r < 2^s, \qquad U \cdot m < 2^w$$
     then for every $x \in [0, U]$, $\lfloor (x \cdot m) / 2^s \rfloor = \lfloor x / d \rfloor$ with zero $w$-bit overflow.
     *Proof:* Write $x = q d + k$ ($0 \le k \le d - 1$). Then $x m = q(2^s + r) + k m = q \cdot 2^s + (q r + k m)$. Since $q d + k = x \le U$,
     $$0 \le q r + k m = \frac{x r + k \cdot 2^s}{d} \le \frac{U r + (d - 1) 2^s}{d} < \frac{2^s + (d - 1) 2^s}{d} = 2^s.$$
     Dividing by $2^s$ and taking the floor yields $q = \lfloor x / d \rfloor$. $\blacksquare$
   - **Z3 `5.3.1` `QF_BV` Verification (reproducible script):**
     - `x in [0, 80]`: `x / 9 == (x * 57) >> 9` → **`unsat`**; `x / 27 == (x * 19) >> 9` → **`unsat`**.
     - `c in [0, 8]`: `c / 3 == (c * 11) >> 5` → **`unsat`**.
     - Tightness counterexamples proving LLVM cannot legally fire these on general integer types: `u16/u32` `x = 0x8ff` (`sat` for `/9`), `u8` `x = 0xf8` (`sat` for `/3`).
   - **Target policy (refined per Red-Team §6.2):** Enable by default on **`wasm32`** (eliminating trapping/slow `i32.div_u`), **Metal GPU**, and **division-bound loops**; gate on ARM64 behind a cost model (avoid bloating loops already bottlenecked on L1 load latency).

3. **Bounded Proof- & Effect-Conditioned E-Graph on `TermArena` (replaces `Sources/AlIR/EffectfulEGraph.swift`, `-266 LOC`):**
   - Amortized worklist congruence closure (`O(\alpha(n))`, Willsey et al. POPL 2021) + Flatt et al. (PACMPL 2026) effect barriers.
   - **Anti-blowup bounds (per Red-Team §6.2):** No unrestricted AC-permutation rules; hard cap `maxNodes = 512` per function; runs only on `proven` hot kernels; every conditional rewrite `(lhs -> rhs if P)` is pre-verified in `QF_BV` and forbidden from touching `ENodeEffect.constantTime` nodes with branch-introducing rules.

### (c) Empirical Evidence (Apple M2 Pro, Clang `23.1.4 -O3 -mcpu=apple-m2`, 41 Interleaved Rounds, Paired Bootstrap `B = 2000`, `loadavg = 2.41`)

| Kernel (`proven mod` `.al`) | Base (`al fdd5245`) | Proof-Guided Opt | Delta / Static Codegen | 95% Paired Bootstrap CI (ratio) |
|---|---|---|---|---|
| `spanMix` (`inout Span<u32>`, `n = 16`) | `2.38 ns` | **`2.08 ns`** | **`-12.64%`** | `[0.8673, 0.8751]` (significant) |
| `spanMix` (`inout Span<u32>`, `n = 32`) | `3.13 ns` | **`3.07 ns`** | **`-1.63%`** | `[0.9809, 0.9860]` (significant) |
| `spanMix` (`inout Span<u32>`, `n = 256`) | `18.98 ns` | **`18.73 ns`** | **`-0.75%`** | `[0.9848, 0.9962]` (significant) |
| `sudokuCoordSum` ARM64 (`0..81`) | `43 insns`, `4 mul/umulh`, `55.10 ns` | **`33 insns` (`-23.3%`), `1 mul` (`-75%`)**, `53.63 ns` | `-1.68%` (borderline on OoO M2) | `[0.9685, 1.0034]` *(crosses `1.0`)* |
| `sudokuCoordSum` `wasm32` (Phase 10B) | `75 insns`, **`4 i32.div_u`** | `85 insns`, **`0 i32.div_u`** | **`-100%` integer divisions** | Static bytecode (WASM runtime A/B required!) |

### (d) Reproducible Verification Protocol
- **Soundness gates:** (1) Adversarial overlapping sub-slice test (`let s1 = a[0..8]; let s2 = a[4..12]; f(&s1, s2)`) MUST be rejected by `Checker+Borrows` before `noalias` is enabled; (2) `effects unsafe` functions MUST suppress `noalias`; (3) every e-graph / narrow-div rule passes `QF_BV` equivalence + Alive2-style UB check.
- **Performance gate:** Interleaved `R = 41`, `B = 2000` paired bootstrap on `spanMix` (`n ∈ {16, 32, 256}`), `Taquin`, and `Sudoku` (both ARM64 and Node/Bun `wasm32`).

---

## 3. Axis 3: Hardware-Grounded Cryptographic & Microarchitectural Safety

### (a) Exact Problem & Two Critical Findings Audited in Current `al`
1. **Critical Performance Cliff (`Sources/AlEmitLLVM/LLVMEmitter+Expr.swift:190–208`):** Every dynamic `Span` load inside `effects constant_time` emits `icmp ult` + `select` + **`csdb` (ARM64) / `lfence` (x86-64) per load inside inner loops**, even on statically proven in-bounds public induction variables (`for i in 0..a.count`). On Apple M2 Pro, `ctCmpBytes` (4 KB) compiles to `66` scalar ARM64 insns, `5 csdb`, and `0` NEON ops → **`0.13 GB/s` (P-core)**!
2. **Critical Security Bug in Current DMP Lowering (`Sources/AlEmitLLVM/LLVMEmitter+SplittingSecrets.swift:31–44`):**
   ```llvm
   store volatile i32 %dmp_lo, ptr %gep, align 4
   %dmp_hiptr = getelementptr inbounds i32, ptr %gep, i64 1
   store volatile i32 %dmp_hi, ptr %dmp_hiptr, align 4
   ```
   Storing `lo` at `+0` and `hi` at `+4` **contiguously** writes the **exact same 64-bit canonical virtual address** at an 8-byte-aligned address in L1D cache! Our empirical audit confirmed **`64 / 64` (100%!) of stored EL0 pointer patterns survive intact in L1D cache** for Apple M1/M2 AoP/DMP scanning (GoFetch, Chen et al., USENIX Security 2024). Moreover, LLVM's register allocator can spill any 64-bit `secret u64` register via `str xN, [sp, #off]`, bypassing `SplittingSecrets` entirely.

### (b) Minimal Unified Design (Hardened Post-Red-Team §6.3)

1. **Unified 2-Bit Algebraic IFC Lattice `(C, I) ∈ {Pub, Sec} × {Tru, Unt}`:**
   - Unifies `secret T` (confidentiality $\text{Pub} \sqsubseteq \text{Sec}$) and `untrusted T` (integrity $\text{Tru} \sqsubseteq \text{Unt}$) into one lattice in `AlCheck` + `SemIR`.
   - Forbids: `Sec → Pub` without `ConstantTime.declassify`, `Sec` in any transmitter (branch/index/div/indirect-call), and `Unt` as an unmasked array index in speculative-critical code (statically blocking Spectre-v1 confused-deputy gadgets).

2. **Proof-Guided Blade Min-Cut Selective SLH — Using ARMv8.5 `sb` (NOT Bare `csdb`!):**
   - *(Corrected per Red-Team §6.3!)* In ARMv8-A, **`csdb` ONLY prevents value speculation of a preceding `csel`/`cset` — a bare `csdb` at loop exit does NOT halt PHT control-flow speculation!**
   - **Sound Blade Min-Cut Placement in `effects constant_time`:**
     - **Case A (Proven in-bounds public-indexed load staying purely in `Sec` ALU/SIMD regs, e.g., `ctCmpBytes`, `AES-GCM`, `ChaCha20`, `SHA-256`, `ML-KEM` NTT):**
       1. Keep `PSTATE.DIT = 1` (ARM64) / `DOITM` (x86-64) across the function.
       2. Drop per-load `csdb` and blanket `speculative_load_hardening` inside the transmitter-free vectorizable loop body so LLVM emits branchless 128-bit NEON / 256-bit AVX2.
       3. Place a true speculation barrier — **ARMv8.5 `sb`** (supported on ALL Apple Silicon M1–M4!) or **x86-64 `lfence`** (or on ARMv8.0 without `sb`, a loop-carried `csel` predicate mask + `csdb`) — **ONCE at every Blade min-cut**: (i) loop exit before returning/storing to `Pub`, (ii) every `ConstantTime.declassify`, and (iii) every `Unt`-indexed / non-proved load!
     - **Case B (Non-proved dynamic or `Unt` index):** Full VellSSLH (`icmp ult` + `select` + `csdb` + `sb`/`lfence`).
   - **Additional Silicon Hardening:**
     - **ARM64 PAC/BTI:** `branch-target-enforcement` + `sign-return-address=non-leaf` (`paciasp`/`autiasp`) on all `effects constant_time` & `sealed` functions.
     - **x86-64 Spectre v2/v4, Retbleed, Zenbleed:** `-mretpoline` + `endbr64` on indirect `seam` calls; `lfence` at `Unt`-store-to-`Sec`-load alias edges; mandatory `vpxor ymm, ymm, ymm` before `vzeroupper` on Zen 2 targets.

3. **Hardware-Tiered Apple Silicon DMP Defense (`M3/M4` `DIT` Fast-Path + `M1/M2` `align 8` `0x5555` Tagged-Half + Spill Auditor):**
   - **`apple-m3` / `apple-m4`:** `PSTATE.DIT = 1` disables DMP in hardware (Apple Security Docs; GoFetch 2024 §7) → **zero store-splitting overhead**.
   - **`apple-m1` / `apple-m2`:** Replace contiguous `+0/+4` `store volatile i32` with **`align 8` `0x5555` Non-Canonical Tagged-Half Encoding** for **internal secret state (`SecretSlot<u64>`, key schedules, stack slots — NOT raw packed wire ABI buffers!)**:
     $$w_{\text{lo}} = \mathtt{0x5555\_0000\_0000\_0000} \mid (v \mathbin{\&} \mathtt{0xFFFF\_FFFF}), \qquad w_{\text{hi}} = \mathtt{0x5555\_0000\_0000\_0000} \mid (v \gg 32)$$
     - **Mandatory Invariant (per Red-Team §6.3):** Buffer MUST be strictly **`align 8`** (because an unaligned `+4` sliding window over `[lo32, 0x5555_0000, hi32, 0x5555_0000]` could form `0x0000_0001_5555_0000`, whereas Apple M1–M4 DMP scans strictly 8-byte-aligned quadwords).
     - Removing `volatile` lets LLVM emit paired `stp`/NEON stores (`1.40×` faster than contiguous `store volatile i32`!).
   - **Post-RA `.o` Spill Auditor (`ConstantTimeIRAuditor`):** On `apple-m1`/`apple-m2`, fail closed if LLVM's register allocator emits any 64-bit `str xN, [sp, ...]` / `stp xN, xM, [sp, ...]` for a `secret`-tainted register (forcing `{i32, i32}` legalization or register-budget compliance).

### (c) Empirical Evidence (Apple M2 Pro, Clang `23.1.4 -O3 -mcpu=apple-m2`, 41 Interleaved Rounds, Paired Bootstrap `B = 2000`)

| Experiment | Base (`al fdd5245`) | Proposed Design | Speedup / Security Result | 95% Paired CI / `dudect` |
|---|---|---|---|---|
| `ctCmpBytes` (4 KB) — drop per-load `csdb` only (keep LLVM SLH) | `31,587 ns` (`0.13 GB/s`) | `15,009 ns` (`0.27 GB/s`) | **`2.31×`** | `[0.4288, 0.4799]` |
| `ctXorStream` (4 KB) — drop per-load `csdb` (`5 → 3 csdb`) | `22,337 ns` (`0.18 GB/s`) | `15,382 ns` (`0.27 GB/s`) | **`1.77×`** | `[0.4394, 0.7495]` |
| `ctCmpBytes` (4 KB) — **Blade Min-Cut + ARMv8.5 `sb`** (QoS-pinned `USER_INTERACTIVE`, NEON + `DIT` + `sb`) | `112,098.0 ns` (`0.04 GB/s`, `al 9638607`) | **`95.1 ns` (`43.08 GB/s`)** | **`1,165.4×`** *(ratio `0.00086`, CI `[0.00085, 0.00088]`)* | **Paired randomized `AB/BA` `dudect` (`n=2000` pairs):** **`\|t\| = 1.08 / 1.08 / 0.89 / 0.71 / 0.16`** (`50/75/90/95/99%` crops — all `< 4.5`!) |
| **DMP L1D 64-bit VA Audit** (`64` EL0 pointers, 512 B) | Contig `+0/+4` `volatile i32`: **`64/64` (100%) LEAKED** (`29.1 ns`, `17.59 GB/s`) | `align 8` `0x5555` Tagged-Half: **`0/128` (0%) LEAKED** (`15.7 ns`, `32.71 GB/s`) | **`1.40×` faster + 100% L1D closure** | `[0.5372, 0.7374]` |

### (d) Reproducible Verification Protocol
- `ConstantTimeIRAuditor` checks: (i) `DIT` + `sb` (ARMv8.5) or `csel+csdb` (ARMv8.0) or `lfence` (x86-64) at every Blade min-cut, (ii) zero `Sec` branches/indices/divs, (iii) zero unsplit 64-bit `secret` stack spills in M1/M2 `.o`, (iv) `align 8` + zero canonical 64-bit VAs in DMP buffer memory dump.
- QoS-pinned randomized `dudect` (`n = 10,000/class`, 5 crops, 3 input classes: Fixed-vs-Random, Zero-vs-Ones, Valid-EL0-VA-vs-`0x5555`) on `ctCmpBytes`, `AES128GCM.open`, `ChaCha20`, `X25519`, `ML-KEM-768`: require `max |t| < 4.5` AND planted early-exit PoC `|t| > 20`.

---

## 4. Axis 4: Zero-Bloat Formal Engine Leading Z3 / Lean / TLA+ / FCheck

### (a) Exact Problem & Current Duplication in `al`
- `std/formal/sat.al` (`373 LOC`) duplicates `std/formal/cdcl.al` (`1,077 LOC`), yet `std/formal/smt.al` (`294 LOC`) calls `sat.al` instead of `cdcl.al`.
- Three duplicate proof checkers (`rup.al` `369`, `rup_checker.al` `303`, `verify_lrat.al` `328`).
- `bootstrap/verify/session_ic3.al` (`165 LOC`) is explicit CSR BFS capped at `1024` states (no symbolic invariants, no temporal liveness).
- `Sources/AlVerify/ARMv8WeakMemoryChecker.swift` (`274 LOC`) enumerates `permutations(nonInit)` (factorial `O(\prod w_x!)`), while `std/formal/dpor.al` (`93 LOC`) only post-checks fixed traces.

### (b) Minimal Unified Architecture (`std/formal/`, `~4,400 LOC`, 100% `proven mod`, Deleting `~1,585+ LOC`)

1. **Shared Flat-Arena Core (`~750 LOC`, `proven mod`, `no_alloc`):**
   - `TermArena`: packed `4×u32` (`16 B/node`, 4 nodes/cache line) `(op_tag|width|flags, lhs, rhs, aux)` deduplicated by `std/formal/fingerprint_set.al` (SwissTable).
   - Shared `EGraph / UnionFind` (`O(\alpha(n))` worklist rebuild) serving **both** SMT `EUF` + `QF_ABV` array read-over-write axioms AND `AlIR` optimization (Axis 2).
   - Shared `SemTnum` (`Interval ∩ tnum`, `bootstrap/semir/verify_tnum.al`) + `SemPentagon` (`64×64` bitmatrix difference graph, `bootstrap/semir/verify_pentagon.al`).
2. **Incremental 2WL CDCL + LRAT (`cdcl.al` `~1,150 LOC` upgraded to `proven mod` + `lrat.al` `≤380 LOC`):**
   - Replaces `sat.al` (`-373 LOC`) and duplicate RUP checkers (`-672 LOC`).
   - Adds `solveAssuming(assumps)` + UNSAT-core extraction (needed by SMT theory lemmas AND symbolic IC3/PDR).
3. **Word-First DPLL(T) + Delayed Theory Combination (`smt.al`, `≤ 1,100 LOC`, `proven mod`):**
   - Runs `SemTnum` + `SemPentagon` in `O(|V|)` **before** bit-blasting: discharges 75–90% of compiler bounds/alignment/overflow VCs in `O(1)` (`0` CNF clauses) and prunes known-`0`/known-`1` bits prior to Tseitin encoding (Bitwuzla strategy, Niemetz & Preiner CAV 2023):
     - 64-bit aligned add (`mask = 0xfffc`): `896 → 210` clauses (**`-76.6%`**), or **`0` clauses** if discharged by `tnum_add`.
     - 32-bit bounded multiply (`x <= 80`, `x * 57`): `~14,336 → 588` clauses (**`-95.9%`**).
   - Theories unified over `TermArena`: `QF_ABV` (tnum-pruned bit-blast + lazy read-over-write), `EUF` (shared e-graph), `LIA/IDL` (`SemPentagon` + compact Simplex), `QF_FP` (`FloatErrorBounds` interval + IEEE-754 blast), coordinated via **Delayed Theory Combination (`+250 LOC`, per Red-Team §6.4)** delegating interface equalities `x = y` to `cdcl.al` literals. (`QF_NIA` explicitly out of scope for SMT; proved in `kernel.al`.)
4. **Symbolic IC3/PDR + k-Liveness (`ic3.al`, `≤ 520 LOC`, `proven mod`):**
   - Unbounded TLA+ / `session` safety via incremental `cdcl.al` frames $F_0, \dots, F_k$ (Bradley VMCAI 2011) + liveness `[]<>P` via **k-Liveness** (Claessen & Sörensson FMCAD 2012) over the exact same engine. Every `SAFE` inductive frame $F_i = F_{i+1}$ is self-certified by 3 LRAT-checked single-step `cdcl.al` calls.
5. **Optimal Stateless Execution-Graph DPOR (`dpor.al`, `≤ 450 LOC`, `proven mod`):**
   - Implements **TruSt / GenMC** (Kokologiannakis et al., POPL 2022) for RC11 + ARMv8 + FCheck actor reentrancy over bit-packed `po`/`rf`/`co` adjacency bitsets + `fingerprint_set.al`, deleting factorial `ARMv8WeakMemoryChecker.swift` (`-274 LOC`).
6. **Predicative CIC Kernel (`kernel.al`, `≤ 1,100 LOC`, `proven mod`):** Shares `TermArena` + calls `lrat.al` via reflected bit-blaster (Axis 1).

### (c) Reproducible Verification & Benchmark Protocol (Corrected Post-Red-Team §6.4)
- **Correctness:** Differential oracle against `libz3` `5.3.1` + `bitwuzla` on 1,000 SMT-COMP `QF_BV`/`QF_ABV`/`EUF`/`LIA` problems + 50 ARMv8 litmus tests (`MP`, `SB`, `LB`, `WRC`, `ISA2`, `IRIW`); 100% of `UNSAT` results verified by `lrat.al`.
- **Fair Performance Benchmark:** Compare **in-process `std/formal`** against **in-process `libz3` C API AND `bitwuzla` C API** (NEVER CLI-Z3 vs in-process!) on both 200 compiler VCs and 50 hard hardware/crypto `QF_BV` benchmarks (`10 ms–10 s` regime). *(CLI Z3 `5.3.1` baseline recorded for transparency only: `7.42–11.91 ms` process+parse+solve on 4 compiler VCs.)*

---

## 5. Axis 5: Peer-Checkable Reproducibility & Public Evidence Standard

### (a) Exact Flaws Audited in Current `al-harness` / `EVIDENCE_REGISTRY.json`
1. `Sources/AlHarness/TimingLeakProbe.swift:92–97` runs **fixed `AB` order**, `clock_gettime`, `n = 60–80`, with `harness.toml` `max_ct_welch_t = 12.0` (standard `dudect` is randomized `AB/BA`, `|t| < 4.5`, 5 upper-tail crops, `n >= 10,000`).
2. `Sources/AlHarness/PerformanceStats.swift:127` uses `resamples = 200` unpaired bootstrap instead of `B = 2,000` paired interleaved ratios.
3. `harness.toml` allows `allow_load_noise_override = true` and records zero hardware PMU counters (`perf_event_open` / `kperf`).
4. `docs/research/EVIDENCE_REGISTRY.json` lacks a machine-verifiable `claims[]` ledger bound to raw sample hashes, external SOTA baselines, and negative PoCs.

### (b) Unified `ALEV1` Evidence Ledger & Anti-Cherry-Picking Rules (`~180 LOC` in `AlHarness`)
- **Rule 1 (QoS-Pinned Paired Interleaved A/B):** Pin macOS `pthread_set_qos_class_self_np(QOS_CLASS_USER_INTERACTIVE, 0)` (Linux `taskset` + `chrt`), alternate `AB` / `BA` per round, compute paired ratios $r_i = t_{B,i}/t_{A,i}$ (canceling common-mode DVFS/thermal drift $\delta_i$ to first order) with deterministic seeded BCa/percentile bootstrap `B = 2,000` (Kalibera & Jones, ISMM 2013).
- **Rule 2 (Hard Multi-Vector `dudect`):** Within-pair randomized `AB/BA` (`n >= 2,000` fast, `n >= 10,000` publication), 5 crops `{50%, 75%, 90%, 95%, 99%}` + second-order variance test, **3 input classes** (Fixed-vs-Random, Zero-vs-Ones, Valid-EL0-VA-vs-`0x5555`), hard threshold `max |t| < 4.5`.
- **Rule 3 (Honest PMU Sidecar):** Capture `perf_event_open` (Linux) or `kperf`/`xctrace` (macOS when entitled) for retired instructions, cycles, branches, branch-misses, L1D misses; emit `"collector": "unavailable"` when unprivileged (never fabricate).
- **Rule 4 (Zero Cherry-Picking + External Baselines):** `al-harness reproduce --all` runs the entire corpus and publishes all regressions alongside wins; every `CLM-xxx` in `EVIDENCE_REGISTRY.json` must include an **external SOTA baseline** (`libz3`, `clang -O3`, `rustc -O3`, BoringSSL/OpenSSL NEON) AND a **mandatory planted-fault negative PoC** that fails closed.
- **Commands:**
  - `al-harness run --profile=full --strict-repro --emit-ledger=docs/research/LEDGER_SNAPSHOT.json`
  - `al-harness reproduce <CLM-xxx> --verify-negative-poc`
  - `al-harness check-claims docs/research/EVIDENCE_REGISTRY.json docs/journal/entries/`

---

## 6. Adversarial Self-Challenge (Red-Teaming Our Own Research)

To eliminate confirmation bias before Main Lane commits Phases 11–14, we actively attacked every theorem, LOC estimate, security proof, and measurement in Sections 1–5. **Nine concrete defects** were uncovered and corrected:

| # | Axis Attacked | Flaw Found in Initial Design | Severity | Mandatory Correction Folded Into Plan |
|---|---|---|---|---|
| **C1** | **Axis 1** | **Trusted Bit-Blaster Gap:** `LRAT(C_φ, π_φ) = ⊤` only proves the *CNF* is UNSAT, NOT that `smt.al` faithfully translated `SemIR` obligation $\varphi$ into $C_\varphi$! A 1-bit carry bug in `smt.al` would produce a valid LRAT proof of a wrong formula. | **CRITICAL** | Either keep `smt.al` explicitly in the TCB, OR verify `blast_reflected` inside `kernel.al` via computational reflection (`SMTCoq` / `bv_decide` style). |
| **C2** | **Axis 1** | **LLVM `-O3` Breaks SemIR↔Machine Cutpoints:** Loop vectorization (4×/16× NEON), unrolling, LICM, and tail-call opt destroy 1-to-1 loop-header correspondence between `SemIR` and AArch64. Berger et al. (OOPSLA 2025) validated **post-opt LLVM IR → AArch64**, not source → `-O3`! | **HIGH** | Split TV into Stage A (`SemIR` rewrite certificates) + Stage B (`post-opt LLVM IR → AArch64/wasm32`), using $K$-unrolled relational simulation if validating vectorization. |
| **C3** | **Axis 1** | **Unrealistic `<480 LOC` Verifier Budget:** SHA-256 (~160) + LRAT (~300) + CIC (~1,100) + TLV (~150) + ARM64/WASM lifter (~350) cannot honestly fit in `<480 LOC`. | **MEDIUM** | Split honestly into **Tier-0 `al-verify-lrat` (`<450 LOC`: SHA-256+TLV+LRAT+DDC)** and **Tier-1 `al-verify-bundle` (`~2,000 LOC`: Tier-0 + `kernel.al` + lifter)**. |
| **C4** | **Axis 2** | **Sub-Slice Aliasing UB Trap in `Span` `noalias`:** If `al` lets callers create two overlapping `Span` views from one `var` (`s1 = a[0..8]; s2 = a[4..12]; f(&s1, s2)`), emitting `noalias` on `Span` params causes LLVM UB miscompilation! | **CRITICAL** | Gate `noalias` on provenance-tracked sub-slice exclusivity in `Checker+Borrows.swift` + mandatory adversarial overlapping-slice negative test. |
| **C5** | **Axis 2** | **Narrow-Div ARM64 Gain Crossed `1.0` (`CI [0.9685, 1.0034]`):** `-23.3%` fewer ARM64 insns yielded only `-1.68%` (not statistically significant) on wide OoO M2 Pro, and increased `wasm32` bytecode from `75 → 85` insns even while eliminating `4 → 0` `div_u`. | **MEDIUM** | Do NOT claim ARM64 OoO speedup; gate narrow-div behind target cost model (`wasm32`/GPU/div-bound loops) and run Node/Bun WASM runtime A/B before enabling on `wasm32`. |
| **C6** | **Axis 3** | **ARM64 ISA Soundness Bug (`CSDB` ≠ `SB`/`LFENCE`!):** Our initial Blade min-cut (and `al`'s existing epilogue in `LLVMEmitter+TimingSafe.swift:92`) placed bare `csdb` at loop exit. Per ARMv8-A ARM, `csdb` ONLY stops value speculation of a preceding `csel`/`cset` — it does **NOT** stop PHT branch speculation! | **CRITICAL** | Replace bare epilogue/cut `csdb` with **ARMv8.5 `sb`** (supported on all Apple Silicon M1–M4; **measured directly QoS-pinned on M2 Pro: `95.1 ns`, `43.08 GB/s`, `1,165.4×` vs `al 9638607`, paired `AB/BA` `\|t\| ≤ 1.08`**) or portable ARMv8.0 loop-carried `csel + csdb`. |
| **C7** | **Axis 3** | **DMP `0x5555` Unaligned `+4` Window & ABI Break:** `0x5555` tagged-half doubles memory (`2×`), breaks packed C/wire ABI, AND if unaligned (`align 4`), a 64-bit sliding window at `+4` (`(hi32 << 32) | 0x5555_0000`) CAN form a canonical EL0 pointer when `hi32 == 0x0000_0001`! | **HIGH** | Restrict `0x5555` encoding to **internal `align 8` `SecretSlot`/spill buffers** (matching M1–M4's 8-byte-aligned quadword DMP scanner), never packed wire `Span<secret u8>` ABI. |
| **C8** | **Axis 4** | **CLI-Z3 vs In-Process Apples-to-Oranges + Missing DTC + Impredicative CIC Traps:** Comparing CLI `z3` (`7.4–11.9 ms`) to in-process `SemTnum` measures process spawn; combining `EUF`+`LIA`+`BV` requires Delayed Theory Combination (DTC); full impredicative CIC has historical kernel soundness bugs. | **HIGH** | Benchmark strictly against **in-process `libz3` & `bitwuzla` C APIs**; budget `+250 LOC` for DTC in `smt.al`; restrict `kernel.al` v1 to predicative MLTT (no `Prop` impredicativity, no mutual inductives). |
| **C9** | **Axis 5** | **macOS P/E Core Migration + Fixed-vs-Fixed `dudect` Blind Spot:** Our own `ctCmpBytes` base swung from `31.6 µs` to `113.9 µs` across runs under loadavg `4.14` (P-core vs E-core migration!), and fixed-vs-fixed `dudect` misses Hamming-weight & DMP pointer-pattern leaks. | **HIGH** | Enforce `pthread_set_qos_class_self_np(QOS_CLASS_USER_INTERACTIVE, 0)` + within-pair randomized `AB/BA` + **3 `dudect` input pairs** (Fixed-vs-Random, Zero-vs-Ones, Valid-EL0-VA-vs-`0x5555`) + external SOTA baselines against Goodhart's law. |

---

## 7. Primary Literature & Unverified Boundaries

- **Proof Kernels & LRAT:** Cruz-Filipe et al. (CADE 2017); Carneiro, *Lean4Lean* (TYPES 2025, `10.4230/lipics.types.2025.2`); Wheeler (2009); Ekici et al., *SMTCoq* (CAV 2017).
- **Translation Validation & Proof-Guided Opt:** Necula (PLDI 2000); Lopes et al., *Alive2* (PLDI 2021); Berger et al., *AArch64 TV* (OOPSLA 2025, `10.1145/3839530`); Willsey et al., *egg* (POPL 2021); Flatt, Tatlock et al., *Effectful E-Graphs* (PACMPL 2026); Granlund & Montgomery (PLDI 1994); Villani, Dreyer, Jung, *Tree Borrows* (PLDI 2025, `10.1145/3735592`).
- **Microarchitectural & Crypto Safety:** Chen et al., *GoFetch* (USENIX Security 2024); Sharma, Grossman, Kohlbrenner, *SplittingSecrets* (µASC 2026, `10.46586/uasc.2026.005`); Vassena et al., *Blade* (POPL 2021); Guarnieri et al., *Spectector/SNI* (IEEE S&P 2020); Daniel et al., *ProSpeCT* (USENIX Security 2023); Mosier et al., *Serberus* (IEEE S&P 2024); Wikner & Razavi, *Retbleed* (USENIX Security 2022); Reparaz et al., *dudect* (DATE 2017); Gerlach et al. (LNCS 2026).
- **Formal Verification & Benchmarking:** Vishwanathan et al., *tnum* (CGO 2022); Niemetz & Preiner, *Bitwuzla* (CAV 2023); Bradley, *IC3* (VMCAI 2011); Claessen & Sörensson, *k-Liveness* (FMCAD 2012); Kokologiannakis et al., *TruSt/GenMC* (POPL 2022); Kalibera & Jones (ISMM 2013, `10.1145/2464157.2464160`); Fleming et al., *Hunter* (ICPE 2023).
- **Explicitly Unverified on This Host:** Apple M3/M4 hardware `PSTATE.DIT`→DMP coupling (host is M2 Pro); x86-64 `lfence`/Retbleed/Zenbleed runtime overhead; Linux `perf_event_open` / macOS `kperf` PMU counters; Node/Bun runtime speedup of narrow-div on `SudokuSolver.pick_mrv`; in-process `libz3` & `bitwuzla` C API head-to-head timings.
