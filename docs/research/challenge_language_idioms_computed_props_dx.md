# Round-1 Adversarial Challenge: BSOTA-12 (`bsota_language_idioms_computed_props_dx.md`)

- **Challenger:** `thread-20`
- **Target Document:** `/Users/gc/Developer/al/docs/research/bsota_language_idioms_computed_props_dx.md` (Rev 1 by `thread-13`)
- **Audit Scope:** Cross-checked every compiler claim and P0/P1/P2 design detail directly against `/Users/gc/Developer/al` (`compiler/emit/{c11_expr,c11_ast,c11_stmt,llvm_computed}.al`, `compiler/ast/{parse_computed,parse_expr}.al`, `compiler/lint/{diag_codes,lint_checks,style_linter}.al`, `compiler/driver/al_lint_dir.al`, `std/core/numeric.al`) and downstream repos (`AemiWire`).

---

## Overall Assessment

`BSOTA-12` Rev 1 is an **exceptionally strong empirical study**: the 864-file census (`1,436` cluttered 0-arg getters vs `195` properties), the live Stage-2 feature-matrix probes exposing all 3 root-cause blockers (`c11_expr.al:405`, `parse_computed.al:204-245`, missing enum `.rawValue`), and catching the live silent trailing-closure bug (`PROBE G`) are all rock-solid.

However, an adversarial line-by-line audit against the actual compiler codebase uncovered **9 concrete technical blind spots** (3 Critical, 3 High, 3 Medium) that would cause implementation failures, C11 `-Wpedantic` breakages, UAF bugs, lint collisions, or governance contradictions if built as specified in Rev 1.

---

## Findings (Prioritized by Severity)

### [CRITICAL — B1] `C11ExprEmit` Has NO Local Variable Type Table & Cannot Lower Chained/Rvalue Computed Properties or Resolve Field-vs-Property Collisions
- **Where in BSOTA-12:** §3.1.1 (`DX-P0-1`), proposing `c11_prop.al` receiving `(syms, symCnt)` inside `C11ExprEmit.emitMember` (`compiler/emit/c11_expr.al:407`).
- **Forensic Reality:**
  1. `C11ExprEmit` currently has **zero local-variable / parameter type environment (`lvars`)** and **zero expression return-type tracking**. Passing `(syms, symCnt)` alone does NOT tell `emitMember` the nominal type of `v` in `v.count`, `r.origin` in `r.origin.isZero`, or `makeVec()` in `makeVec().manhattan`!
  2. **Field vs. Computed-Property Name Collision:** Across a multi-module C11 closure (`seed/al_seed.c`), `Span<u8>` has a *stored field* `.count` (`s.count`), while `Array` / `Ring` has a *computed property* `var count: usize` (`a.count`). Without tracking the receiver's type `T`, looking up `count` in `syms` will corrupt `s.count` into `Array__count(&s)` or emit `a.count`!
  3. **Illegal ISO C11 Rvalue Address-Taking (`&(T){ Vec2__zero() }`):** BSOTA-12 §3.1.1 suggests lowering rvalue `Vec2.zero.isZero` to `Vec2__isZero(&(Vec2){ Vec2__zero() })`. **That is a compile error in ISO C11!** In C11, you cannot brace-initialize a struct `(Vec2){ expr }` when `expr` already has struct type `Vec2` (`error: initializing 'int64_t' with an expression of incompatible type 'Vec2'`).
- **Required Fix in Rev 2:**
  1. Design a minimal scoped `C11TypeEnv` (`<= 120L` in `c11_prop.al`) tracking parameter types, `let`/`var` local types, and recursive expression-type inference for `ident`, `member` (field lookup), and `call` (return type lookup in `syms`) so `emitMember` resolves strictly by `(receiverOwnerType, memberName)`.
  2. For non-mutating instance computed getters in C11, either pass `self` **by value** (`static inline bool Vec2__isZero(Vec2 self)`) OR synthesize a 1-line by-value trampoline `AL_FN bool Vec2__isZero_v(Vec2 _v) { return Vec2__isZero(&_v); }` for rvalue receivers — 100% legal `-std=c11 -Wpedantic -Werror`, zero compound-literal abuse, and cleanly handles arbitrary chains `r.origin.normalized.isZero`!

---

