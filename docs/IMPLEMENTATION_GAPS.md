# `al` Implementation Gaps & Language Parity Backlog

This document tracks the concrete delta between features described in the long-term `al` design / documentation and what the **100% pure-`al` self-hosted compiler (`build/al`)** enforces or executes today.

Every item below was live-probed against `./build/al` (`fd98ca77`). Soundness-specific formal verifier regressions and all **37/37 closed soundness gaps** are tracked in [`SOUNDNESS_RECORD.md`](SOUNDNESS_RECORD.md).

---

## P0 — Verification, Safety & Daily-Driver Tooling (**CLOSED except 2 minor polish items**)

| # | Area | Current Behavior in `./build/al` (`fd98ca77`) | Remaining Work |
|---|---|---|---|
| 1 | **Implicit safety obligations & concrete counterexamples** (`compiler/verify/spec_safety.al`) | **SHIPPED (`568b52f9` / `fd98ca77`):** `spec_safety.al` enforces implicit `div/0`, modular wraparound (`u8`/`u64`/`i64`/`abs(i64.min)`), unverified callee returns, loops `>16`, call-site `requires`, loop `invariant`, static `Span` OOB, constant-pool axiom refutation, `UnsafeEffectAudit`, and cross-module `proven mod` `TrustBoundary`. | Print concrete satisfying counterexample witness assignments (`b = 0`) alongside failure location. |
| 2 | **Tracked verifier soundness gaps** (`fixtures/verify/xfail_gaps/`) | **Wave 1 (`37/37`) CLOSED (`fd98ca77`); Wave 2 deep red-team (`ae9f25d4`) uncovered `20` new gaps (`#38..#57`, `150/150` active tests PASS, `0` completeness XFAILs):** includes **2 P0 silent runtime miscompilations** (`#38` `T4c` `10 % 6 → 0 ≠ 4` & `#39` `T2a` `25 % 10 → 15 ≠ 5` on violated `requires`), `#40` secret in `switch` `if`-guard, `#41` macro hiding `unsafe`, narrow-width wrap (`i8`/`u16`/`u32`), `i64.min / -1`, shift `>= 64`, dynamic OOB / inverted slice, overlapping `inout` sub-spans, linear `defer` double-consume / `throw` leak, `local struct` in `enum`, `no_alloc` heap in `defer`, and `const` div-by-zero. | Fix P0 `T4c`/`T2a` caller `requires` guards first, then discharge `#40..#57`. |
| 3 | **`local struct` non-escaping check** (`compiler/verify/ownership_linear.al`) | **SHIPPED (`35e82758`):** `local struct` return escape and storing `local struct` fields inside non-`local` structs are both rejected (`rc=4`). | Completed. |
| 4 | **Test assertions & runner flags** (`compiler/driver/`, `std/testing/`) | **Mostly SHIPPED (`568b52f9` / `fd98ca77`):** `expect(...)`, `require(...)`, `expectTrap { ... }`, `al test --filter <pat>`, `--timeout <ms>`, and `--check-leaks` are live. | Wire `--sanitize=thread` (TSan) for dynamic concurrency checks. |
| 5 | **Wire pure-`al` stdlib tools into `al_pure_cli.al`** | **SHIPPED (`35e82758` / `fd98ca77`):** `al deadcode`, `al clones`, `al leaks`, `al search [--query <pat>]`, `al style`, `al pkg <init\|check\|build\|tree\|sbom>`, `al dev`, `al coverage`, `al obligations`, and `al audit --strict-ct --export-smt` are all live in `./build/al`. | Completed. |

---

## P1 — Remaining Language & Documentation Parity

| # | Feature | Current Behavior in `./build/al` (`fd98ca77`) | Target Behavior |
|---|---|---|---|
| 1 | **Opaque return types (`-> some Protocol`)** | Parses and passes `al check` (`rc=0`), fails at runtime with `rc=21: unresolved callee`. | Resolve concrete underlying return type statically and monomorphize protocol method calls. |
| 2 | **Declarative `macro name(x) = expr` & procedural `macro fun`** | **Declarative `macro name(p...) = expr` SHIPPED (`fd98ca77`, `compiler/emit/macro_expand.al`, `sh35_guards_defer_err_macros.al` `4/4` PASS).** Procedural `macro fun` remains unwired. | Wire Tier-1 sandboxed procedural `macro fun` expansion. |
| 3 | **`@resultBuilder` lowering** | Parses (`rc=0`), fails at runtime (`0/1` test). | Lower multi-statement builder bodies into `buildBlock` / `buildOptional` / `buildEither` calls. |
| 4 | **Error-inspecting `defer { err in ... }`** | **SHIPPED (`fd98ca77`, `sh35_guards_defer_err_macros.al` `4/4` PASS):** runs on error exit with the exact thrown error value. | Completed. |
| 5 | **Runnable ` ```al ` doc tests & `al doc --check`** | `al doc` emits Markdown/JSON summaries; `al test` does not execute ` ```al ` fenced blocks inside `///` comments, and `al doc --check` does not fail on broken `[[Symbol]]` links. | Execute ` ```al ` blocks (and type-check ` ```al no-run `) in `al test` and `al doc --check`, and verify every `[[Symbol]]` / `@see` reference. |

---

## P2 — Additional Syntax, Synthesis & Cross-Target Flags

| # | Feature | Current Behavior in `./build/al` (`fd98ca77`) | Target Behavior |
|---|---|---|---|
| 1 | **KeyPath literals (`\Type.field`, `\.field`)** | Fails to parse (`rc=3`). | Parse and lower typed read/write KeyPaths. |
| 2 | **`threadlocal var`** | Fails to parse (`rc=3`). | Emit LLVM `thread_local` global storage. |
| 3 | **`switch` `case` `if`-guards** | **SHIPPED (`fd98ca77`, `sh35_guards_defer_err_macros.al` `4/4` PASS):** works on scalars and associated-value enum payloads (`case .small(let v) if v >= 10`). | Completed. |
| 4 | **Additional synthesis annotations** | `@derive(Equatable, Hashable, Codable, Observable)` + `@field(N)` + `@ObservationIgnored` work today; standalone `@OptionSet`, `@CaseIterable`, `@dynamicMemberLookup`, and `@dynamicCallable` are parsed as no-ops. | Synthesize `@OptionSet` / `@CaseIterable` conformances and lower `@dynamicMemberLookup` / `@dynamicCallable`. |
| 5 | **Multi-target & build CLI flags** | `--target` supports host `arm64`, `x86_64`/`x64`, and `wasm32`/`wasm`; `--lto=thin`, `--pgo-gen`/`--pgo-use`, `--fast` (TPDE), `al emit-llvm`, and `al emit-c` are live. `--all-targets`, `--min-os`, `--debug`, `--no-proof-cache`, and `llvm-ios` / `llvm-linux` / `metal-air` are not wired. | Wire multi-target checking (`--all-targets`, `--min-os`, `--debug`), proof-cache bypass (`--no-proof-cache`), and `std/compiler/metal_emit.al` CLI dispatch. |
