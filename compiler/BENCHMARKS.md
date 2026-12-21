# Self-Hosting Iterative Benchmarks: Pure-`al` (`al1`/`al2`/`al3`) vs Swift (`al0`)

Every self-hosting milestone (`SH1`–`SH5`) is benchmarked apples-to-apples against the Swift compiler (`-O` release build) on the exact same real `.al` corpus on Apple Silicon (single-threaded, warmed up, in-memory).

Reproduce the full zero-Swift fixed-point bootstrap (`al0 -> al1 -> al2 == al3`) + benchmark anytime via:
```bash
./bootstrap/selfhost_verify.sh
```

---

## Milestone SH1 — Lexer + Flat SoA AST Builder (`bootstrap/ast/*.al`)

**Corpus:** All 28 real `bootstrap/**/*.al` files (`243,879` bytes, `52,836` tokens, `33,283` flat SoA AST nodes, **0 parse errors**).  
**Harness:** 100–200 passes, `swiftc -O` vs `al` LLVM IR compiled with `clang -O3`.

| Stage | Swift `AlLex` + `AlParse` (`-O`) | Pure-`al` SH1 (`-O3`) | Speedup (`al` vs Swift) |
|---|---:|---:|---:|
| **Lex only** | `5.027 ms` (`46.3 MB/s`) | **`0.982 ms` (`236.8 MB/s`)** | **5.1× faster** |
| **Parse AST** | `48.100 ms` (`4.8 MB/s`) | **`1.136 ms` (`204.8 MB/s`)** | **42.3× faster** |
| **Combined Lex + Parse** | `53.127 ms` (`4.4 MB/s`) | **`2.118 ms` (`109.8 MB/s`)** | **25.1× faster** |

**Why SH1 is 42.3× faster at parsing:** `AlParse` allocates ARC-managed `indirect enum Expr` boxes and Swift `String` slices per node; `bootstrap/ast/arena.al` writes 16-byte stride-4 `u32` words into a single L1-resident flat `Span<u32>` with **0 heap allocations, 0 ARC ops, and 0 string copies**.

---

## Milestones SH2–SH5 — Full Zero-Swift Fixed-Point Compiler (`al0 -> al1 -> al2 == al3`)

**Corpus:** The complete 13-file pure-`al` Stage-1 self-hosting compiler closure (`119,885` bytes, `200` functions/methods):
`lexer/{token,scanners,lexer}.al`, `parser/cursor.al`, `ast/{arena,parse_expr,parse_stmt,parse_mod}.al`, `sema/symbols.al`, `emit/{c11_buf,c11_expr,c11_ast}.al`, `driver/al1_driver.al`.

### Iterative Optimization History (Pure-`al` `al1`/`al2`/`al3` vs Swift `al0`)

| Iteration | Implementation | Full Compile Time (13 files, `119.9 KB` → `~108 KB` C11) | Throughput | Speedup vs Swift `al0` |
|---|---|---:|---:|---:|
| **Baseline** | **Swift `al0` (`-O`)**: `AlLex` + `AlParse` + `AlCheck` + `CEmitter.emitBundle` | `27.676 ms` *(Lex+Parse `12.456 ms`, +Check `25.484 ms`, +Emit `27.676 ms`)* | `4.1 MB/s` | `1.0×` |
| **SH5 Iter 1** | Pure-`al` `al2` (2-pass re-parse, non-`static` C functions) | `11.262 ms` (`al1`: `7.648 ms`) | `9.9 MB/s` | `2.5× faster` |
| **SH5 Iter 2** | Pure-`al` **`al3`** (**1-pass dual-buffer** proto+body + `AL_FN` `static inline` inlining!) | **`1.833 ms`** (`al1`: `1.928 ms`, `al2`: `2.086 ms`) | **`62.4 MB/s`** | **`15.1× faster!!`** |

### Zero-Swift Fixed-Point Verification Receipt

