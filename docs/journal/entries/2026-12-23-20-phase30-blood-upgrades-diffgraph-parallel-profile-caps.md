---
id: J-041
date: 2026-12-23
title: "Phase 30 — Blood-Inspired Upgrades: Zero-Search Difference-Graph Bounds Elision, 7.6x Parallel Build Revival (-export_dynamic), al profile/map/show/guide, Manifest Caps & 16K Symbol Table"
kind: milestone
phase: P15
status: shipped
commits: 6c3592c4
studies: S-01, S-06, S-08, S-10, S-21
summary: "Shipped DiffGraph witness replay & binary-search bounds elision (beating Blood on TS), -export_dynamic 7.6x parallel build fix, al profile/map/show/guide, al audit --caps, al test --seed & 16K symbol table."
---

## Summary of Phase 30

Following our head-to-head benchmark of opencode/Anomaly's **Blood `v0.0.19`** vs `al` (`docs/research/35-al-vs-blood-benchmark-and-architecture.md`, `Benchmarks/cross_lang/bench.blood`), we shipped every high-leverage architectural & DX win in pure self-hosted `al` (`proven mod` where pure, `0` lint, `<= 500`L/file), differentially verified against **Z3 5.3.1** (`41/41` checks, `0` soundness bugs):

1. **Zero-Search Difference-Graph Witness Replay & Relational Bounds Elision (`t433` — `B1`):**
   - **`proven mod compiler.verify.diff_graph`** (`362`L, `0` lint, `effects no_alloc, no_recursion`) wired directly into `PureCapiOps.emitOneBody` (`compiler/driver/al_pure_capi_ops.al`):
     - Independently replays difference-path (`replayDiffPath`) and negative-cycle (`replayNegCycle`) witnesses with checked 64-bit arithmetic and zero search/allocation.
     - Proves binary-search midpoints (`lo < hi <= n => mid = lo + ((hi - lo) >> 1) < n`) and post-loop ternary clamps (`lo < n ? lo : n - 1 < n` under `n != 0`) directly in Bin-IR.
     - **Impact:** `19_bsearch_diff_graph.al` emits a **7-instruction branchless ARM64 loop with 0 bounds traps** (`al-profile-prove: 2 proved, 0 checked, 100% loop-proved`), and `Benchmarks/cross_lang/bench.al` `queryTimestamps` (`3/3` loop-proved) dropped from `108.40 ms` to **`98.84 ms`**, beating **Blood `v0.0.19`** (`106.64 ms`) by `7.8 ms` (`+7.9%`)!

2. **Fixed macOS `-dead_strip` Stripping of Parallel Worker Symbols & Raised Symbol Table to 16,384 Slots (`t435` — `B2`):**
   - **`compiler/driver/al_pure_llvm_link.al`:** added `-export_dynamic` alongside `-dead_strip` on macOS executables, restoring `alPureShardWorker`, `alPureFeWorker`, and `alPureLlvmPreloadWorker` for `dlsym(RTLD_DEFAULT, ...)`.
   - **Impact:** 192-file self-host `-O3` build sped up **`7.6×`** (`11,800 ms` -> **`1,552 ms`**), self-host `verify` dropped from `108 ms` -> **`67.98 ms`**, and `--cache` warm seal hits dropped to **`< 50 ms`**.
   - **`compiler/sema/symbols_meta.al`, `al_pure_cli.al`, `al_pure_par.al`, `al_pure_fe_par.al`:** scaled the open-addressed `SemaTable` from `4096` slots to `16,384` slots (`fileCount > 128 ? 163_840 : 40_960`), cleanly supporting 192+ module self-hosting and large multi-hundred-module workspaces.

3. **Proof-Elimination Profiler, Agent/Dev Inspection Commands, Manifest Capability Sandboxing & Deterministic Test Replay (`t434` — `B3`–`B6`):**
   - **`proven mod compiler.verify.profile_prove`** (`160`L) + **`compiler/driver/al_pure_profile.al`** (`297`L): `al profile --prove [--auto]` (per-function `proved/total` & `% loop-proved`), `al profile --static` (ARM64 Mach-O/ELF `.text` size, `BRK` traps, `BL` calls, branches), `--self-profile`, and `al test --seed N`.
   - **`compiler/driver/al_pure_inspect.al`** (`311`L): `al map [--sig] [--deps] [--auto]`, `al show [--callers] [--auto]`, and `al guide [overview|prove|perf|ffi|caps|list]`.
   - **`proven mod compiler.verify.manifest_caps`** (`215`L): parses `[capabilities]` (`allow`/`caps` + `ffi_symbols`) from `al.toml` and enforces default-deny compliance in both `al audit --caps al.toml` and `al pkg check`.
   - Added E2E suite `compiler/tests/sh42_phase30_blood_upgrades.al` and registered all Phase 30 compiler modules plus `std/formal/diff_graph.al` and `std/testing/pbt.al` in `al_tests/run_all.sh`.
