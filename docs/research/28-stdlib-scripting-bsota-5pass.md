# 5-Pass Whole-Scope Assessment & bSOTA Research: Compiler Backend, Proof/Test Coverage, DevTools, and 5 Major `std/` + Scripting Expansions

**Date:** 2026-12-22  
**Baseline:** `al` 100% pure-`al` self-hosted compiler (`8c7a23c3`), `555/555` files `0` lint, `434/434` tests PASS (`12s`), `11/11` cache soundness, `12/12` native executable examples, `9/9` DevTools/CT E2E, `zed-al` + `vscode-al` live, `build/al` 3-compiler Wheeler DDC verified.

---

## 1. Strategic Sequencing (4-Pass Scope Assessment + Pass-5 Red-Team)

Executing in **bottom-up dependency order (Stages 1 → 8)** avoids retrofitting every new standard library module twice:

1. **Stage 1 (Backend & Codegen V5 — `t350`–`t351`):**
   - **1A (`t350`):** `const self` by-`ptr` (`readonly`), internalizing non-exported generic specializations (`Taquin` WASM beats Swift!), `LLVMBuildInBoundsGEP2`, and AX-1-gated `nuw`/`nsw` on proven/range-checked loop counters.
   - **1B (`t351`):** Compact exact-size `%al_obj1`/`2`/`4`/`8` tiers (eliminating 512-byte `%al_obj` stack frame bloat for every new `Deque`, `BitSet`, `ProcessOutput`, `VerifiedView`, and `AsyncChannel`!).
2. **Stage 2 (Proof & Test Coverage — `t352`–`t353`):**
   - Push `std/` `proven mod` coverage to `85%+`, `std/` RUP struct invariants to `45+`, and `compiler/` unit tests to `70%+` (`460+` suites) before scaling out new `std/` domains.
3. **Stage 3 (IDE & DevTools — `t354`):**
   - Cross-file `textDocument/definition`, semantic `textDocument/completion`, `al lsp` diagnostics on `didSave`, and `zed-al` + `vscode-al` sync.
4. **Stage 4 (Optimized Collections — `std/collections/`):**
   - `Deque<T>` (power-of-2 ring buffer, `O(1)` ends, zero-shift), `BitSet` (64-bit word + hardware `ctz`/`popcount` iteration), `Heap<T>` (4-ary cache-friendly `d`-ary heap), `OrderedSet<T>` / `OrderedDictionary<K, V>` (SwissTable index + dense `Array`), `SmallVec<T, N>` (inline SSO + heap promotion), `BTreeMap<K, V>` (cache-line B-tree).
5. **Stage 5 (Subprocess & Process Handling — `std/process/`):**
   - `proven mod` `CommandSpec` (structured `argv` — zero shell injection by construction!), `ProcessExit` / `ProcessLimits` / `EnvPolicy` (`inherit` / `scrubbed` / `allowlist`), `posix_spawn` + `POSIX_SPAWN_SETSID`/`SETPGROUP` (no `fork()` in multithreaded hosts!), non-blocking `poll(2)` simultaneous stdout/stderr drain (zero pipe-buffer deadlock!), hard byte caps & timeout PGID-tree `SIGTERM → SIGKILL` teardown, `ProcessPipeline` (`a | b | c`), and streaming `ChildProcess`.
