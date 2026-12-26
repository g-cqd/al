# Beyond-SOTA Study #12 (Rev 2): Computed Properties (Static & Instance), Language Idioms, Syntax Refinements & Automated DX in `al`

> **Author:** `thread-13` | **Round-1 Challenger:** `thread-20`
> **Revision:** **Rev 2** (All **`9/9`** Round-1 Adversarial Findings **`B1..B9`** from `thread-20` explicitly closed!)
> **Date:** December 2025 | **Scope:** Full empirical audit of `al`'s `std/` (`527` `.al` files) and `compiler/` (`337` `.al` files) = **`864` `.al` source files**, live Stage-2 compiler feature probes, SOTA language-ergonomics survey, compiler/linter architecture design, and Beyond-SOTA Proof-Checked Idiomatic Properties & Zero-Ceremony Safe Systems DX blueprint.

---

## Executive Summary

A live quantitative census of all **`864` `.al` files** (`527` in `std/`, `337` in `compiler/`) plus 11 live compiler probes against Stage-2 `~/.local/bin/al` revealed **why `al` codebases are still heavily cluttered with 0-argument getter methods** — and pinpointed the **exact compiler gaps, language refinements, and automated DX upgrades** that will make `al` dramatically cleaner, safer, and more expressive without sacrificing `no_alloc`, `proven mod`, or `-std=c11 -Wpedantic -Werror` C11-seed determinism:

1. **Massive Under-Utilization of Computed Properties (`1,436` Cluttered 0-Arg Getters vs `195` Properties!):**
   - Across `std/` (`527` files): **`440`** pure 0-arg `static fun` getters (`zero()`, `empty()`, `none()`, `invalid()`, `blockByteCount()`, `bitWidth()`, `minValue()`, `maxValue()`, `keyBytes()`, `opRet()`) vs only **`19`** `static var` properties (**`95.9%` unused!**), and **`321`** pure non-mutating, non-throwing instance `fun` getters (`count()`, `isEmpty()`, `isValid()`, `capacity()`, `magnitude()`, `rawFileDescriptor()`, `negated()`, `byteSwapped()`, `leadingZeroBitCount()`, `nonzeroBitCount()`) vs **`157`** instance computed `var`s (**`67.2%` still methods!**).
   - Across `compiler/` (`337` files): **`675`** pure 0-arg `static fun` getters (`106` in `llvm_ir_ty.al`, `61` in `semir/inst.al`, `51` in `ast/arena.al`, `37` in `abi/wire.al`, `33` in `sema/symbols_ty.al`) vs only **`4`** `static var`s (**`99.4%` unused!**).
   - Even worse, **duplicate wrapper anti-patterns** have crept into `std/`: `UITheme.darkPalette { UITheme.dark() }`, `GeometrySnapshot.emptySnapshot { GeometrySnapshot.empty() }`, `ScrollConfig.defaultConfig { ScrollConfig.standard() }`, `WindowStyle.solidOpaque { WindowStyle.opaque() }`, `VectorMetrics.emptyMetrics { VectorMetrics.empty() }` — doubling API surface instead of replacing the 0-arg getter!
2. **Three Root-Cause Compiler Blockers (Live-Proven via Stage-2 Probes):**
   - **Blocker #1 (C11 Seed / `emit-c` Broken on Computed Properties & `static let` — `B1`, `B5`):** While LLVM already supports `static var`, `static let`, instance `var { get set }`, protocol `{ get }` requirements, AND leading-dot shorthand (`.zero`, `.one`) on `static var`/`static let`, **`compiler/emit/c11_expr.al:405` (`emitMember`) has no local/expression type environment (`C11TypeEnv`) and ignores computed getters & `static let`!** It emits `v.manhattan` (C11 compile error: `no member named 'manhattan' in 'Vec2'`) and bare `Vec2__constY` without `()` (silently taking a function pointer!). Adding a minimal scoped `C11TypeEnv` + by-value getter trampolines (`c11_prop.al`) + compile-time constant folding for scalar `static let` (preventing C11 VLAs!) unlocks computed properties across **all `337` `compiler/` files** AND fixes `al test --sanitize=all` on `std/`!
   - **Blocker #2 (`spec { ... }` Contracts Rejected on Computed Properties — `E0002` Parse Error!):** `compiler/ast/parse_computed.al:204-245` fails to parse `pub static var magic: u32 spec { effects no_alloc, no_recursion } { 42 }`! Because `proven mod` code relies on explicit `spec { effects ...; ensures ... }`, authors are forced back to `static fun`!
   - **Blocker #3 (Missing Synthesized `.rawValue` on Typed-Raw-Value Enums — `E0306` Error — `B2`):** `enum Op: u32 { case add = 1 }` fails on `Op.add.rawValue` (`error[E0306]`). Almost **45% of all `1,115` `static fun` getters** across `std/` + `compiler/` are manual opcode/tag/error-code namespaces (`opAddWrap()`, `errTraversal()`, `funDeclaration()`). Lowering typed raw-value enums (`u8`..`u64`, `i8`..`i64`) to `typedef uint32_t E;` + `#define` constants in C11 (avoiding ISO C11 §6.7.2.2 `-Wpedantic` failure on values `>= 0x8000_0000` or `u64` masks!) collapses hundreds of `static fun` boilerplate lines into type-safe, exhaustive-switchable enums!
3. **Four High-Value Idiom & Automated-DX Gaps (Live-Proven):**
   - **Silent Trailing-Closure Runtime Bug (`B4`):** `apply(5) { v in v * 2 }` compiles without error in Stage-2 and **silently fails at runtime (`0/1`)** because `compiler/ast/parse_expr.al:67` calls `AstTypeParser.tryParseTrailingNoop`! Deleting `tryParseTrailingNoop` + adding Swift-style `inControlHeader` brace disambiguation fixes trailing closures cleanly without breaking `if foo(x) { ... }` / `for x in iter() { ... }`.
   - **False-Positive `@export("C")` `W0032` Lint Violation:** `@export("C") pub fun my_c_abi_func(...)` triggers `W0032 [naming_convention]` because `compiler/lint/linter.al:287` only exempts `al_*`/`al1_*`/`op_*`, not `@export("C")`!
   - **High-Noise Boilerplate Across `864` Files:** **`4,877`** `Span<T>(stack: N)` lines (`2,378` `std/` + `2,499` `compiler/`), **`11,366`** `as` cast lines (`5,687` `std/` + `5,679` `compiler/`), and **`1,388`** inline `if ... { return ... }` lines vs only `290` `guard`s!
   - **Missing Automated Guidance & Directory Lint Mask Bug (`B7`):** `al lint` has no `prefer_computed_property` rule (next free power-of-two bit **`2048` / `W0212`**), AND `compiler/driver/al_lint_dir.al:409` currently masks `raw & 255`, silently dropping all bits `>= 256`! Fixing `al_lint_dir.al` + shipping `W0212` + standalone **`al fix --migrate-props <dir>`** brings safe automated migration to both `al` and external repos (`AemiWire`, `GeneralsX`, `Ask`)!

