# Changelog

All notable releases and changes in `al`, the self-hosted, formally verified systems language.

---

## [0.128.0] — Wave 128: Canonical Metal 4 / MSL 4.0 Emitter (`al build --emit=msl`), 4-Slice `arm64-maccatalyst` XCFramework, `GpuFaialWarp` v3 2D Image Tiles, `std/gpu/metal_dsl.al`, UI `--strict-specs` Polish & Wave 127 Gate #125 (`70f50c88`)

- **Canonical Metal 4 / MSL 4.0 Emitter & 4-Slice Mac Catalyst XCFramework (`compiler/emit/msl_emit.al`, `compiler/driver/al_bundle.al`, `t_w128_emit_msl4_and_maccatalyst`):**
  - Added `compiler/emit/msl_emit.al` (`495L`, `proven mod`) wired into `al build --emit=msl [--msl-std=3.2]` lowering `@repr(C)` GPU uniforms & `@gpu` compute kernels to canonical MSL 4.0 (verified 0-warning/0-error via `xcrun metal -std=metal4.0 -Werror` on macOS & iOS 26.2, auto-emitting `static_assert(sizeof/offsetof)` + C11 `_Static_assert`, and banning unpadded `float3`/`half3`/`Simd3` uniforms fail-closed).
  - Added `--target arm64-maccatalyst` (`arm64-apple-ios26.0-macabi`, Mach-O `platform 6 minos 26.0`) and upgraded `al bundle --xcframework` to package all 4 Apple slices (`macos-arm64`, `ios-arm64`, `ios-arm64-simulator`, `ios-arm64-maccatalyst`) in `1.50 s` (`355/355 = 100.0%` coverage).
- **`GpuFaialWarp` v3 2D Image Tiles & `std/gpu/metal_dsl.al` (`t_w128_gpu_faial_warp_v3_2d_tiles`, `t_w128_gpu_metal4_dsl`):**
  - Upgraded `compiler/verify/gpu_faial_warp.al` to verify 2D `(lx, ly)` image tile injectivity, `ThreadgroupArray`/stack tile capacity bounds (`0 <= maxIdx < cap`), and P0 halo-load → `threadgroup_barrier()` → P1 3×3 stencil phase separation.
  - Added `std/gpu/metal_dsl.al` (`391L`, `proven mod`, `#assert`-verified 16 B/32 B `@repr(C)`) exposing `Half4`, `Texture2DDesc`, `SamplerMode`, `ThreadgroupTile2D`, `FunctionConst`, Metal 4 `TensorDesc`, & `Metal4Gpu.{threadgroupBarrier,simdSum*,atomicFetchAddU32}` with CPU reference simulation & RUP bounds.
- **UI `--strict-specs` Polish & Wave 127 Gate #125 (`125/125`, `1,460` files `0` lint):**
  - Hardened `std/ui/core/floating.al` (`+1` RUP proof) and `std/ui/security/ui_guard.al` (`10` RUP proofs, `0` `--strict-specs` errors); added Wave 127 Gate #125 (`10/10` Beyond-SOTA UI + Re-Audit Polish suites) and synced `CHANGELOG.md` & `docs-site/content/reference/`.

---

## [0.127.0] — Wave 127: Beyond-SOTA UI Suite (All 10 Tracks: Fluent DSL, Retina Rendering, 14 Desktop Widgets, Headless `UITestDriver`/`ReactiveScene`, `71` UI RUP Proofs, `DispatchTree`/`FloatingLayout`, `ui_guard` Security, `1.50 µs` SIMD Hit-Test & Metal 3.0 Liquid Glass, UTF-8 `TextEditBuffer`/`WindowRegistry`) + 100% Re-Audit Verifier/CT/`SimdEquiv` Polish + Wave 126 Gate #124 (`94cff3c7`)

- **Beyond-SOTA UI Suite Across All 10 Tracks (`std/ui/*`, `std/graphics/render/metal_glass.al` — all `proven mod`, `<= 500L`, `0` lint, `0` leaks, `0` legacy UI aliases):**
  - **Fluent DSL, Retina Rendering & 14 Desktop Widgets:** Added Coffee-class chainable `View` modifiers (`.when`, `.paddingH/V`, `.minFrame/maxFrame`, `.fillWidth/Size`, `.justify`, `.glassRim`, `.truncate`, `.tooltip`, `.cursor`, `.titlebarDrag`, `.passthrough`, `.onHover/RightClick/Key`), context-auto `UIContext` controls, BloodKit `PointerCaptureState`, RUP-certified `PixelGrid` (`1×`/`2×`/`3×` Retina zero-gap edge snapping & `hairlinePt`), `glassRim` specular highlights, Light/Dark scrollbars, 1-op MSL `ui_dither`, UTF-8 ellipsis truncation, and 14 desktop widgets (`100k`-row `VirtualList` in `<= 32` nodes, sortable `DataTable`, `Picker`/`Dropdown`/`ComboBox`, `ContextMenu`, `RadioGroup`, `SecureTextField`, `NumericField`, `ColorSwatch`, `TabView`, `TreeView`, `SplitPane`, `Breadcrumbs`, `RichText`, scissor-clipped `CanvasView`).
  - **Headless `UITestDriver`, `ReactiveScene`, `71` UI RUP Proofs, `DispatchTree`/`FloatingLayout`, Security, SIMD Hit-Test, Metal 3.0 Liquid Glass & Text/Multi-Window:** Added in-process `UITestDriver` + auto-wired `ReactiveScene` (`ObservationRegistrar` -> `DirtyLayoutCache` `O(changed)` leaf invalidation + `TransitionStore` + `DarwinA11yBridge`), expanded UI RUP proofs **`28 → 71`** (`2.54×`), added GPUI `DispatchTree` + Clay 9-point `FloatingLayout`, `std/ui/security/ui_guard.al` (`SecureTextBuffer` with `ConstantTime.wipe` + capture shield, `SecureActionGuard` anti-clickjacking, BiDi RLO `UITextSanitizer`, 120 Hz `UIFrameResilience`), `Simd4<f32>` `hitTestTopmost` (**`1.50 µs` / `4,096` nodes** = `2.6×` scalar) + 3 `xcrun metal -std=metal3.0 -Werror` clean Kawase/Liquid-Glass shaders, and grapheme-safe UTF-8 `TextEditBuffer`/IME + 32-slot modal-first `WindowRegistry`.
- **100% Re-Audit Verifier/CT/`SimdEquiv` Polish & Wave 126 Gate #124 (`124/124`, `1,455` files `0` lint):**
  - Closed all 4 residual Re-Audit items (`spec_safety_ext.al` `Span` OOB, `spec_verify.al` `while` invariant/limit, `post_ra_ct.al` unresolved external `BL` rejection, `simd_equiv.al` `<<`/`>>`/`%` + power-of-2 normalizations): **`602/602` `std/`**, **`293/293` soundness**, **`17/17` CT**, **`18/18` CT adversarial**, **`354/354 = 100.0%` coverage**; added Wave 126 Gate #124 (`5/5` W126 suites) and synced `CHANGELOG.md` & `docs-site/content/reference/`.

---

## [0.126.0] — Wave 126: `116/116` `con-leche` Lean 4.34 CIC Completeness, `SpecMathAlg` Math Verifier (`481` RUP Proofs), 36 TV/`SimdEquiv` Algebra Fixes, 6-Way Backend Parity, Capture Closures & RFC Polish + Wave 125 Gate #123 (`19ba7771`)

- **Pure-`al` Lean 4.34 CIC Kernel Completeness (`std/formal/lean4/*` — 12 `<= 499L` `proven mod` files, `9/9` `t_lean4_*` suites PASS):**
  - Added `reduce_lit.al` (inline bit-63 small-`Nat` fast-path + `String.ofList`/`Char.ofNat` UTF-8 expansion), `whnf.al` (lazy struct-eta recursor & mutual `numParams`), `infer.al` (`16,384`-slot DAG memoization), sparse wire IDs, exact Lean 4 `#2298` `ProjFromProp`, nested inductive positivity, and `tryElimProjAbbrev`.
  - Verified on all `182` real-world `leanprover/con-leche` Arena files: **`116/116` `good/`** (`0` false rejections), **`66/66` `bad/` rejected (`0` FP = `100.0%` sound)**, full `Init.Prelude` (`2,059` decls `ACCEPT` in `676 ms` / `9.06 MiB` RSS), `grind-ring-5` (`2,432` decls `ACCEPT`), and 5,000-decl stream at **`35,112 decls/s`**.
- **Math Verifier Expansion — `SpecMathAlg` (`compiler/verify/spec_math_alg.al`, `t_w126_math_verifier_completeness`):**
  - Added 2-variable linear differences (`x <= y`, `x - y >= k`), exact widening casts, `if`-early-return fallthrough narrowing, even-square non-negativity (`x*x >= 0`, `(a-b)*(a-b) >= 0`), modulo/bitwise AND bounds, and unbounded `min`/`max` (`599/599` `std/` verified, **`481` genuine RUP proofs**, `354/354 = 100.0%` coverage).
- **36 Corpus-3 TV/`SimdEquiv` Algebra Fixes, 6-Way Backend Parity, Capture Closures & RFC Polish (`t_w126_{tv_qfbv_and_simd_algebra,backend_parity_wasm_c11,closure_capture_and_rfc_polish}`):**
  - Closed all 36 Corpus-3 algebraic completeness gaps across `CertArm64` (logical-immediate + `SBFM`/`ASR`), `CertTv` (`ashr`/`sdiv`/`srem`), `CertQfbv` (hash-consed CSE + 64-bit associative identities), and `SimdEquiv`; landed 6-way bit-exact parity (`C11` labeled break/continue, struct defaults, scalar `inout`, `try?` + `TPDE` `WASM32` `throws`/`catch`, exact `scalePow10` `frem`, NaN-preserving IEEE-754 `minNum`/`maxNum` with `0` external WASM imports); fixed `{ [k] x in ... }` capture closures, strict RFC 8259 §8.1 UTF-8 BOM rejection (+ `parseAllowingBom`), and HTTP Host port-0 rejection; added Wave 125 Gate #123 (`123/123`) and synced `CHANGELOG.md` & `docs-site/content/reference/`.

---

## [0.125.0] — Wave 125 Milestone: Complete Pure-`al` Lean 4.34 CIC Proof Checker (`std/formal/lean4/*`) + Standalone Streaming `tools/al_leanchk.al` + Wave 124 Gate #122 (`5a55ab27`)

- **Complete Pure-`al` Lean 4.34 CIC Proof Checker (`std/formal/lean4/*` — 9 `proven mod` files, `no_recursion`, `0` GC, `<= 498L`/file, `0` leaks, `8/8` `t_lean4_*` suites PASS under `--sanitize=all --check-leaks`):**
  - `bignat.al`: Arbitrary-precision kernel `Nat` covering all 15 Lean 4.34 built-in `Nat.*` ops (monus sub, `div 0 == 0`, `mod 0 == a`, `pow` DoS cap).
  - `levels.al`: Decidable universe algebra (`Zero`/`Succ`/`Max`/`IMax`/`Param`, LHS+RHS `IMax` param splitting, `O(1)` zero-valuation fast-reject).
  - `arena.al`: 40-bit `ExprHandle` (`1.1T`-node slab capacity — zero 32-bit `con-ron` cap), 16 B/node split persistent/`O(1)`-reset scratch slabs, `NameTable`, `LocalCtx` `letVersion`, & DAG-memoized `instantiate`/`abstract`/`lift` surviving `2^100` DAG bombs.
  - `ndjson_stream.al`: 64 B SIMD `movemask64` streaming `lean4export` 3.0.0/3.1.0/3.2.0 NDJSON parser (key-order flexible, lone UTF-16 surrogate & dangling/cycle fail-closed).
  - `env.al`, `whnf_defeq.al`, `inductive.al`, `typecheck.al`, & `mod.al`: Iterative WHNF (`beta`/`zeta`/`Proj`/`Quot.lift`/`RecRule`/`isK`/15-op `BigNat`/lazy delta), `letVersion`-keyed proof-irrelevant DefEq with function+struct eta, strict positivity, `Prop->Type` large-elim guard, Lean 4 `#2298` `ProjFromProp` guard, `{propext, Classical.choice, Quot.sound}` axiom allowlist, 2048-slot DAG-memoized type inference, and `--compare` transitive dependency cone equality verifier.
- **Standalone `-O3` Streaming Native Verifier `tools/al_leanchk.al` & Wave 124 Gate #122 (`122/122`, `1,422` files `0` lint):**
  - Verified live against real Lean 4 exports: `Nat.add_succ.ndjson` **`ACCEPT` (`2.55 ms`, `2.83 MiB` RSS)**, `nanoda_lib` `ProjFromProp` **`REJECT` (`0.1 ms`, `0` FP)**, `con-leche` Arena (**`66/66` bad rejected = `0` FP / `100.0%` sound**), `2^100` DAG bomb (`0.3 ms`), and 500-decl batch at **`172,414 decls/s`**; added Wave 124 Gate #122 (`12/12` W124/125 suites + live `al export-cert` & `tools/al_cert_check.c`) and synced `CHANGELOG.md` & `docs-site/content/reference/`.

---

## [0.124.0] — Wave 124: Independent C11 External `.alcert` Checker, `ProofToken` LLVM Gating, Full x86_64 CT Taint, Concurrency/Type-3/Mutator/Lints `W0215`–`W0221`, Zero-Alloc File I/O & SwissTable Specs + Wave 123 Gate #121 (`f1e075f8`)

- **Independent C11 External Proof Checker, `ProofToken` Codegen, Vacuity, MLTT/`LemmaDag` & `ALPC01` Proof Cache (`tools/al_cert_check.c`, `t_w124_external_alcert_export`, `t_w124_vacuity_and_validated_witnesses`, `t_w125_{proof_token_llvm_gating,mltt_lemma_and_decreases,proof_cache_incremental}`):**
  - Shipped standalone 402-LOC C11 external verifier `tools/al_cert_check.c` + binary `.alcert` export (`al export-cert <out.alcert>` verified externally by `al_cert_check`), `ProofToken`-gated LLVM UB flags (`30/30` PCO + `14/14` GREEN-DONE, CT/DMP firewall), UNSAT `requires` vacuity detection + concrete-eval validated witnesses, cross-module `LemmaDag` + `decreases` termination + `MlttKernel` combinators, and `ALPC01` content-addressed incremental proof cache.
- **Full `x86_64` CT Taint Propagator & Default-Deny Binary/AST Audit (`t_w124_x64_ct_taint_propagator`, `t_w124_default_deny_binary_ast_audit`):**
  - Upgraded `post_ra_ct_insn.al` to full `x86_64` 16-GPR / 16-XMM / RFLAGS / stack CT taint propagation (`17/17` `test_crypto_ct.sh` PASS); hardened `BinaryAudit` to default-deny (`LC_LOAD_DYLIB` allowlist) and upgraded `BoundaryAudit`/`EffectCaps`/`CrossCaps` to token/AST-accurate auditing.
- **`ConcurrencyKernel`, SourcererCC Type-3 Clones, `W0215`–`W0221` Lints, `MutatorKernel` & Zero-Alloc File I/O (`t_w124_{concurrency_lint_analyzer,correctness_lints_w0215_w0222,zero_alloc_ergonomics_packed_bytes,zero_dead_islands_wiring}`, `t_w125_mutate_schemata_specmut`):**
  - Added `ConcurrencyKernel` (`E0310`–`W0314`), SourcererCC Type-3 `CloneStructuralKernel`, `FABI` doc-param sync, correctness lints `W0215`–`W0221`, single-build `MutatorKernel` (`al mutate-scan`), zero-alloc `File.readAllInto` + `8×` leaner `File.readPackedBytes` + `Array.copyPackedBytes`, SwissTable 16-way SIMD + `+14` RUP `ensures` across `ml_kem`/`tls13`/`quic`/`dictionary`, `353/353 = 100.0%` coverage, and Wave 123 Gate #121 (`121/121`).

---

## [0.123.0] — Wave 123: Close All 11,554-Proof Ground-Truth Corpus P0/P1 Bugs (All 6 Scopes) + Whole-Program Dead-Island Reachability (`--islands`) + Wave 122 Gate #120 (`23633638`)

- **Corpus-1 Core Verifier P0 Fixes (`al_fe_par.al`, `al_diag.al`, `spec_{safety,safety_ext,verify}.al`, `fp_cast_guard.al`, `t_w123_corpus1_verifier_p0_fixes` `3/3`):**
  - Wired `--strict-specs` CLI flag (slashing unsound accepts by `64.5%`), fixed `checkMultiStmtShift` upper-bound `rv[1]`, fixed `canBeNeg1` precedence, removed `!hasReq` Span OOB escape hatch (with `let`-alias propagation), fixed loop recurrence havoc, and added 32-bit `FpCastGuard` literals (`293/293` soundness PASS).
- **Whole-Program Dead-Island Reachability (`--islands`) & Corpus-5 Quality Fixes (`deadcode.al`, `al_analyze.al`, `al_quality.al`, `obligations.al`, `clones.al`, `t_w123_dead_islands_and_quality_fixes` `3/3`):**
  - Added entry-point-only `--islands` reachability (`al inspect deadcode --islands` & `al quality --islands`: `32k` nodes / `262k` edges, scanning `350` compiler files in `134 ms`), closed `ObligationKernel` `defer`+manual double-free (`CWE-415`) & lock receiver tracking, and fixed `CloneKernel` `pub`/`fun` `@target` anchor.
- **Corpus 2/3/5 Formal Engine Fixes (`gpu_faial_warp.al`, `protocol_axioms.al`, `simd_equiv.al`, `std/formal/{lrat,octagon}.al`, `t_w123_corpus2_3_5_formal_fixes` `5/5`):**
  - Expanded `GpuFaialWarp` tid aliases, collected axiom guard+body literal needles in `ProtocolAxiomVerifier`, replaced 16-bit literal hash with exact 64-bit `constPool` in `SimdEquiv`, rejected `tag == 0`/active-CID overwrite in `LratChecker`, and added Miné integer odd-parity UNSAT detection in `Octagon.solve`.
- **Corpus 4 & 6 Post-RA CT, TPDE, Wide128, C11, & TOML Fixes + Wave 122 Gate #120 (`t_w123_corpus4_6_ct_tpde_c11_toml_fixes` `3/3`, `120/120`):**
  - Closed ARM64 `FCMP`/`LD1`/`INS`+`UMOV` & `x86_64` `RDTSCP`/`0F 38` AES-NI/`0F 70-73` CT gaps (`17/17` `test_crypto_ct.sh`), fixed TPDE ARM64 `srem` `x16` clobber, folded `i64::MIN` in `llvm_wide128.al`, added Clang-guarded `#pragma STDC FP_CONTRACT OFF` (GCC-16 + Clang DDC PASS), hardened TOML 1.0 bare-key/table validation, added Wave 122 Gate #120 (`13/13` W122 tests + live SARIF 2.1.0), and synced `CHANGELOG.md` & `docs-site/content/reference/`.

---

## [0.122.0] — Wave 122: Real 64-Bit `QF_BV` RUP Certifiers (`CertQfbv`), `GpuFaialWarp` v2, Live `SessionSafetyChecker` & `AxiomVerifier` `u64` Fix, Unified `al quality` SARIF 2.1.0 + Wave 121 Gate #119 (`bf8f1798`)

- **Real 64-Bit `QF_BV` Bit-Blaster + Tseitin CNF + RUP Certifiers (`compiler/verify/cert_qfbv.al`, `t_w122_qfbv_cert_tv_arm64` `4/4`):**
  - Added `CertQfbv` certifying 64-bit `i64` LLVM & ARM64 bitwise/shift/add/sub/pow2 transforms via real `TcbSatCore` + `TcbRupCore` proofs in `0.15 ms`, closing all 5 Corpus-3 P0 bugs (`test_certified_tv.sh --strict` `6/6 + 4 GREEN-DONE`).
- **`GpuFaialWarp` v2 — Transitive WarpDRF, Barrier-Phase MAP Splitting & Symbolic GCD (`gpu_faial_warp.al`, `t_w122_gpu_warp_drf_v2` `3/3`):**
  - Closed Probe 4B via transitive `divVars` taint across `let`/`var`/`else`/loops, split MAP checks across uniform `threadgroup_barrier()` phases, and added exact affine GCD disjointness + `O(N)` `hiTid <= 1024` witness search.
- **Live `SessionSafetyChecker` & `AxiomVerifier` `u64` Signedness Fix (`checker.al`, `session_ic3.al`, `axiom_verify.al`, `t_w122_session_and_axiom_hardening` `3/3`):**
  - Wired `SessionSafetyChecker.verifyModuleSessions` live into `al verify` (`0 ns` overhead on non-session modules; all 5 `std/` session FSMs verified) and fixed `u64` vs `i64` comparison signedness in `AxiomVerifier`/`ProtocolAxioms` (`590/590` `std/` verified).
- **Unified `al quality` Umbrella + SARIF 2.1.0 + `@target` Clone Exemption & Wave 121 Gate #119 (`compiler/driver/al_quality.al`, `t_w122_quality_umbrella_sarif` `2/2`, `350/350 = 100.0%` coverage, `119/119`):**
  - Added `al quality` combining Lint + `DeadCodeKernel` + `CloneKernel` (`@target` sibling & `// al:allow clones -- <reason>` exempt) + `ObligationKernel` in `17 ms` with human, RFC 8259 JSON, & SARIF 2.1.0 outputs + `--strict` exit `1`; added Wave 121 Gate #119 (`14/14` W121 tests) and synced `CHANGELOG.md` & `docs-site/content/reference/`.

---

## [0.121.0] — Wave 121: Symbolic Affine Difference (`SpecRelDiff`) & `--strict-specs`, `SimdEquiv` v2, Path-Sensitive CFG Resource Obligations (`CWE-226`), Paired `sha256hPair` (`2.56 GB/s`) + Wave 120 Gate #118 (`ff03fb88`)

- **Symbolic Affine Difference (`x - y`), Disjunction Split (`!A => B`) & `--strict-specs` (`compiler/verify/spec_rel_diff.al`, `t_w121_relational_diff_strict_specs` `3/3`):**
  - Added `SpecRelDiff` & wired `--strict-specs` into `spec_verify.al`, `spec_verify_eval.al`, and `al_diag.al` — refuting `x+2` claiming `result == x+1` (`P5e`), `x+5` claiming `result <= x` (`PRF-C2`), and `result in [0,10]` claiming `result == 0 || result == 1` (`PRF-C3`), lifting compiler self-host to **`456` genuine user RUP proofs** on `319` compiler files (`293/293` soundness PASS).
- **`SimdEquiv` v2 — Multi-ISA `@target` Overloads, Struct Methods, Literals & Commutative Canonicalization (`simd_equiv.al`, `t_w121_simd_equiv_v2` `3/3`):**
  - Upgraded `SimdEquiv` to verify `@target(scalar|neon|avx2|simd)` multi-ISA overloads, `struct`/`enum`-scoped `equiv`, integer literals, and 128-bit commutative subtree canonicalization (`590/590` `std/` verified).
- **Path-Sensitive CFG Resource Obligations & `CWE-226` Secret-Wipe Analyzer (`compiler/analyze/obligations.al`, `t_w121_cfg_resource_obligations` `4/4`):**
  - Replaced `countLeakPatterns` with `ObligationKernel` (`0.16 ms`, `--strict` exit `1`), catching early-return heap leaks, double-free, FD/lock leaks, and unwiped `SecretBytes` while honoring `defer` and ownership transfer.
- **Paired `Simd4<u32>.sha256hPair` (`2.56 GB/s`) & Wave 120 Gate #118 (`t_w121_sha256h_pair_accel` `2/2`, `118/118`, `348/348 = 100.0%` coverage):**
  - Added `0xFFFF_FE6E` `Simd4__sha256h_pair` (`2.23 -> 2.56 GB/s`, `+14.8%`, within `0.8%` of Apple `CC_SHA256` ASM, `17/17` `test_crypto_ct.sh` PASS); added Wave 120 Gate #118 (`11/11` W120 tests + live `std/ml` `69` files `--stats`) and synced `CHANGELOG.md` & `docs-site/content/reference/`.

---

## [0.120.0] — Wave 120 Milestone: Honest Proof Accounting (`al verify --stats`), Fail-Closed TCB & `LemmaDag` (`512`), Honest `CertTV`/`CertArm64` Verdicts, `pub use` & Multi-Root `--auto` + Wave 119 Gate #117 (`d3a44a96`)

- **Honest Proof Accounting & `al verify --stats` (`checker.al`, `spec_verify.al`, `al_diag.al`, `t_w120_honest_proof_accounting` `2/2`):**
  - Removed unconditional `+1` TCB self-check inflation from `rep[3]` and trivial `1==1` inflation; added `al verify --stats` emitting `T0(type+effects) | T1(bounds) | T2(RUP-certified) | T3(TCB)=ok` (empty/0-`ensures` modules honestly report `0` user RUP proofs + separate `T3(TCB)=ok`; compiler self-host reports **`445` genuine user RUP proofs**).
- **Fail-Closed TCB & `512`-Node `LemmaDag` (`rup_core.al`, `sat_core.al`, `lemma_dag.al`, `t_w120_tcb_fail_closed_bounds` `3/3`):**
  - Hardened `TcbRupCore` & `TcbSatCore` so every trail/pass/unwind/proof overflow returns fail-closed `false`/`TcbVerdict.unknown`; raised `LemmaDag` capacity `4×` (`128 -> 512`) with explicit overflow fail-closed propagation.
- **Honest Epistemic Verdicts in `al_cert`/`cert_tv`/`cert_arm64` (`t_w120_cert_honest_verdicts` `3/3`, `test_certified_tv.sh --strict` `6/6` + `4 GREEN-DONE`):**
  - Deleted all vacuous `proveXorInvolutionCertified()` calls; `CERTIFIED` is emitted ONLY on structural identity or exhaustive `i1`/`i8` domains, while non-exhaustive `i16`/`i32`/`i64` checks report honest `UNKNOWN (BOUNDED-CHECKED)`.
- **`pub use` Re-Export Discovery & Multi-Root `--auto` + Wave 119 Gate #117 (`imports.al`, `al_fs.al`, `al_discover.al`, `t_w120_auto_pub_use_multiroot` `3/3`, `117/117`):**
  - Extended `--auto` graph discovery to follow `pub use` re-exports (`al verify --auto std/ml/mod.al` → `69` files / `1,680` funs in `~48–56 ms`) and deduplicate multi-root positional files in a single pass; added Wave 119 Gate #117 (`14/14` W119 tests) and synced `CHANGELOG.md` & `docs-site/content/reference/`.

---

## [0.119.0] — Wave 119: P0 Verifier Soundness Batch 2 (`761` RUP Proofs), Live `DeadCodeKernel`/`CloneKernel` + `--strict` in `al inspect`, Generalization Wave 3 (13 `std/` Modules) + Wave 118 Gate #116 (`19f84521`)

- **P0 Verifier Soundness Batch 2 (`spec_{safety,verify,verify_eval}.al`, `t_w119_verifier_soundness_p0_batch2` `3/3`):**
  - Added multi-statement body safety walking (`P1e`/`P4c`: div-by-zero, signed div overflow, exact bitwidth shift poison, dynamic Span OOB), non-constant variable call-site `requires` propagation (`P5d`), and struct-scoped static method call-site `requires` (`PRF-C4`) — ALL `590/590` `std/` files verified, `293/293` soundness PASS, `317` compiler files proving **`761` RUP proofs in `188 ms`**.
- **Wired `DeadCodeKernel` & `CloneKernel` into `al inspect` + Recursive Dir Walk & `--strict` (`al_analyze.al`, `deadcode.al`, `clones.al`, `t_w119_quality_deadcode_clone_wiring` `3/3`):**
  - Replaced single-file heuristics with cross-file `DeadCodeKernel.leveledReachability` + `deadGroupRoots` and `CloneKernel` Type-2 Suffix Array / Kasai LCP structural clone detection, recursive directory scanning, and fail-closed `--strict` non-zero exit (`346/346 = 100.0%` coverage, `0` leaks).
- **Generalization Wave 3 Across 13 `std/` Modules (`t_w119_generalized_ml_text_wave3` `4/4`, `t_w119_generalized_encoding_markup_wave3` `3/3`):**
  - Upgraded `std/ml/{transformer,quant_transformer,embeddings,turboquant,gated_deltanet}.al`, `std/text/{diff,glob,markup/lexer,markup/sanitize}.al`, Muła-Lemire `3-tbl` Base64 decode in `std/encoding/base64.al`, `std/encoding/{config_lines,plist/openstep_parser}.al`, and `std/data/csv_table.al` (`BL_SIMD_COUNT == 0`).
- **Permanent Wave 118 Gate #116 (`116/116`) & `v0.118.0` Docs/CHANGELOG Sync:** Added `run_test_116` (`20/20` W118 tests) and synced `CHANGELOG.md` & `docs-site/content/reference/`.

---

## [0.118.0] — Wave 118: P0 Verifier & Post-RA CT Soundness Hardening, Generalization Wave 2 (15 `std/` Modules), CryptoKit-Beating `std/crypto/`, 4p-bSOTA Studies + Wave 117 Gate #115 (`84487d48`)