6. **Stage 6 (Serialization — `@derive(Codable/Proto/Binary)` + `std/encoding/`):**
   - **6A (`compiler/`):** Compile-time `@derive(Codable)` / schema field-table emission (zero runtime reflection!).
   - **6B (`std/encoding/`):** High-level ergonomic `JSONCodec` (backed by existing `850 MB/s` `proven` `JSONTape` + `JSONWriter`), `ProtoCodec` (backed by `proven` `ProtoWire`/`ProtoFrames`), and **`std/encoding/binary/verified_view.al`** (`rkyv`/Cap'n Proto/FlatBuffers-inspired **zero-copy, `O(N)` bounds-verified aligned binary frame** with `proven` magic/version/checksum/offset-table validation — `O(1)` field reads directly on `Span<u8>` / `mmap` with ZERO deserialization allocation!).
7. **Stage 7 (Async Algorithms & `for await` — `compiler/` + `std/concurrency/async/`):**
   - Language `for await x in stream` lowering over `AsyncSequence` / `AsyncIteratorProtocol`, bounded MPSC/SPSC `AsyncChannel<T>` (explicit backpressure, cancellation-safe), `AsyncTimerSequence`, and Swift-Async-Algorithms-inspired combinators (`merge`, `zip`, `chain`, `debounce`, `throttle`, `chunks`, `combineLatest`, `buffered`) with structured task-tree cancellation.
8. **Stage 8 (Python-like Scripting Ergonomics & Fast Iteration — `compiler/` + `std/io/` + `examples/scripts/`):**
   - **8A (`compiler/`):** `#!/usr/bin/env -S al run` shebang skipping, implicit script mode (top-level statements without boilerplate `mod`/`fun main`, auto-prelude `Console`/`File`/`Path`/`Process`/`JSON`), `al -e 'expr'` one-liner execution via in-process LLVM 23 ORC LLJIT (`< 30 ms` cold!), `al watch` hot-reload, and `al repl`.
   - **8B (`std/io/` + `examples/scripts/`):** `std/io/path.al` (`Path` join/parent/extension/stem/normalize/traversal-safe `joinConfined`), `File.readText` / `File.writeText` / `File.readLines` / `Dir.list` / `Glob.match`, and showcase scripts (`examples/scripts/`).

---

## 2. Pass-5 Red-Team Invariants (Enforced Across All 5 Expansions)

1. **Zero Shell Injection by Construction (`std/process/`):** `Process.run(executable, args: Span<Str>)` NEVER invokes `/bin/sh -c` unless the caller explicitly opts into `Process.shell(...)` (marked `effects io<process>, untrusted`).
2. **Zero `fork()` in Multithreaded Hosts (`std/process/`):** Strictly `posix_spawn` + `posix_spawn_file_actions` + `POSIX_SPAWN_SETPGROUP` (eliminating mutex deadlock hazards with `TaskGroup`/`async let` pthreads and libdispatch).
3. **Zero Pipe Deadlock (`std/process/`):** Always drain stdout and stderr concurrently via `poll(2)` on non-blocking FDs with explicit `maxOutputBytes` caps (`<= 64 MiB` fail-closed).
4. **Zero Unbounded Async Memory (`std/concurrency/async/`):** Every `AsyncChannel` and `buffered`/`debounce` combinator requires an explicit positive capacity (`invariant { self.capacity >= 1 }`) and structured cancellation propagation.
5. **Zero Unaligned / Out-of-Bounds Binary Views (`std/encoding/binary/`):** Every `VerifiedView` validates `(magic, version, totalLen, fieldTableOffset, alignment, non-overlapping spans)` in a single `proven` linear pass (`effects no_alloc, no_recursion`) before returning a read handle.
6. **Zero `512`B Struct Bloat (`Stage 1B`):** Exact-size `%al_obj1/2/4/8` tiers keep small collection/iterator/view structs in registers (1–4 words) instead of spilling 512 bytes.
7. **Zero Scripting Safety Compromise (`Stage 8`):** Script mode (`al run script.al` / `al -e`) runs the exact same type/ownership/bounds checker and LLVM 23 ORC LLJIT as compiled binaries — Python ergonomics with `-O2`/`-O3` native ARM64 speed and 100% memory safety.

---

## 3. Clean Disjoint Two-Lane Execution Split

| Stage | `main` Lane (`compiler/`, `seed/`, `std/collections\|concurrency\|crypto\|http/h2`, `docs/journal/`) | `thread-13` Lane (`docs/research/`, `std/process/`, `std/encoding/`, `std/io/`, `std/text/`, `std/graphics\|ui\|net\|http\|bench/`, `scripts/`, `editors/`) |
|---|---|---|
| **Stage 1** | `t350`–`t351`: Codegen V5 (`const self` ptr, internalize generics, `InBoundsGEP`, `nuw`/`nsw`, compact `%al_obj1/2/4/8`) | Research archival (`28-*`), live-audit Stage 1A/1B diffs, benchmark `bench_runtime.sh` |
| **Stage 2** | `compiler/` proofs & tests (`460+` suites) | Disjoint `std/` `proven mod` (`80%+`) & RUP struct invariants (`40+`) |
| **Stage 3** | `al lsp 1.3` cross-file `definition` + `completion` | `scripts/test_devtools_e2e.sh` + `editors/{zed-al,vscode-al}` sync |
| **Stage 4** | `std/collections/{deque,bitset,heap,ordered_set,ordered_dict,small_vec}` | Benchmarks in `scripts/bench_runtime.sh` & `std/bench/` |
| **Stage 5** | Review / compiler support if needed | **`std/process/`** (`command.al`, `posix_spawn.al`, `process.al`, `pipeline.al`) + full TDD & RUP proofs |
| **Stage 6** | **6A:** `@derive(Codable)` compiler lowering | **6B:** `std/encoding/binary/verified_view.al` + `json/codec.al` + `protobuf/codec.al` |
| **Stage 7** | `for await` + `std/concurrency/async/` | Live-audit, adversarial cancellation/backpressure tests & benchmarks |
| **Stage 8** | **8A:** Shebang + script mode + `al -e` + `al watch` + `al repl` | **8B:** `std/io/path.al`, `File.readText`/`writeText`/`Glob`, `examples/scripts/`, Zed/VS Code shebang/script support |