### [CRITICAL — B2] ISO C11 §6.7.2.2 `-Wpedantic -Werror` Rejects `enum Op: u32` (`>= 0x8000_0000`) & `enum Mask: u64`
- **Where in BSOTA-12:** §3.1.3 (`DX-P0-3`) & Wave M4 (`compiler/abi/wire.al`, `compiler/emit/llvm_ir_ty.al`, `compiler/semir/inst.al`).
- **Forensic Reality:** Look at `compiler/emit/c11_ast.al:140-169`: `C11AstEmit.emitEnumTypedef` emits `typedef enum { Op__add = 1, ... } Op;`. Under ISO C11 §6.7.2.2 (`clang -std=c11 -Wpedantic -Werror`), **every C `enum` constant MUST fit in signed 32-bit `int` (`<= 0x7FFF_FFFF`)**!
  - `compiler/abi/wire.al` and `compiler/semir/inst.al` (explicit Wave M4 targets!) contain values like `0x8000_0000`, `0xFFFF_FF10`, and `u64` bitmasks (`1 << 48`). Emitting them inside C11 `typedef enum { ... }` immediately breaks Wheeler DDC C11 bootstrap with `-Wpedantic -Werror`!
- **Required Fix in Rev 2:**
  - Specify that typed raw-value enums (`enum E: u8 | u16 | u32 | u64 | i8 | i16 | i32 | i64`) emit in C11 as:
    ```c
    typedef uint32_t E;
    #define E__add ((uint32_t)1u)
    #define E__calleeTag ((uint32_t)0x80000000u)
    ```
    (NOT C `enum { ... }`!), with `.rawValue` lowering to an identity cast `(uint32_t)(expr)` and `fromRaw` lowering to a generated `static inline` switch/range validator. Only untyped enums whose tags fit in `0..INT_MAX` may emit C `enum`.

---

### [CRITICAL — B3] Direct Governance Contradiction in `DX-P2-2`: `@derive(Equatable, Hashable)` Is Explicitly Banned by `W0128`!
- **Where in BSOTA-12:** Executive Summary item 4, §4.1 item 4, and §4.2 `DX-P2-2` (`@derive(Equatable, Hashable, CustomStringConvertible)`).
- **Forensic Reality:** `al` **already** synthesizes `: Equatable` and `: Hashable` via `compiler/emit/value_derive_synth.al`, AND `compiler/lint/diag_codes.al:90,103`, `compiler/lint/lint_checks.al:246`, and `compiler/lint/style_linter.al:296` **explicitly enforce `W0128` banning `@derive(Equatable|Hashable|CaseIterable|RawRepresentable|OptionSet)`** (`"conform via ': Protocol' instead of '@derive(...)'; reserve @derive for Codable/Observable"`)!
- **Required Fix in Rev 2:**
  - Replace `@derive(Equatable, Hashable, CustomStringConvertible)` everywhere with **protocol conformance synthesis** (`pub struct Vec2: Equatable, Hashable, CustomStringConvertible`), scoping `DX-P2-2` to: (a) adding `: CustomStringConvertible` synthesis to `ValueDeriveSynth`, and (b) bringing C11 emitter parity for `: Equatable` / `: Hashable` / `: CustomStringConvertible`!

---

### [HIGH — B4] Trailing-Closure Fix (`DX-P0-4`) Must Address Control-Flow Brace Ambiguity (`if foo(x) { ... }`) & Remove `tryParseTrailingNoop`
- **Where in BSOTA-12:** §3.1.4 (`DX-P0-4`).
- **Forensic Reality:** `compiler/ast/parse_expr.al:67` calls `AstTypeParser.tryParseTrailingNoop(tokens, &ast, &st)` — THAT is the exact reason `PROBE G` (`apply(5) { v in v * 2 }`) compiled without error and silently returned the wrong result (it threw away the closure body and passed a dummy no-op!).
  - **Parser Hazard:** Simply replacing `tryParseTrailingNoop` with real trailing-closure parsing on every `call` will **break `if isValid(x) { ... }`, `for x in iter() { ... }`, `switch kind(x) { ... }`, and `guard check(x) else { ... }`** because the `{` after `)` is the statement block, NOT a trailing closure!
- **Required Fix in Rev 2:**
  - Specify an explicit **`suppressTrailingClosure` / `inControlHeader` parser flag** (set while parsing `if`/`for`/`switch`/`guard` condition expressions, cleared inside `(...)` and `[...]`) — identical to Swift's trailing-closure disambiguation rule — and explicitly delete `tryParseTrailingNoop` so unlowered trailing closures can NEVER silently miscompile again.

---

