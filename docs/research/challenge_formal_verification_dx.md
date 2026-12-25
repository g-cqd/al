# Adversarial Cross-Thread Challenge: `bsota_formal_verification_dx.md`

> **Challenger:** `thread-13` (Compiler Safety, Ownership/Aliasing, Multi-Backend Codegen LLVM/TPDE/C11, RAII & Incremental Builds)  
> **Target Study:** `/Users/gc/Developer/al/docs/research/bsota_formal_verification_dx.md` (`thread-19`)  
> **Mode:** Strictly read-only audit against live `/Users/gc/Developer/al` codebase (`HEAD = e63006cb`). Every critique below is anchored to exact `file:line` facts and concrete counterexamples.

---

## Executive Verdict

`thread-19`'s `bsota_formal_verification_dx.md` sets an ambitious and admirable vision for self-certified formal verification (`AlCertKernel`, `DiffSpfa`, `EufExplainKernel`, `--suggest-specs`, `compiler/tcb/`). **However, when stress-tested against the actual `al` compiler codegen, ABI, ownership/aliasing, RAII, C11 seed bootstrap, and `SemIR` reality, it contains `11` severe structural blind spots (`5` P0 Critical, `4` P1 High, `2` P2 Medium).**

Shipping P0–P2 of `bsota_formal_verification_dx.md` as currently specified would:
1. Build a **false-assurance `AlCertKernel` / `Arm64Lift` pipeline** that cannot certify even a single real function in `std/crypto/` (let alone LLVM `-O3` or TPDE), while hiding `poison`/`undef`/memory/ABI/SIMD miscompilations;
2. Build **Octagon loop widening on a `SemIR` that does not currently lower loops, `if`, `switch`, `PHI` nodes, or wrapping arithmetic — and whose output is thrown away before LLVM/C11 codegen**;
3. **Break `seed/bootstrap.sh` and Wheeler DDC** if `std/formal/` TCB files are moved into `compiler/tcb/` without stripping `pub static let`, `use al.std.*`, `Span = [...]`, and synthesized conformances;
4. Give **false confidence in `test_ast_walk_totality.sh`** because `AstExprWalk` *already names* `switchStatement`/`doCatchStatement`/`ifStatement` while silently dropping non-tail statements, switch guards, and excess children past `outKids.count`;
5. Emit **unsound or uncompilable `--suggest-specs` fix-its** and break `--cache` / incremental proof receipts on cross-module edits.

Below is the complete attack organized by domain, followed by **concrete, verifiable closure criteria** for every single blind spot.

---

## Attack 1 — `AlCertKernel` (`<1,200` LOC TCB) & `Arm64Lift` / `LlvmIrLift` End-to-End Proof-Carrying Compilation

### Blind Spot 1.1 [P0-CRITICAL]: A 4-Order-of-Magnitude Chasm Between `Arm64Lift`/`LlvmIrLift` and Real `std/crypto/` + LLVM `-O3` / TPDE Codegen

**`thread-19`'s Claim (`Pass 4.1`, `P2-3`):**
> "Emit standalone `<50 KiB` `.alcert` binary proof bundle for all of `std/crypto/` linking source VCs (`AlCertKernel`) + LLVM TV (`LlvmIrLift`) + ARM64 machine-code validation (`Arm64Lift`), independently re-verifiable in `<10 ms` by a `<1,500`-LOC checker without trusting `al`, LLVM, or any SMT solver."

**Code-Verified Attack:**
Inspecting the actual implementations in `/Users/gc/Developer/al/std/formal/arm64_lift.al` (`373` LOC) and `std/formal/llvm_ir_lift.al` (`499` LOC) exposes five fatal disconnects:
1. **Toy Straight-Line 2-Arg ALU Subset:**
   - `arm64_lift.al:1-50` decodes ONLY **11 straight-line ALU opcodes** (`ADD`, `SUB`, `MUL`, `UDIV`, `AND`, `ORR`, `EOR`, `LSL imm`, `LSR imm`, `MOVZ`, `RET`) on **ONLY `x0`/`x1` (`p0`/`p1`)**.
   - Real `std/crypto/` functions (`X25519`, `Ed25519`, `ChaCha20Neon`, `Poly1305Neon`, `ML-DSA`, `SHA-256`) require: `LDR`/`STR`/`LDP`/`STP` (stack spills, `Span` pointer loads/stores, callee-saved `x19–x28`/`x29`/`x30`/`sp`), `B`/`B.cond`/`CBZ`/`CBNZ`/`BL` (branches, loops, helper calls), `CMP`/`CSEL`/`ADCS`/`SBCS`/`UMULH` (128-bit multi-limb carries!), `ADRP`+`ADD` (rodata tables), **`NEON`/`Crypto` SIMD** (`LD1`, `ST1`, `TBL`, `PMULL`, `EOR.16B`, `SHA256H`), and `MRS`/`MSR DIT` (`constant_time` barriers!). None of these exist in `Arm64Lift`.