- **P0 Verifier Soundness Fixes & Live `FpCastGuard` (`E0212`) (`checker.al`, `fp_cast_guard.al`, `spec_{safety_ext,verify}.al`, `t_w118_verifier_soundness_p0` `4/4`):**
  - Wired `FpCastGuard` (`E0212`) live into `checker.al` (catching & guarding real untrusted `f64->i64` UB in `std/encoding/plist/xml_writer.al:199` & `std/math/stats.al:154`); hardened exact `i8`/`i16`/`i32` `INT_MIN / -1` UB, exact bitwidth shift UB (`>= 8|16|32|64`), ternary `? :` `ensures`, `(A || B) ==> C` disjunction splitting, and wrapped `u8`/`u16` `result > x` rejection (`590/590` `std/` verified, `293/293` soundness PASS).
- **P0 Post-RA Constant-Time Certifier Hardening (`post_ra_ct{,_insn}.al`, `t_w118_ct_cert_fdiv_stack_hardening` `3/3`):**
  - Rejected all 16 ARM64 scalar/vector + `x86_64` SSE/AVX/AVX-512 IEEE `FDIV`/`FSQRT` encodings (`maskSecretDiv`) and added incoming 9th+ stack-passed argument taint tracking with exact per-lane slot clearing (`17/17` `test_crypto_ct.sh` PASS).
- **Generalization Wave 2 Across 15 `std/` Modules (`t_w118_generalized_simd64_wave2` `7/7`, `t_w118_generalized_ml_data_wave2` `5/5`):**
  - Upgraded 8 64 B `anyNonzero+movemask64` scanners (`std/encoding/{yaml,kdl,plist/xml_parser,plist/xml_writer}.al`, `std/text/{terminal_sanitize,markup/escape}.al`, `std/http/{sse,validation}.al`, `18/18` `x86_64`/`wasm32` PASS) and 7 ML/Data hardware SIMD modules (`std/ml/{k_quant,iquant,kv_quant,rope,moe_router}.al`, `std/data/{column,table_ops}.al`, `BL_SIMD_COUNT == 0`).
- **CryptoKit-Beating `std/crypto/`, 4p-bSOTA Studies & Wave 117 Gate #115 (`115/115`):**
  - Integrated verified `0`-lint `0`-unsafe `constant_time` `std/crypto/{aes_gcm,aes_gcm_neon,blake3,blake3_simd,sha256,sha512,mod}.al` (**AES-128-GCM `7.36 GB/s`**, **SHA-512 `1.59 GB/s`**, **BLAKE3 `2.97 GB/s` = `1.42×` C NEON**, **SHA-256 `2.40 GB/s`**) + 4 4p-bSOTA studies in `docs/research/`, added Wave 117 Gate #115 (`16/16` W117 tests), and synced `CHANGELOG.md` & `docs-site/content/reference/`.

---

## [0.117.0] — Wave 117: Codebase-Wide Generalization — 11-Bit Compiler ISA Inlining, Live `@target` → LLVM Features, 8× 64 B `movemask64` Scanners, HW `FEAT_SHA3` TurboSHAKE, Generalized `std/ml` & `std/math` + Wave 116 Gate #114 (`a032471a`)

- **Compiler-Wide Zero-`bl` Hardware Inlining & Live `@target(...)` → LLVM `"target-features"` (`t_w117_generalized_target_features_inlining` `1/1`):**
  - Encoded `@target(i8mm|bf16|fhm|crc32|dotprod|sme2|aes|sha2|sha3)` into `0xA1F0` header bits (`llvm_bin_pack.al`), widened `al_capi_simd3.al` to `11` ARM64 + `4` `x86_64` features, stamped per-function union `"target-features"` in `al_capi_ops.al`, and switched hardware 1–4 insn helpers across `al_capi_simd{,2,3}.al` & `al_capi_neon.al` to `alwaysInline: true` (`ZERO bl _Simd*/_Bits__*` across all hardware families).
- **8 Generalized 64 B `anyNonzero+movemask64` & `Simd16` Scanners (`t_w117_generalized_simd64_scanners` `8/8`):**
  - Upgraded `std/text/{ascii,utf8,log_scan}.al` (removing `unsafe` from `log_scan.al`), `std/encoding/{json/json_scan,json/json_string,toml}.al`, `std/http/h1/head_scan.al`, and `std/net/websocket.al` (`4/4` protocol oracles, `18/18` `x86_64`/`wasm32` cross-target PASS).
- **Hardware `FEAT_SHA3` `std/crypto/turboshake.al` (`t_w117_turboshake_sha3_hw_accel` `2/2`):**
  - Wired `Simd2<u64>.{eor3,rax1,bcax}` into `KeccakP12` (`20× bcax.16b + 4× rax1.2d + 8× eor3.16b`, `BL_SIMD_COUNT == 0`, RFC 9861 vectors PASS, ARM64 + `x86_64` CT CERTIFIED, `17/17` `test_crypto_ct.sh` PASS).
- **Generalized `std/ml/` & `std/math/` + Wave 116 Gate #114 (`t_w117_generalized_ml_math_accel` `4/4`, `114/114`):**
  - Upgraded `std/ml/{sdot_kernels,low_prec_fp,nn_ops}.al` and `std/math/{linalg,stats}.al` (`smmla`/`sdot`/`bfdot`/`bfmmla`/`fmlal`/`fmla`, `BL_SIMD_COUNT == 0`); added Wave 116 Gate #114 (`9/9` W116 tests) and synced `CHANGELOG.md` & `docs-site/content/reference/`.

---

## [0.116.0] — Wave 116: Zero-`bl` In-Loop ARMv8.6-A Inlining & `--target arm64-v86`/`apple-m2`, `4× addp.16b` `movemask64`, Hardware `FEAT_SHA3` Keccak, `AlAccelMat` `bfmmla`/`sqrdmlah`, 6 SIMD `std/` Kernels + Wave 115 Gate #113 (`e1500279`)

- **Zero-`bl` In-Loop ARMv8.6-A Inlining & `--target arm64-v86` / `apple-m2` (`al_capi_simd3.al`, `al_capi_ops.al`, `al_llvm{,_link}.al`, `t_w116_inloop_isa_inlining` `1/1`):**
  - Switched all 10 ARMv8.6-A helpers in `al_capi_simd3.al` to `alwaysInline: true`, accumulated per-function 5-bit ARM64 ISA feature masks in `al_capi_ops.al` via `stampCallerFeatures`, and added `--target arm64-v86` / `apple-m2` — verified `BL_SIMD_COUNT = 0` across all 5 hot loops on `--target arm64` (`apple-m1` baseline) in `objdump -d`.
- **`4× addp.16b` + `fmov` Interleaved Tree for ARM64 `Simd16__movemask64` (`al_capi_simd2.al`, `t_w116_movemask64_addp_tree` `2/2`):**
  - Emits exact `4× cmeq.16b -> 4× and.16b -> 4× addp.16b -> 1× fmov x0, d0` (`umov=0`, `2.5×` latency cut), exhaustively verified across all 64 bit positions & non-`0xFF` MSB bytes on `arm64`/`x86_64`/`wasm32`/`riscv64`.
- **`AlAccelMat.gemmBf16Tile2x2` (`bfmmla.4s`) + `macQ31Saturating` (`sqrdmlah.4s`) & Hardware `FEAT_SHA3` Keccak (`t_w116_accel_mat_bfmmla_rdm` `3/3`, `t_w116_keccak_sha3_hw_accel` `2/2`):**
  - Extended `std/intrinsics/accel_mat.al` & umbrella `std/intrinsics/mod.al`, wired `Simd2<u64>.{bcax,rax1}` into `std/crypto/keccak.al` (`60× bcax.16b` + `12× rax1.2d` in `objdump -d`, `17/17` `test_crypto_ct.sh` PASS).
- **6 Verified `std/` SIMD Kernels & Wave 115 Gate #113 (`113/113`):**
  - Integrated SIMD kernels in `std/crypto/blake2b.al` (`xar`/`eor3`), `std/ml/{dequant,flash_attention}.al` (`fmlal`/`fmlal2`/`bfdot`/`dotF16Head`), `std/io/bulk_scan.al`, `std/text/scan.al`, and `std/encoding/csv.al` (`64 B` `anyNonzero`+`movemask64`); added Wave 115 Gate #113 (`11/11` W115 tests) and synced `CHANGELOG.md` & `docs-site/content/reference/`.

---

## [0.115.0] — Wave 115 Milestone: Live `@target(i8mm|bf16|fhm|crc32|dotprod|sme2)`, Hardware `bfmmla`/`bcax`/`rax1`/`sqrdmlah`, `AlAccelMat`, `Crc32cHasher` & `std/intrinsics/mod.al` + Wave 114 Gate #112 (`e71431b3`)

- **Live `@target(crc32|dotprod|i8mm|bf16|fhm|sme2)` Syntax & `comptime` `Target.has*` Folding (`t_w115_live_target_isa_attrs` `2/2`):**
  - Wired `crc32`/`dotprod`/`i8mm`/`bf16`/`fhm`/`sme2` across `parse_mod_members.al`, `comptime_reflect.al`, `llvm_bin_pack.al`, and `llvm_expr_p1.al` so multi-version `@target(...)` functions, `#assert(Target.has*)`, and compile-time `if Target.has*` guards fold and dispatch cleanly across ARM64, `x86_64`, and `wasm32`.
- **Hardware `FEAT_BF16` (`bfmmla`), `FEAT_SHA3` (`bcax`/`rax1`) & `FEAT_RDM` (`sqrdmlah`) Intrinsics (`al_capi_simd3.al`, `t_w115_bfmmla_sha3_rdm_intrinsics` `3/3`):**
  - Extended `DriverCapiSimd3` to `10` ARMv8.6-A AI/matrix/crypto/DSP intrinsics (`346/346 = 100.0%` coverage), verified via `objdump -d` emitting single inlined `bfmmla.4s`, `bcax.16b`, `rax1.2d`, and `sqrdmlah.4s` instructions on ARM64 + bit-exact portable fallbacks on `x86_64`/`wasm32`/`riscv64`.
- **`AlAccelMat` Zero-Alloc Matrix/Quantized Proxies, `std/intrinsics/mod.al` & Streaming `Crc32cHasher` (`t_w115_accel_mat_i8mm_bf16` `3/3`, `t_w115_intrinsics_mod_and_checksums` `2/2`):**
  - Added `std/intrinsics/accel_mat.al` (`gemmI8Tile2x2`, `gemmU8Tile2x2`, `dotU8I8`, `dotBf16Packed`, `dotFp16Packed` + scalar references), umbrella `std/intrinsics/mod.al`, and streaming `Crc32cHasher` (`Equatable`, `Hashable`, `TextOutputStreamable`, `Sendable`, inline-SSO `toHexString()`).
- **Permanent Wave 114 Gate #112 (`112/112`) & `v0.114.0` Docs/CHANGELOG Sync:** Added `run_test_112` (`10/10` W114 tests) and synced `CHANGELOG.md` & `docs-site/content/reference/`.

---

## [0.114.0] — Wave 114: Hardware `FEAT_I8MM`/`BF16`/`FHM` Intrinsics, `TBL4` Base64 & `TBL` Hex, `TargetMask` ISA Feature Tiers, `Blake3.hashDigest`/`AlAccel.lut64`, Final SIMD Stdlib + Wave 113 Gate #111 (`41db5109`)

- **Hardware `FEAT_I8MM`, `FEAT_BF16` & `FEAT_FHM` AI/Matrix Intrinsics (`compiler/driver/al_capi_simd3.al`, `t_w114_i8mm_bf16_fhm_intrinsics` `2/2`, `346/346 = 100.0%` coverage):**
  - Lowered `Simd4.{smmla,ummla,usdot,bfdot,fmlal,fmlal2}` to single inlined ARM64 `smmla`, `ummla`, `usdot.4s`, `bfdot.4s`, `fmlal.4s`, and `fmlal2.4s` instructions (verified via `objdump -d`) plus bit-exact portable fallbacks on `x86_64`/`wasm32`/`riscv64`.
- **Hardware `TBL4` Base64 & `TBL` Hex Encoding (`t_w114_tbl4_base64_hex_accel` `3/3`):**
  - Wired `Simd16<u8>.tbl4` 64 B hardware LUT into `Base64.encode` (single-insn `tbl.16b`) and `Simd16<u8>.tbl` into `Hex.encode` (`0` leaks).
- **Composable `TargetMask` ISA Feature Tiers & `Target.has*` Predicates (`target_mask.al`, `target_facts.al`, `target_prop.al`, `t_w114_target_isa_features` `2/2`):**
  - Added `featArm64V86`/`featArm64Sme2`, orthogonal `extFeat{Crc32,Dotprod,Fhm,I8mm,Bf16,Sme2}`, `Target.has{Crc32,Dotprod,I8mm,Bf16,Fhm,Sme2}`, and path-sensitive narrowing in `TargetProp`.
- **Buffer-Free `Blake3.hashDigest`/`keyedHashDigest`, `AlAccel.lut64`, Final SIMD Stdlib & Wave 113 Gate #111 (`t_w114_blake3_digest_and_accel_lut` `2/2`, `111/111`, `1,344/1,344` files `0` lint):**
  - Added `Blake3.{hashDigest,keyedHashDigest} -> Digest32` (volatile wipe, `17/17` `test_crypto_ct.sh`) and `AlAccel.lut64`; integrated verified SIMD kernels across `std/encoding/{csv,json/json_scan,json/json_string,protobuf/wire}.al`, `std/data/{column,csv_table,table_ops}.al`, and `std/io/bulk_scan.al`; added Wave 113 Gate #111 (`8/8` W113 suites) and synced `CHANGELOG.md` & `docs-site/content/reference/`.

---

## [0.113.0] — Wave 113: Hardware `Simd16.tbl4` & `Bits.crc32c*` Intrinsics, 128-Bit `CpuCaps` & `AlAccel`, 4-Way SIMD Constant-Time `BLAKE3`, Cross-Domain NEON/FMA SIMD Stdlib + Wave 112 Gate #110 (`8243c8de`)

- **Hardware `Simd16<u8>.tbl4` (64 B LUT) & `Bits.crc32c{U8,U32,U64}` Intrinsics (`t_w113_tbl4_crc32c_intrinsics` `2/2`):**
  - Lowered `Simd16<u8>.tbl4` to 1-insn ARM64 `llvm.aarch64.neon.tbl4.v16i8` (`tbl.16b`) and vectorized `4× vpshufb`/swizzle on `x86_64`/`wasm32`/`riscv64`; lowered `Bits.crc32c{U8,U32,U64}` to ARM64 `crc32c{b,w,x}` (`+crc`), `x86_64` SSE4.2 `crc32{b,l,q}` (`+sse4.2`), and Castagnoli fallback (verified via `objdump -d` & RFC 3720 KATs).
- **128-Bit `CpuCaps`, Hardware `Crc32c` & `AlAccel` Single Transparent Proxy (`std/intrinsics/{cpu_caps,crc32c,accel}.al`, `t_w113_cpu_caps_al_accel` `3/3`):**
  - Shipped 12-cluster `IsaCluster` / 128-bit `CpuCaps` (Darwin `hw.optional.arm.caps` + portable fallback, lock-free `Atomic<u64>` `CpuCapsCache`, `TextOutputStreamable`), 4-way 64 B PMULL/PCLMULQDQ + hardware `crc32cx` `Crc32c`, and single transparent proxy `AlAccel` (`dotF32`, `argmaxF32`, `fmaF32`, `xorBytes`, `isAscii`, `crc32c`, `detectedCluster()`).
- **4-Way SIMD Constant-Time `BLAKE3` (`std/crypto/{blake3,blake3_simd}.al`, `2/2`, `17/17` `test_crypto_ct.sh`):**
  - Shipped full `BLAKE3` (`hash`, `keyedHash`, `deriveKey`, streaming `Blake3Hasher`, 4-way SIMD, all 12 official vectors, `55/55` `std/crypto/` `0` lint).
- **Cross-Domain NEON/FMA SIMD Stdlib Integration & Wave 112 Gate #110 (`110/110`, `1,339/1,339` files `0` lint):**
  - Integrated 4p-bSOTA CPU ISA studies (`docs/research/bsota_{al_isa_proxy_acceleration,apple_silicon_hidden_features}.md`) and NEON/FMA SIMD kernels across `std/math/`, `std/ml/`, `std/collections/` (`bulk_ops`, `sort_ops`, `swiss_layout`), `std/encoding/base64.al`, `std/graphics/` (`color_batch`, `signed_distance`, `transform_batch`), and `std/text/`; added Wave 112 Gate #110 (`11/11` W112 suites) and synced `CHANGELOG.md` & `docs-site/content/reference/`.

---

## [0.112.0] — Wave 112: `256`-Field `SemaLayout`/`PackedCodecSynth`/`LayoutSynth`, `4×` PCO/Asm/Analyze/Lint, Concurrency/`PoptrieIPv4` `16×` Route Scale, `std/ml/` 0-Lint Cleanup + Wave 111 Gate #109 (`d438254e`)

- **`256`-Field `SemaLayout`, `PackedCodecSynth` & `LayoutSynth` Parity (`t_w112_sema_layout_256_fields` `3/3`):**
  - Raised `SemaLayout` (`computeTypedStructLayout`/`computePackedStructLayoutFromAst`/`computeStructLayoutFromAst` `64 -> 256` fields), `PackedCodecSynth` (`64 -> 256` fields & `1,024 B` wire records), and `LayoutSynth` (`64 -> 256` fields, `0` leaks).
- **`4×` `LlvmPco`, `LlvmPcoMonoid` & `LlvmAsm` Capacities (`t_w112_pco_asm_high_capacity` `4/4`):**
  - Raised `LlvmPco` allocas (`1,024 -> 4,096` vregs), Span bounds-coalescing buckets (`16 -> 256`), Barrett self-certification (`maxX 1,024 -> 4,096`), `LlvmPcoMonoid` ASCII `||` chain depth (`24 -> 96`), and `LlvmAsm` template scan (`4,096 B`, `16` outputs / `32` inputs, `{0}..{31} -> $0..$31` placeholders; `30/30` PCO strict + `14/14` GREEN-DONE).
- **`4×` `compiler/analyze` & `compiler/lint` Capacities (`t_w112_analyze_lint_high_capacity` `2/2`):**
  - Raised `CfgAnalysis` (`4k -> 16k` blocks / `256` iters), `CloneKernel` (`64k -> 262k` tokens), `DeadCodeKernel` (`64k -> 262k` nodes), `FixProps` (`64 -> 256` decls), and `AlStyleLinter` (`4M` diags / `256` depth).
- **Concurrency & `PoptrieIPv4` `16×` Route Scale, `std/ml/` 0-Lint Cleanup & Wave 111 Gate #109 (`t_w112_concurrency_poptrie_stream` `2/2`, `109/109`):**
  - Conformed `MemoryOrder` (keeping `atomic.al` a pure zero-thread leaf for `--whole-program` single-thread demotion), `ChunkRange`, `ThreadTopology` (`1,024` workers), and `PoptrieIPv4` (`16×` `4,096`-route cap + `PoptrieRouteResult`) to `TextOutputStreamable`; cleaned `5` `W0001`/`W0064` lint violations in `std/ml/` (`1,328/1,328` files `0` lint); added Wave 111 Gate #109 (`12/12` W111 suites) and synced `CHANGELOG.md` & `docs-site/content/reference/`.

---

## [0.111.0] — Wave 111: `4×` SemIR/Graph/Comptime/Const/PostRA-CT/GPU Capacities, `O(V+E)` `kahnTopoSortFast` (`742` RUP Proofs), Core `Box`/`Shared`/`Lazy`/`Search`, Cody-Waite FMA `FloatMath` & `std/ml/` Refinements + Wave 110 Gate #108 (`3d0f7f0c`)

- **`4×` SemIR v2 Optimizer, Verifier, Pentagon & LRAT Capacities (`t_w111_semir_opt_verify_caps` `3/3`):**
  - Raised `SemVerifyPass` `secBits` (`16 -> 64` = `4,096` insts tracked for CT taint), `AegraphOpt` stack fast path `4×` (`64 -> 256` CFG blocks, `128 -> 512` insts, `18/18` TV rules), added `256`-node bit-parallel `SemPentagon` domain, and raised `SemLratChecker` (`512 -> 2,048` vars & `16,384` replay steps, `0` leaks).
- **`4×` `ComptimeReflect`, `ConstCheck`, `PostRaCtCert` & `GpuFaialWarp` Capacities (`t_w111_comptime_const_ct_caps` `4/4`):**
  - Raised `ComptimeReflect` (`64 -> 256` struct fields), `ConstCheck` (`16 -> 64` depth & kids), `PostRaCtCert` (`262k` ARM64 words / `96` CFG iters / `65k` Mach-O syms, `18/18` adversarial CT + `17/17` crypto CT PASS), and `GpuFaialWarp` (`512` witness / `128` accesses / `256` collectives, `0` leaks).
- **`4×` Graph & `SemPipeline` Capacities + `O(V+E)` `kahnTopoSortFast` (`t_w111_graph_pipeline_caps` `2/2`):**
  - Raised `CfgDomGraph` & `CallGraph` (`10M -> 40M` nodes / `100M -> 400M` edges), added RUP-verified `O(V+E)` `SelfHostGraph.kahnTopoSortFast`, and raised `SemPipeline` (`4,096 -> 16,384` fns/module / `64` CT findings / `2 MB` C11 cap; `al_cli.al` now proves **`742` RUP proofs**).
- **Core `Box`/`Shared`/`Lazy`/`Search`, `FloatMath`/`std/ml/` Refinements & Wave 110 Gate #108 (`t_w111_core_box_shared_lazy_search` `3/3`, `108/108`):**
  - Added non-consuming `TextOutputStream` summaries on `Box` & `Shared` (zero raw pointer exposure), conformed `LazyError`/`LazyCell`/`OnceLock` & `SearchResult` to `TextOutputStreamable`, raised `SharSearch` verified bound `4×` to `4.29B`, refined Cody-Waite FMA `FloatMath` & `std/ml/` kernels, added Wave 110 Gate #108 (`108/108` incl. live `show --callers` `L14: test`), and synced `CHANGELOG.md`, `README.md`, & `docs-site/content/reference/`.

---

## [0.110.0] — Wave 110 Milestone: `OutputSpan` + `numeric` Extended-Primitive Fix, `4×` `SpecVerifier`/Protocol-Axiom Capacities (`736` RUP Proofs), Accurate `show --callers` in `test` Blocks, 5-Target Scorecard & Wave 109 Gate #107 (`53f344da`)

- **Compiler Fix — `OutputSpan` + `al.std.core.numeric` Extended Primitives (`ownership_linear.al`, `t_w110_numeric_output_span_bugfix` `2/2`):**
  - Fixed `OwnershipLinear.isOutputSpanNonScalarCtor` to check `SemaTable.resolvePrimitiveToken` before `flags == 0x20` so extended scalar primitives (`u64`/`u32`/`i64` from `al.std.core.numeric`) are never misclassified as aggregate structs while `OutputSpan<Struct>` and all SR-23 struct-init mismatches remain rejected (`293/293` soundness PASS, `0` leaks).
- **`4×` Formal Verifier & Protocol-Axiom Capacities (`spec_{verify,verify_eval,safety}.al`, `axiom_{env,verify}.al`, `protocol_axioms.al`, `t_w110_spec_axiom_high_capacity` `4/4`):**
  - Raised `SpecVerifier` (`32 -> 128` locals, `16`-deep `if`/`switch`, `12`-deep `forRange`), `SpecEval` (`48`-deep expr, `0x7FFF_FFFF` bitmask), `SpecSafety` (`64`-deep, `256`-iter unroll), and `AxiomVerifier`/`ProtocolAxioms` (`64`-deep, `16` axiom params, `24` fields, `800`-word env; `al_cli.al` now proves **`736` RUP proofs**, `293/293` soundness PASS).
- **Accurate `show --callers` Inside `test` Blocks & `4×` Introspection Capacities (`al_{introspect,inspect}.al`, `t_w110_introspect_callers_caps` `2/2`):**
  - Fixed `DriverIntrospect.stepShowCaller` via `detectTestScope` so call sites inside `test "..."` / `throws test "..."` report the enclosing test name (`L14: test ...`) instead of blaming the previous `fun`, and raised `al_introspect.al` & `al_inspect.al` arenas/scan caps `4×` (`9/9` `test_waves_e2e.sh` PASS).
- **5-Target Real-World Ecosystem Scorecard & Wave 109 Gate #107 (`107/107`):**
  - Verified `5/5` production targets `100%` GREEN (`Keystone 2.0` `130.5 ms` verify / `371` RUP / `40/40` `0` leaks / `A11yAuditor 0`, `AemiWire` `63.4 ms` / `5/5` TLA+ / `3/3` Z3 / `43/43` Swift, `Sudoku` `6.1 ms`, `Taquin` `4.2 ms`, `Benchmarks/twelve-dollar/` `40.8 ms` / `7/7` / `42/42` SPEC), added Wave 109 Gate #107 (`11/11` W109 suites + `129`-defer fail-closed lock), and synced `docs-site/content/reference/` & `CHANGELOG.md`.

---

## [0.109.0] — Wave 109: P0 `gate.sh` `errexit` & Soundness Fixes, `32×` `LlvmEgraphOpt` (`32,768` Vregs), `4×` Lexer/C11/Script Capacities, Core Niche/Tape/ByteWriter/Numeric + Wave 108 Gate #106 (`8b583a08`)

- **P0 Gate/CI Soundness Hardening (`scripts/{gate,test_waves_e2e,test_cert_corrupt_fuzz}.sh`, `78_inv_17_defers_fail_closed.al`):**
  - Fixed P0 Bash `errexit`-swallowing bug in `scripts/gate.sh` by removing `if`/`|| true` suppression around `run_step`/`run_wave` so every subcommand failure inside every `step_*` fails closed immediately.
  - Updated `fixtures/verify/reject/78_inv_17_defers_fail_closed.al` to `129` defers matching Wave 102's `128`-defer cap (restoring `293/293` soundness), and restored `scripts/test_waves_e2e.sh` (`9/9` incl. live PGO) & `scripts/test_cert_corrupt_fuzz.sh` (`300+` certificate-corruption mutants + C11 ASan+UBSan fuzzer).
- **`32×` `LlvmEgraphOpt`, `LlvmBuilder` & `LlvmBinPack` Capacities (`t_w109_llvm_ir_egraph_caps` `4/4`):**
  - Raised `LlvmEgraphOpt` virtual-register alias table `32×` (`1,024 -> 32,768`, 0-alloc `stack: 1024` fast path + leak-free heap upgrade, 4-pass saturation, CT-6 firewall preserved), `LlvmBuilder` full `2..8192` pow2 shifts & commutative LHS folding, and `LlvmBinPack` `4×` attribute/predicate scans (`0` leaks).
- **`4×` Lexer/C11 Seed Emitter & `4×–8×` Script Mode/Cache Capacities (`t_w109_lexer_c11_high_capacity` `2/2`, `t_w109_script_high_capacity` `2/2`):**
  - Added 24-digit `C11Buf.putU64`, raised `C11Ast` `emitStructSizeAssert` (`64 -> 256` fields & `_b[1024]`), `C11Stmt` `emitCleanupsRange` (`24 -> 96` + guarded-switch & `0xFF` mask fix), `DriverScript` REPL (`256 KiB`/`1 MiB`), `DriverScriptCache` (`512 MiB` script / `256 MiB` stdin / `8 KiB` key / `16 KiB` env), and `DriverScriptMeta` (`256` transitive deps & `32` depth).
- **Core NichePack, Tape, ByteWriter & Numeric + Wave 108 Gate #106 (`t_w109_core_niche_tape_numeric` `3/3`, `106/106`):**
  - Conformed `BoundedModQ` (`NichePackedU32` `16.7M` cap), `TapeEntry`, `CheckedByteWriter` (`+ remaining/reset`), and `CheckedI64`/`SatU64` to `TextOutputStreamable` (`0` leaks), added Wave 108 Gate #106 (`12/12` W108 suites), and synced `docs-site/content/reference/` & `CHANGELOG.md`.

---

## [0.108.0] — Wave 108: `4×` TPDE Native Backends (`1,024` Vregs), `4,096`-Pkg Monorepo `compiler/pkg/`, `4×–16×` Driver Pkg/Analyze/Diag, `SemVer`/`Bytes`/`ObjectPool` + Wave 107 Gate #105 (`54a3736b`)

- **TPDE Native Backends `4×` Capacities (`compiler/tpde/{arm64,x86_64,riscv64,driver}.al`, `t_w108_tpde_native_high_capacity` `2/2`):**
  - Raised ARM64, `x86_64`, and RISC-V 64 TPDE vreg ceilings (`256 -> 1,024`) with shared `buildLastUse1024`/`reclaimDead1024` GPR reclamation (preserving all RUP `ensures` contracts) and raised `DriverTpde` code/object/MAP_JIT/Wasm buffers `4×–8×` (up to `64 KiB`, `0` leaks).
- **Monorepo-Scale `compiler/pkg/` `4×` Capacities (`compiler/pkg/`, `t_w108_pkg_monorepo_caps` `5/5`):**
  - Raised `PkgResolver` & `HierSeal` (`1,024 -> 4,096` packages & `65,536 -> 262,144` files), `PkgLockfile` (`4,096` AL-SEC-36 grants / `4 MB` output), `AlMeta` (`16,384` symbols & `4,096` deps with CH-10 early cutoff), and `AlCertBundle` (`512 -> 2,048`-word embedded proofs, `0` leaks).