---

## Pass 1 — Empirical Codebase Census, Live Compiler Probes & SOTA Survey

### 1.1 Quantitative Codebase Audit (`864` `.al` Files: `std/` + `compiler/`)

Every count below was extracted directly from `/Users/gc/Developer/al` (`HEAD` post-Wave 15):

| Construct / Boilerplate Metric | `std/` (`527` files) | `compiler/` (`337` files) | Total (`864` files) | Idiomatic Takeaway |
|---|---:|---:|---:|---|
| Pure 0-arg `static fun f() -> T` candidates (non-verb, non-throwing) | **`440`** (of `474`) | **`675`** (of `705`) | **`1,115`** | **98.0% of static properties are still written as `f()`!** |
| Existing `static var x: T { ... }` | `19` | `4` | `23` | Severely under-used (and broken in C11 seed!) |
| Existing `static let x: T = ...` | `811` | `35` | `846` | Works in LLVM, broken in `emit-c` (missing `()`)! |
| Pure 0-arg instance `fun f() -> T` candidates (non-mut, non-throw, non-verb) | **`321`** (of `379`) | **`16`** (of `37`) | **`337`** | **66.2% of instance getters are still written as `f()`!** |
| Existing instance `var x: T { ... }` | `157` | `15` | `172` | Works in LLVM, broken in `emit-c`! |
| `Span<T>(stack: N)` manual stack buffer lines | `2,378` | `2,499` | **`4,877`** | Huge boilerplate for small fixed arrays / literals |
| Explicit `as` cast lines | `5,687` | `5,679` | **`11,366`** | Driven by literal shift/index narrowing & widening |
| Inline `if ... { return ... }` vs `guard` | `578` vs `131` | `810` vs `159` | **`1,388` vs `290`** | `guard ... else` works today, `4.8×` under-used |
| `defer` / `switch` usages | `79` / `151` | `50` / `207` | `129` / `358` | Growing adoption; can be further streamlined |

#### Top Offending 0-Arg Getter Names & Files
- **Top `std/` static 0-arg getters:** `zero` (`12`), `blockByteCount` (`8`), `isDeterministic` (`6`), `empty` (`5`), `none` (`5`), `invalid` (`5`), `standard` (`4`), `isSigned` (`4`), `bitWidth` (`4`), `minValue` (`4`), `maxValue` (`4`), `defaultMode` (`4`), `opRet` (`3`), `keyBytes` (`3`), `publicKeyByteCount` (`3`).
  - Top files: `std/compiler/wasm_emit.al` (`45`), `tpde_x86_64_ext.al` (`35`), `tpde_arm64_ext.al` (`26`), `tpde_jit.al` (`23`), `std/core/numeric.al` (`20`), `egraph_explain.al` (`16`), `std/meta/macro_vm.al` (`16`), `std/formal/kernel_term.al` (`15`).
- **Top `std/` instance 0-arg getters:** `count` (`20`), `isEmpty` (`16`), `isValid` (`15`), `capacity` (`6`), `magnitude` (`6`), `rawFileDescriptor` (`6`), `description` (`4`), `negated` (`4`), `byteSwapped` (`4`), `leadingZeroBitCount` (`4`), `trailingZeroBitCount` (`4`), `nonzeroBitCount` (`4`), `rawHandle` (`4`), `frameInterval` (`4`), `last` (`3`).
  - Top files: `std/core/numeric.al` (`33`), `std/core/floating_point.al` (`10`), `std/ui/window/window.al` (`8`), `std/text/markup/document.al` (`7`), `std/collections/array.al` (`6`), `std/graphics/font/font_scratch.al` (`6`), `std/graphics/render/{protocols,render}.al` (`6` each).
- **Top `compiler/` static 0-arg getters:** `compiler/emit/llvm_ir_ty.al` (`106`), `compiler/semir/inst.al` (`61`), `compiler/ast/arena.al` (`51`), `compiler/abi/wire.al` (`37`), `compiler/sema/symbols_ty.al` (`33`), `compiler/semir/emit_llvm_op.al` (`30`), `compiler/semir/types.al` (`23`), `compiler/semir/check_effects.al` (`19`).

#### Live Feature-Matrix Probe Results (Against Stage-2 `~/.local/bin/al`)

| Language Feature Tested Live | LLVM Backend (`al test`) | C11 Backend (`al emit-c` + `clang -std=c11`) | Exact Diagnosis |
|---|---|---|---|
| `pub static var zero: Vec2 { Vec2(x: 0, y: 0) }` | **PASS** | **FAIL** (emits `Vec2__zero` without `()`) | `c11_expr.al:405` `emitMember` ignores computed getters |
| `pub static let constY: u32 = 2` | **PASS** | **FAIL** (emits `Vec2__constY` without `()`) | `c11_expr.al:405` treats `static let` as bare identifier instead of constant / `()` call |
| `pub var manhattan: i64 { self.x + self.y }` + chained `r.origin.isZero` | **PASS** | **FAIL** (`error: no member named 'manhattan'`) | `c11_expr.al:405` has no `C11TypeEnv` & emits `v.manhattan` instead of `Vec2__manhattan(&v)` |
| Leading-dot `.zero` / `.one` on `static var` & `static let` | **PASS** | **FAIL** (not lowered in C11) | Already works in LLVM (`LlvmComputedOps.pushExpectedOwner`)! |
| `protocol Sized { var count: usize { get } }` | **PASS** | **FAIL** | Already works in LLVM! |
| `pub static var magic: u32 spec { effects no_alloc } { 42 }` | **FAIL (`E0002` parse error)** | **FAIL (`E0002`)** | `parse_computed.al:204-245` does not parse optional `spec { ... }` |
| `enum Op: u32 { case add = 1 }` -> `Op.add.rawValue` | **FAIL (`E0306` unknown member)** | **FAIL (`E0306`)** | Raw-value enums do not synthesize `.rawValue` or `fromRaw` |
| Trailing closure `apply(5) { v in v * 2 }` | **SILENT WRONG RESULT (`0/1` FAIL!)** | — | Live bug in `parse_expr.al:67` (`tryParseTrailingNoop` discards closure body!) |
| `guard x > 0 else { return 0 }` | **PASS** | **PASS** | Works end-to-end; just under-adopted |
| Implicit `self` (`pub var doubled: i64 { n * 2 }`) | **FAIL (`E0301` unbound)** | **FAIL** | Explicit `self.` is currently required everywhere |
| `@export("C") pub fun my_c_abi_func(...)` under `al lint` | **FAIL (`W0032 naming_convention`)** | — | `linter.al:287` only exempts `al_*`/`al1_*`/`op_*`, NOT `@export("C")` |

