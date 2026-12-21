---
id: J-020
date: 2026-12-21
title: DX Compiler Wave (P0 RAII, P2 Strings/Interpolation, P3 *T Typed Pointers, Type/Cast Coalescing, Struct-Init & Test Verification, Payload Throws)
kind: milestone
phase: P9
status: shipped
commits: b3d76bd, e50fc8e, 922246a, e490034, c0786e9, 5117fea, 709480f, 5c24a8f, 9f93e6d, 8c9d89f, 69d8f1d, 7c8f67e, 121e58c
studies: S-01, S-06, S-08, S-10, S-21
summary: "Shipped deterministic LIFO RAII (P0), multiline/raw/char/interpolated strings & ExpressibleByStringLiteral (P2A-P2B), *T + let/var/inout typed pointers with u64<->*T coalescing & redundant_type_cast lint (P3), Span<UserStruct>, struct-init/test-block verification, and payload-enum throws + ARM64 variadic POSIX ABI (317/317 suites PASS)."
---

## Summary of Phase 9 (DX Compiler Wave & Assurance Hardening)

1. **Deterministic Scope-Exit LIFO RAII (`b3d76bd`, P0):**
   - Added `compiler/emit/llvm_raii.al` for automatic LIFO scope-exit release of `Span<T>(heap:/capacity:/mapped:)` and `Releasable` `linear struct`s (`Wire.symLinearReleaseBit()`), using entry-block `alloca` 1-bit `i1` liveness guards disarmed on `return`, `.deallocate()`, and consuming calls.
   - Verified zero-leak LIFO release (`allocCount == freeCount`, order `321`) in `compiler/tests/sh27_scope_raii.al`.
2. **First-Class String & Span Ergonomics (`e50fc8e`, `922246a`, `e490034`, `c0786e9`, `7c8f67e`, P2A–P2B):**
   - Added `compiler/emit/string_decode.al`, `llvm_str_ops.al`, `llvm_str_ops2.al`, and `al_pure_capi_rt_interp.al`: Swift-dedented multiline `"""..."""` with `\` continuation, raw `#"..."#`, lifted 1024B literal cap, single-quoted `'a'`/`'\n'`/`'\\'` char literals, signed `Span<i32>`/`Span<i64>`, `==`/`!=` and `switch` on `Str`/`Span<u8>`/`Substring`, generalized `ExpressibleByStringLiteral`, `"\(expr)"` interpolation (including `\(val, fixed: N)` and method/function calls `"\(c.doubled())"` via `Wire.calleeTag()`), `+` string concat, `+=` on `StringBuilder`, and nested ternary string coercion.
   - Verified in `sh28_strings_and_signed_spans.al` (`5/5`), `sh29_string_eq_and_switch.al` (`3/3`), `sh30_expressible_and_interp.al` (`4/4`), and `sh31_string_ergonomics.al` (`4/4`).
3. **Simplified `*T + let/var/inout` Typed Pointers & Type/Cast Coalescing (`5117fea`, `709480f`, `9f93e6d`, `8c9d89f`, `69d8f1d`, `7c8f67e`, P3):**
   - Shipped typed pointers `*T` (`*u8`, `*u16`, `*u32`, `*u64`, `*i8`, `*i16`, `*i32`, `*i64`, `*f32`, `*f64`, `*void`) with `let`/`var`/`inout` mutability 100% symmetric with `Span<T>`, zero double indirection for `inout *T`, `span.rawPtr`, `*p`, `*p = v`, `*p += v`, `p[i]`, `p[i] = v`, `p[i] += v`, and newline-preceded `*p = v` disambiguation.
   - Added seamless `u64 <-> *T` coalescing (`let/var p: *T = addr`, `let/var a: u64 = p`, `var p = addr as *T`), coalesced 807 redundant `let/var x: T = expr as T` bindings across `compiler/` & `std/`, and enabled `redundant_type_cast` (`bit 64`) in `compiler/lint/linter.al` (`0` violations across `123` compiler files and `361` `std/` + `examples/` files).
   - Fixed critical `var s: Span<u8>` reassignment OOB bug (`lowerAssignRhs`) and `*u16`/`*i16`/`*i8` GEP stride + sign-extension (`sh32_typed_pointers.al` `3/3` PASS).
4. **Verification, `Span<UserStruct>`, Payload-Enum `throws`, & Apple ARM64 POSIX ABI (`5c24a8f`, `69d8f1d`, `121e58c`):**
   - Added `Span<UserStruct>` (`%al_obj` = 256B elements, unlocking `std/formal/dpor.al` `2/2` PASS & `sh33_struct_span_and_init.al`), compile-time struct initializer field-count/label validation (with default-field & `extend` non-clobber fixes), ownership checking inside `test` / `suite` blocks, and multi-file `al test` registration across all explicit inputs.
   - Widened `@__al_err_val` to `%al_obj` (`[32 x i64]`), tracked `throws(E)` error owners across `do { ... } catch err { ... }`, bound `switch` arm payloads inside slot-returning `do/catch`, parsed unparenthesized `defer on_error { ... }` with error-path-only ownership checking, and declared POSIX `open`/`fcntl`/`ioctl` variadic per the Apple ARM64 ABI — unlocking `std/core/error.al` (`2/2`), `std/io/file.al` (`2/2`), and `std/io/atomic_file.al` (`2/2`).
   - **Measured Verification (`bash scripts/gate.sh` — all 7 steps green):**
     - **3-Compiler Wheeler DDC:** `Apple Clang 21 == Homebrew LLVM Clang 23 == GNU GCC 16 == Stage-2 pure-al` bit-identical SHA-256 `c534b08c5431d4a8901765a2503bb24ecc3218a47a0989bfb486cf17b5230860`.
     - **Self-Host & Tests:** `123` compiler modules (`0` lint violations, `2,460` funs, `273` RUP proofs, `0` errors), `130+` ORC LLJIT suites, and **`317/317` `al_tests/run_all.sh` PASS** (up from `44/44` in `J-019`!).