- **Stage 0 → Stage 1:** Swift `al0` compiles `bootstrap/driver/al1_driver.al` (13 modules) → `al1`
- **Stage 1 → Stage 2:** `al1` (**zero Swift!**) compiles all 13 Stage-1 files → `al2.c` (`108,413` B, **0 warnings** under `clang -O3 -std=c11 -Wall -Wextra -Werror`) → `al2`
- **Stage 2 → Stage 3:** `al2` (**zero Swift!**) compiles all 13 Stage-1 files → `al3.c` (`108,413` B)
- **Fixed-Point SHA-256:** `sha256(al2.c) == sha256(al3.c) == 65017c5632c554f03eddff6d4f99a865da9aaa9fde3440b1390ff4d5b75ccd6f` (**bit-identical!**)

---

## Milestone SH6 — Self-Hosted Value Structs, `self`/`mut self` Methods, Literals, Inline Tests & `stdlib/` Execution

Upgraded `al2` to parse & emit value structs (`typedef struct { ... } T;`), designated struct constructors `(T){ .f = v }`, uniform `T *self` instance methods, `Str` + `RawBuf.str_byte`, and `suite`/`test` native test runners.

| Corpus | Pure-`al` `al2` (ZERO Swift!) | Verification |
|---|---:|---|
| **14 self-hosting compiler modules (`132,808 B` → `121,233 B` C11)** | **`1.672 ms/pass` (`75.8 MB/s`)** | Bit-identical `al2.c == al3.c`, **0 warnings** `-std=c11 -Wall -Wextra -Werror`, **`16.6×` faster** than Swift `al0` |
| **`stdlib/crypto/{sha256,siphash}.al` (`16,513 B` → `11,341 B` C11)** | **`0.134 ms/pass` (`117.9 MB/s`)** | **6/6** official FIPS 180-4 SHA-256 & SipHash-2-4/1-3 test vectors pass natively |
| **Standalone `stdlib/` suite sweep (zero Swift)** | **8 real `stdlib/` modules** | `ring`, `units`, `chacha20`, `keccak`, `sha256`, `siphash`, `addr`, `clock` compile & pass 100% of tests! |

---

## Milestones SH7 & SH8 — Pure-`al` Direct LLVM IR Backend & RUP-Certified SAT/BV Verifier (`zero Swift`)

| Milestone & Corpus | Pure-`al` Stage-2 `al2` (ZERO Swift!) | Throughput | Verification |
|---|---:|---:|---|
| **Stage-2 Fixed Point (16 modules incl. LLVM backend, `156,659 B` → `144,698 B` C11)** | **`1.452 ms/pass`** | **`102.9 MB/s`** | `sha256(al2.c) == sha256(al3.c) == b53060be...f610`, **0 warnings** `-std=c11 -Wall -Wextra -Werror` |
| **SH7 Direct LLVM IR (`bootstrap/emit/{llvm_expr,llvm_ast}.al`)** | **`0.005 ms/pass`** (`5 µs`) | **`55.5 MB/s`** | **Wheeler DDC parity PASS** (`al2 emit-c` == `al2 emit-llvm` == `5713252` under `clang -O3`) |
| **SH8 Pure-`al` `MiniSat` + `RupChecker` (`bootstrap/verify/sat_rup.al`)** | **`118.95 µs` / 64-bit proof** | **`8,407` RUP-certified proofs/sec** | **2/2** tests passed under zero-Swift `al2` (64-lane XOR involution RUP-certified + forged proof rejected) |

---

## Milestones SH9 & SH11 — Strongly-Typed LLVM IR Builder (Zero String Concatenation in Lowering!)

Replaced string-concatenation LLVM emission with a 4-module **strongly-typed LLVM IR Builder** (`bootstrap/emit/{llvm_ir_ty,llvm_builder,llvm_render,llvm_ast}.al`):
- Nominal value types `LlvmTy`, `LlvmOp`, and `LlvmVal { reg, ty }` — impossible to mix types/opcodes/raw integers during lowering.
- `LlvmBuilder` validates operand types at IR construction time, auto-inserts exact `ZExt`/`Trunc`/`icmp ne 0` coercions, and packs validated stride-2 instructions into flat `ir: Span<u64>` with **zero string operations**.
- Isolated `LlvmRender` serializes validated `LlvmInst` streams (1:1 swappable with `libLLVM-C` / binary bitcode `.bc`).

