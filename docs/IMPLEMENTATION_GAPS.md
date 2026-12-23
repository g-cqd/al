# `al` Implementation Gaps & Language Parity Ledger

This document tracks parity between features described in the `al` design / documentation and what the **100% pure-`al` self-hosted compiler (`build/al`)** enforces or executes today.

Every item in the original 15-item core backlog (**`5/5` P0, `5/5` P1, `5/5` P2**) is **100% CLOSED** through Phase 35 (`196e79be`, J-047), alongside **all `59 / 59` closed adversarial soundness gaps (`175 / 175` PASS, `0` XFAILs — incl. `#149` `@budget Span(capacity:)` & `#150` `reflect.isLinear`)**, **`441 / 441` (`100.0%`) verified `std/` doctests**, **`459 / 463` (`99.1%`) `proven mod` in `std/`**, **`0` legacy `u64ToPointer` calls in `compiler/`**, **`50` `#assert(reflect.*)` & `19` `@budget(0, 0)` contracts dogfooded in `std/`**, **`705 / 705` `al_tests`**, **`33 / 33` DevTools E2E**, **`47` journal entries**, **5-stop decomposed VeriGate Guided Tour (`02..02e`)**, **all `18 / 18` SOTA/PCO & Theory waves (`--strict`)**, **all `4 / 4` Beat-CompCert CLI gates (`--strict`)**, **all `6 / 6` Phase 30 Blood-parity gates (`--strict`)**, **all `7 / 7` Phase 31 Beyond-bSOTA gates (`--strict`)**, and **5-oracle external differential verification (`25/25` PASS + `59/59` Z3 `DiffGraph`/`Octagon`)**. Newly audited next-frontier items for Phase 36 are tracked honestly in Section 4 below. Soundness history is maintained in [`SOUNDNESS_RECORD.md`](SOUNDNESS_RECORD.md).

---

## 1. Original P0 — Verification, Safety & Daily-Driver Tooling (**5 / 5 CLOSED**)

| # | Area | Status in `./build/al` |
|---|---|---|
| 1 | **Implicit safety obligations & concrete counterexamples** (`compiler/verify/spec_safety.al`) | **CLOSED (`568b52f9` / `1cc1b69a` / `301e3660` / `4685a84e`):** `spec_safety.al` + `effect_caps.al` enforce `div/0`, narrow & wide wraparound (`i8`/`u8`/`u16`/`u32`/`u64`/`i64`, `i64.min / -1`, shifts), call-site `requires`, loop `invariant`, `Span` OOB/alias, `local struct` escape, linear `defer`/`throw`, `UnsafeEffectAudit`, `TrustBoundary`, transitive `effects io.*`, compile-time `@budget(maxTraps, maxHeapAllocs)`, and concrete counterexample witnesses (`verify-witness`). |
| 2 | **Tracked verifier soundness gaps** (`fixtures/verify/xfail_gaps/`) | **CLOSED (`1cc1b69a` / `cf3d2f48` / `2276c023`):** All `59 / 59` Wave-1, Wave-2 & Phase 34–35 adversarial gaps closed (`175/175` PASS, `0` soundness XFAILs, `0` completeness XFAILs). |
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
| 5 | **Runnable ` ```al ` doc tests & `al doc --check/--sync/--verify`** | **CLOSED (`1cc1b69a` / `301e3660` / `204d0590` / `196e79be`):** `al doc --check`, `al doc --sync`, `al doc --sync-check`, `al doc --verify`, and `al test --doc` are live across the 5-stop VeriGate Guided Tour (`02..02e`), `docs-site/content/`, `README.md`, `docs/STYLE_GUIDE.md`, and **`441 / 441` (`100.0%`) verified `std/` doctests**. |

---

## 3. Original P2 — Additional Syntax, Synthesis & Cross-Target Flags (**5 / 5 CLOSED**)

| # | Feature | Status in `./build/al` |
|---|---|---|
| 1 | **KeyPath literals (`\Type.field`, `\.field`)** | **CLOSED (`301e3660`):** typed read/write KeyPaths (`obj[keyPath: kp]`) + native parser/linter support live (`sh37` `5/5` PASS). |
| 2 | **`@threadLocal var`** | **CLOSED (`301e3660` / `106bdc0e`):** per-thread lazy-initialized TLS (`@threadLocal var`) verified across concurrent `TaskGroup` threads (`sh37` + `sh44`). |
| 3 | **`switch` `case` `if`-guards** | **CLOSED (`fd98ca77` / `1cc1b69a`):** scalar & enum payload guards (`case .small(let v) if v >= 10`), `CT-6` audited. |
| 4 | **Unified synthesis & reflection** | **CLOSED (`1cc1b69a` / `301e3660` / `106bdc0e`):** fail-closed `lowerCamelCase` attribute registry — `@derive(Equatable, Hashable, Codable, Observable, CaseIterable, OptionSet)`, `@ignored`, real `@propertyWrapper` (`wrappedValue` + `$projectedValue`), `@dynamicMemberLookup`, `@dynamicCallable`, `#assert(reflect.*)`, and unified `effects io.*` (`sh36` + `sh37` + `sh44`). |
| 5 | **Multi-target, build & Beat-CompCert certification CLI flags** | **CLOSED (`7eb612bd` / `1cc1b69a` / `e916804c` / `d623de88`):** `--target arm64\|x86_64\|wasm32\|metal-air`, `--shared`, `--lto=thin`, `--whole-program`, `--pgo-gen`/`--pgo-use`, `--fast` (TPDE), `--fp-mode=ieee\|ftz`, `--check-ffi-preconditions`, `--debug`/`-g`, `--min-os`, `--no-proof-cache`, `--all-targets`, `--sanitize`, and all 4 Beat-CompCert CLI gates (`al cert-llvm`, `al build --cert-llvm`, `al cert-asm`, `al build --cert-tpde`). |

