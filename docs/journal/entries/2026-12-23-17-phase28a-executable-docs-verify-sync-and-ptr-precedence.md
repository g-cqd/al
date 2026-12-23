---
id: J-038
date: 2026-12-23
title: "Phase 28A — Executable Documentation & Synced Built Snippets (al doc --verify / --sync / --sync-check), *p as T Precedence, Simd16.and/or & Zero-Test Doctest Fix"
kind: milestone
phase: P15
status: shipped
commits: 814c932b
studies: S-01, S-06, S-08, S-10, S-21
summary: "Shipped pure-al Executable Documentation engine (al doc --verify / --sync / --sync-check over .md, rendered .html & .al /// doctests), fixed *p as T prefix precedence & non-ptr deref rejection, and wired Simd16.and/or."
---

## Summary of Phase 28A

1. **Executable Documentation & Synced Built-Snippet Engine (`t431`):**
   - **`proven mod compiler.emit.md_doctest`** (`496`L, `0` lint, `1/1` PASS):
     - Scans fenced ```` ```al ```` blocks & `<!-- al:snippet path[#region] -->` directives in Markdown (`.md`) files, tracking exact 1-based line numbers and fence/inline pragma modes (`al`, `no-run`/`check`, `verify-fail`/`compile-fail`, `ignore`/`skip`/`pseudo`, plus inline `// al:verify-fail|no-run|ignore` comments preserved inside rendered HTML).
     - Scans rendered static-site HTML (`.html`) pages for `<code class="lang-al...">...</code>`, strips `<span ...>` syntax-highlighting markup, and decodes HTML entities (`&lt;`, `&gt;`, `&amp;`, `&quot;`, `&#39;`, `&#x27;`).
     - Extracts whole files or `// al:region <name>` .. `// al:endregion <name>` slices from compiled `.al` files with automatic common-indent dedenting and marker stripping.
     - Auto-wraps bare statements and declaration fragments into runnable/verifiable `.al` modules, with same-page cumulative declaration context fallback for multi-step book tutorials.
   - **`compiler/driver/al_pure_docverify.al`** (`497`L, `0` lint, `1/1` PASS) wired via `compiler/driver/al_pure_cert.al`:
     - **`al doc --verify <file|dir>`**: recursively verifies `.md` pages, rendered docs-site `.html` pages, backed `<!-- al:snippet ... -->` `.al` files, and `.al` `///` fenced doc tests (`al test --doc --auto`), reporting exact `file:line` failures and exiting non-zero on any failure or drift.
     - **`al doc --sync <file|dir>`** & **`al doc --sync-check <file|dir>`**: syncs Markdown fenced blocks byte-for-byte from compiled, tested `.al` source files (and fails CI on drift in `--sync-check` mode).
   - **Live Audit Results on Existing Docs & `std/`:** Immediately caught real drifted code on the live documentation site (`book/02` immutable `let counter` calling `mutating fun hit()`, `book/08` immutable `let limiter` + unbound `computeHalf`, `book/07` unmarked `verify-fail`, `docs/STYLE_GUIDE.md` parse error, and broken `///` doc examples in `std/`).

2. **Language & Compiler Fixes Surfaced by Live Doc Verification (`t428`):**
   - **Fixed `*p as T` Prefix Precedence (`compiler/ast/parse_expr.al`):** moved `as` cast parsing out of `parsePostfixStep` into `parseCast` (immediately after `parseUnary`) so `*p as u64` parses as `(*p) as u64` (matching Rust/Swift/C), and guarded `LlvmExprEmit.emitUnaryOp` (`compiler/emit/llvm_expr_emit.al`) to cleanly reject dereferencing non-pointer values.
   - **Fixed `Simd16<u8>.and` / `.or` & Intrinsic Namespace Resolution (`compiler/emit/llvm_expr_p3.al`, `llvm_lower_call.al`, `llvm_rt_hdr.al`, `al_pure_capi_synth.al`, `al_pure_capi_simd2.al`):** wired `Simd16__and` and `Simd16__or` across C-API and textual IR, and preserved built-in intrinsic parameter coercion when `std/intrinsics/simd.al` is in scope (fixing `std/intrinsics/simd.al` `2/2` doctests!).
   - **Fixed `al test --doc` with `0` Runnable Tests (`compiler/driver/al_pure_llvm.al`):** modules containing only ```` ```al no-run ```` doc checks (such as `std/intrinsics/memory.al`) now cleanly report `al-pure-tests: 0/0` and exit `0` after check/verify/codegen pass.

3. **Test Registry, Seed Regen & Full 14-Step Gate:**
   - Registered `md_doctest.al`, `al_pure_docverify.al`, and 7 new `std/ml/` modules (`moe_router`, `gated_deltanet`, `radix_prefix`, `flash_attention`, `turboquant`, `speculative`, `constrained_decode`) in `al_tests/run_all.sh` (`627 passed, 0 failed`).
   - Regenerated `seed/al_seed.c.gz` + `seed/al_seed.sha256`, verified 3-Compiler Wheeler DDC bit-identical across `/usr/bin/clang`, Homebrew `clang`, `gcc-16`, and Stage-2 `al`, and passed all 14 steps of `scripts/gate.sh`.