2. **ABI & Compact Struct (`%al_obj` / `%al_obj1..4`) Blindness:**
   - `Arm64Lift` assumes scalar inputs in `x0, x1` and scalar output in `x0`. Real `al` functions pass `Span<T>` as `(ptr, len)` register pairs (`x0, x1`, `x2, x3`, ...), `inout Span<T>` as by-ref `%al_span*` descriptor pointers (which may reload `ptr`/`len` unless hoisted), compact value structs `%al_obj1..4` in `x0..x3`, structs `> 32` B via `x8` indirect `sret` + stack `byval`, and floats in `d0..d7` (`HFA`). A certificate ignoring AAPCS64 calling conventions & stack frame layout cannot prove equivalence between LLVM IR and `.text`!
3. **`LlvmIrLift` Ignores LLVM `poison` / `undef` / `nsw` / `nuw` / `exact` / `noalias` Semantics:**
   - `llvm_ir_lift.al:4-6` explicitly notes it strips `nuw`/`nsw`/`exact` flags (only tracking partial `nuw`), and has **zero model of LLVM `poison`, `undef`, `freeze`, memory, aliasing, or UB-driven dead-code elimination**.
   - Alive2 (Lopes et al., PLDI 2021) proved that **the majority of real LLVM `-O3` miscompilations** involve `nsw`/`nuw` poison propagation, `noalias` violation, `select`/`br` on `poison`, or GEP `inbounds` UB. Even worse: `al`'s own `SemInst` (`compiler/semir/inst.al:128-159`) proposes injecting **`add nuw`, `add nsw`, `udiv exact`, `zext nneg`, `or disjoint`, `nnan ninf`** into LLVM — **the exact flags that turn a tiny verifier slip into catastrophic LLVM UB miscompilation**, yet `LlvmIrLift` strips them!
4. **64-Bit `MUL`/`UDIV` Bit-Blasting Blows Past the `2 MiB` Proof Slab & `<50 KiB` `.alcert` Budget:**
   - Notice `arm64_lift.al:16` and `llvm_ir_lift.al:17` both test **`bits: 8`**!
   - Bit-blasting a single 64-bit `bvmul` generates `~4,096` full adders (`>25,000` CNF clauses); an LRAT proof for two 64-bit multiplies (like Montgomery reduction or ChaCha20/Poly1305) is **tens of megabytes**, NOT `<50 KiB`, and cannot finish in `<10 ms` inside a `2 MiB` `SmtWorkspace`!
   - **Round-4 Evidence (`R4-P0-1`):** Trying to dodge 64-bit blowup via 8-bit `0..255` sampling in `al cert-llvm` caused it to **falsely certify `add i64 %a, 0` ≡ `and i64 %a, 255`**!
5. **RAII, `defer`, Heap, and Exception (`_al_err_flag` / `throws`) Invisible to the Certifier:**
   - Real functions allocate `Span(heap:)`, run `defer { ConstantTime.wipe(...) }`, and propagate `throws(E)`. Even if the return value in `x0` matched, a miscompiled RAII free (e.g. Round-6 `4J` ASan UAF or `W0208` missing stack wipe on error return!) is **100% invisible** to a pure register-output equivalence check.

### Blind Spot 1.2 [P0-CRITICAL]: `AlCertKernel` Cannot Certify Translation Without Binding Certificate ↔ Actual Compiled Artifact + Axiom Soundness

**Attack on `Pass 3.2A` (`AlCertKernel`):**
- `AlCertKernel` verifies *a list of abstract proof steps* (`RUP_LRAT_STEP`, `FARKAS_DUAL`, `OCTAGON_PATH`, `EUF_EXPLAIN`, `BV_TNUM_BOUND`).
- **Missing Soundness Link (The "VCG Trust Gap"):** Checking that CNF $F$ is UNSAT proves **nothing** about the program unless the **VC Generator (VCG)** that translated `al` source / `SemIR` / `ARM64` into $F$ is ALSO inside the TCB or independently audited! If a bug in `SemAstLower` or `SpecVerifier` drops a precondition or emits a trivial `false => obligation` VC, `AlCertKernel` happily returns `ProofVerdict.proven()` with a 100%-valid LRAT proof of a **bogus VC**!
- Furthermore, rule `0x4 = EUF_EXPLAIN` accepts `rewrite(ruleId)` ("axiom") steps. **Who validates the soundness of `ruleId` axioms?** One unsound algebraic rewrite rule in `std/compiler/egraph.al` (e.g., `(a + b) - b == a` without checking checked-overflow traps, or `(x / y) * y == x` ignoring truncation/div-by-zero!) lets `EufExplainKernel` certify `false`!
- Finally, rule `0x5 = BV_TNUM_BOUND` claims `O(1)` sound transfer checking, but verifying a single `tnum` step without verifying **which instruction's operands** fed `(valA_mask0, valA_mask1)` allows forged intermediate masks unless the certificate encodes the **full SSA DAG** back to function inputs!

