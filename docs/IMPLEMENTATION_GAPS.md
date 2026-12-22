# `al` Implementation Gaps & Language Parity Backlog

This document tracks the concrete delta between features described in the long-term `al` design / documentation and what the **100% pure-`al` self-hosted compiler (`build/al`)** enforces or executes today.

Every item below was live-probed against `./build/al`. Soundness-specific formal verifier regressions and closed items continue to be tracked in [`SOUNDNESS_RECORD.md`](SOUNDNESS_RECORD.md).

---

## P0 — Verification, Safety & Daily-Driver Tooling

| # | Area | Current Behavior in `./build/al` | Target Behavior |
|---|---|---|---|
| 1 | **Implicit safety obligations & concrete counterexamples** (`compiler/verify/`) | `a / b` without `requires b > 0` and `end - start` on `usize` currently exit `rc=0` in `al verify` when no explicit `ensures` fails. | Emit implicit overflow, underflow, shift, bounds, and division-by-zero obligations in `proven`/`sealed` modules and print concrete satisfying counterexample assignments (`b = 0`, `start = 1, end = 0`). |
| 2 | **Tracked verifier soundness gaps** (`fixtures/verify/xfail_gaps/`, 12 files) | Modular wrap (`u8` `255 +% 1`, `u64.max +% 1`, `i64.max +% 1`, `abs(i64.min)`), `div/0`, unverified callee returns, loops `>16` unroll, call-site `requires`, loop `invariant`, static `Span` OOB, `unsafe` block without `effects unsafe`, and 512-point axiom grid blindspot remain `xfail`. | Discharge all 12 gaps in `compiler/verify/` and wire `std/formal/smt_solver.al` (`QF_ABV`) into the axiom & spec solver. |
| 3 | **`local struct` non-escaping check** (`compiler/verify/ownership.al`) | `pub local struct View` parses (`rc=0`), but returning a `local struct` from a function passes `al verify` (`rc=0`). | Reject returning, storing in non-`local` structs, or capturing a `local struct` beyond its lexical scope. |
| 4 | **Test assertions & runner flags** (`compiler/driver/`, `std/testing/`) | `expect(...)` and `require(...)` work; `expectTrap { ... }` fails with `rc=4: unbound identifier`; `--filter`, `--timeout`, `--check-leaks`, and `--sanitize=thread` are not wired in `al_pure_cli.al`. | Implement fork/signal `expectTrap { ... }` and wire `--filter <pat>`, `--timeout <ms>`, `--check-leaks`, and `--sanitize=thread`. |
| 5 | **Wire existing pure-`al` stdlib tools into `al_pure_cli.al`** | `std/diagnostics/{deadwood,dolly,arcleak}.al`, `std/tools/{search,pkg}.al`, and `std/compiler/tpde_arm64.al` compile and pass tests as library modules, but are not yet CLI subcommands. | Wire `al deadcode`, `al clones`, `al leaks`, `al search`, `al pkg <init\|check\|build\|tree\|sbom>`, `al dev`, `al coverage`, `al obligations`, `al style` alias (`format`/`lint`), and `al audit --strict-ct --export-smt`. |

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
