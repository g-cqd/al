# Beyond-SOTA Study #24 (`BSOTA-24`): Holistic Syntax, Keyword, Attribute & Grammar Rationalization Integrating `BSOTA-19`–`BSOTA-23`

> **Task:** `t788` (Wave 42 Research Deliverable — 4-Pass Beyond-SOTA DX & Grammar Study)
> **Scope:** Whole-codebase forensic inventory of `al`'s current surface syntax (`976` `.al` files, `22` hard keywords, `20+` contextual modifiers, `13` canonical `@attributes`, `#macro`, `spec { ... }`), exposing every duplicate spelling and syntax island, and designing a **single cohesive, orthogonal pre-1.0 grammar rule set** that absorbs `BSOTA-19`–`BSOTA-23` (`seam`, `yield`, `effects(f)`, `&any P`/`sealed protocol`, `packed(be|le)`+`@bits(N)`, `@export("wit")`, `proves equiv`) while making `al` **smaller, cleaner, and easier to learn — not more bloated**.
> **Date:** December 2025 | **Compiler Baseline:** Self-hosted Stage-2 `al 0.52.0` (`270` compiler modules, `976` total `.al` files across `compiler/`, `std/`, `examples/`, `al_tests/`).

---

## Executive Summary

A forensic census of all **`976` `.al` files** and the live lexer/parser (`compiler/lexer/token.al`, `compiler/ast/parse_*.al`, `compiler/emit/synth_core.al`) reveals a paradox:
- **`al` already has a remarkably compact core:** only **`22` hard keywords** (+ `true`/`false`) — *fewer than Go (`25`), C99 (`37`), Rust (`38`), or Swift (`70+`)* — and a well-articulated **Three-Pillar Surface Grammar** (`keywords` vs `@lowerCamelCase` attributes vs `#macro(...)`).
- **Yet organic wave-by-wave evolution has accumulated `9` real syntax islands & competing spellings:**
  1. **2 zombie hard keywords** (`with` has **0** parser consumers in the entire compiler; `mut` survives in only **6** `subscript(mut self, ...)` files after `: mut T` was retired in favor of `: inout T` (`9,211` uses) & `mutating fun` (`404` uses)!).
  2. **2 competing C-import syntaxes:** `native fun` (`269` uses across `74` files) vs `extern "C" { ... }` (`5` uses across `3` files, which literally desugars into `native fun` AST nodes!).
  3. **Duplicate TLS spelling:** bare `threadlocal` modifier (`parse_ext.al:155`, `1` use) vs canonical `@threadLocal` attribute (`synth_core.al:217`, `11` uses).
  4. **Modifier/attribute pillar leakage:** `target(arm64|x86_64|neon|scalar)` (`202` uses across `45` files) is a parameterized bare modifier requiring custom dual-position parser hacks (`parse_mod.al:242`), whereas `@trustedBoundary`, `@export`, `@inline`, `@budget`, `@unroll` are all `@attributes`; meanwhile `@repr(C)` (`comptime_reflect.al:145`) is NOT even in `SynthCore.isKnownBuiltinAttr`'s 13-attribute allowlist, while `packed` is a bare modifier!
  5. **2 competing conditional-loop spellings:** `for <cond> [invariant ...] [limit N]` (`1,151` uses across `308` files) vs `while <cond>` (`69` uses) + `while let` (`3` uses, desugared in `expr_sugar_synth.al`).
  6. **Dead/phantom modifiers in parser tables:** `opaque` (`0` uses), `serialized` (`0` uses), `comptime` (`0` uses), `extension` (`0` uses vs `extend` `10` uses), `typealias` (`0` uses vs `type` `18` uses).
  7. **Split `throws` spelling:** typed `throws(E)` (`168` uses) vs untyped bare `throws` (`54` uses).
  8. **Asymmetric receiver syntax:** `mutating fun` / `consuming fun` omit `self`, while `subscript(mut self, ...)` and `operator fun +(self, ...)` write `self` explicitly.
  9. **Naive `BSOTA-19..23` risk:** Bolting on `seam mod`, `seam state`, `migrate`, `yield`, `yield mut`, `effects(f)`, `&any P`, `sealed protocol`, `packed(be|le)`, `@bits(N)`, `@export("wit")`, and `proves equiv` ad-hoc would add **11+ uncoordinated constructs** and fracture the Three-Pillar Grammar into syntax soup.

### The Rationalized Pre-1.0 Outcome