### Blind Spot 1.3 [P1-HIGH]: Missing Backend Reality Check for `--fast` TPDE vs. LLVM `-O3`

- `bsota_formal_verification_dx.md` mentions `TpdeArm64` in passing (`arm64_lift.al` docstring) and assumes LLVM `-O3` binary certification is realistic in P2-3.
- **Codegen Reality (`compiler/driver/al_llvm_opt.al:134`, `al_llvm.al:200`):** Today `al build --fast` still runs `libLLVM` `-O0` FastISel, while LLVM `-O3` performs aggressive loop vectorization, SLP, GVN, LICM, SROA, and register coalescing—making general `LLVM -O3` → `ARM64` symbolic equivalence **an unsolved research problem** without LLVM-side witness emission (like Vellvm/CompCert's per-pass validators).
- By contrast, a **true single-pass pure-`al` TPDE backend** (1-to-1 basic-block lowering, no instruction reordering) IS tractably certifiable block-by-block! `thread-19`'s study conflates certifying arbitrary LLVM `-O3` output with certifying structured single-pass TPDE output.

---

## Attack 2 — `SemIR` & Bounded Octagon Threshold Widening (`<= 4` iter, `< 15 µs/loop`)

### Blind Spot 2.1 [P0-CRITICAL]: `SemIR` Today Does NOT Lower Loops, Branches, `PHI`s, `inout`, or Wrapping Ops — AND Is Completely Disconnected From Real LLVM/C11 Codegen!

**`thread-19`'s Claim (`Pass 2.1 #4`, `Pass 3.2B`, `P1-2`):**
> "`compiler/semir/` ALREADY has a compact, typed SSA IR (`SemIR`, `25` files, ~`30` opcodes)... Add `compiler/semir/verify_octagon.al` running bounded (`<= 4` iter) `DiffSpfa` Octagon widening + narrowing on `SemIR` SSA loops... eliminates `>80%` of manual `invariant i <= n` annotations across `std/`."

**Code-Verified Attack (`compiler/semir/{lower_ast,inst,pipeline}.al`):**
1. **Zero Loops or Branches in `SemAstLower` (`compiler/semir/lower_ast.al:95-134`):** `lowerSingleStmt` ONLY handles `letStmt`, `varStmt`, `deferStmt`, `returnStmt`, `throwStmt`, `assignStmt`, and `exprStmt`. **`if`, `switch`, `for`, `while`, `break`, `continue`, `guard`, and `do/catch` ALL fall through to `return 0xFFFF_FFFF` (silently dropped!)**.
2. **Zero `PHI` Nodes & Missing Core Opcodes (`compiler/semir/inst.al:11-106`):** `SemOp` has **only `24` opcodes** — NO `opPhi`, NO `opSubWrap`/`opMulWrap`, NO `opAnd`/`opXor`/`opShl`/`opAshr`/`opSdiv`/`opSrem`, NO `opIcmp`/`opSelect`, NO `opSext`/`opTrunc`, NO `opSlice`! You **cannot** perform SSA loop widening without `PHI` nodes or CFG back-edges!
3. **Hard `128`-Instruction Silent Skip (`compiler/semir/pipeline.al:76`):** `if nInst == 0 || nInst > 128 { return 0 }` — any real function over 128 instructions is silently skipped!
4. **No `originTok` Slot in 16-Byte `SemInst`:** `inst.al:4-5` packs all 128 bits (`op:8 | qual:8 | flags:16 | typeID:32 | arg0:32 | arg1:32`). `thread-19`'s Pass 3.1 proposes "carrying 1 `u32` `originTok` per instruction" without accounting for the parallel `originToks[]` slab or 24B/32B layout change (and cache-line doubling).
5. **Disconnected Throwaway Codegen (`compiler/semir/pipeline.al:106-114`):** `SemPipeline.runOnWords` runs `SemLlvmEmit` and `SemC11Emit` into throwaway stack buffers (`512` words / `1024` bytes) and **discards them**. The real compiler backends (`compiler/emit/llvm_*.al` and `compiler/emit/c11_*.al`) lower **directly from raw `AstArena`**, NEVER reading `SemIR`! Therefore, `SemVerifyPass` stamping `flagBoundsProven` / `flagNuw` / `flagNsw` onto `SemIR` has **zero effect on emitted binaries** AND risks **semantic skew** where `SemIR` proves something about a different lowering than LLVM/C11 actually compiles!

### Blind Spot 2.2 [P0-CRITICAL]: Soundness Holes in Octagon Widening Under Wrapping Arithmetic (`+%`), Signed/Unsigned Casts, Aliasing `inout`, Struct Fields, and Non-Linear Bounds

Even after `SemIR` gets real CFG/SSA lowering, `thread-19`'s Octagon algorithm (`Pass 3.2B`) has **six classic abstract-interpretation soundness traps** that are completely unaddressed:
1. **Wrapping Operators (`+%`, `-%`, `*%`) vs. Mathematical Integers ($\mathbb{Z}$):**
   - `DiffSpfa` and `OctagonWitness` reason over mathematical `i64` ($\mathbb{Z}$), NOT modular $\mathbb{Z}/2^{64}\mathbb{Z}$!
   - If a loop does `i +%= 1` (standard in `al` for zero-trap loops!) or `len -% 1` when `len == 0` (`usize` wraps to `u64::MAX`), treating `+%`/`-%` as linear `i' = i + 1` in an Octagon is **UNSOUND** unless `i < u64::MAX` / `len >= 1` is proven BEFORE the wrapping transfer! Conversely, treating every `+%` as `⊤` (unknown) destroys `>80%` of `std/` loops because `std/` uses `+%`/`-%` pervasively!
2. **Signed `i64` vs. Unsigned `usize`/`u64` Sign-Flip:**
   - `CheckedI64` in `OctagonWitness` is signed 64-bit (`[-2^63, 2^63-1]`). Any `usize` `Span.count` or `u64` offset `>= 2^63` becomes **negative** if bit-cast into `i64` Octagon nodes! Unless `SemIR` explicitly enforces `0 <= span.count <= 2^62` (or unsigned domain guards), `off + 1 <= buf.count` can falsely prove or overflow!
3. **`inout` Mutation & Aliasing Havoc Inside Loops:**
   - Suppose a loop calls `helper(&buf, &pos)` or mutates `p.len` via `p.advance()` or writes through an aliased `Span` (`s1[i] = ...; s2[i]` where `s1` and `s2` share backing storage). If Octagon only tracks local scalar SSA variables without **havocing every variable/field reachable from an `inout` argument or `mutating` receiver**, it will retain stale pre-call bounds (`pos <= n`) after `helper(&pos)` sets `pos = n + 100` — **classic soundness bug (false `.proven` -> runtime OOB trap)**!
4. **Struct-Field & Slice-Length Mutations (`s = s[k..]`):**
   - Real `al` parsers (`std/text/json_simd.al`, `std/net/`, `compiler/lexer/`) hold loop cursors inside structs (`state.pos`, `cursor.off`) or shrink subslices (`rem = rem[n..]`). Tracking only flat scalar locals misses struct-field cursors unless `OwnershipCheck`'s Place-Tree guarantees no aliasing on `state.pos`.
5. **Non-Linear / Strided / Bitwise Bounds:**
   - Real `std/crypto/` and `std/text/` hot loops use `i += 4` / `i += 16` (NEON quads), `idx = row * stride + col`, `off = (len + 15) & ~15`, or `i = (i + 1) & mask`. Pure Octagons (`±x ± y <= c`) cannot represent `row * stride + col < rows * stride` or `(x & mask) < cap` without explicit **Reduced Product coupling** with `Tnum` (for `& mask`) and nonlinear interval multiplication (for `row * stride`).
6. **Latency Misestimate (`< 15 µs/loop`):**
   - `DiffSpfa` takes `1.4 µs` for a *single* shortest-path query, NOT full Octagon closure + threshold widening + narrowing + witness extraction! A `2V`-node Octagon (`V = 16 → 32` nodes) with `4` widening + `1` narrowing iterations + `2`-path tightening + witness serialization across nested loops will realistically take `50–250 µs/loop` unless variables are aggressively partitioned via ELINA-style online block decomposition (only variables co-occurring in linear constraints share an Octagon block).

---

## Attack 3 — `compiler/tcb/` Under Wheeler DDC C11 Seed, `--suggest-specs`, & `test_ast_walk_totality.sh`

### Blind Spot 3.1 [P0-CRITICAL]: Moving `std/formal/` TCB Files Into `compiler/tcb/` Breaks `seed/al_seed.c.gz` & Wheeler DDC!

**`thread-19`'s Claim (`Pass 2.1 #2`, `Pass 4.1 #3`, `P0-2`):**
> "Unify `compiler/verify/{diff_graph,rup_checker,sat_rup}.al` (`1,086` LOC) with `std/formal/{diff_spfa,rup,cdcl,farkas,model_eval}.al` behind a shared zero-dep `<1,500`-LOC TCB kernel compiled into `seed/al_seed.c.gz`."

**Code-Verified Attack:**
Grep of `/Users/gc/Developer/al/std/formal/{verdict,checked_math,diff_spfa,farkas,rup,model_eval,octagon_witness,cdcl_t}.al` proves **four immediate C11 seed incompatibilities**:
1. **Forbidden `pub static let` constants:** Every single one of `verdict.al:37`, `checked_math.al:25`, `diff_spfa.al:25` uses `pub static let` (e.g. `pub static let proven: u32 = 0`, `maxVal: i64 = ...`), whereas `compiler/` is restricted to `pub static fun` constants because `seed/al_seed.c` (`compiler/emit/c11_*.al`) does not emit C11 compile-time globals for `static let` reliably across all seed compilers!
2. **Forbidden `use al.std.*` dependencies:** `verdict.al`, `checked_math.al`, `farkas.al`, `model_eval.al` all import `use al.std.core.ops` and `use al.std.core.protocols` (`Equatable`, `Sendable`, `Hashable`) — pulling `std/core/` (and protocol synthesis passes!) into the Stage-0 C11 seed graph!
3. **Forbidden `Span<T> = [...]` stack array literals:** Used in `cdcl_t.al:136,185-194` (and `semir/lower_ast.al` tests) — violates `W0207` (`compiler_seed_unsafe_construct`)!
4. **C11 Signed-Overflow UB in `checked_math.al` & `diff_spfa.al`:** `seed/bootstrap.sh` compiles `al_seed.c` with `cc -std=c11 -Wall -Wextra -Werror`. Any wrapping `+%`/`-%` inside `compiler/tcb/` that lowers to signed C `int64_t` arithmetic without unsigned wrap-and-cast introduces **C11 UB inside the Stage-0 TCB itself** (and `al_seed.c.gz` is currently `541 KiB` compressed — pulling in `std/` bloat risks ballooning the seed and breaking `seed/verify_ddc.sh`!).
5. **Module-Namespace Re-Export Friction:** `std/formal/verdict.al` is `proven mod al.std.formal.verdict` consumed by external packages; `compiler/tcb/` is `compiler.tcb.*`. `al` has no transparent `pub use` symbol re-export syntax yet, so "re-exporting `compiler/tcb/` from `std/formal/`" without duplicating thin wrapper types (`ProofVerdict`) or adding `pub use` requires an explicit language/module-resolver feature that `thread-19` never budgeted!

### Blind Spot 3.2 [P1-HIGH]: `test_ast_walk_totality.sh` Creates a False Sense of Security (Proved Directly in `compiler/verify/ast_walk.al`!)

**`thread-19`'s Claim (`Pass 3.2D #1`, `P0-1`):**
> "A 40-line script/test parses every `pub static fun <kind>() -> u32` in `compiler/ast/arena.al` and asserts EVERY expression/statement `AstKind` is explicitly classified in `AstExprWalk` — making 'forgot `tupleLiteral`/`switch`/`doCatch`' structurally impossible!"

**Code-Verified Attack (`compiler/verify/ast_walk.al:22-114`):**
Even if `test_ast_walk_totality.sh` passes `100%` today, `AstExprWalk` **ALREADY has three live silent-drop bugs on nodes it explicitly handles**:
1. **Silent truncation at `outKids.count` (`ast_walk.al:22-25`):** `if id == 0 || cnt >= outKids.count { return cnt }` — any call with `> outKids.count` arguments, struct literal with `> 16` fields, or `switch` with `> 16` arms **silently drops all trailing children** with ZERO error or overflow bit!
2. **Non-tail statements & switch guards silently dropped (`ast_walk.al:84-114`):** `stmtExprChildren` calls `tailExprOfBlock` on `doCatchStatement`, `switchStatement`, and `ifStatement` — silently skipping **every non-tail statement** in those blocks AND skipping `case .a if <guard>` guard expressions!
3. **Pass-level blind spots unaffected by `AstExprWalk`:** `AstExprWalk` only enumerates *expressions*; statement walkers (`c11_stmt.al`, `ownership_stmts.al`, `switch_exhaust.al`, `sendable_check.al`) still have their own `switch k` over statement `AstKind`s (which is exactly how Round-6 found `c11_stmt.al` silently dropping `deferStatement`!). A grep script checking `ast_walk.al` would NOT have caught a single one of Round-6's `switch_exhaust`, `c11_stmt`, or `trust_boundary` bypasses!

### Blind Spot 3.3 [P1-HIGH]: `--suggest-specs` Fix-It Synthesis Can Generate Unsound, Over-Restrictive, or Breaking Public API Changes

**`thread-19`'s Claim (`Pass 4.1 #2`, `P2-2`):**
> "Using the exact same Farkas dual / Octagon cut that failed to close a VC, `al` can compute the weakest missing linear precondition or loop invariant and emit it as a machine-applicable JSON/LSP quick-fix."

**Attack:**
1. **Weakest Precondition vs. Buggy Implementation (The "Spec-Overfitting" Trap):** If a function has a real off-by-one bug (`buf[off + 2]` when it meant `buf[off + 1]`), `--suggest-specs` suggesting `requires off + 3 <= buf.count` **silently masks a real bug** by weakening the function's contract (and breaking every caller that only guarantees `off + 2 <= buf.count`!).
2. **Public Semver / Caller Cascade:** Adding a `requires` clause to a `pub fun` is a **breaking API change** that invalidates cached proof receipts for every downstream caller across the entire dependency graph! An automatic quick-fix MUST distinguish `private` helpers (safe to strengthen `requires`) from `pub` entrypoints (should suggest a runtime `guard ... else { return/throw }` instead of breaking callers!).
3. **Farkas Dual Direction Confusion:** A Farkas dual exists when a linear system is **UNSAT** (i.e. the proof *succeeded*!), NOT when a VC *failed* (which is **SAT** with a counterexample model!). When a VC fails, you do NOT have a Farkas dual—you have a **counterexample point** (or a set of violated bounds inequalities whose negated conjunction is the weakest missing precondition via weakest-precondition backward substitution `wp(body, Q)`!). `thread-19` inverted Farkas duality here.

### Blind Spot 3.4 [P1-HIGH]: Unaddressed Cross-Domain Interactions with Incremental Caching, Ownership, RAII & Diagnostics

1. **Incremental Proof-Certificate Cache Invalidation (`Pass 2.2 #3`):**
   - `thread-19` proposes caching `(fnBodyHash, calleeSpecHashes) -> AlCert`, **omitting four soundness-critical inputs** (the exact class of bugs documented in `docs/SOUNDNESS_RECORD.md` `SR-02`!):
     - Referenced `pub static let` / `const` values in other modules;
     - Referenced struct/enum field counts & layouts (for `reflect.*` and `SwitchExhaust`);
     - Transitive `effects` of callees (for `EffectLattice` / `proven mod` / `CT-6`);
     - Compiler/TCB version & target architecture (`Target.arch` / pointer width `usize`).
   - Omitting any of these produces **stale `.proven` cache hits** after a cross-module edit!
2. **Prophetic `old(x)` / `final(x)` (`Pass 2.2 #2`) Depends on Fixing `OwnershipCheck` First:**
   - `thread-19` relies on `OwnershipCheck`'s Law of Exclusivity to guarantee zero aliasing on `inout` parameters ("no separation logic needed!").
   - **Round-6 Refutation:** Our Round-6 attack proved **4 live exclusivity bypasses** (`1A` nested `mutating` on immutable `let`, `1C` `p.addVal(p.x)`, `1G` `Pair(a: buf, b: buf)` `Span`-field aliasing, `1I` `writeAndRead(&buf, buf[0])`)! Until `OwnershipCheck` enforces Place-Tree + 64-bit Origin-Mask exclusivity (`bsota_compiler_safety_codegen.md` Pass 3.1), prophetic `old(x)` postconditions are **UNSOUND** whenever two `Span` fields or a `mutating` receiver alias!
3. **`al test` Failure DX (`P0-3`: `expect(a == b)` Value Printing & Trap `file:line`) Risks Breaking `--fast` TPDE, `emit-c`, and JSON/LSP Streams:**
   - `P0-3` proposes lowering `expect(a == b)` to `__al_expect_fail_cmp(line, lhs, rhs, op)` and printing `al trap: file:line` before `llvm.trap` in `al test` / `-O0`.
   - **Missing Constraints:**
     - What if `a` and `b` are structs (`%al_obj1..4`), floats (`f64`), or `Span<u8>`? A single `__al_expect_fail_cmp(u32, i64, i64, u8)` only handles scalar integers and will misprint floats/unsigned `u64 > i64::MAX`/structs unless type-dispatched!
     - `al test` trap hooks must NOT leak into `--cert-ct` / `effects constant_time` functions (a trap diagnostic print calls `write(2, ...)`, introducing `EFF_IO` and secret-value printing = **CWE-209 secret leakage**!).
     - Multi-span borrow diagnostics (`E0102`) MUST serialize secondary spans cleanly in `--message-format=json` (`"related": [...]`) without truncating the `DiagFmt` buffer (our Round-3/5 audits already caught 2048B JSON truncation bugs!).

---

## Attack 4 — Two Missing P2 Architectural Gaps

1. **[P2-1] `W0206` (`ct_leaf_barrier`) Can False-Positive on Standalone Public Crypto Primitives:**
   - `P0-1` triggers `W0206` whenever an `@inline(always)` function carries `effects constant_time` and has non-CT callers, OR (in `compile-time-bug-class-detectors.md`) whenever a `private` helper carries `effects constant_time`.
   - **Edge Case:** If a `private` helper is called by BOTH a `constant_time` entrypoint AND a non-CT test/benchmark, stripping `effects constant_time` from the helper without verifying the caller carries `DIT` (via `EffectLattice` top-down CT-scope flow!) could leave a CT helper running with `DIT = 0`! `W0206` MUST be paired with `EffectLattice`'s top-down CT-scope check (only suppress inner `DIT` when *every* call site is proven to execute inside an active `DIT = 1` scope, or compile two clones: a `dit`-inherited internal symbol and a `dit`-setting public wrapper!).
2. **[P2-2] `test_verifier_soundness_fuzz.sh` Oracle Gap (UB / Non-Termination / Resource Traps):**
   - `P1-3` defines soundness fuzzing as `al verify == 0 => no runtime trap`.
   - **Missing Cases:** (a) Checking `al verify == 0` alone misses **LLVM `-O3` UB miscompilations** where LLVM *deletes* the trap instead of firing `SIGTRAP`! The fuzzer MUST run the verified binary compiled under **BOTH `-O0` (traps preserved) AND `-O3` AND `al emit-c` + `clang -fsanitize=address,undefined`**, asserting `exit(-O0) == exit(-O3) == exit(C11-ASan/UBSan)` AND zero sanitizer reports! (b) Generated programs with `Span(heap:)` must ALSO pass `al test --check-leaks` / ASan LSan!

---

## Concrete Closure Matrix — Acceptance Criteria Required Before Roadmap Sign-Off

Every blind spot above is **CLOSED** only when `bsota_formal_verification_dx.md` explicitly incorporates the corresponding architecture change and measurable gate:

| ID | Severity | Blind Spot Summary | Required Closure Acceptance Criterion |
| :--- | :---: | :--- | :--- |
| **FV-C1** | **P0** | `Arm64Lift`/`LlvmIrLift` are 11-opcode 8-bit straight-line ALU prototypes; cannot certify `std/crypto/` or LLVM `-O3` (`poison`/`undef`/memory/SIMD/ABI/64-bit `bvmul` blowup) | Explicitly scope `P2-3` into **(a) Tier-1 `QF_BV64` + Alive2-style `poison`/`nsw`/`nuw` TV** (fail-closed `UNKNOWN` on unmodeled ops — **never** 8-bit sampling on `i64`!) and **(b) block-level symbolic `AL-MIR ⊑ ARM64` certification specifically for single-pass pure-`al` TPDE** (plus `PostRaCtCert` for LLVM `-O3` binary CT/DIT), rather than claiming full LLVM `-O3` `std/crypto/` `<50 KiB` functional equivalence proofs via 11-opcode `Arm64Lift`. |
| **FV-C2** | **P0** | `AlCertKernel` VCG trust gap, unverified `EufExplain` rewrite axioms, and unchained `BV_TNUM_BOUND` steps | Specify: (1) every `EufExplain` rewrite rule ID comes from a **fixed, finite, separately SMT-verified axiom table** (`<= 32` total rules, side-condition checked for overflow/div0); (2) `BV_TNUM_BOUND` checks full SSA chains from declared inputs; (3) document the exact **VCG boundary** in TCB accounting (TCB = `AlCertKernel` + minimal VCG, not `AlCertKernel` alone). |
| **FV-C3** | **P0** | `SemIR` does not lower loops/`if`/`switch`/`PHI`/wrapping ops, hard-bails at `128` insts, lacks `originTok`, and is disconnected from LLVM/C11 codegen | Add explicit prerequisite **P0/P1 milestone: Real CFG+SSA `SemIR`/`AL-MIR`** (lowering all control flow + `opPhi` + wrapping/bitwise ops + `>128` dynamic capacity + parallel `originToks[]` slab) **wired into real LLVM/TPDE/C11 codegen** BEFORE `verify_octagon.al` can claim `>80%` loop invariant elimination. |
| **FV-C4** | **P0** | Octagon widening unsound on `+%`/`-%` wrapping, unsigned `usize >= 2^63`, `inout`/aliasing havoc, struct cursors, and non-linear `row * stride` / `& mask` | Specify exact transfer soundness rules: (1) `+%`/`-%` only treated linearly when no-wrap is proven (else `⊤`/modular split); (2) `usize` domain invariant `0 <= count <= 2^62`; (3) full havoc of `inout`/aliased places on calls (coupled to `OwnershipCheck` Place-Tree + Origin-Mask); (4) reduced product with `Tnum` for `& mask`; (5) ELINA-style variable block decomposition with realistic `<50 µs/loop` target. |
| **FV-C5** | **P0** | `compiler/tcb/` deduplication breaks `seed/al_seed.c.gz` (`pub static let`, `use al.std.*`, `Span=[...]`, C11 signed UB, no `pub use` re-export) | Enforce strict **C11-Seed-Safe Subset** on `compiler/tcb/` (`pub static fun` only, zero `use al.std.*`, zero `Span=[...]`, unsigned-wrap arithmetic, verified by `W0207` + `seed/verify_ddc.sh` bit-exact DDC pass), and specify the exact `std/formal/` facade/re-export strategy without bloating `al_seed.c.gz`. |
| **FV-C6** | **P1** | `test_ast_walk_totality.sh` misses `AstExprWalk` silent buffer truncation (`outKids.count`), `tailExprOfBlock` non-tail drops, switch guards, and statement-walker switches | Upgrade `AstExprWalk` to **fail-closed overflow flag** (`overflow: inout bool`) + full block/guard traversal, and upgrade totality gate to **runtime synthetic-node meta-test** across ALL `56` `AstKind`s driving `AstExprWalk`, `C11StmtEmit`, `Ownership`, `SwitchExhaust`, and `EffectLattice`. |
| **FV-C7** | **P1** | `--suggest-specs` inverts Farkas duality (SAT has models, not Farkas duals!) and risks spec-overfitting bugs or breaking `pub` semver | Fix mathematical basis to **backward `wp(body, Q)` + model-guided cut** (not Farkas dual on SAT), emit `guard ... else` suggestions for `pub` APIs (reserving `requires` strengthening for `private` helpers), and require explicit human/agent review flag. |
| **FV-C8** | **P1** | Proof-receipt cache keys omit `static let`, struct layouts, transitive `effects`, and `Target.arch`; prophetic `old(x)` depends on closing Round-6 `OwnershipCheck` bypasses | Bind proof-receipt cache keys to the **unified per-module `depIfaceHash`** (matching `bsota_compiler_safety_codegen.md` Pass 3.6: `pub` sigs + layouts + `static let` + `effects` + target + toolchain); formally gate prophetic `old(x)` on closing Round-6 `1A`/`1C`/`1G`/`1I` via Place-Tree + 64-bit Origin-Mask. |
| **FV-C9** | **P1** | `expect(a == b)` & trap `file:line` DX lacks type dispatch (floats/unsigned/structs), CT-6 secret-leak exclusion, and JSON multi-span schema | Specify type-dispatched test helpers (`i64`/`u64`/`f64`/`bool`/`Span<u8>`), **forbid trap-value printing inside `effects constant_time` / `secret` scopes**, and add `"related": [...]` secondary-span JSON schema with bounded heap buffer (`>= 8 KiB`). |
| **FV-C10** | **P2** | `W0206` (`ct_leaf_barrier`) risks unguarded `DIT = 0` calls if helper is invoked from non-CT contexts | Couple `W0206` to `EffectLattice` top-down CT-scope tracking (only suppress inner `DIT` when all callers are proven inside `DIT = 1` or via internal/public dual entrypoints). |
| **FV-C11** | **P2** | `test_verifier_soundness_fuzz.sh` misses LLVM `-O3` UB trap deletion and heap leaks | Require 3-way execution (`al build -O0`, `al build -O3`, `al emit-c` + `clang -std=c11 -Wpedantic -fsanitize=address,undefined`) asserting exit-code equality + zero sanitizer/leak findings. |
