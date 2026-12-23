# `al` Implementation Gaps & Language Parity Ledger (**22 / 22 CLOSED**)

This document tracks parity between features described in the `al` design / documentation and what the **100% pure-`al` self-hosted compiler (`build/al`)** enforces or executes today.

Every item in the original 15-item core backlog (**`5/5` P0, `5/5` P1, `5/5` P2**) AND every item in the 7-item Phase 34–36 next-frontier audit (**`7/7` CLOSED**) is now **100% SHIPPED & LIVE-VERIFIED** through Phase 43 (`43149273`, J-055), alongside **all `64 / 64` closed adversarial soundness gaps (`180 / 180` PASS, `0` XFAILs — incl. `SendableCheck` concurrency verification)**, **`442 / 442` (`100.0%`) verified `std/` doctests**, **`203` self-hosted compiler modules**, **`719 / 719` `al_tests`**, **`41 / 41` DevTools E2E**, **`793 / 793` files `0` lint (incl. rule `128` `redundant_protocol_derive`)**, **`18 / 18` runnable examples (incl. `examples/verigate/`)**, **`55` journal entries**, **5-stop decomposed VeriGate Guided Tour (`02..02e`)**, **all `18 / 18` SOTA/PCO & Theory waves (`--strict`)**, **all `4 / 4` Beat-CompCert CLI gates (`--strict`)**, **all `6 / 6` Phase 30 Blood-parity gates (`--strict`)**, **all `7 / 7` Phase 31 Beyond-bSOTA gates (`--strict`)**, **`6 / 6` `-O0` vs `-O3` optimizer differential soundness**, and **5-oracle external differential verification (`25/25` PASS + `59/59` Z3 `DiffGraph`/`Octagon`)**. Soundness history is maintained in [`SOUNDNESS_RECORD.md`](SOUNDNESS_RECORD.md).

---

## 1. Original P0 — Verification, Safety & Daily-Driver Tooling (**5 / 5 CLOSED**)

| # | Area | Status in `./build/al` |
|---|---|---|
| 1 | **Implicit safety obligations & concrete counterexamples** (`compiler/verify/spec_safety.al`) | **CLOSED (`568b52f9` / `1cc1b69a` / `301e3660` / `4685a84e`):** `spec_safety.al` + `effect_caps.al` enforce `div/0`, narrow & wide wraparound (`i8`/`u8`/`u16`/`u32`/`u64`/`i64`, `i64.min / -1`, shifts), call-site `requires`, loop `invariant`, `Span` OOB/alias, `local struct` escape, linear `defer`/`throw`, `UnsafeEffectAudit`, `TrustBoundary`, transitive `effects io.*`, compile-time `@budget(maxTraps, maxHeapAllocs)`, and concrete counterexample witnesses (`verify-witness`). |
| 2 | **Tracked verifier soundness gaps** (`fixtures/verify/xfail_gaps/`) | **CLOSED (`1cc1b69a` / `43149273`):** All `64 / 64` adversarial gaps closed (`180/180` PASS, `0` soundness XFAILs, `0` completeness XFAILs). |
| 3 | **`local struct` non-escaping check** (`compiler/verify/ownership_linear.al`) | **CLOSED (`35e82758` / `1cc1b69a`):** `local struct` return escape, non-`local` struct embedding, and `enum` payload escape all rejected (`rc=4`). |
| 4 | **Test assertions & runner flags** (`compiler/driver/`, `std/testing/`) | **CLOSED (`568b52f9` / `fd98ca77` / `1cc1b69a` / `301e3660` / `8de5b6c8`):** `expect`, `require`, `expectTrap { ... }`, `al test --filter`, `--timeout`, `--check-leaks`, `--sanitize`, `--doc`, `--seed`, and `--shrink-witness` are live. |
| 5 | **Pure-`al` stdlib CLI tools** (`compiler/driver/al_pure_cli.al`) | **CLOSED (`35e82758` / `e916804c` / `8de5b6c8` / `ff134c44`):** `al deadcode`, `al clones`, `al leaks`, `al search`, `al style`, `al pkg`, `al dev`, `al coverage`, `al obligations`, `al doc --check/--sync/--sync-check/--verify`, `al audit --strict-ct --export-smt --boundaries --binary --caps`, `al cert-llvm`, `al cert-asm`, `al profile --prove/--static/--asm`, `al map`, `al show`, `al context`, `al guide`, `al bindgen`, and `al expand` are all live. |

---

## 2. Original P1 — Language & Documentation Parity (**5 / 5 CLOSED**)