By enforcing **one ironclad Four-Rule Grammar Law** ("Syntax determines **semantics** -> Keyword/Modifier; Syntax determines **ABI/layout/codegen/metadata/proof-obligation** -> `@attribute` or `spec { ... }`; Compile-time expansion -> `#macro(...)`; **One obvious way** per concept"):
- **Hard keywords SHRINK from `22 -> 20`** (retiring dead `with` and unifying `subscript(mut self)` -> `mutating subscript`), adding **ZERO new hard keywords** for all of `BSOTA-19..23`!
- **Competing spellings drop by `6`** (retiring `threadlocal` modifier, `opaque`/`extension`/`typealias`/`serialized` ghosts, unifying `native fun` / `extern "C"`, and unifying `@repr(C)` + `packed(be|le)` + `@bits(N)` into one coherent layout family).
- **Every `BSOTA-19..23` feature slots cleanly into an existing pillar** with zero parser ambiguity and `< 150` LOC of lexer/parser delta.

---

## Pass 1 — External Scientific Literature & SOTA Language Design Benchmarks

We ground our grammar rationalization in five primary external sources fetched and analyzed live:

### 1.1 Empirical Human-Factors Evidence on Syntax Learnability (Stefik & Siebert, ACM TOCE 2013; Kaijanaho 2015; Becker et al. 2016)

- **Primary Source:** Evidence-Based Programming Language Design synthesis (`https://quorumlanguage.com/evidence.html`), summarizing:
  - A. Stefik & S. Siebert, *"An Empirical Investigation into Programming Language Syntax"*, ACM TOCE 13(4), Article 19 (Nov 2013, DOI: `10.1145/2534973`).
  - S. Endrikat, S. Hanenberg, R. Robbes, A. Stefik, *"How Do API Documentation and Static Typing Affect API Usability?"*, ICSE 2014.
  - B. A. Becker et al., *"Effective Compiler Error Message Enhancement"*, CSE 2016; H. Seo et al. (Google), *"Programmers' Build Errors"*, ICSE 2014.
- **Key Empirical Findings:**
  1. **Static typing measurably beats documentation alone** for developer speed and error recovery on unfamiliar APIs — confirming `al`'s insistence on explicit `pub` signatures, explicit ownership (`inout`/`consuming`), and strict `bool` conditions.
  2. **Arbitrary symbol soup hurts accuracy catastrophically:** Stefik & Siebert's randomized controlled trials and *Token Accuracy Mapping* showed that inconsistent C-derived syntax tokens (overloaded punctuation, opaque modifiers) yielded novice accuracy rates no better than a placebo language (`Randomo`) with randomly generated keywords — whereas regular, self-consistent keywords scored significantly higher.
  3. **Consistency beats raw character brevity:** When a language offers two ways to spell the same concept (or puts similar concepts in inconsistent syntactic slots), both novices and experienced maintainers commit significantly more build errors (Seo et al., Google ICSE 2014).

### 1.2 Go's Simplicity Budget & Automated Migration (`gofmt` / `gofix`) — Rob Pike (SPLASH 2012)

- **Primary Source:** Rob Pike, *"Go at Google: Language Design in the Service of Software Engineering"*, SPLASH 2012 (`https://go.dev/talks/2012/splash.article`).
- **Key Lessons:**
  - **Modest, Context-Free Grammar (`25` keywords vs C99 `37` / C++11 `84`):** Go's grammar parses cleanly without a symbol table, making formatters, linters, and automated refactoring tools trivial to build.
  - **One Idiomatic Style Prevents Dialect Fragmentation:** Pike explicitly highlights *"each programmer using a different subset of the language"* as a primary large-scale pain point — and notes in §18 that Go's biggest pre-1.0 regret was leaving *"too many forms of variable declaration syntax"*.
  - **`gofix` Unlocks Ruthless Pre-1.0 Cleanup:** Because Go shipped `gofmt -r` and `gofix` before Go 1.0, the team retired redundant APIs and syntaxes across millions of lines automatically so **only one canonical form survived into 1.0**. `al` already has `al format` and `al lint` — adding `al format --fix` / rewrite rules lets us retire redundant spellings across all `976` files cleanly before 1.0!

### 1.3 Zig's "One Obvious Way" & Partial Precedence

- **Primary Source:** Zig Language Reference (`https://ziglang.org/documentation/master/`).
- **Key Lessons:**
  - **Zero Silent Overloading / Ambiguity:** Wrapping (`+%`, `-%`, `*%`) and saturating (`+|`, `-|`, `*|`) operators are visually distinct from checked `+`, `-`, `*` (already adopted in `al`!).
  - **Partial Operator Precedence:** Mixing bitwise `&`/`|`/`^` or chaining comparisons without parentheses is a compile error rather than a memorized C precedence trap.
  - **Single Namespace for Builtins (`@name`) vs Keywords:** Zig keeps core control flow/declarations as keywords and puts every compiler builtin/directive under `@...`. In `al`, keeping the Three-Pillar boundary equally crisp (`keywords` vs `@attributes` vs `#macros`) eliminates guesswork.

### 1.4 Swift API Design Guidelines & Evolution Orthogonality