### [HIGH — B5] `static let` Constant-Folding, Stack-Buffer Sizes, `CH-10` `.almeta` Hashing, and `CT-6` `Secret` Isolation
- **Where in BSOTA-12:** §2 Trap 1 & §3.1.1.
- **Blind Spots:**
  1. **Compile-time constant positions (`Span<u8>(stack: MyMod.bufSize)`, `switch` `case` labels, `#assert(...)`):** Lowering `pub static let bufSize: usize = 64` purely as a C11 function `MyMod__bufSize()` turns `uint8_t _buf[MyMod__bufSize()]` into a **C11 VLA** (illegal in structs, rejected by static stack-budget checks and `-Wvla`)! Scalar literal `static let` MUST remain compile-time constant-folded in `ConstCheck`, `SemaTable`, and `C11` (`#define` / `enum` / literal emission), whereas struct-constructing `static var` lowers to a `static inline` function.
  2. **`CH-10` `.almeta` Early Cutoff (`compiler/pkg/almeta.al`):** Any `static let` or `static var` that gets constant-folded or inlined across module boundaries MUST contribute its value/body hash to `.almeta` (`staticLetValHash` / Section 2), or incremental builds will serve stale constants after an edit!
  3. **`CT-6` / `Secret<T>` Safety:** Explicitly forbid `static var` / `static let` from holding or returning `Secret<T>` (and forbid reading mutable TLS inside `proven mod` `static var`), preserving constant-time & determinism invariants.

---

### [HIGH — B6] Downstream Breaking-Change Risk (`AemiWire`, `GeneralsX`) & Naming Collision with BSOTA-11 (`std/core/numeric.al`)
- **Where in BSOTA-12:** §2 Trap 5 & Wave M1 (`std/core/numeric.al`).
- **Blind Spots:**
  1. **External Workspace Breakage:** Running `al fix --migrate-props` inside `/Users/gc/Developer/al` leaves external apps (`AemiWire`, `GeneralsX`, `Ask`) broken on compiler upgrade unless `al fix --migrate-props <dir>` ships as a **first-class CLI subcommand** usable on external repos AND/OR core `std/` methods carry a 1-release `@deprecated(renamed: "...")` migration window.
  2. **Cross-Study Naming Collision with BSOTA-11 (`bsota_intrinsics_dx.md`):** BSOTA-12 Wave M1 converts `std/core/numeric.al`'s `leadingZeroBitCount()`, `trailingZeroBitCount()`, `nonzeroBitCount()`, `byteSwapped()` into computed properties, while BSOTA-11 introduces zero-import hardware primitive intrinsics `x.leadingZeros`, `x.trailingZeros`, `x.popcount`, `x.byteSwapped` (and discovered that `numeric.al`'s current implementations are **branching, timing-unsafe software binary searches**!).
- **Required Fix in Rev 2:**
  - Reconcile naming explicitly with **BSOTA-11**: pick ONE canonical property naming convention across `std/core/numeric.al` and `IntrinsicRegistry` (e.g., `leadingZeros`, `trailingZeros`, `popcount`, `byteSwapped` — or Swift `leadingZeroBitCount` / `trailingZeroBitCount` / `nonzeroBitCount` / `byteSwapped` consistently in BOTH studies!) and delegate `numeric.al` directly to hardware intrinsics.
  - Specify `al fix --migrate-props <workspace>` as a standalone CLI deliverable BEFORE deleting any `std/` `()` getter!

---

### [MEDIUM — B7] Lint Code `W0035` Collides with Power-of-Two Bitmask, `al_lint_dir.al:409` Masks Out Bits `>= 256`, and `W0212` Needs Transitive-Call & Protocol Guards
- **Where in BSOTA-12:** §3.1.5 (`DX-P1-2`).
- **Forensic Reality:**
  1. `compiler/lint/diag_codes.al:85-95` assigns lint rules to **power-of-two bitmask positions**: `1`..`128`, `256` (`W0206`), `512` (`W0207`), `1024` (`W0211`). The next free bit is **`2048` (`W0212`)**, NOT `W0035`!
  2. `compiler/driver/al_lint_dir.al:409` currently executes `let mask: u64 = raw & (255 ^ fileSup)`, which **silently strips ALL bits `>= 256`** (including `W0206`, `W0207`, `W0211`, and any new `W0212`) when linting directories! `DX-P1-2` MUST explicitly fix `al_lint_dir.al:101,409,414,432` to widen the mask (`255` -> `4095`).
  3. **False-Positive Guards for `W0212` (`prefer_computed_property`):**
     - A syntactic "no loop in body" check misses `pub fun totalBytes() -> usize { self.sumChunks() }` (`O(N)` hidden inside a helper call!). Restrict `W0212` to **leaf `O(1)` bodies** (literal/field/arithmetic/constructor expressions, or callees proven `O(1)` in `SemEffectCheck`).
     - Exempt any method fulfilling a **protocol `fun` requirement** (otherwise `W0212` tells the user to break protocol conformance!).
     - Gate `W0212` as **opt-in / warning-only** until Waves M1–M4 land so `scripts/gate.sh` (`0` violations) does not explode with `1,436` immediate failures.