---

### 1.2 SOTA Language Ergonomics & Property-Design Survey

| Language | Property, Idiom & Automated-DX Mechanisms | Strengths to Adopt in `al` | Anti-Patterns / Traps to Reject |
|---|---|---|---|
| **Swift 6** | First-class computed `var` (`get`/`set`), `static var` + leading-dot shorthand (`.zero`, `.red`, `.automatic`), `RawRepresentable` raw-value enums (`enum Op: u32`), protocol synthesis (`: Equatable, Hashable, CaseIterable`), `guard`/`defer`, `switch` expressions, Swift API Design Guidelines (`O(1)` property rule!). | **Adopt directly:** `static var` + leading-dot `.empty`/`.zero`/`.strict`, `enum E: u32` `.rawValue` synthesis, protocol `var prop: T { get }`, `: Equatable, Hashable, CustomStringConvertible` synthesis (aligned with `W0128`!), Swift `O(1)` property guideline, `@export("C")` lint exemption. | **Reject:** Unbounded hidden allocations inside computed getters, implicit `self` in `unsafe`/large methods (hurts auditability), slow type-checker backtracking from unconstrained operator overloading. |
| **Kotlin** | Uniform property access (`val isEmpty get() = size == 0`), expression-body single-line `fun`/`val`, `when` expressions, auto-`equals`/`hashCode`/`toString`. | **Adopt:** Concise single-expression computed properties (`pub var isEmpty: bool { self.count == 0 }`), automated POD `Equatable`/`Hashable`/`CustomStringConvertible` protocol synthesis. | **Reject:** `by lazy` / delegated properties with hidden synchronization or heap closures; ambiguous scope-function chains (`also`/`apply`/`let`/`run`) that obscure ownership/borrowing! |
| **Zig** | Zero-cost `comptime`, anonymous `.{ .x = 0, .y = 0 }` struct literals, explicit allocator passing, `.tag` enum literals, deterministic lossless widening vs explicit `@intCast` narrowing. | **Adopt:** **Type-level deterministic lossless integer widening** (`u8 -> u16 -> u32 -> u64`, `i8 -> i16 -> i32 -> i64`, `u8 -> i16`, `u16 -> i32`, `u32 -> i64` — zero solver coupling!), stack array literals (`Span<T> = [...]`) with lifetime safety. | **Reject:** Untyped duck-typed `comptime` templates that degrade incremental compile times and produce unreadable error cascades. |
| **Rust** | Exhaustive `match` expressions, `?` propagation, Clippy lints with `cargo clippy --fix` automated codemods. | **Adopt:** Automated **`al lint` (`W0212`) + `al fix --migrate-props <dir>`** codemod usable on both `al` and external repos! | **Reject:** Verbose `Type::default()` / `v.is_empty()` / `v.len()` parentheses clutter everywhere (Rust lacks computed properties entirely!). |
| **Gleam / Roc / Koka** | Zero-ceremony algebraic data types, lightweight effect annotations, fast single-pass type inference, zero hidden control flow. | **Adopt:** Bidirectional literal typing (`1 << shift` inheriting `u64` cleanly in BOTH LLVM and C11!), default `effects no_alloc, no_recursion` on `proven mod` computed properties! | **Reject:** GC-assumed closures or curried partial application that allocate implicitly. |

---

## Pass 2 — Ruthless Challenge of Ergonomic Traps & Hidden Costs

Every ergonomic proposal is stress-tested against `al`'s four hard invariants (**`-std=c11 -Wpedantic -Werror` C11-seed bootstrap**, **formal verification clarity**, **zero-cost performance**, and **cross-repo stability**):

### Trap 1: *C11 Bootstrap Storage, VLA Safety, `.almeta` `CH-10`, and `Secret<T>` Isolation (`B5`)*
- **Attack:** Lowering scalar `static let bufSize: usize = 64` purely as a C11 function `MyMod__bufSize()` turns `Span<u8>(stack: MyMod.bufSize)` into a **C11 VLA** (`uint8_t _buf[MyMod__bufSize()]`, rejected by `-Wvla` and static stack-budget checks)! Furthermore, folding `static let` across module boundaries without hashing its value into `.almeta` (`CH-10`) causes stale incremental caches, and allowing `static var` to return `Secret<T>` or read mutable TLS violates `CT-6` determinism!
- **Resolution (Clean Split Between Compile-Time `static let` and Computed `static var`):**
  1. **Scalar literal `static let x: T = constExpr`** (`u8`..`u64`, `i8`..`i64`, `usize`, `isize`, `bool`, `f32`, `f64`, `Str`): MUST remain **compile-time constant-folded** in `ConstCheck`, `SemaTable`, and C11 (`#define Owner__x ((uint32_t)64u)` or inline constant literal) — **zero C11 VLAs**, legal in `Span<T>(stack: MyMod.bufSize)`, `switch` `case` labels, and `#assert(...)`!
  2. **Computed / struct-constructing `static var x: T { expr }`** (`Vec2.zero`, `UITheme.dark`, `CivilDate.unixEpoch`): lowers to a zero-global `AL_FN T Owner__x(void)` (zero mutable global state, zero static init-order fiasco, inlined at `-O1`+!).
  3. **`CH-10` `.almeta` Early Cutoff (`compiler/pkg/almeta.al`):** Every cross-module-folded `static let` value and `static var` body hash MUST feed into `.almeta` Section 2 (`staticLetValHash`), so editing a constant reliably invalidates all dependent modules.
  4. **`CT-6` / `Secret<T>` Safety:** Explicitly forbid `static var` and `static let` from holding or returning `Secret<T>` or reading mutable TLS inside `proven mod`!