| Corpus / Stage | Pure-`al` Stage-2 `al2` (ZERO Swift!) | Throughput | Verification |
|---|---:|---:|---|
| **19-module Stage-2 Fixed Point (`200,464 B` → `189,844 B` C11, `339` syms)** | **`2.312 ms/pass`** | **`82.7 MB/s`** | `sha256(al2.c) == sha256(al3.c) == 1f2530d6...248b`, **0 warnings** `-std=c11 -Wall -Wextra -Werror` |
| **SH11 Strongly-Typed LLVM IR (`StackBuf.alloc_u32` + `Span<u32>` + `if`/`else` + `for` + `as` casts)** | **`0.009 ms/pass`** (`9 µs`) | **`52.5 MB/s`** | **Wheeler DDC parity PASS** (`al2 emit-c` == `al2 emit-llvm` == `17275` under `clang -O3`), **0 `al lint` violations** |

---

## Milestone SH12 — Full Strongly-Typed LLVM IR Lowering (`CallDirect`, `&&`/`||`, `switch`, `while`, `Str`, `test`)

Extended `LlvmBuilder` + `LlvmRender` + `LlvmExprLower` + `LlvmAstLower` (still **zero string concatenation in lowering**!) with typed `CallDirect` (`call_pool` + `SemaTable` coercion), short-circuit `&&`/`||`, `switch`/`case`/`default`, `for cond` (`while`), `break`/`continue`, `else if`, compound assigns, typed `Str` literals (`LlvmOp.str_lit()`), and native LLVM `test` runner (`al2 test-llvm`).

| Real Module Compiled **Directly to LLVM IR by Zero-Swift `al2`** (ZERO C11!) | Compile Time (`al2 bench-llvm`) | Throughput | Live Execution Result (LLVM 23 ORC JIT `lli` + `clang -O3`) |
|---|---:|---:|---|
| **`stdlib/crypto/sha256.al`** (`10,188 B` → `43,998 B` LLVM IR, `13` syms) | **`0.174 ms/pass`** | **`55.9 MB/s`** | **3/3 official FIPS 180-4 NIST vectors PASS** (both `lli --jit-kind=orc` AND `clang -O3`!) |
| **`bootstrap/verify/sat_rup.al`** (`13,326 B` → `48,180 B` LLVM IR, `17` syms) | **`0.198 ms/pass`** | **`64.3 MB/s`** | **2/2 PASS** on `lli --jit-kind=orc` (64-lane RUP-certified BV proof + forged proof rejected!) |
| **`stdlib/crypto/{chacha20,keccak,ml_kem,sha256}.al`** (`31,251 B` → `107,262 B` LLVM IR) | **`0.503 ms/pass`** | **`59.2 MB/s`** | `chacha20.al` (**2/2 PASS**), `keccak.al` (**PASS**), `sha256.al` (**3/3 PASS**) on `lli`! |
| **20-Module Stage-2 Fixed Point (`223,450 B` → `213,367 B` C11, `363` syms)** | **`2.709 ms/pass`** | **`78.7 MB/s`** | `sha256(al2.c) == sha256(al3.c) == 5b772933...844f2` (**0 warnings** `-std=c11 -Wall -Wextra -Werror`) |

---

## Milestone SH13 — 100% Zero-Swift, Zero-C11 Direct Strongly-Typed LLVM IR Fixed-Point Self-Hosting (`al2.ll == al3.ll`) + Wheeler DDC

