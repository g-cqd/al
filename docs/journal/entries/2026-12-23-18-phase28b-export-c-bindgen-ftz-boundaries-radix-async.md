---
id: J-039
date: 2026-12-23
title: "Phase 28B — @export(\"C\"), al bindgen (--c-header / --python), --fp-mode=ftz, al audit --boundaries, Simd4<f32>.min/.max, 0b/0o Literals & Multi-Async Fix"
kind: milestone
phase: P15
status: shipped
commits: 204d0590
studies: S-01, S-06, S-08, S-10, S-21
summary: "Shipped @export(\"C\") + --check-ffi-preconditions + al bindgen (--c-header / --python), --fp-mode=ieee|ftz, al audit --boundaries [--json], Simd4<f32>.min/.max, 0b/0o radix literals, and fixed multi-async fun op_2 collision."
---

## Summary of Phase 28B

1. **Open-World FFI Export & Binding Generator (`t429`):**
   - **`proven mod compiler.emit.ffi_export_synth`** (`320`L, `0` lint, `1/1` PASS) wired into `al_pure_derive.al`: supports `@export("C")` and `@export("custom_sym")` on both top-level `pub fun` and struct `pub static fun` declarations (skipping `spec { ... }` cleanly so runtime preconditions remain enforced at the C-ABI entry under `--check-ffi-preconditions`, and strictly matching line-leading attributes so string literals inside self-hosted modules are untouched).
   - **`proven mod compiler.emit.bindgen_emit`** (`491`L, `0` lint, `1/1` PASS) + **`compiler/driver/al_pure_ml_cli.al`** (`233`L, `0` lint, `1/1` PASS):
     - **`al bindgen --c-header <file.al> [-o out.h]`** emits ISO C11 headers with `al_span_*` typedefs (`extern "C"` C++-safe), live-verified by compiling a C11 client (`-std=c11 -Wall -Wextra -Werror`) against an `al build --shared` `.dylib`.
     - **`al bindgen --python <file.al> [-o out.py]`** emits zero-dependency Python 3 `ctypes` bindings (`AlSpan_*`, `argtypes`, `restype`, `load(lib_path)`), live-verified calling `al_p28_add_scaled` & `al_p28_clamp_f32` in Python 3.
   - Separated `--shared` onto its own non-colliding `optFlags` bit (`16`), fixing a latent collision with `--strict-ct` (`524_288`) and `--cert-ct` (`16_384`).

2. **Sound FTZ Mode, Trust Boundary Ledger & Hardware `Simd4<f32>.min`/`.max` (`t430`):**
   - **`--fp-mode=ftz` / `--fp-mode=ieee` (`compiler/driver/al_pure_llvm_opt.al`, `al_pure_cli.al`):** opt-in `--fp-mode=ftz` attaches LLVM `"denormal-fp-math"="preserve-sign"` across all defined functions while preserving strict IEEE-754 as the default.
   - **`proven mod compiler.verify.boundary_audit`** (`191`L, `0` lint, `1/1` PASS) + **`al audit --boundaries [--json] [--auto]`**: emits human-readable and `al-trust-boundary-v1` JSON ledgers breaking down `proven mod` purity, `spec` clauses, `unsafe`, `@export`, `linear`, and categorized `native fun` crossings (`mmap`, `gpu`, `dl`, `io`, `other`).
   - **`Simd4<f32>.min` / `.max` (`llvm_synth_tok.al`, `al_pure_capi_synth.al`, `al_pure_capi_simd.al`, `llvm_rt_hdr.al`):** lowered directly to `@llvm.minnum.v4f32` / `@llvm.maxnum.v4f32` (ARM64 NEON `fminnm.4s` / `fmaxnm.4s`).

3. **Compiler Bug Fixes Surfaced by Executable Docs (`docs/snippets/*.al`):**
   - **Binary (`0b`) & Octal (`0o`) Integer Literals (`compiler/lexer/scanners.al`, `compiler/emit/llvm_lvar.al`):** added `scanOctalDigits` in lexer and `0b`/`0o` radix decoding in `LlvmLvar.parseInt` (`0b1010_0101 == 165`, `0o755 == 493`).
   - **Multiple `pub async fun` in One Module (`compiler/ast/parse_ext.al`):** moved the `async` modifier flag from bit `64` (`1 << 6`, which collided with `(fAux >> 5) & 7 == 2` -> `op_2`) to `0x1000` (`4096`).
   - Added E2E suite `compiler/tests/sh40_phase28_ml_ffi_docverify.al` (`0` lint, `2/2` PASS) and registered all 13 `docs/snippets/*.al` executable doc modules, 3 new `std/ml/` modules (`quant_transformer`, `training_ops`, `hf_tokenizer_json`), and all 5 Phase 28B modules in `al_tests/run_all.sh`.

4. **Full 14-Step Gate, Seed Regen & 3-Compiler Wheeler DDC:**
   - Regenerated `seed/al_seed.c.gz` + `seed/al_seed.sha256`, verified 3-Compiler Wheeler DDC bit-identical across `/usr/bin/clang`, Homebrew `clang`, `gcc-16`, and Stage-2 `al`, and passed all 14 steps of `scripts/gate.sh` (including live Executable Docs gating across `docs/snippets/*.al`, `docs-site/content/`, `README.md`, `docs/STYLE_GUIDE.md`, and `std/`).