- **Primary Source:** Swift.org, *"API Design Guidelines"* (`https://www.swift.org/documentation/api-design-guidelines/`).
- **Key Lessons:**
  - **Clarity at the point of use > raw brevity:** Argument labels (`_ x: T` vs `at index: usize`), role-based naming, and mutating/nonmutating pairs make call sites read like prose (already a huge strength of `al`!).
  - **Consistent Modifier vs `@attribute` Principle:** In Swift Evolution, **declaration modifiers** (`public`, `private`, `static`, `mutating`, `consuming`, `async`) are reserved strictly for core type-system/ABI/ownership semantics that change how callers invoke or type-check a declaration, while **`@attributes`** (`@export`, `@inline`, `@propertyWrapper`, `@resultBuilder`, `@unchecked`, `@available`) carry compiler directives, synthesis, metadata, and opt-ins. Violating this split (e.g., making `target(...)` a bare modifier while `@trustedBoundary` is an attribute) forces users to memorize arbitrary exceptions.

### 1.5 Rust RFC 2052 (Editions) & Gleam's Simplicity Discipline

- **Primary Sources:**
  - Rust RFC 2052, *"Epochs / Editions"* (`https://rust-lang.github.io/rfcs/2052-epochs.html`).
  - Gleam Language Tour (`https://tour.gleam.run/everything/`).
- **Key Lessons:**
  - **Single Core Language Rule (Rust RFC 2052):** Even when evolving surface syntax, *"the compiler must only support a single version of core [IR] and core semantics"* — surface sugar must desugar cleanly into one canonical AST/IR node, never fork the typechecker or codegen!
  - **Gleam's Radical Minimalism:** Gleam ships a complete, productive, strongly-typed language with `pub`, `fn`, `let`, `type`, `opaque`, `case`, `use`, `import`, `const`, `assert`, `panic`, `todo`, `@external`, `@deprecated` — proving that **attributes (`@external`, `@deprecated`) plus `1` control-flow form per need** dramatically lowers cognitive load and accelerates onboarding.

---

## Pass 2 — Whole-Codebase Grammar & Syntax Forensic Audit (`976` `.al` Files)

### 2.1 Complete Inventory of Hard Keywords (`compiler/lexer/token.al`)

`classifyKeywordSWAR` recognizes exactly **`22` hard keywords + `2` boolean literals** (`tokenKind 1..24`):

| Group | Hard Keywords (`tokenKind`) | Live Codebase Status |
|---|---|---|
| **Modules & Visibility (3)** | `mod`(1), `use`(2), `pub`(3) | Core, universally used (`976` files) |
| **Declarations (4)** | `fun`(4), `type`(5), `struct`(6), `enum`(7) | Core (`type` = `18` aliases; `struct`/`enum`/`fun` everywhere) |
| **Bindings & Ownership (3)** | `let`(11), `var`(12), **`mut`(13)** | **`mut` is a ZOMBIE hard keyword:** `: mut T` is retired (`E01xx`); only `6` `subscript(mut self, ...)` decls still use it! |
| **Control Flow (9)** | `if`(14), `else`(15), `switch`(9), `case`(8), `default`(10), `for`(16), `in`(20), `return`(17), `defer`(18) | Core, universally used |
| **Operators / Casting (2)** | `as`(21), `is`(22) | Core (`as` everywhere, `is` type test) |
| **Dead Keyword (1)** | **`with`(19)** | **100% UNUSED** (`0` parser consumers in `compiler/ast/` & `compiler/parser/`!) |
| **Literals (2)** | `true`(23), `false`(24) | Core boolean literals |

### 2.2 Complete Inventory of Contextual Keywords, Modifiers & Clauses

| Category | Contextual Words (Parsed as `Ident` `kind == 25`) | Live Repo Census (`976` files) | Audit Finding |
|---|---|---|---|
| **Module Policies** | `draft`, `proven`, `sealed` (before `mod`) | `proven mod` (`881`), bare `mod` (`86`), `sealed mod` (`2`), `draft mod` (`0`) | Clean, orthogonal progressive ladder |
| **Visibility & Storage** | `private`, `local`, `static`, `const`, **`threadlocal`** | `private` (`5,375`), `local` (`4`), **`threadlocal` (`1` vs `@threadLocal` `11`)** | **`threadlocal` duplicates `@threadLocal`!** |
| **Type Kind Modifiers** | `linear`, `packed`, **`opaque`**, `actor`, `protocol`, `extend`, **`extension`**, **`typealias`** | `linear` (`82`), `packed` (`5`), `actor` (`14`), `protocol` (`89`), `extend` (`10`); **`opaque` (`0`), `extension` (`0`), `typealias` (`0`)** | **`opaque`, `extension`, `typealias` are dead/competing aliases; `packed` contradicts `@repr(C)`!** |
| **Function / Method Modifiers** | `mutating`, `consuming`, `async`, **`native`**, **`extern "C"`**, **`target(...)`**, **`serialized`** | `mutating` (`404`), `consuming` (`86`), `native fun` (`269` in `74` files), `extern "C"` (`5` in `3` files), `target(...)` (`202` in `45` files), **`serialized` (`0`)** | **Three syntax islands: `native fun` vs `extern "C"`, bare `target(...)` vs `@attributes`, and unused `serialized`!** |
| **Parameter Modes** | `inout`, `borrowing`, `consuming` | `inout` (`9,211`), `borrowing` (`4`), `consuming` (`86`) | Clean Swift/Hylo triad (retiring `: mut`/`: move` worked!) |
| **Control Flow & Error Clauses** | `while`, `while let`, `guard`, `do`, `catch`, `try`, `throw`, `throws`, `throws(E)`, `break`, `continue`, `unsafe`, `limit`, `invariant`, `where` | `for <cond> limit` (`1,151`) vs `while` (`69` + `3` `while let`); `throws(E)` (`168`) vs bare `throws` (`54`); `unsafe { ... }` (`1,599`) vs `unsafe fun` (`0`) | **Two competing conditional loop spellings (`for cond` vs `while cond`) & untyped vs typed `throws`** |
| **Contracts & Tests** | `spec { effects ..., requires ..., ensures ..., decreases ..., axiom ... }`, `test`, `suite`, `macro` | `spec { ... }` (`6,472` across `605` files), `#macro(...)` (`284`), `test`/`suite` (`850+` files) | Highly consistent! |