| # | Feature | Status in `./build/al` |
|---|---|---|
| 1 | **Opaque return types (`-> some Protocol`)** | **CLOSED (`1cc1b69a`):** `sh36_opaque_caseiterable_optionset.al` (`3/3` PASS). |
| 2 | **Declarative & procedural macros (`#name(...)`)** | **CLOSED (`fd98ca77` / `e916804c` / `106bdc0e`):** unified `macro sq(x) = expr` and `macro makeScaleFn(name, k) -> Code { ... }` invoked via `#name(...)`, plus full `al expand` (`sh44_phase32_unified_surface.al`). |
| 3 | **`@resultBuilder` lowering** | **CLOSED (`301e3660`):** `buildBlock`, `buildPartialBlock`, `buildEither`, and `buildOptional` live (`sh37_phase24_features.al` `5/5` PASS). |
| 4 | **Error-inspecting `defer { err in ... }`** | **CLOSED (`fd98ca77`):** `sh35_guards_defer_err_macros.al` (`4/4` PASS). |
| 5 | **Runnable ` ```al ` doc tests & `al doc --check/--sync/--verify`** | **CLOSED (`1cc1b69a` / `301e3660` / `204d0590` / `d86cfd8c`):** `al doc --check`, `al doc --sync`, `al doc --sync-check`, `al doc --verify`, and `al test --doc` are live across the 5-stop VeriGate Guided Tour (`02..02e`), `docs-site/content/`, `README.md`, `docs/STYLE_GUIDE.md`, and **`442 / 442` (`100.0%`) verified `std/` doctests**. |

---

## 3. Original P2 — Additional Syntax, Synthesis & Cross-Target Flags (**5 / 5 CLOSED**)

| # | Feature | Status in `./build/al` |
|---|---|---|
| 1 | **KeyPath literals (`\Type.field`, `\.field`)** | **CLOSED (`301e3660`):** typed read/write KeyPaths (`obj[keyPath: kp]`) + native parser/linter support live (`sh37` `5/5` PASS). |
| 2 | **`@threadLocal var`** | **CLOSED (`301e3660` / `106bdc0e`):** per-thread lazy-initialized TLS (`@threadLocal var`) verified across concurrent `TaskGroup` threads (`sh37` + `sh44`). |
| 3 | **`switch` `case` `if`-guards** | **CLOSED (`fd98ca77` / `1cc1b69a`):** scalar & enum payload guards (`case .small(let v) if v >= 10`), `CT-6` audited. |
| 4 | **Unified synthesis, 4-tier protocol governance & reflection** | **CLOSED (`106bdc0e` / `4fbf4218` / `43149273`):** Tier-0 opportunistic inference (`Equatable`/`Hashable`/`Identifiable`/`Sendable` + `~Sendable` + `SendableCheck`), Tier-1 protocol synthesis (`CaseIterable`/`RawRepresentable`/`OptionSet`), fail-closed macro-only **`@derive(Codable, Observable)`** (`SynthCore.validateAttributes` + `al lint` rule `128`), `@ignored`, real `@propertyWrapper` (`wrappedValue` + `$projectedValue`), `@dynamicMemberLookup`, `@dynamicCallable`, `#assert(reflect.*)`, and unified `effects io.*`. |
| 5 | **Multi-target, build & Beat-CompCert certification CLI flags** | **CLOSED (`7eb612bd` / `1cc1b69a` / `e916804c` / `d623de88`):** `--target arm64\|x86_64\|wasm32\|metal-air`, `--shared`, `--lto=thin`, `--whole-program`, `--pgo-gen`/`--pgo-use`, `--fast` (TPDE), `--fp-mode=ieee\|ftz`, `--check-ffi-preconditions`, `--debug`/`-g`, `--min-os`, `--no-proof-cache`, `--all-targets`, `--sanitize`, and all 4 Beat-CompCert CLI gates (`al cert-llvm`, `al build --cert-llvm`, `al cert-asm`, `al build --cert-tpde`). |

---

## 4. Phase 34–36 Next-Frontier Ledger (**7 / 7 CLOSED**, `d86cfd8c`, `J-048`)

All 7 next-frontier items identified in our post-Phase-33 audit are now **100% CLOSED & LIVE-VERIFIED** (`sh46` + `sh47_phase36_cross_caps_reflect_closures_any.al`, `177/177` soundness PASS, `34/34` DevTools E2E, `710/710` `al_tests`, `18/18` runnable examples incl. `examples/verigate/`):

| # | Area | Status (`d86cfd8c`, Phase 36 / `J-048`) |
|---|---|---|
| 1 | **`al format` raw string `#"..."#` handling** | **CLOSED (`839659ed`, J-046):** `compiler/lint/format_helpers.al` preserves raw strings `#"..."#` verbatim (`sh46`). |
| 2 | **Heap indirection, arenas & sharing without `class` (`Box<T>` / `ObjectPool<T>` / `Shared<T>`)** | **CLOSED (`839659ed` / `d86cfd8c`, J-046–J-048):** `proven mod` `std/core/box.al` (`Box<T>`), `std/core/object_pool.al` (`ObjectPool<T>` + `ObjectHandle`), and Tier-5 `std/core/shared.al` (`Shared<T>`, `0` leaks) shipped; `@budget` catches `Span(capacity:)` (`reject/149`), and `50` `#assert(reflect.*)` + `19` `@budget(0, 0)` are dogfooded in `std/`. |
| 3 | **Value-position `switch` and `do { ... } catch` sub-expressions** | **CLOSED (`d86cfd8c`, J-048):** `compiler/emit/expr_sugar_synth.al` lowers `switch` and `do { try ... } catch` uniformly inside arbitrary call/expression sub-positions (`sh47`). |
| 4 | **Explicit capture-list closures (`{ [a, b] (_ x: T) -> R in ... }`)** | **CLOSED (`d86cfd8c`, J-048):** `compiler/emit/expr_sugar_synth.al` lowers explicit capture-list closures with typed parameters & return types (`sh47`). |
| 5 | **Dynamic protocol existentials (`any Protocol`)** | **CLOSED (`d86cfd8c`, J-048):** `compiler/emit/existential_synth.al` synthesizes explicit zero-vtable `any Protocol` existential containers with runtime type switching (`sh47`). |
| 6 | **Cross-module `reflect.*` & field/case introspection** | **CLOSED (`d86cfd8c`, J-048):** `compiler/verify/reflect_types.al` + `comptime_reflect.al` support cross-module `#assert(reflect.*)` on imported `std/` & workspace types plus `reflect.fieldCount(T)`, `reflect.fieldName(T, idx)`, and `reflect.caseName(E, idx)` (`reject/152`, `sh47`). |
| 7 | **Cross-module transitive `effects io.*` propagation** | **CLOSED (`d86cfd8c`, J-048):** `compiler/verify/cross_caps.al` propagates transitive `effects io.*` obligations across module boundaries with all 13 `std/` OS modules annotated (`reject/151`, `sh47`). |
