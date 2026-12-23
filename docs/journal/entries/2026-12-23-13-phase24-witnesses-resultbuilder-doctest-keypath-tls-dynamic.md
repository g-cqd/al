---
id: J-034
date: 2026-12-23
title: "Phase 24 — Concrete al verify Witnesses, @resultBuilder, Runnable ```al Doc Tests (al test --doc), KeyPaths (\\Type.field), threadlocal var & @dynamicMemberLookup/@dynamicCallable"
kind: milestone
phase: P15
status: shipped
commits: 1cc1b69a
studies: S-01, S-06, S-08, S-10, S-21
summary: "Closed P0#1 (concrete counterexample witnesses in al verify), P1#3 (@resultBuilder), P1#5 (al test --doc runnable doc tests), P2#1 (KeyPath literals), P2#2 (threadlocal var) & P2#4 (@dynamicMemberLookup/@dynamicCallable)."
---

## Summary of Phase 24

1. **P0#1 — Concrete Counterexample Witness Reporting in `al verify` (`proven mod compiler.verify.witness_report`, `190`L, `0` lint, `1/1` PASS):**
   - Invoked exclusively on verification failure (`rep[2] > 0`, zero hot-path overhead on passing proofs) via `PurePkgCli.maybeEmitVerifyWitnesses`.
   - Emits concrete failing parameter assignments to stderr alongside verification diagnostics (e.g., `verify-witness: fun divZero -> counterexample { x = 0, y = 0 }`, `verify-witness: fun u16MulWrap -> counterexample { a = 300, b = 300 }`).

2. **P1#3 & P1#5 — `@resultBuilder` Lowering & Runnable ```` ```al ```` Doc Tests (`al test --doc`):**
   - **`proven mod compiler.emit.result_builder_synth`** (`472`L, `0` lint, `1/1` PASS): lowers `@<Builder>` functions into `buildBlock`, `buildPartialBlock(first:)`/`buildPartialBlock(accumulated:next:)`, `buildEither(first:)`/`buildEither(second:)`, and `buildOptional` calls while preserving `let`/`var` local declarations.
   - Fixed arity-overload resolution inside `SelfHostCheckWalk.checkMemberCall` (`compiler/verify/checker_walk.al`) so overloaded static/instance methods (`buildBlock` / `buildPartialBlock`) type-check cleanly across all call arities.
   - **`proven mod compiler.emit.doctest_extract`** (`202`L, `0` lint, `1/1` PASS): wired `--doc` on `al test` (`al test --doc <files...>`) extracting `///` fenced ```` ```al ```` blocks as runnable `test` cases, ```` ```al no-run ```` blocks as type-checked/verified non-executing functions, and skipping ```` ```al ignore ````/`skip`.

3. **P2#1, P2#2 & P2#4 — KeyPath Literals, `threadlocal var`, `@dynamicMemberLookup` & `@dynamicCallable`:**
   - **Native Parser & Linter Support (`compiler/ast/parse_ext.al`, `parse_mod.al`, `parse_expr.al`):** added first-class AST parsing for `threadlocal var`, KeyPath literals (`tokenKind == 31`), and labeled subscripts (`obj[keyPath: kp]`) so `al lint` and `al format` validate them directly (`0` violations).
   - **`proven mod compiler.emit.keypath_tls_synth`** (`398`L, `0` lint, `1/1` PASS): lowers `\Type.field`, `\.field`, `obj[keyPath: kp]`, and writable `obj[keyPath: kp] = val` into zero-overhead typed `AlKp_<Type>_<field>` structs with `.get(root)` and `.set(&root, value)`.
   - **`proven mod compiler.emit.tls_synth`** (`328`L, `0` lint, `1/1` PASS): lowers top-level `threadlocal var name: T = init` into per-thread lazy-initialized `pthread_key` TLS slots (`AlTls_<name>`) verified live across 4 concurrent `TaskGroup` worker threads.
   - **`proven mod compiler.emit.dynamic_synth`** (`400`L, `0` lint, `1/1` PASS): lowers `@dynamicMemberLookup` (`obj.prop` -> `obj.dynamicMember("prop")` while preserving real fields/methods) and `@dynamicCallable` (`obj(args)` -> `obj.dynamicallyCall(withArguments: [args])` or `obj.dynamicallyCall(args)`).
   - Added standalone E2E suite `compiler/tests/sh37_phase24_features.al` (`0` lint, `4/4` unit tests PASS, `5/5` PASS with `al test --doc`) and registered it plus `std/formal/{llvm_tv,llvm_ir_lift,arm64_lift}.al` in `al_tests/run_all.sh`.

4. **Verification, Reproducible Seed & 3-Compiler Wheeler DDC (`0` failures):**
   - Regenerated `seed/al_seed.c.gz` + `seed/al_seed.sha256` (`ee5c6974b5f9...`), verified 3-Compiler Wheeler DDC bit-identical (`2c5f81eb6641...` across `/usr/bin/clang`, Homebrew `clang`, `gcc-16`, and Stage-2 `al`), `693/693` files `0` lint violations, `177` selfhost modules / `344` RUP proofs / `0` errors, `594/594` `al_tests`, `170/170` adversarial soundness (`0` XFAIL), `18/18` PCO+Theory waves `--strict`, CompCert TV & external `drat-trim`/`lrat-check`/`Z3` differential gates ALL GREEN.