Added strongly-typed value-struct lowering (`LlvmTy`/`LlvmOp`/`LlvmVal` via `LlvmOp.struct_new1/2` + `field_get` + `ret_zero`), short-circuiting CFG ternary (`cond ? a : b`), and 2-pass cross-file `SemaTable` indexing in `al1_shim.c`. All 20 Stage-2 compiler modules (`232,189 B`, `379` symbols) now bootstrap **directly through strongly-typed LLVM IR (ZERO Swift, ZERO C11!)** to a bit-identical fixed point AND pass **Wheeler Diverse Double-Compiling (DDC)** cross-checking against the C11-built compiler!

| Benchmark (`20` Stage-2 Compiler Modules, `234,768 B`, `380` syms) | Time / Pass | Input Throughput | Output Throughput | Verification |
|---|---:|---:|---:|---|
| **Direct-LLVM `al3` → `al4.ll` (Before Optimization: 2× parse, per-fn `memset`, linear `SemaTable`)** | `8.862 ms` | `25.0 MB/s` | `104 MB/s` | `sha256(al2.ll) == sha256(al3.ll)` |
| **Direct-LLVM `al3` → `al4.ll` (After: 1× parse, single-alloc scratch, O(1) `SemaTable`, SWAR `LlvmRender`, fast `put_u32`)** | **`4.416 ms`** (**`2.01×` faster!**) | **`50.7 MB/s`** | **`~313 MB/s`** (backend only) | **`sha256(al2.ll) == sha256(al3.ll)`** (`939,744 B` LLVM IR, `0` Swift, `0` C11!) |
| **Direct-LLVM `al3` → C11 Emit (Wheeler DDC Cross-Check)** | **`2.360 ms`** | **`94.9 MB/s`** | `~234 MB/s` (backend only) | **`sha256(al4_from_llvm.c) == sha256(al3_from_c.c)`** (**`>23×`** faster than Swift `al0` at `4.1 MB/s`!) |
| **Direct-LLVM `al3` + LLVM 23 ORC JIT (`lli`) Live Tests** | `0.17–0.20 ms` emit | `56–64 MB/s` | — | `sha256.al` (**3/3 NIST**), `chacha20.al` (**2/2 RFC 8439**), `sat_rup.al` (**2/2 RUP-certified**) PASS! |

---

## Milestone SH10 — Pure-`al` Single-Entrypoint Automatic `use`-Import Discovery + Kahn Topo-Sort

Added pure-`al` zero-allocation `ImportScanner` (`bootstrap/graph/imports.al`) + wired `SelfHostGraph.kahn_topo_sort` (`bootstrap/graph/scc.al`) directly into `al1_driver.al` and `al1_shim.c` (`resolve` and `--auto`). `selfhost_verify.sh` now has **ZERO hardcoded file lists**: a single entrypoint `bootstrap/driver/al1_driver.al` discovers all **22** transitive compiler modules (`242,603 B`, `391` symbols) in deterministic topological order with import-cycle detection!

| Single-Entrypoint `--auto` Benchmark (`22` Modules, `242,603 B`, `391` syms) | Time / Pass | Input Throughput | Verification |
|---|---:|---:|---|
| **Direct-LLVM `al3` `emit-llvm --auto` (`967,076 B` LLVM IR)** | **`5.563 ms`** | **`41.6 MB/s`** | **`sha256(al2.ll) == sha256(al3.ll)`** (`2f9f1bcb2d...576637`, 0 Swift, 0 C11!) |
| **Direct-LLVM `al3` `emit-c --auto` (`231,527 B` C11)** | **`3.483 ms`** | **`66.4 MB/s`** | **Wheeler DDC PASS** (`sha256(al3_from_c.c) == sha256(al4_from_llvm.c) == 24c45f3563...aa67e`) |

---

## Milestone SH14 — Direct-SSA Optimizing `LlvmBuilder` (Zero-Alloca `let`/Params, Inline Immediates, True `phi`, `internal` + `nounwind`)