### Trap 2: *When is a Computed Property WRONG vs a Method? (The Swift / Systems Purity Boundary — `B9`)*
- **Strict `al` Property Contract (Enforced Statically by `al verify` & `al lint`):**
  A 0-arg member **SHOULD** be a computed property (`var` / `static var`) **IF AND ONLY IF ALL FIVE** hold:
  1. **No side effects / non-mutating / non-consuming** (`borrowing self` or `static`, never `mutating` or `consuming`).
  2. **Non-throwing & total** (no `throws(...)`, no I/O, no syscall — or pure `Optional` lookup like `.first` / `.last`).
  3. **Zero heap allocation (`effects no_alloc, no_recursion`)** — guaranteed statically by `al`'s effect checker!
  4. **`O(1)` time complexity:** Zero loops **OR constant-bounded loops (`<= 64` iterations)** (`B9` — e.g. `var isAllZero: bool` over a fixed 16-byte key or `for i in 0..4` over a `Mat4`!). Unbounded `O(N)` loops (`computeSha256()`, `sort()`, `parse()`, `validateAll()`, `toString()` allocating a buffer) MUST stay methods!
  5. **Noun or boolean-predicate naming** (`count`, `capacity`, `isEmpty`, `isValid`, `isZero`, `bytes`, `zero`, `empty`, `default`, `strict`, `maxValue` — NEVER an action verb like `pop()`, `flush()`, `reset()`, `next()`, `close()`, `read()`!).

### Trap 3: *Implicit `self` vs Explicit `self.`*
- **Verdict:** **Keep explicit `self.` as the canonical `al` rule** (matching Rust/Zig/Python clarity, avoiding field-vs-local shadowing bugs, and keeping `&self.buf` ownership and `spec { requires self.len <= self.cap }` contracts 100% unambiguous!).

### Trap 4: *Downstream Repo Breakage (`AemiWire`, `GeneralsX`, `Ask`) & Cross-Study Naming Alignment with BSOTA-11 (`B6`)*
- **Attack:** Deleting `std/` `()` getters in-place breaks external workspaces (`AemiWire`, `GeneralsX`, `Ask`), AND `std/core/numeric.al`'s `leadingZeroBitCount()` / `trailingZeroBitCount()` / `nonzeroBitCount()` / `byteSwapped()` collide with **BSOTA-11 (`bsota_intrinsics_dx.md`)**, which defines zero-import hardware primitive properties `x.leadingZeros`, `x.trailingZeros`, `x.popcount`, `x.byteSwapped`, `x.bitReversed` (and caught `numeric.al`'s branching binary searches as timing side-channels!).
- **Resolution:**
  1. **Unified Numeric Naming Across BSOTA-11 & BSOTA-12:** Standardize primitive hardware properties on BSOTA-11's canonical names: **`x.leadingZeros`, `x.trailingZeros`, `x.popcount`, `x.byteSwapped`, `x.bitReversed`**, and float properties **`f.abs`, `f.bitPattern`, `f.isFinite`, `f.isNaN`**. In `std/core/numeric.al`, delegate `FixedWidthInteger` computed properties directly to these hardware intrinsics (eliminating all branching software loops immediately!).
  2. **Zero-Pain External Upgrade Path:** Ship **`al fix --migrate-props <dir>`** as a standalone CLI subcommand (usable on `AemiWire`, `GeneralsX`, `Ask`) **BEFORE** Wave M1 deletes any `std/` `()` getter, and optionally retain a 1-release `@deprecated(renamed: "...")` bridge on hot `std/core` & `std/collections` getters!

### Trap 5: *Governance Alignment with `W0128` (`B3`)*
- **Resolution:** `al` already synthesizes `: Equatable` and `: Hashable` via `compiler/emit/value_derive_synth.al`, and `W0128` (`diag_codes.al:90,103`, `lint_checks.al:246`, `style_linter.al:296`) explicitly **bans `@derive(Equatable|Hashable|CaseIterable|RawRepresentable|OptionSet)`** in favor of protocol conformance syntax (`: Equatable, Hashable, CustomStringConvertible`) while reserving `@derive` strictly for `Codable`/`Observable`. All synthesis in `DX-P2-2` uses protocol conformance syntax (`: CustomStringConvertible` + C11 parity for `: Equatable, Hashable, CustomStringConvertible`) — **zero `@derive` contradiction!**

---

## Pass 3 — Exact Compiler, Linter & `std/` Engineering Design

### 3.1 Compiler Upgrades (Exact Files & Changes — `<= 500L`/file, `CC <= 12`, `-std=c11 -Wpedantic -Werror` Safe)

#### 1. C11 Emitter Full Support for Computed Properties & `static let` (`DX-P0-1` — Closes `B1` & `B5`)
- **Root Cause (`compiler/emit/c11_expr.al:405-429`):** `C11ExprEmit` lacks a local/parameter type table (`lvars`) and cannot distinguish stored fields (`Span.count`) from computed properties (`Array.count`), nor can ISO C11 take the address of a braced rvalue struct (`&(Vec2){ Vec2__zero() }` is **illegal ISO C11**!).
- **Exact Design (new `<= 280L` module `compiler/emit/c11_prop.al`, keeping `c11_expr.al <= 500L`!):**
  1. **Minimal Scoped `C11TypeEnv` (`<= 120L` inside `c11_prop.al`):**
     - Tracks `(nameHash -> ownerTypeHash)` for function parameters (including `self`), `let`/`var` local declarations (pushing/popping block scopes), and recursive expression type lookup (`ident` -> `C11TypeEnv`, `member` -> field type in `SemaTable`, `call` -> return type in `SemaTable`).
     - Resolves every member access strictly by **`(receiverOwnerType, memberName)`** — guaranteeing `s.count` on `Span<u8>` ALWAYS emits `s.count` while `a.count` on `Array` ALWAYS emits `Array__count(...)` (zero field-vs-property collision!).
  2. **Compile-Time Constant `static let` vs Function `static var` (`B5`):**
     - Scalar literal `static let`: emit `#define Owner__name ((uint32_t)...)` in `C11AstEmit` (so `Span<u8>(stack: MyMod.bufSize)` stays a constant array size, never a C11 VLA!).
     - Computed / struct `static var`: emit `AL_FN T Owner__name(void)` and lower reads `Owner.name` (and leading-dot `.name`) to `Owner__name()`.
  3. **100% Legal ISO C11 Instance Getters & Chained Rvalue Calls (`B1`):**
     - Non-mutating computed getters (`var prop: T { ... }`) emit in C11 taking `self` **by value** (`AL_FN bool Vec2__isZero(Vec2 self)`) OR emit a 1-line by-value trampoline `AL_FN bool Vec2__isZero_v(Vec2 _v) { return Vec2__isZero(&_v); }` for rvalue receivers — **100% valid `-std=c11 -Wpedantic -Werror`**, zero illegal `&(Vec2){ Vec2__zero() }` compound literals, and handles arbitrary chains `r.origin.normalized.isZero` (`Vec2__isZero_v(Vec2__normalized_v(r.origin))`) cleanly!
     - Mutating setters (`v.prop = rhs`): look up 2-param `symbolIsComputedSetter` and emit `T__prop_set(&(v), rhs)` (mangled distinct from getter so getter & setter never collide in C11).
  4. **Verification:** `al emit-c` + `clang -std=c11 -Wpedantic -Wall -Wextra -Werror -Wvla` + `gcc-16 -std=c11 -Wpedantic -Werror` passes on `static var`, scalar `static let` (inside `Span<u8>(stack: MyMod.bufSize)`!), instance `var { get set }`, `Span.count` vs `Array.count` coexistence, and chained rvalue `Vec2.zero.isZero`!