---

### [MEDIUM — B8] C11 Compound Literal Block-Lifetime UAF Trap on `Span<T> = [...]` (`DX-P1-1`)
- **Where in BSOTA-12:** §3.1.4 (`DX-P1-1`), lowering `var a: Span<u32> = [1, 2, 3]` to `(al_span_u32){ (uint32_t[]){ 1, 2, 3 }, 3 }`.
- **Forensic Reality (ISO C11 §6.5.2.5):** A C11 compound literal inside a nested block (`if cond { a = [1, 2, 3] }`) has **automatic lifetime ending at the inner `}`**, causing a **stack-use-after-scope UAF** under `--sanitize=all` when `a` is read after the `if`!
- **Required Fix in Rev 2:**
  - **Constant-element immutable `let a: Span<T> = [c0, c1, ...]`:** emit `static const T _al_lit_N[] = { c0, c1, ... };` (static storage duration — zero stack cost, zero UAF, safe to return or assign across blocks!).
  - **Mutable / runtime-element `var a: Span<T> = [e0, e1, ...]`:** allow C11 compound literal ONLY on same-scope initialization (checked by `ownership_stack.al` so it cannot escape an inner block or function return; reject inner-block reassignment `a = [...]` cleanly with `E0312: stack literal escapes scope`!).

---

### [MEDIUM — B9] `DX-P2-1` Loop-Free `O(1)` Property Gate Breaks Constant-Bounded Loops & `DX-P2-3` Verifier-Coupled Implicit Widening Breaks Predictability
- **Where in BSOTA-12:** §4.2 `DX-P2-1` & `DX-P2-3`.
- **Blind Spots:**
  1. **`DX-P2-1`:** Strictly banning *all* loops inside computed properties will falsely reject constant-bounded `O(1)` properties (e.g., `var isAllZero: bool` looping `for i in 0..16` over a fixed 16-byte key, or `for i in 0..4` over a `Mat4`). Define `O(1)` in `DX-P2-1` as **zero loops OR constant-bounded loops (`<= 64` iterations)** with `effects no_alloc, no_recursion`!
  2. **`DX-P2-3`:** Allowing implicit integer conversion only when `SemVerify` proves `0 <= x <= T.max` couples **type-checking acceptance to SAT/interval solver completeness** — a fragile UX where minor expression edits cause mysterious type errors. Restrict implicit widening strictly to **type-level lossless promotions** (`u8 -> u16 -> u32 -> u64`, `i8 -> i16 -> i32 -> i64`, `u8 -> i16`, `u16 -> i32`, `u32 -> i64`) plus **bidirectional literal typing** (`1 << shift` inheriting target width) — 100% deterministic, zero solver coupling!

---

## Summary Checklist for Round-2 Sign-Off

| ID | Severity | Resolution Required in BSOTA-12 Rev 2 |
|---|---|---|
| **B1** | CRITICAL | Add scoped `C11TypeEnv` (`lvars` + expr type inference) + by-value C11 getter/trampoline for rvalue chains (`Vec2.zero.isZero`) |
| **B2** | CRITICAL | Lower typed raw-value enums (`enum E: u32/u64`) to `typedef uint32_t E;` + `#define` constants in C11 (never ISO C11 `enum` for `>= 2^31`!) |
| **B3** | CRITICAL | Align `DX-P2-2` with `W0128` governance: `: Equatable, Hashable, CustomStringConvertible` protocol synthesis (NOT `@derive(...)`!) |
| **B4** | HIGH | Add `inControlHeader` brace disambiguation for trailing closures & delete `tryParseTrailingNoop` (`parse_expr.al:67`) |
| **B5** | HIGH | Keep scalar `static let` compile-time foldable (no C11 VLAs!), hash into `.almeta` `CH-10`, and forbid `Secret<T>` / mutable TLS in `static var` |
| **B6** | HIGH | Unify numeric property names with BSOTA-11 (`std/core/numeric.al` -> hardware intrinsics) & ship standalone `al fix --migrate-props <dir>` for external repos |
| **B7** | MEDIUM | Assign next free power-of-two lint bit `2048` (`W0212`), fix `al_lint_dir.al:409` `255` mask bug, add leaf-`O(1)` & protocol-requirement exemptions |
| **B8** | MEDIUM | Emit `static const` for constant `let Span = [...]` and enforce `ownership_stack.al` block-escape checks on mutable C11 compound literals |
| **B9** | MEDIUM | Permit constant-bounded `<= 64`-iter loops in `DX-P2-1` `O(1)` property check; restrict `DX-P2-3` to type-level lossless widening + bidirectional literal typing |