Upgraded `LlvmBuilder` (`bootstrap/emit/{llvm_ir_ty,llvm_builder,llvm_render,llvm_lower_expr,llvm_ast}.al`) to exploit the exact advantages of emitting LLVM IR directly instead of going through C11:
- **Zero-alloca SSA bindings** for all function parameters (`%p0..%pN`, `0x8000` tag) and immutable `let` locals (`0x10000` flag) — eliminating **`83.2%`** of `alloca`s, **`82.0%`** of `load`s, and **`68.5%`** of `store`s.
- **14-bit inline immediates (`0..16383`, `0xC000` tag)** with compile-time `coerce` folding, algebraic zero-identity elimination (`x + 0 -> x`), and power-of-2 `mul -> shl` strength reduction — eliminating **`78.9%`** of `add`s (`0` fake `add i64 0, K` constants!).
- **True SSA `phi` (`LlvmOp.phi2`)** with exact tracked predecessor block labels (`bst[29]`) for all short-circuit `&&`/`||` and ternary `cond ? a : b` expressions (`313` `phi` nodes, zero stack temporaries!).
- **`define internal ... nounwind`** linkage on all struct methods — unlocking LLVM `-O3` interprocedural inlining, specialization, and dead-code stripping.

| Metric (`22` Stage-2 Modules, `246,281 B`, `395` syms) | Before (SH13) | After (SH14 Direct-SSA) | vs C11 Backend (`clang -O3 al2_c.c`) |
|---|---:|---:|---|
| **IR size / lines (`al2.ll == al3.ll`)** | `967 KB` (`32,707` lines) | **`562 KB` (`18,318` lines, `-44.0%`)** | Bit-identical fixed point (`825b0c016e...5da94a`) |
| **`alloca` / `load` / `store` / `add`** | `2,632 / 8,506 / 3,613 / 3,756` | **`443 / 1,530 / 1,138 / 794`** | `-83% / -82% / -69% / -79%` |
| **`clang -O3` backend compile time** | — | **`4,042.9 ms`** | **7.2% faster** than C11 (`4,354.9 ms`) |
| **Native ARM64 binary size (`al2`)** | — | **`184.5 KB`** (`188,920 B`) | **8.0% smaller** than C11 (`200.5 KB`) |
| **Native runtime speed (`bench --auto`, 300 passes)** | — | **`3.165 ms/pass` (`74.2 MB/s`)** | **`1.47×` faster** than C11-built `al2_c` (`4.656 ms` / `50.4 MB/s`)! |
| **Direct-LLVM self-emit (`bench-llvm --auto`, 200 passes)** | `5.563 ms` (`41.6 MB/s`) | **`4.896 ms` (`48.0 MB/s`)** | **Wheeler DDC PASS** (`sha256(al3_from_c.c) == sha256(al4_from_llvm.c)`) |

---

## Milestone SH15 — Lazy `dlopen("libLLVM.dylib")` In-Process LLVM 23 Backend & ORC LLJIT (`al3 jit` & `al3 build-obj`)

Added zero-startup-cost lazy `dlopen("libLLVM.dylib")` loader (`bootstrap/driver/al1_llvm_dl.h` + `al1_shim.c`, `-std=c11 -Wall -Wextra -Werror` clean, zero compile-time LLVM dependency). `al3` now compiles & executes `.al` modules directly in-process via LLVM 23 **ORC LLJIT** (`al3 jit`) and emits native optimized ARM64/x86_64 `.o` object files directly in-process via **`LLVMRunPasses` + `LLVMTargetMachineEmitToFile`** (`al3 build-obj`) — **ZERO `lli`, ZERO `clang` IR compile, ZERO macOS `156–199 ms` AMFI spawn scan!**