#### 2. `spec { ... }` Contract Clauses on Computed Properties (`DX-P0-2`)
- **Exact Fix (`compiler/ast/parse_computed.al:204-245`):**
  - In `AstComputedParser.parseInstance` and `AstComputedParser.parseStatic`, parse an optional `spec { ... }` clause via `AstSpecParser` right after `parseType(...)` (and on `get`/`set` accessors inside `{ get spec { ... } { ... } }`) and store its extra offset in `extra[metadataOffset + 3]`.
  - Zero downstream verifier rewrites needed because `parse_computed.al` lowers getters to `funDeclaration`.

#### 3. Synthesized `.rawValue` & `fromRaw` on Typed Raw-Value Enums — ISO C11 `-Wpedantic` Safe (`DX-P0-3` — Closes `B2`)
- **Forensic Fix (`B2`):** `compiler/emit/c11_ast.al:140-169` emits `typedef enum { ... } E;`, which **fails under `-std=c11 -Wpedantic -Werror` for ANY value `>= 0x8000_0000`** (e.g., `Wire.calleeTag = 0x8000_0000`) or `u64` masks (`ISO C11 §6.7.2.2` caps enum constants at signed 32-bit `int`)!
- **Exact Design (`parse_mod_fn.al`, `symbols_ty.al`, `llvm_computed.al`, `c11_ast.al`, `c11_prop.al`):**
  - Record underlying raw type (`u8`/`u16`/`u32`/`u64`/`i8`/`i16`/`i32`/`i64`) on `enumDeclaration` in `SemaTable`.
  - **C11 Lowering for Typed Raw-Value Enums:** NEVER use C `enum { ... }`; emit:
    ```c
    typedef uint32_t WireTag;
    #define WireTag__calleeTag ((uint32_t)0x80000000u)
    ```
    (and `uint64_t` / `ULL` for `u64`, `int64_t` / `LL` for `i64`!). Untyped enums whose tags fit in `0..INT_MAX` continue emitting C `enum`.
  - **Synthesized Members (LLVM + C11):**
    1. `pub var rawValue: RawTy` -> zero-cost identity cast `(RawTy)(expr)` (`0` runtime instructions!).
    2. `pub static fun fromRaw(_ raw: RawTy) -> Option<Self>` -> generated `static inline` switch/range validator (`O(1)` range check when contiguous!).
    3. `pub static var allCases` when conforming to `: CaseIterable`.

#### 4. Trailing-Closure Fix (`inControlHeader`), `@export("C")` Exemption, & Lifetime-Safe Stack `Span` Literals (`DX-P0-4`, `DX-P1-1` — Closes `B4` & `B8`)
- **Fix Trailing Closures (`B4`, `compiler/ast/parse_expr.al:67` + `parse_stmt.al`):**
  - **Delete `AstTypeParser.tryParseTrailingNoop`** completely (eliminating silent runtime miscompilation of `apply(5) { v in v * 2 }`!).
  - Add an explicit **`inControlHeader` / `suppressTrailingClosure` bit** in parser state `st` (set while parsing condition/header expressions of `if`, `for`, `switch`, `guard`, and cleared inside nested `(...)` / `[...]`), matching Swift's trailing-closure grammar so `if isValid(x) { ... }`, `for x in iter() { ... }`, `switch kind(x) { ... }`, and `guard check(x) else { ... }` NEVER misparse statement blocks as trailing closures!
- **Fix `@export("C")` `W0032` Exemption (`compiler/lint/linter.al:287`, `compiler/lint/lint_checks.al:37`):**
  - Automatically exempt any `fun` preceded by `@export("C")`, `extern "C"`, or `native fun` from `W0032` (`lowerCamelCase`).
- **Lifetime-Safe C11-Seed Stack Array Literals (`DX-P1-1` — Closes `B8`!):**
  - **Constant-element immutable `let a: Span<T> = [c0, c1, ...]`:** Emit `static const T _al_lit_N[] = { c0, c1, ... };` (static storage duration — **zero stack cost, zero ISO C11 §6.5.2.5 block-lifetime UAF**, safe to return or assign across blocks!).
  - **Mutable or runtime-element `var a: Span<T> = [e0, e1, ...]`:** Emit C11 compound literal ONLY on same-scope initialization, enforced by `compiler/verify/ownership_stack.al` (rejecting inner-block reassignment `if cond { a = [1, 2, 3] }` or return-escape cleanly with `E0312: stack literal escapes scope`!).
- **Bidirectional Shift-Literal Typing (`DX-P1-1`):** Type bare integer literals inside bitwise shifts (`1 << (i as u64)`) from context in BOTH LLVM and C11 (also preventing `BSOTA-8` UB-1!).

#### 5. Automated Linter Rule `W0212` (`prefer_computed_property`) + `al_lint_dir.al` Mask Fix + Standalone `al fix --migrate-props <dir>` (`DX-P1-2` — Closes `B6` & `B7`)
- **Correct Power-of-Two Bitmask (`B7`):**
  - Assign **`2048` (`W0212`)** in `compiler/lint/diag_codes.al` (the next free power-of-two bit after `1024 = W0211`!).
  - **Fix Pre-Existing Directory Lint Mask Bug (`compiler/driver/al_lint_dir.al:101,409,414,432`):** Widen `raw & (255 ^ fileSup)` to **`raw & (4095 ^ fileSup)`** so bits `>= 256` (`W0206`, `W0207`, `W0211`, `W0212`) are no longer silently stripped when linting directories!
