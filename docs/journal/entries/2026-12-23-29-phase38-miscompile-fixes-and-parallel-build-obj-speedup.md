---
id: J-050
date: 2026-12-23
title: "Phase 38 — Two Live -O3 Silent Miscompilation Fixes (captures(none) & preserve_mostcc) + 8.4× Faster Parallel build-obj & Single-Pass PureDerive"
kind: milestone
phase: P15
status: shipped
commits: bef6f5d5
studies: S-01, S-06, S-08, S-10, S-21
summary: "Fixed 2 live -O3 silent miscompilations (captures(none) DSE & preserve_mostcc trap deletion), locked test_opt_diff.sh (#36), and sped up build-obj 8.4x (16.1s->1.9s), verify 9x (544ms->61ms), bootstrap 2.1x, and DDC 3.0x."
---

## Summary of Phase 38 (`n11` + `n12`)

1. **`n11` — Optimizer Soundness Audit & Two Real `-O3` Silent Miscompilation Fixes (`docs/architecture/optimizer-soundness-audit.md`):**
   - **Fix #1 (`compiler/driver/al_pure_capi_rt_core.al`):** Stopped attaching `captures(none)` (`nocapture`) to `ptr` parameters when a function's return type can carry an aliased pointer/integer/struct/Span back to the caller — fixes a live cross-shard `-O3` Dead Store Elimination miscompilation where `buf[0] = 99` after `PtrBox.idStr(p)` was deleted (`-O0 rc=0` vs `-O3 rc=240` -> now both `0`!).
   - **Fix #2 (`compiler/driver/al_pure_capi_ops.al` + `compiler/emit/llvm_render_names.al`):** Attached `preserve_mostcc` to user-written `UnsafeRawBuffer.trap()` calls (matching `UnsafeRawBuffer__trap`'s `preserve_mostcc` definition) — fixes a live `-O3` LLVM InstCombine UB miscompilation where `Guard.mustFail(0)` trapped at `-O0` (`rc=133`) and was silently reduced to `ret` (`rc=0`) at `-O3` (now both trap with `rc=133`!).
   - Locked permanently in `scripts/test_opt_diff.sh` (including Rust-class slice skip-first, chained re-slicing, slice-alias mutation, and overlapping `inout Span` shift-left `-O0` vs `-O3` parity) and wired into DevTools E2E `#36` (`36/36` PASS).

2. **`n12` — Major Compiler & Gate Compilation Speedups:**
   - **Single-pass `PureDerive` pre-scanner (`compiler/driver/al_pure_derive.al`):** Replaced `O(N × M)` cross-file `ExistentialSynth.containsAnyProtocol` re-scanning and 13 separate per-file pre-scans with a single O(N) byte scanner + hoisted once-per-build existential flag -> **`al verify --auto` on 203 compiler modules dropped `9×` (`544 ms` → `61 ms` / `39 ms` single-thread)!**
   - **Parallel multi-shard `al build-obj` + deterministic `ld -r` merge (`compiler/driver/al_pure_cli_aux.al`, `al_pure_cli.al`, `al_pure_llvm_link.al`):** Native multi-file `build-obj` (`>= 16` modules) now compiles across all 8 cores in parallel and merges deterministically via `/usr/bin/ld -r` (`20 ms`) -> **`build-obj -O3` on 203 compiler modules dropped `8.4×` (`16,165 ms` → `1,910 ms`), 100% bit-identical across runs & compilers!**
   - **Parallel 3-Compiler Wheeler DDC (`seed/verify_ddc.sh`):** Compiles Apple Clang, Homebrew Clang, and GCC-16 seeds concurrently -> **DDC dropped `3.2×` (`122 s` → `~38 s`)**, and **`bootstrap.sh` dropped `2.1×` (`81 s` → `38 s`)**!
   - Regenerated `seed/al_seed.c.gz` + `seed/al_seed.sha256` and verified all 14 steps of `scripts/gate.sh`.
