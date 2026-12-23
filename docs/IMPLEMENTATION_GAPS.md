# `al` Implementation Gaps & Language Parity Backlog

This document tracks the concrete remaining delta between features described in the long-term `al` design / documentation and what the **100% pure-`al` self-hosted compiler (`build/al`)** enforces or executes today.

Every item below was live-probed against `./build/al` (`301e3660`, Phase 24). Soundness-specific formal verifier history — including **all `57 / 57` closed adversarial soundness gaps (`170 / 170` PASS, `0` XFAILs, `0` completeness XFAILs)** and **4-oracle external differential verification (`19/19` PASS against `Kissat 4.0.5`, `drat-trim`, `lrat-check`, `Z3 5.3.1`)** — is tracked in [`SOUNDNESS_RECORD.md`](SOUNDNESS_RECORD.md).

---

## P0 — Verification, Safety & Daily-Driver Tooling (**5 / 5 CLOSED**)

| # | Area | Status in `./build/al` (`301e3660`) |
|---|---|---|
| 1 | **Implicit safety obligations & concrete counterexamples** (`compiler/verify/spec_safety.al`) | **CLOSED (`568b52f9` / `1cc1b69a` / `301e3660`):** `spec_safety.al` enforces `div/0`, narrow & wide wraparound (`i8`/`u8`/`u16`/`u32`/`u64`/`i64`, `i64.min / -1`, shifts), call-site `requires`, loop `invariant`, `Span` OOB/alias, `local struct` escape, linear `defer`/`throw`, `UnsafeEffectAudit`, `TrustBoundary`, and prints concrete counterexample witnesses (`verify-witness: fun divZero -> counterexample { x = 0, y = 0 }`, `u16MulWrap -> { a = 300, b = 300 }`). *(Note: implicit `a / b` without a `spec` block still requires a `spec` clause to trigger witness search.)* |
| 2 | **Tracked verifier soundness gaps** (`fixtures/verify/xfail_gaps/`) | **CLOSED (`1cc1b69a` / `6b931479`):** All `57 / 57` Wave-1 & Wave-2 adversarial gaps closed (`170/170` PASS, `0` soundness XFAILs, `0` completeness XFAILs). |
| 3 | **`local struct` non-escaping check** (`compiler/verify/ownership_linear.al`) | **CLOSED (`35e82758` / `1cc1b69a`):** `local struct` return escape, non-`local` struct embedding, and `enum` payload escape all rejected (`rc=4`). |
| 4 | **Test assertions & runner flags** (`compiler/driver/`, `std/testing/`) | **CLOSED (`568b52f9` / `fd98ca77` / `1cc1b69a` / `301e3660`):** `expect`, `require`, `expectTrap { ... }`, `al test --filter`, `--timeout`, `--check-leaks`, `--sanitize`, and `--doc` are live. |
| 5 | **Pure-`al` stdlib CLI tools** (`compiler/driver/al_pure_cli.al`) | **CLOSED (`35e82758` / `fd98ca77` / `1cc1b69a`):** `al deadcode`, `al clones`, `al leaks`, `al search`, `al style`, `al pkg <init\|check\|build\|tree\|sbom>`, `al dev`, `al coverage`, `al obligations`, `al doc --check`, and `al audit --strict-ct --export-smt` are all live. |

---

## P1 — Language & Documentation Parity (**4 / 5 CLOSED**)

| # | Feature | Status in `./build/al` (`301e3660`) |
|---|---|---|
| 1 | **Opaque return types (`-> some Protocol`)** | **CLOSED (`1cc1b69a`):** `sh36_opaque_caseiterable_optionset.al` (`3/3` PASS). |
| 2 | **Declarative `macro name(x) = expr` & procedural `macro fun`** | **Declarative `macro` CLOSED (`fd98ca77`, `sh35` `4/4` PASS).** Open: Tier-1 sandboxed procedural `macro fun` expansion. |
| 3 | **`@resultBuilder` lowering** | **CLOSED (`301e3660`):** `buildBlock`, `buildPartialBlock`, `buildEither`, and `buildOptional` live (`sh37_phase24_features.al` `5/5` PASS). |
| 4 | **Error-inspecting `defer { err in ... }`** | **CLOSED (`fd98ca77`):** `sh35_guards_defer_err_macros.al` (`4/4` PASS). |
| 5 | **Runnable ` ```al ` doc tests & `al doc --check`** | **CLOSED (`1cc1b69a` / `301e3660`):** `al doc --check` and `al test --doc` (executing ` ```al ` blocks and type-checking ` ```al no-run `) live (`sh37` `5/5` PASS). |

---

## P2 — Additional Syntax, Synthesis & Cross-Target Flags (**4 / 5 CLOSED**)

| # | Feature | Status in `./build/al` (`301e3660`) |
|---|---|---|
| 1 | **KeyPath literals (`\Type.field`, `\.field`)** | **CLOSED (`301e3660`):** typed read/write KeyPaths (`obj[keyPath: kp]`) + native parser/linter support live (`sh37` `5/5` PASS). |
| 2 | **`threadlocal var`** | **CLOSED (`301e3660`):** per-thread lazy-initialized TLS verified across 4 concurrent `TaskGroup` threads (`sh37` `5/5` PASS). |
| 3 | **`switch` `case` `if`-guards** | **CLOSED (`fd98ca77` / `1cc1b69a`):** scalar & enum payload guards (`case .small(let v) if v >= 10`), `CT-6` audited. |
| 4 | **Additional synthesis annotations** | **CLOSED (`1cc1b69a` / `301e3660`):** `@derive(Equatable, Hashable, Codable, Observable)`, `@CaseIterable`, `@OptionSet`, `@dynamicMemberLookup`, and `@dynamicCallable` are all live (`sh36` + `sh37`). |
| 5 | **Multi-target, build & certification CLI flags** | **Mostly CLOSED (`7eb612bd` / `1cc1b69a`):** `--target arm64\|x86_64\|wasm32`, `--lto=thin`, `--pgo-gen`/`--pgo-use`, `--fast` (TPDE), `--debug`/`-g`, `--min-os`, `--no-proof-cache`, `--all-targets`, `--sanitize`. Open: CLI wiring for `std/compiler/metal_emit.al` (`metal-air`) and Beat-CompCert CLI gates (`C3a` `al cert-llvm`, `C3b` `al build --cert-llvm`, `C4b` `al cert-asm`, `C5` `al build --cert-tpde`). |
