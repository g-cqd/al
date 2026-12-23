# `al` Implementation Gaps & Language Parity Ledger (**15 / 15 CLOSED**)

This document tracks parity between features described in the `al` design / documentation and what the **100% pure-`al` self-hosted compiler (`build/al`)** enforces or executes today.

Every item below was live-probed against `./build/al` (**`e916804c`, Phase 25**): **ALL `5/5` P0, `5/5` P1, and `5/5` P2 items are now 100% CLOSED**, alongside **all `57 / 57` closed adversarial soundness gaps (`170 / 170` PASS, `0` XFAILs)**, **all `18 / 18` SOTA/PCO & Theory waves (`--strict`)**, **all `4 / 4` Beat-CompCert CLI gates (`--strict`)**, and **5-oracle external differential verification (`25/25` PASS against `Kissat 4.0.5`, `drat-trim`, `lrat-check`, `Z3 5.3.1`, and `TLA+ TLC 2.19`)**. Soundness history is maintained in [`SOUNDNESS_RECORD.md`](SOUNDNESS_RECORD.md).

---

## P0 — Verification, Safety & Daily-Driver Tooling (**5 / 5 CLOSED**)

| # | Area | Status in `./build/al` (`e916804c`) |
|---|---|---|
| 1 | **Implicit safety obligations & concrete counterexamples** (`compiler/verify/spec_safety.al`) | **CLOSED (`568b52f9` / `1cc1b69a` / `301e3660`):** `spec_safety.al` enforces `div/0`, narrow & wide wraparound (`i8`/`u8`/`u16`/`u32`/`u64`/`i64`, `i64.min / -1`, shifts), call-site `requires`, loop `invariant`, `Span` OOB/alias, `local struct` escape, linear `defer`/`throw`, `UnsafeEffectAudit`, `TrustBoundary`, and prints concrete counterexample witnesses (`verify-witness: fun divZero -> counterexample { x = 0, y = 0 }`, `u16MulWrap -> { a = 300, b = 300 }`). |
| 2 | **Tracked verifier soundness gaps** (`fixtures/verify/xfail_gaps/`) | **CLOSED (`1cc1b69a` / `6b931479`):** All `57 / 57` Wave-1 & Wave-2 adversarial gaps closed (`170/170` PASS, `0` soundness XFAILs, `0` completeness XFAILs). |
| 3 | **`local struct` non-escaping check** (`compiler/verify/ownership_linear.al`) | **CLOSED (`35e82758` / `1cc1b69a`):** `local struct` return escape, non-`local` struct embedding, and `enum` payload escape all rejected (`rc=4`). |
| 4 | **Test assertions & runner flags** (`compiler/driver/`, `std/testing/`) | **CLOSED (`568b52f9` / `fd98ca77` / `1cc1b69a` / `301e3660`):** `expect`, `require`, `expectTrap { ... }`, `al test --filter`, `--timeout`, `--check-leaks`, `--sanitize`, and `--doc` are live. |
| 5 | **Pure-`al` stdlib CLI tools** (`compiler/driver/al_pure_cli.al`) | **CLOSED (`35e82758` / `fd98ca77` / `1cc1b69a` / `e916804c`):** `al deadcode`, `al clones`, `al leaks`, `al search`, `al style`, `al pkg <init\|check\|build\|tree\|sbom>`, `al dev`, `al coverage`, `al obligations`, `al doc --check`, `al audit --strict-ct --export-smt`, `al cert-llvm`, and `al cert-asm` are all live. |

---

## P1 — Language & Documentation Parity (**5 / 5 CLOSED**)

| # | Feature | Status in `./build/al` (`e916804c`) |
|---|---|---|
| 1 | **Opaque return types (`-> some Protocol`)** | **CLOSED (`1cc1b69a`):** `sh36_opaque_caseiterable_optionset.al` (`3/3` PASS). |
| 2 | **Declarative & procedural macros (`#name(...)`)** | **CLOSED (`fd98ca77` / `e916804c` / `106bdc0e`):** unified `macro sq(x) = expr` and `macro makeScaleFn(name, k) -> Code { ... }` invoked via `#name(...)`, plus full `al expand` (`sh44_phase32_unified_surface.al`). |
| 3 | **`@resultBuilder` lowering** | **CLOSED (`301e3660`):** `buildBlock`, `buildPartialBlock`, `buildEither`, and `buildOptional` live (`sh37_phase24_features.al` `5/5` PASS). |
| 4 | **Error-inspecting `defer { err in ... }`** | **CLOSED (`fd98ca77`):** `sh35_guards_defer_err_macros.al` (`4/4` PASS). |
| 5 | **Runnable ` ```al ` doc tests & `al doc --check`** | **CLOSED (`1cc1b69a` / `301e3660`):** `al doc --check` and `al test --doc` (executing ` ```al ` blocks and type-checking ` ```al no-run `) live (`sh37` `5/5` PASS). |

---

## P2 — Additional Syntax, Synthesis & Cross-Target Flags (**5 / 5 CLOSED**)

| # | Feature | Status in `./build/al` (`e916804c`) |
|---|---|---|
| 1 | **KeyPath literals (`\Type.field`, `\.field`)** | **CLOSED (`301e3660`):** typed read/write KeyPaths (`obj[keyPath: kp]`) + native parser/linter support live (`sh37` `5/5` PASS). |
| 2 | **`@threadLocal var`** | **CLOSED (`301e3660` / `106bdc0e`):** per-thread lazy-initialized TLS (`@threadLocal var`) verified across concurrent `TaskGroup` threads (`sh37` + `sh44`). |
| 3 | **`switch` `case` `if`-guards** | **CLOSED (`fd98ca77` / `1cc1b69a`):** scalar & enum payload guards (`case .small(let v) if v >= 10`), `CT-6` audited. |
| 4 | **Unified synthesis & reflection** | **CLOSED (`1cc1b69a` / `301e3660` / `106bdc0e`):** fail-closed `lowerCamelCase` attribute registry — `@derive(Equatable, Hashable, Codable, Observable, CaseIterable, OptionSet)`, `@ignored`, real `@propertyWrapper` (`wrappedValue` + `$projectedValue`), `@dynamicMemberLookup`, `@dynamicCallable`, `#assert(reflect.*)`, and unified `effects io.*` (`sh36` + `sh37` + `sh44`). |
| 5 | **Multi-target, build & Beat-CompCert certification CLI flags** | **CLOSED (`7eb612bd` / `1cc1b69a` / `e916804c`):** `--target arm64\|x86_64\|wasm32\|metal-air` (`air64`, Metal AIR 2.6 IR), `--lto=thin`, `--pgo-gen`/`--pgo-use`, `--fast` (TPDE), `--debug`/`-g`, `--min-os`, `--no-proof-cache`, `--all-targets`, `--sanitize`, and all 4 Beat-CompCert CLI gates (`al cert-llvm`, `al build --cert-llvm`, `al cert-asm`, `al build --cert-tpde` — `scripts/test_cert_compcert.sh --strict` `5/5` mandatory + `4/4` CLI `GREEN-DONE`) are live. |
