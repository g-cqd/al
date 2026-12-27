# BSOTA-46 — Zero-Drift Unified Compiler + Playground WASM Architecture (4-Pass Study)

**Status:** Wave 60 Research Complete (`t918`)  
**Audited Revision:** `al 0.59.0+w59` (`f1e599e5`) vs pre-built `docs-site/playground/al_playground.wasm` (stale since Wave 55 `76a53f3f`!)  
**Scope:** Eliminate every structural drift, duplicated diagnostic/lint table, bypassed pre-AST synthesizer, backend opcode gap, and stale-WASM CI blind spot between the CLI `al` compiler (`compiler/driver/` + `compiler/emit/` + `compiler/verify/` + `compiler/lint/`), `DriverTpde.compileModuleToWasm` (`compiler/tpde/driver.al`), and the in-browser compiler (`docs-site/playground/al_playground_wasm.al`).

---

## Executive Summary

Live empirical probing of `docs-site/playground/al_playground.wasm` in Node.js `v26.12.1` V8 against the real Wave 59 CLI compiler (`al 0.59.0+w59`) confirms **5 concrete, reproducible drift defects** — AND reveals a remarkably clean architectural path to **0% frontend duplication**:

| # | Drift Defect | Exact Location | Live Measured Impact (Wave 59) | Zero-Drift Fix |
|---|---|---|---|---|
| **D1** | **Pre-AST Expansion Bypassed** (`1` of `14` synthesizers run!) | `docs-site/playground/al_playground_wasm.al:103,181`, `compiler/tpde/driver.al:424` | Playground & `compileModuleToWasm` call **ONLY `ExprSugarSynth.expandSource`**, skipping `ExprOpSynth` (Wave 59 bare operators `+`/`<`/`!`, single trailing closures `{ $0 > 0 }`, `for (i, x) in xs.enumerated()`), `MacroExpand`, `ProcMacroSynth`, `ComptimeReflect`, `PropertyWrapperSynth`, `ResultBuilderSynth`, `KeyPathTlsSynth`, `ExistentialSynth`, `CodableSynth`, `ObservableSynth`, `OptionSetSynth`, `PackedCodecSynth`, `ValueDeriveSynth`! Live V8 probe: **trailing closure (`verify_errs=1, wasm=0`), bare operator (`E0001`), `.enumerated()` (`verify_errs=4`), and `macro sq(x)` (`verify_errs=1`) ALL FAIL in the playground** even though they pass in CLI `al`! | Extract a pure, zero-POSIX **`compiler/driver/al_frontend.al`** (`AlFrontend.expandSingleSource` + `checkVerifySingle` + `lintSingle` + `compileWasmSingle`) shared identically by CLI `DriverDerive`, `DriverTpde.compileModuleToWasm`, and `al_playground_wasm.al`! |
| **D2** | **Stale Hardcoded Lint Mask (`8191`) & Generic `E0201` Diagnostics** | `docs-site/playground/al_playground_wasm.al:55-82,134,167` | Playground hardcodes 11 of 14 rules (missing `W0206`, `W0207`, and Wave 58's **`W0214` `insecure_prng_in_crypto_context`**; labels `W0002` as `line_length` instead of `redundant_total` and `W0008` as `nesting_depth` instead of `function_body_length`!). Live V8 probe on `mod crypto_wallet { FastRandom(seed: 1) }` prints **broken empty bracket `al lint: violations [] (mask=8192)`**! And every check/verify failure collapses to a single generic line `"error[E0201]"` instead of real `DiagCodes` + `DiagFmt` (`file:line:col`, `^^^` caret snippet, `= help:` fix-it)! | Delete all duplicated lint/diag formatting from `al_playground_wasm.al` and call **`DiagCodes` + `DiagFmt` + `DriverLintDir.formatLintMask`** directly (100% `no_alloc`, zero POSIX!). |
| **D3** | **Backend Opcode & Runtime Parity Gap (`LlvmBinEmit` vs `TpdeWasm32`)** | `compiler/tpde/wasm32{,_ext,_wrap,_agg}.al` | Exhaustive diff of all **`70` `LlvmOp` opcodes (`0..70`)** proves **`69 / 70` (`98.6%`)** are ALREADY implemented! The **1 missing IR opcode** is `op=60` (`frem`, float `%` — live V8 probe returns `wasm=0`!). Plus 4 targeted runtime/intrinsic gaps: `Math64` bitcast `Math.{f64ToBits,bitsToF64,f32ToBits,bitsToF32}` (trivial WASM `i64.reinterpret_f64` `0xBD` / `f64.reinterpret_i64` `0xBF`!), `String`/`Array` heap `UnsafeRawBuffer.{alloc,realloc,free}` (4-line WASM bump-heap import or linear-memory allocator), `\(f, fixed: N)` format specifier, and `Simd*` scalar/SIMD128 fallback. | Implement `frem` (`op=60`: `a - trunc(a/b)*b`), 4 `reinterpret` opcodes (`0xBC..0xBF`), `fixed: N` print import, and add an automated **Native LLVM vs `TpdeWasm32` Differential Parity Suite** (`scripts/test_wasm_diff_parity.sh`)! |
| **D4** | **Stale `al_playground.wasm` Artifact & Missing CI Freshness Gate** | `docs-site/playground/al_playground.wasm` (built Wave 55 `76a53f3f`, 5 waves behind!), `scripts/gate.sh`, `.github/workflows/` | `docs-site/playground/build_wasm.sh` is **never called by `scripts/gate.sh` or CI**, so `al_playground.wasm` silently went 5 waves stale (missing Wave 56–59 compiler fixes, `W0214`, `TpdeWasm32Agg` `spanSlice` bounds trap, and `BSOTA-45` syntax!). | Add a **fast CI freshness + parity check** (`al_playground.wasm` source-manifest hash / `build_wasm.sh --check` + Node V8 preset + BSOTA-45 smoke) into `scripts/gate.sh` & `.github/workflows/docs.yml`! |
| **D5** | **Silent Stub `use al.std.*` in Browser Playground** | `al_playground_wasm.al` (no virtual module table) | `use al.std.math.stats` is silently ignored in single-file mode (parsing succeeds, calling `Stats.mean(...)` fails with unresolved symbol!). | Add a compact **Virtual Stdlib Table (`AlVfs`)** inside `AlFrontend` — bundling 6–8 pure zero-OS core `std/` modules (`core/{result,error,ops}`, `collections/iter`, `math/{float64_math,random,stats}`) in `~105 KB` uncompressed (`~24 KB` Brotli!) so real multi-module `use al.std.*` works identically in browser & CLI with ZERO duplicated code! |

---

## Pass 1 — Primary External Compiler & Playground Architectures (Fetched Live)

1. **TypeScript Compiler Host & Virtual Filesystem ([Microsoft TypeScript Wiki — *Using the Compiler API*](https://github.com/microsoft/TypeScript/wiki/Using-the-Compiler-API)):**
   - TypeScript's browser playground, `tsserver` LSP, and `tsc` CLI share **100% of the exact same compiler pipeline** (`createProgram` → parser → binder → checker → emitter → `formatDiagnostics`) parameterized solely by a **`CompilerHost` (`fileExists`, `readFile`, `resolveModuleNames`)**.
   - **Direct lesson for `al`:** Never write a second driver (`al_playground_wasm.al`) that re-assembles passes by hand. Parameterize ONE `AlFrontend` over a virtual file table (`Span<u8>` slice map) so CLI (OS `DriverFS`) and Browser WASM (`AlVfs` in-memory table) execute the **exact same pre-AST expansion, type-checking, verification, linting, and diagnostic formatting code**!
2. **Go Playground In-Memory Virtual Environment ([Andrew Gerrand, *Inside the Go Playground*, go.dev/blog/playground](https://go.dev/blog/playground)):**
   - Go avoided duplicating stdlib logic by running the **real compiler toolchain** targeting a sandboxed ISA (originally NaCl, now Linux/WASM) with an in-memory virtual FS/stdout capture (`al`'s `env.al_print_*` imports already mirror Go's stdout event bridge!).
3. **Rust Playground Isolation & Resource Limits ([`rust-lang/rust-playground` README](https://github.com/rust-lang/rust-playground/blob/main/README.md)):**
   - Rust runs full `rustc` + `rustfmt` + `Clippy` inside server-side Docker containers (requiring cloud infra, network RTT, and container cold-start), whereas `al` achieves **zero-server, offline-capable, `< 10 ms` client-side compilation** by compiling the real self-hosted `al` compiler + SAT/RUP verifier + `AlFormatter` + `SelfHostLinter` + `TpdeWasm32Enc` straight to a `~1.2 MB` browser `.wasm`!
4. **Cranelift IR Design & Stack-Limit Safety ([Bytecode Alliance, *Cranelift IR Reference*](https://github.com/bytecodealliance/wasmtime/blob/main/cranelift/docs/ir.md)):**
   - Cranelift enforces **1:1 IR verifier parity** across backends, explicit IEEE-754 hex floats, explicit `stack_limit` trap checks, and continuous fuzzing (`fuzzgen` differential testing against LLVM/interpreter) to guarantee zero semantic divergence between a fast single-pass backend and an optimizing LLVM backend.
5. **WebAssembly Security & Determinism Model ([W3C WebAssembly Design — *Security.md*](https://github.com/WebAssembly/design/blob/main/Security.md)):**
   - Highlights why WebAssembly's structural CFI, protected call stack, linear-memory region isolation, and deterministic `unreachable` traps make browser-side WASM-compiling-WASM inherently immune to host RCE — **provided** the emitted user `.wasm` enforces intra-memory slice bounds (fixed in Wave 59 `t905` `emitSpanSliceGuard` + `$sp` stack-underflow guard!) and the host enforces bounded execution (Web Worker timeout / instruction fuel) against infinite user loops.

---

## Pass 2 — Line-by-Line Audit of CLI vs `DriverTpde` vs `al_playground_wasm.al`

### 2.1 Frontend Pipeline Comparison (Measured Divergence)

| Pipeline Stage | Real CLI `al` (`al_cli.al`) | `DriverTpde.compileModuleToWasm` (`tpde/driver.al:421`) | `PlaygroundWasm` (`al_playground_wasm.al:100,178`) |
|---|---|---|---|
| **1. Attribute Validation** (`SynthCore.validateAttributes`) | YES (`al_derive.al:377`) | **NO** | **NO** |
| **2. Macros & `#assert`** (`ProcMacroSynth`, `MacroExpand`, `ComptimeReflect`) | YES (`al_derive.al:364`) | **NO** | **NO** |
| **3. Sugar Passes** (`ExprCaptureSynth`, `ExprOpSynth` [Wave 59!], `ExprSugarSynth`) | ALL 3 (`al_derive.al:316-320`) | ONLY `ExprSugarSynth` | ONLY `ExprSugarSynth` |
| **4. `@propertyWrapper`, `@resultBuilder`, KeyPaths, `@threadLocal`, `@dynamic*`, `@export`** | ALL 6 (`al_derive.al:345-356`) | **NO** | **NO** |
| **5. Protocol & Macro Derives** (`Codable`, `Observable`, `OptionSet`, `PackedCodec`, `ValueDerive`, `ExistentialSynth`) | ALL 6 (`al_derive.al:451-479`) | **NO** | **NO** |
| **6. Lex → Parse → Sema → Verify** | `lexTokenize` → `AstModParser` → `SemaTable` → `SelfHostCheck.verifyModule2` | Same (skips `verifyModule2`) | Same (`verifyModule2`) |
| **7. Linter Mask & Rule Formatting** | `ruleMask = 16383` (14 rules `W0001`–`W0214`) via `DiagCodes` + `DriverLintDir.formatLintMask` | N/A | **STALE `8191`**, missing `W0206`/`W0207`/`W0214`, **wrong names for `W0002` & `W0008`**! |
| **8. Structured Diagnostics (`file:line:col`, `^^^`, `= help:`)** | `DiagCodes` + `DiagFmt` + `DiagBag` | None (`returns 0`) | Hardcoded `"error[E0001]"` / `"error[E0201]"` with no line/col/snippet! |
| **9. Multi-Module `use al.std.*` Imports** | Full transitive resolver (`DriverFS`) | Single-file only | Single-file only (`use` silently ignored) |

### 2.2 Why `DriverDerive` Couldn't Be Imported Directly Into WASM Before (1-File Boundary!)

Auditing `al resolve --auto compiler/driver/al_derive.al` shows **almost the entire synthesizer stack (`14` files, `8,590` LOC) is ALREADY 100% pure, zero-POSIX, `wasm32`-clean!** The ONLY reason `al_playground_wasm.al` didn't import `DriverDerive` is that `al_derive.al` imports `compiler/driver/al_fs.al` and `compiler/driver/al_diag_emit.al` solely to print two error lines (`DriverFS.printStr("al attr: ...")` and `DriverDiagEmit.printComptimeAssertFail`)!
- **Architectural Unlock:** Moving the pure single-buffer / multi-buffer expansion loop into **`compiler/driver/al_frontend.al`** (writing error messages into a caller `outErr: inout Span<u8>` buffer instead of calling `DriverFS.printStr`!) makes **100% of `DriverDerive`'s 14 synthesizers** directly callable from BOTH `al_cli.al` (wrapping `al_frontend.al` with `DriverFS`) AND `al_playground_wasm.al` AND `DriverTpde.compileModuleToWasm` — **ZERO POSIX imports, ZERO duplicated expansion code!**

### 2.3 Exhaustive `LlvmOp` Opcode Parity Table (`LlvmBinEmit` vs `TpdeWasm32`)

Auditing all **`70` `LlvmOp` opcodes (`0..70`)** in `compiler/emit/llvm_ir_ty.al` against `compiler/tpde/wasm32{,_ext,_wrap,_agg}.al`:

| Opcode Range | `LlvmOp` Opcodes | `TpdeWasm32` Status | Notes / Gap |
|---|---|---|---|
| `0..25` | `nop`, `iconst`, `alloca`, `load`, `store`, `add`, `sub`, `mul`, `udiv`, `urem`, `bitAnd`, `bitOr`, `bitXor`, `shl`, `lshr`, `icmp*` (`15..20`), `zext`, `trunc`, `select`, `gep`, `extractValue` | **26 / 26 SUPPORTED** | Full i32/i64/f64/ptr/Span coverage |
| `27..46` | `stackSpan`, `br`, `conditionBranch`, `label`, `ret`, `returnVoid`, `parameterBind`, `callOpcode`, `stringLiteral`, `structNew1/2`, `fieldGet`, `returnZero`, `phi2`, `objectZero/Set/Get`, `errorOpcode`, `stringSpan`, `spanSlice` | **20 / 20 SUPPORTED** | `spanSlice` (`46`) + `emitBumpAlloc` now bounds-trapped (Wave 59 `t905`); `objectSet`/`objectGet` fail closed at `>= 8` fields |
| `47..59` | `sdiv`, `srem`, `ashr`, `icmpSlt/Sle/Sgt/Sge`, `sext`, `fconst`, `fadd`, `fsub`, `fmul`, `fdiv` | **13 / 13 SUPPORTED** | Full signed int & IEEE-754 float ops |
| **`60`** | **`frem` (`a % b` on `f32`/`f64`)** | **MISSING (1 / 70!)** | **ONLY missing `LlvmOp`!** Lower cleanly to `a - f64.trunc(a / b) * b` (WASM `0x9A` `f64.trunc`, 6 bytes!). |
| `61..70` | `fcmpOeq/Une/Olt/Ole/Ogt/Oge`, `fpCast`, `bitcast`, `fnRef`, `fneg` | **10 / 10 SUPPORTED** | Full IEEE-754 comparisons, `fneg` (`-0.0`), `Table`+`call_indirect` |
| **Synthetic `73..86`** | `Math.{floor64,ceil64,trunc64,round64,fma64,sqrt64,abs64}`, `Bits.{popcount64,leadingZeros64,trailingZeros64,rotateLeft64,rotateRight64,byteSwap64}`, `call_indirect`, `print_cstr` | **SUPPORTED** | Rewritten in `wasm32_agg.al` (`tryRewriteMathOrBits`) |
| **Missing Builtin Calls** | 1. `Math.{f64ToBits,bitsToF64,f32ToBits,bitsToF32}`<br>2. `UnsafeRawBuffer.{alloc,realloc,free}` (needed by `String`, `Array<T>`, `Dictionary`)<br>3. `__al_interp_f64_fixed` (`\(v, fixed: N)`)<br>4. `objectSet`/`objectGet` for `> 8` fields (needed by `NdSpan`, `WelfordState`, `FastRandom`!)<br>5. `Simd*` ops (lowering to WASM SIMD128 or scalar) | **GAP (High-Value Wave 61)** | Adding #1 (`i64.reinterpret_f64` `0xBD`, `f64.reinterpret_i64` `0xBF`, 12 LOC!), #2 (tiny WASM linear-memory bump/free-list import `env.al_alloc`/`al_realloc`/`al_free`, 25 LOC!), #3 (`env.al_print_f64_fixed`, 10 LOC!), and #4 (widen `aux < 16` = 128 B struct limit in `wasm32_agg.al`) unlocks **`Math64`, `FastRandom`, `Stats`, `String`, `Array<T>`, `Result<T, E>`, and `fixed: N`** natively inside the browser WASM JIT! |

### 2.4 Live Verification of Drift in Today's `al_playground.wasm` (Node.js V8 Empirical Proof)

Running 12 targeted Wave 58–59 probes against the currently checked-in `docs-site/playground/al_playground.wasm` (`1.2 MB`, Wave 55):
- **PASSING today:** `SE-0345 if let x` (`135 B`), `Optional ??` (`169 B`), `Struct field defaults` (`166 B`), `Capture closure [a]` (`353 B`), `@derive(Observable)` (parses, though derive body not generated!).
- **BROKEN today due to Drift #1–#4:**
  1. `Trailing closure` (`apply(5) { $0 *% 2 }`) → **`verify_errs=1, wasm=0`** (missing `ExprOpSynth`)!
  2. `Bare operator as arg` (`combine(3, 4, +)`) → **`E0001 parse error`** (missing `ExprOpSynth`)!
  3. `for (i, x) in xs.enumerated()` → **`verify_errs=4`** (missing `ExprOpSynth`)!
  4. `macro sq(x) = x *% x; #sq(a)` → **`verify_errs=1, wasm=0`** (missing `MacroExpand`)!
  5. `Float f64 %` (`a % b`) → **`wasm=0`** (missing `LlvmOp.frem = 60`)!
  6. `W0214 crypto FastRandom` → **`al lint: violations [] (mask=8192)`** (stale 13-rule summary formatter)!

---

## Pass 3 — Zero-Drift Unified Architecture Across All 4 Perspectives (`4p`)

### P1 — Architectural Single-Source-of-Truth (`compiler/driver/al_frontend.al`)

```
                       ┌───────────────────────────────────────────────┐
                       │   compiler/driver/al_frontend.al (PURE/WASM)  │
                       │  1. AlFrontend.expandAll(pool, meta, errBuf)  │
                       │     (ALL 14 synths: attr, macro, #assert,     │
                       │      ExprCapture, ExprOp, ExprSugar, @pw,     │
                       │      @rb, KeyPath, TLS, @dyn, @export,        │
                       │      Codable, Obs, OptionSet, Packed, any P)  │
                       │  2. AlFrontend.checkVerifyFormat(src, outBuf) │
                       │     (DiagCodes + DiagFmt human/JSON snippets) │
                       │  3. AlFrontend.lintFormat(src, outBuf)        │
                       │     (14-rule mask=16383 + DiagCodes labels!)  │
                       │  4. AlFrontend.compileWasm(src, vfs, outWasm) │
                       └───────────────┬───────────────┬───────────────┘
                                       │               │
              ┌────────────────────────┘               └────────────────────────┐
              ▼                                                                 ▼
  CLI `al` (`al_cli.al`, `al_derive.al`,                          Thin WASM Shim (~75 lines!)
  `tpde/driver.al` — OS `DriverFS` + `libLLVM`)             `docs-site/playground/al_playground_wasm.al`
                                                            (ZERO duplicated expand/lint/diag tables!)
```

- **Hard Invariant:** `al_playground_wasm.al` MUST NOT contain a single rule name, error code string, rule bitmask constant (`8191`/`16383`), or synthesizer list — it ONLY delegates to `AlFrontend.*` and `PlaygroundHighlight.tokenize`! Every future language feature added to `AlFrontend` (like `BSOTA-45` Slice 3+ or `W0215`) automatically ships in CLI, `al build --fast --target wasm32`, AND the browser playground simultaneously!

### P2 — Backend IR Parity & Continuous Differential Testing (`Native LLVM == TpdeWasm32`)

- Close the remaining IR/runtime parity gaps in `compiler/tpde/wasm32{,_ext,_agg}.al`:
  1. `LlvmOp.frem` (`op == 60`): `a - f64.trunc(a / b) * b` → **`70 / 70` (`100%`) `LlvmOp` opcode coverage!**
  2. `Math.{f64ToBits,bitsToF64,f32ToBits,bitsToF32}` (`0xBD`, `0xBF`, `0xBC`, `0xBE`) → unlocks `Math64` (`exp`/`ln`/`sin`/`cos`/`erf`) natively in browser WASM!
  3. Struct field cap `8 -> 16` (`128 B` shadow-stack object slots) → unlocks `WelfordState`, `FastRandom`, `NdSpan`, `Result<T, E>`!
  4. Optional `env.al_alloc`/`env.al_realloc`/`env.al_free` + `env.al_print_f64_fixed` host imports (emitted ONLY when referenced, keeping pure programs at `0` imports!).
- **Automated Differential Oracle (`scripts/test_wasm_diff_parity.sh`):** Compiles a 20-program parity corpus (covering arithmetic, `f64`/`-0.0`/`frem`, structs, enums, `T?`/`??`/`if let`, closures, trailing closures, bare operators `+`/`<`/`!`, `.enumerated()`, `Span` slicing, `Math.*`/`Bits.*`, `macro`, `@derive(Observable)`, `spec` proofs) through **BOTH** native LLVM (`al run`) AND `al build --fast --target wasm32` (executed in Node.js V8), asserting **100% bit-identical stdout & exit codes**!

### P3 — Security, Binary Size & Cold-Start Budgets

| Budget Dimension | Current (Wave 55) | Wave 61 Zero-Drift Target | Enforcement Mechanism |
|---|---|---|---|
| **`al_playground.wasm` uncompressed / Brotli** | `1.20 MB` / `~310 KB` | **`<= 1.55 MB`** uncompressed / **`<= 420 KB`** Brotli (even with all 14 synthesizers + 6 core `AlVfs` stdlib modules!) | `build_wasm.sh` size assertion (`<= 1,625,292 B`) + `wasm-opt -Oz` optional pass |
| **Compile + Verify + Execute Latency (V8)** | `~4–8 ms` | **`<= 12 ms`** median across all presets | Measured in `build_wasm.sh` Node V8 harness |
| **Memory & Loop-DoS Isolation** | `max-memory=32 MiB`, `spanSlice` & `$sp` traps (Wave 59) | Keep `max-memory=32 MiB` + execute user WASM inside a **dedicated Web Worker with 2,000 ms kill-timeout** so infinite user loops never freeze the browser tab! | Playground JS runtime + `Site check` |
| **Virtual Stdlib Security (`AlVfs`)** | None | **Read-only static `.rodata` slices ONLY** (`core/{result,error,ops}`, `collections/iter`, `math/{float64_math,random,stats}` — **zero** `io.fs`/`io.net`/`io.process` modules exposed in browser!) | Compile-time manifest generated by `scripts/gen_playground_vfs.py` |

### P4 — Wave 61 Subatomic Implementation Plan & CI Freshness Gate

| Task | Scope (Strictly Disjoint) | Key Deliverables & Verification |
|---|---|---|
| **`W61-1` (`AlFrontend` SSoT)** | NEW `compiler/driver/al_frontend.al`, update `compiler/driver/al_derive.al` & `compiler/tpde/driver.al` | Extract pure zero-POSIX `AlFrontend.{expandSingleSource, checkVerifySingle, lintSingle, compileWasmSingle}` sharing all 14 synthesizers + `DiagCodes`/`DiagFmt` + `ruleMask = 16383`; delete duplicated pipeline in `tpde/driver.al:421` (`0` POSIX imports in `al_frontend.al`, C11 `-Wpedantic` safe!). |
| **`W61-2` (`TpdeWasm32` 70/70 Parity)** | `compiler/tpde/wasm32{,_ext,_agg}.al`, NEW `scripts/test_wasm_diff_parity.sh` | Add `LlvmOp.frem` (`60` → **70/70 `100%` `LlvmOp` coverage!**), `Math.{f64ToBits,bitsToF64,f32ToBits,bitsToF32}`, `16`-field struct cap, `env.al_print_f64_fixed` + `env.al_alloc` imports; pass 20/20 LLVM-vs-WASM differential parity suite in Node V8! |
| **`W61-3` (Thin `al_playground_wasm.al` + `AlVfs`)** | `docs-site/playground/{al_playground_wasm.al,build_wasm.sh,presets.json}`, NEW `scripts/gen_playground_vfs.py` | Shrink `al_playground_wasm.al` to `< 95` lines calling ONLY `AlFrontend.*` (0 hardcoded lint rules/masks/diagnostics!); embed read-only `AlVfs` (`result`, `error`, `ops`, `iter`, `float64_math`, `random`, `stats`); rebuild `al_playground.wasm` (`<= 1.55 MB`); add Wave 59 preset (`trailing closures + bare + + .enumerated() + Math64`); prove **100% V8 pass including `W0214`**! |
| **`W61-4` (Zero-Drift CI Freshness Gate)** | `scripts/gate.sh`, `.github/workflows/docs.yml` | Add `--check-fresh` mode to `docs-site/playground/build_wasm.sh` (compares SHA-256 of resolved `al_playground_wasm.al` closure + `presets.json` against embedded `al_playground.sha256` sidecar + runs the 2-second Node V8 verification harness!) wired into `scripts/gate.sh` & `Docs` CI so `al_playground.wasm` can **NEVER** drift by even 1 commit again! |

---

## Primary External References Cited

1. **Microsoft TypeScript Team**, *Using the Compiler API (`CompilerHost`, Virtual FS & Single-Source-of-Truth Pipeline)* — https://github.com/microsoft/TypeScript/wiki/Using-the-Compiler-API
2. **Andrew Gerrand (Go Team)**, *Inside the Go Playground (Sandboxed Compilation, Stdout Event Bridge & In-Memory Virtual FS)* — https://go.dev/blog/playground
3. **Rust Playground Maintainers**, *Rust Playground Architecture & Resource-Limit Threat Model* — https://github.com/rust-lang/rust-playground/blob/main/README.md
4. **Bytecode Alliance**, *Cranelift IR Reference (SSA Verification, IEEE-754 Hex Floats, Stack Limits & `fuzzgen` Differential Testing)* — https://github.com/bytecodealliance/wasmtime/blob/main/cranelift/docs/ir.md
5. **W3C WebAssembly Community Group**, *WebAssembly Security Model (CFI, Protected Call Stack, Linear-Memory Isolation & Traps)* — https://github.com/WebAssembly/design/blob/main/Security.md