---

## 4. Phase 34–36 Next-Frontier Gaps (Post-Phase-35 Honest Audit, `196e79be`)

With all 15 original backlog items closed, our post-Phase-33 compiler & ergonomics audit identified 7 concrete next-frontier items (**`2/7` CLOSED in Phase 34A–35**, **`5` active for Phase 36**):

| # | Area | Status (`196e79be`, Phase 35) | Target Behavior (Phase 36) |
|---|---|---|---|
| 1 | **`al format` raw string `#"..."#` handling** | **CLOSED (`839659ed`, J-046):** `compiler/lint/format_helpers.al` preserves raw strings `#"..."#` verbatim (`sh46_phase34_fmt_reflect_objects.al`). | Completed. |
| 2 | **Heap indirection & arenas without `class` (`Box<T>` / `ObjectPool<T>`)** | **CLOSED (`839659ed` / `196e79be`, J-046–J-047):** `proven mod` `std/core/box.al` (`Box<T>`) and `std/core/object_pool.al` (generational `ObjectPool<T>` & ABA-safe `ObjectHandle`) shipped, `@budget` catches `Span(capacity:)` (`reject/149`), `reflect.{sizeOf,alignOf,hasField,caseCount,isLinear,isActor,isValueType}` shipped (`reject/150`), and `50` `#assert(reflect.*)` + `19` `@budget(0, 0)` contracts are dogfooded in `std/` (`459/463` = `99.1%` `proven mod`, `0` `u64ToPointer` in `compiler/`). | Completed. |
| 3 | **Value-position `switch` and `do { ... } catch` expressions** | Supported in `let x: T = do { ... } catch { ... }` and final return expressions; arbitrary nested sub-expression positions (`foo(switch y { ... })`) are restricted. | Allow `switch` and `do`/`catch` uniformly in arbitrary expression positions. |
| 4 | **Capturing closures** | Non-capturing closures and `TaskGroup` worker closures work cleanly; general escaping/capturing closures across arbitrary scopes are not yet lowered. | Lower typed non-escaping & explicit capture-list closures (`{ [x] in ... }`) with ownership checking. |
| 5 | **Dynamic protocol existentials (`any Protocol`)** | Static generics and opaque returns (`-> some Protocol`) monomorphize with zero overhead; heterogeneous dynamic dispatch (`Span<any Protocol>`) is not yet wired. | Add explicit `any Protocol` existential witness containers when heterogeneous collections are needed. |
| 6 | **Cross-module `reflect.*` & `reflect.fields(T)` iteration** | `#assert(reflect.{policy, effects, layout, typeName})` works within the defining module; cross-module reflection queries and compile-time field iteration (`reflect.fields(T)`) are open. | Resolve imported module symbols in `comptime_reflect.al` and expose compile-time field metadata iteration. |
| 7 | **Cross-module transitive `effects io.*` propagation** | Transitive `effects io.*` checking (`effect_caps.al`, Phase 33) enforces intra-module call chains; cross-module transitive propagation across imported stdlib/user modules is next. | Propagate callee `effects io.*` summaries across module boundaries during `--auto` multi-file `al check`/`al verify`. |