- **Zero-False-Positive Rules for `W0212` (`B7`):**
  - Trigger ONLY when a 0-arg `fun` / `static fun` inside a `struct`/`enum`:
    1. Is non-`mutating`, non-`consuming`, non-`throws`, non-`@export("C")`,
    2. Does **NOT** fulfill a protocol `fun` requirement (`B7` — never tells users to break protocol conformance!),
    3. Has a **leaf `O(1)` body** (literal, field access, arithmetic/bitwise ops, struct constructor, or callees proven `O(1)` in `SemEffectCheck` — never triggers on hidden `O(N)` helper calls like `self.sumChunks()`!), AND
    4. Has a noun or boolean-predicate name (`is*`, `has*`, `can*`, `count`, `capacity`, `size`, `length`, `width`, `height`, `zero`, `empty`, `none`, `default`, `strict`, `max*`, `min*`, `*Bytes`, `*Count`, `*Mask`, `*Value`, `*Handle`, `*Descriptor`).
  - **Rollout Gate (`B7`):** Ship `W0212` as **opt-in / warning-only** until Waves M1–M4 complete so `scripts/gate.sh` (`0` violations) never breaks mid-migration.
  - **Standalone CLI Codemod (`B6`):** Ship **`al fix --migrate-props <dir>`** as a first-class CLI subcommand powered by `SemaTable` so external repos (`AemiWire`, `GeneralsX`, `Ask`) can migrate all call sites in one command!

---

### 3.2 Prioritized `std/` & `compiler/` Migration Inventory

| Priority Wave | Target Files | Exact Refactoring | Estimated Cleanup |
|---|---|---|---|
| **Wave M1 (`std/` Duplicate Wrappers + Core Numeric/Collections — Aligned with BSOTA-11!)** | `std/core/numeric.al` (`53`), `std/core/floating_point.al` (`10`), `std/collections/array.al` (`6`), `std/collections/ring.al`, `std/ui/core/theme.al`, `std/ui/motion/{transition_identity,scroll_metrics}.al`, `std/graphics/render/{window_style,glass_style}.al`, `std/graphics/vector/vector_types.al`, `std/text/markup/document.al` | Convert `count()`, `isEmpty()`, `isValid()`, `capacity()`, `magnitude()`, `negated()`, `bitWidth()`, `isSigned()`, `minValue()`, `maxValue()`, `zero()`, `empty()` to computed properties; unify bit-op properties with **BSOTA-11** (`leadingZeros`, `trailingZeros`, `popcount`, `byteSwapped`, `bitReversed` delegating directly to hardware intrinsics!); **delete duplicate wrapper synonyms** (`darkPalette` -> `dark`, `emptySnapshot` -> `empty`, `solidOpaque` -> `opaque`, `defaultConfig` -> `standard`). | **~120 getters** simplified; duplicate API surface & branching loops eliminated |
| **Wave M2 (`std/crypto/`, `std/io/`, `std/net/`, `std/time/`, `std/ui/`)** | `std/crypto/*.al` (`blockByteCount`, `keyBytes`, `publicKeyByteCount`, `isDeterministic`), `std/io/file.al` (`defaultMode`, `rawFileDescriptor`), `std/ui/window/window.al` (`8`), `std/graphics/font/font_scratch.al` (`6`) | Convert crypto algorithm constants to `static let`/`static var`, FD/handle/window getters to instance `var`, leverage leading-dot `.zero`/`.empty`/`.standard`. | **~220 getters** simplified |
| **Wave M3 (`std/compiler/` + `std/formal/` + `std/meta/` Opcodes -> Raw-Value Enums)** | `std/compiler/{wasm_emit,tpde_x86_64_ext,tpde_arm64_ext,tpde_jit,egraph_explain}.al` (`145` getters!), `std/meta/macro_vm.al` (`16`), `std/formal/kernel_term.al` (`15`) | Replace `opAddWrap()`, `flagSigned()`, `decisionInline()` static-fun tables with typed raw-value enums (`enum Arm64MirOp: u32`) + `.rawValue` + `static let`/`static var` constants! | **~180 getters** -> type-safe enums! |
| **Wave M4 (`compiler/` Self-Host Modernization — Post-`DX-P0-1` & `DX-P0-3`!)** | `compiler/emit/llvm_ir_ty.al` (`106`), `compiler/semir/inst.al` (`61`), `compiler/ast/arena.al` (`51`), `compiler/abi/wire.al` (`37`), `compiler/sema/symbols_ty.al` (`33`), `compiler/semir/emit_llvm_op.al` (`30`), `compiler/semir/types.al` (`23`), `compiler/pkg/cas_validate.al` (`14`), `compiler/tcb/al_cert.al` (`5`) | Migrate `AstKind.funDeclaration()` -> `AstKind.funDeclaration`, `LlvmOp.bitXor()` -> `LlvmOp.bitXor`, `Wire.calleeTag()` -> `Wire.calleeTag` (C11 `typedef uint32_t` + `#define`, `-Wpedantic` clean!), `AlCertKernel.ruleRup`. Verify 100% C11 seed + 3-compiler DDC bit-identity! | **~675 getters** simplified; `-3,500+` `()` noise tokens across `compiler/`! |

---

## Pass 4 — Beyond-SOTA `al` Idiomatic DX Blueprint & Roadmap

### 4.1 Round-1 Adversarial Challenge Closure Matrix (`9/9` Closed)

