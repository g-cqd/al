---
id: J-029
date: 2026-12-23
title: "Phase 19 — Dual-Platform Linux x86-64 CI Green, local struct Escape Soundness & CLI Analyzer Suite (558/558 PASS)"
kind: milestone
phase: P15
status: shipped
commits: f9111ce3, 2e3ff5c8, 7c53e346, 8260031c, f2e884b3, 2c7fc37c, badf07bc, 9f31d8b9
studies: S-01, S-06, S-08, S-10, S-21
summary: "Achieved first-ever 100% GREEN Linux x86-64 + macOS ARM64 dual-platform self-hosting CI, closed local struct escape soundness gaps #31/#32, wired al deadcode/clones/leaks/search/style CLI subcommands, and passed all 12 gate steps."
---

## Summary of Phase 19

1. **Dual-Platform Linux x86-64 + macOS ARM64 Self-Hosting CI (`f2e884b3`, run `51170808350` BOTH GREEN):**
   - Made `seed/al_seed.c.gz` natively portable across macOS ARM64 and Linux x86-64 by emitting `#define _POSIX_C_SOURCE 200809L`, `#include <sys/wait.h>`, and `AL_TARGET_OS_LINUX` / `AL_TARGET_ARCH_X86_64` macros in `C11Buf`/`C11RtEmit`/`C11ExprOps` and propagating host `Target.os`/`Target.arch` in `TargetFactsEval.activeCase`.
   - Added LLVM 18 fallback (`LLVMConstStringInContext`), Linux `mmap` flags (`34`), x86-64 `ConstantTime` `lfence`/`cmovne` runtime selection, portable x86-64/Wasm32 `Simd16__tbl` lookup table, `-rdynamic -ldl -lpthread` in `seed/bootstrap.sh`, and deterministic per-file string global IDs (`bcur[9] = idx * 1024`) across parallel workers.
   - Verified 3-stage bit-identical fixed point on both macOS ARM64 and Ubuntu 24.04 Linux x86-64, plus `21/21` conformance and `113/113` adversarial soundness on Linux x86-64.

2. **`local struct` Escape Soundness (`#31` & `#32` XPASS-FIXED):**
   - Added `Wire.structLocalFlag()` (`1024`) and `Wire.symLocalTypeBit()` (bit `56`, cleanly disjoint from `defFields` bits `48..55` and `funGetterFlag` `0x4000`), indexed `local struct` in `SemaIndex.finalizeStructEntry`, and enforced non-escaping rules in `OwnershipLinear.checkStructLinearFields` (forbids `local struct` fields in non-`local` structs) and `OwnershipLinear.checkLocalReturnEscape` (forbids returning a `local struct` from functions).

3. **Native CLI Code-Intelligence Subcommands (`compiler/driver/al_pure_analyze.al`):**
   - Wired `al deadcode`, `al clones`, `al leaks`, `al search --query <pat>`, and `al style` (alias for `al format`) into `PureCliTools` / `PureCliAux`, bringing the self-hosted compiler to `163` modules (`3,215` funs, `328` RUP-certified proofs, `0` errors).
   - Registered the new stdlib/compiler parity modules (`pkg_manifest`, `pkg_lock`, `pkg_sbom`, `bindgen_emit`, `tpde_x86_64`, `tpde_obj`, `glob`, `interner`, `metrics`, `config_lines`, `color_mix`, `entities`, `xml_writer`) in `al_tests/run_all.sh`.

4. **Full 12-Step `scripts/gate.sh` Verified (`0` failures):**
   - `bootstrap` & 3-Compiler Wheeler `ddc` (`f463a6a84913...`), `lint` (`655 / 655` files at `0` violations), `selfhost` (`163` modules, `328` RUP proofs), `tests` (`558 / 558` PASS), `conformance` (`21 / 21`), `cache` (`11 / 11`), `examples` (`14 / 14`), `devtools` (`16 / 16`), and `soundness` (`122 / 122` PASS + `2` newly fixed `XPASS-FIXED`).