| Operation (`al3` Zero-Swift Direct-SSA Compiler + In-Process LLVM 23) | Wall-Clock Time | Artifact / Output | Verification |
|---|---:|---|---|
| **`al3 jit stdlib/crypto/chacha20.al`** (dlopen + compile + ORC JIT + run) | **`44.4 ms`** | In-memory (0 disk writes, 0 AMFI) | **2/2 RFC 8439 tests PASS** |
| **`al3 jit bootstrap/verify/sat_rup.al`** (dlopen + compile + ORC JIT + run) | **`58.1 ms`** | In-memory (0 disk writes, 0 AMFI) | **2/2 MiniSat + RUPChecker proofs PASS** |
| **`al3 jit stdlib/crypto/sha256.al`** (dlopen + compile + ORC JIT + run) | **`~45 ms`** warm | In-memory (0 disk writes, 0 AMFI) | **3/3 FIPS 180-4 NIST vectors PASS** |
| **`al3 build-obj --auto -O0` (22 compiler mods → ARM64 `.o`)** | **`455.1 ms`** | `138 KB` Mach-O `.o` | **`9.6×` faster** than `clang -O3` C11 (`4,355 ms`) |
| **`al3 build-obj --auto -O3` (22 compiler mods → ARM64 `.o`)** | **`2,643.9 ms`** | `159 KB` Mach-O `.o` | **`1.65×` faster** than `clang -O3` C11; linked `al4_inproc` hits bit-identical fixed point! |

---

## Milestone SH16 — 100% Zero-Text Binary Typed IR → Direct `libLLVM.dylib` C-API (`LLVMBuild*`)

Eliminated textual `.ll` formatting (`LlvmRender`) AND textual `.ll` parsing (`LLVMParseIRInContext2`) completely! Pure-`al` `LlvmBinEmit` (`bootstrap/emit/llvm_bin.al`) packs validated `LlvmBuilder` `ir: Span<u64>` + `cpool` straight into binary records (`365 KB` across all 23 compiler modules), and `bootstrap/driver/al1_llvm_capi.h` materializes them directly via `LLVMBuild*` C-API calls inside `libLLVM.dylib` — passing **`LLVMVerifyModule`** with zero errors!

| Benchmark (`23` Stage-2 Compiler Modules, `254,529 B`, `402` syms) | Time | Throughput / Size | Verification |
|---|---:|---|---|
| **Zero-Text Binary `LlvmBuilder` (`bench-bin --auto`, 200 passes)** | **`3.252 ms/pass`** | **`74.6 MB/s`** (`365 KB` bin-IR) | **`1.44×` faster** than text `.ll` (`4.693 ms`), matching C11 (`2.993 ms`)! |
| **`al2 jit-bin` (`sha256.al`, `chacha20.al`, `sat_rup.al`)** | **`47–62 ms`** warm | Zero `.ll` text, zero `lli`/`clang`/AMFI | **3/3 NIST**, **2/2 RFC 8439**, **2/2 RUP-certified** PASS! |
| **`al2 build-obj-bin --auto -O0` (23 mods → ARM64 `.o`)** | **`709.7 ms`** (`17%` faster than text `852.9 ms`) | `143 KB` Mach-O `.o` | `LLVMVerifyModule` PASS! |
| **`al2 build-obj-bin --auto -O3` (23 mods → ARM64 `.o`)** | **`3,966.7 ms`** (`32%` faster than text `5,826.4 ms` under load) | `162 KB` Mach-O `.o` | Linked `al3_zerotext` hits bit-identical fixed point (`227fd57d83...9aa2f01`)! |

---

## Milestone SH17 — General User Structs (`%al_obj`), `self` Methods, Enums, Typed `throws`/`try`/`do-catch`, Zero-Copy `Span<u8> = "Str"` & `[...]` Array Literals in Pure-`al` `LlvmBuilder` + Direct `libLLVM` C-API

Added `bootstrap/emit/llvm_obj.al` (`LlvmObjOps`) + upgraded `parse_expr.al`, `parse_mod.al`, `symbols.al`, `llvm_ir_ty.al`, `llvm_builder.al`, `llvm_render.al`, `llvm_lower_expr.al`, `llvm_ast.al`, `llvm_bin.al`, and `al1_llvm_capi.h` (`LLVMVerifyModule` enabled on both `build-obj-bin` and `jit-bin`!). All **24** transitive compiler modules (`279,529 B`, `471` symbols) are discovered automatically from a single entrypoint with **0 `al lint` violations**!