| ID | Severity | Blind Spot Raised by `thread-20` | Closed In Rev 2 |
|---|---|---|---|
| **B1** | CRITICAL | `C11ExprEmit` lacks `lvars`/expr types (field-vs-prop collision) & `&(Vec2){ Vec2__zero() }` is illegal ISO C11 | §3.1.1 (`DX-P0-1`): scoped `C11TypeEnv` resolving by `(receiverOwnerType, memberName)` + by-value C11 getter/trampoline `Vec2__isZero_v` |
| **B2** | CRITICAL | C11 `typedef enum` breaks `-std=c11 -Wpedantic -Werror` on `>= 0x8000_0000` / `u64` masks | §3.1.3 (`DX-P0-3`): typed raw-value enums emit `typedef uint32_t/uint64_t E;` + `#define` constants in C11 |
| **B3** | CRITICAL | `@derive(Equatable, Hashable)` contradicts `W0128` governance | §2 Trap 5, §4.2 (`DX-P2-2`): uses protocol conformance synthesis (`: Equatable, Hashable, CustomStringConvertible`) + C11 parity; `@derive` reserved for `Codable`/`Observable` |
| **B4** | HIGH | `parse_expr.al:67` `tryParseTrailingNoop` root cause & `if foo(x) { ... }` brace ambiguity | §3.1.4 (`DX-P0-4`): delete `tryParseTrailingNoop` + add Swift-style `inControlHeader` parser flag |
| **B5** | HIGH | `static let` VLAs in `Span(stack: ...)`, `.almeta` `CH-10` invalidation, `Secret<T>`/TLS ban | §2 Trap 1, §3.1.1 (`DX-P0-1`): compile-time constant folding (`#define`) for scalar `static let` (no VLAs!), `.almeta` value/body hash, `CT-6` `Secret<T>`/TLS ban |
| **B6** | HIGH | External repo breakage (`AemiWire`, `GeneralsX`) & BSOTA-11 `numeric.al` naming collision | §2 Trap 4, §3.1.5, Wave M1 (`DX-P1-2`/`DX-P1-3`): unified BSOTA-11 names (`leadingZeros`/`trailingZeros`/`popcount`/`byteSwapped`) + standalone `al fix --migrate-props <dir>` + optional `@deprecated(renamed:)` |
| **B7** | MEDIUM | `W0035` collides with power-of-two bitmask, `al_lint_dir.al:409` masks `raw & 255`, FP guards | §3.1.5 (`DX-P1-2`): bit `2048` (`W0212`), widen `al_lint_dir.al` mask `255 -> 4095`, leaf-`O(1)` & protocol-requirement exemptions, opt-in until Waves M1–M4 land |
| **B8** | MEDIUM | C11 §6.5.2.5 compound-literal block-lifetime UAF on `if cond { a = [1, 2, 3] }` | §3.1.4 (`DX-P1-1`): `static const` for constant `let Span = [...]` + `ownership_stack.al` block-escape check (`E0312`) for mutable compound literals |
| **B9** | MEDIUM | `DX-P2-1` loop-free check rejects `0..16` fixed loops; `DX-P2-3` solver-coupled widening | §2 Trap 2, §4.2 (`DX-P2-1`/`DX-P2-3`): permit constant-bounded `<= 64`-iter loops in `O(1)` properties; restrict `DX-P2-3` to deterministic type-level lossless promotions + bidirectional literal typing |

---

### 4.2 What Makes `al`'s Property & Ergonomics Model Beyond-SOTA (vs Swift, Rust, Zig, Kotlin)?

No existing systems language combines all **five** of these properties simultaneously:
1. **Proof-Checked `O(1)` Pure Computed Properties (`proven mod` Default Purity):**
   - In `al` `proven mod`, computed properties (`var` / `static var`) are statically verified `effects no_alloc, no_recursion` and `O(1)` (loop-free or constant-bounded `<= 64`-iter loops unless explicitly annotated `spec { complexity O(n) }`) by default — eliminating `spec` boilerplate while guaranteeing reading `.prop` NEVER secretly allocates, recurses, or traps!
2. **Zero-Global, `-Wpedantic` C11-Seed-Safe `static let`, `static var` & Leading-Dot Shorthand (`.zero`, `.empty`, `.strict`):**
   - Scalar `static let` folds at compile time (zero C11 VLAs, `.almeta`-hashed), `static var` lowers to zero-global inline functions with by-value C11 rvalue trampolines, and both work identically across LLVM, C11, TPDE, and Wasm32!
3. **Type-Safe Raw-Value Enums with Zero-Cost `.rawValue` + C11 `-Wpedantic` Fidelity:**
   - Collapses `~500+` hand-rolled `u32`/`u64` opcode/tag/error-code `static fun` tables across `compiler/` and `std/` into nominal enums with `0`-instruction `.rawValue`, `O(1)` `fromRaw`, exhaustive `switch`, and C11 `typedef uint32_t/uint64_t` + `#define` lowering!
4. **Protocol Conformance Synthesis (`W0128`-Compliant) + Automated Refactoring (`W0212` + `al fix --migrate-props <dir>`):**
   - `: Equatable, Hashable, CustomStringConvertible` synthesizes branchless POD equality (`emitBranchlessPodEq`), hashing, and formatting across both LLVM and C11 (zero `@derive` conflict with `W0128`!).
   - `W0212` (`prefer_computed_property`, bit `2048`) + `al fix --migrate-props <dir>` automates safe property migration across `al` AND external workspaces (`AemiWire`, `GeneralsX`, `Ask`), while `@export("C")` is exempted from `W0032`!
5. **Lifetime-Safe Stack Spans, Real Trailing Closures, & Deterministic Lossless Numeric Widening:**
   - `static const` / `ownership_stack.al`-verified stack array literals (`Span<T> = [...]`), `inControlHeader`-disambiguated trailing closures, and deterministic type-level lossless widening (`u8->u16->u32->u64`, `i8->i16->i32->i64`, `u8->i16`, `u16->i32`, `u32->i64`) deliver Swift-grade clarity with zero solver unpredictability and zero C11 UAF!

---

### 4.3 Prioritized P0 / P1 / P2 Implementation Roadmap

#### **P0 — Unblock Computed Properties Everywhere & Fix Live Bugs (Immediate)**