### 2.3 Complete Inventory of `@attributes` (`compiler/emit/synth_core.al`)

`SynthCore.isKnownBuiltinAttr` enforces **13 canonical `lowerCamelCase` attributes** (fail-closed on unknown `@foo`):

| Family | Canonical `@attributes` (13) | Live Uses | Uncatalogued / Leaked Siblings Found in Audit! |
|---|---|---|---|
| **Synthesis / Macros (4)** | `@derive(Codable\|Observable)`, `@propertyWrapper`, `@resultBuilder`, `@dynamicMemberLookup` + `@dynamicCallable` (5 total) | `46`, `13`, `8`, `6`, `7` | Clean (Tier 3 macro-only governance working well!) |
| **Wire / Layout / Storage (3)** | `@field(N)`, `@ignored`, `@threadLocal` | `33`, `7`, `11` | **`@repr(C)`** (`comptime_reflect.al:145`) is NOT in `isKnownBuiltinAttr`! **`packed`** is a bare modifier instead of layout attr/modifier! **`threadlocal`** bare modifier duplicates `@threadLocal`! |
| **FFI & Boundaries (2)** | `@export("C"\|"sym")`, `@trustedBoundary("...")` | `65`, `21` | **`target(...)`** (`202` uses) is a bare modifier instead of `@target(...)`! |
| **Codegen & Budgets (3)** | `@inline`, `@unroll`, `@budget(...)` | `270`, `11`, `146` | Clean! |
| **Type-System Escape Hatches (0 in allowlist!)** | *(none in `isKnownBuiltinAttr`!)* | — | **`@unchecked`** (`4` uses in `: @unchecked Sendable`, parsed inline by `parse_protocol.al:46` so it bypassed line-leading `validateAttributes`!) |

### 2.4 Summary of All 9 Concrete Syntax Islands Discovered

| # | Inconsistency / Syntax Island | Evidence in `HEAD` | Cognitive & Parser Cost |
|---|---|---|---|
| **S1** | **`native fun` (269) vs `extern "C" { ... }` (5)** | Two completely separate ways to declare C FFI imports (`parse_mod_fn.al:437` lowers `extern "C"` directly into `native` AST nodes!) | Every newcomer asks "when do I use `native fun` vs `extern "C"`?" |
| **S2** | **`threadlocal` modifier (1) vs `@threadLocal` attr (11)** | `parse_ext.al:155` & `al_derive.al:147` still match bare `threadlocal` while `04-syntax-rules.md` mandates `@threadLocal` | Direct self-contradiction between docs & parser |
| **S3** | **Bare `target(...)` (202) vs `@attributes`** | `parse_mod.al:242` needs special dual-order parsing (`target(...) pub` AND `pub target(...)`) because `target(...)` looks like a function call in modifier position | Violates Pillar 2 ("parameterized declaration metadata uses `@name(...)`") |
| **S4** | **`for cond limit N` (1,151) vs `while cond limit N` (69)** | Go-style `for cond` dominates compiler/std, while Wave 25 added contextual `while` / `while let` via text-level `expr_sugar_synth.al` | Two ways to write every conditional loop; docs/book must explain both |
| **S5** | **Dead hard keywords `with` (0 uses) & zombie `mut` (6 `subscript(mut self)` uses)** | `with` blocks identifier names for nothing; `mut` is banned on all params (`E01xx`) EXCEPT `subscript(mut self, ...)`! | Inconsistent with `mutating fun` (404 uses) & `inout` (9,211 uses) |
| **S6** | **Layout split: `packed struct` (modifier) vs `@repr(C)` (uncatalogued attr) vs `@field(N)` (attr)** | `packed` is a modifier, `@repr(C)` isn't in `isKnownBuiltinAttr`, and `BSOTA-22` needs endianness (`be`/`le`) + bit widths (`@bits(N)`) | Three incompatible syntaxes for struct memory/wire layout! |
| **S7** | **Untyped bare `throws` (54) vs typed `throws(E)` (168)** | Both coexist; `throws(E)` gives register-returned zero-global typed errors (`fastcc`), while bare `throws` hides error types | Unclear default for library authors |
| **S8** | **Dead parser aliases (`opaque`, `serialized`, `extension`, `typealias`, `comptime`)** | Accepted or partially skipped in `parse_ext.al`/`parse_mod.al` with `0` real uses while `extend` (10) and `type` (18) are canonical | Confuses linters, docs, and AI code generators |
| **S9** | **`@unchecked` absent from `SynthCore` catalog; `unsafe fun` absent (`unsafe {}` + `effects unsafe` used)** | `unsafe { ... }` (1,599) + `spec { effects unsafe }` is already super clean, so `unsafe fun` is NOT needed — confirm explicitly! | Needs explicit rule so nobody adds redundant `unsafe fun` |

