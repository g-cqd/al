---
id: J-023
date: 2026-12-23
title: Phase 12 — 203x SwissTable & 104x Crypto Speedups, Security Closure (SR-27..SR-30), 406/406 Test Suites, & bSOTA Rounds A–M
kind: milestone
phase: P12
status: shipped
commits: 077d34b, 9ee6f3f, cfa5027, f024083, 0f18a60, 905a108, a9de8a4, f52095f, 722c9b9, e0c7b2f, 8cce799, b3d18b8, acf6c62
studies: S-01, S-06, S-08, S-10, S-21
summary: "Closed full t331-t342 backlog: 203x Dictionary & 104x ChaCha20 speedups, SR-27..SR-30 fixes, 406/406 PASS suites, live al cert-ct/lsp/doc/mutate CLI tools, and proven Round A/F/H modules."
---

## Summary of Phase 12 (`t331`–`t342` Complete Backlog Closure)

1. **WASM & Phase S4 Compiler Speed (`077d34b`, `b296805`, `9ee6f3f`):**
   - Migrated both `g-cqd/Sudoku` (`sudoku.wasm` `-19.3%` smaller, `32.4 KB`) and `g-cqd/Taquin` (`taquin.wasm`) to 100% pure-`al` `--target wasm32 -O3`, wired `al format [--check|-i]`, fixed `Span<u16/i16/i8>` strides, and added `type Alias = T`, hardware `Bits.{leadingZeros,popcount}`, and protocol-constrained generic struct monomorphization.
   - Shipped Phase S4 (`pruneDeadModuleFns`, reusable per-worker `LLVMTargetMachine`, background `alPureLlvmPreloadWorker`): `1-line -O0` **`72.5 ms`**, `1-line -O2` **`110 ms`** (`8.7×` faster vs baseline), `Warmup -O2` **`817 ms`**.

2. **Codegen & Crypto Performance Breakthrough (`cfa5027`, `f024083`):**
   - Added `inlinehint` on small helpers, `!prof` cold-trap branch weights, constant-divisor trap elision, full wasm32 baseline features, 8-byte GEP scalar field ops on `%al_obj` pointers & stack locals, and a **sound nested-DIT scope elimination pass** (`compiler/driver/al_pure_llvm_opt.al`, preserving 100% of outer `PSTATE.DIT` + `csdb`).
   - Measured `-O3` speedups on M2 Pro: SwissTable `Dictionary<u64, u64>` `0.8 -> 162.7 M ops/s` (**`203.4×`**), `ChaCha20.xorStream` `6.33 -> 658.3 MB/s` (**`104.0×`**), `SHA256.hash` `3.74 -> 215.4 MB/s` (**`57.6×`**), `SipHash.hash13U64` `1.05 -> 21.87 M ops/s` (**`20.8×`**), `SHA256.hashSimd` **`1,969 MB/s`**, `ChaCha20.xorStreamSimd` **`1,883 MB/s`**.

3. **Security & Soundness Closure (`SR-27`, `SR-28`, `SR-29`, `SR-30` — `0f18a60`, `722c9b9`, `e0c7b2f`, `8cce799`):**
   - **`SR-27` (`AL-SEC-07/09/12/14`, `AL-BUG-17/21`):** Unconditionally rejected `Span(capacity:)` (constant & dynamic) in `effects no_alloc`, omitted LLVM `willreturn` on calls/loops/traps, verified `--target wasm32` `proven mod`, and fixed `checker_walk.al` `else if` AST dispatch.
   - **`SR-28`:** Enforced the documented `<= 4096` stack ceiling on `Span<T>(capacity: N)` in both LLVM and C11 backends (routing `N > 4096` safely to the RAII heap, verified with a 12 MB `Span<u32>(capacity: 3_000_000)` test).
   - **`SR-29` (Round B):** Closed LLVM `SelectOptimize` CT-6 bypass with opaque inline-asm `ConstantTime.select` (`csel`/`cmovne`), added ARMv8.5 Blade `ConstantTime.specBarrier()` (`.inst 0xd50330ff` / `lfence`), and built `proven mod` `compiler/verify/post_ra_ct.al` wired as **`al cert-ct <bin|obj.o>`** (`0.02 ms` Mach-O/ELF64 ARM64 certifier catching branches, `udiv`, DMP GPR/NEON spills, `TST` immediate flags, and `SECRET_MEM_INDEX` S-box loads).
   - **`SR-30` (Rounds C, D, G):** Gated `--whole-program` atomic demotion on closed-world thread-spawn/signal scanning (`async`/`TaskGroup`/`pthread_create`/`sigaction`/`dispatch_async`), propagated flags into `PurePar.buildParallel`, and added `proven mod` `compiler/verify/proof_token.al` (`ProofToken`+LRAT+`freeze`, `AtomicOrderWitness`, GPU `--ftz` `FloatFtzBound`).

4. **Formal Proof, Developer Tooling & bSOTA Rounds A, F, H, I, M (`905a108`, `a9de8a4`, `f52095f`, `b3d18b8`, `acf6c62`, `d7f6872`):**
   - Upgraded `75/75` pure `compiler/` modules (`68.4%` compiler, `73.8%` `std/`) to `proven mod` and grew RUP-certified struct `invariant {}` blocks across `std/` and `compiler/`.
   - Expanded live unit test suites from `344` → **`406 / 406 PASS` (`12s`)** (100% of headless `std/` + `+44` new `compiler/` suites).
   - Wired real pure-`al` developer tools (`compiler/driver/al_pure_dev_tools.al`): **`al lsp`** (LSP 3.17 stdio JSON-RPC server with spaced-JSON & `\n`-unescaped live `AlStyleLinter` diagnostics), **`al doc`** (Markdown API extractor), and **`al mutate`** (MutDafny spec-clause & operator mutation census).
   - Shipped `proven mod` **`compiler/verify/layout_synth.al`** (Round A bit-width/SoA layout synthesizer + bijection certifier, `13` RUP proofs), **`compiler/verify/simd_dfa_synth.al`** (Round F 256-byte certified SIMD nibble-LUTs + SWAR UTF-8 + HTTP `\r\r\n` smuggling guard), and **`std/concurrency/raft.al`** (Round H crash-recovery Raft state machine + Figure-8 commit safety + `DurableReceipt`, `4` RUP proofs).
   - Synced `docs-site/` and `editors/vscode-al/` to pure-`al` (`d7f6872`) and audited sibling prototypes (`al-http`, `al-ui`) and upstream LLVM issue packages (`LLVM-ADV-05`, `LLVM-ADV-01` in `docs/security/UPSTREAM_LLVM_REPORTING_PLAYBOOK.md`).
   - **Verification:** `bash scripts/gate.sh` all 7 steps green — 3-Compiler Wheeler DDC bit-identical SHA-256 `a3e529024fe8131e986f9e79d492121089c73c1acabf8e994d7235e5673d19cb`, **`552 / 552`** files `0` lint violations (`<= 500` lines), **`406 / 406`** tests PASS, `11/11` cache soundness, `12/12` examples, Stage-2 `build/al` installed to `~/.local/bin/al`.
