# `al` Implementation Gaps & Language Parity Backlog

This document tracks the concrete delta between features described in the long-term `al` design / documentation and what the **100% pure-`al` self-hosted compiler (`build/al`)** enforces or executes today.

Every item below was live-probed against `./build/al`. Soundness-specific formal verifier regressions and closed items continue to be tracked in [`SOUNDNESS_RECORD.md`](SOUNDNESS_RECORD.md).

---

## P0 — Verification, Safety & Daily-Driver Tooling

| # | Area | Current Behavior in `./build/al` | Target Behavior |
|---|---|---|---|
| 1 | **Implicit safety obligations & concrete counterexamples** (`compiler/verify/spec_safety.al`) | **Mostly SHIPPED (`568b52f9` / `d89bb0a5`):** `spec_safety.al` now rejects implicit `div/0`, modular wraparound (`u8`/`u64`/`i64`/`abs(i64.min)`), unverified callee returns, loops `>16`, call-site `requires`, loop `invariant`, and static `Span` OOB (`11` gaps closed & promoted to `fixtures/verify/reject/102..112`). Concrete witness counterexample value printing (`b = 0`) remains open. | Print concrete satisfying counterexample witness values alongside failure location. |
| 2 | **Tracked verifier soundness gaps** (`fixtures/verify/xfail_gaps/`, **only 2 files remaining**) | Down from `14` to **`2` open gaps** (`136/136` PASS in `scripts/test_verify_soundness.sh` after closing `proven_imports_unproved.al` via `TrustBoundary` in `7eb612bd` / `322dd798`): (1) `29_gap_axiom_bounded_grid_blindspot` (512-point protocol axiom grid), (2) `30_gap_unsafe_block_without_effect` (`unsafe { }` block without `effects unsafe`). | Close the final 2 gaps and wire `std/formal/smt_solver.al` (`QF_ABV`) into the protocol axiom prover. |
| 3 | **`local struct` non-escaping check** (`compiler/verify/ownership_linear.al`) | **SHIPPED (`35e82758`):** `local struct` return escape and storing `local struct` fields inside non-`local` structs are both rejected (`rc=4`, `OwnershipLinear.checkLocalReturnEscape` + `checkStructLinearFields`). | Completed. |
| 4 | **Test assertions & runner flags** (`compiler/driver/`, `std/testing/`) | **Partially SHIPPED (`568b52f9` / `d89bb0a5`):** `expect(...)`, `require(...)`, **`expectTrap { ... }`** (fork/signal trap testing), and **`al test --filter <pat>`** are live (`18/18` DevTools E2E PASS). Remaining flags: `--timeout`, `--check-leaks`, `--sanitize=thread`. | Wire `--timeout <ms>`, `--check-leaks`, and `--sanitize=thread`. |
| 5 | **Wire existing pure-`al` stdlib tools into `al_pure_cli.al`** | **Partially SHIPPED (`35e82758`):** `al deadcode`, `al clones`, `al leaks`, `al search [--query <pat>]`, and `al style` (alias for `al format`) are live (`compiler/driver/al_pure_analyze.al`). Remaining: `al pkg <init\|check\|build\|tree\|sbom>`, `al dev`, `al coverage`, `al obligations`, and `al audit --strict-ct --export-smt`. | Wire remaining subcommands & flags into `al_pure_cli.al`. |

---

## P1 — Documented Language Features Currently Parse-Only or Unwired

| # | Feature | Current Behavior in `./build/al` | Target Behavior |
|---|---|---|---|
| 1 | **Opaque return types (`-> some Protocol`)** | Parses and passes `al check` (`rc=0`), fails at runtime with `rc=21: unresolved callee`. | Resolve concrete underlying return type statically and monomorphize protocol method calls. |
| 2 | **Declarative `macro name(x) = expr` & `macro fun`** | Parses (`rc=0`), fails at runtime (`rc=21: unresolved callee`). | Expand declarative and sandboxed procedural macros during the `al expand` / compile pipeline before type-checking. |
| 3 | **`@resultBuilder` lowering** | Parses (`rc=0`), fails at runtime (`0/1` test). | Lower multi-statement builder bodies into `buildBlock` / `buildOptional` / `buildEither` calls. |
| 4 | **Error-inspecting `defer { error in ... }`** | Fails to parse (`rc=3`). *(Note: `defer { ... }`, `defer(on_error) { ... }`, and `defer on_error { ... }` already work.)* | Support optional error-binding `defer { error in ... }` in throwing functions and reject it in non-throwing functions. |
| 5 | **Runnable ` ```al ` doc tests & `al doc --check`** | `al doc` emits Markdown/JSON summaries; `al test` does not execute ` ```al ` fenced blocks inside `///` comments, and `al doc --check` does not fail on broken `[[Symbol]]` links. | Execute ` ```al ` blocks (and type-check ` ```al no-run `) in `al test` and `al doc --check`, and verify every `[[Symbol]]` / `@see` reference. |

---

## P2 — Additional Syntax, Synthesis & Cross-Target Flags

| # | Feature | Current Behavior in `./build/al` | Target Behavior |
|---|---|---|---|
| 1 | **KeyPath literals (`\Type.field`, `\.field`)** | Fails to parse (`rc=3`). | Parse and lower typed read/write KeyPaths. |
| 2 | **`threadlocal var`** | Fails to parse (`rc=3`). | Emit LLVM `thread_local` global storage. |
| 3 | **`switch` `case` `if`-guards** | `case .member(let n, let l) if l >= 10` fails to parse (`rc=3`). | Parse and lower pattern guard predicates with exhaustiveness tracking. |
| 4 | **Additional synthesis annotations** | `@derive(Equatable, Hashable, Codable, Observable)` + `@field(N)` + `@ObservationIgnored` work today; standalone `@OptionSet`, `@CaseIterable`, `@dynamicMemberLookup`, and `@dynamicCallable` are parsed as no-ops. | Synthesize `@OptionSet` / `@CaseIterable` conformances and lower `@dynamicMemberLookup` / `@dynamicCallable`. |
| 5 | **Multi-target & build CLI flags** | `--target` supports host `arm64`, `x86_64`/`x64`, and `wasm32`/`wasm`; `al emit-llvm` and `al emit-c` emit IR/C11. `--all-targets`, `--min-os`, `--debug`, `--no-proof-cache`, and `llvm-ios` / `llvm-linux` / `metal-air` are not wired. | Wire multi-target checking (`--all-targets`, `--min-os`, `--debug`), proof-cache bypass (`--no-proof-cache`), and `std/compiler/metal_emit.al` CLI dispatch. |