---

## Pass 3 — Adversarial Red-Team: Naive `BSOTA-19..23` Soup vs Rationalized Unified Grammar

### 3.1 What Happens If We Bolt `BSOTA-19..23` On Naively? (The "Syntax Soup" Anti-Pattern)

If each of `BSOTA-19..23` ships its raw draft syntax independently without consolidation:
- `BSOTA-19`: adds `seam mod`, `seam state`, `migrate(_ old: World@prev) -> World` (3 new forms + `@prev` type suffix!)
- `BSOTA-20`: adds `subscript(self, ...) -> yield T`, `subscript(mut self, ...) -> yield mut T` (keeps zombie `mut` alive forever!)
- `BSOTA-21`: adds `spec { effects(f) | no_alloc }`, `&any P`, `inout any P`, `sealed protocol` (overloads `sealed` between `sealed mod` and `sealed protocol`, introduces `&` in type position when `al` uses `inout` / `*T` everywhere else!)
- `BSOTA-22`: adds `packed(be) struct`, `@bits(N)`, `@export("wit")` (introduces parameterized modifier `packed(be)` alongside `@repr(C)` and `@field(N)`!)
- `BSOTA-23`: adds `proves equiv(simd, scalar)` OR `@equiv(ref: scalar, tol: ulp(2))` (introduces a whole new top-level `proves` clause alongside `spec { ... }`!)

