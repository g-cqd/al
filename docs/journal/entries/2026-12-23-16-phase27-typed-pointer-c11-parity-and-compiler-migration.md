---
id: J-037
date: 2026-12-23
title: "Phase 27 — Typed Pointer (*T / .rawPtr / u64<->*T / p[i]) C11 Seed Parity & Compiler-Wide Dogfooding Migration (800+ UnsafeRawBuffer Calls Eliminated)"
kind: milestone
phase: P15
status: shipped
commits: 2eeda2e4
studies: S-01, S-06, S-08, S-10, S-21
summary: "Added full *T typed-pointer support (putCType, deref *p, .rawPtr, AL_BASE _Generic indexing, u64<->*T coalescing) to the C11 seed emitter and migrated 38 compiler modules off 800+ UnsafeRawBuffer boilerplate calls."
---

## Summary of Phase 27

1. **Full Typed-Pointer (`*T` / `.rawPtr` / `u64 <-> *T` / `*p` / `p[i]`) Parity in the C11 Seed Emitter (`t425`):**
   - **`compiler/emit/c11_buf.al`:** added `isPtrSemaTy`, `isPtrOrAddrSemaTy`, `putPtrCType` (`*u8`..`*f64` -> `uint8_t *`..`double *`), `putCastPrefix` (`(T)(uintptr_t)(...)`), and `putStringLit`; fixed `putTypeNode` so `SemaTy` pointer codes `30..39` emit native C11 pointer types.
   - **`compiler/emit/c11_rt.al`:** added ISO C11 `_Generic` `AL_BASE(x)` unwrappers so `x[i]` (both reads and writes) compiles identically with zero `-Wall -Wextra -Werror` warnings for both `al_span_*` and typed raw pointers (`uint8_t *`..`double *`, `const char *`).
   - **`compiler/emit/c11_expr.al` & `compiler/emit/c11_stmt.al`:** added unary deref `*p` (`op == 54`), `.rawPtr` typed pointer extraction, `(uintptr_t)`-safe `as *T` / `as Str` / `as u64` casts, and `let/var` direct `u64 <-> *T` / `Str` coalescing — verified under both `/usr/bin/clang -std=c11 -Wall -Wextra -Werror` and `/opt/homebrew/bin/gcc-16 -std=c11`.

2. **Compiler-Wide Dogfooding Migration across 38 Modules (`t426`):**
   - Migrated 38 files across `compiler/driver/`, `compiler/emit/`, and `compiler/lint/`, eliminating **100%** of `UnsafeRawBuffer.pointerToU64` (`644 -> 0`), `UnsafeRawBuffer.u64ToPointer` (`80 -> 0`), `UnsafeRawBuffer.load<T>` (`69 -> 0`), and `UnsafeRawBuffer.stringByte` (`58 -> 0`) boilerplate calls (`851` verbose `unsafe { UnsafeRawBuffer.*(...) }` calls replaced by clean `*T` / `.rawPtr` / `as u64` / `as Str` / `(p as *u8)[i]` / direct coalescing; ~25 KB compiler source reduction).
   - `181/181` compiler modules at `0` lint violations (`<= 500` lines), `3717` functions, `348` RUP proofs, `0` errors.

3. **Test Registry, Seed Regen & Full 14-Step Gate (`t427`):**
   - Registered `std/io/mmap.al` and all 10 `std/ml/*.al` verified ML/Transformer test modules in `al_tests/run_all.sh` (`614/614` PASS).
   - Regenerated `seed/al_seed.c.gz` + `seed/al_seed.sha256`, verified Stage-2 == Stage-3 and 3-Compiler Wheeler DDC bit-identical across `/usr/bin/clang`, Homebrew `clang`, `gcc-16`, and Stage-2 `al`, and passed all 14 steps of `scripts/gate.sh`.
