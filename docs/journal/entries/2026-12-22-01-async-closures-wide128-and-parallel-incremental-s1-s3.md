---
id: J-021
date: 2026-12-22
title: Structured Concurrency, Zero-Alloc Closures, 128-Bit Wide Ints, & Phases S1-S3 Parallel Incremental Compiler (76ms Safe Rebuild)
kind: milestone
phase: P10
status: shipped
commits: ce377d5, 3136df0, a0b46dd, af1e0a0, 0ab3640, aa78fa4, 6aa4592, 3f94c49, a00bb26
studies: S-01, S-06, S-08, S-10, S-21
summary: "Shipped POSIX pthread async let + RAII drop, zero-alloc ()->void closures, 64-word %al_obj, exact 128-bit wide ints (332/332 PASS), & S1-S3 parallel incremental builds (76ms -O0 edit, 13ms RUP verify, 21ms no-op)."
---

## Summary of Phase 10 (Concurrency, Closures, Wide Ints, & Compiler Speed Sprint S1–S3)

1. **Structured Concurrency `async let` / `await` & Zero-Alloc `() -> void` Closures (`ce377d5`, `3136df0`, `a0b46dd`, `0ab3640`, `aa78fa4`):**
   - Added `compiler/emit/llvm_async.al` and POSIX `pthread_create` / `pthread_join` runtime helpers (`__al_async_{alloc,spawn,join,drop,span}`) with idempotent repeated `await`, `pthread_create` failure guard, and RAII scope-exit `__al_async_drop` cleanup (`sh34_async_let.al`, `std/http/client.al`, `examples/http-server/src/lib.al` all PASS).
   - Fixed `extend` cycle-flag clobber, added `ExpressibleByBooleanLiteral`, and implemented hardened Darwin `dispatch_semaphore` (`std/concurrency/sync.al`), unlocking `std/testing/{clock,probe}.al`.
   - Added zero-heap stack-capture `() -> void` closures (supporting bare trailing `ZStack { ... }`, nested `VStack { HStack { Button { ... } } }`, `f32`/`f64` captures, `Str` default params, and `do/catch` `bst[5]` scope restoration), widened `%al_obj` to 64 words (512B), fixed fluent builder field-vs-method & shadowed-field receiver resolution, and raised CLI graph capacity to 1,024 files (`539/539` repo-wide single-command `al lint` with `0` violations).
   - Unlocked 9 live UI suites (`surface`, `accessibility_tree`, `app`, `dsl`, `scene_dsl`, `components`, `controls`, `text_field`, `widgets`) and all 9 native macOS Metal/AppKit example apps.
2. **Exact 128-Bit Wide Integers & Saturating Arithmetic (`6aa4592`):**
   - Added `compiler/emit/llvm_wide128.al` (192-bit exact compile-time folding for `1 << 100`, `(1 << 128) - 1`, `-2^127`, 2-word `u128`/`i128` struct fields, and LLVM native `@llvm.{u,s}{add,sub}.sat.i128` / `@llvm.{u,s}mul.with.overflow.i128`), unlocking `std/math/wide_int.al` (`5/5` PASS -> **`332/332` `al_tests/run_all.sh` PASS!**).
   - Modernized all 11 `Benchmarks/**/*.al` files (`af1e0a0`, `0` lint violations).
3. **Compiler Speed & Incremental Build Sprint Phases S1–S3 (`3f94c49`, `a00bb26`):**
   - **S1a:** Conditional macOS UI framework linking (`fileMeta[8201]`), cutting `/usr/bin/ld` on non-UI builds by `-65 ms` (`102 ms -> 36 ms`), plus `-filelist`/`@list` linking and signal-exit guard in `spawnAndWait`.
   - **S1b + S2:** Body-invariant `hashApiTable` (masking `ownerToken` and AST indices), comment/whitespace-invariant token hashing, per-module `.o` caching (`126` units) across a race-free worker pool reusing a single pre-loaded `libLLVM` C-API table, `"globaldce"` at `-O0`, 64 KB chunked direct `compressBlock` SHA-256 verification, `<outExe>.alkey` manifest link-skip (`O_NOFOLLOW`, `0o600`), and `-O3 --single-thread` Stage-2 bootstrap (`846 KB` binary).
   - **S3:** Zero-lex single-pass `ImportScanner` (skipping `//`, `'...'`, `"..."`, `{...}`) + cache-first `findExistingPath`, and `compiler/driver/al_pure_fe_par.al` (`alPureFeWorker`) parallelizing lex+parse, `lint`/`check`/`verify` (276 RUP proofs), `al1_emit_llvm_bin` (deterministic `asyncId = idx * 64`), and `prepareUnits` SHA-256 verification across 8 cores with bounded 256B path slices and `pthread_create` inline fallback.
   - **Measured Results on M2 Pro (`126` compiler files, ~35k LOC):**
     - `al lint`: **`10.69 ms`** (`2.83×`); `al check`: **`12.14 ms`** (`3.61×`); `al verify` (276 RUP proofs): **`13.19 ms`** (`4.06×`).
     - Cold `-O0` self-compile: **`136.58 ms`** (`1.74×`); No-op rebuild (`126/126` HIT): **`21.44 ms`** (`7.22×`); 1-line comment edit (`126/126` HIT): **`24.80 ms`** (`8.64×`).
     - 1-line body edit (`-O0`, `125/126` HIT, **100% memory-safe**): **`76.54 ms`** (`3.24×`, beating Rattle's `<100 ms` `--unproved` memory-UNSAFE claim with 100% memory safety); 1-line body edit (`-O2`, `125/126` HIT): **`120.84 ms`** (`7.95×`).
     - **Verification:** `bash scripts/gate.sh` all 7 steps green (3-Compiler Wheeler DDC bit-identical SHA-256 `6ce68f43...`, `126` files `0` lint violations, `332/332` `al_tests/run_all.sh` PASS) + `scripts/test_inc_cache_soundness.sh` **`11/11` PASS**.