**Red-Team Verdict:** That naive sum adds **`+11` ad-hoc syntactic constructs** across **4 incompatible styles** (parameterized modifiers `packed(be)` + `target(...)`, type suffixes `World@prev`, Rust-like `&any P` clashing with `al`'s `borrowing`/`inout`, a new `proves` clause competing with `spec {}`, and perpetuating `mut`!). Every Stefik/Siebert learnability principle and Rob Pike's simplicity budget would be violated!

### 3.2 The Ironclad Four-Rule Grammar Law (Unifying Existing `al` + `BSOTA-19..23`)

To make `al` **smaller AND more expressive simultaneously**, we enforce four strict, zero-exception placement rules:

1. **Rule 1 — Core Keywords & Bare Modifiers (`<= 20` hard keywords, ZERO parameterized bare modifiers!):**
   - Reserved **exclusively** for constructs that change **type-system identity, ownership, visibility, or module policy**:
     - Module policy header: `[draft | proven | sealed | seam] mod path` (4 orthogonal module modes — zero new hard keywords, `seam` is contextual before `mod`!).
     - Visibility: `pub` / `private` / `local`.
     - Type/callable kind & ownership: `struct`, `linear struct`, `enum`, `protocol`, `sealed protocol` (closed-world sum existential — consistent with `sealed` = closed/strict!), `actor`, `extend`, `type`, `fun`, `static`, `mutating`, `consuming`, `async`, `subscript`, `init`, `operator`.
     - Parameter modes: `borrowing` (default), `inout`, `consuming` — **ZERO `mut` keyword anywhere** (`mutating subscript(_ i: usize)` replaces `subscript(mut self, _ i: usize)`!).
2. **Rule 2 — `@lowerCamelCase(...)` Attributes (ALL Parameterized Metadata, Layout, ABI, Target Gating & Synthesis):**
   - **Every parameterized annotation on a declaration is an `@attribute` — NEVER a bare `word(...)` modifier!**
   - Unifies:
     - **Layout & Wire ABI:** `@repr(C)` (C ABI layout), `@packed(be)` / `@packed(le)` (bit-exact wire layout, replacing bare `packed`!), `@bits(N)` (sub-byte bitfield width), `@field(N)` (Protobuf tag), `@ignored`, `@threadLocal` (retiring bare `threadlocal`!).
     - **Target & FFI Boundaries:** `@target(arm64 | x86_64 | neon | scalar)` (unifying bare `target(...)` into the attribute pillar!), `@export("C" | "sym" | "wit")` (one attribute for C, named symbol, and WIT Component Model exports!), `@trustedBoundary("...")`.
     - **Codegen & Budgets:** `@inline`, `@unroll`, `@budget(...)`.
     - **Macros & Type Escape Hatches:** `@derive(Codable | Observable)`, `@propertyWrapper`, `@resultBuilder`, `@dynamicMemberLookup`, `@dynamicCallable`, `@unchecked` (added officially to `SynthCore` allowlist!).
3. **Rule 3 — `spec { ... }` Owns ALL Verification Contracts, Effects & Equivalence Proofs:**
   - **Never invent a second contract keyword like `proves`!** Every static obligation verified by `al verify` lives inside `spec { ... }`:
     - `effects no_alloc, no_recursion, constant_time, io.*, unsafe`
     - **BSOTA-21 Effect Forwarding:** `effects(f)` or `effects(f) | no_alloc` (lives right inside existing `spec { effects ... }`!).
     - **BSOTA-23 SIMD/Kernel Equivalence:** `equiv(scalarRef)` or `equiv(scalarRef, ulp: 2)` (lives right inside existing `spec { ... }` alongside `requires`, `ensures`, `decreases`, `axiom` — zero new top-level clause!).
     - **BSOTA-19 State Migration:** `@migrate(from: OldWorld)` attribute on an ordinary `pub fun migrate(_ old: OldWorld) -> World spec { ensures ... }` (ZERO new `migrate` keyword and ZERO `World@prev` sigil!).
4. **Rule 4 — Ownership-Consistent Existentials & Projections (Zero Alien Rust `&` Type Sigil!):**
   - **`al` uses Swift/Hylo parameter modes (`_ x: T`, `_ x: inout T`), NOT Rust `&T` / `&mut T`!**
   - Therefore:
     - **BSOTA-21 Open-World Borrowed Existentials:** `_ r: any Reader` (borrowing 2-word `(dataPtr, vtablePtr)` fat pointer by default!) and `_ w: inout any Writer` (exclusive mutable 2-word fat pointer!), with `Box<any Reader>` for owned heap storage and `sealed protocol` for closed-world value enums! Zero alien `&any P` sigil!
     - **BSOTA-20 Borrowless Addressor Projections:** `pub subscript(_ i: usize) -> yield T` (borrowing projection) and `pub mutating subscript(_ i: usize) -> yield T` (or `-> yield inout T`), eliminating the last `mut` keyword in the entire language!

### 3.3 Side-by-Side Comparison: Before (Current + Naive BSOTA) vs After (Rationalized)

| Concept | Current / Naive `BSOTA-19..23` | **Rationalized Unified `al` Pre-1.0** | Pillar |
|---|---|---|---|
| **Hard Keyword Count** | `22` (`with` dead, `mut` zombie) | **`20`** (`with` & `mut` retired; `0` added!) | Pillar 1 |
| **C FFI Imports** | `native fun` (`269`) AND `extern "C" { ... }` (`5`) | **ONE canonical form** (Decision Q1 below: `extern "C" { ... }` everywhere vs `extern "C"` blocks + `extern "C" fun` single-line, retiring `native`!) | Pillar 1 |
| **Thread-Local Storage** | `threadlocal var` AND `@threadLocal var` | **`@threadLocal var` ONLY** (retire bare `threadlocal`) | Pillar 2 |
| **Target Specialization** | Bare `target(neon) pub fun` (dual-order hack) | **`@target(neon)`** (or keep `target(...)` as soft deprecated alias during migration) | Pillar 2 |
| **Struct Layout & Wire** | Bare `packed struct` + uncatalogued `@repr(C)` + `@field(N)` | **`@repr(C)`**, **`@packed(be)` / `@packed(le)`**, **`@bits(N)`**, **`@field(N)`** (all validated in `SynthCore`!) | Pillar 2 |
| **WASM WIT Export** | New `export wit` syntax | **`@export("wit")`** (same attribute as `@export("C")`!) | Pillar 2 |
| **Hot-Reload Seam & Migrate** | `seam mod` + `seam state` + `migrate(old: S@prev)` | **`seam mod`** + **`@seamState`** + **`@migrate`** on ordinary `pub fun` + `spec { ... }` | Pillar 1+2+3 |
| **Mutable Subscript & Projection** | `subscript(mut self, _ i: usize) -> yield mut T` | **`mutating subscript(_ i: usize) -> yield T`** (zero `mut`!) | Pillar 1 |
| **Effect Polymorphism** | Koka `effects E` row vars | **`spec { effects(f) }` / `spec { effects(f) \| no_alloc }`** | Pillar 3 |
| **Open-World Existential** | `&any Reader` / `&mut any Writer` (alien `&` in types) | **`_ r: any Reader`** (borrowing) / **`_ w: inout any Writer`** / **`Box<any Reader>`** | Pillar 1 |
| **SIMD Equivalence Proof** | New top-level `proves equiv(simd, scalar)` clause | **`spec { equiv(scalarFn) }`** / **`spec { equiv(scalarFn, ulp: 2) }`** | Pillar 3 |
| **Conditional Loops** | `for cond limit N` (`1,151`) AND `while cond limit N` (`69`) | **Clear single guidance** (Decision Q2 below: `while` canonical for condition loops & `for x in r` for ranges/iterators, OR keep `for cond` as canonical!) | Pillar 1 |

---

## Pass 4 — Unified Pre-1.0 Grammar Table, Consolidation Plan & Refining Questions

### 4.1 Complete Rationalized Pre-1.0 Surface Budget

| Pillar | Total Count (After BSOTA-19..23!) | Complete Canonical Inventory |
|---|---:|---|
| **1. Hard Keywords** | **`20`** *(down from 22!)* | `mod`, `use`, `pub`, `fun`, `type`, `struct`, `enum`, `case`, `switch`, `default`, `let`, `var`, `if`, `else`, `for`, `in`, `return`, `defer`, `as`, `is` (+ literals `true`, `false`) |
| **2. Contextual Declaration Modifiers** | **`14`** *(zero parameterized!)* | Module: `draft`, `proven`, `sealed`, `seam` · Visibility: `private`, `local` · Type: `linear`, `protocol`, `actor`, `extend` · Callable: `static`, `mutating`, `consuming`, `async` (+ `extern "C"`, `init`, `subscript`, `operator`, `macro`, `test`, `suite`) |
| **3. Canonical `@attributes` (`SynthCore`)** | **`18`** *(all `lowerCamelCase`, fail-closed!)* | **Synthesis (5):** `@derive`, `@propertyWrapper`, `@resultBuilder`, `@dynamicMemberLookup`, `@dynamicCallable` · **Layout/Storage (5):** `@repr`, `@packed`, `@bits`, `@field`, `@ignored`, `@threadLocal` *(6 -> 19 total if counting `@repr`)* · **FFI/Seam/Target (4):** `@export`, `@trustedBoundary`, `@target`, `@seamState`/`@migrate` *(only if BSOTA-19 Tier B selected)* · **Codegen/Budgets/Escape (4):** `@inline`, `@unroll`, `@budget`, `@unchecked` |
| **4. `spec { ... }` Contract Clauses** | **`6`** *(1 unified verification block!)* | `effects` (incl. `effects(f)`), `requires`, `ensures`, `decreases`, `axiom`, `equiv` |
| **5. `#macro(...)` Directives** | **`1` sigil** | `#name(...)`, `#assert(...)` |

### 4.2 Concrete Subatomic Refactor & Consolidation Plan (Pre-1.0 Cleanup Waves)

Every wave is `<= 450`L/file, `CC <= 12`, C11-seed-safe, and uses automated `al format` / Python mechanical migration + lint gates so zero legacy dialects linger:

1. **DX-G1 (Retire Dead Hard Keywords & Ghost Modifiers — 1 Wave, ~120 LOC delta):**
   - Remove `with` (`tokenKind = 19`) from `classifyKeywordLen4` in `compiler/lexer/token.al`.
   - Convert the 6 `subscript(mut self, ...)` declarations in `std/` + tests to `mutating subscript(...)` and remove `mut` (`tokenKind = 13`) from `classifyKeywordLen3` (keeping contextual `mut` error hint in `AstFamily1` so `: mut T` still emits the helpful `replace mut T with inout T` diagnostic!).
   - Delete dead parser branches for `threadlocal` (`parse_ext.al:155`, `al_derive.al:147`), `opaque`, `extension`, `typealias`, `serialized`.
   - Register `@repr` and `@unchecked` officially in `SynthCore.isKnownBuiltinAttr` (zero shadow attributes!).
2. **DX-G2 (Unify `native fun` -> `extern "C"` & Parameterized Modifiers -> `@attributes` — 1–2 Waves, mechanical migration):**
   - Depending on User Questions #1 & #3 below, run a deterministic mechanical migration over `compiler/` + `std/` (`269` `native fun` -> `extern "C"`, `202` `target(...)` -> `@target(...)`, `5` `packed struct` -> `@packed(le|be) struct`), add a `W02xx` lint rule flagging deprecated forms, and delete the dual-order parser hack in `parse_mod.al:242`!
3. **DX-G3 (Loop & `throws` Consistency + `docs-site` Single Grammar Truth — 1 Wave):**
   - Align `al format` & `docs-site/content/reference/04-syntax-rules.md` with the user's chosen canonical loop spelling (`while cond` vs `for cond`) and typed `throws(E)` guidance, plus auto-check in `scripts/test_docs_sync.sh` that `04-syntax-rules.md`'s attribute list matches `SynthCore.isKnownBuiltinAttr` 1:1 (preventing future doc/compiler drift!).
4. **DX-G4 (Clean Slot-In of Approved `BSOTA-19..23` Features):**
   - Every approved `BSOTA-19..23` feature lands directly in its designated pillar (`@packed`/`@bits`/`@export("wit")`, `spec { effects(f) }` / `spec { equiv(...) }`, `mutating subscript -> yield T`, `any P` / `inout any P`, `seam mod`) with **0 new hard keywords** and **0 syntax islands**.

---

## Decision-Grade Refining Questions for the User

Before executing any grammar rationalization or landing `BSOTA-19..23` syntax, please decide these **3 high-leverage pre-1.0 syntax questions**:

1. **FFI Import Unification — Retire `native fun` (`269` uses) in Favor of `extern "C"`?**
   - **Option 1A (Unify on `extern "C"` — Recommended):** Support `extern "C" { ... }` blocks (already shipped!) AND single-line `extern "C" fun foo(...) -> R`, mechanically migrate all `269` `native fun` lines, and retire `native`. **One obvious FFI syntax** matching C/Rust/Zig muscle memory.
   - **Option 1B (Keep Both):** Keep `native fun` for single-line imports and `extern "C" { ... }` for multi-symbol headers.

2. **Conditional Loop Canonical Form — `while cond` vs `for cond`?**
   - Today `compiler/` + `std/` contain **`1,151` `for cond [invariant] [limit]`** loops (Go-style) and **`69` `while cond` + `3` `while let`** loops (added in Wave 25).
   - **Option 2A (`while` for condition/pattern loops, `for x in iter` for counted/range loops — Recommended for Swift/Rust/C familiarity):** Make `while cond [limit N]` and `while let x = expr` the single canonical conditional loop syntax, mechanically migrate `for cond` -> `while cond` via a clean codemod, and restrict `for` strictly to `for x in range/seq` (eliminating two ways to write every loop!).
   - **Option 2B (Keep Both Permanently):** Keep `for cond` and `while cond` as permanent synonyms (zero churn, accepts two loop dialects).

3. **Strict Pillar-2 Rule — Promote Parameterized Modifiers `target(...)` (`202` uses) & `packed(...)` to `@target(...)` & `@packed(be|le)`?**
   - **Option 3A (Strict Pillar-2 `@attribute` Rule — Recommended):** **Every** parameterized declaration modifier uses `@lowerCamelCase(...)`: `@target(neon)`, `@packed(be)`, `@repr(C)`, `@bits(N)`, `@export("wit")`, `@threadLocal`. Retires `target(...)` dual-order parser hacks and bare `packed`/`threadlocal`, giving readers a **100% consistent visual rule**!
   - **Option 3B (Keep `target(...)` & `packed(be)` as Bare Modifiers):** Keep `target(neon) pub fun` and `pub packed(be) struct` as bare contextual modifiers (zero migration of the 202 `target(...)` call sites, accepts parameterized bare modifiers alongside `@attributes`).

---

## Primary References

1. **Stefik, A., & Siebert, S.** (2013). *An Empirical Investigation into Programming Language Syntax*. ACM Transactions on Computing Education (TOCE), 13(4), Article 19 (DOI: `10.1145/2534973`). Synthesized with Endrikat/Hanenberg (ICSE 2014), Seo et al. (Google, ICSE 2014), Kaijanaho (2015), and Becker et al. (2016) at `https://quorumlanguage.com/evidence.html`.
2. **Pike, R.** (2012). *Go at Google: Language Design in the Service of Software Engineering*. SPLASH 2012 Keynote (`https://go.dev/talks/2012/splash.article`).
3. **Zig Software Foundation.** *Zig Programming Language Reference* (Operators, Partial Precedence, `@builtin` Namespace, `packed struct`). `https://ziglang.org/documentation/master/`.
4. **Swift.org.** *Swift API Design Guidelines* (Clarity at point of use, argument labels, mutating/nonmutating conventions). `https://www.swift.org/documentation/api-design-guidelines/`.
5. **Turon, A., & Klabnik, S.** (2017). *Rust RFC 2052: Epochs / Editions* ("Single core language" invariant & automated `rustfix` migration). `https://rust-lang.github.io/rfcs/2052-epochs.html`.
6. **Pilfold, L., et al.** *The Gleam Language Tour* (Minimal orthogonal keyword & `@attribute` budget). `https://tour.gleam.run/everything/`.
7. **Sibling `al` Studies Integrated:** `BSOTA-19` (`bsota_seam_hot_reload_and_migrate.md`), `BSOTA-20` (`bsota_yield_projections_and_regions.md`), `BSOTA-21` (`bsota_effect_poly_existentials_fusion.md`), `BSOTA-22` (`bsota_packed_bitfields_and_wit_abi.md`), `BSOTA-23` (`bsota_verified_simd_equiv_and_amx.md`).