- **Driver `PkgCli`, `Analyze` & `Diag` `4×–16×` Capacities (`compiler/driver/{al_pkg,al_analyze,al_diag}.al`, `t_w108_driver_pkg_analyze_diag_caps` `2/2`):**
  - Raised `DriverPkgCli` `al doc --check` symbols (`1,024 -> 16,384`, `16×`), SMT/witness `16 KiB`, SBOM `4 KiB`; `DriverAnalyze` clone hash table (`4,096 -> 32,768`, `8×`) & AST/extra `256k`; `DriverDiag` `AL_SRC_POOL_MB` ceiling (`1 -> 4 GiB`), `80` diagnostics/run, `32 KiB` render buffers.
- **Core `SemVer`, Full 64-Bit `Bytes` & `ObjectPool` + Wave 107 Gate #105 (`t_w108_core_version_option_bytes` `3/3`, `105/105`):**
  - Conformed `SemVer` & `ObjectHandle` to `TextOutputStreamable` (+ SSO `toString()`), added `Bytes.{putSigned (i64.min/i64.max),putHex,writeHex}`, raised `ObjectPool<T>` max capacity `4×` (`4.19M`) + `writeSummary`/`summaryString` (`0` leaks), added Wave 107 Gate #105 (`10/10` W107 suites), and synced `docs-site/content/reference/` & `CHANGELOG.md`.

---

## [0.107.0] — Wave 107: `32`-Shard Bit-Exact Reproducible Parallel Codegen (`bootstrap 54s -> 18s`, `stage2.o` in `3.73s`!), `64`-Job Test Runner, `4×` LSP/DocVerify/LintDir, `Array`/`String`/`TextSpanSink` + Wave 106 Gate #104 (`adfb6487`)

- **`32`-Shard Bit-Exact Reproducible Parallel LLVM Codegen (`al_par.al`, `al_llvm_link.al`, `t_w107_par_32_shards` `2/2`):**
  - Raised `DriverPar` parallel LLVM codegen shards/workers (`8 -> 32`) with deterministic `canonicalShardCount` (independent of `AL_JOBS`/host cores → bit-exact Stage-0/1/2 fixed point across `AL_JOBS=4` & `AL_JOBS=10`) and raised multi-obj linker argv (`200 -> 256`):
    - Full 3-way `bootstrap`: `54s -> 18s` (**`3.0×` faster!**)
    - Stage-2 `-O3` self-host `313`-file `.o` build: `16.18s -> 3.73s` (**`4.3×` faster!**)
    - Cold `-O2` self-host build: `41.27s -> 11.14s` (**`3.7×` faster!**)
    - `gate: selfhost`: `100s -> 59s` (**`1.7×` faster!**)
- **`64`-Job Parallel Test Runner, `4×` `DriverLintDir`, `DriverLsp` & `DriverDocVerify` (`t_w107_runner_lint_dir_caps` `2/2`, `t_w107_lsp_docverify_fmtdir_caps` `3/3`):**
  - Raised `DriverRunner` (`32 -> 64` parallel test jobs, `128` forwarded flags, `160` `cArgv`, `16,384` suites, `2 MiB` path pool), `DriverLintDir` (`4×` directive/fix/suggestion buffers), `DriverLsp` (`1 MB` JSON-RPC, `65k` tokens, `131k` AST/extra, `512` symbols, `64 KiB` responses), and `DriverDocVerify` (`4 MB` files, `1,024` snippets/file, `64`-deep dir walk, `16,384` paths).
- **Core `Array`, `String` & `TextSpanSink` Scale & Helpers + Wave 106 Gate #104 (`t_w107_array_string_stream_caps` `3/3`, `104/104`):**
  - Added `Array<T>.{writeSummary,remainingCapacity}` + overflow guard, `String.{isInlineSSO,remainingCapacity,reserveCapacity}` + bulk SSO→heap promotion (preserving exact 24 B inline SSO), and `TextSpanSink.{isEmpty,isFull,remainingCapacity,reset}` (`0` leaks), added Wave 106 Gate #104 (`9/9` W106 suites), and synced `docs-site/content/reference/` & `CHANGELOG.md`.

---

## [0.106.0] — Wave 106: `32`-Level Nested Field Read+Write Symmetry, `64`-Worker Parallel Frontend & `64 KiB` Bundle Caps, `4×` Graphics & Data Scale + Wave 105 Gate #103 (`a8f9715d`)

- **Full `32`-Level Nested Field Read + Write Symmetry & `64`-Field Tuples (`llvm_expr_p1.al`, `llvm_expr_p5.al`, `t_w105_nested_chain_and_cli_batch_caps` `2/2`):**
  - Raised `inferExprOwnerPrefix` (`8 -> 32`), `unwrapOwnerExpr` (`8 -> 32`), tuple field index (`tidx < 8 -> 64`), and `memberRootToken` (`8 -> 32`), proving direct 12-level reads, 11-level mutating method write-back, and indexed 12-level reads (`0` leaks).
- **Enterprise `std/graphics/` `4×` Ceilings & Summaries (`std/graphics/`, `t_w106_graphics_high_capacity` `3/3`):**
  - Raised `DisplayList` (`4.19M` cmds / `128` clips), `VectorOutline` (`262k` pts / `16k` contours & layers), and `Framebuffer` (`32,768×32,768`) + non-consuming `TextOutputStream` summaries (`0` leaks).
- **High-Scale `std/data/` Columnar, Table & `groupBy`/`join` Ceilings (`std/data/`, `t_w106_data_column_table_caps` `2/2`):**
  - Raised `ValidityOps` (`67M` rows), `Table.findColumn` (`16k`) & `512 B` cells, added `GroupByOptions.highCapacity()` (`16.7M`) & `JoinOptions.highCapacity()` (`200M`) preserving hardened DoS defaults + `TextOutputStream` summaries (`0` leaks).
- **Enterprise macOS Bundle, `64`-Worker Parallel Frontend & Wave 105 Gate #103 (`al_bundle.al`, `al_fe_par.al`, `t_w106_bundle_and_fepar_caps` `2/2`, `103/103`):**
  - Raised `DriverBundle` (`64 KiB` `al.toml`, `16 KiB` `Info.plist`, `32` helpers/daemons, `1,024 B` paths, `8 MiB` WASM) and `DriverFePar` (`8 -> 64` workers with overflow-safe deterministic `reduceWorkerStats` & `4×` parallel pool alignment), added Wave 105 Gate #103 (`11/11` W105 suites), and synced `docs-site/content/reference/` & `CHANGELOG.md`.

---

## [0.105.0] — Wave 105 Milestone: `32`-Level Nested Field Chains, `512`-File CLI Batches, `8,192`-Label C-API RT, Enterprise UI (`262k`/`65k`/`512`) & DoS-Safe JSON/TOML/YAML Scale + Wave 104 Gate #102 (`62f33a61`)

- **Nested Field Chains & CLI Batch Buffers (`llvm_ast_assign.al`, `llvm_expr_p3.al`, `al_cli_aux.al`, `t_w105_nested_chain_and_cli_batch_caps` `2/2`):**
  - Raised nested struct field mutation/compound/`inout`/indexed chains (`8 -> 32` levels) and `DriverCliAux.splitBatchArgs`/`runBatchTest` buffers (`32 -> 128` flags, `64 -> 512` files, `104 -> 648` `cArgv`, `0` leaks).
- **LLVM C-API Runtime & `[[assembly]]` Target Capacities (`al_capi_rt_{core,buf}.al`, `al_asm_targets.al`, `t_w105_capi_rt_high_capacity` `4/4`):**
  - Raised `DriverCapiRtCore.bodyHasBackEdge` (`1,024 -> 8,192` labels), `DriverCapiRtBuf` `ps`/`ca` (`8 -> 32`), and `DriverAsmTargets` (`16 -> 128` `[[assembly]]` targets, `32` argv, `512` `cArgv`, full 20-digit `formatU64Dec`).
- **Enterprise UI Arena, `A11yTree` & `CommandRegistry` Scale (`std/ui/`, `t_w105_ui_high_capacity` `3/3`):**
  - Raised `UIScene` (`65k -> 262k` nodes / `4 MiB` text / `256` scroll containers), `A11yTree` (`16k -> 65k` nodes / `1 MiB` text / `512` diffs), and added `16..512`-entry `CommandRegistry` + `TextOutputStreamable` summaries (`0` leaks).
- **DoS-Safe High-Scale JSON/TOML/YAML & Wave 104 Gate #102 (`t_w105_encoding_scale_caps` `2/2`, `102/102`):**
  - Added configurable `JSONTape.parseStats` (up to `1M` nesting, default `64` fail-closed), `TOML.scanSummary` (up to `1M` entries), and `YAML.scanSummary` (up to `1M` entries / `1,024` indent) with `TextOutputStreamable` summaries (`4/4` protocol oracles PASS, Sudoku `3.59 ms` / Taquin `2.90 ms`), added Wave 104 Gate #102 (`12/12` W104 suites), and synced `docs-site/content/reference/` & `CHANGELOG.md`.

---

## [0.104.0] — Wave 104: `4×–8×` Capacities Across TPDE Wasm32, TCB Formal Certifier, Formatter/Diagnostics/Imports & `HierSeal` + `455×` Keystone & `86×` Twelve-Dollar Verified Speedups (`7e6ce39c`)

- **TPDE Wasm32 High Capacities (`compiler/tpde/wasm32{,_ext}.al`, `t_w104_tpde_wasm32_high_capacity` `3/3`):**
  - Raised `TpdeWasm32Enc` CFG blocks (`64 -> 256`), `maxVreg` (`512 -> 2,048`), `fnBody` (`16k -> 32k`), `emitModule` `fnCount` (`32 -> 128`), and `TpdeWasm32Ext` float/string scan limits (`16/64/512 -> 128/512/4,096`).
- **TCB Formal Proof Certifier `4×` Capacities (`compiler/tcb/{al_cert,tnum_core,sat_core}.al`, `t_w104_tcb_high_capacity` `4/4`):**
  - Raised `AlCertKernel` EUF equalities (`64 -> 256`), zero-copy `BV_TNUM` payloads (`2,064` words), RUP (`512 -> 2,048`), Farkas (`32/16/256 -> 128/64/4,096`), Octagon (`64 -> 256`), `TcbTnumCore` (`64`/`256`), and `TcbSatCore` DPLL decision depth (`256`, fail-closed).
- **Formatter, Diagnostics, `ImportScanner` & `HierSeal` Scale (`t_w104_lint_format_import_caps` `3/3`, `t_w104_pkg_scale_caps` `2/2`):**
  - Raised `FormatSemi` (`32 -> 256` stmts, 4 RUP proofs), `DiagFmt` (`64` related spans & 24-digit buffers), `DiagBag` (`64 -> 512` diagnostics across all 5 renderers), `ImportScanner` (`1,024`-char idents & `64` dotted segments), and `HierSeal` (`1,024` packages / `65,536` files).
- **Verified Production Speedups & Wave 103 Gate #101 (`101/101`):**
  - Measured on production repos: **Keystone 2.0** (`172` files) `al verify`: `52,492 ms -> 115.33 ms` (**`455×` faster!**); **`Benchmarks/twelve-dollar/`** `al verify`: `3,424 ms -> 39.78 ms` (**`86×` faster!**); **AemiWire** `al verify`: `67.45 ms`; added Wave 103 Gate #101 (`13/13` Wave 103 suites) and synced `docs-site/content/reference/` & `CHANGELOG.md`.

---

## [0.103.0] — Wave 103: Century Gate #100 (`100/100`), `4×–8×` Capacities Across AST Parser, HIR, `ExprSynth`, & `Dynamic`/`Attr`/`KeyPath`/`OptionSet` (`1fcdd808`)

- **AST Statement, Expression & Type Parser Capacities (`parse_{stmt,expr,type}.al`, `t_w103_parser_high_capacity` `3/3`):**
  - Raised `parse_stmt.al` (`256` catch arms, `128`/`64` patterns, `64` multi-clauses, `512` block stmts, `64` decomp names), `parse_expr.al` (`128` call args & tuple elems, `256` Pratt stack, `32` optional-chain guards), and `parse_type.al` (`64` generic args, `256` precedence pop, `0` leaks).
- **HIR Lowering & Full 64-Bit `HirPretty` Capacities (`hir_{lower,pretty,types}.al`, `t_w103_hir_high_capacity` `5/5`):**
  - Raised `hir_lower.al` (`128` call args, `256` switch arms removing `& 0xFF` wrap, depth `32 -> 128`, `512` block stmts & module decls), `hir_pretty.al` (full 20-digit `putU64`/`putI64` & `128 B` span preview), and `hir_types.al` (`1,024`-param fn sig interning, `0` leaks).
- **`ExprCaptureSynth`, `ExprPipeFuse`, `ExprMonadSynth`, `DynamicSynth`, `AttrSynth`, `KeyPathTlsSynth` & `OptionSetSynth` (`t_w103_expr_synth_high_capacity` `2/2`, `t_w103_attr_keypath_dynamic_caps` `3/3`):**
  - Raised `ExprCaptureSynth` (`16 -> 128` custom ops), `ExprPipeFuse` (`16 -> 64`-char pipeline var names & `8 -> 32`-line pipelines), `ExprMonadSynth` (`8 -> 32` monadic stages), `DynamicSynth` (`64` structs / `256` bindings / `1,024` header scan), `AttrSynth` (`256 -> 512` `CaseIterable` cases), `KeyPathTlsSynth` (`32 -> 128` KeyPaths / `512` type scan), and `OptionSetSynth` (`8k -> 64k`).
- **Permanent Century Gate #100 (`100/100`) & `v0.102.0` Docs/CHANGELOG Sync:** Added `run_test_100` (`13/13` Wave 102 suites, full `15/15` `scripts/gate.sh` in `305s`) and synced `docs-site/content/reference/` & `CHANGELOG.md`.

---

## [0.102.0] — Wave 102: `4×–8×` Capacities Across `@resultBuilder`, `@derive(Observable)`, `ValueDerive`, Macros, `SendableScan`, `InvariantVerify`, `Ownership`, AST, `CodableSynth` & `@propertyWrapper` + Wave 101 Gate #99 (`d1c4c192`)

- **`@resultBuilder`, `@derive(Observable)` & `ValueDerive` Capacities (`result_builder_synth.al`, `observable_synth.al`, `value_derive_synth.al`, `t_w102_builder_derive_high_capacity` `4/4`):**
  - Raised `ResultBuilderSynth` statements/block & local custom attrs (`32 -> 256`, `splitTopStatements` `16k -> 64k`) and `ObservableSynth`/`ValueDeriveSynth` field caps (`64 -> 256` with UB-safe `(bitIdx & 63)` mask folding, `0` leaks).
- **Declarative & Procedural Macro Capacities (`macro_expand.al`, `proc_macro_synth.al`, `t_w102_macro_high_capacity` `2/2`):**
  - Raised `MacroExpand` (`16 -> 128` macros, `8 -> 32` params/args, `16 -> 64` hygienic locals, 24-digit decimal) and `ProcMacroSynth` (`16 -> 64` proc macros, `8 -> 32` params/args, `Code.repeat` `64 -> 256`, `0` leaks).
- **`SendableScan`, `InvariantVerify` & `Ownership` Capacities (`sendable_scan.al`, `invariant_{scan,verify}.al`, `ownership_{env,stmts}.al`, `t_w102_ownership_invariant_high_capacity` `3/3`):**
  - Raised `SendableScan.lookupOuterKind` (`64 -> 512`, full 512-slot reverse-scan symmetry with `SendableCheck`, shadows `128`, kids `64`), `InvariantVerify`/`Scan` (`32 -> 128` struct fields & defers `128`), and `OwnershipEnv`/`Stmts` (24 digits, depth/unwind `128`, `0` leaks).
- **AST Protocol/Mod/Computed, `CodableSynth` & `PropertyWrapperSynth` Capacities (`parse_{protocol,mod,computed}.al`, `codable_synth.al`, `property_wrapper_synth.al`, `t_w102_ast_codable_wrapper_caps` `4/4`):**
  - Raised `AstProtocolParser` (`32 -> 128` members, `8 -> 32` axiom params, `16 -> 64` preds), `AstModParser`/`AstComputedParser` (`64` clauses), `CodableSynth` (`64 -> 256` fields with `i < 64` shift guard & `64`-deep secret scan), and `PropertyWrapperSynth` (`16 -> 64` wrapper types & `128` wrapped locals/fields).
- **Permanent Wave 101 Gate #99 (`99/99`) & `v0.101.0` Docs/CHANGELOG Sync:** Added `run_test_99` (`14/14` Wave 101 suites) and synced `docs-site/content/reference/` & `CHANGELOG.md`.

---

## [0.101.0] — Wave 101: Deep `4×–16×` Compiler Capacity Expansion Across Codegen, SemIR v2, Verifier & Synth/WIT + Wave 100 Century Gate #98 (`d191be8e`)

- **Codegen & Sema High Capacities (`llvm_ast_stmt.al`, `llvm_expr_p4.al`, `symbols_index.al`, `t_w101_switch_params_proto_caps` `4/4`):**
  - Raised `flushTryDefers` labels (`16 -> 256`), `runDefers` (`16 -> 64`), `tryLowerYieldInoutCall` (`12 -> 64`), `LlvmExprP4` param/default loops (`16 -> 64` with UB-safe `k >= 32` shift guard), `registerProtoDefaults` (`16 -> 128`), and `calcInoutMask` (`16 -> 32`), proving 48-arm integer `switch`, 24-arm `Str` `switch`, and 20-method protocol defaults (`0` leaks).
- **SemIR v2 High Capacities (`lower_expr.al`, `lower_ast.al`, `emit_c11.al`, `check_ifc.al`, `emit_ct_audit.al`, `t_w101_semir_high_capacity` `5/5`):**
  - Raised `SemExprLower` iterative stacks (`64 -> 256`), `SemAstLower` defers (`32 -> 128`), `SemC11Emit` `bpIds` (`32 -> 256`), `SemIfcCheck` taint (`32 -> 256`) & fixpoint passes, and `SemCtDmpAudit` `secBits` (`16 -> 64` words = `4,096` instructions tracked, `0` leaks).
- **Verifier, `SendableCheck`, `SynthCore`, `ExprOpSynth` & `WitComponentEmit` (`t_w101_verifier_high_capacity` `3/3`, `t_w101_synth_wit_high_capacity` `2/2`):**
  - Raised `SendableCheck` local tracking (`64 -> 512`, nesting depth `20 -> 64`), `SpecEnv` (`32 -> 256` variables), `SelfHostCheckWalk` & `ActorProtoCheck` scans (`256`/`512`), and `SynthCore`/`ExprOpSynth`/`WitComponentEmit` `4×–8×` (full 64-bit 24-digit `pushUsize`, `128` custom attrs & WIT exports).
- **Permanent Wave 100 Century Gate #98 (`98/98`) & `v0.100.0` Docs/CHANGELOG Sync:** Added `run_test_98` (4 W100 suites `11/11` + permanent `< 500 ms` `std/ui/dsl/app.al` compile-speed ratchet) and synced `docs-site/content/reference/` & `CHANGELOG.md`.

---

## [0.100.0] — Wave 100 Century Milestone: `216×` Frontend Speedup & `4m40s` Full Gate (`5.4×` Faster), `4×–16×` Compiler Capacities, Scope-Boundary & `else-if` Soundness Fixes & Wave 99 Gate #97 (`cc6a5004`)

- **`216×` Frontend Speedup & `5.4×` Faster Full `15/15` Gate (`existential_synth.al`, `al_derive.al`, `t_w100_existential_and_doctest_perf` `3/3`):**
  - Hoisted `ExistentialSynth.collectUniverseAnyInfo` once per compile, fast-path skipped files without `any P` or referenced local protocols (`0` `srcPool` bloat), fixed quote-escape scanning, and scoped `modeCode 108` (`--doc`) `DocTestExtract` strictly to the target file:
    - `al check --auto std/ui/dsl/app.al` (77 files): `9,518 ms -> 44.08 ms` (**`216×` faster!**)
    - `al test --auto --doc std/ui/dsl/app.al`: `38,212 ms -> 3,182 ms` (**`12×` faster**; parse+sema `814×` faster!)
    - Full `15/15` `scripts/gate.sh`: `1,513s (25m) -> 280s (4m40s)` (**`5.4×` faster!** `devtools` `661s -> 155s`, `tests` `329s -> 158s`, `examples` `96s -> 16s`).
  - Raised `ExistentialSynth` capacities `4×` (`16 -> 64` protocols/conformers/struct fields, `256 KiB -> 4 MiB` universe).
- **`4×–16×` Higher Compiler Capacities & 2 Soundness Fixes (`t_w100_high_capacity_generics_protos` `4/4`, `t_w100_driver_high_capacity` `2/2`, `t_w100_diagnostics_and_synth_caps` `2/2`):**
  - Raised heap-backed `LlvmBinEmit.packOpaqueSpecs` to `1,024` `some P` specializations (`c0: 256`, `c1: 64`, `g0: 32`, generic fun/struct conformers `128`, protocol defaults `64`); fixed `LlvmProto.hasUnboundedForCond` non-block `else-if` traversal and `resolveOpaqueArgStructTok`/`resolveGenericStructArgTok` function/test scope boundaries (`isScopeBoundary`).
  - Raised `DriverLinkArgs`/`DriverLinkManifest` to `64` `-l`/`-L`/`-framework` entries (`16 KiB` pool, `256B`/`1024B` names/dirs, `64 KiB` `al.toml`, `12` ancestor walk), `4×` `al_cli.al` pool ceilings (`128M`/`512M`/`256M`), and `8×` TOML scan limits.
  - Raised `SymbolsTarget`/`ExprSugarSynth` caps `4×–8×` (`sBuf 64 KiB`, `vLo`/`vHi 64`, `16` captures, `512` worklists) and conformed `AnalyzerSummary`, `LeakFinding`, `DeadwoodFinding`, and `CloneFinding` (`std/diagnostics/`) to `TextOutputStreamable`.
- **Permanent Wave 99 Gate #97 (`97/97`) & `v0.99.0` Docs/CHANGELOG Sync:** Added `run_test_97` (repo-wide zero `Bytes.equals(` across `std/`+`examples/`+`Benchmarks/`, multi-`some P` `9/9`, `al doc --sync-check`) and synced `docs-site/content/reference/` & `CHANGELOG.md`.

---

## [0.99.0] — Wave 99: Multi-`some P` Capacity Upgrade, Pre-1.0 `README.md`/Book Refresh, Repo-Wide Zero `Bytes.equals(`, `TextOutputStream` IO/Net/UI & Wave 98 Gate #96 (`5a53bbae`)

- **Compiler Fix — Multi-`some P` Monomorphization Capacity Upgrade (`llvm_proto.al`, `llvm_bin.al`):**
  - Raised `LlvmProto.seedTwoOpqTuples` & `seedCrossModuleOpaqueTuples` conformer capacity (`c0: 16 -> 64`, `lim0: 8 -> 64`, `lim1: 8 -> 16`) and `LlvmBinEmit.packOpaqueSpecs` specialization cap (`48 -> 128` tuples, `seenTags: 64 -> 128`), eliminating cross-module `TextOutputStreamable × TextOutputStream` truncation when `> 8` conformers are imported together (`+0` net LOC).
- **Pre-1.0 Onboarding Docs & Repo-Wide Zero `Bytes.equals(` (`README.md`, `docs-site/content/book/{01,10}*.md`, `Benchmarks/twelve-dollar/`):**
  - Refreshed `README.md`, `01-get-started.md`, and `10-packages-testing-and-docs.md` with `al init --list` (5 templates), `al doctor --json`, `al version --json`, declarative `al.toml` `[link]`/`[link.macos]`/`[link.linux]`, `BSOTA-57` Apple-native UI, and `BSOTA-56` `TextOutputStream` (`38/38` snippets PASS, `34` synced, Esperluette `633` pages `0` errors).
  - Eliminated remaining `Bytes.equals`/`AppBytes.equals` calls in `Benchmarks/twelve-dollar/src/app/{bytes,jwt,api}.al` (`-8` LOC, `0` `Bytes.equals(` call sites across `std/` + `examples/` + `Benchmarks/`).
- **`TextOutputStream` IO/Net & UI Core (`BSOTA-56`/`BSOTA-57` — `t_bsota56_io_reactor_utun_stream` `3/3`, `t_bsota57_ui_paint_reconcile_stream` `3/3`):**
  - Conformed `SpanReader`, `OutputSpanWriter`, `StreamProgress`, `ReactorError`, `ReactorEvent`, `UtunError`, and `UtunInfo` to `TextOutputStreamable`.
  - Conformed `PaintStats` (+ `UISceneEngine.paintWithStats`), `ObservationRegistrar`, `ReconcileOp`, and `ReconcileStats` to `TextOutputStreamable` (`0` leaks).
- **Permanent Wave 98 Gate #96 (`96/96`) & `v0.98.0` Docs/CHANGELOG Sync:** Added `run_test_96` (incl. permanent zero-`Bytes.equals` stdlib ratchet) and synced `docs-site/content/reference/` & `CHANGELOG.md`.

---

## [0.98.0] — Wave 98: Zero `Bytes.equals` Across All 579 `std/` Modules, `TextOutputStream` Encoding/UI Core, 5-Target Pre-1.0 Ecosystem Sweep & Wave 97 Gate #95 (`64d8a71a`)

- **Zero `Bytes.equals` Call Sites Across All 579 `std/` Modules:**
  - Eliminated all final `22 -> 0` `Bytes.equals` call sites across `std/encoding/{toml,view,pointer}.al`, `std/encoding/json/{rpc,writer,codable,builder,patch}.al`, and `std/http/auth.al` using native zero-alloc `Span<u8> ==` (`0` call sites outside `std/core/bytes.al`, `4/4` protocol & differential oracles PASS).
- **`TextOutputStream` Encoding & UI Core (`BSOTA-56` / `BSOTA-57` — `t_bsota56_encoding_leb_query_stream` `3/3`, `t_bsota57_ui_core_stream` `3/3`):**
  - Conformed `LEB128Value`, `PlistEntry`/`PlistSummary` (+ `Plist.{writeXml,writeOpenStep}`), and `QueryResult` to `TextOutputStreamable`.
  - Conformed `ProposedSize`, `UIEvent`, `SurfaceMetrics`/linear `SoftwareSurface` (non-consuming borrow), and `VisibleRange` to `TextOutputStreamable` (`0` leaks).
- **Pre-1.0 5-Target Real-World Ecosystem Sweep & Wave 97 Gate #95 (`95/95`):**
  - Verified `5/5` real-world targets `100%` GREEN on `al 0.97.0+w97` (`Keystone 2.0` `40/40` `0` leaks `A11yAuditor 0` signed `.app`, `AemiWire` `5/5` TLA+ `3/3` Z3 `43/43` Swift 3-slice XCFramework, `Sudoku` `6/6` `30,993 B` WASM, `Taquin` `2/2` `37,370 B` WASM, `Benchmarks/twelve-dollar/` `7/7` zero-flag tests & `42/42` SPEC PASS), added Wave 97 Gate #95 (`95/95`), and synced `CHANGELOG.md` & `docs-site/content/reference/` for `v0.97.0`.

---

## [0.97.0] — Wave 97: SplitMix64 `some P` 12-Bit Tag Collision Fix, `al doctor --json` `std_ok` & `al init/new --list`, 100% Per-File `std/` Doc Sharding (`-42%` Gate Time), `TextOutputStream` HTTP/Font & Wave 96 Gate #94 (`e9497a36`)

- **Compiler Fix — `some P` 12-Bit Specialization Tag Collision (`symbols_proto.al`, `llvm_proto.al`, `llvm_bin.al`, `t_w97_multi_protocol_static_stream` `3/3`):**
  - Upgraded `SemaProto.opaqueSpecTag` to SplitMix64 avalanche finalizer + non-linear `multiOpaqueSpecTag`, added `LlvmProto.recordUniqueSpecTag`, deduplicated emitted `bst[254]` specialization tags across `packOpaqueSpecs`/`packGenericFunSpecs`/`packGenericStructSpecs`, and prioritized call sites ahead of speculative seeding (`+44/-44` net 0 LOC, `x86_64`/`wasm32` PASS).
  - Enabled direct `pub struct CPUReferenceDevice: ComputeDevice, TextOutputStreamable` in `std/platform/gpu/metal.al`.
- **CLI Health & Template Discovery (`al_doctor.al`, `al_init_scaffold.al`, `al_project.al`):**
  - Added `std_ok` stdlib verification to `al doctor --json` and `al init --list` / `al new --list` displaying all 5 starter templates (`--bin`, `--lib`, `--ui`, `--cli`, `--wasm`).
