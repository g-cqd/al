# 4p-bSOTA-48C (Part 3 of 3): Adversarial Audit of Waves 61–64 Zero-Drift Playground, `TpdeWasm32`, `compiler/hir/`, `compiler/graph/`, `SemIR v2`, `AegraphOpt` TV & All 4 Backends

> **Status:** Rev 1 — `single-reviewer — hostile compiler/backend audit` (`BSOTA-48C` / `t952`, Wave 66 input)  
> **Audited Baseline:** `g-cqd/al` `HEAD = 72a28111` (`al 0.64.0+w64`, `v0.64.0`) · Apple M2 Pro (`arm64`), Node.js `v26.12.1`, LLVM 23.1.4  
> **Scope (Read-Only):** `docs-site/playground/{al_playground_wasm,al_vfs,build_wasm.sh}`, `compiler/driver/al_frontend.al`, `compiler/tpde/{wasm32,wasm32_agg,wasm32_ext,wasm32_wrap,x86_64}.al`, `compiler/hir/{hir_lower,hir_to_semir,hir_types,hir_batch_c}.al`, `compiler/graph/{call_graph,cfg_dom}.al`, `compiler/semir/{aegraph_opt,verify_ir,check_ownership,check_effects,emit_c11,emit_llvm,emit_tpde,emit_tpde_native,eval_ref}.al`. Zero source edits made.

---

## Executive Summary & Ranked Findings (`14` Live-Verified Findings: `8` P0, `4` P1, `2` P2)

### What Passed Adversarial Stress Testing
- **`CfgDomGraph` & `CallGraph` (`compiler/graph/`):** **PASS** — live stress test (`POC-10`) with disconnected graphs, unreachable mutual cycles (`B2 <-> B3`), and unreachable self-loops (`B4 -> B4`) computed exact RPO, `idom`, `dominates(0, 2) == false`, Tarjan SCC collapse (`4` SCCs), and recursion/effect propagation with zero buffer overflows.
- **`SemIrVerifier` (`compiler/semir/verify_ir.al`):** **PASS** on cross-block dominance (`POC-9` confirmed `B1` def used in sibling `B2` is rejected with `diagUseBeforeDef = 3`).
- **`TpdeWasm32Agg.emitSpanSliceGuard` & `emitBumpAlloc`:** **PASS** — checks `rhs > lhs.len` (`i64.gt_u`) and `lenV > (lhs.len - rhs)` (avoiding `lo + len` wraparound) plus `$sp <u (bytes + 1024)` shadow-stack underflow trap.
- **Browser Playground `pg_lint_source` (`W0214`), `switch 0..=3`, bare `+`, custom `**`:** **PASS** live in Node.js V8 against `docs-site/playground/al_playground.wasm`.

### Ranked Live-Verified Vulnerabilities & Miscompilations (`F-01` .. `F-14`)

