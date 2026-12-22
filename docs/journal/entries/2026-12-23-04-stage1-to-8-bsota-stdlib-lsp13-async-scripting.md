---
id: J-025
date: 2026-12-23
title: "Phase 15 — Stages 1–8 bSOTA Execution: By-Ptr Const-Self, 79.1% Compiler Tests, al lsp 1.3, 7 Collections, std/process, @derive(Codable), for-await Async & Instant ORC JIT Scripting (488/488 PASS)"
kind: milestone
phase: P14
status: shipped
commits: 92aa98c, c6b3279, 1cbd345, 1804069, 698532c, c02f6cc, 1b296c8, 783c78b, 4e2dd2e, d602534, 0a9d255, 974c134
studies: S-01, S-06, S-08, S-10, S-21
summary: "Shipped Stages 1-8 bSOTA roadmap: Taquin beats Swift WASM, 79.1% compiler tests, al lsp 1.3 + HTML doc + mutate, 7 collections, std/process, @derive(Codable), for-await async, 25.7ms JIT scripting (488/488)."
---

## Summary of Phase 15 (Stages 1–8, `t350`–`t367`)

1. **Stage 1 — Compiler Backend & Codegen (`92aa98c`, `1cbd345`, `t350`–`t351`):**
   - `Wire.symMutatingSelfBit()` (bit 52), `readonly` `const self` passed by `ptr` (zero 512 B copy on field reads/method calls), `private` generic internalization (`flags & 128`), and `LLVMBuildNUWAdd` (`api[115]`) on AX-1-gated range loop counters -> **`Taquin 4x4_wd(20)` `891.89 ms (47.08 M/s)` & `wd_init` `1.00 ms` beat legacy Swift Stage-0 (`893.49 ms` / `1.05 ms`)**.
   - `objectUndef` (`op == 41, aux == 1` -> `LLVMGetUndef([64 x i64])`) for `Optional.some`, tuples, payload enums, strings, sub-struct extracts, and full-arity memberwise struct literals, plus word-exact `zeroInitWords` (`<= 16` live words) in `bindInitSelf`.

2. **Stage 2 — Pure `proven mod` Upgrades & `79.1%` Compiler Tests (`698532c`, `c02f6cc`, `t352`–`t353`):**
   - Upgraded `+9` pure `std/{concurrency,crypto,http/h2}` modules to `proven mod` (`100%` of `std/http/h2/` 13/13, `100%` of pure `std/crypto/` 18/18, `100%` of pure `std/concurrency/` 7/7).
   - Fixed 4 legacy compiler tests (`cfg.al`, `deadcode.al`, `parse_mod.al`, `protocol_axiom_tests.al`) and added `+29` new pure compiler unit test suites -> **`144 / 182 = 79.1%` compiler coverage**.

3. **Stage 3 — `al lsp 1.3`, Searchable HTML `al doc`, & Executable `al mutate` (`4e2dd2e`, `d602534`, `t354`–`t355`):**
   - Upgraded `al lsp` to **v1.3**: cross-file `use` `definition` & `hover` (resolving `al.std.*` -> `std/*.al`), `textDocument/completion`, `textDocument/rename`, and `textDocument/codeLens` (`al.verify` + `al.test` badges).
   - Added standalone client-side searchable HTML5 output to `al doc -o *.html` (`0.52 ms`) and real in-process FormalSAT `SpecVerifier.verifyModuleSpecs` operator mutation kill-score execution to `al mutate`.

4. **Stage 4 — World-Class Optimized Collections (`0a9d255`, `t356`–`t358`):**
   - Shipped 7 new collections in `std/collections/`: `Deque<T>` (**`1.89 B ops/s`**), `proven mod` hardware-`popcount64`/`ctz64` `BitSet256`/`BitSetOps` (**`557 M ops/s`**), single-alloc NEON SwissTable `Set<T>`, `OrderedSet<T>`, `OrderedDictionary<K, V>`, 4-ary `MinHeap` (**`532 M ops/s`**) + double-ended `MinMaxHeap`, and 128 B Apple Silicon cache-line `BTreeMap`/`BTreeSet` (**`56.3 M ops/s`** at 1,024 keys).

5. **Stages 5 & 6 — `std/process`, Zero-Copy `VerifiedView`, JSON/Proto Codecs, & `@derive(Codable)` (`c6b3279`, `1804069`, `1b296c8`, `974c134`, `t359`–`t362`):**
   - `std/process/{mod,types,posix,process,pipeline}.al` (`proven mod`, `56` RUP proofs): `posix_spawn` + `poll(2)` + PGID timeout + 2-stage kernel `pipe(2)` `ProcessPipeline.pipe2`.
   - `std/encoding/binary/verified_view.al` (`proven mod`, **`603 M ops/s`** O(1) `readU64`), `std/encoding/json/codec.al` (`JSONEncoder`/`JSONCodec`), and `std/encoding/protobuf/codec.al` (`ProtoEncoder`/`ProtoCodec`).
   - Compiler `@derive(Codable)` (`aux & 0x4000`) + `@field(N)` (`(N & 0xFF) << 8`) attribute capture + `proven mod compiler.emit.codable_synth` wired into `al expand [-o out.al]` (`0.16 ms`, failing closed on duplicate tags).

6. **Stages 7 & 8 — `for await` Async Algorithms & Instant ORC LLJIT Scripting DX (`783c78b`, `974c134`, `t363`–`t367`):**
   - `for await x in stream` parser & lowering + `proven mod` `std/concurrency/async/{core,combinators,time_channel}.al` (`PollValue`, `WaitInterest`, `VirtualTestClock`, `AsyncRange`, `AsyncChain`, `AsyncMerge`, `AsyncZip`, `AsyncCombineLatest`, `AsyncWindowOps`, `AsyncDebounce`, `AsyncThrottle`, bounded `AsyncChannelState` with linear `cancelAndDrain`).
   - `#!` shebang in `proven` `lexer.al`, nested `"..."` inside `"\(...)"` in `proven` `scanners.al`, `std/io/path.al` (`Path` + `joinConfined` + `Glob`), `File.{readText,writeText,exists}`, `examples/scripts/repo_audit.al`, and `compiler/driver/al_pure_script.al` powering **`al -e '...'` (`25.7 ms` cold)**, **`al script.al` / `#!/usr/bin/env al` script mode**, and interactive **`al repl`**.
   - **Full 10-step `scripts/gate.sh` 100% green:** 3-Compiler Wheeler DDC bit-identical SHA-256 `3299852b001fc1aa560638749b5f223db2d4522539f0317ece3d98eb81cf67f5`, `145` compiler modules, `295` RUP proofs, **`579 / 579`** files `0` lint violations (`<= 500` lines), **`488 / 488` tests PASS**, `11/11` cache, `12/12` examples, `9/9` devtools.
