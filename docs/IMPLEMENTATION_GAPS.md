# `al` Implementation Gaps & Language Parity Backlog

This document tracks the concrete remaining delta between features described in the long-term `al` design / documentation and what the **100% pure-`al` self-hosted compiler (`build/al`)** enforces or executes today.

Every item below was live-probed against `./build/al` (`1cc1b69a` / `6b931479`, Phase 23). Soundness-specific formal verifier history — including **all `57 / 57` closed adversarial soundness gaps (`170 / 170` PASS, `0` XFAILs, `0` completeness XFAILs)** — is tracked in [`SOUNDNESS_RECORD.md`](SOUNDNESS_RECORD.md).

---

## P0 — Verification, Safety & Daily-Driver Tooling (**CLOSED except 1 diagnostic polish item**)

| # | Area | Current Behavior in `./build/al` (`1cc1b69a` / `6b931479`) | Remaining Work |
|---|---|---|---|
| 1 | **Implicit safety obligations & concrete counterexamples** (`compiler/verify/spec_safety.al`) | **SHIPPED (`568b52f9` / `fd98ca77` / `1cc1b69a`):** `spec_safety.al` enforces implicit `div/0`, narrow & wide integer wraparound (`i8`/`u8`/`u16`/`u32`/`u64`/`i64`, `i64.min / -1`, shifts `>= width`), unverified callee returns, loops `>16`, call-site `requires` (including `T4c`/`T2a`), loop `invariant`, static & dynamic `Span` OOB / inverted slices / sub-span aliasing, `local struct` enum escape, linear `defer`/`throw` safety, `UnsafeEffectAudit`, and cross-module `proven mod` `TrustBoundary`. | Print concrete satisfying counterexample witness values (`b = 0`) alongside failure location. |
| 2 | **Tracked verifier soundness gaps** (`fixtures/verify/xfail_gaps/`) | **ALL `57 / 57` SOUNDNESS GAPS CLOSED (`1cc1b69a` / `6b931479`):** `170 / 170` active adversarial suite PASS (`145` reject fixtures + `11` positive contrasts + `14` toolchain/CT/RUP/trust claims), **`0` soundness XFAILs**, **`0` completeness XFAILs**. | Completed (`0` open gaps). |
| 3 | **`local struct` non-escaping check** (`compiler/verify/ownership_linear.al`) | **SHIPPED (`35e82758` / `1cc1b69a`):** `local struct` return escape, embedding in non-`local` structs, and embedding in `enum` payloads are all rejected (`rc=4`). | Completed. |
| 4 | **Test assertions & runner flags** (`compiler/driver/`, `std/testing/`) | **SHIPPED (`568b52f9` / `fd98ca77` / `1cc1b69a`):** `expect(...)`, `require(...)`, `expectTrap { ... }`, `al test --filter <pat>`, `--timeout <ms>`, `--check-leaks`, and `--sanitize` are live. | Completed. |
| 5 | **Wire pure-`al` stdlib tools into `al_pure_cli.al`** | **SHIPPED (`35e82758` / `fd98ca77` / `1cc1b69a`):** `al deadcode`, `al clones`, `al leaks`, `al search [--query <pat>]`, `al style`, `al pkg <init\|check\|build\|tree\|sbom>`, `al dev`, `al coverage`, `al obligations`, `al doc --check`, and `al audit --strict-ct --export-smt` are all live in `./build/al`. | Completed. |

---

## P1 — Remaining Language & Documentation Parity

| # | Feature | Current Behavior in `./build/al` (`1cc1b69a`) | Target Behavior |
|---|---|---|---|
| 1 | **Opaque return types (`-> some Protocol`)** | **SHIPPED (`1cc1b69a`, `sh36_opaque_caseiterable_optionset.al` `3/3` PASS):** resolves concrete underlying return type statically and dispatches protocol methods cleanly. | Completed. |
| 2 | **Declarative `macro name(x) = expr` & procedural `macro fun`** | **Declarative `macro name(p...) = expr` SHIPPED (`fd98ca77`, `sh35_guards_defer_err_macros.al` `4/4` PASS).** Procedural `macro fun` remains unwired. | Wire Tier-1 sandboxed procedural `macro fun` expansion. |
| 3 | **`@resultBuilder` lowering** | Parses (`rc=0`), fails at runtime (`0/1` test). | Lower multi-statement builder bodies into `buildBlock` / `buildOptional` / `buildEither` calls. |
| 4 | **Error-inspecting `defer { err in ... }`** | **SHIPPED (`fd98ca77`, `sh35_guards_defer_err_macros.al` `4/4` PASS):** runs on error exit with the exact thrown error value. | Completed. |
| 5 | **Runnable ` ```al ` doc tests & `al doc --check`** | **`al doc --check` SHIPPED (`1cc1b69a`, DevTools E2E `#21` PASS).** Running ` ```al ` fenced doc blocks automatically during `al test` remains open. | Execute ` ```al ` blocks (and type-check ` ```al no-run `) in `al test`. |

---

## P2 — Additional Syntax, Synthesis & Cross-Target Flags

| # | Feature | Current Behavior in `./build/al` (`1cc1b69a`) | Target Behavior |
|---|---|---|---|
| 1 | **KeyPath literals (`\Type.field`, `\.field`)** | Fails to parse (`rc=3`). | Parse and lower typed read/write KeyPaths. |
| 2 | **`threadlocal var`** | Fails to parse (`rc=3`). | Emit LLVM `thread_local` global storage. |
| 3 | **`switch` `case` `if`-guards** | **SHIPPED (`fd98ca77`, `sh35_guards_defer_err_macros.al` `4/4` PASS):** works on scalars and associated-value enum payloads (`case .small(let v) if v >= 10`), audited for `CT-6` secret safety (`1cc1b69a`). | Completed. |
| 4 | **Additional synthesis annotations** | **`@derive(Equatable, Hashable, Codable, Observable)`, `@CaseIterable`, and `@OptionSet` SHIPPED (`1cc1b69a`, `sh36_opaque_caseiterable_optionset.al` `3/3` PASS).** `@dynamicMemberLookup` and `@dynamicCallable` remain parsed as no-ops. | Lower `@dynamicMemberLookup` and `@dynamicCallable`. |
| 5 | **Multi-target & build CLI flags** | **`--target arm64\|x86_64\|wasm32`, `--lto=thin`, `--pgo-gen`/`--pgo-use`, `--fast` (TPDE), `--debug`/`-g`, `--min-os`, `--no-proof-cache`, `--all-targets`, and `--sanitize` SHIPPED (`7eb612bd` / `1cc1b69a`).** CLI dispatch to `std/compiler/metal_emit.al` (`metal-air`) remains library-only. | Wire `std/compiler/metal_emit.al` CLI target dispatch if desired. |