| SH17 Verification Target (Compiled & Run by **Zero-Swift, Zero-C11, Zero-Text `al3 jit-bin`**) | Result |
|---|---|
| **`bootstrap/tests/sh17_structs_enums_throws.al`** (`Vec2` multi-field struct + `self` methods + `MathErr` enum + `throws`/`try`/`do-catch` + `Span<u8> = "Hello"` + `[10, 20, 30]`) | **1/1 PASS** (`LLVMVerifyModule` + ORC LLJIT!) |
| **`stdlib/crypto/sha256.al`** (with `[...]` array literal + `let msg: Span<u8> = "abc"`) | **3/3 FIPS 180-4 NIST vectors PASS** |
| **`stdlib/crypto/chacha20.al`** & **`bootstrap/verify/sat_rup.al`** | **2/2 RFC 8439** & **2/2 RUP-certified SAT** PASS |
| **24-Module Fixed Point (`al2.ll == al3.ll == al4_zerotext.ll`)** | **`b566958a44...0a9f31`** (`637,712 B` IR, **`4.36–5.17 ms/pass`**, **`51.6–61.1 MB/s`** zero-text binary!) |
| **Wheeler DDC Cross-Check (`al3` direct-LLVM == `al2_c` C11)** | **`12a6b3574f...253d332`** PASS |

---

## Milestones SH18 + SH19 + SH20 — Self-Hosted `al3 check` & RUP-Certified `al3 verify`, Subscript Slicing / `for x in` / Partial Decomposition, and Zero-`clang` `al3 build` (`ld_prime`)

Wired our pure-`al` semantic checker & `MiniSat` + independent `RupChecker` (`bootstrap/verify/{checker,sat_rup}.al`, `109` obligations formally proven by `FormalSAT`!), added zero-copy subscript slicing (`a[lo..hi]`, `a[lo..=hi]`, `a[..hi]`, `a[lo..]`, `a[..]`, nested), `for x in span`, `Span<T>(capacity: N)`, and partial iterable decomposition (`let [first, ...remaining] = xs`) directly into pure-`al` `al3`, and added zero-`clang` native Mach-O ARM64 linking (`al3 build` via direct `LLVMBuild*` + raw `/usr/bin/ld` `ld_prime`).

| SH18–SH20 Benchmark (`26` Self-Hosted Compiler Modules, `~316 KB`, `515` syms) | Time / Result | Verification |
|---|---|---|
| **`al3 check --auto` (`26` files, `481` funs, `1,983` calls)** | **`2.98 ms`** (`101 MB/s`!) | `0` errors; catches inverted `for i in 5..2` in `0.02 ms`! |
| **`al3 verify --auto` (`MiniSat` + independent `RupChecker`)** | **`6.40 ms`** (`26` RUP-certified 64-lane proofs!) | `0` errors; SAT solver completely outside TCB! |
| **`al3 jit-bin` (`sh19_slices_forin_decomp.al`, `sha256.al`, `chacha20.al`, `sat_rup.al`, `sh17`)** | **100% PASS** (`LLVMVerifyModule` + ORC LLJIT) | All slice forms, `for x in`, `let [first, ...remaining]`, `Span<u8>(capacity: 32)`! |
| **`al3 build -O3` (ZERO Swift, ZERO C11, ZERO `.ll` text, ZERO `clang`!)** | **`~92 ms` total** (direct `LLVMBuild*` + `/usr/bin/ld` `ld_prime`) | Native Mach-O ARM64 executables pass 100% (`sh19_exe`, `sha256_exe` 3/3 NIST)! |
| **26-Module Fixed Point (`al2.ll == al3.ll == al4_zerotext.ll`) + Wheeler DDC** | **BIT-IDENTICAL PASS** | Zero Swift, zero C11, zero `.ll` text in binary build! |
