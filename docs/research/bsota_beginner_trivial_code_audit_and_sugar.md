# Beyond-SOTA Study #43 (`BSOTA-43`): Trivial-Code & Beginner-Tutorial Live Practice Audit — Simplicity, Consolidation & Tasteful Sugar

> **Task:** `t893` (Wave 57b — 4-Pass Beyond-SOTA Empirical Audit of First-30-Minutes Developer Experience)
> **Trigger:** Direct user directive after hitting 3 real playground papercuts: *"could you trigger in the next phase a trivial code practice audit bsota over beginner tutorials for development and what kind of simplicity developers and beginners expect from the language, and how to improve, factorize, consolidate, sugarize in the codebase so that we can build cleanly upon that"*
> **Baseline:** Self-hosted `al 0.56.0+w56` (`HEAD`), tested live across **25+ trivial beginner programs** in `/tmp` (all cleaned up).
> **Headline Verdict:** **`al` currently passes only `7 / 20` (`35%`) trivial beginner programs cleanly and only `2 / 5` (`40%`) intentional typo checks catch the mistake at `al check` time!** Worse: **8 of the failures are silent miscompilations, `SIGSEGV` crashes (`rc = -11`), or raw `LLVMVerifyModule` IR dumps** (`PHI node operands are not the same type`, `Function return type does not match operand type`, SSO `String` `"bonjour"` interpolating as `""`, `Array<i64>.iter().filter(...).fold(...)` silently returning `0`, forgetting `&` on `inout` passing `al check` and **segfaulting at runtime**!). Fixing the **6 root causes** below transforms `al` from "expert-only compiler internals" into a language where a Swift/Rust/Go/Python developer succeeds on their **very first try** — with **zero bloat and zero safety compromise**.

---

## Pass 1 — External Primary Literature & Beginner-Tutorial Baselines (Fetched Live)

We fetched and analyzed five landmark language-ergonomics & novice-learning sources:

| Source (Fetched Live) | Core Principle for First-30-Minute Simplicity | Direct Lesson for `al` |
|---|---|---|
| **Aaron Turon — *Rust's Language Ergonomics Initiative*** ([blog.rust-lang.org/2017/03/02/lang-ergonomics/](https://blog.rust-lang.org/2017/03/02/lang-ergonomics/)) | **"Ergonomics is rarely about raw character count; what matters much more is how easy it is to remember the right one to type."** Balance implicitness across 3 dimensions of the **reasoning footprint**: *Applicability*, *Power*, and *Context-dependence*. | Don't invent terse cryptic aliases; instead eliminate **ceremony forced by nearby context** (e.g. `var x: T?` -> `= nil`, `IO.println(s)` accepting `Str`/`String`/`Substring`/`Span<u8>`, auto-prelude or 1-line `use` suggestions) while keeping surprising behavior (allocation, mutation `&x`, `unsafe`) explicit. |
| **The Swift Programming Language — *A Swift Tour*** ([TSPL GuidedTour.md](https://raw.githubusercontent.com/swiftlang/swift-book/main/TSPL.docc/GuidedTour/GuidedTour.md)) | 1-line Hello World (`print("Hello, world!")`), zero imports for core `String`/arrays/optionals, `var s: String?` defaults to `nil`, `\(expr)` interpolation works on **every** basic type, `opt ?? fallback` works uniformly for `String?`/`Int?`/structs, `if let name { ... }`. | Beginners coming from Swift (which `al`'s syntax closely resembles!) immediately expect `var x: String?`, `x ?? ""`, `"\(x)"`, `[1, 2, 3]`, and `IO.println(x)` to work uniformly without knowing whether `String` is `<= 16 B` SSO vs `> 16 B` heap! |
| **The Gleam Language Tour** ([tour.gleam.run/everything/](https://tour.gleam.run/everything/)) | Keeps imports explicit (`import gleam/io`), **zero** hidden coercions, **zero** null, yet achieves extreme beginner delight via **one** universal `echo expr` debug printer for any type + crystal-clear compile errors that never leak backend IR or segfault! | Proves a language does **not** need Python-style magic to feel effortless: **sound frontend type errors + one universal formatting/printing story + zero silent miscompiles** matter 10× more than saving 1 import line. |
| **Zig Overview & *Effective Go*** ([ziglang.org/learn/overview/](https://ziglang.org/learn/overview/), [go.dev/doc/effective_go](https://go.dev/doc/effective_go)) | Zig: zero hidden control flow/allocs, explicit compile-time overflow errors, clean `?T` + `orelse`. Go: zero-value defaults (`var s string`), `fmt.Println(any...)`, single obvious way to write loops/maps/slices (`for k, v := range m`). | Never hide heap allocation, **do** make zero-cost defaults work (`var x: T?` -> `nil`), and **never** expose raw LLVM IR or segfaults on a user type mistake! |
| **Evidence-Based PL Design — Stefik & Siebert (ACM TOCE 2013), Brown & Altadmri (TOCE 2017), Becker et al. (2016)** ([quorumlanguage.com/evidence.html](https://quorumlanguage.com/evidence.html)) | RCTs prove (1) static typing significantly speeds up unfamiliar API usage & debugging **only when compiler messages map 1-to-1 to programmer intent**, (2) **cascading/confusing errors** (pointing at the function header instead of the offending line, or leaking backend IR) are the #1 novice dropout cause, and (3) C-style obscure sigils score no better than random tokens for learners. | Every `al check` error MUST point to the **exact offending line/column** (not the enclosing `fun main()` header!), catch type/return/missing-`&`/missing-import errors **before** LLVM C-API codegen, and print an actionable `help:` fix! |

---

## Pass 2 — LIVE 25-Program Beginner Torture Suite (Run Against `al 0.56.0+w56`)

Every program below was written the way a developer coming from Swift/Rust/Go/Python naturally writes their first 30 minutes of code (without reading compiler internals) and executed live with `~/.local/bin/al <mode> --auto`.

### 2.1 Scoreboard: Everyday Beginner Programs (`#01–#20`)

| # | Trivial Beginner Task | Verdict | Exact Live Result (`al 0.56.0+w56`) | Root Cause |
|---|---|---|---|---|
| **01** | `IO.println("Hello!")` **without** `use al.std.io.stdio` | **BROKEN** | `al check` exits **`rc=0` (0 errors!)**, then `al run` fails with `al capi: unresolved callee 'IO__println'`! | `al check` does not reject unresolved `Module.fn` calls (`IO.println`) before codegen! |
| **02** | `IO.println("Hello, world!")` **with** `use al.std.io.stdio` | **PASS** | `Hello, world!` (`rc=0`) | Clean! |
| **03** | `var name: String?` (no `= nil`), `name = "bonjour"`, `IO.println(name ?? "")` | **BROKEN** | **3 stacked failures!** (a) `var name: String?` without `= nil` -> `E0002: unexpected token` on next line! (b) With `= nil`, `if let s = name { IO.println("hi=\(s)") }` prints **`hi=0`** (wrong value — `String?` optional-struct lowering corrupt!). (c) `name ?? ""` crashes LLVMVerifyModule! | Parser requires `= init` on `var x: T?`; `String?` (24-byte linear struct optional) is broken in codegen; `??` assumes `i64` scalar! |
| **04** | `var name: Str? = nil; name = "bonjour"; IO.println(name ?? "fallback")` | **BROKEN** | `LLVMVerifyModule failed: PHI node operands are not the same type as the result! %5 = phi i64 [ %4, %L ], [ @.str, %L1 ]` (`rc=21`) | `??` always emits `i64` PHI even for `Str?` (`ptr`), AND `IO.println` expects `Span<u8>` (`%al_span`), not `Str` (`ptr`)! |
| **05** | `var s = "bonjour"; IO.println(s); IO.println("Hi, \(s)!")` | **BROKEN** | `"Hi, \(s)!"` works (`Hi, bonjour!`), **BUT `IO.println(s)` crashes `LLVMVerifyModule`:** `Call parameter type does not match: %al_span vs ptr`! | String literal `"bonjour"` infers `Str` (`ptr`), whereas `IO.println` takes `Span<u8>` (`{ ptr, i64 }`) — works only for literals, crashes on a `Str` variable! |
| **06** | `let s: String = "bonjour"; IO.println(s); IO.println("Hi, \(s)!")` | **SHOCKING BUG** | (a) `IO.println(s)` crashes `LLVMVerifyModule` (`[64 x i64]` vs `%al_span`). (b) **`"Hi, \(s)!"` prints `"Hi, !"` (EMPTY!) for `<= 16 B` SSO strings**, while `"bonjour tout le monde!"` (`22 B` heap) prints `"Hi, bonjour tout le monde!"`! Even `s.asSubstring()` returns empty on `<= 16 B` SSO `String`! | **P0 Stdlib Bug (`std/text/string.al:313`):** `String.asSubstring()` returns `Substring(0, 0)` when `self.isInline` (`<= 16 B` SSO)! So EVERY short `String` silently vanishes in interpolation `"\(s)"`! |
| **07** | Plain `x + 1` in default `mod` (`safe mod`) | **PASS** | `sum=42` (`rc=0`) | Clean! |
| **08** | Plain `x + 1` and `a + b` in `proven mod` (`al verify`) | **PASS** *(caveat)* | `al verify` exits `0` (`1 RUP-certified proofs`) | Works cleanly on simple fns (bounded overflow proofs). |
| **09** | `while n < 100 { n *= 2 }` (no `limit`) in default `mod` | **PASS** | `n=128` (`rc=0`) | Clean! |
| **10** | `while n < k { n += 1 }` (no `limit`) in `proven mod` | **CONFUSING** | `E0205: verification failed` with generic `help: run 'al verify --auto'` — **never says "add `limit N` to `while` in `proven mod`"**! | Diagnostic doesn't tell beginner why `while` failed in `proven mod`. |
| **11** | `var xs: Array<i64> = [1, 2, 3]; xs.append(4); for x in xs` | **PASS** | `sum=10` (`rc=0`) | Clean once `Array<i64>` is imported & annotated! |
| **12** | `var xs = [1, 2, 3]; for x in xs` (inferred literal, no `Array` import) | **BROKEN** | `al capi: unresolved callee '' called from '__al_jit_user_main'` (`rc=21`) | Array literal `[1, 2, 3]` without explicit `Array<T>`/`Span<T>` type emits a blank callee name `''` instead of a clean type error or default `Array<i64>`! |
| **13** | `Dictionary<String, i64>` (`scores.insert(...)` OR `scores["alice"] = 10`) | **CRASH (`SIGSEGV`)** | (a) `.insert` -> `unresolved callee 'Dictionary__insert'`. (b) `scores["alice"] = 10` compiles cleanly and **`SIGSEGV`s (`rc=-11`) at runtime!** | `Dictionary` API uses `set`/`get` (not `insert`), and `Dictionary<String, i64>` subscript/hashing with linear SSO `String` keys segfaults! |
| **14** | `struct Point: Equatable` with defaults, `mutating fun`, `p1 == p2`, `"\(p1)"` | **CRASH (`SIGSEGV`)** | Without `"\(p1)"`: `eq=true x=3 y=4` (**PASS**!). **With `"\(p1)"`: compiles cleanly and `SIGSEGV`s (`rc=-11`)!** | String interpolation `\(p1)` on a struct treats struct payload as a `Str` pointer and dereferences `x = 3` (`0x3`) -> instant segfault instead of a compile-time error or `CustomStringConvertible` check! |
| **15** | `enum Shape` with associated values + `switch` | **PASS** | `a=20` (`rc=0`) | Clean! |
| **16** | `i64?` with `if let`, `guard let`, and `??` | **PASS** | `a=5 b=99 c=10 s=4` (`rc=0`) | Clean for `i64?`! |
| **17** | `User?` (struct optional) with `find(false) ?? User(id: 0)` | **BROKEN** | `LLVMVerifyModule failed: PHI node operands are not the same type: i64 vs [64 x i64]` (`rc=21`) | `??` codegen hardcodes `i64` PHI — broken for ALL non-scalar optionals (`Str?`, `String?`, `Struct?`, `Span<T>?`)! |
| **18** | `File.writeText` + `File.readText` + `do { try ... } catch e` | **PASS** | `len=10` (`rc=0`) | Clean! |
| **19** | `xs.iter().filter({ $0 % 2 == 0 }).map({ $0 * 10 }).fold(0, { $0 + $1 })` | **SHOCKING BUG** | (a) `$0`/`$1` shorthand -> `E0001: invalid lexical token`. (b) With `{ x in ... }` named params: compiles & runs (`rc=0`) — **and SILENTLY prints `total=0` instead of `120`!** | **P0 Silent Miscompile:** `Array<i64>.iter().filter(...).map(...).fold(...)` executes with `xs.count == 6, xs[0] == 1` and silently computes `0`! |
| **20** | `test "double works" { expect(double(21) == 42) }` | **PASS** | `[PASS] test #0 "double works"` (`1/1`) | Clean! |

### 2.2 Scoreboard: Intentional Beginner Typos & Error Messages (`#21–#25` + `#26`)

| # | Deliberate Beginner Mistake | Expected (`al check`) | Actual Live Behavior (`al 0.56.0+w56`) | Verdict |
|---|---|---|---|---|
| **21** | Return `"bonjour"` (`Str`) from `pub fun main() -> i32` | Clear `E0101` type mismatch on line 4 | **`al check` returns `0 errors`!** Then `al run` dumps `LLVMVerifyModule failed: ret ptr %1 vs i32`! | **BROKEN (Frontend Blind Spot!)** |
| **22** | Assign `x = 6` to immutable `let x: i64 = 5` | Error pointing at line 4 (`x = 6`) | Catches `E0102`, **but points to line 2 (`pub fun main()`) instead of line 4 (`x = 6`)** with a generic 3-in-1 message! | **CONFUSING (Wrong Line!)** |
| **23** | Mutate `self.n += 1` inside non-`mutating fun inc()` | Error pointing at line 5 (`self.n += 1`) suggesting `mutating fun` | Catches `E0102` on line 4 (`inc`) with generic message ("ensure linear values are consumed once and bindings are mutable (`var`)") — **never mentions `mutating fun`!** | **CONFUSING (Wrong Help!)** |
| **24** | Forget `&` when calling `bump(v)` for `_ x: inout i64` | Clear error: `missing '&' for inout parameter 'x'` | **`al check` returns `0 errors`!** Then **`al run` passes integer `1` as a pointer and `SIGSEGV`s (`rc=-11`) at `0x1`!!** | **P0 CRITICAL SOUNDNESS + DX BUG!** |
| **25** | Omit required argument label: `greet("alice")` for `greet(name: Str)` | Clear error: `missing argument label 'name:'` | **`al check` returns `0 errors`** and `al run` silently accepts it (`rc=0`)! | **BROKEN (Unchecked Labels!)** |
| **26** | Single-line script `IO.println("Hello!")` with no `mod`/`main` | Friendly error or top-level script support | `al jit: Lookup failed for __al_jit_user_main` (`rc=27`) — cryptic internal JIT symbol! | **CONFUSING** |

---

## Pass 3 — Adversarial Red-Team Analysis: Genuine Simplicity vs Dangerous Bloat

Every single failure above traces back to **6 underlying architectural root causes** — NOT a missing pile of syntax sugar! Applying Aaron Turon's **Reasoning Footprint** rubric (*Applicability × Power × Context-Dependence*) alongside `al`'s strict rules (*zero new buffer wrappers, zero legacy aliases, zero hidden allocations, `proven mod` soundness*):

### 3.1 The 6 High-Leverage Root Causes (MUST Fix — Zero Bloat, Pure Consolidation!)

1. **Frontend Soundness Gap (`#01`, `#14`, `#21`, `#24`, `#25`) — Fix the Checker Before Adding Any Sugar!**
   - Beginners NEVER expect `al check` to say `0 errors` and then crash with `LLVMVerifyModule` or `SIGSEGV`!
   - **Fix (in `compiler/sema/` & `compiler/verify/`):**
     - Check function return expression type against declared return type (`E0101`: `expected 'i32', found 'Str'`).
     - Check missing `&` on `inout` call arguments (`E0103`: `parameter 'x' is 'inout'; pass '&v'`).
     - Check unresolved `Type.method` / bare callees (`E0301`: `unresolved 'IO.println' — help: add 'use al.std.io.stdio'`).
     - Check string interpolation `\(expr)` type (`E0104`: `type 'Point' is not interpolatable; interpolate fields like '\(p.x)' or implement CustomStringConvertible` — **zero `SIGSEGV`!**).
     - Split `E0102` into 3 crisp, exact-line errors: immutable `let` assignment (points at `x = 6`, suggests `var x`), missing `mutating fun` (points at `self.n += 1`, suggests `pub mutating fun inc()`), and unconsumed `linear` value!

2. **One Unified String & Printing Story (`#05`, `#06`, `#06c`) — Eliminate the `Str` / `Span<u8>` / `Substring` / `String` 4-Way Trap!**
   - Today a beginner hits **4 different string types** in their first 5 lines: `"bonjour"` is `Str` (unless passed to a `Span<u8>` param directly!), `IO.println` only accepts `Span<u8>`, `String` SSO (`<= 16 B`) silently breaks `.asSubstring()` and `"\(s)"` (printing empty `""`!), and `Str` variables crash `IO.println(s)`!
   - **Consolidation (Zero New Types!):**
     - Fix **`String.asSubstring()`** for inline SSO strings (`<= 16 B`) or fix `"\(s)"` interpolation to handle SSO `String` directly — **P0 correctness bug!**
     - Make `IO.println` / `IO.print` / `IO.eprintln` accept **`Span<u8>`, `Str`, `Substring`, and `String`** seamlessly (or lower `IO.println(x)` uniformly through the same formatting path as `"\(x)"`), AND let `String` coerce/borrow cleanly to `Span<u8>` on read-only parameters (`asBytes` / borrow view)!

3. **Make `T?` & `??` Work Uniformly for ALL Types (`#03`, `#04`, `#17`)!**
   - Today `i64?` + `??` works beautifully, while `Str?`, `String?`, and `Struct?` crash `LLVMVerifyModule` (hardcoded `i64` PHI!) or print `0`!
   - **Two tiny, high-legibility fixes:**
     - **Sugar (Zero Footprint):** Allow `var x: T?` without `= nil` to desugar directly to `var x: T? = nil` (matches Swift & Go zero-value intuition; **zero** hidden allocation, **zero** ambiguity — ONLY applies to optional `T?`!).
     - **Codegen Consolidation:** Fix `??` PHI lowering to use the unwrapped operand's actual LLVM type (`ptr` for `Str?`, `%al_span` for `Span<T>?`, struct type for `Struct?`/`String?`) — fixing `#03`, `#04`, and `#17` in one stroke!

4. **Fix Live Silent Miscompiles in Everyday Collections (`#13`, `#19`)!**
   - `Array<i64>.iter().filter({ x in ... }).map(...).fold(...)` silently returning `0` (`#19`) and `Dictionary<String, i64>` segfaulting on `scores["alice"] = 10` (`#13`) are **trust-destroying P0 bugs** in the exact two collections every tutorial teaches on page 2.
   - Fix both AND add `[1, 2, 3]` untyped array-literal error/default (`#12`: either infer `Span<i64>` for read-only `let xs = [1, 2, 3]` or emit a crystal-clear `E0105: specify 'Array<i64>' or 'Span<i64>' for array literal` instead of `unresolved callee ''`!).

5. **Crisp Beginner-First Error Messages & Optional `mod` Default (`#10`, `#26`)!**
   - In `proven mod`, `while` without `limit` should say: `error[E0205]: 'while' loop in 'proven mod' requires a termination bound — help: add 'limit N' (e.g. 'while n < k limit 1_000_000') or use default 'mod'`.
   - Running a file without `pub fun main()` should say: `error: no 'pub fun main() -> i32' entry point found in <file>` (never `al jit: Lookup failed for __al_jit_user_main`!).

6. **Evaluate Minimal Auto-Prelude vs Explicit `use` (Red-Team Tradeoff!)**
   - Look at what every single beginner file had to import in Pass 2:
     `use al.std.io.stdio`, `use al.std.text.string`, `use al.std.collections.array`.
   - **Red-Team Pros of a tiny opt-out Prelude (`IO`, `String`, `Substring`, `Array`, `Dictionary` in non-`--freestanding` `mod`/`safe mod`):** Matches Swift & Rust's `std::prelude` (where `Vec`, `String`, `Option`, `Result`, `println!` work out of the box!), turning Hello World into 4 lines and Array/String tutorials into zero-boilerplate code.
   - **Red-Team Cons:** Implicit imports increase compile-time transitive file count (`~15` stdlib files unless lazily resolved only when referenced!) and conflict with freestanding/kernel `proven mod` minimal builds.
   - **Sweet-Spot Design (Lazy Prelude + Zero Cost When Unused):** Only auto-resolve `IO`, `String`, `Substring`, `Array`, `Dictionary` when the file actually references them (and NEVER inside `compiler/` or `--no-prelude` / `--target wasm32` freestanding builds!) — **0 ms overhead for modules that don't use them**, 100% zero-ceremony onboarding for beginners!

### 3.2 Dangerous Sugar We EXPLICITLY REJECT (Red-Team Guardrails)

| Tempting Sugar | Why Red-Team REJECTS It |
|---|---|
| **Implicit heap-allocating `+` on `Str` (`"a" + "b"`)** | Hidden heap allocation violates `al`'s core systems promise and Zig/Rust clarity. Use string interpolation `"\(a)\(b)"` or explicit `String` `.append(...)`. |
| **Dropping `&` on `inout` call sites (`bump(v)`)** | Hides side effects and aliasing (rejected in `BSOTA-30`). Instead **enforce** `&` in `al check` so forgetting it is a friendly 1-line compile error, never a `SIGSEGV`! |
| **Implicit numeric widening (`i32` -> `i64` -> `f64`)** | Breeds subtle overflow/precision bugs in `proven mod`. Keep explicit `as` casts with crisp `E0101` help messages. |
| **Adding `$0`/`$1` closure shorthand *or* duplicate aliases (`insert` + `set`)** | Keep **one** clear, legible closure syntax (`{ x in x * 2 }`) and **one** canonical `Dictionary` method (`scores[k] = v` / `scores.set`), with zero synonym sprawl! *(If `$0` is ever wanted, decide explicitly — never half-support it.)* |
| **Global top-level executable statements outside `main()`** | Creates hidden init order bugs (Zig/Go/Rust all keep `main()`). A clear 1-line `pub fun main() -> i32` (or optional `pub fun main()` void shorthand!) is vastly clearer than Swift/Python top-level script magic. |

---

## Pass 4 — Concrete Wave 58–59 Subatomic Roadmap & 3 Refining Questions for the User

### 4.1 Subatomic Implementation Roadmap (All Disjoint, Zero Bloat)

| Wave / Slice | Priority | Exact Scope & Files | Bugs Fixed from Pass 2 |
|---|---|---|---|
| **B1 — P0 Silent Bugs (`String` SSO, `Array.iter().fold`, `Dictionary<String, T>`)** | **P0** | `std/text/string.al` (SSO-safe `asSubstring` / interpolation), `std/collections/iter.al` (fix `filter().map().fold()` returning `0`), `std/collections/dictionary.al` (fix `String` key `SIGSEGV`) | **#06**, **#13**, **#19** |
| **B2 — Frontend Type & Safety Gate (Zero `LLVMVerifyModule` / `SIGSEGV` Leaks!)** | **P0** | `compiler/verify/` & `compiler/sema/`: return-type check (`E0101`), missing-`&` on `inout` check (`E0103`), unresolved `Module.fn` check (`E0301` with `use` suggestion), struct-in-`"\(x)"` check (`E0104`), exact-line `E0102` split (`let` vs `mutating fun` vs `linear`), friendly missing-`main` message, `while` `limit` hint in `proven mod` | **#01**, **#10**, **#14**, **#21**, **#22**, **#23**, **#24**, **#25**, **#26** |
| **B3 — Uniform Optionals (`var x: T?` & Typed `??`) + Unified `IO.println`** | **P1** | `compiler/ast/parse_stmt.al` (`var x: T?` -> `= nil`), `compiler/emit/llvm_expr_emit*.al` (typed `??` PHI for `Str?`/`String?`/`Struct?`/`Span<T>?` + `String?` unwrap), `std/io/stdio.al` (`IO.println` accepting `Str`/`Span<u8>`/`Substring`/`String`) + clean `[1, 2, 3]` literal handling | **#03**, **#04**, **#05**, **#12**, **#17** |
| **B4 — Lazy Prelude & Beginner `main()` Polish (Pending User Decision Below!)** | **P1** | Optional lazy prelude (`IO`, `String`, `Substring`, `Array`, `Dictionary` in non-freestanding `mod`) + optional `pub fun main()` (void return defaulting to exit `0`) + live 25-program CI regression gate (`compiler/tests/t_beginner_25_smoke.al` ensuring **25 / 25** stay green forever!) | **#01**, **#02**, **#11**, **#12** |

### 4.2 Three Crisp Refining Questions for the User (Locking Wave 58–59 Ergonomics)

1. **Lazy Stdlib Prelude vs Always-Explicit `use`:**
   - **Option 1A (Lazy Prelude — Recommended):** In normal `mod` files (disabled under `--no-prelude` / freestanding `wasm32` / `compiler/`), `IO`, `String`, `Substring`, `Array`, and `Dictionary` auto-resolve **only when referenced** (zero overhead when unused; Hello World needs zero `use` lines!).
   - **Option 1B (Always-Explicit `use` like Gleam/Zig):** Require `use al.std.io.stdio`, `use al.std.text.string`, etc., and rely on crisp `E0301` diagnostics (`help: add 'use al.std.io.stdio'`) + `al fix`.
2. **`pub fun main()` Void Shorthand & Closure Syntax:**
   - Should `pub fun main() { IO.println("Hello!") }` (returning implicit `0`) be allowed alongside `pub fun main() -> i32`?
   - For inline closures, keep strictly named `{ x in x * 2 }` (maximally legible, zero `$` sigils), OR also support Swift-style `$0`/`$1` shorthand?
3. **`var x: T?` Zero-Init & Untyped `[1, 2, 3]` Literals:**
   - Confirm `var x: T?` automatically defaults to `nil` (optionals ONLY — non-optional `var n: i64` still requires an explicit initializer so uninitialized bugs stay impossible!).
   - For untyped `let xs = [1, 2, 3]`, should it infer a stack `Span<i64>` (zero heap allocation!) or require explicit `Array<i64>` / `Span<i64>`?