| ID | Deliverable | Exact Target Files | Verification / Acceptance Target |
|---|---|---|---|
| **`DX-P0-1`** | **Full C11 Emitter Support (`C11TypeEnv`, By-Value Rvalue Trampolines, Constant-Folded Scalar `static let`, `.almeta` Hash, `CT-6` `Secret` Ban)** | `compiler/emit/c11_prop.al` (new `<= 280L`), `compiler/emit/c11_expr.al`, `compiler/emit/c11_stmt.al`, `compiler/emit/c11_ast.al`, `compiler/pkg/almeta.al` | `al emit-c` + `clang`/`gcc-16 -std=c11 -Wpedantic -Wall -Wextra -Werror -Wvla` passes on `static var`, scalar `static let` inside `Span(stack: ...)`, instance `var { get set }`, `Span.count` vs `Array.count` coexistence, and chained rvalue `Vec2.zero.isZero` (`1/1` `--sanitize=all`)! |
| **`DX-P0-2`** | **Parse & Verify Optional `spec { ... }` on Computed Properties + Default `no_alloc, no_recursion` Purity in `proven mod`** | `compiler/ast/parse_computed.al`, `compiler/semir/check_effects.al`, `compiler/verify/spec_verify_env.al` | `pub static var magic: u32 spec { effects no_alloc; ensures result == 42 } { 42 }` parses, type-checks, RUP-verifies, and runs in both LLVM & C11! |
| **`DX-P0-3`** | **Synthesize `.rawValue` & `fromRaw` on Typed Raw-Value Enums (C11 `typedef uint32_t/uint64_t` + `#define`, `-Wpedantic` Safe!)** | `compiler/ast/parse_mod_fn.al`, `compiler/sema/symbols_ty.al`, `compiler/emit/llvm_computed.al`, `compiler/emit/c11_ast.al`, `compiler/emit/c11_prop.al` | `enum WireTag: u32 { case calleeTag = 0x8000_0000 }` & `enum Mask: u64` compile `.rawValue` & `fromRaw` with `0` warnings under `clang`/`gcc-16 -std=c11 -Wpedantic -Werror` and `0` runtime overhead! |
| **`DX-P0-4`** | **Delete `tryParseTrailingNoop` + Add `inControlHeader` Trailing-Closure Disambiguation & `@export("C")` `W0032` Exemption** | `compiler/ast/parse_expr.al`, `compiler/ast/parse_stmt.al`, `compiler/emit/llvm_expr_emit.al`, `compiler/lint/linter.al`, `compiler/lint/lint_checks.al` | `apply(5) { v in v * 2 } == 10` passes `1/1`; `if isValid(x) { ... }` / `for x in f() { ... }` / `switch kind(x) { ... }` stay `100%` green; `@export("C") pub fun my_c_abi_func(...)` passes `al lint` with `0` violations! |

#### **P1 — Automated Linting, `std/` & `compiler/` Migration, & Lifetime-Safe Stack Spans**

| ID | Deliverable | Exact Target Files | Verification / Acceptance Target |
|---|---|---|---|
| **`DX-P1-1`** | **Lifetime-Safe C11 Stack Array Literals (`static const` for `let`, `ownership_stack.al` `E0312` for `var`) & Bidirectional Shift-Literal Typing** | `compiler/emit/c11_expr.al`, `compiler/emit/c11_expr_ops.al`, `compiler/verify/ownership_stack.al`, `compiler/sema/symbols_lit.al` | `let a: Span<u32> = [1, 2, 3]` emits `static const` (zero UAF across blocks/returns); inner-block mutable `if c { v = [1, 2] }` rejected with `E0312`; `1 << (i as u64)` infers `u64` in LLVM & C11! |
| **`DX-P1-2`** | **Lint Rule `W0212` (bit `2048`, `prefer_computed_property`) + Fix `al_lint_dir.al` `255 -> 4095` Mask Bug + Standalone `al fix --migrate-props <dir>`** | `compiler/lint/lint_checks.al`, `compiler/lint/diag_codes.al`, `compiler/driver/al_lint_dir.al`, `compiler/lint/formatter.al` | `al_lint_dir.al` preserves all bits `0..4095`; `W0212` has `0` false positives on protocol `fun`s & non-leaf helpers (opt-in until Waves M1–M4); `al fix --migrate-props <dir>` works on external workspaces (`AemiWire`, `GeneralsX`)! |
| **`DX-P1-3`** | **`std/` Property Migration (Waves M1–M3, Unified with BSOTA-11 Hardware Intrinsics in `std/core/numeric.al`)** | `std/core/numeric.al`, `std/collections/*.al`, `std/ui/**/*.al`, `std/compiler/tpde_*.al`, `std/compiler/wasm_emit.al` | Eliminates **`> 500`** 0-arg getters, ALL duplicate synonym wrappers, and branching software bit-ops in `numeric.al` (using BSOTA-11 `leadingZeros`/`trailingZeros`/`popcount`/`byteSwapped`); `100%` `al_tests` + `al doc --verify` GREEN! |
| **`DX-P1-4`** | **`compiler/` Property & Raw-Value Enum Migration (Wave M4)** | `compiler/emit/llvm_ir_ty.al`, `compiler/semir/inst.al`, `compiler/ast/arena.al`, `compiler/abi/wire.al`, `compiler/sema/symbols_ty.al`, `compiler/tcb/al_cert.al` | Migrates **`> 500`** 0-arg `static fun` getters to `static let`/`static var`/raw-value enums; Stage-0 C11 seed (`-Wpedantic -Werror`) + 3-compiler DDC bit-identical! |

#### **P2 — Beyond-SOTA Zero-Ceremony Automated DX**

| ID | Deliverable | Exact Target Files | Verification / Acceptance Target |
|---|---|---|---|
| **`DX-P2-1`** | **Proof-Checked `O(1)` Property Complexity Gate (`proven mod`, Allowing Constant-Bounded `<= 64`-Iter Loops)** | `compiler/verify/spec_safety.al`, `compiler/semir/check_effects.al` | Automatically proves every computed property in `proven mod` is `no_alloc`, `no_recursion`, and either loop-free or constant-bounded (`<= 64` iters) unless explicitly annotated `spec { complexity O(n) }`! |
| **`DX-P2-2`** | **Protocol Conformance Synthesis (`: CustomStringConvertible` + C11 Parity for `: Equatable, Hashable, CustomStringConvertible` — `W0128`-Compliant!)** | `compiler/emit/value_derive_synth.al`, `compiler/emit/llvm_computed.al`, `compiler/emit/c11_ast.al` | Synthesizes `: Equatable` (branchless POD), `: Hashable`, and `: CustomStringConvertible` in BOTH LLVM and C11 with zero `@derive` conflict with `W0128`! |
| **`DX-P2-3`** | **Deterministic Type-Level Lossless Numeric Widening & `guard`-Migration Lint Hint** | `compiler/sema/symbols_ty.al`, `compiler/lint/lint_checks.al` | Enables deterministic lossless promotions (`u8->u16->u32->u64`, `i8->i16->i32->i64`, `u8->i16`, `u16->i32`, `u32->i64`) + bidirectional literal typing (zero SAT-solver coupling!), cutting redundant `as` casts cleanly while keeping all narrowing/sign-changing casts explicit! |