| ID | Sev | Subsystem | Live-Verified Bug / Miscompilation | Exact Location |
| --- | --- | --- | --- | --- |
| **F-01** | **P0** | `AegraphOpt` (`SemIR v2`) | **`foldPureBinary` truncates 64-bit `i64`/`u64` constant folding to 32 bits (`u32`) AND ignores `opConst` upper 32 bits (`arg1`)!** Live `POC-1` proves `0xFFFF_FFFFu64 +% 1` folds to **`0`** instead of `0x1_0000_0000`; `POC-3` proves `x *% 2^32` (`arg0=0, arg1=1`) folds to **`0`**! | `compiler/semir/aegraph_opt.al:35-51,293-294` |
| **F-02** | **P0** | `AegraphOpt` (`SemIR v2`) | **`tryStrengthReduce` mutates `opConst(8)` to `opConst(3)` IN PLACE even when `c8` is also used in `edgeArgs[]`!** (`stampUsesAndSec` never counts branch `edgeArgs[]` uses!) Live `POC-2` proves `f(5) = 5*8 + 8` silently miscompiles from **`48` -> `43`**! | `compiler/semir/aegraph_opt.al:230-241,304-316` |
| **F-03** | **P0** | `AegraphOpt` (`SemIR v2`) | **`buildCfgDom` fabricates a fake linear dominator chain `idom[b] = b - 1` whenever `blockCount > 64`!** Live `POC-7` on a valid 66-block diamond proves `AegraphOpt` rewrites `B2` to use non-dominating `B1` value, **corrupting valid SSA so `SemIrVerifier` rejects it**! | `compiler/semir/aegraph_opt.al:339-347` |
| **F-04** | **P0** | `SemTpdeNative` (`x86-64`) | **LIVE `x86-64` MISCOMPILATION of EVERY `opShl`, `opLshr`, and `opUdiv`!** `emitX64Alu` passes `(rd: 10, rn: 10, rm: 11)` into `TpdeX64Enc.emitShift64`, which emits `movq %r10, %r11` **destroying shift-amount `r11`** -> shifts `a` by `a` (`shlq %cl, %r10`)! AND `x64AluOp(opUdiv)` returns `0` (**emits `addq` instead of `divq`!**) — confirmed via `llvm-objdump -d` (`POC-6`)! | `compiler/semir/emit_tpde_native.al:86,277`, `compiler/tpde/x86_64.al:207-212` |
| **F-05** | **P0** | `SemTpdeNative` (3 ISAs) | **`opSlotAlloc` aliases slots modulo 16 (`(instCnt + 32 + (id & 15)) * 8`) -> LIVE ARM64 STACK MEMORY CORRUPTION!** Live `POC-4` linked & executed ARM64 Mach-O on M2 Pro: `s1` (`id=1`) and `s2` (`id=17`) mapped to the exact same stack address; storing `222` to `s2` overwrote `s1` (`slot_bug(0)` returned **`222`** instead of **`111`**)! | `compiler/semir/emit_tpde_native.al:141,267,388` |
| **F-06** | **P0** | `SemTpdeEmit` & `SemTpdeNative` | **ALL `SemType.typeU64` unsigned comparisons emit SIGNED instructions (`i64.lt_s` / ARM64 `LT` / x64 `JL` / RV64 `SLT`)!** Live `POC-5` proves `u64::MAX < 1` returns **`1` (`true`!)** on BOTH `SemTpdeEmit.emitWasm32` AND executed ARM64 Mach-O (`SemIrEval` = `0`)! PLUS `SemTpdeNative` maps `opFadd`/`opFsub`/`opFmul`/`opFdiv` to **integer ALU** and passes `provenNoOverflow: true` for `opAddChecked`/`opSubChecked`! | `compiler/semir/emit_tpde.al:45,154`, `compiler/semir/emit_tpde_native.al:85-90,148-154,274-279,395` |
| **F-07** | **P0** | `compiler/hir/` (`AstToHir` + `HirToSemIr`) | **`AstToHir.lowerLoopStmt` lowers the `for`-loop body BEFORE registering induction variable `i` (and registers it as `defLabel : tyVoid`!)** — live `POC-8a/8b` proves every ref to `i` inside `for i in 0..5 { s = s +% i }` has `defID == 0`, causing `HirToSemIr` + `SemIrEval` to return **`0` instead of `10`**! PLUS `HirToSemIr` lowers **ALL** `unaryOp` (`!x`, `~x`, `-x`) to `0 -% x` and drops args `1..N` on multi-arg `callExpr`! | `compiler/hir/hir_lower.al:291-316`, `compiler/hir/hir_to_semir.al:155-180` |
| **F-08** | **P0** | `TpdeWasm32` (`wasm32_ext.al`) | **Naive `frem` (`a - trunc(a / b) * b`) miscompiles large/small IEEE-754 floats!** Live differential run vs `LLVM -O3`: `1.0e20 % 3.0` returns **`0`** (IEEE-754 / LLVM = **`1.0`**), `1.0e300 % 1.0e-300` returns **`-Infinity`** (IEEE-754 = **`+4.89155e-301`**), `main()` diverges (`LLVM=25` vs `WASM=15`)! | `compiler/tpde/wasm32_ext.al:235-254` |
| **F-09** | **P1** | Browser Playground (`build_wasm.sh` & `al_frontend.al`) | **Shipped `docs-site/playground/al_playground.wasm` does NOT export `pg_expand_hir` or `pg_vfs_lookup`** (`wasm-ld` flags omitted in `build_wasm.sh:373-378` -> dead-stripped!), AND **`AlVfs` is NOT wired into `DriverFrontend.checkVerifyReport` or `compileSingleToWasm`** (only `al.std.io.stdio` is hardcoded!) — `use al.std.math.stats` fails `pg_compile_wasm` (`len = 0`)! | `docs-site/playground/build_wasm.sh:373-378`, `compiler/driver/al_frontend.al:152-256` |
| **F-10** | **P1** | Browser Playground (`al_frontend.al`) | **Hard 2,048-token & 65,536-byte expansion caps in `DriverFrontend` cause silent parse corruption** (`> 2048` tokens in a `5.9 KB` file triggers bogus `E0002` & `compileWasm len = 0`), AND **`al_playground.wasm` still imports POSIX `env.write` (`i64` return)** triggered by `OwnershipEnv__failAt` (crashing hosts that don't stub `BigInt`-returning `write`)! | `compiler/driver/al_frontend.al:76,189,242`, `docs-site/playground/al_playground.wasm` |
| **F-11** | **P1** | Browser Playground (`al_frontend.al`) | **Trailing closure (`apply(5) { $0 *% 2 }`) fails `pg_check_verify` with bogus `E0201` at `main.al:1:1` and fails `pg_compile_wasm` (`len = 0`)** in the live shipped browser WASM! | `compiler/driver/al_frontend.al:183-256` |
| **F-12** | **P1** | `HirToSemIr` (`hir_to_semir.al`) | **`parseDecU32` cannot parse hex literals (`0xFF` -> `0`) or 64-bit constants (`> 2^32` wraps mod `2^32`), AND `mergeIfBlockParams` silently skips merging when `then`/`else` have `u64` vs `i64` types** (leaving non-dominating SSA values in `env`)! | `compiler/hir/hir_to_semir.al:19-24,135,194` |
| **F-13** | **P2** | `AegraphOpt` TV (`aegraph_opt.al`) | **Arithmetic TV rules `9..16, 18` are NOT SMT/RUP-proven — `verifyRewriteRuleSmt` only tests 9 hardcoded corner values (`cornerVal(0..8)`),** which is why `F-01` (32-bit `u32` fold truncation on 64-bit types!) escaped `certifyAllRules()` completely! | `compiler/semir/aegraph_opt.al:99-121` |
| **F-14** | **P2** | `SemOwnCheck` (`check_ownership.al`) | **64-bit `originMask` overflow bit 63 (`allocFreshOriginBit`, `b >= 63`) conflates all allocations beyond the 63rd into one summary bit**, causing spurious `diagExclusiveOverlap` false positives in functions with `> 63` stack/param roots. | `compiler/semir/check_ownership.al:111-116` |

---

## Pass 1 — Browser Playground (`al_playground.wasm`) & `TpdeWasm32` Evidence

### 1.1 Live Node.js V8 Audit of `docs-site/playground/al_playground.wasm` (`F-09`, `F-10`, `F-11`)
Running `WebAssembly.Module.imports` and `exports` on the shipped `2,071,709`-byte `al_playground.wasm`:
- **Missing exports (`F-09`):** `Object.keys(inst.exports)` = `['memory', 'pg_check_verify', 'pg_lint_source', 'pg_format_source', 'pg_compile_wasm', 'pg_tokenize', '__heap_base']`. Both `pg_expand_hir` and `pg_vfs_lookup` (declared in `al_playground_wasm.al:35,47`) are **absent** because `docs-site/playground/build_wasm.sh:373-378` never passes `--export=pg_expand_hir` / `--export=pg_vfs_lookup` to `wasm-ld`.
- **`AlVfs` unwired (`F-09`):** `DriverFrontend.preIndexStdioIfImported` (`al_frontend.al:152`) only recognizes `al.std.io.stdio`; `compileSingleToWasm` (`al_frontend.al:235`) never resolves `AlVfs` at all. Live test `pg_compile_wasm("use al.std.math.stats ... Stats.isFinite(x)")` returned **`len = 0`**.
- **POSIX `env.write` leak (`F-10`):** `WebAssembly.Module.imports(mod)` = `[env.write, env.calloc, env.free]`. When `OwnershipEnv__failAt` fires, it invokes `env.write` expecting an `i64` (`BigInt`) return; passing a JS `Number` crashes V8 with `TypeError: Cannot convert 0 to a BigInt`.
- **2,048-token silent truncation (`F-10`):** A valid `5,909`-byte module with `450` lines (`~2,270` tokens) exceeds `var toks = Span<u64>(stack: 2048)` (`al_frontend.al:189,242`), failing with `error[E0002]: parse error: unexpected token` and `compileWasm len = 0`.
- **Trailing closure drift (`F-11`):** `apply(5) { $0 *% 2 }` fails `pg_check_verify` (`errs = 1`, `E0201` at `main.al:1:1`) and `pg_compile_wasm` (`len = 0`).

### 1.2 Live `TpdeWasm32` `frem` Divergence (`F-08`)
`compiler/tpde/wasm32_ext.al:235-254` lowers `op == 60` (`frem`) as `a - trunc(a / b) * b`. Per IEEE-754 `fmod` / [Wasm Core Spec](https://webassembly.github.io/spec/core/), this fails catastrophically whenever `|a / b| > 2^53` (losing exact quotient bits) or `|a / b| > DBL_MAX` (overflowing to `Inf` -> `a - Inf = -Infinity`):
```text
LLVM -O3 main rc=25 | TpdeWasm32 main rc=15
WASM frem(1e300, 1e-300) = -Infinity   (IEEE-754 fmod = +4.891554850853602e-301)
WASM frem(1e20,  3.0)    = 0           (IEEE-754 fmod = 1)
```

---

## Pass 2 — `compiler/hir/` & `compiler/graph/` Evidence (`F-07`, `F-12`)

1. **`AstToHir.lowerLoopStmt` (`compiler/hir/hir_lower.al:291-316`) + `HirToSemIr` (`F-07`, P0):**
   - `al inspect expand --hir` on `for i in 0..=4 { if i == 2 { ... } }` printed `%4 = ref : u64 (30, 0) @105..106 'i'` (`defID == 0`!) while `%24 = loop : void (23, 20, def#4) @81..82 'i'` registered `def#4` *after* lowering the body — and with `kind: HirDefTable.defLabel, typeID: tyVoid` instead of `defLocal`!
   - Live `POC-8a` & `POC-8b` confirmed `for i in 0..5 { s = s +% i }; s` lowers `i` to `opConst(0)` and evaluates to **`0`** instead of **`10`**!
2. **`HirToSemIr` expression lowering (`compiler/hir/hir_to_semir.al:19,155-180`, `F-07` & `F-12`):**
   - Line 179 lowers **every** `HirKind.unaryOp` (`!`, `~`, `-`) identically to `0 -% sub` (breaking `!bool` and `~int`).
   - Line 155 only lowers `arg0` of `HirKind.callExpr`, silently dropping arguments `1..N`.
   - Line 19 (`parseDecU32`) returns `0` on hex literals (`0xFF`) and truncates `> 2^32` literals.
3. **`CfgDomGraph` & `CallGraph` (`compiler/graph/`):** **CLEAN** under `POC-10` (disconnected components, unreachable cycles, self-loops, SCC effect propagation all exact).

---

## Pass 3 — `SemIR v2`, `AegraphOpt` TV & All 4 Backends Evidence (`F-01` .. `F-06`, `F-13`, `F-14`)

### 3.1 Three Live `AegraphOpt` Soundness Miscompilations (`F-01`, `F-02`, `F-03`, `F-13`)
All three were proven live in `t_audit_semir_bugs.al` and `t_audit_native_and_aegraph.al`:
- **`POC-1` (`F-01`):** `opAddWrap(0xFFFF_FFFFu64, 1u64)` -> `SemIrEval` before `AegraphOpt` = **`0x1_0000_0000`**; after `AegraphOpt` = **`0`** (32-bit `u32` wraparound in `foldPureBinary`).
- **`POC-3` (`F-01`):** `opMulWrap(p0, opConst(arg0: 0, arg1: 1))` (`p0 *% 2^32`) -> `AegraphOpt` only inspects `arg0 == 0` and folds to **`opConst(0, 0)`**!
- **`POC-2` (`F-02`):** `c8 = opConst(8)` used once in `p0 *% c8` and once in `opBranch(B1, [m, c8])` -> `stampUsesAndSec` ignores `edgeArgs[]`, so `useCnt == 1`; `tryStrengthReduce` mutates `words[c8]` in place to `3`, changing `f(5)` from **`48` -> `43`**!
- **`POC-7` (`F-03`):** Valid 66-block diamond (`blockCount > 64`) -> `buildCfgDom` (`aegraph_opt.al:339`) fabricates `idom[b] = b - 1`; GVN in `B2` reuses `B1`'s non-dominating `tSum`; post-opt `SemIrVerifier` fails with `diagUseBeforeDef = 3`!

### 3.2 Three Live Native & Wasm32 Backend Miscompilations (`F-04`, `F-05`, `F-06`)
- **`POC-4` (`F-05`, Live ARM64 Mach-O execution on Apple M2 Pro):** `SemTpdeNative.emitArm64Slot` (`:141`), `emitX64Slot` (`:267`), `emitRv64Slot` (`:388`) compute stack address `(instCnt + 32 + (id & 15)) * 8`. Two `opSlotAlloc` instructions at `id = 1` and `id = 17` alias the same slot; executing linked ARM64 binary returned **`222`** instead of **`111`** (`SemIrEval` = `111`).
- **`POC-5` (`F-06`, Live Wasm32 + ARM64 Mach-O execution):** `SemTpdeEmit.emitWasm32` (`emit_tpde.al:45`) and `SemTpdeNative` (`emit_tpde_native.al:85,87,395`) ignore operand signedness on `opIcmp`. On `SemType.typeU64`, `0xFFFF_FFFF_FFFF_FFFF < 1` returned **`1` (`true`)** on BOTH Wasm32 and executed ARM64 Mach-O (`SemIrEval` = `0`). Furthermore, `SemTpdeNative` maps `opFadd..opFdiv` (`41..44`) into integer ALU and disables overflow traps on `opAddChecked`/`opSubChecked` (`provenNoOverflow: true`).
- **`POC-6` (`F-04`, Live `llvm-objdump -d` on `SemTpdeNative.emitX64Elf64`):**
  ```asm
  17: movq (%rsp), %r10       ; r10 = p0
  1f: movq 0x8(%rsp), %r11    ; r11 = p1 (shift amount!)
  27: movq %r10, %r11         ; BUG: TpdeX64Enc.emitShift64 clobbers r11 with r10!
  2a: movq %r11, %rcx         ; rcx = p0 (NOT p1!)
  30: shlq %cl, %r10          ; computes p0 << (p0 & 63)!!
  4b: addq %r11, %r10         ; BUG: x64AluOp(opUdiv=23) -> 0 -> emits ADDQ instead of DIVQ!!
  ```

---

## Pass 4 — Prioritized Disjoint Wave 66 Fix Plan (`W66-C1` .. `W66-C6`)

| Task | Fixes | Exclusive Files | Acceptance Gate |
| --- | --- | --- | --- |
| **`W66-C1` (P0)** | `F-01`, `F-02`, `F-03`, `F-13` | `compiler/semir/aegraph_opt.al`, `compiler/tests/t_aegraph_soundness.al` | (1) 64-bit `u64` constant folding (`arg0 \| (arg1 << 32)`) + reject `opConst` rewrite if `arg1 != 0` on 32-bit-only ops; (2) count `edgeArgs[]` uses in `stampUsesAndSec` (never mutate a const used in `edgeArgs`); (3) heap-allocate `CfgDomGraph` buffers for `blockCount > 64` (never fabricate `idom[b] = b - 1`!); (4) add `POC-1/2/3/7` regression tests! |
| **`W66-C2` (P0)** | `F-04`, `F-05`, `F-06` | `compiler/semir/emit_tpde_native.al`, `compiler/semir/emit_tpde.al`, `compiler/tpde/x86_64.al` | (1) Fix `TpdeX64Enc.emitShift64` when `rn == rd && rm == 11` (move `rm -> rcx` BEFORE `rn -> rd`!) and emit `TpdeX64Enc.emitDivRem64` for `opUdiv`; (2) assign monotonically unique sequential slot offsets (`slotCount += 1`, zero `id & 15` aliasing!); (3) dispatch signed vs unsigned `opIcmp` (`lt_u`/`LO`/`JB`/`SLTU`) in BOTH `emit_tpde.al` and `emit_tpde_native.al`; (4) fail closed (return `0`) on unsupported `opFadd..opFdiv` & honor `opAddChecked`/`opSubChecked` traps! Add `POC-4/5/6` live ARM64 + Wasm32 + x64 objdump tests! |
| **`W66-C3` (P0)** | `F-07`, `F-12` | `compiler/hir/hir_lower.al`, `compiler/hir/hir_to_semir.al` | (1) Register `for`-loop induction variable `defLocal` BEFORE lowering loop body in `AstToHir.lowerLoopStmt`; (2) dispatch `HirKind.unaryOp` by operator (`-`, `!`, `~`), lower multi-arg `callExpr` arguments, parse hex/64-bit literals, and reconcile `u64`/`i64` in `mergeIfBlockParams`; (3) prove `for i in 0..5 { s = s +% i } == 10` end-to-end on `SemIrEval`! |
| **`W66-C4` (P0)** | `F-08` | `compiler/tpde/wasm32_ext.al` | Implement exact IEEE-754 binary-reduction `frem` loop (or imported `Math.fmod` / exact Cody–Waite reduction) in `TpdeWasm32Ext.emitFrem`; prove `1.0e20 % 3.0 == 1.0` AND `1.0e300 % 1.0e-300 == +4.891554850853602e-301` match `LLVM -O3` bit-for-bit! |
| **`W66-C5` (P1)** | `F-09`, `F-10`, `F-11` | `docs-site/playground/build_wasm.sh`, `compiler/driver/al_frontend.al` | (1) Add `--export=pg_expand_hir` & `--export=pg_vfs_lookup` to `build_wasm.sh`; (2) wire `AlVfs` module lookup into `DriverFrontend.checkVerifyReport` & `compileSingleToWasm` (so `use al.std.math.stats` compiles in browser!); (3) grow `toks`/`ast`/`expBuf` dynamically on `> 2048` tokens, remove POSIX `env.write` from `OwnershipEnv__failAt` in WASM builds, and fix trailing closure `$0` expansion in `DriverFrontend`! |
| **`W66-C6` (P2)** | `F-14` | `compiler/semir/check_ownership.al` | Widen `originMask` from `u64` (63 roots) to a 2-word `128`-bit bitset (127 roots) or dynamic overflow set so large functions do not hit spurious `diagExclusiveOverlap` false positives. |

---

## Primary References

1. **C. Fallin** (2023), *Acyclic E-Graphs for Fast Optimization in a Production Compiler* (Cranelift `aegraph` design: domtree-scoped e-classes, purity & side-effect firewalls), [cfallin.org/blog/2023/10/09/cranelift-egraphs](https://cfallin.org/blog/2023/10/09/cranelift-egraphs/).
2. **K. D. Cooper, T. J. Harvey, K. Kennedy** (2001), *A Simple, Fast Dominance Algorithm*, Software: Practice and Experience.
3. **WebAssembly Community Group** (2024), *WebAssembly Core Specification 2.0* (`i64.lt_s` vs `i64.lt_u`, `f64.trunc`, linear memory bounds), [webassembly.github.io/spec/core](https://webassembly.github.io/spec/core/).
4. **IEEE 754-2019** / **ISO/IEC 9899:2011 (C11 §7.12.10.1)**, *`fmod` exact floating-point remainder semantics* (why `a - trunc(a / b) * b` violates IEEE-754 for `|a / b| > 2^53` or overflow).
5. **ARM Architecture Reference Manual (ARMv8-A)** & **AMD64 Architecture Programmer's Manual** (`LDUR`/`STR` scaled offsets, `SHL r/m64, CL` `%rcx` implicit operand, `DIV r/m64` vs `ADD`).