- **100% Per-File `std/` Doc Sharding (`-42%` `gate.sh` Wall Time) & Wave 96 Gate #94 (`94/94`):**
  - Split all `579/579` `std/**/*.{al,md}` files into 1-file shards in `scripts/test_devtools_e2e.sh` (cutting full `15/15` `scripts/gate.sh` to `876s`, `-42%` faster than Wave 93's `1513s`), added Wave 96 Gate #94 (live `al version --json`), and synced `CHANGELOG.md` & `docs-site/content/reference/` for `v0.96.0`.
- **`TextOutputStream` HTTP Client/Slab/DeadlineWheel & Graphics Font (`BSOTA-56` — `t_bsota56_http_client_slab_stream` `3/3`, `t_bsota56_graphics_font_stream` `3/3`):**
  - Conformed `ClientResponse`, `ConnectionSlab`/`SlabStats`, `AdmissionGate`/`AdmissionStats`, and `DeadlineWheel.writeBucket` to `TextOutputStreamable`.
  - Conformed `FontFaceSummary`/linear `FontFace` (non-consuming, zero raw mmap addresses), `TextLine` (+ `byteCount`), and `FontNameRecord` to `TextOutputStreamable` (`0` leaks).

---

## [0.96.0] — Wave 96: `al version --json`, Per-File `STD_DOC_HEAVY` Sharding (`-37%` `gate.sh`) & 60s Heartbeat, `TextOutputStream` HTTP/XPC/ML/GPU/MacroVM & Wave 95 Gate #93 (`bb6f683b`)

- **Machine-Readable `al version --json` & `--help` Sync (`compiler/driver/{al_doctor,al_cli_aux}.al`, `t_w89_doctor_help_link` `2/2`):**
  - Added zero-alloc RFC 8259 `al version --json` / `al --version --json` emitting `{"version","os","arch"}` and synced `al --help` with all starter templates and `--json` (`345/345 = 100.0%` coverage).
- **Per-File `STD_DOC_HEAVY` Sharding, `gate.sh` 60s Heartbeat & Wave 95 Gate #93 (`scripts/{test_devtools_e2e,gate}.sh`, `-37%` wall time):**
  - Upgraded `collect_std_doc_targets` to per-file sharding for heavy leaf dirs (`450` shards, exact `579/579` `1:1` coverage, cutting `devtools` `1176s -> 726s` and full `gate.sh` `1513s -> 961s`), added live reaping + 60s heartbeat to `scripts/gate.sh`, added Wave 95 Gate #93 (`93/93` incl. live `al init my-wasm-mod --wasm` Day-1 gauntlet + `wasm32` `.o`), and synced `CHANGELOG.md` & `docs-site/content/reference/` for `v0.95.0`.
- **`TextOutputStream` HTTP Types/Validation, Darwin XPC, ML Runtime, GPU/Metal & MacroSandboxVM (`BSOTA-56` — `t_bsota56_http_types_xpc_stream` `3/3`, `t_bsota56_ml_runtime_stream` `3/3`, `t_bsota56_gpu_meta_stream` `3/3`):**
  - Conformed `HTTPVersion`, `HTTPMethod`, `HTTPError`, `HTTPLimits`, `RollingRateBudget`, `HostValidation`, and public `DarwinBlockDescriptor`/`DarwinGlobalBlock`/`XpcDict`/`XpcConnection` status to `TextOutputStreamable`.
  - Conformed `PrefixMatchResult`, `RadixCacheStats`, `MoeRouteDecision`, `SpeculativeDecision`, and `SpeculativeBatchResult` to `TextOutputStreamable`.
  - Conformed `MetalError`, linear `MetalBuffer` (non-consuming, zero raw addresses), `MetalBufferDescriptor`, `DispatchGrid`, `MacroEvalStatus`, and `MacroEvalResult` (+ `CPUReferenceDevice.write`) to `TextOutputStreamable` (`0` leaks).

---

## [0.95.0] — Wave 95 Milestone: `al init --wasm` 5-Template Family, Deduplicated `92/92` Devtools (`-345s`), `TextOutputStream` Concurrency/HPACK/QPACK/Darwin (`b6317599`)

- **Zero-Alloc WebAssembly Scaffolding `al init` / `al new <name> --wasm` (`compiler/driver/al_init_scaffold.al`, `t_w92_init_scaffold` `2/2`):**
  - Completed the 5-template Day-1 starter family (`--bin`, `--lib`, `--ui`, `--cli`, `--wasm`), generating a 35-line RUP-verified `@export("C")` `wasm32` starter (verified end-to-end with `wasm-ld` + Node.js execution; `345/345 = 100.0%` coverage).
- **Deduplicated `92/92` Devtools & Wave 94 Gate #92 (`scripts/test_devtools_e2e.sh`, `-345s` on `gate.sh`):**
  - Removed ~180 cross-step redundant reruns from `run_test_75..91` (`-270` net lines, all 18 wave gates `75..92` run in `43.48s` wall while preserving 100% of unique CLI/E2E gates), added Wave 94 Gate #92 (live `al init my-cli-tool --cli` Day-1 gauntlet, `92/92`), and synced `CHANGELOG.md` & `docs-site/content/reference/` for `v0.94.0`.
- **`TextOutputStream` Concurrency, HPACK/QPACK/HTTP3 & Darwin Platform (`BSOTA-56` — `t_bsota56_concurrency_sync_stream` `3/3`, `t_bsota56_hpack_qpack_stream` `3/3`, `t_bsota56_darwin_platform_stream` `3/3`):**
  - Conformed `LockSpy`, `Barrier`, `TaskState` (SSO), `TaskSummary`, and `ChaseLevDeque`/`DequeStats` (+ `Semaphore`/`TaskGroup` `writeSummary`) to `TextOutputStreamable`.
  - Conformed `HPACKIntegerResult`, `HPACKDynamicTable`, `QPACKBlockedTracker`, `QPACKDecodeResult`, and `HTTP3ExchangeResult` (+ `inspect200Response`) to `TextOutputStreamable`.
  - Conformed `DarwinMemoryStats`, `DarwinCpuTicks`, `SMStatus`, `SMService`, `PeerAuthError`, `PeerVerifyResult`, and non-secret `PeerIdentity` (zero raw audit token bytes) to `TextOutputStreamable` (`x86_64`/`wasm32` PASS, `0` leaks).

---

## [0.94.0] — Wave 94: Zero-Dep `al init --cli` 4-Template Family, `Release` 75m & `gate.sh` Anti-Thrash, `TextOutputStream` HTTP/2, HTTP/3, Server, SDF & APCA, & Wave 93 Gate #91 (`9f636a54`)

- **Zero-Dep CLI Scaffolding `al init` / `al new <name> --cli` (`compiler/driver/al_init_scaffold.al`, `t_w92_init_scaffold` `2/2`):**
  - Completed the 4-template Day-1 starter family (`--bin`, `--lib`, `--ui`, `--cli`), generating a 47-line `proven mod` CLI starter using `CommandConfiguration`, `CommandHelp.write*`, `TextSpanSink`, and commented `[link]` in `al.toml` that passes `format`, `lint`, `verify`, `test`, `run`, and `doctor --json` out of the box (`345/345 = 100.0%` coverage).
- **`Release` 75m Headroom, `gate.sh` Wave-2 Anti-Thrash & Wave 93 Gate #91 (`.github/workflows/release.yml`, `scripts/gate.sh`, `91/91`):**
  - Bumped `.github/workflows/release.yml` `timeout-minutes: 55 -> 75` (`actionlint` `0`), capped `AL_DEVTOOLS_JOBS=4` in `scripts/gate.sh` Wave 2 (`shellcheck` `0`), added Wave 93 Gate #91 (`91/91` incl. live `al init my-glass-app --ui` Day-1 gauntlet), and synced `CHANGELOG.md` & `docs-site/content/reference/` for `v0.93.0`.
- **`TextOutputStream` HTTP/2, HTTP/3, HTTP Server, SDF & APCA (`BSOTA-56` — `t_bsota56_http2_http3_stream` `2/2`, `t_bsota56_http_server_stream` `3/3`, `t_bsota56_sdf_apca_stream` `2/2`):**
  - Conformed `HTTP2FrameHeader`, `HTTP2ErrorCode`, `HTTP2Flags`, `HTTP2SettingEntry`, and `HTTP3FrameHeader` (incl. RFC 9114 GREASE) to `TextOutputStreamable`.
  - Conformed `RouteMatch` (+ `paramSpan`), `ResponseSummary` + `ParityResponder.{writeGet,writeEcho}`, and `SupervisorBudget`/`ReactorQuantum` to `TextOutputStreamable`.
  - Conformed `CornerCurve`, `SignedDistanceSample`, `ColorVisionDeficiency`, `SRGBColor`, and `ContrastReport` (`APCAContrast.report`) to `TextOutputStreamable` (`0` leaks).

---

## [0.93.0] — Wave 93: Apple-Native `al init --ui` Scaffolding, `P31-2` CI Flake Fix, `TextOutputStream` Text/TLS/QUIC/Graphics & Wave 92 Gate #90 (`2c0244f7`)

- **Apple-Native Declarative UI Scaffolding `al init` / `al new <name> --ui` (`compiler/driver/al_init_scaffold.al`, `t_w92_init_scaffold` `2/2`):**
  - Extended `DriverInitScaffold` with `--ui` generating a 48-line `BSOTA-57` Dieter Rams × Apple `.system` starter (`WindowGroup.appearance(.system).controlSize(.regular)`, `UITheme.system`, `UIStyleEnv`, `AppleButton`, commented `[bundle.macos]`/`[link]` in `al.toml`) that passes `format --check`, `lint`, `verify --auto`, `test --auto`, and `doctor --json` out of the box (`345/345 = 100.0%` coverage).
- **`P31-2` CI Jitter Flake Fix & Permanent Wave 92 Gate #90 (`scripts/test_octagon_simd_tools.sh`, `90/90`):**
  - Updated `P31-2` to min-of-5 warm Merkle seal runs + CI-aware budget (`8 ms` local / `15 ms` CI), eliminated 5 `SC2337` SIGPIPE patterns (`7/7 GREEN-DONE`), added Wave 92 Gate #90 (`90/90`, incl. live hyphenated `al init my-demo` Day-1 gauntlet), and synced `CHANGELOG.md` & `docs-site/content/reference/` for `v0.92.0`.
- **`TextOutputStream` Text, TLS 1.3, QUIC & Graphics Render (`BSOTA-56` — `t_bsota56_text_interner_log_stream` `3/3`, `t_bsota56_tls_quic_stream` `3/3`, `t_bsota56_graphics_render_stream` `3/3`):**
  - Added `StringInterner.{slice,writeSummary,summaryString}`, `LogScan.{triageSlice,nextLineSlice}` / `LogTriageCounts`, and `UTF8Scalar` `TextOutputStreamable` + SSO `toString()`.
  - Conformed public protocol state `TLS13State`, `TLS13HandshakeSummary`, `QUICVariableIntegerResult`, `QUICConnectionSummary`, and `QUICStreamFrameResult` (+ `payloadSpan`) to `TextOutputStreamable` (zero secrets).
  - Conformed `ColorRGB`, `OKLab`, `OKLCH`, `BlurRecipe`, `ClearGlassStyle`, and `WindowStyle` to `TextOutputStreamable` (`0` leaks).

---

## [0.92.0] — Wave 92: Modernized `al init` Scaffolding, `TextOutputStream` Lisp/Dictionary/Net/ML/Formal & Wave 91 Gate #89 (`4eec9c9a`)

- **Modernized `al init` / `al new` Scaffolding (`compiler/driver/al_init_scaffold.al`, `t_w92_init_scaffold` `2/2`, `345/345 = 100.0%` coverage):**
  - Extracted `DriverInitScaffold` emitting commented `[link]`/`[link.macos]`/`[link.linux]` in `al.toml`, modern `proven mod` + `spec` + `test` templates, and `sanitizeModuleIdent` fixing hyphenated package names (`my-demo -> proven mod my_demo.main`); passes `format --check`, `lint`, `verify --auto`, `test --auto`, `run --auto`, and `doctor --json` out of the box.
- **`TextOutputStream` Lisp, Dictionary, Net, ML & Formal (`BSOTA-56` — `t_bsota56_lisp_dict_net_stream` `3/3`, `t_bsota56_ml_config_stream` `3/3`, `t_bsota56_formal_stream` `3/3`):**
  - Added `SExprPrinter.{writeQuoted,writeNode,write,toString}` (SBPL-safe byte-for-byte `formatDocument` parity), `Dictionary.{writeSummary,summaryString}`, `TCPStream`/`TCPListener`/`FakeTransport`, and `UDPEndpoint`/`UDPSocket` `TextOutputStreamable`.
  - Conformed `HfModelConfig`, `HfSafetensorsEntry`, `GgufParsedLayout`, `GgufTensorEntry`, `SampledToken`, and `SamplingConfig` to `TextOutputStreamable` + `toString()`.
  - Conformed `ProofVerdict`, `UnknownReason`, `InsertStatus`, linear `ProofWitness`/`VerifiedHandle` (non-consuming borrows), `ContractWitness`, `RefinedRangeU64`, `NonZeroU64`, and `SnapshotU64` to `TextOutputStreamable` + `toString()` (`0` leaks).
- **Permanent Wave 91 Gate #89 (`89/89`) & `v0.91.0` Docs/CHANGELOG Sync:** Added `run_test_89` (`89/89` DevTools E2E incl. live `al doctor --json` across repo root, `Benchmarks/twelve-dollar/`, & invalid `[link]`) and synced `docs-site/content/reference/` & `CHANGELOG.md`.

---

## [0.91.0] — Wave 91: `al doctor --json`, Parallel Darwin ARM64 `verify_docs_std.sh` + `75m` CI & SIGPIPE Fix, `TextOutputStream` Collections/Vector/SVG/Random/LinAlg & Wave 90 Gate #88 (`e58fdad8`)

- **Machine-Readable `al doctor --json` (`compiler/driver/al_doctor.al`, `t_w89_doctor_help_link` `2/2`):**
  - Added zero-alloc RFC 8259 JSON escaping and `al doctor --json` emitting `{"version","os","arch","llvm_ok","link_ok","link_summary","ok"}` with exact exit `0`/`1` (`344/344 = 100.0%` compiler coverage).
- **CI macOS ARM64 Speedup, SIGPIPE Fix & Wave 90 Gate #88 (`scripts/{verify_docs_std,test_examples_build}.sh`, `.github/workflows/ci.yml`, `88/88`):**
  - Parallelized Darwin ARM64 in `scripts/verify_docs_std.sh` with `0` exclusions (`3–4×` faster on macOS), bumped `al-selfhost` `timeout-minutes: 55 -> 75` in `.github/workflows/ci.yml` (`actionlint` `0`), eliminated `pipefail` + `grep -q` SIGPIPE race in `scripts/test_examples_build.sh`, added Wave 90 Gate #88 (`88/88`), and synced `CHANGELOG.md` & `docs-site/content/reference/` for `v0.90.0`.
- **`TextOutputStream` Collections, Vector/SVG, Random & LinAlg (`BSOTA-56` — `t_bsota56_ordered_set_dict_stream` `3/3`, `t_bsota56_vector_svg_stream` `3/3`, `t_bsota56_random_linalg_stream` `2/2`):**
  - Added `OrderedDictionary.{get,firstKey,lastKey,writeSummary,summaryString}`, `OrderedSet.{first,last,writeSummary,summaryString}`, and `Set.{capacity,writeSummary,summaryString}`.
  - Conformed `VectorLayer`, `VectorContour`, and `VectorMetrics` to `TextOutputStreamable`; added XML-escaped `SVGShapes.{writeRect,writeCircle,writeEllipse,writeLine}`, `SVGWriter.{writeSvgHeader,writeSvgFooter,writePath,writeSummary,summaryString}`, and `SVGImporter.parseSpan`.
  - Added `SplitMix64`/`FastRandom` `nextBool`/`nextUnitF64`/`nextU64(inUpperBound:)` + `TextOutputStreamable` and `LinAlgSolve.residualReport` / `SolveReport` `TextOutputStreamable` (`0` leaks).

---

## [0.90.0] — Wave 90 Pre-1.0 Milestone: Unannotated Payload-Enum Inference & POD Equality, `TextOutputStream` Core/Collections/Concurrency/Stats, 4-Repo Pre-1.0 Ecosystem Sweep & Wave 89 Gate #87 (`504153d3`)

- **Unannotated Payload-Enum Inference & POD Equality (`compiler/emit/llvm_expr_{emit,p1,p2,p4,p5}.al`, `llvm_str_ops.al`, `t_w90_payload_enum_infer` `3/3`):**
  - Fixed unannotated `let/var PayloadEnum.unitCase` (e.g. `let e = MathError.divisionByZero`) to preserve exact `%al_obj` tagged-union layout with zeroed payload words, method dispatch (`e.toString()`, `e.write(to:)`), exhaustive `switch`, typed arg/return `.case` sugar, and branchless POD `==`/`!=` while keeping plain/raw scalar enums compact (`0` leaks, `x86_64`/`wasm32` PASS).
- **`TextOutputStream` Core, Collections, Concurrency & Stats (`BSOTA-56` — `t_bsota56_core_heap_btree_stream` `4/4`, `t_bsota56_concurrency_stats_stream` `3/3`):**
  - Added `Result.{writeSummary,summaryString}` (SSO), `LatencyHistogram.snapshot`/`HistogramSnapshot` `TextOutputStreamable`, `MinHeap`/`MinMaxHeap` `peek`/`min`/`max`/`writeSummary`, and `BTreeMap`/`BTreeSet` `get`/`min`/`max`/`writeSummary`.
  - Conformed `RaftReplica`, `DurableReceipt`, `Session` `Outcome`, `WelfordState`, and `StatsSummary` (`std/math/stats.al` `-8L` net) to `TextOutputStreamable` + `toString()` (`0` leaks).
- **Pre-1.0 4-Repo Ecosystem Sweep & Wave 89 Gate #87 (`87/87`):**
  - Verified `4/4` companion repos `100%` GREEN on `al 0.89.0+w89` (`Keystone 2.0` `40/40` `0` leaks `A11yAuditor 0` signed `.app`, `AemiWire` `5/5` TLA+ `3/3` Z3 `43/43` Swift 3-slice XCFramework, `Sudoku` `6/6` `30,993 B` WASM, `Taquin` `2/2` `37,370 B` WASM), added Wave 89 Gate #87 (`87/87`), and synced `docs-site/content/reference/` & `CHANGELOG.md`.

---

## [0.89.0] — Wave 89: `al --help` & `al doctor` `[link]` Diagnostics, `TextOutputStream` Sandbox/Units/Observation/Core/Pkg & Wave 88 Gate #86 (`d6fff2f2`)

- **CLI Help & `al doctor` `[link]` Diagnostics (`compiler/driver/{al_doctor,al_link_args,al_cli_aux}.al`, `t_w89_doctor_help_link` `2/2`):**
  - Added zero-alloc `DriverLinkArgs.formatSummary` and `DriverLinkManifest.inspectCwd`; wired active `al.toml` `[link]`/`[link.macos]`/`[link.linux]` validation into `al doctor` (exits `1` on invalid manifest) and documented `-l`/`-L`/`-framework` + `[link]` in `al --help`.
- **`TextOutputStream` Sandbox, Seatbelt SBPL, Units, Observation, Core & Pkg (`BSOTA-56` — `t_bsota56_sandbox_units_stream` `3/3`, `t_bsota56_obs_core_stream` `3/3`, `t_bsota56_tools_pkg_stream` `3/3`):**
  - Conformed `SandboxPolicy` and all 5 `std/core/units.al` structs (`Millimeters`, `Meters`, `Microseconds`, `BasisPoints`, `PortNumber`) to `TextOutputStreamable` + `100%` SSO `toString()`; added `Seatbelt.{writeProfile,toProfileString,writeQuotedParam}` with byte-for-byte `compileSBPL` parity.
  - Conformed `MetricCounter`, `MetricGauge`, `UndoHistory`/`UndoHistorySummary`, `MathError`, `Range`, and `ClosedRange` to `TextOutputStreamable` + SSO `toString()`, plus scratch-free `MetricHistogram.writePrometheusLine`.
  - Added `PkgManifest.{writeSemVer,writeToml,writeSummary,toTomlString,summaryToString}`, `PkgLock.{writeLock,toLockString}`, and `PackageSBOM.{writeSbom,toSbomString}` with byte-for-byte legacy parity and RFC 8259 JSON/TOML escaping (`0` leaks).
- **Permanent Wave 88 Gate #86 (`86/86`) & `v0.88.0` Docs/CHANGELOG Sync:** Added `run_test_86` (`86/86` DevTools E2E incl. live OS-scoped `[link.macos]`/`[link.linux]` test) and synced `docs-site/content/reference/` & `CHANGELOG.md`.

---

## [0.88.0] — Wave 88: OS-Scoped `[link.macos]`/`[link.linux]` Manifest Sections, `TextOutputStream` Process/Testing/Collections, Devtools Auto-Parallelism & Wave 87 Gate #85 (`7947b2e1`)

- **OS-Scoped `al.toml` `[link.macos]` & `[link.linux]` Sections (`compiler/driver/al_link_args.al`, `t_w86_manifest_link_section` `2/2`):**
  - Extended `DriverLinkManifest` with `parseTomlForTarget(isLinux:)` activating `[link]` always, `[link.macos]` on Darwin, and `[link.linux]` on Linux (zero heap allocs, strict allowlist, fail-closed on active sections; `344/344 = 100.0%` compiler coverage).
- **`TextOutputStream` Process, Testing/PBT & Collections Ergonomics (`BSOTA-56` — `t_bsota56_process_text_stream` `3/3`, `t_bsota56_testing_text_stream` `3/3`, `t_bsota56_collections_ergonomics` `3/3`):**
  - Conformed `ProcessExit` to `TextOutputStreamable` + inline SSO `toString()`, added ANSI-stripped display-only `Command.{writeDescription,toDescriptionString}`, and zero-copy `ProcessArgs.{sliceAt,writeArgv}`.
  - Added `Expect` mismatch formatters and conformed `Confirmation`, `PropertyResult` (pass/fail-with-seed), `PbtReplayToken`, and `PbtBudget` to `TextOutputStreamable`.
  - Conformed `BitSet256` (with `firstSetBit()`) and `ByteRing` to `TextOutputStreamable` + `toString()` and added `Deque.{isFull,remainingCapacity,peekFirst,peekLast,writeSummary}` (`0` leaks).
- **Devtools Auto-Parallelism & Permanent Wave 87 Gate #85 (`85/85`):**
  - Added auto-sized `AL_DEVTOOLS_JOBS` (`8`/`6`/`4` by core count), front-loaded `SCHEDULE` bijection (`1..85`), Wave 87 Gate `run_test_85` (incl. 4-level ancestor `al.toml` `[link]`), and synced `CHANGELOG.md` & `docs-site/content/reference/` for `v0.87.0`.

---

## [0.87.0] — Wave 87: 55m CI/Release Timeout Fix, 6-Level Ancestor `al.toml` `[link]`, `TextOutputStream` SARIF/Time/Math, Unified Apple `SystemA11yPrefs` & `FocusEngine` Modal Trap, & Wave 86 Gate #84 (`33a13775`)

- **55m CI/Release Timeout Fix & Permanent Wave 86 Gate #84 (`.github/workflows/{release,ci}.yml`, `84/84`):**
  - Bumped `timeout-minutes` to `55` across all 3 jobs in `.github/workflows/release.yml` and both full-gate jobs in `.github/workflows/ci.yml` (`actionlint` `0`), added Wave 86 Gate `run_test_84` (`84/84` DevTools E2E incl. live zero-CLI-flag `al.toml` `[link]`), and synced `CHANGELOG.md` & `docs-site/content/reference/` for `v0.86.0`.
- **6-Level Ancestor `al.toml` `[link]` Walk & Dogfood Validation (`compiler/driver/al_link_args.al`, `Benchmarks/twelve-dollar/al.toml`):**
  - Extended `DriverLinkManifest.loadForPath` to walk up to 6 ancestor directories for `al.toml` `[link]`; adopted `[link] libs = ["sqlite3"]` in `Benchmarks/twelve-dollar/al.toml` (`7/7` zero-CLI-flag `al test` PASS `0` leaks, `42/42` SPEC PASS) and validated Keystone 2.0 (`40/40` PASS, `A11yAuditor` `0`, signed `Keystone.app`).
- **`TextOutputStream` SARIF 2.1.0, CalendarDate, Duration, Decimal64, Int128/UInt128 & Geometry (`BSOTA-56` — `t_bsota56_sarif_time_stream` `3/3`, `t_bsota56_math_text_stream` `3/3`):**
  - Added `SarifRenderer.{writeFinding,writeSarif,writeText,toJsonString}` (RFC 8259 JSON escaping), `CivilDate` `TextOutputStreamable` + `0`-alloc SSO `YYYY-MM-DD` `toString()`, and `Duration` (`Equatable`, `Comparable`, `Hashable`, `TextOutputStreamable`) human formatting (`ns`/`us`/`ms`/`s`).
  - Conformed `Decimal64`, pure `u64`-limb `UInt128`/`Int128` (zero `__divti3`, Linux ORC JIT safe), and `Point2D`/`Size`/`Rect` to `TextOutputStreamable` + SSO `toString()` (`0` leaks).
- **Unified Apple Accessibility `SystemA11yPrefs` & `FocusEngine` Modal Trap (`BSOTA-57` — `t_bsota57_focus_sysprefs_ergonomics` `2/2`):**
  - Added `SystemA11yPrefs` presets & one-call cross-subsystem resolution (`resolveBackdrop`/`resolveSpring`/`resolveSymbolTransition`/`resolveFramePacer`) and `FocusEngine` `focusFirst`/`focusLast`/`isFocused`/`handleTabKey` with modal `Sheet` focus trap (`0` leaks).

---

## [0.86.0] — Wave 86: Declarative `al.toml` `[link]` Section, `TextOutputStream` CLI/Data/Plot/Markdown, ProMotion `FramePacer`/Reduce-Motion Transitions & Wave 85 Gate #83 (`19644428`)

- **Declarative `al.toml` `[link]` Section (`compiler/driver/al_link_args.al`, `t_w86_manifest_link_section` `2/2`):**
  - Added zero-heap `DriverLinkManifest` parsing `[link]` (`libs`, `lib_dirs`, `frameworks`) from project `al.toml` across `al build`, `al test`, and `al run`, merged safely with CLI `-l`/`-L`/`-framework` flags (strict allowlist, 16-entry cap, `.alkey` `manifestHash`, Linux framework skip, warm seal fast-hit preserved when `[link]` absent, fail-closed exit 2 on unsafe entries; `344/344 = 100.0%` compiler coverage).
- **`TextOutputStream` CLI Help, Diagnostics, Data, Plot & Markdown Streaming (`BSOTA-56` — `t_bsota56_cli_text_stream` `2/2`, `t_bsota56_data_plot_stream` `3/3`):**
  - Added `CommandHelp.{writeHeader,writeVersion,writeSection,writeRow,writeZshCompletion,writeBashCompletion}` and `CLIDiagnostics.{writeError,writeUnknownOption}` over `inout some TextOutputStream` (`TextSpanSink` `0`-alloc + `String` parity, `0` leaks).
  - Added `Plot.{writeSparkline,writeBarChartTty}`, `CsvTable.writeCsvSafe` (CWE-1236 defense), and `Table.{writeMarkdown,toMarkdown}` (pipe/newline/ANSI-safe, `0` leaks).
- **Apple ProMotion `FramePacer` & Reduce-Motion Transitions (`BSOTA-57` — `t_bsota57_motion_pacer_transitions` `3/3`):**
  - Added `FramePacer.{proMotion120,standard60,lowPower30,resolvedForAccessibility}` (`0%` idle CPU), `ColorMorph.stepResolved(dt:reduceMotion:)`, and `SymbolTransition.resolvedForAccessibility` (`0` leaks).
- **Permanent Wave 85 Gate #83 (`83/83`) & `v0.85.0` Docs/CHANGELOG Sync:** Added `run_test_83` (`83/83` DevTools E2E incl. live macOS `-framework CoreFoundation`) and synced `docs-site/content/reference/` & `CHANGELOG.md`.

---

## [0.85.0] — Wave 85 Milestone: macOS `-framework <Name>` Linker Passthrough, Buffer-Free `WebSocket`/`IPv4Prefix`/`AtomicFile`/`File`/`Dir`, Apple `ConcentricSpec`/`Spring`/`ScrollMetrics` & Wave 84 Gate #82 (`301a3fdb`)

- **macOS `-framework <Name>` Linker Passthrough (`compiler/driver/al_link_args.al`, `t_w84_link_lib_flags` `2/2`):**
  - Extended `DriverLinkArgs` with `-framework <Name>` (`[A-Za-z0-9_]+` allowlist rejecting path traversal like `../bad`, `.alkey` `manifestHash` sensitivity, direct `posix_spawn` argv to `/usr/bin/ld` on macOS, portable skip on Linux) across `al build`, `al test`, and `al run` (live `-framework CoreFoundation` PASS, `0` leaks).
- **Buffer-Free Net & Atomic/File/Dir IO (`BSOTA-56` — `t_bsota56_net_atomic_ergonomics` `3/3`, `t_bsota56_file_dir_ergonomics` `2/2`):**
  - Added `WebSocket.acceptKeyString` (RFC 6455 §1.3), `IPv4Prefix` (`Equatable`, `Hashable`, `TextOutputStreamable` CIDR + SSO `toString()`), and `AtomicFile.writeBytes`/`writeText`/`remove` backed by `StagedFile.writeAtomic` (CSPRNG temp + `O_EXCL|O_NOFOLLOW` + `F_FULLFSYNC` + atomic rename).
  - Added symlink-safe `File.writeBytes` & `File.appendText` (OS-accurate `O_APPEND` on Darwin/Linux) and buffer-free `Dir.listNames`/`walkPaths` (`0` leaks on error paths).
- **Apple macOS 26 `ConcentricSpec`, `Spring`, & `ScrollMetrics` Presets (`BSOTA-57` — `t_bsota57_apple_motion_concentric` `3/3`):**
  - Added `ConcentricSpec` nested radius presets (`R_inner = max(min, R_outer - inset)`), SwiftUI/Loom `Spring` presets (`.snappy`/`.smooth`/`.bouncy`/`.instant` + Reduce Motion snapping), and `ScrollMetrics` overlay scrollbar helpers (`0` leaks).
- **Permanent Wave 84 Gate #82 (`82/82`) & `v0.84.0` Docs/CHANGELOG Sync:** Added `run_test_82` (`82/82` DevTools E2E incl. live `-l m` & `-l -evil` reject) and synced `docs-site/content/reference/` & `CHANGELOG.md`.

---

## [0.84.0] — Wave 84: `-l`/`-L` Linker Passthrough on `al build`/`test`/`run`, `TextOutputStream` `ByteScan`/`UTF8`/`AsciiNum`, Buffer-Free `TurboShake`/`TAI64N`/`SipHash24`, `StatusBarConfig`/`BackdropConfig` & CI Cache Contention Fix (`0bf025cb`)

- **CLI `-l`/`-L` Linker Passthrough (`compiler/driver/al_link_args.al`, `t_w84_link_lib_flags` `2/2`, `344/344 = 100.0%` coverage):**
  - Added `DriverLinkArgs` validating and collecting up to 16 separate or attached `-l <name>` / `-l<name>` and `-L <dir>` / `-L<dir>` flags via direct `posix_spawn` argv (zero shell interpolation, safe name allowlist rejecting `-evil` flags, manifest hash stamped in `.alkey`) across `al build`, `al test`, and `al run`.
- **`TextOutputStream` & Buffer-Free `ByteScan`, `UTF8`, `AsciiNum`, `TurboShake`, `TAI64N`, and `SipHash24` (`BSOTA-56` — `t_bsota56_text_scan_utf8_num` `3/3`, `t_bsota56_turboshake_tai64n_siphash` `3/3`):**
  - Added zero-copy `Substring` companions on `ByteScan` (`slice`/`restSlice`/`takeUntilByte`/`takeUntilAny2`/`skipSpacesSlice`), `UTF8.writeCodePoint`/`encodeString`/`isValidSlice` (`0`-alloc SSO, surrogate-safe), and `AsciiNum.writeU64`/`writeI64`/`writeHex64` + `parseU64Value`/`parseI64Value`.
  - Added RFC 9861 `TurboShake128.hash32 -> Digest32` & `TurboShake256.hash64 -> Digest64` (volatile `ConstantTime.wipe`), `TAI64N` `TextOutputStreamable`/`writeHex`/`toHexString()`, and `SipHash24` slice `keyBytes` API (`17/17` `test_crypto_ct.sh` PASS, `0` leaks).
- **Apple macOS 26 `StatusBarConfig` / `BackdropConfig` Presets & CI Cache Contention Fix (`BSOTA-57` — `t_bsota57_statusbar_backdrop_ergonomics` `2/2`):**
  - Added `StatusBarConfig` & `BackdropConfig` presets (`.liquidGlass`/`.hudMaterial`/`.sidebarMaterial`/`.opaque` + Reduce Transparency fallback) and upgraded `examples/ui_mini_counter.al` (`43L`, live `.system` + `UIStyleEnv`, `0` leaks).
  - Updated `scripts/test_inc_cache_soundness.sh` Test #11 to min-of-3 warm seal runs + CI-aware budget (`250 ms` under Wave-1 CI contention, `50 ms` local), added Wave 83 Gate #81 (`81/81`), and synced `docs-site/content/reference/` & `CHANGELOG.md`.

---

## [0.83.0] — Wave 83: Parallel `Docs` CI Fix, `TextOutputStream` Glob/Markup/Plist/SpanPatch, `MenuBar.standardMacOS`, `twelve-dollar` Refresh & Wave 82 Gate #80 (`178386bb`)

- **Parallel `Docs` CI Timeout Fix & Permanent Wave 82 Gate #80 (`scripts/verify_docs_std.sh`, `.github/workflows/docs.yml`, `80/80`):**
  - Parallelized `scripts/verify_docs_std.sh` across CPU cores with a portable bash job pool and deterministic fail-closed error reporting, and bumped `verify-docs` in `.github/workflows/docs.yml` from `15` to `30` minutes (`actionlint` `0`, `shellcheck` `0`).
  - Added Wave 82 Gate `run_test_80` (`80/80` DevTools E2E) and synced `CHANGELOG.md` & `docs-site/content/reference/` for `v0.82.0`.
- **`TextOutputStream` & Buffer-Free `Glob`, `HtmlEscape`, `HTMLSanitizer`, `SpanPatch`, and `Plist` Writers (`BSOTA-56` — `t_bsota56_glob_markup_ergonomics` `3/3`, `t_bsota56_plist_patch_stream` `3/3`):**
  - Added 2-arg `GlobMatcher.matches`, `HtmlEscape.writeText`/`writeAttr` (`TextSpanSink` `0`-alloc + `String`) & `escapeText`/`escapeAttr`, and `HTMLSanitizer.writeSafe`/`sanitizeString` preserving mXSS/XSS defenses (`0` leaks).
  - Added `SpanPatch.writeApplied(to:)`/`applyString`, `PlistXmlWriter.write(to:)`/`toString`, and `PlistOpenStepWriter.write(to:)`/`toString` preserving all `no_alloc` primary APIs and live `/usr/bin/plutil` parity (`0` leaks).
- **Apple macOS 26 `MenuBar.standardMacOS` & `Benchmarks/twelve-dollar/` Refresh (`BSOTA-57` — `t_bsota57_menu_command_studio` `2/2`):**
  - Added `MenuBar.standardMacOS(...)` & modular App/Edit/Window/`Cmd+K` builders in `std/ui/dsl/menu_dsl.al` and upgraded `examples/ui_command_studio.al` (`-28L`, live `.system`, `SearchField`, `UIStyleEnv`, `Popover`, `0` leaks).
  - Modernized `Benchmarks/twelve-dollar/` onto `WallClock`/`ContinuousClock`, scratch-free `JSONQuery`, multi-clause `guard`, and typed `HeadValidation` (`-31` LOC, `100%` `proven mod`, `42/42` SPEC PASS, `102,566 req/s`, `6.9 MB` 1w / `9.8 MB` 4w RSS).

---

## [0.82.0] — Wave 82: `TextOutputStream` CSV/FrontMatter/XML/HTTP1/Diff, `WindowGroup` `.appearance`/`.controlSize` & Wave 81 Gate #79 (`234118ec`)

- **`TextOutputStream` & Buffer-Free `CSV`, `FrontMatter`, and `XMLWriter` (`BSOTA-56` — `t_bsota56_csv_xml_frontmatter` `3/3`):**
  - Added `CSV.writeField(to: inout some TextOutputStream, ...)` (`0`-alloc `TextSpanSink` & `String`, CWE-1236 formula defense) + `unescapeString`; 1-arg `FrontMatter.locate` + zero-copy `frontSlice`/`bodySlice` (`Substring`); and `XMLWriter.writeEscaped(to:)` + `escapeString` (preserving all `no_alloc` primary APIs, `0` leaks).
- **Scratch-Free `HeaderField`, `HTTP1Serializer`, and `LineDiff` (`BSOTA-56` — `t_bsota56_http_diff_ergonomics` `3/3`, `conformance/run-all.sh` `21/21`):**
  - Added `HeaderField`/`HeaderCodec.parseContentLengthValue -> u64?` + zero-copy `nameSlice`/`valueSlice` (`Substring`); `HTTP1Serializer.writeResponse(to: inout some TextOutputStream, ...)` (CRLF injection guard, `3 -> 0` `Bytes.equals`); and `LineDiff.writeUnified(to:)` + `DiffLine.slice` (`0` leaks).
- **`WindowGroup` `.appearance`/`.controlSize` & Upgraded `ui_workspace_app.al` (`BSOTA-57` — `t_bsota57_scene_style_env` `2/2`):**
  - Added `.appearance(.system/.dark/.light)`, `.controlSize(.mini/.small/.regular/.large)`, and `resolvedEnvironment(...)` to `WindowGroup` in `std/ui/dsl/scene_dsl.al`; upgraded `examples/ui_workspace_app.al` (`-27L`) with live `.system` appearance, `SearchField` note filter, and `UIStyleEnv` controls (`0` leaks).
- **Permanent Wave 81 Gate #79 (`79/79`) & `v0.81.0` Docs/CHANGELOG Sync:** Added `run_test_79` (`79/79` DevTools E2E) and synced `docs-site/content/reference/` & `CHANGELOG.md`.

---

## [0.81.0] — Wave 81: Buffer-Free SHA3/HKDF Digests, `TextOutputStream` `ISO8601`/`Path`/`TerminalSanitizer`, `@UIBuilder` `withControlSize`/`withBusy` & Wave 80 Gate #78 (`ec054d01`)

- **Buffer-Free FIPS 202 SHA3 & RFC 5869 HKDF Digests (`BSOTA-56` — `t_bsota56_sha3_hkdf_digests` `2/2`, `test_crypto_ct.sh` `17/17`):**
  - Added `Keccak.sha3Digest256(_ msg) -> Digest32`, `Keccak.sha3Digest512(_ msg) -> Digest64`, `HKDFSHA256.extract(_ salt, ikm:) -> Digest32`, and `HKDFSHA256.deriveKey32(_ salt, ikm:, info:) -> Digest32` with volatile `ConstantTime.wipe` (preserving all low-level `no_alloc` & PQC entrypoints).
- **`TextOutputStream` & Buffer-Free `ISO8601`, `Path`, and `TerminalSanitizer` (`BSOTA-56` — `t_bsota56_time_path_term` `3/3`, `t_bsota49_plist_full` `4/4`):**
  - Upgraded `ISO8601` to a full facade matching `RFC3339` with `write(to: inout some TextOutputStream, _)`, `formatString(_)`, and 1-arg `parse(_)` while keeping 2-arg `parse(_:length:)` primary for zero caller breakage.
  - Added zero-copy `Path` `Substring` slice helpers (`basenameSlice`/`dirnameSlice`/`extensionSlice`/`stemSlice`) plus buffer-free `joinString` and confinement-enforced `joinConfinedString`.
  - Added `TerminalSanitizer.writeSafe(to: inout some TextOutputStream, ...)` and `sanitize(...) -> String` stripping CSI, OSC 52, C1, & BiDi with `0` leaks.
- **`@UIBuilder` `UIStyleEnv` Integration & Showcase (`BSOTA-57` — `t_bsota53_declarative_uibuilder` `3/3`):**
  - Exposed `UIContext.styleEnv` and scoped `withControlSize` / `withBusy` DSL helpers in `std/ui/dsl/ui_builder.al`; upgraded `examples/ui_declarative_app.al` to live `.system` theme + interactive `ControlSize` `SegmentedControl` + Loom `.busy(bool)` `Toggle` (`0` leaks).
- **Permanent Wave 80 Gate #78 (`78/78`) & `v0.80.0` Docs/CHANGELOG Sync:** Added `run_test_78` (`78/78` DevTools E2E) and synced `docs-site/content/reference/` & `CHANGELOG.md`.

---

## [0.80.0] — Wave 80: Buffer-Free Crypto `Digest32`/`Digest64`, `UIStyleEnv`-Driven Apple Controls & `A11yAuditor` `.busy(true)`/`minTarget`, `TextOutputStream` Protobuf/`HTTPProxy` & Wave 79 Gate #77 (`17c6b4a5`)

- **Buffer-Free Crypto `Digest32` & `Digest64` Companions (`BSOTA-56` — `t_bsota56_crypto_digests` `2/2`, `test_crypto_ct.sh` `17/17`):**
  - Added `Digest64` (`w0..w7: u64`, `Equatable`, `Hashable`, `TextOutputStreamable`, `Sendable`, branchless `byte(at:)`, `constantTimeEquals`, `toHexString()`) in `std/crypto/sha512.al` alongside buffer-free `HMACSHA256.mac(k, m) -> Digest32`, `Blake2s.hash(d) -> Digest32`, `SHA512.hash(d) -> Digest64`, and `Blake2b.hash(d) -> Digest64` with volatile `ConstantTime.wipe` (preserving all low-level `no_alloc` & CT entrypoints).
- **`UIStyleEnv`-Driven Apple Controls & `A11yAuditor` (`BSOTA-57` — `t_bsota57_style_env_controls` `4/4`):**
  - Wired optional `styleEnv: UIStyleEnv = UIStyleEnv.defaults()` into `AppleButton`, `Toggle`, `Slider`, `SegmentedControl`, and `SearchField` (driving exact OpenSwiftUI `BorderedButtonSpecs` `ControlSize` `.mini`/`.small`/`.regular`/`.large` geometry, effective styles/tint, and Loom `.busy(true)` action suppression without opacity washout); added configurable `minTarget` to `A11yAuditor.audit` recognizing Loom `.busy(true)` (`livePolite`, `0` violations, `0` leaks).
- **Modernized `ScalarCodec`, Protobuf & `HTTPProxy` `TextOutputStream` (`BSOTA-56` — `t_bsota56_proto_proxy_ergonomics` `3/3`, `4/4` protocol oracles PASS):**
  - Modernized `std/encoding/scalar_codec.al`, `std/encoding/protobuf/{text_format,wkt}.al`, and `std/http/proxy.al` (`-169` LOC, `9 -> 0` `Bytes.equals`, `8` zero-scratch `TextOutputStream` helpers).
- **Permanent Wave 79 Gate #77 (`77/77`) & `v0.79.0` Docs/CHANGELOG Sync:** Added `run_test_77` (`14/14` Wave 79 tests), added `--auto` to cross-target `blake2b.al` checks in `compiler/selfhost_verify.sh`, and synced `docs-site/content/reference/` & `CHANGELOG.md`.

---

## [0.79.0] — Wave 79: Chained Struct-Return Calls, `Struct? == nil` Multi-Word Fix, 48 Accent × Theme `A11y` Guarantee, Buffer-Free `Base64`/`Hex`/`SSE`/Config Codecs & Apple `TextField`/`Popover` (`86865b0b`)

- **Chained Struct-Return Method Calls, `Struct? == nil` Multi-Word Fix & `UITheme.withAccent` `A11Y-002` + `A11Y-003` (`t_w79_chained_call_and_accent_a11y` `2/2`, `std/collections/iter.al` `2/2`):**
  - Fixed chained method calls on overloaded struct-returning calls & type-inferred bindings (`SHA256.hash(b"abc").toHexString()`, `let hex = SHA256.hash(...).toHexString()`) with full RAII cleanup and `0` leaks.
  - Fixed `lowerOptionalNilCmp` (`Struct? == nil` / `!= nil`) to OR all real `1..3` struct words (matching `if let`/`guard let`), resolving false `nil` on multi-word structs whose word `0` is legitimately `0` (such as `EnumerateIter.next()`).
  - Upgraded `UITheme.withAccent` (`std/ui/core/theme.al`) to guarantee both `A11Y-002` (`accentText` vs `accent` WCAG AA/AAA + APCA `>= 60`) and `A11Y-003` (`accent` vs composited `effSurface >= 3.05:1`) across all 48 accent × theme combinations (`A11yAuditor.auditTheme == 0`).
- **Buffer-Free Encoding & Hardened HTTP (`BSOTA-56` — `t_bsota56_encoding_http_ergonomics` `4/4`):**
  - Added `Base64.encodeString`/`decodeBytes` and `Hex.encodeString`/`decodeBytes` (preserving `no_alloc` SIMD `encode`/`decode`), modernized `std/http/sse.al` to `SSECodec.writeEvent(to: inout some TextOutputStream, ...)` with CR/LF/NUL injection defense, and hardened `std/http/auth.al` with RFC 4648 §3.5 canonical pad-bit checks, `ConstantTime.equalBytes`, and zero-copy `HTTPAuth.extractBearer`.
- **Apple macOS 26 `TextField` (`isSecure`) & Overlays (`BSOTA-57` — `t_bsota57_apple_text_overlays` `3/3`):**
  - Aligned `TextField` (`std/ui/controls/text_field.al`, `-49L`) to `28pt` `ControlSize.regular` with focus ring and `isSecure: bool = false` zero-plaintext masking; added Apple elevated `Popover` and polished `Toast`, `CommandPalette`, and `DisclosureGroup` in `std/ui/controls/widgets.al` (`0` leaks).
- **Modernized Scratch-Free Config Codecs (`BSOTA-56` — `t_bsota56_config_codecs` `3/3`):**
  - Modernized `std/encoding/{config_codec,yaml,toml_codec,yaml_codec,kdl}.al` (`-209` LOC, `6` stack scratch buffers removed, zero-copy `Substring?` & escaped SSO `String?` via `TOML.unquoteSlice`/`unquoteString`), added permanent Wave 78 Gate #76 (`76/76` incl. zero-alias UI ratchet), and synced `docs-site/content/reference/` & `CHANGELOG.md`.

---

## [0.78.0] — Wave 78: Zero-Alias Apple UI Finalization, Upgraded `ui_glass_showcase` & `kit_bridge`, `TextOutputStream` `std/bench/` Formatters & Wave 77 Gate #75 (`88ec21c2`)

- **Zero-Alias Apple UI Finalization (`BSOTA-57` — `std/ui/controls/{components,controls,widgets}.al`):**
  - Migrated `std/ui/controls/widgets.al` and `examples/{ui_command_studio,ui_declarative_app,ui_workspace_app,ui_mini_counter}.al` onto canonical Wave-77 Apple-native controls (`AppleButton`, `SegmentedControl`, `Slider`, `LabeledContent`).
  - Deleted all 6 legacy UI delegators (`PrimaryButton`, `SecondaryButton`, `DestructiveButton`, `TabButton`, `SliderBar`, `KeyValueRow`) from `std/ui/controls/{components,controls}.al` (`0` remaining references repo-wide).
- **Apple-Native `ui_glass_showcase.al` & `kit_bridge.al` Upgrade (`t_bsota53_glass_showcase` `2/2`, `std/ui/dsl/kit_bridge.al` `1/1`):**
  - Wired Wave-77 `UIStyleEnv` & live `.system` appearance/accent into `std/ui/dsl/kit_bridge.al` and upgraded `examples/ui_glass_showcase.al` with `CraftKit` Metal primitives (`searchField`, `checkbox`, `slider`, `12`-fin `spinner`, `40×22` `togglePill`, TE `#FF6B1A` armed indicator), passing `--headless-smoke` (`6/6` modes, `a11y=0` violations, `totalCmds=1764`, `0` leaks).
- **Zero-Alloc `TextOutputStream` `std/bench/` Modernization (`BSOTA-56` — `t_bsota56_bench_text_stream` `2/2`):**
  - Replaced raw `(out: inout Span<u8>, pos: usize)` cursor-threading and temporary `String` allocations across `std/bench/{report,cli_format,process_watch,baseline,cli,cli_interleaved,cli_matrix,charts}.al` with zero-vtable `inout some TextOutputStream` streaming (`0`-alloc `TextSpanSink` & owned `String` bit-identical parity + JSON escaping, `0` leaks).
- **Permanent Wave 77 Gate #75 (`75/75`) & `v0.77.0` Docs/CHANGELOG Sync:** Added `run_test_75` (`75/75` DevTools E2E) and synced `docs-site/content/reference/` & `CHANGELOG.md`.

---

## [0.77.0] — Wave 77: `BSOTA-57` Apple-Native `.system` `UITheme` & Unified Controls, `BSOTA-56` Scratch-Free Stdlib Modernization, Compiler Soundness Fixes & Gate #74 (`b97324c6`)

- **`BSOTA-57` Apple-Native `.system` `UITheme` & Style Environment (`t_bsota57_apple_style_env` `3/3`):**
  - Added authentic macOS 26 / Loom `.system` Light (`#FFFFFF`/`#F4F4F5`) & Dark (`#1C1C1E`/`#242426`) surfaces, live `NSColor.controlAccentColor` auto-boosted to pass WCAG 2.2 AA/AAA + APCA `|Lc| >= 60` across all 32 accent × theme combinations, TE Signal Orange (`#FF6B1A`), exact macOS 26 `13pt` `TypographyScale`, OpenSwiftUI `BorderedButtonSpecs` `ControlSize`, `ButtonStyle`/`ToggleStyle`/`ButtonRole`, `UIStyleEnv`, and Loom `.busy(bool)` VoiceOver semantics.
- **`BSOTA-57` Unified Apple-Native GPU Metal Controls (`t_bsota57_apple_native_controls` `4/4`):**
  - Shipped canonical Apple-native controls: `AppleButton` (`.bordered`/`.borderedProminent`/`.borderless`/`.plain`/`.glass`), `40×22` sliding capsule `Toggle` + `.checkbox`, draggable `Slider` + `SliderMath`, `SegmentedControl`, `Label`, `Form`/`Section`/`LabeledContent`, `6pt` `ProgressBar`, `12`-fin `Spinner`, `SearchField`, and immediate `CraftKit` Metal primitives (`0` leaks).
- **`BSOTA-56` Scratch-Free Stdlib Modernization (`t_bsota56_scratch_free_stdlib` `4/4`, `test_crypto_ct.sh` `17/17`):**
  - Eliminated caller scratch buffers across all 11 `std/encoding/json/*` modules + `std/encoding/view.al` + protocol oracles; added zero-copy `TOML.unquoteSlice` & `TOML.unquoteString`, buffer-free `Digest32` + `SHA256.hash`, `CSPRNG.randomHex` (with volatile wipe on all paths), FIFO-safe `File.readBytes`, and `TextOutputStreamable` + `0`-alloc SSO `toString()` on `IPv4Address`, RFC 5952 `IPv6Address`, & `SocketAddressV4`.
- **Compiler Soundness & Multi-File Fixes (`t_target_transitive` `3/3`, `al doc --verify std/ui/dsl/app.al`):**
  - Fixed `SymbolsTarget.inferBodyIter` treating `forRange` `extra[]` offsets as AST node IDs (eliminating false `E0419` collisions) and added `do`/`catch` + `defer` traversal.
  - Added bijective per-file seeding (`fi * 1000`) + full decimal `pushUsize` in `ExprSugarSynth.expandSourceSeeded` eliminating cross-file `__al_fn0`/`AlClosure0` collisions under multi-module doctests, plus a C11-seed-safe OS guard on `DriverDerive.writeStderrStr`.
- **Gate #74 (`74/74`) & Docs Sync:** Added Wave 76 Gate #74 (`74/74`) and synced `docs-site/content/reference/` & `CHANGELOG.md`.

---

## [0.76.0] — Wave 76: Multi-Clause `guard`/`if`, Zero-Alloc `switch` on `Str`/`Span<u8>`/`String`, Cross-Module & Nested `some P` Monomorphization, Scratch-Free `Stream`/`DataPointer`, `BSOTA-56`/`BSOTA-57` Studies & Gate #73 (`be3d153e`)

- **Multi-Clause `guard` / `if` & Zero-Alloc `switch` on `Str` / `Span<u8>` / `String` (`t_w76_multiclause_guard_and_string_switch` `3/3`):**
  - Added arbitrary comma-separated clauses (up to 8, mixing `let x = opt`, SE-0345 `let x`, and boolean conditions) in both `guard` (spliced cleanly into enclosing block scope with `0` leaks on `String?`) and `if` (`guard let host = unquote(value), isValidHost(host) else { throw .invalidHost }`, `if ok, let a = ..., let b = ..., a > b { ... }`).
  - Added zero-alloc `switch` on `Str`, `Span<u8>`, and `String` (both SSO & heap, statement & expression positions, multi-pattern `case "port", "mtu"`), and fixed `Span<T>?` & signed `i64?` payload unpacking in `if let`/`guard let` (`293/293` soundness PASS).
- **Cross-Module & Nested `some P` Monomorphization (`BSOTA-55` — `t_bsota55_xmod_nested_some_p` `3/3`):**
  - Enabled cross-module `some P` specialization, cross-module multi-word generic struct word sizing (`LimitedReader<SpanReader>`/`<CustomStdReader>`), nested `some P -> some P` forwarding (`TextStreamFmt.writeValue` -> `CustomTextBadge.write` -> `TextStreamFmt.writeByte`/`writeU64`), and `ExistentialSynth` generic guard (`100%` direct monomorphized calls, `0` vtables, `0` leaks).
- **Scratch-Free `Stream` & `DataPointer` (`BSOTA-56` — `std/io/stream.al` `2/2`, `std/encoding/pointer.al` `1/1`):**
  - Eliminated caller `scratch: inout Span<u8>` from `Stream.copyAll`/`Stream.copyLimited` (internal 4 KiB stack buffer) and `DataPointer.resolve` (internal 256 B stack buffer + zero-ceremony `DataPointer.lookup(view, pointer)`).
- **Gate #73 (`73/73`), Docs Sync & `BSOTA-56`/`BSOTA-57` Studies:** Added Wave 75 Gate #73 (`73/73`), synced `docs-site/content/reference/` & `CHANGELOG.md`, and completed `BSOTA-56` (`docs/research/bsota_scratch_buffer_elimination_and_guard_impact.md`) & `BSOTA-57` (`docs/research/bsota_ui_apple_native_defaults_loom_openswiftui.md`).

---

## [0.75.0] — Wave 75: `BSOTA-55` Protocol-Oriented Stdlib Rollout (`TextOutputStream`, `ByteReader`/`ByteWriter`, `LimitedReader`, `Stream.copyAll`, SE-0206 `StreamingHasher`, `DataPointer`/`DataQuery` `6 -> 2`, 16-Protocol Spine) & `std/core/functional.al` Retirement (`21863df9`)

- **Zero-Alloc Text & Byte Streams + SE-0206 `StreamingHasher` (`BSOTA-55 W75-A` — `t_bsota55_streams_and_hasher` `4/4`):**
  - Added `std/text/text_stream.al` (`TextOutputStream`, `TextOutputStreamable`, `TextStreamFmt.{writeU64,writeI64,writeHex,writeLine}` with `0` temporary `String` allocations) and conformed `OutputRawSpan`, `String`, and `File`.
  - Added static-dispatch `LimitedReader<R: ByteReader>: ByteReader` and `Stream.copyAll(from: inout some ByteReader, to: inout some ByteWriter)` (`std/io/stream.al`), conforming `File`, `TCPStream`, `OutputRawSpan`, and `String` to `ByteReader`/`ByteWriter`.
  - Added Swift SE-0206 `StreamingHasher` (`SipHasher`, `FnvHasher`, `Hasher`) and `StreamHashable` (`std/core/ops.al`, `0` heap allocs, `0` leaks).
- **`DataPointer`/`DataQuery` `6 -> 2` Collapse & 16-Protocol Spine (`BSOTA-55 W75-B` — `t_bsota55_protocol_spine` `3/3`, `t_bsota50_unified_encoding_query` `4/4`):**
  - Collapsed all 6 concrete format wrappers (`resolveJson`/`Plist`/`Markup` & `selectJson`/`Plist`/`Markup`, `-180L`) into ONE `DataPointer.resolve(_ view: some StructuredView)` and ONE `DataQuery.select(_ view: some StructuredView)`.
  - Added `RandomNumberGenerator` (`FastRandom` & `CSPRNG` + unbiased `RandomOps.nextInRange`), conformed `SHA256` & `Blake2b` to `CryptographicHash` alongside `TurboSHAKE256` & `KT256` (`17/17` CT tests + `--cert-ct` `0` violations), and promoted canonical `pub protocol Clock` (`ContinuousClock`, `WallClock`, `MockClock`, `ClockOps`).
- **Dogfood Refactor, `std/core/functional.al` Retirement & Gate #72 (`72/72`):**
  - Retired obsolete `std/core/functional.al` (`-112L`, `0` legacy refs), annotated all 7 `CraftKit` helpers `@discardableResult` (`-14.7%` LOC), eliminated `82+` dummy `let _x:` discards across `CraftKit` & UI examples (`-166L` net), added Wave 74 Gate #72 (`72/72`), and synced `docs-site/content/reference/` & `CHANGELOG.md`.

---

## [0.74.0] — Wave 74: `BSOTA-54` Functional/Declarative Ergonomics (`@discardableResult`, `_ = expr`, Direct No-`.iter()` Pipelines, SSO-Safe `String.lines`/`split`, Capture Fusion & Monads) + `BSOTA-55` Multi-`some P` & Generic Field Protocol Dispatch (`e4003307`)

- **`@discardableResult` & Bare `_ = expr` (`BSOTA-54 W74-A` — `t_bsota54_discard_and_result` `3/3`):**
  - Added bare `_ = expr` statement (zero dummy slot, full RAII cleanup on heap `Span`/`String`) while keeping `_ = rawLinearHandle` and `_ += 1` fail-closed rejected (`E0102`, `BSOTA-44C F-02`, `293/293` soundness PASS).
  - Added built-in `@discardableResult` attribute and annotated fluent `DisplayList` drawing methods (`rect`, `squircle`, `border`, `glassRim`, `shadow`, `gradient`, `glyph`, `arc`, `fillShape`).
- **Direct Zero-Alloc No-`.iter()` Functional Pipelines & Lazy SSO-Safe `String.lines()`/`split(byte:)` (`BSOTA-54 W74-B` — `t_bsota54_functional_pipelines_protocol` `4/4`):**
  - Exposed Swift-aligned `.filter`, `.map`, `.mapTo`, `.compactMap`, `.skip`, `.take`, `.takeWhile`, `.reversed`, `.zip`, `.chain`, `.chunks`, `.windows`, `.fold`, `.reduce`, `.sum`, `.min`, `.max`, `.any`, `.all`, `.find`, `.firstIndex`, `.contains`, `.forEach`, `.collectInto`, and `.collect()` directly on `Array<T>` and uniformly across all adapters.
  - Added protocol-first `IterOps`, `OutputRawSpan.appendAll<I: IteratorProtocol>`, `OutputSpan<T>.appendAll`, `Array<T>.appendAll`, and zero-alloc SSO- & heap-safe `String.lines()` / `String.split(byte:)`, removing obsolete `IterPred` & `IterFn`.
- **Universal Multi-Line Capture Fusion & `Optional`/`Result`/`bool.then` Combinators (`BSOTA-54 W74-C` — `t_bsota54_capture_fusion_and_monads` `4/4`):**
  - Added `compiler/emit/{expr_pipe_fuse,expr_monad_synth}.al` fusing single- & multi-line direct pipelines across all 9 terminals (`.fold`, `.sum`, `.count`, `.any`, `.all`, `.find`, `.firstIndex`, `.forEach`, `.collectInto`) with implicit outer-local captures (`effects no_alloc, no_recursion`), plus lazy `bool.then { ... } -> T?` / `bool.thenSome(val)`, `Optional<T>.{map,flatMap,filter}`, and `Result<T, E>.{flatMap,mapError,orElse,ok,err}`.
- **Multi-`some P` & Generic Struct Field Protocol Dispatch (`BSOTA-55 C1 + C2` — `t_bsota55_multi_some_and_generic_field_proto` `2/2`):**
  - Added `2..4` independent `some P` parameters in one function (`copyAll(from: inout some ByteIn, to: inout some ByteOut)`) and generic struct field protocol dispatch (`LimitedReader<R: ByteIn>` calling `self.inner.nextByte()`) with zero vtables and `PostRaCtCert` `--cert-ct` `0` violations.
- **Gate #71 (`71/71`), Docs Sync & `BSOTA-54`/`BSOTA-55` Studies:** Added Wave 73 Gate #71 (`71/71`, `343/343 = 100.0%` coverage) and synced `docs-site/content/reference/` & `CHANGELOG.md`.

---

## [0.73.0] — Wave 73: `2.44×` Faster Verifier (`150 ms` Check / `159 ms` Verify), Zero-Vtable Generic `<V: Protocol>` Instance Method Monomorphization, Native `1..64`-Word `Array<Struct>` & Gate #70 (`9ef022db`)

- **`2.44×` Faster `al check` / `al verify` Hot-Path (`checker.al`, `checker_walk.al`, `checker_soundness.al`, `spec_verify.al`, `al_fe_par.al`):**
  - Replaced the `O(calls * tokens)` `checkCallMissingInout` scan with an `O(1)` `SemaTable` `inoutMask` side-table, added single-pass `scanModuleTokens` bitflags skipping provably no-op module passes, zero-alloc expression walking, per-worker cached TCB self-check, and a POSIX mutex work-stealing queue in `al_fe_par.al`.
  - Cut `al verify` verify-phase **`2.44×`** (`69.76 ms -> 28.55 ms`; total `~150 ms` check / `~159 ms` verify across 309 compiler files with **`727` RUP-certified proofs** and `293/293` soundness PASS).
- **Zero-Vtable Generic `<V: Protocol>` Instance Method Monomorphization (`t_generic_instance_protocol_dispatch` `2/2`):**
  - Specialized named `<V: Protocol>(_ v: V)` and `inout M` parameters across free, chained, multi-param, static/instance methods, computed properties, protocol defaults, `extend` methods, and real `std/encoding/view` `StructuredView`/`StructuredMut` (`JsonTapeView` & `PlistView`), certified by `PostRaCtCert` (`--cert-ct` `0` violations).
- **Native `1..64`-Word Value Structs in `Array<Struct>` (`compiler/emit/llvm_array_mw.al`, `t_array_multiword_struct` `4/4`):**
  - Added contiguous `1..64`-word value struct storage in `Array<T>` (`Array()`, `(capacity: N)`, `(inline: scratch)`, `[p1, p2]`, `.append`, `.get`, `.set`, `.popOr`, `arr[i]`, `arr[i].field`, `arr[i] = val`, `for x in arr`, exponential growth & inline->heap spill, `0` leaks).
- **Permanent Gate #70 (`70/70`), CI Speed Budget & Docs Sync:** Widened `CI=true` shared-runner budgets (`1000/1200/40 ms`, strict `250/350/15 ms` locally), added Wave 71–72 Gate #70 (`70/70`), and synced `docs-site/content/reference/` & `CHANGELOG.md` (`341/341 = 100.0%` coverage).

---

## [0.72.0] — Wave 72: Cross-Module `-> String?` & `-> Struct?` Return Owner Resolution, Zero Double-Free `if let` RAII & Exact Compact Struct `isSome` (`d1dbbf80`)

- **Cross-Module `-> String?` & `-> Struct?` Ergonomics (`t_w71_string_optional_equality_ergonomics` `5/5`, `t_w71_opt_str_helper`):**
  - Resolved cross-module struct prefix hashes via FNV-1a prime inverse (`LlvmTextOpt.lookupStructSymByPrefix`) and tagged cross-module symbol indices (`0x7000_0000 | symIdx`) in `bindOptPayload` / `inferIdentOwnerPrefix` so `guard let s = M1.makeOpt(); s.count` works even when the caller never imports `String` (`0` `E0306`).
  - Eliminated double-free on `let opt: String? = M1.makeHeapOpt(); if let s = opt` by only registering RAII ownership on freshly returned rvalues (`optExpr != AstKind.ident`), preserving sole ownership on `opt` (`0` leaks, `0` double-frees under ASan+UBSan+LSan & TSan).
  - Fixed compact 2-word struct `Optional` `isSome` (`LlvmTextOpt.emitStructOptIsSome`) to OR only the struct's live words (`1..3` from `SemaTable`) while still preserving empty SSO `String()` (`w2 == 0x8000_...`).

---

## [0.71.2] — Hotfix: Early `return` in `test` Blocks, macOS Font Guard on Linux & Shared-CI Speed Budget (`071c4ecc`)

- Fixed `LlvmAstHelpers.emitTestReturn` so an early `return` inside a `test "..."` block before any `expect(...)` (e.g. `if Target.os != .macOS { return }`) returns pass (`true`) while a failed `expect(...)` before `return` still fails (`false`), unblocking macOS-guarded UI/font suites on Linux CI (`t_bsota53_glass_showcase` guarded too) and widening shared-CI speed budgets in `scripts/test_compiler_speed_gate.sh`.

---

## [0.71.1] — Hotfix: Block-Comment Attribute Bypass (`168_legacy_derive_after_block_comment.al`) (`b0d468c5`)

- Fixed `ResultBuilderSynth.isAttrLineAllowed` to call `SynthCore.skipLeadingBlockComments`, closing the block-comment attribute bypass (`fixtures/verify/reject/168_legacy_derive_after_block_comment.al`, `293/293` soundness PASS).

---

## [0.71.0] — Wave 71: Consumer `String?` / Optional / Equality Ergonomics Fortress & Gate #69 (`e22f3148`)

- **Same-Module `String?` `guard/if let`, UTF-8 `Str == Str`, Direct `return "\(...)" -> String` & Cross-Type Text Equality (`t_w71_string_optional_equality_ergonomics`):**
  - Fixed `String?` (`Optional<String>`) returns and `guard let` / `if let` member access & RAII (`p.count`, `p.asSpan()`, empty SSO `String()`, zeroed unused Optional words, `0` leaks).
  - Fixed `Str == Str` and `Str != Str` to compare UTF-8 byte contents (`@__al_str_eq` with null-safe fast path) rather than pointer addresses.
  - Fixed direct `return "\(a)\(b)"` and tail `"\(a)\(b)"` from `-> String` and `-> String?` functions via `spanToOwnedString` with immediate temporary interpolation buffer cleanup (`0` leaks).
  - Added zero-alloc cross-type equality across `String == Span<u8>`, `String == Str`, and `Span<u8> == Str` (plus reversed operand orders and `!=`, handling both inline SSO and heap `String`).
- **Permanent Gate #69 (`69/69`) & Docs Sync:** Added Wave 70 Gate #69 and synced `docs-site/content/reference/` & `CHANGELOG.md`.

---

## [0.70.0] — Wave 70: Synchronous Live Window Resize, TrueType `F2Dot14` Composite Glyphs & Word-Wrap, Cross-File `@resultBuilder`, Multicolor `RGBA8` SF Symbols, `BSOTA-50` Unified `std/encoding/` Query Layer & Gate #68 (`04e896f2`)

- **Synchronous Live Window Resize, TrueType `F2Dot14` Composite Glyphs & Word-Wrapping (`std/graphics/font/`, `std/ui/window/`, `al_capi_objc.al`):**
  - Fixed synchronous live window resize during drag: wired `ObjC__sendEventWithResize` + `ObjC__invokeLiveResize` trampoline (`compiler/driver/al_capi_objc.al`), observed `NSWindowDidResizeNotification` & `NSWindowDidEndLiveResizeNotification` (`std/ui/window/titlebar_probe.al`), and queried active `nsWindow.contentView` in `NativeWindow.contentSize` so nested Metal subviews under `NSGlassEffectView`/`NSVisualEffectView` resize on every drag pixel.
  - Fixed all 10 blank ASCII glyphs in `SFNSMono.ttf` (`d`, `q`, `u`, `)`, `]`, `}`, `>`, `\`, `` ` ``, `,`) by implementing full TrueType `F2Dot14` 2×2 composite transform matrices (flags `8`/`64`/`128`) and recursive nested composites in `std/graphics/font/font_outline.al` (`0/94` blank ASCII glyphs across both `SFNS` & `SFNSMono`), and added zero-alloc word-wrapping `FontDraw.drawBytesWrapped` in `std/graphics/font/font_draw.al`.
- **Cross-File `@resultBuilder` Recognition (`t_cross_file_result_builder` `2/2`):**
  - Upgraded `ResultBuilderSynth` & `DriverDerive` (`compiler/emit/result_builder_synth.al`, `compiler/driver/al_derive.al`) to collect `@resultBuilder` declarations across multi-file module pools and recognize canonical `@UIBuilder` across modules (with full `al lint` support).
- **Multicolor, Palette & Hierarchical `RGBA8` SF Symbols (`BSOTA-52C` — `t_bsota52_sf_symbols_multicolor` `2/2`):**
  - Added `SFSymbolRenderMode` (`.monochrome` / `.hierarchical` / `.palette` / `.multicolor`), `SFSymbols.rasterizeRgba`, and `SFSymbolDraw.drawHierarchical`/`drawBadgeIcon` (`0` Darwin externs even at `-O0` on Linux/WASM).
- **Unified `BSOTA-50` `std/encoding/` Query & Manipulation Layer (`t_bsota50_unified_encoding_query` `4/4`):**
  - Added `std/encoding/{view,pointer,query,span_patch}.al`: zero-wrapper `StructuredView`/`StructuredMut` (`JsonTapeView`, `PlistView`, `MarkupView` `@attr`), strict RFC 6901 `DataPointer`, linear-time visited-dedup RFC 9535 `DataQuery` (`O(steps * visitedNodes)`), and comment-preserving `SpanPatch`.
- **Linux `-O0` A11y Fix & Gate #68 (`68/68`):**
  - Guarded `objc_getAssociatedObject`/`objc_setAssociatedObject` in `std/ui/a11y/{darwin_bridge,sys_prefs}.al` under `switch Target.os { case .macOS ... }` (`0` Darwin calls at `-O0` on Linux `x86_64`), added permanent Wave 69 Gate #68 (`68/68`), and synced `docs-site/content/reference/` & `CHANGELOG.md`.

---

## [0.69.0] — Wave 69: `BSOTA-53` Declarative UI (`AutoScroll`, `ResponsiveGrid`, `@UIBuilder`, `UIContext`, Dual-Slot `SF Pro` + `SF Mono`, Chromeless `WindowGroup`, `ui_glass_showcase`), Linux x86-64 SysV HFA Fix & Gate #67 (`049d82c5`)

- **Automatic `AutoScroll` & 2-Pass `O(N)` Live-Resize `ResponsiveGrid` (`BSOTA-53 W69-A` — `t_bsota53_autoscroll_responsive_grid` `2/2`):**
  - Added a zero-allocation 64-slot `ScrollStateTable` in `UIScene` (`std/ui/core/{arena,engine,paint}.al`): `AutoScroll` automatically activates `SmoothScrollAxis`, a slim `4pt` translucent scrollbar, `dl.pushClip`, and viewport-gated `hitTest` whenever `contentH > viewportH`, and clamps cleanly back to `0.0` when resized taller.
  - Added `UINodeKind.grid` (`ResponsiveGrid`) with bounded 2-pass `O(N)` live-resize reflow (`3-col -> 2-col -> 1-col`) updating enclosing `AutoScroll` content height on the exact same 120 Hz frame.
- **`@UIBuilder`, Zero-Prop-Drilling `UIContext`, Dual-Slot `SF Pro` + `SF Mono` & Chromeless `WindowGroup` DSL (`BSOTA-53 W69-B` — `t_bsota53_declarative_uibuilder` `3/3`):**
  - Added `std/ui/dsl/ui_builder.al` (`@resultBuilder UIBuilder`, zero-prop-drilling `UIContext`, automatic `A11yTree` flushing, and declarative `ContentPane`, `MetricCard`, `ActionRow`, `LedPill`, `SymbolView`, and `StatusLogStrip` views).
  - Extended `UIEnvironment` and `WindowGroup` (`.windowChrome(.chromeless)`, `.windowMaterial(...)`, live `TitlebarSafeArea` + Reduce Transparency), auto-loaded dual-slot `SF Pro` + `SF Mono` in `FontAtlas(2048, 2048)`, and added a `dirtyLayout` vs `dirtyPaint` split in `UIAppLoop`.
- **Chromeless Rams × Apple × Teenage Engineering Glass Showcase (`BSOTA-53 W69-C` — `examples/ui_glass_showcase.al`, `t_bsota53_glass_showcase` `2/2`):**
  - Shipped `examples/ui_glass_showcase.al` (`349L`): chromeless Liquid Glass / Material / Solid switcher, Sharing Capsule `TitlebarSafeArea`, Retina Metal SF Symbols, `CraftKit` `1px` `glassRim`, VoiceOver `A11yTree` + `FocusEngine`, passing live `--headless-smoke` (`PASS 6/6 modes (a11y=0 violations, totalCmds=1468)`).
- **Linux x86-64 SysV HFA Float-Struct C-ABI Coercion & Gate #67:**
  - Added exact x86-64 SysV ABI float-struct coercion (`<2 x float>`, `{ <2 x float>, float }`, `{ <2 x float>, <2 x float> }`, `{ double, double }`) in `compiler/driver/al_capi_struct.al` alongside ARM64 AAPCS64 HFA, fixed non-macOS `t_bsota49_plist_full.al` epilogue, added permanent Wave 68 Gate #67 (`67/67`), and synced `docs-site/content/reference/` & `CHANGELOG.md`.

---

## [0.68.0] — Wave 68: Chromeless Apple Liquid Glass/Material Windows & Screen-Sharing Capsule `TitlebarProbe`, Native Metal Retina SF Symbols, `9.92×` Faster TrueType Shaping, Pure-`al` `std/ui/a11y/`, 6-Mode WCAG+APCA `UITheme` & `CraftKit`, P0 `f32` Struct-Field Fix & Gate #66 (`9c2d9142`)

- **Chromeless Apple Materials & macOS Screen-Sharing "Being Shared Content" Capsule (`BSOTA-52A` — `t_bsota52_chromeless_materials_capsule` `3/3`):**
  - Fixed WWDC25-310 `NSGlassEffectView.contentView = metalHostView` hosting (`window_backdrop.al`), added `WindowMaterialMode` (`.automatic` / `.liquidGlass` / `.appleMaterial` / `.opaque`) & `WindowChromeStyle.chromeless` (`platform_kit.al`), `setTitlebarSeparatorStyle: 1` (None), `CAMetalLayer.opaque = NO`, 120 Hz ProMotion triple-buffering (`maximumDrawableCount = 3`), `NativeWindow.openChromeless`, `setMaterialMode`, `beginWindowDrag` (`performWindowDragWithEvent:`), and `presentTransparent` (`clearRGBA = 0x0000_0000`).
  - Added zero-private-API `std/ui/window/titlebar_probe.al` (`TitlebarSafeArea` dynamically tracking traffic lights & the macOS Screen-Sharing "Being Shared Content" capsule + live `NSWorkspace` Reduce Transparency wakeup at `0.0%` idle CPU).
- **Native Metal Retina `R8` SF Symbols & `9.92×` Faster 120 Hz TrueType/Metal Pipeline (`BSOTA-52C` — `t_bsota52_sf_symbols_metal` `2/2`, `t_bsota52_120hz_font_perf` `4/4`):**
  - Added `SFSymbols.rasterizeAlpha` (100% public AppKit `CGImageForProposedRect` + `CGBitmapContext` `kCGImageAlphaOnly = 7`) and `std/graphics/vector/sf_symbol_draw.al` (`SFSymbolDraw`: `R8` alpha masks cached directly in `FontAtlas`, `1 B/px`, `0` extra GPU pipelines, `< 50 ns` hit, arbitrary tint).
  - Added a 4,096-slot `O(1)` kerning pair cache in `FontAtlasStore` cutting warm 43-node TrueType shaping `9.92×` (`203.44 µs -> 20.51 µs`/frame = `0.25%` of an `8.33 ms` 120 Hz budget), `FontDraw.drawBytesTruncated` (`...` ellipsis) with `0` per-frame heap allocs, AABB viewport culling in `UISceneEngine.paint`, and discrete `hoverTargetID` idle gating in `examples/ui_font_book.al`.
- **Pure-`al` `std/ui/a11y/` Accessibility Fortress & 6-Mode WCAG+APCA `UITheme` + `CraftKit` (`BSOTA-52B` — `t_bsota52_a11y_fortress` `4/4`, `t_bsota52_theme_wcag_apca` `3/3`):**
  - Added `std/ui/a11y/{a11y_tree,darwin_bridge,focus_engine,sys_prefs,audit,mod}.al`: 64 B/node SoA `A11yTree` (25 roles), runtime `ALA11yNode : NSAccessibilityElement` VoiceOver bridge + lock-free action queue, WAI-ARIA APG keyboard focus engine + focus rings, live `NSWorkspace` accessibility prefs/accent observer, and an 8-rule `A11yAuditor` CI gate (`0` Darwin externs on Linux/WASM).
  - Evolved `UITheme` to 6 modes (`#0070F3` passing WCAG `4.55:1` & APCA `-76.16`; `60/60` pairs pass AA/AAA `>= 8.09:1` & APCA `>= 60`), added a `1px` Retina physical specular glass rim shader in `UIShader` (`xcrun metal` `0` warnings), and added Dieter Rams × Apple × Teenage Engineering `std/ui/controls/craft_kit.al` (`CraftKit`).
- **P0 Compiler `f32` Struct-Field Codegen Fix, Gate #66 & `BSOTA-53` Study (`t_struct_f32_field_assign` `3/3`):**
  - Fixed mutating `f32` struct fields (`s.y = 120.0`, `+=`/`-=`/`*=`, `self.y`, nested `s.inner.z`, indexed `items[1].z`) storing un-truncated `f64` bits in `llvm_ast_assign.al` & `llvm_expr_p5.al`, added permanent Wave 67 Gate #66 (`66/66`), synced `docs-site/content/reference/` & `CHANGELOG.md`, and completed `BSOTA-53` (`docs/research/bsota_ui_declarative_ergonomics_and_rams_te_craft.md`).

---

## [0.67.0] — Wave 67: AAPCS64 HFA Value-Struct C11 ABI & Bindgen `typedef struct`, 42/42 `BSOTA-48` Closure (`AEGIS256.sealBlock32Reg`/`openBlock32Reg`), `NativeWindow.setVisible`, Gate #65 & `BSOTA-50`/`BSOTA-52A` (`b725951a`)

- **AAPCS64 HFA Value-Struct C11 ABI & `al ffi bindgen --c-header` Polish (`t_ffi_hfa_and_typedef_bindgen`):**
  - Preserved bare `@export` markers in `FfiExportSynth` so `DriverCapiStruct` emits native AAPCS64 HFA value-struct C11 shims (`[2..4 x float]` in `s0..s3`, `[2 x double]` in `d0..d1`, zero-copy `Span<f32>` -> `PairF32`).
  - Fixed `al ffi bindgen --c-header` (`bindgen_lex.al`, `bindgen_emit.al`): single-line `struct` last-field emission, `*T` pointer and `Span<T>` struct fields, `static let`/`var` exclusion, string-literal skipping, and 64-slot FNV-1a `typedef struct` deduplication (verified under live `cc -std=c11 -Wpedantic -Wall -Wextra -Werror` `#include` + link + run, `3/3` PASS).
- **42/42 Final `BSOTA-48` Closure (`BSOTA-48A F-04` — `std/crypto/aegis256.al`, `t_pqc_real_cert_ct.al`):**
  - Added register-resident `AEGIS256.sealBlock32Reg` and `AEGIS256.openBlock32Reg` (constant-time 256-bit tag verification + branchless `ConstantTime.select` zero-masking on mismatch, bit-exact algebraic fallback on `riscv64`/`wasm32`) and exported `ctAegis256Seal32` / `ctAegis256Open32` (`4/4` parity PASS).
  - Verified ALL 6 exported PQC CT entrypoints **`CERTIFIED (0 violations)`** via `al build --emit=obj -O3 --auto --cert-ct` on BOTH ARM64 (`729` insns, `22` barriers, `6` DIT, `0` violations) and `x86_64` (`1184` insns, `22` barriers, `0` violations).
- **Native Window Show/Hide, Gate #65 & `BSOTA-50` / `BSOTA-52A` Studies:**
  - Added `NativeWindow.setVisible(_ visible: bool)` (`makeKeyAndOrderFront:` + `activateIgnoringOtherApps:` / `orderOut:`) in `std/ui/window/window.al` for `NSStatusBar` menu bar companions (`0` lint, `51` RUP proofs, `x86_64`/`wasm32` clean).
  - Added permanent Wave 66 Gate #65 (`65/65` DevTools E2E) and completed 4p-bSOTA architecture studies `BSOTA-50` (`docs/research/bsota_encoding_markup_query_abstraction.md`) and `BSOTA-52A` (`docs/research/bsota_ui_chromeless_apple_materials_and_traffic_lights.md`).

---

## [0.66.0] — Wave 66: Full `BSOTA-48` Hardening (All 41 Findings / 16 P0s Closed), Full Modular `BSOTA-49` Apple Plist (`std/encoding/plist/`) & Gate #64 (`6eeaec83`)

- **`BSOTA-48A` Runtime, Sandbox, `W0214` & Numeric/Data Hardening (`t_bsota48a_fixes`):**
  - Scoped macOS Seatbelt `/tmp` rules to exact `(literal ...)` paths with CSPRNG isolated tmpdir, expanded Linux seccomp-bpf (`io_uring_setup`, `userfaultfd`, `process_vm_*`, `open_by_handle_at`, `socketpair`, `sendto`), upgraded script metadata imports to transitive BFS with `O_NOFOLLOW`, hardened `parseTimeoutSecs` fail-closed on non-numeric input, extended `W0214` to flag `Stats.nextRandom`/`FastRandom` in crypto contexts (`1,163/1,163` files `0` false positives), and hardened `LinAlgSolve.qrFactor`, `Plot`, `TerminalSanitizer`, `CsvTable`, `Stats.welchTTest`, `Dir`, `AsciiNum`, `CSV`, and `Shamir.reconstruct3`.
- **`BSOTA-48B` Verifier, Loop/CT/Linear Soundness & Sugar/Codegen (`t_bsota48b_verifier_fixes`, `t_bsota48b_sugar_codegen_fixes`):**
  - Closed recursive loop `if`/`switch`/block havoc + `whileInvIsPreserved`, eliminated `> 64`-fn silent bypass via unbounded `fnNodes` + unified `CallGraph` Tarjan SCC, audited `some P` CT/`no_alloc` conformers and cross-module `inout &`, closed `try?`/`if case`/indirect-capture linear & CT bypasses (`556/556` `std/` check+verify PASS), and fixed single-eval multi-hop optional chaining (`c.next()?.val`, `r.mid()?.leaf()?.v`), `Span<Str>` literals/ternaries, throwing-overload default params, tail-return `.iter()` captures, and signedness on `b?.x ?? -2`.
- **`BSOTA-48C` `AegraphOpt`, `SemTpde`, `TpdeWasm32`, HIR & Zero-Drift Playground (`t_bsota48c_{aegraph,tpde_wasm,hir}_fixes`):**
  - Fixed full 64-bit `opConst` folding, `edgeArgs[]` use counts, `> 64`-block CHK `CfgDomGraph`, 64-bit carry/SplitMix64 TV, and `SemOwnCheck` `extraRoots[256]`; fixed x86-64 shift/`opUdiv`, non-aliasing `opSlotAlloc`, unsigned `u64` `opIcmp` across all 4 targets, IEEE `f64` ALU/`fmod`, `AstToHir` loop induction & unary/call/literal lowering, and Playground exports (`--export=pg_expand_hir`/`pg_vfs_lookup`, `AlVfs` wired, dynamic `> 6.5 KB` tokens, zero `env.write`).
- **`BSOTA-49` Full Modular Apple Plist (`std/encoding/plist/`, `t_bsota49_plist_full`):**
  - Shipped XML 1.0 + binary `bplist00` + OpenStep/ASCII read/mutate/write, `>= 22`-key extended counts, `u64::MAX` (`0x14`), first-class `UID`/`CF$UID`, strict RFC 2781 UTF-16BE + `allowLossyUtf16`, CVE-2017-5545 DAG-bomb/cycle defense, CWE-436 last-wins, CSPRNG SipHash binary dedup, and live `/usr/bin/plutil` bidirectional differential parity.
- **Gate #64 & `al_ci_plan.al` Full Parity:** Added permanent Gate #64 (`64/64` DevTools E2E) and upgraded `al ci plan --format ci-plan-v1` to full Wave 61–65 `ci.yml` parity.

---

## [0.65.0] — Wave 65: Keystone 2.0 Darwin Systems Platform (`Dir` Root-Safe Cleanup & `getattrlistbulk`, `PeerAuth`/`libxpc`/`SMAppService`, `DarwinSysInfo`, `StatusBarItem`, `[bundle.macos]`/`--sign`, `Plist`) & CI Hardening (`da5bad4d`)

- **Capability-Anchored Root-Safe Filesystem & Bulk Scanning (`std/io/{dir,bulk_scan}.al`):**
  - Added `Dir.openNoFollow`, component-wise `openBeneathWalk` (eliminating root symlink TOCTOU `CWE-367`/`CWE-59`), `fchflags`, safe `removeTree`, and Darwin `getattrlistbulk(2)` fast directory scanning (`t_keystone_dir_bulk_scan`).
- **Kernel-Authenticated Darwin IPC, `SMAppService` & Telemetry (`std/platform/darwin/`):**
  - Added `PeerAuth` (`AuditToken` 32-byte `TASK_AUDIT_TOKEN`, `SecCodeCopyGuestWithAttributes`/`SecCodeCheckValidity`/`SecCodeCopySigningInformation` enforcing `CS_VALID | CS_HARD | CS_KILL | CS_REQUIRE_LV | CS_RUNTIME` + dangerous-entitlement rejection), native `libxpc` (`DarwinGlobalBlock` / `_NSConcreteGlobalBlock` / `_NSConcreteStackBlock` + `linear struct XpcDict`/`XpcConnection: Releasable` with macOS 12+ `xpc_connection_set_peer_code_signing_requirement`), `SMAppService` (`SMService` with `ServiceManagement.framework` provenance checks), and `DarwinSysInfo` (Mach `host_statistics64`, `sysctl`, `libproc` PIDs) (`t_darwin_peer_auth_xpc_sm`).
- **macOS Desktop UI, Bundle Signing & Plist (`std/ui/`, `std/encoding/plist.al`):**
  - Added native `StatusBarItem`, `UIApp.wakeMainLoop()`, `[bundle.macos]` helper/LaunchDaemon packaging + `--sign` hardened runtime `codesign` in `al bundle --app`, and Apple XML `Plist` codec (`t_keystone_ui_bundle_sysinfo_plist`).
- **GitHub Actions CI & Release Matrix Modernization:**
  - Hardened all 7 workflows (100% 40-char SHA pins, `persist-credentials: false`, explicit `timeout-minutes`, `actionlint` 0 warnings), added `release-linux-arm64`, wired all 5 fast Wave 61–64 gates + `ci-plan/v1` schema parity into `ci.yml`, and updated benchmark baselines to `v0.63.0`.

---

## [0.64.0] — Wave 64: Batch-C HIR + `al inspect expand --hir` / `pg_expand_hir`, `18/18` TV `AegraphOpt` + 8-Way Parity, Live ARM64 Mach-O `SemTpdeEmit`, Alive2 SMT TV Fortress & Compiler Bug Fixes (`72a28111`)

- **Typed HIR Batch-C & Inspection:**
  - Completed Batch-C typed HIR lowering (`HirDesugar`) with CLI `al inspect expand --hir` and browser playground `pg_expand_hir` (`t_bsota47_hir_batch_c_and_expand`).
- **8-Way `SemIR v2` Parity, `18/18` TV `AegraphOpt`, Live ARM64 Mach-O `SemTpdeEmit` & Alive2 SMT TV Fortress:**
  - Expanded `AegraphOpt` to **18/18 TV-certified rules**, shipped live ARM64 Mach-O execution in `SemTpdeEmit` (`t_bsota47_4way_semir_parity`), added Alive2-style SMT refinement translation validation (`t_bsota47_tv_smt_refinement`, `6/6` mandatory + `4/4` CLI `GREEN-DONE`), and added `scripts/test_semir_fuzzgen.sh` (4-way + `AegraphOpt` fuzzing gate, wired into `nightly-fuzz.yml`).
- **Compiler Fixes (`t_w64_timeout_and_ternary_span_fixes`):**
  - Moved JIT `--timeout` seconds (`0..65535`) into disjoint `extFlags` bits `16..31` (eliminating `--timeout >= 8000` clobbering bit 27 `--emit-bc` and `subTgt` bits `24..26`), and fixed ternary array-literal lowering (`cond ? [a, b, c] : [d, e, f]`) across `Span<T>`, call args, mixed/nested arms, and `Array<T>` (`340/340` `100.0%` coverage).

---

## [0.63.0] — Wave 63: Full Canonical `HIR -> SemIR v2 -> 4 Thin Backends`, TV-Certified `AegraphOpt`, Unified Ownership/Effect Graphs & Parser/SemIR Fuzzing Fortresses (`eddcdaa2`)

- **Full Canonical Typed Pipeline (`Source -> AST -> Typed HIR -> SemIR v2 -> 4 Thin Backends`):**
  - Shipped `compiler/hir/hir_to_semir.al` (`HirToSemIr`, `3.68 µs/fn` full lowering + `SemIrVerifier` + `SemPipeline`, `346` RUP proofs) and typed Batch-B `compiler/hir/hir_derive.al` (`HirDerive` synthesizing `Equatable`/`Hashable`/`OptionSet`/`@packed(be|le)`/`Codable` directly into typed HIR with zero `SynthCore.push*`).
  - Completed all 4 thin `SemIR v2` backends: `compiler/semir/emit_tpde.al` (`SemTpdeEmit`, `183` RUP proofs: ARM64 Mach-O, x86-64/RISC-V64 ELF64, and live Node.js V8 `.wasm` bit-identical to `SemC11Emit`), `compiler/semir/emit_llvm.al` (`SemToLlvm`, `96` RUP proofs: exact block-param `phi` + provenance-gated `add`/`sub`/`mul` `nsw`/`nuw` suppressed in `constant_time`, live `clang -O2` bit-identical to `SemC11Emit`), `SemC11Emit`, and `compiler/semir/eval_ref.al` (`SemIrEval` reference interpreter).
- **TV-Certified `AegraphOpt` & Unified Ownership/Effect Verification:**
  - Added `compiler/semir/aegraph_opt.al` (`116` RUP proofs): Cranelift-style pure-op acyclic e-graph with `CfgDomGraph` domtree-scoped GVN, `constant_time`/secret firewall, and **14/14 Translation Validation rules** certified via `TcbSatCore`/`TcbRupCore` RUP UNSAT + 64-bit BV proofs.
  - Upgraded `compiler/semir/check_ownership.al` (`SemOwnCheck`: 64-bit `originMask` disjoint-slice + `inout` exclusivity + balanced CFG linear merges) and unified `CallGraph` Tarjan SCC + `CfgDomGraph` in `compiler/semir/check_effects.al` (`200`-fn cycle & CT boundary verified).
- **Parser/HIR & SemIR Differential Fuzzing Fortresses & `338/338` (`100.0%`) Coverage:**
  - Added `tools/al_parse_fuzz.al` + `scripts/test_parser_hir_fuzz.sh` (ASan+UBSan grammar & byte-mutation fuzzer: `1,000/1,000` PASS in `0.08 s`, `5,000/5,000` PASS in `0.10 s`, `0` crashes/OOBs/hangs/leaks, wired into nightly CI) and `tools/al_semir_fuzz.al` (`250/250` random CFGs verifying `SemIrVerifier` + `SemIrEval == SemC11Emit` in `0.20 s`), with `338/338 (100.0%)` compiler direct-test coverage (`--max-untested 0`) and `62/62` DevTools E2E.

---

## [0.62.0] — Wave 62: `100.0%` (`332/332`) Compiler Coverage, Typed `compiler/hir/`, Unified RUP Graphs, `SemC11Emit` & Zero-`-fwrapv` C11 (`0f2d50fc`)

- **`100.0%` (`332 / 332`) Compiler Direct-Test Coverage (`--max-untested 0` Ratchet):**
  - Closed every remaining untested compiler module across `driver/lint`, `emit` zero-gap, `emit` LLVM walkers, `driver/capi`, and `driver/capi_rt` (`t_driver_lint_coverage`, `t_emit_zero_gap_coverage`, `t_emit_llvm_walkers_coverage`, `t_driver_capi_coverage`, `t_driver_capi_rt_coverage`) and locked `scripts/check_compiler_test_coverage.py --check-p0 --max-untested 0` permanently in CI (`0` zero-direct-test files, `12/12` P0 structural files tested).
- **Typed HIR, Unified Compiler Graphs & Full `SemIR v2` C11 (`BSOTA-47`):**
  - Shipped typed `compiler/hir/` (`HirArena`, `TypeID`, `HirVerifier`, `HirPretty`, `t_bsota47_hir_arena`), unified RUP-verified `CallGraph` & `CfgDomGraph` (`t_bsota47_unified_graphs`), and full `SemIR v2` `SemC11Emit` (`t_bsota47_semir_c11_full`).
- **Strict ISO C11 Backend (Zero `-fwrapv`) & EMI Differential Oracle:**
  - Landed all 5 `al-smith` ISO C11 codegen fixes (`t_c11_al_smith_fixes`), passing `al-smith` 4-way + EMI differential verification (`LLVM-O0 == LLVM-O3 == ISO-C11 == TPDE-Wasm32`) cleanly under strict `-std=c11` with zero `-fwrapv`.

---

## [0.61.0] — Wave 61: Zero-Drift `DriverFrontend` SSoT + `70/70` `TpdeWasm32`, `SemIR v2`, `+82` TPDE RUP Proofs & `al-smith` 4-Way Oracle (`ac0c2901`)

- **Zero-Drift Compiler & Browser Playground (`BSOTA-46`):**
  - Extracted pure zero-POSIX `compiler/driver/al_frontend.al` (`DriverFrontend`, `0` POSIX externs in `--target wasm32`) shared identically by CLI `al`, `DriverTpde.compileModuleToWasm`, and the shrunk **64-line `al_playground_wasm.al`** shim + read-only virtual stdlib (`AlVfs`).
  - Completed **`70 / 70` (`100%`) `LlvmOp` opcode parity** in `TpdeWasm32` (`frem`, `Math.{f64ToBits,bitsToF64,f32ToBits,bitsToF32}`, uncapped object fields, `env.al_print_f64_fixed`, opt-in `env.al_alloc`) + **`20 / 20` bit-identical LLVM-vs-WASM differential parity suite** (`scripts/test_wasm_diff_parity.sh`) and **`build_wasm.sh --check-fresh`** CI freshness gate.
- **Compiler Architecture, Coverage & Differential Verification (`BSOTA-47`):**
  - Added **`SemIR v2` block-param SSA** + `SemIrVerifier` (`t_bsota47_semir_v2_block_params.al`), **`+82` TPDE encoder RUP proofs** (raising compiler self-host proofs to **`600` RUP-certified proofs**), **`12 / 12` P0 compiler test coverage** (`scripts/check_compiler_test_coverage.py --check-p0`, `0` P0 blind spots across `verify`/`sema`/`ast`), Linux syscall ABI parity (`t_linux_syscall_abi_parity.al`), and the **`al-smith` 4-way differential oracle** (`LLVM-O0 == LLVM-O3 == ISO-C11 == TPDE-Wasm32`, `scripts/test_al_smith_diff.sh`).

---

## [0.60.0] — Wave 60: `BSOTA-45` Full Ergonomics (Slices 3–7), Real Exported PQC `--cert-ct` & Stdlib `CustomStringConvertible` (`d5757dc7`)

- **`BSOTA-45` Language Ergonomics (Slices 3–7):**
  - Added optional chaining (`a?.b?.c`) and `try?` error-to-optional lifting, user-defined `infix`/`prefix` operators (`**`), implicit stack-only closures, `some P` zero-vtable parameter/return monomorphization, throwing vs non-throwing function overloads (`f()` vs `try f()`), `switch` ranges (`0...9`), `if case` pattern matching, typed `catch .variant`, labeled loops (`outer: for ...` / `break outer` / `continue outer`), and verifier soundness coverage (`t_bsota45_ergonomics_verifier_soundness.al`).
- **Real Exported PQC `--cert-ct` & Stdlib Ergonomics:**
  - Certified real exported PQC entrypoints cleanly with `al build --emit=obj -O3 --auto --cert-ct` (`0` violations, `t_pqc_real_cert_ct.al`), added `CustomStringConvertible` across core stdlib value types (`t_stdlib_ergonomics_custom_string.al`), and wired Gate #60 (`60/60` DevTools E2E).

---

## [0.59.0] — Wave 59: `BSOTA-44` Security & Soundness Closure + `BSOTA-45` Ergonomics Slices 1 & 2 (`f1e599e5`)

- **Closed all 17 `BSOTA-44A/B/C` P0/P1 security, soundness, numerical & codegen findings:**
  - **Runtime & TPDE-WASM32:** Clamped `snprintf` return lengths and widened `__al_interp_f64_fixed` stack buffer (`64 -> 384 B`, eliminating stack-buffer-overflow read on `-1e100`/`-DBL_MAX`); added WASM `spanSlice` bounds traps, `$sp` stack-underflow traps, and fail-closed `>= 8`-field / `> 240`-elem limits in `TpdeWasm32Agg`.
  - **Verifier & CT:** Fixed untyped `let h2 = h` / `let _ = h` linear-handle escapes, `effects no_alloc` function-parameter bypass, CT-6 local `any P` bypass, `yield` `secret`-taint stripping, `while` loop `SpecVerifier` soundness, `PostRaCtCert` `16,384`-word CFG cap + nested `MRS/MSR DIT` restore acceptance, `al_llvm_dit.al` SSA dominance fix (eliminating `>= 16`-file parallel-shard `-O3` `SIGSEGV`), and `W0214` header/module-name bypasses.
  - **Scripting, Process, Crypto & Numerics:** Hardened `--sandbox=strict` against trailing `-- --sandbox=off`, hardened `Command`/`Pipeline`/`Dir`/`FS` against symlink/FD/env races, hardened `Math64` (Payne-Hanek large-arg trig, IEEE-754 `pow`/`atan2`), `AsciiNum.parseF64Checked` (`DBL_MAX`), `Stats` (`1e200` scaling, `quantileSorted` midpoint, unbiased `FastRandom` bootstrap), `LinAlg` overlap checks, `TerminalSanitizer` (raw 8-bit C1 + BiDi `ALM`/`LRM`/`RLM`), `CSV` (OWASP CWE-1236 fullwidth/LF/truncation), and `XMLWriter` (XML 1.0 §2.2 surrogates/non-characters).
- **`BSOTA-45` Language Ergonomics (Slices 1 & 2) & Bit-Exact `Array<f64>`:**
  - Added bit-exact `Array<f64>`/`Array<f32>` storage, SE-0345 `if let x` / `guard let x else` / `while let x` optional binding shorthand, struct field defaults, `CustomStringConvertible` (`"\(x)"` interpolation), `Result<T, E>` (`std/core/result.al`), bare operators as unannotated function arguments (`xs.iter().fold(0, +)`, `arr.sorted(by: <)`, `flags.iter().map(!)`), single trailing closures (`xs.iter().filter { $0 > 0 }.map { $0 * 2 }`), and `for (i, x) in xs.enumerated()`.

---

## [0.58.0] — Wave 58: `<T: Protocol>` Static Monomorphization, BLIS `LinAlg`, Arrow `Table`/`Plot`, PQC Wave 2 & Global `W0214` (`88e08812`)

- **Compiler & Language:** Added zero-vtable `<T: Protocol>` static generic monomorphization, beginner ergonomics (`pub fun main()`, `var x: T?`, typed `??`, P0 runtime & diagnostic fixes, 25-snippet smoke suite), and globally activated linter rule `W0214` (`insecure_prng_in_crypto_context`, `ruleMask = 16383`, 14 active default rules, `0` violations across `1,066` files).
- **Numerical & Data Stdlib:** Added zero-alloc strided `NdSpan` (`std/math/nd_span.al`), BLIS cache-blocked `LinAlg` (`46 GFLOP/s` `f32` / `26 GFLOP/s` `f64`) + `LinAlgSolve` (LU, Cholesky, QR, OLS), and Arrow-aligned columnar `Table` (`std/data/csv_table.al`) + terminal/SVG `Plot` (`std/data/plot.al`).
- **Post-Quantum Cryptography Wave 2:** Added FIPS 203 `ML-KEM-1024`, hybrid `X-Wing` (`std/crypto/xwing.al`), and FIPS 205 `SLH-DSA-SHAKE-128s` (`std/crypto/slh_dsa.al`).

---

## [0.57.0] — Wave 57: `5 ms` Script Cache, `Simd2<f64>`, `Math64`, `FastRandom`, `Stats`, `TerminalSanitizer` & PQC Wave 1 (`b22b1671`)

- **Scripting, Process & FS:** Added content-SHA-256 `0700` script cache (`~5 ms` warm hit), PEP-723 `// /// script` metadata, stateful `al repl`, uncapped CLI arguments, injection-safe `Command` + N-stage `Pipeline` (`std/process/`), and symlink-safe `Dir` + `FS.copyFile` (`std/io/dir.al`).
- **SIMD, Numerics & Data Hygiene:** Completed `Simd2<f64>` (`load`/`store`/`fma`/`sqrt`/`min`/`max`/`reduceAdd`), added deterministic `<= 1 ULP` `Math64` (`std/math/float64_math.al`), unified non-cryptographic `FastRandom` (`Xoshiro256PlusPlus`) + `SplitMix64` (`std/math/random.al`), hardened arbitrary-length chunked `CSPRNG` (`fill`/`nextBelow`/`tokenHex`), added `Stats` (`std/math/stats.al`), RFC 4180 `CSV`, and ANSI/C1/BiDi `TerminalSanitizer` (`std/text/terminal_sanitize.al`).
- **Canonical PQC Wave 1 & CI:** Added `std/crypto/{protocols,turboshake,aegis256,shamir}.al` and full-parity `al ci plan --format ci-plan-v1`.

---

## [Unreleased] — Swift-Style `Codable`, Verified Cryptography Suite & Deep Soundness Waves (`e8678c31`..`0d578ef9`)

- **Swift-style `Codable` / `Encodable` / `Decodable` synthesis & zero-alloc codecs (`e8678c31`, `2a129061`, `69723cfb`):**
  - Added `proven`, zero-allocation `std/encoding/{scalar_codec,codable,toml_codec,yaml_codec}.al`, `std/encoding/json/codable.al`, and `std/encoding/protobuf/codable.al` (`0` heap allocations).
  - Synthesizes `: Codable` / `: Encodable` / `: Decodable` directly from protocol conformance (format-aware from imports, pre-quoted compile-time JSON keys, single-pass `O(N)` `decodeJson`/`decodeProto`/`decodeToml`/`decodeYaml`, optionals `T?`, nested `Codable` structs, manual override precedence, CT-6 `secret` field and duplicate `@field(N)` firewalls).
  - Added 1-cycle IEEE-754 bitcasts (`Math.f32ToBits`/`bitsToF32`/`f64ToBits`/`bitsToF64`), fixed `T?` 2-word struct layout and memberwise `Optional.some` wrapping, and deduplicated TOML/YAML emitters onto `ConfigScalarEmit`.
- **Verified constant-time cryptography & networking expansion (`d491f01c`, `5509efac`, `cbe9c7dd`, `cc16a32a`, `dee3dfc8`, `0d578ef9`):**
  - Added `proven`, zero-heap `SHA-512` / `SHA-384`, `Ed25519` (small-order torsion rejection, constant-time carry-free arithmetic, full secret stack-frame zeroization on every return path), FIPS 204 `ML-DSA-44/65/87`, `ECDSA` P-256 / P-384, `BLAKE2s`, `XChaCha20`, `ReplayWindow`, `TAI64N`, `DNSSEC`, and IPv4/IPv6 `LpmTable` (`std/net/lpm.al`), expanding `std/` to `516` modules (`6,965` public symbols).
  - Added ARMv8.2 SHA3 `EOR3`/`XAR` Keccak×2, 2-stride 4-comb Niels/Montgomery tables, mul-free CIOS P-256/P-384, register squaring, batch-inverted Jacobian wNAF, and inner DIT pipeline flush elimination (outperforming Apple CryptoKit across 14/14 crypto workloads by `1.24×–4.57×`), plus `@inline(always) @budget(0, 0) ConstantTime.selectU64`.
- **Formal verification, soundness & compiler architecture (`febaddaf`..`0d578ef9` — `242/242` soundness checks, `0` XFAILs):**
  - Preserved `unsafe { ... }` boundaries in the AST (`82c00aff`) and closed raw `*T` effect bypasses (`d4cf9d31`), `tupleLiteral` stack-escape holes (`ec9f6832`), `ConstCheck` composite bypasses (`69723cfb`), `SelfHostCheckWalk` `switch`/`ternary`/`do-catch` blind spots (`423cdd00`), and whole-body `div/0` & subspan-alias checks (`0d578ef9`, `reject/216..217`).
  - Required explicit `@unchecked Sendable` for types with non-`Sendable` fields, wired `InvariantVerifier` into `al check`/`al test`, added exhaustive `catch e` `switch` verification (`b1b5d6ec`), C11 scope-exit RAII cleanup, and structured JSON diagnostics for pre-pipeline/check-mode invariant errors (`32b0d53e`).
  - Added Farkas dual TCB kernel & replayable Octagon witnesses (`f6a17790`), shared `DiffSpfa` CSR+SPFA engine & `14.8×` faster `SmtWorkspace` slab reuse (`a55921b3`), 100% `std/formal` inline tests + 6-theory differential oracle (`82d642cd`), and unified AST traversal (`AstExprWalk.directSubNodes`) + 7 synthesizers onto `SynthCore`.
- **Parser hardening & toolchain speed (`c136418b`, `b710e3ca`, `2a129061`):**
  - Fixed `ProtoCodec.getSInt64(i64.min)` sentinel collision, TOML/YAML emitter injection, `JSONString` exact-fit & strict escape validation, `JSONEncoder` depth-65 comma corruption, RFC 6901 `~0`/`~1` pointer escapes, and `JSONTape.member`/`JSONQuery.member` last-key-wins parity.
  - Added `300×` faster `$PATH` Merkle seal lookup, 8-core parallel shards for `--fast` TPDE builds (`771 ms → 342 ms`), and zero-copy TLS & HTTP/2 exchanges.

---

## [0.52.0] — Diagnostics, Relocatable Toolchain, Packaging, Networking & Soundness Hardening

- **Unified `al.toml` configuration:** merged `.al-style.toml` into `[format]` and `[lint]` sections of `al.toml` (with ancestor walk up to 4 levels, 64 KiB read buffer, and strict numeric/boolean validation).
- **Structured diagnostics (`DiagFmt`, `DiagCodes`, `DriverDiag`):** `file:line:col` UTF-8-aware source snippets, caret underlines, structured `E0xxx`/`W0xxx` codes, `= help:` fix-it hints, multi-error recovery, ANSI color (`--color=auto|always|never`, `NO_COLOR`/`CLICOLOR_FORCE`), `--message-format=human|short|json|xcode` (RFC 8259 control-char escaping), and function-level `W0016` cyclomatic-complexity pinpointing.
- **Relocatable install & project lifecycle:** executable-relative discovery (`_NSGetExecutablePath` / `/proc/self/exe` + `realpath`) for `../share/al/std`, sibling `al-bench`, and `libLLVM`; `al doctor`, `al --version`, `install.sh` (atomic install + `--uninstall`), Homebrew `Formula/al.rb`, `al new`, `al init`, `al clean`, zero-arg manifest-driven `al build|run|test|verify|check|lint`, `al bundle` (`--static-lib`, `--shared-lib`, `--xcframework`, `--app`, `--tarball`), `al release`, and `scripts/release.sh` + `.github/workflows/release.yml`.
- **Networking, Darwin `utun`, CLI & ergonomics stdlib:** arbitrary remote IPv4/IPv6 endpoints + `poll(2)` timeout (`POLLNVAL`/`POLLERR`-safe) in `std/net/{posix,udp}.al`; linear `Releasable` Darwin tunnel device `std/net/utun.al`; overflow-safe `std/process/args.al`; `Endian.storeBE64`; `IO.printU64`/`IO.printlnU64`.
- **Soundness, RAII & codegen audit remediation (`221/221` soundness suite, `0` XFAILs):**
  - Enforced affine single-use on `Releasable` linear structs (rejecting double-release, use-after-release, and move-alias double-free).
  - Closed stack-escape bypasses on `OutputRawSpan`/`OutputSpan` via ternary, struct wrapper, and `var` reassignment; blocked immutable `Span<T>` mutation via `var` aliasing.
  - Added RAII cleanup on reassignment (with pointer-identity guard), `let x = switch`, and `let x = do/catch`, plus fail-closed RAII table overflow.
  - Added `guard cond else { return }` path-condition narrowing in `SpecVerifier` and typed `guard let v: T = opt else { ... }` parsing.
  - Fixed multi-file positional CLI handling, unclosed `{` EOF rejection (`E0206`), `emit-llvm` >112-extern deduplication, `bindgen` C11 header validation, `emit-c` POD `==`/`!=` (`memcmp`) and `main()` warnings, `$PATH` self-spawn + `environ` inheritance, and package/path/XML/tar injection validation.
- **Root-only DIT pinning & fused Block-0 OTK ChaCha20-Poly1305 (`e5dd7cfb`):** `<= 2 msr DIT` instructions per `ChaCha20Poly1305.seal`.

---

## [0.51.0] — Inline ARMv8.4+ Hardware DIT, `@unroll`, `OutputRawSpan`/`OutputSpan<T>` & `al-bench v0.3.0` (`d7c409b0`, `b7260d6f`)

- **Inline ARMv8.4+ Hardware `PSTATE.DIT` + Adjacent DIT Coalescing (`al_capi_rt.al`, `al_llvm_dit.al`):** emits direct inline `mrs`/`msr DIT` (`0xd503415f`) + `csdb` with `0` PLT `timingsafe_*` calls on Darwin ARM64 and coalesces adjacent DIT scopes.
- **Compile-Time `@unroll` (`llvm_stmt_cf.al`, `llvm_ast_stmt.al`, `synth_core.al`):** adds `@unroll` as the 12th canonical fail-closed attribute for explicit compile-time loop unrolling on hot kernels.
- **Swift-6.2-Idiomatic `OutputRawSpan` & `OutputSpan<T>` (`std/collections/output_span.al`):** safe cursor-tracked write-only initialization buffers with `0` upfront `_bzero`, strict `0..<count` `filled()` / `read(at:)` / `subscript` reads, and `wipeAndReset()` zeroizing only live written bytes — locked in `sh60` and DevTools E2E **`#49`**.
- **`al-bench v0.3.0` (`b7260d6f`, `std/bench/{cmd_runner,process_watch,cli_format,cli_matrix,cli}.al`):**
  - N-way multi-command benchmark matrix (`matrix`/`cmd` `--cmd "Name:cmd"`, `--md`/`--json`, `--ops`/`--bytes`).
  - Non-root Apple Silicon hardware energy (`ri_energy_nj` mJ / mW / nJ/op), PMU instructions & IPC, and lifetime peak `phys_footprint` via `waitid(WNOWAIT)` + `proc_pid_rusage(RUSAGE_INFO_V6)`.
  - P-core vs. E-core pinning (`--cluster P|E`, `--compare-clusters` via `taskpolicy -b`) and live app/daemon profiler (`al-bench watch --duration S --pid PID:Name`).
- **Live Gate & Bootstrap (`d7c409b0`, `117.89s`):** Stage-2 fixed point `0980d94c...`, `seed/al_seed.c` `34dcdf98...`, `810/810` files `0` lint, `724/724` `al_tests`, **`49/49` DevTools E2E**, `208/208` formal soundness (`0` XFAIL), `63` journal entries.

---

## [0.50.0] — Native NEON Kernel Intrinsics, Interprocedural DIT Elision, `@inline(always)`, `target(neon)` Methods & iOS Targets (`J-062`, `74f849a1`)

- **Interprocedural Nested-DIT Elision (`compiler/driver/al_llvm_dit.al`):** strips redundant inner `PSTATE.DIT` transitions from internal `constant_time` callees whose every call site is already `constant_time`, preserving full outer boundary hardware protection.
- **`@inline(always)` Codegen & `target(neon|scalar)` Struct-Method Dispatch (`llvm_bin_pack.al`, `llvm_bin.al`, `llvm_ast.al`, `parse_mod_members.al`, `symbols_overload.al`):** supports forced inlining on hot kernels and architecture-specialized struct methods without preprocessor macros.
- **15 Native NEON Kernel Intrinsics (`al_capi_neon.al`, `std/intrinsics/simd.al`):** added `Simd4<u32>.{zip_lo, zip_hi, umull_lo, umull_hi, as_simd2, as_simd16, shl, shr, and}`, `Simd2<u64>.{umlal_lo, umlal_hi, as_simd4, shl, shr, and, or}`, and `Simd16<u8>.as_simd4()`.
- **Native Apple Multi-Platform Targets (`al_pkg.al`, `al_llvm.al`):** added `--target arm64-ios` (`platform=2`) and `--target arm64-iossim` (`platform=7`).
- **4-Way NEON `std/crypto` Kernels (`chacha20.al`, `poly1305_neon.al`, `poly1305.al`, `curve25519_field.al`, `x25519.al`):** pure `proven mod` `al` reaches **1,608 ns / 759 MiB/s** ChaCha20-Poly1305 (1280 B MTU — **`+19%` faster than C11 NEON**, **`+76%` faster than Apple CryptoKit**) and **24.8 µs** X25519 (**`+18%` faster than C11**), locked in `t_neon_kernels_and_dit.al` and DevTools E2E **`#48`**.
- **Live Gate & Bootstrap (`74f849a1`):** `806/806` files `0` lint, `724/724` `al_tests`, `48/48` DevTools E2E, `208/208` formal soundness (`0` XFAIL), `62` journal entries, Stage-2 fixed point `4c210800...`, `seed/al_seed.c` `496acca5...`.

---

## [0.49.0] — Out-of-Tree `--auto` Stdlib Resolution & Human-Readable `al lint` Rule Names (`J-061`, `b9a6bbd5`)

- **Out-of-tree `--auto` stdlib resolution (`compiler/driver/al_fs.al`):** automatically resolves `std/...` imports via `$AL_STD_DIR` (`/<rest>.al`, `/<rest>/mod.al`, `/std/<rest>.al`) and `$HOME/.local/share/al/std`, enabling external repositories to run `al test/verify/build --auto` directly from their own working directory without symlinks or relative paths into the `al` repo.
- **Human-readable `al lint` rule names (`compiler/driver/al_lint_dir.al`, `compiler/driver/al_cli.al`):** prints `[rule_name,...]` alongside `mask=N` (e.g., `mask=64 [redundant_type_cast]`) on every lint diagnostic for immediate, self-documenting remediation.
- **Live Gate & Bootstrap (`b9a6bbd5`, `127.39s`):** locked in DevTools E2E **`#47`** (`47/47` PASS), regenerated `seed/al_seed.c.gz` (`b78caa2c...`), Stage-2 fixed point `04d1802e...`, `802/802` files `0` lint, `724/724` `al_tests`, `208/208` formal soundness (`0` XFAIL), `61` journal entries.

---

## [0.48.0] — Swift-Idiomatic `CaseIterable` & `RawRepresentable` + Beyond-SOTA `SetAlgebra` / `OptionSet` (`J-060`, `1ed40e44`)

- **Swift-Idiomatic `CaseIterable`:** `static var allCases: EAllCases` synthesizes a zero-allocation `BidirectionalCollection` (`.count`, `.isEmpty`, `.startIndex`, `.endIndex`, `[i]`, `.first()`, `.last()`, and **`for c in E.allCases { ... }`**) — retiring legacy `caseCount()` / `caseAt()` completely (locked at `0` hits in DevTools E2E **`#46`**).
- **Swift-Idiomatic Fail-Closed `RawRepresentable`:** `var rawValue: u32` (honoring explicit `case ok = 200`, `case notFound = 404`) + **failable `init?(rawValue: u32)`** returning `nil` on any invalid raw value (eliminating unsafe silent fallback to case `0`, retiring legacy `fromRawValue()` / `rawValue()`).
- **Beyond-SOTA `SetAlgebra` & `OptionSet` (`compiler/emit/optionset_synth.al`, `1006e5bc`):**
  - Added `pub protocol SetAlgebra: Equatable` and refined `pub protocol OptionSet: SetAlgebra, RawRepresentable`.
  - `OptionSetSynth` synthesizes all **28 properties & methods** on `struct F: OptionSet`: O(1) hardware properties (`isEmpty`, `count` via `Bits.popcount64`, `isSingleton`, `lowestBit` BLSI, `lowestBitIndex` `Bits.trailingZeros64`), full Boolean lattice (`contains`, `containsAny`, `union`, `intersection`, `subtracting`, `symmetricDifference`, `isSubset(of:)`, `isStrictSubset(of:)`, `isSuperset(of:)`, `isStrictSuperset(of:)`, `isDisjointWith(_:)`, `removingLowestBit()`), in-place mutators working even on `pub let rawValue: u64` (`insert`, `remove`, `formUnion`, `formIntersection`, `formSymmetricDifference`, `subtract`, O(popcount) BLSR `popLowestBit()`), and security/CT-6 wire hardening (`masked(to:)`, `hasUnknownBits(allowed:)`, branchless `ctContains(_:)`, `ctIsSubset(of:)`).
  - Upgraded `OptionSetBits`, `FilePermissions`, `BitSet256` (`485L`, `SetAlgebra, Equatable, Hashable, Sendable`, `popFirst()`, CT-6 `ctContains`), and `Set<T>` (`499L`, `O(min(|A|, |B|))` `Simd16<u8>` SwissTable full set algebra).
- **Live Gate (`1ed40e44`):** `724/724` `al_tests`, `46/46` DevTools E2E, `208/208` formal soundness (`0` XFAIL), `802/802` files `0` lint, `60` journal entries.

---

## [0.47.0] — Round-2 Deep Adversarial Fortress & `208/208` Formal Soundness (`J-059`, `3eaf1c41`)

Closed every single Round-2 deep adversarial finding, locking **11 new negative soundness fixtures (`reject/173..183`, `208/208` PASS, `0` XFAIL)**, `sh57`, and DevTools E2E **`#45`** in a **`1m 59s`** full 14-step gate:

- **Transitive `Sendable` binding propagation (`reject/173..175`):** tracks non-`Sendable` flow through `ident` aliases, ternary expressions, struct field extraction, `Span<T>`-returning calls, instance methods, and `Span<NoSend>` subscripts.
- **`async let` return-edge escape & mutable outer `var` write-race rejection (`reject/176`, `181`):** statically rejects returning non-`Sendable` values from `async let` tasks and mutating captured outer `var` bindings across concurrent tasks.
- **Nested concurrency & `test`-block `Sendable` checking (`reject/177..180`):** verifies `TaskGroup.run` inside `async let`, `async let` inside `TaskGroup.run`, `SendableCheck.checkTest` inside `test` blocks, and RHS-before-shadow evaluation in `TaskGroup.run`; annotated `TCPStream` / `TCPListener: Releasable, Sendable`.
- **Declaration-order POD clear, recursive CT-6 & `Hashable`/`Equatable` contract (`reject/182..183`):** added transitive declaration-order POD clearing in `SemaTraits` (so `OuterEarly` declared before `extend CustomInner` respects manual overrides), nested struct opportunistic `rec.id()`, recursive CT-6 `Wire.symHasSecretBit()` (bit `60`, `reject/182`), compile-time rejection of manual `operator ==` paired with auto-synthesized `Hashable` (`reject/183`), block-comment-safe & explicit enum raw-value `AttrSynth`, and single-line `ReflectTraits`.
- **Live Gate (`3eaf1c41`, `1m 59s`):** **`208/208` formal soundness (`0` XFAIL)**, `723/723` `al_tests`, `45/45` DevTools E2E, `800/800` files `0` lint, `59` journal entries.

---

## [0.46.0] — Adversarial Audit Fortress: All 15 P0–P2 Findings Closed & `197/197` Formal Soundness (`J-058`, `fff9033a`)

Closed every single live-reproduced finding (**6 P0, 6 P1, 3 P2**) plus 1 false positive uncovered by an independent adversarial red-team audit, locking **14 new negative soundness fixtures (`reject/159..172`, `197/197` PASS, `0` XFAIL)**, `t_soundness_regressions_round1.al`, and DevTools E2E **`#44`**:

- **P0-1 — Nested manual `operator ==` / `hash(into:)` override preservation:** `SemaProto.isManualEqOrHashFun` + `clearStructPodBit` guarantee outer POD branchless XOR/inline hashing NEVER bypasses a nested struct's custom `operator fun ==` or `fun hash(into:)`.
- **P0-2 & P0-3 — Closed all 10 `SendableCheck` bypasses:** enforced `Sendable` across `switch`, `else if`, `defer`, `let _ = TaskGroup.run`, `for` headers, unannotated function-return & `.rawPtr`/`as *T` locals, and borrowed `Span<T>` captures in `async let`.
- **P0-4 & P0-5 — `extend Actor`, `actor init(...)`, `actor` fields & sticky `~Sendable`:** enforced `Sendable` across `extend Actor` (`Wire.symActorTypeBit()` bit `55`), `actor init(...)`, and non-`private` `actor` stored fields; made `~Sendable` strictly sticky (dominating `: Sendable`).
- **P0-6 — Hardened CT-6 `secret` firewall:** rejects explicit `struct SecretKey: Equatable, Hashable { pub let key: secret u64 }` unless a manual `effects constant_time` implementation is provided.
- **P1/P2 hardening:** closed `/* c */ @derive(Equatable)` comment-prefix bypass, rejected `: mut`/`: move` inside `protocol` requirements, made `CaseIterable` comment-safe & rejected payload enums on `RawRepresentable`/`CaseIterable`, added bounded recursive resolution to `ReflectTraits`, fixed `TaskGroup.run` inner-`let` shadowing false positive, disabled opportunistic `t.id()` on `linear struct`, fixed no-space `:Equatable`/`:CaseIterable`, and exact-matched `Observable` in `al lint` rule `128`.
- **Live Gate (`fff9033a`):** `197/197` formal soundness (`0` XFAIL), `722/722` `al_tests`, `44/44` DevTools E2E, `797/797` files `0` lint, `58` journal entries.

---

## [0.45.0] — Complete Concurrency `Sendable` Triangle (`actor` Isolation), Hard `: mut`/`: move` Rejection & `std/` Branchless POD Adoption (`J-057`, `d36f2047`)

- **Complete Concurrency `Sendable` Triangle (`async let` + `TaskGroup.run` + `actor` isolation boundaries):** added `Wire.structActorFlag()` (`4096`) and `SendableCheck.checkActorMethod`, statically rejecting raw `*T`, `Span<T>`, non-`Sendable`, `~Sendable`, and nested non-`Sendable` structs in non-`private` `actor` parameters and return values (`fixtures/verify/reject/157_actor_param_non_sendable.al`, `158_actor_return_optout_sendable.al`, **`183/183` soundness `0` XFAIL**) while permitting opportunistic value structs and explicit `: Sendable` overrides.
- **Zero retired `: mut T` / `: move T` parameter syntax repo-wide:** hardened `AstFamily1.typePositionMode` and `AstModFn.parseOneParameter` to hard-reject `: mut T` and `: move T` at parse time (requiring `: inout T`, `: consuming T`, or `: borrowing T`), migrated all 9 remaining `: mut ` parameters across `std/` (`ops`, `protocols`, `addr`, `leb128`, `decimal`, `clock`, `string`, `48924878`), and locked `0` remaining hits repo-wide in DevTools E2E **`#43`**.
- **`std/` branchless POD adoption (`48924878`):** replaced manual field-by-field `operator ==` + `hash(into:)` on 8 `std/` structs (`FilePermissions`, `IPv4Address`, `SocketAddressV4`, `LEB128Value`, `Nanoseconds`, `AsyncGate`, `AsyncLatch`, `SimulationFaultConfig`) with Phase 44 zero-call branchless protocol-synthesized `Equatable`/`Hashable` (`-66` net lines).
- **Live Gate (`d36f2047`):** `721/721` `al_tests`, `43/43` DevTools E2E, `183/183` soundness (`0` XFAIL), `795/795` files `0` lint, `57` journal entries.

---

## [0.44.0] — Recursive Nested POD Branchless `Eq`/`Hash`, Zero-Call Explicit `: Equatable` & Recursive `Sendable` (`J-056`, `21e8f22d`)

- **Recursive nested POD structs (`1..8` flattened `i64` words):** nested value structs (`Box2D { origin: Vec2, extent: Vec2 }`) now automatically earn branchless word-wise `xor`/`or`/`icmp eq ... 0` `Equatable` IR (`0` branches, `0` calls) and inline register `Hasher.combineU64` `Hashable`.
- **Zero-call branchless fast path for explicit `: Equatable, Hashable` POD structs:** `Wire.symSynthEqBit` / `Wire.symSynthHashBit` (bits 53–54) accelerate explicitly declared `: Equatable, Hashable` POD structs with the exact same branchless 0-call codegen while strictly preserving manual `operator fun ==` and `fun hash(into:)` overrides.
- **Recursive `Sendable` propagation:** `SendableCheck` now recursively rejects structs wrapping nested non-`Sendable` (`~Sendable`, `*T`, `Span<T>`, `linear`/`local`) fields across `async let` and `TaskGroup.run` (`fixtures/verify/reject/156_sendable_nested_non_sendable.al`, **`181/181` soundness, `0` XFAIL**).
- **Legacy `CPUBlur` `u64` wrapper removal:** retired legacy raw-`u64` wrappers in `std/graphics/render/cpu_blur.al` and upgraded `cpu_backdrop.al` to typed `*u32` `boxBlurHPixels`/`boxBlurVPixels`/`preShadePixels`.
- **Live Gate (`21e8f22d`):** `720/720` `al_tests`, `42/42` DevTools E2E, `181/181` soundness (`0` XFAIL), `794/794` files `0` lint, `56` journal entries.

---

## [0.43.0] — Zero Legacy Protocol `@derive`, Macro-Only `@derive(Codable, Observable)` & Real Concurrency `Sendable` Verification (`J-055`, `43149273`)

- **Hard-enforced macro-only `@derive(Codable, Observable)`:** deleted all legacy `@derive(Equatable|Hashable|CaseIterable|RawRepresentable|OptionSet)` aliases from the compiler (`SynthCore.validateAttributes` fails closed with exact line numbers) AND locked `redundant_protocol_derive` as **`al lint` rule `128`** alongside `AlStyleLinter` rule `18`.
- **Deleted `--allow-legacy-naming`:** retired the legacy CLI escape hatch completely — `lowerCamelCase` naming is unconditionally enforced across all `793/793` `.al` files (`0` lint violations).
- **Real concurrency `Sendable` / `~Sendable` verification (`SendableCheck`):** statically rejects capturing non-`Sendable` types (`*T` raw pointers, borrowed `Span<T>`, `linear` / `local` structs, or explicit `~Sendable` types) across `async let` and `TaskGroup.run` concurrency boundaries (`180/180` adversarial soundness PASS, `0` XFAIL).
- **Live Gate (`43149273`):** `719/719` `al_tests`, `41/41` DevTools E2E, `180/180` soundness (`0` XFAIL), `793/793` files `0` lint, `55` journal entries.

---

## [0.42.0] — Opportunistic Protocol Inference, Silicon POD Codegen & 4-Tier Macro Governance (`J-054`, `4fbf4218`)

- **Tier-0 opportunistic compiler inference (`Equatable`, `Hashable`, `Identifiable`, `Sendable`) with manual override precedence:**
  - **`Equatable`:** automatically emits **branchless word-wise bitwise `xor`/`or`/`icmp eq ... 0` IR** (`0` branches, `0` calls, `memory(none)`) for 1–8 word non-`secret`, non-`linear` integer/bool/enum POD structs.
  - **`Hashable`:** inline register word hashing via `Hasher.combineU64` (`0` extra functions, `0` 512 B stack spills).
  - **`Identifiable`:** 1-instruction zero-call `entity.id()` direct field extract for structs with a stored `id` field.
  - **`Sendable`:** automatically inferred for non-`linear`, non-`local` value types free of `*T` raw pointers and borrowed `Span<T>` (plus `actor`s), with explicit `~Sendable` opt-out.
  - **Manual overrides always win** (`operator fun ==`, `fun hash(into:)`, `fun id()`, `: Sendable`, `~Sendable`), and the **CT-6 Security Firewall** forbids opportunistic `Equatable`/`Hashable` inference on any type with `secret` fields.
- **Compile-time trait reflection (`compiler/verify/reflect_traits.al`):** added `#assert(reflect.{isSendable, isEquatable, isHashable, isIdentifiable}(T))`.
- **Enforced 4-Tier Protocol vs. Macro Governance (`AlStyleLinter` rule `18`, `redundant_protocol_derive`):** flags `@derive(Equatable|Hashable|CaseIterable|RawRepresentable|OptionSet)`, restricting macros strictly to storage/wire/AST transformations (`@derive(Codable|Observable)`, `@propertyWrapper`, `@resultBuilder`, `#macro`).
- **Live Gate (`1m 54s`, `113.8s`):** `718/718` `al_tests`, `40/40` DevTools E2E, `178/178` soundness (`0` XFAIL), `791/791` files `0` lint, `54` journal entries.

---

## [0.41.0] — `Self.<static>` Chains, Cross-Module Dot-Shorthand & Zero Legacy `@derive` in `std/` (`J-053`, `a66583d2`)

- **`Self.<static>` & `Self(...)` receiver chaining:** full fluent chaining on static nominal constants and initializers (`Self.none.isEmpty()`, `Self.tls.union(.audit).contains(.tls)`, `Self(rawValue: 3) == Self.tls.union(.audit)`).
- **Cross-module binary comparison & call-argument dot-shorthand:** 64-bit owner prefix dispatch resolves contextual `.member` shorthand across module boundaries in binary comparisons and call arguments (`Meters.zero == .zero`, `Meters.zero.toMillimeters() == .zero`, `PortNumber.http < .https`, `LlvmOp.isCmp(.icmpEqOp)`, `LlvmTy.isFloat(.f64Ty)`).
- **Zero-cost nominal IR `==`/`!=` & chained struct-returning computed properties:** direct value equality on `LlvmOp` & `LlvmTy` (`o == .addOp`, `LlvmOp.icmpEqOp != .icmpNeOp`, `t == .i32Ty`) plus chained computed properties returning structs (`box.spanRange.isEmpty`).
- **Comment-safe `AttrSynth` `OptionSet` synthesis & zero legacy `@derive` in `std/`:** skipped `//` comments in `AttrSynth` so doc comments mentioning `` `isEmpty` `` never suppress synthesis, migrated the final `std/` modules (`schema.al`, `h2_frames.al`, `proof_opt.al`, `process/types.al`, `de61ca1e`) to pure protocol conformances, and locked **zero legacy `@derive(Equatable|Hashable|OptionSet|CaseIterable|RawRepresentable)` in `std/`** as DevTools E2E invariant `#39` (`717/717` `al_tests`, `39/39` DevTools E2E, `178/178` soundness `0` XFAIL, `789/789` files `0` lint, `53` journal entries, full 14-step gate in `1m 51s`).

---

## [0.40.0] — Zero-`@derive` Protocol Synthesis & Sub-2-Minute (`1m 50s`) 14-Step CI Gate (`J-052`, `8d13df34`)

- **Full protocol-driven auto-synthesis without `@derive` for all 5 structural protocols:** `Equatable`, `Hashable`, **`CaseIterable`**, **`RawRepresentable`**, and **`OptionSet`** (`enum E: CaseIterable, RawRepresentable`, `struct F: OptionSet, Equatable, Hashable`) now auto-synthesize directly from protocol conformances (zero `@derive(Equatable, Hashable)` remaining anywhere in `std/`).
- **Computed properties, `static let` dot-shorthand & `BidirectionalCollection` across `compiler/` and `std/`:** added computed properties on nominal IR types (`LlvmTy`/`LlvmOp`), adopted computed properties, `static let` dot-shorthand, and `BidirectionalCollection` (`Array`/`Deque`) across 12 `std/` modules (`713422be`), and updated `reflect.fieldCount` / `reflect.fieldName` to exclude computed properties cleanly.
- **Sub-2-minute (`1m 50s`, `109.8s`) full 14-step `scripts/gate.sh`:** parallelized `scripts/test_devtools_e2e.sh` (`48.4s → 12.4s`, `38/38` DevTools E2E) and `95` disjoint `std/` doctest shards (`bcf8b123`) — verifying `716/716` `al_tests`, `178/178` soundness (`0` XFAIL), `6/6` `-O0` vs `-O3` differential soundness, `38/38` DevTools E2E, `52` journal entries, and 3-Compiler Wheeler DDC in under 2 minutes!

---

## [0.39.0] — Protocol Synthesis, Optimizer Differential Soundness & 2m 25s Gate (`J-049`–`J-051`)

### Phase 39 (`J-051`, `b5dd8bb4`) — Swift-Grade Ergonomics, Codegen & 2m 25s Full CI Gate
- **Compiler auto-synthesized `Equatable` & `Hashable` protocols (no `@derive` required):** `struct S: Equatable, Hashable` now automatically synthesizes structural `operator ==` and `fun hash(into:)` whenever no custom implementation is provided (`compiler/emit/value_derive_synth.al`; `@derive(Equatable, Hashable)` remains supported as a compatible alias).
- **Foundational intervals, collections & typed subscripts:** shipped `std/core/range.al` (`Range`, `ClosedRange` with `.empty`, `.isEmpty`, `.count`, `.contains(_:)`, `.overlaps(_:)`, `.clamped(...)`), `BidirectionalCollection` in `std/collections/sequence.al`, and first-class `u8`/`u16` subscript indexing.
- **Inline closures in `SpanOps` & `Span<any Protocol>` heap stride fix:** pass inline capture-list closures directly to `SpanOps` combinators (`std/core/functional.al`), and store/index heterogeneous `any Protocol` existentials cleanly in heap `Span<any Protocol>` containers.
- **Computed properties & `static let` dot-shorthand:** established the O(1) pure computed-property vs. zero-arg method guideline and migrated `compiler/emit/llvm_ir_ty.al` to `pub static let` constants (`.add`, `.i64`, `.pointer`) + computed properties (`op.isCmp`, `ty.isSigned`).
- **Codegen & CI acceleration:** added `inout Span<T>` `noalias` + SSA hoist optimization and Phase 39C `3.0×` faster bootstrap, 3-compiler Wheeler DDC, and `selfhost_verify` (`143.8s → 48.0s`), bringing the **entire 14-step local CI gate down to `2m 25s` (`145s`)** (`203` compiler modules, `715/715` `al_tests`, `178/178` soundness `0` XFAIL, `37/37` DevTools E2E, `51` journal entries).

### Phase 38 (`J-050`, `b36498cc`, `10f2dd60`) — Optimizer Soundness & `8.4×–9×` Compiler Speedups
- **Fixed 2 live `-O3` silent miscompilations:** closed an LLVM `captures(none)` Dead-Store Elimination bug and a `preserve_mostcc` trap-path ABI miscompilation.
- **`-O0` vs `-O3` Differential Soundness Suite (`scripts/test_opt_diff.sh`):** **`6 / 6` PASS** covering PCO waves, `Box`/`ObjectPool`/`Shared` under `--check-leaks`, and 256-iteration SplitMix64 differential fuzzing.
- **Major compiler speedups:** **`8.4×` faster** parallel `build-obj` and **`9×` faster** `al verify`.

### Phase 37 (`J-049`, `bef6f5d5`, `95342197`) — Tier-2 Reflective Macros, `SpanOps` & Multi-Hop `CrossCaps`
- **Tier-2 `Code.repeat(reflect.{fields,cases})`:** compile-time procedural macros can now iterate over a struct's fields or an enum's cases cleanly at expansion time.
- **Functional `Span` combinators (`std/core/functional.al`):** zero-allocation `SpanOps` map/filter/fold combinators.
- **Multi-hop transitive `CrossCaps` & `Wire.funDivFlag` fix:** enforced multi-hop cross-module `effects io.*` propagation across all `467/467` `std/` modules (18 downstream stdlib modules annotated + `Benchmarks/cross_lang/bench.al` `io.stdio`), fixed `Wire.funDivFlag`, and shipped cross-module `any Protocol` (`178/178` soundness PASS, `35/35` DevTools E2E).

---

## [0.37.0] — Frontier Consolidation & Release Readiness (`J-045`–`J-048`)

### Language & Type System
- **Cross-module `effects io.*` capability checking** (`compiler/verify/cross_caps.al`) and transitive per-module `effects io.*` enforcement (`compiler/verify/effect_caps.al`) covering `io.stdio`, `io.fs`, `io.net`, `io.clock`, `io.env`, `io.rng`, `io.process`, `io.window`, `io.gpu`, `io.mmap`.
- **Compile-time `@budget(maxTraps, maxHeapAllocs)` enforcement** catching heap `Span(heap:)`/`Span(capacity:)` allocations and explicit trap sites at check/verify/build time (`fixtures/verify/reject/146..150`).
- **Expanded zero-cost `reflect.*` intrinsics:** `reflect.sizeOf`, `reflect.alignOf`, `reflect.hasField`, `reflect.caseCount`, `reflect.isLinear`, `reflect.isActor`, `reflect.isValueType`, `reflect.policy`, `reflect.effects`, `reflect.layout`, `reflect.typeName`, plus `reflect.fields` / `reflect.cases` iteration.
- **First-class shared closures & `any Protocol` existential dispatch** (`J-048`).
- **Non-class deterministic heap objects:** linear `Box<T>` (`std/core/box.al`) and ABA-safe generational `ObjectPool<T>` / `ObjectHandle` (`std/core/object_pool.al`), verified with `0 unfreed arenas` under `--check-leaks`.
- **Unified surface grammar (`J-044`):** `@derive(Equatable, Hashable, Codable, Observable, CaseIterable, OptionSet)` + `@ignored`, `@propertyWrapper` (`wrappedValue` + `$projectedValue`), unified `macro` with `#name(...)` sigil + `al expand`, `#assert(...)`, raw strings `#"..."#` preserved across `al format -i`, and `Console` → `IO` (static + capability-injected instance API).

### Standard Library, Showcase Apps & Tooling
- **100% `std/` executable `///` doctest coverage** (`441+` verified doctests across `std/`, `al doc --verify`), canonical `release()`/`count()`/`isEmpty()`/`create()` API alignment, and zero concrete `UnsafeRawBuffer` calls remaining in `std/`.
- **Runnable `examples/verigate/` edge-gateway showcase app** (`proven mod`, `18/18` native examples passing) and 5-stop VeriGate interactive book tour (`J-047`).
- **Compiler `proven mod` expansion:** promoted `std/intrinsics/simd.al` and zero-native `compiler/driver/` modules (`al_capi_simd`, `al_capi_simd2`, `al_lint_dir`) to `proven mod` (`0` verify errors across `199` self-hosted files).
- **Release packaging (`scripts/package_release.sh`):** produces self-contained `dist/al-<version>-<os>-<arch>.tar.gz` + `.sha256` archives with clean-room extraction and `al verify` smoke testing.

---

## [0.31.0] — Beyond-bSOTA 7-Field & Blood-Parity Upgrades (`J-041`–`J-043`)

- **Relational Abstract Interpretation (`std/formal/diff_graph.al`, `std/formal/octagon.al`, `compiler/verify/octagon_pass.al`):** Sparse `2V`-node Octagon (`±x ± y <= c`, `73.1 ns/query`, `119×` faster than dense DBM) + `2.74 ns` zero-alloc Farkas witness replay, differentially verified against Z3 `5.3.1` (`41/41` DiffGraph + `16/16` Octagon `QF_LIA` + `2/2` `QF_BV64`), eliminating binary-search and Shar half-step bounds traps (`0` `brk #0x1`).
- **Pre-`dlopen` 2-Stage Merkle Build Seal (`compiler/driver/al_seal.al`):** `~2 ms` warm no-edit builds (`2.5×` faster than Blood v0.0.19) with `al.toml` + output SHA-256 tamper protection and permanent `-export_dynamic` parallel worker export (`7.6×` faster self-host `-O3`).
- **Hardware SIMD & FP16 Intrinsics:** `Bits.clmul64` / `Simd.clmul64` (`pmull`), `Simd16<u8>.tbl` (`vqtbl1q`), `Simd16<u8>.movemask64`, `Math.f16BitsToF32` (`fcvt`), `Simd4<f32>.loadF16` (`fcvtl`), and NEON `Simd4<u32>.sdot`/`.udot` (`J-040`).
  - `std/text/json_simd.al`: `4.28 ms` / 16 MiB escaped JSON (`4.56×` scalar, `3.66×` Blood, `500/500` fuzz parity).
  - `std/ml/` quantized transformer kernels: `24/24` faster than Swift 6.4 (`-O -wmo`), `23/24` faster than bespoke C (`-O3 -mcpu=native`), `iq4_xs_tbl_sdot_matvec` at `13.17 μs` (`6.52×` C).
- **Static Proof/Silicon Profiling, Capabilities & Agent Tooling:** `al profile --prove --static --asm --json`, `al audit --boundaries --binary`, `al context <sym> --budget-tokens N`, `al map --sig`, `al show --callers`, `al guide`, `--self-profile`, `al test --seed N` / `--shrink-witness`, and zero-alloc Conjecture choice-stream `std/testing/pbt_tape.al`.

---

## [0.28.0] — Certified Compilation, 10 GiB Proof Checkers & FFI (`J-034`–`J-039`)

- **Beat-CompCert Certified Compilation (`J-035`):** `al cert-llvm`, `al build --cert-llvm`, `al cert-asm`, and `al build --cert-tpde` (`std/formal/{llvm_tv,llvm_ir_lift,arm64_lift}.al`), locked `--strict` across macOS ARM64 & Linux x86-64 CI.
- **10 GiB Streaming General LRAT + Extended-Resolution RAT Verifier (`std/formal/lrat_stream*.al`):** `3.8–4.5×` faster than official C `lrat-check` on real `PHP(9,8)` proofs and `37.5×` faster (`322.9 MB/s`) on 101.7 MB compaction stress; differentially verified `25/25` against `Kissat 4.0.5`, `drat-trim`, `lrat-check`, `Z3 5.3.1`, and `TLA+ TLC 2.19` (`0` soundness bugs).
- **Executable Docs (`al doc --verify`, `--sync`, `--sync-check`, `J-038`):** verifies `.md`, `.al` `///`, and rendered HTML doctests, gating CI and GitHub Pages deploys.
- **FFI & ABI Maturity (`J-036`–`J-039`):** by-ref `inout Span<T>` reassignment (`0` leaks), `al build --shared` (`.dylib`/`.so`), `@export("C")` + `--check-ffi-preconditions`, `al bindgen --c-header`/`--python`, `--fp-mode=ieee|ftz`, `al audit --boundaries`, `*T` typed pointers with C11 seed parity, `@resultBuilder`, KeyPaths, `@threadLocal`, procedural `macro fun`, and `--target metal-air` (AIR 2.6).

---

## [0.23.0] — Zero-Soundness-Gaps Formal Verifier & Proof-Carrying Optimizations (`J-022`–`J-033`)

- **175 / 175 Adversarial Soundness Suite (`0` XFAIL):** closed all 57 Wave-1 & Wave-2 formal verification soundness gaps (constant-time `secret` taint in guards, macro-hidden `unsafe`, narrow integer wrap, `i64.min / -1`, shift `>= 64`, linear `defer`/throw consumption, overlapping `inout` sub-spans, `no_alloc` in `defer`), plus concrete `verify-witness` counterexamples.
- **18 Proof-Carrying & Theory Optimizations (`W1–W18` locked `--strict`):** Barrett/Galois/Hensel division, constant-time select, monoid/associative folding, compact niche ABI, high-water bounds elimination, and 128-bit ASCII bitset lowering.
- **Dual-Platform Green CI & Stdlib Parity:** 100% green macOS ARM64 + Ubuntu 24.04 Linux x86-64 CI with 3-stage bit-identical self-hosting.

---

## [0.1.0] — `al` Self-Hosting Cutover & Wheeler DDC (`J-001`–`J-021`)

- **Zero-Swift Self-Hosted Compiler (`1.5 MiB` native binary):** `al` lexer, parser, checker, FormalSAT/CDCL/RUP/LRAT/IC3/MLTT/TLA+ formal backbone, direct `libLLVM` C-API + TPDE backends, and deterministic C11 bootstrap seed (`seed/al_seed.c.gz`) verified bit-for-bit across **3-Compiler Wheeler Diverse Double-Compiling (DDC)** (`clang`, `gcc`, `al`).
